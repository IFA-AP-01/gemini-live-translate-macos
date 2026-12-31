import Foundation
import Combine
import SwiftUI
import AppKit
import CoreAudio

@MainActor
final class AppState: ObservableObject {
    @Published private(set) var settings: AppSettings {
        didSet {
            saveSettings()
            rebuildRunningSessionIfNeeded(oldValue: oldValue)
            updateAudioPlayerVolume()
        }
    }
    @Published private(set) var captions: [CaptionLine] = []
    @Published private(set) var captionDraft = ""
    @Published private(set) var interimText = ""
    @Published private(set) var isRunning = false
    @Published private(set) var statusMessage = "Ready"
    @Published private(set) var statusLevel: LiveStatusLevel = .stopped
    @Published private(set) var transcriptSessions: [TranscriptSession] = []
    @Published private(set) var logs: [LogEntry] = []
    @Published var showSetupSheet = false
    @Published var settingsPage: NavigationItem? = .caption
    @Published private(set) var availableMicrophones: [AudioDevice] = []
    @Published private(set) var audioLevel: Float = 0.0
    
    let permissions = PermissionsModel()
    let localModels: LocalModelStore
    private var localModelsObserver: AnyCancellable?
    var openWindowAction: OpenWindowAction?

    private var propertyListenerBlock: AudioObjectPropertyListenerBlock?

    var isProviderConfigured: Bool {
        switch settings.activeProvider {
        case .gemini: !settings.apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .tinyASR: localModels.isInstalled(languageCode: settings.localLanguageCode)
        }
    }

    private var setupMessage: String {
        settings.activeProvider == .gemini ? "Add API key in Settings" : "Download the speech model in Settings"
    }

    private let settingsURL: URL
    private let transcriptsURL: URL
    private var client: SpeechClient?
    private var microphoneCapture: MicrophoneCapture?
    private var screenCapture: ScreenAudioCapture?
    private let audioPlayer = PCM16AudioPlayer()
    private var restartTask: Task<Void, Never>?
    private var renewalTask: Task<Void, Never>?
    private var sessionStartedAt = Date.distantPast
    private var isReplacingSession = false
    private var currentSessionID: UUID?
    private var micChunkCount = 0
    private var screenChunkCount = 0
    private var sentChunkCount = 0
    private var lastAudioStatusAt = Date.distantPast
    
    private var originalDraft = ""
    private var completedOriginalSentences: [String] = []

    init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            .appendingPathComponent("LiveBuddy", isDirectory: true)
        settingsURL = support.appendingPathComponent("settings.json")
        transcriptsURL = support.appendingPathComponent("transcripts.json")
        localModels = LocalModelStore(directory: support.appendingPathComponent("Models", isDirectory: true))
        if let data = try? Data(contentsOf: settingsURL),
           let decoded = try? JSONDecoder().decode(AppSettings.self, from: data) {
            settings = decoded
        } else {
            settings = AppSettings()
        }
        localModelsObserver = localModels.objectWillChange.sink { [weak self] in self?.objectWillChange.send() }
        loadTranscriptSessions()
        appendLog("App ready", level: .info)
        updateAudioPlayerVolume()
        refreshAvailableMicrophones()
        startListeningForDeviceChanges()
    }

    func start() async {
        guard isProviderConfigured else {
            updateStatus(setupMessage, level: .error, log: true)
            openSettingsWindow()
            showSetupSheet = true
            return
        }
        
        NotificationCenter.default.post(name: .showCaptionWindow, object: nil)
        guard !isRunning else { return }
        guard isTargetLanguageSupported else {
            let language = TranslationLanguage.name(for: settings.targetLanguageCode)
            updateStatus("\(settings.model.title) cannot translate to \(language). Choose another language or model.", level: .error, log: true)
            return
        }
        guard await ensurePermissions() else {
            updateStatus("Allow access in Settings > Permissions", level: .error, log: true)
            settingsPage = .permissions
            openSettingsWindow()
            return
        }

        captions.removeAll()
        captionDraft = ""
        interimText = ""
        originalDraft = ""
        completedOriginalSentences.removeAll()
        resetAudioCounters()
        beginTranscriptSession()
        updateStatus("Connecting", level: .connecting, log: true)

        do {
            adopt(try await makeConnectedClient())
            try await startCapture()
            isRunning = true
            updateStatus("Listening", level: .running, log: true)
        } catch {
            await stop()
            updateStatus(error.localizedDescription, level: .error, log: true)
        }
    }

    private func ensurePermissions() async -> Bool {
        if settings.audioSource != .screen, permissions.microphoneUndecided {
            await permissions.requestMicrophone()
        }
        permissions.refresh()
        return permissions.isGranted(for: settings.audioSource)
    }

    private func makeClient() throws -> SpeechClient {
        switch settings.activeProvider {
        case .gemini:
            return GeminiLiveTranslateClient(settings: settings)
        case .tinyASR:
            let language = settings.localLanguageCode
            guard let pack = LocalSpeechPack.pack(for: language) else { throw LocalModelError.notInstalled }
            return TinyASRClient(modelURL: localModels.modelURL(for: pack), vadURL: localModels.vadURL, language: language)
        }
    }

    private func makeConnectedClient() async throws -> SpeechClient {
        let client = try makeClient()
        client.onInputTranscript = { [weak self] text, language in
            Task { @MainActor [weak self] in
                self?.appendLog("Input\(language.map { " [\($0)]" } ?? ""): \(text)", level: .info)
                self?.appendOriginalText(text)
            }
        }
        client.onOutputTranscript = { [weak self] text, language in
            Task { @MainActor [weak self] in
                self?.appendCaption(text, language: language, kind: .output)
            }
        }
        client.onAudioChunk = { [weak self] data in
            self?.audioPlayer.playPCM16(data, sampleRate: 24_000)
        }
        client.onStatus = { [weak self] message in
            Task { @MainActor [weak self] in
                self?.handleClientStatus(message)
            }
        }
        client.onInterimTranscript = { [weak self] text in
            Task { @MainActor [weak self] in
                self?.interimText = text.trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        client.onGoAway = { [weak self, weak client] in
            Task { @MainActor [weak self, weak client] in
                guard let self, let client, client === self.client else { return }
                await self.replaceSession(reason: "Gemini is ending this session")
            }
        }
        client.onDisconnect = { [weak self, weak client] message in
            Task { @MainActor [weak self, weak client] in
                guard let self, let client, client === self.client else { return }
                await self.handleDisconnect(message)
            }
        }
        try await client.connect()
        return client
    }

    private func adopt(_ client: SpeechClient) {
        self.client = client
        sessionStartedAt = Date()
        renewalTask?.cancel()
        guard settings.activeProvider == .gemini, let interval = settings.model.renewalInterval else { return }
        renewalTask = Task { [weak self] in
            try? await Task.sleep(for: interval)
            guard !Task.isCancelled else { return }
            // Detached from this timer, which `adopt` cancels as soon as the new session is ready.
            Task { await self?.replaceSession(reason: "The session time limit is near") }
        }
    }

    /// Opens a new session while capture keeps running, then lets the old one finish its last utterance.
    private func replaceSession(reason: String) async {
        guard isRunning, !isReplacingSession else { return }
        isReplacingSession = true
        defer { isReplacingSession = false }
        let runID = currentSessionID
        let oldClient = client
        appendLog("\(reason). Opening a new session", level: .info)
        do {
            let newClient = try await makeConnectedClient()
            guard isRunning, currentSessionID == runID else {
                newClient.close()
                return
            }
            adopt(newClient)
            Task { await oldClient?.finish() }
        } catch {
            guard isRunning, currentSessionID == runID else { return }
            guard oldClient?.isReady != true else {
                appendLog("Cannot open a new session: \(error.localizedDescription)", level: .error)
                return
            }
            await stop()
            updateStatus(error.localizedDescription, level: .error, log: true)
        }
    }

    /// A session that ends right after connecting is reported instead of being reopened in a loop.
    private func handleDisconnect(_ message: String) async {
        guard isRunning, !isReplacingSession else { return }
        commitInterimText()
        if Date().timeIntervalSince(sessionStartedAt) >= 10 {
            await replaceSession(reason: "Session ended: \(message)")
        } else {
            await stop()
            updateStatus("Session ended: \(message)", level: .error, log: true)
        }
    }

    func stop() async {
        restartTask?.cancel()
        restartTask = nil
        renewalTask?.cancel()
        renewalTask = nil
        microphoneCapture?.stop()
        microphoneCapture = nil
        await screenCapture?.stop()
        screenCapture = nil
        client?.close()
        client = nil
        audioPlayer.stop()
        finishTranscriptSession()
        audioLevel = 0.0
        isRunning = false
        updateStatus("Stopped", level: .stopped, log: true)
    }

    func toggle() {
        Task {
            isRunning ? await stop() : await start()
        }
    }

    func binding<Value>(_ keyPath: WritableKeyPath<AppSettings, Value>) -> Binding<Value> {
        Binding(
            get: { self.settings[keyPath: keyPath] },
            set: { [weak self] value in
                DispatchQueue.main.async {
                    self?.updateSetting(keyPath, to: value)
                }
            }
        )
    }

    func updateSetting<Value>(_ keyPath: WritableKeyPath<AppSettings, Value>, to value: Value) {
        settings[keyPath: keyPath] = value
    }

    func clearLogs() {
        logs.removeAll()
        appendLog("Logs cleared", level: .info)
    }

    func saveSubtitleScreenFrame(_ frame: NSRect) {
        let saved = SubtitleScreenFrame(
            x: frame.origin.x,
            y: frame.origin.y,
            width: frame.size.width,
            height: frame.size.height
        )
        guard settings.subtitleScreenFrame != saved else { return }
        settings.subtitleScreenFrame = saved
    }

    func openSettingsWindow() {
        NSApp.activate(ignoringOtherApps: true)
        openWindowAction?(id: "settings")
        guard let window = NSApp.windows.first(where: { $0.identifier?.rawValue.contains("settings") == true }) else { return }
        if window.isMiniaturized { window.deminiaturize(nil) }
        window.makeKeyAndOrderFront(nil)
    }

    var availableLanguages: [TranslationLanguage] {
        TranslationLanguage.all.filter {
            settings.model.supports(languageCode: $0.id) || $0.id == settings.targetLanguageCode
        }
    }

    /// Languages whose speech model is on this Mac, plus the selected one.
    var availableLocalLanguages: [TranslationLanguage] {
        LocalSpeechPack.languages.filter {
            localModels.isInstalled(languageCode: $0.id) || $0.id == settings.localLanguageCode
        }
    }

    var isTargetLanguageSupported: Bool {
        !settings.translates || settings.model.supports(languageCode: settings.targetLanguageCode)
    }

    var outputLanguageName: String {
        settings.translates ? TranslationLanguage.name(for: settings.targetLanguageCode) : "Transcription"
    }

    func verifyGeminiToken() async throws {
        let key = settings.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else {
            throw NSError(domain: "LiveBuddy", code: 400, userInfo: [NSLocalizedDescriptionKey: "API Key cannot be empty"])
        }

        let modelsToTry = ["gemini-3.1-flash-lite", "gemini-2.5-flash", "gemini-1.5-flash"]
        var lastError: Error?
        
        for model in modelsToTry {
            do {
                try await pingGeminiModel(model, withKey: key)
                return // Success!
            } catch {
                lastError = error
                let nsErr = error as NSError
                if nsErr.domain == "LiveBuddy" && (nsErr.code == 400 || nsErr.code == 403) {
                    let errMsg = nsErr.localizedDescription
                    if errMsg.contains("API key not valid") || errMsg.contains("API_KEY_INVALID") {
                        throw error
                    }
                }
            }
        }
        
        if let lastError = lastError {
            throw lastError
        } else {
            throw NSError(domain: "LiveBuddy", code: 500, userInfo: [NSLocalizedDescriptionKey: "Verification failed"])
        }
    }
    
    private func pingGeminiModel(_ modelName: String, withKey key: String) async throws {
        guard let escapedKey = key.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "https://generativelanguage.googleapis.com/v1beta/models/\(modelName):generateContent?key=\(escapedKey)") else {
            throw NSError(domain: "LiveBuddy", code: 400, userInfo: [NSLocalizedDescriptionKey: "Invalid API key format"])
        }
        
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        
        let body: [String: Any] = [
            "contents": [
                [
                    "parts": [
                        ["text": "ping"]
                    ]
                ]
            ]
        ]
        
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        
        let (data, response) = try await URLSession.shared.data(for: request)
        
        guard let httpResponse = response as? HTTPURLResponse else {
            throw NSError(domain: "LiveBuddy", code: 500, userInfo: [NSLocalizedDescriptionKey: "Invalid server response"])
        }
        
        if httpResponse.statusCode != 200 {
            if let errorObj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let error = errorObj["error"] as? [String: Any],
               let message = error["message"] as? String {
                throw NSError(domain: "LiveBuddy", code: httpResponse.statusCode, userInfo: [NSLocalizedDescriptionKey: message])
            }
            throw NSError(domain: "LiveBuddy", code: httpResponse.statusCode, userInfo: [NSLocalizedDescriptionKey: "HTTP Error \(httpResponse.statusCode)"])
        }
    }


    private func startCapture() async throws {
        if settings.audioSource == .microphone || settings.audioSource == .both {
            let mic = MicrophoneCapture(onAudioChunk: audioSink(source: .microphone))
            try await mic.start(selectedDeviceUID: settings.selectedMicrophoneDeviceUID)
            microphoneCapture = mic
            updateStatus("Microphone capture started", level: .connecting, log: true)
        }

        if settings.audioSource == .screen || settings.audioSource == .both {
            let screen = ScreenAudioCapture(
                onAudioChunk: audioSink(source: .screen),
                onStatus: { [weak self] message in
                    Task { @MainActor [weak self] in
                        self?.updateStatus(message, level: .error, log: true)
                    }
                }
            )
            try await screen.start()
            screenCapture = screen
            updateStatus("Screen audio capture started", level: .connecting, log: true)
        }
    }

    private func audioSink(source: AudioSource) -> @Sendable (Data) -> Void {
        { [weak self] data in
            let level = AppState.calculateRMS(data: data)
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.recordAudioChunk(source: source, level: level)
                let client = self.client
                Task {
                    await client?.sendAudio(data, source: source)
                }
            }
        }
    }

    private func recordAudioChunk(source: AudioSource, level: Float) {
        switch source {
        case .microphone:
            micChunkCount += 1
        case .screen:
            screenChunkCount += 1
        case .both:
            break
        }
        sentChunkCount += 1

        audioLevel = audioLevel * 0.7 + level * 0.3

        let now = Date()
        guard now.timeIntervalSince(lastAudioStatusAt) >= 1 else { return }
        lastAudioStatusAt = now
        statusMessage = "Listening · mic \(micChunkCount) · screen \(screenChunkCount) · sent \(sentChunkCount)"
        statusLevel = .running
    }

    private func resetAudioCounters() {
        micChunkCount = 0
        screenChunkCount = 0
        sentChunkCount = 0
        lastAudioStatusAt = .distantPast
        audioLevel = 0.0
    }

    nonisolated private static func calculateRMS(data: Data) -> Float {
        let count = data.count / 2
        guard count > 0 else { return 0 }
        
        return data.withUnsafeBytes { buffer -> Float in
            guard let pointer = buffer.bindMemory(to: Int16.self).baseAddress else { return 0 }
            
            var sumSquares: Float = 0
            for i in 0..<count {
                let sample = Float(pointer[i])
                sumSquares += sample * sample
            }
            
            let rms = sqrt(sumSquares / Float(count))
            let normalized = rms / 32767.0
            return min(max(normalized, 0.0), 1.0)
        }
    }

    private func appendOriginalText(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let pending = originalDraft + (originalDraft.isEmpty ? "" : " ") + trimmed
        let sentences = completedSentences(from: pending)
        for sentence in sentences.completed {
            completedOriginalSentences.append(sentence)
        }
        originalDraft = sentences.remainder
    }

    private func appendCaption(_ text: String, language: String?, kind: CaptionKind) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        interimText = ""
        var pending = captionDraft + (captionDraft.isEmpty ? "" : " ") + trimmed
        let sentences = completedSentences(from: pending)
        for sentence in sentences.completed {
            let original: String?
            if !completedOriginalSentences.isEmpty {
                original = completedOriginalSentences.removeFirst()
            } else if !originalDraft.isEmpty {
                original = originalDraft
                originalDraft = ""
            } else {
                original = nil
            }
            captions.append(CaptionLine(text: sentence, originalText: original, languageCode: language, kind: kind))
        }
        pending = sentences.remainder
        captionDraft = pending
        if captions.count > 80 {
            captions.removeFirst(captions.count - 80)
        }
    }

    /// Keeps text the server never finalized, split into sentences like finalized text.
    private func commitInterimText() {
        appendCaption(interimText, language: nil, kind: .output)
    }

    var subtitleText: String {
        let committed = captions
            .filter { $0.kind == .output }
            .map(\.text)
        let live = [captionDraft, interimText].filter { !$0.isEmpty }.joined(separator: " ")
        // Split like finished text, so nothing moves to another line when a sentence is finalized.
        let sentences = completedSentences(from: live)
        return (committed + sentences.completed + [sentences.remainder]).filter { !$0.isEmpty }.joined(separator: "\n")
    }

    private func completedSentences(from text: String) -> (completed: [String], remainder: String) {
        let terminators = CharacterSet(charactersIn: ".?!。？！")
        var completed: [String] = []
        var start = text.startIndex
        var index = text.startIndex

        while index < text.endIndex {
            let scalar = text[index].unicodeScalars.first
            if let scalar, terminators.contains(scalar) {
                var end = text.index(after: index)
                
                while end < text.endIndex,
                    let nextScalar = text[end].unicodeScalars.first,
                    terminators.contains(nextScalar) {
                    end = text.index(after: end)
                }
                
                var isEndOfSentence = false
                if end == text.endIndex {
                    isEndOfSentence = true
                } else if let nextScalar = text[end].unicodeScalars.first,
                        CharacterSet.whitespacesAndNewlines.contains(nextScalar) {
                    isEndOfSentence = true
                }
                
                if isEndOfSentence {
                    let sentence = String(text[start..<end]).trimmingCharacters(in: .whitespacesAndNewlines)
                    if !sentence.isEmpty {
                        completed.append(sentence)
                    }
                    start = end
                }
                index = end
            } else {
                index = text.index(after: index)
            }
        }

        let remainder = String(text[start...]).trimmingCharacters(in: .whitespacesAndNewlines)
        return (completed, remainder)
    }

    private func saveSettings() {
        do {
            try FileManager.default.createDirectory(at: settingsURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(settings)
            try data.write(to: settingsURL, options: [.atomic])
        } catch {
            updateStatus("Cannot save settings", level: .error, log: true)
        }
    }

    private func rebuildRunningSessionIfNeeded(oldValue: AppSettings) {
        guard isRunning, settings.requiresSessionRestart(comparedTo: oldValue) else { return }
        restartTask?.cancel()
        restartTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(350))
            guard let self else { return }
            await self.stop()
            // The provider was just changed next to its own setup controls, so no setup window is opened here.
            guard self.isProviderConfigured else {
                self.updateStatus(self.setupMessage, level: .error, log: true)
                return
            }
            await self.start()
        }
    }

    private func updateAudioPlayerVolume() {
        let volume = settings.audioPlayerMuted ? 0.0 : settings.audioPlayerVolume
        audioPlayer.setVolume(Float(volume))
    }

    private func handleClientStatus(_ message: String) {
        let lowered = message.lowercased()
        if lowered.contains("error") || lowered.contains("failed") || lowered.contains("closed") || lowered.contains("disconnected") {
            updateStatus(message, level: .error, log: true)
        } else if lowered.contains("ready") || lowered.contains("listening") || lowered.contains("receiving") {
            updateStatus(message, level: .running, log: false)
        } else {
            updateStatus(message, level: isRunning ? .running : .connecting, log: false)
        }
    }

    private func updateStatus(_ message: String, level: LiveStatusLevel, log: Bool) {
        statusMessage = message
        statusLevel = level
        if log {
            appendLog(message, level: level == .error ? .error : .info)
        }
    }

    private func appendLog(_ message: String, level: LogLevel) {
        let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        logs.append(LogEntry(message: trimmed, level: level))
        if logs.count > 400 {
            logs.removeFirst(logs.count - 400)
        }
    }

    // MARK: - Transcript Sessions

    private func beginTranscriptSession() {
        let session = TranscriptSession(
            id: UUID(),
            startedAt: Date(),
            endedAt: nil,
            targetLanguage: outputLanguageName,
            audioSource: settings.audioSource.title,
            lines: []
        )
        currentSessionID = session.id
        transcriptSessions.insert(session, at: 0)
    }

    private func finishTranscriptSession() {
        guard let sessionID = currentSessionID,
              let index = transcriptSessions.firstIndex(where: { $0.id == sessionID }) else { return }

        // Flush any remaining drafts
        commitInterimText()
        if !captionDraft.isEmpty {
            let original = !completedOriginalSentences.isEmpty ? completedOriginalSentences.joined(separator: " ") : originalDraft
            captions.append(CaptionLine(
                text: captionDraft,
                originalText: original.isEmpty ? nil : original,
                languageCode: settings.translates ? settings.targetLanguageCode : nil,
                kind: .output
            ))
            captionDraft = ""
            originalDraft = ""
            completedOriginalSentences.removeAll()
        }

        let outputLines = captions
            .filter { $0.kind == .output }
            .map { TranscriptLine(id: $0.id, text: $0.text, originalText: $0.originalText, languageCode: $0.languageCode, timestamp: $0.timestamp) }

        var session = transcriptSessions[index]
        session.lines = outputLines
        session.endedAt = Date()
        transcriptSessions[index] = session
        currentSessionID = nil
        saveTranscriptSessions()
    }

    func deleteTranscriptSession(_ session: TranscriptSession) {
        transcriptSessions.removeAll { $0.id == session.id }
        saveTranscriptSessions()
    }

    func deleteAllTranscriptSessions() {
        transcriptSessions.removeAll()
        saveTranscriptSessions()
    }

    private func saveTranscriptSessions() {
        do {
            try FileManager.default.createDirectory(at: transcriptsURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(transcriptSessions)
            try data.write(to: transcriptsURL, options: [.atomic])
        } catch {
            appendLog("Cannot save transcripts: \(error.localizedDescription)", level: .error)
        }
    }

    private func loadTranscriptSessions() {
        guard let data = try? Data(contentsOf: transcriptsURL),
              let decoded = try? JSONDecoder().decode([TranscriptSession].self, from: data) else { return }
        transcriptSessions = decoded
    }

    func refreshAvailableMicrophones() {
        availableMicrophones = AudioDeviceManager.getInputDevices()
    }

    private func startListeningForDeviceChanges() {
        var propertyAddress = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            Task { @MainActor in
                self?.refreshAvailableMicrophones()
            }
        }
        
        self.propertyListenerBlock = block
        
        AudioObjectAddPropertyListenerBlock(
            AudioObjectID(kAudioObjectSystemObject),
            &propertyAddress,
            DispatchQueue.main,
            block
        )
    }

    deinit {
        if let block = propertyListenerBlock {
            var propertyAddress = AudioObjectPropertyAddress(
                mSelector: kAudioHardwarePropertyDevices,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            AudioObjectRemovePropertyListenerBlock(
                AudioObjectID(kAudioObjectSystemObject),
                &propertyAddress,
                DispatchQueue.main,
                block
            )
        }
    }
}

enum LiveStatusLevel {
    case stopped
    case connecting
    case running
    case error
}

enum LogLevel {
    case info
    case error
}

struct LogEntry: Identifiable, Equatable {
    let id = UUID()
    let timestamp = Date()
    let message: String
    let level: LogLevel
}

enum CaptionKind {
    case input
    case output
}

struct CaptionLine: Identifiable, Equatable {
    let id: UUID
    let text: String
    let originalText: String?
    let languageCode: String?
    let kind: CaptionKind
    let timestamp: Date

    init(id: UUID = UUID(), text: String, originalText: String? = nil, languageCode: String?, kind: CaptionKind, timestamp: Date = Date()) {
        self.id = id
        self.text = text
        self.originalText = originalText
        self.languageCode = languageCode
        self.kind = kind
        self.timestamp = timestamp
    }
}

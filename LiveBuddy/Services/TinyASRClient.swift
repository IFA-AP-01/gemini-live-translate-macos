import Foundation
import TinyASR

/// Captions speech on this Mac, in the language spoken. No audio leaves the device.
final class TinyASRClient: SpeechClient {
    var onInputTranscript: (@Sendable (String, String?) -> Void)?
    var onOutputTranscript: (@Sendable (String, String?) -> Void)?
    var onAudioChunk: (@Sendable (Data) -> Void)?
    var onInterimTranscript: (@Sendable (String) -> Void)?
    var onStatus: (@Sendable (String) -> Void)?
    var onGoAway: (@Sendable () -> Void)?
    var onDisconnect: (@Sendable (String) -> Void)?
    private(set) var isReady = false

    private let engine: TinyASREngine
    private var audio: AsyncStream<(Data, AudioSource)>.Continuation?
    private var worker: Task<Void, Never>?

    init(modelURL: URL, vadURL: URL, language: String) {
        engine = TinyASREngine(modelURL: modelURL, vadURL: vadURL, language: language)
    }

    func connect() async throws {
        try await engine.load()
        let (chunks, continuation) = AsyncStream.makeStream(of: (Data, AudioSource).self)
        audio = continuation
        isReady = true
        worker = Task { [weak self, engine] in
            for await (data, source) in chunks {
                do {
                    let update = try await engine.recognize(data, source: source)
                    guard !Task.isCancelled, let self else { return }
                    self.deliver(update)
                } catch {
                    guard !Task.isCancelled, let self else { return }
                    self.isReady = false
                    self.onDisconnect?(error.localizedDescription)
                    return
                }
            }
        }
    }

    func sendAudio(_ data: Data, source: AudioSource) async {
        audio?.yield((data, source))
    }

    func finish() async {
        close()
    }

    func close() {
        isReady = false
        audio?.finish()
        worker?.cancel()
    }

    private func deliver(_ update: TinyASREngine.Update?) {
        guard let update else { return }
        if let sentence = update.sentence { onOutputTranscript?(sentence, nil) }
        onInterimTranscript?(update.interim)
    }
}

/// Runs the recognizer off the main thread, one audio chunk at a time.
actor TinyASREngine {
    struct Update: Sendable {
        let sentence: String?
        let interim: String
    }

    private let modelURL: URL
    private let vadURL: URL
    private let language: String
    private var recognizer: TinyASRRecognizer?
    private var transcripts: [AudioSource: LocalTranscript] = [:]

    init(modelURL: URL, vadURL: URL, language: String) {
        self.modelURL = modelURL
        self.vadURL = vadURL
        self.language = language
    }

    func load() throws {
        recognizer = try TinyASRRecognizer(modelURL: modelURL, vadURL: vadURL, language: language)
    }

    /// Returns nil when the captions did not change. The microphone and the screen each keep their own sentence.
    func recognize(_ pcm16: Data, source: AudioSource) throws -> Update? {
        guard let recognizer else { throw LocalModelError.notInstalled }
        let events = try recognizer.push(pcm16, source: source)
        guard !events.isEmpty else { return nil }
        let sentence = transcripts[source, default: LocalTranscript()].apply(events)
        let interim = AudioSource.allCases.compactMap { transcripts[$0]?.interim }.filter { !$0.isEmpty }
        return Update(sentence: sentence, interim: interim.joined(separator: " "))
    }
}

/// Owns the C objects of the library. Not thread-safe.
nonisolated final class TinyASRRecognizer {
    private let models: OpaquePointer
    private let language: String
    private var sessions: [AudioSource: OpaquePointer] = [:]

    init(modelURL: URL, vadURL: URL, language: String) throws {
        self.language = language
        models = try Self.checked { tinyasr_load_file(modelURL.path, vadURL.path, $0, $1) }
    }

    deinit {
        sessions.values.forEach { tinyasr_session_free($0) }
        tinyasr_free(models)
    }

    func push(_ pcm16: Data, source: AudioSource) throws -> [TinyASREvent] {
        let samples = pcm16.withUnsafeBytes { buffer in
            buffer.bindMemory(to: Int16.self).map { Float(Int16(littleEndian: $0)) / 32_768 }
        }
        guard let json = tinyasr_session_push(try session(for: source), samples, samples.count) else { return [] }
        return try JSONDecoder().decode([TinyASREvent].self, from: Data(String(cString: json).utf8))
    }

    private func session(for source: AudioSource) throws -> OpaquePointer {
        if let session = sessions[source] { return session }
        let lowCPU: Int32 = 1 // Unfinished sentences are refreshed less often. Finished ones keep the full search.
        let session = try Self.checked {
            tinyasr_session_new(models, language, { ProcessInfo.processInfo.systemUptime }, 0, lowCPU, $0, $1)
        }
        sessions[source] = session
        return session
    }

    private static func checked(_ create: (UnsafeMutablePointer<CChar>, Int) -> OpaquePointer?) throws -> OpaquePointer {
        var message = [CChar](repeating: 0, count: 512)
        let object = message.withUnsafeMutableBufferPointer { create($0.baseAddress!, $0.count) }
        guard let object else { throw LocalModelError.engine(String(cString: message)) }
        return object
    }
}

nonisolated struct TinyASREvent: Decodable {
    struct Word: Decodable {
        let text: String
        /// Written without a space before it, as in Chinese or Khmer.
        let join: Bool?
    }

    let type: String
    let words: [Word]?
    let open: [Word]?
    let tail: [Word]?
    /// Probability that the speaker finished the sentence.
    let p: Double?
}

/// Collects recognizer events of one audio source into finished sentences and the text still in progress.
nonisolated struct LocalTranscript {
    private var committed = ""
    private var partial: [TinyASREvent.Word] = []

    var interim: String { Self.append(partial, to: committed) }

    /// Returns the text that became final, once its sentence has ended.
    mutating func apply(_ events: [TinyASREvent]) -> String? {
        var sentenceEnded = false
        for event in events {
            switch event.type {
            case "commit":
                committed = Self.append(event.words ?? [], to: committed)
                partial = []
            case "partial":
                partial = (event.open ?? []) + (event.tail ?? [])
            case "eou":
                sentenceEnded = (event.p ?? 0) > 0.5
            default:
                break
            }
        }
        guard let last = committed.last, sentenceEnded || ".?!。？！".contains(last) else { return nil }
        defer { committed = "" }
        return committed
    }

    private static func append(_ words: [TinyASREvent.Word], to text: String) -> String {
        words.reduce(into: text) { text, word in
            if !text.isEmpty, word.join != true { text += " " }
            text += word.text
        }
    }
}

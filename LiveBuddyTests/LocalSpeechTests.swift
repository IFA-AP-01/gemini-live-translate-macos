import Foundation
import Testing
@testable import LiveBuddy

@MainActor
struct LocalSpeechTests {
    private func events(_ json: String) throws -> [TinyASREvent] {
        try JSONDecoder().decode([TinyASREvent].self, from: Data(json.utf8))
    }

    @Test func eachLanguageBelongsToOnePack() {
        let codes = LocalSpeechPack.languages.map(\.id)
        #expect(Set(codes).count == codes.count)
        #expect(LocalSpeechPack.pack(for: "vi")?.id == "vi")
        #expect(LocalSpeechPack.pack(for: "en")?.id == "en-es-it-pt")
        #expect(LocalSpeechPack.pack(for: "xx") == nil)
    }

    @Test func partialTextStaysInterimUntilTheSentenceEnds() throws {
        var transcript = LocalTranscript()
        #expect(transcript.apply(try events(#"[{"type":"partial","open":[{"text":"Hello"}],"tail":[{"text":"wor"}]}]"#)) == nil)
        #expect(transcript.interim == "Hello wor")
        #expect(transcript.apply(try events(#"[{"type":"commit","words":[{"text":"Hello"}]}]"#)) == nil)
        #expect(transcript.interim == "Hello")
        #expect(transcript.apply(try events(#"[{"type":"commit","words":[{"text":"world."}]},{"type":"partial","open":[],"tail":[{"text":"Next"}]}]"#)) == "Hello world.")
        #expect(transcript.interim == "Next")
    }

    @Test func endOfTurnFinishesASentenceWithoutPunctuation() throws {
        var transcript = LocalTranscript()
        #expect(transcript.apply(try events(#"[{"type":"commit","words":[{"text":"okay"}]},{"type":"eou","at":1.0,"p":0.2}]"#)) == nil)
        #expect(transcript.apply(try events(#"[{"type":"eou","at":2.0,"p":0.9}]"#)) == "okay")
        #expect(transcript.interim.isEmpty)
    }

    @Test func joinedWordsHaveNoSpaceBetweenThem() throws {
        var transcript = LocalTranscript()
        #expect(transcript.apply(try events(#"[{"type":"commit","words":[{"text":"你"},{"text":"好。","join":true}]}]"#)) == "你好。")
    }

    @Test func gunzipReadsBothHeaderForms() throws {
        let plain = try #require(Data(base64Encoded: "H4sIAAAAAAACA8tIzcnJVyjPL8pJAQCFEUoNCwAAAA=="))
        #expect(try LocalModelStore.gunzip(plain) == Data("hello world".utf8))
        let named = plain.prefix(3) + [8] + plain[4..<10] + Data("a.tzf\0".utf8) + plain.dropFirst(10)
        #expect(try LocalModelStore.gunzip(named) == Data("hello world".utf8))
        #expect(throws: (any Error).self) { try LocalModelStore.gunzip(Data("<html>not a model file</html>".utf8)) }
    }

    @Test func tinyASRNeverTranslatesAndKeepsTheGeminiModel() throws {
        var settings = AppSettings()
        settings.activeProvider = .tinyASR
        settings.localLanguageCode = "ja"
        let decoded = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(settings))
        #expect(decoded == settings)
        #expect(!decoded.translates)
        #expect(decoded.model == .liveTranslate35)
        #expect(settings.requiresSessionRestart(comparedTo: AppSettings()))
    }

    @Test func missingModelIsReportedAsNotInstalled() {
        let store = LocalModelStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        #expect(!store.isInstalled(languageCode: "vi"))
        #expect(throws: LocalModelError.self) {
            _ = try TinyASRRecognizer(modelURL: store.vadURL, vadURL: store.vadURL, language: "vi")
        }
    }
}

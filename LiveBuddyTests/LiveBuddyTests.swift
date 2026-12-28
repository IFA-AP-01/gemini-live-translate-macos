import Foundation
import Testing
@testable import LiveBuddy

@MainActor
struct LiveBuddyTests {
    @Test func settingsFromOlderVersionKeepTheirValues() throws {
        let json = """
        {"activeProvider":"gemini","apiKey":"test-key","targetLanguageCode":"th","userPrompt":"p","audioSource":"microphone",
         "backgroundOpacity":0.5,"echoTargetLanguage":false,"audioPlayerVolume":0.3,"audioPlayerMuted":true,
         "subtitleFontSize":20,"subtitleFontName":"Georgia","subtitleIsBold":false,"subtitleIsItalic":true,
         "subtitleIsUnderline":true,"subtitleColor":{"red":1,"green":1,"blue":0,"alpha":1}}
        """
        let settings = try JSONDecoder().decode(AppSettings.self, from: Data(json.utf8))
        #expect(settings.apiKey == "test-key")
        #expect(settings.targetLanguageCode == "th")
        #expect(settings.audioSource == .microphone)
        #expect(settings.subtitleFontName == .georgia)
        #expect(settings.subtitleColor == .yellow)
        #expect(settings.audioPlayerMuted)
        #expect(settings.model == .liveTranslate35)
    }

    @Test func unknownModelDoesNotLoseTheOtherSettings() throws {
        let json = #"{"apiKey":"test-key","model":"gemini-9-live"}"#
        let settings = try JSONDecoder().decode(AppSettings.self, from: Data(json.utf8))
        #expect(settings.apiKey == "test-key")
        #expect(settings.model == .liveTranslate35)
    }

    @Test func settingsRoundTrip() throws {
        var settings = AppSettings()
        settings.model = .transcribeLive1
        settings.selectedMicrophoneDeviceUID = "mic"
        settings.subtitleScreenFrame = SubtitleScreenFrame(x: 1, y: 2, width: 3, height: 4)
        settings.subtitleIsUnderline = true
        settings.audioPlayerVolume = 0.2
        let decoded = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(settings))
        #expect(decoded == settings)
    }

    @Test func transcribeSetupHasNoAudioOutputOrTranslation() throws {
        let setup = GeminiModel.transcribeLive1.setup(for: AppSettings())
        #expect(setup["model"] as? String == "models/gemini-transcribe-live-1")
        let generation = try #require(setup["generationConfig"] as? [String: Any])
        #expect(generation["responseModalities"] as? [String] == ["TEXT"])
        #expect(generation["translationConfig"] == nil)
        #expect(setup["outputAudioTranscription"] == nil)
        #expect(setup["systemInstruction"] == nil)
        #expect(JSONSerialization.isValidJSONObject(setup))
    }

    @Test(arguments: [("vi", "vi"), ("zh", "zh-Hans"), ("pt", "pt-BR"), ("tl", "fil")])
    func gemini4UsesItsOwnLanguageCodes(code: String, expected: String) throws {
        var settings = AppSettings()
        settings.targetLanguageCode = code
        let setup = GeminiModel.liveTranslate4.setup(for: settings)
        let generation = try #require(setup["generationConfig"] as? [String: Any])
        let translation = try #require(generation["translationConfig"] as? [String: Any])
        #expect(translation["targetLanguageCode"] as? String == expected)
        #expect(setup["contextWindowCompression"] == nil)
        #expect(JSONSerialization.isValidJSONObject(setup))
    }

    @Test func gemini35KeepsItsLanguageCodesAndCompression() throws {
        #expect(GeminiModel.liveTranslate35.languageCode(for: "zh") == "zh")
        let setup = GeminiModel.liveTranslate35.setup(for: AppSettings())
        let compression = try #require(setup["contextWindowCompression"] as? [String: Any])
        #expect(compression["triggerTokens"] as? String == "8000")
        #expect(setup["outputAudioTranscription"] != nil)
    }

    @Test func gemini4RejectsUnsupportedLanguages() {
        #expect(!GeminiModel.liveTranslate4.supports(languageCode: "bs"))
        #expect(GeminiModel.liveTranslate35.supports(languageCode: "bs"))
    }
}

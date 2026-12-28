import Foundation

enum GeminiModel: String, CaseIterable, Codable, Identifiable {
    case liveTranslate4 = "gemini-4-live-translate"
    case liveTranslate35 = "gemini-3.5-live-translate-preview"
    case transcribeLive1 = "gemini-transcribe-live-1"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .liveTranslate4: "Gemini 4 Live Translate"
        case .liveTranslate35: "Gemini 3.5 Live Translate (Preview)"
        case .transcribeLive1: "Gemini Transcribe Live 1"
        }
    }

    var summary: String {
        switch self {
        case .liveTranslate4: "Translates speech into captions and spoken audio."
        case .liveTranslate35: "Previous generation. Translates speech into captions and spoken audio."
        case .transcribeLive1: "Captions in the original language only. No translation and no spoken audio."
        }
    }

    var translates: Bool { self != .transcribeLive1 }

    /// Live transcription sessions end after 10 minutes without a GoAway notice, so they are renewed earlier.
    var renewalInterval: Duration? {
        self == .transcribeLive1 ? .seconds(570) : nil
    }

    /// The language code this model expects, or nil when it cannot translate into that language.
    func languageCode(for code: String) -> String? {
        guard self == .liveTranslate4 else { return code }
        switch code {
        case "zh": return "zh-Hans"
        case "pt": return "pt-BR"
        case "tl": return "fil"
        default: return Self.liveTranslate4Languages.contains(code) ? code : nil
        }
    }

    func supports(languageCode code: String) -> Bool {
        languageCode(for: code) != nil
    }

    func setup(for settings: AppSettings) -> [String: Any] {
        var setup: [String: Any] = ["model": "models/\(rawValue)"]

        guard translates else {
            setup["generationConfig"] = ["responseModalities": ["TEXT"]]
            setup["inputAudioTranscription"] = ["languageCodes": [String]()]
            return setup
        }

        setup["generationConfig"] = [
            "responseModalities": ["AUDIO"],
            "translationConfig": [
                "targetLanguageCode": languageCode(for: settings.targetLanguageCode) ?? settings.targetLanguageCode,
                "echoTargetLanguage": settings.echoTargetLanguage
            ] as [String: Any]
        ] as [String: Any]
        setup["inputAudioTranscription"] = [String: Any]()
        setup["outputAudioTranscription"] = [String: Any]()

        if self == .liveTranslate35 {
            setup["contextWindowCompression"] = [
                "triggerTokens": "8000",
                "slidingWindow": ["targetTokens": "4000"]
            ] as [String: Any]
        }

        let instruction = settings.userPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        if !instruction.isEmpty {
            setup["systemInstruction"] = ["parts": [["text": instruction]]]
        }
        return setup
    }

    private static let liveTranslate4Languages: Set<String> = [
        "af", "sq", "am", "ar", "hy", "az", "eu", "be", "bn", "bg", "my", "ca", "hr", "cs", "da", "nl", "en", "et",
        "fi", "fr", "gl", "ka", "de", "el", "gu", "ha", "he", "hi", "hu", "is", "id", "it", "ja", "jv", "kn", "kk",
        "km", "ko", "lo", "lv", "lt", "mk", "ms", "ml", "mr", "mn", "ne", "no", "fa", "pl", "pa", "ro", "ru", "sr",
        "sd", "si", "sk", "sl", "es", "su", "sw", "sv", "ta", "te", "th", "tr", "uk", "ur", "uz", "vi", "zu"
    ]
}

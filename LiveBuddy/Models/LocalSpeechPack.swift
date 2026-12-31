import Foundation

/// A downloadable TinyASR model. One pack covers one or more spoken languages.
nonisolated struct LocalSpeechPack: Identifiable, Hashable, Sendable {
    let id: String
    let downloadSize: Int64
    let languages: [TranslationLanguage]

    var fileName: String { "\(id).tzf" }
    var remoteURL: URL { Self.remoteURL(for: fileName) }

    private init(_ id: String, _ downloadSize: Int64, _ languages: KeyValuePairs<String, String>) {
        self.id = id
        self.downloadSize = downloadSize
        self.languages = languages.map { TranslationLanguage(id: $0.key, name: $0.value) }
    }

    /// Voice activity detection, shared by every pack.
    static let vadFileName = "silero_vad.onnx"
    static let vadDownloadSize: Int64 = 1_936_861

    /// The library built by scripts/build-tinyasr.sh must be able to read the files of this revision.
    static let revision = "0b8ad96c026b90e3d47e20fa2b3d7b0c87a68239"

    static func remoteURL(for fileName: String) -> URL {
        URL(string: "https://huggingface.co/TelegramMessenger/TinyASR/resolve/\(revision)/models/\(fileName).gz")!
    }

    static func pack(for languageCode: String) -> LocalSpeechPack? {
        all.first { $0.languages.contains { $0.id == languageCode } }
    }

    static let languages = all.flatMap(\.languages).sorted { $0.name < $1.name }

    static let all: [LocalSpeechPack] = [
        .init("en-es-it-pt", 32_201_841, ["en": "English", "es": "Spanish", "it": "Italian", "pt": "Portuguese"]),
        .init("vi", 36_794_068, ["vi": "Vietnamese"]),
        .init("zh", 37_248_441, ["zh-Hans": "Chinese (Simplified)", "zh-Hant": "Chinese (Traditional)"]),
        .init("yue", 39_728_127, ["yue": "Cantonese"]),
        .init("ja", 38_764_152, ["ja": "Japanese"]),
        .init("ko", 37_771_646, ["ko": "Korean"]),
        .init("fr-de", 32_274_593, ["fr": "French", "de": "German"]),
        .init("en-ru-uk", 33_400_935, ["ru": "Russian", "uk": "Ukrainian"]),
        .init("th-lo", 36_804_890, ["th": "Thai", "lo": "Lao"]),
        .init("id-ms", 31_307_751, ["id": "Indonesian", "ms": "Malay"]),
        .init("en-km", 30_127_841, ["km": "Khmer"]),
        .init("my", 35_838_550, ["my": "Myanmar"]),
        .init("hi-mr-ur", 31_845_599, ["hi": "Hindi", "mr": "Marathi", "ur": "Urdu"]),
        .init("bn", 35_834_382, ["bn": "Bengali"]),
        .init("gu-bn-pa-si-or-as", 38_290_793, [
            "gu": "Gujarati", "pa": "Punjabi", "si": "Sinhala", "or": "Odia", "as": "Assamese"
        ]),
        .init("ta-te-kn-ml", 38_749_394, ["ta": "Tamil", "te": "Telugu", "kn": "Kannada", "ml": "Malayalam"]),
        .init("ar", 31_288_207, ["ar": "Arabic"]),
        .init("fa", 35_815_700, ["fa": "Persian"]),
        .init("he", 37_799_563, ["he": "Hebrew"]),
        .init("tr-az", 31_313_514, ["tr": "Turkish", "az": "Azerbaijani"]),
        .init("ku", 36_787_172, ["ku-Kurmanji": "Kurdish (Kurmanji)", "ku-Sorani": "Kurdish (Sorani)"]),
        .init("nl-sv-no-da-is-af", 38_278_216, [
            "nl": "Dutch", "sv": "Swedish", "no-Bokmål": "Norwegian (Bokmål)", "no-Nynorsk": "Norwegian (Nynorsk)",
            "da": "Danish", "is": "Icelandic", "af": "Afrikaans"
        ]),
        .init("pl-cs-sk", 31_813_790, ["pl": "Polish", "cs": "Czech", "sk": "Slovak"]),
        .init("hu-fi-et", 37_774_766, ["hu": "Hungarian", "fi": "Finnish", "et": "Estonian"]),
        .init("ro-sq", 36_809_390, ["ro": "Romanian", "sq": "Albanian"]),
        .init("el", 35_845_004, ["el": "Greek"]),
        .init("bg-sr-hr-bs-sl-mk", 36_792_926, [
            "bg": "Bulgarian", "sr": "Serbian", "hr": "Croatian", "bs": "Bosnian", "sl": "Slovenian", "mk": "Macedonian"
        ]),
        .init("lt-lv", 36_807_639, ["lt": "Lithuanian", "lv": "Latvian"]),
        .init("be", 36_771_925, ["be": "Belarusian"]),
        .init("ka-hy", 36_813_389, ["ka": "Georgian", "hy": "Armenian"]),
        .init("kk-ky", 37_766_871, ["kk": "Kazakh", "ky": "Kyrgyz"]),
        .init("uz", 34_192_850, ["uz-Latn": "Uzbek (Latin)", "uz-Cyrl": "Uzbek (Cyrillic)"]),
        .init("tg", 36_742_404, ["tg": "Tajik"]),
        .init("tk", 36_778_359, ["tk": "Turkmen"]),
        .init("tt-ba", 37_754_690, ["tt": "Tatar", "ba": "Bashkir"]),
        .init("mn", 36_715_471, ["mn": "Mongolian"]),
        .init("am", 36_730_123, ["am": "Amharic"])
    ]
}

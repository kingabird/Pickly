import Foundation

enum TranslationEngine: String, CaseIterable {
    case apple, deepL
    var title: String { self == .apple ? "Apple 系统翻译" : "DeepL" }
}

enum TranslationTarget: String, CaseIterable {
    case chinese = "zh-Hans", traditionalChinese = "zh-Hant", english = "en", japanese = "ja", korean = "ko"
    case french = "fr", german = "de", spanish = "es"

    var title: String {
        switch self {
        case .chinese: "简体中文"
        case .traditionalChinese: "繁体中文"
        case .english: "英语"
        case .japanese: "日语"
        case .korean: "韩语"
        case .french: "法语"
        case .german: "德语"
        case .spanish: "西班牙语"
        }
    }

    var language: Locale.Language { Locale.Language(identifier: rawValue) }
    var deepLCode: String { self == .english ? "EN-US" : rawValue.uppercased() }
}

struct TranslationOptions {
    static let engineKey = "translation.engine"
    static let targetKey = "translation.target"
    let engine: TranslationEngine
    // A missing preference means automatic. Previously saved language codes stay fixed.
    let target: TranslationTarget?

    func resolvedTarget(for source: Locale.Language?) -> TranslationTarget {
        target ?? (source?.languageCode?.identifier == "zh" ? .english : .chinese)
    }

    init(defaults: UserDefaults = .standard) {
        engine = TranslationEngine(rawValue: defaults.string(forKey: Self.engineKey) ?? "") ?? .apple
        target = TranslationTarget(rawValue: defaults.string(forKey: Self.targetKey) ?? "")
    }
}

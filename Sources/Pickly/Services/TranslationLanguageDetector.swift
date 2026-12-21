import Foundation
import NaturalLanguage

enum TranslationLanguageDetector {
    // Standalone, title-cased UI commands. Never replace words within prose.
    static let menuCommands = [
        "Copy": "复制", "Cut": "剪切", "Paste": "粘贴", "Delete": "删除",
        "Undo": "撤销", "Redo": "重做", "Open": "打开", "Close": "关闭",
        "Save": "保存", "Cancel": "取消", "Quit": "退出", "Edit": "编辑",
        "Find": "查找", "Replace": "替换", "Select All": "全选", "Save As": "另存为"
    ]

    static func detect(_ sample: String) async -> Locale.Language? {
        let text = String(sample.prefix(4096))
        if menuCommands[text] != nil { return Locale.Language(identifier: "en") }
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(text)
        let language = recognizer.dominantLanguage

        // Very short English commands often rank behind another language by
        // a small margin. Keep confident results and non-ASCII text untouched.
        let token = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if (2...24).contains(token.utf8.count),
           token.allSatisfy({ $0.isASCII && $0.isLetter }) {
            let scores = recognizer.languageHypotheses(withMaximum: 5)
            if (scores.values.max() ?? 0) < 0.5, scores[.english, default: 0] >= 0.05 {
                return Locale.Language(identifier: "en")
            }
        }

        // Product names can outweigh the Chinese sentence around them. Compare
        // Han characters with whole Latin words, only for these two scripts.
        var han = ""
        var words = 0
        var inWord = false
        for scalar in text.unicodeScalars {
            if scalar.properties.isIdeographic {
                han.unicodeScalars.append(scalar)
                inWord = false
            } else if CharacterSet.letters.contains(scalar) {
                guard scalar.isASCII else { return locale(for: language) }
                if !inWord { words += 1 }
                inWord = true
            } else {
                inWord = false
            }
        }
        if words > 0, han.count > words {
            recognizer.reset()
            recognizer.processString(han)
            return Locale.Language(identifier: recognizer.dominantLanguage == .traditionalChinese ? "zh-Hant" : "zh-Hans")
        }
        return locale(for: language)
    }

    private static func locale(for language: NLLanguage?) -> Locale.Language? {
        guard let language, language != .undetermined else { return nil }
        return Locale.Language(identifier: language.rawValue)
    }
}

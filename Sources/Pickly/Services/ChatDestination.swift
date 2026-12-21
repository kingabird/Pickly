import AppKit
import Carbon.HIToolbox

enum ChatDestination: String, CaseIterable {
    case chatGPT = "ChatGPT"
    case paseo = "Paseo"
    case orca = "Orca"
    case hermes = "Hermes"

    var bundleIDs: [String] {
        switch self {
        case .paseo: ["sh.paseo.desktop"]
        case .orca: ["com.stablyai.orca"]
        case .hermes: ["com.nousresearch.hermes", "com.nousresearch.hermes-bundled", "com.nousresearch.hermes-light"]
        case .chatGPT: ["com.openai.codex", "com.openai.chat"]
        }
    }

    var newChatShortcut: (key: Int, modifiers: CGEventFlags) {
        switch self {
        case .paseo: (kVK_ANSI_A, .maskShift)
        case .orca: (kVK_ANSI_T, .maskAlternate)
        case .hermes: (kVK_ANSI_T, [])
        case .chatGPT: (kVK_ANSI_N, [])
        }
    }

    @MainActor var applicationURL: URL? {
        let names = self == .hermes ? ["Hermes.app", "Hermes Light.app", "Hermes Agent.app"] : ["\(rawValue).app"]
        // Prefer a running client. The similarly named Hermes installer has a separate ID.
        for id in bundleIDs {
            if let url = NSRunningApplication.runningApplications(withBundleIdentifier: id)
                .compactMap(\.bundleURL).first(where: { names.contains($0.lastPathComponent) }) { return url }
        }
        for id in bundleIDs {
            // Orca Agents shares the main app's bundle identifier.
            let urls = NSWorkspace.shared.urlsForApplications(withBundleIdentifier: id)
            if let url = urls.first(where: { names.contains($0.lastPathComponent) }) {
                return url
            }
        }
        return nil
    }

    func pasteText(_ text: String) -> String {
        // Hermes trims the clipboard before removing terminal bracketed-paste markers.
        // Protect the separator between drafts and leading/trailing whitespace.
        guard self == .hermes, text.first?.isWhitespace == true || text.last?.isWhitespace == true else { return text }
        return "\u{1B}[200~" + text + "\u{1B}[201~"
    }

    func matchesComposer(label: String, classes: [String], ancestors: [String]) -> Bool {
        switch self {
        case .paseo:
            let name = label.lowercased()
            return (name.contains("agent") && (name.contains("消息") || name.contains("message")))
                || name.contains("描述任务") || name.contains("describe a task")
        case .orca:
            return classes.contains("ProseMirror") && ancestors.contains("native-chat-appearance")
        case .hermes:
            return ["给 Hermes 发消息", "Message Hermes", "消息", "Message"].contains(label)
                || (classes.contains("min-h-(--composer-input-min-height)")
                    && classes.contains("max-h-(--composer-input-max-height)"))
        case .chatGPT:
            return classes.contains("ProseMirror") && ancestors.contains {
                $0.hasPrefix("ComposerLayoutBody") || $0.hasPrefix("composer-")
            }
        }
    }
}

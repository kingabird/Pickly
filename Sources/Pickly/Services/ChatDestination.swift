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

    // A stale Launch Services registration, a helper sharing the same ID, or
    // the Hermes installer must not surface as a usable chat application.
    func matchesInstalledApp(at url: URL) -> Bool {
        let names = self == .hermes ? ["Hermes.app", "Hermes Light.app", "Hermes Agent.app"] : ["\(rawValue).app"]
        guard url.isFileURL, names.contains(url.lastPathComponent),
              !url.pathComponents.contains(where: { $0 == ".Trash" || $0 == ".Trashes" }),
              let app = Bundle(url: url), let id = app.bundleIdentifier, bundleIDs.contains(id),
              let executable = app.executableURL else { return false }
        return FileManager.default.isExecutableFile(atPath: executable.path)
    }

    @MainActor var applicationURL: URL? {
        for id in bundleIDs {
            let running = NSRunningApplication.runningApplications(withBundleIdentifier: id)
            if let url = running.compactMap(\.bundleURL).first(where: matchesInstalledApp) { return url }
        }
        for id in bundleIDs {
            let urls = NSWorkspace.shared.urlsForApplications(withBundleIdentifier: id)
            if let url = urls.first(where: matchesInstalledApp) { return url }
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
            return ["给智能体发消息", "给智能体发消息…", "给智能体发消息..."].contains(name)
                || (name.contains("agent") && (name.contains("消息") || name.contains("message")))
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

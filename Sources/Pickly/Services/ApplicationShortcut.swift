import AppKit

@MainActor
enum ApplicationShortcut {
    static func command(_ key: Int, modifiers: CGEventFlags = [], to app: NSRunningApplication) -> Bool {
        guard app.isActive, !Task.isCancelled, AccessibilitySelectionReader.canRead(in: app),
              let down = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(key), keyDown: true),
              let up = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(key), keyDown: false) else { return false }
        for event in [down, up] {
            event.flags = modifiers.union(.maskCommand)
            event.postToPid(app.processIdentifier)
        }
        return true
    }
}

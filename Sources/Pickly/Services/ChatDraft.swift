import AppKit
import Carbon.HIToolbox
@preconcurrency import ApplicationServices

@MainActor
enum ChatDraft {
    static func add(_ context: SelectedTextContext, to destination: ChatDestination, newChat: Bool) async {
        guard let source = NSWorkspace.shared.frontmostApplication else { return }
        let text = await context.paragraphs?.restore(context.sourceText) ?? context.sourceText
        guard !Task.isCancelled, source == NSWorkspace.shared.frontmostApplication,
              AccessibilitySelectionReader.canRead(in: source) else { return }
        guard let url = destination.applicationURL,
              let app = try? await NSWorkspace.shared.openApplication(at: url, configuration: .init()),
              app.bundleURL == url, let id = app.bundleIdentifier, destination.bundleIDs.contains(id) else {
            offerCopy(text, message: "无法打开 \(destination.rawValue)")
            return
        }
        guard !Task.isCancelled else { return }
        guard ControlPermission.canControl(id) else {
            offerCopy(text, message: "请在「\(ControlSettings.current.pane)」中允许 Pickly 控制 \(destination.rawValue)",
                      showSettings: true)
            return
        }
        let result = await fill(text, in: app, for: destination, newChat: newChat)
        guard !Task.isCancelled, app.isActive else { return }
        switch result {
        case .inserted: return
        case .noNewChat: offerCopy(text, message: "未能确认 \(destination.rawValue) 已新建对话，未粘贴选文")
        case .unconfirmed: offerCopy(text, message: "未能确认选文已添加到 \(destination.rawValue) 的输入框")
        }
    }

    private enum Result { case inserted, noNewChat, unconfirmed }

    private static func fill(_ text: String, in app: NSRunningApplication, for destination: ChatDestination,
                             newChat: Bool) async -> Result {
        let target = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(target, 0.2)
        var activated = false
        var previous: ComposerSnapshot?
        for delay in [50, 100, 200, 350, 500, 800, 1200] {
            do { try await Task.sleep(for: .milliseconds(delay)) } catch { return .unconfirmed }
            guard AccessibilitySelectionReader.canRead(in: app) else { return .unconfirmed }
            guard app.isActive else {
                if activated { return .unconfirmed }
                continue
            }
            activated = true
            guard let field = composer(in: target, for: destination) else { continue }
            if newChat {
                guard let previous else {
                    previous = ComposerSnapshot(field: field, tabs: chatTabs(in: target, for: destination))
                    let shortcut = destination.newChatShortcut
                    guard ApplicationShortcut.command(shortcut.key, modifiers: shortcut.modifiers, to: app)
                    else { return .noNewChat }
                    continue
                }
                guard previous.accepts(field, draft: draft(in: field), tabs: chatTabs(in: target, for: destination),
                                       focused: element(target, kAXFocusedUIElementAttribute) == field)
                else { continue }
            }
            return await insert(text, in: field, target: target, app: app, destination: destination, requireEmpty: newChat)
                ? .inserted : .unconfirmed
        }
        return newChat ? .noNewChat : .unconfirmed
    }

    // Orca and Hermes can reuse a single AX editor across chat tabs.
    struct ComposerSnapshot {
        let field: AXUIElement
        let tabs: ChatTabs?

        func accepts(_ candidate: AXUIElement, draft: String?, tabs current: ChatTabs?, focused: Bool) -> Bool {
            guard draft == "" else { return false }
            if field != candidate { return true }
            guard focused, let tabs, let current else { return false }
            // Hermes deliberately fronts an untouched blank session instead of creating a duplicate.
            if current.blankSession && current.selected.count == 1 { return true }
            return current.tabs.count > tabs.tabs.count && current.selected.contains { !tabs.tabs.contains($0) }
        }
    }

    struct ChatTabs {
        var tabs: [AXUIElement] = []
        var selected: [AXUIElement] = []
        var blankSession = false
    }

    private static func chatTabs(in app: AXUIElement, for destination: ChatDestination) -> ChatTabs? {
        guard destination == .orca || destination == .hermes,
              let window = element(app, kAXFocusedWindowAttribute) else { return nil }
        var stack = [window]
        var result = ChatTabs()
        let deadline = ContinuousClock.now + .milliseconds(250)
        while let item = stack.popLast() {
            guard ContinuousClock.now < deadline else { return nil }
            switch attribute(item, kAXRoleAttribute) as? String {
            case kAXRadioButtonRole where destination == .hermes:
                guard classes(item).contains("group/tab") else { continue }
                result.tabs.append(item)
                if attribute(item, kAXSelectedAttribute) as? Bool == true {
                    result.selected.append(item)
                    let name = attribute(item, kAXDescriptionAttribute) as? String ?? ""
                    result.blankSession = ["New session", "New chat", "新会话", "新对话"].contains(name)
                }
            case kAXButtonRole where destination == .orca:
                let style = classes(item)
                guard style.contains("h-pill") else { continue }
                result.tabs.append(item)
                if style.contains("bg-pill-active-bg") { result.selected.append(item) }
            case kAXGroupRole, kAXWindowRole, kAXScrollAreaRole, "AXWebArea", kAXSplitGroupRole, kAXTabGroupRole:
                stack += children(item)
            default: break
            }
        }
        return result
    }

    static func addition(_ text: String, after draft: String) -> String {
        guard !draft.isEmpty, draft.last?.isNewline != true, text.first?.isNewline != true else { return text }
        return "\n" + text
    }

    private static func insert(_ text: String, in field: AXUIElement, target: AXUIElement,
                               app: NSRunningApplication, destination: ChatDestination, requireEmpty: Bool) async -> Bool {
        guard app.isActive, !Task.isCancelled else { return false }
        if element(target, kAXFocusedUIElementAttribute) != field {
            guard AXUIElementSetAttributeValue(field, kAXFocusedAttribute as CFString, kCFBooleanTrue) == .success
            else { return false }
            try? await Task.sleep(for: .milliseconds(80))
        }
        func focused() -> Bool {
            !Task.isCancelled && app.isActive && AccessibilitySelectionReader.canRead(in: app)
                && element(target, kAXFocusedUIElementAttribute) == field
                && !AccessibilitySelectionReader().isSecure(field)
        }
        guard focused(), let before = draft(in: field), !requireEmpty || before.isEmpty else { return false }
        // Collapse any selection at the end. Never replace an existing draft.
        var end = CFRange(location: before.utf16.count, length: 0)
        guard let range = AXValueCreate(.cfRange, &end),
              AXUIElementSetAttributeValue(field, kAXSelectedTextRangeAttribute as CFString, range) == .success
        else { return false }
        try? await Task.sleep(for: .milliseconds(40))
        func caret() -> CFRange? {
            guard focused(), let current = draft(in: field), current.utf16.elementsEqual(before.utf16),
                  let raw = attribute(field, kAXSelectedTextRangeAttribute),
                  CFGetTypeID(raw) == AXValueGetTypeID() else { return nil }
            var selection = CFRange()
            guard AXValueGetValue(unsafeDowncast(raw, to: AXValue.self), .cfRange, &selection),
                  selection.length == 0, selection.location >= 0 else { return nil }
            return selection
        }
        guard let initial = caret() else { return false }
        if initial.location != end.location {
            // Some rich editors omit paragraph breaks from their AX offsets.
            guard before.contains(where: \.isNewline), focused(),
                  ApplicationShortcut.command(kVK_DownArrow, to: app) else { return false }
            try? await Task.sleep(for: .milliseconds(70))
        }
        func readyToPaste() -> Bool {
            guard let current = caret() else { return false }
            return isAtEnd(current, of: before,
                           characterCount: attribute(field, kAXNumberOfCharactersAttribute) as? Int)
        }
        guard readyToPaste() else { return false }
        let content = addition(text, after: before)
        return await paste(destination.pasteText(content), on: .general, perform: {
            let count = NSPasteboard.general.changeCount
            guard readyToPaste(), NSPasteboard.general.changeCount == count else { return false }
            return ApplicationShortcut.command(kVK_ANSI_V, to: app)
        }, didInsert: {
            guard focused(), let after = draft(in: field), after != before else { return false }
            return matchesDraft(after, expected: before + content)
        })
    }

    static func isAtEnd(_ selection: CFRange, of draft: String, characterCount: @autoclosure () -> Int?) -> Bool {
        guard selection.length == 0, selection.location >= 0 else { return false }
        let length = draft.utf16.count
        if selection.location == length { return true }
        // Accept a shorter offset only when the editor independently reports it
        // as the end, and the difference can be explained by paragraph breaks.
        guard selection.location < length, selection.location == characterCount() else { return false }
        let breaks = draft.utf16.count(where: { $0 == 10 || $0 == 13 })
        return length - selection.location <= breaks
    }

    static func matchesDraft(_ actual: String, expected: String) -> Bool {
        // Orca can expose indentation on the preceding side of a hard break.
        // Compare line contents without changing the text on the pasteboard.
        func lines(_ text: String) -> [String] {
            text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
                .map { $0.trimmingCharacters(in: .whitespaces) }
        }
        return actual == expected || lines(actual) == lines(expected)
    }

    static func paste(_ text: String, on board: NSPasteboard,
                      perform: () -> Bool, didInsert: () -> Bool) async -> Bool {
        guard !Task.isCancelled, ClipboardSnapshot.borrow(board) else { return false }
        defer { ClipboardSnapshot.release(board) }
        let original = board.changeCount
        guard let snapshot = ClipboardSnapshot.capture(board),
              board.changeCount == original else { return false }
        let item = NSPasteboardItem()
        guard item.setString(text, forType: .string),
              item.setData(Data(), forType: .init("org.nspasteboard.TransientType")) else { return false }
        board.clearContents()
        let written = board.writeObjects([item])
        let count = board.changeCount
        defer {
            ClipboardSnapshot.restore(snapshot, to: board, ifUnchangedSince: count)
        }
        guard written, perform() else { return false }
        // Once the paste event is queued, cancellation must not expose the original
        // clipboard to the receiver before it has had a chance to read our item.
        await Task { try? await Task.sleep(for: .milliseconds(80)) }.value
        if didInsert() { return true }
        for delay in [120, 200, 300] {
            try? await Task.sleep(for: .milliseconds(delay))
            if didInsert() { return true }
        }
        return false
    }

    private static func draft(in field: AXUIElement) -> String? {
        // Chromium includes generated placeholder text in AXValue for empty rich text editors.
        if let child = children(field).first,
           classes(child).contains(where: { $0 == "is-editor-empty" || $0 == "before:composer-placeholder" }) {
            return ""
        }
        let value = attribute(field, kAXValueAttribute) as? String
        // Hermes exposes its trailing contenteditable <br> even after a paste.
        if let value, value.hasSuffix("\n"), classes(field).contains("min-h-(--composer-input-min-height)") {
            return String(value.dropLast())
        }
        return value
    }

    private static func composer(in app: AXUIElement, for destination: ChatDestination) -> AXUIElement? {
        func matches(_ field: AXUIElement) -> Bool {
            guard attribute(field, kAXRoleAttribute) as? String == kAXTextAreaRole,
                  attribute(field, kAXEnabledAttribute) as? Bool == true,
                  !AccessibilitySelectionReader().isSecure(field) else { return false }
            var parent = field
            var ancestors: [String] = []
            for _ in 0..<6 {
                guard let next = element(parent, kAXParentAttribute) else { break }
                ancestors += classes(next)
                parent = next
            }
            return destination.matchesComposer(label: attribute(field, kAXDescriptionAttribute) as? String ?? "",
                                               classes: classes(field), ancestors: ancestors)
        }
        if let focused = element(app, kAXFocusedUIElementAttribute), matches(focused) { return focused }
        guard let window = element(app, kAXFocusedWindowAttribute) ?? element(app, kAXMainWindowAttribute)
        else { return nil }
        // Search only the active window. A split view needs an explicitly focused composer.
        var stack = [window]
        var candidate: AXUIElement?
        let deadline = ContinuousClock.now + .milliseconds(250)
        while let item = stack.popLast() {
            guard ContinuousClock.now < deadline else { return nil }
            switch attribute(item, kAXRoleAttribute) as? String {
            case kAXTextAreaRole where matches(item):
                guard candidate == nil else { return nil }
                candidate = item
            case kAXGroupRole, kAXWindowRole, kAXScrollAreaRole, "AXWebArea", kAXSplitGroupRole, kAXTabGroupRole:
                stack += children(item)
            default:
                break
            }
        }
        return candidate
    }

    private static func attribute(_ item: AXUIElement, _ key: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(item, key as CFString, &value) == .success else { return nil }
        return value
    }

    private static func element(_ item: AXUIElement, _ key: String) -> AXUIElement? {
        guard let value = attribute(item, key), CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return unsafeDowncast(value, to: AXUIElement.self)
    }

    private static func children(_ item: AXUIElement) -> [AXUIElement] {
        attribute(item, kAXChildrenAttribute) as? [AXUIElement] ?? []
    }

    private static func classes(_ item: AXUIElement) -> [String] {
        attribute(item, "AXDOMClassList") as? [String] ?? []
    }

    private static func offerCopy(_ text: String, message: String, showSettings: Bool = false) {
        let alert = NSAlert()
        alert.messageText = message
        alert.informativeText = "请检查对话输入框。如需手动粘贴，可复制选中文字。"
        alert.addButton(withTitle: "复制选文")
        if showSettings { alert.addButton(withTitle: ControlAccess.denied.settingsButtonTitle) }
        alert.addButton(withTitle: "取消")
        alert.window.level = .floating
        let choice = alert.runModal()
        if showSettings && choice == .alertSecondButtonReturn {
            ControlSettings.open()
        } else if choice == .alertFirstButtonReturn {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
        }
    }
}

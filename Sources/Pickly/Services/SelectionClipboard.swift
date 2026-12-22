import AppKit
import Carbon.HIToolbox
@preconcurrency import ApplicationServices

@MainActor
enum SelectionClipboard {
    @discardableResult
    static func copy(_ context: SelectedTextContext, to board: NSPasteboard = .general) -> Task<Void, Never> {
        let original = board.changeCount
        return Task {
            let text = await context.paragraphs?.restore(context.sourceText) ?? context.sourceText
            guard !Task.isCancelled, board.changeCount == original else { return }
            board.clearContents()
            if !board.setString(text, forType: .string) { NSSound.beep() }
        }
    }
}

extension SelectionProbe {
    func pasteTarget(for context: SelectedTextContext, in app: NSRunningApplication) -> PasteTarget? {
        guard !Task.isCancelled, app.isActive, AccessibilitySelectionReader.canRead(in: app) else { return nil }
        return PasteTarget.capture(for: context, in: app)
    }
}

struct PasteTarget: Sendable {
    private let app: NSRunningApplication
    private let field: AXUIElement
    private let context: SelectedTextContext
    private let range: NSRange?

    fileprivate static func capture(for context: SelectedTextContext, in app: NSRunningApplication) -> PasteTarget? {
        guard let field = focusedField(in: app), !Task.isCancelled else { return nil }
        if app.bundleIdentifier == SublimeSelectionReader.bundleID,
           attribute(field, kAXRoleAttribute) as? String == kAXWindowRole {
            // Sublime's compatibility reader can only identify the editor window.
            return PasteTarget(app: app, field: field, context: context, range: nil)
        }
        guard let range = editableRange(in: field, matching: context) else { return nil }
        return PasteTarget(app: app, field: field, context: context, range: range)
    }

    @MainActor func paste() -> Bool {
        guard !ClipboardSnapshot.isBorrowed(.general), AccessibilitySelectionReader.canRead(in: app),
              app.isActive, Self.focusedField(in: app) == field else { return false }
        if let range, Self.editableRange(in: field, matching: context) != range { return false }
        return ApplicationShortcut.command(kVK_ANSI_V, to: app)
    }

    private static func editableRange(in field: AXUIElement, matching context: SelectedTextContext) -> NSRange? {
        let role = attribute(field, kAXRoleAttribute) as? String
        guard role == kAXTextFieldRole || role == kAXTextAreaRole || role == kAXComboBoxRole,
              !AccessibilitySelectionReader().isSecure(field),
              attribute(field, kAXEnabledAttribute) as? Bool != false else { return nil }
        var writable: DarwinBoolean = false
        var selected = CFRange()
        guard AXUIElementIsAttributeSettable(field, kAXSelectedTextAttribute as CFString, &writable) == .success,
              writable.boolValue,
              let value = attribute(field, kAXSelectedTextRangeAttribute), CFGetTypeID(value) == AXValueGetTypeID(),
              AXValueGetValue(unsafeDowncast(value, to: AXValue.self), .cfRange, &selected),
              selected.location >= 0, selected.length > 0,
              AccessibilitySelectionReader().selection(in: field, at: context.anchorPoint)?.sourceText == context.sourceText
        else { return nil }
        return NSRange(location: selected.location, length: selected.length)
    }

    private static func focusedField(in app: NSRunningApplication) -> AXUIElement? {
        let root = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(root, 0.2)
        guard let value = attribute(root, kAXFocusedUIElementAttribute),
              CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return unsafeDowncast(value, to: AXUIElement.self)
    }

    private static func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return nil }
        return value
    }
}

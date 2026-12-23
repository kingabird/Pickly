import AppKit
@preconcurrency import ApplicationServices

/// Sublime Text exposes the window and Edit menu, but no accessible text view.
@MainActor
enum SublimeSelectionReader {
    static let preferenceKey = "sublimeClipboardEnabled"
    private static let editorData = NSPasteboard.PasteboardType("sublime-text-extra")
    private enum CopyState { case waiting, superseded }
    private static var pendingCopies: [NSPasteboard.Name: CopyState] = [:]
    private static let selectionTimeout: Duration = .milliseconds(500)
    nonisolated static let bundleID = "com.sublimetext.4"

    static func selection(in app: NSRunningApplication, at pointer: CGPoint?) async -> SelectedTextContext? {
        guard app.bundleIdentifier == bundleID, await waitForPreviousCopy(on: .general),
              UserDefaults.standard.object(forKey: preferenceKey) as? Bool != false,
              app.isActive, AccessibilitySelectionReader.canRead(in: app),
              let copy = await SelectionProbe.shared.copyMenuItem(in: app),
              UserDefaults.standard.object(forKey: preferenceKey) as? Bool != false,
              !Task.isCancelled, app.isActive, AccessibilitySelectionReader.canRead(in: app) else { return nil }
        let text = await temporaryCopy(on: .general) {
            guard app.isActive, AccessibilitySelectionReader.canRead(in: app), !Task.isCancelled else { return false }
            return AXUIElementPerformAction(copy, kAXPressAction as CFString) == .success
        }
        guard let text, app.isActive else { return nil }
        return SelectedTextContext.make(text: text, screenRect: .zero, anchorPoint: pointer ?? NSEvent.mouseLocation)
    }

    // A cancelled drag may still be restoring its board. Only the newest gesture
    // waits, then the caller rechecks focus and permission before issuing Copy.
    static func waitForPreviousCopy(
        on board: NSPasteboard, now: () -> ContinuousClock.Instant = { .now }
    ) async -> Bool {
        // A cancelled copy can still finish within the normal selection window.
        // Don't make a new gesture wait through the full cleanup timeout.
        let deadline = now() + selectionTimeout
        while ClipboardSnapshot.isBorrowed(board) {
            guard pendingCopies[board.name] != .superseded, now() < deadline else { return false }
            do { try await Task.sleep(for: .milliseconds(10)) } catch { return false }
        }
        return !Task.isCancelled
    }

    nonisolated static func isCopyTitle(_ title: String?) -> Bool {
        guard let title else { return false }
        return ["Copy", "拷贝", "复制", "拷貝", "複製"].contains(title)
    }

    // A user's own Copy in Sublime carries the same metadata as our menu action.
    static func userWillCopy(on board: NSPasteboard = .general) {
        if pendingCopies[board.name] != nil { pendingCopies[board.name] = .superseded }
    }

    static func temporaryCopy(
        on board: NSPasteboard, now: @escaping @MainActor () -> ContinuousClock.Instant = { .now },
        perform: () -> Bool
    ) async -> String? {
        guard !Task.isCancelled, ClipboardSnapshot.borrow(board) else { return nil }
        pendingCopies[board.name] = .waiting
        defer {
            pendingCopies[board.name] = nil
            ClipboardSnapshot.release(board)
        }
        let original = board.changeCount
        guard let saved = ClipboardSnapshot.capture(board, allowTransientText: true),
              board.changeCount == original, perform() else { return nil }

        // Cancellation suppresses the bar but can't recall an already dispatched AXPress.
        let selectionDeadline = now() + selectionTimeout
        // Bound cleanup independently of the clock used for selection freshness.
        let cleanupDeadline = ContinuousClock.now + .seconds(2)
        let result = await Task { @MainActor () -> String? in
            while pendingCopies[board.name] == .waiting {
                let count = board.changeCount
                // The editor may declare its formats before supplying the data.
                if count == original + 1 {
                    guard board.types?.contains(editorData) == true else { return nil }
                } else if count != original {
                    return nil
                }
                if count != original, let extra = board.data(forType: editorData),
                   let text = board.string(forType: .string) {
                    guard ClipboardSnapshot.restore(saved, to: board, ifUnchangedSince: count),
                          now() < selectionDeadline else { return nil }
                    // Sublime 4's v3 metadata flags an implicit copy of the current line.
                    if extra.starts(with: [3, 0, 0, 0, 1]) { return nil }
                    return text
                }
                guard ContinuousClock.now < cleanupDeadline else { return nil }
                try? await Task.sleep(for: .milliseconds(now() < selectionDeadline ? 5 : 40))
            }
            return nil
        }.value
        return Task.isCancelled ? nil : result
    }
}

extension SelectionProbe {
    fileprivate func copyMenuItem(in source: NSRunningApplication) -> sending AXUIElement? {
        func attribute(_ element: AXUIElement, _ key: String) -> CFTypeRef? {
            var value: CFTypeRef?
            guard AXUIElementCopyAttributeValue(element, key as CFString, &value) == .success else { return nil }
            return value
        }
        func children(_ element: AXUIElement) -> [AXUIElement] {
            attribute(element, kAXChildrenAttribute) as? [AXUIElement] ?? []
        }

        guard !Task.isCancelled, source.isActive, AccessibilitySelectionReader.canRead(in: source) else { return nil }
        let app = AXUIElementCreateApplication(source.processIdentifier)
        AXUIElementSetMessagingTimeout(app, 0.2)
        guard let focus = attribute(app, kAXFocusedUIElementAttribute),
              CFGetTypeID(focus) == AXUIElementGetTypeID(),
              attribute(unsafeDowncast(focus, to: AXUIElement.self), kAXRoleAttribute) as? String == kAXWindowRole,
              let bar = attribute(app, kAXMenuBarAttribute), CFGetTypeID(bar) == AXUIElementGetTypeID() else {
            return nil
        }
        for heading in children(unsafeDowncast(bar, to: AXUIElement.self)) {
            guard let menu = children(heading).first else { continue }
            for item in children(menu) {
                guard !Task.isCancelled else { return nil }
                guard SublimeSelectionReader.isCopyTitle(attribute(item, kAXTitleAttribute) as? String),
                      (attribute(item, kAXMenuItemCmdCharAttribute) as? String)?.lowercased() == "c",
                      attribute(item, kAXMenuItemCmdModifiersAttribute) as? Int == 0,
                      attribute(item, kAXEnabledAttribute) as? Bool == true else { continue }
                return item
            }
        }
        return nil
    }
}

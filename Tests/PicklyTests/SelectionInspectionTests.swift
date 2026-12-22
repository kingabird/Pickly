import AppKit
import Testing
@testable import Pickly

private final class DelayedSelectionReader: AccessibilitySelectionReading {
    @MainActor var count = 0

    var trusted = true
    var secure = false
    var blocked = false
    var emptyReads = 1
    var onRead: (@MainActor () -> Void)?
    var targetAllowed = true
    func isTrusted() -> Bool { trusted }
    var controlAccess: ControlAccess { trusted ? (targetAllowed ? .full : .limited) : .denied }
    func canControl(_ bundleID: String?) -> Bool { trusted && targetAllowed }
    func secureInputEnabled() -> Bool { secure }
    func requestTrust() {}

    @MainActor func currentSelection(at pointer: CGPoint?) async -> SelectionReadResult {
        count += 1
        onRead?()
        if blocked { return .blocked }
        guard count > emptyReads else { return .empty }
        return .selected(SelectedTextContext.make(text: "Ready", screenRect: .zero, anchorPoint: pointer)!)
    }
}

@MainActor
struct SelectionInspectionTests {
    @Test func firstDragCanActivateAnAllowedWindow() async {
        let reader = DelayedSelectionReader()
        reader.emptyReads = 0
        var front: NSRunningApplication?
        var shown: [CGPoint] = []
        let end = CGPoint(x: 120, y: 30)
        let monitor = SelectionMonitor(reader: reader, mouseLocation: { end },
            frontmostApp: { front }, allowsApp: { _ in front != nil },
            onSelection: { shown.append($0.anchorPoint); return .zero }, onDismiss: {})
        defer { monitor.interrupt() }

        // The old foreground app is unavailable when the mouse goes down.
        monitor.mouseDown(at: .zero)
        front = .current
        monitor.applicationChanged(to: front?.processIdentifier)
        monitor.mouseUp(at: end, clickCount: 1, shift: false)
        await monitor.pendingInspection?.value
        #expect(shown == [end])

        // The inverse transition must not inspect the excluded destination.
        monitor.mouseDown(at: .zero)
        front = nil
        monitor.applicationChanged(to: nil)
        monitor.mouseUp(at: end, clickCount: 1, shift: false)
        await monitor.pendingInspection?.value
        #expect(reader.count == 1)
    }

    @Test func reselectionDuringReadDropsTheOldResult() async {
        let reader = DelayedSelectionReader()
        reader.emptyReads = 0
        let last = CGPoint(x: 145, y: 50)
        var shown: [CGPoint] = []
        let monitor = SelectionMonitor(reader: reader, mouseLocation: { last }, frontmostApp: { nil },
            onSelection: { shown.append($0.anchorPoint); return .zero }, onDismiss: {})
        defer { monitor.interrupt() }
        reader.onRead = { [weak reader, weak monitor] in
            reader?.onRead = nil
            monitor?.mouseDown(at: .zero)
            monitor?.mouseUp(at: last, clickCount: 1, shift: false)
        }
        monitor.mouseDown(at: .zero)
        monitor.mouseUp(at: .zero, clickCount: 2, shift: false)
        await monitor.pendingInspection?.value
        await monitor.pendingInspection?.value
        #expect(reader.count == 2)
        #expect(shown == [last])
    }

    @Test func reselectionCancelsPendingPasteCheck() async throws {
        let reader = DelayedSelectionReader()
        reader.emptyReads = 0
        let last = CGPoint(x: 120, y: 60)
        var preparing = false
        var shown: [CGPoint] = []
        let monitor = SelectionMonitor(reader: reader, mouseLocation: { last }, frontmostApp: { nil },
            onSelection: { context in
                if context.anchorPoint == .zero {
                    preparing = true
                    try? await Task.sleep(for: .seconds(1))
                }
                guard !Task.isCancelled else { return nil }
                shown.append(context.anchorPoint)
                return .zero
            }, onDismiss: {})
        defer { monitor.interrupt() }
        monitor.mouseDown(at: .zero)
        monitor.mouseUp(at: .zero, clickCount: 2, shift: false)
        let old = try #require(monitor.pendingInspection)
        let deadline = ContinuousClock.now + .seconds(2)
        while !preparing && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(5))
        }
        try #require(preparing)
        monitor.mouseDown(at: .zero)
        monitor.mouseUp(at: last, clickCount: 1, shift: false)
        await old.value
        await monitor.pendingInspection?.value
        #expect(old.isCancelled)
        #expect(shown == [last])
    }

    @Test func revocationDuringReadDiscardsTheResult() async {
        let reader = DelayedSelectionReader()
        reader.emptyReads = 0
        reader.onRead = { [weak reader] in reader?.trusted = false }
        let monitor = SelectionMonitor(reader: reader, frontmostApp: { nil },
            onSelection: { _ in Issue.record("Stale selection after revocation"); return nil }, onDismiss: {})
        defer { monitor.interrupt() }
        monitor.mouseDown(at: .zero)
        monitor.mouseUp(at: .zero, clickCount: 2, shift: false)
        await monitor.pendingInspection?.value
        #expect(reader.count == 1)
        #expect(monitor.pendingInspection == nil)
    }

    @Test func blockedControlIsNeverRetried() async {
        let reader = DelayedSelectionReader()
        reader.blocked = true
        let monitor = SelectionMonitor(reader: reader, frontmostApp: { nil },
            onSelection: { _ in Issue.record("Protected text"); return nil }, onDismiss: {})
        defer { monitor.interrupt() }
        monitor.mouseDown(at: .zero)
        monitor.mouseUp(at: .zero, clickCount: 2, shift: false)
        await monitor.pendingInspection?.value
        #expect(reader.count == 1)
    }

    @Test func lastRetryFindsSlowSelectionOnUpperDisplay() async {
        let reader = DelayedSelectionReader()
        reader.emptyReads = 4
        let point = SelectionMonitor.screenPoint(CGPoint(x: -80, y: -240), primaryTop: 900)
        #expect(point == CGPoint(x: -80, y: 1140))
        var shown: [CGPoint] = []
        let monitor = SelectionMonitor(reader: reader, mouseLocation: { point }, frontmostApp: { nil },
            onSelection: { shown.append($0.anchorPoint); return .zero }, onDismiss: {})
        defer { monitor.interrupt() }
        monitor.mouseDown(at: .zero)
        monitor.mouseUp(at: point, clickCount: 1, shift: false)
        await monitor.pendingInspection?.value
        #expect(reader.count == 5)
        #expect(shown == [point])
    }

    @Test func appSwitchCancelsPendingReadAndDismissesVisibleActions() async {
        let reader = DelayedSelectionReader()
        reader.emptyReads = 0
        var shown = 0
        var dismissals = 0
        let monitor = SelectionMonitor(reader: reader, mouseLocation: { .zero },
            frontmostApp: { NSRunningApplication.current },
            onSelection: { _ in shown += 1; return .zero }, onDismiss: { dismissals += 1 })
        defer { monitor.interrupt() }
        monitor.mouseDown(at: .zero)
        monitor.mouseUp(at: .zero, clickCount: 2, shift: false)
        let pending = monitor.pendingInspection
        monitor.applicationChanged(to: -1)
        await pending?.value
        #expect(reader.count == 0)
        monitor.mouseDown(at: .zero)
        monitor.mouseUp(at: .zero, clickCount: 2, shift: false)
        monitor.applicationChanged(to: NSRunningApplication.current.processIdentifier)
        await monitor.pendingInspection?.value
        #expect(shown == 1)
        let previous = dismissals
        monitor.applicationChanged(to: -1)
        #expect(dismissals == previous + 1)
    }

    @Test func authorizationAndSecureInputGatePendingReads() async throws {
        let reader = DelayedSelectionReader()
        let monitor = SelectionMonitor(reader: reader, frontmostApp: { nil },
            onSelection: { _ in Issue.record("Unexpected selection"); return nil }, onDismiss: {})
        func drag() {
            monitor.mouseDown(at: .zero)
            monitor.mouseUp(at: CGPoint(x: 30, y: 10), clickCount: 1, shift: false)
        }
        reader.trusted = false
        drag()
        reader.trusted = true
        try await Task.sleep(for: .milliseconds(120))
        #expect(reader.count == 0)
        drag()
        reader.trusted = false
        try await Task.sleep(for: .milliseconds(120))
        #expect(reader.count == 0)
        reader.trusted = true
        reader.secure = true
        drag()
        reader.secure = false
        try await Task.sleep(for: .milliseconds(120))
        #expect(reader.count == 0)
        drag()
        let timeout = ContinuousClock.now + .seconds(2)
        while reader.count == 0, ContinuousClock.now < timeout {
            try await Task.sleep(for: .milliseconds(10))
        }
        monitor.interrupt()
        #expect(reader.count == 1)
    }

    @Test(arguments: ["drag", "doubleClick", "shiftClick"])
    func retriesLateMouseSelectionAtTheOriginalPointer(gesture: String) async throws {
        let reader = DelayedSelectionReader()
        var shown: [CGPoint] = []
        let point = CGPoint(x: 100, y: 50)
        let monitor = SelectionMonitor(
            reader: reader, mouseLocation: { point }, frontmostApp: { nil },
            onSelection: { shown.append($0.anchorPoint); return .zero },
            onDismiss: {}
        )
        defer { monitor.interrupt() }
        monitor.mouseDown(at: gesture == "drag" ? .zero : point)
        monitor.mouseUp(at: point, clickCount: gesture == "doubleClick" ? 2 : 1, shift: gesture == "shiftClick")
        await monitor.pendingInspection?.value
        #expect(reader.count == 2)
        #expect(shown == [point])
    }

    @Test func keyboardAndPlainClicksNeverReadAnExistingSelection() async throws {
        let reader = DelayedSelectionReader()
        let monitor = SelectionMonitor(
            reader: reader, frontmostApp: { nil },
            onSelection: { _ in Issue.record("Unexpected bar"); return .zero },
            onDismiss: {}
        )
        monitor.mouseDown(at: .zero)
        monitor.mouseUp(at: CGPoint(x: 50, y: 0), clickCount: 1, shift: false)
        monitor.keyDown(keyCode: 124) // Shift–Right cancels even a pending mouse read.
        try await Task.sleep(for: .milliseconds(320))
        #expect(reader.count == 0)
        monitor.mouseDown(at: .zero)
        monitor.mouseUp(at: CGPoint(x: 1, y: 0), clickCount: 1, shift: false)
        try await Task.sleep(for: .milliseconds(180))
        #expect(reader.count == 0)
        monitor.keyDown(keyCode: 0) // Command–A
        try await Task.sleep(for: .milliseconds(320))
        #expect(reader.count == 0)
    }

    @Test func typingDismissesTheBarButOnlyEscapeDismissesTranslation() async throws {
        var dismissals = 0
        let monitor = SelectionMonitor(
            reader: DelayedSelectionReader(), mouseLocation: { .zero },
            onSelection: { _ in .zero }, onDismiss: { dismissals += 1 }
        )
        let context = try #require(SelectedTextContext.make(text: "text", screenRect: .zero))
        await monitor.showActions(for: context)
        monitor.keyDown(keyCode: 0)
        #expect(dismissals == 1)
        await monitor.showActions(for: context)
        monitor.cancelAutoDismiss() // switching to the translation card
        monitor.keyDown(keyCode: 123)
        #expect(dismissals == 1)
        monitor.keyDown(keyCode: 53)
        #expect(dismissals == 2)
    }
}

extension SelectionInspectionTests {
    @Test func limitedAccessIsCheckedForEveryGestureAndAgainAfterReading() async {
        let reader = DelayedSelectionReader()
        reader.emptyReads = 0
        reader.targetAllowed = false
        var shown = 0
        let source = NSRunningApplication.current
        let monitor = SelectionMonitor(reader: reader, frontmostApp: { source },
            onSelection: { _ in shown += 1; return nil }, onDismiss: {})
        defer { monitor.interrupt() }
        func select() async {
            monitor.mouseDown(at: .zero)
            monitor.mouseUp(at: .zero, clickCount: 2, shift: false)
            await monitor.pendingInspection?.value
        }

        await select()
        #expect(reader.count == 0)
        #expect(shown == 0)
        reader.targetAllowed = true
        reader.onRead = { [weak reader] in reader?.targetAllowed = false }
        await select()
        #expect(reader.count == 1)
        #expect(shown == 0)
        reader.onRead = nil
        reader.targetAllowed = true
        await select()
        #expect(reader.count == 2)
        #expect(shown == 1)
    }
}

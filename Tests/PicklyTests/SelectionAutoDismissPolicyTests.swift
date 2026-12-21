import CoreGraphics
import Testing
@testable import Pickly

struct SelectionAutoDismissPolicyTests {
    private let selectionAnchor = CGPoint(x: 180, y: 210)

    @Test func keepsTheBarVisibleWithinTheExitTolerance() {
        #expect(SelectionAutoDismissPolicy.shouldDismiss(
            mouseLocation: CGPoint(x: 180, y: 128),
            selectionAnchor: selectionAnchor
        ) == false)
    }

    @Test func keepsTheWholeBarReachableWhenShiftedAtTheScreenEdge() {
        #expect(!SelectionAutoDismissPolicy.shouldDismiss(
            mouseLocation: CGPoint(x: 370, y: 180),
            selectionAnchor: selectionAnchor,
            barFrame: CGRect(x: 170, y: 170, width: 205, height: 30)
        ))
    }

    @Test func dismissesWhenThePointerExceedsTheOneHundredPointTolerance() {
        #expect(SelectionAutoDismissPolicy.shouldDismiss(
            mouseLocation: CGPoint(x: 180, y: 109),
            selectionAnchor: selectionAnchor
        ) == true)
    }

    @Test func treatsTheExpandedBoundaryAsInside() {
        #expect(SelectionAutoDismissPolicy.shouldDismiss(
            mouseLocation: CGPoint(x: 80, y: 110),
            selectionAnchor: selectionAnchor
        ) == false)
    }
}

@MainActor
struct SelectionMonitorTests {
    private let anchor = CGPoint(x: 100, y: 100)
    private let outside = CGPoint(x: 500, y: 500)

    @Test func leavingDelaysDismissalAndReturningCancelsIt() async throws {
        var pointer = anchor
        var dismissals = 0
        let monitor = SelectionMonitor(
            reader: AccessibilitySelectionReader(),
            mouseLocation: { pointer },
            onSelection: { _ in CGRect(x: 80, y: 60, width: 205, height: 30) },
            onDismiss: { dismissals += 1 }
        )
        let context = try #require(SelectedTextContext.make(text: "example.com", screenRect: .zero, anchorPoint: anchor))
        await monitor.showActions(for: context)
        pointer = outside
        monitor.observeMouse()
        try await Task.sleep(for: .milliseconds(100))
        #expect(dismissals == 0)

        pointer = CGPoint(x: 270, y: 75)
        monitor.observeMouse()
        try await Task.sleep(for: SelectionAutoDismissPolicy.exitDelay + .milliseconds(80))
        #expect(dismissals == 0)

        pointer = outside
        monitor.observeMouse()
        try await Task.sleep(for: SelectionAutoDismissPolicy.exitDelay + .milliseconds(80))
        #expect(dismissals == 1)
    }

    @Test func switchingToTranslationCancelsPendingDismissal() async throws {
        var dismissed = false
        let monitor = SelectionMonitor(
            reader: AccessibilitySelectionReader(),
            mouseLocation: { outside },
            onSelection: { _ in .zero },
            onDismiss: { dismissed = true }
        )
        let context = try #require(SelectedTextContext.make(text: "Hello", screenRect: .zero))
        await monitor.showActions(for: context)
        monitor.cancelAutoDismiss()
        try await Task.sleep(for: SelectionAutoDismissPolicy.exitDelay + .milliseconds(80))
        #expect(!dismissed)
    }
}

extension SelectionAutoDismissPolicyTests {
    @Test func diagonalPathToFarButtonKeepsBarVisible() {
        let bar = CGRect(x: 150, y: 164, width: 420, height: 30)
        #expect(!SelectionAutoDismissPolicy.shouldDismiss(
            mouseLocation: CGPoint(x: 463, y: 201), selectionAnchor: selectionAnchor, barFrame: bar))
        #expect(SelectionAutoDismissPolicy.shouldDismiss(
            mouseLocation: CGPoint(x: 463, y: 245), selectionAnchor: selectionAnchor, barFrame: bar))
    }
}

extension SelectionMonitorTests {
    @Test func escapeAndTimedExitHaveSeparateDismissalPaths() async throws {
        var events: [String] = []
        let monitor = SelectionMonitor(reader: AccessibilitySelectionReader(),
            mouseLocation: { outside }, exitDelay: { .zero },
            onSelection: { _ in CGRect(x: 80, y: 60, width: 205, height: 30) },
            onDismiss: { events.append("outside") })
        monitor.onEscape = { events.append("escape") }
        monitor.onPointerExit = { events.append("fade") }
        let context = try #require(SelectedTextContext.make(text: "Hello", screenRect: .zero, anchorPoint: anchor))
        await monitor.showActions(for: context)
        let timeout = ContinuousClock.now + .seconds(1)
        while events.isEmpty && ContinuousClock.now < timeout { try await Task.sleep(for: .milliseconds(5)) }
        monitor.mouseDown(at: outside)
        monitor.keyDown(keyCode: 53)
        #expect(events == ["fade", "outside", "escape"])
    }
}

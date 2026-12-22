import AppKit
import Testing
@testable import Pickly

private final class PrivacyReader: AccessibilitySelectionReading {
    var trusted = true
    var reads = 0
    func isTrusted() -> Bool { trusted }
    var controlAccess: ControlAccess { trusted ? .full : .denied }
    func canControl(_ bundleID: String?) -> Bool { trusted }
    func secureInputEnabled() -> Bool { false }
    func requestTrust() {}
    @MainActor func currentSelection(at pointer: CGPoint?) async -> SelectionReadResult {
        reads += 1
        return .selected(SelectedTextContext.make(text: "sample", screenRect: .zero, anchorPoint: pointer)!)
    }
}

@MainActor
struct MonitoringTests {
    @Test func oldPreferencesAndAppearanceRoundTrip() throws {
        let suite = "PicklyTests.\(UUID().uuidString)"
        let store = try #require(UserDefaults(suiteName: suite))
        defer { store.removePersistentDomain(forName: suite) }
        store.set(["translate", "copy", "search.google"], forKey: "actionBar.order")
        store.set(["copy"], forKey: "actionBar.hidden")
        let settings = BarSettings(defaults: store)
        #expect(settings.iconSize == .regular)
        #expect(settings.delayMilliseconds == 400)
        settings.iconSize = .large
        settings.delayMilliseconds = 1300
        let reloaded = BarSettings(defaults: store)
        #expect(reloaded.order.prefix(3) == [.translate, .copy, .search(.google)])
        #expect(reloaded.hidden == [.copy])
        #expect(reloaded.iconSize == .large)
        #expect(reloaded.delayMilliseconds == 1300)
        reloaded.reset()
        #expect(reloaded.iconSize == .regular && reloaded.delayMilliseconds == 400)
        #expect(reloaded.order == BarAction.defaults)
    }

    @Test func pauseExpiresAndExclusionsPersist() throws {
        let suite = "PicklyTests.\(UUID().uuidString)"
        let store = try #require(UserDefaults(suiteName: suite))
        defer { store.removePersistentDomain(forName: suite) }
        let controller = PicklyController(defaults: store)
        let deadline = Date().addingTimeInterval(300)
        controller.setExcluded(true, id: "example.test", name: "Example")
        controller.pause(until: deadline)
        let relaunched = PicklyController(defaults: store)
        #expect(relaunched.isPaused)
        #expect(!relaunched.allows("example.other"))
        relaunched.expirePause(now: deadline)
        #expect(!relaunched.isPaused)
        #expect(!relaunched.allows("example.test"))
        #expect(relaunched.allows("example.other"))
        relaunched.setExcluded(false, id: "example.test", name: "Example")
        relaunched.pause(until: .distantFuture)
        let again = PicklyController(defaults: store)
        #expect(again.isPaused)
        again.resume()
        #expect(again.allows("example.test"))
        #expect(!again.allows(nil))
    }

    @Test func noAvailableActionsDisablesInspection() throws {
        let suite = "PicklyTests.\(UUID().uuidString)"
        let store = try #require(UserDefaults(suiteName: suite))
        defer { store.removePersistentDomain(forName: suite) }
        let controller = PicklyController(defaults: store)
        for action in BarAction.defaults { controller.barSettings.setVisible(false, for: action) }
        #expect(!controller.allows("example.app"))
        controller.barSettings.setVisible(true, for: .chat(.orca))
        controller.barSettings.refreshInstalledChats { _ in false }
        #expect(!controller.allows("example.app"))
        controller.barSettings.setVisible(true, for: .copy)
        #expect(controller.allows("example.app"))
    }

    @Test func exclusionBeforeOrDuringInspectionSkipsReads() async throws {
        let reader = PrivacyReader()
        var allowed = false
        var shown = 0
        let monitor = SelectionMonitor(reader: reader, mouseLocation: { .zero },
            frontmostApp: { nil }, allowsApp: { _ in allowed },
            onSelection: { _ in shown += 1; return .zero }, onDismiss: {})
        defer { monitor.interrupt() }
        func doubleClick() {
            monitor.mouseDown(at: .zero)
            monitor.mouseUp(at: .zero, clickCount: 2, shift: false)
        }
        doubleClick()
        allowed = true
        try await Task.sleep(for: .milliseconds(120))
        #expect(reader.reads == 0)
        doubleClick()
        allowed = false
        try await Task.sleep(for: .milliseconds(120))
        #expect(reader.reads == 0)
        allowed = true
        doubleClick()
        monitor.interrupt()
        try await Task.sleep(for: .milliseconds(120))
        #expect(reader.reads == 0)
        doubleClick()
        await monitor.pendingInspection?.value
        #expect(reader.reads == 1 && shown == 1)
    }

    @Test func installedAppsRefreshIndependentlyOfUserPreferences() throws {
        let suite = "PicklyTests.\(UUID().uuidString)"
        let store = try #require(UserDefaults(suiteName: suite))
        defer { store.removePersistentDomain(forName: suite) }
        let settings = BarSettings(defaults: store)
        settings.setVisible(false, for: .chat(.orca))
        settings.refreshInstalledChats { _ in false }
        #expect(!settings.visibleActions(hasLink: false, canPaste: false).contains(.chat(.chatGPT)))
        settings.refreshInstalledChats { _ in true }
        let actions = settings.visibleActions(hasLink: false, canPaste: false)
        #expect(actions.contains(.chat(.chatGPT)))
        #expect(!actions.contains(.chat(.orca)))
        #expect(actions.contains(.search(.github)))
    }

    @Test func panelStaysOnTheChosenScreenAtAllCorners() {
        let size = ActionBarView(actions: BarAction.defaults, onAction: { _ in }).size
        for screen in [CGRect(x: 0, y: 32, width: 1440, height: 840),
                       CGRect(x: -1920, y: -460, width: 1920, height: 1080)] {
            for x in [screen.minX, screen.maxX] {
                for y in [screen.minY, screen.maxY] {
                    let origin = OverlayCoordinator.origin(for: size, near: CGPoint(x: x, y: y), in: screen)
                    #expect(screen.insetBy(dx: 8, dy: 8).contains(CGRect(origin: origin, size: size)))
                }
            }
        }
    }

    @Test func translationPrefersRightOfPointerAndFlipsAtScreenEdge() {
        let size = TranslationCardView.initialSize
        for screen in [CGRect(x: 0, y: 32, width: 1440, height: 840),
                       CGRect(x: -1920, y: -460, width: 1920, height: 1080)] {
            let pointer = CGPoint(x: screen.midX + 100, y: screen.midY)
            let right = OverlayCoordinator.translationOrigin(for: size, near: pointer, in: screen)
            #expect(right.x == pointer.x + 16)
            #expect(right.y + size.height / 2 == pointer.y)
            for y in [screen.minY, screen.maxY] {
                let edge = CGPoint(x: screen.maxX - 20, y: y)
                let left = OverlayCoordinator.translationOrigin(for: size, near: edge, in: screen)
                #expect(left.x + size.width == edge.x - 16)
                #expect(screen.insetBy(dx: 8, dy: 8).contains(CGRect(origin: left, size: size)))
            }
        }
    }

    @Test func translationFollowsContentWithoutMovingTheDraggedToolbarOffscreen() {
        let screen = CGRect(x: -1440, y: -200, width: 1440, height: 900)
        let dragged = CGRect(x: -1100, y: 380, width: 464, height: 128)
        let cases: [(CGFloat, CGFloat)] = [(60, 104), (206, 206), (3000, 420)]
        for (requested, expected) in cases {
            let frame = OverlayCoordinator.translationFrame(resizing: dragged, to: requested, in: screen)
            #expect(frame.height == expected)
            #expect(frame.maxY == dragged.maxY)
            #expect(frame.minX == dragged.minX)
            #expect(frame.width == dragged.width)
        }
        let bottom = dragged.offsetBy(dx: 0, dy: -570)
        let expanded = OverlayCoordinator.translationFrame(resizing: bottom, to: 400, in: screen)
        #expect(screen.insetBy(dx: 8, dy: 8).contains(expanded))
        #expect(expanded.height == 400)
        #expect(expanded.minX == bottom.minX)
    }

    @Test func configuredDismissalDelayIsApplied() async throws {
        var hidden = false
        var requestedDelay = false
        let monitor = SelectionMonitor(reader: PrivacyReader(), mouseLocation: { CGPoint(x: 700, y: 70) },
            exitDelay: { requestedDelay = true; return .milliseconds(10) },
            onSelection: { _ in .zero }, onDismiss: { hidden = true })
        defer { monitor.cancelAutoDismiss() }
        await monitor.showActions(for: try #require(SelectedTextContext.make(text: "Test", screenRect: .zero)))
        #expect(requestedDelay)
        let timeout = ContinuousClock.now + .seconds(2)
        while !hidden, ContinuousClock.now < timeout {
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(hidden)
    }

    @Test func onlyLastSelectionSurvivesFastDragging() async throws {
        var shown: [CGPoint] = []
        let reader = PrivacyReader()
        let monitor = SelectionMonitor(reader: reader, mouseLocation: { .zero }, frontmostApp: { nil },
            onSelection: { shown.append($0.anchorPoint); return .zero }, onDismiss: {})
        defer { monitor.interrupt() }
        for offset in 1...250 {
            monitor.mouseDown(at: .zero)
            monitor.mouseUp(at: CGPoint(x: offset * 10, y: 0), clickCount: 1, shift: false)
        }
        await monitor.pendingInspection?.value
        #expect(reader.reads == 1)
        #expect(shown == [CGPoint(x: 2500, y: 0)])
    }
}

extension MonitoringTests {
    @Test func barPrefersOuterEdgeAndAvoidsPinnedWindow() {
        let screen = CGRect(x: 0, y: 0, width: 1200, height: 900)
        let size = CGSize(width: 410, height: 30)
        let selection = CGRect(x: 240, y: 260, width: 310, height: 130)
        let top = CGPoint(x: selection.minX, y: selection.maxY)
        let bottom = CGPoint(x: selection.maxX, y: selection.minY)
        let above = OverlayCoordinator.origin(for: size, near: top, in: screen, selection: selection)
        let below = OverlayCoordinator.origin(for: size, near: bottom, in: screen, selection: selection)
        #expect(above.y > top.y)
        #expect(below.y + size.height < bottom.y)
        let avoiding = OverlayCoordinator.origin(for: size, near: top, in: screen, selection: selection,
                                                  avoiding: CGRect(origin: above, size: size))
        #expect(avoiding.y + size.height < top.y)
    }

    @Test func manualSizePersistsButPinIsTemporaryAndSmallScreensClamp() throws {
        let suite = UUID().uuidString
        let store = try #require(UserDefaults(suiteName: suite))
        defer { store.removePersistentDomain(forName: suite) }
        let state = TranslationWindowState(defaults: store)
        let screen = CGRect(x: -800, y: -130, width: 800, height: 600)
        #expect(state.size(in: screen) == TranslationCardView.initialSize)
        state.isPinned = true
        state.remember(CGSize(width: 950, height: 740))
        let restored = TranslationWindowState(defaults: store)
        #expect(restored.manualSize == CGSize(width: 950, height: 740))
        #expect(!restored.isPinned)
        #expect(restored.size(in: screen) == CGSize(width: 784, height: 584))
        restored.resetSize()
        #expect(TranslationWindowState(defaults: store).manualSize == nil)
    }
}

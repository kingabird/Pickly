import SwiftUI
import Testing
@testable import Pickly

@MainActor
struct PermissionGuideTests {
    @Test func protectionPaneUsesAddMenuEvenAfterADrop() {
        for accepted in [false, true] {
            let step = PermissionGuideStep.next(settings: .appProtection, acceptedDrop: accepted)
            #expect(step == .add)
            for compact in [false, true] {
                let hint = step.hint(compact: compact)
                #expect(hint.contains("左下角") && hint.contains("「+」") && hint.contains("Pickly"))
                #expect(!hint.contains("拖"))
                #expect(hint.contains("选取 App"))
            }
        }
        let guidance = ControlSettings.appProtection.guidance(for: .denied)
        #expect(guidance.contains("「+」") && !guidance.contains("拖"))
    }

    @Test func nextClickDismissesModernGuideWithoutConsumingTheOpeningClick() async throws {
        let idle = try await PermissionGuide.clickedBeforeRefresh(since: 17) { 17 }
        #expect(!idle)
        let clicked = try await PermissionGuide.clickedBeforeRefresh(since: 17) { 18 }
        #expect(clicked)
    }

    @Test func legacyDragDoesNotDismissOnMouseDown() async throws {
        let clicked = try await PermissionGuide.clickedBeforeRefresh(since: nil) {
            Issue.record("The legacy guide must not watch for clicks")
            return 0
        }
        #expect(!clicked)
    }

    @Test func legacyPaneStillAllowsDragAndWaitsForConfirmation() {
        #expect(PermissionGuideStep.next(settings: .accessibility) == .drag)
        #expect(PermissionGuideStep.next(settings: .accessibility, acceptedDrop: true) == .confirm)
    }

    @Test(arguments: [ControlAccess.denied, .limited, .full])
    func settingsOpenForEveryoneButOnlyDeniedAccessShowsGuide(_ access: ControlAccess) {
        var opened = 0
        var guides = 0
        ControlSettings.open(access: access, using: { _ in
            opened += 1
            return true
        }, showGuide: { guides += 1 })
        #expect(opened == 1)
        #expect(guides == (access == .denied ? 1 : 0))
    }

    @Test func privacyOverviewDoesNotShowGuide() {
        var opened = 0
        ControlSettings.open(access: .denied, using: { _ in
            opened += 1
            return opened == 2
        }, showGuide: { Issue.record("No guide on a fallback settings page") })
        #expect(opened == 2)
    }

    @Test(arguments: [ControlSettings.appProtection, .accessibility])
    func onlyLegacySideGuideCanDrag(_ pane: ControlSettings) throws {
        _ = NSApplication.shared
        func hasDragSource(_ view: NSView) -> Bool {
            view is AppFileDragView || view.subviews.contains { hasDragSource($0) }
        }
        let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let settings = CGRect(x: 120, y: 100, width: 740, height: 648)
        let guide = try #require(PermissionGuidePlacement(settings: settings, visible: screen, pane: pane))
        let card = PermissionGuideCard(settings: pane, width: guide.barWidth, direction: guide.direction, close: {})
        let host = NSHostingView(rootView: card)
        let window = NSWindow(contentRect: guide.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        #expect(host.fittingSize == guide.frame.size)
        #expect(hasDragSource(host) == (pane == .accessibility))
        #expect(guide.frame.minX > settings.maxX)
    }

    @Test(arguments: [ControlSettings.appProtection, .accessibility], [CGFloat(199), 889, 890, 1175, 1500])
    func guideStaysOutsideSettingsAndPrefersTheRight(_ pane: ControlSettings, _ windowX: CGFloat) throws {
        let screen = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let settings = CGRect(x: windowX, y: 139, width: 740, height: 797)
        let guide = try #require(PermissionGuidePlacement(settings: settings, visible: screen, pane: pane))
        #expect(screen.contains(guide.frame))
        #expect(!settings.intersects(guide.frame))
        #expect(guide.direction == (windowX <= 889 ? .left : .right))
        #expect(guide.barWidth >= 256)
    }

    @Test(arguments: [ControlSettings.appProtection, .accessibility])
    func narrowDisplaysUseHeaderOrSkipGuide(_ pane: ControlSettings) throws {
        let screen = CGRect(x: -960, y: 32, width: 960, height: 680)
        let guide = try #require(PermissionGuidePlacement(settings: screen, visible: screen, pane: pane))
        #expect(guide.direction == .down)
        #expect(screen.contains(guide.frame))
        #expect(guide.frame.minY > screen.maxY - 126)
        let clipped = screen.offsetBy(dx: 0, dy: 100)
        #expect(PermissionGuidePlacement(settings: clipped, visible: screen, pane: pane) == nil)
    }

    @Test(arguments: [CGPoint(x: 10, y: 13), CGPoint(x: 97, y: 18), CGPoint(x: 420, y: 45)])
    func dragCarriesTheEntireBarFromTheGrabPoint(_ start: CGPoint) throws {
        let app = URL(fileURLWithPath: "/Applications/Pickly.app", isDirectory: true)
        let bar = PermissionGuideBar(icon: NSImage(size: NSSize(width: 44, height: 44)), hint: "拖入授权列表", width: 468)
        let view = AppFileDragView(app: app, bar: bar, scheme: .light, onDragging: { _ in }, onDrop: {})
        let item = try #require(view.dragItem(at: CGPoint(x: start.x + 3, y: start.y - 1), grabbedAt: start))
        let inset = PermissionGuideBar.shadowInset
        let body = item.draggingFrame.insetBy(dx: inset, dy: inset)
        #expect(body.size == CGSize(width: bar.width, height: PermissionGuideBar.height))
        #expect(body.origin == CGPoint(x: 3, y: -1))
        let writer = try #require(item.item as? NSPasteboardWriting)
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        #expect(board.writeObjects([writer]))
        let value = try #require(board.string(forType: .fileURL))
        #expect(URL(string: value) == app)
    }
}

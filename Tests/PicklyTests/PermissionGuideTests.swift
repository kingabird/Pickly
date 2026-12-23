import SwiftUI
import Testing
@testable import Pickly

@MainActor
struct PermissionGuideTests {
    @Test func protectionPaneUsesAddMenuEvenAfterADrop() {
        for accepted in [false, true] {
            let step = PermissionGuideStep.next(from: .denied, to: .denied, settings: .appProtection, acceptedDrop: accepted)
            #expect(step == .add)
            for compact in [false, true] {
                let hint = step.hint(access: .denied, settings: .appProtection, compact: compact)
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
        #expect(PermissionGuideStep.next(from: .denied, to: .denied, settings: .accessibility) == .drag)
        #expect(PermissionGuideStep.next(from: .denied, to: .denied, settings: .accessibility, acceptedDrop: true) == .confirm)
    }

    @Test(arguments: [ControlSettings.appProtection, .accessibility])
    func dismissesWhenAccessIsGrantedAndOffersManagementOnReopen(_ settings: ControlSettings) {
        for granted in [ControlAccess.limited, .full] {
            #expect(PermissionGuideStep.next(from: .denied, to: granted, settings: settings) == .dismiss)
            #expect(PermissionGuideStep.next(from: granted, to: granted, settings: settings) == .manage)
            let revoked = PermissionGuideStep.next(from: granted, to: .denied, settings: settings)
            #expect(revoked == (settings == .appProtection ? .add : .drag))
        }
    }

    @Test func dragSourceIsInstalledOnlyForLegacyAuthorization() {
        _ = NSApplication.shared
        func hasDragSource(_ view: NSView) -> Bool {
            view is AppFileDragView || view.subviews.contains { hasDragSource($0) }
        }
        for pane in [ControlSettings.appProtection, .accessibility] {
            for access in [ControlAccess.denied, .full] {
                let card = PermissionGuideCard(settings: pane, width: 468, direction: .up, access: access, close: {})
                let host = NSHostingView(rootView: card)
                let height = PermissionGuideBar.height + PermissionGuidePlacement.arrowSpace
                let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: card.width, height: height),
                                      styleMask: .borderless, backing: .buffered, defer: false)
                window.contentView = host
                host.layoutSubtreeIfNeeded()
                #expect(hasDragSource(host) == (pane == .accessibility && access == .denied))
            }
        }
    }

    @Test func legacyGuideStillUsesTheFullWidthBeforeAuthorization() {
        let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let settings = CGRect(x: 120, y: 100, width: 740, height: 648)
        let guide = PermissionGuidePlacement(settings: settings, visible: screen, pane: .accessibility)
        #expect(guide.direction == .up)
        #expect(guide.frame.minX == settings.minX + 252)
        #expect(guide.frame.width == 468)
        let listBottom = settings.maxY - 543
        #expect(guide.frame.maxY == listBottom - 1)
        #expect(guide.frame.minY + PermissionGuideBar.height == listBottom - 30)
        #expect(settings.contains(guide.frame))
    }

    @Test(arguments: [CGFloat(199), 889, 890, 1175, 1500])
    func protectionGuideStaysOutsideSettingsAndPrefersTheRight(_ windowX: CGFloat) {
        let screen = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let settings = CGRect(x: windowX, y: 139, width: 740, height: 797)
        let guide = PermissionGuidePlacement(settings: settings, visible: screen, pane: .appProtection)
        #expect(screen.contains(guide.frame))
        #expect(!settings.intersects(guide.frame))
        #expect(guide.direction == (windowX <= 889 ? .left : .right))
        #expect(guide.barWidth >= 256)
    }

    @Test(arguments: [367.5, 416.5])
    func protectionGuideAlignsWithMeasuredControlsWithoutCoveringTheList(_ listHeight: CGFloat) {
        let screen = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let settings = CGRect(x: 199, y: 139, width: 740, height: 797)
        let list = CGRect(x: 252, y: 126, width: 468, height: listHeight)
        let guide = PermissionGuidePlacement(settings: settings, visible: screen, list: list, pane: .appProtection)
        #expect(guide.direction == .left)
        #expect(guide.frame.minX > settings.maxX)
        #expect(abs(guide.frame.midY - (settings.maxY - list.maxY + 12)) <= 0.5)
    }

    @Test func protectionGuideUsesHeaderWhenNeitherSideFits() {
        let screen = CGRect(x: -960, y: 32, width: 960, height: 680)
        let guide = PermissionGuidePlacement(settings: screen, visible: screen, pane: .appProtection)
        #expect(guide.direction == .down)
        #expect(screen.contains(guide.frame))
        #expect(guide.frame.minY > screen.maxY - 126)
    }

    @Test func guideMatchesMeasuredListOnAnExternalDisplay() {
        let screen = CGRect(x: -1500, y: 200, width: 1500, height: 920)
        let settings = CGRect(x: -1350, y: 300, width: 830, height: 700)
        let list = CGRect(x: 260, y: 126, width: 550, height: 295)
        let guide = PermissionGuidePlacement(settings: settings, visible: screen, list: list, pane: .accessibility)
        #expect(guide.direction == .up)
        #expect(guide.frame.minX == settings.minX + list.minX)
        #expect(guide.frame.width == list.width)
        #expect(guide.frame.maxY == settings.maxY - list.maxY - 1)
        #expect(screen.contains(guide.frame))
    }

    @Test func guideMovesAboveWhenTheListReachesTheBottomOfTheScreen() {
        let screen = CGRect(x: 0, y: 32, width: 960, height: 680)
        let list = CGRect(x: 252, y: 126, width: 468, height: 534)
        let guide = PermissionGuidePlacement(settings: screen, visible: screen, list: list, pane: .accessibility)
        #expect(screen.contains(guide.frame))
        #expect(guide.direction == .down)
        #expect(guide.frame.minY > screen.maxY - list.minY)
        #expect(guide.frame.width == list.width)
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

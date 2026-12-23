import SwiftUI
@preconcurrency import ApplicationServices

struct PermissionGuidePlacement: Equatable {
    enum Direction {
        case up, down, left, right

        var horizontal: Bool { self == .left || self == .right }
        var angle: Double {
            switch self {
            case .up: 0
            case .down: 180
            case .left: -90
            case .right: 90
            }
        }
    }

    static let arrowSpace: CGFloat = 29
    var barWidth: CGFloat { frame.width - (direction.horizontal ? Self.arrowSpace : 0) }
    let frame: CGRect
    let direction: Direction

    // The list rect is relative to the top-left of the Settings window.
    init(settings: CGRect, visible: CGRect, list: CGRect? = nil, pane: ControlSettings = .current) {
        let sidebar = min(232, floor(settings.width * 0.36))
        let contentWidth = settings.width - sidebar
        let defaultWidth = min(660, contentWidth - 40)
        // The estimated list height sets the arrow level, never the side clearance.
        let estimatedHeight: CGFloat = pane == .appProtection ? 368 : 417
        let list = list ?? CGRect(x: sidebar + (contentWidth - defaultWidth) / 2, y: 126,
                                  width: defaultWidth, height: min(estimatedHeight, max(0, settings.height - 146)))
        let width = min(list.width, visible.width)
        let x = settings.minX + list.minX
        if pane == .appProtection {
            // Row count is unavailable before consent. Stay outside Settings
            // so changing the height of the list cannot cover its controls.
            let gap: CGFloat = 6
            let minWidth = 256 + Self.arrowSpace
            let right = visible.maxX - settings.maxX - gap
            let left = settings.minX - visible.minX - gap
            if max(left, right) >= minWidth {
                let onRight = right >= minWidth
                let panelWidth = min(max(minWidth, width + Self.arrowSpace), onRight ? right : left)
                let panelHeight = PermissionGuideBar.height
                let originX = onRight ? settings.maxX + gap : settings.minX - gap - panelWidth
                let midY = settings.maxY - list.maxY + 12
                direction = onRight ? .left : .right
                let y = max(visible.minY, min(midY - panelHeight / 2, visible.maxY - panelHeight))
                frame = CGRect(x: originX, y: y.rounded(), width: panelWidth, height: panelHeight)
                return
            }
        }
        // If neither side fits, use the header above the list. Keep the
        // legacy drag source below its drop target whenever possible.
        let height = PermissionGuideBar.height + Self.arrowSpace
        let below = settings.maxY - list.maxY - 1 - height
        let above = settings.maxY - list.minY + (pane == .appProtection ? 6 : 1)
        direction = pane == .accessibility && below >= visible.minY ? .up : .down
        let y = direction == .up ? below : above
        frame = CGRect(x: max(visible.minX, min(x, visible.maxX - width)).rounded(),
                       y: max(visible.minY, min(y, visible.maxY - height)).rounded(),
                       width: width, height: height)
    }
}

/// Only inspect layout when Settings is already accessible. Never request
/// access, read a row's contents or enumerate the list of installed apps.
private enum PermissionListGeometry {
    static func measure(pid: pid_t, window: CGRect) -> CGRect? {
        guard !AccessibilitySelectionReader().secureInputEnabled() else { return nil }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.15)
        func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
            var value: CFTypeRef?
            AXUIElementCopyAttributeValue(element, name as CFString, &value)
            return value
        }
        guard let main = attribute(app, kAXMainWindowAttribute),
              CFGetTypeID(main) == AXUIElementGetTypeID() else { return nil }
        // The container with the add button includes the bottom control strip.
        // Visit layout containers only, stopping before any list or table rows.
        let containers = [kAXGroupRole, kAXSplitGroupRole, kAXScrollAreaRole]
        var stack = [main as! AXUIElement]
        for _ in 0..<24 {
            guard let element = stack.popLast() else { break }
            guard let children = attribute(element, kAXChildrenAttribute) as? [AXUIElement] else { continue }
            let parts = children.compactMap { child -> (AXUIElement, String)? in
                guard let role = attribute(child, kAXRoleAttribute) as? String else { return nil }
                return (child, role)
            }
            for (child, role) in parts where containers.contains(role) { stack.append(child) }
            guard parts.contains(where: { $0.1 == kAXScrollAreaRole }),
                  parts.filter({ $0.1 == kAXButtonRole || $0.1 == kAXMenuButtonRole }).count >= 2 else { continue }
            var position = CGPoint.zero, size = CGSize.zero
            guard let origin = attribute(element, kAXPositionAttribute), CFGetTypeID(origin) == AXValueGetTypeID(),
                  let dimensions = attribute(element, kAXSizeAttribute), CFGetTypeID(dimensions) == AXValueGetTypeID(),
                  AXValueGetValue(origin as! AXValue, .cgPoint, &position),
                  AXValueGetValue(dimensions as! AXValue, .cgSize, &size),
                  size.width >= 280, size.width <= window.width - 60,
                  position.x >= window.minX + window.width * 0.2, position.y >= window.minY + 60,
                  window.contains(CGRect(origin: position, size: size)) else { continue }
            return CGRect(origin: position, size: size).offsetBy(dx: -window.minX, dy: -window.minY)
        }
        return nil
    }
}

enum PermissionGuideStep: Equatable {
    case add, drag, confirm, manage, dismiss

    static func next(from previous: ControlAccess, to current: ControlAccess,
                     settings: ControlSettings = .current, acceptedDrop: Bool = false) -> Self {
        if current == .denied {
            if settings == .appProtection { return .add }
            return acceptedDrop ? .confirm : .drag
        }
        return current != previous ? .dismiss : .manage
    }

    func hint(access: ControlAccess, settings: ControlSettings, compact: Bool) -> String {
        switch self {
        case .add:
            return compact ? "点左下角「+」选 Pickly。\n若没有，点「选取 App…」。"
                : "点列表左下角的「+」选择 Pickly。若未列出，点「选取 App…」。"
        case .drag:
            return compact ? "将此条拖入列表，按提示授权。" : "将整条拖入辅助功能列表，再打开 Pickly 的开关。"
        case .confirm:
            return compact ? "请在系统提示中确认授权。" : "请在系统提示中确认授权，完成后此引导会自动收起。"
        case .manage:
            if settings == .accessibility { return "已获得辅助功能权限。" }
            if compact { return "点 Pickly 旁的 ⓘ 管理权限。" }
            return access == .limited
                ? "已授权部分应用。点 Pickly 旁的 ⓘ 调整访问范围。"
                : "已授权所有应用。点 Pickly 旁的 ⓘ 管理权限和实时活动。"
        case .dismiss:
            return ""
        }
    }
}

@MainActor
final class PermissionGuide {
    static let shared = PermissionGuide()
    private var panel: NSPanel?
    private var tracking: Task<Void, Never>?
    private var measurement: (size: CGSize, list: CGRect?, attempts: Int)?

    func present() {
        dismiss()
        guard Bundle.main.bundleURL.pathExtension == "app" else { return }
        let initialAccess = ControlPermission.scope
        tracking = Task { [weak self] in
            guard let self else { return }
            var previous: PermissionGuidePlacement?
            var access = initialAccess
            var clicksAtPresentation: UInt32?
            // Opening System Settings can involve a cold launch and a Space change.
            for attempt in 0..<180 {
                do {
                    if previous == nil {
                        try await Task.sleep(for: .milliseconds(200))
                    } else if try await Self.clickedBeforeRefresh(since: clicksAtPresentation) {
                        break
                    }
                } catch { return }
                guard !Task.isCancelled else { return }
                let target = await self.placement(allowFallback: attempt >= 5)
                guard !Task.isCancelled else { return }
                guard let placement = target else {
                    if previous == nil && attempt < 25 { continue }
                    break
                }
                let current = ControlPermission.scope
                if PermissionGuideStep.next(from: access, to: current) == .dismiss { break }
                if placement != previous || access != current {
                    show(placement: placement, access: current)
                    // Ignore the opening click, then keep the same baseline across
                    // layout refreshes. A legacy mouse down may start a file drag.
                    if previous == nil, ControlSettings.current == .appProtection {
                        clicksAtPresentation = Self.leftClickCount()
                    }
                    access = current
                    previous = placement
                }
            }
            dismiss()
        }
    }

    private static func leftClickCount() -> UInt32 {
        CGEventSource.counterForEventType(.combinedSessionState, eventType: .leftMouseDown)
    }

    // React promptly to a click without measuring window geometry more often.
    static func clickedBeforeRefresh(
        since initial: UInt32?, clickCount: @MainActor () -> UInt32 = leftClickCount
    ) async throws -> Bool {
        guard let initial else {
            try await Task.sleep(for: .milliseconds(500))
            return false
        }
        for _ in 0..<5 {
            try await Task.sleep(for: .milliseconds(100))
            if clickCount() != initial { return true }
        }
        return false
    }

    private func dismiss() {
        tracking?.cancel()
        tracking = nil
        panel?.orderOut(nil)
        panel = nil
        measurement = nil
    }

    private func placement(allowFallback: Bool) async -> PermissionGuidePlacement? {
        guard let settings = NSWorkspace.shared.frontmostApplication,
              settings.bundleIdentifier == "com.apple.systempreferences",
              let top = NSScreen.screens.first?.frame.maxY else { return nil }
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                                  kCGNullWindowID) as? [[String: Any]] ?? []
        // Window geometry only. This also works before Accessibility is granted.
        for window in windows {
            guard window[kCGWindowOwnerPID as String] as? pid_t == settings.processIdentifier,
                  window[kCGWindowLayer as String] as? Int == 0,
                  let bounds = window[kCGWindowBounds as String] as? NSDictionary,
                  var frame = CGRect(dictionaryRepresentation: bounds),
                  frame.width > 460, frame.height > 320 else { continue }
            // The list may appear later than the Settings window on a cold launch.
            if measurement?.size != frame.size { measurement = (frame.size, nil, 0) }
            if let sample = measurement, sample.list == nil, sample.attempts < 3,
               ControlPermission.canControl(settings.bundleIdentifier) {
                let pid = settings.processIdentifier
                let window = frame
                let list = await Task.detached(priority: .userInitiated) {
                    PermissionListGeometry.measure(pid: pid, window: window)
                }.value
                guard !Task.isCancelled, settings.isActive else { return nil }
                measurement = (window.size, list, sample.attempts + 1)
            }
            frame.origin.y = top - frame.maxY
            guard let screen = NSScreen.screens.max(by: {
                $0.frame.intersection(frame).area < $1.frame.intersection(frame).area
            }) else { return nil }
            let guide = PermissionGuidePlacement(settings: frame, visible: screen.visibleFrame, list: measurement?.list)
            // A clipped window may have no visible header for the fallback.
            if ControlSettings.current == .appProtection, guide.direction == .down,
               guide.frame.minY < frame.maxY - (measurement?.list?.minY ?? 126) { return nil }
            return guide
        }
        // Do not place a panel over an unknown Add button. Only the legacy
        // pane still needs a draggable app when window geometry is unavailable.
        guard ControlSettings.current == .accessibility, allowFallback, let screen = NSScreen.screens.first(where: {
            $0.frame.contains(NSEvent.mouseLocation)
        }) ?? NSScreen.main else { return nil }
        let visible = screen.visibleFrame
        let width = min(740, visible.width), height = min(648, visible.height)
        let centered = CGRect(x: visible.midX - width / 2, y: visible.midY - height / 2, width: width, height: height)
        return PermissionGuidePlacement(settings: centered, visible: visible)
    }

    private func show(placement: PermissionGuidePlacement, access: ControlAccess) {
        if let panel, let card = (panel.contentView as? NSHostingView<PermissionGuideCard>)?.rootView,
           card.direction == placement.direction, card.width == placement.barWidth, card.access == access {
            panel.setFrame(placement.frame, display: true)
            return
        }
        let window = panel ?? NSPanel(contentRect: placement.frame, styleMask: [.borderless, .nonactivatingPanel],
                                      backing: .buffered, defer: false)
        window.title = "Pickly 授权引导"
        window.isFloatingPanel = true
        window.hidesOnDeactivate = false
        window.level = .floating
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        window.backgroundColor = .clear
        window.isOpaque = false
        window.hasShadow = true
        window.contentView = NSHostingView(rootView: PermissionGuideCard(
            width: placement.barWidth, direction: placement.direction, access: access,
            close: { [weak self] in self?.dismiss() }
        ))
        window.setFrame(placement.frame, display: true)
        window.orderFrontRegardless()
        panel = window
    }
}

private extension CGRect {
    var area: CGFloat { width * height }
}

struct PermissionGuideCard: View {
    var settings: ControlSettings = .current
    let width: CGFloat
    let direction: PermissionGuidePlacement.Direction
    let access: ControlAccess
    let close: () -> Void

    @Environment(\.colorScheme) private var scheme
    @State private var dragging = false
    @State private var hovering = false
    @State private var awaitingConfirmation = false

    private var step: PermissionGuideStep {
        .next(from: access, to: access, settings: settings, acceptedDrop: awaitingConfirmation)
    }

    var body: some View {
        let hint = step.hint(access: access, settings: settings, compact: width < 350)
        let bar = PermissionGuideBar(icon: NSApp.applicationIconImage, hint: hint, width: width)
        let layout = direction.horizontal ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
        layout {
            if direction == .up || direction == .left { arrow }
            ZStack {
                if dragging {
                    RoundedRectangle(cornerRadius: 13)
                        .fill(.primary.opacity(0.06))
                        .overlay {
                            RoundedRectangle(cornerRadius: 13)
                                .strokeBorder(.secondary.opacity(0.35), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                        }
                }
                bar
                    .shadow(color: .black.opacity(hovering ? 0.22 : 0.14), radius: hovering ? 4 : 2, y: 2)
                    .opacity(dragging ? 0 : 1)
                    .allowsHitTesting(false)
                // Use the Add menu on the protection pane. Reserve file drags for Accessibility.
                if step == .drag {
                    AppDragSource(app: Bundle.main.bundleURL, bar: bar, scheme: scheme,
                                  dragging: $dragging, onDrop: { awaitingConfirmation = true })
                        .padding(.trailing, PermissionGuideBar.closeArea)
                        .onHover { hovering = $0 }
                }
            }
            .frame(width: width, height: PermissionGuideBar.height)
            .overlay(alignment: .trailing) {
                if !dragging { closeButton }
            }
            if direction == .down || direction == .right { arrow }
        }
        .task(id: awaitingConfirmation) {
            guard awaitingConfirmation else { return }
            // A cancelled legacy system dialog leaves the permission unchanged.
            do { try await Task.sleep(for: .seconds(8)) } catch { return }
            awaitingConfirmation = false
        }
    }

    private var arrow: some View {
        // The Add control is centered 12 points from the list's leading edge.
        let path = Path { p in
            p.move(to: CGPoint(x: 12, y: 5))
            p.addLine(to: CGPoint(x: 12, y: 23))
            p.move(to: CGPoint(x: 4.5, y: 13))
            p.addLine(to: CGPoint(x: 12, y: 5))
            p.addLine(to: CGPoint(x: 19.5, y: 13))
        }
        return ZStack {
            path.stroke(.white, style: StrokeStyle(lineWidth: 9, lineCap: .round, lineJoin: .round))
            path.stroke(.blue, style: StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round))
        }
        .frame(width: 24, height: PermissionGuidePlacement.arrowSpace)
        .rotationEffect(.degrees(direction.angle))
        .frame(width: direction.horizontal ? PermissionGuidePlacement.arrowSpace : width,
               height: direction.horizontal ? 24 : PermissionGuidePlacement.arrowSpace,
               alignment: !direction.horizontal && step == .add ? .leading : .center)
        .shadow(color: .black.opacity(0.2), radius: 1, y: 1)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var closeButton: some View {
        Button(action: close) {
            Image(systemName: "xmark").font(.system(size: 9, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 18, height: 18)
                .background(.black.opacity(0.62), in: Circle())
                .overlay { Circle().strokeBorder(.white.opacity(0.85)) }
                .frame(width: PermissionGuideBar.closeArea, height: 36).contentShape(Rectangle())
        }
        .buttonStyle(.plain).help("关闭引导").accessibilityLabel("关闭引导")
    }
}

/// Only the legacy accessibility pane uses the file drag preview.
struct PermissionGuideBar: View {
    nonisolated static let height: CGFloat = 64
    static let closeArea: CGFloat = 44
    static let shadowInset: CGFloat = 12
    let icon: NSImage
    let hint: String
    let width: CGFloat
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 13, style: .continuous)
        HStack(spacing: 10) {
            Image(nsImage: icon).resizable().frame(width: 46, height: 46)
            VStack(alignment: .leading, spacing: 3) {
                Text("Pickly").font(.system(size: 16, weight: .semibold))
                Text(hint).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(2).minimumScaleFactor(0.9)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.leading, 10).padding(.trailing, Self.closeArea)
        .frame(width: width, height: Self.height)
        .background {
            shape.fill(LinearGradient(colors: scheme == .dark
                ? [Color(white: 0.28), Color(white: 0.19)]
                : [.white, Color(red: 0.94, green: 0.96, blue: 1)], startPoint: .top, endPoint: .bottom))
        }
        .overlay { shape.strokeBorder(Color.blue.opacity(scheme == .dark ? 0.8 : 0.55), lineWidth: 1.25) }
        .compositingGroup()
    }

    @MainActor
    func preview(scheme: ColorScheme, scale: CGFloat) -> NSImage? {
        let renderer = ImageRenderer(content: self
            .shadow(color: .black.opacity(0.26), radius: 5, y: 3)
            .padding(Self.shadowInset)
            .environment(\.colorScheme, scheme))
        renderer.scale = scale
        return renderer.nsImage
    }
}

private struct AppDragSource: NSViewRepresentable {
    let app: URL
    let bar: PermissionGuideBar
    let scheme: ColorScheme
    @Binding var dragging: Bool
    let onDrop: () -> Void

    func makeNSView(context: Context) -> AppFileDragView {
        AppFileDragView(app: app, bar: bar, scheme: scheme, onDragging: { dragging = $0 }, onDrop: onDrop)
    }
    func updateNSView(_ view: AppFileDragView, context: Context) {
        view.scheme = scheme
        view.bar = bar
    }
}

final class AppFileDragView: NSView, NSDraggingSource {
    private let app: URL
    var bar: PermissionGuideBar
    var scheme: ColorScheme
    private let onDragging: (Bool) -> Void
    private let onDrop: () -> Void
    private var grabPoint: CGPoint?

    init(app: URL, bar: PermissionGuideBar, scheme: ColorScheme,
         onDragging: @escaping (Bool) -> Void, onDrop: @escaping () -> Void) {
        self.app = app
        self.bar = bar
        self.scheme = scheme
        self.onDragging = onDragging
        self.onDrop = onDrop
        super.init(frame: .zero)
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
        setAccessibilityLabel("将 Pickly 拖入授权列表，也可点列表下方的加号添加")
        toolTip = "拖动 Pickly 到授权列表"
    }

    required init?(coder: NSCoder) { nil }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }

    func dragItem(at point: CGPoint, grabbedAt start: CGPoint) -> NSDraggingItem? {
        guard let preview = bar.preview(scheme: scheme, scale: window?.backingScaleFactor ?? 2) else { return nil }
        let item = NSDraggingItem(pasteboardWriter: app as NSURL)
        // Keep the original point under the pointer, including grabs at either end.
        let inset = PermissionGuideBar.shadowInset
        let origin = CGPoint(x: point.x - start.x - inset, y: point.y - start.y - inset)
        item.setDraggingFrame(CGRect(origin: origin, size: preview.size), contents: preview)
        return item
    }

    override func mouseDown(with event: NSEvent) {
        grabPoint = convert(event.locationInWindow, from: nil)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start = grabPoint,
              let item = dragItem(at: convert(event.locationInWindow, from: nil), grabbedAt: start) else { return }
        grabPoint = nil
        let session = beginDraggingSession(with: [item], event: event, source: self)
        session.animatesToStartingPositionsOnCancelOrFail = true
    }

    func draggingSession(_ session: NSDraggingSession, willBeginAt screenPoint: NSPoint) {
        onDragging(true)
    }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        onDragging(false)
        if !operation.isEmpty { onDrop() }
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        .copy
    }
}

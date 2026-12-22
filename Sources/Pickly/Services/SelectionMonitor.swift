import AppKit
import Carbon.HIToolbox

@MainActor
protocol SelectionMonitoring: AnyObject {
    var hasStarted: Bool { get }
    func start()
    func stop()
    func interrupt()
    func applicationChanged(to pid: pid_t?)
}

@MainActor
final class SelectionMonitor: SelectionMonitoring {
    private let reader: any AccessibilitySelectionReading
    private let onSelection: @MainActor (SelectedTextContext) async -> CGRect?
    private let onDismiss: () -> Void
    var onEscape: (() -> Void)?
    var onPointerExit: (() -> Void)?
    private var gestureMonitor: Any?
    private var movementMonitors: [Any] = []
    var hasStarted: Bool { gestureMonitor != nil }
    private var trackedSelection: (anchor: CGPoint, bar: CGRect)?
    private var pendingDismissal: Task<Void, Never>?
    private(set) var pendingInspection: Task<Void, Never>?
    private var sourcePID: pid_t?
    private var mouseDownPoint: CGPoint?
    private let mouseLocation: () -> CGPoint
    private let frontmostApp: () -> NSRunningApplication?
    private let allowsApp: (String?) -> Bool
    private let exitDelay: () -> Duration

    init(
        reader: any AccessibilitySelectionReading,
        mouseLocation: @escaping () -> CGPoint = { NSEvent.mouseLocation },
        frontmostApp: @escaping () -> NSRunningApplication? = { NSWorkspace.shared.frontmostApplication },
        allowsApp: @escaping (String?) -> Bool = { _ in true },
        exitDelay: @escaping () -> Duration = { SelectionAutoDismissPolicy.exitDelay },
        onSelection: @escaping @MainActor (SelectedTextContext) async -> CGRect?,
        onDismiss: @escaping () -> Void
    ) {
        self.reader = reader
        self.mouseLocation = mouseLocation
        self.frontmostApp = frontmostApp
        self.allowsApp = allowsApp
        self.exitDelay = exitDelay
        self.onSelection = onSelection
        self.onDismiss = onDismiss
    }

    func start() {
        guard !hasStarted, reader.isTrusted() else { return }
        let events: NSEvent.EventTypeMask = [.leftMouseDown, .leftMouseUp, .keyDown]
        guard let global = NSEvent.addGlobalMonitorForEvents(matching: events, handler: { [weak self] event in
            guard let self else { return }
            switch event.type {
            case .leftMouseDown: self.mouseDown(at: self.eventLocation(event))
            case .leftMouseUp:
                self.mouseUp(at: self.eventLocation(event), clickCount: event.clickCount,
                             shift: event.modifierFlags.contains(.shift))
            case .keyDown:
                if event.modifierFlags.contains(.command),
                   event.keyCode == kVK_ANSI_C || event.keyCode == kVK_ANSI_X {
                    SublimeSelectionReader.userWillCopy()
                }
                self.keyDown(keyCode: event.keyCode)
            default: break
            }
        }) else { return }
        gestureMonitor = global
    }

    // Idle Pickly doesn't need a callback for every mouse move across the desktop.
    private func trackPointer() {
        guard hasStarted, movementMonitors.isEmpty else { return }
        if let global = NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved, handler: { [weak self] _ in
            self?.observeMouse()
        }) {
            movementMonitors.append(global)
        }
        // Global monitors don't receive events inside our own panel.
        if let local = NSEvent.addLocalMonitorForEvents(matching: .mouseMoved, handler: { [weak self] event in
            self?.observeMouse()
            return event
        }) {
            movementMonitors.append(local)
        }
    }

    private func eventLocation(_ event: NSEvent) -> CGPoint {
        // The cursor can already have moved when the main thread handles a queued down/up pair.
        guard let point = event.cgEvent?.location, let primary = NSScreen.screens.first else {
            return mouseLocation()
        }
        return Self.screenPoint(point, primaryTop: primary.frame.maxY)
    }

    static func screenPoint(_ point: CGPoint, primaryTop: CGFloat) -> CGPoint {
        CGPoint(x: point.x, y: primaryTop - point.y)
    }

    func applicationChanged(to pid: pid_t?) {
        // Keep a new drag that activated the target app, but discard the previous app's results.
        if let sourcePID, sourcePID != pid { dismissAndCancelAutoDismiss() }
    }

    func stop() {
        if let gestureMonitor { NSEvent.removeMonitor(gestureMonitor) }
        gestureMonitor = nil
        interrupt()
    }

    func interrupt() {
        mouseDownPoint = nil
        dismissAndCancelAutoDismiss()
    }

    private var canMonitorGesture: Bool {
        reader.isTrusted() && !reader.secureInputEnabled()
    }

    private func canInspect(_ app: NSRunningApplication?) -> Bool {
        allowsApp(app?.bundleIdentifier) && !reader.secureInputEnabled() && reader.canControl(app?.bundleIdentifier)
    }

    func cancelAutoDismiss() {
        pendingInspection?.cancel()
        pendingInspection = nil
        cancelPendingDismissal()
        movementMonitors.forEach(NSEvent.removeMonitor)
        movementMonitors.removeAll()
        trackedSelection = nil
        sourcePID = nil
    }

    private func cancelPendingDismissal() {
        pendingDismissal?.cancel()
        pendingDismissal = nil
    }

    func mouseDown(at point: CGPoint) {
        // A click-through drag can still report the previous app here. Only
        // remember the point; inspectSelection checks the destination on mouse-up.
        mouseDownPoint = canMonitorGesture ? point : nil
        dismissAndCancelAutoDismiss()
    }

    func mouseUp(at point: CGPoint, clickCount: Int, shift: Bool) {
        guard let start = mouseDownPoint else { return }
        mouseDownPoint = nil
        // A plain click can leave a previous keyboard selection visible to accessibility.
        guard clickCount > 1 || shift || hypot(start.x - point.x, start.y - point.y) >= 3 else { return }
        inspectSelection(at: point, from: start)
    }

    func keyDown(keyCode: UInt16) {
        mouseDownPoint = nil
        let shouldDismiss = keyCode == 53 || trackedSelection != nil
        cancelAutoDismiss()
        if keyCode == 53, let onEscape { onEscape() }
        else if shouldDismiss { onDismiss() }
    }

    private func inspectSelection(at point: CGPoint, from start: CGPoint) {
        pendingInspection?.cancel()
        cancelPendingDismissal()
        let app = frontmostApp()
        guard canInspect(app) else { return }
        let pid = app?.processIdentifier
        sourcePID = pid
        let sublime = app?.bundleIdentifier == SublimeSelectionReader.bundleID
        let released = ContinuousClock.now
        pendingInspection = Task { [weak self] in
            // A revoked permission or lost focus can end this read between retries.
            // A cancelled task no longer owns the current gesture.
            defer {
                if !Task.isCancelled {
                    self?.pendingInspection = nil
                    if self?.trackedSelection == nil { self?.sourcePID = nil }
                }
            }
            // Give fast editors a frame to publish the selection. Keep the later
            // opportunities for slow web views, without adding AX time to each wait.
            let attempts: [Int] = sublime ? [32] : [18, 60, 140, 280, 500]
            for offset in attempts {
                do {
                    try await Task.sleep(until: released + .milliseconds(offset), tolerance: .milliseconds(1))
                } catch { return }
                guard let self, !Task.isCancelled,
                      self.frontmostApp()?.processIdentifier == pid, self.canInspect(app) else { return }
                let result = await self.reader.currentSelection(at: point)
                guard !Task.isCancelled, self.frontmostApp()?.processIdentifier == pid,
                      self.canInspect(app) else { return }
                let selection: SelectedTextContext?
                switch result {
                case .blocked:
                    self.cancelAutoDismiss()
                    return
                case .selected(let context): selection = context
                case .empty:
                    guard sublime, let app else { continue }
                    selection = await SublimeSelectionReader.selection(in: app, at: point)
                    guard !Task.isCancelled, self.frontmostApp()?.processIdentifier == pid,
                          self.canInspect(app) else { return }
                }
                if let selection {
                    await self.showActions(for: selection.withDragBounds(from: start))
                    return
                }
            }
            self?.dismissAndCancelAutoDismiss()
        }
    }

    func showActions(for context: SelectedTextContext) async {
        // Keep the task cancellable through the asynchronous paste eligibility check.
        let frame = await onSelection(context)
        guard !Task.isCancelled else { return }
        pendingInspection = nil
        cancelAutoDismiss()
        guard let frame else { return }
        sourcePID = frontmostApp()?.processIdentifier
        trackedSelection = (context.anchorPoint, frame)
        trackPointer()
        observeMouse()
    }

    private var pointerIsOutside: Bool {
        guard let trackedSelection else { return false }
        return SelectionAutoDismissPolicy.shouldDismiss(
            mouseLocation: mouseLocation(),
            selectionAnchor: trackedSelection.anchor,
            barFrame: trackedSelection.bar
        )
    }

    func observeMouse() {
        guard trackedSelection != nil else { return }
        guard pointerIsOutside else {
            cancelPendingDismissal()
            return
        }
        guard pendingDismissal == nil else { return }
        let delay = exitDelay()
        pendingDismissal = Task { [weak self] in
            do {
                try await Task.sleep(for: delay)
            } catch { return }
            guard let self, !Task.isCancelled else { return }
            self.pendingDismissal = nil
            if self.pointerIsOutside {
                self.cancelAutoDismiss()
                (self.onPointerExit ?? self.onDismiss)()
            }
        }
    }

    private func dismissAndCancelAutoDismiss() {
        cancelAutoDismiss()
        onDismiss()
    }
}

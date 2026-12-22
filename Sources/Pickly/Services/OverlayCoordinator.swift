import AppKit
import SwiftUI

@MainActor
final class OverlayCoordinator {
    var onActionsEnded: (() -> Void)?
    private let panel = OverlayPanel()
    private let translationPanel = OverlayPanel(resizable: true)
    private let windowState: TranslationWindowState
    private var translationJob: TranslationJob?
    private var chatTask: Task<Void, Never>?
    private var copyTask: Task<Void, Never>?

    private let settings: BarSettings

    init(settings: BarSettings, defaults: UserDefaults = .standard) {
        self.settings = settings
        windowState = TranslationWindowState(defaults: defaults)
        translationPanel.onResize = { [weak windowState] size in windowState?.remember(size) }
    }

    func showActions(for context: SelectedTextContext) async -> CGRect? {
        guard let source = NSWorkspace.shared.frontmostApplication else { return nil }
        let link = WebLink.url(for: context.text)
        let pasteTarget = settings.hidden.contains(.paste) ? nil
            : await SelectionProbe.shared.pasteTarget(for: context, in: source)
        guard !Task.isCancelled, source.isActive, AccessibilitySelectionReader.canRead(in: source) else { return nil }
        let actions = settings.visibleActions(hasLink: link != nil, canPaste: pasteTarget != nil)
        guard !actions.isEmpty else {
            hide()
            return nil
        }
        if !windowState.isPinned { closeTranslation() }
        let screen = visibleFrame(at: context.anchorPoint)
        let bar = ActionBarView(actions: actions, iconSize: settings.iconSize, defaultSearch: settings.defaultSearch,
                                availableSize: screen.insetBy(dx: 8, dy: 8).size) { [weak self] action in
            guard let self else { return }
            guard AccessibilitySelectionReader.canRead(in: source), source.isActive else {
                self.hide()
                return
            }
            switch action {
            case .copy:
                self.hide()
                self.copyTask?.cancel()
                self.copyTask = SelectionClipboard.copy(context)
            case .paste:
                self.hide()
                if pasteTarget?.paste() != true { NSSound.beep() }
            case .openLink:
                if let link { self.open(link) }
            case .search(let destination):
                guard self.settings.order.contains(action), !self.settings.hidden.contains(action),
                      let url = destination.url(for: context.text) else { self.hide(); return }
                self.open(url)
            case .translate:
                self.showTranslation(for: context)
            case .chat(let destination):
                let newChat = (NSApp.currentEvent?.modifierFlags ?? NSEvent.modifierFlags).contains(.option)
                self.hide()
                self.chatTask?.cancel()
                self.chatTask = Task { await ChatDraft.add(context, to: destination, newChat: newChat) }
            }
        }
        let origin = Self.origin(for: bar.size, near: context.anchorPoint, in: screen,
                                 selection: context.screenRect,
                                 avoiding: windowState.isPinned ? translationPanel.frame : nil)
        panel.present(bar, frame: CGRect(origin: origin, size: bar.size), fadeIn: true)
        return panel.frame
    }

    func showTranslation(for context: SelectedTextContext) {
        let pointer = NSEvent.mouseLocation
        hideBar()
        translationJob?.cancel()
        let job = TranslationJob(context: context)
        translationJob = job
        let host = TranslationHostView(job: job, windowState: windowState, onHeightChange: { [weak self] height in
            guard let self, self.translationJob === job, self.windowState.manualSize == nil,
                  !self.translationPanel.inLiveResize, let screen = self.translationPanel.screen else { return }
            var base = self.translationPanel.frame
            base.size.width = self.windowState.size(in: screen.visibleFrame).width
            let frame = Self.translationFrame(resizing: base, to: height, in: screen.visibleFrame)
            guard frame != self.translationPanel.frame else { return }
            self.translationPanel.setFrame(frame, display: true)
            self.translationPanel.invalidateShadow()
        }, onDismiss: { [weak self] in
            guard self?.translationJob === job else { return }
            self?.closeTranslation()
        })
        var frame = translationPanel.frame
        if !windowState.isPinned || !translationPanel.isVisible {
            let screen = visibleFrame(at: pointer)
            let size = windowState.size(in: screen)
            frame = CGRect(origin: Self.translationOrigin(for: size, near: pointer, in: screen), size: size)
        }
        translationPanel.present(host, frame: frame)
    }

    private func closeTranslation() {
        guard let job = translationJob else { return }
        job.cancel()
        translationJob = nil
        translationPanel.dismiss()
        windowState.isPinned = false
    }

    func hideBar(animated: Bool = false) {
        guard panel.isVisible else { return }
        onActionsEnded?()
        panel.dismiss(animated: animated)
    }

    func hide(includingPinned: Bool = false) {
        hideBar()
        if includingPinned || !windowState.isPinned { closeTranslation() }
    }

    func cancelActions() {
        chatTask?.cancel()
        copyTask?.cancel()
        hide(includingPinned: true)
    }

    private func open(_ url: URL) {
        NSWorkspace.shared.open(url)
        hide()
    }

    private func visibleFrame(at point: CGPoint) -> CGRect {
        (NSScreen.screens.first { $0.frame.contains(point) } ?? NSScreen.main)?.visibleFrame
            ?? CGRect(origin: .zero, size: TranslationCardView.initialSize)
    }

    // Keep the toolbar where the user placed it, growing downwards whenever possible.
    static func translationFrame(resizing frame: CGRect, to height: CGFloat, in visibleFrame: CGRect) -> CGRect {
        let bounds = visibleFrame.insetBy(dx: 8, dy: 8)
        let size = CGSize(width: frame.width, height: min(max(height, 104), 420, bounds.height))
        let origin = CGPoint(x: frame.minX, y: frame.maxY - size.height)
        return CGRect(origin: clamped(origin, size: size, in: bounds), size: size)
    }

    static func translationOrigin(for size: CGSize, near pointer: CGPoint, in visibleFrame: CGRect) -> CGPoint {
        let gap: CGFloat = 16
        let bounds = visibleFrame.insetBy(dx: 8, dy: 8)
        // On narrow displays neither side may fit. Prefer the side with more room.
        let useRight = pointer.x + gap + size.width <= bounds.maxX || pointer.x <= bounds.midX
        let origin = CGPoint(x: useRight ? pointer.x + gap : pointer.x - gap - size.width,
                             y: pointer.y - size.height / 2)
        return clamped(origin, size: size, in: bounds)
    }

    static func origin(for panelSize: CGSize, near anchorPoint: CGPoint, in visibleFrame: CGRect,
                       selection: CGRect = .zero, avoiding pinned: CGRect? = nil) -> CGPoint {
        let bounds = visibleFrame.insetBy(dx: 8, dy: 8)
        let gap: CGFloat = 16
        let x = anchorPoint.x - panelSize.width / 2
        let above = CGPoint(x: x, y: anchorPoint.y + gap)
        let below = CGPoint(x: x, y: anchorPoint.y - panelSize.height - gap)
        // A reverse drag ends on the top line. Prefer its outer edge, without
        // another accessibility round trip to get the bounds of the selection.
        let preferAbove = selection.height > 4 && anchorPoint.y > selection.midY
        let candidates = (preferAbove ? [above, below] : [below, above]).map {
            CGRect(origin: clamped($0, size: panelSize, in: bounds), size: panelSize)
        }
        let clear = candidates.filter { !$0.insetBy(dx: -4, dy: -4).contains(anchorPoint) }
        return (clear.first { rect in pinned.map { !rect.intersects($0) } ?? true }
                ?? clear.first ?? candidates[0]).origin
    }

    private static func clamped(_ origin: CGPoint, size: CGSize, in bounds: CGRect) -> CGPoint {
        return CGPoint(x: min(max(origin.x, bounds.minX), bounds.maxX - size.width),
                       y: min(max(origin.y, bounds.minY), bounds.maxY - size.height))
    }
}

private final class OverlayPanel: NSPanel, NSWindowDelegate {
    var onResize: ((CGSize) -> Void)?
    private var sizeBeforeResize: CGSize?

    init(resizable: Bool = false) {
        super.init(
            contentRect: .zero,
            styleMask: resizable ? [.borderless, .nonactivatingPanel, .resizable] : [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        if resizable { delegate = self }
        animationBehavior = .none
        isFloatingPanel = true
        acceptsMouseMovedEvents = true
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        hasShadow = false
        backgroundColor = .clear
        isOpaque = false
    }

    func windowWillResize(_ sender: NSWindow, to proposed: NSSize) -> NSSize {
        let minimum = TranslationWindowState.minimumSize
        return CGSize(width: max(proposed.width, minimum.width), height: max(proposed.height, minimum.height))
    }

    func windowWillStartLiveResize(_ notification: Notification) {
        sizeBeforeResize = frame.size
    }

    func windowDidEndLiveResize(_ notification: Notification) {
        defer { sizeBeforeResize = nil }
        guard let sizeBeforeResize, sizeBeforeResize != frame.size else { return }
        onResize?(frame.size)
    }

    func present<Content: View>(_ content: Content, frame: CGRect, fadeIn: Bool = false) {
        let host = NSHostingView(rootView: content)
        host.sizingOptions = []
        host.frame = CGRect(origin: .zero, size: frame.size)
        contentView = host
        setFrame(frame, display: true)
        ignoresMouseEvents = false
        hasShadow = true
        invalidateShadow()
        let animate = fadeIn && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        alphaValue = animate ? 0.65 : 1
        orderFrontRegardless()
        if animate { fade(to: 1) }
    }

    func dismiss(animated: Bool = false) {
        ignoresMouseEvents = true
        if animated && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            fade(to: 0)
        } else {
            orderOut(nil)
            contentView = nil
        }
    }

    private func fade(to opacity: CGFloat) {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.09
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            animator().alphaValue = opacity
        } completionHandler: { [weak self, weak host = contentView] in
            MainActor.assumeIsolated {
                guard let self, let host, self.contentView === host, opacity == 0 else { return }
                self.dismiss()
            }
        }
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

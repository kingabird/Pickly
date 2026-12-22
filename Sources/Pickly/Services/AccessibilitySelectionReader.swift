import AppKit
import Carbon
@preconcurrency import ApplicationServices

enum SelectionReadResult: Sendable {
    case selected(SelectedTextContext)
    case empty
    // A protected control must never fall through to the Sublime clipboard workaround.
    case blocked
}

protocol AccessibilitySelectionReading {
    func isTrusted() -> Bool
    var controlAccess: ControlAccess { get }
    func canControl(_ bundleID: String?) -> Bool
    func secureInputEnabled() -> Bool
    func requestTrust()
    @MainActor func currentSelection(at pointer: CGPoint?) async -> SelectionReadResult
}

// AX calls can block until the other app responds. Serialize them away from
// AppKit so mouse-down and app changes can still cancel an in-flight read.
actor SelectionProbe {
    static let shared = SelectionProbe()

    func read(in source: NSRunningApplication, pointer: CGPoint, primaryTop: CGFloat) -> SelectionReadResult {
        guard !Task.isCancelled, source.isActive, AccessibilitySelectionReader.canRead(in: source) else { return .blocked }
        let app = AXUIElementCreateApplication(source.processIdentifier)
        AXUIElementSetMessagingTimeout(app, 0.2)
        return AccessibilitySelectionReader().read(app, at: pointer, primaryTop: primaryTop)
    }
}

struct AccessibilitySelectionReader: AccessibilitySelectionReading {
    func secureInputEnabled() -> Bool { IsSecureEventInputEnabled() }

    func isTrusted() -> Bool {
        AXIsProcessTrusted()
    }

    var controlAccess: ControlAccess { ControlPermission.scope }

    func canControl(_ bundleID: String?) -> Bool {
        ControlPermission.canControl(bundleID)
    }

    static func canRead(in app: NSRunningApplication) -> Bool {
        !IsSecureEventInputEnabled() && ControlPermission.canControl(app.bundleIdentifier)
    }

    func requestTrust() {
        AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
    }

    @MainActor func currentSelection(at pointer: CGPoint?) async -> SelectionReadResult {
        guard let front = NSWorkspace.shared.frontmostApplication else { return .blocked }
        if let pointer {
            return await SelectionProbe.shared.read(in: front, pointer: pointer, primaryTop: desktopTop)
        }
        guard Self.canRead(in: front) else { return .blocked }
        let app = AXUIElementCreateApplication(front.processIdentifier)
        AXUIElementSetMessagingTimeout(app, 0.2)
        return read(app, at: nil, primaryTop: desktopTop)
    }

    fileprivate func read(_ app: AXUIElement, at pointer: CGPoint?, primaryTop: CGFloat) -> SelectionReadResult {
        let focus = axElement(from: attributeValue(kAXFocusedUIElementAttribute, of: app))
        guard !Task.isCancelled else { return .blocked }
        var hit: AXUIElement?
        if let pointer {
            AXUIElementCopyElementAtPosition(app, Float(pointer.x), Float(primaryTop - pointer.y), &hit)
        }
        return inspect(focus: focus, hit: hit, at: pointer)
    }

    // Inspect both paths before reading text. A composer can retain focus while the
    // user selects a message in a different part of a web view.
    func inspect(focus: AXUIElement?, hit: AXUIElement?, at pointer: CGPoint?) -> SelectionReadResult {
        guard let hits = accessiblePath(from: hit) else { return .blocked }
        // A drag can end just outside the text. Mail and web views may expose
        // the selection on a parent of the focused element rather than the hit.
        var candidates = hits
        if let focus, !hits.contains(focus) {
            guard let focused = accessiblePath(from: focus) else { return .blocked }
            candidates += focused.filter { !hits.contains($0) }
        }
        for element in candidates {
            guard !Task.isCancelled else { return .blocked }
            if let context = selection(in: element, at: pointer) { return .selected(context) }
        }
        return .empty
    }

    func isSecure(_ element: AXUIElement?) -> Bool {
        accessiblePath(from: element) == nil
    }

    // Nested HTML spans and links may expose the selection only on their web area.
    // Bound the walk to the hit view's own ancestry, never search other controls.
    private func accessiblePath(from element: AXUIElement?) -> [AXUIElement]? {
        var path: [AXUIElement] = []
        var node = element
        for _ in 0..<12 {
            guard !Task.isCancelled else { return nil }
            guard let current = node, !path.contains(current) else { break }
            if attributeValue(kAXSubroleAttribute, of: current) as? String == kAXSecureTextFieldSubrole {
                return nil
            }
            let role = attributeValue(kAXRoleAttribute, of: current) as? String
            if role == kAXWindowRole || role == kAXApplicationRole { break }
            path.append(current)
            if role == "AXWebArea" { break }
            node = axElement(from: attributeValue(kAXParentAttribute, of: current))
        }
        return path
    }

    func selection(in element: AXUIElement, at pointer: CGPoint?) -> SelectedTextContext? {
        let plain = attributeValue(kAXSelectedTextAttribute, of: element) as? String
        let markers = markerRange(from: attributeValue(kAXSelectedTextMarkerRangeAttribute, of: element))
        var text = plain
        if text?.isEmpty ?? true, let markers {
            text = Self.parameterizedValue(kAXStringForTextMarkerRangeParameterizedAttribute, markers, of: element) as? String
        }
        // A pointer anchors the bar. Only ask the other process for a numeric
        // range when text is missing or we still need to compute the bounds.
        let range = pointer == nil || (text?.isEmpty ?? true)
            ? axValue(from: attributeValue(kAXSelectedTextRangeAttribute, of: element)) : nil
        if text?.isEmpty ?? true, let range {
            var indices = CFRange()
            if AXValueGetValue(range, .cfRange, &indices), indices.location >= 0, indices.length > 0 {
                text = Self.parameterizedValue(kAXStringForRangeParameterizedAttribute, range, of: element) as? String
            }
        }
        guard let text, !text.isEmpty else { return nil }

        // Mouse selections already have a reliable anchor, even without AXBoundsForRange.
        var rect: CGRect?
        if pointer == nil {
            if let range { rect = bounds(kAXBoundsForRangeParameterizedAttribute, range, in: element) }
            if rect == nil, let markers {
                rect = bounds(kAXBoundsForTextMarkerRangeParameterizedAttribute, markers, in: element)
            }
        }
        let fallback = pointer ?? NSEvent.mouseLocation
        return SelectedTextContext.make(
            text: text,
            screenRect: rect ?? CGRect(origin: fallback, size: .zero),
            anchorPoint: pointer,
            paragraphs: SelectionParagraphSource(element: element, markers: markers)
        )
    }

    fileprivate func isEmptyParagraph(_ raw: CFTypeRef?) -> Bool {
        guard let node = axElement(from: raw),
              let parent = axElement(from: attributeValue(kAXParentAttribute, of: node)) else { return false }
        return attributeValue(kAXSubroleAttribute, of: parent) as? String == kAXEmptyGroupSubrole
    }

    private func attributeValue(_ attribute: String, of element: AXUIElement) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else {
            return nil
        }
        return value
    }

    fileprivate static func parameterizedValue(_ attribute: String, _ parameter: CFTypeRef, of element: AXUIElement) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyParameterizedAttributeValue(
            element, attribute as CFString, parameter, &value
        ) == .success else { return nil }
        return value
    }

    private func bounds(_ attribute: String, _ range: CFTypeRef, in element: AXUIElement) -> CGRect? {
        let value = Self.parameterizedValue(attribute, range, of: element)
        guard let boundsValue = axValue(from: value) else { return nil }
        var bounds = CGRect.zero
        guard AXValueGetValue(boundsValue, .cgRect, &bounds), !bounds.isEmpty, !bounds.isInfinite else { return nil }
        return appKitRect(from: bounds)
    }

    // Accessibility uses the top-left of the primary display, including on stacked monitors.
    private var desktopTop: CGFloat { NSScreen.screens.first?.frame.maxY ?? 0 }

    private func appKitRect(from accessibilityRect: CGRect) -> CGRect {
        return CGRect(
            x: accessibilityRect.minX,
            y: desktopTop - accessibilityRect.maxY,
            width: accessibilityRect.width,
            height: accessibilityRect.height
        )
    }

    private func axElement(from value: CFTypeRef?) -> AXUIElement? {
        guard let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return unsafeDowncast(value, to: AXUIElement.self)
    }

    private func markerRange(from value: CFTypeRef?) -> AXTextMarkerRange? {
        guard let value, CFGetTypeID(value) == AXTextMarkerRangeGetTypeID() else { return nil }
        return unsafeDowncast(value, to: AXTextMarkerRange.self)
    }

    private func axValue(from value: CFTypeRef?) -> AXValue? {
        guard let value, CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        return unsafeDowncast(value, to: AXValue.self)
    }
}

/// Keep the original selection's markers even if focus moves to a chat input.
/// Resolve paragraph boundaries off the main actor when an action needs them.
actor SelectionParagraphSource: Equatable {
    private let element: AXUIElement
    private let selection: AXTextMarkerRange

    init?(element: AXUIElement, markers: AXTextMarkerRange?) {
        guard let markers else { return nil }
        self.element = element
        self.selection = markers
    }

    static func == (lhs: SelectionParagraphSource, rhs: SelectionParagraphSource) -> Bool {
        lhs === rhs
    }

    func restore(_ text: String) -> String {
        // Chromium exposes anchor and focus in drag order, even though the selected
        // string is in document order. A backward drag starts at the *end* of the text.
        let endpoints = [AXTextMarkerRangeCopyStartMarker(selection), AXTextMarkerRangeCopyEndMarker(selection)]
        guard let rawRange = value(kAXTextMarkerRangeForUnorderedTextMarkersParameterizedAttribute, endpoints as CFArray),
              CFGetTypeID(rawRange) == AXTextMarkerRangeGetTypeID() else { return text }
        let ordered = unsafeDowncast(rawRange, to: AXTextMarkerRange.self)
        guard let marked = value(kAXStringForTextMarkerRangeParameterizedAttribute, ordered) as? String,
              marked.utf16.elementsEqual(text.utf16) else { return text }

        var marker = AXTextMarkerRangeCopyStartMarker(ordered)
        let deadline = ContinuousClock.now + .seconds(1)
        return SelectionParagraphs.restore(in: text, isEmptyBlock: {
            let node = value(kAXUIElementForTextMarkerParameterizedAttribute, marker)
            return AccessibilitySelectionReader().isEmptyParagraph(node)
        }) { remaining in
            guard !Task.isCancelled, ContinuousClock.now < deadline,
                  let raw = value(kAXNextParagraphEndTextMarkerForTextMarkerParameterizedAttribute, marker),
                  CFGetTypeID(raw) == AXTextMarkerGetTypeID() else { return nil }
            let next = unsafeDowncast(raw, to: AXTextMarker.self)
            let span = AXTextMarkerRangeCreate(nil, marker, next)
            // A partial final paragraph can extend beyond the selection. Don't fetch it.
            guard let length = value(kAXLengthForTextMarkerRangeParameterizedAttribute, span) as? Int,
                  length > 0, length < remaining,
                  let part = value(kAXStringForTextMarkerRangeParameterizedAttribute, span) as? String,
                  part.utf16.count == length else { return nil }
            marker = next
            return part
        }
    }

    private func value(_ attribute: String, _ parameter: CFTypeRef) -> CFTypeRef? {
        AccessibilitySelectionReader.parameterizedValue(attribute, parameter, of: element)
    }
}

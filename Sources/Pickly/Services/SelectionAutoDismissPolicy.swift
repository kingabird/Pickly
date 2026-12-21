import CoreGraphics

enum SelectionAutoDismissPolicy {
    /// Keeps the selected text and the bar above it within one interaction area.
    static let exitTolerance: CGFloat = 100
    static let exitDelay: Duration = .milliseconds(400)

    static func shouldDismiss(mouseLocation: CGPoint, selectionAnchor: CGPoint, barFrame: CGRect = .zero) -> Bool {
        // Include the diagonal path from the selection to either end of a long bar.
        if !barFrame.isEmpty {
            let corridor = barFrame.union(CGRect(origin: selectionAnchor, size: .zero)).insetBy(dx: -6, dy: -6)
            if corridor.contains(mouseLocation) { return false }
        }
        let interactionRect = CGRect(
            x: selectionAnchor.x - exitTolerance,
            y: selectionAnchor.y - exitTolerance,
            width: exitTolerance * 2,
            height: exitTolerance * 2
        )
        return !(mouseLocation.x >= interactionRect.minX &&
                 mouseLocation.x <= interactionRect.maxX &&
                 mouseLocation.y >= interactionRect.minY &&
                 mouseLocation.y <= interactionRect.maxY)
    }
}

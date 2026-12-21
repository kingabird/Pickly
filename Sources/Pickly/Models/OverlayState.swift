import CoreGraphics
import Foundation

struct SelectedTextContext: Equatable, Sendable {
    let sourceText: String
    let paragraphs: SelectionParagraphSource?
    var text: String { sourceText.trimmingCharacters(in: .whitespacesAndNewlines) }
    let screenRect: CGRect
    let anchorPoint: CGPoint

    static func make(
        text: String, screenRect: CGRect, anchorPoint: CGPoint? = nil,
        paragraphs: SelectionParagraphSource? = nil
    ) -> SelectedTextContext? {
        let normalized = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty else { return nil }
        return SelectedTextContext(
            sourceText: text,
            paragraphs: paragraphs,
            screenRect: screenRect,
            anchorPoint: anchorPoint ?? CGPoint(x: screenRect.midX, y: screenRect.midY)
        )
    }

    func anchored(at point: CGPoint) -> SelectedTextContext {
        SelectedTextContext(sourceText: sourceText, paragraphs: paragraphs, screenRect: screenRect, anchorPoint: point)
    }

    func withDragBounds(from start: CGPoint) -> SelectedTextContext {
        guard screenRect.isEmpty else { return self }
        let bounds = CGRect(x: min(start.x, anchorPoint.x), y: min(start.y, anchorPoint.y),
                            width: abs(anchorPoint.x - start.x), height: abs(anchorPoint.y - start.y))
        return SelectedTextContext(sourceText: sourceText, paragraphs: paragraphs, screenRect: bounds, anchorPoint: anchorPoint)
    }
}

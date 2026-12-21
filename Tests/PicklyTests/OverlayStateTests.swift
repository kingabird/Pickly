import CoreGraphics
import Testing
@testable import Pickly

struct OverlayStateTests {
    @Test func normalizesWhitespaceAndRejectsEmptySelection() {
        #expect(SelectedTextContext.make(text: "  hello  ", screenRect: .zero)?.text == "hello")
        #expect(SelectedTextContext.make(text: " \n ", screenRect: .zero) == nil)
    }

    @Test func preservesMultilineSelectionForTranslation() {
        let context = SelectedTextContext.make(text: "first\nsecond", screenRect: .zero)
        #expect(context?.text == "first\nsecond")
    }

    @Test func usesMouseUpLocationAsTheOverlayAnchor() {
        let selectionRect = CGRect(x: 100, y: 200, width: 40, height: 20)
        let mouseUpLocation = CGPoint(x: 412, y: 298)
        let context = SelectedTextContext.make(
            text: "hello",
            screenRect: selectionRect,
            anchorPoint: mouseUpLocation
        )

        #expect(context?.anchorPoint == mouseUpLocation)
    }

    @Test func dragBoundsRetainOriginalTextAndAnchor() throws {
        let context = try #require(SelectedTextContext.make(text: "hello", screenRect: .zero,
                                                            anchorPoint: CGPoint(x: 100, y: 300)))
        let reverse = context.withDragBounds(from: CGPoint(x: 250, y: 200))
        #expect(reverse.sourceText == context.sourceText)
        #expect(reverse.anchorPoint == context.anchorPoint)
        #expect(reverse.screenRect == CGRect(x: 100, y: 200, width: 150, height: 100))
    }
}

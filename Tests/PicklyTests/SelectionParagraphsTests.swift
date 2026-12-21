import Testing
@testable import Pickly

struct SelectionParagraphsTests {
    private func restore(_ text: String, paragraphs: [String]) -> String {
        var iterator = paragraphs.makeIterator()
        return SelectionParagraphs.restore(in: text) { _ in iterator.next() }
    }

    @Test func restoresOnlyLineBreaksAndKeepsBlankLines() async throws {
        let blocks = ["Ready 🚀", "• See PopClip", "• Delay", "\n", "\n", "23 tests passed."]
        let source = restore(blocks.joined(), paragraphs: blocks)
        #expect(source == "Ready 🚀\n• See PopClip\n• Delay\n\n23 tests passed.")
        let result = try await TranslationLayout(source).translate { $0.map { $0.uppercased() } }
        #expect(result == "READY 🚀\n• SEE POPCLIP\n• DELAY\n\n23 TESTS PASSED.")
    }

    @Test func paseoSelectionKeepsTheTwoOriginalParagraphs() {
        let first = "确认 Sublime Text 划词弹条已恢复正常，已更新验收记录。"
        let second = "本轮翻译和 Sublime 修复尚未提交。"
        let selected = first + second
        #expect(restore(selected, paragraphs: [first, second]) == first + "\n" + second)
        // A reverse drag used to walk into the content after the selection and
        // split the second “Sublime” at “Sub” using lengths 21, 16, 1 and 5.
        let outside = [second, "Some more words!", "•", "Later"]
        #expect(restore(selected, paragraphs: outside) == selected)
        #expect(restore(selected, paragraphs: [first, "Other"]) == first + "\n" + second)
    }

    @Test func preservesExplicitBreaksAndPartialSelections() {
        let original = "end\r\n\nStartnext"
        #expect(restore(original, paragraphs: ["end", "\r\n", "\n", "Start", "next sentence"]) == "end\r\n\nStart\nnext")
        #expect(restore("HelloWorld", paragraphs: ["Hello", "World!"]) == "Hello\nWorld")
    }

    @Test func distinguishesAnEmptyParagraphFromAnInlineBreak() {
        for empty in [true, false] {
            var parts = ["First", "\n", "Second"].makeIterator()
            let output = SelectionParagraphs.restore(in: "First\nSecond", isEmptyBlock: { empty }) { _ in
                parts.next()
            }
            #expect(output == (empty ? "First\n\nSecond" : "First\nSecond"))
        }
    }

    @Test func ignoresMissingOrInvalidBoundaries() {
        for paragraphs in [[], [""], ["A"], ["🚀 Launch extra"], ["🚀 Other"]] {
            #expect(restore("🚀 Launch", paragraphs: paragraphs) == "🚀 Launch")
        }
        #expect(restore("👩‍💻 Work", paragraphs: ["👩"]) == "👩‍💻 Work")
    }

    @Test func reportsRemainingSelectionLengthInUTF16() {
        var remaining: [Int] = []
        var parts = ["🚀", "Start", "end"].makeIterator()
        let result = SelectionParagraphs.restore(in: "🚀Startend") { length in
            remaining.append(length)
            return parts.next()
        }
        #expect(remaining == [10, 8, 3])
        #expect(result == "🚀\nStart\nend")
    }
}

import Foundation
import Testing
@testable import Pickly

struct TranslationLayoutTests {
    @Test func translatesWholeLinesWithoutSplittingInlineFormatting() async throws {
        let input = "  # Plan\r\n \t\r\n  1. First  \n\t- [x] Next\n• Name\tValue\n  "
        let context = try #require(SelectedTextContext.make(text: input, screenRect: .zero))
        let selection = context.anchored(at: .zero)
        #expect(selection.sourceText == input)
        let output = try await TranslationLayout(selection.sourceText).translate { texts in
            #expect(texts == ["# Plan", "1. First", "- [x] Next", "• Name Value"])
            return ["计划", " 第一项 ", "下一项", "名称 值"]
        }
        #expect(output == "计划\r\n\r\n第一项\n下一项\n名称 值\n")
    }

    @Test func translatesWholeSentencesContainingCodeLinksAndColumns() async throws {
        let input = "Run `swift test`  now\nSee https://example.com/help for details\nPrice   42"
        let output = try await TranslationLayout(input).translate { texts in
            #expect(texts == ["Run `swift test` now", "See https://example.com/help for details", "Price 42"])
            return ["现在运行测试", "查看帮助", "价格 42"]
        }
        #expect(output == "现在运行测试\n查看帮助\n价格 42")
    }

    @Test func onlyOriginalBreaksSurviveAcrossBatches() throws {
        var layout = TranslationLayout("\nFirst\r\n\r\n42\rSecond\u{2028}Third\n\n")
        try layout.append(["  第一\n行\n"], expected: 1)
        #expect(layout.output == "\n第一 行")
        try layout.append(["第二\r\n行", "第三\u{2029}行"], expected: 2)
        #expect(layout.output == "\n第一 行\r\n\r\n42\r第二 行\u{2028}第三 行\n\n")
    }

    @Test func batchesInOrderAndPreservesBlankLines() async throws {
        let input = (0...102).map { "line \($0)" }.joined(separator: "\n\n")
        var sizes: [Int] = []
        let output = try await TranslationLayout(input).translate { texts in
            sizes.append(texts.count)
            return texts.map { $0.uppercased() }
        }
        #expect(sizes == [50, 50, 3])
        #expect(output == input.uppercased())
    }

    @Test func rejectsMissingTranslations() async {
        await #expect(throws: TranslationFailure.self) {
            try await TranslationLayout("First\nSecond").translate { _ in ["第一项"] }
        }
    }
}

extension TranslationLayout {
    func translate(using transform: ([String]) async throws -> [String]) async throws -> String {
        var layout = self
        while !layout.isComplete {
            let texts = try layout.batch()
            try layout.append(try await transform(texts), expected: texts.count)
        }
        return layout.output
    }
}

extension TranslationLayoutTests {
    @Test func longParagraphAndMixedListsRoundTripWithinRequestLimits() async throws {
        let text = String(repeating: "测试", count: 24_000) + "\r\n\r\n"
            + (1...108).map { "\($0). 👩🏽‍💻 Hello, world!\t\u{22}Quoted\u{22} `code`" }.joined(separator: "\n")
        let output = try await TranslationLayout(text).translate { batch in
            #expect(batch.count <= 50)
            #expect(batch.allSatisfy { $0.count <= 900 })
            let body = try DeepLTranslationService.body(batch, target: .english)
            #expect(body.count <= 128 * 1024)
            return batch
        }
        #expect(output == text.replacingOccurrences(of: "\t", with: " "))
    }

    @Test func interruptedBatchDoesNotAdvanceCursor() throws {
        var layout = TranslationLayout("First\nSecond\nThird")
        try layout.append(["第一"], expected: 1)
        #expect(throws: TranslationFailure.self) { try layout.append(["第二", " "], expected: 2) }
        #expect(layout.output == "第一")
        #expect(try layout.batch() == ["Second", "Third"])
        try layout.append(["第二", "第三"], expected: 2)
        #expect(layout.output == "第一\n第二\n第三")
    }
}

extension TranslationLayoutTests {
    @Test func emojiHeavyLinesStayWithinByteBudgetWithoutExtraBreaks() throws {
        let input = String(repeating: "a👩🏽‍💻", count: 800) + "\r\n\r\n正文"
        var layout = TranslationLayout(input, maxPartBytes: TranslationLayout.appleBatchBytes)
        while !layout.isComplete {
            let texts = try layout.batch(maxItems: 8, maxBytes: TranslationLayout.appleBatchBytes)
            try #require(!texts.isEmpty)
            #expect(texts.joined().utf8.count <= TranslationLayout.appleBatchBytes)
            #expect(texts.joined().allSatisfy { "a👩🏽‍💻正文".contains($0) })
            try layout.append(texts, expected: texts.count)
        }
        #expect(layout.output.utf8.elementsEqual(input.utf8))
    }

    @Test func oversizedSingleGraphemeNeverLeavesTheDevice() throws {
        let input = "a" + String(repeating: "\u{0301}", count: 2000)
        let layout = TranslationLayout(input, maxPartBytes: TranslationLayout.appleBatchBytes)
        #expect(throws: TranslationFailure.segmentTooLarge) {
            try layout.batch(maxBytes: TranslationLayout.appleBatchBytes)
        }
        #expect(layout.completed == 0)
    }
}

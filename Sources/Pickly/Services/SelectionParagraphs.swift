import Foundation

/// Web views sometimes concatenate adjacent blocks in their plain-text selection.
/// Use verified boundaries only. Explicit line breaks always take precedence.
enum SelectionParagraphs {
    static func restore(
        in text: String,
        isEmptyBlock: () -> Bool = { false },
        nextParagraph: (_ remainingUTF16: Int) -> String?
    ) -> String {
        var rest = text[...]
        var remaining = text.utf16.count
        var result = ""
        while remaining > 0, let paragraph = nextParagraph(remaining), !paragraph.isEmpty {
            let part = rest.prefix(paragraph.count)
            guard part.utf8.elementsEqual(paragraph.utf8), part.endIndex < rest.endIndex else { break }
            // An empty block between paragraphs represents a blank line. A normal
            // inline break is the same character but does not need another newline.
            if part.count == 1, part.first?.isNewline == true, result.last?.isNewline == false, isEmptyBlock() {
                result.append("\n")
            }
            result += part
            rest = rest[part.endIndex...]
            remaining -= part.utf16.count
            if part.last?.isNewline == false && rest.first?.isNewline == false {
                result.append("\n")
            }
        }
        return result + rest
    }
}

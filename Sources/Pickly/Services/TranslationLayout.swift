import Foundation

enum TranslationFailure: LocalizedError {
    case incomplete, segmentTooLarge, unsupported, unknownLanguage
    var errorDescription: String? {
        switch self {
        case .incomplete: "译文不完整，请重试。"
        case .segmentTooLarge: "单个字符过长，无法安全分段。"
        case .unsupported: "Apple 暂不支持这组语言，请在上方切换语言。"
        case .unknownLanguage: "无法识别原文语言，请在上方选择。"
        }
    }
}

/// Each request contains whole lines, except when a single line exceeds the
/// chunk limit. Only the original text determines where line breaks appear.
struct TranslationLayout: Sendable {
    static let appleBatchBytes = 3_200
    static let deepLBatchBytes = 16_384

    private struct Part: Sendable {
        let before: String
        let text: String
    }

    private let parts: [Part]
    private let ending: String
    private(set) var completed = 0
    private(set) var output = ""
    var count: Int { parts.count }
    var isComplete: Bool { completed == count }

    init(_ source: String, maxPartBytes: Int = deepLBatchBytes) {
        var parts: [Part] = []
        var pending = ""
        for line in source.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
            let plain = Self.singleLine(line)
            var rest = plain[...]
            while !rest.isEmpty {
                let piece = Self.nextPiece(rest, maxBytes: maxPartBytes)
                if piece.contains(where: \.isLetter) {
                    parts.append(Part(before: pending, text: String(piece)))
                    pending = ""
                } else {
                    pending += piece
                }
                rest = rest[piece.endIndex...]
                if rest.first == " " {
                    pending.append(" ")
                    rest = rest.dropFirst()
                }
            }
            if line.endIndex < source.endIndex { pending.append(source[line.endIndex]) }
        }
        self.parts = parts
        ending = pending
        if parts.isEmpty { output = ending }
    }

    private static func singleLine(_ text: some StringProtocol) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    private static func nextPiece(_ line: Substring, maxBytes: Int) -> Substring {
        var prefix = line.prefix(900)
        if prefix.utf8.count > maxBytes {
            // Walk whole graphemes. Keep an oversized first character intact so
            // batch() can report the error instead of splitting it or stalling.
            var end = prefix.startIndex
            for index in prefix.indices {
                let next = prefix.index(after: index)
                if index != prefix.startIndex && prefix[..<next].utf8.count > maxBytes { break }
                end = next
            }
            prefix = prefix[..<end]
        }
        guard prefix.endIndex < line.endIndex else { return prefix }
        let tail = prefix.suffix(450)
        if let stop = tail.lastIndex(where: { "。！？.!?；;".contains($0) }) { return prefix[...stop] }
        if let space = tail.lastIndex(of: " ") { return prefix[..<space] }
        return prefix
    }

    var languageSample: String {
        parts.prefix(32).map(\.text).joined(separator: " ")
    }

    func batch(maxItems: Int = 50, maxBytes: Int = deepLBatchBytes) throws -> [String] {
        var batch: [String] = []
        var remaining = maxBytes
        for part in parts.dropFirst(completed).prefix(maxItems) {
            let bytes = part.text.utf8.count
            if bytes > remaining {
                guard !batch.isEmpty else { throw TranslationFailure.segmentTooLarge }
                break
            }
            batch.append(part.text)
            remaining -= bytes
        }
        return batch
    }

    mutating func resetTranslation() {
        completed = 0
        output = parts.isEmpty ? ending : ""
    }

    mutating func finishWithoutTranslation() {
        while !isComplete { emit(parts[completed].text) }
    }

    mutating func append(_ translations: [String], expected: Int) throws {
        guard expected > 0, translations.count == expected, expected <= count - completed else {
            throw TranslationFailure.incomplete
        }
        let lines = translations.map { Self.singleLine($0) }
        guard !lines.contains(where: \.isEmpty) else { throw TranslationFailure.incomplete }
        for line in lines { emit(line) }
    }

    private mutating func emit(_ line: String) {
        output += parts[completed].before
        output += line
        completed += 1
        if isComplete { output += ending }
    }
}

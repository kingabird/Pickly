import Foundation

enum WebLink {
    private static let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)

    static func url(for selection: String) -> URL? {
        let text = selection.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !text.contains(where: \.isWhitespace) else { return nil }

        let range = NSRange(text.startIndex..., in: text)
        guard let match = detector?.firstMatch(in: text, range: range),
              match.range == range, let detected = match.url,
              let scheme = detected.scheme?.lowercased(), ["http", "https"].contains(scheme)
        else { return nil }

        // A bare domain should use HTTPS even on systems that infer HTTP.
        let address = text.lowercased().hasPrefix("\(scheme)://") ? text : "https://\(text)"
        guard let url = URL(string: address), url.host?.isEmpty == false,
              url.user == nil, url.password == nil,
              url.port.map({ (1...65535).contains($0) }) ?? true
        else { return nil }
        return url
    }
}

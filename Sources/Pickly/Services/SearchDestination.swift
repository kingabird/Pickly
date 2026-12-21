import Foundation

enum SearchDestination: Hashable, Identifiable {
    case google, github, youtube, wikipedia
    case custom(CustomSearch)

    static let builtIns: [Self] = [.google, .github, .youtube, .wikipedia]

    var id: String {
        switch self {
        case .google: "google"
        case .github: "github"
        case .youtube: "youtube"
        case .wikipedia: "wikipedia"
        case .custom(let site): "custom." + site.id.uuidString
        }
    }

    var title: String {
        switch self {
        case .google: "Google"
        case .github: "GitHub"
        case .youtube: "YouTube"
        case .wikipedia: "Wikipedia"
        case .custom(let site): site.name
        }
    }

    var template: String {
        switch self {
        case .google: "https://www.google.com/search?q={query}"
        case .github: "https://github.com/search?q={query}"
        case .youtube: "https://www.youtube.com/results?search_query={query}"
        case .wikipedia: "https://en.wikipedia.org/w/index.php?search={query}"
        case .custom(let site): site.template
        }
    }

    func url(for query: String) -> URL? {
        SearchTemplate(template)?.url(for: query)
    }
}

struct SearchTemplate {
    static let token = "{query}"
    private static let unreserved = CharacterSet(charactersIn:
        "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
    private let parts: [String]
    let host: String

    init?(_ template: String) {
        let parts = template.components(separatedBy: Self.token)
        // The placeholder may be in the path or a parameter, never the authority.
        guard parts.count == 2, template.lowercased().hasPrefix("https://"),
              parts[0].dropFirst(8).contains(where: { "/?#".contains($0) }),
              !template.contains(where: { $0.isWhitespace || $0.isNewline }),
              !template.contains("\\"), !parts.joined().contains(where: { "{}".contains($0) }),
              let url = URL(string: parts.joined(separator: "Pickly"), encodingInvalidCharacters: false),
              let host = url.host, !host.isEmpty, url.user == nil, url.password == nil,
              url.port.map({ (1...65535).contains($0) }) ?? true else { return nil }
        self.parts = parts
        self.host = host
    }

    func url(for query: String) -> URL? {
        guard !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let encoded = query.addingPercentEncoding(withAllowedCharacters: Self.unreserved),
              let url = URL(string: parts.joined(separator: encoded), encodingInvalidCharacters: false),
              url.host == host else { return nil }
        return url
    }
}

struct CustomSearch: Codable, Hashable, Identifiable {
    let id: UUID
    var name: String
    var template: String
    var symbol: String
    // nil keeps the existing preset choice for searches saved before website icons.
    var useWebsiteIcon: Bool?

    static let iconNames = [
        "www.bing.com": "microsoftbing.svg", "www.baidu.com": "baidu.svg",
        "www.zhihu.com": "zhihu.svg", "www.xiaohongshu.com": "xiaohongshu.svg",
        "search.bilibili.com": "bilibili.svg", "stackoverflow.com": "stackoverflow.svg",
        "s.taobao.com": "taobao.ico", "search.jd.com": "jd.ico"
    ]

    var websiteIconName: String? {
        guard let host = SearchTemplate(template)?.host.lowercased() else { return nil }
        return Self.iconNames[host]
    }

    var prefersWebsiteIcon: Bool {
        useWebsiteIcon ?? Self.presets.contains { $0.template == template && $0.symbol == symbol }
    }

    init(id: UUID = UUID(), name: String = "", template: String = "", symbol: String = "globe") {
        self.id = id
        self.name = name
        self.template = template
        self.symbol = symbol
    }

    var validated: Self? {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let template = template.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name.count <= 32, !name.contains(where: \.isNewline),
              Self.symbols.contains(symbol), SearchTemplate(template) != nil else { return nil }
        var site = Self(id: id, name: name, template: template, symbol: symbol)
        site.useWebsiteIcon = useWebsiteIcon
        return site
    }

    static let symbols = [
        "globe", "network", "pawprint.fill", "bubble.left.and.bubble.right.fill",
        "book.closed.fill", "play.tv.fill", "chevron.left.forwardslash.chevron.right",
        "bag.fill", "cart.fill", "newspaper.fill", "graduationcap.fill", "photo",
        "music.note", "map.fill", "star.fill", "bolt.fill"
    ]

    static let presets = [
        Self(name: "Bing", template: "https://www.bing.com/search?q={query}", symbol: "network"),
        Self(name: "百度", template: "https://www.baidu.com/s?wd={query}", symbol: "pawprint.fill"),
        Self(name: "知乎", template: "https://www.zhihu.com/search?type=content&q={query}", symbol: "bubble.left.and.bubble.right.fill"),
        Self(name: "小红书", template: "https://www.xiaohongshu.com/search_result?keyword={query}", symbol: "book.closed.fill"),
        Self(name: "哔哩哔哩", template: "https://search.bilibili.com/all?keyword={query}", symbol: "play.tv.fill"),
        Self(name: "Stack Overflow", template: "https://stackoverflow.com/search?q={query}", symbol: "chevron.left.forwardslash.chevron.right"),
        Self(name: "淘宝", template: "https://s.taobao.com/search?q={query}", symbol: "bag.fill"),
        Self(name: "京东", template: "https://search.jd.com/Search?keyword={query}", symbol: "cart.fill")
    ]
}

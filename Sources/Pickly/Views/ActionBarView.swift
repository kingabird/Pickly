import SwiftUI

struct ActionBarView: View {
    let actions: [BarAction]
    var iconSize: BarIconSize = .regular
    var defaultSearch: SearchDestination = .google
    var availableSize: CGSize?
    let onAction: (BarAction) -> Void

    static let buttonSize = CGSize(width: 41, height: 30)

    private var columns: Int {
        guard let availableSize else { return max(1, actions.count) }
        let capacity = max(1, Int(availableSize.width / Self.buttonSize.width))
        let lines = max(1, (actions.count + capacity - 1) / capacity)
        return max(1, (actions.count + lines - 1) / lines)
    }

    private var rows: Int { (actions.count + columns - 1) / columns }

    var size: CGSize {
        CGSize(width: CGFloat(columns) * Self.buttonSize.width,
               height: min(CGFloat(rows) * Self.buttonSize.height, availableSize?.height ?? .infinity))
    }

    private var grid: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(0..<rows, id: \.self) { row in
                HStack(spacing: 0) {
                    ForEach(actions.dropFirst(row * columns).prefix(columns)) { action in
                        HoverActionButton(title: action.help, action: { onAction(action) }) {
                            BarActionIcon(action: action, scale: CGFloat(iconSize.rawValue) / 15,
                                          defaultSearch: defaultSearch)
                                .font(.system(size: CGFloat(iconSize.rawValue + (action.search == defaultSearch ? 1 : 0))))
                        }
                    }
                }
            }
        }
    }

    var body: some View {
        Group {
            if CGFloat(rows) * Self.buttonSize.height > size.height {
                ScrollView { grid }
            } else { grid }
        }
        .frame(width: size.width, height: size.height)
        .background(Color(.sRGB, red: 88 / 255, green: 89 / 255, blue: 89 / 255))
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .foregroundStyle(.white)
    }
}

private struct HoverActionButton<Icon: View>: View {
    let title: String
    let action: () -> Void
    @ViewBuilder let icon: () -> Icon
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            icon()
                .frame(width: ActionBarView.buttonSize.width, height: ActionBarView.buttonSize.height)
                .background {
                    if isHovering {
                        LinearGradient(
                            colors: [
                                Color(red: 0.17, green: 0.55, blue: 0.99),
                                Color(red: 0.10, green: 0.53, blue: 0.99)
                            ],
                            startPoint: .top, endPoint: .bottom
                        )
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .onHover { isHovering = $0 }
        .help(title)
    }
}

struct BarActionIcon: View {
    let action: BarAction
    var scale: CGFloat = 1
    var defaultSearch: SearchDestination = .google

    static let icons = loadIcons(developmentFolder: Bundle.main.resourceURL?.appendingPathComponent("DevelopmentIcons"))

    static func loadIcons(developmentFolder: URL?) -> [BarAction: NSImage] {
        var icons: [BarAction: NSImage] = [:]
        #if DEBUG
        guard let folder = developmentFolder else { return icons }
        icons[.search(.github)] = NSImage(contentsOf: folder.appendingPathComponent("GitHub.png"))
        for app in ChatDestination.allCases {
            icons[.chat(app)] = NSImage(contentsOf: folder.appendingPathComponent(app.rawValue + ".png"))
        }
        #endif
        return icons
    }

    private static let translationSymbol = NSImage(systemSymbolName: "translate", accessibilityDescription: nil) != nil
        ? "translate" : "character.bubble.fill"

    var body: some View {
        switch action {
        case .copy: Image(systemName: "doc.on.doc")
        case .paste: Image(systemName: "doc.on.clipboard")
        case .openLink: Image(systemName: "link")
        case .translate: Image(systemName: Self.translationSymbol)
        case .search(let site) where site == defaultSearch: Image(systemName: "magnifyingglass")
        case .search(.google): Text(verbatim: "G").font(.system(size: 17 * scale, weight: .bold))
        case .search(.custom(let site)):
            if site.prefersWebsiteIcon, let image = SearchSiteIcon.image(for: site) {
                let edge: CGFloat = switch site.websiteIconName {
                case "xiaohongshu.svg": 27
                case "taobao.ico", "jd.ico": 21
                default: 18
                }
                Image(nsImage: image).renderingMode(.template).resizable()
                    .interpolation(.high).scaledToFit().frame(width: edge * scale, height: edge * scale)
            } else {
                Image(systemName: site.symbol)
            }
        case .search(.github): templateIcon(size: 18, fallback: "chevron.left.forwardslash.chevron.right")
        case .search(.youtube): Image(systemName: "play.rectangle.fill")
        case .search(.wikipedia):
            Text(verbatim: "W")
                .font(.custom("TimesNewRomanPSMT", fixedSize: 21 * scale))
                .accessibilityLabel(action.title)
        case .chat(let destination):
            // Paseo includes transparent padding. Orca's menu bar mark is wider than it is tall.
            let size: CGFloat = switch destination {
            case .paseo: 23
            case .orca: 22
            case .hermes: 20
            case .chatGPT: 18
            }
            templateIcon(size: size, fallback: Self.fallback(for: destination))
        }
    }

    static func fallback(for destination: ChatDestination) -> String {
        switch destination {
        case .paseo: "p.circle"
        case .orca: "o.circle"
        case .hermes: "h.circle"
        case .chatGPT: "bubble.left.and.text.bubble.right"
        }
    }

    @ViewBuilder
    private func templateIcon(size: CGFloat, fallback: String) -> some View {
        if let icon = Self.icons[action] {
            Image(nsImage: icon)
                .renderingMode(.template)
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .frame(width: size * scale, height: size * scale)
        } else {
            Image(systemName: fallback)
        }
    }
}

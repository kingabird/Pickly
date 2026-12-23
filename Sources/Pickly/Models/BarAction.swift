import SwiftUI

enum BarAction: Hashable, Identifiable {
    case copy, paste, openLink, translate
    case search(SearchDestination)
    case chat(ChatDestination)

    static let defaults: [BarAction] = [.search(.google), .copy, .paste, .openLink]
        + ChatDestination.allCases.map(BarAction.chat)
        + SearchDestination.builtIns.filter { $0 != .google }.map(BarAction.search)
        + [.translate]

    var id: String {
        switch self {
        case .copy: "copy"
        case .paste: "paste"
        case .openLink: "openLink"
        case .translate: "translate"
        case .search(let destination): "search.\(destination.id)"
        case .chat(let destination): "chat.\(destination.rawValue)"
        }
    }

    var search: SearchDestination? {
        if case .search(let destination) = self { return destination }
        return nil
    }

    var help: String {
        if case .search(.custom(let site)) = self, let template = SearchTemplate(site.template) {
            return site.name + " · " + template.host
        }
        if case .chat = self { return title + " · ⌥ 点击新建对话" }
        return title
    }

    var title: String {
        switch self {
        case .copy: "复制"
        case .paste: "粘贴"
        case .openLink: "打开链接"
        case .translate: "翻译"
        case .search(let destination): destination.title
        case .chat(let destination): "加入 \(destination.rawValue) 草稿"
        }
    }

}

enum BarIconSize: Int, CaseIterable {
    case small = 13, regular = 15, large = 17

    var label: String {
        switch self {
        case .small: "小"
        case .regular: "标准"
        case .large: "大"
        }
    }
}

@MainActor
final class BarSettings: ObservableObject {
    @Published private(set) var defaultSearch: SearchDestination = .google
    @Published private(set) var order: [BarAction]
    @Published private(set) var hidden: Set<BarAction>
    @Published private(set) var installedChats = Set<ChatDestination>()
    @Published var iconSize: BarIconSize {
        didSet { defaults.set(iconSize.rawValue, forKey: "actionBar.iconSize") }
    }
    @Published var delayMilliseconds: Int {
        didSet { defaults.set(delayMilliseconds, forKey: "actionBar.delayMilliseconds") }
    }
    static let defaultDelay = 400
    private let defaults: UserDefaults
    private static let customKey = "actionBar.searchSites"
    private static let defaultKey = "actionBar.defaultSearch"
    private static let orderKey = "actionBar.order"
    private static let hiddenKey = "actionBar.hidden"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        iconSize = BarIconSize(rawValue: defaults.integer(forKey: "actionBar.iconSize")) ?? .regular
        let delay = defaults.object(forKey: "actionBar.delayMilliseconds") as? Int
        delayMilliseconds = delay.flatMap { (0...2000).contains($0) ? $0 : nil } ?? Self.defaultDelay
        var remaining = BarAction.defaults
        var ids = Set<UUID>()
        for data in defaults.array(forKey: Self.customKey) as? [Data] ?? [] {
            guard let entry = try? JSONDecoder().decode(CustomSearch.self, from: data),
                  let site = entry.validated, ids.insert(site.id).inserted else { continue }
            remaining.append(.search(.custom(site)))
        }
        var saved: [BarAction] = []
        for id in defaults.stringArray(forKey: Self.orderKey) ?? [] {
            if let index = remaining.firstIndex(where: { $0.id == id }) {
                saved.append(remaining.remove(at: index))
            }
        }
        // Insert new actions next to their neighbors without reordering saved actions.
        if let hermes = remaining.firstIndex(of: .chat(.hermes)),
           let orca = saved.firstIndex(of: .chat(.orca)) {
            saved.insert(remaining.remove(at: hermes), at: orca + 1)
        }
        if let github = remaining.firstIndex(of: .search(.github)),
           let chatGPT = saved.firstIndex(of: .chat(.chatGPT)) {
            saved.insert(remaining.remove(at: github), at: chatGPT + 1)
        }
        order = saved + remaining
        let hiddenIDs = Set(defaults.stringArray(forKey: Self.hiddenKey) ?? [])
        hidden = Set((saved + remaining).filter { hiddenIDs.contains($0.id) })
        if let id = defaults.string(forKey: Self.defaultKey),
           let current = order.compactMap(\.search).first(where: { $0.id == id }) {
            defaultSearch = current
        }
    }

    // PicklyController refreshes installed apps on startup and activation.
    func refreshInstalledChats(isInstalled: (ChatDestination) -> Bool = { $0.applicationURL != nil }) {
        let available = Set(ChatDestination.allCases.filter(isInstalled))
        if available != installedChats { installedChats = available }
    }

    private func isInstalled(_ action: BarAction) -> Bool {
        if case .chat(let destination) = action { return installedChats.contains(destination) }
        return true
    }

    var configurableActions: [BarAction] { order.filter { isInstalled($0) } }

    private func isAvailable(_ action: BarAction, hasLink: Bool, canPaste: Bool) -> Bool {
        guard !hidden.contains(action), isInstalled(action) else { return false }
        switch action {
        case .openLink: return hasLink
        case .paste: return canPaste
        default: return true
        }
    }

    var hasAvailableActions: Bool {
        order.contains { isAvailable($0, hasLink: true, canPaste: true) }
    }

    func visibleActions(hasLink: Bool, canPaste: Bool) -> [BarAction] {
        order.filter { isAvailable($0, hasLink: hasLink, canPaste: canPaste) }
    }

    func move(from offsets: IndexSet, to destination: Int) {
        // SwiftUI gives indices in the filtered list. Leave missing clients in
        // their saved slots so reinstalling an app restores its position.
        var rows = configurableActions
        guard (0...rows.count).contains(destination), offsets.allSatisfy(rows.indices.contains) else { return }
        rows.move(fromOffsets: offsets, toOffset: destination)
        var reordered = order
        let slots = order.indices.filter { isInstalled(order[$0]) }
        for (index, action) in zip(slots, rows) { reordered[index] = action }
        order = reordered
        defaults.set(order.map(\.id), forKey: Self.orderKey)
    }

    func setVisible(_ visible: Bool, for action: BarAction) {
        if visible { hidden.remove(action) } else { hidden.insert(action) }
        defaults.set(hidden.map(\.id), forKey: Self.hiddenKey)
    }

    var searchSites: [SearchDestination] { order.compactMap(\.search) }

    private var customSites: [CustomSearch] {
        searchSites.compactMap {
            if case .custom(let site) = $0 { return site }
            return nil
        }
    }

    func isDuplicate(_ site: CustomSearch) -> Bool {
        searchSites.contains { destination in
            if case .custom(let existing) = destination, existing.id == site.id { return false }
            return destination.template == site.template ||
                destination.title.localizedCaseInsensitiveCompare(site.name) == .orderedSame
        }
    }

    @discardableResult
    func save(_ draft: CustomSearch, asDefault: Bool = false) -> Bool {
        guard let site = draft.validated, !isDuplicate(site) else { return false }
        let destination = SearchDestination.custom(site)
        let action = BarAction.search(destination)
        if let index = order.firstIndex(where: { $0.id == action.id }) {
            let old = order[index]
            if hidden.remove(old) != nil { hidden.insert(action) }
            order[index] = action
            if defaultSearch.id == destination.id { defaultSearch = destination }
        } else {
            order.append(action)
        }
        if asDefault { selectDefault(destination) }
        persistSearches()
        return true
    }

    func delete(_ site: CustomSearch) {
        let action = BarAction.search(.custom(site))
        guard order.contains(action) else { return }
        if defaultSearch == .custom(site) { selectDefault(.google) }
        hidden.remove(action)
        order.removeAll { $0 == action }
        persistSearches()
    }

    func setDefault(_ destination: SearchDestination) {
        selectDefault(destination)
        persistSearches()
    }

    private func selectDefault(_ destination: SearchDestination) {
        guard let old = order.firstIndex(of: .search(defaultSearch)),
              let new = order.firstIndex(of: .search(destination)) else { return }
        order.swapAt(old, new)
        hidden.remove(.search(destination))
        defaultSearch = destination
    }

    private func persistSearches() {
        defaults.set(customSites.compactMap { try? JSONEncoder().encode($0) }, forKey: Self.customKey)
        defaults.set(defaultSearch.id, forKey: Self.defaultKey)
        defaults.set(order.map(\.id), forKey: Self.orderKey)
        defaults.set(hidden.map(\.id), forKey: Self.hiddenKey)
    }

    var isDefaultLayout: Bool {
        let custom = customSites.map { BarAction.search(.custom($0)) }
        return order == BarAction.defaults + custom && hidden == Set(custom) && defaultSearch == .google
            && delayMilliseconds == Self.defaultDelay && iconSize == .regular
    }

    func reset() {
        let custom = customSites.map { BarAction.search(.custom($0)) }
        order = BarAction.defaults + custom
        hidden = Set(custom)
        defaultSearch = .google
        iconSize = .regular
        delayMilliseconds = Self.defaultDelay
        persistSearches()
    }
}

import AppKit
import Testing
@testable import Pickly

@MainActor
struct BarSettingsTests {
    private var assets: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Assets")
    }

    @Test func actionIconsLoadAsTransparentMarks() throws {
        #expect(BarActionIcon.loadIcons(folder: nil).isEmpty)
        let icons = BarActionIcon.loadIcons(folder: assets.appendingPathComponent("ActionIcons"))
        let actions: [BarAction] = [.search(.github)] + ChatDestination.allCases.map(BarAction.chat)
        for action in actions {
            let icon = try #require(icons[action])
            let data = try #require(icon.tiffRepresentation)
            let bitmap = try #require(NSBitmapImageRep(data: data))
            #expect(bitmap.hasAlpha)
            // A rounded app tile also has transparent corners. Check the whole image.
            var visiblePixels = 0
            for y in 0..<bitmap.pixelsHigh {
                for x in 0..<bitmap.pixelsWide {
                    if let color = bitmap.colorAt(x: x, y: y), color.alphaComponent > 0.5 {
                        visiblePixels += 1
                    }
                }
            }
            #expect(visiblePixels > 0)
            #expect(visiblePixels < bitmap.pixelsWide * bitmap.pixelsHigh)
        }
    }

    @Test func releaseSymbolsAreAvailableAndDistinct() {
        let symbols = ChatDestination.allCases.map { BarActionIcon.fallback(for: $0) }
            + [BarActionIcon.githubSymbol] + CustomSearch.presets.map(\.symbol)
        #expect(Set(symbols).count == symbols.count)
        for symbol in symbols + SettingsPage.allCases.map(\.symbol) {
            #expect(NSImage(systemSymbolName: symbol, accessibilityDescription: nil) != nil)
        }
    }

    @Test func orderAndVisibilitySurviveRelaunchAndReset() throws {
        let suite = "PicklyTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = BarSettings(defaults: defaults)
        #expect(settings.order.count == Set(settings.order.map(\.id)).count)
        #expect(settings.order.prefix(3) == [.search(.google), .copy, .paste])
        #expect(settings.order.suffix(8) == [
            .chat(.chatGPT), .chat(.paseo), .chat(.orca), .chat(.hermes),
            .search(.github), .search(.youtube), .search(.wikipedia), .translate
        ])
        #expect(settings.visibleActions(hasLink: true, canPaste: true).first == .search(.google))
        let index = try #require(settings.configurableActions.firstIndex(of: .translate))
        settings.move(from: [index], to: 0)
        settings.setVisible(false, for: .copy)
        settings.setVisible(false, for: .chat(.orca))
        let reloaded = BarSettings(defaults: defaults)
        #expect(reloaded.order.first == .translate)
        #expect(reloaded.hidden == [.copy, .chat(.orca)])
        #expect(!reloaded.visibleActions(hasLink: true, canPaste: true).contains(.copy))
        reloaded.setVisible(true, for: .copy)
        #expect(reloaded.order.prefix(2) == [.translate, .search(.google)])
        reloaded.reset()
        let reset = BarSettings(defaults: defaults)
        #expect(reset.order == BarAction.defaults)
        #expect(reset.hidden.isEmpty)
    }

    @Test func githubFollowsChatGPTInOlderOrdersUntilMoved() throws {
        let suite = "PicklyTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let oldOrder: [BarAction] = [.translate, .chat(.chatGPT), .copy]
        defaults.set(oldOrder.map(\.id), forKey: "actionBar.order")
        let settings = BarSettings(defaults: defaults)
        #expect(settings.order.prefix(4) == [.translate, .chat(.chatGPT), .search(.github), .copy])
        settings.setVisible(false, for: .chat(.chatGPT))
        #expect(settings.visibleActions(hasLink: false, canPaste: false).contains(.search(.github)))
        let index = try #require(settings.configurableActions.firstIndex(of: .search(.github)))
        settings.move(from: [index], to: 0)
        settings.setVisible(false, for: .search(.github))
        let reloaded = BarSettings(defaults: defaults)
        #expect(reloaded.order == settings.order)
        #expect(reloaded.order.first == .search(.github))
        #expect(!reloaded.visibleActions(hasLink: true, canPaste: true).contains(.search(.github)))
    }

    @Test func upgradesCustomOrderWithoutMovingOrReenablingExistingChats() throws {
        let suite = "PicklyTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let saved: [BarAction] = [.copy, .chat(.orca), .translate, .chat(.paseo)]
        defaults.set(saved.map(\.id), forKey: "actionBar.order")
        defaults.set([BarAction.chat(.orca).id], forKey: "actionBar.hidden")
        let settings = BarSettings(defaults: defaults)
        #expect(settings.order.prefix(5) == [.copy, .chat(.orca), .chat(.hermes), .translate, .chat(.paseo)])
        #expect(settings.hidden == [.chat(.orca)])
        settings.refreshInstalledChats { $0 == .hermes }
        #expect(settings.visibleActions(hasLink: false, canPaste: false).contains(.chat(.hermes)))
        let index = try #require(settings.configurableActions.firstIndex(of: .chat(.hermes)))
        settings.move(from: [index], to: 0)
        settings.setVisible(false, for: .chat(.hermes))
        let reloaded = BarSettings(defaults: defaults)
        #expect(reloaded.order.first == .chat(.hermes))
        #expect(reloaded.hidden.contains(.chat(.hermes)))
    }

    @Test func missingClientsStayOutOfSettingsAndBarWithoutLosingPreferences() throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = BarSettings(defaults: defaults)
        let clients = ChatDestination.allCases
        for mask in 0..<(1 << clients.count) {
            let installed = clients.enumerated().compactMap { mask & (1 << $0.offset) == 0 ? nil : $0.element }
            settings.refreshInstalledChats { installed.contains($0) }
            let expected = BarAction.defaults.filter { action in
                if case .chat(let client) = action { return installed.contains(client) }
                return true
            }
            #expect(settings.configurableActions == expected)
            #expect(settings.visibleActions(hasLink: true, canPaste: true) == expected)
        }
        settings.setVisible(false, for: .chat(.orca))
        settings.refreshInstalledChats { _ in false }
        let before = settings.configurableActions
        settings.move(from: [before.count - 1], to: 0)
        #expect(settings.configurableActions == [.translate] + before.dropLast())
        let restored = BarSettings(defaults: defaults)
        restored.refreshInstalledChats { _ in true }
        #expect(restored.configurableActions == settings.order)
        for client in clients {
            let index = try #require(BarAction.defaults.firstIndex(of: .chat(client)))
            #expect(restored.configurableActions[index] == .chat(client))
            #expect(restored.visibleActions(hasLink: true, canPaste: true).contains(.chat(client)) == (client != .orca))
        }
    }

    @Test func contextualButtonsRespectSettingsAndEmptyBarsStayHidden() throws {
        let suite = "PicklyTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = BarSettings(defaults: defaults)
        for action in settings.order where action != .openLink && action != .paste {
            settings.setVisible(false, for: action)
        }
        #expect(settings.visibleActions(hasLink: false, canPaste: false).isEmpty)
        #expect(settings.visibleActions(hasLink: true, canPaste: false) == [.openLink])
        #expect(settings.visibleActions(hasLink: false, canPaste: true) == [.paste])
        let pasteIndex = try #require(settings.configurableActions.firstIndex(of: .paste))
        let linkIndex = try #require(settings.configurableActions.firstIndex(of: .openLink))
        settings.move(from: [pasteIndex], to: linkIndex + 1)
        let both = settings.visibleActions(hasLink: true, canPaste: true)
        #expect(both == [.openLink, .paste])
        #expect(ActionBarView(actions: both, onAction: { _ in }).size.width == 2 * ActionBarView.buttonSize.width)
        settings.setVisible(false, for: .paste)
        settings.setVisible(false, for: .openLink)
        #expect(settings.visibleActions(hasLink: true, canPaste: true).isEmpty)
    }

    @Test func copiesUntrimmedTextAndDoesNotOverwriteNewerClipboard() async throws {
        let text = "  first\n\n\t第二行 🙂\n"
        let context = try #require(SelectedTextContext.make(text: text, screenRect: .zero))
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        await SelectionClipboard.copy(context, to: board).value
        #expect(board.string(forType: .string) == text)
        let pending = SelectionClipboard.copy(context, to: board)
        board.clearContents()
        board.setString("newer", forType: .string)
        await pending.value
        #expect(board.string(forType: .string) == "newer")
    }
}

extension BarSettingsTests {
    @Test func editingSearchRetainsOrderVisibilityAndDefaultAcrossLaunches() throws {
        let suite = UUID().uuidString
        let store = try #require(UserDefaults(suiteName: suite))
        defer { store.removePersistentDomain(forName: suite) }
        let model = BarSettings(defaults: store)
        model.move(from: [0], to: 3)
        let existing = model.order
        var site = CustomSearch(name: " Example ", template: "https://example.com/?q={query}")
        #expect(model.save(site, asDefault: true))
        site.name = "Example"
        #expect(model.order[2] == .search(.custom(site)))
        #expect(model.order.last == .search(.google))
        #expect(model.order.filter { $0 != .search(.custom(site)) && $0 != .search(.google) }
                == existing.filter { $0 != .search(.google) })
        model.setVisible(false, for: .search(.custom(site)))
        model.move(from: [2], to: 1)
        site.name = "Docs"
        site.template = "https://example.com/find/{query}"
        site.symbol = "star.fill"
        #expect(model.save(site))
        let reloaded = BarSettings(defaults: store)
        #expect(reloaded.order[1] == .search(.custom(site)))
        #expect(reloaded.defaultSearch == .custom(site))
        #expect(reloaded.hidden == [.search(.custom(site))])
        #expect(!reloaded.visibleActions(hasLink: true, canPaste: true).contains(.search(.custom(site))))
        reloaded.delete(site)
        let deleted = BarSettings(defaults: store)
        #expect(deleted.defaultSearch == .google)
        #expect(deleted.order[1] == .search(.google))
        #expect(deleted.order.count == BarAction.defaults.count)
        #expect(deleted.hidden.isEmpty)
    }

    @Test func resetRetainsCustomSearchesAndProtectsFromDuplicates() throws {
        let suite = UUID().uuidString
        let store = try #require(UserDefaults(suiteName: suite))
        defer { store.removePersistentDomain(forName: suite) }
        let model = BarSettings(defaults: store)
        for symbol in CustomSearch.symbols {
            #expect(NSImage(systemSymbolName: symbol, accessibilityDescription: nil) != nil)
        }
        for site in CustomSearch.presets { #expect(model.save(site)) }
        #expect(!model.save(CustomSearch(name: "google", template: "https://example.org/?q={query}")))
        #expect(!model.save(CustomSearch(name: "Other", template: CustomSearch.presets[0].template)))
        #expect(!model.save(CustomSearch(name: "Invalid", template: "javascript:{query}")))
        model.setDefault(.custom(CustomSearch.presets[0]))
        model.reset()
        let restored = BarSettings(defaults: store)
        #expect(restored.searchSites.count == SearchDestination.builtIns.count + CustomSearch.presets.count)
        #expect(restored.isDefaultLayout)
        restored.setDefault(.custom(CustomSearch.presets[0]))
        #expect(restored.visibleActions(hasLink: false, canPaste: false).first == .search(.custom(CustomSearch.presets[0])))
        #expect(!restored.isDefaultLayout)
        let bar = ActionBarView(actions: restored.order, availableSize: CGSize(width: 430, height: 240)) { _ in }
        #expect(bar.size == CGSize(width: 410, height: 60))
    }
}

extension BarSettingsTests {
    @Test func searchMarksAreDistinctTemplatesWithTransparentAreas() throws {
        let loaded = SearchSiteIcon.load(from: assets.appendingPathComponent("SearchIcons"))
        #expect(loaded.count == CustomSearch.presets.count)
        for site in CustomSearch.presets {
            #expect(NSImage(systemSymbolName: site.symbol, accessibilityDescription: nil) != nil)
        }
        #expect(Set(CustomSearch.presets.compactMap(\.websiteIconName)).count == CustomSearch.presets.count)
        for preset in CustomSearch.presets {
            let name = try #require(preset.websiteIconName)
            let icon = try #require(loaded[name])
            #expect(icon.isTemplate)
            let data = try #require(icon.tiffRepresentation)
            let bitmap = try #require(NSBitmapImageRep(data: data))
            var filled = 0
            for y in 0..<bitmap.pixelsHigh {
                for x in 0..<bitmap.pixelsWide where (bitmap.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.5 {
                    filled += 1
                }
            }
            let area = bitmap.pixelsWide * bitmap.pixelsHigh
            #expect(filled > area / 16 && filled < area * 9 / 10, "Check transparency for \(preset.name)")
        }
    }

    @Test func oldSearchesAndExplicitIconChoicesSurviveEditing() throws {
        var site = try #require(CustomSearch.presets.first)
        let data = try JSONEncoder().encode(site)
        #expect(try JSONDecoder().decode(CustomSearch.self, from: data).prefersWebsiteIcon)
        site.symbol = "star.fill"
        #expect(!site.prefersWebsiteIcon)
        site.useWebsiteIcon = true
        #expect(site.validated?.prefersWebsiteIcon == true)
        site.template = "https://www.bing.com.example.org/?term={query}"
        #expect(site.websiteIconName == nil)
        site = try #require(CustomSearch.presets.first)
        site.useWebsiteIcon = false
        #expect(site.validated?.prefersWebsiteIcon == false)
        #expect(SearchSiteIcon.load(from: nil).isEmpty)
    }
}

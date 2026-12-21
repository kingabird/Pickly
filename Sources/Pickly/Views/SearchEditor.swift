import SwiftUI

struct SearchEditor: View {
    @ObservedObject var settings: BarSettings
    @Environment(\.dismiss) private var dismiss
    @State private var draft: CustomSearch
    @State private var makeDefault = false
    private let editing: Bool

    init(settings: BarSettings, site: CustomSearch) {
        self.settings = settings
        _draft = State(initialValue: site)
        editing = settings.order.contains(.search(.custom(site)))
    }

    private var message: String? {
        let name = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.count > 32 { return "名称最多 32 个字符。" }
        let template = draft.template.trimmingCharacters(in: .whitespacesAndNewlines)
        if !template.isEmpty && SearchTemplate(template) == nil {
            return "请使用 HTTPS 网址，在路径或参数中放一个 {query}。"
        }
        if let site = draft.validated, settings.isDuplicate(site) { return "名称或搜索网址已存在。" }
        return nil
    }

    private var showingWebsiteIcon: Bool {
        draft.prefersWebsiteIcon && SearchSiteIcon.image(for: draft) != nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text(editing ? "编辑搜索" : "添加搜索").font(.title2.bold())
                Spacer()
                Menu("常用网站") {
                    ForEach(CustomSearch.presets) { preset in
                        Button {
                            draft = CustomSearch(id: draft.id, name: preset.name,
                                                 template: preset.template, symbol: preset.symbol)
                        } label: {
                            Label {
                                Text(preset.name)
                            } icon: {
                                if let image = SearchSiteIcon.image(for: preset) {
                                    Image(nsImage: image).renderingMode(.template)
                                } else {
                                    Image(systemName: preset.symbol)
                                }
                            }
                        }
                    }
                }.menuStyle(.borderlessButton).menuIndicator(.visible).fixedSize()
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("名称")
                TextField("网站名称", text: $draft.name)
                Text("搜索网址").padding(.top, 6)
                TextField("搜索网址", text: $draft.template, prompt: Text(verbatim: "https://example.com/search?q={query}"))
                    .disableAutocorrection(true)
                if let message {
                    Text(message).foregroundStyle(.red).font(.callout)
                } else {
                    Text("用 {query} 代表选文。点击搜索时，选文会发送到该网站。")
                        .foregroundStyle(.secondary).font(.callout)
                }
            }.textFieldStyle(.roundedBorder)
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("图标")
                    Spacer()
                    if let image = SearchSiteIcon.image(for: draft) {
                        Button {
                            draft.useWebsiteIcon = true
                        } label: {
                            HStack(spacing: 4) {
                                Image(nsImage: image).renderingMode(.template).foregroundStyle(Color.primary)
                                Text("网站图标")
                                if showingWebsiteIcon { Image(systemName: "checkmark") }
                            }
                            .foregroundStyle(showingWebsiteIcon ? Color.accentColor : .secondary)
                        }.buttonStyle(.plain)
                    }
                }.frame(height: 18)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 8), spacing: 6) {
                    ForEach(CustomSearch.symbols, id: \.self) { symbol in
                        let selected = !showingWebsiteIcon && draft.symbol == symbol
                        Button {
                            draft.symbol = symbol
                            draft.useWebsiteIcon = false
                        } label: {
                            Image(systemName: symbol).font(.system(size: 16))
                                .frame(maxWidth: .infinity, minHeight: 32)
                                .foregroundStyle(selected ? Color.white : .primary)
                                .background(selected ? Color.accentColor : Color.secondary.opacity(0.08),
                                            in: RoundedRectangle(cornerRadius: 7))
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
            }
            HStack {
                if settings.defaultSearch.id != SearchDestination.custom(draft).id {
                    Toggle("设为默认搜索", isOn: $makeDefault)
                } else {
                    Label("当前默认搜索", systemImage: "magnifyingglass").foregroundStyle(.secondary)
                }
                Spacer()
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Button(editing ? "保存" : "添加") {
                    if settings.save(draft, asDefault: makeDefault) { dismiss() }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(draft.validated == nil || message != nil)
            }.padding(.top, 4)
        }
        .padding(22).frame(width: 456)
    }
}

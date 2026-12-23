import SwiftUI

struct BarSettingsView: View {
    @ObservedObject var settings: BarSettings
    @State private var editor: CustomSearch?
    @State private var pendingDelete: CustomSearch?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            let preview = settings.visibleActions(hasLink: true, canPaste: true)
            ZStack {
                if preview.isEmpty {
                    Text("操作条已隐藏").foregroundStyle(.secondary)
                } else {
                    ActionBarView(actions: preview, iconSize: settings.iconSize, defaultSearch: settings.defaultSearch,
                                  availableSize: CGSize(width: 517, height: 90), onAction: { _ in })
                        .accessibilityHidden(true)
                }
            }
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(Color(nsColor: .windowBackgroundColor),
                        in: RoundedRectangle(cornerRadius: 10))
            HStack(spacing: 12) {
                Picker("图标", selection: $settings.iconSize) {
                    ForEach(BarIconSize.allCases, id: \.self) { size in
                        Text(size.label).tag(size)
                    }
                }.pickerStyle(.segmented).frame(width: 195)
                Spacer()
                Slider(value: Binding(get: { Double(settings.delayMilliseconds) },
                                      set: { settings.delayMilliseconds = Int($0.rounded()) }),
                       in: 0...2000, step: 100) { Text("消失延时") }
                Text(String(format: "%.1f 秒", Double(settings.delayMilliseconds) / 1000))
                    .monospacedDigit().frame(width: 48)
            }

            let rows = settings.configurableActions
            ScrollViewReader { proxy in
                List {
                    ForEach(rows) { action in
                        row(for: action, in: rows)
                            .listRowInsets(EdgeInsets(top: 1, leading: 8, bottom: 1, trailing: 8))
                    }
                    .onMove(perform: settings.move)
                }
                .listStyle(.inset)
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(.separator, lineWidth: 0.5))
                .onChange(of: settings.order.map(\.id)) { old, new in
                    if new.count > old.count, let added = new.first(where: { !old.contains($0) }) {
                        proxy.scrollTo(added)
                    }
                }
            }

            HStack {
                Button { editor = CustomSearch() } label: {
                    Label("添加搜索…", systemImage: "plus")
                }
                Picker("默认搜索", selection: Binding(get: { settings.defaultSearch },
                                                    set: { settings.setDefault($0) })) {
                    ForEach(settings.searchSites) { destination in
                        Text(destination.title).tag(destination)
                    }
                }.frame(maxWidth: 238).padding(.leading, 6)
                .help("与当前放大镜交换位置，并显示所选搜索")
                Spacer()
                Button("恢复默认") { settings.reset() }
                    .disabled(settings.isDefaultLayout)
                    .help("保留并隐藏自定义搜索")
            }
        }
        .padding(20)
        .onAppear { settings.refreshInstalledChats() }
        .sheet(item: $editor) { site in
            SearchEditor(settings: settings, site: site)
        }
        .alert("删除自定义搜索？", isPresented: Binding(
            get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }
        ), presenting: pendingDelete) { site in
            Button("取消", role: .cancel) {}
            Button("删除", role: .destructive) { settings.delete(site) }
        } message: { site in
            Text(settings.defaultSearch == .custom(site)
                ? "删除「\(site.name)」后，默认搜索将恢复为 Google。"
                : "将移除「\(site.name)」及其网址。")
        }
    }

    private func row(for action: BarAction, in rows: [BarAction]) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "line.3.horizontal")
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
            BarActionIcon(action: action, defaultSearch: settings.defaultSearch)
                .frame(width: 24)
                .foregroundStyle(.secondary)
            Text(action.title).lineLimit(1).truncationMode(.tail)
                .foregroundStyle(settings.hidden.contains(action) ? .secondary : .primary)
            if action.search == settings.defaultSearch {
                Text("默认搜索").font(.caption).foregroundStyle(.secondary)
            } else if case .chat = action {
                Text("Agent 协作").font(.caption).foregroundStyle(.secondary)
            } else if action == .paste || action == .openLink {
                Text(action == .paste ? "仅可编辑选区" : "仅网址")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if case .search(.custom(let site)) = action {
                Button { editor = site } label: { Image(systemName: "pencil") }
                    .accessibilityLabel("编辑" + site.name).help("编辑搜索")
                Button { pendingDelete = site } label: { Image(systemName: "trash") }
                    .accessibilityLabel("删除" + site.name).help("删除搜索")
            }
            if let index = rows.firstIndex(of: action) {
                HStack(spacing: 4) {
                    Button {
                        settings.move(from: [index], to: index - 1)
                    } label: {
                        Image(systemName: "chevron.up").frame(width: 21, height: 22)
                    }
                    .disabled(index == 0)
                    .accessibilityLabel("上移" + action.title)
                    .help("上移")

                    Button {
                        settings.move(from: [index], to: index + 2)
                    } label: {
                        Image(systemName: "chevron.down").frame(width: 21, height: 22)
                    }
                    .disabled(index == rows.count - 1)
                    .accessibilityLabel("下移" + action.title)
                    .help("下移")
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .buttonStyle(.borderless)
            }
            Toggle(action.title, isOn: Binding(
                get: { !settings.hidden.contains(action) },
                set: { settings.setVisible($0, for: action) }
            ))
            .labelsHidden()
            .toggleStyle(.switch)
            .controlSize(.small)
        }
        .buttonStyle(.borderless)
        .frame(minHeight: 26)
        .contentShape(Rectangle())
    }
}

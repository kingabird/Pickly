import SwiftUI
import ServiceManagement
import UniformTypeIdentifiers

enum SettingsPage: String, CaseIterable, Identifiable {
    case general = "通用", bar = "操作条", translation = "翻译", excluded = "排除应用", privacy = "隐私"
    case help = "使用帮助", about = "关于"
    var id: Self { self }
    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .bar: "ellipsis.rectangle"
        case .translation: "character.bubble"
        case .excluded: "nosign"
        case .privacy: "hand.raised"
        case .help: "questionmark.circle"
        case .about: "info.circle"
        }
    }
}

struct SettingsCenter: View {
    @ObservedObject var controller: PicklyController
    @AppStorage(SublimeSelectionReader.preferenceKey) private var sublime = true

    var body: some View {
        HStack(spacing: 0) {
            List(selection: $controller.settingsPage) {
                ForEach(SettingsPage.allCases) { item in
                    if item == .help { Divider().padding(.vertical, 5).selectionDisabled() }
                    HStack(spacing: 8) {
                        Image(systemName: item.symbol)
                            .resizable()
                            .symbolRenderingMode(.monochrome)
                            .scaledToFit()
                            .frame(width: 15, height: 15)
                            .foregroundStyle(.primary)
                            .accessibilityHidden(true)
                        Text(item.rawValue)
                    }
                    .frame(maxWidth: .infinity, minHeight: 20, alignment: .leading)
                    .padding(.vertical, 5)
                    .contentShape(Rectangle())
                    .tag(item)
                }
            }
            .listStyle(.sidebar)
            .frame(width: 154)
            .background(Color(nsColor: .windowBackgroundColor))
            Divider()
            VStack(alignment: .leading, spacing: 0) {
                Text(controller.settingsPage.rawValue).font(.title2.bold())
                    .padding(.horizontal, 20).padding(.top, 18)
                switch controller.settingsPage {
                case .general: general
                case .bar: BarSettingsView(settings: controller.barSettings)
                case .translation: TranslationSettingsView()
                case .excluded: ExclusionsView(controller: controller)
                case .privacy: privacy
                case .help: HelpView()
                case .about: about
                }
            }
            .scrollContentBackground(.hidden)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Color(nsColor: .controlBackgroundColor))
        }
        .frame(width: 720, height: 550)
        .navigationTitle("Pickly 设置")
        .onAppear {
            controller.refresh()
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    private var general: some View {
        Form {
            Section {
                PermissionRow(controller: controller)
                HStack {
                    Label(controller.isPaused ? controller.pauseDescription : "鼠标划词",
                          systemImage: controller.isPaused ? "pause.circle" : "cursorarrow.rays")
                    Spacer()
                    if controller.isPaused {
                        Button("恢复划词") { controller.resume() }
                    } else {
                        Button("暂停") { controller.pause(until: .distantFuture) }
                    }
                }
            }
            Section {
                Toggle("登录时启动", isOn: Binding(
                    get: { controller.loginRequested },
                    set: { enabled in Task { await controller.setLoginEnabled(enabled) } }
                )).disabled(controller.updatingLogin)
                if let message = controller.loginError {
                    Text(message).foregroundStyle(.red).font(.callout)
                } else if controller.loginStatus == .notFound {
                    Text("未找到登录项。请从“应用程序”打开 Pickly 后重试。")
                        .foregroundStyle(.secondary).font(.callout)
                }
                if controller.loginStatus == .requiresApproval {
                    Button("前往系统设置批准…") { SMAppService.openSystemSettingsLoginItems() }
                }
            }
            Section {
                Toggle("Sublime Text 兼容模式", isOn: $sublime)
            } footer: {
                Text("通过临时复制读取选文，剪贴板历史工具可能保留副本。")
            }
        }.formStyle(.grouped)
    }

    private var privacy: some View {
        Form {
            Section("读取选文") {
                Text("只在鼠标划词后读取选区，不保存选文历史。暂停时、排除的应用和系统标记的密码框中不会读取选文。")
                Text("键盘事件仅用于收起操作条和保护手动复制，不记录输入内容。")
                if ControlSettings.current == .appProtection {
                    Text("macOS 会在 Pickly 控制其他应用时显示活动提示。关闭「实时活动」不影响划词权限，菜单栏仍会显示活动。")
                }
            }
            Section("文字去向") {
                Label("点击搜索会把选文交给所选网站，搜索词和网址可能留在浏览器历史中。", systemImage: "magnifyingglass")
                Label("Apple 翻译在本机处理。选用 DeepL 后，点击翻译会将选文发送至 DeepL。", systemImage: "character.bubble")
                Label("「Agent 协作」只填入选文，不自动发送。目标应用可能同步草稿。", systemImage: "bubble.left")
            }
            Section("剪贴板") {
                Text("复制会替换剪贴板。「Agent 协作」和 Sublime Text 兼容模式会临时使用剪贴板，历史工具可能保留副本。")
            }
        }.formStyle(.grouped)
    }

    private var about: some View {
        VStack(spacing: 8) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 96, height: 96)
            Text("Pickly").font(.largeTitle.bold())
            Text("版本 " + AppDetails.version).foregroundStyle(.secondary).textSelection(.enabled)
            UpdateCheckView().padding(.top, 8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.bottom, 44)
    }
}

struct PermissionRow: View {
    @ObservedObject var controller: PicklyController

    var body: some View {
        let scope = controller.controlAccess
        let settings = ControlSettings.current
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Label(settings.title(for: scope), systemImage: scope == .denied
                      ? "exclamationmark.circle" : "checkmark.circle.fill")
                    .foregroundStyle(scope == .denied ? Color.orange : Color.green)
                Spacer()
                Button(scope.settingsButtonTitle) { controller.openPermissionSettings() }
                    .fixedSize()
                    .help("打开「\(settings.pane)」")
            }
            Text(settings.guidance(for: scope))
                .font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct ExclusionsView: View {
    @ObservedObject var controller: PicklyController
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("在这些应用中停用划词和临时复制。").foregroundStyle(.secondary)
            List {
                ForEach(controller.exclusions.keys.sorted(), id: \.self) { id in
                    let name = controller.exclusions[id] ?? id
                    HStack(spacing: 10) {
                        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
                            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(width: 28, height: 28)
                        } else {
                            Image(systemName: "app.dashed").frame(width: 28)
                        }
                        VStack(alignment: .leading) {
                            Text(name)
                            Text(id).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                        }
                        Spacer()
                        Button("移除") { controller.setExcluded(false, id: id, name: name) }
                            .accessibilityLabel("移除" + name)
                    }.padding(.vertical, 4)
                }
            }.listStyle(.inset).clipShape(RoundedRectangle(cornerRadius: 10))
                .overlay {
                    if controller.exclusions.isEmpty {
                        ContentUnavailableView("尚未排除应用", systemImage: "app.dashed")
                    }
                }
            if let error { Text(error).foregroundStyle(.red) }
            Button { addApp() } label: { Label("添加应用…", systemImage: "plus") }
        }.padding(20)
    }

    private func addApp() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.applicationBundle]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK else { return }
        error = nil
        for url in panel.urls {
            guard let id = Bundle(url: url)?.bundleIdentifier, id != Bundle.main.bundleIdentifier else {
                error = "无法排除“\(url.lastPathComponent)”。请选择其他应用。"
                continue
            }
            controller.setExcluded(true, id: id, name: url.deletingPathExtension().lastPathComponent)
        }
    }
}

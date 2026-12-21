import SwiftUI

struct WelcomeView: View {
    @ObservedObject var controller: PicklyController
    @Environment(\.dismissWindow) private var dismissWindow
    @Environment(\.openSettings) private var openSettings
    @AppStorage("welcomeShown") private var welcomeShown = false
    @State private var selection = ""
    @State private var copied = false

    var body: some View {
        VStack(spacing: 18) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 76, height: 76)
            Text("欢迎使用 Pickly").font(.largeTitle.bold())
            Text("用鼠标选中文字，操作条就会出现在选区旁。")
                .font(.title3).foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 9) {
                PermissionRow(controller: controller)
                Text(controller.accessibilityGranted
                     ? "现在可以在其他应用里使用鼠标划词。"
                     : "授权后才能读取其他应用的选区。你可以先跳过，稍后从菜单栏授权。")
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }.padding(16).background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12))
            VStack(spacing: 10) {
                Text("在这里试试拖选或双击").font(.headline)
                TrialText(selection: $selection).frame(height: 32)
                Group {
                    if selection.isEmpty {
                        Text("示例可在授权前使用").foregroundStyle(.secondary)
                    } else if copied {
                        Label("已复制选文", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                    } else {
                        ActionBarView(actions: [.copy, .search(.google), .search(.github)],
                                      iconSize: controller.barSettings.iconSize) { action in
                            if case .search(let destination) = action, let url = destination.url(for: selection) {
                                NSWorkspace.shared.open(url)
                            } else if action == .copy {
                                NSPasteboard.general.clearContents()
                                copied = NSPasteboard.general.setString(selection, forType: .string)
                            }
                        }
                    }
                }.frame(height: 34)
            }.padding(14).frame(maxWidth: .infinity)
                .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12))
            Text("Pickly 不保存选文历史。默认在本机翻译。搜索或选用 DeepL 翻译时，文字会交给相应服务。加入草稿和 Sublime Text 兼容模式会临时使用剪贴板，历史工具可能保留副本。")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("自定义操作条…") {
                    controller.settingsPage = .bar
                    openSettings()
                    dismissWindow(id: "welcome")
                }
                Spacer()
                Button(controller.accessibilityGranted ? "开始使用" : "暂时跳过") {
                    dismissWindow(id: "welcome")
                }.keyboardShortcut(.defaultAction)
            }
        }.padding(28).frame(width: 500)
            .background(Color(nsColor: .windowBackgroundColor))
            .onChange(of: selection) { copied = false }
            .onAppear {
                welcomeShown = true
                controller.refresh()
                NSApp.activate(ignoringOtherApps: true)
            }
    }
}

// This local sample never needs Accessibility access to other apps.
private struct TrialText: NSViewRepresentable {
    @Binding var selection: String

    func makeNSView(context: Context) -> NSTextView {
        let view = SampleTextView()
        view.isEditable = false
        view.isSelectable = true
        view.drawsBackground = false
        view.string = "Pickly makes selecting text useful."
        view.font = .systemFont(ofSize: 17, weight: .medium)
        view.alignment = .center
        view.textContainerInset = NSSize(width: 0, height: 5)
        view.textContainer?.widthTracksTextView = true
        view.onSelection = { selection = $0 }
        return view
    }

    func updateNSView(_ nsView: NSTextView, context: Context) {}

    final class SampleTextView: NSTextView {
        var onSelection: ((String) -> Void)?
        override func mouseDown(with event: NSEvent) {
            onSelection?("")
            super.mouseDown(with: event)
            updateSelection()
        }
        override func mouseUp(with event: NSEvent) {
            super.mouseUp(with: event)
            updateSelection()
        }
        override func keyDown(with event: NSEvent) {
            super.keyDown(with: event)
            onSelection?("")
        }
        override func selectAll(_ sender: Any?) {
            super.selectAll(sender)
            onSelection?("")
        }
        private func updateSelection() {
            let range = selectedRange()
            guard range.location != NSNotFound else { return }
            onSelection?((string as NSString).substring(with: range).trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }
}

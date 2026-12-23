import SwiftUI

enum AppDetails {
    static var version: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "开发版"
        let build = info?["CFBundleVersion"] as? String ?? "本地"
        return "\(version) (\(build))"
    }

    static var feedback: String {
        let os = ProcessInfo.processInfo.operatingSystemVersion
        return """
        Pickly \(version) · macOS \(os.majorVersion).\(os.minorVersion).\(os.patchVersion)
        使用的应用及版本
        复现步骤
        实际结果
        预期结果
        """
    }
}

struct HelpView: View {
    @State private var copied = false
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Form {
            Section {
                HStack {
                    Text("拖选、双击或按住 Shift 点击扩选。按 Esc 或点击外部收起。")
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button("试试划词…") { openWindow(id: "welcome") }
                }
            }
            Section("常见问题") {
                DisclosureGroup("划词后没有出现操作条？") {
                    Text("键盘选中不会触发。请在「通用」点「需要权限」或「管理权限…」，确认「\(ControlSettings.current.pane)」允许 Pickly 访问当前应用。再检查暂停状态、「排除应用」和「操作条」。密码框、扫描图片和部分应用无法读取选区。")
                }
                if ControlSettings.current == .appProtection {
                    DisclosureGroup("如何把 Pickly 添加到授权列表？") {
                        Text("在「通用」点「需要权限」，再点列表左下角的「+」，选择 Pickly。若菜单里没有 Pickly，点「选取 App…」，从「应用程序」中选择 Pickly。")
                    }
                    DisclosureGroup("设置了「事先询问」后如何划词？") {
                        Text("先切换到目标应用，再从 Pickly 菜单选择「请求访问」。按系统提示允许后重新划词。若没有提示，请在「通用」点「管理权限…」，核对允许的应用。")
                    }
                    DisclosureGroup("如何只允许部分应用？") {
                        Text("在「系统与 App 保护覆盖」中点 Pickly 旁的 ⓘ，检查应用列表。已授权整台 Mac 时，先移除访问权限，再点「+」添加 Pickly 并选择应用。使用「Agent 协作」时，请同时允许选文所在的应用和目标 Agent 应用。")
                    }
                }
                DisclosureGroup("如何使用「Agent 协作」？") {
                    Text("划词后点击 Agent 图标，将选文追加到当前对话的输入框。按住 ⌥ 点击可新建对话并填入选文。两种方式都不会自动发送。")
                }
                DisclosureGroup("为什么没有粘贴或 Agent 图标？") {
                    Text("粘贴只在可编辑选区出现。Agent 图标只显示已安装的应用。请在「操作条」中检查是否隐藏了对应操作。分屏时，先点一下目标输入框再划词。")
                }
                DisclosureGroup("如何调整翻译窗口？") {
                    Text("点顶部语言可纠正识别或更换目标语言。点图钉保留译文，再次点击翻译会在原窗口更新。拖动顶部空白处移动窗口，拖动边缘调整大小。按 Esc 关闭。")
                }
                DisclosureGroup("Sublime Text 如何读取选文？") {
                    Text("在「通用」开启兼容模式后，Pickly 会临时复制选文，再恢复剪贴板。内容受保护或无法备份时会跳过。复制延迟超过约 2 秒或写入来源不明时，可能无法恢复。")
                }
                DisclosureGroup("如何卸载？") {
                    Text("如有 DeepL 密钥，先在「翻译」中删除。关闭登录时启动，退出 Pickly，将应用移到废纸篓，再从「\(ControlSettings.current.pane)」移除 Pickly。")
                }
            }
            Section {
                HStack {
                    Button(copied ? "已复制" : "复制反馈模板") {
                        NSPasteboard.general.clearContents()
                        copied = NSPasteboard.general.setString(AppDetails.feedback, forType: .string)
                    }
                    ShareLink(item: AppDetails.feedback) { Label("分享模板", systemImage: "square.and.arrow.up") }
                }
            } footer: {
                Text("模板只包含版本信息和填写提示。请移除隐私内容后，通过获取 Pickly 的渠道反馈。")
            }
        }.formStyle(.grouped)
    }
}

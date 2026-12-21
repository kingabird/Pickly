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
                    Text("键盘选中不会触发。请在「通用」检查辅助功能权限和暂停状态，再检查「排除应用」和「操作条」开关。密码框、扫描图片和部分应用无法读取选区。")
                }
                DisclosureGroup("为什么没有粘贴，或无法加入草稿？") {
                    Text("粘贴只在可编辑选区出现。点击聊天图标追加到当前草稿，按住 ⌥ 点击新建对话。分屏时请先点一下目标输入框。两种方式都不会发送消息。")
                }
                DisclosureGroup("如何调整翻译窗口？") {
                    Text("点顶部语言可纠正识别或更换目标语言。点图钉保留译文，再次点击翻译会在原窗口更新。拖动顶部空白处移动窗口，拖动边缘调整大小。按 Esc 关闭。")
                }
                DisclosureGroup("Sublime Text 如何读取选文？") {
                    Text("在「通用」开启兼容模式后，Pickly 会临时复制选文，再恢复剪贴板。内容受保护或无法备份时会跳过。复制延迟超过约 2 秒或写入来源不明时，可能无法恢复。")
                }
                DisclosureGroup("如何卸载？") {
                    Text("如有 DeepL 密钥，先在「翻译」中删除。关闭登录时启动，退出 Pickly，将应用移到废纸篓，再从系统辅助功能列表移除。")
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

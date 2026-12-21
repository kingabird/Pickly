import SwiftUI

struct UpdateCheckView: View {
    private let updates = GitHubUpdates()
    @State private var checking = false
    @State private var status: GitHubUpdates.Status?

    var body: some View {
        VStack(spacing: 7) {
            Button(checking ? "正在检查…" : "检查更新") { checking = true }
                .disabled(updates == nil || checking)
            if updates == nil {
                Text("尚未配置 GitHub 更新源").foregroundStyle(.secondary)
            } else if !checking, let status {
                switch status {
                case .upToDate:
                    Text("已是最新版本").foregroundStyle(.secondary)
                case .available(let version, let url):
                    Link("前往 GitHub 查看 \(version)", destination: url)
                case .unavailable:
                    Text("暂时无法检查更新，请稍后重试。").foregroundStyle(.secondary)
                }
            }
        }
        .font(.callout)
        .task(id: checking) {
            guard checking, let updates else { return }
            let result = await updates.check()
            guard !Task.isCancelled else { return }
            status = result
            checking = false
        }
    }
}

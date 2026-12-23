import SwiftUI

struct UpdateCheckView: View {
    private let updates = GitHubUpdates()
    @State private var checking = false
    @State private var status: GitHubUpdates.Status?

    var body: some View {
        VStack(spacing: 7) {
            Button(checking ? "正在检查…" : "检查更新") { checking = true }
                .disabled(updates == nil || checking)
            if let updates, !checking, let status {
                switch status {
                case .upToDate:
                    Text("已是最新版本").foregroundStyle(.secondary)
                case .available(let version, let page, let download):
                    HStack(spacing: 12) {
                        if let download {
                            Link("下载 Pickly \(version)", destination: download)
                            Link("版本说明", destination: page)
                        } else {
                            Link("查看 Pickly \(version)", destination: page)
                        }
                    }
                case .noRelease, .unavailable:
                    Text(status == .noRelease ? "未找到公开发布的版本" : "暂时无法检查更新，请稍后重试")
                        .foregroundStyle(.secondary)
                    Link("在 GitHub 查看版本", destination: updates.releasesURL)
                }
            } else if updates == nil {
                Text("尚未配置 GitHub 更新源").foregroundStyle(.secondary)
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

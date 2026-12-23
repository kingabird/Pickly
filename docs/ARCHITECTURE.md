# Pickly 架构与开发指南

[首页](../README.md) · [用户指南](USER_GUIDE.md) · [发布手册](RELEASING.md)

Pickly 是一个 SwiftPM 可执行程序，使用 SwiftUI、AppKit 和 macOS 辅助功能 API。最低系统版本为 macOS 15。应用以菜单栏方式运行，不需要后台服务器。构建清单见 [Package.swift](../Package.swift)。

调试构建默认只编译本机架构。发布脚本使用 `swift build -c release --arch arm64 --arch x86_64` 构建通用版，先合并两种架构再签名。详见[发布手册](RELEASING.md)。

## 本机编译与测试

从仓库根目录运行。选择带有 Swift 6 和 macOS 27.3 或更新 SDK 的 Xcode。检查当前工具链后再编译。

```bash
xcode-select -p
swift --version
xcrun --sdk macosx --show-sdk-version
swift build
swift test
swift test -c release
```

测试使用 Swift Testing。图标测试直接读取仓库内的 PNG、SVG 和 ICO 资源。若工作区路径导致 Swift 编译卡住，可以把 `Package.swift`、`Sources/`、`Tests/` 和 `Assets/` 一起复制到临时目录后运行测试。无需复制 `.env.local`、证书或历史构建产物。

### 不使用开发者证书组装本机应用

以下命令在新建的临时目录里生成调试应用，不会覆盖 `dist/`。请在同一个终端中执行。

```bash
swift build
work="$(mktemp -d)"
bin="$(swift build --show-bin-path)"
./script/assemble_app.sh debug "$bin/Pickly" "$work/Pickly.app" "$work"
codesign --force --sign - --timestamp=none "$work/Pickly.app"
codesign --verify --deep --strict "$work/Pickly.app"
echo "$work/Pickly.app"
```

先退出正在运行的 Pickly，再运行 `open "$work/Pickly.app"`。临时签名仅供本机试用，重建后可能需要重新授权。开发版和正式版使用相同的应用标识 `com.kingabird.PopBar`，可能共享偏好设置。涉及迁移、登录项或权限的测试请使用独立测试账户。

### 日常运行

[build_and_run.sh](../script/build_and_run.sh) 在本机只有一个有效的 Apple Development 签名身份时使用该身份，否则使用临时签名。可通过环境变量 `PICKLY_DEVELOPMENT_IDENTITY` 指定签名身份，设为 `-` 可强制使用临时签名。临时签名重建后可能需要重新授权。

```bash
./script/build_and_run.sh
./script/build_and_run.sh --verify
```

任选一次运行即可。该脚本会退出当前项目 `dist/` 中运行的 Pickly 或旧 PopBar 开发副本，替换 `dist/Pickly.app`。可加前缀 `PICKLY_ISOLATED_BUILD=1` 隔离编译。其他模式包括 `--debug`、`--logs` 和 `--telemetry`，后两者只在本地查看系统日志。`--verify` 只检查启动后是否有进程，无法确认真实划词或授权。

## 更名兼容

Swift 包、模块、可执行文件和应用目录使用 Pickly。为沿用原有偏好和签名身份，应用标识保留 `com.kingabird.PopBar`。DeepL 的钥匙串服务名仍为 `com.kingabird.PopBar.DeepL`。不要仅为修改显示名称而更换这两个值。签名来源或安装路径变化时，macOS 仍可能要求重新授权。

构建参数统一使用 `PICKLY_` 前缀。未设置新变量时，脚本也读取对应的旧 `POPBAR_` 变量。更新源默认为 `kingabird/Pickly`。如需关闭，请设置 `PICKLY_GITHUB_REPOSITORY=''`。

## 从一次选择到一次操作

源码位于 [Sources/Pickly](../Sources/Pickly/)。界面和浮窗操作在主线程处理，可能等待其他应用响应的选区查询由独立的 `SelectionProbe` actor 串行执行。

1. **启动和权限**　`App/PicklyApp.swift` 创建菜单栏和设置等场景。`PicklyController` 处理权限、暂停、排除应用和登录启动，在应用切换、唤醒及定时检查时刷新状态。macOS 27.3 起，`ControlPermission` 用 `kAXTrustedCheckTargetAllApplications` 区分完整和部分授权。状态只用于界面和监听开关，实际操作按目标应用标识重新检查。仅用户点击菜单请求时才对单个目标设置提示选项。
2. **鼠标手势**　`Services/SelectionMonitor.swift` 配对鼠标按下与松开，识别拖选、双击和 Shift 点击。新手势取消旧检查，读取前后校验活动应用。键盘事件用于取消和关闭，不会创建新选区任务。
3. **读取选文**　`AccessibilitySelectionReader` 尝试鼠标所在控件和焦点控件。`SelectionParagraphs` 仅按可核对的段落边界补换行。必须区分读取成功、无选文和禁止访问。禁止访问时不能转入剪贴板兼容路径。
4. **特殊编辑器**　符合条件的 Sublime Text 选择由 `SublimeSelectionReader` 临时复制。`ClipboardSnapshot` 负责备份和恢复。等待选文与恢复剪贴板使用不同的时限，旧操作即使不再弹条也可能仍在恢复。
5. **展示和执行**　`OverlayCoordinator` 根据链接、可编辑性、安装状态和 `BarSettings` 生成可见操作，定位 AppKit 浮窗，承载 SwiftUI 的 `ActionBarView`。执行时重新确认来源应用，避免把操作发给已切换的窗口。

## 常见修改入口

| 需要调整 | 主要文件 | 建议复测 |
| --- | --- | --- |
| 排序、显示、图标与默认搜索 | `Models/BarAction.swift`、`Views/BarSettingsView.swift`、`SearchEditor.swift`、`SearchSiteIcon.swift` | `BarSettingsTests`，浅色和深色预览，图标透明度、聊天客户端安装组合及重装后的排序 |
| 打开链接、搜索模板和编码 | `Services/WebLink.swift`、`SearchDestination.swift` | `WebLinkTests`、`SearchDestinationTests`，混合文本和特殊字符 |
| 粘贴和聊天草稿 | `SelectionClipboard.swift`、`ChatDestination.swift`、`ChatDraft.swift` | `ChatDraftTests`，焦点改变、已有草稿、用户中途复制，确认未发送 |
| 翻译方向、批次和进度 | `TranslationOptions.swift`、`TranslationLanguageDetector.swift`、`TranslationLayout.swift`、`TranslationJob.swift` | `TranslationLayoutTests`、`TranslationJobTests`，空行、长文和取消后换选 |
| 翻译引擎及密钥 | `AppleTranslationService.swift`、`DeepLTranslationService.swift`、`DeepLKeychain.swift` | `DeepLConfigurationTests`，缺少语言包、无密钥和断网 |
| 窗口与生命周期 | `TranslationHostView.swift`、`TranslationCardView.swift`、`TranslationWindowState.swift`、`OverlayCoordinator.swift` | `OverlayStateTests`、`AppLifecycleTests`，屏幕边缘、固定和缩放 |
| 手动更新 | `GitHubUpdates.swift`、`UpdateCheckView.swift` | `GitHubUpdatesTests`，未配置、离线、无效标签、版本比较和通用安装包选择 |

## 状态与隐私边界

- `UserDefaults` 存放设置，DeepL 密钥单独使用钥匙串。选区、草稿和译文不作为历史记录持久化。修改设置结构时保留旧标识并测试已有偏好。
- 每次打开新翻译任务会取消前一个任务。翻译按行拆分和合并，只保留换行及空行。临时切换语言可以重新翻译，完成后的双箭头交换复用已取得的文本。
- 应用内主动网络请求集中在 DeepL 翻译和可选 GitHub 检查。搜索、打开网址及聊天草稿交给其他应用。涉及数据去向的变更需同步[隐私说明](../PRIVACY.md)和设置中的提示。

## 贡献与验证

修改一个行为时优先补相应回归测试，例如 `swift test --filter SearchDestinationTests`。提交前检查 `git diff --check`，并在变更说明中区分自动化测试、模拟操作和真实鼠标验收。跨应用修改应使用无敏感内容的样例，覆盖连续拖选、键盘选区不弹条、焦点切换和受保护输入。

请勿提交密钥、私钥、签名身份、剪贴板样本或未获授权的素材。面向用户的变化同步[更新日志](../CHANGELOG.md)。发布前请按[发布手册](RELEASING.md)在干净的源码副本中验证。

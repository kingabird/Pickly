# Pickly

免费开源的 macOS 菜单栏划词工具。用鼠标选中文字，直接复制、粘贴、打开链接、搜索、翻译，或把选文添加到 Agent 的对话输入框。纯键盘选区不会弹出操作条。

**[下载 Pickly 0.9.4 通用版](https://github.com/kingabird/Pickly/releases/download/v0.9.4/Pickly-0.9.4-1-universal.dmg)** · [版本说明与校验值](https://github.com/kingabird/Pickly/releases/tag/v0.9.4) · [安装指南](docs/USER_GUIDE.md)

适用于 macOS 15 及以上，安装包已通过 Apple 公证。打开 DMG，将 Pickly 拖入「应用程序」。通用版包含 Apple 芯片和 Intel 两种架构，Intel Mac 实机验证尚未完成。

![Pickly 的 Agent 协作示例：选中一段需求，鼠标悬停在操作条的 ChatGPT 图标上。](docs/images/agent-collaboration.png)

## 开始使用

- **第一次使用**　打开 Pickly 后可先在引导页试划词。点击「需要权限」为 Pickly 授权。macOS 27.3 起，在「系统与 App 保护覆盖」点左下角的「+」添加 Pickly，可只允许指定应用。旧系统使用辅助功能权限。详见[安装与使用指南](docs/USER_GUIDE.md)。
- **翻译**　默认使用 Apple 系统翻译，中文译为英文，其他语言译为简体中文。支持保留换行和空行、固定窗口、切换语言。可选 DeepL 需自备 API 密钥，可能消耗付费额度。
- **搜索**　在「设置 → 操作条」添加网站、切换默认搜索、调整按钮顺序或隐藏操作。自定义网址使用 HTTPS 和一个 `{query}` 占位符。
- **[Agent 协作](docs/USER_GUIDE.md#agent-协作)**　点击 ChatGPT、Paseo、Orca 或 Hermes 图标，把选文追加到当前对话的输入框。按住 ⌥ 点击可新建对话。两种方式都不会自动发送。
- **隐私**　不保存选文历史。搜索、翻译和 Agent 协作涉及的数据去向、Sublime Text 临时剪贴板的限制见[隐私说明](PRIVACY.md)。

## 从源码开始

在装有 Swift 6 和 macOS 27.3 或更新 SDK 的 Mac 上，运行以下命令。编译和运行测试无需 DeepL 密钥或 Developer ID。

```bash
git clone https://github.com/kingabird/Pickly.git
cd Pickly
swift test
./script/build_and_run.sh
```

[架构与开发指南](docs/ARCHITECTURE.md)包含组装本机应用、签名、测试和贡献说明。正式签名、打包、公证、发布及回退流程见[发布手册](docs/RELEASING.md)。

## 版本与反馈

- [更新日志](CHANGELOG.md)记录各版本的功能和使用限制。
- 在「设置 → 关于」点击「检查更新」，可查看新版说明并下载通用安装包。
- 「设置 → 使用帮助」可复制反馈模板。欢迎使用无敏感信息的示例在 [GitHub Issues](https://github.com/kingabird/Pickly/issues) 反馈。

## 许可

Pickly 免费提供，自有代码和文档采用 [MIT 许可](LICENSE)，允许修改、再分发和商业使用，须保留版权及许可声明。第三方品牌标识和服务另见[第三方资源声明](THIRD_PARTY_NOTICES.md)。

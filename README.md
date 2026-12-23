# Pickly

免费开源的 macOS 菜单栏划词工具。用鼠标选中文字，直接复制、粘贴、打开链接、搜索、翻译，或把选文追加到聊天草稿。纯键盘选区不会弹出操作条。

**当前为 0.9.3 开发版**，需要 macOS 15 或更新版本。默认构建通用版，包含 Apple 芯片和 Intel 两种架构。Intel Mac 实机验证尚未完成。当前仅提供源码，尚未发布公证安装包。

## 开始使用

- **第一次使用**　打开 Pickly 后可先在引导页试划词。点击「需要权限」为 Pickly 授权。macOS 27.3 起，在「系统与 App 保护覆盖」点左下角的「+」添加 Pickly，可只允许指定应用。旧系统使用辅助功能权限。详见[安装、使用与升级指南](docs/USER_GUIDE.md)。
- **翻译**　默认使用 Apple 系统翻译，中文译为英文，其他语言译为简体中文。支持保留换行和空行、固定窗口、切换语言。可选 DeepL 需自备 API 密钥，可能消耗付费额度。
- **搜索**　在「设置 → 操作条」添加网站、切换默认搜索、调整按钮顺序或隐藏操作。自定义网址使用 HTTPS 和一个 `{query}` 占位符。
- **加入草稿**　支持 ChatGPT、Paseo、Orca 和 Hermes。点击追加，按住 ⌥ 点击新建对话。两种方式都不会自动发送。
- **隐私**　不保存选文历史。搜索、翻译和草稿涉及的数据去向、Sublime Text 临时剪贴板的限制见[隐私说明](PRIVACY.md)。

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

- [更新日志](CHANGELOG.md)记录用户可见的变化。发布前将继续验证跨应用划词、权限、升级和安装。
- 「设置 → 关于」可查看版本。GitHub 更新源默认留空，配置后可手动检查更新。
- 「设置 → 使用帮助」可复制反馈模板。欢迎使用无敏感信息的示例在 [GitHub Issues](https://github.com/kingabird/Pickly/issues) 反馈。

## 许可

Pickly 免费提供，自有代码和文档采用 [MIT 许可](LICENSE)，允许修改、再分发和商业使用，须保留版权及许可声明。第三方品牌标识和服务另见[第三方资源声明](THIRD_PARTY_NOTICES.md)。

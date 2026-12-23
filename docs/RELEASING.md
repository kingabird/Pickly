# Pickly 发布与回退手册

[首页](../README.md) · [更新日志](../CHANGELOG.md) · [第三方资源声明](../THIRD_PARTY_NOTICES.md)

当前版本为 0.9.4（构建 1）。新版交付文件应为 `Pickly.app` 和 `Pickly-版本-构建号-universal.dmg`。以下命令供维护者按阶段使用。上传 Apple 与公开发布是两次独立操作，分别确认后再执行。

## 1. 确定发布内容

- 选择经过审查的提交，记录 `git rev-parse HEAD`、系统、Xcode、芯片架构、版本和构建号。在干净检出目录构建。先归档已有交付物，脚本会替换同名应用和 DMG。
- 将[更新日志](../CHANGELOG.md)的待发布内容整理为正式版本，注明日期、支持环境、已知限制、迁移方式和反馈渠道。保留上一可信正式版、校验值和对应源码。首次发布没有旧版时，写明如何退出和卸载。
- 核对[隐私说明](../PRIVACY.md)和[第三方资源声明](../THIRD_PARTY_NOTICES.md)。检查源码、资源、生成包和构建日志，排除实际令牌、私钥、个人配置和本地测试数据。旧开发包不得上传。
- 检查拟推送的提交、作者邮箱和所有资源，排除本机签名身份及未经确认的第三方素材。请勿推送私有开发历史或本机归档。
- 运行 `swift test` 和 `swift test -c release`。在 macOS 27.3 及以后分别验证未授权、部分授权、所有应用授权和权限页跳转，旧系统复测辅助功能引导。逐项验证权限撤销、真实鼠标换选、剪贴板恢复、草稿未发送、翻译取消和旧配置升级。未测项保留明确状态。

## 2. 配置版本和更新源

下文以 0.9.4（构建 1）通用版为例，请在同一终端、仓库根目录执行。版本由两段或三段数字组成，构建号为正整数。未设置时默认值为 0.9.4 和 1。脚本兼容同名的旧 `POPBAR_` 参数，新前缀优先。

```bash
export PICKLY_VERSION=0.9.4
export PICKLY_BUILD_NUMBER=1
export PICKLY_GITHUB_REPOSITORY=kingabird/Pickly
security find-identity -v -p codesigning
```

默认更新源为 `kingabird/Pickly`。自行分发的分支请填写自己的仓库。空值表示关闭更新检查。只有手动点击才会请求 `https://api.github.com/repos/owner/repo/releases/latest`。正式标签使用 `v0.9.4` 或 `0.9.4`。每个版本附加一个 `Pickly-版本-构建号-universal.dmg` 及其 `.sha256` 文件。找不到唯一匹配的 DMG 时，应用只提供发布页入口。应用忽略草稿和预发布版本，只比较版本号，单独增加构建号无法提醒升级。

钥匙串需有带私钥的 Developer ID Application 签名身份。若存在多个身份，设置 `PICKLY_SIGNING_SHA1` 为目标证书的 40 位十六进制指纹。保持签名团队和应用标识一致。不要在文档、命令历史或仓库里保存凭据。

## 3. 本地签名和组装

```bash
./script/build_release.sh
app="dist/Release/Pickly.app"
plutil -p "$app/Contents/Info.plist"
lipo -archs "$app/Contents/MacOS/Pickly"
./script/verify_release.sh "$app"
xcrun vtool -show-build "$app/Contents/MacOS/Pickly"
codesign -dv --verbose=4 "$app"
find "$app/Contents/Resources" -type f
```

确认 `lipo` 同时列出 `arm64` 和 `x86_64`，并用 `vtool` 核对两种架构的 `minos` 均为 15.0。核对显示名和可执行文件名均为 `Pickly`，并核对保留的应用标识 `com.kingabird.PopBar`、版本、架构、最低系统、更新仓库、Developer ID Application、runtime 标志和安全时间戳。检查 LICENSE、PRIVACY.md、THIRD_PARTY_NOTICES.md 均在资源目录中，`ActionIcons` 含 5 个图标，`SearchIcons` 含 8 个图标，无配置文件或多余可执行文件。打包前修复任何不一致。

```bash
./script/build_dmg.sh --use-existing
dmg="dist/Release/Pickly-${PICKLY_VERSION}-${PICKLY_BUILD_NUMBER}-universal.dmg"
hdiutil verify "$dmg"
codesign --verify --strict --verbose=2 "$dmg"
```

`--use-existing` 会再次验证两种架构及其签名，缺少任一架构会停止打包。版本和仓库取决于该应用的构建配置。省略该参数会重新构建。只读挂载并核对 App、签名与指向 `/Applications` 的快捷方式，检查后弹出。这里的脚本只向 Apple 获取签名时间戳，不会提交公证或发布。

## 4. 授权后向 Apple 提交公证

按 [Apple 公证说明](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution)和[命令行流程](https://developer.apple.com/documentation/security/customizing-the-notarization-workflow)准备凭据。首次可用 `xcrun notarytool store-credentials "Pickly-Notary"` 按提示在本机钥匙串保存配置。已有配置时复用实际名称。

下列命令会把选定的 DMG 上传给 Apple。核对路径、版本与批准范围后再运行。

```bash
profile="Pickly-Notary"
xcrun notarytool submit "$dmg" --keychain-profile "$profile" --wait
```

记录提交 ID。若等待中断，使用 `xcrun notarytool info "$submission_id" --keychain-profile "$profile"` 查询，用真实提交 ID 设置 `submission_id`。未获 Accepted 时停止发布，使用 `xcrun notarytool log "$submission_id" --keychain-profile "$profile" notary-log.json` 查看原因。日志仅留本机。修复后重建并复验。

仅在结果为 Accepted 时执行以下步骤。附加票据会改变 DMG，因此最后再生成校验值。

```bash
xcrun stapler staple "$dmg"
xcrun stapler validate "$dmg"
codesign --verify --strict --verbose=2 "$dmg"
hdiutil verify "$dmg"
spctl --assess --type open --context context:primary-signature --verbose=4 "$dmg"
shasum -a 256 "$dmg"
```

不要在附加票据后重新打包或替换内容。若构建产物改变，应从签名和公证阶段重新验证。

## 5. 安装、上线与复查

1. 使用同一份最终 DMG，分别在 Apple 芯片和 Intel Mac 上测试安装，覆盖 macOS 15 和当前支持的系统。通过受控下载保留隔离属性，在干净账户或另一台 Mac 上按[用户指南](USER_GUIDE.md)安装。不移除隔离属性，不关闭 Gatekeeper。
2. 对安装副本运行 `syspolicy_check distribution /Applications/Pickly.app` 和 `codesign --verify --deep --strict /Applications/Pickly.app`。首次启动检查引导、授权、真实划词、离线翻译、登录启动及重登。再用旧版偏好测试升级。测试失败时停止分发。
3. 记录候选包文件名、SHA-256、签名与公证结果和验收范围。发布页提供对应源码、安装包、校验值、系统要求、变更、已知限制、隐私说明、反馈渠道和回退路径。只有实际存在并经验证的链接才能写入首页。
4. 确认公开发布后，再发布对应标签与正式 Release。重新下载核对 SHA-256 和首次打开，使用已配置同一仓库的旧版本检查更新链接。当前版本应显示已是最新，网络失败不应影响划词。

## 6. 出现问题时回退

- **尚未发布**　停止上传和分发，保留失败日志与原包，修复后使用新的构建号重新验收。不要覆盖已公开版本的同名文件。
- **已经发布**　先在发布渠道说明受影响版本、风险和暂停使用方法。经维护者确认后停止提供问题包，重新指向已验证的安全版本，复查下载页和更新接口。如果涉及泄露，先停用受影响的凭据并通知受影响者。
- **已安装用户**　更新检查不会提示降级。引导用户退出应用，按[回退步骤](USER_GUIDE.md)手动安装可信旧版。旧版不能兼容当前设置或没有可信旧版时，先停用，再发布更高版本号的修复包。不要要求用户删除全部偏好或绕过系统安全检查。

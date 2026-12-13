# screen-snap

[English](README.md)

![macOS 14.0+](https://img.shields.io/badge/macOS-14.0%2B-263445)
![Swift 6](https://img.shields.io/badge/Swift-6-E65B36)
![Zero Dependencies](https://img.shields.io/badge/Zero_Dependencies-26785A)
![MIT License](https://img.shields.io/badge/MIT_License-466AA6)

**v1.0.0** 是 screen-snap 的首个公开版本。这款原生截图与标注应用支持 **macOS 14.0 及以上版本**，可截取窗口或区域，并在分享前完成标注与美化。图片编辑、文字识别和截图历史均在本机运行。项目采用 [MIT 许可证](LICENSE)。

![编辑与美化窗口](docs/images/beautify-editor.png)

## 界面预览

<table>
  <tr>
    <td width="50%" valign="top"><img src="docs/images/capture-overlay.png" alt="带有可编辑标注与悬浮工具栏的截图选区"><br><strong>智能截图。</strong>直接在选区内标注和打码。</td>
    <td width="50%" valign="top"><img src="docs/images/ocr-result.png" alt="带有可编辑正文和段落控制的离线文字识别结果"><br><strong>离线文字识别。</strong>复制前可核对和调整文字。</td>
  </tr>
  <tr>
    <td valign="top"><img src="docs/images/history-browser.png" alt="带有缩略图和详情面板的历史记录窗口"><br><strong>历史记录。</strong>浏览和复用近期截图。</td>
    <td valign="top"><img src="docs/images/settings-general.png" alt="显示原生工具栏标签页和屏幕录制状态的通用设置"><br><strong>设置。</strong>在通用页调整截图选项并检查权限。</td>
  </tr>
</table>

## 功能

- **智能截图。** 点击高亮窗口可单独截取该窗口并保留透明圆角。也可以拖拽框选区域，或按 `⌘A` 截取指针所在的显示器。十字准线和像素放大镜显示 HEX 和 RGB 色值。框选前按 `C` 可复制 HEX 色值。
- **11 种可编辑标注工具。** 支持矩形、椭圆、直线、箭头、画笔、荧光笔、自动编号和支持中日韩输入法的行内文字。打码工具统一收纳矩形马赛克、画笔马赛克和高斯模糊。标注可移动、缩放、调整样式或删除，支持最多 100 步撤销与重做。
- **编辑与美化。** 在下沉式工作台的悬浮画板上继续编辑矢量标注，并调整留白、圆角、阴影和宽高比。可选择 9 种内置背景、设置自定义颜色，或在文件选择器中批量选取图片，也可从 Finder 拖入图片。导入的预设会在重启后保留，自动校正 EXIF 方向并按 SHA-256 去重。可通过悬停时显示的按钮或右键菜单移除预设。
- **画布缩放与平移。** 在触控板上双指捏合缩放、双指轻点两下进行智能缩放，或按住 `⌘` 或 `⌥` 滚动，以指针位置为中心缩放。按住 `Space` 拖拽或按鼠标中键拖拽即可平移。编辑器实时显示缩放比例，`⌘9` 适合窗口，`⌘0` 恢复 100%。
- **结构化离线文字识别。** 通过 Apple Vision 在本机识别英文、简体中文和繁体中文。紧凑的 Liquid Glass 结果窗口支持编辑正文、切换保留换行与合并段落，以及展开原图预览。可复制选中文字或全文，识别过程不会自动改写剪贴板。
- **浮动贴图与导出。** 将多张截图固定在独立浮动窗口中，分别调整缩放和不透明度。`PinZoomPolicy` 根据图片大小和显示器限制缩放上限。快速保存和另存为均支持 PNG 与 JPEG，渲染保留 Display P3 广色域，并使用增量缓存处理大尺寸截图。
- **本地截图历史。** 按 `⌘Y` 查看缩略图和详情，并可复制、保存、贴图、识别文字，或在编辑与美化中重新打开截图。成品 PNG 按 SHA-256 去重，保存时打码已合入图片，无法从历史记录还原。删除单条记录需要确认。可在设置中调整保留条数与天数（默认 50 条和 30 天）、暂停记录或清空历史。
- **原生界面。** macOS 26 上，悬浮工具栏、文字识别结果窗口等控件使用 Liquid Glass。macOS 14–15 使用系统材质。菜单栏仅有「截图」「历史记录」「设置」「退出」四个常驻项目，贴图开启时会显示「关闭所有贴图」。设置分为「通用」「快捷键」「导出与历史」三个原生分组标签页。按 `?` 查看快捷键总览，悬停立即显示工具提示。「通用」页的登录时启动由 `SMAppService` 实现。

## 安装

1. 在本仓库的 **Releases（发行版）** 页面下载通用版 DMG、ZIP 和 `SHA256SUMS.txt`，放在同一文件夹。两种安装包均支持 Apple 芯片（`arm64`）和 Intel（`x86_64`）。在下载目录中验证文件。

   ```sh
   shasum -a 256 -c SHA256SUMS.txt
   ```

2. 打开 DMG 或解压 ZIP，将 `screen-snap.app` 拖入「应用程序」文件夹，再从那里打开。应用图标会出现在菜单栏。
3. 若 macOS 门禁拦截了来源可信且已校验的临时签名构建，请在首次尝试打开后前往「系统设置 → 隐私与安全性 → 仍要打开」，再点击「打开」确认。也可以使用以下命令移除该应用包的扩展属性（包括隔离标记）。[Apple 的门禁指南](https://support.apple.com/zh-cn/102445)

   ```sh
   xattr -cr "/Applications/screen-snap.app"
   ```

4. 在「系统设置 → 隐私与安全性 → 屏幕录制」（较新的 macOS 版本显示为「录屏与系统录音」）中授权 screen-snap。在应用提示或设置中选择「重启并检查」，也可以退出后重新打开应用。[Apple 的屏幕录制权限指南](https://support.apple.com/zh-cn/guide/mac-help/mchld6aa7d23/27/mac/27)

如果替换临时签名构建后无法截图，请退出应用并重置屏幕录制授权，再打开应用、授权并重启。如果改过应用标识符，请在命令中使用实际值。

```sh
tccutil reset ScreenCapture io.github.screen-snap.app
```

也可以[从源码构建和打包](#从源码构建和打包)。

## 快速上手

按默认全局快捷键 `⌃⌘C`，点击高亮窗口或拖出选区，即可添加标注。按 `E` 打开编辑与美化，或按 `Return` 复制截图。

| 快捷键 | 操作 |
| --- | --- |
| `⌘A` | 选中指针所在的显示器 |
| 方向键 / `⇧` + 方向键 | 以 1 个屏幕点为步长移动选区或调整大小 |
| 框选前按 `C` | 复制放大镜采样的 HEX 色值 |
| 编辑标注时按 `⌘Return` | 确认行内文字 |
| `⌘Z` / `⇧⌘Z` | 撤销 / 重做 |
| `⇧⌘O` / `⇧⌘P` | 文字识别 / 贴图 |
| `⌘S` / `⇧⌘S` | 快速保存 / 另存为 |
| `⌘+` / `⌘−` | 在编辑与美化中放大 / 缩小 |
| `⌘0` / `⌘9` | 将画布缩放到 100% / 适合窗口 |
| `Space` + 拖拽 | 平移缩放后的画布 |
| `⌘Y` | 打开历史记录（可在设置中配置全局快捷键） |
| `?` | 显示或隐藏快捷键总览 |

## 隐私与权限

应用不会发起网络请求、上传数据或收集遥测。屏幕录制是 screen-snap 唯一请求的 macOS 权限。

- `~/Library/Application Support/io.github.screen-snap.app/History/` 只保存复制或保存后的成品 PNG 及其缩略图。目录权限为 `0700`，文件权限为 `0600`，并排除在 Time Machine 备份之外。可在设置中调整自动清理规则、暂停记录或永久清空历史。
- `~/Library/Application Support/io.github.screen-snap.app/BeautifyPresets/` 保存用户导入的背景图片及其缩略图。目录权限为 `0700`，文件权限为 `0600`。可随时在预设网格中逐项移除。

有关存储和漏洞报告流程，详见[安全政策](SECURITY.md)。

## 从源码构建和打包

请使用 Xcode 16 或更高版本及 Swift 6，在仓库根目录运行以下命令。Xcode 26 和 macOS 26 SDK 可启用原生 Liquid Glass 与居中、无阴影的单窗口捕获。

```sh
swift test
zsh scripts/build-app.sh
open "$HOME/Library/Developer/screen-snap/build/screen-snap.app"
```

默认生成临时签名的 Release 应用。设置 `SCREENSNAP_CONFIGURATION=debug` 可构建 Debug 应用，`SCREENSNAP_BUILD_DIR` 可更改输出目录，`SCREENSNAP_BUNDLE_ID` 可更改应用标识符。沿用同一签名身份和应用标识符有助于保留屏幕录制授权。若钥匙串只有一个有效的 Apple Development 或 Developer ID Application 签名身份，可传入 `--auto-sign`，也可以直接设置 `SCREENSNAP_SIGNING_IDENTITY`。

```sh
SCREENSNAP_UNIVERSAL=1 zsh scripts/package-release.sh
```

该命令在构建目录中生成通用版应用、DMG、ZIP 和 `SHA256SUMS.txt`。省略 `SCREENSNAP_UNIVERSAL=1` 时只打包构建机器对应的架构。

如需 Apple 公证，请将 `SCREENSNAP_SIGNING_IDENTITY` 设为 Developer ID Application 签名身份，将 `SCREENSNAP_NOTARY_PROFILE` 设为通过 `xcrun notarytool store-credentials` 创建的凭证配置。若凭证保存在自定义钥匙串中，请通过 `SCREENSNAP_NOTARY_KEYCHAIN` 指定路径。打包脚本会为应用和 DMG 附加公证票据，ZIP 中包含已附加票据的应用。[Apple 的公证指南](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution/)

## 架构

| SwiftPM 目标 | 职责 |
| --- | --- |
| `ScreenSnapCore` | 截图与标注几何逻辑、Display P3 合成与 `LayeredCanvasRenderer` 增量渲染、`BeautifyComposer`、`BeautifyZoomPolicy`、本地 `BeautifyImagePresetStore` 和 `CaptureHistoryStore`、结构化 OCR、`PinZoomPolicy` 与 ImageIO 编码。 |
| `ScreenSnap` | 原生 AppKit 与 SwiftUI 界面、截图和导出协调、屏幕录制权限、`DesignSystem`、编辑器、文字识别和历史窗口、浮动贴图、快捷键、设置与本地化。 |

## 验证与兼容性

| 验证范围 | v1.0.0 状态 |
| --- | --- |
| SwiftPM | 88 项单元测试，覆盖截图、标注、渲染、历史、文字识别、预设与缩放逻辑 |
| 本地化 | 343 个英文与简体中文键一一对应，格式占位符一致 |
| Apple 芯片上的 macOS 26 | 在内置视网膜显示屏上验证原生 Liquid Glass。合成窗口验证覆盖英文浅色和简体中文深色。 |
| macOS 14–15 材质回退 | Release 构建通过 `-DSCREENSNAP_LEGACY_GLASS -warnings-as-errors` 检查。GitHub Actions CI 使用 `macos-15`。 |
| 多显示器截图 | 合成显示器测试覆盖混合缩放的几何处理 |
| 通用版发行包 | Release 工作流验证 `arm64` 与 `x86_64` 架构、应用签名、DMG 和文件校验和。 |

欢迎在 Intel Mac、运行 macOS 14–15 的实体设备及外接混合缩放显示器上参与测试。

## 路线图

- 滚动时实时拼接长截图。
- 将区域或窗口录制为 MP4 和 GIF，视频可选录制系统音频。

另见[更新日志](CHANGELOG.md)、[贡献指南](CONTRIBUTING.md)、[行为准则](CODE_OF_CONDUCT.md)和[安全政策](SECURITY.md)。

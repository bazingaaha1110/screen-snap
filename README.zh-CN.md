# screen-snap

[English](README.md)

![macOS 14.0+](https://img.shields.io/badge/macOS-14.0%2B-263445)
![Swift 6](https://img.shields.io/badge/Swift-6-E65B36)
![Zero Dependencies](https://img.shields.io/badge/Zero_Dependencies-26785A)
![MIT License](https://img.shields.io/badge/MIT_License-466AA6)

轻量、原生的 **macOS 14.0+** 截图、标注、美化与离线 OCR 工具。纯 Swift 构建，零第三方依赖，全程本机离线运行。

![编辑与美化窗口](docs/images/beautify-editor.png)

## 核心功能

- **智能截图** — 点击高亮窗口（保留透明圆角）、拖拽框选区域或 `⌘A` 截取当前屏幕；内置像素放大镜，框选前按 `C` 复制 HEX 色值。
- **11 种可编辑标注** — 矩形、椭圆、直线、箭头、画笔、荧光笔、自动编号、支持中文输入法的行内文字，以及矩形/画笔马赛克与高斯模糊（支持 100 步撤销/重做）。
- **编辑与美化** — 自由调节留白、圆角、阴影与宽高比；内置 9 种背景，支持自定义颜色与导入本地图片预设；触控板双指捏合 / `⌘`+滚轮缩放，`Space`+拖拽平移。
- **离线文字识别（OCR）** — 基于 Apple Vision 本机识别中英文，支持编辑结果、保留换行/合并段落切换及原图预览。
- **浮动贴图与历史记录** — 多图置顶贴图（支持缩放与透明度调节）；按 `⌘Y` 随时浏览、复制、识别文字或重新美化历史截图。
- **原生体验** — macOS 26 适配 Liquid Glass，macOS 14–15 使用原生材质，全程保留 Display P3 广色域。

## 界面预览

<table>
  <tr>
    <td width="50%" valign="top"><img src="docs/images/capture-overlay.png" alt="截图与标注悬浮栏"><br><strong>截图与标注</strong></td>
    <td width="50%" valign="top"><img src="docs/images/ocr-result.png" alt="离线 OCR 结果窗口"><br><strong>离线文字识别</strong></td>
  </tr>
  <tr>
    <td valign="top"><img src="docs/images/history-browser.png" alt="截图历史记录"><br><strong>截图历史</strong></td>
    <td valign="top"><img src="docs/images/settings-general.png" alt="通用设置"><br><strong>原生设置</strong></td>
  </tr>
</table>

## 安装

1. 前往 [Releases（发行版）](https://github.com/bazingaaha1110/screen-snap/releases/latest) 下载通用版 **DMG** 或 **ZIP**（同时支持 Apple 芯片与 Intel）。
2. 将 `screen-snap.app` 拖入「应用程序」文件夹并打开（图标常驻菜单栏）。
3. 在「系统设置 → 隐私与安全性 → 屏幕录制」中勾选授权，点击 **重启并检查** 即可使用。

<details>
<summary>校验和检查与首次打开门禁提示（临时签名版）</summary>

将 `SHA256SUMS.txt` 与安装包下载至同一目录后执行：

```sh
shasum -a 256 -c SHA256SUMS.txt
```

若首次打开被 macOS 门禁拦截，请前往「系统设置 → 隐私与安全性 → 仍要打开」（[Apple 指南](https://support.apple.com/zh-cn/102445)），或对已校验的应用包清除隔离属性：

```sh
xattr -cr "/Applications/screen-snap.app"
```

覆盖更新临时签名版后若无法截图，重置权限并重新授权即可：

```sh
tccutil reset ScreenCapture io.github.screen-snap.app
```

</details>

## 常用快捷键

默认全局截图快捷键为 `⌃⌘C`（可在设置中修改）；截图界面按 `?` 查看完整快捷键列表。

| 快捷键 | 功能 |
| --- | --- |
| `⌃⌘C` | 开始截图 |
| `⌘A` / `C` | 选中当前显示器 / 框选前复制 HEX 色值 |
| `Return` / `E` | 复制截图 / 打开编辑与美化 |
| `⇧⌘O` / `⇧⌘P` | 离线文字识别 / 贴图置顶 |
| `⌘S` / `⇧⌘S` | 快速保存 / 另存为（PNG / JPEG） |
| `⌘Z` / `⇧⌘Z` | 撤销 / 重做标注 |
| `⌘+` / `⌘−` / `⌘9` / `⌘0` | 放大 / 缩小 / 适合窗口 / 100%（`Space`+拖拽平移） |
| `⌘Y` | 打开历史记录 |

## 隐私与权限

- **100% 离线** — 零网络请求、零遥测、零云端上传。
- **单权限** — 仅申请「屏幕录制」权限。
- **私有本地存储** — 均保存在 `~/Library/Application Support/io.github.screen-snap.app/`（目录 `0700`，文件 `0600`）：
  - `History/` — 仅保存复制或保存后的成品 PNG（已排除 Time Machine 备份，可在设置中调整保留策略、暂停或清空）。
  - `BeautifyPresets/` — 用户导入的背景图片预设，可随时移除。

## 从源码构建

需要 Xcode 16+ 与 Swift 6（Xcode 26 / macOS 26 SDK 启用原生 Liquid Glass）。

```sh
swift test
zsh scripts/build-app.sh
open "$HOME/Library/Developer/screen-snap/build/screen-snap.app"
```

<details>
<summary>打包通用版 DMG/ZIP 与可选 Apple 公证</summary>

```sh
SCREENSNAP_UNIVERSAL=1 zsh scripts/package-release.sh
```

如需正式公证，配置 `SCREENSNAP_SIGNING_IDENTITY`（Developer ID Application）、`SCREENSNAP_NOTARY_PROFILE` 及可选 `SCREENSNAP_NOTARY_KEYCHAIN` 即可自动完成签名、公证与票据附加。

</details>

---

[更新日志](CHANGELOG.md) · [贡献指南](CONTRIBUTING.md) · [行为准则](CODE_OF_CONDUCT.md) · [安全政策](SECURITY.md) · [MIT 许可证](LICENSE)

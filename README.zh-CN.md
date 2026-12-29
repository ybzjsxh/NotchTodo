<p align="center">
  <img src=".github/assets/notchtodo-logo.png" alt="NotchTodo" width="112">
</p>

<h1 align="center">NotchTodo</h1>

<p align="center">留一点空间，给重要的事。</p>

<p align="center">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MITNC--1.1-1f2937?style=flat-square" alt="License: MITNC-1.1"></a>
  <img src="https://img.shields.io/badge/macOS-14%2B-1f2937?style=flat-square" alt="macOS 14 or later">
  <img src="https://img.shields.io/badge/iOS%20%7C%20iPadOS-17%2B-1f2937?style=flat-square" alt="iOS and iPadOS 17 or later">
  <img src="https://img.shields.io/badge/Swift-5-1f2937?style=flat-square" alt="Swift 5">
</p>

<p align="center">
  <a href="README.md">English</a> · <a href="https://ybzjsxh.github.io/NotchTodo/">官网</a>
</p>

<p align="center">
  <img src=".github/assets/readme/hero-hover.gif" alt="MacBook 上的 NotchTodo 在刘海处显示下一件日程；镜头先拉近，鼠标再移到刘海并展开待办面板" width="420">
</p>

NotchTodo 把待办放进 MacBook 的刘海里：鼠标移入展开一个小面板，在新增栏写下一件事、勾选完成，或开始专注计时；同一份列表也能在 iPhone 和 iPad 上继续用。笔记离线支持 Markdown、LaTeX 和可勾选子任务，待办可通过 iCloud 或自建 WebDAV 同步。

<table>
  <tr>
    <td width="50%" align="center"><img src=".github/assets/readme/main-window.gif" alt="在 NotchTodo 刘海面板中拖动待办左侧手柄调整顺序" width="334"><p align="center"><sub>拖动手柄排序</sub></p></td>
    <td width="50%" align="center"><img src=".github/assets/readme/markdown-preview.gif" alt="笔记中的 Markdown、公式与子任务预览" width="398"><p align="center"><sub>离线渲染 Markdown、公式与子任务</sub></p></td>
  </tr>
  <tr>
    <td width="50%" align="center"><img src=".github/assets/readme/ios-focus.png" alt="iPhone 上的专注计时" width="179"><p align="center"><sub>iPhone 与 iPad 上的专注计时</sub></p></td>
    <td width="50%" align="center"><img src=".github/assets/readme/settings-activity.gif" alt="在设置里切换主题色，待办活跃度热力图随之变色" width="179"><p align="center"><sub>设置里的待办活跃度与主题色</sub></p></td>
  </tr>
</table>

## 功能

- **刘海面板**：悬停展开，`⌘⇧Space` 展开或收起，点击固定。无刘海显示器使用顶部胶囊。在待办行上横滑可置顶或删除，按住最左侧手柄可拖动排序。
- **专注计时**：在待办行菜单里开始任务。刘海收起时显示当前任务和用时，展开后可暂停、切换到下一项或结束专注。用时累计到每条待办。
- **笔记**：支持 Markdown、公式（`$E=mc^2$`、`$$…$$`）、表格、可勾选子任务（`- [ ]`）以及从文件插入或从剪贴板粘贴的图片。默认原生离线预览，复杂公式可切换到随应用打包的 WebKit / KaTeX 兼容预览。
- **同步**：可选 iCloud（CloudKit）或自建 WebDAV。笔记、图片、置顶、完成状态、删除和手动排序一起同步；同时编辑的笔记保留冲突副本。
- **iPhone 与 iPad**：同一份列表，支持横滑操作、专注控制和灵动岛 / 锁定屏幕实时活动。
- **个性化**：五种主题色与自定义十六进制色值、浅色 / 深色外观、四种应用图标、完成音效、英文 / 简体中文界面。

## 安装

从 [Releases](../../releases/latest) 下载最新的 DMG，把 NotchTodo 拖进「应用程序」并启动。安装包同时包含 Apple Silicon 与 Intel 版本，适用于 macOS 14 及以上。暂未上架 App Store。

默认使用临时签名。若 macOS 拦截首次启动，请在确认安装包来源后前往 系统设置 → 隐私与安全性 选择「仍要打开」。参见 [Apple 的首次打开说明](https://support.apple.com/zh-cn/102445)。更新内容见 [CHANGELOG.zh-CN.md](CHANGELOG.zh-CN.md)。

## 环境要求

- macOS 14 及以上；iOS / iPadOS 17 及以上。
- 从源码构建需要 Xcode 26.3 及以上和 Swift 6.2 工具链。首次构建会下载 Swift 包，之后可离线运行。

## 从源码构建

```sh
./scripts/run.sh          # 构建并运行 Mac 应用
./scripts/build.sh ios    # 构建 iOS 模拟器应用
./scripts/run-ios.sh      # 在模拟器上构建、安装并启动
./scripts/build-dmg.sh    # 打包通用架构的 macOS DMG
./scripts/test.sh         # 运行核心测试
```

仓库只包含占位标识符。要用自己的 Apple Developer 账号签名、启用 iCloud、在真机运行实时活动或上架 App Store，复制 `.env.example` 为 `.env` 并填写 bundle ID、十位开发团队 ID 和 CloudKit 容器，然后运行任意构建脚本（或 `python3 scripts/local_config.py write`）。`.env` 和生成的 `Config/Local.xcconfig` 都不会被 Git 跟踪。

构建细节、示例数据启动参数、模拟器与真机脚本和测试工具见[构建与测试](docs/zh-CN/building.md)；完整操作说明见[使用](docs/zh-CN/usage.md)；iCloud 与 WebDAV 细节见[跨设备同步](docs/zh-CN/sync.md)；发版、签名与公证见[版本管理](docs/zh-CN/versioning.md)。

## 结构

- `NotchTodo/Core/`：模型、SQLite 持久化、状态管理与同步。
- `NotchTodo/Platform/`：Mac 刘海面板、屏幕定位、菜单栏、全局快捷键与实时活动桥接。
- `NotchTodo/Views/`：共享列表、编辑器、原生预览和 WebKit 兼容预览。
- `NotchTodo/Resources/Renderer/`：离线渲染器、字体与第三方许可证。
- `scripts/`：构建、运行、测试、版本与工程生成脚本。
- `docs/`：[使用](docs/zh-CN/usage.md)、[同步](docs/zh-CN/sync.md)、[构建](docs/zh-CN/building.md)、[版本管理](docs/zh-CN/versioning.md)与调研文档。

## 参与

这是个人项目。欢迎提 issue、想法和 PR，但回复可能不会很及时。较大的改动请先[开一个 issue](../../issues) 讨论。

## 许可证

[MITNC-1.1](LICENSE)（MIT + No Capture）——除被排除的 AI 实验室外均按 MIT 条款授权，可自由使用、修改、分发和商用。属于源码可用许可，并非 OSI 认可的开源许可证。

## 致谢

灵感来源：[Atoll](https://github.com/Ebullioscopic/Atoll)（GPL-3.0）——刘海的几何尺寸与悬停行为启发了若干交互想法。本项目未使用其源码。

原生预览：[MarkdownView](https://github.com/LiYanan2004/MarkdownView)（MIT，固定提交 `bc8f5fb`）、[RichText](https://github.com/LiYanan2004/RichText)（MIT，1.0.0）、[SwiftMath](https://github.com/mgriebling/SwiftMath)（MIT，1.7.3）、[Highlightr](https://github.com/raspu/Highlightr)（MIT，2.3.0）、[swift-markdown](https://github.com/swiftlang/swift-markdown) / [swift-cmark](https://github.com/swiftlang/swift-cmark)（0.8.0）。依赖版本锁定在 `NotchTodo.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved`，许可证随 Renderer 资源打包。

兼容预览：[KaTeX](https://github.com/KaTeX/KaTeX) 0.16.22（MIT）、[marked](https://github.com/markedjs/marked) 15.0.12（MIT）、[DOMPurify](https://github.com/cure53/DOMPurify) 3.4.18（Apache-2.0 或 MPL-2.0）。原许可证随资源保留并打包进应用。
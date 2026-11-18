# Markdown / 公式渲染调研

调研日期：2026-11-17。范围：当前 NotchTodo 的详情加载路径、公开项目的一手文档与依赖清单、现有 WebKit 实现的小样本本机测量。本次未替换生产渲染器或存储格式。

## 结论

优先评估原生 MarkdownView + SwiftMath；跨详情复用、预热现有 WebView 是改动较小的性能对照。SQLite 不解决当前打开详情的主要等待。

当前 TodoStore 在初始化时从本地 tasks.json 加载全部条目到内存。点击条目只把已有 TodoItem 交给详情，未重新读取磁盘。渲染用的 HTML、JS、字体也全部随应用本地打包。每次重新打开 sheet 仍会创建 WKWebView、加载页面，再调用 Markdown / KaTeX 渲染并等待字体。上轮修复保留的是同一次详情会话中编辑/预览切换时的 WebView，并未跨 sheet 复用。

## 本机测量

使用当前 PreviewCoordinator 的临时副本，只添加时间记录，编译为 -O 独立 macOS 测试程序，Swift 6.2.4 / arm64。采用人工短笔记，不访问用户数据。每组 3 次新建 WebView，分别追加一次文本更新以测复用。WebView 置于未显示的 NSWindow，未运行详情 sheet；完成条件为 JS/字体完成回调后 alphaValue 恢复为 1，轮询间隔 5ms。下列值不是屏幕实际首帧时间，也不是完整 App 点击延迟。首个样本含该测试进程首次启动 WebKit 的成本，后续样本可能受进程/系统缓存影响。

| 内容 | 次数 | 新建至 didFinish (ms) | 随后的 JS + 布局 + 字体等待 (ms) | 新建总计 (ms) | 复用更新总计 (ms) |
|---|---:|---:|---:|---:|---:|
| 短 Markdown | 1 | 646.4 | 12.0 | 660.0 | 6.2 |
| 短 Markdown | 2 | 188.9 | 13.2 | 207.0 | 6.2 |
| 短 Markdown | 3 | 180.2 | 7.5 | 191.5 | 6.2 |
| 短 Markdown + 行内/块级公式 | 1 | 184.5 | 82.1 | 269.5 | 6.2 |
| 短 Markdown + 行内/块级公式 | 2 | 178.9 | 50.4 | 229.5 | 6.2 |
| 短 Markdown + 行内/块级公式 | 3 | 171.4 | 49.6 | 225.3 | 6.2 |

复用时 JS/字体回调耗时：普通笔记约 1.1–1.3ms，带公式约 3.1–3.6ms；约 6ms 的总计受轮询精度影响。结论仅限这些短样本：创建/加载页面显著高于复用后的内容更新，公式初次排版和字体加载另有成本。未测原生候选，不能据此声称原生库具体快多少。

临时测试源码、带日志的 coordinator 和原始结果位于 `/tmp/notchtodo-render-research/`（临时目录不保证长期保留）。

## 别人的实现

### MarkdownView：跨平台原生预览

[官方仓库](https://github.com/LiYanan2004/MarkdownView) 使用 swift-markdown 解析，SwiftUI 原生视图显示，SwiftMath 处理行内和块级公式；提供连续文本选择、共享解析结果与后台/增量流式解析入口。当前 [Package.swift](https://github.com/LiYanan2004/MarkdownView/blob/main/Package.swift) 支持 macOS 13 / iOS 16 起，工具链要求 Swift 6.2；当前工程目标 macOS 14 / iOS 17、机器 Swift 6.2.4，基本门槛相容，实际集成仍须构建确认。高亮依赖 Highlightr；“原生正文/数学”不等于每个辅助功能都没有 JavaScript。

适合做第一候选。公式开关为 `.markdownMathRenderingEnabled()`；现有 `$...$` 语法有官方示例。采用前固定版本/提交，避免直接跟踪变化中的 main。

### SwiftMath：原生数学组件

[官方仓库](https://github.com/mgriebling/SwiftMath) 通过 CoreText / CoreGraphics 等 Apple 框架实现数学排版，提供原生标签式组件，支持 iOS 与 macOS，无需 WebView。它负责数学表达式，不负责整篇 Markdown。需验证现有 KaTeX 内容的命令覆盖、矩阵/对齐环境、中文混排、行内基线和长公式换行；不能假定两个引擎完全等价。

### Nodes：原生编辑器

[SwiftMarkdownEngine](https://github.com/nodes-app/swift-markdown-engine) 是 Nodes 笔记应用使用的 AppKit / TextKit 2 编辑器，通过桥接进入 SwiftUI；MarkdownEngineLatex 可选模块接入 SwiftMath。适合以后做“边写边显示格式”的编辑体验。当前定位 macOS 14+，不是我们 macOS/iOS 两端预览的直接统一替换。

### QuickMD：长文档阅读器

[官方实现说明](https://github.com/b451c/quickmd#under-the-hood)：原生 NSTextView 放在虚拟化 NSTableView 内按块显示；数学使用随源码引入的 SwiftMath，另有图片缓存。可借鉴“只布局需要显示的块”和缓存，而非为了短待办直接复制整套文档阅读器。

### Textual：原生富文本与数学附件

[官方仓库](https://github.com/gonzalezreal/textual) 沿用 SwiftUI Text 渲染链，将 markup 转为带属性文本、异步解析附件，数学以行内/块级附件显示；依赖 [SwiftUIMath](https://github.com/gonzalezreal/swiftui-math)，后者原生矢量绘制数学。当前 Textual [Package.swift](https://github.com/gonzalezreal/textual/blob/main/Package.swift) 要求 macOS 15 / iOS 18，高于本项目最低支持版本，所以作为备选，不直接升级系统门槛。

### Microsoft SwiftStreamingMarkdown：流式输出

[官方仓库](https://github.com/microsoft/SwiftStreamingMarkdown) 提供原生数学和流式 Markdown；[依赖清单](https://github.com/microsoft/SwiftStreamingMarkdown/blob/main/Package.swift) 使用 swift-markdown 和 iosMath 分支。最低系统版本覆盖当前工程，但它面向 LLM 常用 Markdown 子集；文档列出的行内数学是 `\(...\)`，对本项目 `$...$` 的兼容需单测确认。待办详情没有流式输出需求，优先级低于 MarkdownView。

## 存储与缓存分别解决什么

SQLite 可以支持按条目读写、大数据量查询以及 [FTS5 全文检索](https://www.sqlite.org/fts5.html)。当前保存会重写整个 JSON，数据量增长时确有改进空间；但详情点击的数据已在内存中，换数据库不会省去 WebKit 和排版开销。

若希望“点开即有内容”，优先缓存解析/排版结果而非只缓存原始 Markdown：文档解析缓存按条目与内容版本失效；公式缓存还需考虑公式文本、字体、字号、显示模式，以及缓存形式需要的颜色/缩放/布局宽度。限制缓存容量；不为每个条目永久保留一个 WebView。

## 建议的下一阶段

1. 对比三个实现：当前 WebView、新建详情时复用已预热 WebView、MarkdownView + SwiftMath。
2. 统一样例：空笔记、普通 Markdown、表格/任务列表/代码、混合中英文行内公式、矩阵与多行公式、长笔记、非法语法。
3. 同机 Release 配置测第一次打开、重复打开、切换条目、编辑返回；区分解析结束与真正可见首帧，记录内存和中位数/尾部延迟。
4. 原生路线通过兼容性与体验验证后再替换默认渲染器；复杂不支持公式的回退策略单独决定。
5. SQLite 单独按条目数量、搜索、保存成本决定，不与本次渲染改造捆绑。

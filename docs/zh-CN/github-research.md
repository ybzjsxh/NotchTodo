# NotchTodo：GitHub 同类项目调研

> 本文记录编码前的调研状态。当前 Demo 的功能和运行方式见仓库 README.zh-CN.md。

调研日期：2026-11-16。范围为公开 README、Package.swift、许可证、部分源码；未安装运行这些应用。以下区分已核实事实与本项目设计建议，不把项目自述的性能或发布状态当作实测结果。

## 直接同类

| 项目 | 已核实能力 | 与本项目的差距 | 借鉴点 | 许可证 |
| --- | --- | --- | --- | --- |
| [TodoNotch](https://github.com/IsomerX/TodoNotch) | macOS 刘海待办；快捷键唤起；文本日期解析；通过 Apple Reminders 保存并同步到 iPhone | iPhone 同步依托系统提醒事项，未见独立 iOS 客户端及 Markdown/公式编辑说明 | 快速捕获、键盘路径、提醒事项映射 | MIT |
| [DailyNotch](https://github.com/lucianodiisouza/daily-notch-tracker) | SwiftUI + AppKit；悬停任务面板、专注计时、独立任务窗口、多显示器、无刘海屏幕胶囊；本地 JSON 保存 | 当前文档描述本地存储，未见自有 iOS 客户端及公式渲染说明 | 面板与完整任务窗口分离、显示器降级、状态驱动窗口尺寸 | MIT |
| [Boring Notch](https://github.com/TheBoredTeam/boring.notch) | macOS 刘海增强；媒体、日历、文件等功能；持续发布与大量交互问题记录 | 功能重心不同，作为待办跨端底座会引入较大无关范围 | 刘海展开、设置项和真实使用问题清单 | GPL-3.0 |
| [ILoveNotch](https://github.com/niyamvora/ILoveNotch) | SwiftUI 刘海工具；包含 Reminders、笔记、计时器等模块 | 未核实其能提供我们需要的多端 Markdown/公式任务体验 | 模块组织、按需更新思路 | MIT |

这些仓库覆盖了“刘海待办”或“刘海工具”的部分需求；本次查阅范围内，没有确认一个现成项目完整覆盖 macOS 刘海编辑、独立 iOS 客户端、Markdown、LaTeX 和自有 iCloud 数据模型。

## 源码核验

DailyNotch 树快照：`d1353534de341a649535f63bb61e0c6d925c4565`。
已读取 [NotchWindowController.swift](https://github.com/lucianodiisouza/daily-notch-tracker/blob/d1353534de341a649535f63bb61e0c6d925c4565/DailyNotch/App/NotchWindowController.swift)：

- 使用 NSPanel 和 NSHostingView 承载 SwiftUI。
- borderless + nonactivatingPanel，canBecomeKey 为 true，canBecomeMain 为 false。
- collectionBehavior 包含 canJoinAllSpaces、fullScreenAuxiliary、stationary、ignoresCycle。
- 根据当前屏幕 frame 的顶部居中定位；尺寸及坐标取整，避免边缘亚像素表现变化。
- 覆盖 constrainFrameRect，允许面板进入菜单栏高度区域。

这些是实现线索，不等于我们已验证所有全屏应用、输入法和多屏组合的行为。第一轮必须实测中文输入、焦点切换、显示器热插拔和不同 Space。

TodoNotch 树快照：`0683301aa52e981f58917bfe8eb238058e51efe5`。目录已确认拆分 NotchGeometry、NotchPanel、ReminderStoring、ReminderStore，并有几何与存储映射测试；本次窗口源码请求未成功时不据此推断其细节。

## Markdown 与 LaTeX

### 首选验证：Textual

[仓库](https://github.com/gonzalezreal/textual) · [平台声明](https://github.com/gonzalezreal/textual/blob/main/Package.swift) · [许可证](https://github.com/gonzalezreal/textual/blob/main/LICENSE)

已核实：MIT；Swift tools 6.0；当前 main 最低 macOS 15 / iOS 18；提供 InlineText、StructuredText 和 `.math` 语法扩展，支持行内及块级数学表达式，依赖 SwiftUIMath。它是渲染组件，编辑能力仍需应用提供。

建议：先以 SwiftUI TextEditor 编辑原文，Textual 预览。用中文混排、矩阵、分式、长公式、代码围栏和表格做验证，再锁定具体 release/commit。不能将“数学表达式支持”等同于完整 LaTeX 文档编译。

### 不作为新项目默认：MarkdownUI

[仓库](https://github.com/gonzalezreal/swift-markdown-ui) 已标明维护模式，新开发转至 Textual。[维护者讨论](https://github.com/gonzalezreal/swift-markdown-ui/discussions/208) 指向 Textual 的公式功能。不能沿用“MarkdownUI 本身已支持数学公式”的假设。

### 后续编辑器候选：SwiftMarkdownEngine

[仓库](https://github.com/nodes-app/swift-markdown-engine)：Apache-2.0；原生 AppKit / TextKit 2；有即时样式、LaTeX、代码和任务复选框。适合研究 macOS 深度编辑体验，但不能直接当作共享 iOS 编辑器。

### 兼容性备选：离线 WebKit 渲染

若需要低于 macOS 15 / iOS 18 的部署版本，可评估 WKWebView + Markdown 解析器 + KaTeX。当前工作区仅下载了候选资源及许可证：KaTeX 0.16.22、marked 15.0.12、DOMPurify 3.2.6，尚未接入应用，也未做依赖安全审计。后续选型前需要核对维护版本。原生渲染通过验证后可移除这些备选资源。

## iCloud 路线

用户已选择后续接入 iCloud。

TodoNotch 的路径是 EventKit → Apple Reminders → 用户的 iCloud 提醒事项；这是复用系统任务数据。我们的 Markdown 原文、公式、排序及未来附件需要独立字段，因此建议采用自己的模型 + CloudKit 私有数据库，Reminders 集成留作可选功能。

[Apple CKSyncEngine 示例](https://github.com/apple/sample-cloudkit-sync-engine)（MIT）展示本地持久化、同步状态保存、拉取/发送、删除、冲突合并与同步测试。[SyncedDatabase.swift](https://github.com/apple/sample-cloudkit-sync-engine/blob/main/SyncEngine/SyncedDatabase.swift) 可作为同步层参考，不应原样继承示例中简化的错误恢复、账户切换和删除策略。

实现时保留稳定 ID、版本信息、待上传操作以及删除语义。Markdown 同时编辑不能仅凭设备时间直接覆盖：至少保留冲突副本。iCloud 退出/切换时隔离账号数据，并保留未同步修改的恢复路径。实际联调需要开发者团队、CloudKit container 和真机/Mac 测试。

## 建议的产品和技术边界

- macOS：SwiftUI + AppKit；收起态显示任务数量/当前任务；悬停短暂展开；点击或快捷键进入可编辑固定态；编辑中不因鼠标移出收起；Esc 返回。
- 面板内支持新增、勾选和短备注编辑；长 Markdown/公式可转独立窗口。两者共用数据层。
- 屏幕几何依据 NSScreen.safeAreaInsets / auxiliaryTopLeftArea / auxiliaryTopRightArea；无刘海显示器降级为顶部胶囊。
- iOS/iPadOS：独立 SwiftUI 列表和编辑详情。共享模型与渲染组件，窗口管理仅留在 macOS。
- 当前建议基线为 macOS 15 / iOS 18，以便验证 Textual；该版本范围是技术建议，并非用户已确认的约束。
- 建独立工程；优先参考 TodoNotch / DailyNotch 的交互与分层。对 Boring Notch 先只研究行为；任何源码引入都需记录来源并核对具体许可证要求。

## 后续迭代与验收

1. 技术验证：可输入中文的刘海面板 + 两端相同的 Markdown/公式样例。测试焦点、Esc、多屏和全屏空间；测量渲染及闲置资源占用。
2. 本地 MVP：新增、编辑、完成、删除、搜索、重启恢复；保存失败可见且不丢原文；提供完整编辑窗口。
3. iCloud：同账户 Mac/iPhone 双向增改删；离线再联网；冲突副本；删除后不复活；账户切换隔离。
4. 体验完善：快捷键自定义、开机启动、排序、无障碍、深浅色、导入导出；按实际需要增加提醒与专注计时。

本轮交付为调研与选型依据，尚无可运行 Swift App。没有直接复制同类 App 源码进工程。

## WebDAV 配置与连接验证（2026-11-28）

| 项目 | 已有实现 | NotchTodo 的选择 |
| --- | --- | --- |
| [Joplin 同步配置](https://github.com/laurent22/joplin/blob/dev/packages/lib/models/settings/builtInMetadata.ts) | WebDAV 同步目标按 URL、用户名、密码配置，密码标记为安全设置。 | 在同步服务选择器中切换 iCloud 和 WebDAV。URL 保留协议和路径，支持内嵌或单独设置端口，凭据按服务地址和用户名保存在系统钥匙串。 |
| [Zotero 设置说明](https://github.com/zotero/zotero-docs/blob/main/content/preferences/sync.md) | 在用户提供的 URL 下使用专用子目录，提供 Verify Server 按钮。 | 在所选目录下使用 `NotchTodo-v1/`，用「测试连接」反馈本机到服务器的实际结果。 |
| [Zotero WebDAV](https://github.com/zotero/zotero/blob/main/chrome/content/zotero/xpcom/storage/webdav.js) | 元数据走 Zotero API；WebDAV 只存个人库附件，使用 `<key>.zip` 和 `<key>.prop`（mtime + MD5）。文件同步不用 ETag；连接检查 OPTIONS `DAV`、PROPFIND，以及缺失文件必须返回 404。 | 保留显式 tombstone；不把服务器文件缺失当成删除任务；目录丢失时用本机副本重建；保存配置前验证 `DAV`、缺失文件 404 和 ETag 轮换。Zotero 客户端为 AGPL-3.0，本轮只借鉴设计，没有复制源码。 |
| [Remotely Save WebDAV 实现](https://github.com/remotely-save/remotely-save/blob/master/src/fsWebdav.ts) | 支持自建地址和认证，检查同步目录后测试文件操作。 | 用临时文件测试读写、删除及条件请求。服务器须拒绝过期版本写入，才能保证两个设备不会互相覆盖未合并的修改。 |

## Atoll 的刘海高度与悬停行为（2026-12-04）

阅读了 [Ebullioscopic/Atoll](https://github.com/Ebullioscopic/Atoll) 的 `cc0477f`（GPL-3.0；README 说明其基础来自 Boring Notch）。本轮只研究行为和几何，没有复制源码。

- 收起高度：`DynamicIsland/sizing/matters.swift` 的 `getClosedNotchSize`。`notchHeightMode` 可选 `matchRealNotchSize`（默认）、`matchMenuBar`、`custom`（15–45 pt）。菜单栏模式取 `screen.frame.maxY - screen.visibleFrame.maxY`，实体刘海模式取 `screen.safeAreaInsets.top`；本机实测分别为 38 pt 和 32 pt。
- 悬停序列：`DynamicIsland/ContentView.swift` 的 `handleHover` 在指针进入时立即把 `isHovering` 设为真，用 `.bouncy` 动画把收起态整体放大；等待 `minimumHoverDuration`（`Defaults.Keys.minimumHoverDuration`，默认 0.3 秒，设置中为 0–1 秒、步进 0.1）后再调用 `open()`。`isHovering` 期间收起态宽高各增加 8 pt，展开时这部分增量随之淡出。
- `openNotchOnHover`（默认开）决定悬停是否完全展开。设置里的「Open the full notch when hovered」对应 `openFullNotchFromHidden`，只用于非刘海显示器的「隐藏直到悬停」模式，并不是放大提示的开关。
- NotchTodo 的取舍：收起高度默认与菜单栏一致，并提供实体刘海选项；悬停放大 8 pt；延迟默认 0.3 秒，范围 0–1 秒；开关独立。关闭悬停展开时仍保留放大提示，便于点击前获得反馈。


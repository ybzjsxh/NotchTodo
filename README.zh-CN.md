# NotchTodo · 0.18.0

[English](README.md) | 简体中文

Swift 编写的 Mac 刘海待办和 iPhone/iPad 待办应用。黑色面板搭配浅绿色点缀，支持离线 Markdown / LaTeX 预览。

## 版本

macOS / iOS / iPadOS 统一版本 **0.18.0**，构建号 **33**。版本唯一来源为 `Config/Version.xcconfig`。

查看 [更新记录](CHANGELOG.zh-CN.md)（[English](CHANGELOG.md)）与 [版本管理说明](docs/zh-CN/versioning.md)。使用 `python3 scripts/version.py bump patch|minor|major` 递增版本。

## 标识符与签名

仓库只包含占位标识符。要用自己的 Apple Developer 账号签名、启用 iCloud、在真机运行实时活动或上架 App Store，需要先配置自己的值：

1. 复制模板并填写 bundle ID、十位开发团队 ID 和 CloudKit 容器：`cp .env.example .env`。`.env` 已被 Git 忽略。
2. 运行 `python3 scripts/local_config.py write`（或任意构建脚本）生成 `Config/Local.xcconfig`。该文件同样不提交，由 Xcode 工程读取。

实时活动扩展默认使用 `<bundle-id>.liveactivity`，CloudKit 容器默认使用 `iCloud.<bundle-id>`，两者都可以在 `.env` 中覆盖。

上架 App Store、iCloud 同步和真机安装都需要你自己的开发团队、bundle ID 和 CloudKit 容器，仓库不做预置。仓库中不保存设备名称或 UDID。

## macOS 安装包

```sh
./scripts/build-dmg.sh
```

产物为 `build/dmg/NotchTodo-<版本号>-macOS.dmg`，包含 Apple Silicon 和 Intel 两种架构，适用于 macOS 14 及以上。打开 DMG 后，将 `NotchTodo.app` 拖到「应用程序」再启动。

默认使用临时签名。如果 macOS 拦截首次启动，可在确认安装包来源后前往「系统设置 → 隐私与安全性」选择「仍要打开」。[Apple 的首次打开说明](https://support.apple.com/zh-cn/102445)

正式分发可为同一脚本配置 Developer ID 签名和 Apple 公证。详见 [打包说明](docs/zh-CN/versioning.md#打包)。

## 运行 Mac demo

已构建的应用：`build/mac/Build/Products/Debug/NotchTodo.app`。

```sh
open -n build/mac/Build/Products/Debug/NotchTodo.app --args --demo
```

`--demo` 会展开面板并打开完整窗口；仅在没有活动待办时添加示例。正常启动不自动添加示例。当前本机构建为 Apple Silicon 开发版。

重复打开同一版本和构建号时，macOS 会唤起正在运行的 NotchTodo 并显示完整窗口。启动不同版本或构建号的应用时，会等待原实例正常退出，再启动刚打开的版本。

从源码构建和运行：

```sh
./scripts/run.sh
```

要求 Xcode（本轮验证版本 26.3），macOS 14+。原生预览依赖 Swift 6.2 工具链，首次构建需下载 Swift 包，运行时离线可用。默认使用 SwiftUI、MarkdownView 和 SwiftMath 原生显示正文、表格、公式和可勾选的子任务。复杂公式可在详情的「预览选项」中手动切换到随应用打包的 WebKit / KaTeX 兼容预览。

## 使用

- 鼠标移入屏幕刘海区域平滑展开；移出后等待 260ms 再平滑收起。中途移回可连续反向，内容淡入淡出且保留输入和滚动位置。点击固定后可编辑，鼠标移出不会收起。系统启用「减少动态效果」时直接切换状态。
- `⌘⇧Space` 展开或收起刘海面板。菜单栏图标默认显示，可在「设置 → 通用」隐藏。隐藏后可在设置窗口退出应用。
- 点击顶部新增栏开始输入，回车添加。输入栏聚焦时会高亮，筛选和列表仍可点击。点击待办行的圆圈可标记完成，点击标题可打开详情。
- 按住待办行最左侧的拖拽手柄列即可移动卡片。同组的有效落点会显示插入线，松开即可保存顺序。搜索时只调整匹配项的位置。
- 详情右上角切换编辑/预览，点击「完成」保存标题、笔记和完成状态。
- 在笔记中用 `- [ ] 重画图 2` 添加子任务，可与表格和公式混排。预览中可直接勾选或取消勾选，保存后主列表显示已勾选数和总数，例如 `2/5`。
- 在 macOS 待办行菜单中选择「开始任务」即可正计时。刘海收起时显示当前任务和用时，展开后可暂停、继续、完成、切换到下一项或结束专注。暂停期间用时冻结，切换任务时从零开始；完成、切换或结束时都会把本次用时记到待办，已完成列表会显示累计专注时长。重开应用会恢复当前计时，退出前仍在运行的计时会计入离开期间。
- 行内公式 `$E=mc^2$`，独立公式使用 `$$` 包围；支持标题、列表、代码和表格。
- 行末三点菜单可置顶或删除。Mac 触控板双指左滑露出红色「删除」，右滑露出蓝色「置顶」或「取消置顶」。反向滑动收起当前按钮。
- 点击列表里的「删除」后，需要确认待办标题再删除。当前 demo 没有垃圾箱恢复界面，数据层保留删除标记。
- 面板右上角展开按钮或菜单栏的「打开待办窗口」提供搜索与宽屏编辑。
- `Esc` 或收起按钮折叠面板；退出使用菜单栏 NotchTodo 图标 → 退出 NotchTodo。
- 有刘海时优先放置在有刘海的屏幕；无刘海显示器使用顶部胶囊。

## 设置

点击 Mac 刘海面板或完整窗口的齿轮按钮，或菜单栏「设置…」打开设置；iOS/iPadOS 使用列表右上角齿轮。Mac 也支持 `⌘,`。

- 界面默认使用 English，可在 **Settings → General → Language** 切换为简体中文。切换即时生效，重启后保留选择。
- 待办活跃度：按创建日期显示最近 12 周的待办数量。Mac 上悬停或点击日期格查看，iOS/iPadOS 上点按查看。
- 主题色：叶绿、海蓝、鸢紫、玫红、暖橙。
- 外观：跟随系统、浅色、深色。默认保持深色；刘海顶部始终黑色，内容区域与笔记预览跟随模式。
- Mac 刘海：收起高度可与菜单栏或实体刘海一致；悬停时刘海可先略微放大，停留 0.1–1.0 秒后再展开；另有悬停展开开关、移出后的收起延迟（260/500/800ms）和平滑动画开关。
- Mac「设置 → 外观」可调整刘海齿轮、窗口阴影、圆角缩放、收起动画以及收起和展开宽度。
- 设置即时生效，自动保存到当前设备的 UserDefaults；恢复默认不影响待办。
- 当前设置不进行跨设备同步。

## 应用图标

默认图标为浅绿底、顶部药丸形刘海与对勾。macOS、iOS 和 iPadOS 均可在「设置 → 应用图标」中选择对勾、勾选框、圆章或经典图标：前三者使用统一的药丸形刘海造型，经典图标保留原版圆角方形图标。选中项在设置中以右下角对勾标记，macOS 菜单栏图标也会跟随所选方案切换单色版本。

- macOS 26 及以上可在「系统设置 → 外观」中将图标与小组件样式设为「深色」，并选择「自动」，让应用图标跟随系统外观；macOS 14 和 15 使用各方案的浅色图稿。
- 在设置中更换图标后会分别应用于 macOS 的 Dock 和 iOS/iPadOS 的主屏幕，选择结果保存在当前设备。

## iOS / iPadOS

打开 `NotchTodo.xcodeproj`，选择 `NotchTodo-iOS` scheme 和目标模拟器，Run。最低 iOS / iPadOS 17。

一键构建并在模拟器运行，默认复用已启动的模拟器，也可传入模拟器名称或 UDID：

```sh
./scripts/run-ios.sh
./scripts/run-ios.sh "iPhone 17 Pro"
```

仅构建模拟器版本：

```sh
./scripts/build.sh ios
```

有未完成待办时，退到后台即可在支持灵动岛的 iPhone 上查看待办数量或当前任务用时。长按灵动岛可查看待办、勾选完成，以及暂停、继续、切换或结束专注任务。要启动专注，先在待办行的「更多」菜单中选择「开始任务」。实时活动也会显示在锁定屏幕，可在应用设置中关闭。

真机运行需要自己的开发团队（在 Signing & Capabilities 中为 iOS App 和实时活动扩展选择同一个团队），并让扩展的 bundle ID 以 App 的 bundle ID 加一个句点开头（见「标识符与签名」）。仓库没有预置开发者账号。

## 当前范围

已实现：新增、编辑、完成/取消完成、置顶、删除、完整窗口搜索、本地持久化、Markdown/公式离线预览、macOS 面板、共享 iOS/iPadOS 界面。

0.13.0 起可在设置的「同步」中选择 iCloud 或自建 WebDAV，跨设备同步说明见下文。LaTeX 指数学表达式，不是完整 TeX 文档编译。默认原生引擎与 KaTeX 的命令覆盖有差异，复杂公式可切换「兼容预览」。当前预览禁用外部图片请求和链接跳转。编辑采用原文/预览切换。

待办详情可从文件中批量插入图片，图片与文字一起显示在笔记正文中。编辑时可以在光标处直接粘贴剪贴板图片，应用会插入 Markdown 图片链接。移动图片行可以调整位置，点击图片可查看大图或移除图片。点击「完成」保存变更。图片最长边缩至 2560 像素以内，透明图片保留 PNG，其余保存为 JPEG。多帧图片保存为静态图。

macOS 数据库位于 `~/Library/Application Support/NotchTodo/tasks.sqlite`，iOS 和 iPadOS 位于应用私有的 Application Support/NotchTodo 目录。待办和图片共同保存在 SQLite 中，一次保存使用一个事务。删除最后一处图片引用或删除待办时会回收相应图片占用的空间。备份时在 App 退出后复制 `tasks.sqlite`。旧版 `tasks.json` 保留在原处，本版从新的 SQLite 数据库读取待办。

## 跨设备同步

同步默认关闭。关闭时设置里只显示开关和状态提示，打开「同步待办」后才显示服务选择和 WebDAV 表单；再选择 iCloud（默认）或自建 WebDAV，各设备选择同一服务。首次开启会合并本机和该服务上的待办。切换服务会保持同步开启，并恢复该服务自己的同步进度；如果 WebDAV 还没配置，填好表单并测试连接后才会开始同步。关闭同步保留本机数据。两种服务使用相同的单条上限：最多 64 张图片、单图 16 MB、总计 64 MB，笔记最多 2 MB，标题最多 4 KB；超限的待办保留在本机并显示同步错误。

笔记原文、图片、置顶、完成状态、删除和手动排序随待办同步。偏好设置和专注计时保存在本机。应用运行时会在修改后同步，并定期检查其他设备的更新。也可按「立即同步」。待办详情关闭后恢复同步，同时编辑的笔记会保留冲突副本。若已有 `NotchTodo-v1/` 目录中的待办文件消失，应用会用本机副本重新上传，而不是删除待办；请通过应用删除待办，不要直接删除服务器文件。

### WebDAV

1. 填写服务器提供的完整 WebDAV **目录** URL，例如 `https://nas.example.com:8443/dav/todos/`。也可单独填写端口。用户名及密码按服务器要求填写，启用双重验证的服务通常使用应用专用密码。通过 HTTPS 保护传输中的凭据和笔记；纯 HTTP 只适合可信局域网，用户名为空时，知道地址的人都能读取和修改待办。
2. 点击「测试连接」。应用会在已有目录内创建或复用 `NotchTodo-v1/`，用临时文件检查 `DAV` 响应头、列举、缺失文件必须返回 404、写入、读回、ETag 随内容变化、条件更新和删除。需要支持强 ETag、内容变化后 ETag 随之变化、`If-Match` 和 `If-None-Match` 的 WebDAV 服务。如果之后目录被删除，应用会重新创建目录并用本机副本恢复文件。
3. 测试通过后点击「保存配置」，再开启「同步待办」。密码保存在当前设备的钥匙串中。每台设备分别配置，连接测试只操作临时文件。

在 macOS 上运行 `python3 scripts/test-webdav.py` 会启动只监听回环地址的临时 Apache WebDAV 服务，使用两份独立 SQLite 数据库验证实际 HTTP 同步。服务器和测试目录在结束后清理。WebDAV 使用普通应用签名，真机可用 `./scripts/run-ios-device.sh` 运行。

`python3 scripts/test-webdav-cross.py` 进一步验证两端界面：脚本把当前源码复制到 `build/webdav-cross/`，只加一个测试探针，构建 macOS 版和 iOS 模拟器版两个 App，让它们连同一个本地 WebDAV 目录，依次在两个方向各做一次新增、编辑和删除，并核对对端的数据、完成态和删除状态。每个动作通常要等一个同步轮询周期，首次运行需构建两个 target，整体约 8 分钟。结束后会关闭 App、卸载 QA 版本并清理临时目录；`--device` 可指定模拟器，`--keep` 保留构建副本以便排查。

### iCloud

使用同一 iCloud 账户登录测试设备。设备切换 iCloud 账户会暂停该列表同步，重新登录原账户后可继续。`./scripts/test.sh` 可在本机模拟分页、并发写入和账户切换，无需开发者会员。

连接真实 iCloud 时，先在 `.env` 中配置自己的开发团队和名为 `iCloud.<bundle-id>` 的 CloudKit 容器（见「标识符与签名」），并运行一次构建脚本刷新 `Config/Local.xcconfig`。在 Xcode 工程的 Build Settings 将 `NOTCHTODO_CLOUD_ENTITLEMENTS` 设为 `Config/NotchTodo.entitlements`（默认为空，便于免费本地测试），在 Signing & Capabilities 为两个 App 勾选该容器，并用同一 iCloud 账户登录两台测试设备。已配置团队的真机也可用 `NOTCHTODO_ICLOUD=1 ./scripts/run-ios-device.sh` 构建。实时活动扩展沿用原签名。模拟器使用本地签名访问钥匙串，可直接测试 WebDAV。开发环境首次写入会使用 `TodoV1` 记录类型和 `payload` 资产字段，正式发版前需在 CloudKit Console 将验证过的 schema 部署到 Production。

## 结构

- `NotchTodo/Core/`：模型、SQLite 持久化、主线程状态管理。
- `NotchTodo/Platform/`：Mac 面板、屏幕定位、菜单栏和全局快捷键。
- `NotchTodo/Views/`：共享列表、编辑界面、原生预览和 WebKit 兼容预览。
- `NotchTodo/Resources/Renderer/`：离线渲染器、字体与第三方许可证。
- `scripts/generate_project.py`：可重复生成包含两个 target 和共享 scheme 的 Xcode 工程。
- `docs/zh-CN/github-research.md`：同类项目调研及后续 iCloud 方案（英文版见 `docs/github-research.md`）。

## 验证

```sh
./scripts/test.sh
```

历史 Demo 验证：macOS Debug 与 iOS Simulator Debug 构建成功；Mac 实际启动，完成快速添加、状态切换、中文编辑保存和 Markdown/公式预览；iPhone 模拟器实际启动，确认列表与公式预览布局。持久化测试覆盖空标题、增改、完成与置顶、重启恢复、软删除、损坏文件保护、失败写入不更新内存。

2026-11-18 原生预览改动：macOS Debug 构建、核心测试和 WebKit 兼容回归通过；Mac 实机检查了原生中文、行内/块级公式、任务列表、表格及兼容模式切换。当前 Xcode 缺少 iOS 26.2 平台组件，本轮 iOS 构建未完成。原生与旧实现的端到端首帧性能尚未进行同条件量化对比。

尚未实测 iPad 真机、多屏热插拔、所有全屏应用及 Intel Mac。没有 Apple Developer 签名、公证或 App Store 发布。

## 第三方资源

原生预览：MarkdownView（MIT，固定提交 `bc8f5fb`）、SwiftMath 1.7.3（MIT）、RichText 1.0.0（MIT）、Highlightr 2.3.0（MIT）、swift-markdown / swift-cmark 0.8.0。依赖锁定文件为 `NotchTodo.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved`，许可证随 Renderer 资源打包。

兼容预览：KaTeX 0.16.22（MIT）、marked 15.0.12（MIT）、DOMPurify 3.4.18（Apache-2.0 或 MPL-2.0）。原许可证随资源保留并打包进应用。应用未复制同类 App 的源码。渲染器限制外部资源、清理生成的 HTML，并关闭 KaTeX trust；发布前需再次审查依赖版本与安全更新。

完成音效：`pop.mp3` 来自 Pixabay，按 Pixabay Content License 使用，不单独分发原文件。

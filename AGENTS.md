# NotchTodo 仓库规则

## 平台与界面

- macOS 最低支持 14，iOS 和 iPadOS 最低支持 17。共享界面放在 `NotchTodo/Views/`，数据模型、持久化和状态管理放在 `NotchTodo/Core/`，Mac 刘海面板与菜单栏等系统集成放在 `NotchTodo/Platform/`。
- 新增或修改用户可见的文案时，同时更新 `NotchTodo/Resources/en.lproj/Localizable.strings` 与 `NotchTodo/Resources/zh-Hans.lproj/Localizable.strings`。界面默认使用英语，复用现有语言设置。
- 主待办列表用圆形完成按钮，完成态为主题色圆底与白色勾号。Markdown 笔记内的子任务用方形复选框。待办列表的拖拽手柄占据最左侧整列，行末更多按钮使用系统默认颜色。
- 笔记默认使用原生 Markdown / LaTeX 预览，WebKit / KaTeX 保留为兼容预览。修改共用的 Markdown 行为时，检查两种预览中公式、表格与可勾选子任务的表现。
- 修改 Xcode 工程结构时，同步维护 `scripts/generate_project.py`，确保重新生成后仍保留两端 target 和共享 scheme。

## 文档

- 文档以英文为默认：`README.md` 与 `docs/`；简体中文版本放在 `README.zh-CN.md` 与 `docs/zh-CN/`，修改说明时同步两版。
- 更新记录：`CHANGELOG.md` 为英文默认版，`CHANGELOG.zh-CN.md` 为简体中文版；发版时同步更新两版。

## 构建与验证

- macOS 用 `./scripts/build.sh mac` 构建，需打开当前工作区的 Mac 演示时用 `./scripts/run.sh`。
- iOS 只构建时用 `./scripts/build.sh ios`。需要查看效果时用 `./scripts/run-ios.sh [模拟器名称或 UDID]` 从当前工作区构建、安装并启动 App。未指定设备时优先复用已启动的模拟器。排查失败时查看 `build/ios-run.log` 和本机可用的模拟器运行时，并在交付时区分构建成功与实际启动成功。
- 装到 iPhone 或 iPad 上用 `./scripts/run-ios-device.sh [设备名或 UDID]`，未指定时使用唯一已连接的设备。脚本用工程里的开发团队自动签名，构建日志在 `build/ios-device-run.log`。
- bundle ID、开发团队 ID 和 CloudKit 容器只放在本地 `.env`（模板 `.env.example`），由 `scripts/local_config.py` 生成不提交的 `Config/Local.xcconfig`。不要在源码、工程文件或文档里写死这些值、设备名称或 UDID。
- 修改模型、状态或持久化后运行 `./scripts/test.sh`。修改预览时按影响范围运行 `zsh scripts/test-preview.sh`，并在受影响的平台检查界面。共享代码改动按影响范围验证两个 target。
- 改动跨端同步后在 macOS 上运行 `python3 scripts/test-webdav-cross.py`，它会构建两端真实 App 连入同一个本地 WebDAV 目录，双向验证新增、编辑和删除；首次构建两个 target 约需 8 分钟。只验证同步逻辑时用更快的 `python3 scripts/test-webdav.py`。

## 提交信息

- 所有提交遵循 Conventional Commits，标题为 `<type>(<scope>): <description>`。type 限 feat、fix、docs、style、refactor、perf、test、build、ci、chore、revert；scope 取受影响模块（如 sync、notch、settings、preview、release、scripts），影响面广时可省略。破坏性变更加 `!` 并在正文写 `BREAKING CHANGE:`。
- 不要提交 `Support ...`、`Add ...`、`Update ...` 这类没有类型前缀的裸描述。
- 标题用祈使句、小写开头、不超过 72 字符、不加句号；正文空一行后说明改动原因与影响范围，条目用 `-` 列表。
- 发布提交写成 `feat: release NotchTodo vX.Y.Z`（补丁与体验优化用 `fix:`），版本号与 `Config/Version.xcconfig` 一致。合并提交和 `fixup!/squash!` 提交不受此约束。
- 仓库用 `.githooks/commit-msg` 校验提交信息：新克隆后执行 `git config core.hooksPath .githooks` 启用。提交前可用 `scripts/check-commits.sh [<range>]` 批量检查，默认检查全部历史。校验失败时改写提交信息，不要用 `--no-verify` 绕过。

## 版本与发布

- macOS、iOS 和 iPadOS 共用 `Config/Version.xcconfig` 中的产品版本与构建号。通过 `scripts/version.py` 改号，小修和体验优化升 PATCH，常规功能升 MINOR，破坏性变更升 MAJOR。更换产品版本时构建号加一，普通本地构建沿用当前版本。
- 发版时更新 `CHANGELOG.md` 与 `CHANGELOG.zh-CN.md` 并标明受影响平台，完成构建验证后提交，再创建 `vX.Y.Z` 注释标签。已发布标签保持原位；推送和 GitHub Release 按实际发布请求执行。打包流程见 [版本管理](docs/zh-CN/versioning.md)。
- 发版提交和标签完成后，如果当前分支不是 `main`，自动把当前分支合并回 `main`（切到 `main` 后 `git merge <分支>`），确认 `main` 上的版本号、构建号与刚创建的 `vX.Y.Z` 标签一致，然后回到原分支继续开发。发版后不留在未合并的功能分支上。
- 构建产物、个人 Xcode 配置和本地运行数据留在 Git 之外。随应用分发的第三方资源及其许可证随源码管理。

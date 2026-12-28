# 构建与测试

NotchTodo 由 macOS 应用和 iOS / iPadOS 应用组成，两者共享 `NotchTodo/Core`、`NotchTodo/Views` 与 `NotchTodo/Resources`。仓库只包含占位标识符；签名、同步或在真机运行前需要配置自己的值。

## 标识符与签名

1. 复制模板并填写 bundle ID、十位开发团队 ID 和 CloudKit 容器：`cp .env.example .env`。`.env` 已被 Git 忽略。
2. 运行 `python3 scripts/local_config.py write`（或任意构建脚本）生成 `Config/Local.xcconfig`。该文件同样不提交，由 Xcode 工程读取。

实时活动扩展默认使用 `<bundle-id>.liveactivity`，CloudKit 容器默认使用 `iCloud.<bundle-id>`，两者都可以在 `.env` 中覆盖。

上架 App Store、iCloud 同步和真机安装都需要你自己的开发团队、bundle ID 和 CloudKit 容器，仓库不做预置。仓库中不保存设备名称或 UDID。

## 环境要求

- Xcode 26.3 及以上，macOS 14 及以上。
- 原生预览依赖 Swift 6.2 工具链。首次构建会下载 Swift 包，之后可离线运行。
- 默认使用 SwiftUI、MarkdownView 和 SwiftMath 原生显示正文、表格、公式和可勾选的子任务。复杂公式可在详情的「预览选项」中切换到随应用打包的 WebKit / KaTeX 兼容预览。

## Mac

从源码构建并运行：

```sh
./scripts/run.sh
```

用示例数据启动已构建的应用：

```sh
open -n build/mac/Build/Products/Debug/NotchTodo.app --args --demo
```

`--demo` 会展开面板并打开完整窗口；仅在没有活动待办时添加示例。正常启动不会自动添加示例。

重复打开同一版本和构建号时，macOS 会唤起正在运行的 NotchTodo 并显示完整窗口。启动不同版本或构建号的应用时，会等待原实例正常退出，再启动刚打开的版本。

用 `./scripts/build-dmg.sh` 构建 Release DMG；签名与公证见[版本管理](versioning.md#打包)。

## iOS 与 iPadOS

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

真机运行需要自己的开发团队（在 Signing & Capabilities 中为 iOS App 和实时活动扩展选择同一个团队），并让扩展的 bundle ID 以 App 的 bundle ID 加一个句点开头（见[标识符与签名](#标识符与签名)）。用 `./scripts/run-ios-device.sh` 一键构建、安装并在已连接的设备上启动；未指定设备名或 UDID 时使用唯一已连接的设备。

## 测试

```sh
./scripts/test.sh
```

`test.sh` 用 `Tests/NotchTodoCoreTests` 中的测试入口编译 `NotchTodo/Core`，覆盖持久化、排序、完成归档、专注计时、图片与存储、设置、本地化、强调色对比度、CloudKit 同步载荷和 WebDAV 校验。无需开发者会员。

预览渲染测试：

```sh
zsh scripts/test-preview.sh
```

WebDAV 同步测试：

```sh
python3 scripts/test-webdav.py
python3 scripts/test-webdav-cross.py
```

`test-webdav.py` 会启动只监听回环地址的临时 Apache WebDAV 服务，使用两份独立 SQLite 数据库验证实际 HTTP 同步。服务器和测试目录在结束后清理。

`test-webdav-cross.py` 进一步验证两端界面：脚本把当前源码复制到 `build/webdav-cross/`，只加一个测试探针，构建 macOS 版和 iOS 模拟器版两个 App，让它们连同一个本地 WebDAV 目录，依次在两个方向各做一次新增、编辑和删除，并核对对端的数据、完成态和删除状态。每个动作通常要等一个同步轮询周期，首次运行需构建两个 target，整体约 8 分钟。结束后会关闭 App、卸载 QA 版本并清理临时目录；`--device` 可指定模拟器，`--keep` 保留构建副本以便排查。
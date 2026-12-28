# 跨设备同步

同步默认关闭。关闭时设置里只显示开关和状态提示，打开「同步待办」后才显示服务选择和 WebDAV 表单；再选择 iCloud（默认）或自建 WebDAV，各设备选择同一服务。首次开启会合并本机和该服务上的待办。切换服务会保持同步开启，并恢复该服务自己的同步进度；如果 WebDAV 还没配置，填好表单并测试连接后才会开始同步。关闭同步保留本机数据。两种服务使用相同的单条上限：最多 64 张图片、单图 16 MB、总计 64 MB，笔记最多 2 MB，标题最多 4 KB；超限的待办保留在本机并显示同步错误。

笔记原文、图片、置顶、完成状态、删除和手动排序随待办同步。偏好设置和专注计时保存在本机。应用运行时会在修改后同步，并定期检查其他设备的更新。也可按「立即同步」。待办详情关闭后恢复同步，同时编辑的笔记会保留冲突副本。若已有 `NotchTodo-v1/` 目录中的待办文件消失，应用会用本机副本重新上传，而不是删除待办；请通过应用删除待办，不要直接删除服务器文件。

## WebDAV

1. 填写服务器提供的完整 WebDAV **目录** URL，例如 `https://nas.example.com:8443/dav/todos/`。也可单独填写端口。用户名及密码按服务器要求填写，启用双重验证的服务通常使用应用专用密码。通过 HTTPS 保护传输中的凭据和笔记；纯 HTTP 只适合可信局域网，用户名为空时，知道地址的人都能读取和修改待办。
2. 点击「测试连接」。应用会在已有目录内创建或复用 `NotchTodo-v1/`，用临时文件检查 `DAV` 响应头、列举、缺失文件必须返回 404、写入、读回、ETag 随内容变化、条件更新和删除。需要支持强 ETag、内容变化后 ETag 随之变化、`If-Match` 和 `If-None-Match` 的 WebDAV 服务。如果之后目录被删除，应用会重新创建目录并用本机副本恢复文件。
3. 测试通过后点击「保存配置」，再开启「同步待办」。密码保存在当前设备的钥匙串中。每台设备分别配置，连接测试只操作临时文件。

## iCloud

使用同一 iCloud 账户登录测试设备。设备切换 iCloud 账户会暂停该列表同步，重新登录原账户后可继续。

连接真实 iCloud 时，先在 `.env` 中配置自己的开发团队和名为 `iCloud.<bundle-id>` 的 CloudKit 容器（见[标识符与签名](building.md#标识符与签名)），并运行一次构建脚本刷新 `Config/Local.xcconfig`。在 Xcode 工程的 Build Settings 将 `NOTCHTODO_CLOUD_ENTITLEMENTS` 设为 `Config/NotchTodo.entitlements`（默认为空，便于免费本地测试），在 Signing & Capabilities 为两个 App 勾选该容器，并用同一 iCloud 账户登录两台测试设备。已配置团队的真机也可用 `NOTCHTODO_ICLOUD=1 ./scripts/run-ios-device.sh` 构建。实时活动扩展沿用原签名。模拟器使用本地签名访问钥匙串，可直接测试 WebDAV。开发环境首次写入会使用 `TodoV1` 记录类型和 `payload` 资产字段，正式发版前需在 CloudKit Console 将验证过的 schema 部署到 Production。

## 同步测试

在 macOS 上运行 `python3 scripts/test-webdav.py` 会启动只监听回环地址的临时 Apache WebDAV 服务，使用两份独立 SQLite 数据库验证实际 HTTP 同步。服务器和测试目录在结束后清理。WebDAV 使用普通应用签名，真机可用 `./scripts/run-ios-device.sh` 运行。

`python3 scripts/test-webdav-cross.py` 进一步验证两端界面：脚本把当前源码复制到 `build/webdav-cross/`，只加一个测试探针，构建 macOS 版和 iOS 模拟器版两个 App，让它们连同一个本地 WebDAV 目录，依次在两个方向各做一次新增、编辑和删除，并核对对端的数据、完成态和删除状态。每个动作通常要等一个同步轮询周期，首次运行需构建两个 target，整体约 8 分钟。结束后会关闭 App、卸载 QA 版本并清理临时目录；`--device` 可指定模拟器，`--keep` 保留构建副本以便排查。
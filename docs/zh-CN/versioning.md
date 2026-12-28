# 版本管理

## 两端统一版本

macOS、iOS 和 iPadOS 使用同一产品版本和构建号，统一发布记录；CHANGELOG 按平台注明实际改动。仅 macOS 改动也可以发布新的统一版本，iOS 的功能不必同时变化。

唯一来源是 `Config/Version.xcconfig`，两个 target 的 Debug / Release 配置都引用它。不要在 Xcode target 或工程生成脚本中覆盖版本号。重新生成工程不会重置版本。

## 版本规则

| 变更类型 | 递增位置 | 当前版本起的示例 |
| --- | --- | --- |
| 小修、体验优化、补丁 | 第三位 PATCH | 0.0.2 → 0.0.3 |
| 常规功能版本 | 第二位 MINOR，第三位归零 | 0.0.2 → 0.1.0 |
| 破坏性变更 | 第一位 MAJOR，后两位归零 | 0.0.2 → 1.0.0 |

破坏性变更包括不兼容的数据格式、无法兼容的导入导出接口、跨设备同步协议或核心使用方式变化。即使第一位是 0，也遵循上述规则，不借用“0.x 可任意破坏兼容”的例外。

`CURRENT_PROJECT_VERSION` 是两端共用、单调递增的整数构建号，每次版本递增时加一；同一版本重新分发构建时可只递增构建号。普通本地编译不自动改号。

```sh
python3 scripts/version.py show
python3 scripts/version.py show --build
python3 scripts/version.py bump patch --dry-run
python3 scripts/version.py bump minor
python3 scripts/version.py bump major
python3 scripts/version.py bump build
```

最后三个 bump 命令是不同场景的示例，不要依次运行。版本脚本只修改配置，不自动提交、打标签或发布。

## Git 与发布

- 当前从首个真实快照开始建立 `v0.0.2` 注释标签。
- `0.0.1` 仅记录历史交付；因为没有对应历史提交，不补造该版本的 Git 标签。
- 后续功能开发可使用分支，按有意义的改动提交；完成后合并回 `main`。
- 交付版本时先更新版本和两份更新记录（`CHANGELOG.md`、`CHANGELOG.zh-CN.md`），完成构建验证，再提交并创建 `vX.Y.Z` 注释标签。已发布标签不移动、不覆盖。
- 发版提交和标签完成后，如果当前分支不是 `main`，把该分支合并回 `main`，让 `main` 始终对应最新发布状态，合并后再回到功能分支继续开发。
- 构建产物、个人 Xcode 配置和运行数据不提交；第三方渲染资源与许可证随源代码管理。
- 本地 Git 提交和标签不等于远程发布；推送分支和标签、创建 GitHub Release 另行执行（见 [GitHub Releases](#github-releases)）。

## 打包

```sh
./scripts/build-dmg.sh
```

脚本构建 macOS Release 通用版，校验 App 的版本、构建号和架构，并生成 `build/dmg/NotchTodo-X.Y.Z-macOS.dmg`。DMG 内的「应用程序」快捷方式支持拖拽安装。默认产物使用临时签名，适合试用。

正式分发需要钥匙串中的 Developer ID Application 签名证书及其私钥，以及通过 `xcrun notarytool store-credentials` 存入钥匙串的公证配置。将下面的值替换为实际的签名身份及配置名称。脚本会签署 App 和 DMG，等待 Apple 公证并附加公证票据。

```sh
NOTCHTODO_SIGN_IDENTITY='Developer ID Application: Your Name (TEAMID)' \
NOTCHTODO_NOTARY_PROFILE='notchtodo-notary' \
./scripts/build-dmg.sh
```

参见 [Apple 的 macOS 打包和分发指南](https://developer.apple.com/documentation/xcode/packaging-mac-software-for-distribution)及 [公证凭据配置说明](https://developer.apple.com/documentation/security/customizing-the-notarization-workflow)。

`./scripts/package.sh` 生成 `build/demo/NotchTodo-X.Y.Z-macOS.zip` 并同步更新 `NotchTodo-demo.zip`。iOS 用 `./scripts/build.sh ios` 构建模拟器版本，`./scripts/run-ios.sh` 一键构建并在模拟器运行；`./scripts/run-ios-device.sh` 一键构建、安装并在已连接的 iPhone 或 iPad 上启动，所有真机安装仍需在 `.env` 中配置自己的开发团队和 bundle ID。

## GitHub Releases

推送 `v*` 标签会触发 `.github/workflows/release.yml` 中的 `Release` 工作流；需要重试已有标签的发布时，也可以在 Actions 页面手动运行该工作流并填写已有标签，无需移动标签。工作流在 `macos-26-intel` 运行器上检出该标签、执行 `./scripts/build-dmg.sh`，再为该标签创建 GitHub Release 并附上 `NotchTodo-X.Y.Z-macOS.dmg`。发布说明取自 `CHANGELOG.md` 中对应版本的条目，缺少该条目时改用 GitHub 自动生成的说明。

工作流没有 Developer ID 证书和公证凭据，因此 DMG 与本地构建一样使用临时签名，并使用仓库自带的 `GITHUB_TOKEN` 创建发布。对已有 Release 的标签重新运行工作流，会替换已上传的 DMG。

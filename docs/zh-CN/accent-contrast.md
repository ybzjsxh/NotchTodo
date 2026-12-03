# NotchTodo：浅色主题下强调色的可读性

> 问题定位、方案调研与落地记录。状态：已实现，`test.sh` 与两个平台的构建均通过。

调研日期：2026-12-02。以下区分已核实事实（GitHub 仓库内容、本仓库实测数值）与建议。

## 现象

设置 → 外观里，选中项的图标与文字直接用强调色原色绘制（`SettingsView.swift:105`），背景是同一颜色 14% 透明度的淡底（`:87`）。浅色主题下这两层非常接近，标题几乎糊在底上。

同类用法还有几处更严重：已完成待办的勾是白字画在强调色圆底上（`TodoViews.swift:349`），快速添加的发送按钮是白色图标配强调色圆（`:324`），空态叶子图标、专注计时文字、拖拽指示线也都用原色。

## 实测

本仓库五个预设，对三种底面计算 WCAG 2.x 对比度：

| 预设 | 色值 | 对浅色背景 `#F7F8F5` | 对纯白 | 对深色背景 `#0E100F` |
| --- | --- | --- | --- | --- |
| 叶绿 | `#BAE87D` | 1.32:1 | 1.41:1 | 13.57:1 |
| 蓝 | `#73B7FF` | 1.98:1 | 2.11:1 | 9.04:1 |
| 紫 | `#BB9AFF` | 2.15:1 | 2.29:1 | 8.35:1 |
| 粉 | `#F797BA` | 1.95:1 | 2.08:1 | 9.18:1 |
| 橙 | `#FFBE75` | 1.53:1 | 1.63:1 | 11.71:1 |

macOS 浅色窗口底（`windowBackgroundColor`，约 `#ECECEC`）比 App 自绘背景更暗，对比度还要再低一档（1.19–1.94:1）。WCAG 2.1 AA 要求正文 4.5:1、图形与大字 3:1，五个预设**全部不合格**；深色主题反而是 8.35–13.57:1，完全没问题。

白勾画在叶绿圆底上是 1.41:1，同样不合格；黑勾在同一个圆底上是 14.9:1。

所以根因不是"预设选得太浅"，而是**同一个色值同时承担了填充和文字两种职责**。这两种职责对明度的要求相反：填充要浅、文字要深。

## GitHub 调研

### Radix Colors：按用途把一条色阶切成 12 档

[radix-ui/colors](https://github.com/radix-ui/colors)（MIT，1.8k star）给每个色相 12 个档位，每档对应固定用途：1–2 背景，3–5 组件底色，6–8 边框，9 纯色填充，11 低对比文字，12 高对比文字。文档明确写出 11/12 档在同色阶 2 档背景上保证 APCA Lc 60 / Lc 90 的对比度（[Understanding the scale](https://www.radix-ui.com/colors/docs/palette-composition/understanding-the-scale)）。

更值得抄的是它自己承认的例外：Sky、Mint、Lime、Yellow、Amber 这几档的第 9 档"纯色填充"需要**深色**前景，其余色相用白色前景。这正好说明浅而艳的色相在同一明度下和白字天然不兼容，必须按用途分色，不能靠"统一亮度"。

局限：这是一套静态色板，"自定义颜色"填任意 hex 的场景套不进去。

### Material Color Utilities：从一个种子色派生整套角色

[material-foundation/material-color-utilities](https://github.com/material-foundation/material-color-utilities)（Apache-2.0，2.3k star）是 Material 3 动态取色的官方实现，仓库里带 Swift 版本（`swift/`，官方描述为 Material Color Utilities 的 Swift 移植）。它把颜色拆成 HCT/CAM16 空间下的色调板，再由 `dynamiccolor`、`contrast`、`palettes` 几个模块按"角色"取色：primary 与 onPrimary 分开、容器色与容器上的文字分开，浅色与深色主题各取不同明度（Material 3 约定浅色 primary 取 tone 40、深色取 tone 80）。

这正是本项目的场景：用户能填任意 hex，就需要从一个种子色**运行时算**出一组角色色，而不是维护几套写死的十六进制。

### SwiftUI 生态的现成库

- [ColorTokensKit-Swift](https://github.com/metasidd/ColorTokensKit-Swift)：从品牌 hex 生成语义 token，内置 WCAG 对比度与深色模式。功能对口，但体量与维护度需要自己评估。
- [swift-oklch](https://github.com/nikstar/swift-oklch)：只做 OKLCH 转换，体积很小；仓库未见许可证文件，引入前要确认授权。

结论：本项目的需求只有"给定一个 hex，算出同色相的可读前景"，OKLCH 换算加二分明度约一百行，自己实现比引依赖更可控，还能同时给主 App、iOS 端和 Live Activity 复用。

### 这类问题不是个例

- [angular/components#26056](https://github.com/angular/components/issues/26056)：自定义调色板给了浅色主色和白色前景，组件文字直接不可读，80 条反应。
- [anthropics/claude-code#79305](https://github.com/anthropics/claude-code/issues/79305)：用户要求自定义强调色，同时提到现有主题只有浅/深两档。

## 方案：fill / ink / onFill

把"强调色"从单个颜色改成三个语义色，按用途取用：

| 角色 | 定义 | 用途 | 现有调用点 |
| --- | --- | --- | --- |
| `fill` | 用户选的原色，不做改动 | 色块、圆点、低透明度底、大面积填充、色板预览 | `SettingsView:87/218/295`、`TodoViews:196/238/329`、色板、`--accent` 的 `accent-color` |
| `ink` | 同色相同彩度，明度调整到与当前底面对比度 ≥ 4.5:1 | 文字、SF Symbol、细描边、2px 指示线 | `SettingsView:104`、`TodoViews:116/134/138/292/296/317/548`、`TodoViews:331` 描边 |
| `onFill` | 黑或白中与 `fill` 对比度更高者 | 填充上的字形、勾、按钮文字 | `SettingsView:210`、`TodoViews:323/348/782` |

深色主题下原色本身就达标（8–13:1），`ink` 会等于原色，行为不变，不需要维护第二套预设。刘海面板只有顶部条带是黑的（`Color.black`），展开区由 `TodoListView` 自己铺 `Theme.background(for: colorScheme)`，浅色主题下是一块浅底，所以它跟其他界面一样要按外观取色。

### 算法

1. hex → sRGB → 线性 → OKLab → OKLCH，拿到 `L / C / H`。
2. 判断底面明暗：浅色底向下压 `L`，深色底向上提 `L`；色相 `H` 与彩度 `C` 保持不变。
3. 在 `L` 上二分，取"刚好达到 4.5:1"的那个明度，保留原有色相，颜色看起来仍是同一个颜色，只是更沉。
4. 超出 sRGB 色域时按比例收缩彩度，直到落回色域，避免出现脏色。
5. `onFill` 取 `contrast(white, fill)` 与 `contrast(black, fill)` 中较大者。
6. `accessibilityContrast == .increased` 时把目标提到 7:1。

五个预设按此推导（浅色主题，目标 4.5:1）：

| 预设 | `fill` | `ink` | 应用底 | 窗口灰底 | 9–18% 强调色底片 |
| --- | --- | --- | --- | --- | --- |
| 叶绿 | `#BAE87D` | `#4F7302` | 5.23:1 | 4.70:1 | 5.09 / 5.02 / 4.96 |
| 蓝 | `#73B7FF` | `#276BAE` | 5.21:1 | 4.68:1 | 4.91 / 4.75 / 4.63 |
| 紫 | `#BB9AFF` | `#7856B5` | 5.21:1 | 4.68:1 | 4.89 / 4.72 / 4.59 |
| 粉 | `#F797BA` | `#A34B6E` | 5.22:1 | 4.69:1 | 4.93 / 4.77 / 4.64 |
| 橙 | `#FFBE75` | `#945C08` | 5.22:1 | 4.69:1 | 5.02 / 4.91 / 4.83 |

文字不只落在 App 自绘的浅底上。设置窗口用的是系统窗口灰（`#ECECEC`），选中态标签则会把这个强调色以 9–18% 叠在浅底上。只按 App 背景推导，这些位置会掉到 4.0–4.4:1，所以推导时取「这块颜色文字实际会遇到的最暗底面」：窗口灰，或它自己 18% 的底片，两者取更暗的那个。正灰 `#808080` 这类中明度自定义色，自己 18% 的底片比窗口灰更暗，必须按它算。

### 实现

已落地为 `NotchTodo/Core/AccentPalette.swift`（约 240 行，纯计算，可单测）：

- `AccentTheme.palette(for:increasedContrast:)` 返回 `fill / ink / onFill / inkHex`；
- `RGB` 负责 sRGB ↔ OKLCH、WCAG 相对亮度与对比度；
- `AccentResolver` 按「hex + 外观 + 目标」缓存结果，视图每次求值不再重算，加锁以防将来跨线程调用。

核心是明度搜索：

```swift
func adjusted(to surface: RGB, target: Double) -> RGB {
    guard contrast(with: surface) < target else { return self }
    let base = oklch
    let darkening = surface.relativeLuminance > 0.5
    var low = darkening ? 0.0 : base.lightness
    var high = darkening ? base.lightness : 1.0
    var best = self
    for _ in 0..<24 {
        let mid = (low + high) / 2
        let candidate = RGB(lightness: mid, chroma: base.chroma, hue: base.hue).rounded
        if candidate.contrast(with: surface) >= target {
            best = candidate
            if darkening { low = mid } else { high = mid }
        } else if darkening {
            high = mid
        } else {
            low = mid
        }
    }
    return best.contrast(with: surface) >= target ? best : (darkening ? .black : .white)
}
```

两个踩到过的细节：

- **先取整再比较**。未取整的 4.50:1 落到屏幕上可能变成 4.47:1：叶绿推导出 `#577E0B` 时，取整前的颜色是 4.50:1，取整后只有 4.47:1。搜索时直接比较 8 bit 后的颜色，测试断言才对得上实际显示。
- **彩度收缩让对比度对明度不再严格单调**，二分取的是近似解，最后兜底到纯黑/纯白，避免极端自定义色（纯白、纯黄）打破断言。

## 接入

`AppStyle` 注入一次，视图读环境即可：

```swift
let scheme = settings.appearance.scheme ?? systemScheme
let palette = settings.accent.palette(for: scheme, increasedContrast: contrast == .increased)
return content
    .environment(\.accentPalette, palette)
    .tint(palette.ink)   // tint 同时给控件文字上色，必须用可读的 ink
```

设置页是唯一的例外：它把 `AppStyle` 应用在自己的 body 上，而 modifier 注入的环境只作用于它包住的子视图，**不会回流到该结构体自己的 `@Environment`**。照抄环境读法会让设置页一直拿到默认的叶绿浅色调，表现为「换主题色时预览不变」。所以设置页改为从 `settings` 直接求值：

```swift
private var palette: AccentPalette {
    settings.accent.palette(for: settings.appearance.scheme ?? systemScheme,
                            increasedContrast: contrast == .increased)
}
```

刘海面板不需要单独覆盖：顶部条带是黑的，但展开区被 `TodoListView` 铺成 `Theme.background(for: colorScheme)`，浅色主题下就是浅底。第一版按「恒黑底」强行注入 `palette(for: .dark)`，结果浅色主题下深色 `ink` 退化成原色，选中标签又变回一片淡绿。改回跟随 `AppStyle` 注入即可。Live Activity 用 `.activityBackgroundTint(.black)` 且固定 `.environment(\.colorScheme, .dark)`，本来就达标，保持原样。

### 改动清单

| 文件:行 | 现状 | 改为 |
| --- | --- | --- |
| `AppSettings.swift:186` | `.tint(settings.accent.color)` | 注入 `accentPalette`，tint 用 `ink` |
| `SettingsView.swift:105` | 选中项 `.foregroundStyle(settings.accent.color)` | `ink` |
| `SettingsView.swift:210` | 色板勾 `.black` | `theme.onFill` |
| `SettingsView.swift:87/183/218/296` | 药丸底色、热力图、预览底、色点 | `fill` |
| `TodoViews.swift:117/121/135/139` | 空态图标、示例按钮、专注图标、置顶图钉 | `ink` |
| `TodoViews.swift:197` | 拖拽指示线（2px） | `ink` |
| `TodoViews.swift:293/297` | 专注计时（iOS） | `ink` |
| `TodoViews.swift:318` | 快速添加的加号 | `ink` |
| `TodoViews.swift:324` | 发送按钮白色图标 | `onFill` + `fill` |
| `TodoViews.swift:330/332` | 添加态底色与描边 | 底色 `fill`，描边 `ink`（控件边界需 3:1） |
| `TodoViews.swift:349` | 已完成白勾 | `onFill` |
| `TodoViews.swift:549` | 筛选标签文字 | `ink`（去掉原来浅色下退回 `.primary` 的特例） |
| `TodoViews.swift:784` | `.borderedProminent` 的 `.black` | `fill` + `onFill` |
| `MarkdownPreview.swift:75/81/101/107` | 原色写入 `--accent` | `ink` 的 hex |
| `NotchController.swift` | 刘海展开区铺的是跟随外观的浅/深底 | 不覆盖，跟随 `AppStyle` 注入（第一版误按黑底覆盖，已回退） |
| `TodoLiveActivityWidget.swift` | 恒黑底 | 不改 |

### 验收

1. 单测 `checkAccentContrast()`：五个预设 + 纯白/纯黑/正灰/纯黄/深蓝等极值 + 固定种子随机 24 色，覆盖浅色与深色、AA 与 AAA。断言 `ink` 在推导基准、系统窗口灰、App 背景、9/14/18% 三档强调色底片上均 ≥ 4.5，`onFill` 在填充上 ≥ 4.5，增强对比 ≥ 7。已通过。
2. `./scripts/test.sh`、`./scripts/build.sh mac`、`./scripts/build.sh ios` 均通过。
3. 目视待做：浅色/深色 × 正常/增强对比 × macOS 与 iOS，重点看设置页选中项、已完成勾、快速添加、Live Activity。
4. 回归：自定义颜色输入框的预览点仍显示用户填的原色，不被派生色替换。
## 附：现状与方案预览

![浅色主题强调色对比度](accent-contrast-preview.png)

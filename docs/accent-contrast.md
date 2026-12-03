# NotchTodo: Accent Color Readability in the Light Theme

> Problem diagnosis, solution research and implementation notes. Status: implemented; `test.sh` and both platform builds pass.

Research date: 2026-12-02. The following separates verified facts (GitHub repository content, values measured in this repository) from recommendations.

## Symptom

In Settings → Appearance, the selected item's icon and text are drawn with the raw accent color (`SettingsView.swift:105`), on a 14%-opacity tint of the same color (`:87`). In the light theme these two layers are very close, and the title nearly blends into the background.

Similar uses are worse elsewhere: the completed to-do check is white on an accent-colored circle (`TodoViews.swift:349`), the quick-add send button is a white icon on an accent circle (`:324`), and the empty-state leaf icon, focus timer text and drag indicator line also use the raw color.

## Measurements

The five presets in this repository, with WCAG 2.x contrast calculated against three surfaces:

| Preset | Value | On light background `#F7F8F5` | On pure white | On dark background `#0E100F` |
| --- | --- | --- | --- | --- |
| Leaf green | `#BAE87D` | 1.32:1 | 1.41:1 | 13.57:1 |
| Blue | `#73B7FF` | 1.98:1 | 2.11:1 | 9.04:1 |
| Purple | `#BB9AFF` | 2.15:1 | 2.29:1 | 8.35:1 |
| Pink | `#F797BA` | 1.95:1 | 2.08:1 | 9.18:1 |
| Orange | `#FFBE75` | 1.53:1 | 1.63:1 | 11.71:1 |

The macOS light window background (`windowBackgroundColor`, about `#ECECEC`) is darker than the app's own background, dropping contrast another notch (1.19–1.94:1). WCAG 2.1 AA requires 4.5:1 for body text and 3:1 for graphics and large text; **all five presets fail**; the dark theme is 8.35–13.57:1 and entirely fine.

A white check on a leaf-green circle is 1.41:1, also failing; a black check on the same circle is 14.9:1.

So the root cause isn't that "the presets are too light", but that **the same color value serves both fill and text roles**. Those two roles have opposite lightness requirements: fills should be light, text dark.

## GitHub research

### Radix Colors: splits one scale into 12 steps by purpose

[radix-ui/colors](https://github.com/radix-ui/colors) (MIT, 1.8k stars) gives each hue 12 steps, each mapped to a fixed purpose: 1–2 backgrounds, 3–5 component backgrounds, 6–8 borders, 9 solid fill, 11 low-contrast text, 12 high-contrast text. The docs explicitly state that steps 11/12 guarantee APCA Lc 60 / Lc 90 contrast on step-2 backgrounds of the same scale ([Understanding the scale](https://www.radix-ui.com/colors/docs/palette-composition/understanding-the-scale)).

More worth copying is the exception it admits itself: for Sky, Mint, Lime, Yellow and Amber, the step-9 "solid fill" needs a **dark** foreground, while other hues use a white foreground. This precisely shows that light, vivid hues are inherently incompatible with white text at the same lightness, and colors must be split by purpose rather than "unified brightness".

Limitation: this is a static palette, and can't accommodate a "custom color" field that accepts any hex.

### Material Color Utilities: derives a full set of roles from one seed color

[material-foundation/material-color-utilities](https://github.com/material-foundation/material-color-utilities) (Apache-2.0, 2.3k stars) is the official implementation of Material 3 dynamic color, and the repository includes a Swift version (`swift/`, officially described as a Swift port of Material Color Utilities). It breaks colors into tone palettes in the HCT/CAM16 space, then the `dynamiccolor`, `contrast` and `palettes` modules pick colors by role: primary separate from onPrimary, container colors separate from text on containers, with different lightness for light and dark themes (Material 3 convention: light primary at tone 40, dark at tone 80).

This is exactly this project's situation: when users can enter any hex, a set of role colors must be **computed at runtime** from one seed color, not maintained as several hard-coded hex sets.

### Existing libraries in the SwiftUI ecosystem

- [ColorTokensKit-Swift](https://github.com/metasidd/ColorTokensKit-Swift): generates semantic tokens from a brand hex, with built-in WCAG contrast and dark mode. Functionally on point, but its size and maintenance need independent evaluation.
- [swift-oklch](https://github.com/nikstar/swift-oklch): only OKLCH conversion, very small; no license file found in the repository, so confirm authorization before adopting.

Conclusion: this project's need is only "given one hex, compute a readable foreground of the same hue"; OKLCH conversion plus bisection on lightness is about a hundred lines, more controllable than adding a dependency, and can be shared by the main app, iOS and Live Activity at the same time.

### This isn't an isolated problem

- [angular/components#26056](https://github.com/angular/components/issues/26056): a custom palette provided a light primary with a white foreground, making component text unreadable; 80 reactions.
- [anthropics/claude-code#79305](https://github.com/anthropics/claude-code/issues/79305): a user asked for a custom accent color and noted that existing themes only have light/dark variants.

## Solution: fill / ink / onFill

Turn "accent color" from a single color into three semantic colors, used by purpose:

| Role | Definition | Purpose | Existing call sites |
| --- | --- | --- | --- |
| `fill` | The raw user-selected color, unchanged | Swatches, dots, low-opacity backgrounds, large fills, palette previews | `SettingsView:87/218/295`, `TodoViews:196/238/329`, color palette, `--accent`'s `accent-color` |
| `ink` | Same hue and chroma, lightness adjusted to reach ≥ 4.5:1 contrast against the current surface | Text, SF Symbols, thin strokes, 2 px indicator lines | `SettingsView:104`, `TodoViews:116/134/138/292/296/317/548`, `TodoViews:331` stroke |
| `onFill` | Whichever of black or white has higher contrast with `fill` | Glyphs, checks and button text on fills | `SettingsView:210`, `TodoViews:323/348/782` |

In the dark theme the raw colors already pass (8–13:1), so `ink` equals the raw color and behavior is unchanged; no second preset set is needed. Only the top strip of the notch panel is black (`Color.black`); the expanded area is filled by `TodoListView` itself with `Theme.background(for: colorScheme)`, which is a light surface in the light theme, so it must pick colors by appearance like the rest of the UI.

### Algorithm

1. hex → sRGB → linear → OKLab → OKLCH, obtaining `L / C / H`.
2. Determine surface lightness: on a light surface push `L` down, on a dark surface push `L` up; keep hue `H` and chroma `C` unchanged.
3. Bisect on `L`, taking the lightness that "just reaches 4.5:1", keeping the original hue so the color still looks like the same color, just deeper.
4. If it falls outside the sRGB gamut, shrink chroma proportionally until it is back in gamut, avoiding muddy colors.
5. `onFill` takes the larger of `contrast(white, fill)` and `contrast(black, fill)`.
6. When `accessibilityContrast == .increased`, raise the target to 7:1.

The five presets derived this way (light theme, target 4.5:1):

| Preset | `fill` | `ink` | App background | Window gray | 9–18% accent tints |
| --- | --- | --- | --- | --- | --- |
| Leaf green | `#BAE87D` | `#4F7302` | 5.23:1 | 4.70:1 | 5.09 / 5.02 / 4.96 |
| Blue | `#73B7FF` | `#276BAE` | 5.21:1 | 4.68:1 | 4.91 / 4.75 / 4.63 |
| Purple | `#BB9AFF` | `#7856B5` | 5.21:1 | 4.68:1 | 4.89 / 4.72 / 4.59 |
| Pink | `#F797BA` | `#A34B6E` | 5.22:1 | 4.69:1 | 4.93 / 4.77 / 4.64 |
| Orange | `#FFBE75` | `#945C08` | 5.22:1 | 4.69:1 | 5.02 / 4.91 / 4.83 |

Text doesn't only land on the app's own light background. The settings window uses the system window gray (`#ECECEC`), and selected labels overlay this accent at 9–18% on a light background. Deriving only against the app background would drop these spots to 4.0–4.4:1, so derivation takes "the darkest surface this color's text will actually meet": window gray, or its own 18% tint, whichever is darker. For mid-lightness custom colors like neutral gray `#808080`, its own 18% tint is darker than window gray, so it must be used.

### Implementation

Implemented as `NotchTodo/Core/AccentPalette.swift` (about 240 lines, pure computation, unit-testable):

- `AccentTheme.palette(for:increasedContrast:)` returns `fill / ink / onFill / inkHex`;
- `RGB` handles sRGB ↔ OKLCH, WCAG relative luminance and contrast;
- `AccentResolver` caches results by "hex + appearance + target" so views don't recompute on every evaluation, with a lock for future cross-thread calls.

The core is the lightness search:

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

Two details encountered:

- **Round before comparing.** An unrounded 4.50:1 may become 4.47:1 on screen: leaf green derived `#577E0B`, which was 4.50:1 before rounding but only 4.47:1 after. Compare the 8-bit color directly during the search so test assertions match the actual display.
- **Chroma shrinkage makes contrast no longer strictly monotonic in lightness**; bisection gives an approximate solution, falling back to pure black/white to prevent extreme custom colors (pure white, pure yellow) from breaking assertions.

## Integration

`AppStyle` injects once; views just read the environment:

```swift
let scheme = settings.appearance.scheme ?? systemScheme
let palette = settings.accent.palette(for: scheme, increasedContrast: contrast == .increased)
return content
    .environment(\.accentPalette, palette)
    .tint(palette.ink)   // tint also colors control text, so it must use readable ink
```

The settings page is the only exception: it applies `AppStyle` to its own body, but the environment injected by the modifier only affects the child views it wraps, and **doesn't flow back to that struct's own `@Environment`**. Copying the environment read would make the settings page always get the default leaf-green light palette, showing as "the preview doesn't change when switching accent colors". So the settings page computes directly from `settings`:

```swift
private var palette: AccentPalette {
    settings.accent.palette(for: settings.appearance.scheme ?? systemScheme,
                            increasedContrast: contrast == .increased)
}
```

The notch panel needs no separate override: the top strip is black, but the expanded area is filled by `TodoListView` with `Theme.background(for: colorScheme)`, which is a light surface in the light theme. The first version force-injected `palette(for: .dark)` assuming a black background, and in the light theme the dark `ink` degraded to the raw color and selected labels became pale green again. Reverting to injection through `AppStyle` fixes it. Live Activity uses `.activityBackgroundTint(.black)` with a fixed `.environment(\.colorScheme, .dark)`, which already passes; leave it as is.

### Change list

| File:line | Current | Change to |
| --- | --- | --- |
| `AppSettings.swift:186` | `.tint(settings.accent.color)` | Inject `accentPalette`, tint with `ink` |
| `SettingsView.swift:105` | Selected item `.foregroundStyle(settings.accent.color)` | `ink` |
| `SettingsView.swift:210` | Palette check `.black` | `theme.onFill` |
| `SettingsView.swift:87/183/218/296` | Pill background, heatmap, preview background, color dots | `fill` |
| `TodoViews.swift:117/121/135/139` | Empty-state icon, sample button, focus icon, pin | `ink` |
| `TodoViews.swift:197` | Drag indicator line (2 px) | `ink` |
| `TodoViews.swift:293/297` | Focus timer (iOS) | `ink` |
| `TodoViews.swift:318` | Quick-add plus | `ink` |
| `TodoViews.swift:324` | Send button white icon | `onFill` + `fill` |
| `TodoViews.swift:330/332` | Adding-state background and stroke | Background `fill`, stroke `ink` (control boundaries need 3:1) |
| `TodoViews.swift:349` | Completed white check | `onFill` |
| `TodoViews.swift:549` | Filter label text | `ink` (removes the old light-theme fallback to `.primary`) |
| `TodoViews.swift:784` | `.borderedProminent`'s `.black` | `fill` + `onFill` |
| `MarkdownPreview.swift:75/81/101/107` | Raw color written to `--accent` | `ink` hex |
| `NotchController.swift` | Notch expanded area is a light/dark surface following appearance | No override; follows `AppStyle` injection (the first version wrongly overrode with black and was reverted) |
| `TodoLiveActivityWidget.swift` | Always black background | Unchanged |

### Acceptance

1. Unit test `checkAccentContrast()`: five presets + extreme values pure white/pure black/neutral gray/pure yellow/dark blue + 24 random colors with a fixed seed, covering light and dark, AA and AAA. Asserts `ink` is ≥ 4.5 on the derivation baseline, system window gray, app background, and 9/14/18% accent tints; `onFill` ≥ 4.5 on fill; increased contrast ≥ 7. Passed.
2. `./scripts/test.sh`, `./scripts/build.sh mac`, `./scripts/build.sh ios` all pass.
3. Visual check pending: light/dark × normal/increased contrast × macOS and iOS, focusing on the settings selected item, completed check, quick add and Live Activity.
4. Regression: the custom color input's preview dot still shows the user's raw color, not replaced by a derived one.

## Appendix: current state and proposal preview

![Accent color contrast in the light theme](accent-contrast-preview.png)

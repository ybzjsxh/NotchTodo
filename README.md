<p align="center">
  <img src=".github/assets/notchtodo-logo.png" alt="NotchTodo" width="112">
</p>

<h1 align="center">NotchTodo</h1>

<p align="center">Make a little room for what matters.</p>

<p align="center">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MITNC--1.1-1f2937?style=flat-square" alt="License: MITNC-1.1"></a>
  <img src="https://img.shields.io/badge/macOS-14%2B-1f2937?style=flat-square" alt="macOS 14 or later">
  <img src="https://img.shields.io/badge/iOS%20%7C%20iPadOS-17%2B-1f2937?style=flat-square" alt="iOS and iPadOS 17 or later">
  <img src="https://img.shields.io/badge/Swift-5-1f2937?style=flat-square" alt="Swift 5">
</p>

<p align="center">
  <a href="README.zh-CN.md">简体中文</a>
</p>

<p align="center">
  <img src=".github/assets/readme/hero-hover.gif" alt="Moving the pointer to the notch expands the NotchTodo panel to show the to-do list" width="420">
</p>

NotchTodo lives around the MacBook notch: hover to expand a small panel, write a to-do in the add bar, tick it off, or start a focus timer — and pick the same list up on your iPhone or iPad. Notes render Markdown, LaTeX and checkable subtasks offline, and to-dos can sync through iCloud or your own WebDAV server.

<table>
  <tr>
    <td width="50%" align="center"><img src=".github/assets/readme/main-window.gif" alt="Dragging a to-do by its handle to reorder it in the NotchTodo notch panel" width="360"><p align="center"><sub>Drag a handle to reorder</sub></p></td>
    <td width="50%" align="center"><img src=".github/assets/readme/markdown-preview.gif" alt="Markdown, LaTeX and checklist preview in a note" width="360"><p align="center"><sub>Markdown, LaTeX and checklists, offline</sub></p></td>
  </tr>
  <tr>
    <td width="50%" align="center"><img src=".github/assets/readme/ios-focus.png" alt="Focus timer running on iPhone" width="240"><p align="center"><sub>Focus timer on iPhone and iPad</sub></p></td>
    <td width="50%" align="center"><img src=".github/assets/readme/settings-activity.gif" alt="Switching the accent color in Settings recolors the To-Do Activity heatmap" width="240"><p align="center"><sub>To-Do Activity and accent colors in Settings</sub></p></td>
  </tr>
</table>

## Features

- **The notch panel** — hover to expand, `⌘⇧Space` to toggle, click to pin. Displays without a notch get a top capsule. Swipe a row to pin or delete, and drag the left handle to reorder.
- **Focus timer** — start a task from a row's menu. The collapsed notch shows the current task and elapsed time, and the panel can pause, switch or end focus. Elapsed time accumulates on each to-do.
- **Notes** — Markdown, formulas (`$E=mc^2$`, `$$…$$`), tables, checkable subtasks (`- [ ]`) and images inserted from files or pasted from the clipboard. Preview natively offline, or switch to the bundled WebKit / KaTeX compatibility preview for complex formulas.
- **Sync** — optional iCloud (CloudKit) or self-hosted WebDAV. Notes, images, pins, completion state, deletions and manual order travel together; concurrently edited notes keep a conflict copy.
- **iPhone & iPad** — the same list with swipe actions, focus controls, and a Live Activity on the Dynamic Island and Lock Screen.
- **Updates** — the Mac app checks GitHub Releases at launch and once a day by default. Settings → About shows Check for Updates next to the version and lets you turn automatic checks off.
- **Make it yours** — five accent colors plus custom hex, light / dark appearance, four app icons, a completion sound, and an English / Simplified Chinese interface.

## Install

Download the latest DMG from [Releases](../../releases/latest), drag NotchTodo to Applications, and launch it. The DMG is a universal build for Apple Silicon and Intel, for macOS 14 or later. There is no App Store release yet.

The build is ad-hoc signed by default. If macOS blocks the first launch, open System Settings → Privacy & Security and choose "Open Anyway" after confirming where the installer came from. See [Apple's first-launch guide](https://support.apple.com/en-us/102445). Release notes live in [CHANGELOG.md](CHANGELOG.md).

## Requirements

- macOS 14 or later; iOS / iPadOS 17 or later.
- Xcode 26.3 or later and the Swift 6.2 toolchain to build from source. The first build downloads Swift packages; the app runs offline afterwards.

## Build from source

```sh
./scripts/run.sh          # build and run the Mac app
./scripts/build.sh ios    # build the iOS simulator app
./scripts/run-ios.sh      # build, install and launch on a simulator
./scripts/build-dmg.sh    # package a universal macOS DMG
./scripts/test.sh         # run the core test suite
```

The repository ships only placeholder identifiers. To sign with your own Apple Developer account, enable iCloud, run the Live Activity extension on a device, or distribute through the App Store, copy `.env.example` to `.env`, fill in your bundle ID, ten-character team ID and CloudKit container, then run any build script (or `python3 scripts/local_config.py write`). `.env` and the generated `Config/Local.xcconfig` are ignored by Git.

See [Building and testing](docs/building.md) for the demo launch flag, simulator and device scripts, and the test harnesses; [Usage](docs/usage.md) for the full walkthrough; [Sync](docs/sync.md) for iCloud and WebDAV details; [Version management](docs/versioning.md) for releases, signing and notarization.

## Structure

- `NotchTodo/Core/` — models, SQLite persistence, state management and sync.
- `NotchTodo/Platform/` — Mac notch panel, screen placement, menu bar, hotkey and Live Activity bridge.
- `NotchTodo/Views/` — shared list, editor, native preview and WebKit compatibility preview.
- `NotchTodo/Resources/Renderer/` — offline renderer, fonts and third-party licenses.
- `scripts/` — build, run, test, version and project-generation scripts.
- `docs/` — [usage](docs/usage.md), [sync](docs/sync.md), [building](docs/building.md), [versioning](docs/versioning.md) and research notes.

## Contributing

This is a personal project. Issues, ideas and pull requests are welcome, but responses may take a while. For larger changes, please [open an issue](../../issues) first.

## License

[MITNC-1.1](LICENSE) (MIT + No Capture) — MIT-style terms for everyone except excluded AI labs; commercial use, forks and redistribution remain free for all other users. Source-available, not OSI-approved open source.

## Credits

Inspiration: [Atoll](https://github.com/Ebullioscopic/Atoll) (GPL-3.0) — its notch geometry and hover behaviour informed several interaction ideas. No Atoll source code is used.

Native preview: [MarkdownView](https://github.com/LiYanan2004/MarkdownView) (MIT, pinned commit `bc8f5fb`), [RichText](https://github.com/LiYanan2004/RichText) (MIT, 1.0.0), [SwiftMath](https://github.com/mgriebling/SwiftMath) (MIT, 1.7.3), [Highlightr](https://github.com/raspu/Highlightr) (MIT, 2.3.0), [swift-markdown](https://github.com/swiftlang/swift-markdown) and [swift-cmark](https://github.com/swiftlang/swift-cmark) (0.8.0). Dependency versions are pinned in `NotchTodo.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved`; licenses ship with the Renderer resources.

Compatibility preview: [KaTeX](https://github.com/KaTeX/KaTeX) 0.16.22 (MIT), [marked](https://github.com/markedjs/marked) 15.0.12 (MIT) and [DOMPurify](https://github.com/cure53/DOMPurify) 3.4.18 (Apache-2.0 or MPL-2.0). Their original licenses are kept with the assets and bundled into the app.
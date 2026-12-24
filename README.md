# NotchTodo · 0.17.0

English | [简体中文](README.zh-CN.md)

A Mac notch to-do app and an iPhone/iPad to-do app, written in Swift. A black panel with light green accents, with offline Markdown / LaTeX preview.

## Version

macOS / iOS / iPadOS share version **0.17.0**, build **32**. The single source of truth for the version is `Config/Version.xcconfig`.

See the [changelog](CHANGELOG.md) (also in [Simplified Chinese](CHANGELOG.zh-CN.md)) and [version management](docs/versioning.md). Bump the version with `python3 scripts/version.py bump patch|minor|major`.

## Identifiers and signing

The repository ships only placeholder identifiers. Before you sign with your own Apple Developer account, enable iCloud, run the Live Activity extension on a device, or distribute through the App Store, set your own values:

1. Copy the template and fill in your bundle ID, ten-character team ID and CloudKit container: `cp .env.example .env`. `.env` is ignored by Git.
2. Run `python3 scripts/local_config.py write`, or any build script, to render `Config/Local.xcconfig`, which is also ignored and is read by the Xcode project.

The Live Activity extension uses `<your-bundle-id>.liveactivity` and the CloudKit container defaults to `iCloud.<your-bundle-id>`; both can be overridden in `.env`.

App Store distribution, iCloud sync and real-device installs need your own developer team, bundle identifier and CloudKit container; nothing is preconfigured. No device names or UDIDs are stored in the repository.

## macOS installer

```sh
./scripts/build-dmg.sh
```

The artifact is `build/dmg/NotchTodo-<version>-macOS.dmg`, containing both Apple Silicon and Intel architectures, for macOS 14 and later. Open the DMG, drag `NotchTodo.app` into Applications, then launch it.

Ad-hoc signing is used by default. If macOS blocks the first launch, after confirming where the installer came from, go to System Settings → Privacy & Security and choose "Open Anyway". [Apple's first-launch guide](https://support.apple.com/en-us/102445)

For formal distribution, the same script can be configured with Developer ID signing and Apple notarization. See [packaging](docs/versioning.md#packaging).

## Running the Mac demo

Built app: `build/mac/Build/Products/Debug/NotchTodo.app`.

```sh
open -n build/mac/Build/Products/Debug/NotchTodo.app --args --demo
```

`--demo` expands the panel and opens the full window; it only adds sample items when there are no active to-dos. A normal launch doesn't add samples automatically. The current local build is an Apple Silicon development build.

Opening the same version and build again makes macOS bring the running NotchTodo forward and show the full window. Launching a different version or build waits for the original instance to quit normally, then starts the newly opened one.

Build and run from source:

```sh
./scripts/run.sh
```

Requires Xcode (verified with 26.3 this round) and macOS 14+. Native preview depends on the Swift 6.2 toolchain; the first build downloads Swift packages, then it works offline. By default, SwiftUI, MarkdownView and SwiftMath natively render body text, tables, formulas and checkable subtasks. For complex formulas, the detail view's "Preview Options" can switch manually to the WebKit / KaTeX compatibility preview bundled with the app.

## Usage

- Hovering over the notch area expands the panel smoothly; after the pointer leaves, it waits 260 ms and then collapses smoothly. Moving back mid-way reverses continuously; content fades in and out while input and scroll position are preserved. Click to pin, then edit; moving the pointer away won't collapse it. When Reduce Motion is enabled, states switch instantly.
- `⌘⇧Space` expands or collapses the notch panel. The menu bar icon shows by default and can be hidden in Settings → General. Once hidden, quit the app from the settings window.
- Click the add bar at the top to start typing; press Return to add. The input bar highlights when focused, and filters and the list remain clickable. Click the circle on a to-do row to mark it complete, or click the title to open details.
- Hold the drag handle column at the far left of a to-do row to move the card. Valid drop targets within the same group show an insertion line; release to save the order. While searching, only matching items are reordered.
- Toggle edit/preview at the top right of the detail; click "Done" to save the title, notes and completion state.
- Add subtasks in notes with `- [ ] Redraw diagram 2`, mixed with tables and formulas. In preview you can check or uncheck them directly; after saving, the main list shows checked/total, e.g. `2/5`.
- Choose "Start Task" from a macOS to-do row's menu to start counting up. While the notch is collapsed it shows the current task and elapsed time; expand to pause, resume, complete, switch to the next item or end focus. Elapsed time freezes while paused, and switching tasks starts from zero. Completing, switching or ending records the elapsed time on the to-do; the completed list shows the accumulated focus time. Reopening the app restores the current timer; a timer still running at quit counts the time spent away.
- Inline formulas use `$E=mc^2$`; display formulas are wrapped in `$$`. Headings, lists, code and tables are supported.
- The three-dot menu at the end of a row pins or deletes. On a Mac trackpad, swipe left with two fingers to reveal the red "Delete", or swipe right to reveal the blue "Pin" / "Unpin". Swiping back hides the current button.
- After clicking "Delete" in the list, confirm the to-do title before deleting. The current demo has no trash restore UI; the data layer keeps the deletion marker.
- The expand button at the top right of the panel, or "Open To-Do Window" in the menu bar, provides search and wide-screen editing.
- `Esc` or the collapse button folds the panel; quit via the menu bar NotchTodo icon → Quit NotchTodo.
- On a display with a notch the panel prefers that screen; displays without a notch use a top capsule.

## Settings

Click the gear button in the Mac notch panel or full window, or "Settings…" in the menu bar; on iOS/iPadOS use the gear at the top right of the list. Mac also supports `⌘,`.

- The UI is in English by default; switch to Simplified Chinese in **Settings → General → Language**. Changes apply immediately and persist across launches.
- To-do activity: shows the number of to-dos over the last 12 weeks by creation date. Hover or click a day cell on Mac; tap on iOS/iPadOS.
- Accent color: leaf green, ocean blue, iris purple, rose pink, warm orange.
- Appearance: follow system, light, dark. Dark by default; the top of the notch is always black, while the content area and note preview follow the mode.
- Mac notch: closed height matches the menu bar or the physical notch; hover can grow the closed notch slightly and then expand it after a 0.1–1.0 s delay; hover-to-expand toggle, collapse delay after leaving (260/500/800 ms), smooth animation toggle.
- Mac Settings → Appearance adjusts the notch gear, window shadow, corner scaling, collapse animation, and collapsed and expanded widths.
- Settings apply immediately and are saved to the current device's UserDefaults; restoring defaults doesn't affect to-dos.
- Settings are not synced across devices.

## App icon

The default icon is a pill-shaped notch with a checkmark on a light green background. Settings → App Icon offers four options on macOS, iOS and iPadOS: Checkmark, Checkbox, Medallion and Classic. The first three use the shared pill-shaped notch artwork; Classic keeps the original rounded-square icon. The selected option is marked with a check badge, and the macOS menu bar icon switches to the matching monochrome variant.

- On macOS 26 and later, set the icon and widget style to "Dark" in System Settings → Appearance and choose "Auto", so the app icon follows the system appearance. macOS 14 and 15 use each option's light artwork.
- Changing the icon in Settings applies to the macOS Dock or the iOS/iPadOS Home Screen, and the choice is saved on the current device.

## iOS / iPadOS

Open `NotchTodo.xcodeproj`, select the `NotchTodo-iOS` scheme and a target simulator, then Run. Minimum iOS / iPadOS 17.

Build and run in a simulator with one command; it reuses a booted simulator by default, and you can also pass a simulator name or UDID:

```sh
./scripts/run-ios.sh
./scripts/run-ios.sh "iPhone 17 Pro"
```

Build the simulator version only:

```sh
./scripts/build.sh ios
```

With unfinished to-dos, backgrounding the app lets you see the to-do count or the current task's time on iPhone models that support Dynamic Island. Long-press the Dynamic Island to view to-dos, check them off, and pause, resume, switch or end the focus task. To start focus, first choose "Start Task" from the to-do row's "More" menu. Live Activity also appears on the Lock Screen and can be disabled in app settings.

Running on a real device requires your own development team, selected for both the iOS app and the Live Activity extension in Signing & Capabilities, and the extension's bundle ID must begin with the app's bundle ID plus a period (see Identifiers and signing). The repository has no developer account preconfigured.

## Current scope

Implemented: add, edit, complete/uncomplete, pin, delete, full-window search, local persistence, offline Markdown/formula preview, macOS panel, and the shared iOS/iPadOS UI.

Since 0.13.0 you can choose iCloud or self-hosted WebDAV under Settings → Sync; see below for cross-device sync. LaTeX means mathematical expressions, not full TeX document compilation. The default native engine and KaTeX differ in command coverage; switch to "Compatibility Preview" for complex formulas. The current preview disables external image requests and link navigation. Editing uses a source/preview toggle.

To-do details support batch image insertion from files; images and text appear together in the note body. While editing you can paste a clipboard image at the cursor, and the app inserts a Markdown image link. Move an image line to reposition it; click an image to view it larger or remove it. Click "Done" to save changes. Images are scaled so the longest edge is at most 2560 pixels; transparent images remain PNG, others are saved as JPEG. Multi-frame images are saved as still images.

The macOS database is at `~/Library/Application Support/NotchTodo/tasks.sqlite`; on iOS and iPadOS it is in the app's private Application Support/NotchTodo directory. To-dos and images are both stored in SQLite, and one save is one transaction. Removing the last reference to an image, or deleting a to-do, reclaims the space used by the corresponding images. To back up, copy `tasks.sqlite` after the app quits. The old `tasks.json` stays in place; this version reads to-dos from the new SQLite database.

## Cross-device sync

Sync is off by default. While it is off, Settings shows only the switch and a short status; the service picker and WebDAV form appear after you turn on "Sync To-Dos". Then choose iCloud (the default) or self-hosted WebDAV; select the same service on every device. The first time you enable it, local and service to-dos are merged. Switching services keeps sync on and restores that service's own progress; if WebDAV is not configured yet, fill in the form and test the connection before it starts syncing. Turning sync off keeps local data. Both services enforce the same per-item limits: at most 64 images, 16 MB each and 64 MB total, notes up to 2 MB, and a title up to 4 KB; an oversized to-do stays local and reports a sync error.

Note source, images, pins, completion state, deletions and manual order sync with the to-do. Preferences and focus timers stay on the device. While the app runs it syncs after changes and periodically checks for updates from other devices. You can also tap "Sync Now". Sync resumes after a to-do detail closes; concurrently edited notes keep a conflict copy. If a to-do file disappears from an existing `NotchTodo-v1/` folder, the app restores it from the local copy instead of deleting the to-do; delete to-dos in the app, not by removing server files.

### WebDAV

1. Enter the full WebDAV **directory** URL provided by the server, e.g. `https://nas.example.com:8443/dav/todos/`. You can also enter the port separately. Fill in the username and password as required by the server; services with two-factor authentication usually use an app-specific password. Use HTTPS to protect credentials and notes in transit. Plain HTTP is only appropriate on a trusted local network; with an empty username, anyone who knows the URL can read and change the to-dos.
2. Click "Test Connection". The app creates or reuses `NotchTodo-v1/` inside the given directory and uses temporary files to check the `DAV` header, listing, missing-file 404 behavior, writing, reading back, ETag rotation, conditional updates and deletion. The WebDAV service must support strong, changing ETags, `If-Match` and `If-None-Match`. If the folder was deleted later, the app recreates it and restores files from local copies.
3. After the test passes, click "Save Configuration", then turn on "Sync To-Dos". The password is stored in the current device's keychain. Configure each device separately; the connection test only touches temporary files.

Running `python3 scripts/test-webdav.py` on macOS starts a temporary Apache WebDAV service listening only on the loopback address and verifies real HTTP sync with two separate SQLite databases. The server and test directory are cleaned up afterwards. WebDAV uses ordinary app signing; on a real device run with `./scripts/run-ios-device.sh`.

`python3 scripts/test-webdav-cross.py` goes further and verifies both UIs: the script copies the current source to `build/webdav-cross/`, adds only a test probe, builds a macOS app and an iOS simulator app, points them at the same local WebDAV directory, and performs one add, edit and delete in each direction, then checks the peer's data, completion state and deletion state. Each action usually waits one sync polling cycle; the first run builds both targets and takes about 8 minutes. It shuts down the apps, uninstalls the QA builds and cleans the temporary directory; `--device` selects a simulator, and `--keep` keeps the build copy for investigation.

### iCloud

Sign test devices in to the same iCloud account. Switching a device's iCloud account pauses sync for that list; signing back in to the original account resumes it. `./scripts/test.sh` can simulate paging, concurrent writes and account switching locally, with no developer membership needed.

For real iCloud, configure your development team and a CloudKit container named `iCloud.<your-bundle-id>` in `.env` (see Identifiers and signing), then run a build script so `Config/Local.xcconfig` is refreshed. In the Xcode project's Build Settings, set `NOTCHTODO_CLOUD_ENTITLEMENTS` to `Config/NotchTodo.entitlements` (empty by default for free local testing), check that container for both apps in Signing & Capabilities, and sign both test devices in to the same iCloud account. A real device with a configured team can also build with `NOTCHTODO_ICLOUD=1 ./scripts/run-ios-device.sh`. The Live Activity extension keeps its original signing. The simulator uses local signing for keychain access and can test WebDAV directly. The development environment writes with the `TodoV1` record type and `payload` asset field on first write; before a public release, deploy the validated schema to Production in CloudKit Console.

## Structure

- `NotchTodo/Core/`: models, SQLite persistence, main-thread state management.
- `NotchTodo/Platform/`: Mac panel, screen positioning, menu bar and global hotkey.
- `NotchTodo/Views/`: shared list, editor, native preview and WebKit compatibility preview.
- `NotchTodo/Resources/Renderer/`: offline renderer, fonts and third-party licenses.
- `scripts/generate_project.py`: reproducibly generates the Xcode project with both targets and a shared scheme.
- `docs/github-research.md`: research on similar projects and the later iCloud plan (Chinese version in `docs/zh-CN/github-research.md`).

## Verification

```sh
./scripts/test.sh
```

Historical demo verification: macOS Debug and iOS Simulator Debug builds succeeded; the Mac app actually launched, verifying quick add, state toggle, Chinese edit saving and Markdown/formula preview; an iPhone simulator actually launched, confirming the list and formula preview layout. Persistence tests cover empty titles, add/edit, complete and pin, restore after restart, soft delete, corrupted-file protection, and failed writes not updating memory.

2026-11-18 native preview change: macOS Debug build, core tests and WebKit compatibility regression passed; on a real Mac, native Chinese text, inline/block formulas, task lists, tables and compatibility mode switching were checked. The current Xcode lacks the iOS 26.2 platform components, so this round's iOS build wasn't completed. End-to-end first-frame performance of the native and old implementations hasn't been quantitatively compared under identical conditions.

Not yet tested on a real iPad, multi-display hot-plug, all full-screen apps, or Intel Macs. There is no Apple Developer signing, notarization or App Store release.

## Third-party assets

Native preview: MarkdownView (MIT, pinned commit `bc8f5fb`), SwiftMath 1.7.3 (MIT), RichText 1.0.0 (MIT), Highlightr 2.3.0 (MIT), swift-markdown / swift-cmark 0.8.0. The dependency lock file is `NotchTodo.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved`; licenses ship with the Renderer resources.

Compatibility preview: KaTeX 0.16.22 (MIT), marked 15.0.12 (MIT), DOMPurify 3.4.18 (Apache-2.0 or MPL-2.0). The original licenses are kept with the assets and bundled into the app. The app does not copy source code from similar apps. The renderer restricts external resources, sanitizes generated HTML and disables KaTeX trust; dependency versions and security updates must be reviewed again before release.

Completion sound: `pop.mp3` is from Pixabay and used under the Pixabay Content License; it is not redistributed as a standalone asset.

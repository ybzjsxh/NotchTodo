# Changelog

English | [简体中文](CHANGELOG.zh-CN.md)

macOS, iOS and iPadOS share the same version number. See [version management](docs/versioning.md) for the rules.

## [0.20.1] - 2026-12-29

- macOS, iOS and iPadOS: long to-do titles in the list now scroll right-to-left on a single line instead of wrapping to two lines. Scrolling respects Reduce Motion and the app animation setting, while short titles stay static.

## [0.20.0] - 2026-12-29

- macOS adds optional due dates and repeat rules. Quick add recognizes natural-language dates and times (today/tomorrow, weekdays, `YYYY-MM-DD`, month/day, `9:30`, `3pm`, Chinese forms such as 明天, 下周三 and 下午六点) and repeat phrases (每天, 工作日, 每周一, 每月15号, every day, weekdays and similar), previews the parsed schedule above the input, and saves it with the to-do.
- The to-do editor adds a Due switch with a date and time picker and a Repeat menu (Never, Every Day, Weekdays, Weekly, Monthly). Rows show due and repeat badges, highlight overdue and today's items, and support both English and Simplified Chinese.
- A repeating to-do keeps one active occurrence at a time: checking it off marks that occurrence complete without immediately spawning a new row, and the next occurrence is created when its calendar day arrives at launch or from a one-minute timer while the app runs. Changing a completed occurrence to Never or another rule stops future occurrences. Due dates, repeat rules and series identifiers travel with the to-do payload, and non-finite due dates are rejected during validation.
- When no focus task is running, the closed notch now shows the next scheduled pending to-do with its time, title and a live countdown, falling back to the pending count when nothing is scheduled. A new Title Position setting places the collapsed title either to the right of the notch or centered below it. Long titles scroll right-to-left with a short pause at each end, respecting Reduce Motion and the app animation setting.
- macOS adds a local stdio MCP server launched with `NotchTodo --mcp`. It exposes `todo_list`, `todo_add`, `todo_complete`, `todo_update`, `todo_delete` and `todo_next` over the same SQLite database, and the running app reloads automatically after external writes.
- Docs and media: updated the README hero GIF to a MacBook demo — the camera zooms in on the notch, a native macOS pointer moves in, and the panel expands and holds.
- Tests: added coverage for quick-add schedule parsing, recurrence stepping and single-occurrence materialization, next-up selection and countdown, and the MCP handshake, tools and validation.

## [0.19.0] - 2026-12-29

- macOS: added app update checks. The app checks GitHub Releases shortly after launch and at most once a day by default, then prompts to download the DMG when a newer version is available; a version already prompted is not shown again automatically.
- macOS: Settings → About adds Check for Updates next to the version number and an Automatically Check for Updates switch (on by default). Inline status shows checking, up to date, available with a download action, or the failure reason.
- macOS: update checks compare semantic versions, skip draft and pre-release entries, and prefer the macOS DMG asset from the release.
- Docs: the English and Simplified Chinese READMEs and usage guides document the new update controls.
- Tests: added coverage for version comparison, GitHub release parsing, error mapping, and automatic check gating.

## [0.18.1] - 2026-12-28

- NotchTodo is now open source under the [MIT + No Capture License (MITNC-1.1)](LICENSE).
- macOS, iOS and iPadOS docs: rewrote `README.md` and `README.zh-CN.md` with new demo media — the notch hover-to-expand GIF, the full-window drag-to-reorder GIF, the scrolling Markdown / LaTeX / checklist preview GIF, the iOS/iPadOS Focus timer screenshot, and a Settings GIF that switches the accent color to recolor the To-Do Activity heatmap — added Atoll to the credits, and dropped the completion sound's source credit text.
- Docs: added English and Simplified Chinese usage, sync and building guides under `docs/` and `docs/zh-CN/`; the versioning guide now documents the GitHub Actions release flow.
- Release (macOS): added the `Release` GitHub Actions workflow (`.github/workflows/release.yml`). Pushing a `v*` tag builds `NotchTodo-X.Y.Z-macOS.dmg` with `./scripts/build-dmg.sh` on a macOS runner and creates a GitHub Release with the DMG attached and notes taken from this changelog.

## [0.18.0] - 2026-12-24

- macOS, iOS and iPadOS add Settings → App Icon with four choices: Checkmark (default), Checkbox, Medallion and Classic. Checkmark, Checkbox and Medallion use unified pill-shaped notch artwork on every device; Classic keeps the original rounded-square icon.
- The macOS picker sits under the appearance theme controls, and the iOS/iPadOS picker sits below Appearance. Selecting an icon marks it with a check badge; no help text or option names are shown under the tiles.
- On macOS, switching icons immediately updates the Dock and menu bar icons, and the menu bar mark drops the top notch. On iOS/iPadOS, switching uses the system alternate icon API: the iOS 26 simulator uses its alternate service to switch without the broken system alert, while devices and older systems show the system confirmation alert. A failed switch rolls back the selection and shows an error.

## [0.17.0] - 2026-12-22

- Focus sessions now accumulate settled time on each to-do on macOS, iOS and iPadOS. Switching tasks, completing, deleting or ending focus records the elapsed segment first, and older archives still load because the total is optional.
- The macOS notch, current task card, row menu and iOS/iPadOS Live Activity add an End Focus action with a dismissible summary of the recorded time; to-do rows and the editor show accumulated focus time.
- The closed notch title now reveals with an animation while expanded controls stay stable. The current task card and Live Activity shorten their focus buttons to Next and End, keep full accessibility labels, and wrap to two rows instead of truncating.
- Changing the accent color now refreshes value labels in settings pickers.
- macOS, iOS and iPadOS play the bundled pop sound when a to-do is checked off. Settings → Sound adds a "Play sound when completing a to-do" switch, on by default and restored by Restore Defaults.

## [0.16.2] - 2026-12-17

- Completed to-dos are now archived by completion time. The macOS notch panel shows the last 7 days (up to 30 items) with day sections and today/week totals, and its show-all row opens the full archive in the main window. The main window groups the archive by month, expanding the newest month first and every month while searching.
- Completed lists add bulk clearing for items older than a 30/90/365-day or forever retention window, or all completed items, with an eight-second undo. The retention setting only warns about expired items and never deletes them automatically.
- Cleared items now keep their image blobs through the eight-second undo window, and orphaned blobs are swept on launch, so undoing a clear still restores its images.
- iOS/iPadOS row swipe actions now recognize horizontal drags at the scroll-view level and follow the finger with velocity-aware settling, spring-back, full-swipe actions and a 60 pt open/close threshold. Dragging back from a revealed action closes it to rest and never flips to the opposite action in the same gesture; tapping a revealed row closes it instead of opening the editor; action colors and buttons stay attached to the row edge while reversing direction.
- macOS: horizontal swipes on a to-do row now reveal Pin or Delete instead of turning the page; only blank list space and the tab bar switch between To Do and Completed. Swiping back on a revealed Delete in the Completed list now closes it.

## [0.16.1] - 2026-12-05

- WebDAV sync no longer treats a missing remote file as a task deletion. If the `NotchTodo-v1/` folder disappears, the app recreates it and restores files from local copies, so a server-side cleanup cannot wipe the to-do list.
- iCloud and WebDAV now share the same per-item payload limits: 64 images, 16 MB per image and 64 MB total, notes up to 2 MB, a title up to 4 KB, and a 72 MB serialized payload. An oversized item is rejected with a clear error while other pending items still sync.
- WebDAV connection tests now require the `DAV` header, a 404 for missing paths, and an ETag that changes with the content; stale conditional writes must return 412. Proxy Basic/Digest challenges no longer receive the WebDAV password.
- WebDAV 401/403 responses stop retrying, other failures use exponential backoff, and HTTP or anonymous configurations show warnings. A saved password can now be removed from Keychain.
- Settings → Sync shows only the switch while sync is off; the service picker and WebDAV form appear after it is enabled. Changing services keeps sync on and restores that service's own progress.

## [0.16.0] - 2026-12-04

- The macOS notch now closes at menu bar height by default; Settings → General → Notch Interaction can switch it to the physical notch height. The closed surface no longer extends below the menu bar, and the header settles back to the camera housing as the panel opens.
- New macOS hover behavior, "Grow slightly before expanding": the closed notch grows by 8 pt when the pointer enters, then expands fully after the configured delay. The delay is adjustable from 0 to 1 second in 0.1-second steps, defaulting to 0.3 seconds. The grow hint is independent of "Expand on hover"; with the latter off, the notch still grows and waits for a click.
- Fixed the panel oscillating and failing to open when the pointer sits on the screen's top edge. AppKit rebuilds hover areas when the window resizes; the app now checks the actual pointer position and keeps a single pending delay task.
- Bundle identifiers for macOS, iOS and iPadOS now come from the local `.env`; the repository keeps placeholder bundle IDs, development team and CloudKit container. First builds need the local identifiers from the README.
- Docs: added research on Atoll's notch height and hover behavior, and updated the notch interaction notes in both READMEs.

## [0.15.0] - 2026-12-03

- The macOS and iOS/iPadOS to-do lists now switch between Pending and Completed with a full-page slide: the selected capsule under the tabs follows the current page, and the two lists slide in and out as adjacent pages instead of redrawing in place. Swipe horizontally on the tab bar or an empty area of the list to page; horizontal swipes on a to-do row still pin and delete. Paging follows the app's animation setting and the system Reduce Motion setting.
- Docs: README and docs now use a bilingual structure, with English as the default and Simplified Chinese in `README.zh-CN.md` and `docs/zh-CN/`.

## [0.14.0] - 2026-12-02

- macOS, iOS and iPadOS add custom hex accent colors: enter a 3- or 6-digit value in Appearance; the leading `#` is fixed and does not need to be typed or pasted. The swatch previews live while editing and applies to the to-do lists, notch panel, activity heat map, note previews and Live Activities.
- Custom colors are saved with settings and survive relaunch; preset names saved by older versions migrate to their color values.
- Both platforms resolve accent colors separately for light and dark themes: swatches, filled circles and selected backgrounds keep the user's original color, while text, icons and strokes use a darker or lighter version of the same hue that meets contrast requirements. In light mode, selected settings labels, completion checks, empty-state icons, focus timers and accent text in notes no longer fade into the background; the system Increase Contrast setting uses a stricter target.
- On iOS and iPadOS, the custom color row places the label and input on separate lines so the Apply button is no longer squeezed into a vertical stack.

## [0.13.1] - 2026-11-30

- The macOS settings pages now use a tab bar with icons: icon above, label below, with the selected tab in accent-colored text and background; the highlight slides to the target page instead of using a text-only segmented control.
- In macOS Settings → Appearance, "Use a simpler collapse animation" explains within the row why it is unavailable: when Reduce Motion is on, the system setting takes precedence; when "Smooth expand and collapse animation" is off, that switch must be enabled first.

## [0.13.0] - 2026-11-28

- macOS, iOS and iPadOS add optional cross-device sync. Choose iCloud or a self-hosted WebDAV server in Settings → Sync; select the same service on two devices and turn on "Sync to-dos". The first enable merges local and remote to-dos; note body, images, pin state, completion, deletion and manual order sync, and concurrently edited notes keep conflict copies.
- Self-hosted WebDAV can be tested before saving: the app creates or reuses `NotchTodo-v1/` in the target directory and verifies listing, writing, reading back, conditional updates and deletion. A green check means success, a red cross means failure, and changing the address or credentials requires another test. The password is stored in the current device's keychain.
- Turning sync off keeps local data; preferences and the focus timer remain local only.
- macOS Settings → About moves "Restore Default Settings" back above "Quit NotchTodo". The reset confirmation is now a regular button and accepts Return; the dialog explains that language, appearance and typography preferences reset while to-dos are kept.
- The macOS General page moves Activity to the top; both platforms move sync settings to the end of the preferences group and use caption styling for the group description.

## [0.12.2] - 2026-11-28

- macOS can hide the menu bar icon in Settings. When hidden, click the notch or press ⌘⇧Space to open the panel, or quit from the Settings window.

## [0.12.1] - 2026-11-27

- macOS keeps a single NotchTodo instance. Opening the same version and build activates the existing instance and shows the to-do window. Opening a different version or build waits for the current instance to quit normally, then launches the requested version.

## [0.12.0] - 2026-11-27

- macOS, iOS and iPadOS to-do details support images. Import several files at once or paste an image from the clipboard at the cursor. The editor shows Markdown image links, and both native and compatibility previews render images inline; click to view full size.
- macOS, iOS and iPadOS store to-dos and images in local `tasks.sqlite`. Image long edges are capped at 2560 pixels, and space is reclaimed when the last reference or the to-do is deleted. Upgrading from a `tasks.json`-only version leaves the old file in place and starts with an empty list.
- The iOS/iPadOS device run script can find a device by name or hardware UDID and verifies reachability when the connection state is abnormal.

## [0.11.0] - 2026-11-24

- macOS, iOS and iPadOS add note typography settings. Body, heading and code fonts can be chosen separately, size set from 10–32 pt, and defaults restored. Settings are stored locally and apply to the note editor, native preview and WebKit compatibility preview.
- macOS Settings adds a separate Typography page.
- On iOS/iPadOS, Settings puts Activity at the top, followed by General, Appearance, Note Typography, Live Activities and About.

## [0.10.1] - 2026-11-23

- Fixed Live Activity clipping on the iOS/iPadOS lock screen. Pending and completed counts merge into the title bar, cards show complete rows at the available height, and the focus timer and action buttons are kept first.

## [0.10.0] - 2026-11-21

- iOS/iPadOS to-do rows support horizontal swipes: swipe right to pin, left to delete; 48 pt commits the action, otherwise the row springs back. When an action is already revealed, swiping the other way first closes it, matching trackpad swipes on macOS.
- On spring-back and close, the row returns to its position and the action buttons give way and disappear instead of fading in place. The macOS timeline follows the same behavior.
- Fixed iOS horizontal swipes being treated as taps and opening details: a tap is judged by displacement, and only 10 pt or less counts; a release within 0.3 seconds of a swipe is ignored. macOS is unaffected.
- The macOS, iOS and iPadOS detail views move the preview options menu to the left of Edit so the two text buttons are no longer separated by icon-only controls.
- Added `./scripts/run-ios-device.sh` to build, install and relaunch on a connected iPhone or iPad with automatic signing.
- App identifiers are unified and the Live Activity extension follows. Bundle ID, development team and CloudKit container now come from the local `.env`; the repository keeps placeholders. On iOS, the first install after the identifier change is treated as a new app.

## [0.9.0] - 2026-11-21

- iOS/iPadOS add Live Activities: with pending to-dos, the lock screen and Dynamic Island show the count; with an active focus task, they also show the task and timer.
- Long-press the Dynamic Island to view and complete to-dos and to pause, resume or switch the focus task; top buttons open the add bar or completed list.
- The iOS to-do list adds a current task bar with title, elapsed time and complete, pause and switch actions; Live Activities can be turned off in Settings.
- The to-do completion button on macOS, iOS and iPadOS is now an accent-filled circle with a white check, and Markdown subtasks use square checkboxes, keeping both lists consistent.
- Added `./scripts/run-ios.sh` to build and run the iOS version in a simulator, reusing a running simulator and local dependency cache by default.

## [0.8.1] - 2026-11-20

- The to-do row drag handle on macOS, iOS and iPadOS moves to the far left, and the whole column from top to bottom can be dragged.
- The More button at the end of a to-do row uses the system default foreground color and follows light and dark appearance.

## [0.8.0] - 2026-11-20

- macOS Settings adds an Appearance page controlling the settings icon in the notch, window shadow, corner scaling and simplified collapse animation.
- Closed width for the notch or capsule and expanded panel width can be adjusted separately, limited by screen size, with one-click reset.
- Improved switching between General and Appearance: each page keeps its scroll position, and width sliders remain adjustable step by step.

## [0.7.0] - 2026-11-20

- macOS adds a task focus stopwatch. Choose Start Task from a to-do menu; when the notch is closed it shows the task title and elapsed time, and when expanded you can pause, resume, complete or switch to the next task.
- Elapsed time freezes while paused and restarts from zero when switching tasks. Relaunching restores the timer and pause state, and time that ran while the app was closed is included.

## [0.6.1] - 2026-11-20

- macOS, iOS and iPadOS now use native preview by default for Markdown subtasks, tables and formulas, making checklist notes open faster. Checking a subtask reuses the parsed document.
- Preview Options in the detail view can switch to WebKit / KaTeX for complex formulas.

## [0.6.0] - 2026-11-20

- macOS, iOS and iPadOS to-do details support checking Markdown subtasks directly. Checklists can mix with formulas and tables, and the main list shows completed and total counts, such as `2/5`.
- macOS can start a task from the row menu. The closed notch shows the current task title; when expanded you can pause, resume, complete or switch to the next task. The current task and pause state survive relaunch.
- The offline preview sanitizer DOMPurify is updated to 3.4.18.

## [0.5.1] - 2026-11-20

- The add-to-do bar is no longer focused by default. While typing it shows an accent border and background, and the filter bar and list dim slightly but remain usable. Clicking outside the bar or submitting clears focus; reopening the macOS notch panel also clears it.
- When dragging to reorder, valid drop targets in the same group show an accent insertion line.

## [0.5.0] - 2026-11-20

- macOS, iOS and iPadOS support English and Simplified Chinese, defaulting to English. Switch instantly in **Settings → General → Language**; the choice persists after quitting.
- The language setting applies to lists, the editor, settings, messages, and the macOS notch panel and menu bar. Newly loaded examples use the chosen language; existing to-dos keep their original text.

## [0.4.2] - 2026-11-19

- macOS adds a DMG installer that supports dragging NotchTodo into Applications. The package contains both Apple Silicon and Intel versions and requires macOS 14 or later.
- Added `scripts/build-dmg.sh` as a one-step build entry. Trial packages use ad hoc signing; the script also supports Developer ID signing and Apple notarization.

## [0.4.1] - 2026-11-19

- The app adopts a new icon built from the notch outline and a check mark, in light green and dark green variants.
- The macOS menu bar uses a monochrome version of the same shape and adjusts to the menu bar background. macOS 26 and later can follow the system icon appearance; macOS 14 and 15 use the default icon.
- iOS/iPadOS add light and dark icon assets. Both icons were rendered and checked; this machine lacks the iOS 26.2 platform component, so a full iOS build was not completed.

## [0.4.0] - 2026-11-19

- The macOS and iOS/iPadOS Settings pages add a To-do Activity heat map. It shows to-dos created in the last 12 weeks by local date; completed items count and deleted items are removed.
- On macOS, hover over or click a day for the date and count; on iOS/iPadOS, tap. The heat map follows the accent color.

## [0.3.0] - 2026-11-19

- The macOS notch panel and main window support two-finger swipes on to-dos. Swipe left for red Delete, right for blue Pin or Unpin. Once a button is revealed, swiping back returns the row.
- macOS and iOS/iPadOS show the to-do title and a confirmation before deleting.
- The macOS row action menu shows only a three-dot icon.

## [0.2.0] - 2026-11-19

- macOS notch panel, main window and iOS/iPadOS lists add drag reordering. Dragging the handle at the row end moves a translucent card, and the order is saved on release.
- Pinned and regular items sort separately. Search reorders matches while hidden items keep their positions.
- The to-do archive is upgraded to v2. The upgrade preserves the old list order and writes the new format on first save. To downgrade to 0.1.2, back up `tasks.json` before upgrading and use that backup.

## [0.1.2] - 2026-11-19

- The gear entry in the macOS main window now reuses the notch panel's separate Settings window with consistent size, title bar and close behavior; iOS continues to use a settings sheet.
- The Edit button in macOS, iOS and iPadOS to-do details now uses a square pencil icon.
- macOS build, package validation, core tests and WebKit preview tests pass. This machine's Xcode lacks the iOS 26.2 platform component, so the iOS simulator build was not completed.

## [0.1.1] - 2026-11-18

- Details use MarkdownView + SwiftMath native rendering by default, with a Compatibility Preview (complex formulas) entry.
- Native preview caches the current parse and pauses updates while editing; remote images and link navigation remain disabled.
- Pins native library commits and transitive dependency versions; the project generator keeps the package configuration, and Debug uses the current architecture.
- 2026-11-18: Mac build and native/compatibility preview checks on device pass; this Xcode lacks the iOS 26.2 platform, so this round's iOS build was not completed.

- Improved detail preview: the first frame applies the theme, the web background follows the native container, and content appears after body and formula fonts are ready.
- Switching between edit and preview keeps the WebView and pauses rendering during editing; stale asynchronous results are kept from appearing early.
- Added preview failure messages and WebKit regression tests (`zsh scripts/test-preview.sh`, requires a macOS graphical session).
- Verification: macOS/iOS simulator builds, core tests and WebKit regression tests pass; launched the new macOS build and checked notch and main-window details, edit/preview switching, light backgrounds and Markdown/formula rendering.

## [0.1.0] - 2026-11-17

### Shared features

- New Settings interface with five accent colors: Leaf, Ocean, Iris, Rose and Amber.
- Follow System, Light and Dark modes; lists, editor and Markdown/LaTeX previews update with appearance.
- Settings apply immediately and persist locally; Restore Defaults and version information are available.
- Keeps the original dark, leaf-green look; both platforms share version 0.1.0, build 3.

### macOS

- Settings entry from the notch gear button, the menu bar Settings… item and the main window.
- Hover-to-expand switch, 260/500/800 ms collapse delay and smooth animation switch.
- The top of the notch stays black while expanded content supports light mode; respects Reduce Motion.
- Keeps the user's earlier adjustments to fonts, button hit areas and click-to-pin behavior.

### Verification

- macOS/iOS simulator targets build.
- Verified accent and light/dark switching on a Mac; settings persistence, restore defaults and invalid-value fallback tests pass.

## [0.0.2] - 2026-11-16

### macOS

- Notch expand/collapse uses a continuous transition without bounce; reversing keeps the current position and velocity.
- Content fades in and out with a fixed text layout, avoiding line-wrap jitter during animation.
- Waits 260 ms after the pointer leaves before collapsing; keeps the draft and scroll position.
- Respects the system Reduce Motion setting.

### Shared project

- Manages both platforms' version `0.0.2` and build `2` from a single xcconfig.
- Adds the version bump tool, versioned packaging scripts, changelog and Git release rules.

### iOS / iPadOS

- Aligned with this unified release; functionality matches 0.0.1.

## [0.0.1] - 2026-11-16

Initial demo. This entry is reconstructed from the first delivery; no Git commit or tag was created at the time. The earlier in-project `0.1.0` was an informal placeholder, and the first delivery is now named `0.0.1`.

- Swift to-do list and editor across platforms.
- macOS notch panel, menu bar entry, global shortcut and standalone task window.
- Add, edit, complete, pin, delete, search and local persistence.
- Bundled offline Markdown / KaTeX preview.
- macOS run checks, iPhone simulator checks and persistence tests.
- iCloud sync left for a later version.

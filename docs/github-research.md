# NotchTodo: Research on Similar GitHub Projects

> This document records the state of research before coding. For current demo features and how to run them, see README.md in the repository.

Research date: 2026-11-16. Scope: public READMEs, Package.swift, licenses, and partial source; these apps were not installed or run. The following separates verified facts from design recommendations for this project, and does not treat projects' self-reported performance or release status as measured results.

## Directly comparable projects

| Project | Verified capabilities | Gaps vs. this project | What to borrow | License |
| --- | --- | --- | --- | --- |
| [TodoNotch](https://github.com/IsomerX/TodoNotch) | macOS notch to-do; hotkey invocation; natural-language date parsing; saved through Apple Reminders and synced to iPhone | iPhone sync relies on system Reminders; no independent iOS client or Markdown/formula editing described | Quick capture, keyboard path, Reminders mapping | MIT |
| [DailyNotch](https://github.com/lucianodiisouza/daily-notch-tracker) | SwiftUI + AppKit; hover task panel, focus timer, separate task window, multiple displays, capsule on notch-less screens; local JSON storage | Current docs describe local storage; no own iOS client or formula rendering described | Separation of panel and full task window, display fallback, state-driven window sizing | MIT |
| [Boring Notch](https://github.com/TheBoredTeam/boring.notch) | macOS notch enhancement; media, calendar, files and more; continuous releases and many interaction issue reports | Different focus; as a cross-platform to-do base it would bring a large unrelated scope | Notch expansion, settings items and a list of real-world issues | GPL-3.0 |
| [ILoveNotch](https://github.com/niyamvora/ILoveNotch) | SwiftUI notch utility; includes Reminders, notes and timer modules | Could not verify it provides the multi-platform Markdown/formula task experience we need | Module organization, on-demand update approach | MIT |

These repositories cover parts of "notch to-do" or "notch utility"; within the scope reviewed, no existing project was confirmed to fully cover macOS notch editing, an independent iOS client, Markdown, LaTeX and its own iCloud data model.

## Source verification

DailyNotch tree snapshot: `d1353534de341a649535f63bb61e0c6d925c4565`.
Read [NotchWindowController.swift](https://github.com/lucianodiisouza/daily-notch-tracker/blob/d1353534de341a649535f63bb61e0c6d925c4565/DailyNotch/App/NotchWindowController.swift):

- Uses NSPanel and NSHostingView to host SwiftUI.
- borderless + nonactivatingPanel, canBecomeKey true, canBecomeMain false.
- collectionBehavior includes canJoinAllSpaces, fullScreenAuxiliary, stationary, ignoresCycle.
- Positioned top-center based on the current screen frame; size and coordinates are rounded to avoid subpixel edge changes.
- Overrides constrainFrameRect to allow the panel into the menu bar height area.

These are implementation clues, not verified behavior across all full-screen apps, input methods and multi-display combinations. The first round must test Chinese input, focus switching, display hot-plug and different Spaces in practice.

TodoNotch tree snapshot: `0683301aa52e981f58917bfe8eb238058e51efe5`. The directory confirms separate NotchGeometry, NotchPanel, ReminderStoring and ReminderStore modules, with geometry and storage mapping tests; its details are not inferred where this round's window source request failed.

## Markdown and LaTeX

### First choice for verification: Textual

[Repository](https://github.com/gonzalezreal/textual) · [Platform statement](https://github.com/gonzalezreal/textual/blob/main/Package.swift) · [License](https://github.com/gonzalezreal/textual/blob/main/LICENSE)

Verified: MIT; Swift tools 6.0; current main minimum macOS 15 / iOS 18; provides InlineText, StructuredText and a `.math` syntax extension, supports inline and block math expressions, depends on SwiftUIMath. It is a rendering component; editing still has to be provided by the app.

Recommendation: first edit source text with a SwiftUI TextEditor and preview with Textual. Validate with mixed Chinese, matrices, fractions, long formulas, code fences and tables, then pin a specific release/commit. Do not equate "math expression support" with full LaTeX document compilation.

### Not a default for a new project: MarkdownUI

The [repository](https://github.com/gonzalezreal/swift-markdown-ui) states it is in maintenance mode; new development moved to Textual. The [maintainer discussion](https://github.com/gonzalezreal/swift-markdown-ui/discussions/208) points to Textual's formula feature. Don't carry over the assumption that "MarkdownUI itself supports math formulas".

### Later editor candidate: SwiftMarkdownEngine

[Repository](https://github.com/nodes-app/swift-markdown-engine): Apache-2.0; native AppKit / TextKit 2; has live styling, LaTeX, code and task checkboxes. Good for researching a deep macOS editing experience, but not directly usable as a shared iOS editor.

### Compatibility fallback: offline WebKit rendering

If a deployment target below macOS 15 / iOS 18 is needed, evaluate WKWebView + a Markdown parser + KaTeX. The current workspace only downloaded candidate assets and licenses: KaTeX 0.16.22, marked 15.0.12, DOMPurify 3.2.6; they are not integrated into the app, and no dependency security audit has been done. Verify maintained versions before choosing. Once native rendering is validated, these fallback assets can be removed.

## iCloud path

The user has chosen to adopt iCloud later.

TodoNotch's path is EventKit → Apple Reminders → the user's iCloud Reminders; that reuses system task data. Our Markdown source, formulas, ordering and future attachments need independent fields, so we recommend our own model + CloudKit private database, leaving Reminders integration as an optional feature.

[Apple's CKSyncEngine sample](https://github.com/apple/sample-cloudkit-sync-engine) (MIT) demonstrates local persistence, saving sync state, fetch/send, deletion, conflict merging and sync testing. [SyncedDatabase.swift](https://github.com/apple/sample-cloudkit-sync-engine/blob/main/SyncEngine/SyncedDatabase.swift) can serve as a reference for the sync layer; the sample's simplified error recovery, account switching and deletion policies should not be inherited as-is.

Keep stable IDs, version information, pending upload operations and deletion semantics in the implementation. Concurrent Markdown edits must not be overwritten purely by device time: at minimum keep a conflict copy. Isolate account data when signing out of or switching iCloud accounts, and keep a recovery path for unsynced changes. Real integration needs a developer team, a CloudKit container and device/Mac testing.

## Recommended product and technical boundaries

- macOS: SwiftUI + AppKit; collapsed state shows task count/current task; hover expands briefly; click or hotkey enters a pinned, editable state; editing doesn't collapse on mouse-out; Esc returns.
- The panel supports adding, checking and short note editing; long Markdown/formulas can move to a separate window. Both share the data layer.
- Screen geometry based on NSScreen.safeAreaInsets / auxiliaryTopLeftArea / auxiliaryTopRightArea; notch-less displays fall back to a top capsule.
- iOS/iPadOS: independent SwiftUI list and edit detail. Share models and rendering components; keep window management on macOS only.
- The current recommended baseline is macOS 15 / iOS 18 so Textual can be validated; that version range is a technical recommendation, not a user-confirmed constraint.
- Create a separate project; prefer TodoNotch / DailyNotch for interaction and layering. For Boring Notch, study behavior only at first; any source code brought in must record its origin and check the specific license requirements.

## Next iterations and acceptance

1. Technical validation: a notch panel that accepts Chinese input + identical Markdown/formula samples on both platforms. Test focus, Esc, multiple displays and full-screen Spaces; measure rendering and idle resource usage.
2. Local MVP: add, edit, complete, delete, search, restore after restart; save failures are visible and don't lose source text; provide a full editing window.
3. iCloud: bidirectional add/edit/delete between Mac/iPhone on the same account; offline then back online; conflict copies; deletions don't resurrect; account-switch isolation.
4. Experience polish: customizable hotkeys, launch at login, ordering, accessibility, light/dark, import/export; add reminders and focus timer as actually needed.

This round's delivery is the research and technology-selection basis; there is no runnable Swift app yet. No source code from similar apps was copied directly into the project.

## WebDAV configuration and connection verification (2026-11-28)

| Project | Existing implementation | NotchTodo's choice |
| --- | --- | --- |
| [Joplin sync settings](https://github.com/laurent22/joplin/blob/dev/packages/lib/models/settings/builtInMetadata.ts) | WebDAV sync target configured by URL, username and password; password marked as a secure setting. | Switch between iCloud and WebDAV in the sync service picker. Keep the protocol and path in the URL, support embedded or separate port, and store credentials in the system keychain keyed by service address and username. |
| [Zotero settings docs](https://github.com/zotero/zotero-docs/blob/main/content/preferences/sync.md) | Uses a dedicated subdirectory under a user-provided URL and offers a Verify Server button. | Use `NotchTodo-v1/` under the chosen directory, and let "Test Connection" report the actual result from this device to the server. |
| [Zotero WebDAV](https://github.com/zotero/zotero/blob/main/chrome/content/zotero/xpcom/storage/webdav.js) | Metadata syncs through the Zotero API; WebDAV only stores personal-library attachments as `<key>.zip` plus `<key>.prop` (mtime + MD5). File sync does not use ETags; connection checks OPTIONS `DAV`, PROPFIND, and a missing file returning 404. | Keep the explicit tombstone model, never treat a missing server file as a task deletion, recreate a missing folder from local copies, and verify `DAV`, missing-file 404 behavior, and ETag rotation before saving. Zotero clients are AGPL-3.0; this review only reuses design ideas. |
| [Remotely Save WebDAV implementation](https://github.com/remotely-save/remotely-save/blob/master/src/fsWebdav.ts) | Supports self-hosted addresses and authentication; checks the sync directory, then tests file operations. | Use temporary files to test read, write, delete and conditional requests. The server must reject writes of stale versions so two devices can't overwrite each other's unmerged changes. |

## Atoll notch height and hover behaviour (2026-12-04)

Reviewed [Ebullioscopic/Atoll](https://github.com/Ebullioscopic/Atoll) at `cc0477f` (GPL-3.0; the README credits Boring Notch as its foundation). Only behaviour and geometry were studied; no source was copied.

- Closed height: `getClosedNotchSize` in `DynamicIsland/sizing/matters.swift`. `notchHeightMode` stores `matchRealNotchSize` (default), `matchMenuBar`, or `custom` (15–45 pt). Menu-bar mode uses `screen.frame.maxY - screen.visibleFrame.maxY`; real-notch mode uses `screen.safeAreaInsets.top`. On the test machine these are 38 pt and 32 pt.
- Hover sequence: `handleHover` in `DynamicIsland/ContentView.swift` sets `isHovering` immediately and animates with `.bouncy`; after `minimumHoverDuration` (`Defaults.Keys.minimumHoverDuration`, default 0.3 s, slider 0–1 s in 0.1 steps) it calls `open()` if the pointer is still inside. While `isHovering`, the closed surface adds 8 pt to both width and height, then the addition fades as the open size takes over.
- `openNotchOnHover` (default on) controls whether hover opens the full panel. The Settings switch "Open the full notch when hovered" maps to `openFullNotchFromHidden` and only applies to the hide-until-hover mode on non-notch displays; it is not the reveal toggle.
- Adopted in NotchTodo: a closed-height picker defaulting to the menu bar, an 8 pt hover reveal, a 0.3 s default delay with a 0–1 s slider, and independent toggles. NotchTodo also shows the reveal when hover expansion is off, so the closed notch still gives feedback before a click.


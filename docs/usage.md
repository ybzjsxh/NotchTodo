# Usage

## The notch panel

- Hovering over the notch area expands the panel smoothly; after the pointer leaves, it waits 260 ms and then collapses smoothly. Moving back mid-way reverses continuously; content fades in and out while input and scroll position are preserved. Click to pin, then edit; moving the pointer away won't collapse it. When Reduce Motion is enabled, states switch instantly.
- `⌘⇧Space` expands or collapses the notch panel. The menu bar icon shows by default and can be hidden in Settings → General. Once hidden, quit the app from the settings window.
- Click the add bar at the top to start typing; press Return to add. The input bar highlights when focused, and filters and the list remain clickable. Click the circle on a to-do row to mark it complete, or click the title to open details.
- Hold the drag handle column at the far left of a to-do row to move the card. Valid drop targets within the same group show an insertion line; release to save the order. While searching, only matching items are reordered.
- Toggle edit/preview at the top right of the detail; click "Done" to save the title, notes and completion state.
- Add subtasks in notes with `- [ ] Redraw diagram 2`, mixed with tables and formulas. In preview you can check or uncheck them directly; after saving, the main list shows checked/total, e.g. `2/5`.
- Choose "Start Task" from a macOS to-do row's menu to start counting up. While the notch is collapsed it shows the current task and elapsed time; expand to pause, resume, complete, switch to the next item or end focus. Elapsed time freezes while paused, and switching tasks starts from zero. Completing, switching or ending records the elapsed time on the to-do; the completed list shows the accumulated focus time. Reopening the app restores the current timer; a timer still running at quit counts the time spent away.
- Inline formulas use `$E=mc^2$`; display formulas are wrapped in `$$`. Headings, lists, code and tables are supported. LaTeX here means mathematical expressions, not full TeX document compilation. The default native engine and KaTeX differ in command coverage; switch to the bundled WebKit / KaTeX compatibility preview under Preview Options for complex formulas. The preview disables external image requests and link navigation. Editing uses a source/preview toggle.
- The three-dot menu at the end of a row pins or deletes. On a Mac trackpad, swipe left with two fingers to reveal the red "Delete", or swipe right to reveal the blue "Pin" / "Unpin". Swiping back hides the current button.
- After clicking "Delete" in the list, confirm the to-do title before deleting. There is no trash restore UI; the data layer keeps the deletion marker.
- The expand button at the top right of the panel, or "Open To-Do Window" in the menu bar, provides search and wide-screen editing.
- "To Do" and "Completed" switch as full pages: the selected capsule follows the page, and the two lists animate in from adjacent edges. Swipe the tab bar or the empty list area to change pages; row swipes still pin and delete.
- `Esc` or the collapse button folds the panel; quit via the menu bar NotchTodo icon → Quit NotchTodo.
- On a display with a notch the panel prefers that screen; displays without a notch use a top capsule.

## Completed to-dos

- Completed to-dos are archived by completion time. The macOS notch panel shows the last 7 days (at most 30 items), grouped by day with today and this-week counts; "View All" opens the full archive in the main window. The main window groups by month, expanding the newest month by default and all months while searching.
- The Completed page can clear items older than a retention window of 30/90/365 days, or clear all completed items, with an 8-second undo. The retention setting only suggests old items for cleanup and never deletes automatically.

## Notes and images

To-do details support batch image insertion from files; images and text appear together in the note body. While editing you can paste a clipboard image at the cursor, and the app inserts a Markdown image link. Move an image line to reposition it; click an image to view it larger or remove it. Click "Done" to save changes. Images are scaled so the longest edge is at most 2560 pixels; transparent images remain PNG, others are saved as JPEG. Multi-frame images are saved as still images.

## Storage and backup

The macOS database is at `~/Library/Application Support/NotchTodo/tasks.sqlite`; on iOS and iPadOS it is in the app's private Application Support/NotchTodo directory. To-dos and images are both stored in SQLite, and one save is one transaction. Removing the last reference to an image, or deleting a to-do, reclaims the space used by the corresponding images. To back up, copy `tasks.sqlite` after the app quits. The old `tasks.json` stays in place; this version reads to-dos from the new SQLite database.

## Settings

Click the gear button in the Mac notch panel or full window, or "Settings…" in the menu bar; on iOS/iPadOS use the gear at the top right of the list. Mac also supports `⌘,`.

- The UI is in English by default; switch to Simplified Chinese in **Settings → General → Language**. Changes apply immediately and persist across launches.
- To-do activity: shows the number of to-dos over the last 12 weeks by creation date. Hover or click a day cell on Mac; tap on iOS/iPadOS.
- Accent color: leaf green, ocean blue, iris purple, rose pink, warm orange, or a custom hex color (3 or 6 digits, with a live preview).
- Appearance: follow system, light, dark. Dark by default; the top of the notch is always black, while the content area and note preview follow the mode.
- Note typography: body, heading and code fonts can be chosen separately, font sizes run from 10 to 32 pt, and defaults can be restored. Applies to the editor, native preview and WebKit compatibility preview.
- Sound: "Play sound when completing a to-do" (on by default) can be turned off under Settings → Sound.
- Mac notch: closed height matches the menu bar or the physical notch; hover can grow the closed notch slightly and then expand it after a 0.1–1.0 s delay; hover-to-expand toggle, collapse delay after leaving (260/500/800 ms), smooth animation toggle.
- Mac Settings → Appearance adjusts the notch gear, window shadow, corner scaling, collapse animation, and collapsed and expanded widths.
- Mac Settings → About: **Check for Updates** sits next to the version number and compares the app with the latest GitHub Release. Automatic checks are on by default, run shortly after launch and at most once a day, and prompt you to download the DMG when a newer version is available; the switch turns them off while manual checks stay available.
- Settings apply immediately and are saved to the current device's UserDefaults; restoring defaults doesn't affect to-dos.
- Settings are not synced across devices.

## App icon

The default icon is a pill-shaped notch with a checkmark on a light green background. Settings → App Icon offers four options on macOS, iOS and iPadOS: Checkmark, Checkbox, Medallion and Classic. The first three use the shared pill-shaped notch artwork; Classic keeps the original rounded-square icon. The selected option is marked with a check badge, and the macOS menu bar icon switches to the matching monochrome variant.

- On macOS 26 and later, set the icon and widget style to "Dark" in System Settings → Appearance and choose "Auto", so the app icon follows the system appearance. macOS 14 and 15 use each option's light artwork.
- Changing the icon in Settings applies to the macOS Dock or the iOS/iPadOS Home Screen, and the choice is saved on the current device.

## iPhone and iPad

The iOS / iPadOS app shares the list, editor and previews with the Mac app.

- Swipe a to-do row right to pin it or left to delete it; swipe back to close the revealed action.
- With unfinished to-dos, backgrounding the app shows the count on the Dynamic Island of supported iPhone models. With a focus task running, the Dynamic Island and Lock Screen show the current task and elapsed time; long-press the Dynamic Island to view to-dos, check them off, and pause, resume, switch or end the focus task. To start focus, choose "Start Task" from the to-do row's "More" menu first. The Live Activity also appears on the Lock Screen and can be disabled in the app settings.
- On iOS / iPadOS the gear at the top right of the list opens Settings; sections run: To-Do Activity, General, Appearance, Typography, Live Activity, About.

## Keyboard and gestures (Mac)

- `⌘⇧Space`: expand or collapse the notch panel.
- `⌘,`: open Settings.
- `Esc`: fold the panel.
- Swipe left / right on a to-do row: delete / pin.
- Drag the leftmost handle column: reorder within a group.
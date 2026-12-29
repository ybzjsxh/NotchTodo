import Foundation
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

@main struct CoreChecks {
    @MainActor static func main() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appendingPathComponent("tasks.sqlite")
        try checkOrdering(at: root.appendingPathComponent("order.sqlite"))
        try checkCompletions(at: root.appendingPathComponent("completions.sqlite"))
        try checkCurrentTask(at: root.appendingPathComponent("focus.sqlite"))
        try checkImages(at: root.appendingPathComponent("images.sqlite"))
        try checkClearedImageReclamation(at: root.appendingPathComponent("cleared-images.sqlite"))
        try checkSchedule(at: root.appendingPathComponent("schedule.sqlite"))
        try checkMCP(at: root.appendingPathComponent("mcp.sqlite"))
        try await checkCloudSync(in: root)
        try await checkWebDAV(in: root)
        checkActivity()
        checkAccentContrast()
        try checkCompletionSounds(in: root)
        try await checkUpdates(at: root.appendingPathComponent("updates"))
        checkLocalization(at: root.appendingPathComponent("examples.sqlite"))
        let store = TodoStore(url: url)
        precondition(store.archive.cloudEnabled != true)
        precondition(store.archive.provider == .iCloud)
        // Selecting another service must not silently turn the switch off; the settings
        // picker is disabled while off, so that would leave the user unable to continue.
        let switching = TodoStore(url: root.appendingPathComponent("sync-switch.sqlite"))
        switching.setCloudEnabled(true)
        precondition(switching.configureSync(provider: .webDAV, endpoint: nil))
        precondition(switching.archive.cloudEnabled == true)
        precondition(switching.archive.provider == .webDAV)
        switching.setCloudEnabled(false)
        precondition(store.add(title: " \n ") == nil)
        let id = store.add(title: "  中文待办  ", notes: #"$E=mc^2$ **重点**"#)!
        precondition(store.active[0].title == "中文待办")
        var item = store.active[0]
        item.notes += "\n编辑保存"
        store.update(item)
        store.toggle(store.active[0])
        store.pin(store.active[0])
        let reloaded = TodoStore(url: url)
        precondition(reloaded.active[0].id == id && reloaded.active[0].isCompleted && reloaded.active[0].isPinned)
        precondition(reloaded.active[0].notes.contains("编辑保存"))
        reloaded.delete(reloaded.active[0])
        precondition(TodoStore(url: url).active.isEmpty)
        let archived = try TodoRepository(url: url).load().archive
        precondition(archived.items[0].deletedAt != nil)
        try Data("broken file".utf8).write(to: url)
        let corrupted = TodoStore(url: url)
        precondition(corrupted.error != nil)
        precondition(corrupted.add(title: "must not overwrite") == nil)
        let preserved = try String(contentsOf: url, encoding: .utf8)
        precondition(preserved == "broken file")
        let forbidden = TodoStore(url: root.appendingPathComponent("tasks.sqlite/child.sqlite"))
        precondition(forbidden.add(title: "cannot persist") == nil)
        precondition(forbidden.active.isEmpty && forbidden.error != nil)
        let suite = "NotchTodoTests." + UUID().uuidString
        let preferences = UserDefaults(suiteName: suite)!
        defer { preferences.removePersistentDomain(forName: suite) }
        let settings = AppSettings(defaults: preferences)
        precondition(settings.language == .english)
        precondition(settings.appearance == .dark && settings.accent == .leaf)
        precondition(settings.appIcon == .checkmark)
        precondition(AppIconChoice.allCases.first == .checkmark)
        precondition(AppIconChoice.checkbox.menuBarImageName == "NotchStatus-Checkbox")
        precondition(AppIconChoice.checkmark.menuBarImageName == "NotchStatus-Checkmark")
        precondition(AppIconChoice.medallion.menuBarImageName == "NotchStatus-Medallion")
        precondition(AppIconChoice.classic.menuBarImageName == "NotchStatus")
        precondition(AppIconChoice.checkmark.resourceName == "AppIcon-Checkmark")
        precondition(AppIconChoice.checkbox.resourceName == "AppIcon-Checkbox")
        precondition(AppIconChoice.medallion.resourceName == "AppIcon-Medallion")
        precondition(AppIconChoice.classic.resourceName == "AppIcon-Classic")
        precondition(Set(AppIconChoice.allCases.map(\.resourceName)).count == AppIconChoice.allCases.count)
        precondition(AppIconChoice.checkmark.alternateIconName == nil)
        precondition(AppIconChoice.checkbox.alternateIconName == "AppIcon-E")
        precondition(AppIconChoice.medallion.alternateIconName == "AppIcon-C")
        precondition(AppIconChoice.classic.alternateIconName == "AppIcon-Classic")
        precondition(settings.noteTypography == NoteTypography())
        precondition(settings.completionRetention == .quarter)
        precondition(settings.completionSoundEnabled && settings.completionSound == .defaultSound)
        settings.language = .simplifiedChinese
        settings.appearance = .light
        settings.accent = .purple
        settings.appIcon = .medallion
        settings.hoverEnabled = false
        settings.collapseDelay = 800
        settings.animationsEnabled = false
        settings.completionRetention = .year
        settings.completionSoundEnabled = false
        settings.completionSound = .custom(fileName: "chime.m4a")
        settings.autoUpdateCheckEnabled = false
        settings.noteTypography.body = .pingFang
        settings.noteTypography.heading = .georgia
        settings.noteTypography.code = .menlo
        settings.noteTypography.pointSize = 22
        let restored = AppSettings(defaults: preferences)
        precondition(restored.language == .simplifiedChinese)
        precondition(restored.appearance == .light && restored.accent == .purple)
        precondition(restored.appIcon == .medallion)
        precondition(preferences.string(forKey: "appIcon") == "medallion")
        precondition(!restored.hoverEnabled && restored.collapseDelay == 800 && !restored.animationsEnabled)
        precondition(restored.completionRetention == .year)
        precondition(!restored.completionSoundEnabled && restored.completionSound == .custom(fileName: "chime.m4a"))
        precondition(!restored.autoUpdateCheckEnabled)
        precondition(restored.noteTypography == settings.noteTypography)
        restored.reset()
        let reset = AppSettings(defaults: preferences)
        precondition(reset.hoverEnabled && reset.language == .english)
        precondition(reset.appIcon == .checkmark)
        precondition(reset.noteTypography == NoteTypography())
        precondition(reset.completionRetention == .quarter)
        precondition(reset.completionSoundEnabled && reset.completionSound == .defaultSound)
        precondition(reset.autoUpdateCheckEnabled)
        precondition(AccentTheme.normalized(" #f0a ") == "#FF00AA")
        precondition(AccentTheme.normalized("4DA3FF") == "#4DA3FF")
        precondition(AccentTheme.normalized("gggggg") == nil)
        let customAccent = AccentTheme(rawValue: "4da3ff")!
        precondition(!customAccent.isPreset && customAccent.hex == "#4DA3FF")
        settings.accent = customAccent
        precondition(AppSettings(defaults: preferences).accent == customAccent)
        // Preset names written by earlier builds still resolve to their colors.
        preferences.set("purple", forKey: "accent")
        precondition(AppSettings(defaults: preferences).accent == AccentTheme.purple)
        print("PASS: custom hex accent validation and legacy preset migration")
        // Selections saved under the temporary option names resolve and migrate.
        preferences.set("optionE", forKey: "appIcon")
        let legacyIcon = AppSettings(defaults: preferences)
        precondition(legacyIcon.appIcon == .checkbox)
        precondition(preferences.string(forKey: "appIcon") == "checkbox")
        print("PASS: legacy option icon names migrate to formal choices")
        preferences.set("invalid", forKey: "language")
        preferences.set("invalid", forKey: "appearance")
        preferences.set("invalid", forKey: "appIcon")
        preferences.set(-1, forKey: "collapseDelay")
        preferences.set("invalid", forKey: "completionRetention")
        preferences.set("garbage", forKey: "completionSound")
        preferences.set(["body": "unknown", "heading": NoteFont.georgia.rawValue, "pointSize": 1000],
                        forKey: "noteTypography")
        let invalid = AppSettings(defaults: preferences)
        precondition(invalid.appearance == .dark && invalid.collapseDelay == 260 && invalid.language == .english)
        precondition(invalid.appIcon == .checkmark)
        precondition(invalid.noteTypography.body == .automatic && invalid.noteTypography.heading == .georgia)
        precondition(invalid.noteTypography.pointSize == NoteTypography.defaultPointSize)
        precondition(invalid.completionRetention == .quarter)
        precondition(invalid.completionSoundEnabled && invalid.completionSound == .defaultSound)
        print("PASS: settings persistence, defaults, reset and invalid-value fallback")
        checkNotchAppearance(defaults: preferences)
        print("PASS: validation, CRUD, Unicode/Markdown round trip, restart persistence, soft deletion, corrupt-file protection, failed-write rollback")
    }

    static func checkNotchAppearance(defaults: UserDefaults) {
        let settings = AppSettings(defaults: defaults)
        settings.showsNotchSettings = false
        settings.notchShadowEnabled = true
        settings.scalesNotchCorners = true
        settings.usesSimpleNotchClose = true
        settings.showsMenuBarIcon = false
        settings.hoverRevealEnabled = false
        settings.hoverOpenDelay = 0.8
        settings.notchClosedHeightMode = .matchRealNotch
        settings.notchTitlePosition = .below
        settings.notchWidths.collapsed = 350
        settings.notchWidths.expanded = 800

        let restored = AppSettings(defaults: defaults)
        precondition(!restored.showsNotchSettings)
        precondition(restored.notchShadowEnabled && restored.scalesNotchCorners && restored.usesSimpleNotchClose)
        precondition(!restored.showsMenuBarIcon)
        precondition(!restored.hoverRevealEnabled && restored.hoverOpenDelay == 0.8)
        precondition(restored.notchClosedHeightMode == .matchRealNotch)
        precondition(restored.notchTitlePosition == .below)

        let physical = NotchWidthLimits(physicalCutout: 174.5, displayWidth: 1440)
        let capsule = NotchWidthLimits(physicalCutout: nil, displayWidth: 640)
        precondition(physical.collapsedWidth(for: restored.notchWidths) == 255)
        precondition(physical.expandedWidth(for: restored.notchWidths) == 800)
        precondition(capsule.collapsedWidth(for: restored.notchWidths) == 350)
        precondition(capsule.expandedWidth(for: restored.notchWidths) == 592)

        restored.notchWidths.customPhysicalWidth = true
        precondition(physical.collapsedWidth(for: restored.notchWidths) == 350)
        let widerCutout = NotchWidthLimits(physicalCutout: 280, displayWidth: 1440)
        precondition(widerCutout.collapsedWidth(for: restored.notchWidths) == 360)

        restored.notchWidths = NotchWidthPreferences()
        let resetWidths = AppSettings(defaults: defaults)
        precondition(resetWidths.notchShadowEnabled && !resetWidths.notchWidths.customPhysicalWidth)
        precondition(resetWidths.notchWidths.collapsed == nil && resetWidths.notchWidths.expanded == nil)
        resetWidths.reset()
        let resetAll = AppSettings(defaults: defaults)
        precondition(resetAll.showsNotchSettings)
        precondition(resetAll.showsMenuBarIcon)
        precondition(resetAll.hoverRevealEnabled && resetAll.hoverOpenDelay == 0.3)
        precondition(resetAll.notchClosedHeightMode == .matchMenuBar)
        precondition(resetAll.notchTitlePosition == .right)
        precondition(!resetAll.notchShadowEnabled && !resetAll.scalesNotchCorners && !resetAll.usesSimpleNotchClose)
        // Older builds have no stored values; oversized or unknown values fall back safely.
        defaults.set(4.5, forKey: "hoverOpenDelay")
        defaults.set("diagonal", forKey: "notchClosedHeightMode")
        defaults.set("sideways", forKey: "notchTitlePosition")
        let invalidNotch = AppSettings(defaults: defaults)
        precondition(invalidNotch.hoverOpenDelay == 1 && invalidNotch.notchClosedHeightMode == .matchMenuBar)
        precondition(invalidNotch.notchTitlePosition == .right)
        defaults.set(-3.0, forKey: "hoverOpenDelay")
        precondition(AppSettings(defaults: defaults).hoverOpenDelay == 0)
        print("PASS: notch appearance persistence, width limits across screens, and resets")
    }

    static func checkCompletionSounds(in root: URL) throws {
        precondition(CompletionSoundCatalog.option(id: "pop")?.resource == "pop")
        precondition(CompletionSound.defaultSound.storageValue == "built-in:pop")
        for sound in [CompletionSound.builtIn(id: "pop"), .custom(fileName: "chime.m4a")] {
            precondition(CompletionSound(storageValue: sound.storageValue) == sound)
        }
        precondition(CompletionSound(storageValue: "garbage") == nil)
        precondition(CompletionSound(storageValue: "built-in:") == nil)
        precondition(CompletionSound(storageValue: "custom:") == nil)

        let popURL = root.appendingPathComponent("pop.mp3")
        try Data([0]).write(to: popURL)
        let customDirectory = root.appendingPathComponent("Sounds", isDirectory: true)
        try FileManager.default.createDirectory(at: customDirectory, withIntermediateDirectories: true)
        let rainURL = customDirectory.appendingPathComponent("rain.mp3")
        try Data([0]).write(to: rainURL)
        let locator = CompletionSoundLocator(
            builtInURL: { $0.id == "pop" ? popURL : nil },
            customDirectory: customDirectory,
            fileExists: { FileManager.default.fileExists(atPath: $0) }
        )
        precondition(locator.url(for: .defaultSound)?.standardizedFileURL == popURL.standardizedFileURL)
        precondition(locator.url(for: .custom(fileName: "rain.mp3"))?.standardizedFileURL == rainURL.standardizedFileURL)
        // Missing, unknown, and path-escaping selections fall back to the default sound.
        precondition(locator.url(for: .custom(fileName: "missing.mp3"))?.standardizedFileURL == popURL.standardizedFileURL)
        precondition(locator.url(for: .custom(fileName: "../pop.mp3"))?.standardizedFileURL == popURL.standardizedFileURL)
        precondition(locator.url(for: .builtIn(id: "unknown"))?.standardizedFileURL == popURL.standardizedFileURL)

        let source = root.appendingPathComponent("Chime.m4a")
        try Data([0]).write(to: source)
        let imported = try CompletionSoundStorage.importCustomSound(from: source, into: customDirectory)
        precondition(imported.hasSuffix(".m4a"))
        precondition(FileManager.default.fileExists(atPath: customDirectory.appendingPathComponent(imported).path))
        let rejected = root.appendingPathComponent("notes.txt")
        try Data([0]).write(to: rejected)
        do {
            _ = try CompletionSoundStorage.importCustomSound(from: rejected, into: customDirectory)
            preconditionFailure("Non-audio files must be rejected")
        } catch {}
        print("PASS: completion sound catalog, custom storage, and fallback resolution")
    }

    @MainActor static func checkLocalization(at url: URL) {
        precondition(AppLanguage.english.text("settings.title") == "Settings")
        precondition(AppLanguage.simplifiedChinese.text("settings.title") == "设置")
        precondition(AppLanguage.simplifiedChinese.text("settings.hoverOpenDelay") == "悬停多久后展开")
        precondition(AppLanguage.english.text("settings.appIcon") == "App Icon")
        precondition(AppLanguage.simplifiedChinese.text("settings.appIcon") == "应用图标")
        precondition(AppLanguage.english.text("icon.checkbox") == "Checkbox")
        precondition(AppLanguage.simplifiedChinese.text("icon.checkbox") == "勾选框")
        precondition(AppLanguage.english.text("icon.checkmark") == "Checkmark")
        precondition(AppLanguage.simplifiedChinese.text("icon.checkmark") == "对勾")
        precondition(AppLanguage.english.text("icon.medallion") == "Medallion")
        precondition(AppLanguage.simplifiedChinese.text("icon.medallion") == "圆章")
        precondition(AppLanguage.simplifiedChinese.text("icon.classic") == "经典图标")
        precondition(AppLanguage.english.text("settings.seconds", 0.3) == "0.3 s")
        precondition(AppLanguage.simplifiedChinese.text("settings.seconds", 0.3) == "0.3 秒")
        precondition(AppLanguage.english.text("activity.summary", "Nov 20, 2026", 2) == "Nov 20, 2026 · To-dos created: 2")
        precondition(AppLanguage.simplifiedChinese.text("activity.summary", "2026年11月20日", 2) == "2026年11月20日 · 新建 2 条待办")
        precondition(AppLanguage.english.text("completed.stats", 3, 12) == "Today 3 · This week 12")
        precondition(AppLanguage.simplifiedChinese.text("completed.stats", 3, 12) == "今天 3 · 本周 12")
        precondition(AppLanguage.english.text("completed.expired", 82, 90) == "82 older than 90 days")
        precondition(AppLanguage.simplifiedChinese.text("completed.expired", 82, 90) == "82 项超过 90 天")
        precondition(AppLanguage.simplifiedChinese.text("completed.showAll", 128) == "查看全部 128 项")
        let store = TodoStore(url: url)
        store.addExamples(in: .english)
        let englishExamples = store.active
        store.addExamples(in: .simplifiedChinese)
        precondition(store.active.contains { $0.title == "Review an equation" })
        precondition(store.active.contains { $0.title == "复习一个漂亮的公式" })
        precondition(store.active.filter { $0.notes.contains(#"\int_0^1 x^2\,dx = \frac{1}{3}"#) }.count == 2)
        precondition(Array(store.active.suffix(2)) == englishExamples)
        print("PASS: bundled translations, formatted text, and localized Markdown/LaTeX examples")
    }

    static func checkActivity() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Santiago")!
        // The local day starts at 01:00 on this daylight saving transition.
        let now = calendar.date(from: DateComponents(year: 2025, month: 9, day: 7, hour: 12))!
        let today = calendar.startOfDay(for: now)
        let firstDay = calendar.date(from: DateComponents(year: 2025, month: 6, day: 16))!
        let tomorrow = calendar.date(from: DateComponents(year: 2025, month: 9, day: 8))!
        let items = [
            TodoItem(title: "Outside the range", createdAt: firstDay.addingTimeInterval(-1)),
            TodoItem(title: "First day", createdAt: firstDay.addingTimeInterval(60)),
            TodoItem(title: "Open", createdAt: today),
            TodoItem(title: "Completed", isCompleted: true, createdAt: now),
            TodoItem(title: "Deleted", createdAt: now, deletedAt: now),
            TodoItem(title: "Future", createdAt: tomorrow)
        ]

        let activity = TodoActivity(items: items, now: now, calendar: calendar)
        let days = activity.weeks.flatMap { $0 }
        precondition(activity.weeks.count == 12 && days.count == 84)
        precondition(days.first?.date == firstDay && days.first?.count == 1)
        precondition(days.last?.date == today && days.last?.count == 2 && activity.today.count == 2)
        precondition(days.reduce(0) { $0 + $1.count } == 3)

        let nextDay = TodoActivity(items: items, now: tomorrow, calendar: calendar)
        precondition(nextDay.weeks.last?.map(\.date) == [tomorrow] && nextDay.today.count == 1)
        print("PASS: activity counts, local calendar boundaries, and partial weeks")
    }

    /// Every accent color the user can pick has to stay readable as text, and whatever sits on top
    /// of it as a solid fill has to stay readable too — in both appearances.
    @MainActor static func checkAccentContrast() {
        var hexes = AccentTheme.presets.map(\.hex)
        // Extremes and mid tones that a custom hex field can produce.
        hexes += ["#FFFFFF", "#000000", "#808080", "#FFFF00", "#12294A", "#F0F0F0", "#7A2B1E"]
        // A fixed spread, so failures are reproducible.
        var seed: UInt64 = 0x9E37_79B9_7F4A_7C15
        for _ in 0..<24 {
            seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            hexes.append(String(format: "#%06X", UInt32(truncatingIfNeeded: seed >> 16) & 0xFFFFFF))
        }

        for hex in hexes {
            let theme = AccentTheme(hex: hex)
            let fill = RGB(hex: hex)
            for scheme in [ColorScheme.light, .dark] {
                let palette = theme.palette(for: scheme)
                let ink = RGB(hex: palette.inkHex)
                let reference = AccentResolver.inkReference(for: fill, scheme: scheme)
                precondition(ink.contrast(with: reference) >= 4.49,
                             "ink \(ink.hex) for \(hex) is \(ink.contrast(with: reference)):1 on the \(scheme) reference")

                // Text also sits on the system window gray, the app background and accent-tinted
                // chips, not only on the derivation reference.
                if scheme == .light {
                    precondition(ink.contrast(with: RGB(hex: "#ECECEC")) >= 4.49, "ink \(ink.hex) for \(hex) is weak on the window gray")
                    precondition(ink.contrast(with: AccentSurface.light) >= 4.49, "ink \(ink.hex) for \(hex) is weak on the app background")
                    for alpha in [0.09, 0.14, 0.18] {
                        let chip = fill.blended(over: AccentSurface.light, alpha: alpha)
                        precondition(ink.contrast(with: chip) >= 4.49,
                                     "ink \(ink.hex) for \(hex) is \(String(format: "%.2f", ink.contrast(with: chip))):1 on a \(alpha) chip")
                    }
                }

                let strong = RGB(hex: theme.palette(for: scheme, increasedContrast: true).inkHex)
                precondition(strong.contrast(with: reference) >= 6.99,
                             "increased contrast ink \(strong.hex) for \(hex) is \(strong.contrast(with: reference)):1")

                let onFill = fill.contrast(with: .white) >= fill.contrast(with: .black) ? RGB.white : RGB.black
                precondition(onFill.contrast(with: fill) >= 4.49, "onFill for \(hex) is \(onFill.contrast(with: fill)):1")
            }
        }
        // The darkest and lightest accents need no adjustment at all to stay recognizable.
        precondition(RGB(hex: "#BAE87D").adjusted(to: AccentSurface.dark, target: 4.5) == RGB(hex: "#BAE87D"))
        print("PASS: accent fill, ink and onFill contrast across presets, custom hexes and appearances")
    }

    @MainActor static func checkOrdering(at url: URL) throws {
        let old = TodoItem(title: "Old", createdAt: Date(timeIntervalSince1970: 1))
        let hidden = TodoItem(title: "Hidden", createdAt: Date(timeIntervalSince1970: 2))
        let recent = TodoItem(title: "Recent", createdAt: Date(timeIntervalSince1970: 3))
        let pin = TodoItem(title: "Pin", isPinned: true)
        let done = TodoItem(title: "Done", isCompleted: true)
        let archive = TodoArchive(items: [done, recent, hidden, old, pin])
        _ = try TodoRepository(url: url).save(archive, revision: 0)
        let store = TodoStore(url: url)
        precondition(store.active.map(\.id) == [pin.id, done.id, recent.id, hidden.id, old.id])
        let visible: Set<UUID> = [old.id, recent.id, pin.id, done.id]
        precondition(!store.move(old.id, to: pin.id, visibleIDs: visible))
        precondition(!store.move(old.id, to: done.id, visibleIDs: visible))
        precondition(store.move(old.id, to: recent.id, visibleIDs: visible))
        precondition(TodoStore(url: url).active.map(\.id) == [pin.id, done.id, old.id, hidden.id, recent.id])
        precondition(store.move(old.id, to: recent.id, visibleIDs: visible))
        let added = store.add(title: "New")!
        precondition(store.active.map(\.id) == [pin.id, added, done.id, recent.id, hidden.id, old.id])
        print("PASS: SQLite ordering, filtered moves, pin and completion boundaries, persisted order")
    }

    @MainActor static func checkCompletions(at url: URL) throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        calendar.firstWeekday = 2
        let now = calendar.date(from: DateComponents(year: 2026, month: 11, day: 20, hour: 12))!
        func moment(daysAgo: Int, hour: Int = 10) -> Date {
            calendar.date(byAdding: .day, value: -daysAgo, to: now)!
                .addingTimeInterval(Double(hour - 12) * 3600)
        }
        func finished(_ title: String, daysAgo: Int, hour: Int = 10) -> TodoItem {
            var item = TodoItem(title: title, isCompleted: true, createdAt: moment(daysAgo: daysAgo + 1))
            item.completedAt = moment(daysAgo: daysAgo, hour: hour)
            item.updatedAt = item.completedAt!
            return item
        }

        let todayEarly = finished("Today early", daysAgo: 0, hour: 9)
        let todayLate = finished("Today late", daysAgo: 0, hour: 11)
        let yesterday = finished("Yesterday", daysAgo: 1)
        let threeDays = finished("Three days", daysAgo: 3)
        let fiveDays = finished("Five days", daysAgo: 5)
        let tenDays = finished("Ten days", daysAgo: 10)
        let fortyDays = finished("Forty days", daysAgo: 40)
        var legacy = TodoItem(title: "Legacy", isCompleted: true, createdAt: moment(daysAgo: 30))
        legacy.updatedAt = moment(daysAgo: 3)
        var deleted = finished("Deleted", daysAgo: 0)
        deleted.deletedAt = now
        var open = TodoItem(title: "Open")
        open.completedAt = moment(daysAgo: 0)
        let items = [todayEarly, todayLate, yesterday, threeDays, fiveDays, tenDays, fortyDays,
                     legacy, deleted, open]

        let recent = TodoCompletionLog(items: items, now: now, calendar: calendar, recentDays: 7)
        precondition(recent.total == 8 && recent.items.count == 6 && recent.hiddenCount == 2)
        precondition(recent.items.first?.id == todayLate.id && recent.items[1].id == todayEarly.id)
        precondition(recent.sections.count == 4)
        precondition(recent.sections[0].items.map(\.id) == [todayLate.id, todayEarly.id])
        precondition(recent.sections[1].items.map(\.id) == [yesterday.id])
        precondition(Set(recent.sections[2].items.map(\.id)) == Set([threeDays.id, legacy.id]))
        precondition(recent.sections[3].items.map(\.id) == [fiveDays.id])
        precondition(!recent.items.contains { $0.id == deleted.id || $0.id == open.id })

        let capped = TodoCompletionLog(items: items, now: now, calendar: calendar, recentDays: 7, limit: 4)
        precondition(capped.items.count == 4 && capped.hiddenCount == 4)
        precondition(Set(capped.items.prefix(2).map(\.id)) == Set([todayLate.id, todayEarly.id]))

        let months = TodoCompletionLog(items: items, now: now, calendar: calendar).months(calendar: calendar)
        precondition(months.count == 2)
        precondition(months[0].start == calendar.date(from: DateComponents(year: 2026, month: 11, day: 1)))
        precondition(months[1].start == calendar.date(from: DateComponents(year: 2026, month: 10, day: 1)))

        let summary = TodoCompletionLog.summary(items: items, now: now, calendar: calendar)
        precondition(summary.today == 2)
        precondition(summary.week == 5)

        // Store: completion timestamps survive edits, persist, clear by age and restore.
        var clock = Date(timeIntervalSince1970: 1_000_000)
        let store = TodoStore(url: url, now: { clock })
        _ = store.add(title: "First")
        store.toggle(store.active[0])
        let firstCompletedAt = store.active[0].completedAt
        precondition(firstCompletedAt == clock && store.completedCount == 1)

        clock += 60
        var edited = store.active[0]
        edited.title = "First edited"
        precondition(store.update(edited))
        precondition(store.active[0].completedAt == firstCompletedAt)

        store.toggle(store.active[0])
        precondition(store.active[0].completedAt == nil && !store.active[0].isCompleted)
        store.toggle(store.active[0])
        precondition(store.active[0].completedAt == clock)

        clock += 120
        let secondID = store.add(title: "Second")!
        store.toggle(store.active.first { $0.id == secondID }!)
        precondition(store.completedCount == 2)

        let cutoff = clock - 60
        clock += 60
        let cleared = store.clearCompleted(before: cutoff)
        precondition(cleared.count == 1 && cleared[0].title == "First edited")
        precondition(store.completedCount == 1)
        store.restore(cleared)
        precondition(store.completedCount == 2)
        precondition(TodoStore(url: url).completedCount == 2)
        precondition(TodoStore(url: url).completed.allSatisfy { $0.completedAt != nil })
        print("PASS: completion timestamps, recent-window log, day/month grouping, retention clearing and undo")
    }

    @MainActor static func checkCurrentTask(at url: URL) throws {
        let current = TodoItem(title: "补实验对比表")
        let pinned = TodoItem(title: "Pinned", isPinned: true)
        let done = TodoItem(title: "Done", isCompleted: true)
        let deleted = TodoItem(title: "Deleted", deletedAt: Date())
        _ = try TodoRepository(url: url).save(TodoArchive(items: [current, done, deleted, pinned]), revision: 0)

        var now = Date(timeIntervalSince1970: 1000)
        let store = TodoStore(url: url, now: { now })
        precondition(store.currentTask == nil)
        store.startTask(done.id)
        store.startTask(deleted.id)
        precondition(store.currentTask == nil)
        store.startTask(current.id)
        now += 12.5
        store.startTask(current.id)
        precondition(store.archive.focus?.elapsed(at: now) == 12.5)
        store.toggleTaskPause()

        now += 120
        let reloaded = TodoStore(url: url, now: { now })
        precondition(reloaded.currentTask == current && reloaded.isCurrentTaskPaused)
        precondition(reloaded.archive.focus?.elapsed(at: now) == 12.5)
        reloaded.startTask(current.id)
        precondition(!reloaded.isCurrentTaskPaused)
        now += 4.5
        precondition(TodoStore(url: url, now: { now }).archive.focus?.elapsed(at: now) == 17)
        reloaded.switchToNextTask()
        precondition(reloaded.currentTask?.id == pinned.id && reloaded.nextTask?.id == current.id)
        precondition(reloaded.archive.focus?.elapsed(at: now) == 0)
        precondition(reloaded.items.first { $0.id == current.id }?.focusSeconds == 17)
        now += 5
        reloaded.toggle(pinned)
        precondition(reloaded.currentTask == nil)
        precondition(reloaded.items.first { $0.id == pinned.id }?.focusSeconds == 5)
        precondition(reloaded.lastFocusSummary?.seconds == 5)
        precondition(reloaded.lastFocusSummary?.reason == .completed)
        reloaded.startTask(current.id)
        reloaded.switchToNextTask()
        precondition(reloaded.currentTask?.id == current.id && reloaded.nextTask == nil)
        now += 3
        reloaded.endFocus()
        precondition(reloaded.currentTask == nil)
        precondition(reloaded.items.first { $0.id == current.id }?.focusSeconds == 20)
        precondition(reloaded.lastFocusSummary?.seconds == 3)
        precondition(reloaded.lastFocusSummary?.reason == .stopped)
        reloaded.startTask(current.id)
        precondition(reloaded.currentTask?.id == current.id)
        reloaded.delete(current)
        precondition(TodoStore(url: url).currentTask == nil)
        precondition(TodoStore(url: url).items.first { $0.id == current.id }?.focusSeconds == 20)
        print("PASS: focus timing, pause and resume, restart persistence, next task, completion and deletion")
    }

    @MainActor static func checkImages(at url: URL) throws {
        let source = url.deletingLastPathComponent().appendingPathComponent("wide.png")
        let context = CGContext(data: nil, width: 3000, height: 120, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        // Use enough image data to occupy multiple SQLite pages after compression.
        let byteCount = context.bytesPerRow * context.height
        let pixels = context.data!.assumingMemoryBound(to: UInt8.self)
        arc4random_buf(pixels, byteCount)
        for index in stride(from: 0, to: byteCount, by: 4) {
            pixels[index] &= 127
            pixels[index + 1] &= 127
            pixels[index + 2] &= 127
            pixels[index + 3] = 128
        }
        let destination = CGImageDestinationCreateWithURL(source as CFURL, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, context.makeImage()!, nil)
        precondition(CGImageDestinationFinalize(destination))

        let store = TodoStore(url: url)
        _ = store.add(title: "With images")
        let first = try TodoImageImport(data: Data(contentsOf: source), name: "Pasted Image")
        precondition(first.attachment.name == "Pasted Image")
        let second = try TodoImageImport(from: source)
        let missing = try TodoImageImport(from: source)
        try FileManager.default.removeItem(at: source)
        try FileManager.default.removeItem(at: missing.url)
        precondition(store.update(store.active[0], adding: [first]))
        let reloaded = TodoStore(url: url)
        let item = reloaded.active[0]
        precondition(item.images == [first.attachment])
        let saved = try reloaded.repository.imageData(for: first.attachment.id)!
        let thumbnail = TodoImageAttachment.preview(data: saved, maxPixels: 2560)!
        precondition(thumbnail.width == 2560)
        precondition(thumbnail.alphaInfo == .premultipliedLast || thumbnail.alphaInfo == .premultipliedFirst)

        precondition(!store.update(item, adding: [second, missing], removing: [first.attachment.id]))
        let rolledBack = try store.repository.load().archive
        let absent = try store.repository.imageData(for: second.attachment.id)
        precondition(rolledBack.items[0].images == [first.attachment] && absent == nil)

        precondition(store.update(item, adding: [second], removing: [first.attachment.id]))
        precondition(!reloaded.update(item, removing: [first.attachment.id]))
        precondition(reloaded.active[0].images == [second.attachment])
        let removed = try store.repository.imageData(for: first.attachment.id)
        precondition(removed == nil)

        let sizeWithImage = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize!
        precondition(reloaded.delete(reloaded.active[0]))
        let sizeWithoutImage = try URL(fileURLWithPath: url.path).resourceValues(forKeys: [.fileSizeKey]).fileSize!
        let deleted = try store.repository.imageData(for: second.attachment.id)
        precondition(deleted == nil && TodoStore(url: url).items[0].images.isEmpty)
        precondition(sizeWithoutImage < sizeWithImage)
        print("PASS: SQLite image persistence, downsampling, transparency, transactional rollback, stale writes and storage reclamation")
    }

    @MainActor static func checkClearedImageReclamation(at url: URL) throws {
        let source = url.deletingLastPathComponent().appendingPathComponent("cleared.png")
        try FileManager.default.createDirectory(at: source.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        let context = CGContext(data: nil, width: 160, height: 120, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(red: 0.2, green: 0.6, blue: 0.4, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 160, height: 120))
        let destination = CGImageDestinationCreateWithURL(source as CFURL,
                                                          UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, context.makeImage()!, nil)
        precondition(CGImageDestinationFinalize(destination))

        let store = TodoStore(url: url)
        _ = store.add(title: "Cleared with image")
        let id = store.active[0].id
        let image = try TodoImageImport(data: Data(contentsOf: source), name: "cleared.png")
        precondition(store.update(store.active[0], adding: [image]))
        store.toggle(store.active[0])
        precondition(store.clearCompleted().count == 1)
        // The undo window keeps the blob; an older batch must not release a newer tombstone.
        let kept = try store.repository.imageData(for: image.attachment.id)
        precondition(kept != nil)
        precondition(!store.discardImages(of: Set([id]), deletedAt: .distantPast))
        let stillKept = try store.repository.imageData(for: image.attachment.id)
        precondition(stillKept != nil)
        precondition(store.discardImages(of: Set([id])))
        let dropped = try store.repository.imageData(for: image.attachment.id)
        precondition(dropped == nil)
        let archived = try TodoRepository(url: url).load().archive
        let tombstone = archived.items.first { $0.id == id }
        precondition(tombstone?.deletedAt != nil && tombstone?.images.isEmpty == true)

        // A relaunch sweeps blobs left behind by a quit during the undo window.
        let relaunchURL = url.deletingLastPathComponent().appendingPathComponent("cleared-relaunch.sqlite")
        let first = TodoStore(url: relaunchURL)
        _ = first.add(title: "Quit during undo")
        let second = try TodoImageImport(data: Data(contentsOf: source), name: "cleared.png")
        precondition(first.update(first.active[0], adding: [second]))
        first.toggle(first.active[0])
        precondition(first.clearCompleted().count == 1)
        let pending = try first.repository.imageData(for: second.attachment.id)
        precondition(pending != nil)
        let relaunched = TodoStore(url: relaunchURL)
        let swept = try relaunched.repository.imageData(for: second.attachment.id)
        precondition(swept == nil)
        precondition(relaunched.items.first?.images.isEmpty == true)
        try? FileManager.default.removeItem(at: source)
        print("PASS: cleared tombstones release image blobs after undo while keeping text for sync")
    }

    private final class UpdateMockTransport: @unchecked Sendable {
        var requests: [URLRequest] = []
        var outcome: Result<(Data, URLResponse), Error>

        init(_ outcome: Result<(Data, URLResponse), Error>) {
            self.outcome = outcome
        }

        func send(_ request: URLRequest) async throws -> (Data, URLResponse) {
            requests.append(request)
            return try outcome.get()
        }
    }

    private final class UpdateClock: @unchecked Sendable {
        var now = Date(timeIntervalSince1970: 1_800_000_000)
    }

    private static func httpResponse(_ status: Int, headers: [String: String] = [:]) -> HTTPURLResponse {
        HTTPURLResponse(url: AppUpdateChecker.latestReleaseURL, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers)!
    }

    private static func releaseJSON(tag: String, prerelease: Bool = false, draft: Bool = false,
                                     assets: [[String: String]] = []) -> Data {
        let json: [String: Any] = [
            "tag_name": tag,
            "html_url": "https://github.com/ybzjsxh/NotchTodo/releases/tag/\(tag)",
            "body": "Release notes for \(tag)",
            "draft": draft,
            "prerelease": prerelease,
            "assets": assets,
        ]
        return try! JSONSerialization.data(withJSONObject: json)
    }

    @MainActor static func checkUpdates(at root: URL) async throws {
        precondition(AppVersion("v0.19.0")! > AppVersion("0.18.1")!)
        precondition(AppVersion("0.18.10")! > AppVersion("0.18.9")!)
        precondition(AppVersion("1.2")! == AppVersion("1.2.0")!)
        precondition(AppVersion("0.19.0")! == AppVersion("v0.19.0")!)
        precondition(AppVersion("1.0.0-beta.1")! < AppVersion("1.0.0")!)
        precondition(AppVersion("1.0.0-beta.2")! < AppVersion("1.0.0-beta.10")!)
        precondition(AppVersion("2.0.0+build.7")! == AppVersion("2.0.0")!)
        precondition(AppVersion("not-a-version") == nil)
        precondition(AppVersion("") == nil)

        let suite = "NotchTodoUpdateTests." + UUID().uuidString
        let preferences = UserDefaults(suiteName: suite)!
        defer { preferences.removePersistentDomain(forName: suite) }
        let clock = UpdateClock()
        let release = releaseJSON(tag: "v0.19.0", assets: [
            ["name": "NotchTodo-0.19.0-arm64.zip", "browser_download_url": "https://example.com/NotchTodo.zip"],
            ["name": "NotchTodo-0.19.0-macOS.dmg", "browser_download_url": "https://github.com/ybzjsxh/NotchTodo/releases/download/v0.19.0/NotchTodo-0.19.0-macOS.dmg"],
        ])
        let availableTransport = UpdateMockTransport(.success((release, httpResponse(200))))
        let checker = AppUpdateChecker(currentVersion: "0.18.1", defaults: preferences, now: { clock.now }, transport: { request in
            try await availableTransport.send(request)
        })
        precondition(checker.state == .idle)
        let available = await checker.checkForUpdates()
        guard case .available(let found) = available else {
            preconditionFailure("Expected an available update")
        }
        precondition(found.version == "0.19.0" && found.tag == "v0.19.0")
        precondition(found.downloadURL?.absoluteString.hasSuffix("NotchTodo-0.19.0-macOS.dmg") == true)
        precondition(found.pageURL.absoluteString.hasSuffix("/tag/v0.19.0"))
        precondition(found.notes.contains("0.19.0"))
        let request = availableTransport.requests[0]
        precondition(request.value(forHTTPHeaderField: "Accept") == "application/vnd.github+json")
        precondition(request.value(forHTTPHeaderField: "User-Agent") == "NotchTodo/0.18.1")
        precondition(preferences.object(forKey: "update.lastCheckDate") as? Date == clock.now)

        let currentTransport = UpdateMockTransport(.success((release, httpResponse(200))))
        let current = AppUpdateChecker(currentVersion: "0.19.0", defaults: preferences, now: { clock.now }, transport: { request in
            try await currentTransport.send(request)
        })
        let currentState = await current.checkForUpdates()
        precondition(currentState == .upToDate(current: "0.19.0"))

        let newerTransport = UpdateMockTransport(.success((release, httpResponse(200))))
        let newer = AppUpdateChecker(currentVersion: "0.20.0", defaults: preferences, now: { clock.now }, transport: { request in
            try await newerTransport.send(request)
        })
        let newerState = await newer.checkForUpdates()
        precondition(newerState == .upToDate(current: "0.20.0"))

        let notesOnly = releaseJSON(tag: "v0.19.0")
        let fallbackTransport = UpdateMockTransport(.success((notesOnly, httpResponse(200))))
        let fallback = AppUpdateChecker(currentVersion: "0.18.1", defaults: preferences, now: { clock.now }, transport: { request in
            try await fallbackTransport.send(request)
        })
        guard case .available(let fallbackRelease) = await fallback.checkForUpdates() else {
            preconditionFailure("Expected an available update without a DMG asset")
        }
        precondition(fallbackRelease.downloadURL == nil)

        let draftTransport = UpdateMockTransport(.success((releaseJSON(tag: "v0.19.0", draft: true), httpResponse(200))))
        let draft = AppUpdateChecker(currentVersion: "0.18.1", defaults: preferences, now: { clock.now }, transport: { request in
            try await draftTransport.send(request)
        })
        let draftState = await draft.checkForUpdates()
        precondition(draftState == .failed(.noRelease))

        let prereleaseTransport = UpdateMockTransport(.success((releaseJSON(tag: "v0.19.0", prerelease: true), httpResponse(200))))
        let prerelease = AppUpdateChecker(currentVersion: "0.18.1", defaults: preferences, now: { clock.now }, transport: { request in
            try await prereleaseTransport.send(request)
        })
        let prereleaseState = await prerelease.checkForUpdates()
        precondition(prereleaseState == .failed(.noRelease))

        let rateLimitTransport = UpdateMockTransport(.success((Data(), httpResponse(403, headers: ["X-RateLimit-Remaining": "0"]))))
        let rateLimited = AppUpdateChecker(currentVersion: "0.18.1", defaults: preferences, now: { clock.now }, transport: { request in
            try await rateLimitTransport.send(request)
        })
        let rateLimitState = await rateLimited.checkForUpdates()
        precondition(rateLimitState == .failed(.rateLimited))

        let serverTransport = UpdateMockTransport(.success((Data(), httpResponse(503))))
        let server = AppUpdateChecker(currentVersion: "0.18.1", defaults: preferences, now: { clock.now }, transport: { request in
            try await serverTransport.send(request)
        })
        let serverState = await server.checkForUpdates()
        precondition(serverState == .failed(.server(503)))

        let malformedTransport = UpdateMockTransport(.success((Data("not json".utf8), httpResponse(200))))
        let malformed = AppUpdateChecker(currentVersion: "0.18.1", defaults: preferences, now: { clock.now }, transport: { request in
            try await malformedTransport.send(request)
        })
        let malformedState = await malformed.checkForUpdates()
        precondition(malformedState == .failed(.invalidResponse))

        let offlineTransport = UpdateMockTransport(.failure(URLError(.notConnectedToInternet)))
        let offline = AppUpdateChecker(currentVersion: "0.18.1", defaults: preferences, now: { clock.now }, transport: { request in
            try await offlineTransport.send(request)
        })
        let offlineState = await offline.checkForUpdates()
        precondition(offlineState == .failed(.network))

        // Automatic checks respect the setting, run at most once a day, and only prompt once per version.
        preferences.removeObject(forKey: "update.lastCheckDate")
        preferences.removeObject(forKey: "update.notifiedVersion")
        let automaticTransport = UpdateMockTransport(.success((release, httpResponse(200))))
        let automatic = AppUpdateChecker(currentVersion: "0.18.1", defaults: preferences, now: { clock.now }, transport: { request in
            try await automaticTransport.send(request)
        })
        let disabledCheck = await automatic.checkAutomaticallyIfDue(isEnabled: false)
        precondition(disabledCheck == nil)
        precondition(automaticTransport.requests.isEmpty)
        let first = await automatic.checkAutomaticallyIfDue(isEnabled: true)
        precondition(first?.version == "0.19.0")
        precondition(automaticTransport.requests.count == 1)
        clock.now.addTimeInterval(60 * 60)
        let throttled = await automatic.checkAutomaticallyIfDue(isEnabled: true)
        precondition(throttled == nil)
        precondition(automaticTransport.requests.count == 1)
        clock.now.addTimeInterval(24 * 60 * 60)
        automatic.markNotified(first!)
        let notified = await automatic.checkAutomaticallyIfDue(isEnabled: true)
        precondition(notified == nil)
        precondition(automaticTransport.requests.count == 2)
        preferences.set("0.18.9", forKey: "update.notifiedVersion")
        clock.now.addTimeInterval(24 * 60 * 60)
        let again = await automatic.checkAutomaticallyIfDue(isEnabled: true)
        precondition(again?.version == "0.19.0")
        precondition(automaticTransport.requests.count == 3)
        print("PASS: semantic version comparison, GitHub release parsing, error mapping, and automatic check gating")
    }

    // MARK: - Schedule parsing, recurrence and next-up

    private static func testCalendar() -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        return calendar
    }

    private static func fixedDate(_ year: Int, _ month: Int, _ day: Int, _ hour: Int,
                                  _ minute: Int, _ calendar: Calendar) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    @MainActor private static func checkSchedule(at url: URL) throws {
        let calendar = testCalendar()
        let now = fixedDate(2026, 12, 29, 8, 0, calendar) // Tuesday
        func parse(_ text: String) -> TodoQuickAdd {
            TodoQuickAddParser.parse(text, now: now, calendar: calendar)
        }

        var result = parse("9:30 开会")
        precondition(result.title == "开会")
        precondition(result.dueDate == fixedDate(2026, 12, 29, 9, 30, calendar))
        precondition(result.recurrence == nil)

        result = parse("下午六点 取快递")
        precondition(result.title == "取快递")
        precondition(result.dueDate == fixedDate(2026, 12, 29, 18, 0, calendar))

        result = parse("下午六点取快递")
        precondition(result.title == "取快递" && result.dueDate == fixedDate(2026, 12, 29, 18, 0, calendar))

        result = parse("明天 9:30 开会")
        precondition(result.title == "开会" && result.dueDate == fixedDate(2026, 12, 30, 9, 30, calendar))

        result = parse("明天下午三点 开会")
        precondition(result.title == "开会" && result.dueDate == fixedDate(2026, 12, 30, 15, 0, calendar))

        result = parse("晚上八点 看电影")
        precondition(result.title == "看电影" && result.dueDate == fixedDate(2026, 12, 29, 20, 0, calendar))

        result = parse("10:00 吃药 每天")
        precondition(result.title == "吃药")
        precondition(result.dueDate == fixedDate(2026, 12, 29, 10, 0, calendar))
        precondition(result.recurrence == TodoRecurrence(kind: .daily))

        result = parse("每天 8:00 喝水")
        precondition(result.title == "喝水")
        precondition(result.dueDate == fixedDate(2026, 12, 30, 8, 0, calendar))
        precondition(result.recurrence?.kind == .daily)

        result = parse("每周一三五 10:00 复盘")
        precondition(result.title == "复盘")
        precondition(result.recurrence == TodoRecurrence(kind: .weekly, weekdays: [2, 4, 6]))
        precondition(result.dueDate == fixedDate(2026, 12, 30, 10, 0, calendar))

        result = parse("每周一 10:00 站会")
        precondition(result.title == "站会" && result.recurrence == TodoRecurrence(kind: .weekly, weekdays: [2]))
        precondition(result.dueDate == fixedDate(2027, 1, 4, 10, 0, calendar))

        result = parse("every Monday 10am standup")
        precondition(result.title == "standup" && result.recurrence == TodoRecurrence(kind: .weekly, weekdays: [2]))
        precondition(result.dueDate == fixedDate(2027, 1, 4, 10, 0, calendar))

        result = parse("工作日 9:00 站会")
        precondition(result.title == "站会" && result.recurrence == TodoRecurrence(kind: .weekdays))
        precondition(result.dueDate == fixedDate(2026, 12, 29, 9, 0, calendar))

        result = parse("12月31日 20:00 跨年")
        precondition(result.title == "跨年" && result.dueDate == fixedDate(2026, 12, 31, 20, 0, calendar))

        result = parse("每月 1 号 10:00 交房租")
        precondition(result.title == "交房租")
        precondition(result.recurrence == TodoRecurrence(kind: .monthly, dayOfMonth: 1))
        precondition(result.dueDate == fixedDate(2027, 1, 1, 10, 0, calendar))

        result = parse("3pm call")
        precondition(result.title == "call" && result.dueDate == fixedDate(2026, 12, 29, 15, 0, calendar))

        result = parse("tomorrow at 9:30am dentist")
        precondition(result.title == "dentist" && result.dueDate == fixedDate(2026, 12, 30, 9, 30, calendar))

        result = parse("买 3 个苹果")
        precondition(result.title == "买 3 个苹果" && result.dueDate == nil && result.recurrence == nil)

        result = parse("下午六点")
        precondition(result.title == "下午六点" && result.dueDate == nil)

        // Recurrence stepping: daily, weekdays, multi-day weekly and month-end clamping.
        let daily = TodoRecurrence(kind: .daily)
        let dailyAnchor = fixedDate(2026, 12, 29, 10, 0, calendar)
        precondition(TodoSchedule.nextOccurrence(of: daily, after: dailyAnchor, anchor: dailyAnchor, calendar: calendar)
            == fixedDate(2026, 12, 30, 10, 0, calendar))

        let weekdays = TodoRecurrence(kind: .weekdays)
        let friday = fixedDate(2027, 1, 1, 10, 0, calendar)
        precondition(TodoSchedule.nextOccurrence(of: weekdays, after: friday, anchor: friday, calendar: calendar)
            == fixedDate(2027, 1, 4, 10, 0, calendar))

        let weekly = TodoRecurrence(kind: .weekly, weekdays: [2, 4, 6])
        let wednesday = fixedDate(2026, 12, 30, 10, 0, calendar)
        precondition(TodoSchedule.nextOccurrence(of: weekly, after: wednesday, anchor: wednesday, calendar: calendar)
            == fixedDate(2027, 1, 1, 10, 0, calendar))

        let monthly = TodoRecurrence(kind: .monthly, dayOfMonth: 31)
        let january = fixedDate(2026, 1, 31, 10, 0, calendar)
        precondition(TodoSchedule.nextOccurrence(of: monthly, after: january, anchor: january, calendar: calendar)
            == fixedDate(2026, 2, 28, 10, 0, calendar))

        // Store integration: parsed add, next-up selection and repeating rollover.
        var clock = now
        let store = TodoStore(url: url, now: { clock })
        let meetingID = store.add(title: "明天 9:30 开会")!
        precondition(store.active.count == 1)
        precondition(store.active[0].title == "开会")
        precondition(store.active[0].dueDate == fixedDate(2026, 12, 30, 9, 30, calendar))
        precondition(store.nextUp?.id == meetingID)

        let errandID = store.add(title: "下午六点 取快递")!
        precondition(store.nextUp?.id == errandID)
        precondition(store.nextUp?.title == "取快递")

        let medicineID = store.add(title: "每天 10:00 吃药")!
        precondition(store.active.first { $0.id == medicineID }?.recurrence?.kind == .daily)

        clock = fixedDate(2026, 12, 29, 10, 5, calendar)
        let medicine = store.active.first { $0.id == medicineID }!
        store.toggle(medicine)
        let history = store.active.first { $0.id == medicineID }!
        precondition(history.isCompleted)
        // Unlike the old rollover, checking off keeps this day's occurrence checked
        // and does not spawn tomorrow's pending item in today's list.
        precondition(history.recurrence?.kind == .daily)
        precondition(history.seriesID != nil)
        precondition(!store.pending.contains { $0.title == "吃药" })

        let oneOff = store.active.first { $0.id == meetingID }!
        store.toggle(oneOff)
        precondition(store.active.first { $0.id == meetingID }?.isCompleted == true)
        precondition(store.nextUp?.id == errandID)

        // The next day arrives: materialize the next occurrence once, without spawning
        // another until this one is checked off.
        clock = fixedDate(2026, 12, 30, 0, 5, calendar)
        precondition(store.materializeRecurring())
        let rolled = store.pending.first { $0.title == "吃药" }!
        precondition(rolled.id != medicineID)
        precondition(rolled.recurrence?.kind == .daily)
        precondition(rolled.seriesID == history.seriesID)
        precondition(rolled.dueDate == fixedDate(2026, 12, 30, 10, 0, calendar))
        precondition(store.active.first { $0.id == medicineID }?.recurrence == nil)
        precondition(!store.materializeRecurring())

        // schedule survives a reload from SQLite
        let reloaded = TodoStore(url: url)
        precondition(reloaded.active.first { $0.id == errandID }?.dueDate == fixedDate(2026, 12, 29, 18, 0, calendar))
        precondition(reloaded.active.first { $0.id == medicineID }?.isCompleted == true)
        precondition(reloaded.pending.contains { $0.id == rolled.id && $0.recurrence?.kind == .daily })
        print("PASS: quick-add schedule parsing, recurrence stepping, next-up and repeating completion")
    }

    @MainActor private static func checkMCP(at url: URL) throws {
        let calendar = testCalendar()
        let fixed = fixedDate(2026, 12, 29, 8, 0, calendar)
        let lines: [String] = [
            #"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"tests","version":"1"}}}"#,
            #"{"jsonrpc":"2.0","method":"notifications/initialized"}"#,
            #"{"jsonrpc":"2.0","id":2,"method":"tools/list"}"#,
            #"{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"todo_add","arguments":{"title":"明天 9:30 开会"}}}"#,
            #"{"jsonrpc":"2.0","id":4,"method":"tools/call","params":{"name":"todo_add","arguments":{"title":"每天 8:00 吃药"}}}"#,
            #"{"jsonrpc":"2.0","id":5,"method":"tools/call","params":{"name":"todo_list","arguments":{}}}"#,
            #"{"jsonrpc":"2.0","id":6,"method":"tools/call","params":{"name":"todo_complete","arguments":{"title":"吃药"}}}"#,
            #"{"jsonrpc":"2.0","id":7,"method":"tools/call","params":{"name":"todo_next","arguments":{}}}"#,
            #"{"jsonrpc":"2.0","id":8,"method":"tools/call","params":{"name":"todo_delete","arguments":{"title":"开会"}}}"#,
            #"{"jsonrpc":"2.0","id":9,"method":"tools/call","params":{"name":"todo_list","arguments":{}}}"#,
            #"{"jsonrpc":"2.0","id":10,"method":"tools/call","params":{"name":"unknown_tool","arguments":{}}}"#
        ]
        var index = 0
        var outputs: [String] = []
        var notifications = 0
        let server = TodoMCPServer(
            repository: TodoRepository(url: url), version: "test",
            now: { fixed }, calendar: calendar,
            readLine: {
                guard index < lines.count else { return nil }
                defer { index += 1 }
                return lines[index]
            },
            writeLine: { outputs.append($0) },
            notifyChange: { notifications += 1 }
        )
        server.run()

        func response(_ id: Int) -> [String: Any] {
            for line in outputs {
                guard let data = line.data(using: .utf8),
                      let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      (object["id"] as? NSNumber)?.intValue == id else { continue }
                return object
            }
            preconditionFailure("missing response \(id)")
        }
        func payload(_ id: Int) -> [String: Any] {
            let result = response(id)["result"] as? [String: Any]
            let content = result?["content"] as? [[String: Any]]
            let text = content?.first?["text"] as? String ?? "{}"
            let data = Data(text.utf8)
            return (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
        }

        precondition(outputs.count == 10)
        let initResult = response(1)["result"] as? [String: Any]
        precondition((initResult?["serverInfo"] as? [String: Any])?["name"] as? String == "notchtodo")

        let tools = (response(2)["result"] as? [String: Any])?["tools"] as? [[String: Any]]
        let names = Set(tools?.compactMap { $0["name"] as? String } ?? [])
        precondition(names == ["todo_list", "todo_add", "todo_complete", "todo_update", "todo_delete", "todo_next"])

        let added = payload(3)
        precondition(added["ok"] as? Bool == true)
        let addedItem = added["item"] as? [String: Any]
        precondition(addedItem?["title"] as? String == "开会")
        precondition((addedItem?["due"] as? String)?.hasPrefix("2026-12-30T09:30:00") == true)

        let repeating = payload(4)
        let repeatingItem = repeating["item"] as? [String: Any]
        precondition((repeatingItem?["recurrence"] as? [String: Any])?["kind"] as? String == "daily")
        precondition((repeatingItem?["due"] as? String)?.hasPrefix("2026-12-30T08:00:00") == true)

        precondition(payload(5)["count"] as? Int == 2)

        // Checking off a repeating item keeps this occurrence checked; next is a preview
        // of the following occurrence, not a newly inserted pending item.
        let completed = payload(6)
        let completedItem = completed["item"] as? [String: Any]
        precondition(completedItem?["completed"] as? Bool == true)
        let successor = completed["next"] as? [String: Any]
        precondition(successor?["completed"] as? Bool == false)
        precondition(successor?["id"] as? String != completedItem?["id"] as? String)
        precondition((successor?["due"] as? String)?.hasPrefix("2026-12-31T08:00:00") == true)

        // The following occurrence is on 12-31, so the 12-30 meeting is next up.
        let next = payload(7)
        precondition((next["item"] as? [String: Any])?["title"] as? String == "开会")
        precondition(next["overdue"] as? Bool == false)

        precondition(payload(8)["ok"] as? Bool == true)
        precondition(payload(9)["count"] as? Int == 0)
        precondition((response(10)["error"] as? [String: Any])?["code"] as? Int == -32602)

        precondition(notifications == 4)
        print("PASS: stdio MCP initialize, tools/list, add, list, complete, next, delete and validation")
    }

}

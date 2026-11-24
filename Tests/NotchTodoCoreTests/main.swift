import Foundation

@main struct CoreChecks {
    @MainActor static func main() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appendingPathComponent("tasks.json")
        try checkOrdering(at: root.appendingPathComponent("order.json"))
        try checkCurrentTask(at: root.appendingPathComponent("focus.json"))
        try checkLegacyFocus(at: root.appendingPathComponent("legacy-focus.json"))
        checkActivity()
        checkLocalization(at: root.appendingPathComponent("examples.json"))
        let store = TodoStore(url: url)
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
        let archived = try TodoRepository(url: url).load()
        precondition(archived.items[0].deletedAt != nil)
        try Data("broken file".utf8).write(to: url)
        let corrupted = TodoStore(url: url)
        precondition(corrupted.error != nil)
        precondition(corrupted.add(title: "must not overwrite") == nil)
        let preserved = try String(contentsOf: url, encoding: .utf8)
        precondition(preserved == "broken file")
        let forbidden = TodoStore(url: root.appendingPathComponent("tasks.json/child.json"))
        precondition(forbidden.add(title: "cannot persist") == nil)
        precondition(forbidden.active.isEmpty && forbidden.error != nil)
        let suite = "NotchTodoTests." + UUID().uuidString
        let preferences = UserDefaults(suiteName: suite)!
        defer { preferences.removePersistentDomain(forName: suite) }
        let settings = AppSettings(defaults: preferences)
        precondition(settings.language == .english)
        precondition(settings.appearance == .dark && settings.accent == .leaf)
        precondition(settings.noteTypography == NoteTypography())
        settings.language = .simplifiedChinese
        settings.appearance = .light
        settings.accent = .purple
        settings.hoverEnabled = false
        settings.collapseDelay = 800
        settings.animationsEnabled = false
        settings.noteTypography.body = .pingFang
        settings.noteTypography.heading = .georgia
        settings.noteTypography.code = .menlo
        settings.noteTypography.pointSize = 22
        let restored = AppSettings(defaults: preferences)
        precondition(restored.language == .simplifiedChinese)
        precondition(restored.appearance == .light && restored.accent == .purple)
        precondition(!restored.hoverEnabled && restored.collapseDelay == 800 && !restored.animationsEnabled)
        precondition(restored.noteTypography == settings.noteTypography)
        restored.reset()
        let reset = AppSettings(defaults: preferences)
        precondition(reset.hoverEnabled && reset.language == .english)
        precondition(reset.noteTypography == NoteTypography())
        preferences.set("invalid", forKey: "language")
        preferences.set("invalid", forKey: "appearance")
        preferences.set(-1, forKey: "collapseDelay")
        preferences.set(["body": "unknown", "heading": NoteFont.georgia.rawValue, "pointSize": 1000],
                        forKey: "noteTypography")
        let invalid = AppSettings(defaults: preferences)
        precondition(invalid.appearance == .dark && invalid.collapseDelay == 260 && invalid.language == .english)
        precondition(invalid.noteTypography.body == .automatic && invalid.noteTypography.heading == .georgia)
        precondition(invalid.noteTypography.pointSize == NoteTypography.defaultPointSize)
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
        settings.notchWidths.collapsed = 350
        settings.notchWidths.expanded = 800

        let restored = AppSettings(defaults: defaults)
        precondition(!restored.showsNotchSettings)
        precondition(restored.notchShadowEnabled && restored.scalesNotchCorners && restored.usesSimpleNotchClose)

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
        precondition(!resetAll.notchShadowEnabled && !resetAll.scalesNotchCorners && !resetAll.usesSimpleNotchClose)
        print("PASS: notch appearance persistence, width limits across screens, and resets")
    }

    @MainActor static func checkLocalization(at url: URL) {
        precondition(AppLanguage.english.text("settings.title") == "Settings")
        precondition(AppLanguage.simplifiedChinese.text("settings.title") == "设置")
        precondition(AppLanguage.english.text("activity.summary", "Nov 20, 2026", 2) == "Nov 20, 2026 · To-dos created: 2")
        precondition(AppLanguage.simplifiedChinese.text("activity.summary", "2026年11月20日", 2) == "2026年11月20日 · 新建 2 条待办")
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

    @MainActor static func checkOrdering(at url: URL) throws {
        let old = TodoItem(title: "Old", createdAt: Date(timeIntervalSince1970: 1))
        let hidden = TodoItem(title: "Hidden", createdAt: Date(timeIntervalSince1970: 2))
        let recent = TodoItem(title: "Recent", createdAt: Date(timeIntervalSince1970: 3))
        let pin = TodoItem(title: "Pin", isPinned: true)
        let done = TodoItem(title: "Done", isCompleted: true)
        let legacy = TodoArchive(version: 1, items: [old, recent, hidden, pin, done])
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(legacy).write(to: url)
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
        print("PASS: legacy ordering, filtered moves, pin and completion boundaries, persisted order")
    }

    @MainActor static func checkCurrentTask(at url: URL) throws {
        let current = TodoItem(title: "补实验对比表")
        let pinned = TodoItem(title: "Pinned", isPinned: true)
        let done = TodoItem(title: "Done", isCompleted: true)
        let deleted = TodoItem(title: "Deleted", deletedAt: Date())
        try TodoRepository(url: url).save(TodoArchive(items: [current, done, deleted, pinned]))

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
        precondition(reloaded.currentTask == pinned && reloaded.nextTask == current)
        precondition(reloaded.archive.focus?.elapsed(at: now) == 0)
        reloaded.toggle(pinned)
        precondition(reloaded.currentTask == nil)
        reloaded.startTask(current.id)
        reloaded.switchToNextTask()
        precondition(reloaded.currentTask == current && reloaded.nextTask == nil)
        reloaded.delete(current)
        precondition(TodoStore(url: url).currentTask == nil)
        print("PASS: focus timing, pause and resume, restart persistence, next task, completion and deletion")
    }

    @MainActor static func checkLegacyFocus(at url: URL) throws {
        let task = TodoItem(title: "Legacy task")
        let archiveData = try JSONEncoder().encode(TodoArchive(items: [task]))
        var archive = try JSONSerialization.jsonObject(with: archiveData) as! [String: Any]
        let now = Date(timeIntervalSince1970: 1000)
        for isPaused in [false, true] {
            archive["focus"] = ["taskID": task.id.uuidString, "isPaused": isPaused]
            try JSONSerialization.data(withJSONObject: archive).write(to: url)

            let store = TodoStore(url: url, now: { now })
            precondition(store.currentTask == task && store.isCurrentTaskPaused == isPaused)
            precondition(store.archive.focus?.elapsed(at: now) == 0)

            let later = now + 60
            let reloaded = TodoStore(url: url, now: { later })
            precondition(reloaded.archive.focus?.elapsed(at: later) == (isPaused ? 0 : 60))
        }
        print("PASS: legacy active and paused tasks migrate without inventing elapsed time")
    }
}

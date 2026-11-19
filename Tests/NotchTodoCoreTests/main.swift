import Foundation

@main struct CoreChecks {
    @MainActor static func main() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appendingPathComponent("tasks.json")
        try checkOrdering(at: root.appendingPathComponent("order.json"))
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
        precondition(archived[0].deletedAt != nil)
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
        precondition(settings.appearance == .dark && settings.accent == .leaf)
        settings.appearance = .light
        settings.accent = .purple
        settings.hoverEnabled = false
        settings.collapseDelay = 800
        settings.animationsEnabled = false
        let restored = AppSettings(defaults: preferences)
        precondition(restored.appearance == .light && restored.accent == .purple)
        precondition(!restored.hoverEnabled && restored.collapseDelay == 800 && !restored.animationsEnabled)
        restored.reset()
        precondition(AppSettings(defaults: preferences).hoverEnabled)
        preferences.set("invalid", forKey: "appearance")
        preferences.set(-1, forKey: "collapseDelay")
        let invalid = AppSettings(defaults: preferences)
        precondition(invalid.appearance == .dark && invalid.collapseDelay == 260)
        print("PASS: settings persistence, defaults, reset and invalid-value fallback")
        print("PASS: validation, CRUD, Unicode/Markdown round trip, restart persistence, soft deletion, corrupt-file protection, failed-write rollback")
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
}

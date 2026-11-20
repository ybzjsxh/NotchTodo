import SwiftUI

@MainActor
final class TodoStore: ObservableObject {
    enum Failure {
        case load(Error)
        case overwriteBlocked
        case save(Error)

        func message(in language: AppLanguage) -> String {
            switch self {
            case .load(let error): language.text("error.load", error.localizedDescription)
            case .overwriteBlocked: language.text("error.overwrite")
            case .save(let error): language.text("error.save", error.localizedDescription)
            }
        }
    }

    @Published private(set) var archive = TodoArchive(items: [])
    @Published var error: Failure?
    private let repository: TodoRepository
    private let now: () -> Date
    private var loadFailed = false
    var items: [TodoItem] { archive.items }
    var active: [TodoItem] {
        let live = items.filter { $0.deletedAt == nil }
        return live.filter(\.isPinned) + live.filter { !$0.isPinned }
    }
    private var pending: [TodoItem] { active.filter { !$0.isCompleted } }
    var remaining: Int { pending.count }
    var currentTask: TodoItem? { items.first { $0.id == archive.focus?.taskID } }
    var isCurrentTaskPaused: Bool { archive.focus?.isPaused == true }
    var nextTask: TodoItem? {
        let tasks = pending
        guard tasks.count > 1, let index = tasks.firstIndex(where: { $0.id == archive.focus?.taskID }) else { return nil }
        return tasks[(index + 1) % tasks.count]
    }

    init(url: URL? = nil, now: @escaping () -> Date = Date.init) {
        self.now = now
        let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        repository = TodoRepository(url: url ?? root.appendingPathComponent("NotchTodo/tasks.json"))
        do {
            var loaded = try repository.load()
            Self.validateFocus(in: &loaded)
            archive = loaded
            // Older archives kept the current task but had no timer to restore.
            if var focus = loaded.focus, !focus.isPaused, focus.startedAt == nil {
                focus.resume(at: now())
                loaded.focus = focus
                _ = commitArchive(loaded)
            }
        }
        catch {
            loadFailed = true
            self.error = .load(error)
        }
    }
    @discardableResult
    func add(title: String, notes: String = "") -> UUID? {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return nil }
        let item = TodoItem(title: title, notes: notes)
        return commit([item] + items) ? item.id : nil
    }
    func startTask(_ id: UUID) {
        guard pending.contains(where: { $0.id == id }) else { return }
        if let focus = archive.focus, focus.taskID == id {
            if focus.isPaused { toggleTaskPause() }
            return
        }
        var next = archive
        next.focus = TodoFocus(taskID: id, startedAt: now())
        _ = commitArchive(next)
    }
    func toggleTaskPause() {
        guard var focus = archive.focus else { return }
        let date = now()
        if focus.isPaused { focus.resume(at: date) } else { focus.pause(at: date) }
        var next = archive
        next.focus = focus
        _ = commitArchive(next)
    }
    func switchToNextTask() {
        if let nextTask { startTask(nextTask.id) }
    }
    func move(_ source: UUID, to target: UUID, visibleIDs: Set<UUID>) -> Bool {
        guard let destination = items.first(where: { $0.id == target }) else { return false }
        let slots = items.indices.filter {
            let item = items[$0]
            return visibleIDs.contains(item.id) && item.deletedAt == nil
                && item.isPinned == destination.isPinned && item.isCompleted == destination.isCompleted
        }
        var group = slots.map { items[$0] }
        guard let from = group.firstIndex(where: { $0.id == source }),
              let to = group.firstIndex(where: { $0.id == target }) else { return false }
        guard from != to else { return true }
        let moved = group.remove(at: from)
        group.insert(moved, at: to)
        var next = items
        for (slot, item) in zip(slots, group) { next[slot] = item }
        return commit(next)
    }
    func update(_ item: TodoItem) {
        guard !item.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let index = items.firstIndex(where: { $0.id == item.id }) else { return }
        var copy = items
        var updated = item
        updated.title = updated.title.trimmingCharacters(in: .whitespacesAndNewlines)
        updated.updatedAt = Date()
        copy[index] = updated
        _ = commit(copy)
    }
    func toggle(_ item: TodoItem) { var copy = item; copy.isCompleted.toggle(); update(copy) }
    func pin(_ item: TodoItem) { var copy = item; copy.isPinned.toggle(); update(copy) }
    func delete(_ item: TodoItem) { var copy = item; copy.deletedAt = Date(); update(copy) }
    func addExamples(in language: AppLanguage) {
        _ = add(title: language.text("examples.goalTitle"), notes: language.text("examples.goalNotes"))
        _ = add(title: language.text("examples.mathTitle"), notes: language.text("examples.mathNotes"))
    }
    private func commit(_ next: [TodoItem]) -> Bool {
        var updated = archive
        updated.items = next
        return commitArchive(updated)
    }
    private func commitArchive(_ updated: TodoArchive) -> Bool {
        guard !loadFailed else { error = .overwriteBlocked; return false }
        var next = updated
        Self.validateFocus(in: &next)
        do { try repository.save(next); archive = next; return true }
        catch { self.error = .save(error); return false }
    }
    private static func validateFocus(in archive: inout TodoArchive) {
        if let focus = archive.focus,
           !archive.items.contains(where: { $0.id == focus.taskID && !$0.isCompleted && $0.deletedAt == nil }) {
            archive.focus = nil
        }
    }
}

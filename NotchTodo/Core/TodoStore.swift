import SwiftUI

@MainActor
final class TodoStore: ObservableObject {
    enum Failure {
        case load(Error)
        case overwriteBlocked
        case save(Error)
        case itemDeleted
        case dataChanged

        func message(in language: AppLanguage) -> String {
            switch self {
            case .load(let error): language.text("error.load", error.localizedDescription)
            case .overwriteBlocked: language.text("error.overwrite")
            case .save(let error): language.text("error.save", error.localizedDescription)
            case .itemDeleted: language.text("error.itemDeleted")
            case .dataChanged: language.text("error.dataChanged")
            }
        }
    }

    @Published private(set) var archive = TodoArchive(items: [])
    @Published var error: Failure?
    let repository: TodoRepository
    private let now: () -> Date
    private var loadFailed = false
    private var revision: Int64 = 0
    var items: [TodoItem] { archive.items }
    var active: [TodoItem] {
        let live = items.filter { $0.deletedAt == nil }
        return live.filter(\.isPinned) + live.filter { !$0.isPinned }
    }
    var pending: [TodoItem] { active.filter { !$0.isCompleted } }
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
        repository = TodoRepository(url: url ?? root.appendingPathComponent("NotchTodo/tasks.sqlite"))
        do {
            try reload()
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
    @discardableResult
    func update(_ item: TodoItem, adding images: [TodoImageImport] = [], removing removedIDs: Set<UUID> = []) -> Bool {
        let title = item.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return false }
        guard let index = items.firstIndex(where: { $0.id == item.id && $0.deletedAt == nil }) else {
            error = .itemDeleted
            return false
        }
        var copy = items
        var updated = item
        updated.title = title
        updated.updatedAt = now()
        let existing = copy[index].images
        let removed = existing.filter { item.deletedAt != nil || removedIDs.contains($0.id) }
        let retained = item.deletedAt == nil ? existing.filter { !removedIDs.contains($0.id) } : []
        let imports = updated.deletedAt == nil ? images.filter { image in
            !existing.contains { $0.id == image.attachment.id }
        } : []
        updated.images = retained + imports.map(\.attachment)
        copy[index] = updated
        var next = archive
        next.items = copy
        return commitArchive(next, importing: imports, removing: removed)
    }
    func toggle(_ item: TodoItem) { var copy = item; copy.isCompleted.toggle(); update(copy) }
    func pin(_ item: TodoItem) { var copy = item; copy.isPinned.toggle(); update(copy) }
    @discardableResult
    func delete(_ item: TodoItem) -> Bool {
        guard var current = active.first(where: { $0.id == item.id }) else { return true }
        current.deletedAt = now()
        return update(current)
    }
    func addExamples(in language: AppLanguage) {
        _ = add(title: language.text("examples.goalTitle"), notes: language.text("examples.goalNotes"))
        _ = add(title: language.text("examples.mathTitle"), notes: language.text("examples.mathNotes"))
    }
    private func commit(_ next: [TodoItem]) -> Bool {
        var updated = archive
        updated.items = next
        return commitArchive(updated)
    }
    private func commitArchive(_ updated: TodoArchive, importing images: [TodoImageImport] = [],
                               removing removed: [TodoImageAttachment] = []) -> Bool {
        guard !loadFailed else { error = .overwriteBlocked; return false }
        var next = updated
        Self.validateFocus(in: &next)
        do {
            revision = try repository.save(next, revision: revision, importing: images, removing: removed)
            archive = next
            return true
        } catch is TodoRepository.WriteConflict {
            do {
                try reload()
                error = .dataChanged
            } catch {
                loadFailed = true
                self.error = .load(error)
            }
        } catch {
            self.error = .save(error)
        }
        return false
    }
    private func reload() throws {
        var (loaded, revision) = try repository.load()
        Self.validateFocus(in: &loaded)
        self.revision = revision
        archive = loaded
    }
    private static func validateFocus(in archive: inout TodoArchive) {
        if let focus = archive.focus,
           !archive.items.contains(where: { $0.id == focus.taskID && !$0.isCompleted && $0.deletedAt == nil }) {
            archive.focus = nil
        }
    }
}

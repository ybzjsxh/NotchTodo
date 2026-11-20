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

    @Published private(set) var items: [TodoItem] = []
    @Published var error: Failure?
    private let repository: TodoRepository
    private var loadFailed = false
    var active: [TodoItem] {
        let live = items.filter { $0.deletedAt == nil }
        return live.filter(\.isPinned) + live.filter { !$0.isPinned }
    }
    var remaining: Int { active.filter { !$0.isCompleted }.count }

    init(url: URL? = nil) {
        let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        repository = TodoRepository(url: url ?? root.appendingPathComponent("NotchTodo/tasks.json"))
        do { items = try repository.load() }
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
        guard !loadFailed else { error = .overwriteBlocked; return false }
        do { try repository.save(next); items = next; return true }
        catch { self.error = .save(error); return false }
    }
}

import SwiftUI

@MainActor
final class TodoStore: ObservableObject {
    @Published private(set) var items: [TodoItem] = []
    @Published var error: String?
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
            self.error = "无法读取待办数据。原文件已保留，暂时禁止覆盖。\n\(error.localizedDescription)"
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
    func addExamples() {
        _ = add(title: "把想法留在刘海里", notes: "## 今天的小目标\n\n- [ ] 写下一个想法\n- [ ] 完成最重要的一件事\n\n支持 **Markdown**、`代码`、列表与公式。\n\n> 点击右上角的铅笔开始编辑。")
        _ = add(title: "复习一个漂亮的公式", notes: #"行内公式：$E = mc^2$。"# + "\n\n$$\n" + #"\int_0^1 x^2\,dx = \frac{1}{3}"# + "\n$$\n\n| 内容 | 状态 |\n| --- | --- |\n| Markdown | 可离线预览 |\n| LaTeX | 可离线预览 |")
    }
    private func commit(_ next: [TodoItem]) -> Bool {
        guard !loadFailed else { error = "数据文件读取失败，已阻止覆盖。请先备份并检查 tasks.json。"; return false }
        do { try repository.save(next); items = next; return true }
        catch { self.error = "保存失败，修改尚未写入磁盘：\(error.localizedDescription)"; return false }
    }
}

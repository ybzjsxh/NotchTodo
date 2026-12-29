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
    /// The most recent finished session, kept briefly so the list and notch can confirm
    /// that the elapsed time was recorded instead of silently disappearing.
    @Published private(set) var lastFocusSummary: FocusSummary? = nil
    lazy var cloudSync = TodoCloudSync(store: self)
    let repository: TodoRepository
    private let usesDefaultLocation: Bool
    private let now: () -> Date
    private var loadFailed = false
    private var revision: Int64 = 0
    private var focusSummaryToken = 0
    var items: [TodoItem] { archive.items }
    var active: [TodoItem] {
        let live = items.filter { $0.deletedAt == nil }
        return live.filter(\.isPinned) + live.filter { !$0.isPinned }
    }
    var pending: [TodoItem] { active.filter { !$0.isCompleted } }
    var completed: [TodoItem] { active.filter(\.isCompleted) }
    var remaining: Int { pending.count }
    var completedCount: Int { completed.count }
    var currentTask: TodoItem? { items.first { $0.id == archive.focus?.taskID } }
    /// Soonest pending to-do with a date, shown in the closed notch when no focus task runs.
    var nextUp: TodoItem? { TodoItem.nextUp(in: pending) }
    var isCurrentTaskPaused: Bool { archive.focus?.isPaused == true }
    var nextTask: TodoItem? {
        let tasks = pending
        guard tasks.count > 1, let index = tasks.firstIndex(where: { $0.id == archive.focus?.taskID }) else { return nil }
        return tasks[(index + 1) % tasks.count]
    }

    init(url: URL? = nil, now: @escaping () -> Date = Date.init) {
        self.now = now
        usesDefaultLocation = url == nil
        let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        repository = TodoRepository(url: url ?? root.appendingPathComponent("NotchTodo/tasks.sqlite"))
        do {
            try reload()
            // A quit during the undo window leaves blobs behind; the next launch drops them.
            discardImagesFromTombstones()
            materializeRecurring()
            if url == nil, archive.cloudEnabled == true { cloudSync.schedule() }
        }
        catch {
            loadFailed = true
            self.error = .load(error)
        }
    }
    /// Adds a to-do from quick-add text, reading a leading date/time and repeat rule out of it.
    @discardableResult
    func add(title: String, notes: String = "") -> UUID? {
        let raw = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return nil }
        let parsed = TodoQuickAddParser.parse(raw, now: now())
        var item = TodoItem(title: parsed.title, notes: notes)
        item.dueDate = parsed.dueDate
        item.recurrence = parsed.recurrence
        if item.recurrence != nil { item.seriesID = item.id }
        if archive.cloud != nil {
            item.cloudOrder = min(-item.createdAt.timeIntervalSinceReferenceDate, (items.first?.cloudOrder ?? 0) - 1)
        }
        return commit([item] + items) ? item.id : nil
    }
    func startTask(_ id: UUID) {
        guard pending.contains(where: { $0.id == id }) else { return }
        if let focus = archive.focus, focus.taskID == id {
            if focus.isPaused { toggleTaskPause() }
            return
        }
        let date = now()
        var next = archive
        var summary: FocusSummary?
        if let focus = next.focus, focus.taskID != id {
            // Switching tasks starts from zero, but the previous segment has to be
            // recorded first or its time would vanish with the old focus pointer.
            summary = Self.settleFocus(in: &next, at: date, reason: .switched)
        }
        next.focus = TodoFocus(taskID: id, startedAt: date)
        if commitArchive(next) { announce(summary) }
    }
    func toggleTaskPause() {
        guard var focus = archive.focus else { return }
        let date = now()
        if focus.isPaused { focus.resume(at: date) } else { focus.pause(at: date) }
        var next = archive
        next.focus = focus
        _ = commitArchive(next)
    }
    /// Ends the current focus without completing the task, recording the elapsed time
    /// before the notch, list card and Live Activity all fall back to the pending count.
    func endFocus() {
        guard archive.focus != nil else { return }
        var next = archive
        let summary = Self.settleFocus(in: &next, at: now(), reason: .stopped)
        if commitArchive(next) { announce(summary) }
    }
    func dismissFocusSummary() {
        focusSummaryToken += 1
        lastFocusSummary = nil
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
        for (slot, var item) in zip(slots, group) {
            item.cloudOrder = items[slot].cloudOrder
            next[slot] = item
        }
        // Concurrent inserts may share a rank. Split ties before storing a manual move.
        if archive.cloud != nil && Set(next.compactMap(\.cloudOrder)).count != next.count {
            var ordered = archive
            ordered.items = next
            ordered.prepareCloudOrder()
            return commitArchive(ordered)
        }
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
        let updatedAt = now()
        updated.cloudOrder = copy[index].cloudOrder
        updated.title = title
        updated.updatedAt = updatedAt
        if updated.recurrence != nil {
            if updated.seriesID == nil { updated.seriesID = updated.id }
        } else {
            updated.seriesID = nil
        }
        // Completion time belongs to the moment the box was checked, not to later edits.
        // The editor and older archives can hand us a completed item without one.
        if updated.isCompleted {
            if !copy[index].isCompleted {
                updated.completedAt = updatedAt
            } else if updated.completedAt == nil {
                updated.completedAt = copy[index].completionDate ?? updatedAt
            }
        } else {
            updated.completedAt = nil
        }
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
    func toggle(_ item: TodoItem) {
        guard let index = items.firstIndex(where: { $0.id == item.id && $0.deletedAt == nil }) else { return }
        var copy = items[index]
        let date = now()
        copy.isCompleted.toggle()
        copy.completedAt = copy.isCompleted ? date : nil
        if update(copy), copy.isCompleted {
            // Completing yesterday's overdue occurrence can make today's occurrence
            // due immediately; generate it only when its own calendar day has arrived.
            materializeRecurring(now: date)
        }
    }

    /// Creates the next pending item of each repeating series once the new occurrence's
    /// calendar day arrives. Until then the completed occurrence stays checked off and
    /// is the only row shown for that series, so checking off never spawns a duplicate.
    @discardableResult
    func materializeRecurring(now date: Date? = nil) -> Bool {
        let current = date ?? now()
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: current)
        let repeating = items.filter { $0.deletedAt == nil && $0.recurrence != nil }
        guard !repeating.isEmpty else { return false }
        var groups: [UUID: [TodoItem]] = [:]
        for item in repeating {
            groups[item.seriesID ?? item.id, default: []].append(item)
        }
        var nextItems = items
        var changed = false
        for (series, group) in groups {
            // The active occurrence is still open; wait until it is checked off.
            guard !group.contains(where: { !$0.isCompleted }) else { continue }
            guard let latest = group.max(by: { lhs, rhs in
                let left = lhs.dueDate ?? .distantPast
                let right = rhs.dueDate ?? .distantPast
                if left != right { return left < right }
                return lhs.createdAt < rhs.createdAt
            }) else { continue }
            guard let successor = latest.nextOccurrenceItem(now: current, calendar: calendar),
                  let nextDue = successor.dueDate,
                  calendar.startOfDay(for: nextDue) <= today else { continue }
            // Only the newest occurrence carries the rule; older ones stay as history.
            for index in nextItems.indices where nextItems[index].deletedAt == nil
                && nextItems[index].isCompleted
                && (nextItems[index].seriesID ?? nextItems[index].id) == series {
                nextItems[index].recurrence = nil
                nextItems[index].seriesID = nil
            }
            var pending = successor
            if archive.cloud != nil {
                pending.cloudOrder = min(-pending.createdAt.timeIntervalSinceReferenceDate,
                                         (nextItems.first?.cloudOrder ?? 0) - 1)
            }
            nextItems.insert(pending, at: 0)
            changed = true
        }
        guard changed else { return false }
        var updated = archive
        updated.items = nextItems
        return commitArchive(updated)
    }
    /// Re-reads the database after another process (the MCP helper) wrote to it.
    func reloadFromDisk() {
        do {
            try reload()
            materializeRecurring()
            if usesDefaultLocation, archive.cloudEnabled == true { cloudSync.schedule(after: 1) }
        } catch {
            self.error = .load(error)
        }
    }
    func pin(_ item: TodoItem) { var copy = item; copy.isPinned.toggle(); update(copy) }
    /// Moves finished to-dos into the archive with a tombstone so the deletion reaches other
    /// devices. Returns the cleared items so the caller can offer an undo.
    @discardableResult
    func clearCompleted(before cutoff: Date? = nil) -> [TodoItem] {
        let victims = completed.filter { item in
            guard let cutoff else { return true }
            guard let date = item.completionDate else { return false }
            return date < cutoff
        }
        guard !victims.isEmpty else { return [] }
        let ids = Set(victims.map(\.id))
        let date = now()
        var next = items
        for index in next.indices where ids.contains(next[index].id) {
            // Pin the fallback date before the tombstone moves `updatedAt`.
            if next[index].completedAt == nil { next[index].completedAt = next[index].updatedAt }
            next[index].deletedAt = date
            next[index].updatedAt = date
        }
        // Images stay with the tombstone through the undo window, then the scheduled
        // cleanup drops them; the text tombstone remains so the deletion still syncs.
        guard commit(next) else { return [] }
        scheduleImageRelease(for: ids, deletedAt: date)
        return victims
    }
    /// Drops image blobs from cleared tombstones after the undo window. The text tombstone
    /// stays in place so the deletion still reaches other devices. `deletionDate` scopes a
    /// scheduled release to the batch that scheduled it, so a later clear or undo is untouched.
    @discardableResult
    func discardImages(of ids: Set<UUID>, deletedAt deletionDate: Date? = nil) -> Bool {
        let (next, removed) = archiveWithoutImages(of: ids, deletedAt: deletionDate)
        guard !removed.isEmpty else { return false }
        return commitArchive(next, removing: removed)
    }
    /// Runs on launch for blobs left behind by a quit during the undo window. Maintenance
    /// failures stay quiet; the next launch tries again.
    private func discardImagesFromTombstones() {
        let ids = Set(archive.items.filter { $0.deletedAt != nil && !$0.images.isEmpty }.map(\.id))
        let (next, removed) = archiveWithoutImages(of: ids, deletedAt: nil)
        guard !removed.isEmpty else { return }
        guard let saved = try? repository.save(next, revision: revision, removing: removed) else { return }
        revision = saved
        archive = next
    }
    private func archiveWithoutImages(of ids: Set<UUID>,
                                      deletedAt deletionDate: Date?) -> (TodoArchive, [TodoImageAttachment]) {
        var next = archive
        var removed: [TodoImageAttachment] = []
        for index in next.items.indices {
            guard ids.contains(next.items[index].id), let tombstoneDate = next.items[index].deletedAt,
                  deletionDate == nil || tombstoneDate == deletionDate else { continue }
            removed.append(contentsOf: next.items[index].images)
            next.items[index].images = []
        }
        return (next, removed)
    }
    private func scheduleImageRelease(for ids: Set<UUID>, deletedAt date: Date) {
        Task { [weak self] in
            // Outlast the eight-second undo row before reclaiming the blobs.
            try? await Task.sleep(for: .seconds(10))
            guard !Task.isCancelled else { return }
            self?.discardImages(of: ids, deletedAt: date)
        }
    }
    /// Puts a cleared batch back in place, keeping it completed.
    func restore(_ restored: [TodoItem]) {
        let ids = Set(restored.map(\.id))
        guard !ids.isEmpty else { return }
        let date = now()
        var next = items
        var changed = false
        for index in next.indices where ids.contains(next[index].id) && next[index].deletedAt != nil {
            next[index].deletedAt = nil
            next[index].updatedAt = date
            changed = true
        }
        if changed { _ = commit(next) }
    }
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
    @discardableResult
    func configureSync(provider: TodoSyncProvider, endpoint: WebDAVEndpoint?) -> Bool {
        var next = archive
        next.syncProvider = provider
        next.webDAV = endpoint
        if next.destinationKey != archive.destinationKey {
            var inactive = archive.inactiveCloudStates ?? [:]
            if let key = archive.destinationKey, let state = archive.cloud { inactive[key] = state }
            next.cloud = next.destinationKey.flatMap { inactive.removeValue(forKey: $0) }
            next.inactiveCloudStates = inactive
            // Keep the switch on: the user explicitly chose another service. The old
            // service's progress is parked above, and the new destination starts from
            // its own token (or from scratch for a newly configured server).
        }
        guard commitArchive(next) else { return false }
        cloudSync.stop()
        cloudSync.schedule()
        return true
    }

    func setCloudEnabled(_ enabled: Bool) {
        var next = archive
        next.cloudEnabled = enabled
        guard commitArchive(next) else { return }
        if !enabled { cloudSync.stop() }
    }

    func persistCloud(_ next: TodoArchive, downloaded: [UUID: Data] = [:], removing: [TodoImageAttachment] = []) throws {
        guard commitArchive(next, removing: removing, downloaded: downloaded, fromCloud: true) else {
            throw TodoCloudError.localWrite
        }
    }

    private func commit(_ next: [TodoItem]) -> Bool {
        var updated = archive
        updated.items = next
        return commitArchive(updated)
    }
    private func commitArchive(_ updated: TodoArchive, importing images: [TodoImageImport] = [],
                               removing removed: [TodoImageAttachment] = [], downloaded: [UUID: Data] = [:],
                               fromCloud: Bool = false) -> Bool {
        guard !loadFailed else { error = .overwriteBlocked; return false }
        var next = updated
        // Completion, deletion and a remote merge can all invalidate the focus task.
        // Settle it here, before `validateFocus` drops the pointer, so no exit path
        // silently discards the elapsed time.
        let settlement = Self.settleFocus(in: &next, at: now(), reason: nil)
        Self.validateFocus(in: &next)
        do {
            revision = try repository.save(next, revision: revision, importing: images, removing: removed, downloaded: downloaded)
            archive = next
            if let settlement { announce(settlement) }
            if !fromCloud && next.cloudEnabled == true { cloudSync.schedule(after: 1) }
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
    private func announce(_ summary: FocusSummary?) {
        guard let summary, summary.reason != .deleted,
              summary.seconds >= 1, !summary.taskTitle.isEmpty else { return }
        lastFocusSummary = summary
        focusSummaryToken += 1
        let token = focusSummaryToken
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(4))
            guard let self, self.focusSummaryToken == token else { return }
            self.lastFocusSummary = nil
        }
    }
    /// Records the current focus time into the item and clears the pointer. `reason` is
    /// explicit for stop/switch; a nil reason only settles when the task itself is no
    /// longer focusable (completed, deleted or gone), which is the completion/remote path.
    private static func settleFocus(in archive: inout TodoArchive, at date: Date,
                                    reason: FocusEndReason?) -> FocusSummary? {
        guard let focus = archive.focus else { return nil }
        guard let index = archive.items.firstIndex(where: { $0.id == focus.taskID }) else {
            let elapsed = focus.elapsed(at: date)
            archive.focus = nil
            guard let reason else { return nil }
            return FocusSummary(taskTitle: "", seconds: elapsed, reason: reason)
        }
        let item = archive.items[index]
        guard reason != nil || item.isCompleted || item.deletedAt != nil else { return nil }
        let elapsed = focus.elapsed(at: date)
        if elapsed > 0 {
            archive.items[index].focusSeconds = (item.focusSeconds ?? 0) + elapsed
        }
        archive.focus = nil
        let resolved: FocusEndReason
        if let reason {
            resolved = reason
        } else if item.isCompleted {
            resolved = .completed
        } else {
            resolved = .deleted
        }
        return FocusSummary(taskTitle: item.title, seconds: elapsed, reason: resolved)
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

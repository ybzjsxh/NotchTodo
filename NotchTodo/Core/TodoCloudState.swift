import Foundation

/// The last acknowledged server version is the merge base and the conditional-write token.
struct TodoCloudState: Codable {
    struct Record: Codable {
        var item: TodoItem
        var systemFields: Data
    }

    let account: String
    var changeToken: Data?
    var records: [String: Record] = [:]
}

extension TodoArchive {
    /// Older archives store their manual order only in the array.
    mutating func prepareCloudOrder() {
        let first = items.map { -$0.createdAt.timeIntervalSinceReferenceDate }.min() ?? 0
        for index in items.indices {
            items[index].cloudOrder = first + Double(index)
        }
    }

    mutating func mergeCloudRecord(_ record: TodoCloudState.Record, conflictTitle: (String) -> String) {
        let remote = record.item
        let key = remote.id.uuidString
        let base = cloud?.records[key]?.item
        defer { cloud?.records[key] = record }
        guard let index = items.firstIndex(where: { $0.id == remote.id }) else {
            items.append(remote)
            return
        }
        let local = items[index]
        if local == remote || base == remote { return }
        if local == base { items[index] = remote; return }

        func copy(_ source: TodoItem) -> TodoItem {
            var copy = source
            copy.id = UUID()
            copy.title = conflictTitle(source.title)
            return copy
        }
        if local.deletedAt != nil || remote.deletedAt != nil {
            // Deletion wins for the original ID. Preserve edits made since the common base.
            let live = local.deletedAt == nil ? local : remote
            if base != nil, live.deletedAt == nil, live != base { items.append(copy(live)) }
            items[index] = remote.deletedAt != nil ? remote : local
            return
        }

        let localNoteChanged = local.notes != base?.notes || local.images != base?.images
        let remoteNoteChanged = remote.notes != base?.notes || remote.images != base?.images
        let notesConflict = localNoteChanged && remoteNoteChanged &&
            (local.notes != remote.notes || local.images != remote.images)
        let titleConflict = local.title != base?.title && remote.title != base?.title && local.title != remote.title
        if notesConflict || titleConflict {
            items[index] = remote
            items.append(copy(local))
            return
        }
        var merged = remote
        if local.title != base?.title { merged.title = local.title }
        if localNoteChanged { merged.notes = local.notes; merged.images = local.images }
        if local.isCompleted != base?.isCompleted {
            merged.isCompleted = local.isCompleted
            // The completion timestamp travels with the flag; a reopened item clears both.
            merged.completedAt = local.completedAt
        }
        if local.isPinned != base?.isPinned { merged.isPinned = local.isPinned }
        if local.cloudOrder != base?.cloudOrder { merged.cloudOrder = local.cloudOrder }
        merged.updatedAt = max(local.updatedAt, remote.updatedAt)
        items[index] = merged
    }

    mutating func sortByCloudOrder() {
        items.sort {
            let a = $0.cloudOrder ?? 0
            let b = $1.cloudOrder ?? 0
            return a == b ? $0.id.uuidString < $1.id.uuidString : a < b
        }
    }
}

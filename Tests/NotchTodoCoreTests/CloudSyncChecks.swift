import CloudKit
import Foundation

/// Models the two CloudKit guarantees the merge needs: change tokens and conditional writes.
private actor TestCloud: TodoCloudService {
    private var revisions: [UUID: Int] = [:]
    private var payloads: [UUID: TodoCloudPayload] = [:]
    private var clock = 0
    private var user = "first"
    private var online = true
    private var onSave: (@MainActor @Sendable () -> Void)?
    func setOnline(_ online: Bool) { self.online = online }
    func duringNextSave(_ action: @escaping @MainActor @Sendable () -> Void) { onSave = action }
    private var rejectNextWrite = false

    func changeAccount() { user = "second" }
    func simulateWriteRace() { rejectNextWrite = true }
    func account() throws -> String {
        guard online else { throw CKError(.networkUnavailable) }
        return user
    }
    func openZone(for account: String, createIfMissing: Bool) {}
    private func token(_ version: Int) -> Data { Data(String(version).utf8) }

    func changes(for account: String, after cursor: Data?) throws -> TodoCloudPage {
        let since = cursor.flatMap { Int(String(decoding: $0, as: UTF8.self)) } ?? 0
        let pending = revisions.filter { $0.value > since }.sorted { $0.value < $1.value }
        guard let (id, version) = pending.first, let payload = payloads[id] else {
            return .init(records: [], images: [:], deletions: [], token: token(clock), more: false)
        }
        return .init(records: [.init(item: payload.item, systemFields: token(version))], images: payload.images,
                     deletions: [], token: token(version), more: pending.count > 1)
    }

    func save(_ item: TodoItem, fields: Data?, for account: String, from repository: TodoRepository) async throws -> Data {
        guard !rejectNextWrite, revisions[item.id].map(token) == fields else {
            rejectNextWrite = false
            throw CKError(.serverRecordChanged)
        }
        var images: [UUID: Data] = [:]
        for image in item.images { images[image.id] = try repository.imageData(for: image.id) }
        let payload = TodoCloudPayload(item: item, images: images)
        let data = try PropertyListEncoder().encode(payload)
        let decoded = try PropertyListDecoder().decode(TodoCloudPayload.self, from: data)
        try decoded.validate(id: item.id.uuidString)
        clock += 1
        payloads[item.id] = decoded
        revisions[item.id] = clock
        let saved = token(clock)
        let action = onSave
        onSave = nil
        await action?()
        return saved
    }
}

extension CoreChecks {
    @MainActor static func checkCloudSync(in root: URL) async throws {
        let aURL = root.appendingPathComponent("mac.sqlite")
        let bURL = root.appendingPathComponent("phone.sqlite")
        let server = TestCloud()
        func sync(_ device: TodoStore) async throws {
            try await TodoCloudSync(store: device, service: server).synchronize(device)
        }
        let a = TodoStore(url: aURL)
        var b = TodoStore(url: bURL)
        let sharedID = a.add(title: "Shared", notes: "Base")!
        let secondID = a.add(title: "Second")!
        let otherID = b.add(title: "Phone only")!
        let image = TodoImageAttachment(id: UUID(), name: "sample.png")
        let bytes = Data([1, 2, 3])
        var seeded = a.archive
        seeded.items[1].images = [image]
        try a.persistCloud(seeded, downloaded: [image.id: bytes])
        try await sync(a)
        try await sync(b)
        try await sync(a)
        precondition(a.items == b.items && a.items.count == 3)
        let downloaded = try b.repository.imageData(for: image.id)
        precondition(downloaded == bytes)

        func item(_ id: UUID, _ device: TodoStore) -> TodoItem {
            device.items.first { $0.id == id }!
        }
        let visible = Set(a.items.map(\.id))
        precondition(a.move(sharedID, to: secondID, visibleIDs: visible))
        a.pin(item(otherID, a))
        a.startTask(sharedID)
        try await sync(a)
        try await sync(b)
        precondition(b.items == a.items && b.currentTask == nil)
        b.toggle(item(secondID, b))
        try await sync(b)
        try await sync(a)
        precondition(item(secondID, a).isCompleted)
        precondition(item(secondID, a).completedAt == item(secondID, b).completedAt)

        var left = item(sharedID, a)
        var right = item(sharedID, b)
        left.notes = "Mac edit"
        right.notes = "Offline phone edit"
        precondition(a.update(left) && b.update(right))
        b = TodoStore(url: bURL)
        try await sync(a)
        try await sync(b)
        try await sync(a)
        let conflict = b.active.first { $0.notes == right.notes }!
        precondition(conflict.id != sharedID && item(sharedID, b).notes == left.notes)
        precondition(b.items == a.items && conflict.images == [image])

        precondition(b.delete(item(sharedID, b)))
        try await sync(b)
        try await sync(a)
        let sharedBytes = try a.repository.imageData(for: image.id)
        precondition(item(sharedID, a).deletedAt != nil && sharedBytes == bytes)
        precondition(a.delete(item(conflict.id, a)))
        await server.simulateWriteRace()
        do {
            try await sync(a)
            preconditionFailure("A conditional write should fail")
        } catch let error as CKError { precondition(error.code == .serverRecordChanged) }
        try await sync(TodoStore(url: aURL))
        try await sync(b)
        let removed = try b.repository.imageData(for: image.id)
        precondition(removed == nil && item(conflict.id, b).deletedAt != nil)
        // Edits made during a suspended upload must still be dirty after its ACK.
        let reopened = TodoStore(url: aURL)
        reopened.pin(item(secondID, reopened))
        await server.duringNextSave {
            var changed = reopened.items.first { $0.id == secondID }!
            changed.notes = "Typed during upload"
            precondition(reopened.update(changed))
        }
        try await sync(reopened)
        let restarted = TodoStore(url: aURL)
        precondition(restarted.archive.cloud?.records[secondID.uuidString]?.item.notes != item(secondID, restarted).notes)
        try await sync(restarted)
        try await sync(b)
        precondition(item(secondID, b).notes == "Typed during upload")

        // Exercise the settings switch, automatic scheduler, offline failure and manual retry.
        b.cloudSync = TodoCloudSync(store: b, service: server)
        await server.setOnline(false)
        b.setCloudEnabled(true)
        let offlineID = b.add(title: "Saved without a network")!
        b.cloudSync.schedule()
        func waitFor(_ condition: () -> Bool) async throws {
            for _ in 0..<500 {
                if condition() { return }
                try await Task.sleep(for: .milliseconds(10))
            }
            preconditionFailure("Timed out waiting for sync status")
        }
        try await waitFor { if case .failed = b.cloudSync.status { return true }; return false }
        precondition(TodoStore(url: bURL).archive.cloudEnabled == true)
        await server.setOnline(true)
        b.cloudSync.editorOpened()
        b.cloudSync.schedule()
        precondition(b.cloudSync.status == .editing)
        b.cloudSync.editorClosed()
        try await waitFor { b.cloudSync.status == .current }
        try await sync(restarted)
        precondition(restarted.active.contains { $0.id == offlineID })
        b.setCloudEnabled(false)
        precondition(TodoStore(url: bURL).archive.cloudEnabled == false)
        await server.changeAccount()
        _ = b.add(title: "Private offline edit")
        do {
            try await sync(b)
            preconditionFailure("A second account must not receive local items")
        } catch TodoCloudError.differentAccount {}
        precondition(TodoStore(url: bURL).active.contains { $0.title == "Private offline edit" })
        print("PASS: two SQLite replicas, paginated cloud changes, attachments, ordering, offline conflicts, deletion, write retries and account isolation")
    }
}

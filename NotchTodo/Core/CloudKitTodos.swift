import CloudKit
import CryptoKit
import Foundation
#if os(macOS)
import Security
#endif

struct TodoCloudPage {
    var records: [TodoCloudState.Record]
    var images: [UUID: Data]
    var deletions: [UUID]
    /// Files that used to exist but are now missing from the remote store. They are restored
    /// from local copies on the next upload pass; they are never treated as deletions.
    var missing: [UUID] = []
    var token: Data
    var more: Bool
}

protocol TodoCloudService {
    func account() async throws -> String
    func openZone(for account: String, createIfMissing: Bool) async throws
    func changes(for account: String, after token: Data?) async throws -> TodoCloudPage
    func save(_ item: TodoItem, fields: Data?, for account: String, from repository: TodoRepository) async throws -> Data
}

enum TodoCloudError: Error {
    case signature, signedOut, differentAccount, localWrite, payloadTooLarge
}

/// Metadata and image bytes travel together so recipients never see a half-downloaded note.
struct TodoCloudPayload: Codable {
    // Both transports carry the same payload. WebDAV reads one plist into memory;
    // CloudKit stores it as a CKAsset. The same limits keep either path from accepting
    // an item that is too large to merge or to decode safely.
    static let maxImages = 64
    static let maxImageBytes = 16 * 1024 * 1024
    static let maxTotalImageBytes = 64 * 1024 * 1024
    static let maxNotesBytes = 2 * 1024 * 1024
    static let maxTitleBytes = 4 * 1024
    static let maxImageNameBytes = 255
    static let maxPayloadBytes = maxTotalImageBytes + 8 * 1024 * 1024

    var version = 1
    let item: TodoItem
    let images: [UUID: Data]

    /// Structural and size checks shared by iCloud and WebDAV. Every client must reject
    /// an oversized item before it is uploaded; accepting it in one transport only moves
    /// the failure to another device.
    func validate(id: String) throws {
        let ids = item.images.map(\.id)
        guard version == 1, item.id.uuidString == id, item.cloudOrder?.isFinite == true,
              item.createdAt.timeIntervalSince1970.isFinite,
              item.updatedAt.timeIntervalSince1970.isFinite,
              item.deletedAt.map({ $0.timeIntervalSince1970.isFinite }) ?? true,
              item.dueDate.map({ $0.timeIntervalSince1970.isFinite }) ?? true,
              ids.count == Set(ids).count, Set(images.keys) == Set(ids),
              images.values.allSatisfy({ !$0.isEmpty }) else { throw CocoaError(.fileReadCorruptFile) }
        let totalImageBytes = images.values.reduce(0) { $0 + $1.count }
        guard item.title.utf8.count <= Self.maxTitleBytes,
              item.notes.utf8.count <= Self.maxNotesBytes,
              item.images.count <= Self.maxImages,
              item.images.allSatisfy({ $0.name.utf8.count <= Self.maxImageNameBytes }),
              images.values.allSatisfy({ $0.count <= Self.maxImageBytes }),
              totalImageBytes <= Self.maxTotalImageBytes else { throw TodoCloudError.payloadTooLarge }
    }
}

actor CloudKitTodos: TodoCloudService {
    private static let recordType = "TodoV1"
    private var container: CKContainer?
    private func signedContainer() throws -> CKContainer {
        if let container { return container }
        // CloudKit can raise an Objective-C exception when called by an unsigned demo.
        guard Bundle.main.object(forInfoDictionaryKey: "NotchTodoCloudSigningAllowed") as? String == "YES",
              let bundleID = Bundle.main.bundleIdentifier else { throw TodoCloudError.signature }
        let identifier = "iCloud." + bundleID
        #if os(macOS)
        guard let task = SecTaskCreateFromSelf(nil),
              let ids = SecTaskCopyValueForEntitlement(task, "com.apple.developer.icloud-container-identifiers" as CFString, nil) as? [String],
              ids.contains(identifier) else { throw TodoCloudError.signature }
        #endif
        #if os(iOS)
        guard let entitlementFile = Bundle.main.object(forInfoDictionaryKey: "NotchTodoEntitlementsFile") as? String,
              !entitlementFile.isEmpty else { throw TodoCloudError.signature }
        #endif
        let result = CKContainer(identifier: identifier)
        container = result
        return result
    }

    func account() async throws -> String {
        let container = try signedContainer()
        guard try await container.accountStatus() == .available else { throw TodoCloudError.signedOut }
        return try await container.userRecordID().recordName
    }

    private func zoneID(_ account: String) -> CKRecordZone.ID {
        // Account-specific zone names also fence an in-flight write during an account switch.
        let digest = SHA256.hash(data: Data(account.utf8)).map { String(format: "%02x", $0) }.joined()
        return CKRecordZone.ID(zoneName: "Todos-" + digest, ownerName: CKCurrentUserDefaultName)
    }

    func openZone(for account: String, createIfMissing: Bool) async throws {
        let db = try signedContainer().privateCloudDatabase
        let id = zoneID(account)
        do {
            _ = try await db.recordZone(for: id)
        } catch let error as CKError where createIfMissing && error.code == .zoneNotFound {
            guard try await self.account() == account else { throw TodoCloudError.differentAccount }
            _ = try await db.save(CKRecordZone(zoneID: id))
        }
    }

    private func fields(of record: CKRecord) -> Data {
        let coder = NSKeyedArchiver(requiringSecureCoding: true)
        record.encodeSystemFields(with: coder)
        coder.finishEncoding()
        return coder.encodedData
    }

    func changes(for account: String, after token: Data?) async throws -> TodoCloudPage {
        let db = try signedContainer().privateCloudDatabase
        let cursor = try token.map { bytes in
            guard let cursor = try NSKeyedUnarchiver.unarchivedObject(ofClass: CKServerChangeToken.self, from: bytes)
            else { throw CocoaError(.fileReadCorruptFile) }
            return cursor
        }
        let page = try await db.recordZoneChanges(inZoneWith: zoneID(account), since: cursor, resultsLimit: 5)
        var records: [TodoCloudState.Record] = []
        var images: [UUID: Data] = [:]
        for result in page.modificationResultsByID.values {
            let record = try result.get().record
            guard record.recordType == Self.recordType else { continue }
            guard let url = (record["payload"] as? CKAsset)?.fileURL else { throw CocoaError(.fileReadCorruptFile) }
            let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize
            guard let size, size <= TodoCloudPayload.maxPayloadBytes else { throw TodoCloudError.payloadTooLarge }
            let payload = try PropertyListDecoder().decode(TodoCloudPayload.self, from: Data(contentsOf: url))
            try payload.validate(id: record.recordID.recordName)
            records.append(.init(item: payload.item, systemFields: fields(of: record)))
            images.merge(payload.images) { current, _ in current }
        }
        let deletions = page.deletions.filter { $0.recordType == Self.recordType }
            .compactMap { UUID(uuidString: $0.recordID.recordName) }
        return TodoCloudPage(records: records, images: images, deletions: deletions,
                             token: try NSKeyedArchiver.archivedData(withRootObject: page.changeToken, requiringSecureCoding: true),
                             more: page.moreComing)
    }

    func save(_ item: TodoItem, fields: Data?, for account: String, from repository: TodoRepository) async throws -> Data {
        let db = try signedContainer().privateCloudDatabase
        let id = CKRecord.ID(recordName: item.id.uuidString, zoneID: zoneID(account))
        let record: CKRecord
        if let fields {
            let coder = try NSKeyedUnarchiver(forReadingFrom: fields)
            coder.requiresSecureCoding = true
            defer { coder.finishDecoding() }
            guard let decoded = CKRecord(coder: coder), decoded.recordID == id else { throw CocoaError(.fileReadCorruptFile) }
            record = decoded
        } else {
            record = CKRecord(recordType: Self.recordType, recordID: id)
        }
        var images: [UUID: Data] = [:]
        for image in item.images {
            guard let data = try repository.imageData(for: image.id) else { throw CocoaError(.fileReadNoSuchFile) }
            images[image.id] = data
        }
        let payload = TodoCloudPayload(item: item, images: images)
        try payload.validate(id: id.recordName)
        let data = try PropertyListEncoder().encode(payload)
        guard data.count <= TodoCloudPayload.maxPayloadBytes else { throw TodoCloudError.payloadTooLarge }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        try data.write(to: url, options: .atomic)
        record["payload"] = CKAsset(fileURL: url)
        guard try await self.account() == account else { throw TodoCloudError.differentAccount }
        try Task.checkCancellation()
        let result = try await db.modifyRecords(saving: [record], deleting: [], savePolicy: .ifServerRecordUnchanged)
        guard let saved = try result.saveResults[id]?.get() else { throw CocoaError(.fileWriteUnknown) }
        return self.fields(of: saved)
    }
}

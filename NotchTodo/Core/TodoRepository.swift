import Foundation
import SQLite3

struct TodoRepository: Sendable {
    let url: URL

    func load() throws -> (archive: TodoArchive, revision: Int64) {
        guard FileManager.default.fileExists(atPath: url.path) else {
            return (TodoArchive(items: []), 0)
        }
        let db = try openForWriting()
        if try schemaVersion(in: db) == 0 {
            try db.transaction { try initializeIfNeeded(db) }
        }
        guard try schemaVersion(in: db) == 1,
              let stored = try db.query("SELECT payload, revision FROM archive WHERE id = 1", row: {
                  (SQLiteDatabase.data(in: $0, column: 0), sqlite3_column_int64($0, 1))
              }) else { throw CocoaError(.fileReadCorruptFile) }
        return (try JSONDecoder().decode(TodoArchive.self, from: stored.0), stored.1)
    }

    func save(_ archive: TodoArchive, revision: Int64, importing images: [TodoImageImport] = [],
              removing removed: [TodoImageAttachment] = [], downloaded: [UUID: Data] = [:]) throws -> Int64 {
        let payload = try JSONEncoder().encode(archive)
        let db = try openForWriting()
        return try db.transaction {
            try initializeIfNeeded(db)
            try db.run("UPDATE archive SET payload = ?, revision = revision + 1 WHERE id = 1 AND revision = ?",
                       [.blob(payload), .integer(revision)])
            guard sqlite3_changes(db.handle) == 1 else { throw WriteConflict() }
            for image in images {
                let data = try Data(contentsOf: image.url, options: .mappedIfSafe)
                try db.run("INSERT INTO images (id, content) VALUES (?, ?)", [.text(image.attachment.id.uuidString), .blob(data)])
            }
            for (id, data) in downloaded {
                try db.run("INSERT OR IGNORE INTO images (id, content) VALUES (?, ?)", [.text(id.uuidString), .blob(data)])
            }
            // Conflict copies can reference the same immutable image.
            let referenced = Set(archive.items.flatMap { $0.images.map(\.id) })
            for image in removed where !referenced.contains(image.id) {
                try db.run("DELETE FROM images WHERE id = ?", [.text(image.id.uuidString)])
            }
            return revision + 1
        }
    }

    func imageData(for id: UUID) throws -> Data? {
        let db = try SQLiteDatabase(url: url, flags: SQLITE_OPEN_READONLY)
        return try db.query("SELECT content FROM images WHERE id = ?", [.text(id.uuidString)]) {
            SQLiteDatabase.data(in: $0, column: 0)
        }
    }

    struct WriteConflict: Error {}

    private func openForWriting() throws -> SQLiteDatabase {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let db = try SQLiteDatabase(url: url, flags: SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE)
        if try schemaVersion(in: db) == 0 {
            // Enable page reclamation before creating the schema in a transaction.
            try db.run("PRAGMA auto_vacuum = FULL")
        }
        return db
    }

    private func schemaVersion(in db: SQLiteDatabase) throws -> Int32? {
        try db.query("PRAGMA user_version") { sqlite3_column_int($0, 0) }
    }

    private func initializeIfNeeded(_ db: SQLiteDatabase) throws {
        switch try schemaVersion(in: db) {
        case 1: return
        case 0: break
        default: throw CocoaError(.fileReadUnknown)
        }
        try db.run("CREATE TABLE archive (id INTEGER PRIMARY KEY CHECK (id = 1), payload BLOB NOT NULL, revision INTEGER NOT NULL)")
        try db.run("CREATE TABLE images (id TEXT PRIMARY KEY NOT NULL, content BLOB NOT NULL)")
        let empty = try JSONEncoder().encode(TodoArchive(items: []))
        try db.run("INSERT INTO archive (id, payload, revision) VALUES (1, ?, 0)", [.blob(empty)])
        try db.run("PRAGMA user_version = 1")
    }
}

private final class SQLiteDatabase {
    enum Value {
        case blob(Data)
        case integer(Int64)
        case text(String)
    }

    let handle: OpaquePointer
    private static let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    init(url: URL, flags: Int32) throws {
        var handle: OpaquePointer?
        let code = sqlite3_open_v2(url.path, &handle, flags, nil)
        guard code == SQLITE_OK, let handle else {
            let error = Self.error(code, in: handle)
            sqlite3_close(handle)
            throw error
        }
        self.handle = handle
        sqlite3_busy_timeout(handle, 1_000)
    }

    deinit { sqlite3_close(handle) }

    func transaction<T>(_ work: () throws -> T) throws -> T {
        try run("BEGIN IMMEDIATE")
        do {
            let value = try work()
            try run("COMMIT")
            return value
        } catch {
            try? run("ROLLBACK")
            throw error
        }
    }

    func run(_ sql: String, _ values: [Value] = []) throws {
        try withStatement(sql, values) { statement in
            let code = sqlite3_step(statement)
            guard code == SQLITE_DONE else { throw Self.error(code, in: handle) }
        }
    }

    func query<T>(_ sql: String, _ values: [Value] = [], row: (OpaquePointer) -> T) throws -> T? {
        try withStatement(sql, values) { statement in
            switch sqlite3_step(statement) {
            case SQLITE_ROW: return row(statement)
            case SQLITE_DONE: return nil
            case let code: throw Self.error(code, in: handle)
            }
        }
    }

    static func data(in statement: OpaquePointer, column: Int32) -> Data {
        guard let bytes = sqlite3_column_blob(statement, column) else { return Data() }
        return Data(bytes: bytes, count: Int(sqlite3_column_bytes(statement, column)))
    }

    private func withStatement<T>(_ sql: String, _ values: [Value], _ work: (OpaquePointer) throws -> T) throws -> T {
        var statement: OpaquePointer?
        let prepared = sqlite3_prepare_v2(handle, sql, -1, &statement, nil)
        defer { sqlite3_finalize(statement) }
        guard prepared == SQLITE_OK, let statement else { throw Self.error(prepared, in: handle) }
        for (offset, value) in values.enumerated() {
            let index = Int32(offset + 1)
            let code: Int32
            switch value {
            case .blob(let data):
                code = data.withUnsafeBytes {
                    sqlite3_bind_blob64(statement, index, $0.baseAddress, UInt64($0.count), Self.transient)
                }
            case .integer(let integer):
                code = sqlite3_bind_int64(statement, index, integer)
            case .text(let text):
                code = sqlite3_bind_text(statement, index, text, -1, Self.transient)
            }
            guard code == SQLITE_OK else { throw Self.error(code, in: handle) }
        }
        return try work(statement)
    }

    private static func error(_ code: Int32, in handle: OpaquePointer?) -> Error {
        let description = String(cString: sqlite3_errmsg(handle))
        return NSError(domain: "SQLite", code: Int(code), userInfo: [NSLocalizedDescriptionKey: description])
    }
}

import Foundation

struct TodoItem: Identifiable, Codable, Equatable {
    var id = UUID()
    var title: String
    var notes: String = ""
    var isCompleted = false
    var isPinned = false
    var createdAt = Date()
    var updatedAt = Date()
    var deletedAt: Date?
}

struct TodoArchive: Codable {
    var version = 1
    var items: [TodoItem]
}

struct TodoRepository {
    let url: URL
    func load() throws -> [TodoItem] {
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }
        let archive = try JSONDecoder().decode(TodoArchive.self, from: Data(contentsOf: url))
        guard archive.version == 1 else { throw CocoaError(.fileReadUnknown) }
        return archive.items
    }
    func save(_ items: [TodoItem]) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(TodoArchive(items: items)).write(to: url, options: .atomic)
    }
}

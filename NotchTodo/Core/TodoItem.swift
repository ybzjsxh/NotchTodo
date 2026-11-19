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
    var version = 2
    var items: [TodoItem]
}

struct TodoRepository {
    let url: URL
    func load() throws -> [TodoItem] {
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }
        let archive = try JSONDecoder().decode(TodoArchive.self, from: Data(contentsOf: url))
        switch archive.version {
        case 1: return archive.items.sorted { $0.createdAt > $1.createdAt }
        case 2: return archive.items
        default: throw CocoaError(.fileReadUnknown)
        }
    }
    func save(_ items: [TodoItem]) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(TodoArchive(items: items)).write(to: url, options: .atomic)
    }
}

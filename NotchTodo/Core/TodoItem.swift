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

struct TodoActivity {
    struct Day: Identifiable {
        let date: Date
        let count: Int
        var id: Date { date }
    }

    static let weekCount = 12
    let weeks: [[Day]]
    let today: Day

    init(items: [TodoItem], now: Date, calendar: Calendar) {
        let today = calendar.startOfDay(for: now)
        let daysSinceMonday = (calendar.component(.weekday, from: today) + 5) % 7
        let daysBeforeToday = (Self.weekCount - 1) * 7 + daysSinceMonday
        let dates = (0...daysBeforeToday).map { offset in
            calendar.startOfDay(for: calendar.date(byAdding: .day, value: offset - daysBeforeToday, to: today)!)
        }
        let firstDay = dates[0]
        var counts: [Date: Int] = [:]
        for item in items where item.deletedAt == nil && item.createdAt >= firstDay {
            let date = calendar.startOfDay(for: item.createdAt)
            if date <= today { counts[date, default: 0] += 1 }
        }

        self.today = Day(date: today, count: counts[today, default: 0])
        weeks = (0..<Self.weekCount).map { week in
            let start = week * 7
            return dates[start..<min(start + 7, dates.count)].map { date in
                Day(date: date, count: counts[date, default: 0])
            }
        }
    }
}

struct TodoFocus: Codable, Equatable {
    let taskID: UUID
    private(set) var isPaused = false
    private(set) var startedAt: Date?
    private var accumulatedSeconds: TimeInterval?

    init(taskID: UUID, startedAt: Date) {
        self.taskID = taskID
        self.startedAt = startedAt
    }

    func elapsed(at date: Date) -> TimeInterval {
        let accumulated = accumulatedSeconds ?? 0
        guard !isPaused, let startedAt else { return accumulated }
        return accumulated + max(0, date.timeIntervalSince(startedAt))
    }

    mutating func pause(at date: Date) {
        accumulatedSeconds = elapsed(at: date)
        startedAt = nil
        isPaused = true
    }

    mutating func resume(at date: Date) {
        startedAt = date
        isPaused = false
    }
}

struct TodoArchive: Codable {
    var version = 2
    var items: [TodoItem]
    var focus: TodoFocus?
}

struct TodoRepository {
    let url: URL
    func load() throws -> TodoArchive {
        guard FileManager.default.fileExists(atPath: url.path) else { return TodoArchive(items: []) }
        let archive = try JSONDecoder().decode(TodoArchive.self, from: Data(contentsOf: url))
        switch archive.version {
        case 1:
            return TodoArchive(items: archive.items.sorted { $0.createdAt > $1.createdAt }, focus: archive.focus)
        case 2: return archive
        default: throw CocoaError(.fileReadUnknown)
        }
    }
    func save(_ archive: TodoArchive) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(archive).write(to: url, options: .atomic)
    }
}

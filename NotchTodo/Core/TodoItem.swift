import Foundation

struct TodoItem: Identifiable, Codable, Equatable {
    var id = UUID()
    var title: String
    var notes: String = ""
    var isCompleted = false
    /// When the to-do was checked off. Optional so archives written by earlier builds decode;
    /// those fall back to `updatedAt`, which is also what they had to sort by.
    var completedAt: Date?
    var isPinned = false
    var createdAt = Date()
    var updatedAt = Date()
    var deletedAt: Date?
    var cloudOrder: Double?
    var images: [TodoImageAttachment] = []
    /// Finished focus time accumulated across sessions, in seconds. Optional so archives
    /// written by earlier builds still decode; a missing value means no time recorded yet.
    var focusSeconds: TimeInterval? = nil
    /// When the to-do is scheduled. Optional for the same reason: older archives have no dates.
    var dueDate: Date? = nil
    /// Repeat rule anchored on `dueDate`. The repeating series keeps one active
    /// occurrence at a time; the next one is generated when its calendar day arrives.
    var recurrence: TodoRecurrence? = nil
    /// Identifies all occurrences belonging to the same repeating series.
    var seriesID: UUID? = nil

    var completionDate: Date? {
        guard isCompleted else { return nil }
        return completedAt ?? updatedAt
    }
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

/// Why a focus session ended. Kept separate from the timer so the UI can explain what
/// happened and only announce endings that the user did not explicitly cancel.
enum FocusEndReason: Equatable {
    case stopped, switched, completed, deleted
}

/// A finished focus session, used for the short confirmation banner after the timer
/// leaves the notch. `id` lets the view animate one banner at a time.
struct FocusSummary: Identifiable, Equatable {
    let id = UUID()
    let taskTitle: String
    let seconds: TimeInterval
    let reason: FocusEndReason
}

struct TodoArchive: Codable {
    var items: [TodoItem]
    var focus: TodoFocus?
    var cloud: TodoCloudState?
    var cloudEnabled: Bool?
    var syncProvider: TodoSyncProvider?
    var webDAV: WebDAVEndpoint?
    var inactiveCloudStates: [String: TodoCloudState]?

    var provider: TodoSyncProvider { syncProvider ?? .iCloud }
    var destinationKey: String? { provider == .iCloud ? "iCloud" : webDAV?.identity }
}

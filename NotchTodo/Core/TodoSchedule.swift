import Foundation

/// How a to-do repeats. The first occurrence lives in `TodoItem.dueDate`; later ones
/// are derived from it so a repeating to-do needs no extra rows.
struct TodoRecurrence: Codable, Equatable, Hashable {
    enum Kind: String, Codable {
        case daily, weekdays, weekly, monthly
    }

    var kind: Kind
    /// Calendar weekday numbers (1 = Sunday ... 7 = Saturday) for `.weekly`.
    var weekdays: [Int] = []
    /// Day of month for `.monthly`; nil follows the anchor date's day.
    var dayOfMonth: Int? = nil

    init(kind: Kind, weekdays: [Int] = [], dayOfMonth: Int? = nil) {
        self.kind = kind
        self.weekdays = weekdays
        self.dayOfMonth = dayOfMonth
    }
}

enum TodoSchedule {
    /// The next occurrence strictly after both `reference` and `anchor`, keeping the
    /// anchor's time of day. Used when a repeating to-do is checked off.
    static func nextOccurrence(of recurrence: TodoRecurrence, after reference: Date,
                               anchor: Date, calendar: Calendar = .current) -> Date {
        let time = calendar.dateComponents([.hour, .minute], from: anchor)
        let hour = time.hour ?? 0
        let minute = time.minute ?? 0
        let boundary = max(reference, anchor)
        let startDay = calendar.startOfDay(for: boundary)

        func date(on day: Date) -> Date? {
            calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day)
        }
        func weekday(of day: Date) -> Int { calendar.component(.weekday, from: day) }

        switch recurrence.kind {
        case .daily:
            var day = startDay
            for _ in 0..<4 {
                if let candidate = date(on: day), candidate > reference, candidate > anchor {
                    return candidate
                }
                guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
                day = next
            }
        case .weekdays:
            var day = startDay
            for _ in 0..<16 {
                if (2...6).contains(weekday(of: day)),
                   let candidate = date(on: day), candidate > reference, candidate > anchor {
                    return candidate
                }
                guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
                day = next
            }
        case .weekly:
            let allowed = recurrence.weekdays.isEmpty
                ? [calendar.component(.weekday, from: anchor)]
                : recurrence.weekdays
            var day = startDay
            for _ in 0..<16 {
                if allowed.contains(weekday(of: day)),
                   let candidate = date(on: day), candidate > reference, candidate > anchor {
                    return candidate
                }
                guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
                day = next
            }
        case .monthly:
            let targetDay = recurrence.dayOfMonth ?? calendar.component(.day, from: anchor)
            var monthStart = calendar.date(from: calendar.dateComponents([.year, .month], from: boundary)) ?? boundary
            for _ in 0..<14 {
                let range = calendar.range(of: .day, in: .month, for: monthStart)
                let day = min(targetDay, range?.count ?? targetDay)
                var components = calendar.dateComponents([.year, .month], from: monthStart)
                components.day = day
                components.hour = hour
                components.minute = minute
                components.second = 0
                if let candidate = calendar.date(from: components), candidate > reference, candidate > anchor {
                    return candidate
                }
                guard let next = calendar.date(byAdding: .month, value: 1, to: monthStart) else { break }
                monthStart = next
            }
        }
        // The loops above always find a date for a valid rule; fall back to tomorrow
        // so a corrupt rule never traps the caller.
        return calendar.date(byAdding: .day, value: 1, to: boundary) ?? boundary.addingTimeInterval(86_400)
    }

    /// Human-readable repeat rule for a badge, given the anchor date.
    static func summary(of recurrence: TodoRecurrence, anchor: Date, language: AppLanguage,
                        calendar: Calendar = .current) -> String {
        switch recurrence.kind {
        case .daily: return language.text("schedule.everyDay")
        case .weekdays: return language.text("schedule.weekdays")
        case .monthly:
            let day = recurrence.dayOfMonth ?? calendar.component(.day, from: anchor)
            return language.text("schedule.monthlyOn", day)
        case .weekly:
            let days = recurrence.weekdays.isEmpty
                ? [calendar.component(.weekday, from: anchor)] : recurrence.weekdays
            let symbols = calendar.shortWeekdaySymbols
            let names = days.sorted().compactMap { weekday -> String? in
                guard weekday >= 1, weekday <= symbols.count else { return nil }
                return symbols[weekday - 1]
            }
            return language.text("schedule.weeklyOn", names.joined(separator: " "))
        }
    }

    /// The first due date a new scheduled to-do starts from: the next whole hour.
    static func defaultDueDate(now: Date, calendar: Calendar = .current) -> Date {
        let later = calendar.date(byAdding: .minute, value: 60, to: now) ?? now
        let components = calendar.dateComponents([.year, .month, .day, .hour], from: later)
        return calendar.date(from: components) ?? later
    }

    /// Compact countdown used in the closed notch, e.g. `1h 2m` or `3d 4h`.
    static func countdownText(from now: Date, to due: Date, language: AppLanguage) -> String {
        let seconds = due.timeIntervalSince(now)
        if seconds <= 0 { return language.text("schedule.overdue") }
        if seconds < 60 { return language.text("schedule.soon") }
        let minutes = Int(seconds / 60)
        if minutes < 60 { return language.text("schedule.minutes", minutes) }
        let hours = minutes / 60
        let remainderMinutes = minutes % 60
        if hours < 24 {
            return remainderMinutes == 0
                ? language.text("schedule.hoursOnly", hours)
                : language.text("schedule.hoursMinutes", hours, remainderMinutes)
        }
        let days = hours / 24
        let remainderHours = hours % 24
        return remainderHours == 0
            ? language.text("schedule.daysOnly", days)
            : language.text("schedule.daysHours", days, remainderHours)
    }
}

extension TodoItem {
    /// Builds the next occurrence of a repeating series. The current item remains the
    /// completed (or pending) occurrence for its own date; the next one is created only
    /// once its calendar day arrives, similar to a daily journal occurrence.
    func nextOccurrenceItem(now: Date, calendar: Calendar = .current) -> TodoItem? {
        guard let recurrence else { return nil }
        let base = dueDate ?? now
        var next = self
        next.id = UUID()
        next.seriesID = seriesID ?? id
        next.isCompleted = false
        next.completedAt = nil
        next.createdAt = now
        next.updatedAt = now
        next.deletedAt = nil
        next.focusSeconds = nil
        next.dueDate = TodoSchedule.nextOccurrence(of: recurrence, after: base,
                                                   anchor: base, calendar: calendar)
        next.recurrence = recurrence
        return next
    }

    /// Soonest pending item that has a date, used for the closed-notch "next up" strip.
    static func nextUp(in items: [TodoItem]) -> TodoItem? {
        items.filter { $0.deletedAt == nil && !$0.isCompleted && $0.dueDate != nil }
            .min { ($0.dueDate ?? .distantFuture) < ($1.dueDate ?? .distantFuture) }
    }
}

extension Notification.Name {
    /// Posted by the MCP helper after it writes to the shared database.
    static let todoDataDidChange = Notification.Name("NotchTodoDataDidChange")
}

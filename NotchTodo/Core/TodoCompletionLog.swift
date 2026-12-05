import Foundation

/// Finished work reads like a log, not like a second inbox: newest first, grouped by the day
/// it was checked off. Archives written by earlier builds have no `completedAt`, so the log
/// falls back to `updatedAt` through `TodoItem.completionDate`.
struct TodoCompletionLog {
    struct Section: Identifiable, Equatable {
        let start: Date
        let items: [TodoItem]
        var id: Date { start }
    }

    /// Completed, undeleted items in display order: newest completion first.
    let items: [TodoItem]
    /// The visible slice, one entry per calendar day.
    let sections: [Section]
    /// How many completed items the source holds, before the recent window and the cap.
    let total: Int

    var hiddenCount: Int { total - items.count }

    init(items source: [TodoItem], now: Date = .now, calendar: Calendar = .current,
         recentDays: Int? = nil, limit: Int? = nil) {
        let completed = source
            .filter { $0.isCompleted && $0.deletedAt == nil }
            .sorted {
                let left = $0.completionDate ?? .distantPast
                let right = $1.completionDate ?? .distantPast
                return left == right ? $0.id.uuidString > $1.id.uuidString : left > right
            }
        total = completed.count

        var visible = completed
        if let recentDays, recentDays > 0 {
            let start = calendar.date(byAdding: .day, value: 1 - recentDays,
                                      to: calendar.startOfDay(for: now)) ?? .distantPast
            visible = visible.filter { ($0.completionDate ?? .distantPast) >= start }
        }
        if let limit, limit > 0, visible.count > limit {
            // The cap keeps the notch panel short, but never cuts into today's work:
            // everything finished today stays, older days fill the rest of the budget.
            let today = calendar.startOfDay(for: now)
            let todayItems = visible.filter { ($0.completionDate ?? .distantPast) >= today }
            let older = visible.filter { ($0.completionDate ?? .distantPast) < today }
            visible = todayItems + Array(older.prefix(max(0, limit - todayItems.count)))
        }
        items = visible

        var order: [Date] = []
        var buckets: [Date: [TodoItem]] = [:]
        for item in visible {
            let day = calendar.startOfDay(for: item.completionDate ?? now)
            if buckets[day] == nil { order.append(day) }
            buckets[day, default: []].append(item)
        }
        sections = order.map { Section(start: $0, items: buckets[$0] ?? []) }
    }

    /// Month buckets for the full window; newest month first, items already in display order.
    func months(calendar: Calendar = .current) -> [Section] {
        var order: [Date] = []
        var buckets: [Date: [TodoItem]] = [:]
        for item in items {
            let date = item.completionDate ?? .distantPast
            let start = calendar.date(from: calendar.dateComponents([.year, .month], from: date)) ?? date
            if buckets[start] == nil { order.append(start) }
            buckets[start, default: []].append(item)
        }
        return order.map { Section(start: $0, items: buckets[$0] ?? []) }
    }

    static func summary(items source: [TodoItem], now: Date = .now,
                        calendar: Calendar = .current) -> (today: Int, week: Int) {
        let todayStart = calendar.startOfDay(for: now)
        let week = calendar.dateInterval(of: .weekOfYear, for: now)
        var todayCount = 0
        var weekCount = 0
        for item in source where item.isCompleted && item.deletedAt == nil {
            guard let date = item.completionDate else { continue }
            if date >= todayStart { todayCount += 1 }
            if let week, week.contains(date) { weekCount += 1 }
        }
        return (todayCount, weekCount)
    }
}

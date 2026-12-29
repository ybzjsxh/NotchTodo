import Foundation

/// Result of reading natural-language schedule syntax out of the add bar.
struct TodoQuickAdd: Equatable {
    var title: String
    var dueDate: Date?
    var recurrence: TodoRecurrence?
}

/// Parses a leading date/time and a repeat rule out of quick-add text so a sentence like
/// "明天 9:30 开会 每天" becomes a scheduled to-do without extra controls.
enum TodoQuickAddParser {
    static func parse(_ raw: String, now: Date = Date(), calendar: Calendar = .current) -> TodoQuickAdd {
        let original = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !original.isEmpty else { return TodoQuickAdd(title: original) }

        var working = original
        var recurrence: TodoRecurrence?
        if let extracted = extractRecurrence(from: working) {
            recurrence = extracted.recurrence
            working = extracted.rest
        }
        working = working.trimmingCharacters(in: .whitespacesAndNewlines)

        var day: Date?
        var explicitDay = false
        var time: (hour: Int, minute: Int)?

        if let extracted = consumeDate(from: working, now: now, calendar: calendar) {
            day = extracted.day
            explicitDay = true
            working = extracted.rest.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        // A date can be followed by a separator and "at", e.g. "tomorrow at 9am".
        working = stripLeadingSeparators(working, allowAt: day != nil)
        if let extracted = consumeTime(from: working) {
            time = extracted.time
            working = extracted.rest.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        working = stripLeadingSeparators(working, allowAt: false)

        guard !working.isEmpty else { return TodoQuickAdd(title: original) }

        var dueDate: Date?
        if let day {
            let components = calendar.dateComponents([.year, .month, .day], from: day)
            dueDate = calendar.date(bySettingHour: time?.hour ?? 9, minute: time?.minute ?? 0,
                                    second: 0, of: calendar.date(from: components) ?? day)
        } else if let time {
            if let recurrence {
                // A repeat rule decides which day the first occurrence lands on.
                dueDate = firstDueDate(for: recurrence, time: time, now: now, calendar: calendar)
            } else {
                let today = calendar.startOfDay(for: now)
                var candidate = calendar.date(bySettingHour: time.hour, minute: time.minute, second: 0, of: today)
                if let value = candidate, value <= now {
                    candidate = calendar.date(byAdding: .day, value: 1, to: value)
                }
                dueDate = candidate
            }
        } else if let recurrence {
            dueDate = firstDueDate(for: recurrence, time: (9, 0), now: now, calendar: calendar)
            explicitDay = true
        }

        guard explicitDay || time != nil || recurrence != nil else {
            return TodoQuickAdd(title: original)
        }
        return TodoQuickAdd(title: working, dueDate: dueDate, recurrence: recurrence)
    }

    // MARK: - Recurrence

    private static func extractRecurrence(from text: String) -> (rest: String, recurrence: TodoRecurrence)? {
        let candidates: [(String, (NSTextCheckingResult, String) -> TodoRecurrence?)] = [
            ("每(?:个)?月\\s*(\\d{1,2}|[一二三四五六七八九十]{1,3})\\s*[号日]?", { result, source in
                guard let raw = capture(result, 1, in: source), let day = number(raw), (1...31).contains(day) else { return nil }
                return TodoRecurrence(kind: .monthly, dayOfMonth: day)
            }),
            ("每(?:个)?月", { _, _ in TodoRecurrence(kind: .monthly) }),
            ("每(?:周|星期|礼拜)([一二三四五六日天1-7]+)", { result, source in
                guard let raw = capture(result, 1, in: source) else { return nil }
                let days = raw.compactMap(weekday(fromChineseCharacter:)).sorted()
                guard !days.isEmpty else { return nil }
                return TodoRecurrence(kind: .weekly, weekdays: days)
            }),
            ("(?i)\\b(?:every\\s+)?((?:monday|tuesday|wednesday|thursday|friday|saturday|sunday|mon|tues|tue|wed|thurs|thur|thu|fri|sat|sun)(?:\\s*(?:,|/|&|and)\\s*(?:monday|tuesday|wednesday|thursday|friday|saturday|sunday|mon|tues|tue|wed|thurs|thur|thu|fri|sat|sun))*)\\b", { result, source in
                guard let raw = capture(result, 1, in: source) else { return nil }
                let days = weekdayNames(in: raw).sorted()
                guard !days.isEmpty else { return nil }
                return TodoRecurrence(kind: .weekly, weekdays: days)
            }),
            ("(?:每个?)?工作日", { _, _ in TodoRecurrence(kind: .weekdays) }),
            ("(?i)\\b(?:every\\s+)?weekdays?\\b", { _, _ in TodoRecurrence(kind: .weekdays) }),
            ("每天|每日|天天", { _, _ in TodoRecurrence(kind: .daily) }),
            ("(?i)\\b(?:every\\s+day|daily)\\b", { _, _ in TodoRecurrence(kind: .daily) }),
            ("(?i)\\b(?:every\\s+month|monthly)\\b", { _, _ in TodoRecurrence(kind: .monthly) }),
            ("(?i)\\bweekly\\b", { _, _ in TodoRecurrence(kind: .weekly) })
        ]
        for (pattern, make) in candidates {
            guard let regex = try? NSRegularExpression(pattern: pattern),
                  let result = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
                  let recurrence = make(result, text),
                  let range = Range(result.range, in: text) else { continue }
            var rest = text
            rest.removeSubrange(range)
            rest = rest.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return (rest, recurrence)
        }
        return nil
    }

    // MARK: - Date

    private static func consumeDate(from text: String, now: Date,
                                    calendar: Calendar) -> (rest: String, day: Date)? {
        let dayWords: [(String, Int)] = [
            ("大后天", 3), ("后天", 2), ("明天", 1), ("明日", 1), ("今天", 0), ("今日", 0)
        ]
        for (word, offset) in dayWords where text.hasPrefix(word) {
            let rest = String(text.dropFirst(word.count))
            let day = calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: now)) ?? now
            return (rest, day)
        }
        if let result = match("^(下下|下|这|本)?(?:周|星期|礼拜)([一二三四五六日天1-7])", in: text),
           let weekday = (capture(result, 2, in: text) ?? "").first.flatMap(weekday(fromChineseCharacter:)) {
            let prefix = capture(result, 1, in: text) ?? ""
            let today = calendar.startOfDay(for: now)
            let current = calendar.component(.weekday, from: today)
            var ahead = (weekday - current + 7) % 7
            if prefix == "下" { ahead += 7 }
            if prefix == "下下" { ahead += 14 }
            let day = calendar.date(byAdding: .day, value: ahead, to: today) ?? today
            return (String(text[Range(result.range, in: text)!.upperBound...]), day)
        }
        if let result = match("(?i)^(today|tomorrow|tmrw|tonight|day after tomorrow)\\b", in: text) {
            let word = (capture(result, 1, in: text) ?? "").lowercased()
            let offset: Int
            switch word {
            case "tomorrow", "tmrw": offset = 1
            case "tonight": offset = 0
            case "day after tomorrow": offset = 2
            default: offset = 0
            }
            let day = calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: now)) ?? now
            return (String(text[Range(result.range, in: text)!.upperBound...]), day)
        }
        if let result = match("(?i)^(next\\s+|this\\s+)?(monday|tuesday|wednesday|thursday|friday|saturday|sunday|mon|tues|tue|wed|thurs|thur|thu|fri|sat|sun)\\b", in: text),
           let weekday = weekdayNames(in: capture(result, 2, in: text) ?? "").first {
            let prefix = (capture(result, 1, in: text) ?? "").lowercased()
            let today = calendar.startOfDay(for: now)
            let current = calendar.component(.weekday, from: today)
            var ahead = (weekday - current + 7) % 7
            if prefix.contains("next"), ahead == 0 { ahead = 7 }
            let day = calendar.date(byAdding: .day, value: ahead, to: today) ?? today
            return (String(text[Range(result.range, in: text)!.upperBound...]), day)
        }
        if let result = match("^(\\d{4})[-/.](\\d{1,2})[-/.](\\d{1,2})", in: text),
           let year = number(capture(result, 1, in: text) ?? ""),
           let month = number(capture(result, 2, in: text) ?? ""),
           let dayOfMonth = number(capture(result, 3, in: text) ?? ""),
           let day = makeDay(year: year, month: month, day: dayOfMonth, calendar: calendar) {
            return (String(text[Range(result.range, in: text)!.upperBound...]), day)
        }
        if let result = match("^(\\d{1,2})月(\\d{1,2})[日号]?", in: text),
           let month = number(capture(result, 1, in: text) ?? ""),
           let dayOfMonth = number(capture(result, 2, in: text) ?? "") {
            let year = calendar.component(.year, from: now)
            var resolved = makeDay(year: year, month: month, day: dayOfMonth, calendar: calendar)
            if let value = resolved, value < calendar.startOfDay(for: now) {
                resolved = makeDay(year: year + 1, month: month, day: dayOfMonth, calendar: calendar)
            }
            if let resolved {
                return (String(text[Range(result.range, in: text)!.upperBound...]), resolved)
            }
        }
        return nil
    }

    private static func makeDay(year: Int, month: Int, day: Int, calendar: Calendar) -> Date? {
        guard (1...12).contains(month), (1...31).contains(day) else { return nil }
        var components = DateComponents()
        components.year = year
        components.month = month
        components.day = day
        guard let date = calendar.date(from: components) else { return nil }
        // Reject dates that overflowed (e.g. Feb 31 -> Mar 3).
        let check = calendar.dateComponents([.month, .day], from: date)
        guard check.month == month, check.day == day else { return nil }
        return calendar.startOfDay(for: date)
    }

    // MARK: - Time

    private static func consumeTime(from text: String) -> (rest: String, time: (hour: Int, minute: Int))? {
        if let result = match("^at\\s+", in: text) {
            let rest = String(text[Range(result.range, in: text)!.upperBound...])
            if let parsed = consumeTime(from: rest) { return parsed }
        }
        // 9:30, 18:00, 9:30pm, 9：30
        if let result = match("^(\\d{1,2})[:：](\\d{2})\\s*(?i:(am|pm|a\\.m\\.|p\\.m\\.))?", in: text),
           let hour = number(capture(result, 1, in: text) ?? ""),
           let minute = number(capture(result, 2, in: text) ?? ""), (0...59).contains(minute) {
            let suffix = (capture(result, 3, in: text) ?? "").lowercased()
            var value = hour
            if suffix.contains("p"), hour < 12 { value = hour + 12 }
            if suffix.contains("a"), hour == 12 { value = 0 }
            guard (0...23).contains(value) else { return nil }
            return (String(text[Range(result.range, in: text)!.upperBound...]), (value, minute))
        }
        // 下午六点, 晚上8点, 9点半, 十点一刻
        if let result = match("^(上午|早上|早晨|清晨|凌晨|中午|下午|傍晚|晚上|夜里|夜晚)?\\s*([零一二两三四五六七八九十\\d]{1,3})\\s*[点时](?:\\s*(半|一刻|三刻|[零一二三四五六七八九十\\d]{1,3})\\s*分?)?", in: text),
           let hour = number(capture(result, 2, in: text) ?? "") {
            let period = capture(result, 1, in: text) ?? ""
            var value = hour
            switch period {
            case "下午", "傍晚", "晚上", "夜里", "夜晚":
                if hour < 12 { value = hour + 12 }
            case "中午":
                if hour >= 1 && hour < 5 { value = hour + 12 }
            case "凌晨":
                if hour == 12 { value = 0 }
            default:
                break
            }
            guard (0...23).contains(value) else { return nil }
            var minute = 0
            if let rawMinute = capture(result, 3, in: text), !rawMinute.isEmpty {
                switch rawMinute {
                case "半": minute = 30
                case "一刻": minute = 15
                case "三刻": minute = 45
                default: minute = number(rawMinute) ?? 0
                }
            }
            guard (0...59).contains(minute) else { return nil }
            return (String(text[Range(result.range, in: text)!.upperBound...]), (value, minute))
        }
        // 3pm, 3:30pm, 9 am
        if let result = match("^(\\d{1,2})(?:[:.](\\d{2}))?\\s*(?i:(am|pm|a\\.m\\.|p\\.m\\.))", in: text),
           let hour = number(capture(result, 1, in: text) ?? ""), (1...12).contains(hour) {
            let minute = number(capture(result, 2, in: text) ?? "") ?? 0
            guard (0...59).contains(minute) else { return nil }
            let suffix = (capture(result, 3, in: text) ?? "").lowercased()
            var value = hour
            if suffix.contains("p"), hour < 12 { value = hour + 12 }
            if suffix.contains("a"), hour == 12 { value = 0 }
            return (String(text[Range(result.range, in: text)!.upperBound...]), (value, minute))
        }
        return nil
    }

    // MARK: - Helpers

    private static func firstDueDate(for recurrence: TodoRecurrence, time: (hour: Int, minute: Int),
                                    now: Date, calendar: Calendar) -> Date {
        let yesterday = calendar.date(byAdding: .day, value: -1, to: calendar.startOfDay(for: now)) ?? now
        let anchor = calendar.date(bySettingHour: time.hour, minute: time.minute, second: 0, of: yesterday) ?? yesterday
        var rule = recurrence
        if rule.kind == .monthly && rule.dayOfMonth == nil {
            rule.dayOfMonth = calendar.component(.day, from: now)
        }
        return TodoSchedule.nextOccurrence(of: rule, after: now, anchor: anchor, calendar: calendar)
    }

    private static func stripLeadingSeparators(_ text: String, allowAt: Bool) -> String {
        var value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if allowAt, value.lowercased().hasPrefix("at ") || value.lowercased().hasPrefix("at\u{3000}") {
            value = String(value.dropFirst(2)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        while let first = value.first, " \t,，、:：-–—".contains(first) {
            value.removeFirst()
        }
        return value
    }

    private static func match(_ pattern: String, in text: String) -> NSTextCheckingResult? {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        return regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text))
    }

    private static func capture(_ result: NSTextCheckingResult, _ index: Int, in text: String) -> String? {
        guard index < result.numberOfRanges, let range = Range(result.range(at: index), in: text) else { return nil }
        return String(text[range])
    }

    private static func number(_ raw: String) -> Int? {
        if let value = Int(raw) { return value }
        let digits: [Character: Int] = [
            "零": 0, "一": 1, "二": 2, "两": 2, "三": 3, "四": 4, "五": 5,
            "六": 6, "七": 7, "八": 8, "九": 9
        ]
        var total = 0
        var current = 0
        var sawDigit = false
        for character in raw {
            if character == "十" {
                total += (current == 0 ? 1 : current) * 10
                current = 0
                sawDigit = true
            } else if let value = digits[character] {
                current = value
                sawDigit = true
            } else {
                return nil
            }
        }
        return sawDigit ? total + current : nil
    }

    private static func weekday(fromChineseCharacter character: Character) -> Int? {
        switch character {
        case "一", "1": return 2
        case "二", "2": return 3
        case "三", "3": return 4
        case "四", "4": return 5
        case "五", "5": return 6
        case "六", "6": return 7
        case "日", "天", "七", "7": return 1
        default: return nil
        }
    }

    private static func weekdayNames(in raw: String) -> [Int] {
        let lowered = raw.lowercased()
        let table: [(String, Int)] = [
            ("monday", 2), ("mon", 2), ("tuesday", 3), ("tues", 3), ("tue", 3),
            ("wednesday", 4), ("wed", 4), ("thursday", 5), ("thurs", 5), ("thur", 5), ("thu", 5),
            ("friday", 6), ("fri", 6), ("saturday", 7), ("sat", 7), ("sunday", 1), ("sun", 1)
        ]
        var found: [Int] = []
        var search = lowered[...]
        while !search.isEmpty {
            var matched: (String, Int)?
            for (name, value) in table where search.hasPrefix(name) {
                if matched == nil || name.count > matched!.0.count { matched = (name, value) }
            }
            if let matched {
                if !found.contains(matched.1) { found.append(matched.1) }
                search = search.dropFirst(matched.0.count)
            } else {
                search = search.dropFirst()
            }
        }
        return found
    }
}
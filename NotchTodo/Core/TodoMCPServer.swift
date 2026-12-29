#if os(macOS)
import Foundation

/// A local stdio MCP server that reads and writes the same SQLite database as the app.
/// Launch it as `NotchTodo --mcp`; it speaks newline-delimited JSON-RPC 2.0 on stdin/stdout.
struct TodoMCPServer {
    let repository: TodoRepository
    let now: () -> Date
    let calendar: Calendar
    let readLine: () -> String?
    let writeLine: (String) -> Void
    let notifyChange: () -> Void
    let version: String

    init(repository: TodoRepository, version: String = TodoMCPServer.bundleVersion,
         now: @escaping () -> Date = Date.init, calendar: Calendar = .current,
         readLine: @escaping () -> String? = { Swift.readLine(strippingNewline: true) },
         writeLine: @escaping (String) -> Void = { line in
             FileHandle.standardOutput.write(Data((line + "\n").utf8))
         },
         notifyChange: @escaping () -> Void = {
             DistributedNotificationCenter.default().postNotificationName(
                 .todoDataDidChange, object: nil, userInfo: nil, deliverImmediately: true)
         }) {
        self.repository = repository
        self.version = version
        self.now = now
        self.calendar = calendar
        self.readLine = readLine
        self.writeLine = writeLine
        self.notifyChange = notifyChange
    }

    static var bundleVersion: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "0.19.0"
    }

    func run() {
        while let line = readLine() {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            guard let data = trimmed.data(using: .utf8),
                  let message = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                writeLine(Self.json([
                    "jsonrpc": "2.0",
                    "id": NSNull(),
                    "error": ["code": -32700, "message": "Parse error"]
                ]))
                continue
            }
            if let response = handle(message) { writeLine(response) }
        }
    }

    // MARK: - JSON-RPC

    private func handle(_ message: [String: Any]) -> String? {
        let id = message["id"]
        let method = message["method"] as? String ?? ""
        let params = message["params"] as? [String: Any] ?? [:]
        // Notifications carry no id and must never receive a response.
        if method.hasPrefix("notifications/") || (id == nil && method != "initialize") { return nil }

        switch method {
        case "initialize":
            let requested = params["protocolVersion"] as? String ?? "2024-11-05"
            return success(id, [
                "protocolVersion": requested,
                "capabilities": ["tools": [:]],
                "serverInfo": ["name": "notchtodo", "version": version]
            ])
        case "ping":
            return success(id, [:])
        case "tools/list":
            return success(id, ["tools": toolDefinitions])
        case "tools/call":
            guard let name = params["name"] as? String else {
                return failure(id, code: -32602, message: "Missing tool name")
            }
            let arguments = params["arguments"] as? [String: Any] ?? [:]
            return call(name: name, arguments: arguments, id: id)
        default:
            guard id != nil else { return nil }
            return failure(id, code: -32601, message: "Method not found: \(method)")
        }
    }

    private func success(_ id: Any?, _ result: [String: Any]) -> String {
        Self.json(["jsonrpc": "2.0", "id": id ?? NSNull(), "result": result])
    }

    private func failure(_ id: Any?, code: Int, message: String) -> String {
        Self.json(["jsonrpc": "2.0", "id": id ?? NSNull(), "error": ["code": code, "message": message]])
    }

    // MARK: - Tools

    private var toolDefinitions: [[String: Any]] {
        [
            [
                "name": "todo_list",
                "description": "List to-dos in NotchTodo. Pending items come first, with scheduled items sorted soonest first. Each item includes its id, title, notes, due date and repeat rule.",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "include_completed": ["type": "boolean", "description": "Also return completed to-dos. Defaults to false."],
                        "query": ["type": "string", "description": "Only return items whose title or notes contain this text."]
                    ]
                ]
            ],
            [
                "name": "todo_add",
                "description": "Add a to-do. Natural-language schedule syntax in title is parsed like the add bar, e.g. \"明天 9:30 开会\", \"下午六点 取快递\", \"每天 9:00 吃药\", \"every Monday 10am standup\". Use due for an explicit date (ISO 8601 or natural language) and recurrence for daily, weekdays, weekly or monthly.",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "title": ["type": "string", "description": "To-do text, optionally starting with a date/time or ending with a repeat rule."],
                        "notes": ["type": "string", "description": "Markdown notes."],
                        "due": ["type": "string", "description": "Optional due date, ISO 8601 (2026-12-30T09:30:00+08:00) or natural language (明天 9:30)."],
                        "recurrence": ["type": "string", "description": "Optional repeat rule: daily, weekdays, weekly, monthly, or a phrase such as 每周一 / every Monday."]
                    ],
                    "required": ["title"]
                ]
            ],
            [
                "name": "todo_complete",
                "description": "Check off (or reopen) a to-do. Find it by id, or by title text. Checking off a repeating to-do books its next occurrence and keeps it pending.",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "id": ["type": "string", "description": "To-do id from todo_list."],
                        "title": ["type": "string", "description": "Match a to-do by exact or partial title when id is unknown."],
                        "completed": ["type": "boolean", "description": "true checks it off (default), false reopens it."]
                    ]
                ]
            ],
            [
                "name": "todo_update",
                "description": "Edit a to-do's title, notes, due date or repeat rule. Pass an empty string for due or recurrence to clear it.",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "id": ["type": "string", "description": "To-do id from todo_list."],
                        "title": ["type": "string"],
                        "notes": ["type": "string"],
                        "due": ["type": "string", "description": "ISO 8601 or natural language date; empty string clears."],
                        "recurrence": ["type": "string", "description": "daily, weekdays, weekly, monthly, none, or a phrase; empty string clears."]
                    ],
                    "required": ["id"]
                ]
            ],
            [
                "name": "todo_delete",
                "description": "Delete a to-do by id, or by title text when the id is unknown.",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "id": ["type": "string"],
                        "title": ["type": "string"]
                    ]
                ]
            ],
            [
                "name": "todo_next",
                "description": "Return the next scheduled pending to-do and how long until it is due.",
                "inputSchema": ["type": "object", "properties": [:]]
            ]
        ]
    }

    private func call(name: String, arguments: [String: Any], id: Any?) -> String {
        do {
            let payload: Any
            switch name {
            case "todo_list": payload = try list(arguments)
            case "todo_add": payload = try add(arguments)
            case "todo_complete": payload = try complete(arguments)
            case "todo_update": payload = try update(arguments)
            case "todo_delete": payload = try delete(arguments)
            case "todo_next": payload = try next()
            default:
                return failure(id, code: -32602, message: "Unknown tool: \(name)")
            }
            let data = try JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys])
            let text = String(decoding: data, as: UTF8.self)
            return success(id, ["content": [["type": "text", "text": text]]])
        } catch {
            return success(id, ["content": [["type": "text", "text": "Error: \(error.localizedDescription)"]], "isError": true])
        }
    }

    // MARK: - Tool implementations

    private func list(_ arguments: [String: Any]) throws -> [String: Any] {
        let archive = try repository.load().archive
        let includeCompleted = arguments["include_completed"] as? Bool ?? false
        let query = (arguments["query"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        var items = archive.items.filter { $0.deletedAt == nil }
        if !includeCompleted { items = items.filter { !$0.isCompleted } }
        if !query.isEmpty {
            items = items.filter {
                $0.title.localizedCaseInsensitiveContains(query) || $0.notes.localizedCaseInsensitiveContains(query)
            }
        }
        items.sort { lhs, rhs in
            if lhs.isCompleted != rhs.isCompleted { return !lhs.isCompleted }
            let left = lhs.dueDate ?? .distantFuture
            let right = rhs.dueDate ?? .distantFuture
            if left != right { return left < right }
            return lhs.createdAt > rhs.createdAt
        }
        return [
            "count": items.count,
            "pending": items.filter { !$0.isCompleted }.count,
            "items": items.map { json($0) }
        ]
    }

    private func add(_ arguments: [String: Any]) throws -> [String: Any] {
        let raw = (arguments["title"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { throw ToolError("title is required") }
        let date = now()
        var parsed = TodoQuickAddParser.parse(raw, now: date, calendar: calendar)
        if let dueArg = arguments["due"] as? String, !dueArg.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            if let due = absoluteDate(dueArg) {
                parsed.dueDate = due
            } else {
                let combined = TodoQuickAddParser.parse(dueArg + " " + parsed.title, now: date, calendar: calendar)
                if let due = combined.dueDate { parsed.dueDate = due }
            }
        }
        if let recurrenceArg = arguments["recurrence"] as? String, !recurrenceArg.isEmpty {
            if let rule = recurrence(from: recurrenceArg, anchor: parsed.dueDate ?? date) {
                parsed.recurrence = rule
            }
        }
        if parsed.recurrence != nil && parsed.dueDate == nil {
            parsed.dueDate = date
        }
        let notes = arguments["notes"] as? String ?? ""
        var created: TodoItem?
        _ = try mutate { archive in
            var item = TodoItem(title: parsed.title, notes: notes)
            item.createdAt = date
            item.updatedAt = date
            item.dueDate = parsed.dueDate
            item.recurrence = parsed.recurrence
            if item.recurrence != nil { item.seriesID = item.id }
            if archive.cloud != nil {
                item.cloudOrder = min(-item.createdAt.timeIntervalSinceReferenceDate,
                                      (archive.items.first?.cloudOrder ?? 0) - 1)
            }
            archive.items.insert(item, at: 0)
            created = item
        }
        guard let created else { throw ToolError("Could not add to-do") }
        return ["ok": true, "item": json(created)]
    }

    private func complete(_ arguments: [String: Any]) throws -> [String: Any] {
        let date = now()
        let completed = arguments["completed"] as? Bool ?? true
        var result: TodoItem?
        _ = try mutate { archive in
            guard let index = try resolve(arguments, in: archive) else { throw ToolError("To-do not found") }
            var item = archive.items[index]
            if completed {
                if !item.isCompleted {
                    item.isCompleted = true
                    item.completedAt = date
                    item.updatedAt = date
                }
            } else {
                item.isCompleted = false
                item.completedAt = nil
                item.updatedAt = date
            }
            archive.items[index] = item
            result = item
        }
        guard let result else { throw ToolError("To-do not found") }
        var response: [String: Any] = ["ok": true, "item": json(result)]
        // Preview only: the next occurrence is inserted by the app once its day arrives.
        if result.isCompleted, let next = result.nextOccurrenceItem(now: date, calendar: calendar) {
            response["next"] = json(next)
        }
        return response
    }

    private func update(_ arguments: [String: Any]) throws -> [String: Any] {
        guard let idString = arguments["id"] as? String, let id = UUID(uuidString: idString) else {
            throw ToolError("id is required")
        }
        let date = now()
        var result: TodoItem?
        _ = try mutate { archive in
            guard let index = archive.items.firstIndex(where: { $0.id == id && $0.deletedAt == nil }) else {
                throw ToolError("To-do not found")
            }
            var item = archive.items[index]
            if let title = arguments["title"] as? String {
                let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { throw ToolError("title cannot be empty") }
                item.title = trimmed
            }
            if let notes = arguments["notes"] as? String { item.notes = notes }
            if let dueArg = arguments["due"] as? String {
                let trimmed = dueArg.trimmingCharacters(in: .whitespacesAndNewlines)
                if trimmed.isEmpty {
                    item.dueDate = nil
                    item.recurrence = nil
                } else if let due = absoluteDate(trimmed) ?? TodoQuickAddParser.parse(trimmed + " ", now: date, calendar: calendar).dueDate {
                    item.dueDate = due
                } else {
                    throw ToolError("Unrecognized due date: \(trimmed)")
                }
            }
            if let recurrenceArg = arguments["recurrence"] as? String {
                let trimmed = recurrenceArg.trimmingCharacters(in: .whitespacesAndNewlines)
                if trimmed.isEmpty || ["none", "never", "不重复"].contains(trimmed.lowercased()) {
                    item.recurrence = nil
                } else if let rule = recurrence(from: trimmed, anchor: item.dueDate ?? date) {
                    item.recurrence = rule
                    if item.dueDate == nil { item.dueDate = date }
                } else {
                    throw ToolError("Unrecognized recurrence: \(trimmed)")
                }
            }
            item.updatedAt = date
            if item.recurrence != nil {
                if item.seriesID == nil { item.seriesID = item.id }
            } else {
                item.seriesID = nil
            }
            archive.items[index] = item
            result = item
        }
        guard let result else { throw ToolError("To-do not found") }
        return ["ok": true, "item": json(result)]
    }

    private func delete(_ arguments: [String: Any]) throws -> [String: Any] {
        let date = now()
        var removed: TodoItem?
        _ = try mutate { archive in
            guard let index = try resolve(arguments, in: archive) else { throw ToolError("To-do not found") }
            var item = archive.items[index]
            item.deletedAt = date
            item.updatedAt = date
            archive.items[index] = item
            removed = item
        }
        guard let removed else { throw ToolError("To-do not found") }
        return ["ok": true, "deleted": removed.id.uuidString]
    }

    private func next() throws -> [String: Any] {
        let archive = try repository.load().archive
        guard let item = TodoItem.nextUp(in: archive.items), let due = item.dueDate else {
            return ["item": NSNull()]
        }
        let seconds = due.timeIntervalSince(now())
        return [
            "item": json(item),
            "secondsUntilDue": seconds,
            "overdue": seconds <= 0
        ]
    }

    // MARK: - Helpers

    private struct ToolError: LocalizedError {
        let message: String
        init(_ message: String) { self.message = message }
        var errorDescription: String? { message }
    }

    /// Runs load → change → save against the shared SQLite archive, retrying once if the
    /// app committed a change in between. Notifies the running app after a successful save.
    private func mutate(_ body: (inout TodoArchive) throws -> Void) throws -> TodoArchive {
        var lastError: Error?
        for _ in 0..<3 {
            do {
                var (archive, revision) = try repository.load()
                try body(&archive)
                _ = try repository.save(archive, revision: revision)
                notifyChange()
                return archive
            } catch is TodoRepository.WriteConflict {
                lastError = ToolError("The to-do list changed while saving; please retry.")
                continue
            }
        }
        throw lastError ?? ToolError("Could not save to-dos")
    }

    private func resolve(_ arguments: [String: Any], in archive: TodoArchive) throws -> Int? {
        if let idString = arguments["id"] as? String, let id = UUID(uuidString: idString) {
            return archive.items.firstIndex { $0.id == id && $0.deletedAt == nil }
        }
        let title = (arguments["title"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return nil }
        let active = archive.items.indices.filter { archive.items[$0].deletedAt == nil && !archive.items[$0].isCompleted }
        if let exact = active.first(where: { archive.items[$0].title == title }) { return exact }
        let matches = active.filter { archive.items[$0].title.localizedCaseInsensitiveContains(title) }
        if matches.count == 1 { return matches[0] }
        if matches.count > 1 { throw ToolError("More than one to-do matches “\(title)”; pass an id instead.") }
        return nil
    }

    private func absoluteDate(_ raw: String) -> Date? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let iso = ISO8601DateFormatter()
        if let date = iso.date(from: trimmed) { return date }
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = iso.date(from: trimmed) { return date }
        for format in ["yyyy-MM-dd HH:mm", "yyyy-MM-dd'T'HH:mm", "yyyy-MM-dd HH:mm:ss"] {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.timeZone = calendar.timeZone
            formatter.dateFormat = format
            if let date = formatter.date(from: trimmed) { return date }
        }
        let dayFormatter = DateFormatter()
        dayFormatter.locale = Locale(identifier: "en_US_POSIX")
        dayFormatter.timeZone = calendar.timeZone
        dayFormatter.dateFormat = "yyyy-MM-dd"
        if let day = dayFormatter.date(from: trimmed) {
            return calendar.date(bySettingHour: 9, minute: 0, second: 0, of: day) ?? day
        }
        return nil
    }

    private func recurrence(from raw: String, anchor: Date) -> TodoRecurrence? {
        let lowered = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch lowered {
        case "daily", "every day", "每天", "每日", "天天":
            return TodoRecurrence(kind: .daily)
        case "weekdays", "every weekday", "工作日":
            return TodoRecurrence(kind: .weekdays)
        case "weekly", "every week", "每周":
            return TodoRecurrence(kind: .weekly, weekdays: [calendar.component(.weekday, from: anchor)])
        case "monthly", "every month", "每月":
            return TodoRecurrence(kind: .monthly, dayOfMonth: calendar.component(.day, from: anchor))
        default:
            return TodoQuickAddParser.parse(raw + " 提醒", now: anchor, calendar: calendar).recurrence
        }
    }

    private func json(_ item: TodoItem) -> [String: Any] {
        var value: [String: Any] = [
            "id": item.id.uuidString,
            "title": item.title,
            "notes": item.notes,
            "completed": item.isCompleted,
            "pinned": item.isPinned,
            "createdAt": iso(item.createdAt),
            "updatedAt": iso(item.updatedAt)
        ]
        value["due"] = item.dueDate.map { iso($0) } ?? NSNull()
        if let due = item.dueDate {
            let seconds = due.timeIntervalSince(now())
            value["secondsUntilDue"] = seconds
            value["overdue"] = seconds <= 0
        }
        if let recurrence = item.recurrence {
            var rule: [String: Any] = ["kind": recurrence.kind.rawValue]
            if !recurrence.weekdays.isEmpty { rule["weekdays"] = recurrence.weekdays }
            if let day = recurrence.dayOfMonth { rule["dayOfMonth"] = day }
            rule["summary"] = TodoSchedule.summary(of: recurrence, anchor: item.dueDate ?? item.createdAt,
                                                   language: .english, calendar: calendar)
            value["recurrence"] = rule
        } else {
            value["recurrence"] = NSNull()
        }
        if let completedAt = item.completedAt { value["completedAt"] = iso(completedAt) }
        if let focus = item.focusSeconds { value["focusSeconds"] = focus }
        return value
    }

    private func iso(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.timeZone = calendar.timeZone
        return formatter.string(from: date)
    }

    private static func json(_ object: [String: Any]) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .withoutEscapingSlashes]) else {
            return "{}"
        }
        return String(decoding: data, as: UTF8.self)
    }
}

/// Entry point for `NotchTodo --mcp`. Resolves the same database the app uses and
/// serves MCP on stdio until the client closes the pipe.
enum TodoMCPHost {
    static func run() {
        let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let override = ProcessInfo.processInfo.environment["NOTCHTODO_DB"].map { URL(fileURLWithPath: $0) }
        let url = override ?? root.appendingPathComponent("NotchTodo/tasks.sqlite")
        TodoMCPServer(repository: TodoRepository(url: url)).run()
    }
}
#endif
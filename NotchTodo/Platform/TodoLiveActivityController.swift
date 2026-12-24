import ActivityKit
import OSLog
import SwiftUI
import UIKit

@MainActor
final class TodoLiveActivityController {
    static let shared = TodoLiveActivityController()
    let store = TodoStore()

    private let settings = AppSettings.shared
    private let logger = Logger(subsystem: "dev.notchtodo.demo", category: "LiveActivity")
    private var refreshTask: Task<Void, Never>?
    private var needsRefresh = false

    private init() {}

    var state: TodoLiveActivity.ContentState? {
        guard settings.liveActivitiesEnabled else { return nil }
        let pending = store.pending
        guard !pending.isEmpty else { return nil }

        var current: TodoLiveActivity.Focus?
        if let task = store.currentTask, let focus = store.archive.focus {
            let elapsed = focus.elapsed(at: focus.startedAt ?? .now)
            current = .init(task: row(for: task),
                            timerStart: focus.startedAt?.addingTimeInterval(-elapsed),
                            pausedSeconds: focus.isPaused ? Int(elapsed.rounded(.down)) : 0)
        }
        let rows = pending.lazy.filter { $0.id != current?.task.id }.prefix(current == nil ? 3 : 2)
        return .init(remaining: pending.count, completed: store.active.count - pending.count,
                     rows: rows.map(row(for:)), focus: current, language: settings.language, accent: settings.accent)
    }

    func refresh() async {
        // Serialize updates from the foreground and App Intents across ActivityKit awaits.
        needsRefresh = true
        if refreshTask == nil {
            refreshTask = Task {
                while needsRefresh {
                    needsRefresh = false
                    await synchronize()
                }
                refreshTask = nil
            }
        }
        await refreshTask?.value
    }

    private func synchronize() async {
        let activities = Activity<TodoLiveActivity>.activities
        guard let state, ActivityAuthorizationInfo().areActivitiesEnabled else {
            for activity in activities { await activity.end(nil, dismissalPolicy: .immediate) }
            return
        }
        let content = ActivityContent(state: state, staleDate: nil)
        let active = activities.filter { $0.activityState == .active || $0.activityState == .stale }
        if let activity = active.first {
            if activity.content.state != state { await activity.update(content) }
            for duplicate in active.dropFirst() { await duplicate.end(nil, dismissalPolicy: .immediate) }
        } else if UIApplication.shared.applicationState == .active {
            do {
                _ = try Activity.request(attributes: TodoLiveActivity(), content: content, pushType: nil)
            } catch {
                logger.error("Could not start live activity: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    private func row(for item: TodoItem) -> TodoLiveActivity.Row {
        // Limit the title before encoding to stay within ActivityKit's 4 KB payload.
        let title = String(item.title.unicodeScalars.prefix(100))
            .split(whereSeparator: \.isNewline).joined(separator: " ")
        return .init(id: item.id, title: title, isPinned: item.isPinned)
    }
}

struct TodoLiveActivityLifecycle: ViewModifier {
    @ObservedObject var store: TodoStore
    @ObservedObject private var settings = AppSettings.shared
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        let controller = TodoLiveActivityController.shared
        content
            .onChange(of: controller.state, initial: true) { _, _ in
                Task { await controller.refresh() }
            }
            .onChange(of: scenePhase, initial: true) { _, phase in
                if phase == .active {
                    store.cloudSync.schedule()
                    Task { await controller.refresh() }
                }
            }
    }
}

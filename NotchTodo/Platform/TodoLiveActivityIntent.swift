import AppIntents
import Foundation

enum LiveTodoAction: String {
    case complete, pause, resume, next, end
}

struct TodoLiveActivityIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "liveActivity.taskAction"
    static let isDiscoverable = false

    @Parameter(title: "liveActivity.taskAction") var operation: String
    @Parameter(title: "list.pending") var taskID: String

    init() {}

    init(_ action: LiveTodoAction, taskID: UUID) {
        operation = action.rawValue
        self.taskID = taskID.uuidString
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        #if !NOTCHTODO_LIVE_ACTIVITY_EXTENSION
        let controller = TodoLiveActivityController.shared
        let store = controller.store
        if AppSettings.shared.liveActivitiesEnabled,
           let action = LiveTodoAction(rawValue: operation), let id = UUID(uuidString: taskID) {
            // Buttons can arrive after a newer snapshot was rendered. Apply each action
            // only if it still matches the current task and expected state.
            switch action {
            case .complete:
                if let item = store.pending.first(where: { $0.id == id }) { store.toggle(item) }
            case .pause:
                if store.currentTask?.id == id && !store.isCurrentTaskPaused { store.toggleTaskPause() }
            case .resume:
                if store.currentTask?.id == id && store.isCurrentTaskPaused { store.toggleTaskPause() }
            case .next:
                if store.currentTask?.id == id { store.switchToNextTask() }
            case .end:
                if store.currentTask?.id == id { store.endFocus() }
            }
            await controller.refresh()
        }
        #endif
        return .result()
    }
}

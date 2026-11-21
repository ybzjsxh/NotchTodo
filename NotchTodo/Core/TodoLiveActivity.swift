#if os(iOS)
import ActivityKit
import Foundation

struct TodoLiveActivity: ActivityAttributes {
    struct Row: Codable, Hashable, Identifiable {
        let id: UUID
        let title: String
        let isPinned: Bool
    }

    struct Focus: Codable, Hashable {
        let task: Row
        let timerStart: Date?
        let pausedSeconds: Int
    }

    struct ContentState: Codable, Hashable {
        let remaining: Int
        let completed: Int
        let rows: [Row]
        let focus: Focus?
        let language: AppLanguage
        let accent: AccentTheme

        var statusIcon: String {
            guard let focus else { return "checkmark.circle.fill" }
            return focus.timerStart == nil ? "pause.circle.fill" : "play.circle.fill"
        }
    }

    static let quickAddURL = URL(string: "notchtodo://add")!
    static let completedURL = URL(string: "notchtodo://completed")!
}
#endif

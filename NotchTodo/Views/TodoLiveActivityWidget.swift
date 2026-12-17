import ActivityKit
import SwiftUI
import WidgetKit

@main
struct TodoLiveActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: TodoLiveActivity.self) { context in
            LiveTodoPanel(state: context.state)
                .padding(14)
                // ActivityKit can clip content beyond the Lock Screen height limit.
                .frame(maxHeight: 160)
                .activityBackgroundTint(.black)
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            let state = context.state
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    LiveTodoWordmark(accent: state.accent.color)
                        .padding(.leading, 6)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    HStack(spacing: 7) {
                        if state.focus != nil {
                            Text(state.remaining, format: .number.locale(state.language.locale))
                                .font(.caption.monospacedDigit().weight(.semibold))
                                .accessibilityLabel(state.language.text("liveActivity.remaining", state.remaining))
                        }
                        LiveTodoAddButton(state: state)
                    }
                    .foregroundStyle(state.accent.color)
                    .padding(.trailing, 6)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    LiveTodoPanel(state: state, isIsland: true)
                        .padding(.horizontal, 5)
                }
            } compactLeading: {
                statusIcon(state)
            } compactTrailing: {
                Group {
                    if let focus = state.focus {
                        LiveTodoElapsedText(focus: focus, language: state.language)
                            .frame(maxWidth: 58, alignment: .trailing)
                    } else {
                        Text(state.remaining, format: .number.locale(state.language.locale))
                            .accessibilityLabel(state.language.text("liveActivity.remaining", state.remaining))
                            .fixedSize()
                    }
                }
                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                .foregroundStyle(state.accent.color)
            } minimal: {
                statusIcon(state)
            }
            .keylineTint(state.accent.color)
        }
    }

    private func statusIcon(_ state: TodoLiveActivity.ContentState) -> some View {
        Image(systemName: state.statusIcon)
            .foregroundStyle(state.accent.color)
            .accessibilityLabel(state.language.text("liveActivity.remaining", state.remaining))
    }
}

private struct LiveTodoWordmark: View {
    let accent: Color

    var body: some View {
        HStack(spacing: 0) {
            Text(verbatim: "notch").foregroundStyle(.white)
            Text(verbatim: "todo").foregroundStyle(accent)
        }
        .font(.system(.subheadline, design: .rounded, weight: .semibold))
        .fixedSize()
        .accessibilityLabel(Text(verbatim: "NotchTodo"))
    }
}

private struct LiveTodoAddButton: View {
    let state: TodoLiveActivity.ContentState

    var body: some View {
        Link(destination: TodoLiveActivity.quickAddURL) {
            Image(systemName: "plus.circle.fill")
                .font(.title3)
                .foregroundStyle(state.accent.color)
        }
        .accessibilityLabel(state.language.text("list.add"))
    }
}

private struct LiveTodoPanel: View {
    let state: TodoLiveActivity.ContentState
    var isIsland = false
    private var language: AppLanguage { state.language }
    private var accent: Color { state.accent.color }

    var body: some View {
        Group {
            if isIsland {
                panel(rowLimit: state.focus == nil ? 2 : 1)
            } else {
                ViewThatFits(in: .vertical) {
                    if state.focus == nil {
                        panel(rowLimit: 3)
                    }
                    panel(rowLimit: 2)
                    panel(rowLimit: 1)
                    panel(rowLimit: 0)
                }
            }
        }
        .font(.caption)
        .foregroundStyle(.white)
        .environment(\.locale, language.locale)
        .environment(\.colorScheme, .dark)
    }

    private func panel(rowLimit: Int) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if !isIsland {
                HStack(spacing: 6) {
                    LiveTodoWordmark(accent: accent)
                    Spacer(minLength: 0)
                    taskCounts
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                    LiveTodoAddButton(state: state)
                }
            }
            if let focus = state.focus {
                focusCard(focus)
            }
            if isIsland && state.focus == nil {
                taskCounts.frame(maxWidth: .infinity, alignment: .leading)
            }
            ForEach(state.rows.prefix(rowLimit)) { task in
                HStack(spacing: 8) {
                    Button(intent: TodoLiveActivityIntent(.complete, taskID: task.id)) {
                        Image(systemName: "circle")
                            .font(.system(size: 17, weight: .light))
                            .foregroundStyle(accent)
                            .frame(width: 28, height: 28)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(language.text("list.markComplete")), \(task.title)")
                    Text(task.title).fontWeight(.medium).lineLimit(1).privacySensitive()
                    Spacer(minLength: 0)
                    if task.isPinned {
                        Image(systemName: "pin.fill").font(.caption2).foregroundStyle(accent)
                    }
                }
                .padding(.horizontal, 5)
                .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 9))
            }
        }
    }

    private var taskCounts: some View {
        HStack(spacing: 6) {
            countPill(language.text("list.pending"), count: state.remaining, color: accent)
                .accessibilityAddTraits(.isSelected)
            Link(destination: TodoLiveActivity.completedURL) {
                countPill(language.text("list.completed"), count: state.completed, color: .white.opacity(0.75))
            }
        }
    }

    private func countPill(_ title: String, count: Int, color: Color) -> some View {
        HStack(spacing: 4) {
            Text(title)
            Text(count, format: .number).monospacedDigit()
        }
        .font(.caption2.weight(.semibold))
        .foregroundStyle(color)
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(color.opacity(0.13), in: Capsule())
        .accessibilityElement(children: .combine)
    }

    private func focusCard(_ focus: TodoLiveActivity.Focus) -> some View {
        let paused = focus.timerStart == nil
        let status = language.text(paused ? "focus.paused" : "focus.active")
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: state.statusIcon)
                    .foregroundStyle(accent)
                    .accessibilityLabel(status)
                Text(focus.task.title).fontWeight(.semibold).lineLimit(1).privacySensitive()
                Spacer(minLength: 0)
                LiveTodoElapsedText(focus: focus, language: language)
                    .fontWeight(.semibold)
                    .foregroundStyle(accent)
                    .frame(maxWidth: 64, alignment: .trailing)
            }
            HStack(spacing: 6) {
                focusButton(.complete, title: "action.done", icon: "checkmark", id: focus.task.id)
                focusButton(paused ? .resume : .pause, title: paused ? "focus.resume" : "focus.pause",
                            icon: paused ? "play.fill" : "pause.fill", id: focus.task.id)
                if state.remaining > 1 {
                    focusButton(.next, title: "focus.nextShort", accessibilityLabel: "focus.next",
                                icon: "forward.end.fill", id: focus.task.id)
                }
                focusButton(.end, title: "focus.endShort", accessibilityLabel: "focus.end",
                            icon: "stop.fill", id: focus.task.id)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .padding(7)
        .background(.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 12))
    }

    private func focusButton(_ action: LiveTodoAction, title: String, accessibilityLabel: String? = nil,
                             icon: String, id: UUID) -> some View {
        Button(intent: TodoLiveActivityIntent(action, taskID: id)) {
            Label(language.text(title), systemImage: icon).lineLimit(1)
        }
        .accessibilityLabel(language.text(accessibilityLabel ?? title))
    }
}

private struct LiveTodoElapsedText: View {
    let focus: TodoLiveActivity.Focus
    let language: AppLanguage

    var body: some View {
        Group {
            if let start = focus.timerStart {
                Text(start, style: .timer)
                    .multilineTextAlignment(.trailing)
            } else {
                let pattern: Duration.TimeFormatStyle.Pattern =
                    focus.pausedSeconds >= 3600 ? .hourMinuteSecond : .minuteSecond(padMinuteToLength: 2)
                Text(Duration.seconds(focus.pausedSeconds).formatted(.time(pattern: pattern).locale(language.locale)))
            }
        }
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.75)
    }
}

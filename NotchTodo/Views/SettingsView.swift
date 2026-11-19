import SwiftUI

struct SettingsView: View {
    @ObservedObject var store: TodoStore
    @ObservedObject private var settings = AppSettings.shared
    @Environment(\.dismiss) private var dismiss
    @State private var confirmReset = false
    var showsDone = false
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Label("设置", systemImage: "slider.horizontal.3").font(.title2.weight(.semibold))
                Spacer()
                if showsDone { Button("完成") { dismiss() }.keyboardShortcut(.defaultAction) }
            }.padding(24)
            Form {
                Section {
                    TodoActivityHeatmap(items: store.items, accent: settings.accent.color)
                } header: {
                    Label("待办活跃度", systemImage: "chart.bar.fill")
                }
                Section("外观") {
                    Picker("显示模式", selection: $settings.appearance) {
                        ForEach(AppAppearance.allCases) { Text($0.title).tag($0) }
                    }
                    Picker("主题色", selection: $settings.accent) {
                        ForEach(AccentTheme.allCases) { Text($0.title).tag($0) }
                    }
                    HStack(spacing: 14) {
                        ForEach(AccentTheme.allCases) { theme in
                            Button { settings.accent = theme } label: {
                                Circle().fill(theme.color).frame(width: 30, height: 30)
                                    .overlay { if settings.accent == theme { Image(systemName: "checkmark").font(.caption.bold()).foregroundStyle(.black) } }
                            }.buttonStyle(.plain).accessibilityLabel(theme.title)
                                .accessibilityAddTraits(settings.accent == theme ? .isSelected : [])
                        }
                    }.padding(.vertical, 6)
                    Label("把重要的事，留在眼前", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.primary).padding(12).frame(maxWidth: .infinity, alignment: .leading)
                        .background(settings.accent.color.opacity(0.18), in: RoundedRectangle(cornerRadius: 10))
                }
                #if os(macOS)
                Section("刘海交互") {
                    Toggle("鼠标悬停时展开", isOn: $settings.hoverEnabled)
                    Picker("移出后的收起延迟", selection: $settings.collapseDelay) {
                        Text("灵敏 · 260 毫秒").tag(260)
                        Text("适中 · 500 毫秒").tag(500)
                        Text("从容 · 800 毫秒").tag(800)
                    }
                    Toggle("平滑展开与收起动画", isOn: $settings.animationsEnabled)
                    Text("关闭悬停后，仍可点击刘海或使用 ⌘⇧Space 展开。系统「减少动态效果」优先于动画设置。")
                        .font(.caption).foregroundStyle(.secondary)
                }
                #endif
                Section("关于") {
                    LabeledContent("NotchTodo", value: "\(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—") (\(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "—"))")
                    Text("设置自动保存在当前设备。待办保存在本地，iCloud 同步尚未接入。")
                        .font(.caption).foregroundStyle(.secondary)
                    Button("恢复默认设置", role: .destructive) { confirmReset = true }
                }
            }.formStyle(.grouped)
        }
        #if os(macOS)
        .frame(minWidth: 450, idealWidth: 480, minHeight: 570)
        #endif
        .modifier(AppStyle())
        .confirmationDialog("恢复默认外观和交互设置？待办内容不会改变。", isPresented: $confirmReset) {
            Button("恢复默认设置", role: .destructive) { settings.reset() }
        }
    }
}

private struct TodoActivityHeatmap: View {
    let items: [TodoItem]
    let accent: Color
    @State private var now = Date.now
    @State private var selectedDate: Date?
    @State private var hoveredDate: Date?
    @ScaledMetric(relativeTo: .caption2) private var cellSize = 16.0
    private let spacing: CGFloat = 4
    private let weekdays = ["一", "二", "三", "四", "五", "六", "日"]

    var body: some View {
        let activity = TodoActivity(items: items, now: now, calendar: Calendar(identifier: .gregorian))
        let days = activity.weeks.lazy.joined()
        let selected = days.first { $0.date == selectedDate } ?? activity.today
        let focused = days.first { $0.date == hoveredDate } ?? selected

        VStack(alignment: .leading, spacing: 10) {
            Text("最近 \(TodoActivity.weekCount) 周 · 按创建日期统计")
                .font(.caption)
                .foregroundStyle(.secondary)

            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: spacing) {
                    VStack(spacing: spacing) {
                        ForEach(weekdays, id: \.self) { weekday in
                            Text(weekday)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .frame(width: cellSize, height: cellSize)
                        }
                    }
                    .padding(.trailing, spacing)
                    .accessibilityHidden(true)

                    ForEach(activity.weeks, id: \.first?.date) { week in
                        VStack(spacing: spacing) {
                            ForEach(week) { day in
                                Button { selectedDate = day.date } label: {
                                    tile(level: min(day.count, 4))
                                        .overlay {
                                            if day.date == focused.date {
                                                RoundedRectangle(cornerRadius: 4)
                                                    .strokeBorder(.primary.opacity(0.65), lineWidth: 1)
                                            }
                                        }
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(summary(for: day))
                                .accessibilityAddTraits(day.date == selected.date ? .isSelected : [])
                                #if os(macOS)
                                .onHover { isHovering in
                                    if isHovering { hoveredDate = day.date }
                                    else if hoveredDate == day.date { hoveredDate = nil }
                                }
                                .help(summary(for: day))
                                #endif
                            }
                        }
                    }
                }
            }
            .scrollIndicators(.hidden)

            ViewThatFits(in: .horizontal) {
                HStack {
                    Text(summary(for: focused)).fixedSize()
                    Spacer(minLength: 8)
                    legend
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text(summary(for: focused))
                    legend
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in now = .now }
        .onReceive(NotificationCenter.default.publisher(for: .NSSystemTimeZoneDidChange)) { _ in
            now = .now
            selectedDate = nil
            hoveredDate = nil
        }
    }

    private var legend: some View {
        HStack(spacing: spacing) {
            Text("少")
            ForEach(0..<5) { level in
                tile(level: level, size: 9)
            }
            Text("多")
        }
        .accessibilityHidden(true)
    }

    private func tile(level: Int, size: CGFloat? = nil) -> some View {
        RoundedRectangle(cornerRadius: size == nil ? 4 : 2)
            .fill(level == 0 ? Color.primary.opacity(0.10) : accent.opacity(0.24 + 0.19 * Double(level)))
            .frame(width: size ?? cellSize, height: size ?? cellSize)
    }

    private func summary(for day: TodoActivity.Day) -> String {
        let date = day.date.formatted(.dateTime.year().month().day().locale(Locale(identifier: "zh_CN")))
        return "\(date) · \(day.count) 条待办"
    }
}

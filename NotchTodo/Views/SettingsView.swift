import SwiftUI

struct SettingsView: View {
    @ObservedObject var store: TodoStore
    @ObservedObject private var settings = AppSettings.shared
    @Environment(\.dismiss) private var dismiss
    @State private var confirmReset = false
    var showsDone = false
    var body: some View {
        let language = settings.language
        VStack(spacing: 0) {
            HStack {
                Label(language.text("settings.title"), systemImage: "slider.horizontal.3").font(.title2.weight(.semibold))
                Spacer()
                if showsDone { Button(language.text("action.done")) { dismiss() }.keyboardShortcut(.defaultAction) }
            }.padding(24)
            Form {
                Section(language.text("settings.general")) {
                    Picker(language.text("settings.language"), selection: $settings.language) {
                        ForEach(AppLanguage.allCases) { Text($0.title).tag($0) }
                    }
                }
                Section {
                    TodoActivityHeatmap(items: store.items, accent: settings.accent.color)
                } header: {
                    Label(language.text("settings.activity"), systemImage: "chart.bar.fill")
                }
                Section(language.text("settings.appearance")) {
                    Picker(language.text("settings.displayMode"), selection: $settings.appearance) {
                        ForEach(AppAppearance.allCases) { Text($0.title(in: language)).tag($0) }
                    }
                    Picker(language.text("settings.accentColor"), selection: $settings.accent) {
                        ForEach(AccentTheme.allCases) { Text($0.title(in: language)).tag($0) }
                    }
                    HStack(spacing: 14) {
                        ForEach(AccentTheme.allCases) { theme in
                            Button { settings.accent = theme } label: {
                                Circle().fill(theme.color).frame(width: 30, height: 30)
                                    .overlay { if settings.accent == theme { Image(systemName: "checkmark").font(.caption.bold()).foregroundStyle(.black) } }
                            }.buttonStyle(.plain).accessibilityLabel(theme.title(in: language))
                                .accessibilityAddTraits(settings.accent == theme ? .isSelected : [])
                        }
                    }.padding(.vertical, 6)
                    Label(language.text("settings.accentPreview"), systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.primary).padding(12).frame(maxWidth: .infinity, alignment: .leading)
                        .background(settings.accent.color.opacity(0.18), in: RoundedRectangle(cornerRadius: 10))
                }
                #if os(macOS)
                Section(language.text("settings.notch")) {
                    Toggle(language.text("settings.hover"), isOn: $settings.hoverEnabled)
                    Picker(language.text("settings.collapseDelay"), selection: $settings.collapseDelay) {
                        Text(language.text("settings.delayFast")).tag(260)
                        Text(language.text("settings.delayMedium")).tag(500)
                        Text(language.text("settings.delaySlow")).tag(800)
                    }
                    Toggle(language.text("settings.animations"), isOn: $settings.animationsEnabled)
                    Text(language.text("settings.notchHelp"))
                        .font(.caption).foregroundStyle(.secondary)
                }
                #endif
                Section(language.text("settings.about")) {
                    LabeledContent("NotchTodo", value: "\(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—") (\(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "—"))")
                    Text(language.text("settings.storageInfo"))
                        .font(.caption).foregroundStyle(.secondary)
                    Button(language.text("settings.reset"), role: .destructive) { confirmReset = true }
                }
            }.formStyle(.grouped)
        }
        #if os(macOS)
        .frame(minWidth: 450, idealWidth: 480, minHeight: 570)
        #endif
        .modifier(AppStyle())
        .confirmationDialog(language.text("settings.confirmReset"), isPresented: $confirmReset) {
            Button(language.text("settings.reset"), role: .destructive) { settings.reset() }
            Button(language.text("action.cancel"), role: .cancel) {}
        } message: {
            Text(language.text("settings.resetMessage"))
        }
    }
}

private struct TodoActivityHeatmap: View {
    let items: [TodoItem]
    let accent: Color
    @Environment(\.appLanguage) private var language
    @State private var now = Date.now
    @State private var selectedDate: Date?
    @State private var hoveredDate: Date?
    @ScaledMetric(relativeTo: .caption2) private var cellSize = 16.0
    private let spacing: CGFloat = 4

    var body: some View {
        let activity = TodoActivity(items: items, now: now, calendar: Calendar(identifier: .gregorian))
        let weekdays = weekdayLabels
        let days = activity.weeks.lazy.joined()
        let selected = days.first { $0.date == selectedDate } ?? activity.today
        let focused = days.first { $0.date == hoveredDate } ?? selected

        VStack(alignment: .leading, spacing: 10) {
            Text(language.text("activity.range", TodoActivity.weekCount))
                .font(.caption)
                .foregroundStyle(.secondary)

            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: spacing) {
                    VStack(spacing: spacing) {
                        ForEach(weekdays.indices, id: \.self) { index in
                            Text(weekdays[index])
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

    private var weekdayLabels: [String] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = language.locale
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        return Array(symbols.dropFirst()) + symbols.prefix(1)
    }

    private var legend: some View {
        HStack(spacing: spacing) {
            Text(language.text("activity.less"))
            ForEach(0..<5) { level in
                tile(level: level, size: 9)
            }
            Text(language.text("activity.more"))
        }
        .accessibilityHidden(true)
    }

    private func tile(level: Int, size: CGFloat? = nil) -> some View {
        RoundedRectangle(cornerRadius: size == nil ? 4 : 2)
            .fill(level == 0 ? Color.primary.opacity(0.10) : accent.opacity(0.24 + 0.19 * Double(level)))
            .frame(width: size ?? cellSize, height: size ?? cellSize)
    }

    private func summary(for day: TodoActivity.Day) -> String {
        let date = day.date.formatted(.dateTime.year().month().day().locale(language.locale))
        return language.text("activity.summary", date, day.count)
    }
}

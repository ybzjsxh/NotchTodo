import SwiftUI
#if os(macOS)
import AppKit
#endif

struct SettingsView: View {
    @ObservedObject var store: TodoStore
    @ObservedObject private var settings = AppSettings.shared
    @ObservedObject private var updater = AppUpdateChecker.shared
    @Environment(\.colorScheme) private var systemScheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.dismiss) private var dismiss
    @State private var confirmReset = false
    @State private var iconChangeFailed = false
    #if os(macOS)
    private enum Pane { case general, appearance, typography }
    @State private var pane = Pane.general
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    #endif
    var showsDone = false

    /// Settings applies `AppStyle` to its own body, and a modifier's environment only reaches the
    /// views inside it — never this struct's own `@Environment` reads. Resolving the palette from
    /// the settings keeps the pane tint, swatches and preview live while the color is picked.
    private var palette: AccentPalette {
        settings.accent.palette(for: settings.appearance.scheme ?? systemScheme,
                                increasedContrast: contrast == .increased)
    }

    var body: some View {
        let language = settings.language
        VStack(spacing: 0) {
            HStack {
                Label(language.text("settings.title"), systemImage: "slider.horizontal.3").font(.title2.weight(.semibold))
                Spacer()
                if showsDone { Button(language.text("action.done")) { dismiss() }.keyboardShortcut(.defaultAction) }
            }.padding(24)
            #if os(macOS)
            paneTabs(language: language)
                .padding(.bottom, 12)
            // Keep the forms mounted so switching panes preserves their scroll and heatmap state.
            ZStack {
                generalForm
                    .modifier(SettingsPaneVisibility(isSelected: pane == .general))
                Form {
                    appearanceThemeSection
                    appIconSection
                    NotchAppearanceSettings(settings: settings)
                }
                .formStyle(.grouped)
                .modifier(SettingsPaneVisibility(isSelected: pane == .appearance))
                Form { typographyOptions }
                    .formStyle(.grouped)
                    .modifier(SettingsPaneVisibility(isSelected: pane == .typography))
            }
            #else
            generalForm
            #endif
        }
        #if os(macOS)
        .frame(minWidth: 450, idealWidth: 540, minHeight: 420)
        #endif
        .modifier(AppStyle())
        .confirmationDialog(language.text("settings.confirmReset"), isPresented: $confirmReset) {
            #if os(macOS)
            // macOS treats Restore Defaults as a deliberate action: the confirm button keeps the default
            // (non-destructive) style so Return works, and only iOS marks it red as iOS alerts require.
            Button(language.text("settings.reset")) { restoreDefaults() }
                .keyboardShortcut(.defaultAction)
            #else
            Button(language.text("settings.reset"), role: .destructive) { restoreDefaults() }
            #endif
            Button(language.text("action.cancel"), role: .cancel) {}
        } message: {
            Text(language.text("settings.resetMessage"))
        }
        .alert(language.text("settings.appIconChangeFailed"), isPresented: $iconChangeFailed) {
            Button(language.text("action.ok"), role: .cancel) {}
        }
    }

    private func selectIcon(_ choice: AppIconChoice) {
        guard choice != settings.appIcon else { return }
        let previous = settings.appIcon
        settings.appIcon = choice
        AppIconController.apply(choice) { success in
            guard success else {
                settings.appIcon = previous
                iconChangeFailed = true
                return
            }
        }
    }

    private func restoreDefaults() {
        let previousIcon = settings.appIcon
        settings.reset()
        guard previousIcon != .defaultChoice else { return }
        AppIconController.apply(.defaultChoice) { success in
            guard success else {
                settings.appIcon = previousIcon
                iconChangeFailed = true
                return
            }
        }
    }

    #if os(macOS)
    // SwiftUI's segmented style only renders the title of each option, so the icon-over-label
    // tab bar is built by hand to keep the pane switcher readable at a glance.
    private struct PaneTab {
        let pane: Pane
        let icon: String
        let title: String
    }

    private func paneTabs(language: AppLanguage) -> some View {
        let tabs = [
            PaneTab(pane: .general, icon: "gearshape", title: language.text("settings.general")),
            PaneTab(pane: .appearance, icon: "paintbrush", title: language.text("settings.appearance")),
            PaneTab(pane: .typography, icon: "textformat.size", title: language.text("settings.typography")),
        ]
        // Tabs share one fixed width, so the selection highlight can be a single pill that
        // slides between them instead of a background that fades in place.
        let tabWidth: CGFloat = 96
        let spacing: CGFloat = 12
        let selection = tabs.firstIndex { $0.pane == pane } ?? 0
        return ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(palette.fill.opacity(0.14))
                .frame(width: tabWidth, height: 54)
                .offset(x: CGFloat(selection) * (tabWidth + spacing))
            HStack(spacing: spacing) {
                ForEach(tabs.indices, id: \.self) { index in
                    let tab = tabs[index]
                    let isSelected = index == selection
                    Button {
                        guard !isSelected else { return }
                        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.22)) { pane = tab.pane }
                    } label: {
                        VStack(spacing: 5) {
                            Image(systemName: tab.icon)
                                .font(.system(size: 20, weight: .regular))
                                .frame(width: 26, height: 22)
                            Text(tab.title).font(.system(size: 12))
                        }
                        .foregroundStyle(isSelected ? palette.ink : Color.secondary)
                        .frame(width: tabWidth, height: 54)
                        .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(tab.title)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
        }
        .frame(maxWidth: .infinity)
    }
    #endif

    private var completionSection: some View {
        let language = settings.language
        return Section {
            Picker(language.text("settings.retention"), selection: $settings.completionRetention) {
                ForEach(CompletionRetention.allCases) { retention in
                    Text(retention.title(in: language)).tag(retention)
                }
            }
            .refreshPickerTint(palette.inkHex)
        } header: {
            Text(language.text("settings.completed"))
        } footer: {
            Text(language.text("settings.retentionHelp"))
        }
    }

    private var soundSection: some View {
        let language = settings.language
        return Section {
            Toggle(language.text("settings.completionSound"), isOn: $settings.completionSoundEnabled)
        } header: {
            Text(language.text("settings.sound"))
        } footer: {
            Text(language.text("settings.completionSoundHelp"))
        }
    }

    private var generalForm: some View {
        let language = settings.language
        return Form {
            activitySection
            Section(language.text("settings.general")) {
                Picker(language.text("settings.language"), selection: $settings.language) {
                    ForEach(AppLanguage.allCases) { Text($0.title).tag($0) }
                }
                .refreshPickerTint(palette.inkHex)
            }
            completionSection
            soundSection
            #if os(iOS)
            appearanceThemeSection
            appIconSection
            typographyOptions
            Section {
                Toggle(language.text("settings.liveActivities"), isOn: $settings.liveActivitiesEnabled)
            } footer: {
                Text(language.text("settings.liveActivitiesHelp"))
            }
            CloudSyncSettings(store: store, sync: store.cloudSync, language: language)
            #endif
            #if os(macOS)
            Section {
                Toggle(isOn: $settings.showsMenuBarIcon) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(language.text("settings.showMenuBarIcon"))
                        Text(language.text("settings.menuBarHelp"))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            } header: {
                Text(language.text("settings.menuBar"))
            }
            Section(language.text("settings.notch")) {
                Picker(language.text("settings.notchHeight"), selection: $settings.notchClosedHeightMode) {
                    ForEach(NotchClosedHeightMode.allCases) { mode in
                        Text(mode.title(in: language)).tag(mode)
                    }
                }
                Picker(language.text("settings.notchTitlePosition"), selection: $settings.notchTitlePosition) {
                    ForEach(NotchTitlePosition.allCases) { position in
                        Text(position.title(in: language)).tag(position)
                    }
                }
                Toggle(language.text("settings.hover"), isOn: $settings.hoverEnabled)
                Toggle(isOn: $settings.hoverRevealEnabled) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(language.text("settings.hoverReveal"))
                        Text(language.text("settings.hoverRevealHelp"))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                if settings.hoverEnabled && settings.hoverRevealEnabled {
                    VStack(alignment: .leading, spacing: 6) {
                        LabeledContent(language.text("settings.hoverOpenDelay"),
                                       value: language.text("settings.seconds", settings.hoverOpenDelay))
                            .monospacedDigit()
                        Slider(value: $settings.hoverOpenDelay, in: 0...1, step: 0.1) {
                            Text(language.text("settings.hoverOpenDelay"))
                        }
                        .labelsHidden()
                        .accessibilityValue(language.text("settings.seconds", settings.hoverOpenDelay))
                    }
                }
                Picker(language.text("settings.collapseDelay"), selection: $settings.collapseDelay) {
                    Text(language.text("settings.delayFast")).tag(260)
                    Text(language.text("settings.delayMedium")).tag(500)
                    Text(language.text("settings.delaySlow")).tag(800)
                }
                Toggle(language.text("settings.animations"), isOn: $settings.animationsEnabled)
                Text(language.text("settings.notchHelp"))
                    .font(.caption).foregroundStyle(.secondary)
            }
            CloudSyncSettings(store: store, sync: store.cloudSync, language: language)
            #endif
            Section(language.text("settings.about")) {
                #if os(macOS)
                versionRow(language: language)
                updateStatusRow(language: language)
                Toggle(isOn: $settings.autoUpdateCheckEnabled) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(language.text("settings.autoUpdateCheck"))
                        Text(language.text("settings.autoUpdateCheckHelp"))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                #else
                LabeledContent("NotchTodo", value: versionText)
                #endif
                Text(language.text("settings.storageInfo"))
                    .font(.caption).foregroundStyle(.secondary)
                #if os(iOS)
                Button(language.text("settings.reset"), role: .destructive) { confirmReset = true }
                #else
                Button(language.text("settings.reset")) { confirmReset = true }
                #endif
                #if os(macOS)
                // Without a menu bar icon this is the only way to quit the menu-bar-only app.
                if !settings.showsMenuBarIcon {
                    Button(language.text("settings.quit")) { NSApp.terminate(nil) }
                }
                #endif
            }
        }.formStyle(.grouped)
    }

    private var versionText: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "—"
        return "\(version) (\(build))"
    }

    #if os(macOS)
    private func versionRow(language: AppLanguage) -> some View {
        HStack(spacing: 10) {
            Text("NotchTodo")
            Spacer(minLength: 8)
            Text(versionText)
                .monospacedDigit()
                .foregroundStyle(.secondary)
            Button(language.text("settings.checkForUpdates")) {
                Task { await AppUpdateCoordinator.checkManually() }
            }
            .disabled(updater.isChecking)
        }
    }

    @ViewBuilder
    private func updateStatusRow(language: AppLanguage) -> some View {
        switch updater.state {
        case .idle:
            EmptyView()
        case .checking:
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text(language.text("update.checking"))
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        case .upToDate:
            Label(language.text("update.upToDate"), systemImage: "checkmark.circle.fill")
                .font(.caption)
                .foregroundStyle(.secondary)
        case .available(let release):
            HStack(spacing: 8) {
                Label(language.text("update.available.status", release.version), systemImage: "arrow.down.circle.fill")
                    .font(.caption)
                    .foregroundStyle(palette.ink)
                Spacer(minLength: 8)
                Button(language.text("update.download")) {
                    updater.markNotified(release)
                    NSWorkspace.shared.open(release.downloadURL ?? release.pageURL)
                }
                .font(.caption)
                .buttonStyle(.link)
            }
        case .failed(let failure):
            Label(failure.message(in: language), systemImage: "exclamationmark.triangle.fill")
                .font(.caption)
                .foregroundStyle(.orange)
        }
    }
    #endif

    private var activitySection: some View {
        Section {
            TodoActivityHeatmap(items: store.items, accent: palette.fill)
        } header: {
            Text(settings.language.text("settings.activity"))
        }
    }

    private var appIconSection: some View {
        let language = settings.language
        let columns = Array(repeating: GridItem(.flexible(minimum: 56), spacing: 10), count: 4)
        return Section {
            LazyVGrid(columns: columns, spacing: 12) {
                ForEach(AppIconChoice.allCases) { choice in
                    AppIconChoiceTile(
                        choice: choice,
                        language: language,
                        isSelected: settings.appIcon == choice,
                        accent: palette.fill
                    ) {
                        selectIcon(choice)
                    }
                }
            }
            .padding(.vertical, 8)
        } header: {
            Text(language.text("settings.appIcon"))
        }
    }

    private var appearanceThemeSection: some View {
        let language = settings.language
        #if os(macOS)
        let title = language.text("settings.appAppearance")
        #else
        let title = language.text("settings.appearance")
        #endif
        return Section(title) {
            Picker(language.text("settings.displayMode"), selection: $settings.appearance) {
                ForEach(AppAppearance.allCases) { Text($0.title(in: language)).tag($0) }
            }
            .refreshPickerTint(palette.inkHex)
            Picker(language.text("settings.accentColor"), selection: $settings.accent) {
                ForEach(AccentTheme.presets) { Text($0.title(in: language)).tag($0) }
                if !settings.accent.isPreset {
                    Text(language.text("accent.custom")).tag(settings.accent)
                }
            }
            .refreshPickerTint(palette.inkHex)
            HStack(spacing: 14) {
                ForEach(AccentTheme.presets) { theme in
                    Button { settings.accent = theme } label: {
                        Circle().fill(theme.color).frame(width: 30, height: 30)
                            .overlay { if settings.accent == theme { Image(systemName: "checkmark").font(.caption.bold()).foregroundStyle(theme.onFill) } }
                    }.buttonStyle(.plain).accessibilityLabel(theme.title(in: language))
                        .accessibilityAddTraits(settings.accent == theme ? .isSelected : [])
                }
            }.padding(.vertical, 6)
            CustomAccentField(settings: settings, language: language)
            Label(language.text("settings.accentPreview"), systemImage: "checkmark.circle.fill")
                .foregroundStyle(.primary).padding(12).frame(maxWidth: .infinity, alignment: .leading)
                .background(palette.fill.opacity(0.18), in: RoundedRectangle(cornerRadius: 10))
        }
    }

    private var typographyOptions: some View {
        let language = settings.language
        let sizeTitle = language.text("settings.fontSize")
        let sizeValue = language.text("settings.points", Int(settings.noteTypography.pointSize))
        return Section(language.text("settings.noteTypography")) {
            fontPicker("settings.bodyFont", selection: $settings.noteTypography.body)
            fontPicker("settings.headingFont", selection: $settings.noteTypography.heading)
            fontPicker("settings.codeFont", selection: $settings.noteTypography.code)
            VStack(alignment: .leading, spacing: 6) {
                LabeledContent(sizeTitle, value: sizeValue).monospacedDigit()
                Slider(value: $settings.noteTypography.pointSize, in: NoteTypography.pointSizeRange, step: 1) {
                    Text(sizeTitle)
                }
                .labelsHidden()
                .accessibilityValue(sizeValue)
            }
            Button(language.text("settings.resetTypography")) {
                settings.noteTypography = NoteTypography()
            }
            .disabled(settings.noteTypography == NoteTypography())
        }
    }

    private func fontPicker(_ key: String, selection: Binding<NoteFont>) -> some View {
        Picker(settings.language.text(key), selection: selection) {
            ForEach(NoteFont.allCases) { font in
                Text(font.title(in: settings.language)).tag(font)
            }
        }
        .pickerStyle(.menu)
        .refreshPickerTint(palette.inkHex)
    }
}

/// Hex field for a custom accent color, with a live swatch and inline validation.
private struct CustomAccentField: View {
    @ObservedObject var settings: AppSettings
    let language: AppLanguage
    @State private var text = ""
    @FocusState private var isFocused: Bool

    private var candidate: AccentTheme? { AccentTheme(rawValue: text) }
    private var showsError: Bool { !text.trimmingCharacters(in: .whitespaces).isEmpty && candidate == nil }
    private var isActive: Bool { candidate == settings.accent }

    var body: some View {
        Group {
            #if os(iOS)
            // Side by side leaves too little room on a phone: the apply button was squeezed into a
            // one-character-wide column and wrapped vertically. Stack the label instead.
            VStack(alignment: .leading, spacing: 8) {
                Text(language.text("settings.customColor"))
                editor
            }
            #else
            LabeledContent(language.text("settings.customColor")) { editor }
            #endif
            if showsError {
                Text(language.text("settings.customColorInvalid"))
                    .font(.caption).foregroundStyle(.red)
            }
        }
        .onAppear { if !settings.accent.isPreset { text = Self.digits(settings.accent.hex) } }
        .onChange(of: settings.accent) { _, new in
            text = new.isPreset ? "" : Self.digits(new.hex)
        }
        .onChange(of: text) { _, new in
            // "#" is drawn outside the field, so keep it out of the editable text.
            let cleaned = new.replacingOccurrences(of: "#", with: "")
            if cleaned != new { text = cleaned }
        }
    }

    private func apply() {
        guard let candidate else { return }
        settings.accent = candidate
        text = Self.digits(candidate.hex)
        isFocused = false
    }

    /// Hex field, swatch and apply button. The field may shrink so the button keeps its label on
    /// one line instead of wrapping.
    private var editor: some View {
        HStack(spacing: 8) {
            HStack(spacing: 2) {
                Text("#")
                    .font(.body.monospaced())
                    .foregroundStyle(.secondary)
                TextField("", text: $text, prompt: Text(verbatim: "RRGGBB").monospaced())
                    .textFieldStyle(.plain)
                    .font(.body.monospaced())
                    .multilineTextAlignment(.leading)
                    .autocorrectionDisabled()
                    #if os(iOS)
                    .textInputAutocapitalization(.characters)
                    .keyboardType(.asciiCapable)
                    #endif
                    .focused($isFocused)
                    .onSubmit(apply)
                    .accessibilityLabel(language.text("settings.customColor"))
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            #if os(iOS)
            .frame(minWidth: 78, maxWidth: .infinity)
            #else
            .frame(width: 120)
            #endif
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(Color.secondary.opacity(0.35), lineWidth: 1)
            )
            Circle()
                .fill(candidate?.color ?? settings.accent.color)
                .frame(width: 16, height: 16)
                .overlay(Circle().strokeBorder(.secondary.opacity(0.35), lineWidth: 1))
                .opacity(candidate == nil ? 0.35 : 1)
                .accessibilityHidden(true)
            Button(language.text("settings.customColorApply"), action: apply)
                .lineLimit(1)
                .fixedSize()
                .disabled(candidate == nil || isActive)
        }
    }

    private static func digits(_ hex: String) -> String {
        hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
    }
}

#if os(macOS)
private struct SettingsPaneVisibility: ViewModifier {
    let isSelected: Bool

    func body(content: Content) -> some View {
        content
            .opacity(isSelected ? 1 : 0)
            .disabled(!isSelected)
            .allowsHitTesting(isSelected)
            .accessibilityHidden(!isSelected)
    }
}

private struct NotchAppearanceSettings: View {
    @ObservedObject var settings: AppSettings
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var widths = NotchWidthLimits(screen: NotchWidthLimits.preferredScreen)

    var body: some View {
        let language = settings.language
        let canAdjustCollapsed = !widths.hasPhysicalNotch || settings.notchWidths.customPhysicalWidth
        Section {
            Toggle(language.text("settings.showsNotchSettings"), isOn: $settings.showsNotchSettings)
            Toggle(language.text("settings.notchShadow"), isOn: $settings.notchShadowEnabled)
            Toggle(language.text("settings.scaleNotchCorners"), isOn: $settings.scalesNotchCorners)
            Toggle(isOn: $settings.usesSimpleNotchClose) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(language.text("settings.simpleNotchClose"))
                    if reduceMotion {
                        Text(language.text("settings.simpleNotchReduceMotion"))
                            .font(.caption).foregroundStyle(.secondary)
                    } else if !settings.animationsEnabled {
                        Text(language.text("settings.simpleNotchCloseHelp"))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            .disabled(!settings.animationsEnabled || reduceMotion)
        } header: {
            Text(language.text("settings.notchAppearance"))
        }
        Section(language.text("settings.notchWidth")) {
            Toggle(language.text("settings.customPhysicalWidth"), isOn: $settings.notchWidths.customPhysicalWidth)
                .disabled(!widths.hasPhysicalNotch)
            widthSlider(language.text("settings.collapsedWidth"), value: Binding(
                get: { widths.collapsedWidth(for: settings.notchWidths) },
                set: { settings.notchWidths.collapsed = $0 }
            ), range: widths.collapsedRange)
            .disabled(!canAdjustCollapsed || widths.collapsedRange.lowerBound == widths.collapsedRange.upperBound)
            widthSlider(language.text("settings.expandedWidth"), value: Binding(
                get: { widths.expandedWidth(for: settings.notchWidths) },
                set: { settings.notchWidths.expanded = $0 }
            ), range: widths.expandedRange)
            .disabled(widths.expandedRange.lowerBound == widths.expandedRange.upperBound)
            HStack {
                Text(language.text("settings.minimumExpandedWidth", Int(widths.expandedRange.lowerBound)))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button(language.text("settings.resetNotchWidths")) {
                    settings.notchWidths = NotchWidthPreferences()
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)) { _ in
            widths = NotchWidthLimits(screen: NotchWidthLimits.preferredScreen)
        }
    }

    private func widthSlider(_ title: String, value: Binding<Double>, range: ClosedRange<Double>) -> some View {
        let formattedWidth = settings.language.text("settings.points", Int(value.wrappedValue))
        // Round the saved width without making SwiftUI lay out a tick for every point.
        let roundedValue = Binding(
            get: { value.wrappedValue },
            set: {
                let width = min(max($0.rounded(), range.lowerBound), range.upperBound)
                if width != value.wrappedValue { value.wrappedValue = width }
            }
        )
        return VStack(alignment: .leading, spacing: 6) {
            LabeledContent(title, value: formattedWidth)
                .monospacedDigit()
            if range.lowerBound < range.upperBound {
                Slider(value: roundedValue, in: range) { Text(title) }
                    .labelsHidden()
                    .accessibilityValue(formattedWidth)
                    .accessibilityAdjustableAction { direction in
                        switch direction {
                        case .increment: roundedValue.wrappedValue += 1
                        case .decrement: roundedValue.wrappedValue -= 1
                        @unknown default: break
                        }
                    }
            }
        }
    }
}
#endif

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

private struct AppIconChoiceTile: View {
    let choice: AppIconChoice
    let language: AppLanguage
    let isSelected: Bool
    let accent: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack(alignment: .bottomTrailing) {
                artwork
                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 17, weight: .semibold))
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, accent)
                        .background(Circle().fill(Color(white: 0.99)).frame(width: 14, height: 14))
                        .offset(x: 2, y: 2)
                }
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(choice.title(in: language))
        .accessibilityValue(isSelected ? language.text("icon.selected") : "")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    @ViewBuilder
    private var artwork: some View {
        if let image = AppIconController.image(for: choice) {
            Image(platformImage: image)
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .frame(width: 64, height: 64)
                .padding(3)
                .overlay {
                    RoundedRectangle(cornerRadius: 17, style: .continuous)
                        .strokeBorder(isSelected ? accent : Color.clear, lineWidth: 2.5)
                }
        } else {
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .fill(Color.secondary.opacity(0.12))
                .frame(width: 64, height: 64)
                .overlay { Image(systemName: "questionmark.square.dashed").foregroundStyle(.secondary) }
        }
    }
}

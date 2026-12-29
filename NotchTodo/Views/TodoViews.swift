import SwiftUI
import CoreText
import UniformTypeIdentifiers
#if os(macOS)
import AppKit
#elseif os(iOS)
import UIKit
#endif

private enum TodoSwipeAction {
    case pin, delete

    var edge: Alignment { self == .pin ? .leading : .trailing }
    var revealEdge: Edge { self == .pin ? .leading : .trailing }
    var color: Color {
        self == .pin ? Color(red: 0.13, green: 0.35, blue: 0.76) : Color(red: 0.76, green: 0.16, blue: 0.23)
    }
}

#if os(iOS)
/// The colored area behind a sliding row, drawn straight from the row's signed offset.
/// A shape interpolates its offset with the same animation as the row's `.offset`, so
/// crossing from one side to the other shrinks one color to zero before the other grows,
/// instead of leaving a mask or color block animating out of step with the row.
private struct SwipeRevealShape: Shape {
    var offset: CGFloat
    let edge: Edge

    var animatableData: CGFloat {
        get { offset }
        set { offset = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let travel = edge == .leading ? max(offset, 0) : max(-offset, 0)
        let width = min(travel, rect.width)
        guard width > 0 else { return Path() }
        let x = edge == .leading ? rect.minX : rect.maxX - width
        return Path(CGRect(x: x, y: rect.minY, width: width, height: rect.height))
    }
}
#endif

private let swipeButtonWidth: CGFloat = 88
/// How far the row must be dragged, in either direction, before releasing keeps an
/// action open or closes one that is already open.
private let swipeCommitDistance: CGFloat = 60
/// How far a touch may travel and still count as a tap on a row.
private let tapMovementLimit: CGFloat = 10
/// How long after the last sideways movement a release still belongs to the swipe.
private let tapSuppressionWindow: TimeInterval = 0.3

private struct TodoRowDrag {
    let id: UUID
    let translation: CGSize
    let location: CGPoint
}

#if os(iOS)
/// Remembers when a row was last dragged sideways so a release right after a swipe is
/// read as the swipe's own end, not a tap. Keeping it in a reference box lets touch
/// updates write the clock without invalidating the list.
private final class TodoListSwipeClock {
    var lastRowSwipe: (id: UUID, at: Date)?
}
#endif

private struct TodoRowFrames: PreferenceKey {
    static let defaultValue: [UUID: CGRect] = [:]
    static func reduce(value: inout [UUID: CGRect], nextValue: () -> [UUID: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

/// Both filter tabs carry their own count, so the selection pill follows measured widths
/// instead of a fixed step. Keyed by the tab's completion state.
private struct TodoFilterFrames: PreferenceKey {
    static let defaultValue: [Bool: CGRect] = [:]
    static func reduce(value: inout [Bool: CGRect], nextValue: () -> [Bool: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

/// The two bulk actions the completed page offers. `older` carries the retention window that
/// produced it so the confirmation can name the same number the menu row shows.
private enum CompletionClear: Identifiable {
    case older(days: Int, cutoff: Date, count: Int)
    case all(count: Int)

    var id: String {
        switch self {
        case .older(let days, _, _): "older-\(days)"
        case .all: "all"
        }
    }

    var count: Int {
        switch self {
        case .older(_, _, let count), .all(let count): count
        }
    }
}

/// The notch panel shows a bounded slice of finished work; the full window holds the archive.
private let completedRecentDays = 7
private let completedRecentLimit = 30

struct TodoListView: View {
    @EnvironmentObject var store: TodoStore
    @ObservedObject private var settings = AppSettings.shared
    @Environment(\.appLanguage) private var language
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accentPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var compact = false
    /// The macOS notch already draws its own dark focus card; the shared list card is for
    /// the full window and iOS. Passing false avoids showing two cards in the notch.
    var showsFocusCard = true
    var onOpenSettings: (() -> Void)?
    /// The notch panel hands its full-history row to the host window instead of growing the list.
    var onShowAllCompleted: (() -> Void)?
    /// The full window is rebuilt when the panel asks for the archive, so it has to land on it.
    var startsOnCompleted = false
    @State private var showingSettings = false
    @State private var query = ""
    @State private var newTitle = ""
    @State private var showCompleted = false
    @State private var selected: TodoItem?
    @State private var pendingDeletion: TodoItem?
    @State private var pendingClear: CompletionClear?
    @State private var clearedBatch: [TodoItem] = []
    @State private var undoToken = 0
    @State private var expandedMonths: [Date: Bool] = [:]
    @State private var quickAddFrame: CGRect = .zero
    @State private var rowFrames: [UUID: CGRect] = [:]
    @State private var listSize: CGSize = .zero
    @State private var revealedAction: (id: UUID, action: TodoSwipeAction)?
    @State private var filterFrames: [Bool: CGRect] = [:]
    #if os(iOS)
    /// A release right after sideways travel is the end of a swipe, not a tap on the row.
    @State private var swipeClock = TodoListSwipeClock()
    #endif
    @GestureState private var drag: TodoRowDrag?
    @FocusState private var adding: Bool
    @Namespace private var contentSpace
    private let listSpace = "todo-list"
    private let filterSpace = "todo-filter"
    private let rowSpacing: CGFloat = 8
    private let reorderHandleWidth: CGFloat = 32
    private var surroundingOpacity: Double { adding ? 0.68 : 1 }
    private var focusAnimation: Animation? {
        settings.animationsEnabled && !reduceMotion ? .easeOut(duration: 0.22) : nil
    }
    private var calendar: Calendar { .current }

    private func items(completed: Bool) -> [TodoItem] {
        store.active.filter { $0.isCompleted == completed &&
            (query.isEmpty || $0.title.localizedCaseInsensitiveContains(query) || $0.notes.localizedCaseInsensitiveContains(query)) }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 14 : 24) {
            if !compact {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(language.text("list.tagline")).font(.caption).foregroundStyle(.secondary)
                        Text(language.text("list.heading")).font(.system(size: 30, weight: .semibold, design: .rounded))
                    }
                    Spacer()
                    Button(action: openSettings) { Image(systemName: "gearshape").font(.title2) }.buttonStyle(.plain).accessibilityLabel(language.text("settings.title"))
                }
                .opacity(surroundingOpacity)
            }
            if showsFocusCard, let task = store.currentTask, let focus = store.archive.focus {
                currentTaskControls(task, focus: focus)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
            if let summary = store.lastFocusSummary {
                FocusSummaryBanner(summary: summary)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
            HStack(spacing: 6) {
                filterButton(language.text("list.pending"), count: store.remaining, completed: false)
                filterButton(language.text("list.completed"), count: store.completedCount, completed: true)
                Spacer()
                if compact { Text(language.text("list.today")).font(.system(size: 9, weight: .medium, design: .monospaced)).tracking(2).foregroundStyle(.secondary) }
            }
            // One pill slides between the tabs, the same way the settings pane switcher does.
            // The tabs are measured because each carries its own count and therefore its own width.
            .background(alignment: .topLeading) {
                Capsule()
                    .fill(palette.fill.opacity(0.09))
                    .frame(width: filterFrames[showCompleted]?.width ?? 0,
                           height: filterFrames[showCompleted]?.height ?? 0)
                    .offset(x: filterFrames[showCompleted]?.minX ?? 0,
                            y: filterFrames[showCompleted]?.minY ?? 0)
                    .animation(slideAnimation, value: showCompleted)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            .coordinateSpace(name: filterSpace)
            .onPreferenceChange(TodoFilterFrames.self) { filterFrames = $0 }
            #if !os(macOS)
            .simultaneousGesture(DragGesture(minimumDistance: 20).onEnded { swipePage($0.translation) })
            #endif
            .opacity(surroundingOpacity)
            quickAdd
            if !compact {
                HStack {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField(language.text("list.search"), text: $query).textFieldStyle(.plain)
                }.font(.callout).padding(.horizontal, 4)
                    .opacity(surroundingOpacity)
            }
            // Each tab is a page, so switching slides the whole list sideways and the two
            // lists never share scroll, swipe or reorder state. The pending page always
            // lives at the leading edge and the completed page at the trailing one, so a
            // page comes in and leaves on its own side of the pager.
            ZStack(alignment: .topLeading) {
                if showCompleted {
                    listPage(completed: true)
                        .transition(.move(edge: .trailing))
                } else {
                    listPage(completed: false)
                        .transition(.move(edge: .leading))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .clipped()
            HStack {
                Circle().fill(palette.fill).frame(width: 5, height: 5)
                Text(language.text("list.localStorage")).font(.system(size: 10))
                Spacer()
                Text(compact ? language.text("list.compactFooter") : language.text("list.offlineFooter")).font(.system(size: 10))
            }.foregroundStyle(.secondary)
                .opacity(surroundingOpacity)
        }
        .padding(compact ? 18 : 28)
        .background(Theme.background(for: colorScheme))
        .coordinateSpace(.named(contentSpace))
        .simultaneousGesture(SpatialTapGesture(coordinateSpace: .named(contentSpace)).onEnded { tap in
            if adding && !quickAddFrame.contains(tap.location) { adding = false }
        })
        .animation(settings.animationsEnabled && !reduceMotion ? .easeOut(duration: 0.18) : nil, value: adding)
        .animation(focusAnimation, value: store.archive.focus?.taskID)
        .animation(focusAnimation, value: store.lastFocusSummary?.id)
        .onChange(of: showCompleted) { setRevealedAction(nil) }
        .onAppear {
            if startsOnCompleted { showCompleted = true }
        }
        .confirmationDialog(language.text("completed.clearConfirmTitle"), isPresented: Binding(
            get: { pendingClear != nil },
            set: { if !$0 { pendingClear = nil } }
        ), titleVisibility: .visible, presenting: pendingClear) { request in
            Button(language.text("completed.clearConfirmAction"), role: .destructive) { clear(request) }
            Button(language.text("action.cancel"), role: .cancel) {}
        } message: { request in
            Text(language.text("completed.clearConfirmMessage", request.count))
        }
        .task(id: undoToken) {
            guard !clearedBatch.isEmpty else { return }
            try? await Task.sleep(for: .seconds(8))
            if !Task.isCancelled { clearedBatch = [] }
        }
        .sheet(item: $selected) { item in TodoEditor(item: item).environmentObject(store).modifier(AppStyle()) }
        .sheet(isPresented: $showingSettings) { SettingsView(store: store, showsDone: true) }
        .alert(language.text("alert.deleteTitle"), isPresented: Binding(
            get: { pendingDeletion != nil },
            set: { if !$0 { pendingDeletion = nil } }
        ), presenting: pendingDeletion) { item in
            Button(language.text("action.cancel"), role: .cancel) {}
            Button(language.text("action.delete"), role: .destructive) {
                if let current = store.active.first(where: { $0.id == item.id }) { store.delete(current) }
            }
        } message: { item in
            Text(item.title)
        }
        .alert(language.text("alert.storageTitle"), isPresented: Binding(get: { store.error != nil }, set: { if !$0 { store.error = nil } })) {
            Button(language.text("action.ok")) { store.error = nil }
        } message: { Text(store.error?.message(in: language) ?? "") }
        #if os(iOS)
        .onOpenURL { url in
            switch url {
            case TodoLiveActivity.quickAddURL:
                selectFilter(false)
                query = ""
                adding = true
            case TodoLiveActivity.completedURL:
                selectFilter(true)
                query = ""
                adding = false
            default:
                break
            }
        }
        #endif
    }

    /// One tab's page. Taking its own completion state instead of reading `showCompleted`
    /// lets the pager hold both pages while one slides out and the next slides in.
    private func listPage(completed: Bool) -> some View {
        let items = items(completed: completed)
        return ScrollView {
            LazyVStack(spacing: rowSpacing) {
                // Stays above the empty state: clearing the last item must still be undoable.
                if completed && !clearedBatch.isEmpty { undoRow }
                if items.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: completed ? "checkmark.seal" : "leaf").font(.system(size: 30, weight: .light)).foregroundStyle(palette.ink)
                        Text(emptyTitle(completed: completed)).font(.headline)
                        Text(language.text("list.emptyHint")).font(.caption).foregroundStyle(.secondary)
                        if store.active.isEmpty {
                            Button(language.text("list.loadExamples")) { store.addExamples(in: language) }.font(.caption).tint(palette.ink)
                        }
                    }.frame(maxWidth: .infinity).padding(.vertical, compact ? 22 : 65)
                }
                if !items.isEmpty {
                    if completed {
                        completedLog(items)
                    } else {
                        ForEach(items) { item in
                            todoRow(item, in: items, reorderable: true, showsCompletionDate: false)
                        }
                    }
                }
            }
        }
        .coordinateSpace(name: listSpace)
        .onGeometryChange(for: CGSize.self, of: \.size) { listSize = $0 }
        .onPreferenceChange(TodoRowFrames.self) { rowFrames = $0 }
        .overlay {
            if let drag, let target = reorderTarget(at: drag.location, from: drag.id, in: items) {
                let height: CGFloat = 2
                let y = target.edge == .top ? target.frame.minY - rowSpacing / 2 : target.frame.maxY + rowSpacing / 2
                Capsule()
                    .fill(palette.ink)
                    .frame(width: target.frame.width, height: height)
                    .position(x: target.frame.midX, y: min(max(y, height / 2), listSize.height - height / 2))
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        #if os(macOS)
        .background {
            TodoSwipeMonitor(
                rowAt: { point in
                    guard drag == nil else { return nil }
                    return rowFrames.first(where: { $0.value.contains(point) })?.key
                },
                onSwipe: { id, action in
                    if let revealedAction, revealedAction.id == id, revealedAction.action != action {
                        setRevealedAction(nil)
                    } else if !completed || action != .pin {
                        // Finished items are archived, not curated: pinning has no meaning here.
                        setRevealedAction((id, action))
                    }
                },
                onClick: { id in
                    if let revealedAction, id != revealedAction.id { setRevealedAction(nil) }
                },
                onVerticalScroll: { setRevealedAction(nil) },
                // Rows keep the sideways gesture for pin and delete; only empty space pages.
                onPageSwipe: { swipePage($0) }
            )
        }
        #else
        .simultaneousGesture(DragGesture(minimumDistance: 12).onChanged { value in
            let width = value.translation.width
            let height = value.translation.height
            if abs(height) > abs(width) * 1.2 { setRevealedAction(nil) }
        })
        // Only a swipe that starts off the rows turns the page, so a row swipe keeps
        // belonging to the row's own pin and delete actions.
        .simultaneousGesture(DragGesture(minimumDistance: 20, coordinateSpace: .named(listSpace)).onEnded { value in
            guard !rowFrames.contains(where: { $0.value.contains(value.startLocation) }) else { return }
            swipePage(value.translation)
        })
        .simultaneousGesture(SpatialTapGesture(coordinateSpace: .named(listSpace)).onEnded { tap in
            dismissRevealedAction(tapping: tap.location)
        })
        #endif
        .onChange(of: items.map(\.id)) { setRevealedAction(nil) }
        .onChange(of: selected?.id) { setRevealedAction(nil) }
        .onChange(of: drag?.id) { setRevealedAction(nil) }
        // Pages are opaque while they slide, so one covers the other instead of showing through.
        .background(Theme.background(for: colorScheme))
        .opacity(surroundingOpacity)
    }

    /// One row of either list. Finished rows lose the drag handle and the pin affordance:
    /// the archive is for reading and clearing, not for curating.
    private func todoRow(_ item: TodoItem, in items: [TodoItem],
                         reorderable: Bool, showsCompletionDate: Bool) -> some View {
        let isDragging = reorderable && drag?.id == item.id
        return HStack(spacing: 12) {
            completionControl(for: item)
            titleControl(for: item)
            if showsCompletionDate, let date = item.completionDate {
                Text(verbatim: date.formatted(.dateTime.month(.defaultDigits).day().locale(language.locale)))
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .foregroundStyle(.tertiary)
                    .fixedSize()
            }
            if store.currentTask?.id == item.id {
                let paused = store.isCurrentTaskPaused
                let status = language.text(paused ? "focus.paused" : "focus.active")
                Image(systemName: paused ? "pause.circle.fill" : "play.circle.fill")
                    .font(.caption)
                    .foregroundStyle(palette.ink)
                    .help(status)
                    .accessibilityLabel(status)
            }
            if item.isPinned && !item.isCompleted { Image(systemName: "pin.fill").font(.caption2).foregroundStyle(palette.ink) }
            Menu {
                Button(language.text("action.edit"), systemImage: "pencil") { selected = item }
                if !item.isCompleted && (store.currentTask?.id != item.id || store.isCurrentTaskPaused) {
                    Button(language.text(store.currentTask?.id == item.id ? "focus.resume" : "focus.start"), systemImage: "play.fill") {
                        store.startTask(item.id)
                    }
                }
                if !item.isCompleted && store.currentTask?.id == item.id {
                    Button(language.text("focus.end"), systemImage: "stop.fill") { store.endFocus() }
                }
                if !item.isCompleted {
                    Button(item.isPinned ? language.text("action.unpin") : language.text("action.pin"), systemImage: "pin") { store.pin(item) }
                }
                Button(language.text("action.delete"), systemImage: "trash", role: .destructive) { pendingDeletion = item }
            } label: { Image(systemName: "ellipsis").frame(width: 20, height: 20) }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .tint(.primary)
            .fixedSize()
            .accessibilityLabel(language.text("list.actions"))
        }
        .frame(minHeight: 24)
        .padding([.vertical, .trailing], compact ? 12 : 16)
        .padding(.leading, reorderable ? reorderHandleWidth + 8 : (compact ? 12 : 16))
        .background(Theme.surface(for: colorScheme))
        .overlay(alignment: .leading) {
            if reorderable { reorderHandle(for: item, in: items) }
        }
        #if os(macOS)
        .background(Theme.background(for: colorScheme))
        #else
        .background {
            if isDragging {
                RoundedRectangle(cornerRadius: 14).fill(Theme.background(for: colorScheme))
            }
        }
        #endif
        .modifier(swipeActions(for: item, allowsPin: reorderable))
        .compositingGroup()
        .shadow(color: .black.opacity(isDragging ? 0.18 : 0), radius: 6, y: 3)
        .opacity(isDragging ? 0.72 : 1)
        .offset(isDragging ? drag?.translation ?? .zero : .zero)
        .zIndex(isDragging ? 1 : 0)
        .background {
            GeometryReader { geometry in
                Color.clear.preference(key: TodoRowFrames.self, value: [item.id: geometry.frame(in: .named(listSpace))])
            }
        }
    }

    @ViewBuilder
    private func completedLog(_ items: [TodoItem]) -> some View {
        let now = Date.now
        let log = TodoCompletionLog(items: items, now: now, calendar: calendar,
                                    recentDays: compact && query.isEmpty ? completedRecentDays : nil,
                                    limit: compact && query.isEmpty ? completedRecentLimit : nil)
        let summary = TodoCompletionLog.summary(items: store.items, now: now, calendar: calendar)
        completedToolbar(summary: summary)
        if compact {
            ForEach(log.sections) { section in
                completedDayHeader(section.start, count: section.items.count)
                ForEach(section.items) { item in
                    todoRow(item, in: log.items, reorderable: false, showsCompletionDate: false)
                }
            }
            if log.hiddenCount > 0, onShowAllCompleted != nil {
                showAllRow()
            }
        } else {
            let months = log.months(calendar: calendar)
            ForEach(months) { month in
                completedMonthHeader(month, newest: months.first?.start)
                if isMonthExpanded(month.start, newest: months.first?.start) {
                    ForEach(month.items) { item in
                        todoRow(item, in: log.items, reorderable: false, showsCompletionDate: true)
                    }
                }
            }
        }
    }

    private func completedToolbar(summary: (today: Int, week: Int)) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(language.text("completed.stats", summary.today, summary.week))
                    .font(.system(size: compact ? 9 : 10, weight: .medium, design: .monospaced))
                    .tracking(0.6)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 8)
                if compact && query.isEmpty {
                    Text(language.text("completed.recentDays"))
                        .font(.system(size: 9, weight: .medium, design: .monospaced))
                        .foregroundStyle(.tertiary)
                }
                if !compact { clearMenu }
            }
            if !compact, expiredCompletedCount > 0, let days = settings.completionRetention.days {
                Button {
                    pendingClear = .older(days: days, cutoff: cutoff(for: days), count: expiredCompletedCount)
                } label: {
                    Label(language.text("completed.expired", expiredCompletedCount, days),
                          systemImage: "clock.arrow.circlepath")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(palette.ink)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 4)
    }

    private var clearMenu: some View {
        Menu {
            if let days = settings.completionRetention.days {
                Button(language.text("completed.clearOlder", days)) {
                    pendingClear = .older(days: days, cutoff: cutoff(for: days), count: expiredCompletedCount)
                }
                .disabled(expiredCompletedCount == 0)
            }
            Button(language.text("completed.clearAll"), role: .destructive) {
                pendingClear = .all(count: store.completedCount)
            }
            .disabled(store.completedCount == 0)
        } label: {
            Image(systemName: "ellipsis.circle").font(.callout)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel(language.text("completed.clearMenu"))
    }

    private var undoRow: some View {
        HStack(spacing: 8) {
            Text(language.text("completed.cleared", clearedBatch.count)).font(.system(size: 11))
            Spacer()
            Button(language.text("completed.undo")) {
                store.restore(clearedBatch)
                clearedBatch = []
                undoToken += 1
            }
            .buttonStyle(.plain)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(palette.ink)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(palette.fill.opacity(0.10), in: RoundedRectangle(cornerRadius: 10))
    }

    private func completedDayHeader(_ day: Date, count: Int) -> some View {
        HStack(spacing: 8) {
            Text(dayLabel(day))
            Text(verbatim: "\(count)").foregroundStyle(.tertiary)
            Spacer()
        }
        .font(.system(size: 9, weight: .semibold, design: .monospaced))
        .tracking(1.4)
        .foregroundStyle(.secondary)
        .padding(.top, 10)
        .padding(.horizontal, 4)
    }

    private func completedMonthHeader(_ month: TodoCompletionLog.Section, newest: Date?) -> some View {
        let expanded = isMonthExpanded(month.start, newest: newest)
        let title = month.start.formatted(.dateTime.year().month(.wide).locale(language.locale))
        return Button {
            guard query.isEmpty else { return }
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) {
                expandedMonths[month.start] = !expanded
            }
        } label: {
            HStack(spacing: 8) {
                Text(title).font(.system(size: 11, weight: .semibold))
                Text(verbatim: "\(month.items.count)")
                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                    .padding(.horizontal, 5).padding(.vertical, 2)
                    .background(Color.primary.opacity(0.06), in: Capsule())
                Spacer()
                if query.isEmpty {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 9, weight: .semibold))
                        .rotationEffect(.degrees(expanded ? 0 : -90))
                }
            }
            .foregroundStyle(.secondary)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.top, 12)
        .padding(.horizontal, 4)
    }

    private func showAllRow() -> some View {
        Button { onShowAllCompleted?() } label: {
            HStack(spacing: 8) {
                Text(language.text("completed.showAll", store.completedCount))
                Spacer()
                Image(systemName: "arrow.up.right")
            }
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(palette.ink)
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(Theme.surface(for: colorScheme), in: RoundedRectangle(cornerRadius: 12))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.top, 4)
    }

    private func dayLabel(_ day: Date) -> String {
        if calendar.isDateInToday(day) { return language.text("completed.today") }
        if calendar.isDateInYesterday(day) { return language.text("completed.yesterday") }
        return day.formatted(.dateTime.month(.abbreviated).day().locale(language.locale))
            .uppercased(with: language.locale)
    }

    private func isMonthExpanded(_ month: Date, newest: Date?) -> Bool {
        // Searching looks across the whole archive, so folding would hide matches.
        if !query.isEmpty { return true }
        if let override = expandedMonths[month] { return override }
        // The newest month opens by itself; the current calendar month may hold nothing.
        if let newest { return month == newest }
        return calendar.isDate(month, equalTo: .now, toGranularity: .month)
    }

    private func cutoff(for days: Int) -> Date {
        calendar.date(byAdding: .day, value: -days, to: .now) ?? .distantPast
    }

    private var expiredCompletedCount: Int {
        guard let days = settings.completionRetention.days else { return 0 }
        let limit = cutoff(for: days)
        return store.completed.filter { ($0.completionDate ?? .distantPast) < limit }.count
    }

    private func clear(_ request: CompletionClear) {
        let victims: [TodoItem]
        switch request {
        case .older(_, let cutoff, _): victims = store.clearCompleted(before: cutoff)
        case .all: victims = store.clearCompleted()
        }
        guard !victims.isEmpty else { return }
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { clearedBatch = victims }
        undoToken += 1
    }

    private func currentTaskControls(_ task: TodoItem, focus: TodoFocus) -> some View {
        let paused = focus.isPaused
        let done = focusControl("action.done", systemImage: "checkmark") { store.toggle(task) }
        let pause = focusControl(paused ? "focus.resume" : "focus.pause",
                                 systemImage: paused ? "play.fill" : "pause.fill") { store.toggleTaskPause() }
        let next = focusControl("focus.nextShort", systemImage: "forward.end.fill",
                                accessibilityLabel: "focus.next") { store.switchToNextTask() }
            .disabled(store.nextTask == nil)
        let end = focusControl("focus.endShort", systemImage: "stop.fill",
                               accessibilityLabel: "focus.end") { store.endFocus() }
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: paused ? "pause.circle.fill" : "play.circle.fill")
                    .foregroundStyle(palette.ink)
                    .accessibilityLabel(language.text(paused ? "focus.paused" : "focus.active"))
                Text(task.title).fontWeight(.semibold).lineLimit(1)
                Spacer(minLength: 0)
                FocusElapsedText(focus: focus, isVisible: true).foregroundStyle(palette.ink)
            }
            // Short labels keep the strip on one line at standard text sizes; larger text
            // falls back to two rows (or one button per row) instead of wrapping mid-label.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    done
                    pause
                    next
                    end
                }
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        done
                        pause
                    }
                    HStack(spacing: 8) {
                        next
                        end
                    }
                }
                VStack(alignment: .leading, spacing: 8) {
                    done
                    pause
                    next
                    end
                }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .font(.caption)
        .padding(12)
        .background(Theme.surface(for: colorScheme), in: RoundedRectangle(cornerRadius: 14))
    }

    private func focusControl(_ title: String, systemImage: String, accessibilityLabel: String? = nil,
                              action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(language.text(title), systemImage: systemImage)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
        }
        .accessibilityLabel(language.text(accessibilityLabel ?? title))
    }

    private var quickAdd: some View {
        let shape = RoundedRectangle(cornerRadius: 14)
        let trimmed = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let parsed = TodoQuickAddParser.parse(trimmed, now: Date.now, calendar: calendar)
        let hasSchedule = !trimmed.isEmpty && (parsed.dueDate != nil || parsed.recurrence != nil)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: "plus").foregroundStyle(palette.ink)
                TextField(language.text("list.quickAdd"), text: $newTitle)
                    .textFieldStyle(.plain)
                    .focused($adding)
                    .onSubmit(add)
                Button(action: add) { Image(systemName: "arrow.up.circle.fill").font(.title3) }
                    .buttonStyle(.plain).symbolRenderingMode(.palette).foregroundStyle(palette.onFill, palette.fill)
                    .disabled(trimmed.isEmpty)
                    .accessibilityLabel(language.text("list.add"))
            }
            if hasSchedule {
                HStack(spacing: 10) {
                    if let due = parsed.dueDate {
                        Label(dueSummary(due, completed: false), systemImage: "calendar")
                    }
                    if let rule = parsed.recurrence {
                        Label(TodoSchedule.summary(of: rule, anchor: parsed.dueDate ?? Date.now,
                                                   language: language, calendar: calendar), systemImage: "repeat")
                    }
                }
                .font(.caption2)
                .foregroundStyle(palette.ink)
                .lineLimit(1)
                .padding(.leading, 26)
                .accessibilityElement(children: .combine)
            }
        }
        .padding(14)
        .background(Theme.surface(for: colorScheme), in: shape)
        .background(palette.fill.opacity(adding ? (colorScheme == .dark ? 0.10 : 0.16) : 0), in: shape)
        .overlay {
            shape.strokeBorder(palette.ink.opacity(adding ? 0.85 : 0), lineWidth: 1.5)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .named(contentSpace)) }) { quickAddFrame = $0 }
    }

    /// Compact human summary of a due date for row badges and the quick-add preview.
    private func dueSummary(_ date: Date, completed: Bool) -> String {
        let now = Date.now
        let time = date.formatted(.dateTime.hour().minute().locale(language.locale))
        if calendar.isDateInToday(date) { return "\(language.text("schedule.today")) \(time)" }
        if calendar.isDateInTomorrow(date) { return "\(language.text("schedule.tomorrow")) \(time)" }
        if calendar.isDateInYesterday(date) {
            return completed ? "\(language.text("schedule.yesterday")) \(time)"
                : "\(language.text("schedule.overdue")) · \(time)"
        }
        if date < now && !completed {
            return "\(language.text("schedule.overdue")) · " + date.formatted(
                .dateTime.month(.abbreviated).day().hour().minute().locale(language.locale))
        }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now),
                                           to: calendar.startOfDay(for: date)).day ?? 0
        if days > 0 && days < 7 {
            return date.formatted(.dateTime.weekday(.abbreviated).hour().minute().locale(language.locale))
        }
        return date.formatted(.dateTime.month(.abbreviated).day().hour().minute().locale(language.locale))
    }

    private func emptyTitle(completed: Bool) -> String {
        guard query.isEmpty else { return language.text("list.noMatches") }
        return language.text(completed ? "list.emptyCompleted" : "list.emptyPending")
    }

    private func toggleCompletion(_ item: TodoItem) {
        let wasCompleted = item.isCompleted
        store.toggle(item)
        if !wasCompleted {
            CompletionSoundPlayer.shared.play(settings: settings)
        }
    }

    @ViewBuilder
    private func completionControl(for item: TodoItem) -> some View {
        let symbol = Image(systemName: item.isCompleted ? "checkmark.circle.fill" : "circle")
            .font(.system(size: 20, weight: .light))
            .symbolRenderingMode(.palette)
            .foregroundStyle(item.isCompleted ? palette.onFill : .gray, palette.fill)
        let label = item.isCompleted ? language.text("list.markIncomplete") : language.text("list.markComplete")
        #if os(iOS)
        symbol
            .contentShape(Rectangle())
            .simultaneousGesture(rowTapGesture(for: item) { toggleCompletion(item) })
            .accessibilityElement()
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel(label)
            .accessibilityAction { toggleCompletion(item) }
        #else
        Button { toggleCompletion(item) } label: { symbol }
            .buttonStyle(.plain)
            .accessibilityLabel(label)
        #endif
    }

    @ViewBuilder
    private func titleControl(for item: TodoItem) -> some View {
        let content = VStack(alignment: .leading, spacing: 7) {
            MarqueeText(text: item.title,
                        font: .system(size: compact ? 13 : 15, weight: .medium),
                        height: compact ? 18 : 20)
                .strikethrough(item.isCompleted)
                .foregroundStyle(item.isCompleted ? .secondary : .primary)
            if let due = item.dueDate {
                dueMetadata(due, recurrence: item.recurrence, completed: item.isCompleted)
            }
            if !item.notes.isEmpty { noteMetadata(item.notes) }
            if let seconds = item.focusSeconds, seconds >= 1 {
                Text(language.text("focus.total", FocusDuration.short(seconds, language: language)))
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        #if os(iOS)
        content
            .simultaneousGesture(rowTapGesture(for: item) { selected = item })
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { selected = item }
        #else
        Button { selected = item } label: { content }
            .buttonStyle(.plain)
        #endif
    }

    private func dueMetadata(_ due: Date, recurrence: TodoRecurrence?, completed: Bool) -> some View {
        let urgent = !completed && (due < Date.now || calendar.isDateInToday(due))
        return HStack(spacing: 8) {
            Label(dueSummary(due, completed: completed), systemImage: "calendar")
                .foregroundStyle(urgent ? palette.ink : .secondary)
            if let recurrence {
                Label(TodoSchedule.summary(of: recurrence, anchor: due, language: language, calendar: calendar),
                      systemImage: "repeat")
                    .foregroundStyle(.secondary)
            }
        }
        .font(.system(size: 10))
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }

    private func noteMetadata(_ notes: String) -> some View {
        let checklist = MarkdownChecklist(notes)
        return HStack(spacing: 8) {
            Label(language.text("list.noteBadge"), systemImage: "text.alignleft")
            if checklist.count > 0 {
                Text(verbatim: "\(checklist.completed)/\(checklist.count)")
                    .monospacedDigit()
                    .fixedSize()
                    .accessibilityLabel(language.text("list.checklistProgress", checklist.completed, checklist.count))
            }
        }
        .font(.system(size: 10))
        .foregroundStyle(.secondary)
        .lineLimit(1)
    }

    private func reorderHandle(for item: TodoItem, in items: [TodoItem]) -> some View {
        VStack(spacing: 3) {
            ForEach(0..<3) { _ in
                HStack(spacing: 3) {
                    Circle().frame(width: 3, height: 3)
                    Circle().frame(width: 3, height: 3)
                }
            }
        }
        .foregroundStyle(.secondary)
        .frame(width: reorderHandleWidth)
        .frame(maxHeight: .infinity)
        .contentShape(Rectangle())
        .highPriorityGesture(reorderGesture(for: item, in: items))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(language.text("list.reorder"))
        .help(language.text("list.reorderHint"))
    }

    private func reorderTarget(at point: CGPoint, from sourceID: UUID, in items: [TodoItem])
        -> (id: UUID, frame: CGRect, edge: VerticalEdge)? {
        guard CGRect(origin: .zero, size: listSize).contains(point),
              let sourceIndex = items.firstIndex(where: { $0.id == sourceID }) else { return nil }
        let source = items[sourceIndex]
        for (index, item) in items.enumerated() where index != sourceIndex && item.isPinned == source.isPinned {
            if let frame = rowFrames[item.id], frame.insetBy(dx: 0, dy: -rowSpacing / 2).contains(point) {
                // Moving down inserts after the target. Moving up inserts before it.
                return (item.id, frame, index < sourceIndex ? .top : .bottom)
            }
        }
        return nil
    }

    private func reorderGesture(for source: TodoItem, in items: [TodoItem]) -> some Gesture {
        DragGesture(minimumDistance: 3, coordinateSpace: .named(listSpace))
            .updating($drag) { value, drag, _ in
                drag = TodoRowDrag(id: source.id, translation: value.translation, location: value.location)
            }
            .onEnded { value in
                if let target = reorderTarget(at: value.location, from: source.id, in: items) {
                    _ = store.move(source.id, to: target.id, visibleIDs: Set(items.map(\.id)))
                }
            }
    }

    private func setRevealedAction(_ action: (id: UUID, action: TodoSwipeAction)?) {
        guard revealedAction?.id != action?.id || revealedAction?.action != action?.action else { return }
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) {
            revealedAction = action
        }
    }

    /// Commits the result of a swipe without starting another animation, so the row can
    /// settle under the drag's own spring.
    private func commitRevealedAction(for id: UUID, _ action: TodoSwipeAction?) {
        let next = action.map { (id: id, action: $0) }
        guard revealedAction?.id != next?.id || revealedAction?.action != next?.action else { return }
        revealedAction = next
    }

    private func swipeActions(for item: TodoItem, allowsPin: Bool) -> some ViewModifier {
        TodoSwipeActions(
            action: revealedAction?.id == item.id ? revealedAction?.action : nil,
            isPinned: item.isPinned,
            allowsPin: allowsPin,
            leadingInset: allowsPin ? reorderHandleWidth : 0,
            swipeEnabled: drag == nil,
            perform: { action in
                setRevealedAction(nil)
                switch action {
                case .pin: store.pin(item)
                case .delete: pendingDeletion = item
                }
            },
            onReveal: { action in
                commitRevealedAction(for: item.id, action)
            },
            onSwipeStarted: {
                #if os(iOS)
                swipeClock.lastRowSwipe = (item.id, .now)
                #endif
                if let revealedAction, revealedAction.id != item.id {
                    setRevealedAction(nil)
                }
            },
            onSwipeMoved: {
                #if os(iOS)
                swipeClock.lastRowSwipe = (item.id, .now)
                #endif
            },
            onSwipeEnded: {
                #if os(iOS)
                swipeClock.lastRowSwipe = (item.id, .now)
                #endif
            }
        )
    }

    #if os(iOS)
    /// Tapping anywhere outside the row that currently shows an action closes it.
    private func dismissRevealedAction(tapping point: CGPoint) {
        guard let revealedAction else { return }
        if let frame = rowFrames[revealedAction.id], frame.contains(point) { return }
        setRevealedAction(nil)
    }

    /// Taps are resolved by how far the touch travelled instead of relying on the row
    /// controls' own tap recognition: a horizontal swipe slides the row under the finger,
    /// so a plain button would treat the release as a click on the row and open the item.
    private func rowTapGesture(for item: TodoItem, _ action: @escaping () -> Void) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onEnded { value in
                let travel = max(abs(value.translation.width), abs(value.translation.height))
                guard travel <= tapMovementLimit else { return }
                // With an action showing, tapping the row puts it back the way it was
                // instead of activating the row underneath.
                if let revealedAction, revealedAction.id == item.id {
                    setRevealedAction(nil)
                    return
                }
                guard rowTapIsAllowed(on: item.id) else { return }
                action()
            }
    }

    /// A release that lands while, or right after, the row is sliding sideways belongs to
    /// the swipe. Reading the clock instead of the gesture keeps this true even when the
    /// scroll view interrupts the drag and a fresh one starts from mid-swipe.
    private func rowTapIsAllowed(on id: UUID) -> Bool {
        guard let lastRowSwipe = swipeClock.lastRowSwipe, lastRowSwipe.id == id else { return true }
        return Date().timeIntervalSince(lastRowSwipe.at) > tapSuppressionWindow
    }
    #endif

    private func filterButton(_ title: String, count: Int, completed: Bool) -> some View {
        Button { selectFilter(completed) } label: {
            HStack(spacing: 8) {
                Text(title)
                Text("\(count)").font(.system(size: 10, weight: .semibold, design: .monospaced)).padding(.horizontal, 6).padding(.vertical, 3).background(Color.white.opacity(0.08), in: Capsule())
            }.font(.system(size: 12, weight: .medium)).padding(.horizontal, 12).padding(.vertical, 8)
                .foregroundStyle(showCompleted == completed ? palette.ink : Color.gray)
                .contentShape(Capsule())
                .background {
                    GeometryReader { geometry in
                        Color.clear.preference(key: TodoFilterFrames.self,
                                               value: [completed: geometry.frame(in: .named(filterSpace))])
                    }
                }
        }.buttonStyle(.plain)
    }

    /// Switching tabs slides the pill and the list together, so both read one animation.
    private var slideAnimation: Animation? {
        settings.animationsEnabled && !reduceMotion ? .easeInOut(duration: 0.26) : nil
    }

    private func selectFilter(_ completed: Bool) {
        guard showCompleted != completed else { return }
        withAnimation(slideAnimation) { showCompleted = completed }
    }

    /// A flick to the left turns to the page on the right, so the two tabs behave like a
    /// two-page carousel. The tab bar and the list's blank space both feed this.
    private func swipePage(_ dx: CGFloat) {
        guard abs(dx) >= 45 else { return }
        selectFilter(dx < 0)
    }

    private func swipePage(_ translation: CGSize) {
        guard abs(translation.width) > abs(translation.height) * 1.5 else { return }
        swipePage(translation.width)
    }
    private func openSettings() {
        if let onOpenSettings {
            onOpenSettings()
        } else {
            showingSettings = true
        }
    }
    private func add() {
        guard store.add(title: newTitle) != nil else { return }
        newTitle = ""
        selectFilter(false)
        adding = false
    }
}

private struct TodoSwipeActions: ViewModifier {
    let action: TodoSwipeAction?
    let isPinned: Bool
    /// Finished rows only slide toward delete; pin belongs to the working list.
    let allowsPin: Bool
    /// Width at the leading edge that belongs to the reorder handle rather than the swipe.
    let leadingInset: CGFloat
    /// Cleared while a reorder drag is in flight so the two gestures never compete.
    let swipeEnabled: Bool
    let perform: (TodoSwipeAction) -> Void
    let onReveal: (TodoSwipeAction?) -> Void
    let onSwipeStarted: () -> Void
    let onSwipeMoved: () -> Void
    let onSwipeEnded: () -> Void
    @ObservedObject private var settings = AppSettings.shared
    @Environment(\.appLanguage) private var language
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The action that stays behind the row while it slides back, so the row covers it
    /// on its way rather than the button fading out where it stands.
    @State private var coveredAction: TodoSwipeAction?
    @State private var closeToken = 0
    #if os(iOS)
    private enum SwipeOrigin {
        case closed, pin, delete
    }

    /// Finger travel during a swipe. It lives on the row instead of the list so a moving
    /// row never invalidates the rest of the list on every touch event.
    @State private var dragOffset: CGFloat?
    @State private var rowWidth: CGFloat = 320
    @State private var armedFullSwipe = false
    @State private var swipeOrigin: SwipeOrigin = .closed
    #endif

    private var restingOffset: CGFloat {
        guard allowsPin || action == .delete, let action else { return 0 }
        return offset(for: action)
    }

    /// How far the row sits from its resting place.
    private var rowOffset: CGFloat {
        #if os(iOS)
        if let dragOffset { return dragOffset }
        #endif
        return restingOffset
    }

    private var isDraggingSwipe: Bool {
        #if os(iOS)
        dragOffset != nil
        #else
        false
        #endif
    }

    private var buttonAction: TodoSwipeAction? {
        if isDraggingSwipe {
            if !allowsPin { return rowOffset < 0 ? .delete : nil }
            return rowOffset >= 0 ? .pin : .delete
        }
        return action ?? coveredAction
    }

    private func offset(for action: TodoSwipeAction) -> CGFloat {
        guard action == .pin else { return -swipeButtonWidth }
        return allowsPin ? swipeButtonWidth : 0
    }

    #if os(iOS)
    private var settleAnimation: Animation? {
        settings.animationsEnabled && !reduceMotion ? .spring(response: 0.34, dampingFraction: 0.86) : nil
    }

    /// A swipe that travels this far commits its action on release, the way a native full
    /// swipe does, instead of stopping at the revealed button.
    private var fullSwipeDistance: CGFloat { rowWidth * 0.5 }

    private func beginSwipe() {
        guard swipeEnabled, dragOffset == nil else { return }
        onSwipeStarted()
        dragOffset = restingOffset
        if restingOffset > 0 {
            swipeOrigin = .pin
        } else if restingOffset < 0 {
            swipeOrigin = .delete
        } else {
            swipeOrigin = .closed
        }
        armedFullSwipe = false
        UIImpactFeedbackGenerator(style: .medium).prepare()
    }

    private func updateSwipe(translation: CGFloat) {
        guard dragOffset != nil else { return }
        onSwipeMoved()
        let upper: CGFloat = allowsPin ? rowWidth : 0
        let base = restingOffset + translation
        let offset: CGFloat
        switch swipeOrigin {
        case .closed:
            offset = min(max(base, -rowWidth), upper)
        case .pin:
            offset = min(max(base, 0), upper)
        case .delete:
            offset = min(max(base, -rowWidth), 0)
        }
        dragOffset = offset
        let armed = offset != 0 && abs(offset) >= fullSwipeDistance
        if armed != armedFullSwipe {
            armedFullSwipe = armed
            if armed { UIImpactFeedbackGenerator(style: .medium).impactOccurred() }
        }
    }

    private func endSwipe(translation: CGFloat, velocity: CGFloat) {
        guard dragOffset != nil else { return }
        onSwipeEnded()
        let upper: CGFloat = allowsPin ? rowWidth : 0
        let base = restingOffset + translation
        let raw: CGFloat
        let projected: CGFloat
        switch swipeOrigin {
        case .closed:
            raw = min(max(base, -rowWidth), upper)
            projected = min(max(base + velocity * 0.2, -rowWidth), upper)
        case .pin:
            raw = min(max(base, 0), upper)
            projected = min(max(base + velocity * 0.2, 0), upper)
        case .delete:
            raw = min(max(base, -rowWidth), 0)
            projected = min(max(base + velocity * 0.2, -rowWidth), 0)
        }
        // Keep the finger's momentum in the decision so a short flick opens or closes the
        // row without having to drag it halfway across first.
        armedFullSwipe = false
        if abs(raw) >= fullSwipeDistance {
            let action: TodoSwipeAction = raw < 0 ? .delete : .pin
            withAnimation(settleAnimation) {
                dragOffset = nil
                onReveal(nil)
            }
            perform(action)
            return
        }
        // A swipe that starts with an action already open belongs to that side: dragging
        // back closes it to rest and never crosses over to reveal the opposite action.
        let next: TodoSwipeAction?
        if projected >= swipeCommitDistance && allowsPin && swipeOrigin != .delete {
            next = .pin
        } else if projected <= -swipeCommitDistance && swipeOrigin != .pin {
            next = .delete
        } else {
            next = nil
        }
        withAnimation(settleAnimation) {
            dragOffset = nil
            onReveal(next)
        }
    }

    private func cancelSwipe() {
        guard dragOffset != nil else { return }
        armedFullSwipe = false
        onSwipeEnded()
        withAnimation(settleAnimation) {
            dragOffset = nil
        }
    }
    #endif

    #if os(iOS)
    /// The action button stays in its own 88pt strip at the edge while the color behind
    /// the row fills whatever the row has uncovered, matching how a native swipe action
    /// keeps its label in place during a full swipe. The label is wiped by the same
    /// offset-driven shape as the background, so both track the row on every frame.
    private func swipeActionButton(_ side: TodoSwipeAction) -> some View {
        let isPin = side == .pin
        let title = isPin
            ? (isPinned ? language.text("action.unpin") : language.text("action.pin"))
            : language.text("action.delete")
        let icon = isPin
            ? (isPinned ? "pin.slash" : "pin.fill")
            : "trash"
        return Button { perform(side) } label: {
            Label(title, systemImage: icon)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: swipeButtonWidth)
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .frame(width: swipeButtonWidth)
        .frame(maxHeight: .infinity)
        .mask(SwipeRevealShape(offset: rowOffset, edge: side.revealEdge))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: side.edge)
        .allowsHitTesting(action == side)
        .accessibilityHidden(action != side)
    }
    #endif

    func body(content: Content) -> some View {
        #if os(iOS)
        ZStack {
            if allowsPin {
                SwipeRevealShape(offset: rowOffset, edge: .leading)
                    .fill(TodoSwipeAction.pin.color)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            SwipeRevealShape(offset: rowOffset, edge: .trailing)
                .fill(TodoSwipeAction.delete.color)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            if allowsPin { swipeActionButton(.pin) }
            swipeActionButton(.delete)
            content
                .offset(x: rowOffset)
        }
        .background {
            TodoRowSwipeBridge(
                leadingInset: leadingInset,
                allowsPin: allowsPin,
                isEnabled: swipeEnabled,
                onBegan: { beginSwipe() },
                onChanged: { updateSwipe(translation: $0) },
                onEnded: { endSwipe(translation: $0, velocity: $1) },
                onCancelled: { cancelSwipe() }
            )
        }
        .onGeometryChange(for: CGFloat.self, of: \.size.width) { width in
            if width > 0, width != rowWidth { rowWidth = width }
        }
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .contentShape(Rectangle())
        #else
        content
            .offset(x: rowOffset)
            .background {
                if let buttonAction {
                    Button { perform(buttonAction) } label: {
                        Label(
                            buttonAction == .delete ? language.text("action.delete") : (isPinned ? language.text("action.unpin") : language.text("action.pin")),
                            systemImage: buttonAction == .delete ? "trash" : (isPinned ? "pin.slash" : "pin.fill")
                        )
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: swipeButtonWidth)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: buttonAction.edge)
                        .background(buttonAction.color)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    // Reveal only the strip the row has slid away from, so the row appearing
                    // to slide back over the button never shows it bleeding through the row.
                    // Past the button the same color keeps growing for a full swipe.
                    .mask(alignment: buttonAction.edge) {
                        Rectangle().frame(width: abs(rowOffset))
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .contentShape(Rectangle())
            .onAppear { coveredAction = action }
            .onChange(of: action) { _, newValue in
                if let newValue {
                    closeToken += 1
                    coveredAction = newValue
                    return
                }
                // Hold the button until the row has slid back over it, then drop it unseen.
                closeToken += 1
                let token = closeToken
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(260))
                    if closeToken == token { coveredAction = nil }
                }
            }
        #endif
    }
}

#if os(iOS)
/// Installs a pan recognizer on the enclosing scroll view for one row. UIKit's own swipe
/// actions work this way: the recognizer picks a direction before either swipe or scroll
/// begins, so the vertical scroll view never cancels a horizontal drag halfway through
/// and the row follows the finger from the first few points of travel.
private struct TodoRowSwipeBridge: UIViewRepresentable {
    struct Callbacks {
        let leadingInset: CGFloat
        let allowsPin: Bool
        let isEnabled: Bool
        let onBegan: () -> Void
        let onChanged: (CGFloat) -> Void
        let onEnded: (CGFloat, CGFloat) -> Void
        let onCancelled: () -> Void
    }

    let leadingInset: CGFloat
    let allowsPin: Bool
    let isEnabled: Bool
    let onBegan: () -> Void
    let onChanged: (CGFloat) -> Void
    let onEnded: (CGFloat, CGFloat) -> Void
    let onCancelled: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: BridgeView, context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? 0, height: proposal.height ?? 0)
    }

    func makeUIView(context: Context) -> BridgeView {
        let view = BridgeView()
        view.isUserInteractionEnabled = false
        view.controller = context.coordinator
        context.coordinator.rowView = view
        return view
    }

    func updateUIView(_ view: BridgeView, context: Context) {
        context.coordinator.callbacks = Callbacks(
            leadingInset: leadingInset,
            allowsPin: allowsPin,
            isEnabled: isEnabled,
            onBegan: onBegan,
            onChanged: onChanged,
            onEnded: onEnded,
            onCancelled: onCancelled
        )
    }

    static func dismantleUIView(_ uiView: BridgeView, coordinator: Coordinator) {
        coordinator.detach()
    }

    final class BridgeView: UIView {
        weak var controller: Coordinator?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window == nil {
                controller?.detach()
            } else {
                controller?.attach(to: self)
            }
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var callbacks: Callbacks?
        weak var rowView: UIView?
        private weak var scrollView: UIScrollView?
        private var recognizer: UIPanGestureRecognizer?

        func attach(to view: UIView) {
            rowView = view
            guard let scroll = view.enclosingScrollView else { return }
            if scrollView === scroll, recognizer != nil { return }
            detach()
            scrollView = scroll
            let pan = UIPanGestureRecognizer(target: self, action: #selector(handle(_:)))
            pan.delegate = self
            pan.maximumNumberOfTouches = 1
            scroll.addGestureRecognizer(pan)
            recognizer = pan
        }

        func detach() {
            if let recognizer { scrollView?.removeGestureRecognizer(recognizer) }
            recognizer = nil
            scrollView = nil
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let pan = gestureRecognizer as? UIPanGestureRecognizer,
                  let rowView, rowView.window != nil,
                  let callbacks, callbacks.isEnabled else { return false }
            let velocity = pan.velocity(in: rowView)
            guard abs(velocity.x) > abs(velocity.y) * 1.2 else { return false }
            guard pan.location(in: rowView).x > callbacks.leadingInset else { return false }
            guard let panView = pan.view else { return false }
            let frame = rowView.convert(rowView.bounds, to: panView).insetBy(dx: -swipeButtonWidth, dy: 0)
            return frame.contains(pan.location(in: panView))
        }

        /// The scroll view waits for a horizontal swipe on a row to fail before it starts
        /// scrolling; a vertical drag makes this recognizer fail at once, so scrolling is
        /// not delayed. Other SwiftUI gestures (row taps) may still run alongside.
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldBeRequiredToFailBy otherGestureRecognizer: UIGestureRecognizer) -> Bool {
            otherGestureRecognizer === scrollView?.panGestureRecognizer
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
            otherGestureRecognizer !== scrollView?.panGestureRecognizer
        }

        @objc private func handle(_ pan: UIPanGestureRecognizer) {
            guard let callbacks, let reference = scrollView ?? pan.view else { return }
            let translation = pan.translation(in: reference).x
            switch pan.state {
            case .began:
                callbacks.onBegan()
            case .changed:
                callbacks.onChanged(translation)
            case .ended:
                callbacks.onEnded(translation, pan.velocity(in: reference).x)
            case .cancelled, .failed:
                callbacks.onCancelled()
            default:
                break
            }
        }
    }
}

private extension UIView {
    var enclosingScrollView: UIScrollView? {
        var candidate = superview
        while let view = candidate {
            if let scrollView = view as? UIScrollView { return scrollView }
            candidate = view.superview
        }
        return nil
    }
}
#endif

#if os(macOS)
private struct TodoSwipeMonitor: NSViewRepresentable {
    let rowAt: (CGPoint) -> UUID?
    let onSwipe: (UUID, TodoSwipeAction) -> Void
    let onClick: (UUID?) -> Void
    let onVerticalScroll: () -> Void
    /// Sideways travel that started on empty space. Reported once per gesture.
    var onPageSwipe: ((CGFloat) -> Void)?

    func makeNSView(context: Context) -> MonitorView { MonitorView() }

    func updateNSView(_ view: MonitorView, context: Context) {
        view.input = self
    }

    final class MonitorView: NSView {
        var input: TodoSwipeMonitor?
        private var monitor: Any?
        private var swipeRow: UUID?
        private var travel = CGSize.zero
        private var handledSwipe = false
        /// Paging tracks its own travel and does not wait for scroll phases, so a short
        /// flick still pages when the system reports the gesture without phase changes.
        private var pageTravel = CGSize.zero
        private var pageHandled = false
        private var pageEventAt = Date.distantPast
        override var isFlipped: Bool { true }

        override func viewWillMove(toWindow newWindow: NSWindow?) {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
            swipeRow = nil
            handledSwipe = false
            pageHandled = false
            if newWindow != nil {
                monitor = NSEvent.addLocalMonitorForEvents(matching: [.scrollWheel, .leftMouseDown, .rightMouseDown]) { [weak self] event in
                    guard let self else { return event }
                    return self.handle(event)
                }
            }
            super.viewWillMove(toWindow: newWindow)
        }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        private func handle(_ event: NSEvent) -> NSEvent? {
            guard let window, event.window === window, window.attachedSheet == nil, let input else { return event }
            let point = convert(event.locationInWindow, from: nil)
            if event.type != .scrollWheel {
                input.onClick(visibleRect.contains(point) ? input.rowAt(point) : nil)
                return event
            }
            guard event.hasPreciseScrollingDeltas else { return event }
            if !event.momentumPhase.isEmpty { return handledSwipe || pageHandled ? nil : event }
            if page(event, at: point, input: input) == nil { return nil }
            if event.phase == .began {
                swipeRow = visibleRect.contains(point) ? input.rowAt(point) : nil
                travel = .zero
                handledSwipe = false
            }
            if event.phase == .ended || event.phase == .cancelled {
                swipeRow = nil
                return event
            }
            if handledSwipe && event.phase == .changed { return nil }
            guard let swipeRow, event.phase == .began || event.phase == .changed else { return event }

            // Match finger movement regardless of the user's scroll direction preference.
            travel.width += event.scrollingDeltaX * (event.isDirectionInvertedFromDevice ? 1 : -1)
            travel.height += event.scrollingDeltaY
            let horizontal = abs(travel.width)
            let vertical = abs(travel.height)
            guard max(horizontal, vertical) >= 20 else { return event }
            self.swipeRow = nil
            guard horizontal > vertical * 1.5 else {
                input.onVerticalScroll()
                return event
            }
            handledSwipe = true
            input.onSwipe(swipeRow, travel.width > 0 ? .pin : .delete)
            return nil
        }

        /// A sideways drag on empty space turns the page. Returns nil when the event was
        /// consumed, and the event itself when the row logic should look at it instead.
        private func page(_ event: NSEvent, at point: CGPoint, input: TodoSwipeMonitor) -> NSEvent? {
            guard let onPageSwipe = input.onPageSwipe, visibleRect.contains(point) else { return event }
            if event.phase == .began || event.phase == .ended || event.phase == .cancelled
                || Date().timeIntervalSince(pageEventAt) > 0.25 {
                pageTravel = .zero
                pageHandled = false
            }
            pageEventAt = Date()
            if pageHandled { return nil }
            guard input.rowAt(point) == nil else { return event }
            pageTravel.width += event.scrollingDeltaX * (event.isDirectionInvertedFromDevice ? 1 : -1)
            pageTravel.height += event.scrollingDeltaY
            let horizontal = abs(pageTravel.width)
            guard horizontal >= 50, horizontal > abs(pageTravel.height) * 1.5 else { return event }
            pageHandled = true
            onPageSwipe(pageTravel.width)
            return nil
        }
    }
}
#endif

struct TodoEditor: View {
    @EnvironmentObject var store: TodoStore
    @ObservedObject private var settings = AppSettings.shared
    @Environment(\.appLanguage) private var language
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accentPalette) private var palette
    @Environment(\.dismiss) private var dismiss
    @ScaledMetric(relativeTo: .body) private var noteScale = 1.0
    @State var item: TodoItem
    @State private var preview = true
    @State private var confirmDelete = false
    @State private var compatibilityPreview = false
    @State private var renderedNote: EditorNotePreview
    @State private var showingImagePicker = false
    @State private var importingImages = false
    @State private var pendingImagePastes = 0
    @State private var imageImportError: String?
    @State private var imageDrafts: [TodoImageImport] = []
    @State private var selectedImage: TodoImageAttachment?
    private let original: TodoItem
    /// One square frame for every header control keeps the close dot and the two symbols
    /// on the same optical line instead of letting each glyph size itself.
    private static let controlSize: CGFloat = 22
    /// macOS window headers pair 12 pt traffic lights with toolbar-sized symbols; iOS keeps
    /// the standard inline size for sheet actions.
    private static var headerIconFont: Font {
        #if os(macOS)
        .title2
        #else
        .body
        #endif
    }

    init(item: TodoItem) {
        original = item
        let noteImages = NoteMarkdownImages(item.notes)
        let referenced = noteImages.ids
        let legacyImages = item.images.filter { !referenced.contains($0.id) }
        var draft = item
        draft.notes = noteImages.appending(legacyImages)
        _item = State(initialValue: draft)
        _renderedNote = State(initialValue: EditorNotePreview(draft.notes))
    }

    var body: some View {
        let typography = settings.noteTypography
        let noteSize = CGFloat(typography.pointSize) * noteScale
        let files = imageFiles
        let anchorPrefix = renderedNote.anchorPrefix
        let checklist = renderedNote.checklist.count == 0 ? nil :
            PreviewChecklist(
                anchorPrefix: anchorPrefix,
                states: renderedNote.checklist.states,
                fallbackLabel: language.text("preview.checklistItem"),
                titles: renderedNote.titles
            )
        let updateChecklist: (Int, Bool) -> Void = { index, checked in
            guard preview, renderedNote.anchorPrefix == anchorPrefix else { return }
            renderedNote.checklist = renderedNote.checklist.setting(index, checked: checked)
            item.notes = renderedNote.checklist.source
        }
        let canSave = !imagesInProgress && !item.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 12) {
                EditorCloseButton(isEnabled: canSave, action: saveAndDismiss)
                Spacer()
                Menu {
                    Toggle(language.text("editor.compatibility"), isOn: $compatibilityPreview)
                } label: { Image(systemName: "ellipsis.circle").font(Self.headerIconFont).frame(width: Self.controlSize, height: Self.controlSize) }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .tint(.primary)
                .fixedSize()
                .accessibilityLabel(language.text("editor.previewOptions"))
                Button(action: switchMode) { Text(language.text(preview ? "action.edit" : "editor.preview")).foregroundStyle(palette.ink) }
                    .help(language.text(preview ? "action.edit" : "editor.preview"))
                    .opacity(pendingImagePastes > 0 ? 0.35 : 1)
                    .disabled(pendingImagePastes > 0)
                    #if os(macOS)
                    .buttonStyle(.plain)
                    #endif
            }
            TextField(language.text("editor.placeholder"), text: $item.title)
                .font(titleFont(typography))
                .textFieldStyle(.plain)
                .foregroundStyle(item.isCompleted ? .secondary : .primary)
            if let seconds = item.focusSeconds, seconds >= 1 {
                Label(language.text("focus.total", FocusDuration.short(seconds, language: language)), systemImage: "timer")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            scheduleControls
            Divider()
            ZStack(alignment: .topLeading) {
                Group {
                    if compatibilityPreview {
                        WebMarkdownPreview(
                            source: previewSource,
                            isActive: preview,
                            checklist: checklist,
                            typography: typography,
                            scale: noteScale,
                            imageLoader: NoteImageLoader { files.data(for: $0) },
                            onImageOpen: openImage,
                            onChecklistChange: updateChecklist
                        )
                    } else {
                        MarkdownPreview(
                            source: previewSource,
                            isActive: preview,
                            checklist: checklist,
                            typography: typography,
                            pointSize: noteSize,
                            imageFiles: files,
                            onImageOpen: openImage
                        ) { index in
                            let states = renderedNote.checklist.states
                            if states.indices.contains(index) { updateChecklist(index, !states[index]) }
                        }
                    }
                }
                    .opacity(preview ? 1 : 0)
                    .allowsHitTesting(preview)
                    .accessibilityHidden(!preview)
                if !preview {
                    VStack(alignment: .leading, spacing: 18) {
                        Text(language.text("editor.markdownHint")).font(.caption).foregroundStyle(.secondary)
                        NoteTextEditor(
                            text: $item.notes,
                            font: editorFont(typography.body, at: noteSize),
                            imageName: language.text("editor.pastedImage"),
                            onImagePasteStart: { pendingImagePastes += 1 },
                            onImagePasteEnd: finishImagePaste
                        )
                    }
                }
            }
            HStack {
                if imagesInProgress {
                    ProgressView().controlSize(.small).accessibilityLabel(language.text("editor.importingImages"))
                } else {
                    Button(language.text("editor.addImages"), systemImage: "photo.badge.plus") {
                        showingImagePicker = true
                    }
                }
                Spacer()
                Button(role: .destructive) { confirmDelete = true } label: { Image(systemName: "trash") }.accessibilityLabel(language.text("editor.delete"))
                    .disabled(imagesInProgress)
            }.font(.caption)
        }
        .padding(24).background(Theme.background(for: colorScheme))
        #if os(macOS)
        .frame(minWidth: 480, idealWidth: 600, minHeight: 420, idealHeight: 560)
        #endif
        .interactiveDismissDisabled()
        .onAppear { store.cloudSync.editorOpened() }
        .onDisappear { store.cloudSync.editorClosed() }
        .fileImporter(isPresented: $showingImagePicker, allowedContentTypes: [.image], allowsMultipleSelection: true, onCompletion: importImages)
        .sheet(item: $selectedImage) { attachment in
            VStack(spacing: 16) {
                HStack {
                    Text(attachment.name).font(.headline).lineLimit(1)
                    Spacer()
                    Button(language.text("action.done")) { selectedImage = nil }
                }
                TodoImageView(id: attachment.id, label: attachment.name, files: files, maxPixels: 2560)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                Button(language.text("editor.removeImage"), systemImage: "trash", role: .destructive) {
                    setNotes(NoteMarkdownImages(item.notes).removing(attachment.id))
                    selectedImage = nil
                }
            }
            .padding(24)
            #if os(macOS)
            .frame(minWidth: 480, idealWidth: 640, minHeight: 380, idealHeight: 520)
            #endif
        }
        .confirmationDialog(language.text("alert.deleteTitle"), isPresented: $confirmDelete) {
            Button(language.text("editor.delete"), role: .destructive) { if store.delete(item) { dismiss() } }
            Button(language.text("action.cancel"), role: .cancel) {}
        }
        .alert(language.text("editor.saveFailed"), isPresented: Binding(get: { store.error != nil }, set: { if !$0 { store.error = nil } })) {
            Button(language.text("editor.keepEditing")) { store.error = nil }
        } message: { Text(store.error?.message(in: language) ?? "") }
        .alert(language.text("editor.imageImportFailed"), isPresented: Binding(
            get: { imageImportError != nil }, set: { if !$0 { imageImportError = nil } }
        )) {
            Button(language.text("action.ok")) { imageImportError = nil }
        } message: { Text(imageImportError ?? "") }
    }

    private var imageFiles: NoteImageFiles {
        let saved = store.items.first { $0.id == item.id }?.images ?? []
        return NoteImageFiles(images: saved + imageDrafts.map(\.attachment), drafts: imageDrafts, repository: store.repository)
    }

    private var imagesInProgress: Bool { importingImages || pendingImagePastes > 0 }

    private func finishImagePaste(_ drafts: [TodoImageImport], failed: Bool) {
        imageDrafts.append(contentsOf: drafts)
        pendingImagePastes -= 1
        if failed { imageImportError = language.text("editor.pasteImageFailed") }
    }

    private func openImage(_ id: UUID) {
        selectedImage = imageFiles.images.first { $0.id == id }
    }

    private func setNotes(_ notes: String) {
        item.notes = notes
        if preview { renderedNote = EditorNotePreview(notes) }
    }

    private func importImages(_ result: Result<[URL], Error>) {
        switch result {
        case .failure(let error):
            imageImportError = error.localizedDescription
        case .success(let urls):
            importingImages = true
            Task {
                let (drafts, failures) = await Task.detached(priority: .userInitiated) {
                    var drafts: [TodoImageImport] = []
                    var failures: [String] = []
                    for url in urls {
                        do { drafts.append(try TodoImageImport(from: url)) }
                        catch { failures.append(url.lastPathComponent) }
                    }
                    return (drafts, failures)
                }.value
                imageDrafts.append(contentsOf: drafts)
                setNotes(NoteMarkdownImages(item.notes).appending(drafts.map(\.attachment)))
                importingImages = false
                if !failures.isEmpty { imageImportError = failures.joined(separator: "\n") }
            }
        }
    }
    private var previewSource: String {
        renderedNote.source.isEmpty ? language.text("editor.emptyNotes") : renderedNote.source
    }

    private var dueEnabled: Binding<Bool> {
        Binding(get: { item.dueDate != nil }, set: { on in
            if on {
                if item.dueDate == nil { item.dueDate = TodoSchedule.defaultDueDate(now: Date.now) }
            } else {
                item.dueDate = nil
                item.recurrence = nil
            }
        })
    }

    private var dueBinding: Binding<Date> {
        Binding(get: { item.dueDate ?? Date.now }, set: { item.dueDate = $0 })
    }

    private var recurrenceOption: Binding<Int> {
        Binding(get: {
            switch item.recurrence?.kind {
            case .daily: return 1
            case .weekdays: return 2
            case .weekly: return 3
            case .monthly: return 4
            case nil: return 0
            }
        }, set: { value in
            let calendar = Calendar.current
            if item.dueDate == nil { item.dueDate = TodoSchedule.defaultDueDate(now: Date.now, calendar: calendar) }
            switch value {
            case 1: item.recurrence = TodoRecurrence(kind: .daily)
            case 2: item.recurrence = TodoRecurrence(kind: .weekdays)
            case 3:
                let weekday = item.dueDate.map { calendar.component(.weekday, from: $0) } ?? calendar.component(.weekday, from: Date.now)
                item.recurrence = TodoRecurrence(kind: .weekly, weekdays: [weekday])
            case 4:
                let day = item.dueDate.map { calendar.component(.day, from: $0) } ?? calendar.component(.day, from: Date.now)
                item.recurrence = TodoRecurrence(kind: .monthly, dayOfMonth: day)
            default: item.recurrence = nil
            }
        })
    }

    private var scheduleControls: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Toggle(isOn: dueEnabled) { Label(language.text("schedule.due"), systemImage: "calendar") }
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                Spacer(minLength: 8)
                if item.dueDate != nil {
                    DatePicker("", selection: dueBinding, displayedComponents: [.date, .hourAndMinute])
                        .labelsHidden()
                }
            }
            if item.dueDate != nil {
                HStack(spacing: 12) {
                    Label(language.text("schedule.repeat"), systemImage: "repeat")
                    Spacer(minLength: 8)
                    Picker("", selection: recurrenceOption) {
                        Text(language.text("schedule.never")).tag(0)
                        Text(language.text("schedule.everyDay")).tag(1)
                        Text(language.text("schedule.weekdays")).tag(2)
                        Text(language.text("schedule.weekly")).tag(3)
                        Text(language.text("schedule.monthly")).tag(4)
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                }
            }
        }
        .font(.callout)
    }

    private func titleFont(_ typography: NoteTypography) -> Font {
        #if os(macOS)
        let size = NSFont.preferredFont(forTextStyle: .title2).pointSize
        let fallback = NSFont.systemFont(ofSize: size, weight: .semibold) as CTFont
        #else
        let size = UIFont.preferredFont(forTextStyle: .title2).pointSize
        let fallback = UIFont.systemFont(ofSize: size, weight: .semibold) as CTFont
        #endif
        let scaledSize = size * (typography.pointSize / NoteTypography.defaultPointSize)
        return Font(typography.heading.font(at: scaledSize, matching: fallback))
    }

    private func editorFont(_ font: NoteFont, at size: CGFloat) -> CTFont {
        #if os(macOS)
        let fallback = NSFont.monospacedSystemFont(ofSize: size, weight: .regular) as CTFont
        #else
        let fallback = UIFont.monospacedSystemFont(ofSize: size, weight: .regular) as CTFont
        #endif
        return font.font(at: size, matching: fallback)
    }

    private func switchMode() {
        if !preview, !item.notes.utf8.elementsEqual(renderedNote.checklist.source.utf8) {
            renderedNote = EditorNotePreview(item.notes)
        }
        preview.toggle()
    }

    private func saveAndDismiss() {
        var updated = store.items.first { $0.id == item.id } ?? item
        if item.title != original.title { updated.title = item.title }
        if !item.notes.utf8.elementsEqual(original.notes.utf8) { updated.notes = item.notes }
        if item.dueDate != original.dueDate { updated.dueDate = item.dueDate }
        if item.recurrence != original.recurrence { updated.recurrence = item.recurrence }
        let imageIDs = NoteMarkdownImages(updated.notes).ids
        let imports = imageDrafts.filter { imageIDs.contains($0.attachment.id) }
        let removed = Set(updated.images.map(\.id)).subtracting(imageIDs)
        if store.update(updated, adding: imports, removing: removed) { dismiss() }
    }
}

/// The editor's close control. macOS mirrors the traffic-light close button: a solid red
/// dot that reveals a small cross on hover. iOS has no hover and no window chrome, so it
/// uses an outlined cross-circle in the accent color instead.
private struct EditorCloseButton: View {
    @Environment(\.appLanguage) private var language
    @Environment(\.accentPalette) private var palette
    let isEnabled: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            label
                .frame(width: 22, height: 22)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(isEnabled ? 1 : 0.35)
        .onHover { hovering = $0 }
        .accessibilityLabel(language.text("action.done"))
        .help(language.text("action.done"))
        .disabled(!isEnabled)
    }

    @ViewBuilder
    private var label: some View {
        #if os(macOS)
        Circle()
            .fill(Theme.closeDot)
            .frame(width: 12, height: 12)
            .overlay {
                Image(systemName: "xmark")
                    .font(.system(size: 6, weight: .bold))
                    .foregroundStyle(.black.opacity(0.55))
                    .opacity(hovering ? 1 : 0)
            }
        #else
        Image(systemName: "xmark.circle")
            .font(.system(size: 20))
            .foregroundStyle(palette.ink)
        #endif
    }
}

private struct EditorNotePreview {
    let anchorPrefix = "notchtodo-task-\(UUID().uuidString)-"
    let source: String
    let titles: [String]
    var checklist: MarkdownChecklist

    init(_ notes: String) {
        checklist = MarkdownChecklist(notes)
        source = checklist.previewSource(anchorPrefix: anchorPrefix)
        titles = checklist.titles
    }
}

struct FocusElapsedText: View {
    @Environment(\.appLanguage) private var language
    let focus: TodoFocus
    let isVisible: Bool

    var body: some View {
        Group {
            if isVisible, let startedAt = focus.startedAt, !focus.isPaused {
                TimelineView(.periodic(from: startedAt, by: 1)) { context in
                    elapsedText(at: context.date)
                }
            } else {
                elapsedText(at: .now)
            }
        }
        .monospacedDigit()
        .fixedSize(horizontal: true, vertical: false)
    }

    private func elapsedText(at date: Date) -> some View {
        let seconds = focus.elapsed(at: date).rounded(.down)
        let duration = Duration.seconds(seconds)
        let pattern: Duration.TimeFormatStyle.Pattern = seconds >= 3600 ? .hourMinuteSecond : .minuteSecond(padMinuteToLength: 2)
        return Text(duration.formatted(.time(pattern: pattern).locale(language.locale)))
            .accessibilityLabel(language.text("focus.elapsed", duration.formatted(.units(allowed: [.hours, .minutes, .seconds]).locale(language.locale))))
    }
}

/// Compact, localized duration for recorded time. The live timer keeps its monospaced
/// mm:ss shape; finished sessions read better as "18 分钟" / "1 小时 5 分钟".
enum FocusDuration {
    static func short(_ seconds: TimeInterval, language: AppLanguage) -> String {
        let total = Int(max(0, seconds.rounded(.down)))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let remainder = total % 60
        if hours > 0 && minutes > 0 {
            return language.text("focus.duration.hoursMinutes", hours, minutes)
        }
        if hours > 0 { return language.text("focus.duration.hours", hours) }
        if minutes > 0 { return language.text("focus.duration.minutes", minutes) }
        return language.text("focus.duration.seconds", remainder)
    }
}

private struct FocusSummaryBanner: View {
    @EnvironmentObject private var store: TodoStore
    @Environment(\.appLanguage) private var language
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accentPalette) private var palette
    let summary: FocusSummary

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: summary.reason == .completed ? "checkmark.circle.fill" : "stop.circle.fill")
                .font(.caption)
                .foregroundStyle(palette.ink)
            Text(language.text("focus.summary",
                               FocusDuration.short(summary.seconds, language: language),
                               summary.taskTitle))
                .font(.system(size: 11, weight: .medium))
                .lineLimit(2)
                .foregroundStyle(.primary)
            Spacer(minLength: 0)
            Button { store.dismissFocusSummary() } label: {
                Image(systemName: "xmark").font(.system(size: 9, weight: .semibold))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(language.text("action.close"))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(Theme.surface(for: colorScheme), in: RoundedRectangle(cornerRadius: 12))
        .overlay {
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(palette.ink.opacity(0.22), lineWidth: 1)
        }
    }
}

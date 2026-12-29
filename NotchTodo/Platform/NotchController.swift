#if os(macOS)
import AppKit
import Combine
import SwiftUI
import Carbon
import QuartzCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    lazy var store = TodoStore()
    private var instance: MacAppInstance?
    private var controller: NotchController?
    private var runningApplicationsObservation: NSKeyValueObservation?
    private var reopenOnStart = false
    private var recurringTimer: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        Task {
            do {
                let instance = try MacAppInstance()
                self.instance = instance
                DistributedNotificationCenter.default().addObserver(
                    self, selector: #selector(handleReopenNotification(_:)), name: instance.reopenNotification,
                    object: nil, suspensionBehavior: .deliverImmediately
                )
                guard try await instance.claim() else { NSApp.terminate(nil); return }
                AppIconController.apply(AppSettings.shared.appIcon)
                // The MCP helper writes the same database from another process; reload when it does.
                DistributedNotificationCenter.default().addObserver(
                    self, selector: #selector(handleExternalDataChange(_:)), name: .todoDataDidChange,
                    object: nil, suspensionBehavior: .deliverImmediately
                )
                let controller = NotchController(store: store)
                self.controller = controller
                controller.start()
                // A long-running menu-bar app crosses midnight; materialize each repeating
                // series when its next occurrence's calendar day arrives.
                let timer = Timer(timeInterval: 60, repeats: true) { [weak self] _ in
                    Task { @MainActor in self?.store.materializeRecurring() }
                }
                RunLoop.main.add(timer, forMode: .common)
                recurringTimer = timer
                AppUpdateCoordinator.startAutomaticChecks()
                // Workspace launch notifications exclude menu-bar apps with LSUIElement.
                runningApplicationsObservation = NSWorkspace.shared.observe(\.runningApplications, options: [.initial, .new]) { [weak self] _, change in
                    let applications = change.newValue ?? []
                    Task { @MainActor in
                        guard let self else { return }
                        for app in applications { self.instance?.handleLegacyLaunch(app, reopenCurrent: self.reopen) }
                    }
                }
                if reopenOnStart { reopen() }
            } catch {
                showLaunchError(error)
                NSApp.terminate(nil)
            }
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        reopen()
        return false
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    @objc private func handleReopenNotification(_ notification: Notification) {
        reopen()
    }

    @objc private func handleExternalDataChange(_ notification: Notification) {
        Task { @MainActor in store.reloadFromDisk() }
    }

    private func reopen() {
        if let controller {
            controller.openWindow()
        } else {
            reopenOnStart = true
        }
    }

    private func showLaunchError(_ error: Error) {
        let language = AppSettings.shared.language
        let alert = NSAlert()
        alert.messageText = language.text("launch.failed")
        if case MacAppInstance.Failure.quitTimedOut = error {
            alert.informativeText = language.text("launch.quitTimedOut")
        } else {
            alert.informativeText = language.text("launch.storageUnavailable")
        }
        alert.addButton(withTitle: language.text("action.ok"))
        NSApp.activate()
        alert.runModal()
    }
}

final class NotchPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

@MainActor
extension NotchWidthLimits {
    static var preferredScreen: NSScreen? {
        NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.main
    }

    init(screen: NSScreen?) {
        let physicalCutout: Double?
        if let screen, screen.safeAreaInsets.top > 0 {
            if let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea {
                physicalCutout = right.minX - left.maxX
            } else {
                physicalCutout = 130
            }
        } else {
            physicalCutout = nil
        }
        let displayWidth = screen.map { Double($0.frame.width) } ?? 1440
        self.init(physicalCutout: physicalCutout, displayWidth: displayWidth)
    }
}

@MainActor
final class NotchState: ObservableObject {
    @Published var expanded = false
    @Published var pinned = false
    @Published var revealed = false
    @Published var cutoutHeight: CGFloat = 32
    @Published var closedHeight: CGFloat = 42
    @Published var cutoutWidth: CGFloat = 130
    @Published var closedWidth: CGFloat = 210
    @Published var expandedWidth: CGFloat = 420
    @Published var expandedHeight: CGFloat = 490
    @Published var progress: CGFloat = 0
    @Published var revealProgress: CGFloat = 0
    @Published var titleReveal: CGFloat = 0
    @Published var showsCurrentTask = false
    /// When true, the closed-notch title row hangs centered below the camera cutout
    /// instead of extending to the right of it.
    @Published var titleBelow = false
    static let belowTitleRowHeight: CGFloat = 24
    /// The closed notch borrows extra width for the current task. `titleReveal` lets it
    /// grow and shrink with the same spring as the panel instead of snapping the frame.
    /// A wide custom closed width must not make the collapsed panel wider than the
    /// expanded one, or opening it would visibly narrow the surface.
    var titleExtension: CGFloat {
        guard !titleBelow else { return 0 }
        let room = max(0, expandedWidth - closedWidth)
        return min(120, room) * titleReveal * (1 - progress)
    }
    /// Extra height below the notch bar used by the centered-below title placement.
    var belowTitleExtension: CGFloat {
        titleBelow ? Self.belowTitleRowHeight * titleReveal * (1 - progress) : 0
    }
    var centeredWidth: CGFloat { closedWidth + (expandedWidth - closedWidth) * progress }
    /// The hover hint grows the whole surface and fades away as the panel opens.
    var revealGrowth: CGFloat { 8 * revealProgress * (1 - progress) }
    var panelWidth: CGFloat { centeredWidth + titleExtension + revealGrowth }
    /// Height of the top bar around the camera cutout, before any below-notch title row.
    var barHeight: CGFloat { closedHeight + (cutoutHeight - closedHeight) * progress + revealGrowth }
    /// The header keeps the closed height until the panel is open, then settles at the physical notch.
    var headerHeight: CGFloat { barHeight + belowTitleExtension }
    var panelHeight: CGFloat { closedHeight + (expandedHeight - closedHeight) * progress + revealGrowth + belowTitleExtension }
}

@MainActor
final class NotchController: NSObject {
    let store: TodoStore
    let state = NotchState()
    private var panel: NotchPanel!
    private var statusItem: NSStatusItem?
    private var languageSubscription: AnyCancellable?
    private var menuBarIconSubscription: AnyCancellable?
    private var appIconSubscription: AnyCancellable?
    private var focusSubscription: AnyCancellable?
    private var widthSubscription: AnyCancellable?
    private var heightModeSubscription: AnyCancellable?
    private var titlePositionSubscription: AnyCancellable?
    private var shadowSubscription: AnyCancellable?
    private var mainWindow: NSWindow?
    private var settingsWindow: NSWindow?
    private var collapseTask: Task<Void, Never>?
    private var hoverOpenTask: Task<Void, Never>?
    private var animationTimer: Timer?
    private var animationVelocity: CGFloat = 0
    private var revealVelocity: CGFloat = 0
    private var titleVelocity: CGFloat = 0
    private var lastAnimationTime: CFTimeInterval = 0
    private var screenFrame = NSRect.zero
    private var widthLimits = NotchWidthLimits(physicalCutout: nil, displayWidth: 1440)
    private var hotkey: EventHotKeyRef?
    private var handler: EventHandlerRef?
    init(store: TodoStore) { self.store = store }

    func start() {
        panel = NotchPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hidesOnDeactivate = false
        panel.isFloatingPanel = true
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.statusWindow)) + 1)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        let hosting = NSHostingView(rootView: NotchView(state: state, onHover: hover, onToggle: toggle, onWindow: openWindow, onCompletedWindow: openCompletedWindow, onSettings: openSettings, onClose: collapse).environmentObject(store).modifier(AppStyle()))
        // Window geometry has one owner; SwiftUI must not resize it from intrinsic content size.
        hosting.sizingOptions = []
        panel.contentView = hosting
        position()
        widthSubscription = AppSettings.shared.$notchWidths.dropFirst().sink { [weak self] widths in
            self?.updateWidths(widths)
        }
        heightModeSubscription = AppSettings.shared.$notchClosedHeightMode.removeDuplicates().sink { [weak self] _ in
            self?.position()
        }
        state.titleBelow = AppSettings.shared.notchTitlePosition == .below
        titlePositionSubscription = AppSettings.shared.$notchTitlePosition.removeDuplicates().sink { [weak self] position in
            guard let self else { return }
            self.state.titleBelow = position == .below
            self.applyFrame()
        }
        shadowSubscription = AppSettings.shared.$notchShadowEnabled.removeDuplicates().sink { [weak self] enabled in
            self?.panel.hasShadow = enabled
        }
        // The closed strip shows the focus task when one runs, otherwise the soonest
        // scheduled to-do, and falls back to the pending count when neither exists.
        focusSubscription = store.$archive.map { archive in
            archive.focus != nil || archive.items.contains {
                $0.deletedAt == nil && !$0.isCompleted && $0.dueDate != nil
            }
        }.removeDuplicates().sink { [weak self] showsTitle in
            guard let self else { return }
            self.state.showsCurrentTask = showsTitle
            self.animateTitleReveal()
        }
        panel.orderFrontRegardless()
        // The status item is created and removed on demand by the settings toggle.
        menuBarIconSubscription = AppSettings.shared.$showsMenuBarIcon.removeDuplicates().sink { [weak self] shows in
            self?.updateStatusItem(shows)
        }
        appIconSubscription = AppSettings.shared.$appIcon.removeDuplicates().sink { [weak self] choice in
            self?.updateStatusItemIcon(choice)
        }
        languageSubscription = AppSettings.shared.$language.removeDuplicates().sink { [weak self] language in
            self?.updateLanguage(language)
        }
        NotificationCenter.default.addObserver(self, selector: #selector(position), name: NSApplication.didChangeScreenParametersNotification, object: nil)
        registerHotkey()
        if ProcessInfo.processInfo.arguments.contains("--demo") {
            if store.active.isEmpty { store.addExamples(in: AppSettings.shared.language) }
            openWindow()
            expand(pinned: true)
        }
    }

    private func updateStatusItem(_ shows: Bool) {
        if shows {
            guard statusItem == nil else { return }
            let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
            item.button?.image = statusItemImage(for: AppSettings.shared.appIcon)
            item.button?.setAccessibilityLabel("NotchTodo")
            statusItem = item
            updateMenu(AppSettings.shared.language)
        } else if let item = statusItem {
            // Detach the menu before removal so it does not outlive the status item.
            item.menu = nil
            NSStatusBar.system.removeStatusItem(item)
            statusItem = nil
        }
    }

    private func updateStatusItemIcon(_ choice: AppIconChoice) {
        statusItem?.button?.image = statusItemImage(for: choice)
    }

    private func statusItemImage(for choice: AppIconChoice) -> NSImage? {
        let image = NSImage(named: choice.menuBarImageName) ?? NSImage(named: "NotchStatus")
        image?.isTemplate = true
        return image
    }

    private func updateLanguage(_ language: AppLanguage) {
        updateMenu(language)
        settingsWindow?.title = language.text("settings.windowTitle")
    }

    private func updateMenu(_ language: AppLanguage) {
        guard let statusItem else { return }
        let menu = NSMenu()
        menu.addItem(withTitle: language.text("menu.toggleNotch"), action: #selector(toggle), keyEquivalent: "")
        menu.addItem(withTitle: language.text("menu.openWindow"), action: #selector(openWindow), keyEquivalent: "")
        menu.addItem(withTitle: language.text("menu.settings"), action: #selector(openSettings), keyEquivalent: ",")
        menu.addItem(.separator())
        menu.addItem(withTitle: language.text("menu.quit"), action: #selector(quit), keyEquivalent: "q")
        for item in menu.items { item.target = self }
        statusItem.menu = menu
    }
    @objc private func quit() { NSApp.terminate(nil) }
    @objc func toggle() {
        if state.expanded && state.pinned { collapse() } else { expand(pinned: true) }
    }
    func hover(_ inside: Bool) {
        collapseTask?.cancel()
        if inside {
            guard !state.expanded else { return }
            let reveals = AppSettings.shared.hoverRevealEnabled
            // The reveal is an affordance for the closed notch, so it also shows
            // when hover-to-expand is off and the notch is opened by a click.
            if reveals { setRevealed(true) }
            guard AppSettings.shared.hoverEnabled else { return }
            if reveals {
                scheduleHoverOpen()
            } else {
                expand(pinned: false)
            }
        } else {
            // Resizing the panel makes AppKit re-evaluate its tracking areas. With the
            // pointer parked on the screen's top edge that can synthesize an exit even
            // though the pointer never left the notch, which used to flip the reveal
            // animation back and forth. Trust the pointer position over the event.
            guard !pointerIsOverPanel() else { return }
            hoverOpenTask?.cancel()
            hoverOpenTask = nil
            if !state.expanded { setRevealed(false) }
            guard !state.pinned else { return }
            collapseTask = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(AppSettings.shared.collapseDelay))
                guard !Task.isCancelled else { return }
                guard let self, !self.state.pinned,
                      !self.pointerIsOverPanel() else { return }
                self.collapse()
            }
        }
    }
    /// Whether the pointer is on the panel, counting the outer edge as inside.
    /// `CGRect.contains` excludes the maximum edges, and the pointer can sit exactly
    /// on the screen's top edge while still visually over the notch.
    private func pointerIsOverPanel(margin: CGFloat = 2) -> Bool {
        let frame = panel.frame
        let point = NSEvent.mouseLocation
        return point.x >= frame.minX - margin && point.x <= frame.maxX + margin
            && point.y >= frame.minY - margin && point.y <= frame.maxY + margin
    }
    private func scheduleHoverOpen() {
        // Keep the original deadline while the pointer stays over the panel. Restarting
        // it on every hover event would postpone the open indefinitely during the
        // reveal animation.
        guard hoverOpenTask == nil else { return }
        let delay = AppSettings.shared.hoverOpenDelay
        hoverOpenTask = Task { [weak self] in
            if delay > 0 {
                try? await Task.sleep(for: .milliseconds(Int(delay * 1000)))
            }
            guard !Task.isCancelled else { return }
            guard let self else { return }
            guard !self.state.expanded, !self.state.pinned,
                  AppSettings.shared.hoverEnabled,
                  self.pointerIsOverPanel() else {
                self.hoverOpenTask = nil
                return
            }
            self.expand(pinned: false)
        }
    }
    private func setRevealed(_ revealed: Bool) {
        guard state.revealed != revealed else { return }
        state.revealed = revealed
        animateExpansion()
    }
    func expand(pinned: Bool) {
        collapseTask?.cancel()
        hoverOpenTask?.cancel()
        hoverOpenTask = nil
        state.revealed = false
        state.pinned = pinned
        state.expanded = true
        animateExpansion()
        if pinned { panel.makeKeyAndOrderFront(nil) }
    }
    func collapse() {
        guard panel.attachedSheet == nil else { return }
        collapseTask?.cancel()
        hoverOpenTask?.cancel()
        hoverOpenTask = nil
        state.revealed = false
        state.expanded = false
        state.pinned = false
        panel.makeFirstResponder(nil)
        panel.resignKey()
        animateExpansion()
    }
    @objc func position() {
        guard let screen = NotchWidthLimits.preferredScreen else { return }
        widthLimits = NotchWidthLimits(screen: screen)
        state.cutoutHeight = max(28, screen.safeAreaInsets.top)
        state.closedHeight = closedHeight(on: screen)
        state.cutoutWidth = widthLimits.cutout
        state.expandedHeight = min(490, screen.visibleFrame.height - 20)
        screenFrame = screen.frame
        updateWidths(AppSettings.shared.notchWidths)
    }
    /// Height of the closed surface. Matching the menu bar lets its bottom edge line up
    /// with the menu bar in the same way as Atoll's menu-bar height mode; matching the
    /// physical notch keeps the black surface as small as the camera housing.
    private func closedHeight(on screen: NSScreen) -> CGFloat {
        switch AppSettings.shared.notchClosedHeightMode {
        case .matchMenuBar:
            let menuBar = screen.frame.maxY - screen.visibleFrame.maxY
            // Never expose the camera housing below the panel on an unusual display.
            return max(state.cutoutHeight, menuBar > 0 ? menuBar : state.cutoutHeight + 10)
        case .matchRealNotch:
            return state.cutoutHeight
        }
    }
    private func updateWidths(_ widths: NotchWidthPreferences) {
        state.closedWidth = widthLimits.collapsedWidth(for: widths)
        state.expandedWidth = widthLimits.expandedWidth(for: widths)
        applyFrame()
    }
    private func applyFrame() {
        // The title extends to the right without shifting the chrome around the camera.
        // The hover reveal grows symmetrically, so the same centre stays on the camera.
        let centerWidth = state.centeredWidth + state.revealGrowth
        panel.setFrame(NSRect(x: screenFrame.midX - centerWidth / 2,
                              y: screenFrame.maxY - state.panelHeight,
                              width: state.panelWidth, height: state.panelHeight), display: true)
    }
    private func animateExpansion() {
        if !AppSettings.shared.animationsEnabled || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            animationTimer?.invalidate()
            animationTimer = nil
            animationVelocity = 0
            revealVelocity = 0
            titleVelocity = 0
            state.progress = state.expanded ? 1 : 0
            state.revealProgress = state.revealed ? 1 : 0
            state.titleReveal = state.showsCurrentTask ? 1 : 0
            applyFrame()
            return
        }
        // Retarget an in-flight spring without resetting its position or velocity.
        guard animationTimer == nil else { return }
        lastAnimationTime = CACurrentMediaTime()
        let timer = Timer(timeInterval: 1.0 / 120.0, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.advanceAnimation() }
        }
        animationTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }
    private func animateTitleReveal() {
        if !AppSettings.shared.animationsEnabled || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            state.titleReveal = state.showsCurrentTask ? 1 : 0
            applyFrame()
            return
        }
        animateExpansion()
    }
    private func advanceAnimation() {
        let now = CACurrentMediaTime()
        let dt = now - lastAnimationTime
        lastAnimationTime = now
        let target: CGFloat = state.expanded ? 1 : 0
        let revealTarget: CGFloat = state.revealed ? 1 : 0
        let titleTarget: CGFloat = state.showsCurrentTask ? 1 : 0
        // Exact critically damped spring: no bounce, frame-rate independent,
        // and continuous velocity when the pointer reverses direction.
        let frequency: CGFloat = state.expanded ? 16 : 19
        let revealFrequency: CGFloat = 26
        let next: CGFloat
        if !state.expanded && AppSettings.shared.usesSimpleNotchClose {
            next = state.progress * exp(-24 * dt)
            animationVelocity = -24 * next
        } else {
            next = springStep(state.progress, velocity: &animationVelocity,
                              target: target, frequency: frequency, dt: dt)
        }
        let nextReveal = springStep(state.revealProgress, velocity: &revealVelocity,
                                    target: revealTarget, frequency: revealFrequency, dt: dt)
        let nextTitle = springStep(state.titleReveal, velocity: &titleVelocity,
                                   target: titleTarget, frequency: 22, dt: dt)
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            state.progress = min(1, max(0, next))
            state.revealProgress = min(1, max(0, nextReveal))
            state.titleReveal = min(1, max(0, nextTitle))
            let progressSettled = abs(state.progress - target) < 0.0005 && abs(animationVelocity) < 0.008
            let revealSettled = abs(state.revealProgress - revealTarget) < 0.002 && abs(revealVelocity) < 0.04
            let titleSettled = abs(state.titleReveal - titleTarget) < 0.002 && abs(titleVelocity) < 0.04
            if progressSettled && revealSettled && titleSettled {
                state.progress = target
                state.revealProgress = revealTarget
                state.titleReveal = titleTarget
                animationVelocity = 0
                revealVelocity = 0
                titleVelocity = 0
                animationTimer?.invalidate()
                animationTimer = nil
            }
            applyFrame()
        }
    }
    /// One step of a critically damped spring, evaluated in closed form so the
    /// result does not depend on the timer's frame rate.
    private func springStep(_ value: CGFloat, velocity: inout CGFloat,
                            target: CGFloat, frequency: CGFloat, dt: CGFloat) -> CGFloat {
        let displacement = value - target
        let coefficient = velocity + frequency * displacement
        let decay = exp(-frequency * dt)
        velocity = (velocity - frequency * coefficient * dt) * decay
        return target + (displacement + coefficient * dt) * decay
    }
    @objc func openWindow() { presentWindow(settlesOnCompleted: false) }

    /// The notch panel's "show all" row opens the archive directly instead of asking the
    /// user to find the second tab themselves.
    func openCompletedWindow() {
        presentWindow(settlesOnCompleted: true)
    }

    private func presentWindow(settlesOnCompleted: Bool) {
        if mainWindow == nil {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 680, height: 760), styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
            window.title = "NotchTodo"
            window.minSize = NSSize(width: 440, height: 520)
            window.titlebarAppearsTransparent = true
            window.backgroundColor = NSColor(Theme.background)
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: mainContent(showingCompleted: settlesOnCompleted))
            window.center()
            mainWindow = window
        } else if settlesOnCompleted, let mainWindow {
            // Rebuilt so a window that was left on the to-do page still lands on the archive.
            mainWindow.contentView = NSHostingView(rootView: mainContent(showingCompleted: true))
        }
        guard let mainWindow else { return }
        if mainWindow.isMiniaturized { mainWindow.deminiaturize(nil) }
        if !mainWindow.isVisible { mainWindow.makeFirstResponder(nil) }
        NSApp.unhide(nil)
        NSApp.activate(ignoringOtherApps: true)
        mainWindow.makeKeyAndOrderFront(nil)
    }

    private func mainContent(showingCompleted: Bool) -> some View {
        TodoListView(onOpenSettings: { [weak self] in self?.openSettings() },
                     startsOnCompleted: showingCompleted)
            .environmentObject(store)
            .modifier(AppStyle())
    }
    @objc func openSettings() {
        if settingsWindow == nil {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 540, height: 650), styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
            window.contentMinSize = NSSize(width: 450, height: 420)
            window.title = AppSettings.shared.language.text("settings.windowTitle")
            window.isReleasedWhenClosed = false
            let hosting = NSHostingView(rootView: SettingsView(store: store))
            // The window owns its resize limits, so pane changes do not need intrinsic sizing passes.
            hosting.sizingOptions = []
            window.contentView = hosting
            window.center()
            settingsWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }
    private func registerHotkey() {
        var event = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let pointer = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(GetApplicationEventTarget(), { _, _, data in
            guard let data else { return noErr }
            let controller = Unmanaged<NotchController>.fromOpaque(data).takeUnretainedValue()
            Task { @MainActor in controller.toggle() }
            return noErr
        }, 1, &event, pointer, &handler)
        let id = EventHotKeyID(signature: 0x4E544F44, id: 1)
        RegisterEventHotKey(UInt32(kVK_Space), UInt32(cmdKey | shiftKey), id, GetApplicationEventTarget(), 0, &hotkey)
    }
}

private struct MarqueeTextWidthKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

/// Single-line title that scrolls right-to-left when it is wider than the available
/// space. Used by the narrow closed-notch strip for long task titles.
private struct MarqueeText: View {
    let text: String
    var font: Font? = nil
    var height: CGFloat = 15
    var speed: CGFloat = 24

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject private var settings = AppSettings.shared
    @State private var textWidth: CGFloat = 0
    @State private var startDate = Date()

    var body: some View {
        GeometryReader { geometry in
            let width = max(geometry.size.width, 1)
            let overflow = max(0, textWidth - width)
            let moving = overflow > 0.5 && !reduceMotion && settings.animationsEnabled
            ZStack(alignment: .leading) {
                if moving {
                    TimelineView(PeriodicTimelineSchedule(from: .now, by: 1.0 / 30.0)) { context in
                        Text(text)
                            .font(font)
                            .lineLimit(1)
                            .fixedSize()
                            .offset(x: offset(at: context.date, overflow: overflow))
                    }
                } else {
                    Text(text)
                        .font(font)
                        .lineLimit(1)
                        .frame(width: width, alignment: .leading)
                }
            }
            .frame(width: width, height: geometry.size.height, alignment: .leading)
            .clipped()
            .background(alignment: .leading) {
                Text(text)
                    .font(font)
                    .lineLimit(1)
                    .fixedSize()
                    .hidden()
                    .accessibilityHidden(true)
                    .background(
                        GeometryReader { proxy in
                            Color.clear.preference(key: MarqueeTextWidthKey.self, value: proxy.size.width)
                        }
                    )
            }
            .onPreferenceChange(MarqueeTextWidthKey.self) { width in
                textWidth = width
            }
        }
        .frame(height: height)
        .onChange(of: text) { startDate = Date() }
    }

    private func offset(at date: Date, overflow: CGFloat) -> CGFloat {
        let pause = 1.2
        let travel = max(1.8, Double(overflow / speed))
        let cycle = pause + travel + pause
        let elapsed = date.timeIntervalSince(startDate)
        let phase = elapsed.truncatingRemainder(dividingBy: cycle)
        if phase < pause { return 0 }
        if phase < pause + travel {
            return -CGFloat((phase - pause) * Double(speed))
        }
        return -overflow
    }
}

/// Closed-notch strip for the next scheduled to-do: compact time, title and a
/// countdown that refreshes every half minute while the panel sits collapsed.
private struct NextUpNotchText: View {
    let item: TodoItem
    let due: Date
    @Environment(\.appLanguage) private var language
    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            HStack(spacing: 6) {
                Text(due.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute().locale(language.locale)))
                    .foregroundStyle(Theme.accent)
                    .monospacedDigit()
                    .fixedSize()
                MarqueeText(text: item.title, font: .system(size: 11, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(TodoSchedule.countdownText(from: context.date, to: due, language: language))
                    .foregroundStyle(Theme.accent)
                    .monospacedDigit()
                    .fixedSize()
            }
        }
        .accessibilityElement(children: .combine)
    }
}

struct NotchView: View {
    @ObservedObject var state: NotchState
    @ObservedObject private var settings = AppSettings.shared
    @Environment(\.appLanguage) private var language
    @EnvironmentObject var store: TodoStore
    let onHover: (Bool) -> Void
    let onToggle: () -> Void
    let onWindow: () -> Void
    let onCompletedWindow: () -> Void
    let onSettings: () -> Void
    let onClose: () -> Void
    var body: some View {
        let cornerRadius = settings.scalesNotchCorners ? 12 + 10 * state.progress : 22
        VStack(spacing: 0) {
            notchHeader
            VStack(spacing: 0) {
                HStack {
                    // Text("notch").font(.system(size: 18, weight: .semibold, design: .rounded)) + Text("todo").font(.system(size: 18, weight: .light, design: .rounded)).foregroundColor(Theme.accent)
                    Text("notch").font(Font.custom("Poppins", size: 16, relativeTo: .body)) + Text("todo").font(Font.custom("Poppins", size: 16, relativeTo: .body)).foregroundColor(Theme.accent)
                    Spacer()
                    if settings.showsNotchSettings {
                        Button(action: onSettings) { Image(systemName: "gearshape") }.help(language.text("settings.title")).accessibilityLabel(language.text("settings.title"))
                    }
                    Button(action: onToggle) { Image(systemName: state.pinned ? "pin.fill" : "pin") }.help(language.text("panel.pin"))
                    Button(action: onWindow) { Image(systemName: "arrow.up.left.and.arrow.down.right") }.help(language.text("panel.openWindow"))
                    Button(action: onClose) { Image(systemName: "chevron.up") }.help(language.text("panel.collapse"))
                }.foregroundStyle(.white).font(.caption).buttonStyle(.plain).padding(.horizontal, 20).padding(.top, 12)
                if let task = store.currentTask, let focus = store.archive.focus {
                    currentTaskControls(task, focus: focus)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
                TodoListView(compact: true, showsFocusCard: false, onShowAllCompleted: onCompletedWindow)
                //     .simultaneousGesture(TapGesture().onEnded { if !state.pinned { onToggle() } })
            }
            // Keep text layout stable while revealing it through the growing panel.
            // Retaining this view also preserves scroll position and draft input.
            .animation(settings.animationsEnabled ? .easeOut(duration: 0.22) : nil,
                       value: store.archive.focus?.taskID)
            .frame(width: state.expandedWidth, height: state.expandedHeight - state.cutoutHeight)
            .opacity(Double(max(0, min(1, (state.progress - 0.18) / 0.82))))
            .offset(y: -8 * (1 - state.progress))
            .allowsHitTesting(state.expanded && state.progress > 0.85)
            .accessibilityHidden(!state.expanded)
        }
        .frame(width: state.panelWidth, height: state.panelHeight, alignment: .top)
        .background(Color.black)
        .clipShape(UnevenRoundedRectangle(bottomLeadingRadius: cornerRadius, bottomTrailingRadius: cornerRadius))
        .onHover(perform: onHover)
        .onExitCommand(perform: onClose)
    }

    private var notchHeader: some View {
        let task = state.expanded ? nil : store.currentTask
        let nextUp = state.expanded || task != nil ? nil : store.nextUp
        let below = state.titleBelow && !state.expanded
        let hasTitle = task != nil || nextUp != nil
        let symbol = task != nil
            ? (store.isCurrentTaskPaused ? "pause.circle.fill" : "play.circle.fill")
            : (nextUp != nil ? "calendar.circle.fill" : "checkmark.circle.fill")
        return Button(action: onToggle) {
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    Image(systemName: symbol)
                        .foregroundStyle(Theme.accent)
                        .padding(.leading, 18)
                        .frame(width: (state.centeredWidth - state.cutoutWidth) / 2, alignment: .leading)
                        .accessibilityHidden(true)
                    Color.clear.frame(width: state.cutoutWidth)
                    if !below {
                        inlineHeaderTitle(task: task, nextUp: nextUp)
                    } else if !hasTitle {
                        Text("\(store.remaining)")
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .foregroundStyle(Theme.accent)
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .trailing)
                    } else {
                        Spacer(minLength: 0)
                    }
                }
                .padding(.trailing, 18)
                .frame(width: state.panelWidth, height: state.barHeight)
                if below, hasTitle, state.belowTitleExtension > 0.5 {
                    belowHeaderTitle(task: task, nextUp: nextUp)
                        .frame(width: state.panelWidth, height: state.belowTitleExtension)
                        .opacity(Double(max(0, min(1, state.titleReveal * (1 - state.progress)))))
                }
            }
            .frame(width: state.panelWidth, height: state.headerHeight, alignment: .top)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(task?.title ?? nextUp?.title ?? language.text("menu.toggleNotch"))
    }

    @ViewBuilder
    private func inlineHeaderTitle(task: TodoItem?, nextUp: TodoItem?) -> some View {
        if let task, let focus = store.archive.focus {
            HStack(spacing: 8) {
                MarqueeText(text: task.title, font: .system(size: 11, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, alignment: .leading)
                FocusElapsedText(focus: focus, isVisible: true)
                    .foregroundStyle(Theme.accent)
            }
            .font(.system(size: 11, weight: .semibold))
            .padding(.leading, 10)
        } else if let nextUp, let due = nextUp.dueDate {
            NextUpNotchText(item: nextUp, due: due)
                .font(.system(size: 11, weight: .semibold))
                .padding(.leading, 10)
        } else {
            Text("\(store.remaining)")
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .foregroundStyle(Theme.accent)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
    }

    @ViewBuilder
    private func belowHeaderTitle(task: TodoItem?, nextUp: TodoItem?) -> some View {
        if let task, let focus = store.archive.focus {
            HStack(spacing: 8) {
                MarqueeText(text: task.title, font: .system(size: 11, weight: .semibold))
                    .foregroundStyle(.white)
                FocusElapsedText(focus: focus, isVisible: true)
                    .foregroundStyle(Theme.accent)
            }
            .font(.system(size: 11, weight: .semibold))
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        } else if let nextUp, let due = nextUp.dueDate {
            NextUpNotchText(item: nextUp, due: due)
                .font(.system(size: 11, weight: .semibold))
                .padding(.horizontal, 14)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        }
    }

    private func currentTaskControls(_ task: TodoItem, focus: TodoFocus) -> some View {
        let paused = focus.isPaused
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Label(language.text(paused ? "focus.paused" : "focus.active"), systemImage: paused ? "pause.circle.fill" : "play.circle.fill")
                    .foregroundStyle(Theme.accent)
                Text(task.title)
                    .fontWeight(.semibold)
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .help(task.title)
                Spacer(minLength: 0)
                FocusElapsedText(focus: focus, isVisible: state.expanded)
                    .fontWeight(.semibold)
                    .foregroundStyle(Theme.accent)
            }
            HStack(spacing: 8) {
                Button(language.text("action.done"), systemImage: "checkmark") { store.toggle(task) }
                Button(language.text(paused ? "focus.resume" : "focus.pause"), systemImage: paused ? "play.fill" : "pause.fill") {
                    store.toggleTaskPause()
                }
                Button(language.text("focus.next"), systemImage: "forward.end.fill") { store.switchToNextTask() }
                    .disabled(store.nextTask == nil)
                Button(language.text("focus.end"), systemImage: "stop.fill") { store.endFocus() }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .font(.caption)
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 12))
        .padding(.horizontal, 18)
        .padding(.top, 10)
        .environment(\.colorScheme, .dark)
    }
}
#endif

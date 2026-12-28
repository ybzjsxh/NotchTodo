#if os(macOS)
import AppKit

/// Drives launch-time automatic update checks and presents the native update prompt.
@MainActor
enum AppUpdateCoordinator {
    private static var automaticTask: Task<Void, Never>?
    private static let recheckInterval: Duration = .seconds(6 * 60 * 60)

    /// Waits for the app to settle after launch, then checks at most once a day while running.
    static func startAutomaticChecks() {
        guard automaticTask == nil else { return }
        automaticTask = Task {
            try? await Task.sleep(for: .seconds(3))
            while !Task.isCancelled {
                await checkAutomatically()
                try? await Task.sleep(for: recheckInterval)
            }
        }
    }

    static func checkAutomatically() async {
        let release = await AppUpdateChecker.shared.checkAutomaticallyIfDue(
            isEnabled: AppSettings.shared.autoUpdateCheckEnabled
        )
        guard let release else { return }
        AppUpdateChecker.shared.markNotified(release)
        presentAlert(for: release, language: AppSettings.shared.language)
    }

    /// User-initiated check from Settings. Shows the prompt when a newer release exists; other
    /// outcomes stay inline next to the version number.
    static func checkManually() async {
        guard !AppUpdateChecker.shared.isChecking else { return }
        let result = await AppUpdateChecker.shared.checkForUpdates()
        guard case .available(let release) = result else { return }
        AppUpdateChecker.shared.markNotified(release)
        presentAlert(for: release, language: AppSettings.shared.language)
    }

    private static func presentAlert(for release: AppRelease, language: AppLanguage) {
        let alert = NSAlert()
        alert.messageText = language.text("update.available.title", release.version)
        alert.informativeText = language.text("update.available.message",
                                              AppUpdateChecker.shared.currentVersion, release.version)
        alert.addButton(withTitle: language.text("update.download"))
        alert.addButton(withTitle: language.text("update.later"))
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn {
            NSWorkspace.shared.open(release.downloadURL ?? release.pageURL)
        }
    }
}
#endif
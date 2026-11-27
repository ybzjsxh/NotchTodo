#if os(macOS)
import AppKit
import Darwin

@MainActor
final class MacAppInstance {
    enum Failure: Error {
        case versionUnavailable
        case quitTimedOut
    }

    private struct Version: Codable, Equatable {
        let release: String
        let build: String

        init?(bundle: Bundle) {
            guard let release = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
                  let build = bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String else { return nil }
            self.release = release
            self.build = build
        }
    }

    private struct Owner: Codable {
        let pid: pid_t
        let version: Version
    }

    private let bundleID: String
    private let current = NSRunningApplication.current
    private let version: Version
    private let lockURL: URL
    private let lock: FileHandle

    init() throws {
        guard let bundleID = Bundle.main.bundleIdentifier,
              let version = Version(bundle: .main) else { throw Failure.versionUnavailable }
        self.bundleID = bundleID
        self.version = version
        let directory = URL.applicationSupportDirectory.appending(path: "NotchTodo", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        lockURL = directory.appending(path: "\(bundleID).instance.lock")
        let descriptor = open(lockURL.path, O_CREAT | O_RDWR | O_CLOEXEC | O_NOFOLLOW, S_IRUSR | S_IWUSR)
        guard descriptor >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        lock = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
    }

    var reopenNotification: Notification.Name { reopenNotification(for: current.processIdentifier) }

    func handleLegacyLaunch(_ app: NSRunningApplication, reopenCurrent: () -> Void) {
        guard app.bundleIdentifier == bundleID, app.processIdentifier != current.processIdentifier,
              !app.isTerminated, !startedBeforeCurrent(app),
              let bundle = app.bundleURL.flatMap(Bundle.init(url:)),
              bundle.object(forInfoDictionaryKey: "NotchTodoCoordinatesInstances") as? Bool != true,
              let other = Version(bundle: bundle) else { return }

        // Only older binaries need help when they are opened after the lock owner.
        if other == version {
            if app.terminate() { reopenCurrent() }
        } else {
            NSApp.terminate(nil)
        }
    }

    /// The app keeps this object alive as long as its windows and menu item exist.
    func claim() async throws -> Bool {
        let clock = ContinuousClock()
        let deadline = clock.now + .seconds(10)
        var holdsLock = false
        var quitting: Set<pid_t> = []
        repeat {
            if !holdsLock, try acquireLock() {
                holdsLock = true
                try lock.truncate(atOffset: 0)
            }
            if holdsLock {
                // Earlier releases do not hold the lock. Check for them before starting the UI.
                let running = otherApplications.filter(startedBeforeCurrent)
                let reusable = running.first { app in
                    let other = app.bundleURL.flatMap(Bundle.init(url:)).flatMap(Version.init(bundle:))
                    return other == nil || other == version
                }
                let toClose = running.filter { $0.processIdentifier != reusable?.processIdentifier }
                if toClose.isEmpty {
                    if let reusable {
                        reopen(reusable, coordinated: false)
                        return false
                    }
                    let data = try JSONEncoder().encode(Owner(pid: current.processIdentifier, version: version))
                    try lock.write(contentsOf: data)
                    return true
                }
                requestQuit(toClose, quitting: &quitting)
            } else if let data = try? Data(contentsOf: lockURL),
                      let owner = try? JSONDecoder().decode(Owner.self, from: data),
                      let app = otherApplications.first(where: { $0.processIdentifier == owner.pid }) {
                if owner.version == version {
                    reopen(app, coordinated: true)
                    return false
                }
                requestQuit([app], quitting: &quitting)
            }
            try await Task.sleep(for: .milliseconds(100))
        } while clock.now < deadline
        throw Failure.quitTimedOut
    }

    private var otherApplications: [NSRunningApplication] {
        NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
            .filter { $0.processIdentifier != current.processIdentifier && !$0.isTerminated }
    }

    private func startedBeforeCurrent(_ app: NSRunningApplication) -> Bool {
        if let otherDate = app.launchDate, let currentDate = current.launchDate, otherDate != currentDate {
            return otherDate < currentDate
        }
        return app.processIdentifier < current.processIdentifier
    }

    private func acquireLock() throws -> Bool {
        if flock(lock.fileDescriptor, LOCK_EX | LOCK_NB) == 0 { return true }
        let code = errno
        if code == EWOULDBLOCK || code == EINTR { return false }
        throw POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO)
    }

    private func requestQuit(_ apps: [NSRunningApplication], quitting: inout Set<pid_t>) {
        for app in apps where !quitting.contains(app.processIdentifier) {
            if app.terminate() { quitting.insert(app.processIdentifier) }
        }
    }

    private func reopen(_ app: NSRunningApplication, coordinated: Bool) {
        NSApp.yieldActivation(to: app)
        app.activate()
        if coordinated {
            DistributedNotificationCenter.default().postNotificationName(
                reopenNotification(for: app.processIdentifier), object: nil, userInfo: nil, deliverImmediately: true
            )
        } else if let url = app.bundleURL {
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.addsToRecentItems = false
            configuration.allowsRunningApplicationSubstitution = false
            NSWorkspace.shared.openApplication(at: url, configuration: configuration)
        }
    }

    private func reopenNotification(for pid: pid_t) -> Notification.Name {
        Notification.Name("\(bundleID).reopen.\(pid)")
    }
}
#endif

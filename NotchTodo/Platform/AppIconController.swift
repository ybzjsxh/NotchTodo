import SwiftUI
#if os(macOS)
import AppKit
typealias PlatformImage = NSImage
#else
import UIKit
#if targetEnvironment(simulator)
import ObjectiveC
#endif
typealias PlatformImage = UIImage
#endif

/// Applies the selected artwork to the running app on each platform:
/// iOS switches the compiled alternate icon, while macOS swaps the Dock icon image.
@MainActor
enum AppIconController {
    static func image(for choice: AppIconChoice) -> PlatformImage? {
        guard let url = Bundle.main.url(
            forResource: choice.resourceName, withExtension: "png", subdirectory: "AppIconChoices"
        ) else { return nil }
        #if os(macOS)
        return NSImage(contentsOf: url)
        #else
        return UIImage(contentsOfFile: url.path)
        #endif
    }

    /// Applies `choice` and reports success on the main actor. On iOS the system shows its
    /// own confirmation alert after `setAlternateIconName(_:)`.
    static func apply(_ choice: AppIconChoice, completion: (@MainActor (Bool) -> Void)? = nil) {
        #if os(macOS)
        guard let image = image(for: choice) else {
            completion?(false)
            return
        }
        NSApp?.applicationIconImage = image
        NSApp?.dockTile.display()
        completion?(true)
        #else
        let target = choice.alternateIconName
        guard UIApplication.shared.alternateIconName != target else {
            completion?(true)
            return
        }
        #if targetEnvironment(simulator)
        if #available(iOS 26.0, *) {
            // The iOS 26 simulator cannot present the system icon-change alert: its upcall bundle
            // fails to load, `setAlternateIconName` reports a bogus POSIX error and the alert token
            // leaks so later switches fail with EAGAIN. Switch over the daemon's XPC service instead.
            SimulatorAlternateIconService.setAlternateIconName(target) { success in
                if !success {
                    NSLog("NotchTodo: failed to switch app icon to %@ on simulator", target ?? "primary")
                }
                completion?(success)
            }
            return
        }
        #endif
        UIApplication.shared.setAlternateIconName(target) { error in
            Task { @MainActor in
                let actual = UIApplication.shared.alternateIconName
                if let error, actual != target {
                    NSLog("NotchTodo: failed to switch app icon to %@: %@", target ?? "primary", error.localizedDescription)
                    completion?(false)
                } else {
                    if let error {
                        // Some system builds report an error after the switch has already happened;
                        // trust the actual icon state so Settings stays in sync.
                        NSLog("NotchTodo: app icon switched to %@ despite system error: %@", target ?? "primary", error.localizedDescription)
                    }
                    completion?(true)
                }
            }
        }
        #endif
    }
}

#if targetEnvironment(simulator)
@objc private protocol SimulatorAlternateIconServiceProtocol {
    func setAlternateIconName(
        _ name: String?,
        forIdentifier identifier: String,
        iconsDictionary: NSDictionary,
        reply: @escaping (Bool, Error?) -> Void
    )
}

private enum SimulatorAlternateIconService {
    @MainActor
    static func setAlternateIconName(_ name: String?, completion: @escaping @MainActor (Bool) -> Void) {
        guard let bundleIdentifier = Bundle.main.bundleIdentifier,
              let icons = (Bundle.main.object(forInfoDictionaryKey: "CFBundleIcons") as? NSDictionary)
                  ?? (Bundle.main.object(forInfoDictionaryKey: "CFBundleIcons~ipad") as? NSDictionary),
              let connection = makeConnection() else {
            completion(false)
            return
        }
        connection.remoteObjectInterface = NSXPCInterface(with: SimulatorAlternateIconServiceProtocol.self)
        connection.resume()
        let proxy = connection.remoteObjectProxyWithErrorHandler { error in
            NSLog("NotchTodo: simulator icon service failed: %@", error.localizedDescription)
            connection.invalidate()
            Task { @MainActor in completion(false) }
        }
        guard let service = proxy as? SimulatorAlternateIconServiceProtocol else {
            connection.invalidate()
            completion(false)
            return
        }
        service.setAlternateIconName(name, forIdentifier: bundleIdentifier, iconsDictionary: icons) { ok, error in
            connection.invalidate()
            if let error {
                NSLog("NotchTodo: simulator icon service replied with error: %@", error.localizedDescription)
            }
            Task { @MainActor in
                let success = ok && UIApplication.shared.alternateIconName == name
                if success, let bundleIdentifier = Bundle.main.bundleIdentifier {
                    // lsd updates the preferred icon name, but SpringBoard's home-screen cache can
                    // keep the previous artwork (or show a blank placeholder) until it is reloaded.
                    SimulatorIconReloader.reload(bundleIdentifier: bundleIdentifier)
                }
                completion(success)
            }
        }
    }

    private static func makeConnection() -> NSXPCConnection? {
        let cls: AnyClass = NSXPCConnection.self
        let allocSelector = NSSelectorFromString("alloc")
        guard let allocMethod = class_getClassMethod(cls, allocSelector) else { return nil }
        typealias AllocFunction = @convention(c) (AnyClass, Selector) -> UnsafeMutableRawPointer
        let allocate = unsafeBitCast(method_getImplementation(allocMethod), to: AllocFunction.self)
        let initSelector = NSSelectorFromString("initWithMachServiceName:options:")
        guard let initMethod = class_getInstanceMethod(cls, initSelector) else { return nil }
        typealias InitFunction = @convention(c) (UnsafeMutableRawPointer, Selector, NSString, UInt) -> UnsafeMutableRawPointer
        let initialize = unsafeBitCast(method_getImplementation(initMethod), to: InitFunction.self)
        let raw = allocate(cls, allocSelector)
        let initialized = initialize(raw, initSelector, "com.apple.lsd.icons" as NSString, 0)
        return Unmanaged<NSXPCConnection>.fromOpaque(initialized).takeRetainedValue()
    }
}

private enum SimulatorIconReloader {
    private typealias ReloadFunction = @convention(c) (CFString) -> Void

    @MainActor
    static func reload(bundleIdentifier: String) {
        let path = "/System/Library/PrivateFrameworks/SpringBoardServices.framework/SpringBoardServices"
        guard let handle = dlopen(path, RTLD_LAZY) else { return }
        defer { dlclose(handle) }
        guard let symbol = dlsym(handle, "SBReloadIconForIdentifier") else { return }
        let reload = unsafeBitCast(symbol, to: ReloadFunction.self)
        reload(bundleIdentifier as CFString)
    }
}
#endif

extension Image {
    init(platformImage: PlatformImage) {
        #if os(macOS)
        self.init(nsImage: platformImage)
        #else
        self.init(uiImage: platformImage)
        #endif
    }
}
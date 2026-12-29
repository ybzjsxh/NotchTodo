import SwiftUI

enum AppAppearance: String, CaseIterable, Identifiable {
    case system, light, dark
    var id: String { rawValue }
    func title(in language: AppLanguage) -> String { language.text("appearance.\(rawValue)") }
    var scheme: ColorScheme? { switch self { case .system: nil; case .light: .light; case .dark: .dark } }
}

/// App icon options available in Settings. Checkmark is the primary bundled icon; every
/// non-classic option uses the pill-shaped notch artwork on all devices. Classic keeps its
/// original artwork. Preview images live in `AppIconChoices` under the identifiers below.
enum AppIconChoice: String, CaseIterable, Identifiable {
    case checkmark
    case checkbox
    case medallion
    case classic

    static let defaultChoice: AppIconChoice = .checkmark

    init?(rawValue: String) {
        switch rawValue {
        case "checkmark", "optionD": self = .checkmark
        case "checkbox", "optionE": self = .checkbox
        case "medallion", "optionC": self = .medallion
        case "classic": self = .classic
        default: return nil
        }
    }

    var id: String { rawValue }

    func title(in language: AppLanguage) -> String {
        switch self {
        case .checkmark: language.text("icon.checkmark")
        case .checkbox: language.text("icon.checkbox")
        case .medallion: language.text("icon.medallion")
        case .classic: language.text("icon.classic")
        }
    }

    /// Preview and Dock artwork bundled in `AppIconChoices`.
    var resourceName: String {
        switch self {
        case .checkmark: "AppIcon-Checkmark"
        case .checkbox: "AppIcon-Checkbox"
        case .medallion: "AppIcon-Medallion"
        case .classic: "AppIcon-Classic"
        }
    }

    /// Name declared in `CFBundleAlternateIcons`; `nil` selects the primary icon.
    /// Existing letter-suffixed names are reused so stored selections stay valid.
    var alternateIconName: String? {
        switch self {
        case .checkmark: nil
        case .checkbox: "AppIcon-E"
        case .medallion: "AppIcon-C"
        case .classic: "AppIcon-Classic"
        }
    }

    /// Template image in `MacAssets` used for the menu bar status item.
    var menuBarImageName: String {
        switch self {
        case .checkmark: "NotchStatus-Checkmark"
        case .checkbox: "NotchStatus-Checkbox"
        case .medallion: "NotchStatus-Medallion"
        case .classic: "NotchStatus"
        }
    }
}

enum NoteFont: String, CaseIterable, Identifiable {
    case automatic
    case avenirNext = "Avenir Next"
    case georgia = "Georgia"
    case helveticaNeue = "Helvetica Neue"
    case pingFang = "PingFang SC"
    case menlo = "Menlo"
    case courierNew = "Courier New"

    var id: String { rawValue }

    func title(in language: AppLanguage) -> String {
        switch self {
        case .automatic: language.text("settings.defaultFont")
        case .pingFang: language.text("settings.pingFang")
        default: rawValue
        }
    }

    var postScriptName: String? {
        switch self {
        case .automatic: nil
        case .avenirNext: "AvenirNext-Regular"
        case .georgia: "Georgia"
        case .helveticaNeue: "HelveticaNeue"
        case .pingFang: "PingFangSC-Regular"
        case .menlo: "Menlo-Regular"
        case .courierNew: "CourierNewPSMT"
        }
    }
}

/// How long finished work stays in the archive before the list offers to clear it.
/// Nothing is deleted automatically; the setting only drives the cleanup prompt.
enum CompletionRetention: String, CaseIterable, Identifiable {
    case month = "30"
    case quarter = "90"
    case year = "365"
    case forever

    var id: String { rawValue }

    /// `nil` keeps every completed to-do.
    var days: Int? {
        switch self {
        case .month: 30
        case .quarter: 90
        case .year: 365
        case .forever: nil
        }
    }

    func title(in language: AppLanguage) -> String {
        switch self {
        case .month: language.text("settings.retentionMonth")
        case .quarter: language.text("settings.retentionQuarter")
        case .year: language.text("settings.retentionYear")
        case .forever: language.text("settings.retentionForever")
        }
    }
}

struct NoteTypography: Equatable {
    static let defaultPointSize = 15.0
    static let pointSizeRange = 10.0...32.0

    var body = NoteFont.automatic
    var heading = NoteFont.automatic
    var code = NoteFont.automatic
    var pointSize = defaultPointSize

    init() {}

    init(defaults: UserDefaults) {
        let values = defaults.dictionary(forKey: "noteTypography")
        body = (values?["body"] as? String).flatMap(NoteFont.init(rawValue:)) ?? .automatic
        heading = (values?["heading"] as? String).flatMap(NoteFont.init(rawValue:)) ?? .automatic
        code = (values?["code"] as? String).flatMap(NoteFont.init(rawValue:)) ?? .automatic
        if let size = values?["pointSize"] as? Double, Self.pointSizeRange.contains(size) {
            pointSize = size.rounded()
        }
    }

    func save(to defaults: UserDefaults) {
        defaults.set([
            "body": body.rawValue, "heading": heading.rawValue, "code": code.rawValue,
            "pointSize": pointSize
        ], forKey: "noteTypography")
    }
}

#if os(macOS)
enum NotchTitlePosition: String, CaseIterable, Identifiable {
    case right
    case below

    var id: String { rawValue }

    func title(in language: AppLanguage) -> String {
        switch self {
        case .right: language.text("settings.notchTitleRight")
        case .below: language.text("settings.notchTitleBelow")
        }
    }
}

enum NotchClosedHeightMode: String, CaseIterable, Identifiable {
    case matchMenuBar
    case matchRealNotch

    var id: String { rawValue }

    func title(in language: AppLanguage) -> String {
        switch self {
        case .matchMenuBar: language.text("settings.notchHeightMenuBar")
        case .matchRealNotch: language.text("settings.notchHeightReal")
        }
    }
}

struct NotchWidthPreferences {
    var customPhysicalWidth = false
    var collapsed: Double?
    var expanded: Double?

    init() {}

    init(defaults: UserDefaults) {
        let values = defaults.dictionary(forKey: "notchWidths")
        customPhysicalWidth = values?["customPhysicalWidth"] as? Bool ?? false
        collapsed = (values?["collapsed"] as? Double).flatMap { $0.isFinite ? $0 : nil }
        expanded = (values?["expanded"] as? Double).flatMap { $0.isFinite ? $0 : nil }
    }

    func save(to defaults: UserDefaults) {
        var values: [String: Any] = ["customPhysicalWidth": customPhysicalWidth]
        values["collapsed"] = collapsed
        values["expanded"] = expanded
        defaults.set(values, forKey: "notchWidths")
    }
}

struct NotchWidthLimits {
    let hasPhysicalNotch: Bool
    let cutout: Double
    let collapsedRange: ClosedRange<Double>
    let expandedRange: ClosedRange<Double>

    init(physicalCutout: Double?, displayWidth: Double) {
        hasPhysicalNotch = physicalCutout != nil
        cutout = physicalCutout ?? 130
        let collapsedMinimum = (cutout + 80).rounded(.up)
        let expandedMinimum = max(420, collapsedMinimum)
        collapsedRange = collapsedMinimum...max(collapsedMinimum, 400)
        expandedRange = expandedMinimum...max(expandedMinimum, min(900, (displayWidth - 48).rounded(.down)))
    }

    func collapsedWidth(for preferences: NotchWidthPreferences) -> Double {
        let defaultWidth = collapsedRange.lowerBound
        guard !hasPhysicalNotch || preferences.customPhysicalWidth else { return defaultWidth }
        return min(max(preferences.collapsed ?? defaultWidth, defaultWidth), collapsedRange.upperBound)
    }

    func expandedWidth(for preferences: NotchWidthPreferences) -> Double {
        let defaultWidth = expandedRange.lowerBound
        return min(max(preferences.expanded ?? defaultWidth, defaultWidth), expandedRange.upperBound)
    }
}
#endif

final class AppSettings: ObservableObject {
    static let shared = AppSettings()
    private let defaults: UserDefaults
    @Published var language: AppLanguage { didSet { defaults.set(language.rawValue, forKey: "language") } }
    @Published var appearance: AppAppearance { didSet { defaults.set(appearance.rawValue, forKey: "appearance") } }
    @Published var accent: AccentTheme { didSet { defaults.set(accent.rawValue, forKey: "accent") } }
    @Published var appIcon: AppIconChoice { didSet { defaults.set(appIcon.rawValue, forKey: "appIcon") } }
    @Published var noteTypography: NoteTypography { didSet { noteTypography.save(to: defaults) } }
    @Published var hoverEnabled: Bool { didSet { defaults.set(hoverEnabled, forKey: "hoverEnabled") } }
    @Published var collapseDelay: Int { didSet { defaults.set(collapseDelay, forKey: "collapseDelay") } }
    @Published var animationsEnabled: Bool { didSet { defaults.set(animationsEnabled, forKey: "animationsEnabled") } }
    @Published var completionRetention: CompletionRetention { didSet { defaults.set(completionRetention.rawValue, forKey: "completionRetention") } }
    @Published var completionSoundEnabled: Bool { didSet { defaults.set(completionSoundEnabled, forKey: "completionSoundEnabled") } }
    @Published var completionSound: CompletionSound { didSet { defaults.set(completionSound.storageValue, forKey: "completionSound") } }
    #if os(iOS)
    @Published var liveActivitiesEnabled: Bool { didSet { defaults.set(liveActivitiesEnabled, forKey: "liveActivitiesEnabled") } }
    #endif
    #if os(macOS)
    @Published var hoverRevealEnabled: Bool { didSet { defaults.set(hoverRevealEnabled, forKey: "hoverRevealEnabled") } }
    @Published var hoverOpenDelay: Double { didSet { defaults.set(hoverOpenDelay, forKey: "hoverOpenDelay") } }
    @Published var notchClosedHeightMode: NotchClosedHeightMode { didSet { defaults.set(notchClosedHeightMode.rawValue, forKey: "notchClosedHeightMode") } }
    @Published var notchTitlePosition: NotchTitlePosition { didSet { defaults.set(notchTitlePosition.rawValue, forKey: "notchTitlePosition") } }
    @Published var showsNotchSettings: Bool { didSet { defaults.set(showsNotchSettings, forKey: "showsNotchSettings") } }
    @Published var notchShadowEnabled: Bool { didSet { defaults.set(notchShadowEnabled, forKey: "notchShadowEnabled") } }
    @Published var scalesNotchCorners: Bool { didSet { defaults.set(scalesNotchCorners, forKey: "scalesNotchCorners") } }
    @Published var usesSimpleNotchClose: Bool { didSet { defaults.set(usesSimpleNotchClose, forKey: "usesSimpleNotchClose") } }
    @Published var showsMenuBarIcon: Bool { didSet { defaults.set(showsMenuBarIcon, forKey: "showsMenuBarIcon") } }
    @Published var autoUpdateCheckEnabled: Bool { didSet { defaults.set(autoUpdateCheckEnabled, forKey: "autoUpdateCheckEnabled") } }
    @Published var notchWidths: NotchWidthPreferences { didSet { notchWidths.save(to: defaults) } }
    #endif
    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        language = defaults.string(forKey: "language").flatMap(AppLanguage.init(rawValue:)) ?? .defaultLanguage
        appearance = AppAppearance(rawValue: defaults.string(forKey: "appearance") ?? "dark") ?? .dark
        accent = AccentTheme.stored(defaults.string(forKey: "accent") ?? AccentTheme.leaf.hex)
        let storedAppIcon = defaults.string(forKey: "appIcon")
        let resolvedAppIcon = storedAppIcon.flatMap(AppIconChoice.init(rawValue:)) ?? .defaultChoice
        appIcon = resolvedAppIcon
        if let storedAppIcon, storedAppIcon != resolvedAppIcon.rawValue {
            defaults.set(resolvedAppIcon.rawValue, forKey: "appIcon")
        }
        noteTypography = NoteTypography(defaults: defaults)
        hoverEnabled = defaults.object(forKey: "hoverEnabled") as? Bool ?? true
        let delay = defaults.integer(forKey: "collapseDelay")
        collapseDelay = [260, 500, 800].contains(delay) ? delay : 260
        animationsEnabled = defaults.object(forKey: "animationsEnabled") as? Bool ?? true
        completionRetention = defaults.string(forKey: "completionRetention")
            .flatMap(CompletionRetention.init(rawValue:)) ?? .quarter
        completionSoundEnabled = defaults.object(forKey: "completionSoundEnabled") as? Bool ?? true
        completionSound = defaults.string(forKey: "completionSound")
            .flatMap(CompletionSound.init(storageValue:)) ?? .defaultSound
        #if os(iOS)
        liveActivitiesEnabled = defaults.object(forKey: "liveActivitiesEnabled") as? Bool ?? true
        #endif
        #if os(macOS)
        hoverRevealEnabled = defaults.object(forKey: "hoverRevealEnabled") as? Bool ?? true
        let openDelay = defaults.object(forKey: "hoverOpenDelay") as? Double ?? 0.3
        hoverOpenDelay = (min(max(openDelay, 0), 1) * 10).rounded() / 10
        notchClosedHeightMode = defaults.string(forKey: "notchClosedHeightMode")
            .flatMap(NotchClosedHeightMode.init(rawValue:)) ?? .matchMenuBar
        notchTitlePosition = defaults.string(forKey: "notchTitlePosition")
            .flatMap(NotchTitlePosition.init(rawValue:)) ?? .right
        showsNotchSettings = defaults.object(forKey: "showsNotchSettings") as? Bool ?? true
        notchShadowEnabled = defaults.bool(forKey: "notchShadowEnabled")
        scalesNotchCorners = defaults.bool(forKey: "scalesNotchCorners")
        usesSimpleNotchClose = defaults.bool(forKey: "usesSimpleNotchClose")
        showsMenuBarIcon = defaults.object(forKey: "showsMenuBarIcon") as? Bool ?? true
        autoUpdateCheckEnabled = defaults.object(forKey: "autoUpdateCheckEnabled") as? Bool ?? true
        notchWidths = NotchWidthPreferences(defaults: defaults)
        #endif
    }
    func reset() {
        language = .defaultLanguage
        appearance = .dark; accent = .leaf; appIcon = .defaultChoice
        noteTypography = NoteTypography()
        hoverEnabled = true; collapseDelay = 260; animationsEnabled = true
        completionRetention = .quarter
        completionSoundEnabled = true
        completionSound = .defaultSound
        #if os(iOS)
        liveActivitiesEnabled = true
        #endif
        #if os(macOS)
        hoverRevealEnabled = true
        hoverOpenDelay = 0.3
        notchClosedHeightMode = .matchMenuBar
        notchTitlePosition = .right
        showsNotchSettings = true
        notchShadowEnabled = false
        scalesNotchCorners = false
        usesSimpleNotchClose = false
        showsMenuBarIcon = true
        autoUpdateCheckEnabled = true
        notchWidths = NotchWidthPreferences()
        #endif
    }
}

struct AppStyle: ViewModifier {
    @ObservedObject private var settings = AppSettings.shared
    @Environment(\.colorScheme) private var systemScheme
    @Environment(\.colorSchemeContrast) private var contrast
    func body(content: Content) -> some View {
        let scheme = settings.appearance.scheme ?? systemScheme
        let palette = settings.accent.palette(for: scheme, increasedContrast: contrast == .increased)
        // Tint colors control labels as well as fills, so it takes the readable ink rather than the
        // raw accent; filled controls pick their own foreground from the palette.
        return content.preferredColorScheme(settings.appearance.scheme)
            .environment(\.colorScheme, scheme)
            .environment(\.appLanguage, settings.language)
            .environment(\.locale, settings.language.locale)
            .environment(\.accentPalette, palette)
            .tint(palette.ink)
    }
}

import SwiftUI

enum AppAppearance: String, CaseIterable, Identifiable {
    case system, light, dark
    var id: String { rawValue }
    func title(in language: AppLanguage) -> String { language.text("appearance.\(rawValue)") }
    var scheme: ColorScheme? { switch self { case .system: nil; case .light: .light; case .dark: .dark } }
}

enum AccentTheme: String, CaseIterable, Identifiable {
    case leaf, blue, purple, rose, orange
    var id: String { rawValue }
    func title(in language: AppLanguage) -> String { language.text("accent.\(rawValue)") }
    var hex: String { switch self { case .leaf: "#BAE87D"; case .blue: "#73B7FF"; case .purple: "#BB9AFF"; case .rose: "#F797BA"; case .orange: "#FFBE75" } }
    var color: Color {
        let value = UInt32(hex.dropFirst(), radix: 16)!
        return Color(red: Double((value >> 16) & 255) / 255, green: Double((value >> 8) & 255) / 255, blue: Double(value & 255) / 255)
    }
}

#if os(macOS)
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
    @Published var hoverEnabled: Bool { didSet { defaults.set(hoverEnabled, forKey: "hoverEnabled") } }
    @Published var collapseDelay: Int { didSet { defaults.set(collapseDelay, forKey: "collapseDelay") } }
    @Published var animationsEnabled: Bool { didSet { defaults.set(animationsEnabled, forKey: "animationsEnabled") } }
    #if os(macOS)
    @Published var showsNotchSettings: Bool { didSet { defaults.set(showsNotchSettings, forKey: "showsNotchSettings") } }
    @Published var notchShadowEnabled: Bool { didSet { defaults.set(notchShadowEnabled, forKey: "notchShadowEnabled") } }
    @Published var scalesNotchCorners: Bool { didSet { defaults.set(scalesNotchCorners, forKey: "scalesNotchCorners") } }
    @Published var usesSimpleNotchClose: Bool { didSet { defaults.set(usesSimpleNotchClose, forKey: "usesSimpleNotchClose") } }
    @Published var notchWidths: NotchWidthPreferences { didSet { notchWidths.save(to: defaults) } }
    #endif
    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        language = defaults.string(forKey: "language").flatMap(AppLanguage.init(rawValue:)) ?? .defaultLanguage
        appearance = AppAppearance(rawValue: defaults.string(forKey: "appearance") ?? "dark") ?? .dark
        accent = AccentTheme(rawValue: defaults.string(forKey: "accent") ?? "leaf") ?? .leaf
        hoverEnabled = defaults.object(forKey: "hoverEnabled") as? Bool ?? true
        let delay = defaults.integer(forKey: "collapseDelay")
        collapseDelay = [260, 500, 800].contains(delay) ? delay : 260
        animationsEnabled = defaults.object(forKey: "animationsEnabled") as? Bool ?? true
        #if os(macOS)
        showsNotchSettings = defaults.object(forKey: "showsNotchSettings") as? Bool ?? true
        notchShadowEnabled = defaults.bool(forKey: "notchShadowEnabled")
        scalesNotchCorners = defaults.bool(forKey: "scalesNotchCorners")
        usesSimpleNotchClose = defaults.bool(forKey: "usesSimpleNotchClose")
        notchWidths = NotchWidthPreferences(defaults: defaults)
        #endif
    }
    func reset() {
        language = .defaultLanguage
        appearance = .dark; accent = .leaf
        hoverEnabled = true; collapseDelay = 260; animationsEnabled = true
        #if os(macOS)
        showsNotchSettings = true
        notchShadowEnabled = false
        scalesNotchCorners = false
        usesSimpleNotchClose = false
        notchWidths = NotchWidthPreferences()
        #endif
    }
}

struct AppStyle: ViewModifier {
    @ObservedObject private var settings = AppSettings.shared
    @Environment(\.colorScheme) private var systemScheme
    func body(content: Content) -> some View {
        content.preferredColorScheme(settings.appearance.scheme)
            .environment(\.colorScheme, settings.appearance.scheme ?? systemScheme)
            .environment(\.appLanguage, settings.language)
            .environment(\.locale, settings.language.locale)
            .tint(settings.accent.color)
    }
}

import SwiftUI

enum AppAppearance: String, CaseIterable, Identifiable {
    case system, light, dark
    var id: String { rawValue }
    var title: String { switch self { case .system: "跟随系统"; case .light: "浅色"; case .dark: "深色" } }
    var scheme: ColorScheme? { switch self { case .system: nil; case .light: .light; case .dark: .dark } }
}

enum AccentTheme: String, CaseIterable, Identifiable {
    case leaf, blue, purple, rose, orange
    var id: String { rawValue }
    var title: String { switch self { case .leaf: "叶绿"; case .blue: "海蓝"; case .purple: "鸢紫"; case .rose: "玫红"; case .orange: "暖橙" } }
    var hex: String { switch self { case .leaf: "#BAE87D"; case .blue: "#73B7FF"; case .purple: "#BB9AFF"; case .rose: "#F797BA"; case .orange: "#FFBE75" } }
    var color: Color {
        let value = UInt32(hex.dropFirst(), radix: 16)!
        return Color(red: Double((value >> 16) & 255) / 255, green: Double((value >> 8) & 255) / 255, blue: Double(value & 255) / 255)
    }
}

final class AppSettings: ObservableObject {
    static let shared = AppSettings()
    private let defaults: UserDefaults
    @Published var appearance: AppAppearance { didSet { defaults.set(appearance.rawValue, forKey: "appearance") } }
    @Published var accent: AccentTheme { didSet { defaults.set(accent.rawValue, forKey: "accent") } }
    @Published var hoverEnabled: Bool { didSet { defaults.set(hoverEnabled, forKey: "hoverEnabled") } }
    @Published var collapseDelay: Int { didSet { defaults.set(collapseDelay, forKey: "collapseDelay") } }
    @Published var animationsEnabled: Bool { didSet { defaults.set(animationsEnabled, forKey: "animationsEnabled") } }
    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        appearance = AppAppearance(rawValue: defaults.string(forKey: "appearance") ?? "dark") ?? .dark
        accent = AccentTheme(rawValue: defaults.string(forKey: "accent") ?? "leaf") ?? .leaf
        hoverEnabled = defaults.object(forKey: "hoverEnabled") as? Bool ?? true
        let delay = defaults.integer(forKey: "collapseDelay")
        collapseDelay = [260, 500, 800].contains(delay) ? delay : 260
        animationsEnabled = defaults.object(forKey: "animationsEnabled") as? Bool ?? true
    }
    func reset() {
        appearance = .dark; accent = .leaf
        hoverEnabled = true; collapseDelay = 260; animationsEnabled = true
    }
}

struct AppStyle: ViewModifier {
    @ObservedObject private var settings = AppSettings.shared
    @Environment(\.colorScheme) private var systemScheme
    func body(content: Content) -> some View {
        content.preferredColorScheme(settings.appearance.scheme)
            .environment(\.colorScheme, settings.appearance.scheme ?? systemScheme)
            .tint(settings.accent.color)
    }
}

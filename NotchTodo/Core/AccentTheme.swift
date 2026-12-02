import SwiftUI

/// The app accent color: one of the built-in presets, or any custom "#RRGGBB" value.
/// Stored and encoded as its hex string so custom colors survive relaunches and live activities.
struct AccentTheme: Hashable, Identifiable, Codable {
    let hex: String

    var id: String { hex }

    init(hex: String) {
        self.hex = hex
    }

    init?(rawValue: String) {
        guard let hex = Self.normalized(rawValue) else { return nil }
        self.hex = hex
    }

    var rawValue: String { hex }

    static let leaf = AccentTheme(hex: "#BAE87D")
    static let blue = AccentTheme(hex: "#73B7FF")
    static let purple = AccentTheme(hex: "#BB9AFF")
    static let rose = AccentTheme(hex: "#F797BA")
    static let orange = AccentTheme(hex: "#FFBE75")
    static let presets: [AccentTheme] = [.leaf, .blue, .purple, .rose, .orange]

    var isPreset: Bool { Self.presets.contains(self) }

    func title(in language: AppLanguage) -> String {
        guard let name = Self.presetNames[self] else { return language.text("accent.custom") }
        return language.text("accent.\(name)")
    }

    var color: Color {
        let value = UInt32(hex.dropFirst(), radix: 16) ?? 0
        return Color(
            red: Double((value >> 16) & 255) / 255,
            green: Double((value >> 8) & 255) / 255,
            blue: Double(value & 255) / 255
        )
    }

    /// Accepts "#RRGGBB", "RRGGBB", "#RGB" and "RGB" in any case; returns a canonical "#RRGGBB".
    static func normalized(_ raw: String) -> String? {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if text.hasPrefix("#") { text.removeFirst() }
        guard text.count == 3 || text.count == 6, text.allSatisfy(\.isHexDigit) else { return nil }
        if text.count == 3 { text = text.map { "\($0)\($0)" }.joined() }
        return "#" + text
    }

    /// Resolves a stored value, including preset names written by earlier versions.
    static func stored(_ raw: String) -> AccentTheme {
        if let legacy = legacyNames[raw.lowercased()] { return legacy }
        return AccentTheme(rawValue: raw) ?? .leaf
    }

    private static let presetNames: [AccentTheme: String] = [
        .leaf: "leaf", .blue: "blue", .purple: "purple", .rose: "rose", .orange: "orange",
    ]

    private static let legacyNames: [String: AccentTheme] = [
        "leaf": .leaf, "blue": .blue, "purple": .purple, "rose": .rose, "orange": .orange,
    ]

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        hex = Self.stored(try container.decode(String.self)).hex
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(hex)
    }
}

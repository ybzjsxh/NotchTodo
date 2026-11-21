import SwiftUI

enum AccentTheme: String, CaseIterable, Identifiable, Codable {
    case leaf, blue, purple, rose, orange
    var id: String { rawValue }
    func title(in language: AppLanguage) -> String { language.text("accent.\(rawValue)") }
    var hex: String { switch self { case .leaf: "#BAE87D"; case .blue: "#73B7FF"; case .purple: "#BB9AFF"; case .rose: "#F797BA"; case .orange: "#FFBE75" } }
    var color: Color {
        let value = UInt32(hex.dropFirst(), radix: 16)!
        return Color(red: Double((value >> 16) & 255) / 255, green: Double((value >> 8) & 255) / 255, blue: Double(value & 255) / 255)
    }
}

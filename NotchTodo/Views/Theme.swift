import SwiftUI
import CoreText

enum Theme {
    static var accent: Color { AppSettings.shared.accent.color }
    static var background: Color {
        #if os(macOS)
        Color(nsColor: .windowBackgroundColor)
        #else
        Color(uiColor: .systemBackground)
        #endif
    }
    static func background(for scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 0.055, green: 0.065, blue: 0.06) : Color(red: 0.97, green: 0.975, blue: 0.96)
    }
    static func surface(for scheme: ColorScheme) -> Color {
        scheme == .dark ? Color.white.opacity(0.045) : Color.black.opacity(0.045)
    }
}

extension NoteFont {
    func font(at size: CGFloat, matching fallback: CTFont) -> CTFont {
        let defaultFont = CTFontCreateCopyWithAttributes(fallback, size, nil, nil)
        guard let name = postScriptName else { return defaultFont }
        let selected = CTFontCreateWithName(name as CFString, size, nil)
        guard CTFontCopyPostScriptName(selected) as String == name else { return defaultFont }
        let traits = CTFontGetSymbolicTraits(fallback).intersection([.traitBold, .traitItalic])
        guard !traits.isEmpty else { return selected }
        return CTFontCreateCopyWithSymbolicTraits(selected, size, nil, traits, traits) ?? selected
    }
}

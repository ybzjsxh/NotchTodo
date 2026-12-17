import SwiftUI
import CoreText

enum Theme {
    /// The user's color, untouched. Solid shapes, swatches and tinted backgrounds keep it; text and
    /// symbols read `\.accentPalette` instead, so they stay legible in the light appearance.
    static var accent: Color { AppSettings.shared.accent.color }
    static var background: Color {
        #if os(macOS)
        Color(nsColor: .windowBackgroundColor)
        #else
        Color(uiColor: .systemBackground)
        #endif
    }
    static func background(for scheme: ColorScheme) -> Color {
        (scheme == .dark ? AccentSurface.dark : AccentSurface.light).color
    }
    static func surface(for scheme: ColorScheme) -> Color {
        scheme == .dark ? Color.white.opacity(0.045) : Color.black.opacity(0.045)
    }
    /// The macOS window close red, used by the editor's window-style close dot.
    static let closeDot = Color(red: 1.0, green: 0.37, blue: 0.34)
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

extension View {
    /// Menu-style pickers on iOS are backed by UIKit cells that resolve the tint only when
    /// they are created, so a live accent change leaves their value labels on the old color.
    /// Re-identifying the picker when the ink changes rebuilds the row in place.
    func refreshPickerTint(_ inkHex: String) -> some View {
        #if os(iOS)
        id(inkHex)
        #else
        self
        #endif
    }
}

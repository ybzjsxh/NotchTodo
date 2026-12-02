import Foundation
import SwiftUI

/// The accent color resolved for one appearance.
///
/// `fill` is the color the user picked, untouched, so swatches, solid shapes and tinted
/// backgrounds keep their identity. `ink` is the same hue at a lightness that clears the WCAG
/// contrast target against the current surface — that is what text, symbols and hairlines need.
/// `onFill` is the glyph color that stays readable on top of a solid `fill`.
struct AccentPalette {
    let fill: Color
    let ink: Color
    let onFill: Color
    /// Hex mirror of `ink`: the Markdown renderer styles itself in CSS.
    let inkHex: String
}

/// The two app backgrounds, in the same sRGB components `Theme.background(for:)` renders.
enum AccentSurface {
    static let light = RGB(0.97, 0.975, 0.96)
    static let dark = RGB(0.055, 0.065, 0.06)

    /// Light ink is measured against the darkest light surface the app actually puts text on, not
    /// the airy app background: the settings window uses the system window gray, and selected chips
    /// paint this accent over the background at 9–18% opacity. Measuring against the app background
    /// alone left those chips just under 4.5:1 (4.0–4.4).
    static let lightInkReference = RGB(hex: "#E8E8E6")
}

extension AccentTheme {
    /// - Parameter increasedContrast: the system's "increase contrast" setting raises the target
    ///   from WCAG AA (4.5:1) to AAA (7:1).
    func palette(for scheme: ColorScheme, increasedContrast: Bool = false) -> AccentPalette {
        AccentResolver.palette(theme: self, scheme: scheme, target: increasedContrast ? 7 : 4.5)
    }

    /// Glyph color for content drawn on top of this color used as a solid fill.
    var onFill: Color {
        let fill = RGB(hex: hex)
        return (fill.contrast(with: .white) >= fill.contrast(with: .black) ? RGB.white : RGB.black).color
    }
}

enum AccentResolver {
    private static let cache = PaletteCache()

    static func palette(theme: AccentTheme, scheme: ColorScheme, target: Double) -> AccentPalette {
        let key = "\(theme.hex)|\(scheme == .dark ? "dark" : "light")|\(target)"
        if let cached = cache.value(for: key) { return cached }

        let fill = RGB(hex: theme.hex)
        let ink = fill.adjusted(to: inkReference(for: fill, scheme: scheme), target: target)
        let onFill = fill.contrast(with: .white) >= fill.contrast(with: .black) ? RGB.white : RGB.black
        let palette = AccentPalette(fill: fill.color, ink: ink.color, onFill: onFill.color, inkHex: ink.hex)
        cache.store(palette, for: key)
        return palette
    }

    /// The darkest surface this color's text is drawn on: the light reference, or a selected chip
    /// that paints this same accent over the background at 18% — a mid gray tints its own chip far
    /// darker than the window gray, and ink measured for the window gray comes out too light there.
    static func inkReference(for fill: RGB, scheme: ColorScheme) -> RGB {
        guard scheme == .light else { return AccentSurface.dark }
        let chip = fill.blended(over: AccentSurface.light, alpha: 0.18)
        return chip.relativeLuminance < AccentSurface.lightInkReference.relativeLuminance ? chip : AccentSurface.lightInkReference
    }
}

/// Resolving a palette costs a binary search per color, and views ask for it on every body
/// evaluation, so the results are kept. Views only call this from the main actor, but the lock
/// keeps the cache honest if that ever changes.
private final class PaletteCache: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [String: AccentPalette] = [:]

    func value(for key: String) -> AccentPalette? {
        lock.lock()
        defer { lock.unlock() }
        return values[key]
    }

    func store(_ palette: AccentPalette, for key: String) {
        lock.lock()
        defer { lock.unlock() }
        values[key] = palette
    }
}

// MARK: - Color math

/// sRGB components in 0…1, plus the conversions the accent palette needs: WCAG relative
/// luminance, contrast ratio, and OKLCH lightness for hue-preserving adjustments.
struct RGB: Equatable {
    var red: Double
    var green: Double
    var blue: Double

    static let white = RGB(1, 1, 1)
    static let black = RGB(0, 0, 0)

    init(_ red: Double, _ green: Double, _ blue: Double) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    init(hex: String) {
        let digits = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
        let value = UInt32(digits, radix: 16) ?? 0
        self.init(Double((value >> 16) & 0xFF) / 255,
                  Double((value >> 8) & 0xFF) / 255,
                  Double(value & 0xFF) / 255)
    }

    var color: Color { Color(.sRGB, red: red, green: green, blue: blue) }

    var hex: String {
        let parts = [red, green, blue].map { Int((min(max($0, 0), 1) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", parts[0], parts[1], parts[2])
    }

    private static func decode(_ value: Double) -> Double {
        value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
    }

    private static func encode(_ value: Double) -> Double {
        value <= 0.0031308 ? value * 12.92 : 1.055 * pow(value, 1 / 2.4) - 0.055
    }

    private var linearComponents: (red: Double, green: Double, blue: Double) {
        (Self.decode(red), Self.decode(green), Self.decode(blue))
    }

    var relativeLuminance: Double {
        let (r, g, b) = linearComponents
        return 0.2126 * r + 0.7152 * g + 0.0722 * b
    }

    /// WCAG 2.x contrast ratio, 1…21.
    func contrast(with other: RGB) -> Double {
        let first = relativeLuminance
        let second = other.relativeLuminance
        return (max(first, second) + 0.05) / (min(first, second) + 0.05)
    }

    /// `self` drawn over `background` at `alpha`, the way SwiftUI composites `.opacity` in sRGB.
    func blended(over background: RGB, alpha: Double) -> RGB {
        RGB(red * alpha + background.red * (1 - alpha),
            green * alpha + background.green * (1 - alpha),
            blue * alpha + background.blue * (1 - alpha))
    }

    fileprivate var oklch: (lightness: Double, chroma: Double, hue: Double) {
        let (r, g, b) = linearComponents
        let l = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b)
        let m = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b)
        let s = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)
        let lightness = 0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s
        let a = 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s
        let bb = 0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s
        return (lightness, (a * a + bb * bb).squareRoot(), atan2(bb, a) * 180 / .pi)
    }

    /// Builds a color from OKLCH, shrinking chroma until it fits back inside sRGB.
    fileprivate init(lightness: Double, chroma: Double, hue: Double) {
        let radians = hue * .pi / 180
        var chroma = chroma
        var linear = Self.linear(lightness: lightness, chroma: chroma, radians: radians)
        while !Self.isInGamut(linear), chroma > 0.0005 {
            chroma *= 0.96
            linear = Self.linear(lightness: lightness, chroma: chroma, radians: radians)
        }
        self.init(Self.encode(min(max(linear.red, 0), 1)),
                  Self.encode(min(max(linear.green, 0), 1)),
                  Self.encode(min(max(linear.blue, 0), 1)))
    }

    private static func linear(lightness: Double, chroma: Double, radians: Double) -> (red: Double, green: Double, blue: Double) {
        let a = chroma * cos(radians)
        let b = chroma * sin(radians)
        let l = pow(lightness + 0.3963377774 * a + 0.2158037573 * b, 3)
        let m = pow(lightness - 0.1055613458 * a - 0.0638541728 * b, 3)
        let s = pow(lightness - 0.0894841775 * a - 1.2914855480 * b, 3)
        return (
             4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s,
            -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s,
            -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s
        )
    }

    private static func isInGamut(_ linear: (red: Double, green: Double, blue: Double)) -> Bool {
        [linear.red, linear.green, linear.blue].allSatisfy { $0 >= -0.0002 && $0 <= 1.0002 }
    }

    /// Keeps hue and chroma, moves only lightness, and returns the color closest to `self` that
    /// reaches `target` against `surface`. Dark surfaces lighten, light surfaces darken.
    ///
    /// Candidates are compared after rounding to 8-bit, because that is the color that ships:
    /// an unrounded 4.50:1 can land at 4.47:1 once its components hit the screen.
    func adjusted(to surface: RGB, target: Double) -> RGB {
        guard contrast(with: surface) < target else { return self }
        let base = oklch
        let darkening = surface.relativeLuminance > 0.5
        var low = darkening ? 0.0 : base.lightness
        var high = darkening ? base.lightness : 1.0
        var best = self
        // Chroma clipping makes the ratio only approximately monotonic in lightness, so settle
        // for the closest halving point instead of an exact root.
        for _ in 0..<24 {
            let mid = (low + high) / 2
            let candidate = RGB(lightness: mid, chroma: base.chroma, hue: base.hue).rounded
            if candidate.contrast(with: surface) >= target {
                best = candidate
                if darkening { low = mid } else { high = mid }
            } else if darkening {
                high = mid
            } else {
                low = mid
            }
        }
        guard best.contrast(with: surface) >= target else { return darkening ? .black : .white }
        return best
    }

    private var rounded: RGB { RGB(hex: hex) }
}

// MARK: - Environment

private struct AccentPaletteKey: EnvironmentKey {
    static let defaultValue = AccentTheme.leaf.palette(for: .light)
}

extension EnvironmentValues {
    var accentPalette: AccentPalette {
        get { self[AccentPaletteKey.self] }
        set { self[AccentPaletteKey.self] = newValue }
    }
}

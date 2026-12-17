import Foundation
import SwiftUI

struct AntigravityPalette: Equatable, Sendable {
    let canvasBackground: Color
    let chromeSurface: Color
    let elevatedSurface: Color
    let secondarySurface: Color
    let primaryText: Color
    let secondaryText: Color
    let outline: Color
    let accent: Color
    let tonalHighlight: Color
    let tonalHighlightText: Color
    let warningSurface: Color
    let errorAccent: Color
    let successAccent: Color
}

enum AntigravityTheme: Sendable {
    enum DarkHex {
        static let canvas = "#070709"
        static let chrome = "#070709"
        static let elevated = "#141416"
        static let secondary = "#1E1E22"
        static let onSurface = "#E3E3E3"
        static let onSurfaceVariant = "#C4C7C5"
        static let outline = "#8E918F"
        static let primary = "#A8C7FA"
        static let secondaryFixed = "#004A77"
        static let secondaryFixedText = "#C2E7FF"
        static let warningSurface = "#332B19"
        static let error = "#F2B8B5"
        static let success = "#6DD58C"
    }

    enum LightHex {
        static let canvas = "#FFFFFF"
        static let chrome = "#F8F9FC"
        static let elevated = "#E9EEF6"
        static let secondary = "#EFF2F7"
        static let onSurface = "#1F1F1F"
        static let onSurfaceVariant = "#444746"
        static let outline = "#747775"
        static let primary = "#0B57D0"
        static let secondaryFixed = "#C2E7FF"
        static let secondaryFixedText = "#001D35"
        static let warningSurface = "#FEF7E0"
        static let error = "#B3261E"
        static let success = "#146C2E"
    }

    enum BrandHex {
        static let blue = "#3186FF"
        static let red = "#FC413D"
        static let green = "#00B95C"
        static let yellow = "#FBBC04"
    }

    static let dark = AntigravityPalette(
        canvasBackground: Color(hex: DarkHex.canvas),
        chromeSurface: Color(hex: DarkHex.chrome),
        elevatedSurface: Color(hex: DarkHex.elevated),
        secondarySurface: Color(hex: DarkHex.secondary),
        primaryText: Color(hex: DarkHex.onSurface),
        secondaryText: Color(hex: DarkHex.onSurfaceVariant),
        outline: Color(hex: DarkHex.outline, opacity: 0.20),
        accent: Color(hex: DarkHex.primary),
        tonalHighlight: Color(hex: DarkHex.secondaryFixed),
        tonalHighlightText: Color(hex: DarkHex.secondaryFixedText),
        warningSurface: Color(hex: DarkHex.warningSurface),
        errorAccent: Color(hex: DarkHex.error),
        successAccent: Color(hex: DarkHex.success)
    )

    static let light = AntigravityPalette(
        canvasBackground: Color(hex: LightHex.canvas),
        chromeSurface: Color(hex: LightHex.chrome),
        elevatedSurface: Color(hex: LightHex.elevated),
        secondarySurface: Color(hex: LightHex.secondary),
        primaryText: Color(hex: LightHex.onSurface),
        secondaryText: Color(hex: LightHex.onSurfaceVariant),
        outline: Color(hex: LightHex.outline, opacity: 0.16),
        accent: Color(hex: LightHex.primary),
        tonalHighlight: Color(hex: LightHex.secondaryFixed),
        tonalHighlightText: Color(hex: LightHex.secondaryFixedText),
        warningSurface: Color(hex: LightHex.warningSurface),
        errorAccent: Color(hex: LightHex.error),
        successAccent: Color(hex: LightHex.success)
    )

    static func palette(for colorScheme: ColorScheme, webThemeColor: RGBAColor? = nil) -> AntigravityPalette {
        if let webThemeColor {
            return webThemeColor.isDark ? dark : light
        }
        return colorScheme == .dark ? dark : light
    }

    static func resolvedChromeColor(
        for colorScheme: ColorScheme,
        webThemeColor: RGBAColor?,
        underPageColor: RGBAColor? = nil
    ) -> Color {
        if let underPageColor, underPageColor.alpha >= 0.5 {
            return underPageColor.swiftUIColor
        }
        if webThemeColor?.isDark == true || (webThemeColor == nil && colorScheme == .dark) {
            return dark.chromeSurface
        }
        return webThemeColor?.swiftUIColor ?? light.chromeSurface
    }
}

extension Color {
    init(hex: String, opacity: Double = 1.0) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var value: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&value)
        let red = Double((value & 0xFF0000) >> 16) / 255.0
        let green = Double((value & 0x00FF00) >> 8) / 255.0
        let blue = Double(value & 0x0000FF) / 255.0
        self.init(.sRGB, red: red, green: green, blue: blue, opacity: opacity)
    }
}

extension RGBAColor {
    var swiftUIColor: Color {
        Color(.sRGB, red: red, green: green, blue: blue, opacity: alpha)
    }
}

extension AccountColorTag {
    func color(for colorScheme: ColorScheme) -> Color {
        Color(hex: colorScheme == .dark ? darkHex : lightHex)
    }
}

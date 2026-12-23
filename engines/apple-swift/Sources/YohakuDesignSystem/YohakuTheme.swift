import SwiftUI

/// Japanese Washi editorial design tokens mirroring `client/src/styles/index.css`.
public enum YohakuTheme {
    // Surfaces
    public static let washiCanvas = Color(hex: 0xF3F0E8)
    public static let washiDesk = Color(hex: 0xEAE5DA)
    public static let paperSurface = Color(hex: 0xFCFBF8)
    public static let stoneSurface = Color(hex: 0xECE7DC)

    // Inks
    public static let inkPrimary = Color(hex: 0x2B2825)
    public static let inkSecondary = Color(hex: 0x5E5750)
    public static let inkMuted = Color(hex: 0x847B71)

    // Accents
    public static let accentIndigo = Color(hex: 0x4A6274)
    public static let accentPersimmon = Color(hex: 0xB86B4B)
    public static let accentMatcha = Color(hex: 0x5E7559)
    public static let accentGold = Color(hex: 0xA98647)

    // Hairlines
    public static let hairline = inkPrimary.opacity(0.10)
    public static let hairlineStrong = inkPrimary.opacity(0.18)

    // Corner radii
    public static let radiusSmall: CGFloat = 6
    public static let radiusMedium: CGFloat = 10
    public static let radiusLarge: CGFloat = 14

    // Typography
    public static let uiFont = Font.system(size: 12, weight: .regular)
    public static let labelFont = Font.system(size: 11, weight: .medium)
    public static let captionFont = Font.system(size: 10.5, weight: .regular)
    public static let displayFont = Font.custom("Hiragino Mincho ProN", size: 17)
    public static let monoFont = Font.system(size: 11, weight: .medium, design: .monospaced)
}

public extension Color {
    init(hex: UInt32, alpha: Double = 1.0) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: alpha)
    }

    init(hexString: String, fallback: Color = YohakuTheme.stoneSurface) {
        let clean = hexString.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var value: UInt64 = 0
        guard Scanner(string: clean).scanHexInt64(&value) else {
            self = fallback
            return
        }
        switch clean.count {
        case 3:
            let r = ((value >> 8) & 0xF) * 17
            let g = ((value >> 4) & 0xF) * 17
            let b = (value & 0xF) * 17
            self.init(hex: UInt32((r << 16) | (g << 8) | b))
        case 6:
            self.init(hex: UInt32(value))
        case 8:
            let r = Double((value >> 24) & 0xFF) / 255.0
            let g = Double((value >> 16) & 0xFF) / 255.0
            let b = Double((value >> 8) & 0xFF) / 255.0
            let a = Double(value & 0xFF) / 255.0
            self.init(.sRGB, red: r, green: g, blue: b, opacity: a)
        default:
            self = fallback
        }
    }
}

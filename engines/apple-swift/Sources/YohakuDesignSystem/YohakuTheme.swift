import SwiftUI
import AppKit

/// Native Apple macOS 26/27 Liquid Glass & adaptive Light/Dark semantic design tokens.
/// Zero hardcoded cream/yellow chrome — adapts seamlessly to system appearance & accent color.
public enum YohakuTheme {
    // Adaptive surfaces
    public static let windowBackground = Color(nsColor: .windowBackgroundColor)
    public static let canvasDesk = Color(nsColor: .underPageBackgroundColor)
    public static let cardSurface = Color(nsColor: .controlBackgroundColor).opacity(0.68)
    public static let subtleSurface = Color(nsColor: .quaternaryLabelColor).opacity(0.14)
    public static let controlFill = Color(nsColor: .unemphasizedSelectedContentBackgroundColor).opacity(0.55)

    // Semantic labels (automatic Light / Dark vibrancy)
    public static let inkPrimary = Color.primary
    public static let inkSecondary = Color.secondary
    public static let inkMuted = Color(nsColor: .tertiaryLabelColor)

    // Accents
    public static let accent = Color.accentColor
    public static let hdrAccent = Color.orange
    public static let liveAccent = Color.pink
    public static let successAccent = Color.green
    public static let dangerAccent = Color.red

    // Hairlines
    public static let hairline = Color(nsColor: .separatorColor).opacity(0.55)
    public static let hairlineStrong = Color(nsColor: .separatorColor).opacity(0.9)

    // Corner radii aligned with macOS 26/27 HIG
    public static let radiusSmall: CGFloat = 7
    public static let radiusMedium: CGFloat = 11
    public static let radiusLarge: CGFloat = 15

    // Minimum comfortable macOS pointer hit target heights
    public static let controlHeightCompact: CGFloat = 26
    public static let controlHeightRegular: CGFloat = 28

    // Typography (native SF Pro / SF Mono optical sizing)
    public static let sectionTitleFont = Font.system(size: 11.5, weight: .semibold)
    public static let uiFont = Font.system(size: 12, weight: .regular)
    public static let labelFont = Font.system(size: 11, weight: .medium)
    public static let captionFont = Font.system(size: 10, weight: .regular)
    public static let monoFont = Font.system(size: 11, weight: .medium, design: .monospaced)

    // Legacy compatibility aliases mapped to neutral native Apple tokens
    public static let washiCanvas = windowBackground
    public static let washiDesk = canvasDesk
    public static let paperSurface = cardSurface
    public static let stoneSurface = subtleSurface
    public static let accentIndigo = accent
    public static let accentPersimmon = liveAccent
    public static let accentMatcha = successAccent
    public static let accentGold = hdrAccent
}

/// Instant pointer-down press feedback and full-bounds hit testing for custom buttons.
public struct StudioPressButtonStyle: ButtonStyle {
    public var cornerRadius: CGFloat
    public var hoverHighlight: Bool

    public init(cornerRadius: CGFloat = YohakuTheme.radiusSmall, hoverHighlight: Bool = true) {
        self.cornerRadius = cornerRadius
        self.hoverHighlight = hoverHighlight
    }

    public func makeBody(configuration: Configuration) -> some View {
        PressBody(configuration: configuration, cornerRadius: cornerRadius, hoverHighlight: hoverHighlight)
    }

    private struct PressBody: View {
        let configuration: Configuration
        let cornerRadius: CGFloat
        let hoverHighlight: Bool
        @State private var isHovered = false

        var body: some View {
            configuration.label
                .contentShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                .background(
                    Group {
                        if hoverHighlight && isHovered && !configuration.isPressed {
                            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                                .fill(Color.primary.opacity(0.05))
                        } else if configuration.isPressed {
                            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                                .fill(Color.primary.opacity(0.09))
                        }
                    }
                )
                .scaleEffect(configuration.isPressed ? 0.97 : 1.0)
                .animation(.easeOut(duration: 0.09), value: configuration.isPressed)
                .onHover { inside in isHovered = inside }
        }
    }
}

public extension View {
    /// Applies authentic Apple Liquid Glass on macOS 26/27, falling back cleanly to ultraThinMaterial on macOS 15.
    @ViewBuilder
    func yohakuGlass<S: Shape>(in shape: S, interactive: Bool = false) -> some View {
        if #available(macOS 26.0, *) {
            self.glassEffect(interactive ? .regular.interactive() : .regular, in: shape)
        } else {
            self
                .background(.ultraThinMaterial, in: shape)
                .overlay(
                    shape.stroke(Color.white.opacity(0.28), lineWidth: 0.75)
                )
                .shadow(color: .black.opacity(0.10), radius: 12, y: 4)
        }
    }

    @ViewBuilder
    func yohakuCardSurface(cornerRadius: CGFloat = YohakuTheme.radiusMedium) -> some View {
        self
            .background(YohakuTheme.cardSurface, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(YohakuTheme.hairline, lineWidth: 0.8)
            )
    }
}

public extension Color {
    init(hex: UInt32, alpha: Double = 1.0) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: alpha)
    }

    init(hexString: String, fallback: Color = Color.gray.opacity(0.35)) {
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

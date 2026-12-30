import SwiftUI

/// Neutral inspector surfaces keep colour judgments independent of the paper palette.
enum StudioTheme {
  static let selectionWidth: CGFloat = 2
  static let cardRadius: CGFloat = 12
  static let controlRadius: CGFloat = 8
  static func accent(_ scheme: ColorScheme) -> Color {
    scheme == .dark ? Color(hex: 0xa8c9c0) : Color(hex: 0x426862)
  }
  static func accentSoft(_ scheme: ColorScheme) -> Color {
    scheme == .dark ? Color(hex: 0xa8c9c0).opacity(0.16) : Color(hex: 0x426862).opacity(0.10)
  }
  static func cardFill(_ scheme: ColorScheme) -> Color {
    scheme == .dark ? Color.white.opacity(0.055) : Color(hex: 0xfafafa)
  }
  static func cardSubtle(_ scheme: ColorScheme) -> Color {
    scheme == .dark ? Color.white.opacity(0.035) : Color(hex: 0xf0f1f2)
  }
  static func chipFill(_ scheme: ColorScheme) -> Color {
    scheme == .dark ? Color.white.opacity(0.07) : Color(hex: 0xffffff)
  }
  static func hairline(_ scheme: ColorScheme) -> Color {
    scheme == .dark ? Color.white.opacity(0.11) : Color(hex: 0x72767c).opacity(0.18)
  }
  static func divider(_ scheme: ColorScheme) -> Color {
    scheme == .dark ? Color.white.opacity(0.09) : Color(hex: 0x72767c).opacity(0.14)
  }
  static func hdrGold(_ scheme: ColorScheme) -> Color {
    scheme == .dark ? Color(hex: 0xf2c96b) : Color(hex: 0xb5822a)
  }
  static func livePersimmon(_ scheme: ColorScheme) -> Color {
    scheme == .dark ? Color(hex: 0xf08a64) : Color(hex: 0xc25432)
  }
  static func matchaOk(_ scheme: ColorScheme) -> Color {
    scheme == .dark ? Color(hex: 0x85c5a3) : Color(hex: 0x3e6e54)
  }
}

/// Common inspector group surface and spacing.
struct StudioCard<Content: View>: View {
  @Environment(\.colorScheme) private var scheme
  var padding: CGFloat = 12
  var subtle: Bool = false
  @ViewBuilder var content: () -> Content
  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      content()
    }
    .padding(padding)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(
      subtle ? StudioTheme.cardSubtle(scheme) : StudioTheme.cardFill(scheme),
      in: .rect(cornerRadius: StudioTheme.cardRadius)
    )
    .overlay(
      RoundedRectangle(cornerRadius: StudioTheme.cardRadius)
        .strokeBorder(StudioTheme.hairline(scheme), lineWidth: 1)
    )
  }
}

/// Consistent section heading with optional count badge and trailing action.
struct StudioSectionHeader<Trailing: View>: View {
  let title: String
  var badge: String? = nil
  @ViewBuilder var trailing: () -> Trailing
  init(_ title: String, badge: String? = nil, @ViewBuilder trailing: @escaping () -> Trailing) {
    self.title = title
    self.badge = badge
    self.trailing = trailing
  }
  var body: some View {
    HStack(spacing: 6) {
      Text(title)
        .font(.body.weight(.semibold))
        .foregroundStyle(.primary)
      if let badge, !badge.isEmpty {
        Text(badge)
          .font(.caption.monospacedDigit())
          .foregroundStyle(.secondary)
      }
      Spacer(minLength: 4)
      trailing()
    }
  }
}

extension StudioSectionHeader where Trailing == EmptyView {
  init(_ title: String, badge: String? = nil) {
    self.title = title
    self.badge = badge
    self.trailing = { EmptyView() }
  }
}

struct StudioChip: View {
  @Environment(\.colorScheme) private var scheme
  let title: String
  let active: Bool
  var compact = false
  let action: () -> Void
  var body: some View {
    Button(action: action) {
      Text(title)
        .font(compact ? .caption : .callout)
        .foregroundStyle(active ? StudioTheme.accent(scheme) : .primary)
        .lineLimit(1)
        .padding(.horizontal, compact ? 8 : 10)
        .frame(minHeight: compact ? 25 : 29)
        .background(
          active ? StudioTheme.accentSoft(scheme) : StudioTheme.chipFill(scheme),
          in: .rect(cornerRadius: StudioTheme.controlRadius)
        )
        .choiceBorder(active)
    }
    .buttonStyle(.plain)
    .accessibilityAddTraits(active ? .isSelected : [])
  }
}

struct StudioOptionCard<Leading: View>: View {
  @Environment(\.colorScheme) private var scheme
  let title: String
  var subtitle: String? = nil
  var badge: String? = nil
  let active: Bool
  var compact: Bool = false
  @ViewBuilder var leading: () -> Leading
  let action: () -> Void
  @State private var hovered = false

  var body: some View {
    Button(action: action) {
      HStack(spacing: compact ? 8 : 10) {
        leading()
        VStack(alignment: .leading, spacing: subtitle == nil ? 0 : 2) {
          HStack(spacing: 5) {
            Text(title)
              .font((compact ? Font.caption : Font.callout).weight(active ? .semibold : .medium))
              .foregroundStyle(active ? StudioTheme.accent(scheme) : .primary)
              .lineLimit(1)
            if let badge, !badge.isEmpty {
              Text(badge)
                .font(.system(size: 9.5, weight: .medium))
                .foregroundStyle(StudioTheme.accent(scheme))
                .padding(.horizontal, 5)
                .padding(.vertical, 1.5)
                .background(StudioTheme.accentSoft(scheme), in: .capsule)
            }
          }
          if let subtitle, !subtitle.isEmpty {
            Text(subtitle)
              .font(.caption2)
              .foregroundStyle(.secondary)
              .lineLimit(2)
              .fixedSize(horizontal: false, vertical: true)
          }
        }
        Spacer(minLength: 2)
      }
      .padding(.horizontal, compact ? 9 : 11)
      .padding(.vertical, compact ? 7.5 : 9)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(
        active
          ? StudioTheme.accentSoft(scheme)
          : hovered ? StudioTheme.cardSubtle(scheme) : StudioTheme.cardFill(scheme),
        in: .rect(cornerRadius: StudioTheme.controlRadius)
      )
      .choiceBorder(active)
    }
    .buttonStyle(.plain)
    .onHover { hovered = $0 }
  }
}

/// Clean unitized slider with tabular readout, single-undo continuous drag, and optional reset action.
struct StudioSlider: View {
  @Environment(Session.self) private var session: Session?
  let label: String
  @Binding var value: Double
  let range: ClosedRange<Double>
  var reset: Double? = nil
  var format: (Double) -> String = { String(format: "%.0f%%", $0 * 100) }
  var editing: ((Bool) -> Void)? = nil
  @State private var tracking: Double?

  var body: some View {
    let displayed = tracking ?? value
    VStack(alignment: .leading, spacing: 4) {
      HStack(spacing: 6) {
        Text(label).font(.callout).foregroundStyle(.primary)
        Spacer()
        Text(format(displayed))
          .font(.callout.monospacedDigit())
          .foregroundStyle(.primary)
        if let reset {
          Button {
            value = min(range.upperBound, max(range.lowerBound, reset))
          } label: {
            Image(systemName: "arrow.counterclockwise")
              .font(.system(size: 10, weight: .medium))
              .foregroundStyle(.secondary)
          }
          .buttonStyle(.plain)
          .disabled(abs(displayed - reset) <= 0.002)
          .accessibilityLabel("还原" + label)
          .help("恢复默认")
        }
      }
      Slider(
        value: Binding(
          get: { tracking ?? value },
          set: { v in
            if tracking != nil { tracking = v }
            value = v
          }),
        in: range,
        onEditingChanged: { isEditing in
          if isEditing {
            tracking = value
            session?.begin()
          } else {
            session?.end()
            tracking = nil
          }
          editing?(isEditing)
        }
      )
      .controlSize(.small)
      .accessibilityLabel(label)
      .accessibilityValue(format(displayed))
    }
    .onDisappear {
      if tracking != nil {
        session?.end()
        tracking = nil
      }
    }
  }
}

/// Collapsible inspector accordion card with icon, title, live status summary, and hairline styling.
struct StudioAccordion<Content: View>: View {
  @Environment(\.colorScheme) private var scheme
  let title: String
  var symbol: String? = nil
  var summary: String? = nil
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var expanded: Bool
  @ViewBuilder var content: () -> Content

  init(
    _ title: String, symbol: String? = nil, summary: String? = nil, expanded: Bool = false,
    @ViewBuilder content: @escaping () -> Content
  ) {
    self.title = title
    self.symbol = symbol
    self.summary = summary
    self._expanded = State(initialValue: expanded)
    self.content = content
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      Button {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.16)) { expanded.toggle() }
      } label: {
        HStack(spacing: 7) {
          if let symbol {
            Image(systemName: symbol)
              .font(.callout.weight(.medium))
              .foregroundStyle(StudioTheme.accent(scheme))
              .frame(width: 16)
          }
          Text(title)
            .lineLimit(1).layoutPriority(1)
            .font(.callout.weight(.semibold))
            .foregroundStyle(.primary)
          Spacer(minLength: 4)
          if let summary, !summary.isEmpty {
            Text(summary)
              .help(summary)
              .font(.caption)
              .foregroundStyle(.secondary)
              .lineLimit(1)
          }
          Image(systemName: "chevron.right")
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(.tertiary)
            .rotationEffect(.degrees(expanded ? 90 : 0))
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 9.5)
        .contentShape(.rect)
      }
      .buttonStyle(.plain)

      if expanded {
        Divider().overlay(StudioTheme.divider(scheme))
        VStack(alignment: .leading, spacing: 10) {
          content()
        }
        .padding(11)
      }
    }
    .background(StudioTheme.cardFill(scheme), in: .rect(cornerRadius: StudioTheme.cardRadius))
    .overlay(
      RoundedRectangle(cornerRadius: StudioTheme.cardRadius)
        .strokeBorder(StudioTheme.hairline(scheme), lineWidth: 1)
    )
  }
}

/// Native SwiftUI wrapping FlowLayout for multi-select chips (PhotoInfo fields, filter pills, etc.).
struct FlowLayout: Layout {
  var spacing: CGFloat = 6
  var rowSpacing: CGFloat = 6

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    let maxW = proposal.width ?? .infinity
    var x: CGFloat = 0
    var y: CGFloat = 0
    var rowH: CGFloat = 0
    for view in subviews {
      let sz = view.sizeThatFits(.unspecified)
      if x > 0 && x + sz.width > maxW {
        x = 0
        y += rowH + rowSpacing
        rowH = 0
      }
      x += sz.width + spacing
      rowH = max(rowH, sz.height)
    }
    return CGSize(width: proposal.width ?? x, height: y + rowH)
  }

  func placeSubviews(
    in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
  ) {
    var x = bounds.minX
    var y = bounds.minY
    var rowH: CGFloat = 0
    for view in subviews {
      let sz = view.sizeThatFits(.unspecified)
      if x > bounds.minX && x + sz.width > bounds.maxX + 0.5 {
        x = bounds.minX
        y += rowH + rowSpacing
        rowH = 0
      }
      view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(sz))
      x += sz.width + spacing
      rowH = max(rowH, sz.height)
    }
  }
}

extension Color {
  var hex: Int {
    guard let rgb = NSColor(self).usingColorSpace(.sRGB) else { return 0x2b2825 }
    let r = max(0, min(255, Int((rgb.redComponent * 255).rounded())))
    let g = max(0, min(255, Int((rgb.greenComponent * 255).rounded())))
    let b = max(0, min(255, Int((rgb.blueComponent * 255).rounded())))
    return (r << 16) | (g << 8) | b
  }
}

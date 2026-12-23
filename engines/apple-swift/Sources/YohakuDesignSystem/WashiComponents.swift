import SwiftUI

public struct WashiSectionCard<Content: View>: View {
    public let title: String
    public var subtitle: String?
    @ViewBuilder public let content: () -> Content

    public init(
        _ title: String,
        subtitle: String? = nil,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.title = title
        self.subtitle = subtitle
        self.content = content
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(title)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(YohakuTheme.inkPrimary)
                Spacer()
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.system(size: 10))
                        .foregroundStyle(YohakuTheme.inkMuted)
                }
            }
            content()
        }
        .padding(12)
        .background(YohakuTheme.paperSurface)
        .clipShape(RoundedRectangle(cornerRadius: YohakuTheme.radiusMedium, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: YohakuTheme.radiusMedium, style: .continuous)
                .stroke(YohakuTheme.hairline, lineWidth: 1)
        )
    }
}

public struct WashiSliderRow: View {
    public let label: String
    @Binding public var value: Double
    public let range: ClosedRange<Double>
    public var step: Double?
    public var valueText: (Double) -> String
    public var onCommit: (() -> Void)?

    public init(
        _ label: String,
        value: Binding<Double>,
        in range: ClosedRange<Double>,
        step: Double? = nil,
        valueText: @escaping (Double) -> String = { String(format: "%.2f", $0) },
        onCommit: (() -> Void)? = nil
    ) {
        self.label = label
        self._value = value
        self.range = range
        self.step = step
        self.valueText = valueText
        self.onCommit = onCommit
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(label)
                    .font(.system(size: 11))
                    .foregroundStyle(YohakuTheme.inkSecondary)
                Spacer()
                Text(valueText(value))
                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(YohakuTheme.inkPrimary)
            }
            Group {
                if let step {
                    Slider(value: $value, in: range, step: step, onEditingChanged: { editing in
                        if !editing { onCommit?() }
                    })
                } else {
                    Slider(value: $value, in: range, onEditingChanged: { editing in
                        if !editing { onCommit?() }
                    })
                }
            }
            .tint(YohakuTheme.accentIndigo)
            .controlSize(.small)
        }
    }
}

public struct WashiSegmentedOption<ID: Hashable & Sendable>: Identifiable, Sendable {
    public let id: ID
    public let label: String

    public init(id: ID, label: String) {
        self.id = id
        self.label = label
    }
}

public struct WashiSegmentedControl<ID: Hashable & Sendable>: View {
    public let options: [WashiSegmentedOption<ID>]
    @Binding public var selection: ID

    public init(options: [WashiSegmentedOption<ID>], selection: Binding<ID>) {
        self.options = options
        self._selection = selection
    }

    public var body: some View {
        HStack(spacing: 3) {
            ForEach(options) { opt in
                let isSelected = opt.id == selection
                Button {
                    withAnimation(.easeOut(duration: 0.16)) {
                        selection = opt.id
                    }
                } label: {
                    Text(opt.label)
                        .font(.system(size: 11, weight: isSelected ? .semibold : .regular))
                        .foregroundStyle(isSelected ? YohakuTheme.inkPrimary : YohakuTheme.inkSecondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5)
                        .background(
                            Group {
                                if isSelected {
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .fill(YohakuTheme.paperSurface)
                                        .shadow(color: YohakuTheme.inkPrimary.opacity(0.08), radius: 2, y: 1)
                                }
                            }
                        )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(YohakuTheme.stoneSurface)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(YohakuTheme.hairline, lineWidth: 1)
        )
    }
}

public struct WashiColorSwatchItem: Identifiable, Sendable {
    public let id: String
    public let name: String
    public let hex: String

    public init(id: String, name: String, hex: String) {
        self.id = id
        self.name = name
        self.hex = hex
    }
}

public struct WashiColorSwatchRow: View {
    public let items: [WashiColorSwatchItem]
    public let selectedHex: String
    public let onSelect: (String) -> Void

    public init(items: [WashiColorSwatchItem], selectedHex: String, onSelect: @escaping (String) -> Void) {
        self.items = items
        self.selectedHex = selectedHex
        self.onSelect = onSelect
    }

    public var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 24), spacing: 6)], spacing: 6) {
            ForEach(items) { item in
                let isSelected = item.hex.lowercased() == selectedHex.lowercased()
                Button {
                    onSelect(item.hex)
                } label: {
                    Circle()
                        .fill(Color(hexString: item.hex))
                        .frame(width: 22, height: 22)
                        .overlay(
                            Circle()
                                .stroke(isSelected ? YohakuTheme.accentIndigo : YohakuTheme.hairlineStrong, lineWidth: isSelected ? 2 : 1)
                        )
                        .padding(1)
                }
                .buttonStyle(.plain)
                .help(item.name)
            }
        }
    }
}

public struct WashiPillBadge: View {
    public let text: String
    public var tint: Color = YohakuTheme.accentIndigo

    public init(_ text: String, tint: Color = YohakuTheme.accentIndigo) {
        self.text = text
        self.tint = tint
    }

    public var body: some View {
        Text(text)
            .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
            .foregroundStyle(tint)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(tint.opacity(0.12))
            .clipShape(Capsule())
    }
}

public struct WashiIconButton: View {
    public let systemName: String
    public let helpText: String
    public var isActive: Bool = false
    public let action: () -> Void

    public init(
        systemName: String,
        helpText: String,
        isActive: Bool = false,
        action: @escaping () -> Void
    ) {
        self.systemName = systemName
        self.helpText = helpText
        self.isActive = isActive
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(isActive ? YohakuTheme.paperSurface : YohakuTheme.inkPrimary)
                .frame(width: 28, height: 28)
                .background(isActive ? YohakuTheme.accentIndigo : YohakuTheme.paperSurface.opacity(0.85))
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .stroke(isActive ? YohakuTheme.accentIndigo : YohakuTheme.hairlineStrong, lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
        .help(helpText)
    }
}

#Preview("Washi Components") {
    @Previewable @State var sliderVal = 0.42
    @Previewable @State var tab = "layout"
    @Previewable @State var colorHex = "#F3F0E8"

    VStack(spacing: 12) {
        WashiSegmentedControl(
            options: [
                .init(id: "layout", label: "排版"),
                .init(id: "material", label: "材质"),
                .init(id: "tone", label: "调色"),
                .init(id: "slice", label: "切分"),
            ],
            selection: $tab
        )
        WashiSectionCard("和纸画布", subtitle: "Washi") {
            WashiSliderRow("柔和度", value: $sliderVal, in: 0...1)
            WashiColorSwatchRow(
                items: [
                    .init(id: "1", name: "和纸白", hex: "#F3F0E8"),
                    .init(id: "2", name: "素麻", hex: "#EAE5DA"),
                    .init(id: "3", name: "灰青", hex: "#4A6274"),
                    .init(id: "4", name: "柿红", hex: "#B86B4B"),
                    .init(id: "5", name: "抹茶", hex: "#5E7559"),
                ],
                selectedHex: colorHex,
                onSelect: { colorHex = $0 }
            )
            HStack {
                WashiPillBadge("HDR", tint: YohakuTheme.accentGold)
                WashiPillBadge("LIVE", tint: YohakuTheme.accentPersimmon)
                Spacer()
                WashiIconButton(systemName: "hand.draw", helpText: "平移画布", isActive: true) {}
            }
        }
    }
    .padding(16)
    .frame(width: 300)
    .background(YohakuTheme.washiCanvas)
}

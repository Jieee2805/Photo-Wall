import SwiftUI

public typealias WashiSectionCard = StudioSectionCard
public typealias WashiSliderRow = StudioSliderRow
public typealias WashiSegmentedOption = StudioSegmentedOption
public typealias WashiSegmentedControl = StudioSegmentedControl
public typealias WashiColorSwatchItem = StudioColorSwatchItem
public typealias WashiColorSwatchRow = StudioColorSwatchRow
public typealias WashiPillBadge = StudioPillBadge
public typealias WashiIconButton = StudioIconButton

public struct StudioSectionCard<Content: View>: View {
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
        VStack(alignment: .leading, spacing: 9) {
            if !title.isEmpty || (subtitle != nil && !(subtitle!.isEmpty)) {
                HStack(alignment: .firstTextBaseline) {
                    Text(title)
                        .font(YohakuTheme.sectionTitleFont)
                        .foregroundStyle(.primary)
                    Spacer()
                    if let subtitle, !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                    }
                }
            }
            content()
        }
        .padding(11)
        .yohakuCardSurface()
    }
}

public struct StudioAccordion<Content: View>: View {
    public let title: String
    public var badge: String?
    @State private var isExpanded: Bool
    @ViewBuilder public let content: () -> Content

    public init(
        _ title: String,
        badge: String? = nil,
        initiallyExpanded: Bool = false,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.title = title
        self.badge = badge
        self._isExpanded = State(initialValue: initiallyExpanded)
        self.content = content
    }

    public var body: some View {
        DisclosureGroup(isExpanded: $isExpanded) {
            VStack(alignment: .leading, spacing: 8) {
                content()
            }
            .padding(.top, 8)
        } label: {
            HStack {
                Text(title)
                    .font(YohakuTheme.sectionTitleFont)
                    .foregroundStyle(.primary)
                Spacer()
                if let badge, !badge.isEmpty {
                    Text(badge)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 22, alignment: .leading)
            .contentShape(Rectangle())
        }
        .padding(11)
        .yohakuCardSurface()
    }
}

public struct StudioSliderRow: View {
    public let label: String
    @Binding public var value: Double
    public let range: ClosedRange<Double>
    public var step: Double?
    public var valueText: (Double) -> String
    public var onEditingChange: ((Bool) -> Void)?
    public var onCommit: (() -> Void)?

    public init(
        _ label: String,
        value: Binding<Double>,
        in range: ClosedRange<Double>,
        step: Double? = nil,
        valueText: @escaping (Double) -> String = { String(format: "%.2f", $0) },
        onEditingChange: ((Bool) -> Void)? = nil,
        onCommit: (() -> Void)? = nil
    ) {
        self.label = label
        self._value = value
        self.range = range
        self.step = step
        self.valueText = valueText
        self.onEditingChange = onEditingChange
        self.onCommit = onCommit
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(label)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer()
                Text(valueText(value))
                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(.primary)
                    .frame(minWidth: 44, alignment: .trailing)
            }
            Group {
                if let step {
                    Slider(value: $value, in: range, step: step, onEditingChanged: { editing in
                        onEditingChange?(editing)
                        if !editing { onCommit?() }
                    })
                } else {
                    Slider(value: $value, in: range, onEditingChanged: { editing in
                        onEditingChange?(editing)
                        if !editing { onCommit?() }
                    })
                }
            }
            .controlSize(.small)
        }
    }
}

public struct StudioSwitchRow: View {
    public let label: String
    public var note: String?
    @Binding public var isOn: Bool

    public init(_ label: String, note: String? = nil, isOn: Binding<Bool>) {
        self.label = label
        self.note = note
        self._isOn = isOn
    }

    public var body: some View {
        HStack(alignment: .center, spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text(label)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.primary)
                if let note, !note.isEmpty {
                    Text(note)
                        .font(.system(size: 9.5))
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 4)
            Toggle("", isOn: $isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.mini)
        }
    }
}

public struct StudioSegmentedOption<ID: Hashable & Sendable>: Identifiable, Sendable {
    public let id: ID
    public let label: String

    public init(id: ID, label: String) {
        self.id = id
        self.label = label
    }
}

public struct StudioSegmentedControl<ID: Hashable & Sendable>: View {
    public let options: [StudioSegmentedOption<ID>]
    @Binding public var selection: ID

    public init(options: [StudioSegmentedOption<ID>], selection: Binding<ID>) {
        self.options = options
        self._selection = selection
    }

    public var body: some View {
        HStack(spacing: 2) {
            ForEach(options) { opt in
                let isSelected = opt.id == selection
                Button {
                    withAnimation(.spring(duration: 0.22, bounce: 0)) {
                        selection = opt.id
                    }
                } label: {
                    Text(opt.label)
                        .font(.system(size: 11.5, weight: isSelected ? .semibold : .regular))
                        .foregroundStyle(isSelected ? .primary : .secondary)
                        .frame(maxWidth: .infinity, minHeight: YohakuTheme.controlHeightCompact)
                        .background(
                            Group {
                                if isSelected {
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .fill(Color(nsColor: .controlBackgroundColor))
                                        .shadow(color: .black.opacity(0.08), radius: 2, y: 1)
                                }
                            }
                        )
                        .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
                .buttonStyle(StudioPressButtonStyle(cornerRadius: 6, hoverHighlight: !isSelected))
            }
        }
        .padding(2.5)
        .background(YohakuTheme.subtleSurface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(YohakuTheme.hairline, lineWidth: 0.6)
        )
    }
}

public struct StudioChipButton: View {
    public let title: String
    public var isSelected: Bool
    public let action: () -> Void

    public init(_ title: String, isSelected: Bool, action: @escaping () -> Void) {
        self.title = title
        self.isSelected = isSelected
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11, weight: isSelected ? .semibold : .regular))
                .foregroundStyle(isSelected ? .white : .primary)
                .frame(maxWidth: .infinity, minHeight: YohakuTheme.controlHeightCompact)
                .padding(.horizontal, 6)
                .background(
                    isSelected ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(YohakuTheme.subtleSurface),
                    in: RoundedRectangle(cornerRadius: YohakuTheme.radiusSmall, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: YohakuTheme.radiusSmall, style: .continuous)
                        .stroke(isSelected ? Color.accentColor.opacity(0.6) : YohakuTheme.hairline, lineWidth: 0.7)
                )
                .contentShape(RoundedRectangle(cornerRadius: YohakuTheme.radiusSmall, style: .continuous))
        }
        .buttonStyle(StudioPressButtonStyle(cornerRadius: YohakuTheme.radiusSmall, hoverHighlight: !isSelected))
    }
}

public struct StudioThumbnailTile<Preview: View>: View {
    public let title: String
    public var subtitle: String?
    public var isSelected: Bool
    public var showCheckmark: Bool
    public let action: () -> Void
    @ViewBuilder public let preview: () -> Preview

    public init(
        title: String,
        subtitle: String? = nil,
        isSelected: Bool,
        showCheckmark: Bool = true,
        action: @escaping () -> Void,
        @ViewBuilder preview: @escaping () -> Preview
    ) {
        self.title = title
        self.subtitle = subtitle
        self.isSelected = isSelected
        self.showCheckmark = showCheckmark
        self.action = action
        self.preview = preview
    }

    public var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                ZStack(alignment: .topTrailing) {
                    preview()
                        .frame(maxWidth: .infinity)
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    if isSelected && showCheckmark {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 13))
                            .foregroundStyle(.white, Color.accentColor)
                            .padding(3)
                    }
                }
                VStack(spacing: 0.5) {
                    Text(title)
                        .font(.system(size: 10, weight: isSelected ? .semibold : .medium))
                        .foregroundStyle(isSelected ? Color.accentColor : .primary)
                        .lineLimit(1)
                    if let subtitle, !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.system(size: 8.5))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
            }
            .padding(4)
            .background(
                isSelected ? Color.accentColor.opacity(0.10) : YohakuTheme.subtleSurface.opacity(0.65),
                in: RoundedRectangle(cornerRadius: 8.5, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                    .stroke(isSelected ? Color.accentColor : YohakuTheme.hairline, lineWidth: isSelected ? 1.5 : 0.7)
            )
            .contentShape(RoundedRectangle(cornerRadius: 8.5, style: .continuous))
        }
        .buttonStyle(StudioPressButtonStyle(cornerRadius: 8.5, hoverHighlight: !isSelected))
    }
}

public struct StudioColorSwatchItem: Identifiable, Sendable {
    public let id: String
    public let name: String
    public let hex: String

    public init(id: String, name: String, hex: String) {
        self.id = id
        self.name = name
        self.hex = hex
    }
}

public struct StudioColorSwatchRow: View {
    public let items: [StudioColorSwatchItem]
    public let selectedHex: String
    public let onSelect: (String) -> Void

    public init(items: [StudioColorSwatchItem], selectedHex: String, onSelect: @escaping (String) -> Void) {
        self.items = items
        self.selectedHex = selectedHex
        self.onSelect = onSelect
    }

    public var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 22), spacing: 6)], spacing: 6) {
            ForEach(items) { item in
                let isSelected = item.hex.lowercased() == selectedHex.lowercased()
                Button {
                    onSelect(item.hex)
                } label: {
                    Circle()
                        .fill(Color(hexString: item.hex))
                        .frame(width: 20, height: 20)
                        .overlay(
                            Circle()
                                .stroke(isSelected ? Color.accentColor : YohakuTheme.hairlineStrong, lineWidth: isSelected ? 2 : 0.8)
                        )
                        .padding(2)
                        .contentShape(Circle())
                }
                .buttonStyle(StudioPressButtonStyle(cornerRadius: 12, hoverHighlight: false))
                .help(item.name)
            }
        }
    }
}

public struct StudioPillBadge: View {
    public let text: String
    public var tint: Color = .accentColor

    public init(_ text: String, tint: Color = .accentColor) {
        self.text = text
        self.tint = tint
    }

    public var body: some View {
        Text(text)
            .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
            .foregroundStyle(tint)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(tint.opacity(0.14), in: Capsule())
    }
}

public struct StudioIconButton: View {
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
                .foregroundStyle(isActive ? .white : .primary)
                .frame(width: 28, height: 26)
                .background(
                    isActive ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(Color.clear),
                    in: RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                )
                .contentShape(RoundedRectangle(cornerRadius: 6.5, style: .continuous))
        }
        .buttonStyle(StudioPressButtonStyle(cornerRadius: 6.5, hoverHighlight: !isActive))
        .help(helpText)
    }
}

#Preview("Liquid Glass Design System") {
    @Previewable @State var sliderVal = 0.42
    @Previewable @State var tab = "layout"
    @Previewable @State var isOn = true

    VStack(spacing: 12) {
        StudioSegmentedControl(
            options: [
                .init(id: "layout", label: "排版"),
                .init(id: "material", label: "装裱"),
                .init(id: "tone", label: "调色"),
                .init(id: "slice", label: "切分"),
            ],
            selection: $tab
        )
        StudioSectionCard("原生 Liquid Glass", subtitle: "macOS 26/27") {
            StudioSliderRow("曝光补偿", value: $sliderVal, in: -1...1)
            StudioSwitchRow("硬件原生 XDR HDR", isOn: $isOn)
            HStack {
                StudioPillBadge("HDR", tint: YohakuTheme.hdrAccent)
                StudioPillBadge("LIVE", tint: YohakuTheme.liveAccent)
                Spacer()
                StudioIconButton(systemName: "hand.draw", helpText: "浏览", isActive: true) {}
            }
        }
        HStack(spacing: 8) {
            StudioPillBadge("METAL EDR", tint: .orange)
            Text("悬浮胶囊").font(.caption)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .yohakuGlass(in: Capsule(), interactive: true)
    }
    .padding(16)
    .frame(width: 310)
    .background(YohakuTheme.canvasDesk)
}

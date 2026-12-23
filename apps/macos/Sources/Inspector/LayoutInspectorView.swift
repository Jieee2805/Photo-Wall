import SwiftUI
import AppKit
import YohakuCoreBridge
import YohakuDesignSystem

struct LayoutInspectorView: View {
    @Bindable var vm: StudioViewModel

    private let arrGroups: [(String, [String])] = [
        ("四季叙事", ["seasonColorHybrid", "seasonsClockwise"]),
        ("色彩流向", ["colorClockwise", "colorGradientH", "colorGradientV", "colorDown", "colorUp", "colorOrbit", "colorGradientDiag", "colorRadial"]),
        ("秩序与随机", ["chronological", "scatter"]),
    ]

    var body: some View {
        VStack(spacing: 10) {
            // 1. Curated Moodboards (10 presets with 3-dot swatches)
            StudioAccordion("年度策展套装", badge: "一键联动", initiallyExpanded: true) {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                    ForEach(vm.catalog.moodboards) { preset in
                        Button {
                            vm.applyMoodboardPreset(id: preset.id)
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    HStack(spacing: -4) {
                                        ForEach(Array((preset.swatchColors ?? []).enumerated()), id: \.offset) { _, hex in
                                            Circle()
                                                .fill(Color(hexString: hex))
                                                .frame(width: 11, height: 11)
                                                .overlay(Circle().stroke(Color.black.opacity(0.18), lineWidth: 0.5))
                                        }
                                    }
                                    Spacer()
                                    if let jp = preset.jpName {
                                        Text(jp).font(.system(size: 8.5)).foregroundStyle(.secondary).lineLimit(1)
                                    }
                                }
                                Text(preset.name).font(.system(size: 10.5, weight: .semibold)).foregroundStyle(.primary).lineLimit(1)
                                if let tag = preset.tagline {
                                    Text(tag).font(.system(size: 8.5)).foregroundStyle(.secondary).lineLimit(1)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(7)
                            .background(YohakuTheme.subtleSurface, in: RoundedRectangle(cornerRadius: 8))
                            .overlay(RoundedRectangle(cornerRadius: 8).stroke(YohakuTheme.hairline, lineWidth: 0.7))
                        }
                        .buttonStyle(.plain)
                        .help(preset.tagline ?? preset.name)
                    }
                }
            }

            // 2. Smart Arrangement Picker (12 grouped glyph cards + reverse gradient)
            StudioSectionCard("智能排列", subtitle: "铺满整幅") {
                ForEach(arrGroups, id: \.0) { groupTitle, ids in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(groupTitle).font(.system(size: 9.5, weight: .medium)).foregroundStyle(.secondary)
                        let wide = groupTitle == "四季叙事"
                        let cols = wide ? [GridItem(.flexible())] : [GridItem(.flexible(), spacing: 5), GridItem(.flexible(), spacing: 5)]
                        LazyVGrid(columns: cols, spacing: 5) {
                            ForEach(ids, id: \.self) { id in
                                if let preset = vm.catalog.arrangements.first(where: { $0.id == id }) {
                                    let active = vm.arrangement == id
                                    Button {
                                        vm.setArrangement(id)
                                    } label: {
                                        HStack(spacing: 6) {
                                            ArrangementGlyphView(id: id)
                                                .frame(width: 24, height: 15)
                                                .clipShape(RoundedRectangle(cornerRadius: 2.5))
                                            VStack(alignment: .leading, spacing: 0.5) {
                                                Text(preset.label)
                                                    .font(.system(size: 10, weight: active ? .semibold : .medium))
                                                    .foregroundStyle(active ? Color.accentColor : .primary)
                                                    .lineLimit(1)
                                                if wide, let d = preset.desc {
                                                    Text(d).font(.system(size: 8.5)).foregroundStyle(.secondary).lineLimit(1)
                                                }
                                            }
                                            Spacer(minLength: 0)
                                            if active {
                                                Image(systemName: "checkmark").font(.system(size: 9, weight: .bold)).foregroundStyle(Color.accentColor)
                                            }
                                        }
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, wide ? 6 : 5)
                                        .background(active ? Color.accentColor.opacity(0.11) : YohakuTheme.subtleSurface, in: RoundedRectangle(cornerRadius: 7))
                                        .overlay(RoundedRectangle(cornerRadius: 7).stroke(active ? Color.accentColor : YohakuTheme.hairline, lineWidth: active ? 1.3 : 0.6))
                                    }
                                    .buttonStyle(.plain)
                                    .help(preset.desc ?? preset.label)
                                }
                            }
                        }
                    }
                }

                StudioSwitchRow(
                    "反转渐变方向",
                    isOn: Binding(get: { vm.reverseColor }, set: { _ in vm.toggleReverseColor() })
                )
            }

            // 3. Number Cutout & Poster Mode (standard / film / photowall)
            if vm.styleId == "standard" || vm.styleId == "film" || vm.styleId == "photowall" {
                let sec = vm.styleId
                let digits = vm.stringValue(sec, "digits")
                let minNeeded = digits.isEmpty ? 0 : vm.minPhotosForDigits(digits)

                StudioAccordion("数字镂空与海报排版", badge: digits.isEmpty ? nil : digits) {
                    HStack(spacing: 6) {
                        TextField("如 2026 / 520", text: Binding(
                            get: { vm.stringValue(sec, "digits") },
                            set: { vm.setNestedValue(sec, "digits", String($0.prefix(6))) }
                        ))
                        .textFieldStyle(.roundedBorder)
                        .controlSize(.small)

                        ForEach(["2026", "520", ""], id: \.self) { q in
                            Button(q.isEmpty ? "清除" : q) {
                                vm.setNestedValue(sec, "digits", q)
                            }.controlSize(.mini)
                        }
                    }

                    if !digits.isEmpty && minNeeded > 0 {
                        Text("建议至少 \(minNeeded) 张照片（当前 \(vm.photos.count) 张）")
                            .font(.system(size: 9.5))
                            .foregroundStyle(vm.photos.count >= minNeeded ? Color.secondary : YohakuTheme.hdrAccent)
                    }

                    if !digits.isEmpty {
                        StudioSliderRow("字号缩放", value: Binding(
                            get: { vm.doubleValue(sec, "digitScale", default: 0.92) },
                            set: { vm.setNestedValueLive(sec, "digitScale", $0) }
                        ), in: 0.45...1.25, onCommit: { vm.recomputeLayoutAndRender() })

                        StudioSliderRow("笔画粗细", value: Binding(
                            get: { vm.doubleValue(sec, "digitWeight", default: 1.0) },
                            set: { vm.setNestedValueLive(sec, "digitWeight", $0) }
                        ), in: 0.6...1.5, onCommit: { vm.recomputeLayoutAndRender() })

                        StudioSegmentedControl(
                            options: [.init(id: "round", label: "圆润"), .init(id: "square", label: "方正")],
                            selection: Binding(
                                get: { vm.stringValue(sec, "digitShape", default: "round") },
                                set: { vm.setNestedValue(sec, "digitShape", $0) }
                            )
                        )

                        if sec == "standard" || sec == "film" {
                            StudioSwitchRow("数字海报模式 (Poster)", note: "大字渐变/纯色或照片蒙版", isOn: Binding(
                                get: { vm.boolValue(sec, "poster") },
                                set: { vm.setNestedValue(sec, "poster", $0) }
                            ))
                            if vm.boolValue(sec, "poster") {
                                StudioSegmentedControl(
                                    options: [
                                        .init(id: "gradient", label: "渐变"),
                                        .init(id: "solid", label: "纯色"),
                                        .init(id: "photo", label: "照片蒙版"),
                                    ],
                                    selection: Binding(
                                        get: { vm.stringValue(sec, "posterFill", default: "gradient") },
                                        set: { vm.setNestedValue(sec, "posterFill", $0) }
                                    )
                                )
                                let fill = vm.stringValue(sec, "posterFill", default: "gradient")
                                if fill != "photo" {
                                    HStack {
                                        ColorPicker("顶色", selection: hexColorBinding(sec, "posterTop", default: "#FF779D"))
                                        if fill == "gradient" {
                                            ColorPicker("底色", selection: hexColorBinding(sec, "posterBottom", default: "#FFE25B"))
                                        }
                                    }
                                    .font(.system(size: 10.5))
                                } else {
                                    ScrollView(.horizontal, showsIndicators: false) {
                                        HStack(spacing: 5) {
                                            ForEach(vm.photos.prefix(10)) { p in
                                                let active = vm.stringValue(sec, "posterPhotoId") == p.id
                                                Button {
                                                    vm.setNestedValue(sec, "posterPhotoId", p.id)
                                                } label: {
                                                    Group {
                                                        if let url = vm.thumbnail320URL(for: p.id), let img = NSImage(contentsOf: url) {
                                                            Image(nsImage: img).resizable().aspectRatio(contentMode: .fill)
                                                        } else {
                                                            Color(hexString: p.dominantHex)
                                                        }
                                                    }
                                                    .frame(width: 44, height: 34)
                                                    .clipShape(RoundedRectangle(cornerRadius: 5))
                                                    .overlay(RoundedRectangle(cornerRadius: 5).stroke(active ? Color.accentColor : Color.clear, lineWidth: 2))
                                                }
                                                .buttonStyle(.plain)
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // 4. Canvas Ratio (9 presets) + Photo Aspect Mode (4 modes)
            StudioSectionCard("画布比例与留白") {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 5), GridItem(.flexible(), spacing: 5), GridItem(.flexible(), spacing: 5)], spacing: 5) {
                    ForEach(vm.catalog.canvasRatios) { r in
                        let active = vm.stringValue("canvas", "ratioPreset", default: "4:3") == r.id
                        StudioChipButton(r.label, isSelected: active) {
                            vm.setRatioPreset(id: r.id, w: r.w, h: r.h)
                        }
                    }
                }

                Text("照片比例模式").font(.system(size: 10)).foregroundStyle(.secondary).padding(.top, 2)
                StudioSegmentedControl(
                    options: [
                        .init(id: "native", label: "原比例"),
                        .init(id: "smart34", label: "3:4"),
                        .init(id: "square", label: "1:1"),
                        .init(id: "smart32", label: "3:2"),
                    ],
                    selection: Binding(
                        get: { vm.stringValue("canvas", "photoAspectMode", default: "native") },
                        set: { vm.setNestedValue("canvas", "photoAspectMode", $0) }
                    )
                )

                StudioSliderRow(
                    "边距缩放",
                    value: Binding(
                        get: { vm.doubleValue("canvas", "marginScale", default: 1.0) },
                        set: { vm.setNestedValueLive("canvas", "marginScale", $0) }
                    ),
                    in: 0.4...1.8,
                    step: 0.05,
                    valueText: { String(format: "%.2f×", $0) },
                    onCommit: { vm.recomputeLayoutAndRender() }
                )
            }

            // 5. Resolution Mode & Target Size Card
            StudioSectionCard("输出清晰度") {
                StudioSegmentedControl(
                    options: [
                        .init(id: "perPhoto", label: "按单张清晰度"),
                        .init(id: "canvasTarget", label: "按画布尺寸反推"),
                    ],
                    selection: Binding(
                        get: { vm.stringValue("canvas", "resolutionMode", default: "perPhoto") },
                        set: { vm.setNestedValue("canvas", "resolutionMode", $0) }
                    )
                )

                if vm.stringValue("canvas", "resolutionMode", default: "perPhoto") == "perPhoto" {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 5), spacing: 4) {
                        ForEach([("720p", "720p"), ("1080p", "1080p"), ("1440p", "1440p"), ("2k", "2K"), ("4k", "4K")], id: \.0) { id, label in
                            StudioChipButton(label, isSelected: vm.stringValue("canvas", "resolutionTarget", default: "1080p") == id) {
                                vm.setNestedValue("canvas", "resolutionTarget", id)
                            }
                        }
                    }
                } else {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 3), spacing: 4) {
                        ForEach(vm.catalog.canvasTargets) { t in
                            StudioChipButton(t.label, isSelected: vm.stringValue("canvas", "canvasTargetPreset", default: "12k") == t.id) {
                                vm.setNestedValue("canvas", "canvasTargetPreset", t.id)
                            }
                        }
                    }
                    StudioSliderRow(
                        "自定义长边像素",
                        value: Binding(
                            get: { Double(vm.intValue("canvas", "customLongEdgePx", default: 12000)) },
                            set: { vm.setNestedValueLive("canvas", "customLongEdgePx", Int($0)) }
                        ),
                        in: 2048...32000,
                        step: 256,
                        valueText: { "\(Int($0)) px" },
                        onCommit: { vm.recomputeLayoutAndRender() }
                    )
                }

                if let dims = vm.exportDims {
                    HStack {
                        VStack(alignment: .leading, spacing: 1) {
                            Text("预估 Ultra HDR: ~\(String(format: "%.1f", dims.estimatedSizes.uhdrJpegMB)) MB")
                            Text("单张均约 \(dims.avgPhotoWidthPx)×\(dims.avgPhotoHeightPx) px")
                        }
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                        Spacer()
                        StudioPillBadge(dims.qualityTierLabel, tint: .accentColor)
                    }
                    .padding(7)
                    .background(YohakuTheme.subtleSurface, in: RoundedRectangle(cornerRadius: 7))
                }
            }
        }
    }

    private func hexColorBinding(_ section: String, _ key: String, default fallback: String) -> Binding<Color> {
        Binding(
            get: { Color(hexString: vm.stringValue(section, key, default: fallback)) },
            set: { color in
                if let ns = NSColor(color).usingColorSpace(.sRGB) {
                    let hex = String(format: "#%02X%02X%02X", Int(ns.redComponent * 255), Int(ns.greenComponent * 255), Int(ns.blueComponent * 255))
                    vm.setNestedValue(section, key, hex)
                }
            }
        )
    }
}

/// Crisp native vector miniature glyphs matching ArrangementPicker.tsx.
private struct ArrangementGlyphView: View {
    let id: String

    var body: some View {
        switch id {
        case "seasonColorHybrid", "seasonsClockwise":
            VStack(spacing: 1) {
                HStack(spacing: 1) {
                    Color(hex: 0xBACCD8)
                    Color(hex: 0xE8C6C0)
                }
                HStack(spacing: 1) {
                    Color(hex: 0xDFB285)
                    Color(hex: 0xB5CBB4)
                }
            }
        case "colorClockwise":
            LinearGradient(colors: [Color(hex: 0x94B6CE), Color(hex: 0xE6B6B0), Color(hex: 0xA6C4A4), Color(hex: 0xE1BA7B)], startPoint: .topLeading, endPoint: .bottomTrailing)
                .overlay(Image(systemName: "arrow.clockwise").font(.system(size: 7, weight: .bold)).foregroundStyle(.black.opacity(0.6)))
        case "colorGradientH":
            LinearGradient(colors: [Color(hex: 0x8AAEC8), Color(hex: 0xE8C6C0), Color(hex: 0xE2B978)], startPoint: .leading, endPoint: .trailing)
                .overlay(Image(systemName: "arrow.right").font(.system(size: 7, weight: .bold)).foregroundStyle(.black.opacity(0.6)))
        case "colorGradientV":
            LinearGradient(colors: [Color(hex: 0x8AAEC8), Color(hex: 0xE8C6C0), Color(hex: 0xE2B978)], startPoint: .top, endPoint: .bottom)
                .overlay(Image(systemName: "arrow.down").font(.system(size: 7, weight: .bold)).foregroundStyle(.black.opacity(0.6)))
        case "colorDown", "colorGradientDiag":
            LinearGradient(colors: [id == "colorGradientDiag" ? Color(hex: 0xFAF4E8) : Color(hex: 0x8AAEC8), id == "colorGradientDiag" ? Color(hex: 0x495D6D) : Color(hex: 0xD99E76)], startPoint: .topLeading, endPoint: .bottomTrailing)
                .overlay(Image(systemName: "arrow.down.right").font(.system(size: 7, weight: .bold)).foregroundStyle(.black.opacity(0.6)))
        case "colorUp":
            LinearGradient(colors: [Color(hex: 0x8AAEC8), Color(hex: 0xE4B878)], startPoint: .bottomLeading, endPoint: .topTrailing)
                .overlay(Image(systemName: "arrow.up.right").font(.system(size: 7, weight: .bold)).foregroundStyle(.black.opacity(0.6)))
        case "colorOrbit", "colorRadial":
            RadialGradient(colors: [id == "colorRadial" ? Color(hex: 0xFFF8E8) : Color(hex: 0xE8C6C0), id == "colorRadial" ? Color(hex: 0xC7D3D9) : Color(hex: 0xB5CBB4), id == "colorRadial" ? Color(hex: 0x516575) : Color(hex: 0x89A7BE)], center: .center, startRadius: 1, endRadius: 14)
        case "chronological":
            Color(hex: 0xEFEAE0).overlay(
                VStack(spacing: 2.2) {
                    Rectangle().fill(Color(hex: 0x4A6274)).frame(width: 16, height: 1.5)
                    Rectangle().fill(Color(hex: 0x4A6274)).frame(width: 16, height: 1.5)
                    Rectangle().fill(Color(hex: 0x4A6274)).frame(width: 11, height: 1.5)
                }
            )
        default: // scatter
            ZStack {
                Color(hex: 0xEFEAE0)
                Circle().fill(Color(hex: 0x4A6274)).frame(width: 3, height: 3).offset(x: -5, y: -3)
                Circle().fill(Color(hex: 0xB86B4B)).frame(width: 3, height: 3).offset(x: 2, y: 3)
                Circle().fill(Color(hex: 0x5E7559)).frame(width: 3, height: 3).offset(x: 6, y: -3)
                Circle().fill(Color(hex: 0xA98647)).frame(width: 2.6, height: 2.6).offset(x: -3, y: 2.5)
            }
        }
    }
}

#Preview("Layout Inspector") {
    ScrollView {
        LayoutInspectorView(vm: PreviewFixtures.makePreviewViewModel())
            .padding(10)
    }
    .frame(width: 318, height: 740)
    .background(YohakuTheme.canvasDesk)
}

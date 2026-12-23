import SwiftUI
import YohakuCoreBridge
import YohakuDesignSystem

struct RightInspectorView: View {
    @Bindable var vm: StudioViewModel

    var body: some View {
        VStack(spacing: 0) {
            WashiSegmentedControl(
                options: StudioRightTab.allCases.map { .init(id: $0, label: $0.label) },
                selection: $vm.rightTab
            )
            .padding(10)

            Divider().overlay(YohakuTheme.hairline)

            ScrollView {
                VStack(spacing: 10) {
                    switch vm.rightTab {
                    case .layout:
                        layoutSection
                    case .material:
                        materialSection
                    case .tone:
                        toneSection
                    case .slice:
                        sliceSection
                    }
                }
                .padding(10)
            }
        }
        .frame(width: 284)
        .background(YohakuTheme.washiCanvas)
        .overlay(alignment: .leading) {
            Rectangle().fill(YohakuTheme.hairline).frame(width: 1)
        }
    }

    // MARK: - Layout Tab

    private var layoutSection: some View {
        Group {
            WashiSectionCard("画幅比例", subtitle: vm.stringValue("canvas", "ratioPreset", default: "4:3")) {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 74), spacing: 5)], spacing: 5) {
                    ForEach(vm.catalog.canvasRatios) { ratio in
                        let active = vm.stringValue("canvas", "ratioPreset") == ratio.id
                        Button {
                            vm.setRatioPreset(id: ratio.id, w: ratio.w, h: ratio.h)
                        } label: {
                            Text(ratio.label)
                                .font(.system(size: 10.5, weight: active ? .semibold : .regular))
                                .foregroundStyle(active ? YohakuTheme.paperSurface : YohakuTheme.inkPrimary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 5)
                                .background(active ? YohakuTheme.accentIndigo : YohakuTheme.stoneSurface.opacity(0.65))
                                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            WashiSectionCard("智能排列", subtitle: "Arrangement") {
                Picker("排列方式", selection: Binding(
                    get: { vm.arrangement },
                    set: { vm.setArrangement($0) }
                )) {
                    ForEach(vm.catalog.arrangements) { item in
                        Text(item.label).tag(item.id)
                    }
                }
                .pickerStyle(.menu)
                .labelsHidden()

                HStack {
                    Text("随机种子 #\(vm.seed)")
                        .font(YohakuTheme.monoFont)
                        .foregroundStyle(YohakuTheme.inkMuted)
                    Spacer()
                    Button {
                        vm.shuffleSeed()
                    } label: {
                        Label("随机重排", systemImage: "shuffle")
                            .font(.system(size: 11, weight: .medium))
                    }
                    .controlSize(.small)
                }
            }

            if vm.styleId == "photowall" {
                WashiSectionCard("展墙排布参数", subtitle: "Photo Wall") {
                    WashiSliderRow(
                        "疏密 / 重叠",
                        value: Binding(
                            get: { vm.doubleValue("photowall", "density", default: 0.12) },
                            set: { vm.setNestedValue("photowall", "density", $0, pushHistory: false) }
                        ),
                        in: -0.35...0.50
                    )
                    WashiSliderRow(
                        "大小错落",
                        value: Binding(
                            get: { vm.doubleValue("photowall", "scaleVariance", default: 0.16) },
                            set: { vm.setNestedValue("photowall", "scaleVariance", $0, pushHistory: false) }
                        ),
                        in: 0...0.6
                    )
                    WashiSliderRow(
                        "微倾斜角度",
                        value: Binding(
                            get: { vm.doubleValue("photowall", "rotationJitter", default: 6.0) },
                            set: { vm.setNestedValue("photowall", "rotationJitter", $0, pushHistory: false) }
                        ),
                        in: 0...18,
                        valueText: { String(format: "%.1f°", $0) }
                    )
                }
            } else if vm.styleId == "standard" {
                WashiSectionCard("极简网格参数", subtitle: "Grid") {
                    WashiSliderRow(
                        "间距",
                        value: Binding(
                            get: { vm.doubleValue("standard", "gap", default: 10) },
                            set: { vm.setNestedValue("standard", "gap", $0, pushHistory: false) }
                        ),
                        in: 0...40,
                        valueText: { String(format: "%.0f px", $0) }
                    )
                    WashiSliderRow(
                        "圆角",
                        value: Binding(
                            get: { vm.doubleValue("standard", "cornerRadius", default: 6) },
                            set: { vm.setNestedValue("standard", "cornerRadius", $0, pushHistory: false) }
                        ),
                        in: 0...60,
                        valueText: { String(format: "%.0f px", $0) }
                    )
                }
            } else if vm.styleId == "film" {
                WashiSectionCard("胶卷版式", subtitle: "Film") {
                    WashiSegmentedControl(
                        options: [
                            .init(id: "horizontal", label: "横向胶条"),
                            .init(id: "vertical", label: "竖向胶条"),
                        ],
                        selection: Binding(
                            get: { vm.stringValue("film", "orientation", default: "horizontal") },
                            set: { vm.setNestedValue("film", "orientation", $0) }
                        )
                    )
                    Toggle("显示齿孔", isOn: Binding(
                        get: { vm.boolValue("film", "showSprockets", default: true) },
                        set: { vm.setNestedValue("film", "showSprockets", $0) }
                    ))
                    .font(.system(size: 11.5))
                    Toggle("显示边码", isOn: Binding(
                        get: { vm.boolValue("film", "showEdgeCodes", default: true) },
                        set: { vm.setNestedValue("film", "showEdgeCodes", $0) }
                    ))
                    .font(.system(size: 11.5))
                }
            }

            if let dims = vm.exportDims {
                WashiSectionCard("输出规格", subtitle: dims.qualityTierLabel) {
                    HStack {
                        Text("目标像素")
                            .font(.system(size: 11))
                            .foregroundStyle(YohakuTheme.inkSecondary)
                        Spacer()
                        Text("\(dims.canvasWidthPx) × \(dims.canvasHeightPx)")
                            .font(YohakuTheme.monoFont)
                            .foregroundStyle(YohakuTheme.inkPrimary)
                    }
                    HStack {
                        Text("总像素量")
                            .font(.system(size: 11))
                            .foregroundStyle(YohakuTheme.inkSecondary)
                        Spacer()
                        Text(String(format: "%.1f MP", dims.megapixels))
                            .font(YohakuTheme.monoFont)
                            .foregroundStyle(YohakuTheme.accentIndigo)
                    }
                }
            }
        }
    }

    // MARK: - Material Tab

    private var materialSection: some View {
        Group {
            if vm.styleId == "photowall" {
                WashiSectionCard("展墙陈列", subtitle: "Mount") {
                    WashiSegmentedControl(
                        options: [
                            .init(id: "wall", label: "墙面贴附"),
                            .init(id: "twine", label: "麻绳挂拍"),
                        ],
                        selection: Binding(
                            get: { vm.stringValue("photowall", "mountMode", default: "wall") },
                            set: { vm.setNestedValue("photowall", "mountMode", $0) }
                        )
                    )
                }

                WashiSectionCard("墙面材质", subtitle: "Surface") {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 74), spacing: 5)], spacing: 5) {
                        ForEach(vm.catalog.surfaces) { s in
                            let active = vm.stringValue("photowall", "surface") == s.id
                            Button {
                                vm.mutateDocument { doc in
                                    var pw = (doc["photowall"] as? [String: Any]) ?? [:]
                                    pw["surface"] = s.id
                                    if let tint = s.defaultTint { pw["surfaceTint"] = tint }
                                    doc["photowall"] = pw
                                }
                            } label: {
                                HStack(spacing: 4) {
                                    Circle()
                                        .fill(Color(hexString: s.defaultTint ?? "#EDE6DA"))
                                        .frame(width: 10, height: 10)
                                        .overlay(Circle().stroke(YohakuTheme.hairlineStrong, lineWidth: 0.6))
                                    Text(s.label)
                                        .font(.system(size: 10))
                                        .lineLimit(1)
                                }
                                .padding(.horizontal, 6)
                                .padding(.vertical, 5)
                                .frame(maxWidth: .infinity)
                                .background(active ? YohakuTheme.accentIndigo.opacity(0.14) : YohakuTheme.stoneSurface.opacity(0.5))
                                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .stroke(active ? YohakuTheme.accentIndigo : YohakuTheme.hairline, lineWidth: 1)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                WashiSectionCard("相框混搭池", subtitle: "Frames") {
                    let pool = vm.stringArray("photowall", "selectedFrames")
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 76), spacing: 5)], spacing: 5) {
                        ForEach(vm.catalog.frames) { f in
                            let active = pool.contains(f.id) || (!vm.boolValue("photowall", "frameMix") && vm.stringValue("photowall", "frame") == f.id)
                            Button {
                                vm.setNestedValue("photowall", "frame", f.id)
                                vm.setNestedValue("photowall", "frameMix", true)
                                vm.togglePoolItem("photowall", "selectedFrames", item: f.id)
                            } label: {
                                Text(f.label)
                                    .font(.system(size: 10, weight: active ? .semibold : .regular))
                                    .foregroundStyle(active ? YohakuTheme.paperSurface : YohakuTheme.inkPrimary)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 5)
                                    .background(active ? YohakuTheme.accentIndigo : YohakuTheme.stoneSurface.opacity(0.5))
                                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                WashiSectionCard("固定物混搭池", subtitle: "Fasteners") {
                    let pool = vm.stringArray("photowall", "selectedFasteners")
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 76), spacing: 5)], spacing: 5) {
                        ForEach(vm.catalog.fasteners) { f in
                            let active = pool.contains(f.id) || (!vm.boolValue("photowall", "fastenerMix") && vm.stringValue("photowall", "fastener") == f.id)
                            Button {
                                vm.setNestedValue("photowall", "fastener", f.id)
                                vm.setNestedValue("photowall", "fastenerMix", true)
                                vm.togglePoolItem("photowall", "selectedFasteners", item: f.id)
                            } label: {
                                Text(f.label)
                                    .font(.system(size: 10, weight: active ? .semibold : .regular))
                                    .foregroundStyle(active ? YohakuTheme.paperSurface : YohakuTheme.inkPrimary)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 5)
                                    .background(active ? YohakuTheme.accentIndigo : YohakuTheme.stoneSurface.opacity(0.5))
                                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            } else if vm.styleId == "film" {
                WashiSectionCard("胶卷样式", subtitle: "Stock") {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 84), spacing: 5)], spacing: 5) {
                        ForEach(vm.catalog.filmStyles) { st in
                            let active = vm.stringValue("film", "style") == st.id
                            Button {
                                vm.setNestedValue("film", "style", st.id)
                            } label: {
                                Text(st.label)
                                    .font(.system(size: 10, weight: active ? .semibold : .regular))
                                    .foregroundStyle(active ? YohakuTheme.paperSurface : YohakuTheme.inkPrimary)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 5)
                                    .background(active ? YohakuTheme.accentIndigo : YohakuTheme.stoneSurface.opacity(0.5))
                                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                WashiSectionCard("35mm 胶卷暗盒", subtitle: "Cartridge") {
                    ForEach(vm.catalog.filmCartridges) { c in
                        let active = vm.stringValue("film", "cartridge") == c.id
                        Button {
                            vm.setNestedValue("film", "cartridge", active ? "none" : c.id)
                        } label: {
                            HStack(spacing: 6) {
                                HStack(spacing: 1) {
                                    ForEach(Array((c.swatch ?? []).enumerated()), id: \.offset) { _, hex in
                                        Rectangle().fill(Color(hexString: hex)).frame(width: 6, height: 14)
                                    }
                                }
                                .clipShape(RoundedRectangle(cornerRadius: 2))
                                Text("\(c.brand ?? "") \(c.name)")
                                    .font(.system(size: 11, weight: active ? .semibold : .regular))
                                    .foregroundStyle(YohakuTheme.inkPrimary)
                                Spacer()
                                if let iso = c.iso {
                                    WashiPillBadge("ISO \(iso)", tint: YohakuTheme.accentGold)
                                }
                            }
                            .padding(6)
                            .background(active ? YohakuTheme.accentIndigo.opacity(0.12) : YohakuTheme.stoneSurface.opacity(0.4))
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            WashiSectionCard("光影氛围", subtitle: "Atmosphere") {
                Picker("光影预设", selection: Binding(
                    get: { vm.stringValue("atmosphere", "mode", default: "none") },
                    set: { vm.setNestedValue("atmosphere", "mode", $0) }
                )) {
                    ForEach(vm.catalog.atmospheres) { atm in
                        Text(atm.label).tag(atm.id)
                    }
                }
                .pickerStyle(.menu)
                .labelsHidden()

                WashiSliderRow(
                    "光影浓度",
                    value: Binding(
                        get: { vm.doubleValue("atmosphere", "intensity", default: 0.35) },
                        set: { vm.setNestedValue("atmosphere", "intensity", $0, pushHistory: false) }
                    ),
                    in: 0...1
                )
            }

            WashiSectionCard("大画布装裱外框", subtitle: "Outer Frame") {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 76), spacing: 5)], spacing: 5) {
                    ForEach(vm.catalog.canvasFrames) { cf in
                        let active = vm.stringValue("canvasFrame", "style") == cf.id
                        Button {
                            vm.setNestedValue("canvasFrame", "style", cf.id)
                        } label: {
                            Text(cf.label)
                                .font(.system(size: 10, weight: active ? .semibold : .regular))
                                .foregroundStyle(active ? YohakuTheme.paperSurface : YohakuTheme.inkPrimary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 5)
                                .background(active ? YohakuTheme.accentIndigo : YohakuTheme.stoneSurface.opacity(0.55))
                                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            WashiSectionCard("印章与题签", subtitle: "Stamp") {
                Toggle("显示题签印章", isOn: Binding(
                    get: { vm.boolValue("stamp", "enabled", default: false) },
                    set: { vm.setNestedValue("stamp", "enabled", $0) }
                ))
                .font(.system(size: 11.5))

                TextField("主标题", text: Binding(
                    get: { vm.stringValue("stamp", "title") },
                    set: { vm.setNestedValue("stamp", "title", $0, pushHistory: false) }
                ))
                .textFieldStyle(.roundedBorder)
                .controlSize(.small)

                TextField("副标题", text: Binding(
                    get: { vm.stringValue("stamp", "subtitle") },
                    set: { vm.setNestedValue("stamp", "subtitle", $0, pushHistory: false) }
                ))
                .textFieldStyle(.roundedBorder)
                .controlSize(.small)
            }
        }
    }

    // MARK: - Tone Tab

    private var toneSection: some View {
        Group {
            WashiSectionCard("胶片影调预设", subtitle: "LUT 33³") {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 76), spacing: 5)], spacing: 5) {
                    ForEach(vm.catalog.tonePresets) { tp in
                        let active = vm.stringValue("tone", "preset", default: "original") == tp.id
                        Button {
                            vm.setNestedValue("tone", "preset", tp.id)
                        } label: {
                            Text(tp.label)
                                .font(.system(size: 10, weight: active ? .semibold : .regular))
                                .foregroundStyle(active ? YohakuTheme.paperSurface : YohakuTheme.inkPrimary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 6)
                                .background(active ? YohakuTheme.accentIndigo : YohakuTheme.stoneSurface.opacity(0.6))
                                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            WashiSectionCard("影调精细调节", subtitle: "Display P3") {
                WashiSliderRow("预设强度", value: toneBinding("strength", 1.0), in: 0...1)
                WashiSliderRow("曝光", value: toneBinding("exposure", 0), in: -1.5...1.5, valueText: { String(format: "%+.2f EV", $0) })
                WashiSliderRow("反差", value: toneBinding("contrast", 0), in: -1...1)
                WashiSliderRow("高光", value: toneBinding("highlights", 0), in: -1...1)
                WashiSliderRow("阴影", value: toneBinding("shadows", 0), in: -1...1)
                WashiSliderRow("色温", value: toneBinding("temperature", 0), in: -1...1)
                WashiSliderRow("饱和度", value: toneBinding("saturation", 0), in: -1...1)
                WashiSliderRow("褪色感", value: toneBinding("fade", 0), in: 0...1)
                WashiSliderRow("颗粒", value: toneBinding("grain", 0), in: 0...0.5)
            }

            WashiSectionCard("HDR 高动态范围", subtitle: "ISO 21496-1") {
                Toggle("启用真 HDR 输出与预览", isOn: Binding(
                    get: { vm.boolValue("tone", "hdrEnabled", default: true) },
                    set: {
                        vm.trueHdrPreview = $0
                        vm.setNestedValue("tone", "hdrEnabled", $0)
                    }
                ))
                .font(.system(size: 11.5))

                WashiSliderRow(
                    "高光余量 (Headroom)",
                    value: toneBinding("hdrHeadroom", 3.0),
                    in: 1.0...5.0,
                    valueText: { String(format: "%.1f×", $0) }
                )
            }
        }
    }

    private func toneBinding(_ key: String, _ fallback: Double) -> Binding<Double> {
        Binding(
            get: { vm.doubleValue("tone", key, default: fallback) },
            set: { vm.setNestedValue("tone", key, $0, pushHistory: false) }
        )
    }

    // MARK: - Slice Tab

    private var sliceSection: some View {
        WashiSectionCard("九宫格 / 自由切分", subtitle: "Slices") {
            let r = vm.intValue("slice", "rows", default: 3)
            let c = vm.intValue("slice", "cols", default: 3)
            Toggle("启用切分导出", isOn: Binding(
                get: { vm.boolValue("slice", "enabled", default: false) },
                set: { vm.setNestedValue("slice", "enabled", $0) }
            ))
            .font(.system(size: 11.5))

            HStack(spacing: 6) {
                ForEach([(1, 1, "整图"), (2, 2, "2×2"), (3, 3, "九宫格"), (1, 3, "横三")], id: \.2) { rr, cc, title in
                    Button(title) {
                        vm.setSliceGrid(rows: rr, cols: cc)
                    }
                    .controlSize(.small)
                }
            }

            Stepper("行数：\(r)", value: Binding(
                get: { r },
                set: { vm.setSliceGrid(rows: $0, cols: c) }
            ), in: 1...6)
            .font(.system(size: 11.5))

            Stepper("列数：\(c)", value: Binding(
                get: { c },
                set: { vm.setSliceGrid(rows: r, cols: $0) }
            ), in: 1...6)
            .font(.system(size: 11.5))

            Toggle("显示参考线", isOn: Binding(
                get: { vm.boolValue("slice", "showGuides", default: true) },
                set: { vm.setNestedValue("slice", "showGuides", $0) }
            ))
            .font(.system(size: 11.5))
        }
    }
}

#Preview("Right Inspector") {
    RightInspectorView(vm: PreviewFixtures.makePreviewViewModel())
        .frame(height: 680)
}

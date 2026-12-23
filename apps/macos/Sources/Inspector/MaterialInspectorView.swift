import SwiftUI
import AppKit
import YohakuCoreBridge
import YohakuDesignSystem
import YohakuEngine

private struct MaterialOption: Identifiable, Sendable {
    let id: String
    let label: String
}

private let fixingPositionOptions: [MaterialOption] = [
    .init(id: "center", label: "居中"),
    .init(id: "left", label: "左上"),
    .init(id: "right", label: "右上"),
    .init(id: "pair", label: "左右双枚"),
    .init(id: "varied", label: "随机错落"),
]

struct MaterialInspectorView: View {
    @Bindable var vm: StudioViewModel

    private var samplePhotoPath: String? {
        vm.photos.first(where: { !$0.filePath.isEmpty })?.filePath
    }

    var body: some View {
        VStack(spacing: 10) {
            switch vm.styleId {
            case "photowall":
                photowallInspector
            case "standard":
                standardInspector
            case "film":
                filmInspector
            case "gallery":
                galleryInspector
            case "postcard":
                postcardInspector
            case "zine":
                zineInspector
            case "calendar":
                calendarInspector
            default:
                photowallInspector
            }

            // Global Atlas panel for templates outside photowall/gallery
            if vm.styleId != "photowall" && vm.styleId != "gallery" {
                AtlasInspectorView(vm: vm, isWall: true)
            }

            // Global freeform stickers
            StickerInspectorView(vm: vm)

            // Global master canvas outer frame (8 swatches)
            StudioAccordion("大画布装裱外框", badge: vm.catalog.canvasFrames.first(where: { $0.id == vm.stringValue("canvasFrame", "style", default: "none") })?.label) {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 5), count: 4), spacing: 5) {
                    ForEach(vm.catalog.canvasFrames) { f in
                        let active = vm.stringValue("canvasFrame", "style", default: "none") == f.id
                        StudioThumbnailTile(title: f.label, isSelected: active) {
                            vm.setNestedValue("canvasFrame", "style", f.id)
                        } preview: {
                            ZStack {
                                Color(nsColor: .underPageBackgroundColor)
                                if f.id == "none" {
                                    Rectangle().stroke(Color.secondary.opacity(0.4), style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
                                        .frame(width: 34, height: 24)
                                } else {
                                    RoundedRectangle(cornerRadius: 2)
                                        .fill(Color(hexString: f.swatch ?? "#FAF7F0"))
                                        .frame(width: 40, height: 28)
                                        .overlay(Rectangle().fill(Color.gray.opacity(0.32)).padding(6))
                                }
                            }
                            .frame(height: 36)
                        }
                    }
                }
                if vm.stringValue("canvasFrame", "style", default: "none") != "none" {
                    StudioSliderRow("外框宽比例", value: Binding(
                        get: { vm.doubleValue("canvasFrame", "widthRatio", default: 0.045) },
                        set: { vm.setNestedValueLive("canvasFrame", "widthRatio", $0) }
                    ), in: 0.015...0.11, onCommit: { vm.recomputeLayoutAndRender() })
                    ColorPicker("卡纸底色", selection: hexBinding("canvasFrame", "matColor", default: "#FAF7F0"))
                        .font(.system(size: 11))
                    StudioSwitchRow("压纹内衬细线", isOn: Binding(
                        get: { vm.boolValue("canvasFrame", "innerLine", default: true) },
                        set: { vm.setNestedValue("canvasFrame", "innerLine", $0) }
                    ))
                    StudioSwitchRow("框底题注", isOn: Binding(
                        get: { vm.boolValue("canvasFrame", "showCaption") },
                        set: { vm.setNestedValue("canvasFrame", "showCaption", $0) }
                    ))
                    if vm.boolValue("canvasFrame", "showCaption") {
                        TextField("题注文案", text: Binding(
                            get: { vm.stringValue("canvasFrame", "captionText") },
                            set: { vm.setNestedValue("canvasFrame", "captionText", $0) }
                        ))
                        .textFieldStyle(.roundedBorder).controlSize(.small)
                    }
                }
            }

            // Global Atmosphere Lighting (outside photowall which has its own tab)
            if vm.styleId != "photowall" {
                StudioAccordion("环境光影", badge: vm.catalog.atmospheres.first(where: { $0.id == vm.stringValue("atmosphere", "mode", default: "none") })?.label) {
                    atmosphereControls
                }
            }

            // Global Year-End Stamp & Corner Title
            StudioAccordion("岁末标题印记与角标", badge: vm.boolValue("stamp", "enabled") ? "已开启" : nil) {
                StudioSwitchRow("启用岁末题印", isOn: Binding(
                    get: { vm.boolValue("stamp", "enabled") },
                    set: { vm.setNestedValue("stamp", "enabled", $0) }
                ))
                if vm.boolValue("stamp", "enabled") {
                    TextField("主标题", text: Binding(
                        get: { vm.stringValue("stamp", "title") },
                        set: { vm.setNestedValue("stamp", "title", $0) }
                    )).textFieldStyle(.roundedBorder).controlSize(.small)
                    TextField("副标题", text: Binding(
                        get: { vm.stringValue("stamp", "subtitle") },
                        set: { vm.setNestedValue("stamp", "subtitle", $0) }
                    )).textFieldStyle(.roundedBorder).controlSize(.small)
                    StudioSegmentedControl(
                        options: [.init(id: "minimal", label: "极简"), .init(id: "framedCard", label: "纸卡"), .init(id: "seal", label: "印章")],
                        selection: Binding(
                            get: { vm.stringValue("stamp", "style", default: "framedCard") },
                            set: { vm.setNestedValue("stamp", "style", $0) }
                        )
                    )
                    Picker("位置", selection: Binding(
                        get: { vm.stringValue("stamp", "position", default: "bottom-right") },
                        set: { vm.setNestedValue("stamp", "position", $0) }
                    )) {
                        Text("右下角").tag("bottom-right")
                        Text("底居中").tag("bottom-center")
                        Text("顶居中").tag("top-center")
                        Text("左上角").tag("top-left")
                        Text("正中叠加").tag("center-overlay")
                    }.controlSize(.small)
                    StudioSliderRow("印记缩放", value: Binding(
                        get: { vm.doubleValue("stamp", "scale", default: 1.0) },
                        set: { vm.setNestedValueLive("stamp", "scale", $0) }
                    ), in: 0.5...2.0, onCommit: { vm.recomputeLayoutAndRender() })
                    StudioSwitchRow("显示照片统计 (HDR/实况)", isOn: Binding(
                        get: { vm.boolValue("stamp", "showStats", default: true) },
                        set: { vm.setNestedValue("stamp", "showStats", $0) }
                    ))
                    ColorPicker("墨色", selection: hexBinding("stamp", "inkColor", default: "#3A3530"))
                        .font(.system(size: 11))
                }
            }
        }
    }

    // MARK: - Photowall (5 sub-tabs matching original Web app)

    private var photowallInspector: some View {
        VStack(spacing: 9) {
            StudioSegmentedControl(
                options: StudioMaterialSubTab.allCases.map { .init(id: $0, label: $0.label) },
                selection: $vm.materialSubTab
            )

            switch vm.materialSubTab {
            case .wall:
                StudioSectionCard("陈列方式") {
                    StudioSegmentedControl(
                        options: [.init(id: "wall", label: "满墙贴挂"), .init(id: "twine", label: "麻绳木夹串")],
                        selection: Binding(
                            get: { vm.stringValue("photowall", "mountMode", default: "wall") },
                            set: { vm.setNestedValue("photowall", "mountMode", $0) }
                        )
                    )
                }

                StudioSectionCard("墙面材质肌理", subtitle: "\(vm.catalog.surfaces.count) 种") {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                        ForEach(vm.catalog.surfaces) { s in
                            let active = vm.stringValue("photowall", "surface", default: "warmFelt") == s.id
                            let tint = active ? vm.stringValue("photowall", "surfaceTint", default: s.defaultTint ?? "#EDE6DA") : (s.defaultTint ?? "#EDE6DA")
                            StudioThumbnailTile(title: s.label, subtitle: s.jpLabel, isSelected: active) {
                                vm.mutateDocument { doc in
                                    var pw = (doc["photowall"] as? [String: Any]) ?? [:]
                                    pw["surface"] = s.id
                                    pw["surfaceTint"] = s.defaultTint ?? "#EDE6DA"
                                    doc["photowall"] = pw
                                }
                            } preview: {
                                NativeSwatchImageView(cacheKey: "surf|\(s.id)|\(tint)", fallbackHex: tint, height: 40) {
                                    YohakuEngineAPI.renderSurfaceSwatch(surface: s.id, tintHex: tint, width: 180, height: 108)
                                }
                            }
                        }
                    }

                    StudioColorSwatchRow(
                        items: vm.catalog.japaneseBgPalettes.map { .init(id: $0.id, name: $0.label, hex: $0.hex) },
                        selectedHex: vm.stringValue("photowall", "surfaceTint", default: "#EDE6DA")
                    ) { hex in
                        vm.setNestedValue("photowall", "surfaceTint", hex)
                    }

                    StudioSliderRow("纹理强度", value: Binding(
                        get: { vm.doubleValue("photowall", "surfaceTextureStrength", default: 0.85) },
                        set: { vm.setNestedValueLive("photowall", "surfaceTextureStrength", $0) }
                    ), in: 0...1.5, onCommit: { vm.recomputeLayoutAndRender() })
                    StudioSliderRow("边缘暗角", value: Binding(
                        get: { vm.doubleValue("photowall", "vignetteStrength", default: 0.22) },
                        set: { vm.setNestedValueLive("photowall", "vignetteStrength", $0) }
                    ), in: 0...0.8, onCommit: { vm.recomputeLayoutAndRender() })
                }

                // WallPaper photo background option
                StudioAccordion("实景照片底墙", badge: vm.optionalStringValue("photowall", "backgroundId") != nil ? "已启用" : nil) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 5) {
                            Button("无") { vm.setNestedValue("photowall", "backgroundId", NSNull()) }
                                .controlSize(.small)
                            ForEach(vm.photos.prefix(12)) { p in
                                let active = vm.optionalStringValue("photowall", "backgroundId") == p.id
                                Button {
                                    vm.setNestedValue("photowall", "backgroundId", p.id)
                                } label: {
                                    thumbView(for: p).frame(width: 44, height: 34)
                                        .clipShape(RoundedRectangle(cornerRadius: 5))
                                        .overlay(RoundedRectangle(cornerRadius: 5).stroke(active ? Color.accentColor : Color.clear, lineWidth: 2))
                                }.buttonStyle(.plain)
                            }
                        }
                    }
                    StudioSliderRow("底图混合度", value: Binding(
                        get: { vm.doubleValue("photowall", "backgroundMix", default: 0.45) },
                        set: { vm.setNestedValueLive("photowall", "backgroundMix", $0) }
                    ), in: 0.05...0.95, onCommit: { vm.recomputeLayoutAndRender() })
                }

                StudioSectionCard("排布松弛感与点缀") {
                    StudioSliderRow("叠压密度", value: Binding(
                        get: { vm.doubleValue("photowall", "density", default: 0.13) },
                        set: { vm.setNestedValueLive("photowall", "density", $0) }
                    ), in: -0.05...0.38, onCommit: { vm.recomputeLayoutAndRender() })
                    StudioSliderRow("大小起伏", value: Binding(
                        get: { vm.doubleValue("photowall", "scaleVariance", default: 0.14) },
                        set: { vm.setNestedValueLive("photowall", "scaleVariance", $0) }
                    ), in: 0...0.45, onCommit: { vm.recomputeLayoutAndRender() })
                    StudioSliderRow("倾斜抖动", value: Binding(
                        get: { vm.doubleValue("photowall", "rotationJitter", default: 5.5) },
                        set: { vm.setNestedValueLive("photowall", "rotationJitter", $0) }
                    ), in: 0...18, valueText: { String(format: "%.1f°", $0) }, onCommit: { vm.recomputeLayoutAndRender() })

                    StudioSwitchRow("角落复古邮戳与压花点缀", isOn: Binding(
                        get: { vm.boolValue("photowall", "ephemera") },
                        set: { vm.setNestedValue("photowall", "ephemera", $0) }
                    ))
                    if vm.boolValue("photowall", "ephemera") {
                        Picker("角落", selection: Binding(
                            get: { vm.stringValue("photowall", "sealCorner", default: "pair") },
                            set: { vm.setNestedValue("photowall", "sealCorner", $0) }
                        )) {
                            Text("对角成对").tag("pair")
                            Text("左上").tag("tl")
                            Text("右上").tag("tr")
                            Text("左下").tag("bl")
                            Text("右下").tag("br")
                        }.controlSize(.small)
                        StudioSliderRow("点缀缩放", value: Binding(
                            get: { vm.doubleValue("photowall", "sealScale", default: 1.0) },
                            set: { vm.setNestedValueLive("photowall", "sealScale", $0) }
                        ), in: 0.5...2.0, onCommit: { vm.recomputeLayoutAndRender() })
                    }
                    StudioSwitchRow("显示四季手写角标", isOn: Binding(
                        get: { vm.boolValue("photowall", "showSeasonLabels") },
                        set: { vm.setNestedValue("photowall", "showSeasonLabels", $0) }
                    ))
                }

            case .frame:
                let mixOn = vm.boolValue("photowall", "frameMix", default: true)
                let pool = Set(vm.stringArray("photowall", "selectedFrames"))
                StudioSectionCard("相框样式", subtitle: mixOn ? "混搭已选 \(pool.count)" : "单选") {
                    HStack {
                        StudioSegmentedControl(
                            options: [.init(id: false, label: "单选"), .init(id: true, label: "混搭")],
                            selection: Binding(
                                get: { vm.boolValue("photowall", "frameMix", default: true) },
                                set: { vm.setNestedValue("photowall", "frameMix", $0) }
                            )
                        )
                        Button("全选") {
                            vm.setNestedValue("photowall", "frameMix", true)
                            vm.setNestedValue("photowall", "selectedFrames", vm.catalog.frames.map(\.id))
                        }.controlSize(.small)
                    }

                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                        ForEach(vm.catalog.frames) { f in
                            let active = mixOn ? pool.contains(f.id) : (vm.stringValue("photowall", "frame", default: "galleryMat") == f.id)
                            let paperHex = vm.stringValue("photowall", "frameColor", default: "#FCF9F2")
                            let bw = vm.doubleValue("photowall", "frameBorderWidth", default: 1.0)
                            StudioThumbnailTile(title: f.label, subtitle: f.jpLabel, isSelected: active) {
                                if mixOn {
                                    vm.togglePoolItem("photowall", "selectedFrames", item: f.id)
                                } else {
                                    vm.setNestedValue("photowall", "frame", f.id)
                                }
                            } preview: {
                                let bwKey = String(format: "%.2f", bw)
                                let sp = samplePhotoPath
                                NativeSwatchImageView(cacheKey: "frame|\(f.id)|\(paperHex)|\(bwKey)|\(sp ?? "")", fallbackHex: paperHex, height: 58) {
                                    YohakuEngineAPI.renderFrameSwatch(frame: f.id, paperHex: paperHex, borderWidth: bw, samplePhotoPath: sp, width: 240, height: 144)
                                }
                            }
                        }
                    }

                    StudioSliderRow("框边宽比例", value: Binding(
                        get: { vm.doubleValue("photowall", "frameBorderWidth", default: 1.0) },
                        set: { vm.setNestedValueLive("photowall", "frameBorderWidth", $0) }
                    ), in: 0.45...1.9, onCommit: { vm.recomputeLayoutAndRender() })

                    StudioColorSwatchRow(
                        items: [
                            .init(id: "ivory", name: "象牙白", hex: "#FCF9F2"),
                            .init(id: "warm", name: "暖米纸", hex: "#F4EFE4"),
                            .init(id: "cotton", name: "纯棉白", hex: "#FFFFFF"),
                            .init(id: "kraft", name: "牛皮黄", hex: "#E4D3BA"),
                            .init(id: "slate", name: "青灰", hex: "#4D5558"),
                            .init(id: "charcoal", name: "炭黑", hex: "#2A2826"),
                        ],
                        selectedHex: vm.stringValue("photowall", "frameColor", default: "#FCF9F2")
                    ) { hex in vm.setNestedValue("photowall", "frameColor", hex) }

                    StudioSegmentedControl(
                        options: [
                            .init(id: "flat", label: "平贴"),
                            .init(id: "natural", label: "自然"),
                            .init(id: "curl", label: "微翘"),
                            .init(id: "mix", label: "混搭"),
                        ],
                        selection: Binding(
                            get: { vm.stringValue("photowall", "lift", default: "natural") },
                            set: { vm.setNestedValue("photowall", "lift", $0) }
                        )
                    )

                    StudioSwitchRow("拍立得手写印记", isOn: Binding(
                        get: { vm.boolValue("photowall", "polaroidCaption", default: true) },
                        set: { vm.setNestedValue("photowall", "polaroidCaption", $0) }
                    ))
                    StudioSwitchRow("显示日期邮戳", isOn: Binding(
                        get: { vm.boolValue("photowall", "showDateStamp", default: true) },
                        set: { vm.setNestedValue("photowall", "showDateStamp", $0) }
                    ))
                    StudioSwitchRow("显示相机型号", isOn: Binding(
                        get: { vm.boolValue("photowall", "showCameraStamp", default: true) },
                        set: { vm.setNestedValue("photowall", "showCameraStamp", $0) }
                    ))
                    StudioSegmentedControl(
                        options: [.init(id: "mini", label: "Mini"), .init(id: "square", label: "Square"), .init(id: "wide", label: "Wide")],
                        selection: Binding(
                            get: { vm.stringValue("photowall", "polaroidFormat", default: "mini") },
                            set: { vm.setNestedValue("photowall", "polaroidFormat", $0) }
                        )
                    )
                }

            case .fastener:
                let mixOn = vm.boolValue("photowall", "fastenerMix", default: true)
                let pool = Set(vm.stringArray("photowall", "selectedFasteners"))
                StudioSectionCard("固定物材质", subtitle: mixOn ? "混搭已选 \(pool.count)" : "单选") {
                    StudioSwitchRow(
                        "3D 实体材质 Beta",
                        note: "SceneKit PBR 物理高光",
                        isOn: Binding(
                            get: { vm.usePbr3D },
                            set: { enabled in vm.mutateDocument { $0["materialRenderMode"] = enabled ? "pbr3d" : "classic2d" } }
                        )
                    )

                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 4), GridItem(.flexible(), spacing: 4), GridItem(.flexible(), spacing: 4)], spacing: 4) {
                        ForEach(fixingPositionOptions) { opt in
                            StudioChipButton(opt.label, isSelected: vm.stringValue("photowall", "fixing", default: "center") == opt.id) {
                                vm.setNestedValue("photowall", "fixing", opt.id)
                            }
                        }
                    }

                    HStack {
                        StudioSegmentedControl(
                            options: [.init(id: false, label: "单选"), .init(id: true, label: "混搭")],
                            selection: Binding(
                                get: { vm.boolValue("photowall", "fastenerMix", default: true) },
                                set: { vm.setNestedValue("photowall", "fastenerMix", $0) }
                            )
                        )
                        Button("全选") {
                            vm.setNestedValue("photowall", "fastenerMix", true)
                            vm.setNestedValue("photowall", "selectedFasteners", vm.catalog.fasteners.map(\.id))
                        }.controlSize(.small)
                    }

                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                        ForEach(vm.catalog.fasteners) { f in
                            let active = mixOn ? pool.contains(f.id) : (vm.stringValue("photowall", "fastener", default: "washiTape") == f.id)
                            let tint = vm.stringValue("photowall", "fastenerColor", default: "#E8C6C0")
                            StudioThumbnailTile(title: f.label, subtitle: f.jpLabel, isSelected: active) {
                                if mixOn {
                                    vm.togglePoolItem("photowall", "selectedFasteners", item: f.id)
                                } else {
                                    vm.setNestedValue("photowall", "fastener", f.id)
                                }
                            } preview: {
                                let pbr = vm.usePbr3D
                                NativeSwatchImageView(cacheKey: "fas|\(f.id)|\(tint)|\(pbr ? 1 : 0)", fallbackHex: "#E4DFD5", height: 54) {
                                    YohakuEngineAPI.renderFastenerSwatch(fastener: f.id, tintHex: tint, usePbr3D: pbr, width: 240, height: 144)
                                }
                            }
                        }
                    }

                    Text("和纸胶带色盘").font(.system(size: 10)).foregroundStyle(.secondary)
                    StudioColorSwatchRow(
                        items: vm.catalog.washiTapeColors.map { .init(id: $0.id, name: $0.label, hex: $0.hex) },
                        selectedHex: vm.stringValue("photowall", "fastenerColor", default: "#E8C6C0")
                    ) { hex in vm.setNestedValue("photowall", "fastenerColor", hex) }
                }

            case .light:
                StudioSectionCard("物理投影") {
                    StudioSliderRow("悬空高度", value: Binding(
                        get: { vm.doubleValue("photowall", "shadowElevation", default: 1.0) },
                        set: { vm.setNestedValueLive("photowall", "shadowElevation", $0) }
                    ), in: 0...2.0, onCommit: { vm.recomputeLayoutAndRender() })
                    StudioSliderRow("阴影柔化", value: Binding(
                        get: { vm.doubleValue("photowall", "shadowSoftness", default: 1.1) },
                        set: { vm.setNestedValueLive("photowall", "shadowSoftness", $0) }
                    ), in: 0.3...2.2, onCommit: { vm.recomputeLayoutAndRender() })
                    StudioSliderRow("投影暖度", value: Binding(
                        get: { vm.doubleValue("photowall", "shadowWarmth", default: 0.65) },
                        set: { vm.setNestedValueLive("photowall", "shadowWarmth", $0) }
                    ), in: 0...1.0, onCommit: { vm.recomputeLayoutAndRender() })
                    StudioSliderRow("光照角度", value: Binding(
                        get: { vm.doubleValue("photowall", "lightAngle", default: 132) },
                        set: { vm.setNestedValueLive("photowall", "lightAngle", $0) }
                    ), in: 0...360, valueText: { "\(Int($0))°" }, onCommit: { vm.recomputeLayoutAndRender() })
                }

                StudioSectionCard("环境光影预设", subtitle: "\(vm.catalog.atmospheres.count) 种") {
                    atmosphereControls
                }

            case .map:
                AtlasInspectorView(vm: vm, isWall: true)
            }
        }
    }

    @ViewBuilder
    private var atmosphereControls: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
            ForEach(vm.catalog.atmospheres) { a in
                let active = vm.stringValue("atmosphere", "mode", default: "none") == a.id
                StudioThumbnailTile(title: a.label, subtitle: a.jpLabel, isSelected: active) {
                    vm.setNestedValue("atmosphere", "mode", a.id)
                } preview: {
                    NativeSwatchImageView(cacheKey: "atm|\(a.id)", fallbackHex: "#DDD8CE", height: 50) {
                        YohakuEngineAPI.renderAtmosphereSwatch(mode: a.id, width: 240, height: 144)
                    }
                }
            }
        }
        if vm.stringValue("atmosphere", "mode", default: "none") != "none" {
            StudioSliderRow("光影强度", value: Binding(
                get: { vm.doubleValue("atmosphere", "intensity", default: 0.48) },
                set: { vm.setNestedValueLive("atmosphere", "intensity", $0) }
            ), in: 0...1.0, onCommit: { vm.recomputeLayoutAndRender() })
            StudioSliderRow("光束角度", value: Binding(
                get: { vm.doubleValue("atmosphere", "angle", default: 132) },
                set: { vm.setNestedValueLive("atmosphere", "angle", $0) }
            ), in: 0...360, valueText: { "\(Int($0))°" }, onCommit: { vm.recomputeLayoutAndRender() })
            StudioSliderRow("光学柔焦", value: Binding(
                get: { vm.doubleValue("atmosphere", "softness", default: 0.85) },
                set: { vm.setNestedValueLive("atmosphere", "softness", $0) }
            ), in: 0.2...1.5, onCommit: { vm.recomputeLayoutAndRender() })
            StudioSliderRow("光线暖度", value: Binding(
                get: { vm.doubleValue("atmosphere", "warmth", default: 0.66) },
                set: { vm.setNestedValueLive("atmosphere", "warmth", $0) }
            ), in: 0...1.0, onCommit: { vm.recomputeLayoutAndRender() })
        }
    }

    // MARK: - Other 6 Templates

    private var standardInspector: some View {
        StudioSectionCard("标准极简拼图参数") {
            StudioSegmentedControl(
                options: [.init(id: "rect", label: "矩形"), .init(id: "rounded", label: "圆角"), .init(id: "circle", label: "圆形")],
                selection: Binding(
                    get: { vm.stringValue("standard", "tileShape", default: "rect") },
                    set: { vm.setNestedValue("standard", "tileShape", $0) }
                )
            )
            StudioSliderRow("网格间距", value: Binding(get: { vm.doubleValue("standard", "gap", default: 16) }, set: { vm.setNestedValueLive("standard", "gap", $0) }), in: 0...80, onCommit: { vm.recomputeLayoutAndRender() })
            StudioSliderRow("画布留白", value: Binding(get: { vm.doubleValue("standard", "padding", default: 36) }, set: { vm.setNestedValueLive("standard", "padding", $0) }), in: 0...160, onCommit: { vm.recomputeLayoutAndRender() })
            StudioSliderRow("圆角半径", value: Binding(get: { vm.doubleValue("standard", "cornerRadius", default: 6) }, set: { vm.setNestedValueLive("standard", "cornerRadius", $0) }), in: 0...60, onCommit: { vm.recomputeLayoutAndRender() })
            StudioSliderRow("羽化融合", value: Binding(get: { vm.doubleValue("standard", "feather", default: 0) }, set: { vm.setNestedValueLive("standard", "feather", $0) }), in: 0...40, onCommit: { vm.recomputeLayoutAndRender() })
            StudioSliderRow("描边宽度", value: Binding(get: { vm.doubleValue("standard", "borderWidth", default: 0) }, set: { vm.setNestedValueLive("standard", "borderWidth", $0) }), in: 0...24, onCommit: { vm.recomputeLayoutAndRender() })
            StudioSwitchRow("等大色票格", isOn: Binding(get: { vm.boolValue("standard", "uniform") }, set: { vm.setNestedValue("standard", "uniform", $0) }))
            ColorPicker("底色", selection: hexBinding("standard", "bgColor", default: "#F6F2EA")).font(.system(size: 11))
            ColorPicker("描边色", selection: hexBinding("standard", "borderColor", default: "#FFFFFF")).font(.system(size: 11))
        }
    }

    private var filmInspector: some View {
        VStack(spacing: 10) {
            StudioSectionCard("胶卷样式与片基") {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 5), GridItem(.flexible(), spacing: 5)], spacing: 5) {
                    ForEach(vm.catalog.filmStyles) { fs in
                        StudioChipButton(fs.label, isSelected: vm.stringValue("film", "style", default: "kodak35") == fs.id) {
                            vm.setNestedValue("film", "style", fs.id)
                        }
                    }
                }

                StudioSegmentedControl(
                    options: [.init(id: "horizontal", label: "横卷"), .init(id: "vertical", label: "竖卷")],
                    selection: Binding(
                        get: { vm.stringValue("film", "orientation", default: "horizontal") },
                        set: { vm.setNestedValue("film", "orientation", $0) }
                    )
                )

                // 4 film stocks
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 4), spacing: 4) {
                    ForEach(["obsidian", "warmSepia", "softSlate", "ivoryLight"], id: \.self) { id in
                        let meta = vm.catalog.filmStocks?[id]
                        let active = vm.stringValue("film", "stockColor", default: "obsidian") == id
                        StudioThumbnailTile(title: meta?.label ?? id, isSelected: active, showCheckmark: false) {
                            vm.setNestedValue("film", "stockColor", id)
                        } preview: {
                            Color(hexString: meta?.base ?? "#1E1D1B").frame(height: 24)
                        }
                    }
                }
            }

            StudioSectionCard("暗盒实体与片头", subtitle: vm.usePbr3D ? "3D PBR" : "2D") {
                StudioSwitchRow(
                    "3D 实体暗盒 Beta",
                    isOn: Binding(
                        get: { vm.usePbr3D },
                        set: { enabled in vm.mutateDocument { $0["materialRenderMode"] = enabled ? "pbr3d" : "classic2d" } }
                    )
                )
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 6) {
                    ForEach(vm.catalog.filmCartridges) { c in
                        let active = vm.stringValue("film", "cartridge", default: "none") == c.id
                        let lip = vm.stringValue("film", "canisterPlacement", default: "end") == "start" ? "right" : "left"
                        StudioThumbnailTile(title: c.name, subtitle: "ISO \(c.iso ?? "")", isSelected: active) {
                            vm.setNestedValue("film", "cartridge", active ? "none" : c.id)
                        } preview: {
                            let pbr = vm.usePbr3D
                            NativeSwatchImageView(cacheKey: "can|\(c.id)|\(lip)|\(pbr ? 1 : 0)", fallbackHex: c.swatch?.first ?? "#2B2825", height: 64) {
                                YohakuEngineAPI.renderCanisterSwatch(stock: c.id, lipSide: lip, usePbr3D: pbr, width: 160, height: 180)
                            }
                        }
                    }
                }
                StudioSwitchRow("单卷连续贯通", isOn: Binding(get: { vm.boolValue("film", "singleRoll") }, set: { vm.setNestedValue("film", "singleRoll", $0) }))
                StudioSwitchRow("保留片头引导舌", isOn: Binding(get: { vm.boolValue("film", "leader") }, set: { vm.setNestedValue("film", "leader", $0) }))
                StudioSegmentedControl(
                    options: [.init(id: "start", label: "片头暗盒"), .init(id: "end", label: "片尾暗盒")],
                    selection: Binding(
                        get: { vm.stringValue("film", "canisterPlacement", default: "end") },
                        set: { vm.setNestedValue("film", "canisterPlacement", $0) }
                    )
                )
            }

            StudioSectionCard("暗房细节") {
                TextField("片边印记文字", text: Binding(get: { vm.stringValue("film", "filmLabel") }, set: { vm.setNestedValue("film", "filmLabel", $0) }))
                    .textFieldStyle(.roundedBorder).controlSize(.small)
                StudioSliderRow("条间距离", value: Binding(get: { vm.doubleValue("film", "stripGap", default: 24) }, set: { vm.setNestedValueLive("film", "stripGap", $0) }), in: 0...80, onCommit: { vm.recomputeLayoutAndRender() })
                StudioSliderRow("格间距离", value: Binding(get: { vm.doubleValue("film", "frameGap", default: 10) }, set: { vm.setNestedValueLive("film", "frameGap", $0) }), in: 0...40, onCommit: { vm.recomputeLayoutAndRender() })
                StudioSwitchRow("齿孔打孔", isOn: Binding(get: { vm.boolValue("film", "showSprockets", default: true) }, set: { vm.setNestedValue("film", "showSprockets", $0) }))
                StudioSwitchRow("片边胶片码", isOn: Binding(get: { vm.boolValue("film", "showEdgeCodes", default: true) }, set: { vm.setNestedValue("film", "showEdgeCodes", $0) }))
                StudioSwitchRow("逐格帧号", isOn: Binding(get: { vm.boolValue("film", "showFrameNumbers", default: true) }, set: { vm.setNestedValue("film", "showFrameNumbers", $0) }))
                StudioSwitchRow("DX 条码", isOn: Binding(get: { vm.boolValue("film", "showDxBarcode", default: true) }, set: { vm.setNestedValue("film", "showDxBarcode", $0) }))
                StudioSwitchRow("LED 灯箱辉光", isOn: Binding(get: { vm.boolValue("film", "lightboxGlow", default: true) }, set: { vm.setNestedValue("film", "lightboxGlow", $0) }))
                StudioSwitchRow("主角红铅笔圈记", isOn: Binding(get: { vm.boolValue("film", "heroGreasePencil", default: true) }, set: { vm.setNestedValue("film", "heroGreasePencil", $0) }))
                StudioSwitchRow("EXIF 印戳", isOn: Binding(get: { vm.boolValue("film", "showExifStamp", default: true) }, set: { vm.setNestedValue("film", "showExifStamp", $0) }))
                StudioSwitchRow("拍摄日期印记", isOn: Binding(get: { vm.boolValue("film", "showDateImprint", default: true) }, set: { vm.setNestedValue("film", "showDateImprint", $0) }))
            }
        }
    }

    private var galleryInspector: some View {
        VStack(spacing: 10) {
            StudioSectionCard("美术馆展厅") {
                TextField("展览标题", text: Binding(get: { vm.stringValue("gallery", "galleryTitle") }, set: { vm.setNestedValue("gallery", "galleryTitle", $0) })).textFieldStyle(.roundedBorder).controlSize(.small)
                TextField("展馆副标 / 场地", text: Binding(get: { vm.stringValue("gallery", "venue") }, set: { vm.setNestedValue("gallery", "venue", $0) })).textFieldStyle(.roundedBorder).controlSize(.small)
                ColorPicker("展墙漆色", selection: hexBinding("gallery", "wallColor", default: "#F2EFE8")).font(.system(size: 11))
                ColorPicker("衬卡纸色", selection: hexBinding("gallery", "matColor", default: "#FAF8F3")).font(.system(size: 11))
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 5), spacing: 4) {
                    ForEach(["oak", "walnut", "maple", "champagne", "matteBlack"], id: \.self) { id in
                        let meta = vm.catalog.galleryFrameMaterials[id]
                        let active = vm.stringValue("gallery", "frameMaterial", default: "oak") == id
                        StudioThumbnailTile(title: meta?.label ?? id, isSelected: active, showCheckmark: false) {
                            vm.setNestedValue("gallery", "frameMaterial", id)
                        } preview: {
                            Color(hexString: meta?.outer ?? "#B8976F").frame(height: 22)
                        }
                    }
                }
                Picker("铭牌字段", selection: Binding(get: { vm.stringValue("gallery", "captionMode", default: "camera") }, set: { vm.setNestedValue("gallery", "captionMode", $0) })) {
                    Text("相机型号").tag("camera")
                    Text("拍摄日期").tag("date")
                    Text("地点名称").tag("place")
                    Text("城市").tag("city")
                    Text("曝光参数").tag("settings")
                    Text("经纬度").tag("gps")
                }.controlSize(.small)
                StudioSliderRow("射灯强度", value: Binding(get: { vm.doubleValue("gallery", "spotlightIntensity", default: 0.5) }, set: { vm.setNestedValueLive("gallery", "spotlightIntensity", $0) }), in: 0...1.2, onCommit: { vm.recomputeLayoutAndRender() })
                StudioSliderRow("画框衬宽", value: Binding(get: { vm.doubleValue("gallery", "matWidth", default: 1.05) }, set: { vm.setNestedValueLive("gallery", "matWidth", $0) }), in: 0.4...2.0, onCommit: { vm.recomputeLayoutAndRender() })
                StudioSliderRow("作品间距", value: Binding(get: { vm.doubleValue("gallery", "gap", default: 32) }, set: { vm.setNestedValueLive("gallery", "gap", $0) }), in: 8...96, onCommit: { vm.recomputeLayoutAndRender() })
                StudioSwitchRow("木质护墙板", isOn: Binding(get: { vm.boolValue("gallery", "showWainscot", default: true) }, set: { vm.setNestedValue("gallery", "showWainscot", $0) }))
                StudioSwitchRow("展品铭牌", isOn: Binding(get: { vm.boolValue("gallery", "showPlacards", default: true) }, set: { vm.setNestedValue("gallery", "showPlacards", $0) }))
            }
            AtlasInspectorView(vm: vm, isWall: false)
        }
    }

    private var postcardInspector: some View {
        StudioSectionCard("旅途明信片簿") {
            StudioSegmentedControl(
                options: [.init(id: "airmail", label: "航空边"), .init(id: "linenCream", label: "棉纸边"), .init(id: "classicDouble", label: "双线框")],
                selection: Binding(get: { vm.stringValue("postcard", "borderStyle", default: "airmail") }, set: { vm.setNestedValue("postcard", "borderStyle", $0) })
            )
            TextField("邮戳文本", text: Binding(get: { vm.stringValue("postcard", "postmarkText") }, set: { vm.setNestedValue("postcard", "postmarkText", $0) })).textFieldStyle(.roundedBorder).controlSize(.small)
            StudioSwitchRow("显示邮戳", isOn: Binding(get: { vm.boolValue("postcard", "showPostmark", default: true) }, set: { vm.setNestedValue("postcard", "showPostmark", $0) }))
            StudioSwitchRow("显示邮票齿孔", isOn: Binding(get: { vm.boolValue("postcard", "showStampCorner", default: true) }, set: { vm.setNestedValue("postcard", "showStampCorner", $0) }))
            StudioSliderRow("卡片间距", value: Binding(get: { vm.doubleValue("postcard", "gap", default: 24) }, set: { vm.setNestedValueLive("postcard", "gap", $0) }), in: 4...80, onCommit: { vm.recomputeLayoutAndRender() })
            StudioSliderRow("倾斜幅度", value: Binding(get: { vm.doubleValue("postcard", "rotationJitter", default: 2) }, set: { vm.setNestedValueLive("postcard", "rotationJitter", $0) }), in: 0...12, onCommit: { vm.recomputeLayoutAndRender() })
        }
    }

    private var zineInspector: some View {
        StudioSectionCard("画册杂志排印") {
            StudioSegmentedControl(
                options: [.init(id: "classic", label: "经典"), .init(id: "index", label: "索引"), .init(id: "panorama", label: "全景"), .init(id: "columns", label: "分栏")],
                selection: Binding(get: { vm.stringValue("zine", "spread", default: "classic") }, set: { vm.setNestedValue("zine", "spread", $0) })
            )
            StudioSegmentedControl(
                options: [.init(id: "premium", label: "精装"), .init(id: "brutus", label: "Brutus"), .init(id: "kinfolk", label: "Kinfolk")],
                selection: Binding(get: { vm.stringValue("zine", "edition", default: "premium") }, set: { vm.setNestedValue("zine", "edition", $0) })
            )
            TextField("刊头主标题", text: Binding(get: { vm.stringValue("zine", "mastheadTitle") }, set: { vm.setNestedValue("zine", "mastheadTitle", $0) })).textFieldStyle(.roundedBorder).controlSize(.small)
            TextField("副标题", text: Binding(get: { vm.stringValue("zine", "mastheadSubtitle") }, set: { vm.setNestedValue("zine", "mastheadSubtitle", $0) })).textFieldStyle(.roundedBorder).controlSize(.small)
            TextField("刊号", text: Binding(get: { vm.stringValue("zine", "issue") }, set: { vm.setNestedValue("zine", "issue", $0) })).textFieldStyle(.roundedBorder).controlSize(.small)
            ColorPicker("纸页底色", selection: hexBinding("zine", "bgColor", default: "#F7F4ED")).font(.system(size: 11))
            ColorPicker("主题强调色", selection: hexBinding("zine", "accentColor", default: "#6E7D71")).font(.system(size: 11))
            StudioSliderRow("大图跨页频率", value: Binding(get: { vm.doubleValue("zine", "heroFrequency", default: 1.0) }, set: { vm.setNestedValueLive("zine", "heroFrequency", $0) }), in: 0...2.0, onCommit: { vm.recomputeLayoutAndRender() })
            StudioSwitchRow("显示刊头", isOn: Binding(get: { vm.boolValue("zine", "showMasthead", default: true) }, set: { vm.setNestedValue("zine", "showMasthead", $0) }))
            StudioSwitchRow("月份章节线", isOn: Binding(get: { vm.boolValue("zine", "showChapterHeaders", default: true) }, set: { vm.setNestedValue("zine", "showChapterHeaders", $0) }))
        }
    }

    private var calendarInspector: some View {
        StudioSectionCard("十二月编年历") {
            TextField("年份标题", text: Binding(get: { vm.stringValue("calendar", "yearTitle") }, set: { vm.setNestedValue("calendar", "yearTitle", $0) })).textFieldStyle(.roundedBorder).controlSize(.small)
            TextField("副标题", text: Binding(get: { vm.stringValue("calendar", "subtitle") }, set: { vm.setNestedValue("calendar", "subtitle", $0) })).textFieldStyle(.roundedBorder).controlSize(.small)
            StudioSegmentedControl(
                options: [.init(id: "none", label: "无框"), .init(id: "hairline", label: "细线"), .init(id: "card", label: "卡片")],
                selection: Binding(get: { vm.stringValue("calendar", "cardBorder", default: "hairline") }, set: { vm.setNestedValue("calendar", "cardBorder", $0) })
            )
            ColorPicker("纸底色", selection: hexBinding("calendar", "bgColor", default: "#F7F4EC")).font(.system(size: 11))
            ColorPicker("强调色", selection: hexBinding("calendar", "accentColor", default: "#4A6274")).font(.system(size: 11))
            StudioSliderRow("月份间距", value: Binding(get: { vm.doubleValue("calendar", "cellGap", default: 26) }, set: { vm.setNestedValueLive("calendar", "cellGap", $0) }), in: 6...64, onCommit: { vm.recomputeLayoutAndRender() })
            StudioSliderRow("照片间距", value: Binding(get: { vm.doubleValue("calendar", "gap", default: 8) }, set: { vm.setNestedValueLive("calendar", "gap", $0) }), in: 0...28, onCommit: { vm.recomputeLayoutAndRender() })
            StudioSliderRow("外边距", value: Binding(get: { vm.doubleValue("calendar", "margin", default: 72) }, set: { vm.setNestedValueLive("calendar", "margin", $0) }), in: 24...140, onCommit: { vm.recomputeLayoutAndRender() })
            StudioSwitchRow("年份页眉", isOn: Binding(get: { vm.boolValue("calendar", "showYearHeader", default: true) }, set: { vm.setNestedValue("calendar", "showYearHeader", $0) }))
            StudioSwitchRow("保留空月份", isOn: Binding(get: { vm.boolValue("calendar", "showEmptyMonths", default: true) }, set: { vm.setNestedValue("calendar", "showEmptyMonths", $0) }))
            StudioSwitchRow("和风月份名", isOn: Binding(get: { vm.boolValue("calendar", "showJapaneseMonths") }, set: { vm.setNestedValue("calendar", "showJapaneseMonths", $0) }))
            StudioSwitchRow("显示照片计数", isOn: Binding(get: { vm.boolValue("calendar", "showMonthCounts", default: true) }, set: { vm.setNestedValue("calendar", "showMonthCounts", $0) }))
        }
    }

    @ViewBuilder
    private func thumbView(for p: PhotoAssetModel) -> some View {
        AsyncThumbImage(url: vm.thumbnail320URL(for: p.id), fallbackHex: p.dominantHex)
    }

    private func hexBinding(_ section: String, _ key: String, default fallback: String) -> Binding<Color> {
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

#Preview("Material Inspector") {
    ScrollView {
        MaterialInspectorView(vm: PreviewFixtures.makePreviewViewModel())
            .padding(10)
    }
    .frame(width: 318, height: 760)
    .background(YohakuTheme.canvasDesk)
}

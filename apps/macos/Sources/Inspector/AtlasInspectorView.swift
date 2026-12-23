import SwiftUI
import AppKit
import YohakuCoreBridge
import YohakuDesignSystem

struct AtlasInspectorView: View {
    @Bindable var vm: StudioViewModel
    let isWall: Bool

    @State private var pickedCoord: GpsCoordModel?
    @State private var placeName = ""
    @State private var placeLat = ""
    @State private var placeLng = ""
    @State private var placeRadius: Double = 2.0

    private var secKey: String { isWall ? "photowall" : "gallery" }
    private var showRoute: Bool { vm.boolValue(secKey, "showRoute") }
    private var atlas: [String: Any] { vm.atlasDict() }

    private func str(_ key: String, _ def: String) -> String { (atlas[key] as? String) ?? def }
    private func dbl(_ key: String, _ def: Double) -> Double { (atlas[key] as? NSNumber)?.doubleValue ?? def }
    private func bl(_ key: String, _ def: Bool) -> Bool { (atlas[key] as? Bool) ?? def }

    var body: some View {
        StudioSectionCard(isWall ? "地图贴纸" : "足迹地图", subtitle: "旅の足跡") {
            let placesRes = vm.cachedAtlasPlaces
            StudioSwitchRow(
                isWall ? "把地图贴上墙" : "绘制足迹地图",
                note: placesRes.locatedCount > 0 ? "\(placesRes.locatedCount) 张有定位 · 点击地图取点" : "暂无定位，可手动添加地点",
                isOn: Binding(
                    get: { showRoute },
                    set: { on in
                        vm.mutateDocument { doc in
                            var sec = (doc[secKey] as? [String: Any]) ?? [:]
                            sec["showRoute"] = on
                            if sec["atlas"] == nil {
                                sec["atlas"] = ["mode": "thread", "lettering": "bilingual"]
                            }
                            doc[secKey] = sec
                        }
                        if on { vm.refreshAtlasProofAsync() }
                    }
                )
            )

            if showRoute {
                // Live clickable Atlas proof image (loaded asynchronously off MainActor)
                GeometryReader { geo in
                    Group {
                        if let proof = vm.cachedAtlasProofImage {
                            Image(nsImage: proof)
                                .resizable()
                                .aspectRatio(contentMode: .fit)
                        } else {
                            RoundedRectangle(cornerRadius: 6)
                                .fill(Color(hex: 0xF3F0E8))
                                .overlay(Text("生成足迹地图校样…").font(.caption).foregroundStyle(.secondary))
                        }
                    }
                    .frame(width: geo.size.width, height: geo.size.height)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(YohakuTheme.hairline, lineWidth: 0.7))
                    .contentShape(Rectangle())
                    .onTapGesture { loc in
                        let nx = loc.x / max(1, geo.size.width)
                        let ny = loc.y / max(1, geo.size.height)
                        if let g = vm.atlasMapPick(normX: nx, normY: ny) {
                            pickedCoord = g
                            placeLat = String(format: "%.5f", g.lat)
                            placeLng = String(format: "%.5f", g.lng)
                            vm.showToast(String(format: "已取点 %.4f, %.4f", g.lat, g.lng))
                        }
                    }
                }
                .frame(height: 150)
                .task(id: "\(vm.styleId)|\(vm.photos.count)|\(showRoute)") {
                    vm.refreshAtlasProofAsync()
                }

                // Accordion 1: Base & Drawing mode
                StudioAccordion("底图与画法", initiallyExpanded: true) {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 5), spacing: 4) {
                        ForEach([("street", "街区"), ("minimal", "极简"), ("terrain", "地形"), ("outline", "线描"), ("admin", "行政区")], id: \.0) { id, label in
                            let active = str("base", "street") == id
                            StudioThumbnailTile(title: label, isSelected: active, showCheckmark: false) {
                                vm.setAtlasValue("base", id)
                            } preview: {
                                ZStack {
                                    Color(hex: 0xF6F4EA)
                                    if id == "terrain" {
                                        Path { p in
                                            p.move(to: CGPoint(x: 0, y: 18)); p.addQuadCurve(to: CGPoint(x: 42, y: 12), control: CGPoint(x: 20, y: 4))
                                            p.move(to: CGPoint(x: 0, y: 24)); p.addQuadCurve(to: CGPoint(x: 42, y: 19), control: CGPoint(x: 20, y: 11))
                                        }.stroke(Color(hex: 0x718579), lineWidth: 1)
                                    } else {
                                        if id == "street" {
                                            Rectangle().fill(Color(hex: 0xCED9BD)).frame(width: 16, height: 12).offset(x: -10, y: -6)
                                        }
                                        Path { p in
                                            p.move(to: CGPoint(x: 0, y: 22)); p.addCurve(to: CGPoint(x: 44, y: 6), control1: CGPoint(x: 14, y: 19), control2: CGPoint(x: 28, y: 8))
                                        }.stroke(id == "outline" ? Color(hex: 0x4E605D) : Color(hex: 0xACC8CB), lineWidth: id == "minimal" ? 6 : (id == "outline" ? 1.5 : 3))
                                    }
                                    Circle().fill(Color(hex: 0xBD5942)).frame(width: 4, height: 4)
                                }.frame(height: 26)
                            }
                        }
                    }

                    StudioSegmentedControl(
                        options: [.init(id: "route", label: "行程连线"), .init(id: "dots", label: "地点标记"), .init(id: "heat", label: "热力")],
                        selection: Binding(
                            get: {
                                let m = str("mode", "route")
                                return m == "thread" ? "route" : (m == "cities" ? "dots" : m)
                            },
                            set: { vm.setAtlasValue("mode", $0) }
                        )
                    )

                    StudioSwitchRow("棉线缠绕", isOn: Binding(
                        get: { str("mode", "route") == "thread" },
                        set: { vm.setAtlasValue("mode", $0 ? "thread" : "route") }
                    ))
                    StudioSwitchRow("立体图钉", isOn: Binding(
                        get: { bl("pins", str("mode", "route") == "thread") },
                        set: { vm.setAtlasValue("pins", $0) }
                    ))
                    if bl("pins", false) {
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 3), spacing: 4) {
                            ForEach([("brass", "黄铜钉"), ("red", "朱漆钉"), ("silver", "雾银钉"), ("wood", "榉木"), ("porcelain", "白瓷"), ("glass", "琉璃")], id: \.0) { id, label in
                                StudioChipButton(label, isSelected: str("pinMetal", "brass") == id) {
                                    vm.setAtlasValue("pinMetal", id)
                                }
                            }
                        }
                    }

                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 4), spacing: 4) {
                        ForEach([("jade", "浅葱", 0xDCE6E1), ("sand", "砂岩", 0xEDE2CF), ("ink", "水墨", 0xDCDAD6), ("night", "夜航", 0x262E3A)], id: \.0) { id, label, hex in
                            StudioThumbnailTile(title: label, isSelected: str("theme", "jade") == id, showCheckmark: false) {
                                vm.setAtlasValue("theme", id)
                            } preview: {
                                Color(hex: UInt32(hex)).frame(height: 22)
                            }
                        }
                    }
                }

                // Accordion 2: View & Framing
                StudioAccordion("视角与构图") {
                    StudioSliderRow("缩放范围", value: Binding(get: { dbl("range", 1.0) }, set: { vm.setAtlasValue("range", $0) }), in: 0.4...3.0)
                    StudioSliderRow("旋转角度", value: Binding(get: { dbl("rotation", 0) }, set: { vm.setAtlasValue("rotation", $0) }), in: -180...180, valueText: { "\(Int($0))°" })
                    StudioSliderRow("横宽比", value: Binding(get: { dbl("ratio", isWall ? 1.7 : 2.38) }, set: { vm.setAtlasValue("ratio", $0) }), in: 0.8...3.2)
                    StudioSliderRow("尺寸占比", value: Binding(get: { dbl("size", isWall ? 0.43 : 0.31) }, set: { vm.setAtlasValue("size", $0) }), in: 0.18...0.75)
                    StudioSegmentedControl(
                        options: [.init(id: "plain", label: "素边"), .init(id: "keyline", label: "细框"), .init(id: "double", label: "双线"), .init(id: "oak", label: "木框")],
                        selection: Binding(get: { str("border", "keyline") }, set: { vm.setAtlasValue("border", $0) })
                    )
                    StudioSwitchRow("经纬网格", isOn: Binding(get: { bl("grid", true) }, set: { vm.setAtlasValue("grid", $0) }))
                    StudioSwitchRow("指北针", isOn: Binding(get: { bl("compass", true) }, set: { vm.setAtlasValue("compass", $0) }))
                    StudioSwitchRow("比例尺", isOn: Binding(get: { bl("showScale", true) }, set: { vm.setAtlasValue("showScale", $0) }))
                }

                // Accordion 3: Labels & Cities
                StudioAccordion("地名与标题") {
                    TextField("地图标题", text: Binding(get: { str("title", "") }, set: { vm.setAtlasValue("title", $0) }))
                        .textFieldStyle(.roundedBorder).controlSize(.small)
                    StudioSwitchRow("显示标题", isOn: Binding(get: { bl("showTitle", true) }, set: { vm.setAtlasValue("showTitle", $0) }))
                    StudioSwitchRow("显示地名标签", isOn: Binding(get: { bl("labels", true) }, set: { vm.setAtlasValue("labels", $0) }))
                    StudioSwitchRow("英文对照", isOn: Binding(get: { bl("english", true) }, set: { vm.setAtlasValue("english", $0) }))
                    StudioSliderRow("字号比例", value: Binding(get: { dbl("labelSize", 1.0) }, set: { vm.setAtlasValue("labelSize", $0) }), in: 0.6...1.8)
                    if !placesRes.recognized.isEmpty {
                        Text("已识别城市（点击隐藏/恢复）").font(.system(size: 9.5)).foregroundStyle(.secondary)
                        let excluded = Set((atlas["excludedCities"] as? [String]) ?? [])
                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 4) {
                            ForEach(placesRes.recognized.prefix(10)) { city in
                                let hidden = excluded.contains(city.id)
                                StudioChipButton("\(city.displayName) (\(city.count))", isSelected: !hidden) {
                                    var next = excluded
                                    if hidden { next.remove(city.id) } else { next.insert(city.id) }
                                    vm.setAtlasValue("excludedCities", Array(next))
                                }
                            }
                        }
                    }
                }

                // Accordion 4: Custom Places Editor
                StudioAccordion("自定义地点") {
                    TextField("地点名称（如 海边书店）", text: $placeName).textFieldStyle(.roundedBorder).controlSize(.small)
                    HStack {
                        TextField("纬度", text: $placeLat).textFieldStyle(.roundedBorder).controlSize(.small)
                        TextField("经度", text: $placeLng).textFieldStyle(.roundedBorder).controlSize(.small)
                    }
                    StudioSliderRow("归入范围", value: $placeRadius, in: 0...30, step: 0.25, valueText: { String(format: "%.2f km", $0) })
                    Button("添加地点") {
                        guard !placeName.trimmingCharacters(in: .whitespaces).isEmpty,
                              let lat = Double(placeLat), let lng = Double(placeLng),
                              abs(lat) <= 90, abs(lng) <= 180 else { return }
                        var places = (atlas["places"] as? [[String: Any]]) ?? []
                        places.append([
                            "id": "place-\(UUID().uuidString.prefix(8))",
                            "name": placeName.trimmingCharacters(in: .whitespaces),
                            "lat": lat, "lng": lng, "radius": placeRadius,
                        ])
                        vm.setAtlasValue("places", places)
                        placeName = ""; placeLat = ""; placeLng = ""
                    }
                    .controlSize(.small)
                    .disabled(placeName.trimmingCharacters(in: .whitespaces).isEmpty || Double(placeLat) == nil || Double(placeLng) == nil)
                }
            }
        }
    }
}

#Preview("Atlas Inspector") {
    AtlasInspectorView(vm: PreviewFixtures.makePreviewViewModel(), isWall: true)
        .padding()
        .frame(width: 318)
        .background(YohakuTheme.canvasDesk)
}

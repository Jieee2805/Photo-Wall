import SwiftUI
import AppKit
import YohakuCoreBridge
import YohakuDesignSystem

struct StickerInspectorView: View {
    @Bindable var vm: StudioViewModel

    private var stickers: [[String: Any]] { vm.stickersArray }
    private var selected: [String: Any]? {
        guard let id = vm.selectedStickerId else { return nil }
        return stickers.first(where: { ($0["id"] as? String) == id })
    }

    var body: some View {
        StudioAccordion("自由贴纸 / 票根 / 印章 / 题字", badge: stickers.isEmpty ? nil : "\(stickers.count) 个", initiallyExpanded: !stickers.isEmpty || vm.selectedStickerId != nil) {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 5), GridItem(.flexible(), spacing: 5)], spacing: 5) {
                ForEach(vm.catalog.stickers) { tpl in
                    Button {
                        vm.addSticker(from: tpl)
                    } label: {
                        Text("+ \(tpl.label)")
                            .font(.system(size: 10.5, weight: .medium))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 6)
                            .background(YohakuTheme.subtleSurface, in: RoundedRectangle(cornerRadius: 7))
                            .overlay(RoundedRectangle(cornerRadius: 7).stroke(YohakuTheme.hairline, lineWidth: 0.6))
                            .contentShape(RoundedRectangle(cornerRadius: 7))
                    }
                    .buttonStyle(StudioPressButtonStyle(cornerRadius: 7))
                }
            }

            if !stickers.isEmpty {
                Text("已放置元素（Delete 删除）").font(.system(size: 9.5)).foregroundStyle(.secondary)
                ForEach(stickers, id: \.idForEachKey) { stk in
                    let id = (stk["id"] as? String) ?? ""
                    let active = id == vm.selectedStickerId
                    Button {
                        vm.selectedStickerId = id
                        vm.selectedPhotoId = nil
                    } label: {
                        HStack {
                            Text((stk["title"] as? String) ?? (stk["kind"] as? String) ?? "贴纸")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(active ? Color.accentColor : .primary)
                                .lineLimit(1)
                            Spacer()
                            Text((stk["variant"] as? String) ?? "")
                                .font(.system(size: 9.5))
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(active ? Color.accentColor.opacity(0.12) : YohakuTheme.subtleSurface, in: RoundedRectangle(cornerRadius: 6))
                        .contentShape(RoundedRectangle(cornerRadius: 6))
                    }
                    .buttonStyle(StudioPressButtonStyle(cornerRadius: 6, hoverHighlight: !active))
                }
            }

            if let sel = selected, let id = sel["id"] as? String {
                VStack(alignment: .leading, spacing: 7) {
                    HStack {
                        Text("编辑选中元素").font(.system(size: 11, weight: .semibold))
                        Spacer()
                        Button { vm.bringStickerToFront(id: id) } label: { Image(systemName: "square.3.layers.3d.top.filled") }.buttonStyle(.plain)
                        Button { vm.duplicateSticker(id: id) } label: { Image(systemName: "plus.square.on.square") }.buttonStyle(.plain)
                        Button { vm.deleteSticker(id: id) } label: { Image(systemName: "trash").foregroundStyle(.red) }.buttonStyle(.plain)
                    }

                    TextField("主标题", text: Binding(
                        get: { (sel["title"] as? String) ?? "" },
                        set: { vm.updateSticker(id: id, changes: ["title": $0], pushHistory: false) }
                    )).textFieldStyle(.roundedBorder).controlSize(.small)

                    TextField("副标题 / 日期", text: Binding(
                        get: { (sel["subtitle"] as? String) ?? "" },
                        set: { vm.updateSticker(id: id, changes: ["subtitle": $0], pushHistory: false) }
                    )).textFieldStyle(.roundedBorder).controlSize(.small)

                    if let kind = sel["kind"] as? String, kind == "ticket" || kind == "note" {
                        TextField("多行正文", text: Binding(
                            get: { (sel["body"] as? String) ?? "" },
                            set: { vm.updateSticker(id: id, changes: ["body": $0], pushHistory: false) }
                        ), axis: .vertical).textFieldStyle(.roundedBorder).controlSize(.small).lineLimit(2...4)
                    }

                    HStack {
                        ColorPicker("纸底", selection: stickerColor(id: id, key: "paperColor", fallback: "#FCF9F2"))
                        ColorPicker("墨色", selection: stickerColor(id: id, key: "inkColor", fallback: "#2B2825"))
                        ColorPicker("点缀", selection: stickerColor(id: id, key: "accentColor", fallback: "#4A6274"))
                    }.font(.system(size: 10))

                    StudioSliderRow("旋转角度", value: Binding(
                        get: { (sel["rotation"] as? NSNumber)?.doubleValue ?? 0 },
                        set: { vm.updateSticker(id: id, changes: ["rotation": $0], pushHistory: false) }
                    ), in: -180...180, step: 0.5, valueText: { String(format: "%.1f°", $0) })

                    StudioSliderRow("不透明度", value: Binding(
                        get: { (sel["opacity"] as? NSNumber)?.doubleValue ?? 1.0 },
                        set: { vm.updateSticker(id: id, changes: ["opacity": $0], pushHistory: false) }
                    ), in: 0.15...1.0, valueText: { "\(Int(round($0 * 100)))%" })
                }
                .padding(8)
                .background(YohakuTheme.subtleSurface.opacity(0.6), in: RoundedRectangle(cornerRadius: 8))
            }
        }
    }

    private func stickerColor(id: String, key: String, fallback: String) -> Binding<Color> {
        Binding(
            get: { Color(hexString: (selected?[key] as? String) ?? fallback) },
            set: { color in
                if let ns = NSColor(color).usingColorSpace(.sRGB) {
                    let hex = String(format: "#%02X%02X%02X", Int(ns.redComponent * 255), Int(ns.greenComponent * 255), Int(ns.blueComponent * 255))
                    vm.updateSticker(id: id, changes: [key: hex], pushHistory: false)
                }
            }
        )
    }
}

private extension Dictionary where Key == String, Value == Any {
    var idForEachKey: String { (self["id"] as? String) ?? UUID().uuidString }
}

#Preview("Sticker Inspector") {
    StickerInspectorView(vm: PreviewFixtures.makePreviewViewModel())
        .padding()
        .frame(width: 318)
        .background(YohakuTheme.canvasDesk)
}

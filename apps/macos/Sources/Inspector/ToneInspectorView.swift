import SwiftUI
import AppKit
import YohakuCoreBridge
import YohakuDesignSystem
import YohakuEngine

struct ToneInspectorView: View {
    @Bindable var vm: StudioViewModel

    private var samplePhotoPath: String? {
        if let sel = vm.selectedPhotoId, let a = vm.photos.first(where: { $0.id == sel && !$0.filePath.isEmpty }) {
            return a.filePath
        }
        return vm.photos.first(where: { !$0.filePath.isEmpty })?.filePath
    }

    var body: some View {
        VStack(spacing: 10) {
            // 1. Selected photo local crop & grade
            if let selId = vm.selectedPhotoId,
               let asset = vm.photos.first(where: { $0.id == selId }),
               let item = vm.placed.first(where: { $0.photoId == selId }) {
                let local = vm.localGradeDict(for: selId)
                StudioSectionCard("单张 · 裁切与调色", subtitle: asset.fileName) {
                    StudioSliderRow("取景缩放", value: Binding(
                        get: { item.cropZoom },
                        set: { vm.updatePhotoOverride(id: selId, changes: ["cropZoom": $0], pushHistory: false) }
                    ), in: 1.0...3.0, valueText: { String(format: "%.2f×", $0) })
                    StudioSliderRow("水平裁切 X", value: Binding(
                        get: { item.cropX },
                        set: { vm.updatePhotoOverride(id: selId, changes: ["cropX": $0], pushHistory: false) }
                    ), in: -1...1)
                    StudioSliderRow("垂直裁切 Y", value: Binding(
                        get: { item.cropY },
                        set: { vm.updatePhotoOverride(id: selId, changes: ["cropY": $0], pushHistory: false) }
                    ), in: -1...1)

                    Divider()
                    ForEach([("exposure", "曝光"), ("contrast", "对比"), ("highlights", "高光"), ("shadows", "阴影"), ("temperature", "色温"), ("saturation", "饱和")], id: \.0) { key, label in
                        StudioSliderRow(label, value: Binding(
                            get: { local[key] ?? 0 },
                            set: { vm.updateLocalGrade(photoId: selId, key: key, value: $0, commit: false) }
                        ), in: -1...1, onCommit: { vm.recomputeLayoutAndRender() })
                    }

                    HStack {
                        Button("重置裁切") { vm.updatePhotoOverride(id: selId, changes: ["cropX": nil, "cropY": nil, "cropZoom": nil]) }.controlSize(.small)
                        Button("重置局部色") { vm.resetLocalGrade(photoId: selId) }.controlSize(.small)
                    }
                }
            }

            // 2. Compare Original button (\)
            Button {
                vm.hdrPassthrough.toggle()
                if vm.hdrPassthrough { vm.ensureSplitBuffersForTone() }
            } label: {
                Label(vm.hdrPassthrough ? "正在对比原片（点击恢复）" : "对比原片（快捷键 \\）", systemImage: vm.hdrPassthrough ? "eye.slash" : "eye")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .tint(vm.hdrPassthrough ? .blue : nil)

            // 3. Smart Auto-Balance
            let plan = vm.cachedPlanGrades
            StudioSectionCard("智能均衡", subtitle: "影调/色温") {
                HStack(spacing: 5) {
                    StudioChipButton("轻柔", isSelected: false) {
                        vm.setNestedValue("tone", "autoBalance", 0.35)
                        vm.setNestedValue("tone", "autoLift", 0.28)
                        vm.setNestedValue("tone", "autoColor", 0.30)
                    }
                    StudioChipButton("均衡", isSelected: false) {
                        vm.setNestedValue("tone", "autoBalance", 0.65)
                        vm.setNestedValue("tone", "autoLift", 0.55)
                        vm.setNestedValue("tone", "autoColor", 0.50)
                    }
                    StudioChipButton("关", isSelected: false) {
                        vm.setNestedValue("tone", "autoBalance", 0.0)
                        vm.setNestedValue("tone", "autoLift", 0.0)
                        vm.setNestedValue("tone", "autoColor", 0.0)
                    }
                }
                StudioSliderRow("曝光对齐", value: liveToneBinding("autoBalance"), in: 0...1, onCommit: { vm.recomputeLayoutAndRender() })
                StudioSliderRow("暗部提亮", value: liveToneBinding("autoLift"), in: 0...1, onCommit: { vm.recomputeLayoutAndRender() })
                StudioSliderRow("色温归一", value: liveToneBinding("autoColor"), in: 0...1, onCommit: { vm.recomputeLayoutAndRender() })
                if plan.lifted > 0 || plan.recovered > 0 {
                    Text("自动校正：提亮 \(plan.lifted) 张 · 高光压回 \(plan.recovered) 张")
                        .font(.system(size: 9.5))
                        .foregroundStyle(.secondary)
                }
            }

            // 4. HDR Brightness Balance & SDR Highlight Expansion
            StudioSectionCard("HDR 动态范围匹配") {
                StudioSliderRow("HDR 亮度均衡", value: liveToneBinding("hdrBalance"), in: 0...1, onCommit: { vm.recomputeLayoutAndRender() })
                StudioSliderRow("SDR 高光扩展", value: liveToneBinding("expandSDR"), in: 0...1, onCommit: { vm.recomputeLayoutAndRender() })
                if plan.hdrCount > 0 {
                    Text("HDR \(plan.hdrCount) 张 · 压低 \(plan.gainsDown) · 提亮 \(plan.gainsUp) · 目标 \(String(format: "%.1f×", plan.target))")
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
            }

            // 5. 12 Live LUT Photo Preview Thumbnails
            StudioSectionCard("胶片影调预设", subtitle: "\(vm.catalog.tonePresets.count) 款") {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                    ForEach(vm.catalog.tonePresets) { p in
                        let active = vm.stringValue("tone", "preset", default: "original") == p.id
                        StudioThumbnailTile(title: p.label, subtitle: p.jpLabel, isSelected: active) {
                            vm.setNestedValue("tone", "preset", p.id)
                        } preview: {
                            let toneData = presetToneJSON(presetId: p.id)
                            if let path = samplePhotoPath {
                                NativeSwatchImageView(cacheKey: "tone|\(p.id)|\(path)", fallbackHex: "#9AA6AC", height: 44) {
                                    YohakuEngineAPI.renderTonePresetSwatch(samplePhotoPath: path, toneJSON: toneData, width: 240, height: 128)
                                }
                            } else {
                                Color(hex: 0x9AA6AC).frame(height: 44)
                            }
                        }
                    }
                }
                StudioSliderRow("预设强度", value: liveToneBinding("strength", default: 0.65), in: 0...1.2, onCommit: { vm.recomputeLayoutAndRender() })
            }

            // 6. 10 Fine-tuning sliders (0ms live GPU tone drag!)
            StudioSectionCard("影调精修（实时 GPU 预览）") {
                StudioSliderRow("曝光", value: liveToneBinding("exposure"), in: -1.5...1.5, onEditingChange: { vm.isDraggingTone = $0 }, onCommit: { vm.setToneValueLive("exposure", vm.doubleValue("tone", "exposure"), commit: true) })
                StudioSliderRow("对比度", value: liveToneBinding("contrast"), in: -1...1, onEditingChange: { vm.isDraggingTone = $0 }, onCommit: { vm.setToneValueLive("contrast", vm.doubleValue("tone", "contrast"), commit: true) })
                StudioSliderRow("高光", value: liveToneBinding("highlights"), in: -1...1, onEditingChange: { vm.isDraggingTone = $0 }, onCommit: { vm.setToneValueLive("highlights", vm.doubleValue("tone", "highlights"), commit: true) })
                StudioSliderRow("阴影", value: liveToneBinding("shadows"), in: -1...1, onEditingChange: { vm.isDraggingTone = $0 }, onCommit: { vm.setToneValueLive("shadows", vm.doubleValue("tone", "shadows"), commit: true) })
                StudioSliderRow("色温", value: liveToneBinding("temperature"), in: -1...1, onEditingChange: { vm.isDraggingTone = $0 }, onCommit: { vm.setToneValueLive("temperature", vm.doubleValue("tone", "temperature"), commit: true) })
                StudioSliderRow("色调 Tint", value: liveToneBinding("tint"), in: -1...1, onEditingChange: { vm.isDraggingTone = $0 }, onCommit: { vm.setToneValueLive("tint", vm.doubleValue("tone", "tint"), commit: true) })
                StudioSliderRow("饱和度", value: liveToneBinding("saturation"), in: -1...1, onEditingChange: { vm.isDraggingTone = $0 }, onCommit: { vm.setToneValueLive("saturation", vm.doubleValue("tone", "saturation"), commit: true) })
                StudioSliderRow("暗部抬升", value: liveToneBinding("liftShadows"), in: 0...1, onEditingChange: { vm.isDraggingTone = $0 }, onCommit: { vm.setToneValueLive("liftShadows", vm.doubleValue("tone", "liftShadows"), commit: true) })
                StudioSliderRow("褪色 Fade", value: liveToneBinding("fade"), in: 0...1, onEditingChange: { vm.isDraggingTone = $0 }, onCommit: { vm.setToneValueLive("fade", vm.doubleValue("tone", "fade"), commit: true) })
                StudioSliderRow("胶片颗粒", value: liveToneBinding("grain"), in: 0...0.6, onEditingChange: { vm.isDraggingTone = $0 }, onCommit: { vm.setToneValueLive("grain", vm.doubleValue("tone", "grain"), commit: true) })

                Button("重置精修滑块") {
                    vm.mutateDocument { doc in
                        var t = (doc["tone"] as? [String: Any]) ?? [:]
                        for k in ["exposure", "contrast", "highlights", "shadows", "temperature", "tint", "saturation", "liftShadows", "fade", "grain"] {
                            t[k] = 0.0
                        }
                        doc["tone"] = t
                    }
                }
                .controlSize(.small)
                .frame(maxWidth: .infinity)
            }

            // 7. Hardware XDR HDR Card
            StudioSectionCard("硬件原生 XDR HDR") {
                StudioSwitchRow("启用真 HDR 输出", note: "保留 ISO 21496-1 Gain Map", isOn: Binding(
                    get: { vm.hdrEnabled },
                    set: { vm.setNestedValue("tone", "hdrEnabled", $0) }
                ))
                StudioSwitchRow("屏幕 EDR 高亮预览", isOn: $vm.trueHdrPreview)
                StudioSliderRow(
                    "高光余量 Headroom",
                    value: liveToneBinding("hdrHeadroom", default: 3.0),
                    in: 1.0...6.0,
                    step: 0.1,
                    valueText: { String(format: "%.1f×", $0) },
                    onCommit: { vm.recomputeLayoutAndRender() }
                )
            }
        }
    }

    private func liveToneBinding(_ key: String, default fallback: Double = 0.0) -> Binding<Double> {
        Binding(
            get: { vm.doubleValue("tone", key, default: fallback) },
            set: { vm.setToneValueLive(key, $0, commit: false) }
        )
    }

    private func presetToneJSON(presetId: String) -> Data {
        let dict: [String: Any] = [
            "preset": presetId, "strength": 0.72,
            "exposure": 0, "contrast": 0, "highlights": 0, "shadows": 0,
            "temperature": 0, "tint": 0, "saturation": 0, "fade": 0, "grain": 0,
            "liftShadows": 0, "softContrast": 0, "warmth": 0,
            "hdrEnabled": false, "hdrHeadroom": 1.0, "hdrPreviewBoost": false,
        ]
        return (try? JSONSerialization.data(withJSONObject: dict)) ?? Data("{}".utf8)
    }
}

#Preview("Tone Inspector") {
    ScrollView {
        ToneInspectorView(vm: PreviewFixtures.makePreviewViewModel())
            .padding(10)
    }
    .frame(width: 318, height: 760)
    .background(YohakuTheme.canvasDesk)
}

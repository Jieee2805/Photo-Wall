import SwiftUI
import YohakuCoreBridge
import YohakuDesignSystem

struct ExportSheetView: View {
    @Bindable var vm: StudioViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var staticFormats: Set<String> = ["uhdr-jpeg"]
    @State private var liveFormats: Set<String> = []
    @State private var jpegQuality: Double = 0.92
    @State private var videoMaxEdgePx: Int = 1920
    @State private var videoDurationSec: Double = 3.0
    @State private var videoChoreography: String = "wave"
    @State private var videoTransfer: String = "pq"
    @State private var motionSDR: Bool = false
    @State private var playbackEV: Double = 0.0
    @State private var appleLiveCoverFormat: String = "heic"
    @State private var liveCoverMaxEdge: Int = 0 // 0 = full canvas resolution
    @State private var selectedSliceIndices: Set<Int> = []

    private var slices: [SliceRectModel] { vm.currentSlices() }
    private var sliceEnabled: Bool { vm.boolValue("slice", "enabled") && slices.count > 1 }
    private var dims: ExportDimensionsModel? { vm.exportDims }

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("导出高质量成片")
                        .font(.system(size: 16, weight: .semibold))
                    if let d = dims {
                        Text("\(d.canvasWidthPx.formatted()) × \(d.canvasHeightPx.formatted()) px · \(Int(d.megapixels)) MP · \(d.qualityTierLabel)\(sliceEnabled ? " · 切分 \(slices.count) 张" : "")")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Button { dismiss() } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 18))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .disabled(vm.isExporting)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    // Quick Presets
                    StudioSectionCard("快捷方案") {
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                            presetButton("超清 HDR 静图", "ISO Gain Map") {
                                staticFormats = ["uhdr-jpeg"]; liveFormats = []
                            }
                            presetButton("实况动图套装", "小米 + Apple") {
                                staticFormats = ["uhdr-jpeg"]; liveFormats = ["motion-jpg", "apple-live"]
                            }
                            presetButton("超大像素归档", "BigTIFF + 网页") {
                                staticFormats = ["bigtiff", "deepzoom"]; liveFormats = []
                            }
                            presetButton("4K HDR 视频", "10-bit HEVC") {
                                staticFormats = []; liveFormats = ["video-hdr-mp4"]; videoMaxEdgePx = 3840
                            }
                        }
                    }

                    if let d = dims, d.exceedsJpegLimit && !sliceEnabled {
                        HStack(spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(YohakuTheme.hdrAccent)
                            Text("当前画布单边超过 JPEG 65,500 px 上限。建议选择 BigTIFF、Deep Zoom，或开启切分导出。")
                                .font(.system(size: 11))
                        }
                        .padding(10)
                        .background(YohakuTheme.hdrAccent.opacity(0.12), in: RoundedRectangle(cornerRadius: 9))
                    }

                    // JPEG Probe Row
                    if !sliceEnabled, let d = dims, max(d.canvasWidthPx, d.canvasHeightPx) <= 12_000 {
                        HStack(spacing: 10) {
                            Text(vm.measureJpegResult.map { String(format: "已按当前画布实测：HDR %.1f MB · SDR %.1f MB", $0.hdr, $0.sdr) } ?? "大小随纹理与画质变化，预估范围仅供参考。")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button {
                                vm.runMeasureJpeg(quality: jpegQuality)
                            } label: {
                                if vm.isMeasuringJpeg {
                                    ProgressView().controlSize(.small)
                                } else {
                                    Text(vm.measureJpegResult != nil ? "重新试编码" : "试编码 JPEG")
                                }
                            }
                            .controlSize(.small)
                            .disabled(vm.isExporting || vm.isMeasuringJpeg)
                        }
                        .padding(.horizontal, 4)
                    }

                    // Slice Selector Grid
                    if sliceEnabled {
                        StudioSectionCard("选择导出切片（\(selectedSliceIndices.count) / \(slices.count)）") {
                            HStack(spacing: 8) {
                                Button("全选") { selectedSliceIndices = Set(slices.map(\.index)) }
                                Button("仅中心") {
                                    if let mid = slices[safe: slices.count / 2] { selectedSliceIndices = [mid.index] }
                                }
                                Button("反选") {
                                    let all = Set(slices.map(\.index))
                                    selectedSliceIndices = all.subtracting(selectedSliceIndices)
                                }
                                Spacer()
                                Button {
                                    dismiss()
                                    vm.momentsPreviewOpen = true
                                } label: {
                                    Label("实景预览", systemImage: "iphone")
                                }
                            }
                            .controlSize(.small)

                            let cols = max(1, vm.intValue("slice", "cols", default: 3))
                            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 5), count: cols), spacing: 5) {
                                ForEach(slices) { s in
                                    let on = selectedSliceIndices.contains(s.index)
                                    StudioChipButton(s.label, isSelected: on) {
                                        if on { selectedSliceIndices.remove(s.index) } else { selectedSliceIndices.insert(s.index) }
                                    }
                                }
                            }
                        }
                    }

                    // Static Formats (3 groups)
                    StudioSectionCard("静态高清格式（可多选 · Metal 单通道并行合成）", subtitle: dims.map { "单张均约 \($0.avgPhotoWidthPx)×\($0.avgPhotoHeightPx) px" }) {
                        formatGroup("高动态 HDR", cols: 3, items: [
                            ("uhdr-jpeg", "Ultra HDR JPEG", "ISO Gain Map 通用", dims.map { "≈ \(formatMB($0.estimatedSizes.uhdrJpegMB))" } ?? ""),
                            ("hdr-heic", "HDR HEIC", "Apple 原生高动态", dims.map { "≈ \(formatMB($0.estimatedSizes.hdrHeicMB))" } ?? ""),
                            ("hdr-png16", "16-bit HDR PNG", "PQ 广色域母片 ≤16K", dims.map { "≈ \(formatMB($0.estimatedSizes.png16MB))" } ?? ""),
                        ], isStatic: true, tint: .accentColor)

                        formatGroup("超大像素归档", cols: 2, items: [
                            ("bigtiff", "BigTIFF 超大像素", "突破 65K · LZW 印刷级", dims.map { "≈ \(formatMB($0.estimatedSizes.bigtiffMB))" } ?? ""),
                            ("deepzoom", "Deep Zoom 网页", "无限放大交互看图包", dims.map { "≈ \(formatMB($0.estimatedSizes.uhdrJpegMB * 1.45))" } ?? ""),
                        ], isStatic: true, tint: .accentColor)

                        formatGroup("标准兼容 SDR", cols: 2, items: [
                            ("sdr-jpeg", "标准 JPEG (SDR)", "轻量兼容无 Gain Map", dims.map { "≈ \(formatMB($0.estimatedSizes.uhdrJpegMB * 0.72))" } ?? ""),
                            ("sdr-png", "无损 PNG (SDR)", "高兼容性标准格式", dims.map { "≈ \(formatMB($0.estimatedSizes.sdrPngMB))" } ?? ""),
                        ], isStatic: true, tint: .accentColor)
                    }

                    // Live Formats
                    StudioSectionCard("实况动图与视频格式（当前含 \(vm.stats.liveCount) 张实况源图）") {
                        formatGroup("动态格式", cols: 2, items: [
                            ("motion-jpg", "小米/安卓动态照片 (.jpg)", "全尺寸封面 + 内嵌 MP4", dims.map { "≈ \(formatMB($0.estimatedSizes.motionJpgEachMB))" } ?? ""),
                            ("apple-live", "Apple 实况照片 (.livp)", "单文件封包 · 可导入照片 App", dims.map { "≈ \(formatMB($0.estimatedSizes.hdrHeicMB + $0.estimatedSizes.videoHdrMB * 0.5))" } ?? ""),
                            ("video-hdr-mp4", "10-bit HDR 视频 (.mp4)", "HEVC Main10 BT.2020", dims.map { "≈ \(formatMB($0.estimatedSizes.videoHdrMB))" } ?? ""),
                            ("video-sdr-mp4", "高兼容视频 (.mp4)", "H.264 Rec.709 朋友圈直发", dims.map { "≈ \(formatMB($0.estimatedSizes.videoHdrMB * 0.75))" } ?? ""),
                        ], isStatic: false, tint: YohakuTheme.liveAccent)

                        if !liveFormats.isEmpty {
                            VStack(alignment: .leading, spacing: 10) {
                                HStack(spacing: 10) {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text("动态清晰度").font(.system(size: 10)).foregroundStyle(.secondary)
                                        Picker("", selection: $videoMaxEdgePx) {
                                            Text("720p").tag(1280)
                                            Text("1080p").tag(1920)
                                            Text("2K").tag(2560)
                                            Text("4K").tag(3840)
                                        }.labelsHidden().controlSize(.small)
                                    }
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text("时长").font(.system(size: 10)).foregroundStyle(.secondary)
                                        Picker("", selection: $videoDurationSec) {
                                            Text("2 秒").tag(2.0)
                                            Text("3 秒").tag(3.0)
                                            Text("4.5 秒").tag(4.5)
                                            Text("6 秒").tag(6.0)
                                        }.labelsHidden().controlSize(.small)
                                    }
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text("编排").font(.system(size: 10)).foregroundStyle(.secondary)
                                        Picker("", selection: $videoChoreography) {
                                            Text("浪涌错峰").tag("wave")
                                            Text("星光闪烁").tag("twinkle")
                                            Text("全体同步").tag("sync")
                                        }.labelsHidden().controlSize(.small)
                                    }
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text("HDR 曲线").font(.system(size: 10)).foregroundStyle(.secondary)
                                        Picker("", selection: $videoTransfer) {
                                            Text("PQ (HDR10)").tag("pq")
                                            Text("HLG (通用)").tag("hlg")
                                        }.labelsHidden().controlSize(.small)
                                    }
                                }

                                StudioSliderRow("播放曝光（仅影响视频）", value: $playbackEV, in: -1...1, step: 0.1, valueText: { String(format: "%+.1f EV", $0) })

                                if liveFormats.contains("apple-live") || liveFormats.contains("motion-jpg") {
                                    HStack(spacing: 12) {
                                        VStack(alignment: .leading, spacing: 3) {
                                            Text("实况封面分辨率").font(.system(size: 10)).foregroundStyle(.secondary)
                                            Picker("", selection: $liveCoverMaxEdge) {
                                                Text("原画布分辨率").tag(0)
                                                Text("8K 上限").tag(8192)
                                                Text("4K 轻量").tag(4096)
                                            }.labelsHidden().controlSize(.small)
                                        }
                                        if liveFormats.contains("apple-live") {
                                            VStack(alignment: .leading, spacing: 3) {
                                                Text("Apple 实况封面格式").font(.system(size: 10)).foregroundStyle(.secondary)
                                                StudioSegmentedControl(
                                                    options: [.init(id: "heic", label: "HEIF (.heic)"), .init(id: "jpeg", label: "JPEG (.jpg)")],
                                                    selection: $appleLiveCoverFormat
                                                )
                                            }
                                        }
                                    }
                                }

                                if liveFormats.contains("motion-jpg") && vm.hdrEnabled {
                                    StudioSwitchRow("安卓兼容播放", note: "保留 HDR 封面，内嵌 SDR 视频（防止长按变暗）", isOn: $motionSDR)
                                }
                            }
                            .padding(10)
                            .background(YohakuTheme.subtleSurface, in: RoundedRectangle(cornerRadius: 8))
                        }
                    }

                    // Compression slider + output directory
                    StudioSectionCard("压缩品质与导出目录") {
                        StudioSliderRow("有损压缩品质", value: $jpegQuality, in: 0.75...1.0, step: 0.01, valueText: { "\(Int(round($0 * 100)))%" })
                        HStack {
                            Text("输出位置：\(vm.exportRootURL.path)")
                                .font(.system(size: 10.5))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Spacer()
                            Button("更改…") { vm.pickExportDirectory() }.controlSize(.small)
                        }
                    }

                    // Progress & Output Files
                    if let prog = vm.exportProgress {
                        StudioSectionCard(prog.stage, subtitle: "\(Int(prog.percent))%") {
                            ProgressView(value: prog.percent, total: 100)
                                .tint(prog.status == .completed ? YohakuTheme.successAccent : (prog.status == .error ? .red : .accentColor))
                            Text(prog.message)
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)

                            ForEach(prog.outputFiles) { f in
                                HStack {
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(f.fileName).font(.system(size: 11, weight: .medium)).lineLimit(1)
                                        Text("\(f.width)×\(f.height) · \(formatBytes(f.fileSizeBytes))\(f.isHDR ? " · HDR" : "")\(f.isLive ? " · 实况" : "")")
                                            .font(.system(size: 9.5, design: .monospaced))
                                            .foregroundStyle(.secondary)
                                        if let a = f.animatedCount, let c = f.candidateCount {
                                            Text("动态合成 \(a) / \(c) 张\(a < c ? " · 未解码保留静帧" : "")")
                                                .font(.system(size: 9.5))
                                                .foregroundStyle(YohakuTheme.liveAccent)
                                        }
                                    }
                                    Spacer()
                                    if f.format == "apple-live" {
                                        Button("导入照片 App") { vm.importLivePhotoToPhotos(livpPath: f.path) }
                                            .controlSize(.small)
                                    }
                                    Button("定位") { vm.revealInFinder(path: f.path) }
                                        .controlSize(.small)
                                }
                                .padding(7)
                                .background(YohakuTheme.subtleSurface, in: RoundedRectangle(cornerRadius: 7))
                            }

                            if prog.status == .completed, let dir = prog.outputDir {
                                Button { vm.revealInFinder(path: dir) } label: {
                                    Label("在访达中打开导出文件夹", systemImage: "folder")
                                        .frame(maxWidth: .infinity)
                                }
                                .controlSize(.regular)
                            }
                        }
                    }
                }
                .padding(18)
            }

            Divider()

            HStack {
                Text("已选 \(staticFormats.count) 种静图 · \(liveFormats.count) 种实况")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                Spacer()
                Button("关闭") { dismiss() }.disabled(vm.isExporting)
                Button {
                    let opts = ExportOptionsModel(
                        staticFormats: Array(staticFormats),
                        liveFormats: Array(liveFormats),
                        jpegQuality: jpegQuality,
                        videoMaxEdgePx: videoMaxEdgePx,
                        videoDurationSec: videoDurationSec,
                        videoChoreography: videoChoreography,
                        videoTransfer: videoTransfer,
                        motionSDR: motionSDR,
                        playbackEV: playbackEV,
                        appleLiveCoverFormat: appleLiveCoverFormat,
                        liveCoverMaxEdge: liveCoverMaxEdge > 0 ? liveCoverMaxEdge : nil,
                        selectedSliceIndices: sliceEnabled && !selectedSliceIndices.isEmpty && selectedSliceIndices.count < slices.count ? Array(selectedSliceIndices).sorted() : nil,
                        outputRootURL: vm.exportRootURL
                    )
                    vm.startExport(options: opts)
                } label: {
                    if vm.isExporting {
                        ProgressView().controlSize(.small)
                    } else {
                        Label("开始导出", systemImage: "square.and.arrow.up")
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(vm.isExporting || (staticFormats.isEmpty && liveFormats.isEmpty))
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
        }
        .frame(width: 680, height: 680)
        .onAppear {
            selectedSliceIndices = Set(slices.map(\.index))
        }
    }

    @ViewBuilder
    private func presetButton(_ title: String, _ sub: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 11, weight: .semibold)).foregroundStyle(.primary)
                Text(sub).font(.system(size: 9.5)).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(8)
            .background(YohakuTheme.subtleSurface, in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(YohakuTheme.hairline, lineWidth: 0.7))
            .contentShape(RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(StudioPressButtonStyle(cornerRadius: 8))
    }

    @ViewBuilder
    private func formatGroup(_ title: String, cols: Int, items: [(String, String, String, String)], isStatic: Bool, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(size: 10, weight: .medium)).foregroundStyle(.secondary)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 7), count: cols), spacing: 7) {
                ForEach(items, id: \.0) { fmt, name, desc, est in
                    let on = isStatic ? staticFormats.contains(fmt) : liveFormats.contains(fmt)
                    Button {
                        if isStatic {
                            if on { staticFormats.remove(fmt) } else { staticFormats.insert(fmt) }
                        } else {
                            if on { liveFormats.remove(fmt) } else { liveFormats.insert(fmt) }
                        }
                    } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Text(name).font(.system(size: 11, weight: .semibold)).foregroundStyle(on ? tint : .primary).lineLimit(1)
                                Spacer()
                                if on {
                                    Image(systemName: "checkmark.circle.fill").font(.system(size: 12)).foregroundStyle(tint)
                                }
                            }
                            Text(desc).font(.system(size: 9.5)).foregroundStyle(.secondary).lineLimit(1)
                            if !est.isEmpty {
                                Text(est).font(.system(size: 9.5, weight: .medium, design: .monospaced)).foregroundStyle(on ? tint : .secondary)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(8)
                        .background(on ? tint.opacity(0.11) : YohakuTheme.subtleSurface, in: RoundedRectangle(cornerRadius: 8.5))
                        .overlay(RoundedRectangle(cornerRadius: 8.5).stroke(on ? tint : YohakuTheme.hairline, lineWidth: on ? 1.4 : 0.7))
                        .contentShape(RoundedRectangle(cornerRadius: 8.5))
                    }
                    .buttonStyle(StudioPressButtonStyle(cornerRadius: 8.5, hoverHighlight: !on))
                }
            }
        }
    }

    private func formatMB(_ mb: Double) -> String {
        if mb >= 1000 { return String(format: "%.2f GB", mb / 1000.0) }
        if mb >= 100 { return "\(Int(round(mb))) MB" }
        return String(format: "%.1f MB", mb)
    }

    private func formatBytes(_ b: Int64) -> String {
        let d = Double(b)
        if d >= 1e9 { return String(format: "%.2f GB", d / 1e9) }
        if d >= 1e6 { return String(format: "%.1f MB", d / 1e6) }
        return "\(max(1, Int(round(d / 1024)))) KB"
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}

#Preview("Export Sheet") {
    ExportSheetView(vm: PreviewFixtures.makePreviewViewModel())
}

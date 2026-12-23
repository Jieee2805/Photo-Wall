import SwiftUI
import YohakuCoreBridge
import YohakuDesignSystem

struct ExportSheetView: View {
    @Bindable var vm: StudioViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var selectedStatic: Set<String> = ["uhdr-jpeg"]
    @State private var selectedLive: Set<String> = []
    @State private var jpegQuality: Double = 0.92
    @State private var videoDuration: Double = 3.0
    @State private var videoTransfer: String = "pq"
    @State private var videoChoreography: String = "wave"

    private let staticOptions: [(id: String, label: String, badge: String)] = [
        ("uhdr-jpeg", "Ultra HDR JPEG (ISO Gain Map)", "HDR"),
        ("hdr-heic", "HDR HEIC (Apple 原生高光)", "HDR"),
        ("hdr-png16", "16-bit HDR PNG (BT.2100 PQ)", "16bit"),
        ("sdr-jpeg", "标准 SDR JPEG", "SDR"),
        ("sdr-png", "无损 SDR PNG", "PNG"),
    ]

    private let liveOptions: [(id: String, label: String, badge: String)] = [
        ("apple-live", "Apple 实况照片 (.livp)", "iOS/macOS"),
        ("motion-jpg", "Android 动态照片 (Motion JPG)", "小米/安卓"),
        ("video-hdr-mp4", "HDR 动态视频 (.mp4)", "PQ/HLG"),
        ("video-sdr-mp4", "SDR 动态视频 (.mp4)", "兼容"),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("导出作品")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(YohakuTheme.inkPrimary)
                    if let dims = vm.exportDims {
                        Text("\(dims.canvasWidthPx) × \(dims.canvasHeightPx) px · \(String(format: "%.1f", dims.megapixels)) MP")
                            .font(YohakuTheme.monoFont)
                            .foregroundStyle(YohakuTheme.inkMuted)
                    }
                }
                Spacer()
                Button("关闭") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }

            Divider().overlay(YohakuTheme.hairline)

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    WashiSectionCard("静态图像格式", subtitle: "Metal / CoreImage") {
                        ForEach(staticOptions, id: \.id) { opt in
                            Toggle(isOn: Binding(
                                get: { selectedStatic.contains(opt.id) },
                                set: { on in
                                    if on { selectedStatic.insert(opt.id) } else { selectedStatic.remove(opt.id) }
                                }
                            )) {
                                HStack {
                                    Text(opt.label).font(.system(size: 12))
                                    Spacer()
                                    WashiPillBadge(opt.badge, tint: opt.badge == "HDR" ? YohakuTheme.accentGold : YohakuTheme.accentIndigo)
                                }
                            }
                        }
                        WashiSliderRow("JPEG / HEIC 品质", value: $jpegQuality, in: 0.65...1.0, valueText: { "\(Int(round($0 * 100)))%" })
                    }

                    WashiSectionCard("实况与动态视频格式", subtitle: "AVFoundation") {
                        ForEach(liveOptions, id: \.id) { opt in
                            Toggle(isOn: Binding(
                                get: { selectedLive.contains(opt.id) },
                                set: { on in
                                    if on { selectedLive.insert(opt.id) } else { selectedLive.remove(opt.id) }
                                }
                            )) {
                                HStack {
                                    Text(opt.label).font(.system(size: 12))
                                    Spacer()
                                    WashiPillBadge(opt.badge, tint: YohakuTheme.accentPersimmon)
                                }
                            }
                        }
                        if !selectedLive.isEmpty {
                            WashiSliderRow("动画时长", value: $videoDuration, in: 1.5...6.0, valueText: { String(format: "%.1fs", $0) })
                            WashiSegmentedControl(
                                options: [
                                    .init(id: "pq", label: "PQ HDR"),
                                    .init(id: "hlg", label: "HLG HDR"),
                                ],
                                selection: $videoTransfer
                            )
                        }
                    }

                    if let progress = vm.exportProgress {
                        WashiSectionCard(progress.stage, subtitle: "\(Int(progress.percent))%") {
                            ProgressView(value: progress.percent, total: 100)
                                .tint(progress.status == .error ? .red : YohakuTheme.accentIndigo)
                            Text(progress.message)
                                .font(.system(size: 11))
                                .foregroundStyle(progress.status == .error ? .red : YohakuTheme.inkSecondary)

                            if !progress.outputFiles.isEmpty {
                                ForEach(progress.outputFiles) { file in
                                    HStack(spacing: 8) {
                                        VStack(alignment: .leading, spacing: 1) {
                                            Text(file.fileName)
                                                .font(.system(size: 11, weight: .medium))
                                                .lineLimit(1)
                                            Text(String(format: "%.2f MB · %d×%d", Double(file.fileSizeBytes) / 1_000_000.0, file.width, file.height))
                                                .font(YohakuTheme.monoFont)
                                                .foregroundStyle(YohakuTheme.inkMuted)
                                        }
                                        Spacer()
                                        if file.format == "apple-live" {
                                            Button("导入照片") {
                                                vm.importLivePhotoToPhotos(livpPath: file.path)
                                            }
                                            .controlSize(.small)
                                        }
                                        Button("Finder") {
                                            vm.revealInFinder(path: file.path)
                                        }
                                        .controlSize(.small)
                                    }
                                    .padding(6)
                                    .background(YohakuTheme.stoneSurface.opacity(0.45))
                                    .clipShape(RoundedRectangle(cornerRadius: 6))
                                }
                            }
                        }
                    }
                }
            }

            Divider().overlay(YohakuTheme.hairline)

            HStack {
                Text("输出至：\(vm.exportRootURL.path)")
                    .font(.system(size: 10.5))
                    .foregroundStyle(YohakuTheme.inkMuted)
                    .lineLimit(1)
                Spacer()
                Button("更改目录…") { vm.pickExportDirectory() }
                Button {
                    let opts = ExportOptionsModel(
                        staticFormats: Array(selectedStatic),
                        liveFormats: Array(selectedLive),
                        jpegQuality: jpegQuality,
                        videoDurationSec: videoDuration,
                        videoChoreography: videoChoreography,
                        videoTransfer: videoTransfer
                    )
                    vm.startExport(options: opts)
                } label: {
                    if vm.isExporting {
                        ProgressView().controlSize(.small)
                    } else {
                        Text("开始导出")
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(YohakuTheme.accentIndigo)
                .disabled(vm.isExporting || (selectedStatic.isEmpty && selectedLive.isEmpty))
            }
        }
        .padding(18)
        .frame(width: 520, height: 560)
        .background(YohakuTheme.washiCanvas)
    }
}

#Preview("Export Sheet") {
    ExportSheetView(vm: PreviewFixtures.makePreviewViewModel())
}

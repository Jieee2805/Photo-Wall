import SwiftUI
import AppKit
import CoreImage
import MetalKit
import AVKit
import YohakuCoreBridge
import YohakuDesignSystem
import YohakuEngine

private enum LightboxViewMode: String, CaseIterable, Identifiable {
    case hdr1280
    case hdrOrig
    case sdr
    var id: String { rawValue }
    var label: String {
        switch self {
        case .hdr1280: return "1280 HDR"
        case .hdrOrig: return "原图 HDR"
        case .sdr: return "SDR 基准"
        }
    }
}

private struct LightboxHDRMetalView: NSViewRepresentable {
    let image: CIImage?
    let useHDR: Bool

    func makeNSView(context: Context) -> MTKView {
        let v = MTKView(frame: .zero, device: YohakuEngineAPI.metalDevice)
        v.framebufferOnly = false
        v.isPaused = true
        v.enableSetNeedsDisplay = true
        v.colorPixelFormat = .rgba16Float
        if let layer = v.layer as? CAMetalLayer {
            layer.wantsExtendedDynamicRangeContent = useHDR
            layer.pixelFormat = .rgba16Float
            layer.colorspace = useHDR ? YohakuEngineAPI.extendedLinearDisplayP3 : YohakuEngineAPI.displayP3
        }
        v.delegate = context.coordinator
        return v
    }

    func updateNSView(_ nsView: MTKView, context: Context) {
        context.coordinator.image = image
        context.coordinator.useHDR = useHDR
        if let layer = nsView.layer as? CAMetalLayer {
            layer.wantsExtendedDynamicRangeContent = useHDR
            layer.colorspace = useHDR ? YohakuEngineAPI.extendedLinearDisplayP3 : YohakuEngineAPI.displayP3
        }
        nsView.needsDisplay = true
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator: NSObject, MTKViewDelegate {
        var image: CIImage?
        var useHDR: Bool = true
        private let queue = YohakuEngineAPI.metalDevice?.makeCommandQueue()

        func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) { view.needsDisplay = true }

        func draw(in view: MTKView) {
            guard let drawable = view.currentDrawable, let queue, let cmd = queue.makeCommandBuffer() else { return }
            let dw = view.drawableSize.width
            let dh = view.drawableSize.height
            let bounds = CGRect(x: 0, y: 0, width: dw, height: dh)
            var scene = CIImage(color: CIColor(red: 0.08, green: 0.08, blue: 0.09, alpha: 1)).cropped(to: bounds)
            if let img = image, img.extent.width > 0, img.extent.height > 0 {
                let s = min(dw / img.extent.width, dh / img.extent.height)
                let sw = img.extent.width * s
                let sh = img.extent.height * s
                let placed = img
                    .transformed(by: CGAffineTransform(translationX: -img.extent.minX, y: -img.extent.minY))
                    .transformed(by: CGAffineTransform(scaleX: s, y: s))
                    .transformed(by: CGAffineTransform(translationX: (dw - sw) * 0.5, y: (dh - sh) * 0.5))
                scene = placed.composited(over: scene).cropped(to: bounds)
            }
            let dest = CIRenderDestination(width: Int(dw), height: Int(dh), pixelFormat: .rgba16Float, commandBuffer: cmd, mtlTextureProvider: { drawable.texture })
            dest.colorSpace = useHDR ? YohakuEngineAPI.extendedLinearDisplayP3 : YohakuEngineAPI.displayP3
            dest.isFlipped = true
            _ = try? YohakuEngineAPI.sharedCIContext.startTask(toRender: scene, to: dest)
            cmd.present(drawable)
            cmd.commit()
        }
    }
}

struct PhotoLightboxView: View {
    @Bindable var vm: StudioViewModel
    let photoId: String

    @State private var viewMode: LightboxViewMode = .hdr1280
    @State private var playVideo: Bool = true
    @State private var loadedImage: CIImage?
    @State private var isLoading: Bool = false

    private var currentIndex: Int {
        vm.photos.firstIndex(where: { $0.id == photoId }) ?? -1
    }

    private var asset: PhotoAssetModel? {
        vm.photos.first(where: { $0.id == photoId })
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.90)
                .ignoresSafeArea()
                .onTapGesture { vm.lightboxPhotoId = nil }

            if let asset {
                VStack(spacing: 12) {
                    // Header
                    HStack(spacing: 10) {
                        Text(asset.fileName)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        if currentIndex >= 0 {
                            Text("\(currentIndex + 1) / \(vm.photos.count)")
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(.white.opacity(0.6))
                        }
                        if asset.isHDR {
                            StudioPillBadge(String(format: "HDR %.1f×", asset.headroom), tint: YohakuTheme.hdrAccent)
                        }
                        if asset.isLive {
                            StudioPillBadge("LIVE 实况", tint: YohakuTheme.liveAccent)
                        }
                        Spacer()

                        Picker("", selection: $viewMode) {
                            ForEach(LightboxViewMode.allCases) { m in
                                Text(m == .hdr1280 ? (asset.isHDR ? "1280 HDR" : "1280") : (m == .hdrOrig ? (asset.isHDR ? "原图 HDR" : "原图") : "SDR 基准")).tag(m)
                            }
                        }
                        .pickerStyle(.segmented)
                        .frame(width: 240)
                        .onChange(of: viewMode) { _, _ in
                            playVideo = false
                            Task { await loadCurrentImage(asset) }
                        }

                        if asset.isLive {
                            Button {
                                playVideo.toggle()
                                if playVideo { vm.ensurePreviewVideo(for: asset) }
                            } label: {
                                Label(playVideo ? "静态 HDR" : "播放实况", systemImage: playVideo ? "photo" : "play.fill")
                                    .font(.system(size: 11, weight: .medium))
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(playVideo ? YohakuTheme.liveAccent : .gray)
                            .controlSize(.small)
                        }

                        Button {
                            vm.lightboxPhotoId = nil
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(.white)
                                .frame(width: 28, height: 28)
                                .background(Color.white.opacity(0.16), in: Circle())
                        }
                        .buttonStyle(.plain)
                        .keyboardShortcut(.escape, modifiers: [])
                    }
                    .padding(.horizontal, 18)

                    // Media frame
                    ZStack {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Color(white: 0.08))

                        if asset.isLive && playVideo, let url = vm.liveVideoURLCache[asset.id] {
                            LiveVideoOverlayView(url: url)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        } else if let img = loadedImage {
                            LightboxHDRMetalView(image: img, useHDR: viewMode != .sdr && asset.isHDR)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        } else if isLoading {
                            ProgressView().tint(.white)
                        } else {
                            Text("正在载入预览…").foregroundStyle(.white.opacity(0.6)).font(.caption)
                        }

                        // Nav arrows
                        if vm.photos.count > 1 {
                            HStack {
                                Button { step(-1) } label: {
                                    Image(systemName: "chevron.left")
                                        .font(.system(size: 18, weight: .semibold))
                                        .foregroundStyle(.white)
                                        .frame(width: 40, height: 40)
                                        .background(Color.white.opacity(0.14), in: Circle())
                                }
                                .buttonStyle(.plain)
                                .keyboardShortcut(.leftArrow, modifiers: [])
                                Spacer()
                                Button { step(1) } label: {
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 18, weight: .semibold))
                                        .foregroundStyle(.white)
                                        .frame(width: 40, height: 40)
                                        .background(Color.white.opacity(0.14), in: Circle())
                                }
                                .buttonStyle(.plain)
                                .keyboardShortcut(.rightArrow, modifiers: [])
                            }
                            .padding(.horizontal, 14)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(.horizontal, 18)

                    // EXIF strip
                    HStack(spacing: 16) {
                        Text("\(asset.width) × \(asset.height) px")
                        if let cam = asset.cameraModel {
                            Label(cam, systemImage: "camera")
                        }
                        let exp = [asset.focalLength, asset.aperture, asset.shutterSpeed, asset.iso.map { "ISO \($0)" }].compactMap { $0 }.joined(separator: " · ")
                        if !exp.isEmpty { Text(exp) }
                        if let dt = asset.dateTaken {
                            Label(String(dt.prefix(16)).replacingOccurrences(of: ":", with: "."), systemImage: "calendar")
                        }
                        if let gps = asset.gps {
                            Label(String(format: "%.3f°, %.3f°", gps.lat, gps.lng), systemImage: "mappin.and.ellipse")
                        }
                    }
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.78))
                    .padding(.bottom, 8)
                }
                .padding(.vertical, 16)
                .task(id: photoId) {
                    playVideo = asset.isLive
                    if asset.isLive { vm.ensurePreviewVideo(for: asset) }
                    await loadCurrentImage(asset)
                }
            }
        }
    }

    private func step(_ delta: Int) {
        guard vm.photos.count > 1, currentIndex >= 0 else { return }
        let next = (currentIndex + delta + vm.photos.count) % vm.photos.count
        vm.lightboxPhotoId = vm.photos[next].id
    }

    private func loadCurrentImage(_ asset: PhotoAssetModel) async {
        guard !asset.filePath.isEmpty else { return }
        isLoading = true
        defer { isLoading = false }
        let wantHDR = viewMode != .sdr && asset.isHDR
        let targetURL: URL
        if viewMode == .hdrOrig {
            targetURL = URL(fileURLWithPath: asset.filePath)
        } else if let thumb = await vm.thumbnailURLAsync(for: asset, maxEdge: 1280, wantHDR: wantHDR) {
            targetURL = thumb
        } else {
            targetURL = URL(fileURLWithPath: asset.filePath)
        }
        let img = await Task.detached(priority: .userInitiated) { () -> CIImage? in
            if wantHDR {
                return CIImage(contentsOf: targetURL, options: [.expandToHDR: true, .applyOrientationProperty: true])
                    ?? CIImage(contentsOf: targetURL, options: [.applyOrientationProperty: true])
            }
            return CIImage(contentsOf: targetURL, options: [.applyOrientationProperty: true])
        }.value
        self.loadedImage = img
    }
}

#Preview("Lightbox") {
    let vm = PreviewFixtures.makePreviewViewModel()
    PhotoLightboxView(vm: vm, photoId: vm.photos[0].id)
        .frame(width: 900, height: 600)
}

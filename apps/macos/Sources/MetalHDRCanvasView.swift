import SwiftUI
import AppKit
import AVFoundation
import Metal
import MetalKit
import CoreImage
import YohakuCoreBridge
import YohakuDesignSystem
import YohakuEngine

struct MetalHDRCanvasView: NSViewRepresentable {
    let image: CIImage?
    let splitBuffers: SplitPreviewBuffers?
    let viewportTile: ViewportTileBuffer?
    let isDraggingTone: Bool
    let liveToneJSON: Data
    let hdrPassthrough: Bool
    let hdrHeadroom: Double
    let logicalSize: CGSize
    let placed: [PlacedPhotoModel]
    let stickers: [[String: Any]]
    let useHDR: Bool
    let interactionMode: StudioInteractionMode
    let isDarkMode: Bool
    let overviewScale: Double
    let viewport: CanvasViewportState
    let onSelectPhoto: (String?) -> Void
    let onSelectSticker: (String?) -> Void
    let onDoubleClickPhoto: (String) -> Void
    let onRequestViewportTile: (CGRect, Double) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> InteractiveMetalView {
        let view = InteractiveMetalView(frame: .zero, device: YohakuEngineAPI.metalDevice)
        view.coordinator = context.coordinator
        view.configureHDRLayer(useHDR: useHDR)
        return view
    }

    func updateNSView(_ nsView: InteractiveMetalView, context: Context) {
        context.coordinator.parent = self
        nsView.configureHDRLayer(useHDR: useHDR)

        let fitChanged = nsView.lastFitTrigger != viewport.fitTrigger
        nsView.lastFitTrigger = viewport.fitTrigger
        nsView.activeImage = image
        nsView.splitBuffers = splitBuffers
        nsView.viewportTile = viewportTile
        nsView.isDraggingTone = isDraggingTone
        nsView.liveToneJSON = liveToneJSON
        nsView.hdrPassthrough = hdrPassthrough
        nsView.hdrHeadroom = hdrHeadroom
        nsView.logicalSize = logicalSize
        nsView.placedPhotos = placed
        nsView.stickers = stickers
        nsView.zoom = viewport.zoom
        nsView.panOffset = viewport.panOffset
        nsView.useHDR = useHDR
        nsView.interactionMode = interactionMode
        nsView.isDarkMode = isDarkMode
        nsView.overviewScale = overviewScale

        if fitChanged {
            nsView.fitCanvasToView()
        } else {
            nsView.needsDisplay = true
        }
    }

    final class Coordinator {
        var parent: MetalHDRCanvasView
        init(_ parent: MetalHDRCanvasView) {
            self.parent = parent
        }
    }
}

final class InteractiveMetalView: MTKView, MTKViewDelegate {
    weak var coordinator: MetalHDRCanvasView.Coordinator?
    private let commandQueue: MTLCommandQueue?
    private var lastPanPoint: CGPoint?
    private var lastClickDownPoint: CGPoint?
    private var tileDebounceTask: Task<Void, Never>?
    private var lastReportedDrawable: CGSize = .zero

    var activeImage: CIImage?
    var splitBuffers: SplitPreviewBuffers?
    var viewportTile: ViewportTileBuffer?
    var isDraggingTone: Bool = false
    var liveToneJSON: Data = Data("{}".utf8)
    var hdrPassthrough: Bool = false
    var hdrHeadroom: Double = 3.0
    var logicalSize: CGSize = CGSize(width: 2400, height: 1800)
    var placedPhotos: [PlacedPhotoModel] = []
    var stickers: [[String: Any]] = []
    var zoom: CGFloat = 1.0
    var panOffset: CGSize = .zero
    var useHDR: Bool = true
    var interactionMode: StudioInteractionMode = .pan
    var isDarkMode: Bool = false
    var overviewScale: Double = 0.5
    var lastFitTrigger: Int = -1

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    override init(frame frameRect: CGRect, device: MTLDevice?) {
        self.commandQueue = device?.makeCommandQueue()
        super.init(frame: frameRect, device: device)
        self.delegate = self
        self.framebufferOnly = false
        self.isPaused = true
        self.enableSetNeedsDisplay = true
        self.autoResizeDrawable = true
        self.colorPixelFormat = .rgba16Float
        if let layer = self.layer as? CAMetalLayer {
            layer.wantsExtendedDynamicRangeContent = true
            layer.pixelFormat = .rgba16Float
            layer.colorspace = YohakuEngineAPI.extendedLinearDisplayP3
        }
    }

    required init(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        tileDebounceTask?.cancel()
    }

    func configureHDRLayer(useHDR: Bool) {
        guard let layer = self.layer as? CAMetalLayer else { return }
        if layer.wantsExtendedDynamicRangeContent != useHDR {
            layer.wantsExtendedDynamicRangeContent = useHDR
        }
        let targetCS = useHDR ? YohakuEngineAPI.extendedLinearDisplayP3 : YohakuEngineAPI.displayP3
        if layer.colorspace?.name != targetCS.name {
            layer.colorspace = targetCS
        }
    }

    func fitCanvasToView() {
        let vw = bounds.width
        let vh = bounds.height
        guard vw > 10, vh > 10, logicalSize.width > 0, logicalSize.height > 0 else { return }
        let pad: CGFloat = 44
        let fitZoom = min((vw - pad * 2) / logicalSize.width, (vh - pad * 2) / logicalSize.height)
        zoom = max(0.05, min(4.0, fitZoom))
        panOffset = .zero
        pushViewportToState(scheduleTile: true)
        needsDisplay = true
    }

    private func pushViewportToState(scheduleTile: Bool) {
        guard let coord = coordinator else { return }
        let z = zoom
        let p = panOffset
        Task { @MainActor in
            coord.parent.viewport.zoom = z
            coord.parent.viewport.panOffset = p
        }
        if scheduleTile {
            scheduleViewportTileRequest()
        }
    }

    private func scheduleViewportTileRequest() {
        tileDebounceTask?.cancel()
        let dpr = bounds.width > 0 ? drawableSize.width / bounds.width : 1.0
        guard Double(zoom * dpr) > overviewScale * 1.05 && !isDraggingTone else { return }
        tileDebounceTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(100))
            guard !Task.isCancelled else { return }
            await MainActor.run {
                guard let self, let coord = self.coordinator else { return }
                let dprNow = self.bounds.width > 0 ? self.drawableSize.width / self.bounds.width : 1.0
                let scale = Double(self.zoom * dprNow)
                guard scale > self.overviewScale * 1.05, !self.isDraggingTone else { return }
                let rect = self.visibleLogicalRect()
                coord.parent.onRequestViewportTile(rect, scale)
            }
        }
    }

    private func visibleLogicalRect() -> CGRect {
        let cx = bounds.width * 0.5 + panOffset.width
        let cy = bounds.height * 0.5 + panOffset.height
        let invZ = 1.0 / max(zoom, 0.0001)
        let x0 = (0 - cx) * invZ + logicalSize.width * 0.5
        let y0 = (0 - cy) * invZ + logicalSize.height * 0.5
        return CGRect(x: x0, y: y0, width: bounds.width * invZ, height: bounds.height * invZ)
    }

    override func layout() {
        super.layout()
        if lastFitTrigger == 0 && zoom == 1.0 && panOffset == .zero && bounds.width > 50 {
            fitCanvasToView()
            lastFitTrigger = -999
        }
    }

    // MARK: - Pointer & Trackpad Navigation

    override func scrollWheel(with event: NSEvent) {
        let isZoomGesture = event.modifierFlags.contains(.command) || event.modifierFlags.contains(.control)
        if isZoomGesture || event.phase == [] {
            let factor = exp(event.scrollingDeltaY * (event.hasPreciseScrollingDeltas ? 0.004 : 0.08))
            applyZoom(factor: factor, around: convert(event.locationInWindow, from: nil))
        } else {
            panOffset.width += event.scrollingDeltaX
            panOffset.height += event.scrollingDeltaY
            pushViewportToState(scheduleTile: true)
            needsDisplay = true
        }
    }

    override func magnify(with event: NSEvent) {
        let factor = 1.0 + event.magnification
        applyZoom(factor: factor, around: convert(event.locationInWindow, from: nil))
    }

    private func applyZoom(factor: CGFloat, around viewPt: CGPoint) {
        let oldZoom = zoom
        let newZoom = max(0.04, min(8.0, oldZoom * factor))
        let cx = bounds.width * 0.5 + panOffset.width
        let cy = bounds.height * 0.5 + panOffset.height
        let dx = viewPt.x - cx
        let dy = viewPt.y - cy
        let ratio = newZoom / max(oldZoom, 0.0001)
        panOffset.width += dx * (1.0 - ratio)
        panOffset.height += dy * (1.0 - ratio)
        zoom = newZoom
        pushViewportToState(scheduleTile: true)
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        if event.clickCount == 2 {
            if let hitId = hitTestPhoto(at: pt) {
                coordinator?.parent.onDoubleClickPhoto(hitId)
                return
            }
            if zoom > 0.9 {
                fitCanvasToView()
            } else {
                applyZoom(factor: 1.0 / max(zoom, 0.01), around: pt)
            }
            return
        }
        lastPanPoint = pt
        lastClickDownPoint = pt
    }

    override func mouseDragged(with event: NSEvent) {
        guard let prev = lastPanPoint else { return }
        let cur = convert(event.locationInWindow, from: nil)
        panOffset.width += cur.x - prev.x
        panOffset.height += cur.y - prev.y
        lastPanPoint = cur
        pushViewportToState(scheduleTile: true)
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        let upPt = convert(event.locationInWindow, from: nil)
        if let downPt = lastClickDownPoint, hypot(upPt.x - downPt.x, upPt.y - downPt.y) < 4.0 {
            if let stkId = hitTestSticker(at: downPt) {
                coordinator?.parent.onSelectSticker(stkId)
            } else if let hitId = hitTestPhoto(at: downPt) {
                coordinator?.parent.onSelectPhoto(hitId)
            } else {
                coordinator?.parent.onSelectPhoto(nil)
                coordinator?.parent.onSelectSticker(nil)
            }
        }
        lastPanPoint = nil
        lastClickDownPoint = nil
    }

    private func logicalPoint(from viewPt: CGPoint) -> CGPoint {
        let cx = bounds.width * 0.5 + panOffset.width
        let cy = bounds.height * 0.5 + panOffset.height
        let lx = (viewPt.x - cx) / max(zoom, 0.0001) + logicalSize.width * 0.5
        let ly = (viewPt.y - cy) / max(zoom, 0.0001) + logicalSize.height * 0.5
        return CGPoint(x: lx, y: ly)
    }

    private func hitTestSticker(at viewPt: CGPoint) -> String? {
        let lpt = logicalPoint(from: viewPt)
        let sorted = stickers.sorted {
            (($0["zIndex"] as? NSNumber)?.intValue ?? 0) > (($1["zIndex"] as? NSNumber)?.intValue ?? 0)
        }
        for s in sorted {
            guard let id = s["id"] as? String else { continue }
            let sx = (s["x"] as? NSNumber)?.doubleValue ?? 0
            let sy = (s["y"] as? NSNumber)?.doubleValue ?? 0
            let sw = (s["width"] as? NSNumber)?.doubleValue ?? 0
            let sh = (s["height"] as? NSNumber)?.doubleValue ?? 0
            let rot = (s["rotation"] as? NSNumber)?.doubleValue ?? 0
            let dx = Double(lpt.x) - sx
            let dy = Double(lpt.y) - sy
            let rad = -rot * .pi / 180.0
            let rx = dx * cos(rad) - dy * sin(rad)
            let ry = dx * sin(rad) + dy * cos(rad)
            if abs(rx) <= sw * 0.5 && abs(ry) <= sh * 0.5 { return id }
        }
        return nil
    }

    /// PlacedPhoto.x and PlacedPhoto.y are CENTER coordinates in Y-down logical space.
    private func hitTestPhoto(at viewPt: CGPoint) -> String? {
        let lpt = logicalPoint(from: viewPt)
        let candidates = placedPhotos.filter { !$0.hidden }.sorted { $0.zIndex > $1.zIndex }
        for item in candidates {
            let dx = Double(lpt.x) - item.x
            let dy = Double(lpt.y) - item.y
            let rad = -item.rotation * .pi / 180.0
            let rx = dx * cos(rad) - dy * sin(rad)
            let ry = dx * sin(rad) + dy * cos(rad)
            if abs(rx) <= item.width * 0.5 && abs(ry) <= item.height * 0.5 { return item.photoId }
        }
        return nil
    }

    // MARK: - Split Layer 120fps Live Tone Composition

    private func compositeSplitLayers(_ split: SplitPreviewBuffers) -> CIImage {
        let bounds = split.background.extent
        var acc = split.background
        let basePhotos = useHDR ? split.photosHDR : split.photosSDR
        let gradedPhotos: CIImage = hdrPassthrough
            ? basePhotos
            : YohakuEngineAPI.applyLiveTone(to: basePhotos, toneJSON: liveToneJSON, isHDR: useHDR)
        acc = gradedPhotos.composited(over: acc).cropped(to: bounds)
        acc = split.foreground.composited(over: acc).cropped(to: bounds)
        if let sh = split.atmosphereShadow {
            acc = sh.applyingFilter(useHDR ? "CIMultiplyCompositing" : "CIMultiplyBlendMode", parameters: [kCIInputBackgroundImageKey: acc])
                .cropped(to: bounds)
        }
        if let li = split.atmosphereLight {
            if useHDR {
                let overBlack = li.composited(over: CIImage(color: .black).cropped(to: bounds))
                acc = overBlack.applyingFilter("CIAdditionCompositing", parameters: [kCIInputBackgroundImageKey: acc])
                    .applyingFilter("CIColorMatrix", parameters: [
                        "inputRVector": CIVector(x: 2, y: 0, z: 0, w: 0),
                        "inputGVector": CIVector(x: 0, y: 2, z: 0, w: 0),
                        "inputBVector": CIVector(x: 0, y: 0, z: 2, w: 0),
                        "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 0.5),
                    ])
                    .cropped(to: bounds)
            } else {
                acc = li.applyingFilter("CIScreenBlendMode", parameters: [kCIInputBackgroundImageKey: acc])
                    .cropped(to: bounds)
            }
        }
        acc = split.topChrome.composited(over: acc).cropped(to: bounds)
        if useHDR {
            let cap = CGFloat(max(1.0, hdrHeadroom))
            acc = acc.applyingFilter("CIColorClamp", parameters: [
                "inputMinComponents": CIVector(x: 0, y: 0, z: 0, w: 0),
                "inputMaxComponents": CIVector(x: cap, y: cap, z: cap, w: 1),
            ]).cropped(to: bounds)
        }
        return acc
    }

    // MARK: - MTKViewDelegate

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
        if abs(size.width - lastReportedDrawable.width) > 8 || abs(size.height - lastReportedDrawable.height) > 8 {
            lastReportedDrawable = size
            if let coord = coordinator {
                Task { @MainActor in
                    coord.parent.viewport.drawableSize = size
                }
            }
        }
        needsDisplay = true
    }

    func draw(in view: MTKView) {
        guard let drawable = view.currentDrawable,
              let commandQueue,
              let cmdBuffer = commandQueue.makeCommandBuffer() else {
            return
        }

        let dw = drawableSize.width
        let dh = drawableSize.height
        let drawBounds = CGRect(x: 0, y: 0, width: dw, height: dh)
        let dpr = bounds.width > 0 ? dw / bounds.width : 1.0

        // Adaptive neutral Apple Light / Dark desk background
        let deskColor = isDarkMode
            ? CIColor(red: 0.094, green: 0.094, blue: 0.102, alpha: 1.0)
            : CIColor(red: 0.925, green: 0.925, blue: 0.937, alpha: 1.0)
        var scene = CIImage(color: deskColor).cropped(to: drawBounds)

        let canvasSource: CIImage?
        if (isDraggingTone || hdrPassthrough), let split = splitBuffers {
            canvasSource = compositeSplitLayers(split)
        } else {
            canvasSource = activeImage ?? splitBuffers.map { compositeSplitLayers($0) }
        }

        if let img = canvasSource, img.extent.width > 0, img.extent.height > 0 {
            let scaledW = logicalSize.width * zoom * dpr
            let scaledH = logicalSize.height * zoom * dpr
            let scaleX = scaledW / img.extent.width
            let scaleY = scaledH / img.extent.height

            // CIRenderDestination.isFlipped = true => CIImage y=dh maps to screen TOP, y=0 to BOTTOM.
            let originX = (dw - scaledW) * 0.5 + panOffset.width * dpr
            let originY = (dh - scaledH) * 0.5 - panOffset.height * dpr

            // Lightweight sheet frame (ZERO per-frame full-screen CIGaussianBlur!)
            let framePad = max(1.0, 1.0 * dpr)
            let frameColor = isDarkMode
                ? CIColor(red: 0, green: 0, blue: 0, alpha: 0.35)
                : CIColor(red: 0, green: 0, blue: 0, alpha: 0.10)
            let sheetFrame = CIImage(color: frameColor)
                .cropped(to: CGRect(x: originX - framePad, y: originY - framePad * 2, width: scaledW + framePad * 2, height: scaledH + framePad * 3))
            scene = sheetFrame.composited(over: scene).cropped(to: drawBounds)

            let shifted = img
                .transformed(by: CGAffineTransform(translationX: -img.extent.minX, y: -img.extent.minY))
                .transformed(by: CGAffineTransform(scaleX: scaleX, y: scaleY))
                .transformed(by: CGAffineTransform(translationX: originX, y: originY))
            scene = shifted.composited(over: scene).cropped(to: drawBounds)

            // Overlay viewport-culled crisp Retina tile when zoomed in beyond overview scale
            if !isDraggingTone, !hdrPassthrough, let tile = viewportTile,
               tile.isHDR == useHDR,
               Double(zoom * dpr) > overviewScale * 1.05 {
                let tileImg = tile.image
                if tileImg.extent.width > 0 && tileImg.extent.height > 0 {
                    let lr = tile.logicalRect
                    let lw = max(1.0, logicalSize.width)
                    let lh = max(1.0, logicalSize.height)
                    let tw = (lr.width / lw) * scaledW
                    let th = (lr.height / lh) * scaledH
                    let tx = originX + (lr.minX / lw) * scaledW
                    let ty = originY + ((lh - lr.maxY) / lh) * scaledH
                    let tPlaced = tileImg
                        .transformed(by: CGAffineTransform(translationX: -tileImg.extent.minX, y: -tileImg.extent.minY))
                        .transformed(by: CGAffineTransform(scaleX: tw / tileImg.extent.width, y: th / tileImg.extent.height))
                        .transformed(by: CGAffineTransform(translationX: tx, y: ty))
                    scene = tPlaced.composited(over: scene).cropped(to: drawBounds)
                }
            }
        }

        let targetCS = useHDR ? YohakuEngineAPI.extendedLinearDisplayP3 : YohakuEngineAPI.displayP3
        let dest = CIRenderDestination(
            width: Int(dw),
            height: Int(dh),
            pixelFormat: .rgba16Float,
            commandBuffer: cmdBuffer,
            mtlTextureProvider: { drawable.texture }
        )
        dest.colorSpace = targetCS
        // Verified by YohakuCoreBridgeTests GPU MTLTexture round-trip test: top=RED, bottom=BLUE.
        dest.isFlipped = true

        _ = try? YohakuEngineAPI.sharedCIContext.startTask(toRender: scene, to: dest)
        cmdBuffer.present(drawable)
        cmdBuffer.commit()
    }
}

// MARK: - Native AVPlayer Live Photo Looping Overlay

struct LiveVideoOverlayView: NSViewRepresentable {
    let url: URL

    func makeNSView(context: Context) -> LoopingPlayerNSView {
        LoopingPlayerNSView(url: url)
    }

    func updateNSView(_ nsView: LoopingPlayerNSView, context: Context) {
        if nsView.currentURL != url {
            nsView.load(url: url)
        }
    }

    final class LoopingPlayerNSView: NSView {
        private var player: AVQueuePlayer?
        private var looper: AVPlayerLooper?
        private var playerLayer: AVPlayerLayer?
        private(set) var currentURL: URL?

        init(url: URL) {
            super.init(frame: .zero)
            wantsLayer = true
            load(url: url)
        }

        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        func load(url: URL) {
            currentURL = url
            playerLayer?.removeFromSuperlayer()
            let item = AVPlayerItem(url: url)
            let qp = AVQueuePlayer(playerItem: item)
            qp.isMuted = true
            let lp = AVPlayerLooper(player: qp, templateItem: item)
            let pl = AVPlayerLayer(player: qp)
            pl.videoGravity = .resizeAspectFill
            pl.frame = bounds
            layer?.addSublayer(pl)
            player = qp
            looper = lp
            playerLayer = pl
            qp.play()
        }

        override func layout() {
            super.layout()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            playerLayer?.frame = bounds
            CATransaction.commit()
        }
    }
}

// MARK: - Full Studio Canvas Stage View

struct CanvasStageView: View {
    @Bindable var vm: StudioViewModel
    @Environment(\.colorScheme) private var colorScheme

    @State private var dragPhotoId: String?
    @State private var dragOrigX: Double = 0
    @State private var dragOrigY: Double = 0
    @State private var dragOrigW: Double = 0
    @State private var dragOrigH: Double = 0
    @State private var dragOrigCropX: Double = 0
    @State private var dragOrigCropY: Double = 0
    @State private var swapTargetId: String?
    @State private var liveDragPos: CGPoint?

    var body: some View {
        let vp = vm.viewport
        ZStack {
            MetalHDRCanvasView(
                image: vm.previewImage,
                splitBuffers: vm.splitBuffers,
                viewportTile: vm.viewportTile,
                isDraggingTone: vm.isDraggingTone,
                liveToneJSON: vm.liveToneJSON,
                hdrPassthrough: vm.hdrPassthrough,
                hdrHeadroom: vm.doubleValue("tone", "hdrHeadroom", default: 3.0),
                logicalSize: vm.previewLogicalSize,
                placed: vm.placed,
                stickers: vm.stickersArray,
                useHDR: vm.effectiveHDR,
                interactionMode: vm.interactionMode,
                isDarkMode: colorScheme == .dark,
                overviewScale: vm.previewScaleUsed,
                viewport: vp,
                onSelectPhoto: { id in
                    vm.selectedPhotoId = id
                    if id != nil { vm.selectedStickerId = nil }
                },
                onSelectSticker: { id in
                    vm.selectedStickerId = id
                    if id != nil { vm.selectedPhotoId = nil }
                },
                onDoubleClickPhoto: { id in
                    if let asset = vm.photos.first(where: { $0.id == id }) {
                        if asset.isLive && vm.interactionMode == .pan {
                            vm.togglePlayLive(photoId: id)
                        } else {
                            vm.lightboxPhotoId = id
                        }
                    }
                },
                onRequestViewportTile: { rect, scale in
                    vm.requestViewportTile(logicalRect: rect, targetScale: scale)
                }
            )

            // Live video loops + Edit-mode handles + Draggable slice guides
            GeometryReader { geo in
                let cx = geo.size.width * 0.5 + vp.panOffset.width
                let cy = geo.size.height * 0.5 + vp.panOffset.height
                let w = vm.previewLogicalSize.width * vp.zoom
                let h = vm.previewLogicalSize.height * vp.zoom
                let left = cx - w * 0.5
                let top = cy - h * 0.5

                if !vm.playingLiveIds.isEmpty {
                    ForEach(vm.placed.filter { !$0.hidden && vm.playingLiveIds.contains($0.photoId) }.prefix(16)) { item in
                        if let url = vm.liveVideoURLCache[item.photoId] {
                            let pw = item.width * vp.zoom
                            let ph = item.height * vp.zoom
                            LiveVideoOverlayView(url: url)
                                .frame(width: max(8, pw * 0.90), height: max(8, ph * 0.86))
                                .clipped()
                                .rotationEffect(.degrees(item.rotation))
                                .position(x: left + item.x * vp.zoom, y: top + item.y * vp.zoom)
                                .allowsHitTesting(false)
                        }
                    }
                }

                if vm.interactionMode == .edit && !vm.cleanPreview {
                    // Swap target highlight
                    if let targetId = swapTargetId,
                       let target = vm.placed.first(where: { $0.photoId == targetId }) {
                        RoundedRectangle(cornerRadius: 4)
                            .stroke(YohakuTheme.liveAccent, style: StrokeStyle(lineWidth: 2.5, dash: [6, 4]))
                            .frame(width: target.width * vp.zoom, height: target.height * vp.zoom)
                            .rotationEffect(.degrees(target.rotation))
                            .position(x: left + target.x * vp.zoom, y: top + target.y * vp.zoom)
                            .allowsHitTesting(false)
                    }

                    // Selected photo selection box, single-gesture move/swap, resize & rotation handles
                    if let selId = vm.selectedPhotoId,
                       let item = vm.placed.first(where: { $0.photoId == selId }) {
                        let pw = item.width * vp.zoom
                        let ph = item.height * vp.zoom
                        let px = (dragPhotoId == selId ? (liveDragPos?.x ?? (left + item.x * vp.zoom)) : (left + item.x * vp.zoom))
                        let py = (dragPhotoId == selId ? (liveDragPos?.y ?? (top + item.y * vp.zoom)) : (top + item.y * vp.zoom))

                        ZStack {
                            Rectangle()
                                .stroke(Color.accentColor, lineWidth: 2)
                                .contentShape(Rectangle())
                                .gesture(
                                    DragGesture(minimumDistance: 2)
                                        .onChanged { val in
                                            if dragPhotoId == nil {
                                                dragPhotoId = selId
                                                dragOrigX = item.x
                                                dragOrigY = item.y
                                                dragOrigCropX = item.cropX
                                                dragOrigCropY = item.cropY
                                            }
                                            if NSEvent.modifierFlags.contains(.option) {
                                                let dcx = Double(val.translation.width / max(pw, 1))
                                                let dcy = Double(val.translation.height / max(ph, 1))
                                                vm.updatePhotoOverride(
                                                    id: selId,
                                                    changes: [
                                                        "cropX": max(-1, min(1, dragOrigCropX - dcx * 2)),
                                                        "cropY": max(-1, min(1, dragOrigCropY - dcy * 2)),
                                                    ],
                                                    pushHistory: false,
                                                    rerender: true,
                                                    isInteractiveDrag: true
                                                )
                                            } else if vm.styleId == "photowall" {
                                                liveDragPos = CGPoint(x: left + item.x * vp.zoom + val.translation.width, y: top + item.y * vp.zoom + val.translation.height)
                                            } else {
                                                let lx = item.x + Double(val.translation.width / max(vp.zoom, 0.001))
                                                let ly = item.y + Double(val.translation.height / max(vp.zoom, 0.001))
                                                swapTargetId = vm.placed.first(where: { other in
                                                    other.photoId != selId && !other.hidden
                                                    && abs(lx - other.x) <= other.width * 0.5
                                                    && abs(ly - other.y) <= other.height * 0.5
                                                })?.photoId
                                            }
                                        }
                                        .onEnded { val in
                                            defer {
                                                dragPhotoId = nil
                                                liveDragPos = nil
                                                swapTargetId = nil
                                            }
                                            if NSEvent.modifierFlags.contains(.option) {
                                                vm.recomputeLayoutAndRender()
                                                return
                                            }
                                            if vm.styleId == "photowall" {
                                                let nx = dragOrigX + Double(val.translation.width / max(vp.zoom, 0.001))
                                                let ny = dragOrigY + Double(val.translation.height / max(vp.zoom, 0.001))
                                                vm.updatePhotoOverride(id: selId, changes: ["x": nx, "y": ny])
                                            } else if let targetId = swapTargetId {
                                                vm.swapSlots(idA: selId, idB: targetId)
                                            }
                                        }
                                )

                            if vm.styleId == "photowall" {
                                Circle()
                                    .fill(.white)
                                    .frame(width: 12, height: 12)
                                    .overlay(Circle().stroke(Color.accentColor, lineWidth: 1.8))
                                    .contentShape(Circle().inset(by: -5))
                                    .position(x: pw, y: ph)
                                    .gesture(
                                        DragGesture(minimumDistance: 1)
                                            .onChanged { _ in
                                                if dragOrigW == 0 {
                                                    dragOrigW = item.width
                                                    dragOrigH = item.height
                                                }
                                            }
                                            .onEnded { val in
                                                let scale = max(0.35, min(3.0, 1.0 + Double(val.translation.width) / max(10, pw)))
                                                vm.updatePhotoOverride(id: selId, changes: [
                                                    "width": max(60, dragOrigW * scale),
                                                    "height": max(60, dragOrigH * scale),
                                                ])
                                                dragOrigW = 0
                                                dragOrigH = 0
                                            }
                                    )

                                Circle()
                                    .fill(Color.accentColor)
                                    .frame(width: 12, height: 12)
                                    .overlay(Circle().stroke(.white, lineWidth: 1.6))
                                    .contentShape(Circle().inset(by: -5))
                                    .position(x: pw * 0.5, y: -22)
                                    .gesture(
                                        DragGesture(minimumDistance: 1)
                                            .onEnded { val in
                                                var deg = item.rotation + Double(val.translation.width) * 0.45
                                                if NSEvent.modifierFlags.contains(.shift) {
                                                    deg = (deg / 15.0).rounded() * 15.0
                                                }
                                                vm.updatePhotoOverride(id: selId, changes: ["rotation": deg])
                                            }
                                    )
                            }
                        }
                        .frame(width: max(8, pw), height: max(8, ph))
                        .rotationEffect(.degrees(item.rotation))
                        .position(x: px, y: py)
                    }

                    // Selected sticker highlight + drag
                    if let stkId = vm.selectedStickerId,
                       let stk = vm.stickersArray.first(where: { ($0["id"] as? String) == stkId }) {
                        let sx = (stk["x"] as? NSNumber)?.doubleValue ?? 0
                        let sy = (stk["y"] as? NSNumber)?.doubleValue ?? 0
                        let sw = (stk["width"] as? NSNumber)?.doubleValue ?? 120
                        let sh = (stk["height"] as? NSNumber)?.doubleValue ?? 80
                        let rot = (stk["rotation"] as? NSNumber)?.doubleValue ?? 0
                        ZStack {
                            RoundedRectangle(cornerRadius: 4)
                                .stroke(YohakuTheme.hdrAccent, lineWidth: 2)
                                .contentShape(Rectangle())
                                .gesture(
                                    DragGesture(minimumDistance: 2)
                                        .onEnded { val in
                                            vm.updateSticker(id: stkId, changes: [
                                                "x": sx + Double(val.translation.width / max(vp.zoom, 0.001)),
                                                "y": sy + Double(val.translation.height / max(vp.zoom, 0.001)),
                                            ])
                                        }
                                )
                            Circle()
                                .fill(YohakuTheme.hdrAccent)
                                .frame(width: 11, height: 11)
                                .position(x: sw * vp.zoom * 0.5, y: -18)
                                .gesture(
                                    DragGesture(minimumDistance: 1)
                                        .onEnded { val in
                                            var deg = rot + Double(val.translation.width) * 0.45
                                            if NSEvent.modifierFlags.contains(.shift) {
                                                deg = (deg / 15.0).rounded() * 15.0
                                            }
                                            vm.updateSticker(id: stkId, changes: ["rotation": deg])
                                        }
                                )
                        }
                        .frame(width: max(8, sw * vp.zoom), height: max(8, sh * vp.zoom))
                        .rotationEffect(.degrees(rot))
                        .position(x: left + sx * vp.zoom, y: top + sy * vp.zoom)
                    }
                }

                // Slice guides + badges + draggable handles
                if !vm.cleanPreview && vm.boolValue("slice", "enabled") && vm.boolValue("slice", "showGuides", default: true) {
                    let rCuts = vm.doubleArray("slice", "rowCuts")
                    let cCuts = vm.doubleArray("slice", "colCuts")
                    let rAll = [0.0] + rCuts + [1.0]
                    let cAll = [0.0] + cCuts + [1.0]

                    Path { p in
                        for r in rCuts {
                            let y = top + h * r
                            p.move(to: CGPoint(x: left, y: y))
                            p.addLine(to: CGPoint(x: left + w, y: y))
                        }
                        for c in cCuts {
                            let x = left + w * c
                            p.move(to: CGPoint(x: x, y: top))
                            p.addLine(to: CGPoint(x: x, y: top + h))
                        }
                    }
                    .stroke(YohakuTheme.liveAccent.opacity(0.88), style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
                    .allowsHitTesting(false)

                    let totalRows = rAll.count - 1
                    let totalCols = cAll.count - 1
                    ForEach(0..<(totalRows * totalCols), id: \.self) { idx in
                        let r = idx / totalCols
                        let c = idx % totalCols
                        let bx = left + w * ((cAll[c] + cAll[c + 1]) * 0.5)
                        let by = top + h * ((rAll[r] + rAll[r + 1]) * 0.5)
                        Text(String(format: "%02d", idx + 1))
                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.black.opacity(0.45), in: Capsule())
                            .position(x: bx, y: by)
                            .allowsHitTesting(false)
                    }

                    if vm.interactionMode == .edit {
                        ForEach(Array(rCuts.enumerated()), id: \.offset) { idx, r in
                            Capsule()
                                .fill(YohakuTheme.liveAccent)
                                .frame(width: 48, height: 7)
                                .contentShape(Rectangle().inset(by: -6))
                                .position(x: left + w * 0.5, y: top + h * r)
                                .gesture(
                                    DragGesture(minimumDistance: 1)
                                        .onEnded { val in
                                            vm.setSliceCut(isRow: true, index: idx, value: r + Double(val.translation.height / max(h, 1)))
                                        }
                                )
                        }
                        ForEach(Array(cCuts.enumerated()), id: \.offset) { idx, c in
                            Capsule()
                                .fill(YohakuTheme.liveAccent)
                                .frame(width: 7, height: 48)
                                .contentShape(Rectangle().inset(by: -6))
                                .position(x: left + w * c, y: top + h * 0.5)
                                .gesture(
                                    DragGesture(minimumDistance: 1)
                                        .onEnded { val in
                                            vm.setSliceCut(isRow: false, index: idx, value: c + Double(val.translation.width / max(w, 1)))
                                        }
                                )
                        }
                    }
                }
            }

            // Floating Liquid Glass top-left status badges
            if !vm.cleanPreview && !vm.photos.isEmpty {
                VStack {
                    HStack {
                        HStack(spacing: 7) {
                            Button {
                                vm.toggleCleanPreview()
                            } label: {
                                Label("净览 (P)", systemImage: "eye")
                                    .font(.system(size: 11, weight: .medium))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 4)
                                    .contentShape(Capsule())
                            }
                            .buttonStyle(StudioPressButtonStyle(cornerRadius: 12))

                            if vm.effectiveHDR {
                                StudioPillBadge("HDR EDR", tint: YohakuTheme.hdrAccent)
                            }
                            if vm.livePreviewAll {
                                StudioPillBadge("LIVE ×\(min(16, vm.playingLiveIds.count))", tint: YohakuTheme.liveAccent)
                            }
                            if vm.hdrPassthrough {
                                StudioPillBadge("对比原片", tint: .blue)
                            }
                            if vm.isRenderingTile || vm.isRenderingPreview {
                                ProgressView().controlSize(.mini).scaleEffect(0.75)
                            }
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .yohakuGlass(in: Capsule(), interactive: true)
                        Spacer()
                    }
                    .padding(.leading, 14)
                    .padding(.top, 14)
                    Spacer()
                }
            }

            // Bottom floating Liquid Glass HUD (full hit-target buttons!)
            if !vm.cleanPreview && !vm.photos.isEmpty {
                VStack {
                    Spacer()
                    HStack(spacing: 4) {
                        StudioIconButton(
                            systemName: "hand.draw",
                            helpText: "浏览平移模式 (H)",
                            isActive: vm.interactionMode == .pan
                        ) { vm.interactionMode = .pan }

                        StudioIconButton(
                            systemName: "cursorarrow.click",
                            helpText: "选择编辑模式 (V)",
                            isActive: vm.interactionMode == .edit
                        ) { vm.interactionMode = .edit }

                        Divider().frame(height: 16).padding(.horizontal, 2)

                        Button {
                            vp.zoom = max(0.05, vp.zoom / 1.2)
                        } label: {
                            Image(systemName: "minus")
                                .font(.system(size: 11.5, weight: .semibold))
                                .frame(width: 26, height: 26)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(StudioPressButtonStyle(cornerRadius: 6))

                        Button {
                            vm.requestFitCanvas()
                        } label: {
                            Text("\(Int(round(vp.zoom * 100)))%")
                                .font(YohakuTheme.monoFont)
                                .foregroundStyle(.primary)
                                .frame(minWidth: 44, minHeight: 26)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(StudioPressButtonStyle(cornerRadius: 6))
                        .help("适配画布 (⌘0)")

                        Button {
                            vp.zoom = min(8.0, vp.zoom * 1.2)
                        } label: {
                            Image(systemName: "plus")
                                .font(.system(size: 11.5, weight: .semibold))
                                .frame(width: 26, height: 26)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(StudioPressButtonStyle(cornerRadius: 6))

                        Button {
                            vm.zoomTo100()
                        } label: {
                            Text("100%")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 6)
                                .frame(minHeight: 26)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(StudioPressButtonStyle(cornerRadius: 6))
                        .help("100% 原寸 (⌘1)")

                        Button {
                            vm.requestFitCanvas()
                        } label: {
                            Text("适应")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 6)
                                .frame(minHeight: 26)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(StudioPressButtonStyle(cornerRadius: 6))

                        Divider().frame(height: 16).padding(.horizontal, 2)

                        Picker("画质", selection: $vm.previewQuality) {
                            ForEach(StudioPreviewQuality.allCases) { q in
                                Text(q.label).tag(q)
                            }
                        }
                        .pickerStyle(.segmented)
                        .controlSize(.small)
                        .frame(width: 132)
                        .onChange(of: vm.previewQuality) { _, _ in
                            vm.scheduleLayoutAndRender(isInteractiveDrag: false)
                        }

                        Button {
                            vm.trueHdrPreview.toggle()
                            vm.scheduleLayoutAndRender(isInteractiveDrag: false)
                        } label: {
                            StudioPillBadge(
                                vm.effectiveHDR ? "EDR" : "SDR",
                                tint: vm.effectiveHDR ? YohakuTheme.hdrAccent : .secondary
                            )
                            .padding(.horizontal, 2)
                            .frame(minHeight: 26)
                            .contentShape(Capsule())
                        }
                        .buttonStyle(StudioPressButtonStyle(cornerRadius: 12))
                        .help("切换 Metal XDR 真 HDR 预览")
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .yohakuGlass(in: Capsule(), interactive: true)
                    .padding(.bottom, 16)
                }
            }
        }
        .background(YohakuTheme.canvasDesk)
    }
}

#Preview("Canvas Stage") {
    CanvasStageView(vm: PreviewFixtures.makePreviewViewModel())
        .frame(width: 820, height: 520)
}

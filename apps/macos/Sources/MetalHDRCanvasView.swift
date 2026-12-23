import SwiftUI
import AppKit
import Metal
import MetalKit
import CoreImage
import YohakuCoreBridge
import YohakuDesignSystem
import YohakuEngine

struct MetalHDRCanvasView: NSViewRepresentable {
    let image: CIImage?
    let logicalSize: CGSize
    let placed: [PlacedPhotoModel]
    let selectedPhotoId: String?
    let useHDR: Bool
    let interactionMode: StudioInteractionMode
    @Binding var zoom: CGFloat
    @Binding var panOffset: CGSize
    let fitTrigger: Int
    let onSelectPhoto: (String?) -> Void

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

        let fitChanged = nsView.lastFitTrigger != fitTrigger
        nsView.lastFitTrigger = fitTrigger
        nsView.activeImage = image
        nsView.logicalSize = logicalSize
        nsView.placedPhotos = placed
        nsView.zoom = zoom
        nsView.panOffset = panOffset
        nsView.useHDR = useHDR
        nsView.interactionMode = interactionMode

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

    var activeImage: CIImage?
    var logicalSize: CGSize = CGSize(width: 2400, height: 1800)
    var placedPhotos: [PlacedPhotoModel] = []
    var zoom: CGFloat = 1.0
    var panOffset: CGSize = .zero
    var useHDR: Bool = true
    var interactionMode: StudioInteractionMode = .pan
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
        self.clearColor = MTLClearColor(red: 0.953, green: 0.941, blue: 0.910, alpha: 1.0) // #F3F0E8
        if let layer = self.layer as? CAMetalLayer {
            layer.wantsExtendedDynamicRangeContent = true
            layer.pixelFormat = .rgba16Float
            layer.colorspace = YohakuEngineAPI.extendedLinearDisplayP3
        }
    }

    required init(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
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
        pushViewportToBinding()
        needsDisplay = true
    }

    private func pushViewportToBinding() {
        guard let coord = coordinator else { return }
        let z = zoom
        let p = panOffset
        Task { @MainActor in
            coord.parent.zoom = z
            coord.parent.panOffset = p
        }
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
            pushViewportToBinding()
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
        pushViewportToBinding()
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        if event.clickCount == 2 {
            if zoom > 0.9 {
                fitCanvasToView()
            } else {
                applyZoom(factor: 1.0 / max(zoom, 0.01), around: pt)
            }
            return
        }
        lastPanPoint = pt
        if interactionMode == .edit {
            let hitId = hitTestPhoto(at: pt)
            coordinator?.parent.onSelectPhoto(hitId)
        }
    }

    override func mouseDragged(with event: NSEvent) {
        guard let prev = lastPanPoint else { return }
        let cur = convert(event.locationInWindow, from: nil)
        panOffset.width += cur.x - prev.x
        panOffset.height += cur.y - prev.y
        lastPanPoint = cur
        pushViewportToBinding()
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        if let prev = lastPanPoint, hypot(convert(event.locationInWindow, from: nil).x - prev.x, convert(event.locationInWindow, from: nil).y - prev.y) < 3 {
            let hitId = hitTestPhoto(at: prev)
            coordinator?.parent.onSelectPhoto(hitId)
        }
        lastPanPoint = nil
    }

    private func hitTestPhoto(at viewPt: CGPoint) -> String? {
        let cx = bounds.width * 0.5 + panOffset.width
        let cy = bounds.height * 0.5 + panOffset.height
        let lx = (viewPt.x - cx) / max(zoom, 0.0001) + logicalSize.width * 0.5
        let ly = (viewPt.y - cy) / max(zoom, 0.0001) + logicalSize.height * 0.5

        let candidates = placedPhotos.filter { !$0.hidden }.sorted { $0.zIndex > $1.zIndex }
        for item in candidates {
            let icx = item.x + item.width * 0.5
            let icy = item.y + item.height * 0.5
            let dx = lx - icx
            let dy = ly - icy
            let rad = -item.rotation * .pi / 180.0
            let rx = dx * cos(rad) - dy * sin(rad)
            let ry = dx * sin(rad) + dy * cos(rad)
            if abs(rx) <= item.width * 0.5 && abs(ry) <= item.height * 0.5 {
                return item.photoId
            }
        }
        return nil
    }

    // MARK: - MTKViewDelegate

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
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

        // Fill desk background (#EAE5DA)
        var scene = CIImage(color: CIColor(red: 0.918, green: 0.898, blue: 0.855, alpha: 1.0))
            .cropped(to: drawBounds)

        if let img = activeImage, img.extent.width > 0, img.extent.height > 0 {
            let scaleX = (logicalSize.width * zoom * dpr) / img.extent.width
            let scaleY = (logicalSize.height * zoom * dpr) / img.extent.height
            let scaledW = img.extent.width * scaleX
            let scaledH = img.extent.height * scaleY

            // Center in drawable (CoreImage Y-up vs view Y-down panOffset)
            let originX = (dw - scaledW) * 0.5 + panOffset.width * dpr
            let originY = (dh - scaledH) * 0.5 - panOffset.height * dpr

            // Soft gallery paper shadow beneath the canvas sheet
            let shadowPad = max(4.0, 12.0 * dpr)
            let shadowRect = CGRect(
                x: originX,
                y: originY - 4.0 * dpr,
                width: scaledW,
                height: scaledH
            ).insetBy(dx: -shadowPad, dy: -shadowPad)
            let shadowAlpha = CGFloat(0.11)
            let shadowBox = CIImage(color: CIColor(red: 0.17, green: 0.15, blue: 0.14, alpha: shadowAlpha))
                .cropped(to: CGRect(x: originX, y: originY - 4.0 * dpr, width: scaledW, height: scaledH))
                .applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: 10.0 * dpr])
                .cropped(to: shadowRect)
            scene = shadowBox.composited(over: scene)

            let shifted = img
                .transformed(by: CGAffineTransform(translationX: -img.extent.minX, y: -img.extent.minY))
                .transformed(by: CGAffineTransform(scaleX: scaleX, y: scaleY))
                .transformed(by: CGAffineTransform(translationX: originX, y: originY))
            scene = shifted.composited(over: scene).cropped(to: drawBounds)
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
        dest.isFlipped = false

        _ = try? YohakuEngineAPI.sharedCIContext.startTask(toRender: scene, to: dest)
        cmdBuffer.present(drawable)
        cmdBuffer.commit()
    }
}

struct CanvasStageView: View {
    @Bindable var vm: StudioViewModel

    var body: some View {
        ZStack {
            MetalHDRCanvasView(
                image: vm.trueHdrPreview && !vm.hdrPassthrough ? vm.previewHDRImage : vm.previewSDRImage,
                logicalSize: vm.previewLogicalSize,
                placed: vm.placed,
                selectedPhotoId: vm.selectedPhotoId,
                useHDR: vm.trueHdrPreview && !vm.hdrPassthrough,
                interactionMode: vm.interactionMode,
                zoom: $vm.zoom,
                panOffset: $vm.panOffset,
                fitTrigger: vm.fitTrigger,
                onSelectPhoto: { id in vm.selectedPhotoId = id }
            )

            // Crisp SwiftUI overlay for selection rectangle & slice guides
            if !vm.cleanPreview {
                GeometryReader { geo in
                    let cx = geo.size.width * 0.5 + vm.panOffset.width
                    let cy = geo.size.height * 0.5 + vm.panOffset.height
                    let w = vm.previewLogicalSize.width * vm.zoom
                    let h = vm.previewLogicalSize.height * vm.zoom
                    let left = cx - w * 0.5
                    let top = cy - h * 0.5

                    // Slice guide lines
                    if vm.boolValue("slice", "enabled") && vm.boolValue("slice", "showGuides", default: true) {
                        let rCuts = (vm.nestedDict("slice")["rowCuts"] as? [Double]) ?? []
                        let cCuts = (vm.nestedDict("slice")["colCuts"] as? [Double]) ?? []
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
                        .stroke(YohakuTheme.accentPersimmon.opacity(0.85), style: StrokeStyle(lineWidth: 1.4, dash: [6, 5]))
                        .allowsHitTesting(false)
                    }

                    // Selected photo highlight
                    if let selId = vm.selectedPhotoId,
                       let item = vm.placed.first(where: { $0.photoId == selId }) {
                        let pw = item.width * vm.zoom
                        let ph = item.height * vm.zoom
                        let px = left + (item.x + item.width * 0.5) * vm.zoom
                        let py = top + (item.y + item.height * 0.5) * vm.zoom
                        Rectangle()
                            .stroke(YohakuTheme.accentIndigo, lineWidth: 2)
                            .frame(width: pw, height: ph)
                            .rotationEffect(.degrees(item.rotation))
                            .position(x: px, y: py)
                            .allowsHitTesting(false)
                    }
                }
            }

            // Bottom floating HUD
            if !vm.cleanPreview && !vm.photos.isEmpty {
                VStack {
                    Spacer()
                    HStack(spacing: 8) {
                        WashiIconButton(
                            systemName: "hand.draw",
                            helpText: "平移浏览模式",
                            isActive: vm.interactionMode == .pan
                        ) { vm.interactionMode = .pan }

                        WashiIconButton(
                            systemName: "cursorarrow.click",
                            helpText: "选择编辑模式",
                            isActive: vm.interactionMode == .edit
                        ) { vm.interactionMode = .edit }

                        Divider().frame(height: 16)

                        Button {
                            vm.requestFitCanvas()
                        } label: {
                            Text("\(Int(round(vm.zoom * 100)))%")
                                .font(YohakuTheme.monoFont)
                                .foregroundStyle(YohakuTheme.inkPrimary)
                                .frame(minWidth: 42)
                        }
                        .buttonStyle(.plain)
                        .help("点击适配画布 (⌘0)")

                        Button {
                            vm.zoom = 1.0
                            vm.panOffset = .zero
                        } label: {
                            Text("1:1")
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(YohakuTheme.inkSecondary)
                        }
                        .buttonStyle(.plain)
                        .help("100% 缩放 (⌘1)")

                        Divider().frame(height: 16)

                        Button {
                            vm.trueHdrPreview.toggle()
                            vm.recomputeLayoutAndRender()
                        } label: {
                            WashiPillBadge(
                                vm.trueHdrPreview && !vm.hdrPassthrough ? "METAL EDR" : "SDR",
                                tint: vm.trueHdrPreview && !vm.hdrPassthrough ? YohakuTheme.accentGold : YohakuTheme.inkMuted
                            )
                        }
                        .buttonStyle(.plain)
                        .help("切换 Metal XDR 真 HDR 预览")

                        if vm.isRenderingPreview {
                            ProgressView()
                                .controlSize(.small)
                                .scaleEffect(0.75)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(YohakuTheme.paperSurface.opacity(0.92))
                    .clipShape(Capsule())
                    .overlay(Capsule().stroke(YohakuTheme.hairlineStrong, lineWidth: 1))
                    .shadow(color: YohakuTheme.inkPrimary.opacity(0.10), radius: 12, y: 4)
                    .padding(.bottom, 14)
                }
            }
        }
        .background(YohakuTheme.washiDesk)
    }
}

#Preview("Canvas Stage") {
    CanvasStageView(vm: PreviewFixtures.makePreviewViewModel())
        .frame(width: 720, height: 500)
}

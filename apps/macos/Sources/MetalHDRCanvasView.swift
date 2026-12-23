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
    let renderer: InteractiveSceneRenderer
    let logicalSize: CGSize
    let placed: [PlacedPhotoModel]
    let stickers: [[String: Any]]
    let styleId: String
    let selectedPhotoId: String?
    let selectedStickerId: String?
    let sliceEnabled: Bool
    let sliceShowGuides: Bool
    let rowCuts: [Double]
    let colCuts: [Double]
    let useHDR: Bool
    let interactionMode: StudioInteractionMode
    let cleanPreview: Bool
    let isDarkMode: Bool
    let viewport: CanvasViewportState

    let onSelectPhoto: (String?) -> Void
    let onSelectSticker: (String?) -> Void
    let onDoubleClickPhoto: (String) -> Void
    let onCommitPhotoTransform: (String, [String: Any]) -> Void
    let onSwapPhotos: (String, String) -> Void
    let onCommitStickerTransform: (String, [String: Any]) -> Void
    let onCommitSliceCut: (Bool, Int, Double) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> InteractiveMetalView {
        let view = InteractiveMetalView(frame: .zero, device: YohakuEngineAPI.metalDevice)
        view.coordinator = context.coordinator
        view.renderer = renderer
        view.configureHDRLayer(useHDR: useHDR)
        return view
    }

    func updateNSView(_ nsView: InteractiveMetalView, context: Context) {
        context.coordinator.parent = self
        nsView.renderer = renderer
        nsView.configureHDRLayer(useHDR: useHDR)

        let fitChanged = nsView.lastFitTrigger != viewport.fitTrigger
        nsView.lastFitTrigger = viewport.fitTrigger
        let revChanged = nsView.lastSceneRevision != viewport.sceneRevision
        nsView.lastSceneRevision = viewport.sceneRevision

        nsView.logicalSize = logicalSize
        nsView.placedPhotos = placed
        nsView.stickers = stickers
        nsView.styleId = styleId
        nsView.selectedPhotoId = selectedPhotoId
        nsView.selectedStickerId = selectedStickerId
        nsView.sliceEnabled = sliceEnabled
        nsView.sliceShowGuides = sliceShowGuides
        nsView.rowCuts = rowCuts
        nsView.colCuts = colCuts
        nsView.useHDR = useHDR
        nsView.interactionMode = interactionMode
        nsView.cleanPreview = cleanPreview
        nsView.isDarkMode = isDarkMode

        if abs(nsView.lastPushedZoom - viewport.zoom) > 0.0001 || abs(nsView.lastPushedPan.width - viewport.panOffset.width) > 0.25 || abs(nsView.lastPushedPan.height - viewport.panOffset.height) > 0.25 {
            nsView.zoom = viewport.zoom
            nsView.panOffset = viewport.panOffset
            nsView.lastPushedZoom = viewport.zoom
            nsView.lastPushedPan = viewport.panOffset
        }

        if fitChanged {
            nsView.fitCanvasToView()
        } else if revChanged || nsView.needsSyncRedraw {
            nsView.needsSyncRedraw = false
            nsView.requestRedraw()
        } else {
            nsView.requestRedraw()
        }
    }

    final class Coordinator {
        var parent: MetalHDRCanvasView
        init(_ parent: MetalHDRCanvasView) {
            self.parent = parent
        }
    }
}

/// Crisp vector selection, handles, swap highlight, and slice guide overlay rendered synchronously
/// in the exact same AppKit coordinate space as `InteractiveMetalView` (zero SwiftUI gesture jitter or ghosting!).
final class CanvasOverlayNSView: NSView {
    weak var canvasView: InteractiveMetalView?

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draw(_ dirtyRect: NSRect) {
        guard let cv = canvasView, !cv.cleanPreview, cv.logicalSize.width > 0, cv.logicalSize.height > 0 else { return }
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }

        let zoom = max(cv.zoom, 0.0001)
        let cx = bounds.width * 0.5 + cv.panOffset.width
        let cy = bounds.height * 0.5 + cv.panOffset.height
        let w = cv.logicalSize.width * zoom
        let h = cv.logicalSize.height * zoom
        let left = cx - w * 0.5
        let top = cy - h * 0.5

        // 1. Slice guides, badges & edit-mode handles
        if cv.sliceEnabled && cv.sliceShowGuides {
            let rCuts = cv.effectiveRowCuts()
            let cCuts = cv.effectiveColCuts()
            let rAll = [0.0] + rCuts + [1.0]
            let cAll = [0.0] + cCuts + [1.0]

            ctx.saveGState()
            ctx.setStrokeColor(NSColor.systemPink.withAlphaComponent(0.90).cgColor)
            ctx.setLineWidth(1.5)
            ctx.setLineDash(phase: 0, lengths: [6, 5])
            for r in rCuts {
                let y = top + h * r
                ctx.move(to: CGPoint(x: left, y: y))
                ctx.addLine(to: CGPoint(x: left + w, y: y))
            }
            for c in cCuts {
                let x = left + w * c
                ctx.move(to: CGPoint(x: x, y: top))
                ctx.addLine(to: CGPoint(x: x, y: top + h))
            }
            ctx.strokePath()
            ctx.restoreGState()

            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.monospacedSystemFont(ofSize: 11, weight: .bold),
                .foregroundColor: NSColor.white,
            ]
            let totalCols = max(1, cAll.count - 1)
            let totalRows = max(1, rAll.count - 1)
            for r in 0..<totalRows {
                for c in 0..<totalCols {
                    let idx = r * totalCols + c + 1
                    let bx = left + w * ((cAll[c] + cAll[c + 1]) * 0.5)
                    let by = top + h * ((rAll[r] + rAll[r + 1]) * 0.5)
                    let text = String(format: "%02d", idx) as NSString
                    let ts = text.size(withAttributes: attrs)
                    let pill = CGRect(x: bx - ts.width * 0.5 - 6, y: by - ts.height * 0.5 - 2, width: ts.width + 12, height: ts.height + 4)
                    ctx.setFillColor(NSColor.black.withAlphaComponent(0.48).cgColor)
                    ctx.addPath(CGPath(roundedRect: pill, cornerWidth: pill.height * 0.5, cornerHeight: pill.height * 0.5, transform: nil))
                    ctx.fillPath()
                    text.draw(at: CGPoint(x: pill.minX + 6, y: pill.minY + 2), withAttributes: attrs)
                }
            }

            if cv.interactionMode == .edit {
                ctx.setFillColor(NSColor.systemPink.cgColor)
                for r in rCuts {
                    let pill = CGRect(x: left + w * 0.5 - 24, y: top + h * r - 3.5, width: 48, height: 7)
                    ctx.addPath(CGPath(roundedRect: pill, cornerWidth: 3.5, cornerHeight: 3.5, transform: nil))
                    ctx.fillPath()
                }
                for c in cCuts {
                    let pill = CGRect(x: left + w * c - 3.5, y: top + h * 0.5 - 24, width: 7, height: 48)
                    ctx.addPath(CGPath(roundedRect: pill, cornerWidth: 3.5, cornerHeight: 3.5, transform: nil))
                    ctx.fillPath()
                }
            }
        }

        guard cv.interactionMode == .edit else { return }

        // 2. Swap target highlight (grid modes)
        if let swapId = cv.swapTargetId,
           let target = cv.placedPhotos.first(where: { $0.photoId == swapId }) {
            drawRotatedBox(
                ctx: ctx,
                center: CGPoint(x: left + target.x * zoom, y: top + target.y * zoom),
                size: CGSize(width: target.width * zoom, height: target.height * zoom),
                rotationDeg: target.rotation,
                stroke: NSColor.systemPink,
                lineWidth: 2.5,
                dash: [6, 4],
                showHandles: false
            )
        }

        // 3. Selected photo bounding box & handles (single unified box driven by liveCardOverride!)
        if let selId = cv.selectedPhotoId,
           let baseItem = cv.placedPhotos.first(where: { $0.photoId == selId && !$0.hidden }) {
            let px: Double
            let py: Double
            let pw: Double
            let ph: Double
            let rot: Double
            if let ov = cv.liveCardOverride, ov.photoId == selId {
                px = ov.x; py = ov.y; pw = ov.width; ph = ov.height; rot = ov.rotation
            } else {
                px = baseItem.x; py = baseItem.y; pw = baseItem.width; ph = baseItem.height; rot = baseItem.rotation
            }
            let freeform = (cv.styleId == "photowall")
            drawRotatedBox(
                ctx: ctx,
                center: CGPoint(x: left + px * zoom, y: top + py * zoom),
                size: CGSize(width: max(8, pw * zoom), height: max(8, ph * zoom)),
                rotationDeg: rot,
                stroke: NSColor.controlAccentColor,
                lineWidth: 2.0,
                dash: nil,
                showHandles: freeform
            )
        }

        // 4. Selected sticker bounding box & handles
        if let stkId = cv.selectedStickerId {
            let sorted = cv.sortedStickers()
            if let idx = sorted.firstIndex(where: { ($0["id"] as? String) == stkId }) {
                let stk = sorted[idx]
                let sx: Double
                let sy: Double
                let sw: Double
                let sh: Double
                let rot: Double
                if let ov = cv.liveStickerOverride, ov.stickerIndex == idx {
                    sx = ov.x; sy = ov.y; sw = ov.width; sh = ov.height; rot = ov.rotation
                } else {
                    sx = (stk["x"] as? NSNumber)?.doubleValue ?? 0
                    sy = (stk["y"] as? NSNumber)?.doubleValue ?? 0
                    sw = (stk["width"] as? NSNumber)?.doubleValue ?? 120
                    sh = (stk["height"] as? NSNumber)?.doubleValue ?? 80
                    rot = (stk["rotation"] as? NSNumber)?.doubleValue ?? 0
                }
                drawRotatedBox(
                    ctx: ctx,
                    center: CGPoint(x: left + sx * zoom, y: top + sy * zoom),
                    size: CGSize(width: max(8, sw * zoom), height: max(8, sh * zoom)),
                    rotationDeg: rot,
                    stroke: NSColor.systemOrange,
                    lineWidth: 2.0,
                    dash: nil,
                    showHandles: true
                )
            }
        }
    }

    private func drawRotatedBox(
        ctx: CGContext,
        center: CGPoint,
        size: CGSize,
        rotationDeg: Double,
        stroke: NSColor,
        lineWidth: CGFloat,
        dash: [CGFloat]?,
        showHandles: Bool
    ) {
        ctx.saveGState()
        ctx.translateBy(x: center.x, y: center.y)
        ctx.rotate(by: CGFloat(rotationDeg * .pi / 180.0))

        let rect = CGRect(x: -size.width * 0.5, y: -size.height * 0.5, width: size.width, height: size.height)
        ctx.setStrokeColor(stroke.cgColor)
        ctx.setLineWidth(lineWidth)
        if let dash {
            ctx.setLineDash(phase: 0, lengths: dash)
        }
        ctx.stroke(rect)

        if showHandles {
            ctx.setLineDash(phase: 0, lengths: [])
            // Top rotation stem & knob
            let knobY = -size.height * 0.5 - 24
            ctx.setLineWidth(1.5)
            ctx.move(to: CGPoint(x: 0, y: -size.height * 0.5))
            ctx.addLine(to: CGPoint(x: 0, y: knobY + 5))
            ctx.strokePath()

            let knobRect = CGRect(x: -5.5, y: knobY - 5.5, width: 11, height: 11)
            ctx.setFillColor(stroke.cgColor)
            ctx.fillEllipse(in: knobRect)
            ctx.setStrokeColor(NSColor.white.cgColor)
            ctx.setLineWidth(1.6)
            ctx.strokeEllipse(in: knobRect)

            // 4 corner resize handles
            let corners: [CGPoint] = [
                CGPoint(x: -size.width * 0.5, y: -size.height * 0.5),
                CGPoint(x: size.width * 0.5, y: -size.height * 0.5),
                CGPoint(x: size.width * 0.5, y: size.height * 0.5),
                CGPoint(x: -size.width * 0.5, y: size.height * 0.5),
            ]
            for pt in corners {
                let cr = CGRect(x: pt.x - 5, y: pt.y - 5, width: 10, height: 10)
                ctx.setFillColor(NSColor.white.cgColor)
                ctx.fillEllipse(in: cr)
                ctx.setStrokeColor(stroke.cgColor)
                ctx.setLineWidth(1.8)
                ctx.strokeEllipse(in: cr)
            }
        }
        ctx.restoreGState()
    }
}

final class InteractiveMetalView: MTKView, MTKViewDelegate {
    weak var coordinator: MetalHDRCanvasView.Coordinator?
    var renderer: InteractiveSceneRenderer?
    private let commandQueue: MTLCommandQueue?
    let overlayView = CanvasOverlayNSView()

    private var lastReportedDrawable: CGSize = .zero
    private var spaceDown = false

    var logicalSize: CGSize = CGSize(width: 2400, height: 1800)
    var placedPhotos: [PlacedPhotoModel] = []
    var stickers: [[String: Any]] = []
    var styleId: String = "photowall"
    var selectedPhotoId: String?
    var selectedStickerId: String?
    var sliceEnabled: Bool = false
    var sliceShowGuides: Bool = true
    var rowCuts: [Double] = []
    var colCuts: [Double] = []
    var zoom: CGFloat = 1.0
    var panOffset: CGSize = .zero
    var lastPushedZoom: CGFloat = 1.0
    var lastPushedPan: CGSize = .zero
    var useHDR: Bool = true
    var interactionMode: StudioInteractionMode = .pan
    var cleanPreview: Bool = false
    var isDarkMode: Bool = false
    var lastFitTrigger: Int = -1
    var lastSceneRevision: Int = -1
    var needsSyncRedraw: Bool = false

    // Unified pointer drag state (single coordinate space, zero feedback oscillation!)
    private enum DragMode {
        case none
        case pan
        case movePhoto
        case cropPhoto
        case scalePhoto
        case rotatePhoto
        case moveSticker
        case scaleSticker
        case rotateSticker
        case dragRowCut
        case dragColCut
    }

    private var dragMode: DragMode = .none
    private var dragPhotoId: String?
    private var dragStickerId: String?
    private var dragStickerIndex: Int = -1
    private var dragCutIndex: Int = -1
    private var startViewPt: CGPoint = .zero
    private var startWorldPt: CGPoint = .zero
    private var startPanOffset: CGSize = .zero
    private var origX: Double = 0
    private var origY: Double = 0
    private var origW: Double = 0
    private var origH: Double = 0
    private var origRot: Double = 0
    private var origCropX: Double = 0
    private var origCropY: Double = 0
    private var origCropZoom: Double = 1
    private var dragMoved: Bool = false

    var liveCardOverride: LiveCardTransformOverride?
    var liveStickerOverride: LiveStickerTransformOverride?
    var swapTargetId: String?
    private var liveCutValue: Double?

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

        overlayView.canvasView = self
        overlayView.frame = bounds
        overlayView.autoresizingMask = [.width, .height]
        overlayView.wantsLayer = true
        addSubview(overlayView)
    }

    required init(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func sortedStickers() -> [[String: Any]] {
        stickers.sorted {
            (($0["zIndex"] as? NSNumber)?.intValue ?? 0) < (($1["zIndex"] as? NSNumber)?.intValue ?? 0)
        }
    }

    func effectiveRowCuts() -> [Double] {
        guard dragMode == .dragRowCut, let val = liveCutValue, dragCutIndex >= 0 && dragCutIndex < rowCuts.count else {
            return rowCuts
        }
        var copy = rowCuts
        copy[dragCutIndex] = val
        return copy
    }

    func effectiveColCuts() -> [Double] {
        guard dragMode == .dragColCut, let val = liveCutValue, dragCutIndex >= 0 && dragCutIndex < colCuts.count else {
            return colCuts
        }
        var copy = colCuts
        copy[dragCutIndex] = val
        return copy
    }

    func requestRedraw() {
        needsDisplay = true
        overlayView.needsDisplay = true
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
        pushViewportToState()
        requestRedraw()
    }

    private func pushViewportToState() {
        lastPushedZoom = zoom
        lastPushedPan = panOffset
        guard let coord = coordinator else { return }
        let z = zoom
        let p = panOffset
        Task { @MainActor in
            coord.parent.viewport.zoom = z
            coord.parent.viewport.panOffset = p
        }
    }

    override func layout() {
        super.layout()
        overlayView.frame = bounds
        if lastFitTrigger == 0 && zoom == 1.0 && panOffset == .zero && bounds.width > 50 {
            fitCanvasToView()
            lastFitTrigger = -999
        }
    }

    // MARK: - Coordinate Mapping (Single Source of Truth)

    private func worldPoint(from viewPt: CGPoint) -> CGPoint {
        let z = max(zoom, 0.0001)
        let cx = bounds.width * 0.5 + panOffset.width
        let cy = bounds.height * 0.5 + panOffset.height
        let left = cx - logicalSize.width * z * 0.5
        let top = cy - logicalSize.height * z * 0.5
        return CGPoint(x: (viewPt.x - left) / z, y: (viewPt.y - top) / z)
    }

    private func localPoint(world: CGPoint, centerX: Double, centerY: Double, rotationDeg: Double) -> (Double, Double) {
        let dx = Double(world.x) - centerX
        let dy = Double(world.y) - centerY
        let rad = -rotationDeg * .pi / 180.0
        return (dx * cos(rad) - dy * sin(rad), dx * sin(rad) + dy * cos(rad))
    }

    private func hitTestStickerIndex(worldPt: CGPoint) -> (index: Int, dict: [String: Any])? {
        let sorted = sortedStickers()
        for idx in stride(from: sorted.count - 1, through: 0, by: -1) {
            let s = sorted[idx]
            let sx = (s["x"] as? NSNumber)?.doubleValue ?? 0
            let sy = (s["y"] as? NSNumber)?.doubleValue ?? 0
            let sw = (s["width"] as? NSNumber)?.doubleValue ?? 0
            let sh = (s["height"] as? NSNumber)?.doubleValue ?? 0
            let rot = (s["rotation"] as? NSNumber)?.doubleValue ?? 0
            let (lx, ly) = localPoint(world: worldPt, centerX: sx, centerY: sy, rotationDeg: rot)
            if abs(lx) <= sw * 0.5 && abs(ly) <= sh * 0.5 {
                return (idx, s)
            }
        }
        return nil
    }

    private func hitTestPhoto(worldPt: CGPoint, excludingId: String? = nil) -> PlacedPhotoModel? {
        let candidates = placedPhotos
            .filter { !$0.hidden && $0.photoId != excludingId }
            .sorted { $0.zIndex > $1.zIndex }
        for item in candidates {
            let (lx, ly) = localPoint(world: worldPt, centerX: item.x, centerY: item.y, rotationDeg: item.rotation)
            if abs(lx) <= item.width * 0.5 && abs(ly) <= item.height * 0.5 {
                return item
            }
        }
        return nil
    }

    // MARK: - Keyboard (Space-to-Pan)

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 49 {
            spaceDown = true
            return
        }
        super.keyDown(with: event)
    }

    override func keyUp(with event: NSEvent) {
        if event.keyCode == 49 {
            spaceDown = false
            return
        }
        super.keyUp(with: event)
    }

    // MARK: - Trackpad / Scroll Zoom & Pan

    override func scrollWheel(with event: NSEvent) {
        let isZoomGesture = event.modifierFlags.contains(.command) || event.modifierFlags.contains(.control)
        if isZoomGesture || event.phase == [] {
            let factor = exp(event.scrollingDeltaY * (event.hasPreciseScrollingDeltas ? 0.004 : 0.08))
            applyZoom(factor: factor, around: convert(event.locationInWindow, from: nil))
        } else {
            panOffset.width += event.scrollingDeltaX
            panOffset.height += event.scrollingDeltaY
            pushViewportToState()
            requestRedraw()
        }
    }

    override func magnify(with event: NSEvent) {
        applyZoom(factor: 1.0 + event.magnification, around: convert(event.locationInWindow, from: nil))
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
        pushViewportToState()
        requestRedraw()
    }

    // MARK: - Unified Pointer State Machine (Exact 1:1 Mirror of Web CanvasViewport.tsx)

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        let viewPt = convert(event.locationInWindow, from: nil)
        let wpt = worldPoint(from: viewPt)
        let z = Double(max(zoom, 0.0001))

        if event.clickCount == 2 {
            if let hit = hitTestPhoto(worldPt: wpt) {
                coordinator?.parent.onDoubleClickPhoto(hit.photoId)
                return
            }
            if zoom > 0.9 {
                fitCanvasToView()
            } else {
                applyZoom(factor: 1.0 / max(zoom, 0.01), around: viewPt)
            }
            return
        }

        dragMoved = false
        dragMode = .none
        startViewPt = viewPt
        startWorldPt = wpt
        startPanOffset = panOffset
        swapTargetId = nil
        liveCutValue = nil

        // 1. Slice guides in Edit mode
        if sliceEnabled && sliceShowGuides && interactionMode == .edit && !cleanPreview {
            let tol = 10.0 / z
            let lw = Double(logicalSize.width)
            let lh = Double(logicalSize.height)
            for (i, r) in rowCuts.enumerated() {
                if abs(Double(wpt.y) - r * lh) < tol && wpt.x >= 0 && Double(wpt.x) <= lw {
                    dragMode = .dragRowCut
                    dragCutIndex = i
                    liveCutValue = r
                    return
                }
            }
            for (i, c) in colCuts.enumerated() {
                if abs(Double(wpt.x) - c * lw) < tol && wpt.y >= 0 && Double(wpt.y) <= lh {
                    dragMode = .dragColCut
                    dragCutIndex = i
                    liveCutValue = c
                    return
                }
            }
        }

        // 2. Pan mode / Space / Middle mouse
        if interactionMode == .pan || spaceDown || event.buttonNumber == 2 {
            dragMode = .pan
            return
        }

        let hitR = 14.0 / z
        let sortedStks = sortedStickers()

        // 3. Selected sticker handles
        if let selStkId = selectedStickerId,
           let idx = sortedStks.firstIndex(where: { ($0["id"] as? String) == selStkId }) {
            let s = sortedStks[idx]
            let sx = (s["x"] as? NSNumber)?.doubleValue ?? 0
            let sy = (s["y"] as? NSNumber)?.doubleValue ?? 0
            let sw = (s["width"] as? NSNumber)?.doubleValue ?? 0
            let sh = (s["height"] as? NSNumber)?.doubleValue ?? 0
            let rot = (s["rotation"] as? NSNumber)?.doubleValue ?? 0
            let (lx, ly) = localPoint(world: wpt, centerX: sx, centerY: sy, rotationDeg: rot)

            if hypot(lx, ly - (-sh * 0.5 - 24.0 / z)) < hitR {
                dragMode = .rotateSticker
                dragStickerId = selStkId; dragStickerIndex = idx
                origX = sx; origY = sy; origW = sw; origH = sh; origRot = rot
                return
            }
            let corners = [(-sw * 0.5, -sh * 0.5), (sw * 0.5, -sh * 0.5), (sw * 0.5, sh * 0.5), (-sw * 0.5, sh * 0.5)]
            if corners.contains(where: { hypot(lx - $0.0, ly - $0.1) < hitR }) {
                dragMode = .scaleSticker
                dragStickerId = selStkId; dragStickerIndex = idx
                origX = sx; origY = sy; origW = sw; origH = sh; origRot = rot
                return
            }
        }

        // 4. Sticker body hit
        if let hitStk = hitTestStickerIndex(worldPt: wpt), let stkId = hitStk.dict["id"] as? String {
            selectedStickerId = stkId
            selectedPhotoId = nil
            coordinator?.parent.onSelectSticker(stkId)
            dragMode = .moveSticker
            dragStickerId = stkId
            dragStickerIndex = hitStk.index
            origX = (hitStk.dict["x"] as? NSNumber)?.doubleValue ?? 0
            origY = (hitStk.dict["y"] as? NSNumber)?.doubleValue ?? 0
            origW = (hitStk.dict["width"] as? NSNumber)?.doubleValue ?? 0
            origH = (hitStk.dict["height"] as? NSNumber)?.doubleValue ?? 0
            origRot = (hitStk.dict["rotation"] as? NSNumber)?.doubleValue ?? 0
            requestRedraw()
            return
        }

        // 5. Selected photo handles (freeform photowall)
        let freeform = (styleId == "photowall")
        if freeform, let selId = selectedPhotoId,
           let sel = placedPhotos.first(where: { $0.photoId == selId && !$0.hidden }) {
            let (lx, ly) = localPoint(world: wpt, centerX: sel.x, centerY: sel.y, rotationDeg: sel.rotation)
            if hypot(lx, ly - (-sel.height * 0.5 - 24.0 / z)) < hitR {
                dragMode = .rotatePhoto
                dragPhotoId = sel.photoId
                origX = sel.x; origY = sel.y; origW = sel.width; origH = sel.height; origRot = sel.rotation
                origCropX = sel.cropX; origCropY = sel.cropY; origCropZoom = sel.cropZoom
                return
            }
            let corners = [(-sel.width * 0.5, -sel.height * 0.5), (sel.width * 0.5, -sel.height * 0.5), (sel.width * 0.5, sel.height * 0.5), (-sel.width * 0.5, sel.height * 0.5)]
            if corners.contains(where: { hypot(lx - $0.0, ly - $0.1) < hitR }) {
                dragMode = .scalePhoto
                dragPhotoId = sel.photoId
                origX = sel.x; origY = sel.y; origW = sel.width; origH = sel.height; origRot = sel.rotation
                origCropX = sel.cropX; origCropY = sel.cropY; origCropZoom = sel.cropZoom
                return
            }
        }

        // 6. Photo body hit (move / swap / Option+crop)
        if let hit = hitTestPhoto(worldPt: wpt) {
            selectedPhotoId = hit.photoId
            selectedStickerId = nil
            coordinator?.parent.onSelectPhoto(hit.photoId)
            dragPhotoId = hit.photoId
            origX = hit.x; origY = hit.y; origW = hit.width; origH = hit.height; origRot = hit.rotation
            origCropX = hit.cropX; origCropY = hit.cropY; origCropZoom = hit.cropZoom
            dragMode = event.modifierFlags.contains(.option) ? .cropPhoto : .movePhoto
            requestRedraw()
            return
        }

        // 7. Empty canvas click → deselect & pan
        selectedPhotoId = nil
        selectedStickerId = nil
        coordinator?.parent.onSelectPhoto(nil)
        coordinator?.parent.onSelectSticker(nil)
        dragMode = .pan
        requestRedraw()
    }

    override func mouseDragged(with event: NSEvent) {
        guard dragMode != .none else { return }
        let viewPt = convert(event.locationInWindow, from: nil)
        let dxView = viewPt.x - startViewPt.x
        let dyView = viewPt.y - startViewPt.y
        if hypot(dxView, dyView) > 3.0 { dragMoved = true }

        if dragMode == .pan {
            panOffset.width = startPanOffset.width + dxView
            panOffset.height = startPanOffset.height + dyView
            pushViewportToState()
            requestRedraw()
            return
        }

        let wpt = worldPoint(from: viewPt)
        let dxW = Double(wpt.x - startWorldPt.x)
        let dyW = Double(wpt.y - startWorldPt.y)

        switch dragMode {
        case .dragRowCut:
            let lh = max(1.0, Double(logicalSize.height))
            liveCutValue = max(0.05, min(0.95, Double(wpt.y) / lh))
            overlayView.needsDisplay = true

        case .dragColCut:
            let lw = max(1.0, Double(logicalSize.width))
            liveCutValue = max(0.05, min(0.95, Double(wpt.x) / lw))
            overlayView.needsDisplay = true

        case .movePhoto:
            guard let pid = dragPhotoId else { return }
            if styleId == "photowall" {
                let ov = LiveCardTransformOverride(
                    photoId: pid, x: origX + dxW, y: origY + dyW,
                    width: origW, height: origH, rotation: origRot,
                    cropX: origCropX, cropY: origCropY, cropZoom: origCropZoom
                )
                liveCardOverride = ov
                renderer?.setLiveCardOverride(ov)
            } else {
                swapTargetId = hitTestPhoto(worldPt: wpt, excludingId: pid)?.photoId
            }
            requestRedraw()

        case .cropPhoto:
            guard let pid = dragPhotoId else { return }
            let rad = -origRot * .pi / 180.0
            let lx = dxW * cos(rad) - dyW * sin(rad)
            let ly = dxW * sin(rad) + dyW * cos(rad)
            let ncx = max(-0.5, min(0.5, origCropX - lx / max(12.0, origW)))
            let ncy = max(-0.5, min(0.5, origCropY - ly / max(12.0, origH)))
            let ov = LiveCardTransformOverride(
                photoId: pid, x: origX, y: origY,
                width: origW, height: origH, rotation: origRot,
                cropX: ncx, cropY: ncy, cropZoom: origCropZoom
            )
            liveCardOverride = ov
            renderer?.setLiveCardOverride(ov)
            requestRedraw()

        case .scalePhoto:
            guard let pid = dragPhotoId else { return }
            let d0 = max(10.0, hypot(Double(startWorldPt.x) - origX, Double(startWorldPt.y) - origY))
            let d1 = max(10.0, hypot(Double(wpt.x) - origX, Double(wpt.y) - origY))
            let factor = max(0.35, min(3.5, d1 / d0))
            let ov = LiveCardTransformOverride(
                photoId: pid, x: origX, y: origY,
                width: max(48, origW * factor), height: max(48, origH * factor), rotation: origRot,
                cropX: origCropX, cropY: origCropY, cropZoom: origCropZoom
            )
            liveCardOverride = ov
            renderer?.setLiveCardOverride(ov)
            requestRedraw()

        case .rotatePhoto:
            guard let pid = dragPhotoId else { return }
            let ang = atan2(Double(wpt.y) - origY, Double(wpt.x) - origX) * 180.0 / .pi + 90.0
            let step = event.modifierFlags.contains(.shift) ? 15.0 : 0.5
            let snapped = ((round(ang / step) * step + 540.0).truncatingRemainder(dividingBy: 360.0)) - 180.0
            let ov = LiveCardTransformOverride(
                photoId: pid, x: origX, y: origY,
                width: origW, height: origH, rotation: snapped,
                cropX: origCropX, cropY: origCropY, cropZoom: origCropZoom
            )
            liveCardOverride = ov
            renderer?.setLiveCardOverride(ov)
            requestRedraw()

        case .moveSticker:
            guard dragStickerIndex >= 0 else { return }
            let ov = LiveStickerTransformOverride(stickerIndex: dragStickerIndex, x: origX + dxW, y: origY + dyW, width: origW, height: origH, rotation: origRot)
            liveStickerOverride = ov
            renderer?.setLiveStickerOverride(ov)
            requestRedraw()

        case .scaleSticker:
            guard dragStickerIndex >= 0 else { return }
            let d0 = max(10.0, hypot(Double(startWorldPt.x) - origX, Double(startWorldPt.y) - origY))
            let d1 = max(10.0, hypot(Double(wpt.x) - origX, Double(wpt.y) - origY))
            let factor = max(0.25, min(4.0, d1 / d0))
            let ov = LiveStickerTransformOverride(stickerIndex: dragStickerIndex, x: origX, y: origY, width: max(36, origW * factor), height: max(36, origH * factor), rotation: origRot)
            liveStickerOverride = ov
            renderer?.setLiveStickerOverride(ov)
            requestRedraw()

        case .rotateSticker:
            guard dragStickerIndex >= 0 else { return }
            let ang = atan2(Double(wpt.y) - origY, Double(wpt.x) - origX) * 180.0 / .pi + 90.0
            let step = event.modifierFlags.contains(.shift) ? 15.0 : 0.5
            let snapped = ((round(ang / step) * step + 540.0).truncatingRemainder(dividingBy: 360.0)) - 180.0
            let ov = LiveStickerTransformOverride(stickerIndex: dragStickerIndex, x: origX, y: origY, width: origW, height: origH, rotation: snapped)
            liveStickerOverride = ov
            renderer?.setLiveStickerOverride(ov)
            requestRedraw()

        case .none, .pan:
            break
        }
    }

    override func mouseUp(with event: NSEvent) {
        let mode = dragMode
        let moved = dragMoved
        let ovCard = liveCardOverride
        let ovStk = liveStickerOverride
        let targetSwap = swapTargetId
        let cutVal = liveCutValue
        let cutIdx = dragCutIndex
        let pid = dragPhotoId
        let stkId = dragStickerId

        if mode == .pan && !moved {
            let wpt = worldPoint(from: convert(event.locationInWindow, from: nil))
            if let hitStk = hitTestStickerIndex(worldPt: wpt), let id = hitStk.dict["id"] as? String {
                coordinator?.parent.onSelectSticker(id)
            } else if let hit = hitTestPhoto(worldPt: wpt) {
                coordinator?.parent.onSelectPhoto(hit.photoId)
            } else {
                coordinator?.parent.onSelectPhoto(nil)
                coordinator?.parent.onSelectSticker(nil)
            }
        } else if moved {
            switch mode {
            case .movePhoto:
                if styleId == "photowall", let ovCard {
                    // Commit synchronously into placed + renderer BEFORE clearing liveCardOverride (ZERO snap-back!)
                    coordinator?.parent.onCommitPhotoTransform(ovCard.photoId, ["x": ovCard.x, "y": ovCard.y])
                } else if let pid, let targetSwap {
                    coordinator?.parent.onSwapPhotos(pid, targetSwap)
                }
            case .cropPhoto:
                if let ovCard {
                    coordinator?.parent.onCommitPhotoTransform(ovCard.photoId, [
                        "cropX": (ovCard.cropX * 1000).rounded() / 1000,
                        "cropY": (ovCard.cropY * 1000).rounded() / 1000,
                    ])
                }
            case .scalePhoto:
                if let ovCard {
                    coordinator?.parent.onCommitPhotoTransform(ovCard.photoId, [
                        "width": ovCard.width,
                        "height": ovCard.height,
                    ])
                }
            case .rotatePhoto:
                if let ovCard {
                    coordinator?.parent.onCommitPhotoTransform(ovCard.photoId, [
                        "rotation": ovCard.rotation,
                    ])
                }
            case .moveSticker:
                if let stkId, let ovStk {
                    renderer?.patchSticker(stickerIndex: ovStk.stickerIndex, x: ovStk.x, y: ovStk.y)
                    coordinator?.parent.onCommitStickerTransform(stkId, ["x": ovStk.x, "y": ovStk.y])
                }
            case .scaleSticker:
                if let stkId, let ovStk {
                    renderer?.patchSticker(stickerIndex: ovStk.stickerIndex, width: ovStk.width, height: ovStk.height)
                    coordinator?.parent.onCommitStickerTransform(stkId, ["width": ovStk.width, "height": ovStk.height])
                }
            case .rotateSticker:
                if let stkId, let ovStk {
                    renderer?.patchSticker(stickerIndex: ovStk.stickerIndex, rotation: ovStk.rotation)
                    coordinator?.parent.onCommitStickerTransform(stkId, ["rotation": ovStk.rotation])
                }
            case .dragRowCut:
                if let cutVal, cutIdx >= 0 {
                    coordinator?.parent.onCommitSliceCut(true, cutIdx, cutVal)
                }
            case .dragColCut:
                if let cutVal, cutIdx >= 0 {
                    coordinator?.parent.onCommitSliceCut(false, cutIdx, cutVal)
                }
            case .none, .pan:
                break
            }
        }

        dragMode = .none
        dragPhotoId = nil
        dragStickerId = nil
        dragStickerIndex = -1
        dragCutIndex = -1
        liveCardOverride = nil
        liveStickerOverride = nil
        swapTargetId = nil
        liveCutValue = nil
        renderer?.setLiveCardOverride(nil)
        renderer?.setLiveStickerOverride(nil)
        requestRedraw()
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
        requestRedraw()
    }

    func draw(in view: MTKView) {
        guard let drawable = view.currentDrawable,
              let commandQueue,
              let cmdBuffer = commandQueue.makeCommandBuffer() else {
            return
        }

        let dw = drawableSize.width
        let dh = drawableSize.height
        let dpr = bounds.width > 0 ? dw / bounds.width : 1.0

        let sceneCI: CIImage
        if let renderer {
            sceneCI = renderer.composeViewportCIImage(
                drawableSize: drawableSize,
                dpr: dpr,
                zoom: zoom,
                panOffset: panOffset,
                isDarkMode: isDarkMode
            )
        } else {
            let desk = isDarkMode
                ? CIColor(red: 0.094, green: 0.094, blue: 0.102, alpha: 1.0)
                : CIColor(red: 0.925, green: 0.925, blue: 0.937, alpha: 1.0)
            sceneCI = CIImage(color: desk).cropped(to: CGRect(x: 0, y: 0, width: dw, height: dh))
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
        // Verified by GPU MTLTexture round-trip test: top=RED, bottom=BLUE.
        dest.isFlipped = true

        _ = try? YohakuEngineAPI.sharedCIContext.startTask(toRender: sceneCI, to: dest)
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

    var body: some View {
        let vp = vm.viewport
        ZStack {
            MetalHDRCanvasView(
                renderer: vm.sceneRenderer,
                logicalSize: vm.previewLogicalSize,
                placed: vm.placed,
                stickers: vm.stickersArray,
                styleId: vm.styleId,
                selectedPhotoId: vm.selectedPhotoId,
                selectedStickerId: vm.selectedStickerId,
                sliceEnabled: vm.boolValue("slice", "enabled"),
                sliceShowGuides: vm.boolValue("slice", "showGuides", default: true),
                rowCuts: vm.doubleArray("slice", "rowCuts"),
                colCuts: vm.doubleArray("slice", "colCuts"),
                useHDR: vm.effectiveHDR,
                interactionMode: vm.interactionMode,
                cleanPreview: vm.cleanPreview,
                isDarkMode: colorScheme == .dark,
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
                onCommitPhotoTransform: { id, changes in
                    vm.commitPhotoTransform(id: id, changes: changes)
                },
                onSwapPhotos: { a, b in
                    vm.swapSlots(idA: a, idB: b)
                },
                onCommitStickerTransform: { id, changes in
                    vm.updateSticker(id: id, changes: changes, pushHistory: true, rerender: false)
                },
                onCommitSliceCut: { isRow, idx, val in
                    vm.setSliceCut(isRow: isRow, index: idx, value: val, commit: true)
                }
            )

            // Native AVPlayer Live Photo overlays (read-only hit testing)
            if !vm.playingLiveIds.isEmpty {
                GeometryReader { geo in
                    let cx = geo.size.width * 0.5 + vp.panOffset.width
                    let cy = geo.size.height * 0.5 + vp.panOffset.height
                    let w = vm.previewLogicalSize.width * vp.zoom
                    let h = vm.previewLogicalSize.height * vp.zoom
                    let left = cx - w * 0.5
                    let top = cy - h * 0.5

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
                .allowsHitTesting(false)
            }

            // Floating Liquid Glass top-left status badges (isolated activity spinner!)
            if !vm.cleanPreview && !vm.photos.isEmpty {
                CanvasTopLeftHUD(
                    effectiveHDR: vm.effectiveHDR,
                    livePreviewAll: vm.livePreviewAll,
                    liveCount: min(16, vm.playingLiveIds.count),
                    hdrPassthrough: vm.hdrPassthrough,
                    viewport: vp,
                    onToggleClean: { vm.toggleCleanPreview() }
                )
            }

            // Bottom floating Liquid Glass HUD (clean, NO confusing EDR button!)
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

                        Picker("画质", selection: Binding(
                            get: { vm.previewQuality },
                            set: { vm.setPreviewQuality($0) }
                        )) {
                            ForEach(StudioPreviewQuality.allCases) { q in
                                Text(q.label).tag(q)
                            }
                        }
                        .pickerStyle(.segmented)
                        .controlSize(.small)
                        .frame(width: 132)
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

private struct CanvasTopLeftHUD: View {
    let effectiveHDR: Bool
    let livePreviewAll: Bool
    let liveCount: Int
    let hdrPassthrough: Bool
    let viewport: CanvasViewportState
    let onToggleClean: () -> Void

    var body: some View {
        VStack {
            HStack {
                HStack(spacing: 7) {
                    Button(action: onToggleClean) {
                        Label("净览 (P)", systemImage: "eye")
                            .font(.system(size: 11, weight: .medium))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 4)
                            .contentShape(Capsule())
                    }
                    .buttonStyle(StudioPressButtonStyle(cornerRadius: 12))

                    if effectiveHDR {
                        StudioPillBadge("HDR", tint: YohakuTheme.hdrAccent)
                    }
                    if livePreviewAll {
                        StudioPillBadge("LIVE ×\(liveCount)", tint: YohakuTheme.liveAccent)
                    }
                    if hdrPassthrough {
                        StudioPillBadge("对比原片", tint: .blue)
                    }
                    if viewport.isRenderingActivity {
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
}

#Preview("Canvas Stage") {
    CanvasStageView(vm: PreviewFixtures.makePreviewViewModel())
        .frame(width: 820, height: 520)
}

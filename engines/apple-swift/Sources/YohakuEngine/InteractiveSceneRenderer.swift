import Foundation
import CoreImage
import CoreGraphics
import Metal

/// Live interactive override for a single card during 120fps drag/resize/rotate/crop.
public struct LiveCardTransformOverride: Equatable, Sendable {
    public var photoId: String
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double
    public var rotation: Double
    public var cropX: Double
    public var cropY: Double
    public var cropZoom: Double

    public init(
        photoId: String,
        x: Double,
        y: Double,
        width: Double,
        height: Double,
        rotation: Double,
        cropX: Double,
        cropY: Double,
        cropZoom: Double
    ) {
        self.photoId = photoId
        self.x = x
        self.y = y
        self.width = width
        self.height = height
        self.rotation = rotation
        self.cropX = cropX
        self.cropY = cropY
        self.cropZoom = cropZoom
    }
}

/// Live interactive override for a single freeform sticker during drag/scale/rotate.
/// `stickerIndex` is the 0-based index among `decorations.filter { $0.kind == "sticker" }`.
public struct LiveStickerTransformOverride: Equatable, Sendable {
    public var stickerIndex: Int
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double
    public var rotation: Double

    public init(stickerIndex: Int, x: Double, y: Double, width: Double, height: Double, rotation: Double) {
        self.stickerIndex = stickerIndex
        self.x = x
        self.y = y
        self.width = width
        self.height = height
        self.rotation = rotation
    }
}

private final class CachedCardTrim: @unchecked Sendable {
    let backing: CIImage?
    let overlay: CIImage?
    let patchW: CGFloat
    let patchH: CGFloat
    let localInner: CGRect
    let trimScale: Double
    let costBytes: Int

    init(
        backing: CIImage?,
        overlay: CIImage?,
        patchW: CGFloat,
        patchH: CGFloat,
        localInner: CGRect,
        trimScale: Double,
        costBytes: Int
    ) {
        self.backing = backing
        self.overlay = overlay
        self.patchW = patchW
        self.patchH = patchH
        self.localInner = localInner
        self.trimScale = trimScale
        self.costBytes = costBytes
    }
}

private final class CachedGPUTexture: @unchecked Sendable {
    let texture: MTLTexture
    let image: CIImage
    let key: String
    let isHDR: Bool

    init(texture: MTLTexture, image: CIImage, key: String, isHDR: Bool) {
        self.texture = texture
        self.image = image
        self.key = key
        self.isHDR = isHDR
    }
}

private struct SceneSnapshot: @unchecked Sendable {
    let manifest: RenderSceneManifest
    let assetsById: [String: RenderPhotoAsset]
    let sortedPlaced: [RenderPlacedPhoto]
    let underlayDecorations: [RenderDecoration]
    let stickerDecorations: [RenderDecoration]
    let ephemeraDecorations: [RenderDecoration]
    let underlayKey: String
    let atmKey: String
    let topChromeKey: String
    let overviewKey: String
    let revision: Int
}

/// Decoupled multi-layer Metal/CoreImage interactive viewport compositor mirroring
/// the original Web app (`client/src/canvas/CanvasViewport.tsx`):
/// - Layer 1: Cached surface + underlay decorations GPU texture (`underlayKey`)
/// - Layer 2: Per-card frustum-culled hardware viewport rendering (`<= 48` visible cards)
///   using strict 3-tier `ImagePyramidStore` + per-card `CardTrimCache`; or fast Tier-0
///   dual-mode (HDR + SDR) GPU overview cache when zoomed out (`> 48` visible cards)
/// - Layer 3: Cached atmosphere lighting + foreground chrome GPU textures
/// - Production offline export (`HDRCompositor.renderLayers` / `renderScene`) stays untouched.
public final class InteractiveSceneRenderer: @unchecked Sendable {
    public let pyramid: ImagePyramidStore

    private let lock = NSLock()
    private let bakeQueue = DispatchQueue(label: "com.yohaku.interactive.bake", qos: .userInitiated)
    private let commandQueue: MTLCommandQueue?
    private let onNeedsDisplay: @Sendable () -> Void
    private let onActivityChange: @Sendable (Bool) -> Void

    private var scene: SceneSnapshot?
    private var sceneRevision: Int = 0
    private var useHDR: Bool = true
    private var previewQuality: InteractivePreviewQuality = .hd
    private var hdrPassthrough: Bool = false

    private var liveToneOverride: RenderToneConfig?
    private var liveToneCube: (data: Data, saturation: Double, isIdentity: Bool) = (Data(), 1.0, true)
    private var liveToneVersion: Int = 0
    private var isDraggingTone: Bool = false

    private var liveCardOverride: LiveCardTransformOverride?
    private var liveStickerOverride: LiveStickerTransformOverride?

    // Per-card frame/fastener trim cache
    private let trimCache = NSCache<NSString, CachedCardTrim>()

    // Layer caches (private GPU MTLTextures with .shaderRead | .shaderWrite | .renderTarget)
    private var cachedUnderlay: CachedGPUTexture?
    private var cachedAtmShadow: CachedGPUTexture?
    private var cachedAtmLight: CachedGPUTexture?
    private var cachedAtmKey: String = ""
    private var cachedTopChrome: CachedGPUTexture?
    private var cachedTopChromeExcludedIdx: Int?

    // Overview caches (dual HDR + SDR for instant <1ms toggle!)
    private var cachedOverviewHDR: CachedGPUTexture?
    private var cachedOverviewSDR: CachedGPUTexture?
    private var cachedOverviewExcludedPhotoId: String?
    private var cachedOverviewToneKey: String = ""
    private var cachedOverviewBaseKey: String = ""

    // Split photo-only overview (built lazily only during full-wall tone dragging)
    private var cachedSplitPhotosHDR: CachedGPUTexture?
    private var cachedSplitPhotosSDR: CachedGPUTexture?
    private var cachedSplitPhotosKey: String = ""
    private var cachedSplitBgOnly: CachedGPUTexture?
    private var cachedSplitFgOnly: CachedGPUTexture?

    private var bakeInFlightUnderlay = false
    private var bakeInFlightChrome = false
    private var bakeInFlightOverviewKeys = Set<String>()
    private var bakeInFlightSplit = false
    private var activeBakeCount = 0

    private static let directCardThreshold = 48
    private static let maxUnderlayEdge = 2400.0
    private static let maxOverviewEdge = 2600.0

    public init(
        cacheDirURL: URL? = nil,
        onNeedsDisplay: @escaping @Sendable () -> Void = {},
        onActivityChange: @escaping @Sendable (Bool) -> Void = { _ in }
    ) {
        self.onNeedsDisplay = onNeedsDisplay
        self.onActivityChange = onActivityChange
        self.commandQueue = HDRCompositor.metalDevice?.makeCommandQueue()
        self.pyramid = ImagePyramidStore(cacheDirURL: cacheDirURL, onReady: onNeedsDisplay)

        trimCache.countLimit = 1200
        trimCache.totalCostLimit = 320 * 1024 * 1024
    }

    public func clearAllCaches() {
        pyramid.clearAll()
        trimCache.removeAllObjects()
        lock.lock()
        cachedUnderlay = nil
        cachedAtmShadow = nil
        cachedAtmLight = nil
        cachedAtmKey = ""
        cachedTopChrome = nil
        cachedTopChromeExcludedIdx = nil
        cachedOverviewHDR = nil
        cachedOverviewSDR = nil
        cachedOverviewBaseKey = ""
        cachedOverviewToneKey = ""
        cachedOverviewExcludedPhotoId = nil
        cachedSplitPhotosHDR = nil
        cachedSplitPhotosSDR = nil
        cachedSplitPhotosKey = ""
        cachedSplitBgOnly = nil
        cachedSplitFgOnly = nil
        lock.unlock()
    }

    // MARK: - Scene Updates & Instant Controls

    public func updateScene(manifestJSON: Data) throws {
        let manifest = try JSONDecoder().decode(RenderSceneManifest.self, from: manifestJSON)
        updateScene(manifest: manifest)
    }

    func updateScene(manifest: RenderSceneManifest) {
        var assetsById: [String: RenderPhotoAsset] = [:]
        assetsById.reserveCapacity(manifest.assets.count)
        for a in manifest.assets { assetsById[a.id] = a }

        let sortedPlaced = manifest.placed.sorted { $0.zIndex < $1.zIndex }
        let underlayDecor = manifest.decorations.filter { $0.kind != "ephemera" && $0.kind != "sticker" }
        let ephemeraDecor = manifest.decorations.filter { $0.kind == "ephemera" }
        let stickerDecor = manifest.decorations.filter { $0.kind == "sticker" }

        let underlayKey = Self.computeUnderlayKey(manifest: manifest, underlayDecor: underlayDecor)
        let atmKey = Self.computeAtmKey(manifest: manifest)
        let topChromeKey = Self.computeTopChromeKey(manifest: manifest, ephemera: ephemeraDecor, stickers: stickerDecor)
        let toneKey = Self.computeToneKey(manifest.tone)
        let overviewKey = Self.computeOverviewBaseKey(manifest: manifest, underlayKey: underlayKey, sortedPlaced: sortedPlaced)

        let cube = HDRCompositor.buildColorCubeData(tone: manifest.tone)

        lock.lock()
        sceneRevision += 1
        let rev = sceneRevision
        let snap = SceneSnapshot(
            manifest: manifest,
            assetsById: assetsById,
            sortedPlaced: sortedPlaced,
            underlayDecorations: underlayDecor,
            stickerDecorations: stickerDecor,
            ephemeraDecorations: ephemeraDecor,
            underlayKey: underlayKey,
            atmKey: atmKey,
            topChromeKey: topChromeKey,
            overviewKey: overviewKey,
            revision: rev
        )
        scene = snap
        useHDR = manifest.tone.hdrEnabled
        liveToneOverride = manifest.tone
        liveToneCube = cube
        liveToneVersion += 1

        if cachedUnderlay?.key != underlayKey {
            cachedUnderlay = nil
        }
        if cachedAtmKey != atmKey {
            cachedAtmShadow = nil
            cachedAtmLight = nil
            cachedAtmKey = ""
        }
        if cachedTopChrome?.key != topChromeKey {
            cachedTopChrome = nil
            cachedTopChromeExcludedIdx = nil
        }
        if cachedOverviewBaseKey != overviewKey || cachedOverviewToneKey != toneKey {
            // Keep existing texture momentarily to prevent blank flash until background bake completes
            if cachedOverviewBaseKey != overviewKey {
                cachedSplitPhotosHDR = nil
                cachedSplitPhotosSDR = nil
                cachedSplitBgOnly = nil
                cachedSplitFgOnly = nil
                cachedSplitPhotosKey = ""
            }
        }
        lock.unlock()

        // Pre-warm underlay, chrome, and active overview immediately on background queue
        scheduleUnderlayBakeIfNeeded(snap: snap)
        scheduleChromeBakeIfNeeded(snap: snap, excludedStickerIdx: nil)
        if sortedPlaced.count > Self.directCardThreshold {
            let hdrNow: Bool
            lock.lock()
            hdrNow = useHDR
            lock.unlock()
            scheduleOverviewBakeIfNeeded(snap: snap, isHDR: hdrNow, excludedPhotoId: nil, tone: manifest.tone, toneKey: toneKey, warmOpposite: true)
        }
        notifyNeedsDisplayMain()
    }

    /// Instant `< 1ms` HDR ↔ SDR toggle. Never re-runs layout or re-decodes originals!
    public func setUseHDR(_ enabled: Bool) {
        lock.lock()
        guard useHDR != enabled else {
            lock.unlock()
            return
        }
        useHDR = enabled
        let snap = scene
        let tone = liveToneOverride ?? snap?.manifest.tone
        lock.unlock()

        if let snap, let tone, snap.sortedPlaced.count > Self.directCardThreshold {
            let toneKey = Self.computeToneKey(tone)
            scheduleOverviewBakeIfNeeded(snap: snap, isHDR: enabled, excludedPhotoId: nil, tone: tone, toneKey: toneKey, warmOpposite: false)
        }
        notifyNeedsDisplayMain()
    }

    /// Instant `< 1ms` preview quality switch.
    public func setPreviewQuality(_ quality: InteractivePreviewQuality) {
        lock.lock()
        guard previewQuality != quality else {
            lock.unlock()
            return
        }
        previewQuality = quality
        lock.unlock()
        notifyNeedsDisplayMain()
    }

    /// Instant `< 1ms` original-photo bypass toggle (`\`).
    public func setHdrPassthrough(_ enabled: Bool) {
        lock.lock()
        guard hdrPassthrough != enabled else {
            lock.unlock()
            return
        }
        hdrPassthrough = enabled
        lock.unlock()
        notifyNeedsDisplayMain()
    }

    /// Instant 120fps tone update (updates 33^3 LUT in ~0.3ms, zero full-canvas trim/layout rebuild!).
    public func setLiveTone(toneJSON: Data, isDragging: Bool) {
        guard let decoded = try? JSONDecoder().decode(RenderToneConfig.self, from: toneJSON) else { return }
        let cube = HDRCompositor.buildColorCubeData(tone: decoded)
        lock.lock()
        liveToneOverride = decoded
        liveToneCube = cube
        liveToneVersion += 1
        let wasDragging = isDraggingTone
        isDraggingTone = isDragging
        let snap = scene
        let hdrNow = useHDR
        lock.unlock()

        if let snap, snap.sortedPlaced.count > Self.directCardThreshold {
            if isDragging {
                scheduleSplitOverviewBakeIfNeeded(snap: snap, isHDR: hdrNow)
            } else if wasDragging || !isDragging {
                let toneKey = Self.computeToneKey(decoded)
                scheduleOverviewBakeIfNeeded(snap: snap, isHDR: hdrNow, excludedPhotoId: nil, tone: decoded, toneKey: toneKey, warmOpposite: false)
            }
        }
        notifyNeedsDisplayMain()
    }

    /// Live card transform during drag/resize/rotate/crop (120fps GPU move, zero layout!).
    public func setLiveCardOverride(_ override: LiveCardTransformOverride?) {
        lock.lock()
        let prev = liveCardOverride
        liveCardOverride = override
        let snap = scene
        let hdrNow = useHDR
        let tone = liveToneOverride ?? snap?.manifest.tone
        lock.unlock()

        if prev?.photoId != override?.photoId, let snap, let tone, snap.sortedPlaced.count > Self.directCardThreshold {
            let toneKey = Self.computeToneKey(tone)
            if let exId = override?.photoId {
                scheduleOverviewBakeIfNeeded(snap: snap, isHDR: hdrNow, excludedPhotoId: exId, tone: tone, toneKey: toneKey, warmOpposite: false)
            }
        }
        notifyNeedsDisplayMain()
    }

    /// Live sticker transform during drag/scale/rotate.
    public func setLiveStickerOverride(_ override: LiveStickerTransformOverride?) {
        lock.lock()
        let prevIdx = liveStickerOverride?.stickerIndex
        liveStickerOverride = override
        let snap = scene
        lock.unlock()

        if prevIdx != override?.stickerIndex, let snap {
            scheduleChromeBakeIfNeeded(snap: snap, excludedStickerIdx: override?.stickerIndex)
        }
        notifyNeedsDisplayMain()
    }

    /// Synchronously patches a single placed photo BEFORE clearing `liveCardOverride` so it never snaps back!
    public func patchPlacedPhoto(
        photoId: String,
        x: Double? = nil,
        y: Double? = nil,
        width: Double? = nil,
        height: Double? = nil,
        rotation: Double? = nil,
        cropX: Double? = nil,
        cropY: Double? = nil,
        cropZoom: Double? = nil,
        zIndex: Int? = nil
    ) {
        lock.lock()
        guard let old = scene else {
            lock.unlock()
            return
        }
        var updatedPlaced = old.sortedPlaced
        var didChange = false
        for i in 0..<updatedPlaced.count {
            let p = updatedPlaced[i]
            if p.photoId == photoId {
                updatedPlaced[i] = RenderPlacedPhoto(
                    art: p.art,
                    photoTone: p.photoTone,
                    highlightGain: p.highlightGain,
                    imprint: p.imprint,
                    photoId: p.photoId,
                    x: x ?? p.x,
                    y: y ?? p.y,
                    width: width ?? p.width,
                    height: height ?? p.height,
                    rotation: rotation ?? p.rotation,
                    zIndex: zIndex ?? p.zIndex,
                    cropX: cropX ?? p.cropX,
                    cropY: cropY ?? p.cropY,
                    cropZoom: cropZoom ?? p.cropZoom,
                    isHero: p.isHero,
                    hidden: p.hidden,
                    frameOverride: p.frameOverride,
                    fastenerOverride: p.fastenerOverride,
                    fastenerColorOverride: p.fastenerColorOverride,
                    tapeVariant: p.tapeVariant,
                    captionOverride: p.captionOverride,
                    decorSeed: p.decorSeed,
                    chapterLabel: p.chapterLabel,
                    placardText: p.placardText
                )
                didChange = true
                break
            }
        }
        guard didChange else {
            lock.unlock()
            return
        }
        updatedPlaced.sort { $0.zIndex < $1.zIndex }
        sceneRevision += 1
        let newOverviewKey = Self.computeOverviewBaseKey(manifest: old.manifest, underlayKey: old.underlayKey, sortedPlaced: updatedPlaced)
        let newSnap = SceneSnapshot(
            manifest: old.manifest,
            assetsById: old.assetsById,
            sortedPlaced: updatedPlaced,
            underlayDecorations: old.underlayDecorations,
            stickerDecorations: old.stickerDecorations,
            ephemeraDecorations: old.ephemeraDecorations,
            underlayKey: old.underlayKey,
            atmKey: old.atmKey,
            topChromeKey: old.topChromeKey,
            overviewKey: newOverviewKey,
            revision: sceneRevision
        )
        scene = newSnap
        let hdrNow = useHDR
        let tone = liveToneOverride ?? old.manifest.tone
        lock.unlock()

        if newSnap.sortedPlaced.count > Self.directCardThreshold {
            let toneKey = Self.computeToneKey(tone)
            scheduleOverviewBakeIfNeeded(snap: newSnap, isHDR: hdrNow, excludedPhotoId: nil, tone: tone, toneKey: toneKey, warmOpposite: false)
        }
        notifyNeedsDisplayMain()
    }

    /// Synchronously patches a sticker transform on commit so it never snaps back.
    public func patchSticker(
        stickerIndex: Int,
        x: Double? = nil,
        y: Double? = nil,
        width: Double? = nil,
        height: Double? = nil,
        rotation: Double? = nil
    ) {
        lock.lock()
        guard let old = scene, stickerIndex >= 0 && stickerIndex < old.stickerDecorations.count else {
            lock.unlock()
            return
        }
        var stickers = old.stickerDecorations
        let s = stickers[stickerIndex]
        let nw = width ?? s.width
        let nh = height ?? s.height
        let cx = x ?? (s.x + s.width * 0.5)
        let cy = y ?? (s.y + s.height * 0.5)
        stickers[stickerIndex] = RenderDecoration(
            art: s.art,
            kind: s.kind,
            x: cx - nw * 0.5,
            y: cy - nh * 0.5,
            width: nw,
            height: nh,
            label: s.label,
            sublabel: s.sublabel,
            color: s.color,
            rotation: rotation ?? s.rotation,
            orientation: s.orientation,
            sprocketSide: s.sprocketSide,
            stripIndex: s.stripIndex,
            frameCount: s.frameCount,
            sag: s.sag,
            filmStyle: s.filmStyle,
            framePositions: s.framePositions,
            leadWidth: s.leadWidth,
            tailWidth: s.tailWidth,
            rollCapStart: s.rollCapStart,
            rollCapEnd: s.rollCapEnd
        )
        sceneRevision += 1
        let topChromeKey = Self.computeTopChromeKey(manifest: old.manifest, ephemera: old.ephemeraDecorations, stickers: stickers)
        let newSnap = SceneSnapshot(
            manifest: old.manifest,
            assetsById: old.assetsById,
            sortedPlaced: old.sortedPlaced,
            underlayDecorations: old.underlayDecorations,
            stickerDecorations: stickers,
            ephemeraDecorations: old.ephemeraDecorations,
            underlayKey: old.underlayKey,
            atmKey: old.atmKey,
            topChromeKey: topChromeKey,
            overviewKey: old.overviewKey,
            revision: sceneRevision
        )
        scene = newSnap
        cachedTopChrome = nil
        cachedTopChromeExcludedIdx = nil
        lock.unlock()

        scheduleChromeBakeIfNeeded(snap: newSnap, excludedStickerIdx: nil)
        notifyNeedsDisplayMain()
    }

    // MARK: - Viewport Composition (Non-blocking, Zero `waitUntilCompleted`!)

    /// Composes ONLY the visible `drawableSize` viewport into a `CIImage` ready for `CIRenderDestination(mtlTexture:)`.
    public func composeViewportCIImage(
        drawableSize: CGSize,
        dpr: CGFloat,
        zoom: CGFloat,
        panOffset: CGSize,
        isDarkMode: Bool,
        waitForOverviewIfEmpty: Bool = false
    ) -> CIImage {
        let dw = max(1.0, drawableSize.width)
        let dh = max(1.0, drawableSize.height)
        let drawBounds = CGRect(x: 0, y: 0, width: dw, height: dh)

        let deskColor = isDarkMode
            ? CIColor(red: 0.094, green: 0.094, blue: 0.102, alpha: 1.0)
            : CIColor(red: 0.925, green: 0.925, blue: 0.937, alpha: 1.0)
        var sceneCI = CIImage(color: deskColor).cropped(to: drawBounds)

        lock.lock()
        let snap = scene
        let hdrNow = useHDR
        let quality = previewQuality
        let passthrough = hdrPassthrough
        let toneCfg = liveToneOverride ?? snap?.manifest.tone
        let toneCube = liveToneCube
        let toneDrag = isDraggingTone
        let cardOv = liveCardOverride
        let stickerOv = liveStickerOverride
        let underlayTex = cachedUnderlay
        let atmSh = cachedAtmShadow
        let atmLi = cachedAtmLight
        let topCh = cachedTopChrome
        let topChExcl = cachedTopChromeExcludedIdx
        let ovHDR = cachedOverviewHDR
        let ovSDR = cachedOverviewSDR
        let ovBaseKey = cachedOverviewBaseKey
        let ovExclId = cachedOverviewExcludedPhotoId
        let splitPhotosH = cachedSplitPhotosHDR
        let splitPhotosS = cachedSplitPhotosSDR
        let splitBg = cachedSplitBgOnly
        let splitFg = cachedSplitFgOnly
        let splitKey = cachedSplitPhotosKey
        lock.unlock()

        guard let snap, let toneCfg else { return sceneCI }
        let manifest = snap.manifest
        let lw = max(1.0, manifest.logicalWidth)
        let lh = max(1.0, manifest.logicalHeight)
        let scale = max(0.01, Double(zoom * dpr))
        let scaledW = CGFloat(lw * scale)
        let scaledH = CGFloat(lh * scale)
        // CIRenderDestination.isFlipped = true => CI y=dh is screen TOP, y=0 is BOTTOM.
        let originX = (dw - scaledW) * 0.5 + panOffset.width * dpr
        let originY = (dh - scaledH) * 0.5 - panOffset.height * dpr
        let sheetRect = CGRect(x: originX, y: originY, width: scaledW, height: scaledH)

        // Sheet border shadow
        let framePad = max(1.0, 1.0 * dpr)
        let frameColor = isDarkMode
            ? CIColor(red: 0, green: 0, blue: 0, alpha: 0.38)
            : CIColor(red: 0, green: 0, blue: 0, alpha: 0.12)
        let sheetFrame = CIImage(color: frameColor)
            .cropped(to: CGRect(x: originX - framePad, y: originY - framePad * 2, width: scaledW + framePad * 2, height: scaledH + framePad * 3))
        sceneCI = sheetFrame.composited(over: sceneCI).cropped(to: drawBounds)

        // Compute visible logical rect (Y-down!) with generous margin for rotation & shadows
        let invScale = 1.0 / scale
        let visX0 = Double((0 - originX)) * invScale
        let visX1 = Double((dw - originX)) * invScale
        let ciBottomToLogicalMaxY = lh - Double((0 - originY)) * invScale
        let ciTopToLogicalMinY = lh - Double((dh - originY)) * invScale
        let padLogical = 220.0
        let visRect = CGRect(
            x: visX0 - padLogical,
            y: ciTopToLogicalMinY - padLogical,
            width: (visX1 - visX0) + padLogical * 2,
            height: (ciBottomToLogicalMaxY - ciTopToLogicalMinY) + padLogical * 2
        )

        var visibleCards: [(RenderPlacedPhoto, RenderPhotoAsset)] = []
        visibleCards.reserveCapacity(min(64, snap.sortedPlaced.count))
        for rawItem in snap.sortedPlaced {
            if rawItem.hidden { continue }
            guard let asset = snap.assetsById[rawItem.photoId] else { continue }
            let item = applyOverride(rawItem, cardOv)
            let diag = hypot(item.width, item.height) * 0.68
            let box = CGRect(x: item.x - diag, y: item.y - diag, width: diag * 2, height: diag * 2)
            if box.intersects(visRect) {
                visibleCards.append((item, asset))
            }
        }

        let effectiveHDR = hdrNow && manifest.useHDR
        let toneKey = Self.computeToneKey(toneCfg)

        // Decide fast overview path (>48 visible cards) vs razor-sharp direct per-card Retina path (<=48)
        let useOverviewPath = visibleCards.count > Self.directCardThreshold

        let canvasCI: CIImage
        if useOverviewPath {
            pyramid.setVisiblePhotoIds([])

            // 1. Live tone scrubbing on full wall using split photo layer (instant 120fps!)
            if (toneDrag || passthrough),
               splitKey == snap.overviewKey,
               let bg = splitBg,
               let fg = splitFg,
               let photos = (effectiveHDR ? splitPhotosH : splitPhotosS) ?? splitPhotosS ?? splitPhotosH {
                var acc = bg.image
                let gradedPhotos = passthrough
                    ? photos.image
                    : HDRCompositor.applyToneFilter(to: photos.image, cubeInfo: toneCube, isHDR: effectiveHDR)
                let grainVal = passthrough ? 0 : (toneCfg.grain ?? 0)
                let finalPhotos = grainVal > 0.015 ? HDRCompositor.photoGrain(gradedPhotos, amount: grainVal) : gradedPhotos
                acc = finalPhotos.composited(over: acc).cropped(to: bg.image.extent)
                acc = fg.image.composited(over: acc).cropped(to: bg.image.extent)
                acc = compositeAtmAndChrome(over: acc, bounds: bg.image.extent, atmSh: atmSh, atmLi: atmLi, topCh: topCh, topChExcl: topChExcl, isHDR: effectiveHDR, snap: snap, stickerOv: stickerOv)
                canvasCI = placeCanvasImage(acc, to: sheetRect)
            } else {
                // 2. Cached dual-mode overview (instant <1ms HDR <-> SDR toggle!)
                let targetOv = effectiveHDR ? (ovHDR ?? ovSDR) : (ovSDR ?? ovHDR)
                if let ov = targetOv {
                    if ovBaseKey != snap.overviewKey || (ovExclId != cardOv?.photoId && cardOv != nil) || (effectiveHDR ? ovHDR : ovSDR) == nil {
                        scheduleOverviewBakeIfNeeded(
                            snap: snap,
                            isHDR: effectiveHDR,
                            excludedPhotoId: cardOv?.photoId,
                            tone: toneCfg,
                            toneKey: toneKey,
                            warmOpposite: false
                        )
                    }
                    if toneDrag {
                        scheduleSplitOverviewBakeIfNeeded(snap: snap, isHDR: effectiveHDR)
                    }
                    var placedOv = placeCanvasImage(ov.image, to: sheetRect)
                    // Draw live dragged card on top at 120fps!
                    if let cov = cardOv,
                       let baseItem = snap.sortedPlaced.first(where: { $0.photoId == cov.photoId }),
                       let asset = snap.assetsById[cov.photoId] {
                        let liveItem = applyOverride(baseItem, cov)
                        let cardCI = renderSingleCard(
                            item: liveItem,
                            asset: asset,
                            manifest: manifest,
                            originX: originX,
                            originY: originY,
                            lh: lh,
                            scale: scale,
                            useHDR: effectiveHDR,
                            quality: quality,
                            toneCube: toneCube,
                            toneCfg: toneCfg,
                            passthrough: passthrough,
                            enqueueMissing: true
                        )
                        placedOv = cardCI.composited(over: placedOv).cropped(to: drawBounds)
                    }
                    canvasCI = placedOv
                } else {
                    if waitForOverviewIfEmpty {
                        if let baked = bakeOverviewSync(snap: snap, isHDR: effectiveHDR, excludedPhotoId: nil, tone: toneCfg, toneKey: toneKey) {
                            canvasCI = placeCanvasImage(baked.image, to: sheetRect)
                        } else {
                            canvasCI = CIImage(color: CIColor(red: 0.92, green: 0.90, blue: 0.86, alpha: 1.0)).cropped(to: sheetRect)
                        }
                    } else {
                        scheduleOverviewBakeIfNeeded(
                            snap: snap,
                            isHDR: effectiveHDR,
                            excludedPhotoId: nil,
                            tone: toneCfg,
                            toneKey: toneKey,
                            warmOpposite: true
                        )
                        if let ul = underlayTex {
                            canvasCI = placeCanvasImage(ul.image, to: sheetRect)
                        } else {
                            canvasCI = CIImage(color: CIColor(red: 0.92, green: 0.90, blue: 0.86, alpha: 1.0)).cropped(to: sheetRect)
                        }
                    }
                }
            }
        } else {
            // Direct per-card Retina viewport rendering (ONLY visible <=48 cards!)
            pyramid.setVisiblePhotoIds(Set(visibleCards.map { $0.0.photoId }))

            var acc = CIImage(color: .clear).cropped(to: sheetRect)
            if let ul = underlayTex, ul.key == snap.underlayKey {
                acc = placeCanvasImage(ul.image, to: sheetRect)
            } else {
                // Fast flat paper fallback while underlay GPU texture finishes baking (<20ms)
                let bgHex = Self.fallbackBgHex(manifest: manifest)
                let c = ProceduralMaterials.parseHex(bgHex)
                acc = CIImage(color: CIColor(red: c.r, green: c.g, blue: c.b, alpha: 1.0)).cropped(to: sheetRect)
                scheduleUnderlayBakeIfNeeded(snap: snap)
            }

            if atmSh == nil && atmLi == nil && topCh == nil {
                scheduleChromeBakeIfNeeded(snap: snap, excludedStickerIdx: stickerOv?.stickerIndex)
            } else if topChExcl != stickerOv?.stickerIndex {
                scheduleChromeBakeIfNeeded(snap: snap, excludedStickerIdx: stickerOv?.stickerIndex)
            }

            for (idx, pair) in visibleCards.enumerated() {
                let (item, asset) = pair
                let cardCI = renderSingleCard(
                    item: item,
                    asset: asset,
                    manifest: manifest,
                    originX: originX,
                    originY: originY,
                    lh: lh,
                    scale: scale,
                    useHDR: effectiveHDR,
                    quality: quality,
                    toneCube: toneCube,
                    toneCfg: toneCfg,
                    passthrough: passthrough,
                    enqueueMissing: true
                )
                acc = cardCI.composited(over: acc).cropped(to: sheetRect)

                // Guard against Metal shader texture binding limit when >16 cards are visible
                if visibleCards.count > 16 && (idx + 1) % 16 == 0 && (idx + 1) < visibleCards.count {
                    acc = flushViewportIfPossible(acc, bounds: sheetRect, isHDR: effectiveHDR)
                }
            }

            acc = compositeAtmAndChromeViewport(
                over: acc,
                sheetRect: sheetRect,
                originX: originX,
                originY: originY,
                lw: lw,
                lh: lh,
                scale: scale,
                atmSh: atmSh,
                atmLi: atmLi,
                topCh: topCh,
                topChExcl: topChExcl,
                isHDR: effectiveHDR,
                snap: snap,
                stickerOv: stickerOv
            )
            canvasCI = acc
        }

        var composed = canvasCI.composited(over: sceneCI).cropped(to: drawBounds)
        if effectiveHDR {
            let cap = CGFloat(max(1.0, toneCfg.hdrHeadroom))
            composed = composed.applyingFilter("CIColorClamp", parameters: [
                "inputMinComponents": CIVector(x: 0, y: 0, z: 0, w: 0),
                "inputMaxComponents": CIVector(x: cap, y: cap, z: cap, w: 1),
            ]).cropped(to: drawBounds)
        } else {
            composed = composed.applyingFilter("CIColorClamp", parameters: [
                "inputMinComponents": CIVector(x: 0, y: 0, z: 0, w: 0),
                "inputMaxComponents": CIVector(x: 1, y: 1, z: 1, w: 1),
            ]).cropped(to: drawBounds)
        }
        return composed
    }

    /// Renders an on-demand crisp SDR snapshot (used by `MomentsPreviewSheetView`).
    public func renderSnapshotSDR(maxEdge: Int = 1600) -> CGImage? {
        lock.lock()
        let snap = scene
        let tone = liveToneOverride ?? snap?.manifest.tone
        lock.unlock()
        guard let snap, let tone else { return nil }

        let lw = snap.manifest.logicalWidth
        let lh = snap.manifest.logicalHeight
        let s = min(1.0, Double(maxEdge) / max(1.0, max(lw, lh)))
        let tw = max(1, Int(round(lw * s)))
        let th = max(1, Int(round(lh * s)))
        let bounds = CGRect(x: 0, y: 0, width: tw, height: th)

        if let baked = bakeOverviewSync(snap: snap, isHDR: false, excludedPhotoId: nil, tone: tone, toneKey: Self.computeToneKey(tone), maxEdgeOverride: Double(maxEdge)) {
            let img = baked.image.transformed(by: CGAffineTransform(scaleX: CGFloat(tw) / max(1, baked.image.extent.width), y: CGFloat(th) / max(1, baked.image.extent.height))).cropped(to: bounds)
            return HDRCompositor.sharedContext.createCGImage(img, from: bounds, format: .RGBA8, colorSpace: HDRCompositor.displayP3)
        }
        return nil
    }

    // MARK: - Single Card GPU Composition

    private func renderSingleCard(
        item: RenderPlacedPhoto,
        asset: RenderPhotoAsset,
        manifest: RenderSceneManifest,
        originX: CGFloat,
        originY: CGFloat,
        lh: Double,
        scale: Double,
        useHDR: Bool,
        quality: InteractivePreviewQuality,
        toneCube: (data: Data, saturation: Double, isIdentity: Bool),
        toneCfg: RenderToneConfig,
        passthrough: Bool,
        enqueueMissing: Bool,
        forceThumbOnly: Bool = false
    ) -> CIImage {
        let isFreeform = (manifest.styleId == "photowall" || manifest.styleId == "polaroid")
        let isPostcard = manifest.styleId == "postcard"
        let isGallery = manifest.styleId == "gallery"
        let isSlideMount = (manifest.styleId == "film" && (manifest.film.style ?? "") == "slideMount")
        let screenLongPx = max(item.width, item.height) * scale * max(1.0, item.cropZoom)

        let trimScale: Double = {
            if forceThumbOnly { return 0.5 }
            if scale <= 0.65 { return 0.5 }
            if scale <= 1.35 { return 1.0 }
            return 2.0
        }()

        let trim = getOrRenderTrim(item: item, asset: asset, manifest: manifest, trimScale: trimScale)
        let ratio = CGFloat(scale / trim.trimScale)
        let cx = originX + CGFloat(item.x * scale)
        let cy = originY + CGFloat((lh - item.y) * scale)
        let rotRad = CGFloat(-item.rotation * .pi / 180.0)

        let placePatch: (CIImage) -> CIImage = { img in
            img.transformed(by: CGAffineTransform(translationX: -trim.patchW * 0.5, y: -trim.patchH * 0.5)
                .concatenating(CGAffineTransform(scaleX: ratio, y: ratio))
                .concatenating(CGAffineTransform(rotationAngle: rotRad))
                .concatenating(CGAffineTransform(translationX: cx, y: cy)))
        }

        let desiredTier: ImagePyramidTier = {
            if forceThumbOnly { return .thumb }
            switch quality {
            case .original: return .original
            case .hd:
                if screenLongPx > 920 { return .original }
                if screenLongPx > 320 { return .medium1280 }
                return .thumb
            case .fast:
                return screenLongPx > 920 ? .medium1280 : .thumb
            }
        }()

        let photoSrc: CIImage?
        if forceThumbOnly {
            photoSrc = pyramid.loadThumbSync(photoId: asset.id, filePath: asset.filePath, isHDR: asset.isHDR, useHDR: useHDR)
        } else {
            photoSrc = pyramid.bestImage(
                photoId: asset.id,
                filePath: asset.filePath,
                isHDR: asset.isHDR,
                useHDR: useHDR,
                desiredTier: desiredTier,
                enqueueMissing: enqueueMissing
            )
        }

        var acc = CIImage.empty()
        if let back = trim.backing {
            acc = placePatch(back)
        }

        let bw = manifest.styleId == "standard" ? CGFloat(manifest.standard.borderWidth * trim.trimScale) : 0
        let targetW = max(2, trim.localInner.width - bw * 2)
        let targetH = max(2, trim.localInner.height - bw * 2)
        let offsetX = trim.localInner.minX + bw
        let offsetY = trim.patchH - (trim.localInner.maxY - bw)
        let photoTransform = CGAffineTransform(translationX: offsetX, y: offsetY)
            .concatenating(CGAffineTransform(translationX: -trim.patchW * 0.5, y: -trim.patchH * 0.5))
            .concatenating(CGAffineTransform(scaleX: ratio, y: ratio))
            .concatenating(CGAffineTransform(rotationAngle: rotRad))
            .concatenating(CGAffineTransform(translationX: cx, y: cy))

        let photoCI: CIImage
        if let src = photoSrc {
            var fit = HDRCompositor.fitCover(source: src, targetWidth: targetW, targetHeight: targetH, cropX: item.cropX, cropY: item.cropY, cropZoom: item.cropZoom)
            if !passthrough {
                let effectiveCube = item.photoTone.map { HDRCompositor.buildColorCubeData(tone: $0) } ?? toneCube
                fit = HDRCompositor.applyToneFilter(to: fit, cubeInfo: effectiveCube, isHDR: useHDR, gain: useHDR ? (item.highlightGain ?? 1.0) : 1.0)
                if useHDR && !asset.isHDR {
                    fit = HDRCompositor.expandHighlights(fit, amount: toneCfg.expandSDR ?? 0)
                }
                let blur = manifest.styleId == "standard" ? (manifest.standard.edgeBlur ?? 0) : 0
                if blur > 0.001 {
                    let corner = Self.photoCornerRadius(manifest: manifest, w: targetW, h: targetH, bw: bw, s: trim.trimScale)
                    fit = HDRCompositor.edgeFocus(fit, amount: blur, corner: corner)
                }
                let grain = toneCfg.grain ?? 0
                if grain > 0.015 {
                    fit = HDRCompositor.photoGrain(fit, amount: grain)
                }
            }
            let photoCorner = Self.photoCornerRadius(manifest: manifest, w: targetW, h: targetH, bw: bw, s: trim.trimScale)
            let feather = manifest.styleId == "standard" ? (manifest.standard.feather ?? 0) : 0
            if photoCorner > 0.5 || feather > 0,
               let maskCG = HDRCompositor.createClipMask(
                width: max(1, Int(round(targetW))),
                height: max(1, Int(round(targetH))),
                cornerRadius: photoCorner,
                frame: isFreeform ? (item.frameOverride ?? manifest.photowall.frame) : (isPostcard ? "postcard" : (isSlideMount ? "slideMount" : (isGallery ? "galleryMat" : "borderless"))),
                decorSeed: item.decorSeed ?? 1,
                feather: feather
               ) {
                let maskCI = CIImage(cgImage: maskCG).transformed(by: CGAffineTransform(scaleX: targetW / CGFloat(maskCG.width), y: targetH / CGFloat(maskCG.height)))
                let clear = CIImage(color: .clear).cropped(to: CGRect(x: 0, y: 0, width: targetW, height: targetH))
                if let blend = CIFilter(name: "CIBlendWithMask", parameters: [
                    kCIInputImageKey: fit, kCIInputBackgroundImageKey: clear, kCIInputMaskImageKey: maskCI,
                ])?.outputImage {
                    fit = blend
                }
            }
            photoCI = fit.transformed(by: photoTransform)
        } else {
            let placeholder = CIImage(color: CIColor(red: 0.78, green: 0.76, blue: 0.72, alpha: 1.0))
                .cropped(to: CGRect(x: 0, y: 0, width: targetW, height: targetH))
            photoCI = placeholder.transformed(by: photoTransform)
        }

        acc = acc.extent.isEmpty ? photoCI : photoCI.composited(over: acc)
        if let over = trim.overlay {
            acc = placePatch(over).composited(over: acc)
        }
        return acc
    }

    // MARK: - Per-Card Frame & Fastener Trim Cache

    private func getOrRenderTrim(
        item: RenderPlacedPhoto,
        asset: RenderPhotoAsset,
        manifest: RenderSceneManifest,
        trimScale: Double
    ) -> CachedCardTrim {
        let isFreeform = (manifest.styleId == "photowall" || manifest.styleId == "polaroid")
        let isPostcard = manifest.styleId == "postcard"
        let isGallery = manifest.styleId == "gallery"
        let isSlideMount = (manifest.styleId == "film" && (manifest.film.style ?? "") == "slideMount")
        let isHasselblad = (manifest.styleId == "film" && (manifest.film.style ?? "") == "hasselblad")

        let frameId: String = manifest.styleId == "photowall"
            ? (item.frameOverride ?? manifest.photowall.frame)
            : (manifest.styleId == "polaroid" ? "polaroid" : (isGallery ? "galleryMat" : "borderless"))
        let fastenerId: String = manifest.styleId == "photowall"
            ? (item.fastenerOverride ?? manifest.photowall.fastener)
            : (item.fastenerOverride ?? "woodenPeg")
        let fastenerColor: String = item.fastenerColorOverride ?? manifest.photowall.fastenerColor
        let borderScale: Double = manifest.styleId == "photowall"
            ? manifest.photowall.frameBorderWidth
            : (isGallery ? (manifest.gallery?.matWidth ?? 1.1) : 1.0)
        let shadowElev = manifest.styleId == "photowall"
            ? manifest.photowall.shadowElevation
            : (isPostcard ? (manifest.postcard?.shadowElevation ?? 0.9) : 0.0)
        let shadowSoft = manifest.styleId == "photowall" ? manifest.photowall.shadowSoftness : 1.1
        let lightAng = manifest.styleId == "photowall" ? manifest.photowall.lightAngle : 132

        let rawOuterW = item.width * trimScale
        let rawOuterH = item.height * trimScale
        let rawPad = (isFreeform || isPostcard || isGallery) ? max(28.0 * trimScale, min(rawOuterW, rawOuterH) * 0.25 * max(0.8, shadowElev)) : 8.0 * trimScale
        let maxRaw = max(rawOuterW + rawPad * 2, rawOuterH + rawPad * 2)
        let effectiveScale = maxRaw > 2048.0 ? trimScale * (2048.0 / maxRaw) : trimScale

        let keyParts: [String] = [
            item.photoId,
            manifest.styleId,
            manifest.materialRenderMode ?? "classic2d",
            String(format: "%.2f", effectiveScale),
            "\(Int(round(item.width)))x\(Int(round(item.height)))",
            "\(item.decorSeed ?? 0)",
            "\(item.tapeVariant ?? 0)",
            item.captionOverride ?? "",
            frameId,
            fastenerId,
            fastenerColor,
            String(format: "%.2f", borderScale),
            manifest.photowall.frameColor,
            manifest.photowall.lift ?? "",
            manifest.photowall.fixing ?? "",
            manifest.photowall.mountMode ?? "",
            String(format: "%.2f/%.2f/%.2f/%.2f/%.1f", shadowElev, manifest.photowall.shadowStrength ?? 1.0, shadowSoft, manifest.photowall.shadowWarmth, lightAng),
            manifest.photowall.polaroidCaption ? "1" : "0",
            (manifest.photowall.showDateStamp ?? true) ? "1" : "0",
            (manifest.photowall.showCameraStamp ?? true) ? "1" : "0",
            item.placardText ?? "",
            "\(item.art?.count ?? 0)_\(item.imprint?.count ?? 0)",
            manifest.styleId == "standard" ? "\(manifest.standard.borderWidth)|\(manifest.standard.borderColor)|\(manifest.standard.cornerRadius)|\(manifest.standard.tileShape ?? "")" : "",
            isGallery ? "\(manifest.gallery?.frameMaterial ?? "")|\(manifest.gallery?.showPlacards ?? false ? 1 : 0)" : "",
            manifest.styleId == "film" ? "\(manifest.film.style ?? "")|\(manifest.film.stockColor)|\(manifest.film.heroGreasePencil && item.isHero ? 1 : 0)" : "",
        ]
        let trimKey = keyParts.joined(separator: "|") as NSString
        if let hit = trimCache.object(forKey: trimKey) {
            return hit
        }

        let s = effectiveScale
        let outerW = item.width * s
        let outerH = item.height * s
        let innerRect: CGRect = {
            if isPostcard {
                let ins = min(outerW, outerH) * 0.055
                return CGRect(x: ins, y: ins, width: max(4, outerW - ins * 2), height: max(4, outerH - ins * 2))
            }
            if isSlideMount {
                return CGRect(x: outerW * 0.11, y: outerH * 0.13, width: max(4, outerW * 0.78), height: max(4, outerH * 0.74))
            }
            return ProceduralMaterials.computeInnerPhotoRect(outerW: outerW, outerH: outerH, frame: frameId, borderScale: borderScale)
        }()

        let padMargin = (isFreeform || isPostcard || isGallery) ? max(28.0 * s, min(outerW, outerH) * 0.25 * max(0.8, shadowElev)) : 8.0 * s
        let patchW = max(2, Int(ceil(outerW + padMargin * 2)))
        let patchH = max(2, Int(ceil(outerH + padMargin * 2)))
        let localOuter = CGRect(x: padMargin, y: padMargin, width: outerW, height: outerH)
        let localInner = CGRect(x: padMargin + innerRect.minX, y: padMargin + innerRect.minY, width: innerRect.width, height: innerRect.height)

        var backCI: CIImage?
        if isFreeform && frameId != "postcard", let fCtx = ProceduralMaterials.makeTopDownContext(width: patchW, height: patchH) {
            fCtx.clear(CGRect(x: 0, y: 0, width: patchW, height: patchH))
            ProceduralMaterials.drawFrameBacking(
                ctx: fCtx, outerRect: localOuter, innerRect: localInner,
                frame: frameId, frameColorHex: manifest.photowall.frameColor, lift: manifest.photowall.lift,
                shadowElevation: shadowElev, shadowStrength: manifest.photowall.shadowStrength ?? 1, shadowSoftness: shadowSoft, shadowWarmth: manifest.photowall.shadowWarmth,
                lightAngleDeg: lightAng, decorSeed: item.decorSeed ?? 12345, scale: CGFloat(s),
                asset: asset, showPolaroidCaption: manifest.photowall.polaroidCaption,
                showDateInCaption: manifest.photowall.showDateStamp ?? true, captionOverride: item.captionOverride,
                showCameraInCaption: manifest.photowall.showCameraStamp ?? true
            )
            if let cg = fCtx.makeImage() { backCI = CIImage(cgImage: cg) }
        } else if (isSlideMount || isPostcard || frameId == "postcard"), let art = item.art, let ctx = ProceduralMaterials.makeTopDownContext(width: patchW, height: patchH) {
            ctx.clear(CGRect(x: 0, y: 0, width: patchW, height: patchH))
            let elevation = (isSlideMount ? 0.55 : shadowElev) * s
            ctx.setShadow(offset: CGSize(width: 3 * elevation, height: -8 * elevation), blur: 16 * elevation * (isFreeform ? shadowSoft : 1), color: ProceduralMaterials.cgColor("#271b10", alpha: 0.23 * (isFreeform ? (manifest.photowall.shadowStrength ?? 1) : 1)))
            let r = (art.first?.r ?? 0) * s
            ctx.setFillColor(ProceduralMaterials.cgColor(art.first?.ink ?? "#fbf6e7"))
            ctx.addPath(CGPath(roundedRect: localOuter, cornerWidth: r, cornerHeight: r, transform: nil))
            ctx.fillPath()
            ctx.setShadow(offset: .zero, blur: 0, color: nil)
            ctx.translateBy(x: localOuter.minX, y: localOuter.minY)
            ctx.scaleBy(x: s, y: s)
            ProceduralMaterials.drawPrint(ctx, art)
            if let cg = ctx.makeImage() { backCI = CIImage(cgImage: cg) }
        } else if isGallery, let gal = manifest.gallery, let gCtx = ProceduralMaterials.makeTopDownContext(width: patchW, height: patchH) {
            gCtx.clear(CGRect(x: 0, y: 0, width: patchW, height: patchH))
            if let art = item.art {
                let depth = min(outerW, outerH) * 0.035
                gCtx.setShadow(offset: CGSize(width: depth * 0.5, height: -depth * 1.5), blur: depth * 2.4, color: ProceduralMaterials.cgColor("#261e18", alpha: 0.28))
                gCtx.setFillColor(ProceduralMaterials.cgColor("#654832"))
                gCtx.fill(localOuter)
                gCtx.setShadow(offset: .zero, blur: 0, color: nil)
                gCtx.saveGState()
                gCtx.translateBy(x: localOuter.minX, y: localOuter.minY)
                gCtx.scaleBy(x: s, y: s)
                ProceduralMaterials.drawPrint(gCtx, art)
                gCtx.restoreGState()
            } else {
                ProceduralMaterials.drawGalleryFrameBacking(ctx: gCtx, outerRect: localOuter, innerRect: localInner, material: gal.frameMaterial, placardText: item.placardText, showPlacard: gal.showPlacards, scale: CGFloat(s))
            }
            if let cg = gCtx.makeImage() { backCI = CIImage(cgImage: cg) }
        } else if manifest.styleId == "standard" && manifest.standard.borderWidth > 0.1, let bCtx = ProceduralMaterials.makeTopDownContext(width: patchW, height: patchH) {
            bCtx.clear(CGRect(x: 0, y: 0, width: patchW, height: patchH))
            let cr = manifest.standard.tileShape == "circle" ? min(outerW, outerH) * 0.5 : (manifest.standard.tileShape == "rounded" ? min(outerW, outerH) * 0.14 : min(min(outerW, outerH) * 0.5, manifest.standard.cornerRadius * s))
            bCtx.setFillColor(ProceduralMaterials.cgColor(manifest.standard.borderColor))
            bCtx.addPath(CGPath(roundedRect: localOuter, cornerWidth: cr, cornerHeight: cr, transform: nil))
            bCtx.fillPath()
            if let cg = bCtx.makeImage() { backCI = CIImage(cgImage: cg) }
        }

        var overCI: CIImage?
        let needsFastener = isFreeform && manifest.styleId == "photowall"
        let needContactPencil = isHasselblad && manifest.film.heroGreasePencil && item.isHero
        if (needsFastener && fastenerId != "none") || isPostcard || frameId == "postcard" || needContactPencil || isHasselblad {
            if let tCtx = ProceduralMaterials.makeTopDownContext(width: patchW, height: patchH) {
                tCtx.clear(CGRect(x: 0, y: 0, width: patchW, height: patchH))
                if let art = item.imprint {
                    tCtx.saveGState()
                    tCtx.translateBy(x: localOuter.minX, y: localOuter.minY)
                    tCtx.scaleBy(x: s, y: s)
                    ProceduralMaterials.drawPrint(tCtx, art)
                    tCtx.restoreGState()
                }
                if needsFastener && fastenerId != "none" {
                    let fix = manifest.photowall.mountMode == "twine" ? nil : manifest.photowall.fixing
                    let dx: Double = fix == "left" ? -0.31 : fix == "right" ? 0.31 : fix == "varied" ? (Double((item.decorSeed ?? 0) % 7) - 3) * 0.095 : 0
                    let offsets: [Double] = fastenerId == "photoCorners" ? [0] : fix == "pair" ? [-0.31, 0.31] : [dx]
                    for offset in offsets {
                        tCtx.saveGState()
                        tCtx.translateBy(x: offset * outerW, y: 0)
                        ProceduralMaterials.drawFastener(
                            ctx: tCtx, outerRect: localOuter, innerRect: localInner, fastener: fastenerId,
                            colorHex: fastenerColor,
                            tapeVariant: fix == nil ? (item.tapeVariant ?? 0) : 0,
                            lightAngleDeg: lightAng, decorSeed: item.decorSeed ?? 12345,
                            scale: CGFloat(s), usePbr3D: manifest.materialRenderMode == "pbr3d"
                        )
                        tCtx.restoreGState()
                    }
                }
                if isHasselblad {
                    let ns = max(2.5, min(outerW, outerH) * 0.022)
                    tCtx.setFillColor(ProceduralMaterials.cgColor(manifest.film.stockColor == "ivoryLight" ? "#F5F2EB" : "#1E1D1B"))
                    for nyFrac in [0.14, 0.24] {
                        let ny = localInner.minY + localInner.height * CGFloat(nyFrac)
                        tCtx.beginPath()
                        tCtx.move(to: CGPoint(x: localInner.minX - 0.5, y: ny - ns * 0.7))
                        tCtx.addLine(to: CGPoint(x: localInner.minX + ns * 1.1, y: ny))
                        tCtx.addLine(to: CGPoint(x: localInner.minX - 0.5, y: ny + ns * 0.7))
                        tCtx.closePath()
                        tCtx.fillPath()
                    }
                }
                if needContactPencil {
                    tCtx.setStrokeColor(ProceduralMaterials.cgColor("#D16652", alpha: 0.85))
                    tCtx.setLineWidth(max(2.0, min(outerW, outerH) * 0.025))
                    tCtx.strokeEllipse(in: localInner.insetBy(dx: -6 * CGFloat(s), dy: -6 * CGFloat(s)))
                }
                if let cg = tCtx.makeImage() { overCI = CIImage(cgImage: cg) }
            }
        }

        let cost = (backCI != nil ? 1 : 0) * patchW * patchH * 4 + (overCI != nil ? 1 : 0) * patchW * patchH * 4
        let entry = CachedCardTrim(
            backing: backCI,
            overlay: overCI,
            patchW: CGFloat(patchW),
            patchH: CGFloat(patchH),
            localInner: localInner,
            trimScale: s,
            costBytes: max(1024, cost)
        )
        trimCache.setObject(entry, forKey: trimKey, cost: entry.costBytes)
        return entry
    }

    // MARK: - Background GPU Layer Bakers (Underlay / Atmosphere / Chrome / Overview)

    private func scheduleUnderlayBakeIfNeeded(snap: SceneSnapshot) {
        lock.lock()
        if cachedUnderlay?.key == snap.underlayKey || bakeInFlightUnderlay {
            lock.unlock()
            return
        }
        bakeInFlightUnderlay = true
        beginActivityLocked()
        lock.unlock()

        bakeQueue.async { [weak self] in
            defer {
                if let self {
                    self.lock.lock()
                    self.bakeInFlightUnderlay = false
                    self.endActivityLocked()
                    self.lock.unlock()
                }
            }
            guard let self else { return }
            let baked = autoreleasepool { self.renderUnderlayTexture(snap: snap) }
            if let baked {
                self.lock.lock()
                if self.scene?.underlayKey == snap.underlayKey {
                    self.cachedUnderlay = baked
                }
                self.lock.unlock()
                self.notifyNeedsDisplayMain()
            }
        }
    }

    private func scheduleChromeBakeIfNeeded(snap: SceneSnapshot, excludedStickerIdx: Int?) {
        lock.lock()
        let needAtm = (cachedAtmKey != snap.atmKey)
        let needTop = (cachedTopChrome?.key != snap.topChromeKey || cachedTopChromeExcludedIdx != excludedStickerIdx)
        if (!needAtm && !needTop) || bakeInFlightChrome {
            lock.unlock()
            return
        }
        bakeInFlightChrome = true
        beginActivityLocked()
        lock.unlock()

        bakeQueue.async { [weak self] in
            defer {
                if let self {
                    self.lock.lock()
                    self.bakeInFlightChrome = false
                    self.endActivityLocked()
                    self.lock.unlock()
                }
            }
            guard let self else { return }
            if needAtm {
                let (sh, li) = autoreleasepool { self.renderAtmosphereTextures(snap: snap) }
                self.lock.lock()
                if self.scene?.atmKey == snap.atmKey {
                    self.cachedAtmShadow = sh
                    self.cachedAtmLight = li
                    self.cachedAtmKey = snap.atmKey
                }
                self.lock.unlock()
            }
            if needTop {
                let top = autoreleasepool { self.renderTopChromeTexture(snap: snap, excludedStickerIdx: excludedStickerIdx) }
                self.lock.lock()
                if self.scene?.topChromeKey == snap.topChromeKey {
                    self.cachedTopChrome = top
                    self.cachedTopChromeExcludedIdx = excludedStickerIdx
                }
                self.lock.unlock()
            }
            self.notifyNeedsDisplayMain()
        }
    }

    private func scheduleOverviewBakeIfNeeded(
        snap: SceneSnapshot,
        isHDR: Bool,
        excludedPhotoId: String?,
        tone: RenderToneConfig,
        toneKey: String,
        warmOpposite: Bool
    ) {
        let jobKey = "\(snap.overviewKey)|\(isHDR ? "H" : "S")|\(excludedPhotoId ?? "")|\(toneKey)"
        lock.lock()
        if bakeInFlightOverviewKeys.contains(jobKey) {
            lock.unlock()
            return
        }
        let alreadyGood: Bool = {
            guard cachedOverviewBaseKey == snap.overviewKey,
                  cachedOverviewToneKey == toneKey,
                  cachedOverviewExcludedPhotoId == excludedPhotoId else { return false }
            return isHDR ? (cachedOverviewHDR != nil) : (cachedOverviewSDR != nil)
        }()
        if alreadyGood && !warmOpposite {
            lock.unlock()
            return
        }
        bakeInFlightOverviewKeys.insert(jobKey)
        beginActivityLocked()
        lock.unlock()

        bakeQueue.async { [weak self] in
            defer {
                if let self {
                    self.lock.lock()
                    self.bakeInFlightOverviewKeys.remove(jobKey)
                    self.endActivityLocked()
                    self.lock.unlock()
                }
            }
            guard let self else { return }
            if !alreadyGood {
                let tex = autoreleasepool {
                    self.bakeOverviewSync(snap: snap, isHDR: isHDR, excludedPhotoId: excludedPhotoId, tone: tone, toneKey: toneKey)
                }
                if let tex {
                    self.lock.lock()
                    if self.scene?.overviewKey == snap.overviewKey {
                        if self.cachedOverviewBaseKey != snap.overviewKey || self.cachedOverviewToneKey != toneKey || self.cachedOverviewExcludedPhotoId != excludedPhotoId {
                            if isHDR {
                                self.cachedOverviewSDR = nil
                            } else {
                                self.cachedOverviewHDR = nil
                            }
                        }
                        self.cachedOverviewBaseKey = snap.overviewKey
                        self.cachedOverviewToneKey = toneKey
                        self.cachedOverviewExcludedPhotoId = excludedPhotoId
                        if isHDR {
                            self.cachedOverviewHDR = tex
                        } else {
                            self.cachedOverviewSDR = tex
                        }
                    }
                    self.lock.unlock()
                    self.notifyNeedsDisplayMain()
                }
            }
            if warmOpposite && excludedPhotoId == nil {
                let oppHDR = !isHDR
                self.lock.lock()
                let sameScene = (self.scene?.overviewKey == snap.overviewKey)
                let hasOpp = oppHDR ? (self.cachedOverviewHDR != nil) : (self.cachedOverviewSDR != nil)
                self.lock.unlock()
                if sameScene && !hasOpp {
                    let oppTex = autoreleasepool {
                        self.bakeOverviewSync(snap: snap, isHDR: oppHDR, excludedPhotoId: nil, tone: tone, toneKey: toneKey)
                    }
                    if let oppTex {
                        self.lock.lock()
                        if self.scene?.overviewKey == snap.overviewKey && self.cachedOverviewToneKey == toneKey && self.cachedOverviewExcludedPhotoId == nil {
                            if oppHDR {
                                self.cachedOverviewHDR = oppTex
                            } else {
                                self.cachedOverviewSDR = oppTex
                            }
                        }
                        self.lock.unlock()
                    }
                }
            }
        }
    }

    private func scheduleSplitOverviewBakeIfNeeded(snap: SceneSnapshot, isHDR: Bool) {
        lock.lock()
        let needSplit = (cachedSplitPhotosKey != snap.overviewKey)
            || (cachedSplitBgOnly == nil)
            || (cachedSplitFgOnly == nil)
            || (isHDR ? (cachedSplitPhotosHDR == nil) : (cachedSplitPhotosSDR == nil))
        if !needSplit || bakeInFlightSplit {
            lock.unlock()
            return
        }
        bakeInFlightSplit = true
        beginActivityLocked()
        lock.unlock()

        bakeQueue.async { [weak self] in
            defer {
                if let self {
                    self.lock.lock()
                    self.bakeInFlightSplit = false
                    self.endActivityLocked()
                    self.lock.unlock()
                }
            }
            guard let self else { return }
            let result = autoreleasepool { self.bakeSplitOverview(snap: snap, isHDR: isHDR) }
            if let result {
                self.lock.lock()
                if self.scene?.overviewKey == snap.overviewKey {
                    self.cachedSplitPhotosKey = snap.overviewKey
                    self.cachedSplitBgOnly = result.bg
                    self.cachedSplitFgOnly = result.fg
                    if isHDR {
                        self.cachedSplitPhotosHDR = result.photos
                    } else {
                        self.cachedSplitPhotosSDR = result.photos
                    }
                }
                self.lock.unlock()
                self.notifyNeedsDisplayMain()
            }
        }
    }

    private func renderUnderlayTexture(snap: SceneSnapshot) -> CachedGPUTexture? {
        let manifest = snap.manifest
        let lw = max(1.0, manifest.logicalWidth)
        let lh = max(1.0, manifest.logicalHeight)
        let s = min(1.0, Self.maxUnderlayEdge / max(lw, lh))
        let tw = max(1, Int(round(lw * s)))
        let th = max(1, Int(round(lh * s)))
        let fullW = Double(tw)
        let fullH = Double(th)
        let tileRect = RenderCanvasRect(x: 0, y: 0, width: fullW, height: fullH)
        let bounds = CGRect(x: 0, y: 0, width: tw, height: th)

        let bgCG: CGImage?
        switch manifest.styleId {
        case "photowall":
            bgCG = ProceduralMaterials.renderSurfaceTile(
                surface: manifest.photowall.surface, tintHex: manifest.photowall.surfaceTint,
                strength: manifest.photowall.surfaceTextureStrength, vignette: manifest.photowall.vignetteStrength,
                tileRect: tileRect, fullWidth: fullW, fullHeight: fullH, exportScale: s
            )
        case "polaroid":
            let pol = manifest.polaroid
            bgCG = ProceduralMaterials.renderSurfaceTile(
                surface: pol?.surface ?? "linen", tintHex: pol?.surfaceTint ?? "#E6E0D3",
                strength: pol?.surfaceTextureStrength ?? 0.8, vignette: 0.24,
                tileRect: tileRect, fullWidth: fullW, fullHeight: fullH, exportScale: s
            )
        case "film":
            let isLight = manifest.film.stockColor == "ivoryLight" || (manifest.film.style ?? "") == "slideMount"
            let glow = (manifest.film.lightboxGlow ?? true) && !isLight
            var lightCG: CGImage?
            if glow, let lCtx = ProceduralMaterials.makeTopDownContext(width: tw, height: th) {
                let cs = CGColorSpace(name: CGColorSpace.displayP3) ?? CGColorSpaceCreateDeviceRGB()
                let gColors = [ProceduralMaterials.cgColor("#FFFDF9"), ProceduralMaterials.cgColor("#FCF7EA"), ProceduralMaterials.cgColor("#F1EADB"), ProceduralMaterials.cgColor("#E4DBCA")] as CFArray
                if let rg = CGGradient(colorsSpace: cs, colors: gColors, locations: [0.0, 0.45, 0.82, 1.0]) {
                    let cx = CGFloat(fullW * 0.5)
                    let cy = CGFloat(fullH * 0.48)
                    lCtx.drawRadialGradient(rg, startCenter: CGPoint(x: cx, y: cy), startRadius: CGFloat(min(fullW, fullH) * 0.12), endCenter: CGPoint(x: cx, y: cy), endRadius: CGFloat(hypot(fullW, fullH) * 0.62), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
                    lightCG = lCtx.makeImage()
                }
            }
            bgCG = lightCG ?? ProceduralMaterials.renderSurfaceTile(
                surface: "washi", tintHex: isLight ? "#F6F3EC" : "#E5E0D7",
                strength: 0.34, vignette: isLight ? 0.08 : 0.16,
                tileRect: tileRect, fullWidth: fullW, fullHeight: fullH, exportScale: s
            )
        case "zine":
            bgCG = ProceduralMaterials.renderSurfaceTile(surface: "washi", tintHex: manifest.zine.bgColor, strength: 0.28, vignette: 0.08, tileRect: tileRect, fullWidth: fullW, fullHeight: fullH, exportScale: s)
        case "postcard":
            bgCG = ProceduralMaterials.renderSurfaceTile(surface: manifest.postcard?.surface ?? "kraft", tintHex: manifest.postcard?.surfaceTint ?? "#E2D4BD", strength: manifest.postcard?.surfaceTextureStrength ?? 0.68, vignette: 0.22, tileRect: tileRect, fullWidth: fullW, fullHeight: fullH, exportScale: s)
        case "gallery":
            bgCG = ProceduralMaterials.renderSurfaceTile(surface: "plaster", tintHex: manifest.gallery?.wallColor ?? "#F2EFE8", strength: 0.28, vignette: 0.16, tileRect: tileRect, fullWidth: fullW, fullHeight: fullH, exportScale: s)
        case "calendar":
            bgCG = ProceduralMaterials.renderSurfaceTile(surface: "washi", tintHex: manifest.calendar?.bgColor ?? "#F7F4EC", strength: 0.24, vignette: 0.05, tileRect: tileRect, fullWidth: fullW, fullHeight: fullH, exportScale: s)
        default:
            bgCG = ProceduralMaterials.renderSurfaceTile(surface: "plaster", tintHex: manifest.standard.bgColor, strength: 0.0, vignette: 0.0, tileRect: tileRect, fullWidth: fullW, fullHeight: fullH, exportScale: s)
        }

        var acc = bgCG.map { CIImage(cgImage: $0).cropped(to: bounds) } ?? CIImage(color: .white).cropped(to: bounds)

        if (manifest.styleId == "photowall" || manifest.styleId == "gallery"),
           let id = manifest.photowall.backgroundId,
           snap.sortedPlaced.contains(where: { $0.photoId == id && !$0.hidden }),
           let asset = snap.assetsById[id],
           let img = pyramid.bestImage(photoId: id, filePath: asset.filePath, isHDR: asset.isHDR, useHDR: false, desiredTier: .medium1280, enqueueMissing: false)
                ?? pyramid.loadThumbSync(photoId: id, filePath: asset.filePath, isHDR: asset.isHDR, useHDR: false) {
            let mix = CGFloat(manifest.photowall.backgroundMix ?? 0.45)
            let wp = HDRCompositor.fitCover(source: img, targetWidth: CGFloat(fullW), targetHeight: CGFloat(fullH), cropX: 0, cropY: 0, cropZoom: 1)
                .cropped(to: bounds)
                .applyingFilter("CIColorMatrix", parameters: ["inputAVector": CIVector(x: 0, y: 0, z: 0, w: mix)])
            acc = wp.composited(over: acc).cropped(to: bounds)
        }

        if !snap.underlayDecorations.isEmpty, let dCtx = ProceduralMaterials.makeTopDownContext(width: tw, height: th) {
            dCtx.clear(bounds)
            var masked = false
            if let d = snap.underlayDecorations.first(where: { $0.kind == "poster" }),
               let mark = d.art?.first, let id = mark.photoId,
               let asset = snap.assetsById[id] {
                ProceduralMaterials.drawDecorations(ctx: dCtx, decorations: [d], styleId: manifest.styleId, filmCfg: manifest.film, zineCfg: manifest.zine, tileRect: tileRect, exportScale: s, usePbr3D: manifest.materialRenderMode == "pbr3d")
                if let matte = dCtx.makeImage(),
                   let src = pyramid.loadThumbSync(photoId: id, filePath: asset.filePath, isHDR: asset.isHDR, useHDR: false) {
                    let mask = CIImage(cgImage: matte)
                    let fitted = HDRCompositor.fitCover(source: src, targetWidth: d.width * s, targetHeight: d.height * s, cropX: mark.cropX ?? 0, cropY: mark.cropY ?? 0, cropZoom: mark.zoom ?? 1)
                        .transformed(by: CGAffineTransform(translationX: d.x * s, y: fullH - (d.y + d.height) * s))
                    acc = fitted.applyingFilter("CIBlendWithAlphaMask", parameters: [kCIInputBackgroundImageKey: acc, kCIInputMaskImageKey: mask]).cropped(to: bounds)
                    masked = true
                }
                dCtx.clear(bounds)
            }
            ProceduralMaterials.drawDecorations(
                ctx: dCtx,
                decorations: snap.underlayDecorations.filter { !(masked && $0.kind == "poster") },
                styleId: manifest.styleId, filmCfg: manifest.film, zineCfg: manifest.zine,
                tileRect: tileRect, exportScale: s, usePbr3D: manifest.materialRenderMode == "pbr3d"
            )
            if let dCG = dCtx.makeImage() {
                acc = CIImage(cgImage: dCG).composited(over: acc).cropped(to: bounds)
            }
        }
        return makeGPUTexture(acc, bounds: bounds, key: snap.underlayKey, isHDR: false)
    }

    private func renderAtmosphereTextures(snap: SceneSnapshot) -> (CachedGPUTexture?, CachedGPUTexture?) {
        let manifest = snap.manifest
        let atmMode: String = manifest.atmosphere?.mode ?? ((manifest.styleId == "photowall" && manifest.photowall.komorebi) ? "komorebi" : "none")
        let atmInt: Double = manifest.atmosphere?.intensity ?? manifest.photowall.komorebiStrength
        guard atmMode != "none" && atmInt > 0.01 else { return (nil, nil) }

        let lw = max(1.0, manifest.logicalWidth)
        let lh = max(1.0, manifest.logicalHeight)
        let s = min(1.0, 1280.0 / max(lw, lh))
        let tw = max(1, Int(round(lw * s)))
        let th = max(1, Int(round(lh * s)))
        let bounds = CGRect(x: 0, y: 0, width: tw, height: th)

        let masks = ProceduralMaterials.makeAtmosphereMasks(
            mode: atmMode,
            intensity: atmInt,
            angleDeg: manifest.atmosphere?.angle ?? manifest.photowall.lightAngle,
            softness: manifest.atmosphere?.softness ?? 0.85,
            warmth: manifest.atmosphere?.warmth ?? 0.66,
            fullWidth: Double(tw),
            fullHeight: Double(th)
        )
        let blurRad = max(2.0, (atmMode == "komorebi" ? 9.0 : atmMode == "venetianSoft" ? 10.0 : 16.0) * (manifest.atmosphere?.softness ?? 0.85))
        let mapToCanvas: (CGImage) -> CIImage = { cg in
            let raw = CIImage(cgImage: cg)
            let blurred = raw.clampedToExtent().applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: blurRad]).cropped(to: raw.extent)
            return blurred
                .transformed(by: CGAffineTransform(scaleX: CGFloat(tw) / max(1, CGFloat(cg.width)), y: CGFloat(th) / max(1, CGFloat(cg.height))))
                .cropped(to: bounds)
        }
        let shTex = masks.shadow.flatMap { cg -> CachedGPUTexture? in
            let img = mapToCanvas(cg).composited(over: CIImage(color: .white).cropped(to: bounds)).cropped(to: bounds)
            return makeGPUTexture(img, bounds: bounds, key: snap.atmKey, isHDR: false)
        }
        let liTex = masks.light.flatMap { cg -> CachedGPUTexture? in
            let img = mapToCanvas(cg).cropped(to: bounds)
            return makeGPUTexture(img, bounds: bounds, key: snap.atmKey, isHDR: false)
        }
        return (shTex, liTex)
    }

    private func renderTopChromeTexture(snap: SceneSnapshot, excludedStickerIdx: Int?) -> CachedGPUTexture? {
        let manifest = snap.manifest
        let hasFrame = (manifest.canvasFrame?.style ?? "none") != "none"
        let hasStamp = manifest.stamp.enabled
        let hasDecor = !snap.ephemeraDecorations.isEmpty || !snap.stickerDecorations.isEmpty
        guard hasFrame || hasStamp || hasDecor else { return nil }

        let lw = max(1.0, manifest.logicalWidth)
        let lh = max(1.0, manifest.logicalHeight)
        let s = min(1.0, Self.maxUnderlayEdge / max(lw, lh))
        let tw = max(1, Int(round(lw * s)))
        let th = max(1, Int(round(lh * s)))
        let fullW = Double(tw)
        let fullH = Double(th)
        let tileRect = RenderCanvasRect(x: 0, y: 0, width: fullW, height: fullH)
        let bounds = CGRect(x: 0, y: 0, width: tw, height: th)

        guard let ctx = ProceduralMaterials.makeTopDownContext(width: tw, height: th) else { return nil }
        ctx.clear(bounds)

        var decorList = snap.ephemeraDecorations
        for (i, st) in snap.stickerDecorations.enumerated() where i != excludedStickerIdx {
            decorList.append(st)
        }
        if !decorList.isEmpty {
            ProceduralMaterials.drawDecorations(ctx: ctx, decorations: decorList, styleId: manifest.styleId, filmCfg: manifest.film, zineCfg: manifest.zine, tileRect: tileRect, exportScale: s, usePbr3D: manifest.materialRenderMode == "pbr3d")
        }
        if let cf = manifest.canvasFrame, cf.style != "none" {
            ProceduralMaterials.drawCanvasOuterFrame(ctx: ctx, frame: cf, tileRect: tileRect, fullWidth: fullW, fullHeight: fullH, exportScale: s)
        }
        if manifest.stamp.enabled {
            ProceduralMaterials.drawYearEndStamp(ctx: ctx, stamp: manifest.stamp, totalPhotos: manifest.totalPhotosCount, totalHDR: manifest.totalHDRCount, totalLive: manifest.totalLiveCount, tileRect: tileRect, fullWidth: fullW, fullHeight: fullH, exportScale: s)
        }
        guard let cg = ctx.makeImage() else { return nil }
        return makeGPUTexture(CIImage(cgImage: cg), bounds: bounds, key: snap.topChromeKey, isHDR: false)
    }

    private func bakeOverviewSync(
        snap: SceneSnapshot,
        isHDR: Bool,
        excludedPhotoId: String?,
        tone: RenderToneConfig,
        toneKey: String,
        maxEdgeOverride: Double? = nil
    ) -> CachedGPUTexture? {
        let manifest = snap.manifest
        let lw = max(1.0, manifest.logicalWidth)
        let lh = max(1.0, manifest.logicalHeight)
        let maxEdge = maxEdgeOverride ?? Self.maxOverviewEdge
        let s = min(1.0, maxEdge / max(lw, lh))
        let tw = max(1, Int(round(lw * s)))
        let th = max(1, Int(round(lh * s)))
        let bounds = CGRect(x: 0, y: 0, width: tw, height: th)
        let effectiveHDR = isHDR && manifest.useHDR

        // Reuse cached underlay if present
        let ulTex: CachedGPUTexture? = {
            lock.lock()
            let hit = (cachedUnderlay?.key == snap.underlayKey) ? cachedUnderlay : nil
            lock.unlock()
            return hit ?? renderUnderlayTexture(snap: snap)
        }()
        var acc = ulTex.map { placeCanvasImage($0.image, to: bounds) } ?? CIImage(color: .white).cropped(to: bounds)

        let baseCube = HDRCompositor.buildColorCubeData(tone: tone)
        var count = 0
        for item in snap.sortedPlaced {
            if item.hidden || item.photoId == excludedPhotoId { continue }
            guard let asset = snap.assetsById[item.photoId] else { continue }
            let cardCI = renderSingleCard(
                item: item,
                asset: asset,
                manifest: manifest,
                originX: 0,
                originY: 0,
                lh: lh,
                scale: s,
                useHDR: effectiveHDR,
                quality: .fast,
                toneCube: baseCube,
                toneCfg: tone,
                passthrough: false,
                enqueueMissing: false,
                forceThumbOnly: true
            )
            acc = cardCI.composited(over: acc).cropped(to: bounds)
            count += 1
            if count % 24 == 0 {
                acc = flushViewportIfPossible(acc, bounds: bounds, isHDR: effectiveHDR)
            }
        }

        let (atmSh, atmLi): (CachedGPUTexture?, CachedGPUTexture?) = {
            lock.lock()
            if cachedAtmKey == snap.atmKey {
                let pair = (cachedAtmShadow, cachedAtmLight)
                lock.unlock()
                return pair
            }
            lock.unlock()
            return renderAtmosphereTextures(snap: snap)
        }()
        let topCh: CachedGPUTexture? = {
            lock.lock()
            let hit = (cachedTopChrome?.key == snap.topChromeKey && cachedTopChromeExcludedIdx == nil) ? cachedTopChrome : nil
            lock.unlock()
            return hit ?? renderTopChromeTexture(snap: snap, excludedStickerIdx: nil)
        }()
        acc = compositeAtmAndChrome(over: acc, bounds: bounds, atmSh: atmSh, atmLi: atmLi, topCh: topCh, topChExcl: nil, isHDR: effectiveHDR, snap: snap, stickerOv: nil)

        let cap = effectiveHDR ? CGFloat(max(1.0, tone.hdrHeadroom)) : 1.0
        acc = acc.applyingFilter("CIColorClamp", parameters: [
            "inputMinComponents": CIVector(x: 0, y: 0, z: 0, w: 0),
            "inputMaxComponents": CIVector(x: cap, y: cap, z: cap, w: 1),
        ]).cropped(to: bounds)

        return makeGPUTexture(acc, bounds: bounds, key: "\(snap.overviewKey)|\(toneKey)", isHDR: effectiveHDR)
    }

    private func bakeSplitOverview(snap: SceneSnapshot, isHDR: Bool) -> (bg: CachedGPUTexture, photos: CachedGPUTexture, fg: CachedGPUTexture)? {
        let manifest = snap.manifest
        let lw = max(1.0, manifest.logicalWidth)
        let lh = max(1.0, manifest.logicalHeight)
        let s = min(1.0, 2000.0 / max(lw, lh))
        let tw = max(1, Int(round(lw * s)))
        let th = max(1, Int(round(lh * s)))
        let bounds = CGRect(x: 0, y: 0, width: tw, height: th)
        let effectiveHDR = isHDR && manifest.useHDR

        let ulTex = renderUnderlayTexture(snap: snap)
        var accBg = ulTex.map { placeCanvasImage($0.image, to: bounds) } ?? CIImage(color: .white).cropped(to: bounds)
        var accPhotos = CIImage(color: .clear).cropped(to: bounds)
        var accFg = CIImage(color: .clear).cropped(to: bounds)

        var idx = 0
        for item in snap.sortedPlaced {
            if item.hidden { continue }
            guard let asset = snap.assetsById[item.photoId] else { continue }
            let trim = getOrRenderTrim(item: item, asset: asset, manifest: manifest, trimScale: 0.5)
            let ratio = CGFloat(s / trim.trimScale)
            let cx = CGFloat(item.x * s)
            let cy = CGFloat((lh - item.y) * s)
            let rotRad = CGFloat(-item.rotation * .pi / 180.0)
            let placePatch: (CIImage) -> CIImage = { img in
                img.transformed(by: CGAffineTransform(translationX: -trim.patchW * 0.5, y: -trim.patchH * 0.5)
                    .concatenating(CGAffineTransform(scaleX: ratio, y: ratio))
                    .concatenating(CGAffineTransform(rotationAngle: rotRad))
                    .concatenating(CGAffineTransform(translationX: cx, y: cy)))
            }
            if let b = trim.backing { accBg = placePatch(b).composited(over: accBg).cropped(to: bounds) }
            if let src = pyramid.loadThumbSync(photoId: asset.id, filePath: asset.filePath, isHDR: asset.isHDR, useHDR: effectiveHDR) {
                let bw = manifest.styleId == "standard" ? CGFloat(manifest.standard.borderWidth * trim.trimScale) : 0
                let targetW = max(2, trim.localInner.width - bw * 2)
                let targetH = max(2, trim.localInner.height - bw * 2)
                let offsetX = trim.localInner.minX + bw
                let offsetY = trim.patchH - (trim.localInner.maxY - bw)
                let photoTransform = CGAffineTransform(translationX: offsetX, y: offsetY)
                    .concatenating(CGAffineTransform(translationX: -trim.patchW * 0.5, y: -trim.patchH * 0.5))
                    .concatenating(CGAffineTransform(scaleX: ratio, y: ratio))
                    .concatenating(CGAffineTransform(rotationAngle: rotRad))
                    .concatenating(CGAffineTransform(translationX: cx, y: cy))
                let fit = HDRCompositor.fitCover(source: src, targetWidth: targetW, targetHeight: targetH, cropX: item.cropX, cropY: item.cropY, cropZoom: item.cropZoom)
                accPhotos = fit.transformed(by: photoTransform).composited(over: accPhotos).cropped(to: bounds)
            }
            if let o = trim.overlay { accFg = placePatch(o).composited(over: accFg).cropped(to: bounds) }
            idx += 1
            if idx % 24 == 0 {
                accBg = flushViewportIfPossible(accBg, bounds: bounds, isHDR: false)
                accPhotos = flushViewportIfPossible(accPhotos, bounds: bounds, isHDR: effectiveHDR)
                accFg = flushViewportIfPossible(accFg, bounds: bounds, isHDR: false)
            }
        }
        guard let bgT = makeGPUTexture(accBg, bounds: bounds, key: snap.overviewKey, isHDR: false),
              let phT = makeGPUTexture(accPhotos, bounds: bounds, key: snap.overviewKey, isHDR: effectiveHDR),
              let fgT = makeGPUTexture(accFg, bounds: bounds, key: snap.overviewKey, isHDR: false) else {
            return nil
        }
        return (bgT, phT, fgT)
    }

    // MARK: - Atmosphere & Top Chrome Helpers

    private func compositeAtmAndChrome(
        over base: CIImage,
        bounds: CGRect,
        atmSh: CachedGPUTexture?,
        atmLi: CachedGPUTexture?,
        topCh: CachedGPUTexture?,
        topChExcl: Int?,
        isHDR: Bool,
        snap: SceneSnapshot,
        stickerOv: LiveStickerTransformOverride?
    ) -> CIImage {
        var acc = base
        if let sh = atmSh {
            let scaled = placeCanvasImage(sh.image, to: bounds)
            acc = scaled.applyingFilter(isHDR ? "CIMultiplyCompositing" : "CIMultiplyBlendMode", parameters: [kCIInputBackgroundImageKey: acc]).cropped(to: bounds)
        }
        if let li = atmLi {
            let glow = placeCanvasImage(li.image, to: bounds)
            if isHDR {
                let overBlack = glow.composited(over: CIImage(color: .black).cropped(to: bounds))
                acc = overBlack.applyingFilter("CIAdditionCompositing", parameters: [kCIInputBackgroundImageKey: acc])
                    .applyingFilter("CIColorMatrix", parameters: [
                        "inputRVector": CIVector(x: 2, y: 0, z: 0, w: 0),
                        "inputGVector": CIVector(x: 0, y: 2, z: 0, w: 0),
                        "inputBVector": CIVector(x: 0, y: 0, z: 2, w: 0),
                        "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 0.5),
                    ]).cropped(to: bounds)
            } else {
                acc = glow.applyingFilter("CIScreenBlendMode", parameters: [kCIInputBackgroundImageKey: acc]).cropped(to: bounds)
            }
        }
        if let top = topCh {
            acc = placeCanvasImage(top.image, to: bounds).composited(over: acc).cropped(to: bounds)
        }
        if let stOv = stickerOv, topChExcl == stOv.stickerIndex,
           stOv.stickerIndex >= 0 && stOv.stickerIndex < snap.stickerDecorations.count {
            let s = Double(bounds.width) / max(1.0, snap.manifest.logicalWidth)
            var mod = snap.stickerDecorations[stOv.stickerIndex]
            mod = RenderDecoration(
                art: mod.art, kind: mod.kind, x: stOv.x - stOv.width * 0.5, y: stOv.y - stOv.height * 0.5,
                width: stOv.width, height: stOv.height, label: mod.label, sublabel: mod.sublabel,
                color: mod.color, rotation: stOv.rotation, orientation: mod.orientation, sprocketSide: mod.sprocketSide,
                stripIndex: mod.stripIndex, frameCount: mod.frameCount, sag: mod.sag, filmStyle: mod.filmStyle,
                framePositions: mod.framePositions, leadWidth: mod.leadWidth, tailWidth: mod.tailWidth,
                rollCapStart: mod.rollCapStart, rollCapEnd: mod.rollCapEnd
            )
            if let stCI = renderLiveStickerCI(decoration: mod, scale: s, originX: bounds.minX, originY: bounds.minY, lh: snap.manifest.logicalHeight) {
                acc = stCI.composited(over: acc).cropped(to: bounds)
            }
        }
        return acc
    }

    private func compositeAtmAndChromeViewport(
        over base: CIImage,
        sheetRect: CGRect,
        originX: CGFloat,
        originY: CGFloat,
        lw: Double,
        lh: Double,
        scale: Double,
        atmSh: CachedGPUTexture?,
        atmLi: CachedGPUTexture?,
        topCh: CachedGPUTexture?,
        topChExcl: Int?,
        isHDR: Bool,
        snap: SceneSnapshot,
        stickerOv: LiveStickerTransformOverride?
    ) -> CIImage {
        _ = lw
        var acc = base
        if let sh = atmSh {
            let scaled = placeCanvasImage(sh.image, to: sheetRect)
            acc = scaled.applyingFilter(isHDR ? "CIMultiplyCompositing" : "CIMultiplyBlendMode", parameters: [kCIInputBackgroundImageKey: acc]).cropped(to: sheetRect)
        }
        if let li = atmLi {
            let glow = placeCanvasImage(li.image, to: sheetRect)
            if isHDR {
                let overBlack = glow.composited(over: CIImage(color: .black).cropped(to: sheetRect))
                acc = overBlack.applyingFilter("CIAdditionCompositing", parameters: [kCIInputBackgroundImageKey: acc])
                    .applyingFilter("CIColorMatrix", parameters: [
                        "inputRVector": CIVector(x: 2, y: 0, z: 0, w: 0),
                        "inputGVector": CIVector(x: 0, y: 2, z: 0, w: 0),
                        "inputBVector": CIVector(x: 0, y: 0, z: 2, w: 0),
                        "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 0.5),
                    ]).cropped(to: sheetRect)
            } else {
                acc = glow.applyingFilter("CIScreenBlendMode", parameters: [kCIInputBackgroundImageKey: acc]).cropped(to: sheetRect)
            }
        }
        if let top = topCh {
            acc = placeCanvasImage(top.image, to: sheetRect).composited(over: acc).cropped(to: sheetRect)
        }
        if let stOv = stickerOv, topChExcl == stOv.stickerIndex,
           stOv.stickerIndex >= 0 && stOv.stickerIndex < snap.stickerDecorations.count {
            var mod = snap.stickerDecorations[stOv.stickerIndex]
            mod = RenderDecoration(
                art: mod.art, kind: mod.kind, x: stOv.x - stOv.width * 0.5, y: stOv.y - stOv.height * 0.5,
                width: stOv.width, height: stOv.height, label: mod.label, sublabel: mod.sublabel,
                color: mod.color, rotation: stOv.rotation, orientation: mod.orientation, sprocketSide: mod.sprocketSide,
                stripIndex: mod.stripIndex, frameCount: mod.frameCount, sag: mod.sag, filmStyle: mod.filmStyle,
                framePositions: mod.framePositions, leadWidth: mod.leadWidth, tailWidth: mod.tailWidth,
                rollCapStart: mod.rollCapStart, rollCapEnd: mod.rollCapEnd
            )
            if let stCI = renderLiveStickerCI(decoration: mod, scale: scale, originX: originX, originY: originY, lh: lh) {
                acc = stCI.composited(over: acc).cropped(to: sheetRect)
            }
        }
        return acc
    }

    private func renderLiveStickerCI(decoration: RenderDecoration, scale: Double, originX: CGFloat, originY: CGFloat, lh: Double) -> CIImage? {
        guard let art = decoration.art, !art.isEmpty else { return nil }
        let pw = max(4, min(1400, Int(ceil(decoration.width * scale))))
        let ph = max(4, min(1400, Int(ceil(decoration.height * scale))))
        guard let ctx = ProceduralMaterials.makeTopDownContext(width: pw, height: ph) else { return nil }
        ctx.clear(CGRect(x: 0, y: 0, width: pw, height: ph))
        ctx.scaleBy(x: CGFloat(pw) / max(1, CGFloat(decoration.width)), y: CGFloat(ph) / max(1, CGFloat(decoration.height)))
        ProceduralMaterials.drawPrint(ctx, art)
        guard let cg = ctx.makeImage() else { return nil }
        let cx = originX + CGFloat((decoration.x + decoration.width * 0.5) * scale)
        let cy = originY + CGFloat((lh - (decoration.y + decoration.height * 0.5)) * scale)
        let rotRad = CGFloat(-(decoration.rotation ?? 0) * .pi / 180.0)
        let sx = CGFloat(decoration.width * scale) / CGFloat(pw)
        let sy = CGFloat(decoration.height * scale) / CGFloat(ph)
        return CIImage(cgImage: cg).transformed(by: CGAffineTransform(translationX: -CGFloat(pw) * 0.5, y: -CGFloat(ph) * 0.5)
            .concatenating(CGAffineTransform(scaleX: sx, y: sy))
            .concatenating(CGAffineTransform(rotationAngle: rotRad))
            .concatenating(CGAffineTransform(translationX: cx, y: cy)))
    }

    // MARK: - Metal Texture Helpers (ALWAYS includes `.shaderWrite`!)

    private func makeGPUTexture(_ image: CIImage, bounds: CGRect, key: String, isHDR: Bool) -> CachedGPUTexture? {
        let w = max(1, Int(ceil(bounds.width)))
        let h = max(1, Int(ceil(bounds.height)))
        let targetCS = isHDR ? HDRCompositor.linearP3 : HDRCompositor.displayP3
        guard let device = HDRCompositor.metalDevice, let commandQueue else { return nil }

        let desc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: isHDR ? .rgba16Float : .rgba8Unorm,
            width: w,
            height: h,
            mipmapped: false
        )
        desc.usage = [.shaderRead, .shaderWrite, .renderTarget]
        desc.storageMode = .private
        guard let tex = device.makeTexture(descriptor: desc),
              let cmd = commandQueue.makeCommandBuffer() else { return nil }

        let shifted = (bounds.minX != 0 || bounds.minY != 0)
            ? image.transformed(by: CGAffineTransform(translationX: -bounds.minX, y: -bounds.minY))
            : image
        let dest = CIRenderDestination(width: w, height: h, pixelFormat: desc.pixelFormat, commandBuffer: cmd, mtlTextureProvider: { tex })
        dest.colorSpace = targetCS
        dest.isFlipped = false
        _ = try? HDRCompositor.sharedContext.startTask(toRender: shifted, to: dest)
        cmd.commit()
        cmd.waitUntilCompleted()

        guard let ci = CIImage(mtlTexture: tex, options: [.colorSpace: targetCS])?.cropped(to: CGRect(x: 0, y: 0, width: w, height: h)) else {
            return nil
        }
        return CachedGPUTexture(texture: tex, image: ci, key: key, isHDR: isHDR)
    }

    private func flushViewportIfPossible(_ image: CIImage, bounds: CGRect, isHDR: Bool) -> CIImage {
        let w = max(1, Int(ceil(bounds.width)))
        let h = max(1, Int(ceil(bounds.height)))
        let targetCS = isHDR ? HDRCompositor.linearP3 : HDRCompositor.displayP3
        guard let device = HDRCompositor.metalDevice, let commandQueue else {
            return image.cropped(to: bounds)
        }
        let desc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: isHDR ? .rgba16Float : .rgba8Unorm,
            width: w,
            height: h,
            mipmapped: false
        )
        desc.usage = [.shaderRead, .shaderWrite, .renderTarget]
        desc.storageMode = .private
        guard let tex = device.makeTexture(descriptor: desc),
              let cmd = commandQueue.makeCommandBuffer() else {
            return image.cropped(to: bounds)
        }
        let shifted = (bounds.minX != 0 || bounds.minY != 0)
            ? image.transformed(by: CGAffineTransform(translationX: -bounds.minX, y: -bounds.minY))
            : image
        let dest = CIRenderDestination(width: w, height: h, pixelFormat: desc.pixelFormat, commandBuffer: cmd, mtlTextureProvider: { tex })
        dest.colorSpace = targetCS
        dest.isFlipped = false
        _ = try? HDRCompositor.sharedContext.startTask(toRender: shifted, to: dest)
        cmd.commit()
        // Never wait on Main Thread unless strictly necessary; CoreImage reads from tex in GPU order via command buffer deps.
        if !Thread.isMainThread {
            cmd.waitUntilCompleted()
        }
        guard let ci = CIImage(mtlTexture: tex, options: [.colorSpace: targetCS]) else {
            return image.cropped(to: bounds)
        }
        return ci.transformed(by: CGAffineTransform(translationX: bounds.minX, y: bounds.minY)).cropped(to: bounds)
    }

    private func placeCanvasImage(_ img: CIImage, to rect: CGRect) -> CIImage {
        let ext = img.extent
        guard ext.width > 0, ext.height > 0 else { return CIImage.empty() }
        return img
            .transformed(by: CGAffineTransform(translationX: -ext.minX, y: -ext.minY))
            .transformed(by: CGAffineTransform(scaleX: rect.width / ext.width, y: rect.height / ext.height))
            .transformed(by: CGAffineTransform(translationX: rect.minX, y: rect.minY))
            .cropped(to: rect)
    }

    // MARK: - Activity Notifications & Keys

    private func beginActivityLocked() {
        activeBakeCount += 1
        if activeBakeCount == 1 {
            let cb = onActivityChange
            DispatchQueue.main.async { cb(true) }
        }
    }

    private func endActivityLocked() {
        activeBakeCount = max(0, activeBakeCount - 1)
        if activeBakeCount == 0 {
            let cb = onActivityChange
            DispatchQueue.main.async { cb(false) }
        }
    }

    private func notifyNeedsDisplayMain() {
        let cb = onNeedsDisplay
        if Thread.isMainThread {
            cb()
        } else {
            DispatchQueue.main.async { cb() }
        }
    }

    private func applyOverride(_ p: RenderPlacedPhoto, _ ov: LiveCardTransformOverride?) -> RenderPlacedPhoto {
        guard let ov, ov.photoId == p.photoId else { return p }
        return RenderPlacedPhoto(
            art: p.art, photoTone: p.photoTone, highlightGain: p.highlightGain, imprint: p.imprint,
            photoId: p.photoId, x: ov.x, y: ov.y, width: ov.width, height: ov.height, rotation: ov.rotation,
            zIndex: p.zIndex, cropX: ov.cropX, cropY: ov.cropY, cropZoom: ov.cropZoom,
            isHero: p.isHero, hidden: p.hidden, frameOverride: p.frameOverride,
            fastenerOverride: p.fastenerOverride, fastenerColorOverride: p.fastenerColorOverride,
            tapeVariant: p.tapeVariant, captionOverride: p.captionOverride, decorSeed: p.decorSeed,
            chapterLabel: p.chapterLabel, placardText: p.placardText
        )
    }

    private static func photoCornerRadius(manifest: RenderSceneManifest, w: CGFloat, h: CGFloat, bw: CGFloat, s: Double) -> CGFloat {
        if manifest.styleId == "standard" {
            let ts = manifest.standard.tileShape ?? "rect"
            if ts == "circle" { return min(w, h) * 0.5 }
            if ts == "rounded" { return min(w, h) * 0.14 }
            return CGFloat(max(0, manifest.standard.cornerRadius * s - Double(bw)))
        }
        if manifest.styleId == "chromatic" {
            let ts = manifest.chromatic?.tileShape ?? "rect"
            if ts == "circle" { return min(w, h) * 0.5 }
            if ts == "rounded" { return min(w, h) * 0.14 }
            return CGFloat((manifest.chromatic?.cornerRadius ?? 0) * s)
        }
        return 0
    }

    private static func fallbackBgHex(manifest: RenderSceneManifest) -> String {
        switch manifest.styleId {
        case "photowall": return manifest.photowall.surfaceTint
        case "film": return (manifest.film.stockColor == "ivoryLight" || manifest.film.style == "slideMount") ? "#F6F3EC" : "#E5E0D7"
        case "zine": return manifest.zine.bgColor
        case "postcard": return manifest.postcard?.surfaceTint ?? "#E2D4BD"
        case "gallery": return manifest.gallery?.wallColor ?? "#F2EFE8"
        case "calendar": return manifest.calendar?.bgColor ?? "#F7F4EC"
        default: return manifest.standard.bgColor
        }
    }

    private static func computeUnderlayKey(manifest: RenderSceneManifest, underlayDecor: [RenderDecoration]) -> String {
        let decorHash = underlayDecor.map { "\($0.kind):\(Int($0.x)):\(Int($0.y)):\(Int($0.width)):\(Int($0.height)):\($0.label ?? ""):\($0.filmStyle ?? ""):\($0.leadWidth ?? 0)" }.joined(separator: ";")
        return [
            manifest.styleId,
            manifest.materialRenderMode ?? "classic2d",
            "\(Int(manifest.logicalWidth))x\(Int(manifest.logicalHeight))",
            manifest.photowall.surface,
            manifest.photowall.surfaceTint,
            String(format: "%.2f/%.2f", manifest.photowall.surfaceTextureStrength, manifest.photowall.vignetteStrength),
            manifest.photowall.backgroundId ?? "",
            String(format: "%.2f", manifest.photowall.backgroundMix ?? 0.45),
            manifest.standard.bgColor,
            manifest.film.stockColor,
            manifest.film.style ?? "",
            (manifest.film.lightboxGlow ?? true) ? "1" : "0",
            manifest.zine.bgColor,
            manifest.postcard?.surface ?? "",
            manifest.postcard?.surfaceTint ?? "",
            manifest.gallery?.wallColor ?? "",
            manifest.calendar?.bgColor ?? "",
            decorHash,
        ].joined(separator: "|")
    }

    private static func computeAtmKey(manifest: RenderSceneManifest) -> String {
        let mode = manifest.atmosphere?.mode ?? ((manifest.styleId == "photowall" && manifest.photowall.komorebi) ? "komorebi" : "none")
        let inten = manifest.atmosphere?.intensity ?? manifest.photowall.komorebiStrength
        let ang = manifest.atmosphere?.angle ?? manifest.photowall.lightAngle
        let soft = manifest.atmosphere?.softness ?? 0.85
        let warm = manifest.atmosphere?.warmth ?? 0.66
        return "\(mode)|\(String(format: "%.2f|%.1f|%.2f|%.2f", inten, ang, soft, warm))|\(Int(manifest.logicalWidth))x\(Int(manifest.logicalHeight))"
    }

    private static func computeTopChromeKey(manifest: RenderSceneManifest, ephemera: [RenderDecoration], stickers: [RenderDecoration]) -> String {
        let cf = manifest.canvasFrame.map { "\($0.style)|\($0.widthRatio)|\($0.matColor)|\($0.innerLine)|\($0.showCaption)|\($0.captionText)" } ?? "none"
        let st = "\(manifest.stamp.enabled)|\(manifest.stamp.title)|\(manifest.stamp.subtitle)|\(manifest.stamp.position)|\(manifest.stamp.style)|\(manifest.stamp.scale)|\(manifest.stamp.inkColor)|\(manifest.stamp.showStats)"
        let ep = ephemera.map { "\(Int($0.x)):\(Int($0.y)):\(Int($0.width))" }.joined(separator: ",")
        let sk = stickers.map { "\(Int($0.x)):\(Int($0.y)):\(Int($0.width)):\(Int($0.height)):\(String(format: "%.1f", $0.rotation ?? 0)):\($0.label ?? ""):\($0.sublabel ?? ""):\($0.color ?? "")" }.joined(separator: ",")
        return "\(Int(manifest.logicalWidth))x\(Int(manifest.logicalHeight))|\(cf)|\(st)|\(ep)|\(sk)"
    }

    private static func computeToneKey(_ t: RenderToneConfig) -> String {
        [
            t.preset,
            String(format: "%.3f", t.strength),
            String(format: "%.3f", t.exposure),
            String(format: "%.3f", t.contrast ?? t.softContrast),
            String(format: "%.3f", t.highlights ?? 0),
            String(format: "%.3f", t.shadows ?? t.liftShadows),
            String(format: "%.3f", t.temperature ?? t.warmth),
            String(format: "%.3f", t.tint ?? 0),
            String(format: "%.3f", t.saturation ?? 0),
            String(format: "%.3f", t.fade ?? 0),
            String(format: "%.3f", t.grain ?? 0),
            String(format: "%.2f", t.expandSDR ?? 0),
            String(format: "%.2f", t.hdrHeadroom),
        ].joined(separator: "|")
    }

    private static func computeOverviewBaseKey(manifest: RenderSceneManifest, underlayKey: String, sortedPlaced: [RenderPlacedPhoto]) -> String {
        let pHash = sortedPlaced.reduce(into: UInt64(14695981039346656037)) { h, p in
            for b in p.photoId.utf8 { h = (h ^ UInt64(b)) &* 1099511628211 }
            h = (h ^ UInt64(bitPattern: Int64(p.x * 10))) &* 1099511628211
            h = (h ^ UInt64(bitPattern: Int64(p.y * 10))) &* 1099511628211
            h = (h ^ UInt64(bitPattern: Int64(p.width * 10))) &* 1099511628211
            h = (h ^ UInt64(bitPattern: Int64(p.height * 10))) &* 1099511628211
            h = (h ^ UInt64(bitPattern: Int64(p.rotation * 10))) &* 1099511628211
            h = (h ^ UInt64(bitPattern: Int64(p.zIndex))) &* 1099511628211
            h = (h ^ UInt64(bitPattern: Int64(p.cropX * 1000))) &* 1099511628211
            h = (h ^ UInt64(bitPattern: Int64(p.cropY * 1000))) &* 1099511628211
            h = (h ^ UInt64(bitPattern: Int64(p.cropZoom * 100))) &* 1099511628211
            h = (h ^ (p.hidden ? 1 : 0)) &* 1099511628211
        }
        return "\(underlayKey)|\(manifest.photowall.frame)|\(manifest.photowall.frameBorderWidth)|\(manifest.photowall.frameColor)|\(manifest.photowall.fastener)|\(manifest.photowall.fastenerColor)|\(manifest.photowall.shadowElevation)|\(manifest.photowall.lightAngle)|\(pHash)"
    }
}

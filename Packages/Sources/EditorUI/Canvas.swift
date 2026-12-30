import AVFoundation
import Composition
import Core
import CoreImage
import Media
import Metal
import QuartzCore
import Rendering
import SwiftUI
import Synchronization
import os

/// Atomic latest-request token so PaintWorker skips presenting an obsolete mid-switch drawable
/// if a newer state arrived while prepareStock was still rasterizing textures.
private final class DrawEpoch: Sendable {
  private let value = Mutex(0)
  @discardableResult func advance() -> Int {
    value.withLock {
      $0 &+= 1
      return $0
    }
  }
  func current() -> Int { value.withLock { $0 } }
}

// The layer is configured on the main actor. The draw actor acquires drawables. DisplaySubmission presents on the main actor.
private struct Display: @unchecked Sendable { let layer: CAMetalLayer }
private struct Request: Sendable {
  let presented: (@Sendable (Double) -> Void)?
  let pixels: CGSize
  let verifyDisplay: Bool
  let solo: UUID?
  let generation: Int
  let token: Int
  let epoch: DrawEpoch
  let project: Project, spread: Spread, sources: [UUID: Source], viewport: Viewport, live: Double?
}
private actor PaintWorker {
  var renderer: MetalStudio?
  var prepared = -1
  var expanded = false
  private let playback = WallPlayback()
  private(set) var streamCount = 0
  func present(_ r: Request, _ screen: Display, update: @escaping @Sendable () -> Void) async throws
  {
    guard !Task.isCancelled, r.token == r.epoch.current() else { return }
    if renderer == nil { renderer = try MetalStudio() }
    guard let renderer else { return }
    let needsOverview = prepared != r.generation || expanded != r.viewport.hdr
    if needsOverview {
      await playback.stop()
      await renderer.prepare(r.project.assets, sources: r.sources, hdr: r.viewport.hdr)
      prepared = r.generation
      expanded = r.viewport.hdr
    }
    renderer.invalidate = update
    if let time = r.live {
      let samples = await playback.sample(
        r.spread, sources: r.sources, generation: r.generation,
        solo: r.solo, time: time, duration: r.project.duration, mode: r.project.liveMode,
        rect: r.viewport.rect)
      try renderer.updatePlayback(samples)
      streamCount = samples.count
    } else {
      await playback.stop()
      if streamCount != 0 {
        try renderer.updatePlayback([:])
        streamCount = 0
      }
    }
    guard !Task.isCancelled, r.token == r.epoch.current() else { return }
    let batch = try renderer.prepareScreen(
      r.project, r.spread, r.sources, r.viewport, width: Int(r.pixels.width),
      frames: [:])
    guard !Task.isCancelled else { return }
    // Drop obsolete intermediate frames when the user switched styles/fasteners/maps rapidly,
    // letting the coalesced latest Request present cleanly without any residual flash.
    guard r.token == r.epoch.current() else { return }
    try autoreleasepool {
      guard let drawable = screen.layer.nextDrawable() else {
        if r.verifyDisplay { r.presented?(0) }
        return
      }
      // nextDrawable can block through a style change.
      guard r.token == r.epoch.current(), drawable.texture.width == Int(r.pixels.width),
        drawable.texture.height == Int(r.pixels.height)
      else {
        update()
        return
      }
      if needsOverview || r.presented != nil {
        let observer = r.presented
        drawable.addPresentedHandler { frame in
          if needsOverview && frame.presentedTime > 0 {
            OSSignposter(subsystem: "com.yohaku.workspace", category: "Import").emitEvent(
              "OverviewPresented")
          }
          observer?(frame.presentedTime)
        }
      }
      _ = try renderer.draw(
        r.project, spread: r.spread, sources: r.sources, view: r.viewport,
        width: drawable.texture.width, height: drawable.texture.height, frames: [:],
        drawable: drawable, prepared: batch,
        shouldPresent: { [token = r.token, epoch = r.epoch] in token == epoch.current() })
    }
  }
  func stop() async {
    await playback.stop()
    if streamCount != 0 {
      try? renderer?.updatePlayback([:])
      streamCount = 0
    }
  }
}
struct CanvasView: NSViewRepresentable {
  @AppStorage("adaptiveMotionPreview") private var adaptiveMotionPreview = true
  let session: Session
  func makeNSView(context: Context) -> Board { Board(session) }
  func updateNSView(_ view: Board, context: Context) {
    _ = (
      session.scene, session.selection, session.zoom, session.offset, session.hdr, session.bypass,
      session.quality, session.playing, session.presentedSources, session.presentedProject,
      session.clean, session.solo, session.comparing, session.sticker, session.guides, session.tab,
      session.editMode, session.presentationRevision, session.presentedGeneration,
      session.isAdjusting, session.pixelRequest
    )
    view.adaptiveMotionPreview = adaptiveMotionPreview
    if session.pixelRequest != view.pixelRequest {
      view.pixelRequest = session.pixelRequest
      let zoom = session.zoom
      let ratio = view.rect.width / max(1, view.bounds.width)
      let factor = view.window?.backingScaleFactor ?? 2
      Task { @MainActor in session.zoom = zoom * ratio / factor }
    }
    let signature = Board.RenderSignature(session, adaptiveMotionPreview: adaptiveMotionPreview)
    if view.lastRequestedSignature != signature {
      view.request()
    } else {
      view.refreshGuidesIfNeeded()
    }
  }
  static func dismantleNSView(_ nsView: Board, coordinator: ()) { nsView.stopDisplay() }
}
final class Board: NSView {
  struct RenderSignature: Equatable {
    let requestedStyle: Style
    let presentationRevision: Int
    let presentedGeneration: Int
    let zoom: Double
    let offset: CGSize
    let hdr: Bool
    let bypass: Bool
    let comparing: Bool
    let quality: Int
    let playing: Bool
    let solo: UUID?
    let adaptiveMotionPreview: Bool
    let editingMap: Bool
    let isAdjusting: Bool
    let pixelRequest: Int

    @MainActor init(_ session: Session, adaptiveMotionPreview: Bool) {
      requestedStyle = session.p.style
      presentationRevision = session.presentationRevision
      presentedGeneration = session.presentedGeneration
      zoom = session.zoom
      offset = session.offset
      hdr = session.hdr
      bypass = session.bypass
      comparing = session.comparing
      quality = session.quality
      playing = session.playing
      solo = session.solo
      self.adaptiveMotionPreview = adaptiveMotionPreview
      editingMap = session.tab == 4 && session.isAdjusting
      isAdjusting = session.isAdjusting
      pixelRequest = session.pixelRequest
    }
  }
  let session: Session
  var presented: (@Sendable (Double) -> Void)?
  private let worker = PaintWorker()
  func liveCount() async -> Int { await worker.streamCount }
  private let epoch = DrawEpoch()
  var pixelRequest = 0
  var lastRequestedSignature: RenderSignature?
  let guide = CAShapeLayer()
  let handleFill = CAShapeLayer()
  var handle: HandleDrag?
  private var sliceDrag: (line: Slices.Divider, offset: Double)?
  private let surface = CAMetalLayer()
  var adaptiveMotionPreview = UserDefaults.standard.object(forKey: "adaptiveMotionPreview") as? Bool ?? true
  private var previousRect: CGRect?
  private var settling: Task<Void, Never>?
  private var requestedRevision: Int?
  private var drawing = false, again = false
  private var stopped = false
  private var drawTask: Task<Void, Never>?
  var refine: Task<Void, Never>?
  func scheduleRefine() {
    guard !stopped, refine == nil else { return }
    refine = Task { [weak self] in
      do { try await Task.sleep(for: .milliseconds(20)) } catch { return }
      guard let self, !self.stopped else { return }
      self.refine = nil
      self.request()
    }
  }
  func refreshGuidesIfNeeded() {
    if adjustingCuts || session.editMode || swapTarget != nil || guide.path != nil
      || handleFill.path != nil
    {
      updateGuides(session.scene)
    }
  }
  private var link: CADisplayLink?
  private var previous: (Project, Spread)?
  private var transition: WallTransition?
  private var started = 0.0
  private var lastHDR = false
  private var brightening: Double?
  func stopDisplay() {
    stopped = true
    epoch.advance()
    settling?.cancel()
    settling = nil
    verification?.cancel()
    verification = nil
    drawTask?.cancel()
    drawTask = nil
    link?.invalidate()
    link = nil
    refine?.cancel()
    refine = nil
    let worker = self.worker
    Task { await worker.stop() }
  }
  @objc private func tick(_ sender: CADisplayLink) { request() }
  private func displayScene(_ view: inout Viewport) -> Spread {
    let now = CACurrentMediaTime()
    let p = session.presentedProject
    let target = session.scene
    let reduce = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    if let (old, scene) = previous {
      let structuralSwitch =
        old.style != p.style || old.decor.mount != p.decor.mount
        || old.decor.digits != p.decor.digits || old.atlas != p.atlas
        || old.decor.pin != p.decor.pin || old.decor.pins != p.decor.pins
        || old.decor.frame != p.decor.frame || old.decor.frames != p.decor.frames
        || old.decor.depth != p.decor.depth || old.finish.minimal != p.finish.minimal
        || old.decor.surface != p.decor.surface || old.width != p.width || old.height != p.height
      if structuralSwitch {
        transition = nil
      } else if old.seed != p.seed || old.order != p.order || old.reverse != p.reverse {
        if !reduce && WallTransition.canAnimate(scene, target)
          && old.style == .wall && p.style == .wall && p.decor.mount == 0
          && old.assets == p.assets && p.info == 0
          && !p.edits.values.contains(where: { $0.caption != nil })
        {
          transition = WallTransition(scene)
          started = now
        } else {
          transition = nil
        }
      }
    }
    previous = (p, target)
    if session.hdr && !lastHDR { brightening = now }
    lastHDR = session.hdr
    if reduce || !session.hdr { brightening = nil }
    if let start = brightening {
      view.hdrAmount = min(1, (now - start) / 0.18)
      if view.hdrAmount >= 1 { brightening = nil }
    }
    if reduce || now - started >= 0.22 || active != nil || panning { transition = nil }
    let animate = transition != nil || brightening != nil
    if animate || session.playing {
      if link == nil {
        link = displayLink(target: self, selector: #selector(tick(_:)))
        link?.add(to: .main, forMode: .common)
      }
      let hz: Float = animate ? 60 : 24
      if link?.preferredFrameRateRange.preferred != hz {
        link?.preferredFrameRateRange = CAFrameRateRange(minimum: hz, maximum: hz, preferred: hz)
      }
    } else if link != nil {
      link?.invalidate()
      link = nil
    }
    return transition?.frame(to: target, progress: (now - started) / 0.22) ?? target
  }
  var down = CGPoint.zero, originalOffset = CGSize.zero, active: UUID?, initial = Adjustment(),
    stickerOrigin: Sticker?
  var groupOrigin: [UUID: Adjustment] = [:]
  var slotDrag: SlotDrag?
  var movingMap = false, atlas = Atlas(), swapTarget: UUID?
  var panning = false
  override var isFlipped: Bool { true }
  override var acceptsFirstResponder: Bool { true }
  init(_ session: Session) {
    self.session = session
    super.init(frame: .zero)
    surface.device = MTLCreateSystemDefaultDevice()
    surface.pixelFormat = .rgba16Float
    surface.colorspace = CGColorSpace(name: CGColorSpace.extendedLinearDisplayP3)
    surface.wantsExtendedDynamicRangeContent = session.hdr
    surface.displaySyncEnabled = true
    surface.presentsWithTransaction = true
    surface.isOpaque = true
    surface.framebufferOnly = true
    surface.addSublayer(handleFill)
    surface.addSublayer(guide)
    layer = surface
    wantsLayer = true
    setAccessibilityElement(true)
    setAccessibilityRole(.group)
    setAccessibilityLabel("照片画布")
  }
  required init?(coder: NSCoder) { nil }
  private var suspended = false
  private var windowVisibility: NSKeyValueObservation?
  private var verifiedRevision = -1
  private var checkingRevision = -1
  private(set) var displayRetries = 0
  private var verification: Task<Void, Never>?
  // A drawable may be discarded on attachment, resizing or after an idle
  // period. Verify the settled layout even when its source files did not change.
  // Never keep a display link alive just to wait for a positive presentation.
  private func checkDisplay(_ revision: Int) {
    guard checkingRevision != revision, window != nil else { return }
    checkingRevision = revision
    displayRetries = 0
    verification?.cancel()
    verification = Task { [weak self] in
      // Allow two 60 Hz refreshes after submission, then back off.
      for delay in [34, 125, 250, 500] {
        do { try await Task.sleep(for: .milliseconds(delay)) } catch { return }
        guard let self, !self.stopped, self.verifiedRevision != revision,
          self.session.presentationRevision == revision, let window = self.window
        else { return }
        // AppKit can still report an empty occlusion state before the first
        // visibility notification. Use the same suspension gate as request().
        if !self.suspended && window.isVisible && !window.isMiniaturized && !self.drawing {
          self.displayRetries += 1
          self.request()
        }
      }
      do { try await Task.sleep(for: .milliseconds(500)) } catch { return }
      guard let self, self.session.presentationRevision == revision,
        self.verifiedRevision != revision else { return }
      self.session.previewDelayed()
    }
  }
  // A surface can be replaced during sleep or occlusion without changing
  // the document. A callback from before that boundary cannot verify it.
  private func resetSurface() {
    epoch.advance()
    verification?.cancel()
    verification = nil
    checkingRevision = -1
    verifiedRevision = -1
    lastRequestedSignature = nil
    link?.invalidate()
    link = nil
    previous = nil
    transition = nil
  }

  @objc private func visibilityChanged(_ notification: Notification) {
    let covered = notification.name == NSWindow.didChangeOcclusionStateNotification
      && window?.occlusionState.contains(.visible) != true
    refreshVisibility(covered: covered)
  }

  private func refreshVisibility(covered: Bool) {
    guard let window, !stopped else { return }
    suspended = covered || !window.isVisible || window.isMiniaturized
    resetSurface()
    if !suspended { scheduleRefine() }
  }

  override func viewWillMove(toWindow newWindow: NSWindow?) {
    // Ordering a window out and back in need not change its occlusion
    // state. Observe both signals so the first visible frame is rechecked.
    windowVisibility = newWindow?.observe(\.isVisible, options: [.new]) { [weak self] window, _ in
      Task { @MainActor [weak self, weak window] in
        guard let self, window === self.window else { return }
        self.refreshVisibility(covered: false)
      }
    }
    let workspace = NSWorkspace.shared.notificationCenter
    workspace.removeObserver(self, name: NSWorkspace.screensDidWakeNotification, object: nil)
    if newWindow != nil {
      workspace.addObserver(self, selector: #selector(visibilityChanged),
        name: NSWorkspace.screensDidWakeNotification, object: nil)
    }
    let names: [Notification.Name] = [
      NSWindow.didChangeOcclusionStateNotification,
      NSWindow.didMiniaturizeNotification,
      NSWindow.didDeminiaturizeNotification,
    ]
    for name in names {
      NotificationCenter.default.removeObserver(self, name: name, object: window)
    }
    if newWindow == nil {
      link?.invalidate()
      link = nil
    } else if let newWindow {
      for name in names {
        NotificationCenter.default.addObserver(
          self, selector: #selector(visibilityChanged), name: name, object: newWindow)
      }
    }
    super.viewWillMove(toWindow: newWindow)
  }
  override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    suspended = false
    resetSurface()
    if window != nil { scheduleRefine() }
  }
  override func layout() {
    super.layout()
    request()
  }
  override func viewDidChangeBackingProperties() {
    super.viewDidChangeBackingProperties()
    request()
  }
  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    request()
  }
  var rect: CGRect {
    let size = session.scene.size
    let scale = max(
      0.001,
      min(max(1, bounds.width - 54) / size.width, max(1, bounds.height - 54) / size.height)
        * session.zoom)
    let w = bounds.width / scale
    let h = bounds.height / scale
    return CGRect(
      x: (size.width - w) / 2 - session.offset.width * size.width,
      y: (size.height - h) / 2 - session.offset.height * size.height, width: w, height: h)
  }
  func request() {
    guard !stopped, !suspended, window != nil, bounds.width > 0, bounds.height > 0 else { return }
    let signature = RenderSignature(session, adaptiveMotionPreview: adaptiveMotionPreview)
    let prior = lastRequestedSignature
    lastRequestedSignature = signature
    // pickStyle resets the camera immediately. Keep the last complete frame
    // until the new template's layout and sources have published together.
    guard signature.requestedStyle == session.presentedProject.style else {
      epoch.advance()
      return
    }
    let cameraMoved = previousRect.map { $0 != rect } ?? false
    // Discard a slow settled refinement on the first input. Do not cancel
    // every frame within a gesture, which can starve a fast trackpad pan.
    if (cameraMoved && settling == nil) || prior?.hdr != signature.hdr
      || prior?.presentedGeneration != signature.presentedGeneration
      || (!session.isAdjusting && requestedRevision != signature.presentationRevision)
    {
      requestedRevision = signature.presentationRevision
      epoch.advance()
    }
    let token = epoch.current()
    if cameraMoved {
      settling?.cancel()
      settling = Task { [weak self] in
        do { try await Task.sleep(for: .milliseconds(150)) } catch { return }
        self?.settling = nil
        self?.request()
      }
    }
    previousRect = rect
    if drawing {
      if adjustingCuts || session.editMode || swapTarget != nil || guide.path != nil
        || handleFill.path != nil
      {
        updateGuides(session.scene)
      }
      again = true
      return
    }
    let nativeScale = window?.backingScaleFactor ?? 2
    // A gesture must not resize the swap chain. Keep layer, viewport and
    // scissor in native pixels, even when the content uses a cheaper LOD.
    let targetSize = CGSize(width: max(1, (bounds.width * nativeScale).rounded()),
                            height: max(1, (bounds.height * nativeScale).rounded()))
    if surface.drawableSize != targetSize || surface.contentsScale != nativeScale {
      CATransaction.begin()
      CATransaction.setDisableActions(true)
      surface.contentsScale = nativeScale
      surface.drawableSize = targetSize
      CATransaction.commit()
    }
    if surface.wantsExtendedDynamicRangeContent != session.hdr {
      surface.wantsExtendedDynamicRangeContent = session.hdr
    }
    let q = session.quality
    let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    let desk: (Double, Double, Double) = dark ? (0.045, 0.045, 0.048) : (0.82, 0.82, 0.82)
    var viewport = Viewport(
      rect, selection: [], hdr: session.hdr,
      bypass: session.bypass || session.comparing, quality: q == 1 ? 768 : q == 2 ? 16384 : 4096,
      desk: desk)
    viewport.adaptiveMotion = adaptiveMotionPreview
    viewport.adjustingLayout = session.adjustingLayout
    viewport.editingMap = session.tab == 4 && session.isAdjusting
    let spread = displayScene(&viewport)
    if !session.playing && transition == nil && brightening == nil {
      viewport.revision = session.presentationRevision
      viewport.interacting = settling != nil || session.isAdjusting
    }
    if adjustingCuts || session.editMode || swapTarget != nil || guide.path != nil
      || handleFill.path != nil
    {
      updateGuides(spread)
    }
    let generation = session.presentedGeneration
    let revision = session.presentationRevision
    let verify = revision != verifiedRevision && viewport.revision != nil && !viewport.interacting
    var observer = presented
    if let collect = session.presentationObserver {
      let count = spread.cards.count
      observer = { time in collect(count, time) }
    }
    if verify || session.openingPreview != nil {
      let sink = observer
      observer = { [weak self] time in
        sink?(time)
        guard time > 0 else { return }
        Task { @MainActor in
          guard let self, self.epoch.current() == token, self.session.presentationRevision == revision else { return }
          self.session.previewPresented(generation: generation)
          guard verify else { return }
          self.verifiedRevision = revision
          self.verification?.cancel()
        }
      }
    }
    let input = Request(
      presented: observer, pixels: targetSize, verifyDisplay: verify, solo: session.solo, generation: generation,
      token: token, epoch: epoch,
      project: session.presentedProject, spread: spread, sources: session.presentedSources,
      viewport: viewport,
      live: session.playing ? CACurrentMediaTime() : nil)
    let screen = Display(layer: surface)
    drawing = true
    drawTask = Task { [weak self] in
      guard let self else { return }
      do {
        try await worker.present(input, screen) { [weak self] in
          Task { @MainActor in self?.scheduleRefine() }
        }
        // Decode and compilation can outlast the retry window. Start its clock
        // only after the first drawable has actually been submitted.
        if verify && epoch.current() == token && session.presentationRevision == revision && verifiedRevision != revision {
          checkDisplay(revision)
        }
      } catch {
        if epoch.current() == token && !Task.isCancelled {
          session.previewDelayed()
          session.notice = error.localizedDescription
          session.playing = false
        }
      }
      drawing = false
      if again {
        again = false
        request()
      }
    }
  }
  func point(_ event: NSEvent) -> CGPoint {
    let q = convert(event.locationInWindow, from: nil)
    return CGPoint(
      x: rect.minX + q.x * rect.width / bounds.width,
      y: rect.minY + q.y * rect.height / bounds.height)
  }
  func magnify(_ multiplier: Double, _ event: NSEvent) {
    let before = point(event)
    session.zoom = session.zoom * multiplier
    let after = point(event)
    session.offset = CGSize(
      width: session.offset.width + (after.x - before.x) / session.scene.size.width,
      height: session.offset.height + (after.y - before.y) / session.scene.size.height)
    request()
  }
  override func magnify(with event: NSEvent) { magnify(1 + event.magnification, event) }
  override func scrollWheel(with e: NSEvent) {
    if e.modifierFlags.contains(.command) || !e.hasPreciseScrollingDeltas {
      magnify(exp(e.scrollingDeltaY * 0.025), e)
      return
    }
    session.offset = CGSize(
      width: session.offset.width
        + e.scrollingDeltaX * rect.width / bounds.width / session.scene.size.width,
      height: session.offset.height
        + e.scrollingDeltaY * rect.height / bounds.height / session.scene.size.height)
    request()
  }
  override func mouseDown(with e: NSEvent) {
    window?.makeFirstResponder(self)
    let q = point(e)
    let size = session.scene.size
    if session.pickingPlace, let box = session.scene.mapRect(session.presentedProject) {
      session.pickPlace(q, box)
      return
    }
    let hit = session.scene.cards.last { $0.hit(q) }

    slotDrag = nil
    down = convert(e.locationInWindow, from: nil)
    originalOffset = session.offset
    panning = session.space || !session.editMode || adjustingCuts
    active = nil
    stickerOrigin = nil
    movingMap = false
    swapTarget = nil
    handle = nil
    if adjustingCuts, !session.space,
      let line = session.p.slices.hit(q, size: size, tolerance: 7 * rect.width / bounds.width)
    {
      let cuts = session.p.slices
      let offset =
        line.vertical
        ? cuts.cols[line.index] - q.x / size.width
        : cuts.rows[line.index] - q.y / size.height
      sliceDrag = (line, offset)
      panning = false
      session.begin()
      return
    }
    if PhotoPreviewPreference.opensPhoto(clickCount: e.clickCount), !session.space,
      !adjustingCuts, let hit, !session.p.stickers.contains(where: { stickerHit($0, q, size) })
    {
      panning = false
      session.lightbox = hit.id
      return
    }
    if panning { return }
    if !session.clean, let selection = SelectionBox(session, session.scene),
      let drag = HandleDrag(selection, q, rect.width / bounds.width)
    {
      handle = drag
      session.begin()
      return
    }
    for s in session.p.stickers.reversed()
    where stickerHit(s, q, size) {
      session.sticker = s.id
      session.selection = []
      session.tab = 3
      stickerOrigin = s
      session.begin()
      return
    }
    let map = session.p.atlas
    if session.scene.containsMap(q, session.p) && (!session.p.printedWall || hit == nil) {
      atlas = map
      if let box = session.scene.mapRect(session.presentedProject) {
        atlas.x = box.midX / size.width
        atlas.y = box.midY / size.height
      }
      session.sticker = nil
      session.selection = []
      movingMap = true
      session.tab = 4
      session.begin()
      return
    }
    if let hit {
      guard session.p.style == .wall || session.layoutJob == nil else { return }
      active = hit.id
      initial = hit.edit
      let extend =
        e.modifierFlags.contains(.command)
        || (e.modifierFlags.contains(.shift) && !session.selection.contains(hit.id))
      if extend || !session.selection.contains(hit.id) { session.select(hit.id, extend: extend) }
      if session.p.style != .wall && !e.modifierFlags.contains(.option) {
        active = nil
        if !hit.edit.locked && session.selection.contains(hit.id) {
          slotDrag = SlotDrag(source: hit, revision: session.documentRevision)
        }
        return
      }
      groupOrigin = Dictionary(
        uniqueKeysWithValues: session.selection.map { ($0, session.p.edits[$0] ?? Adjustment()) })
      session.begin()
    } else {
      session.selection = []
      session.sticker = nil
      panning = true
    }
  }
  private func stickerHit(_ s: Sticker, _ point: CGPoint, _ size: CGSize) -> Bool {
    let w = size.width * s.width
    let h =
      s.lineArt == .postmark
      ? w * 0.69 : s.lineArt == .handwriting ? w * 0.4 : size.width * s.relativeHeight
    if s.opacity < 0.01 { return false }
    if let edit = s.design, let d = Decal.find(edit.variant), edit.words.isEmpty {
      let dx = point.x - size.width * s.x
      let dy = point.y - size.height * s.y
      let a = s.angle * .pi / 180
      return d.covers(0.5 + (dx * cos(a) + dy * sin(a)) / w, 0.5 + (dy * cos(a) - dx * sin(a)) / h)
    }
    return CGRect(x: size.width * s.x - w / 2, y: size.height * s.y - h / 2, width: w, height: h)
      .containsRotated(point, s.angle)
  }
  override func mouseDragged(with e: NSEvent) {
    if let drag = sliceDrag {
      let position = point(e)
      let size = session.scene.size
      let u = drag.line.vertical ? position.x / size.width : position.y / size.height
      session.change { $0.slices.move(drag.line, to: u + drag.offset) }
      updateGuides(session.scene)
      return
    }
    if let handle {
      handle.move(point(e), session, e.modifierFlags.contains(.shift))
      return
    }
    let pt = convert(e.locationInWindow, from: nil)
    if let drag = slotDrag {
      guard session.editMode, session.documentRevision == drag.revision else {
        cancelSlotDrag()
        return
      }
      let delta = CGSize(width: pt.x - down.x, height: pt.y - down.y)
      guard drag.offset != nil || hypot(delta.width, delta.height) >= 3 else { return }
      slotDrag?.offset = delta
      swapTarget = session.scene.swapTarget(at: point(e), excluding: drag.source.id)
      updateGuides(session.scene)
      return
    }
    let size = session.scene.size
    let dx = (pt.x - down.x) * rect.width / bounds.width / size.width
    let dy = (pt.y - down.y) * rect.height / bounds.height / size.height
    if panning {
      session.offset = CGSize(width: originalOffset.width + dx, height: originalOffset.height + dy)
      request()
      return
    }
    if movingMap {
      session.change { p in
        if e.modifierFlags.contains(.shift) {
          p.atlas.angle = atlas.angle + dx * 180
        } else if e.modifierFlags.contains(.option) {
          p.atlas.panX = atlas.panX + dx / atlas.size
          p.atlas.panY = atlas.panY + dy / atlas.size
        } else {
          p.stock.anchored = true
          p.atlas.x = atlas.x + dx
          p.atlas.y = atlas.y + dy
        }
      }
    } else if let s = stickerOrigin, let i = session.p.stickers.firstIndex(where: { $0.id == s.id })
    {
      session.change {
        if e.modifierFlags.contains(.shift) {
          $0.stickers[i].angle = ((s.angle + dx * 360) / 15).rounded() * 15
        } else {
          $0.stickers[i].x = s.x + dx
          $0.stickers[i].y = s.y + dy
        }
      }
    } else if let active, !initial.locked {
      if session.p.style != .wall {
        // Option was held at mouse-down. Releasing it mid-drag must not move the slot.
        session.adjust([active]) {
          $0.cropX = max(-1, min(1, initial.cropX - dx * 9))
          $0.cropY = max(-1, min(1, initial.cropY - dy * 9))
        }
        return
      }
      if e.modifierFlags.contains(.control) {
        swapTarget = session.scene.cards.last { $0.id != active && $0.hit(point(e)) }?.id
        updateGuides(session.scene)
        return
      }
      if groupOrigin.count > 1 && !e.modifierFlags.contains(.option)
        && !e.modifierFlags.contains(.shift)
      {
        session.change { p in
          for (id, origin) in groupOrigin where !origin.locked {
            p.edits[id, default: Adjustment()].x = origin.x + dx
            p.edits[id, default: Adjustment()].y = origin.y + dy
          }
        }
        return
      }
      let delta =
        session.p.printedWall
        ? session.scene.cards.first { $0.id == active }?.cropDelta(
          CGSize(width: dx * size.width, height: dy * size.height), session.p) : nil
      session.adjust([active]) { a in
        if e.modifierFlags.contains(.option) {
          a.cropX = max(-1, min(1, initial.cropX - (delta?.x ?? dx * 9)))
          a.cropY = max(-1, min(1, initial.cropY - (delta?.y ?? dy * 9)))
        } else if e.modifierFlags.contains(.shift) {
          a.angle = ((initial.angle + dx * 360) / 15).rounded() * 15
        } else {
          a.x = initial.x + dx
          a.y = initial.y + dy
        }
      }
    }
  }
  private func cancelSlotDrag() {
    guard slotDrag != nil else { return }
    slotDrag = nil
    swapTarget = nil
    updateGuides(session.scene)
  }
  override func mouseUp(with e: NSEvent) {
    if let drag = slotDrag {
      defer { cancelSlotDrag() }
      guard drag.offset != nil, session.editMode, session.documentRevision == drag.revision,
        let target = session.scene.swapTarget(at: point(e), excluding: drag.source.id)
      else { return }
      session.change { $0.swapPhotos(drag.source.id, target) }
      return
    }
    defer {
      active = nil
      panning = false
      sliceDrag = nil
      handle = nil
      swapTarget = nil
      updateGuides(session.scene)
    }
    if let active, let swapTarget, let a = session.scene.cards.first(where: { $0.id == active }),
      let b = session.scene.cards.first(where: { $0.id == swapTarget }), !b.edit.locked
    {
      if session.p.printedWall {
        session.change { $0.exchange(active, swapTarget) }
        session.end()
        return
      }
      let dx = (b.center.x - a.center.x) / session.scene.size.width
      let dy = (b.center.y - a.center.y) / session.scene.size.height
      session.adjust([active]) {
        $0.x += dx
        $0.y += dy
      }
      session.adjust([swapTarget]) {
        $0.x -= dx
        $0.y -= dy
      }
    }
    session.end()
  }
  override func keyDown(with event: NSEvent) {
    switch event.charactersIgnoringModifiers?.lowercased() {
    case " ": session.space = true
    case "h": session.editMode = false
    case "v": session.editMode = true
    case "p": if !event.isARepeat { session.toggleClean() }
    case "\\": session.comparing = true
    case "\u{7f}": session.erase()
    case "\u{1b}":
      cancelSlotDrag()
      session.selection = []
      session.sticker = nil
      session.pickingPlace = false
      if session.clean { session.toggleClean() }
    default: super.keyDown(with: event)
    }
  }
  override func keyUp(with event: NSEvent) {
    if event.keyCode == 49 { session.space = false }
    if event.charactersIgnoringModifiers == "\\" { session.comparing = false }
  }
  override func resignFirstResponder() -> Bool {
    cancelSlotDrag()
    session.end()
    session.space = false
    session.comparing = false
    return super.resignFirstResponder()
  }
}

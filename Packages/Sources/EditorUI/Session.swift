import Composition
import Core
import Export
import Media
import Rendering
import SwiftUI
import UniformTypeIdentifiers

extension UTType {
  static let yohaku = UTType(exportedAs: "com.yohaku.workspace.document", conformingTo: .package)
}
enum PhotoPreviewPreference {
  static let key = "doubleClickPhotoPreview"
  static let defaultValue = true

  static func opensPhoto(clickCount: Int, in defaults: UserDefaults = .standard) -> Bool {
    clickCount == 2 && (defaults.object(forKey: key) as? Bool ?? defaultValue)
  }
}

/// Window chrome and list rows observe this projection, never per-frame colour or lighting values.
struct LibraryState: Equatable {
  var assets: [Asset] = []
  var edits: [UUID: Adjustment] = [:]
  var style = Style.wall
  var title = Project().name
  var visibleCount = 0
  var offline = 0
  var hasMovies = false
}
@MainActor @Observable final class Session {
  private(set) var library = LibraryState()
  // A continuous gesture updates the canvas immediately. Publish its final document
  // once to the inspector and other observers, keeping a single undo boundary.
  private var committed = Project()
  @ObservationIgnored private var draft: Project?
  var p: Project {
    get {
      let saved = committed
      return draft ?? saved
    }
    set {
      if draft != nil { draft = newValue } else { committed = newValue }
    }
  }
  var scene = Spread(Project())
  private(set) var sourceGeneration = 0
  var sources: [UUID: Source] = [:] { didSet { sourceGeneration &+= 1 } }
  var selection = Set<UUID>()
  var sticker: UUID?
  var projectURL: URL?
  var savedRevision: UUID?
  @ObservationIgnored private(set) var autosave: Task<Void, Never>?
  @ObservationIgnored var backgroundSave: Task<Void, Never>?
  var portable = false
  var documentRevision = 0
  var dirty = false
  static let maximumZoom = 24.99
  private var magnification = 1.0
  var zoom: Double {
    get { magnification }
    set { magnification = min(Self.maximumZoom, max(0.16, newValue)) }
  }
  var adjustingLayout: Bool {
    guard let draft else { return false }
    return draft.gap != committed.gap || draft.jitter != committed.jitter
      || draft.variance != committed.variance || draft.margin != committed.margin
      || draft.finish.filmFrameGap != committed.finish.filmFrameGap
  }
  var isAdjusting: Bool { draft != nil }
  var offset = CGSize.zero
  var editMode = false
  var space = false
  var bypass = false
  var hdr = true
  var clean = false
  var solo: UUID?
  var pickingPlace = false
  var comparing = false
  let sliceCache = SliceCache()
  var guides = true
  var pixelRequest = 0
  var playing = false { didSet { if !playing { solo = nil } } }
  func playOnly(_ id: UUID) {
    if playing && solo == id {
      playing = false
    } else {
      solo = id
      playing = true
    }
  }
  var inspector = true
  var visibility: NavigationSplitViewVisibility = .all
  var wallPanel = WallPanel.paper
  var tab = 0 {
    didSet {
      if tab != 4 { pickingPlace = false }
      if tab == 4 { wallPanel = .map }
      if tab == 3 { wallPanel = .stickers }
      if tab == 1 && wallPanel.tab != 1 { wallPanel = .paper }
    }
  }
  var showExport = false
  var previewBeforeExport = false
  // A pending layout still exposes the previous scene. Do not mix its tile
  // bounds or live-photo coverage with a new document in the export sheet.
  private var queuedDelivery: Bool?
  var deliveryAvailable: Bool { !busy && library.visibleCount > 0 && !showExport }
  var canOpenDelivery: Bool { deliveryAvailable && layoutJob == nil }
  func openDelivery(preview: Bool = false) {
    guard deliveryAvailable else { return }
    guard layoutJob == nil else {
      queuedDelivery = preview
      return
    }
    previewBeforeExport = preview
    showExport = true
  }
  var lightbox: UUID?
  var showHistory = false
  var notice: String?
  var status = ""
  var progress = 0.0
  var result: Output?
  var history: [Project] = []
  var future: [Project] = []
  var snapshots: [Project] = [] { didSet { scheduleSave() } }
  var job: Task<Void, Never>?
  var scopes: [URL] = []
  var lastKey: AnyKeyPath?
  var lastTime = Date.distantPast
  var quality = UserDefaults.standard.integer(forKey: "quality")
  var cache = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  var staged = [Entry]()
  var checks = [UUID: Task<Void, Never>]()
  let previewStore: PreviewStore
  @ObservationIgnored var presentationObserver: (@Sendable (Int, Double) -> Void)?
  var presentedProject = Project()
  var presentedSources: [UUID: Source] = [:]
  var presentedGeneration = -1
  private(set) var presentationRevision = 0
  enum OpeningPreview: Equatable {
    case waiting, retry
  }
  private(set) var openingPreview: OpeningPreview?

  func install(_ project: Project, sources: [UUID: Source], layout: Spread) {
    layoutJob?.cancel()
    layoutGestureGeneration = nil
    queuedDelivery = nil
    draft = nil
    documentRevision += 1
    p = project
    self.sources = sources
    publish(project, layout)
    openingPreview = library.assets.isEmpty ? nil : .waiting
  }

  func previewPresented(generation: Int) {
    guard openingPreview != nil, generation == sourceGeneration else { return }
    openingPreview = nil
  }

  func previewDelayed() {
    if openingPreview == .waiting { openingPreview = .retry }
  }

  func retryPreview() {
    guard openingPreview == .retry else { return }
    openingPreview = .waiting
    presentationRevision &+= 1
  }
  private func publish(_ copy: Project, _ spread: Spread? = nil) {
    if layoutJob != nil { layoutJob = nil }
    if let spread {
      scene = spread
      if draft == nil { updateLibrary(copy, spread) }
    } else if copy.name != library.title {
      library.title = copy.name
    }
    if presentedGeneration != sourceGeneration {
      openingPreview = nil
      presentedSources = sources
      presentedGeneration = sourceGeneration
      if spread == nil { library.offline = Self.offline(copy.assets, sources) }
    }
    presentationRevision &+= 1
    presentedProject = copy
    if let preview = queuedDelivery {
      queuedDelivery = nil
      openDelivery(preview: preview)
    }
  }
  private func updateLibrary(_ copy: Project, _ spread: Spread) {
    let photos = copy.libraryAssets
    library = LibraryState(
      assets: photos, edits: copy.edits, style: copy.style, title: copy.name,
      visibleCount: spread.cards.count, offline: Self.offline(copy.assets, sources),
      hasMovies: photos.contains { $0.movie != nil || sources[$0.id]?.hasMovie == true })
  }
  private static func offline(_ assets: [Asset], _ refs: [UUID: Source]) -> Int {
    assets.reduce(0) { $0 + (refs[$1.id]?.original == nil ? 1 : 0) }
  }
  let materialSamples = MaterialSamples()
  var layoutJob: Task<Void, Never>?
  @ObservationIgnored private var layoutGestureGeneration: Int?
  var placeTask: Task<Void, Never>?
  init(previewStore: PreviewStore = .shared) {
    self.previewStore = previewStore
    committed.wallLayoutVersion = 4
    committed.decor.depth = false
    committed.stock.seal = false
    committed.craft.titleFont = "HiraMinProN-W3"
    committed.craft.tracking = 0.14
    committed.craft.bold = true
    committed.useJourneyMap()
    committed.order = .time
    committed.seed = 202612
    committed.margin = Project.defaultMargin
    committed.decor.surface = .warm
    committed.decor.texture = 0.85
    committed.decor.frames = [.gloss, .instant, .art, .deckle, .black, .lace]
    committed.decor.pins = [.washi, .tape, .cork, .nail, .brass, .peg]
    committed.stock.colors = Array(WallSettings.palette.prefix(6))
    if let key = UserDefaults.standard.string(forKey: "defaultStyle"),
      let value = Style(rawValue: key)
    {
      pickStyle(value)
      history = []
      dirty = false
    }
  }
  var busy: Bool { job != nil }
  var picked: Asset? {
    let ids = selection
    guard !ids.isEmpty else { return nil }
    return p.assets.first { ids.contains($0.id) }
  }
  var offline: Int { Self.offline(p.assets, sources) }
  func scheduleSave() {
    autosave?.cancel()
    guard projectURL != nil, UserDefaults.standard.object(forKey: "autosave") as? Bool ?? true
    else { return }
    autosave = Task { [weak self] in
      do { try await Task.sleep(for: .seconds(5)) } catch { return }
      guard let self, dirty else { return }
      if busy || draft != nil || backgroundSave != nil {
        scheduleSave()
        return
      }
      save(automatically: true)
      await backgroundSave?.value
    }
  }
  func refresh() {
    if dirty && draft == nil { scheduleSave() }
    documentRevision += 1
    let copy = p
    // With a fast slider, cancelling every solve can starve the preview.
    // Let one solve finish and sample the newest draft for its successor.
    if adjustingLayout, layoutJob != nil, layoutGestureGeneration == sourceGeneration { return }
    layoutGestureGeneration = nil
    layoutJob?.cancel()
    if copy.sharesLayout(with: presentedProject) {
      publish(copy)
      return
    }
    if let updated = scene.updatingContent(from: presentedProject, to: copy) {
      publish(copy, updated)
      return
    }
    if copy.assets.count < 100 {
      publish(copy, Spread(copy))
      return
    }
    if adjustingLayout { layoutGestureGeneration = sourceGeneration }
    layoutJob = Task {
      while !Task.isCancelled {
        let revision = documentRevision
        let input = p
        let next = await Self.layout(input)
        guard !Task.isCancelled else { return }
        if revision == documentRevision {
          layoutGestureGeneration = nil
          publish(input, next)
          return
        }
        // Only paint a matched intermediate pair. The export gate and library
        // remain on hold until the final revision has been solved.
        if adjustingLayout && presentedGeneration == sourceGeneration {
          scene = next
          presentedProject = input
          presentationRevision &+= 1
        }
      }
    }
  }
  @concurrent private static func layout(_ p: Project) async -> Spread { Spread(p) }
  func reshuffle() {
    change {
      if $0.style == .wall && $0.decor.mount == 0 {
        if ($0.wallLayoutVersion ?? 1) < 3 { $0.wallLayoutVersion = 2 }
      }
      $0.seed &+= 1
    }
  }
  func remember(_ before: Project) {
    history.append(before)
    if history.count > 60 { history.removeFirst() }
    future.removeAll()
    dirty = true
  }
  func change(_ key: AnyKeyPath? = nil, _ body: (inout Project) -> Void) {
    let old = p
    body(&p)
    if p.style == old.style
      && (p.order != old.order || p.reverse != old.reverse || p.seed != old.seed)
    {
      p.stock.slots = []
      p.photoSlots = [:]
    }
    guard old != p else { return }
    if draft == nil {
      if key == nil || key != lastKey || Date().timeIntervalSince(lastTime) > 0.36 {
        remember(old)
      }
      dirty = true
      lastKey = key
      lastTime = Date()
    }
    refresh()
  }
  func begin() { if draft == nil { draft = committed } }
  func end() {
    guard let value = draft else { return }
    draft = nil
    // Restore full-quality rendering even if a drag returned to its starting value.
    presentationRevision &+= 1
    if value != committed {
      remember(committed)
      committed = value
      if layoutJob == nil
        && (library.edits != value.edits || library.assets != value.libraryAssets
          || library.visibleCount != scene.cards.count)
      {
        updateLibrary(value, scene)
      }
      lastKey = nil
      scheduleSave()
    }
  }
  func undo() {
    end()
    guard let old = history.popLast() else { return }
    future.append(p)
    p = old
    dirty = true
    selection = []
    sticker = nil
    refresh()
  }
  func redo() {
    end()
    guard let newer = future.popLast() else { return }
    history.append(p)
    p = newer
    dirty = true
    selection = []
    sticker = nil
    refresh()
  }
  func binding<T>(_ path: WritableKeyPath<Project, T>) -> Binding<T> {
    Binding(
      get: { self.p[keyPath: path] }, set: { v in self.change(path) { $0[keyPath: path] = v } })
  }
  func pickStyle(_ style: Style) {
    guard p.style != style else { return }
    change { $0.switchTemplate(style) }
    sticker = nil
    pickingPlace = false
    playing = false
    fit()
    tab = 0
  }
  func fit() {
    zoom = 1
    offset = .zero
  }
  func select(_ id: UUID, extend: Bool = false) {
    sticker = nil
    if extend {
      if !selection.insert(id).inserted { selection.remove(id) }
    } else {
      selection = [id]
    }
  }
  func adjust(_ ids: Set<UUID>? = nil, _ block: (inout Adjustment) -> Void) {
    let ids = ids ?? selection
    change { $0.adjust(ids, block) }
  }
  func stepLayer(forward: Bool) {
    guard let order = scene.stepping(selection, forward: forward) else { return }
    change { project in
      for (rank, id) in order.enumerated() {
        project.edits[id, default: Adjustment()].z = rank + 1
      }
    }
  }
  func layer(front: Bool) {
    let values = p.edits.values.map(\.z)
    let target = front ? max(0, values.max() ?? 0) + 1 : min(0, values.min() ?? 0) - 1
    adjust { $0.z = target }
  }
  func selectFrame(_ item: Frame) {
    if selection.isEmpty {
      change {
        $0.decor.frame = item
        $0.decor.frames = []
      }
    } else {
      adjust { $0.frame = item }
    }
  }
  func selectPin(_ item: Pin) {
    if selection.isEmpty {
      change {
        $0.decor.pin = item
        $0.decor.pins = []
      }
    } else {
      adjust { $0.pin = item }
    }
  }
  func apply(_ item: Sticker) {
    var placed = item
    placed.x = min(1, max(0, 0.5 - offset.width))
    placed.y = min(1, max(0, 0.5 - offset.height))
    change { $0.stickers.append(placed) }
    editMode = true
    sticker = item.id
    selection = []
    tab = 3
  }
  func erase() {
    if let id = sticker {
      change { $0.stickers.removeAll { $0.id == id } }
      sticker = nil
    } else if !selection.isEmpty {
      adjust { $0.hidden = true }
      selection = []
    }
  }
  func groupFocus(_ id: UUID) {
    select(id)
    guard let item = scene.cards.first(where: { $0.id == id }) else { return }
    zoom = max(1, 0.5 * scene.size.width / item.box.width)
    offset = CGSize(
      width: 0.5 - item.center.x / scene.size.width, height: 0.5 - item.center.y / scene.size.height
    )
  }
  func toggleClean() {
    guard !library.assets.isEmpty || clean else { return }
    clean.toggle()
    visibility = clean ? .detailOnly : .all
    inspector = !clean
  }
  func run(_ label: String, _ work: @escaping @MainActor () async throws -> Void) {
    guard !busy else { return }
    progress = 0
    status = label
    job = Task {
      defer {
        job = nil
        status = ""
        progress = 0
      }
      // Never let a foreground operation replace a package or release its
      // security scopes while the previous snapshot is still being written.
      await backgroundSave?.value
      do { try await work() } catch is CancellationError {} catch {
        notice = error.localizedDescription
      }
    }
  }
  func scoped(_ url: URL) { if url.startAccessingSecurityScopedResource() { scopes.append(url) } }
  func close() {
    job?.cancel()
    layoutJob?.cancel()
    autosave?.cancel()
    backgroundSave?.cancel()
    releaseDocument()
  }
  func releaseDocument(keeping count: Int = 0) {
    playing = false
    pickingPlace = false
    comparing = false
    placeTask?.cancel()
    placeTask = nil
    let slices = sliceCache
    Task { await slices.clear() }
    let pending = Array(checks.values)
    checks.removeAll()
    pending.forEach { $0.cancel() }
    let old = cache
    cache = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let access = Array(scopes.dropLast(count))
    scopes = Array(scopes.suffix(count))
    let operation = job
    let saving = backgroundSave
    Task.detached(priority: .utility) {
      for task in pending { await task.value }
      await saving?.value
      await operation?.value
      for url in access { url.stopAccessingSecurityScopedResource() }
      try? FileManager.default.removeItem(at: old)
    }
  }
}

extension Session {
  func chooseFrame(_ frame: Frame) {
    guard selection.isEmpty && !p.decor.frames.isEmpty else {
      selectFrame(frame)
      return
    }
    change { p in
      if p.printedWall { p.decor.frames.removeAll { !Frame.wallChoices.contains($0) } }
      if !p.decor.frames.contains(frame) {
        p.decor.frames.append(frame)
      } else if p.decor.frames.count > 1 {
        p.decor.frames.removeAll { $0 == frame }
      }
    }
  }
  func choosePin(_ pin: Pin) {
    guard selection.isEmpty && !p.decor.pins.isEmpty else {
      selectPin(pin)
      return
    }
    change { p in
      if !p.decor.pins.contains(pin) {
        p.decor.pins.append(pin)
      } else if p.decor.pins.count > 1 {
        p.decor.pins.removeAll { $0 == pin }
      }
    }
  }
}

extension Project {
  mutating func useJourneyMap() {
    self.atlas.mode = 4
    self.atlas.title = PrintDefaults.journey
    self.atlas.base = 1
    self.atlas.cartography.allLabels = true
    self.atlas.cartography.bilingual = true
    self.stock.ratio = 1.7
    atlas.zoom = 1
    atlas.cartography.group = true
  }
}
extension Frame {
  static let wallChoices = allCases.filter { ![Frame.clean, .arch, .mat].contains($0) }
}

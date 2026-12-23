import Foundation
import AppKit
import SwiftUI
import Observation
import CoreImage
import UniformTypeIdentifiers
import YohakuCoreBridge
import YohakuEngine

enum StudioLeftTab: String, CaseIterable, Identifiable {
    case styles
    case library
    var id: String { rawValue }
    var label: String {
        switch self {
        case .styles: return "样式模板"
        case .library: return "照片库"
        }
    }
}

enum StudioRightTab: String, CaseIterable, Identifiable {
    case layout
    case material
    case tone
    case slice
    var id: String { rawValue }
    var label: String {
        switch self {
        case .layout: return "排版"
        case .material: return "装裱"
        case .tone: return "调色"
        case .slice: return "切分"
        }
    }
}

enum StudioMaterialSubTab: String, CaseIterable, Identifiable {
    case wall
    case frame
    case fastener
    case light
    case map
    var id: String { rawValue }
    var label: String {
        switch self {
        case .wall: return "展墙"
        case .frame: return "相框"
        case .fastener: return "固定物"
        case .light: return "光与影"
        case .map: return "地图"
        }
    }
}

enum StudioInteractionMode: String {
    case pan
    case edit
}

enum StudioPreviewQuality: String, CaseIterable, Identifiable {
    case fast
    case hd
    case original
    var id: String { rawValue }
    var label: String {
        switch self {
        case .fast: return "流畅"
        case .hd: return "高清"
        case .original: return "原图"
        }
    }
    var usesRealSources: Bool {
        self != .fast
    }
}

struct SplitPreviewBuffers: @unchecked Sendable {
    var background: CIImage
    var photosHDR: CIImage
    var photosSDR: CIImage
    var foreground: CIImage
    var atmosphereShadow: CIImage?
    var atmosphereLight: CIImage?
    var topChrome: CIImage
    var scale: Double
}

struct ViewportTileBuffer: @unchecked Sendable {
    var image: CIImage
    var logicalRect: CGRect
    var scale: Double
    var isHDR: Bool
}

struct BackgroundRenderOutput: @unchecked Sendable {
    var placed: [PlacedPhotoModel]
    var placedJSON: String
    var decorationsJSON: String
    var decorationsSummary: [DecorationSummaryModel]
    var logicalSize: CGSize
    var exportDims: ExportDimensionsModel?
    var slices: [SliceRectModel]
    var previewImage: CIImage?
    var previewIsHDR: Bool
    var previewScale: Double
    var splitBuffers: SplitPreviewBuffers?
    var planGrades: PlanGradesSummary?
    var atlasPlaces: AtlasPlaceNamesResult?
    var docJSON: String
}

@Observable
final class StudioViewModel {
    // MARK: - Isolated 120Hz Viewport State (sidebars/toolbar do NOT observe this!)
    let viewport = CanvasViewportState()

    // MARK: - Core Services
    private var coreRuntime: CoreLogicRuntime?
    private var libraryService: PhotoLibraryService?
    private var exportService: ExportService?
    private let projectStore = ProjectStoreService()
    private var hotReloadWatcher: SharedCoreFileWatcher?
    private var renderTask: Task<Void, Never>?
    private var splitTask: Task<Void, Never>?
    private var viewportTileTask: Task<Void, Never>?
    private var atlasProofTask: Task<Void, Never>?
    private var toastTask: Task<Void, Never>?
    private var renderRevision: Int = 0
    private var splitRevision: Int = 0
    private var tileRevision: Int = 0
    private var isPreviewMode: Bool = false
    private var activeSecurityURL: URL?

    // Cached serialized photo payload (encoded once on loadFolder, never on every click/drag!)
    private(set) var cachedPhotosJSON: String = "[]"
    private var cachedPhotosData: Data = Data("[]".utf8)

    // MARK: - Library & Scan State
    var photos: [PhotoAssetModel] = []
    var stats: LibraryStatsModel = .init()
    var isScanning: Bool = false
    var scanProgressText: String = ""
    var scanDone: Int = 0
    var scanTotal: Int = 0
    var scanError: String?
    var loadedFolderPath: String = ""

    // MARK: - Document & Layout State
    var documentJSON: String = "{}"
    var documentDict: [String: Any] = [:]
    var catalog: CatalogMetadata = .init()
    var placed: [PlacedPhotoModel] = []
    var placedJSON: String = "[]"
    var decorationsJSON: String = "[]"
    var decorationsSummary: [DecorationSummaryModel] = []
    var exportDims: ExportDimensionsModel?
    var cachedSlices: [SliceRectModel] = []
    var cachedPlanGrades: PlanGradesSummary = .init()
    var cachedAtlasPlaces: AtlasPlaceNamesResult = .init()
    var cachedAtlasProofImage: NSImage?
    private var lastAtlasProofKey: String = ""
    var pastDocs: [String] = []
    var futureDocs: [String] = []

    // MARK: - Single-Channel Zero-Readback GPU Preview Buffers
    var splitBuffers: SplitPreviewBuffers?
    var previewImage: CIImage?
    var previewImageIsHDR: Bool = true
    var viewportTile: ViewportTileBuffer?
    var previewLogicalSize: CGSize = CGSize(width: 2400, height: 1800)
    var isRenderingPreview: Bool = false
    var isRenderingTile: Bool = false
    var previewScaleUsed: Double = 0.5

    // MARK: - Live GPU Tone Dragging
    var isDraggingTone: Bool = false
    var liveToneJSON: Data = Data("{}".utf8)

    // MARK: - UI & Interaction State
    var leftTab: StudioLeftTab = .styles
    var rightTab: StudioRightTab = .layout
    var materialSubTab: StudioMaterialSubTab = .wall
    var leftOpen: Bool = true
    var rightOpen: Bool = true
    var interactionMode: StudioInteractionMode = .pan
    var cleanPreview: Bool = false
    var previewQuality: StudioPreviewQuality = .hd
    var crispMotion: Bool = true
    var trueHdrPreview: Bool = true
    var hdrPassthrough: Bool = false
    var selectedPhotoId: String?
    var selectedStickerId: String?
    var lightboxPhotoId: String?
    var momentsPreviewOpen: Bool = false
    var showExportSheet: Bool = false
    var toastMessage: String?
    var savedProjects: [SavedProjectSummary] = []
    var coreHotReloadActive: Bool = false
    var lastHotReloadDate: Date?
    var engineBootError: String?

    // MARK: - Live Photo Preview State
    var livePreviewAll: Bool = false
    var playingLiveIds: Set<String> = []
    var liveVideoURLCache: [String: URL] = [:]
    private var inFlightLiveVideos: Set<String> = []

    // MARK: - Library Filter, Sort, Batch & Pagination
    var libraryFilter: String = "all"
    var librarySort: String = "time"
    var monthFilter: String = "all"
    var cameraFilter: String = "all"
    var batchMode: Bool = false
    var batchSelectedIds: Set<String> = []
    var lastLibraryAnchorId: String?
    var libraryPage: Int = 0
    let libraryPageSize: Int = 60

    // MARK: - Export & Probe State
    var exportRootURL: URL = ExportService.defaultExportsDirectory
    var exportProgress: ExportProgressModel?
    var isExporting: Bool = false
    var measureJpegResult: JpegMeasurementModel?
    var isMeasuringJpeg: Bool = false

    // MARK: - Cache Info
    var cacheSizeBytes: Int64 = 0

    // Snapshot for Moments sheet (only built on demand)
    var previewSDRImageForMoments: CIImage? {
        previewImage
    }

    init(previewMode: Bool = false) {
        self.isPreviewMode = previewMode
        if previewMode { return }
        bootstrapCore()
    }

    private func bootstrapCore() {
        let workspaceRoots = Self.detectWorkspaceRoots()
        do {
            let runtime = try CoreLogicRuntime.discover(bundle: .main, fallbackWorkspaceRoots: workspaceRoots)
            self.coreRuntime = runtime
            self.libraryService = PhotoLibraryService()
            self.exportService = ExportService(core: runtime)
            self.catalog = try runtime.loadCatalogMetadata()
            let defaultJSON = try runtime.createDefaultDocumentJSON(folderPath: "")
            self.applyRawDocument(defaultJSON, pushHistory: false, rerender: false)
            self.syncLiveToneJSON()
            self.refreshSavedProjects()
            self.refreshCacheSize()

            #if DEBUG
            if let wsRoot = workspaceRoots.first {
                let devBundle = wsRoot.appendingPathComponent("dist/shared/yohaku-core-logic.js")
                if FileManager.default.fileExists(atPath: devBundle.path) {
                    try? runtime.reload(from: devBundle)
                    self.coreHotReloadActive = true
                    self.hotReloadWatcher = SharedCoreFileWatcher(bundleURL: devBundle) { [weak self] url in
                        Task { @MainActor in
                            self?.handleSharedCoreHotReload(url)
                        }
                    }
                }
            }
            #endif
        } catch {
            self.engineBootError = error.localizedDescription
        }
    }

    private func handleSharedCoreHotReload(_ url: URL) {
        guard let runtime = coreRuntime else { return }
        do {
            try runtime.reload(from: url)
            self.catalog = try runtime.loadCatalogMetadata()
            self.lastHotReloadDate = Date()
            NativeSwatchCache.clearAll()
            self.scheduleLayoutAndRender(isInteractiveDrag: false)
            self.showToast("已热重载共享核心算法 (JSC)")
        } catch {
            self.showToast("共享核心热重载失败: \(error.localizedDescription)")
        }
    }

    private static func detectWorkspaceRoots() -> [URL] {
        var roots: [URL] = []
        let projectRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        roots.append(projectRoot)
        roots.append(URL(fileURLWithPath: FileManager.default.currentDirectoryPath))
        return roots
    }

    // MARK: - Document Accessors

    var docName: String { (documentDict["name"] as? String) ?? "未命名作品" }
    var styleId: String { (documentDict["styleId"] as? String) ?? "photowall" }
    var arrangement: String { (documentDict["arrangement"] as? String) ?? "seasonColorHybrid" }
    var reverseColor: Bool { (documentDict["reverseColor"] as? Bool) ?? false }
    var seed: Int { (documentDict["seed"] as? NSNumber)?.intValue ?? 2026 }
    var materialRenderMode: String { (documentDict["materialRenderMode"] as? String) ?? "classic2d" }
    var usePbr3D: Bool { materialRenderMode == "pbr3d" }
    var heroIds: [String] { (documentDict["heroIds"] as? [String]) ?? [] }
    var hiddenIds: [String] { (documentDict["hiddenIds"] as? [String]) ?? [] }
    var hdrEnabled: Bool { boolValue("tone", "hdrEnabled", default: true) }
    var effectiveHDR: Bool { hdrEnabled && trueHdrPreview && !hdrPassthrough }

    var folderDisplayName: String {
        loadedFolderPath.isEmpty ? "未载入" : URL(fileURLWithPath: loadedFolderPath).lastPathComponent
    }

    func nestedDict(_ key: String) -> [String: Any] {
        (documentDict[key] as? [String: Any]) ?? [:]
    }

    func stringValue(_ section: String, _ key: String, default fallback: String = "") -> String {
        (nestedDict(section)[key] as? String) ?? fallback
    }

    func optionalStringValue(_ section: String, _ key: String) -> String? {
        nestedDict(section)[key] as? String
    }

    func doubleValue(_ section: String, _ key: String, default fallback: Double = 0) -> Double {
        (nestedDict(section)[key] as? NSNumber)?.doubleValue ?? fallback
    }

    func intValue(_ section: String, _ key: String, default fallback: Int = 0) -> Int {
        (nestedDict(section)[key] as? NSNumber)?.intValue ?? fallback
    }

    func boolValue(_ section: String, _ key: String, default fallback: Bool = false) -> Bool {
        (nestedDict(section)[key] as? Bool) ?? fallback
    }

    func stringArray(_ section: String, _ key: String) -> [String] {
        (nestedDict(section)[key] as? [String]) ?? []
    }

    func doubleArray(_ section: String, _ key: String) -> [Double] {
        if let arr = nestedDict(section)[key] as? [Double] { return arr }
        if let arr = nestedDict(section)[key] as? [NSNumber] { return arr.map(\.doubleValue) }
        return []
    }

    func syncLiveToneJSON() {
        let toneDict = nestedDict("tone")
        if let str = try? JSONHelpers.stringify(toneDict) {
            liveToneJSON = Data(str.utf8)
        }
    }

    /// Updates `documentDict` immediately on MainActor (0ms UI state feedback) and schedules
    /// ALL JSON serialization, layout calculation, dims/slices, and GPU rendering off MainActor.
    func mutateDocument(
        pushHistory: Bool = true,
        rerender: Bool = true,
        isInteractiveDrag: Bool = false,
        _ transform: (inout [String: Any]) -> Void
    ) {
        if pushHistory && !documentJSON.isEmpty && documentJSON != "{}" {
            pastDocs.append(documentJSON)
            if pastDocs.count > 40 { pastDocs.removeFirst() }
            futureDocs.removeAll()
        }
        var copy = documentDict
        transform(&copy)
        documentDict = copy
        measureJpegResult = nil
        syncLiveToneJSON()
        if rerender {
            scheduleLayoutAndRender(isInteractiveDrag: isInteractiveDrag)
        }
    }

    func setNestedValue(
        _ section: String,
        _ key: String,
        _ value: Any,
        pushHistory: Bool = true,
        rerender: Bool = true,
        isInteractiveDrag: Bool = false
    ) {
        mutateDocument(pushHistory: pushHistory, rerender: rerender, isInteractiveDrag: isInteractiveDrag) { doc in
            var sec = (doc[section] as? [String: Any]) ?? [:]
            sec[key] = value
            doc[section] = sec
        }
    }

    /// Live-scrubbing non-tone sliders: renders compact interactive preview during drag and snaps to full Retina on commit.
    func setNestedValueLive(_ section: String, _ key: String, _ value: Any, commit: Bool = false) {
        setNestedValue(section, key, value, pushHistory: commit, rerender: true, isInteractiveDrag: !commit)
    }

    /// Updates a tone slider with 0ms live GPU redraw during drag and commits full render on release.
    func setToneValueLive(_ key: String, _ value: Any, commit: Bool = false) {
        var copy = documentDict
        var tone = (copy["tone"] as? [String: Any]) ?? [:]
        tone[key] = value
        copy["tone"] = tone
        documentDict = copy
        syncLiveToneJSON()
        if commit {
            isDraggingTone = false
            scheduleLayoutAndRender(isInteractiveDrag: false)
        } else {
            isDraggingTone = true
            if splitBuffers == nil {
                ensureSplitBuffersForTone()
            }
        }
    }

    func togglePoolItem(_ section: String, _ key: String, item: String, allowEmpty: Bool = false) {
        mutateDocument { doc in
            var sec = (doc[section] as? [String: Any]) ?? [:]
            var arr = (sec[key] as? [String]) ?? []
            if let idx = arr.firstIndex(of: item) {
                if allowEmpty || arr.count > 1 { arr.remove(at: idx) }
            } else {
                arr.append(item)
            }
            sec[key] = arr
            doc[section] = sec
        }
    }

    func applyRawDocument(_ json: String, pushHistory: Bool = false, rerender: Bool = true) {
        guard let dict = try? JSONHelpers.parseDictionary(json) else { return }
        if pushHistory && !documentJSON.isEmpty && documentJSON != "{}" {
            pastDocs.append(documentJSON)
            futureDocs.removeAll()
        }
        documentDict = dict
        documentJSON = json
        syncLiveToneJSON()
        if rerender {
            scheduleLayoutAndRender(isInteractiveDrag: false)
        }
    }

    func undo() {
        guard let prev = pastDocs.popLast() else { return }
        futureDocs.append(documentJSON)
        applyRawDocument(prev, pushHistory: false, rerender: true)
        showToast("已撤销")
    }

    func redo() {
        guard let next = futureDocs.popLast() else { return }
        pastDocs.append(documentJSON)
        applyRawDocument(next, pushHistory: false, rerender: true)
        showToast("已重做")
    }

    // MARK: - High-Level Actions

    func setStyle(_ newStyleId: String) {
        mutateDocument { $0["styleId"] = newStyleId }
        splitBuffers = nil
        viewportTile = nil
        viewport.fitTrigger += 1
    }

    func setArrangement(_ mode: String) {
        mutateDocument { $0["arrangement"] = mode }
    }

    func toggleReverseColor() {
        mutateDocument { doc in
            doc["reverseColor"] = !((doc["reverseColor"] as? Bool) ?? false)
        }
    }

    func shuffleSeed() {
        mutateDocument { $0["seed"] = Int.random(in: 1...999_999) }
        showToast("已换一版布局")
    }

    func applyMoodboardPreset(id: String) {
        guard let coreRuntime else { return }
        let baseJSON = (try? JSONHelpers.stringify(documentDict)) ?? documentJSON
        Task { [weak self] in
            do {
                let nextJSON = try await Self.applyMoodboardOffMain(coreRuntime: coreRuntime, presetId: id, docJSON: baseJSON)
                await MainActor.run {
                    guard let self else { return }
                    self.applyRawDocument(nextJSON, pushHistory: true, rerender: true)
                    self.splitBuffers = nil
                    self.viewportTile = nil
                    self.viewport.fitTrigger += 1
                    let name = self.catalog.moodboards.first(where: { $0.id == id })?.name ?? id
                    self.showToast("已应用策展套装：\(name)")
                }
            } catch {
                await MainActor.run {
                    self?.showToast("套装应用失败: \(error.localizedDescription)")
                }
            }
        }
    }

    @concurrent
    private static func applyMoodboardOffMain(coreRuntime: CoreLogicRuntime, presetId: String, docJSON: String) async throws -> String {
        try coreRuntime.applyMoodboardPreset(presetId: presetId, docJSON: docJSON)
    }

    func setRatioPreset(id: String, w: Double, h: Double) {
        mutateDocument { doc in
            var canvas = (doc["canvas"] as? [String: Any]) ?? [:]
            canvas["ratioPreset"] = id
            canvas["aspectWidth"] = w
            canvas["aspectHeight"] = h
            doc["canvas"] = canvas
        }
        splitBuffers = nil
        viewportTile = nil
        viewport.fitTrigger += 1
    }

    func setSliceGrid(rows: Int, cols: Int) {
        let r = max(1, min(9, rows))
        let c = max(1, min(9, cols))
        let rCuts = (1..<r).map { Double($0) / Double(r) }
        let cCuts = (1..<c).map { Double($0) / Double(c) }
        mutateDocument(rerender: true) { doc in
            var slice = (doc["slice"] as? [String: Any]) ?? [:]
            slice["enabled"] = (r > 1 || c > 1)
            slice["rows"] = r
            slice["cols"] = c
            slice["rowCuts"] = rCuts
            slice["colCuts"] = cCuts
            slice["showGuides"] = true
            doc["slice"] = slice
        }
    }

    func setSliceCut(isRow: Bool, index: Int, value: Double, commit: Bool = true) {
        let clamped = max(0.05, min(0.95, value))
        mutateDocument(pushHistory: commit, rerender: commit) { doc in
            var slice = (doc["slice"] as? [String: Any]) ?? [:]
            let key = isRow ? "rowCuts" : "colCuts"
            var cuts = (slice[key] as? [Double]) ?? (slice[key] as? [NSNumber])?.map(\.doubleValue) ?? []
            guard index >= 0 && index < cuts.count else { return }
            let lo = index > 0 ? cuts[index - 1] + 0.04 : 0.05
            let hi = index < cuts.count - 1 ? cuts[index + 1] - 0.04 : 0.95
            cuts[index] = max(lo, min(hi, clamped))
            slice[key] = cuts
            doc["slice"] = slice
        }
    }

    func currentSlices() -> [SliceRectModel] {
        cachedSlices
    }

    func toggleHero(photoId: String) {
        mutateDocument { doc in
            var arr = (doc["heroIds"] as? [String]) ?? []
            if let idx = arr.firstIndex(of: photoId) { arr.remove(at: idx) } else { arr.append(photoId) }
            doc["heroIds"] = arr
        }
    }

    func toggleHidden(photoId: String) {
        mutateDocument { doc in
            var arr = (doc["hiddenIds"] as? [String]) ?? []
            if let idx = arr.firstIndex(of: photoId) { arr.remove(at: idx) } else { arr.append(photoId) }
            doc["hiddenIds"] = arr
        }
    }

    func batchSetHero(_ value: Bool) {
        guard !batchSelectedIds.isEmpty else { return }
        mutateDocument { doc in
            var set = Set((doc["heroIds"] as? [String]) ?? [])
            if value { set.formUnion(batchSelectedIds) } else { set.subtract(batchSelectedIds) }
            doc["heroIds"] = Array(set)
        }
        showToast(value ? "已设为主角" : "已取消主角")
    }

    func batchSetHidden(_ value: Bool) {
        guard !batchSelectedIds.isEmpty else { return }
        mutateDocument { doc in
            var set = Set((doc["hiddenIds"] as? [String]) ?? [])
            if value { set.formUnion(batchSelectedIds) } else { set.subtract(batchSelectedIds) }
            doc["hiddenIds"] = Array(set)
        }
        showToast(value ? "已隐藏所选照片" : "已恢复所选照片")
    }

    func toggleBatchSelection(photoId: String, extendShift: Bool) {
        let visible = filteredPhotos.map(\.id)
        if extendShift, let anchor = lastLibraryAnchorId,
           let a = visible.firstIndex(of: anchor),
           let b = visible.firstIndex(of: photoId) {
            let lo = min(a, b), hi = max(a, b)
            batchSelectedIds.formUnion(visible[lo...hi])
        } else if batchSelectedIds.contains(photoId) {
            batchSelectedIds.remove(photoId)
        } else {
            batchSelectedIds.insert(photoId)
        }
        lastLibraryAnchorId = photoId
    }

    func batchSelectAllVisible() {
        batchSelectedIds = Set(filteredPhotos.map(\.id))
    }

    // MARK: - Per-Photo Overrides, Swap & Z-Order

    func overrideDict(for photoId: String) -> [String: Any] {
        let all = nestedDict("overrides")
        return (all[photoId] as? [String: Any]) ?? [:]
    }

    func updatePhotoOverride(id: String, changes: [String: Any?], pushHistory: Bool = true, rerender: Bool = true, isInteractiveDrag: Bool = false) {
        mutateDocument(pushHistory: pushHistory, rerender: rerender, isInteractiveDrag: isInteractiveDrag) { doc in
            var all = (doc["overrides"] as? [String: Any]) ?? [:]
            var entry = (all[id] as? [String: Any]) ?? [:]
            for (k, v) in changes {
                if let val = v { entry[k] = val } else { entry.removeValue(forKey: k) }
            }
            if entry.isEmpty { all.removeValue(forKey: id) } else { all[id] = entry }
            doc["overrides"] = all
        }
    }

    func resetPhotoOverride(id: String) {
        mutateDocument { doc in
            var all = (doc["overrides"] as? [String: Any]) ?? [:]
            all.removeValue(forKey: id)
            doc["overrides"] = all
        }
        showToast("已重置该照片微调")
    }

    func resetAllOverrides() {
        mutateDocument { $0["overrides"] = [:] }
        showToast("已重置全部单张微调")
    }

    func localGradeDict(for photoId: String) -> [String: Double] {
        let locals = (nestedDict("tone")["locals"] as? [String: Any]) ?? [:]
        guard let raw = locals[photoId] as? [String: Any] else { return [:] }
        var out: [String: Double] = [:]
        for (k, v) in raw {
            if let num = v as? NSNumber { out[k] = num.doubleValue }
        }
        return out
    }

    func updateLocalGrade(photoId: String, key: String, value: Double, commit: Bool = false) {
        var copy = documentDict
        var tone = (copy["tone"] as? [String: Any]) ?? [:]
        var locals = (tone["locals"] as? [String: Any]) ?? [:]
        var entry = (locals[photoId] as? [String: Any]) ?? [:]
        if abs(value) < 0.001 { entry.removeValue(forKey: key) } else { entry[key] = value }
        if entry.isEmpty { locals.removeValue(forKey: photoId) } else { locals[photoId] = entry }
        tone["locals"] = locals
        copy["tone"] = tone
        documentDict = copy
        syncLiveToneJSON()
        scheduleLayoutAndRender(isInteractiveDrag: !commit)
    }

    func resetLocalGrade(photoId: String) {
        mutateDocument { doc in
            var tone = (doc["tone"] as? [String: Any]) ?? [:]
            var locals = (tone["locals"] as? [String: Any]) ?? [:]
            locals.removeValue(forKey: photoId)
            tone["locals"] = locals
            doc["tone"] = tone
        }
    }

    func swapSlots(idA: String, idB: String) {
        guard idA != idB else { return }
        mutateDocument { doc in
            var order = (doc["photoOrder"] as? [String]) ?? []
            if order.isEmpty { order = photos.map(\.id) }
            guard let ia = order.firstIndex(of: idA), let ib = order.firstIndex(of: idB) else { return }
            order.swapAt(ia, ib)
            doc["photoOrder"] = order
        }
        showToast("已交换照片位置")
    }

    func bringToFront(id: String) {
        let maxZ = placed.map(\.zIndex).max() ?? 0
        updatePhotoOverride(id: id, changes: ["zIndex": maxZ + 1])
    }

    func sendToBack(id: String) {
        let minZ = placed.map(\.zIndex).min() ?? 0
        updatePhotoOverride(id: id, changes: ["zIndex": minZ - 1])
    }

    // MARK: - Stickers CRUD

    var stickersArray: [[String: Any]] {
        (documentDict["stickers"] as? [[String: Any]]) ?? []
    }

    func addSticker(from template: StickerTemplateMetaModel) {
        let id = "stk_\(UUID().uuidString.prefix(8))"
        let lw = Double(previewLogicalSize.width)
        let lh = Double(previewLogicalSize.height)
        let w = lw * (template.widthRatio ?? 0.16)
        let h = lh * (template.heightRatio ?? 0.10)
        let z = (stickersArray.compactMap { ($0["zIndex"] as? NSNumber)?.intValue }.max() ?? 100) + 1
        let item: [String: Any] = [
            "id": id,
            "kind": template.kind,
            "variant": template.variant ?? template.id,
            "x": lw * 0.5 + Double.random(in: -lw * 0.08...lw * 0.08),
            "y": lh * 0.5 + Double.random(in: -lh * 0.08...lh * 0.08),
            "width": w,
            "height": h,
            "rotation": Double.random(in: -6...6),
            "zIndex": z,
            "title": template.title ?? template.label,
            "subtitle": template.subtitle ?? "",
            "body": template.body ?? "",
            "paperColor": template.paperColor ?? "#FCF9F2",
            "inkColor": template.inkColor ?? "#2B2825",
            "accentColor": template.accentColor ?? "#4A6274",
            "opacity": 1.0,
        ]
        mutateDocument { doc in
            var arr = (doc["stickers"] as? [[String: Any]]) ?? []
            arr.append(item)
            doc["stickers"] = arr
        }
        selectedStickerId = id
        selectedPhotoId = nil
        showToast("已添加贴纸：\(template.label)")
    }

    func updateSticker(id: String, changes: [String: Any], pushHistory: Bool = true, rerender: Bool = true) {
        mutateDocument(pushHistory: pushHistory, rerender: rerender, isInteractiveDrag: !pushHistory) { doc in
            var arr = (doc["stickers"] as? [[String: Any]]) ?? []
            guard let idx = arr.firstIndex(where: { ($0["id"] as? String) == id }) else { return }
            for (k, v) in changes { arr[idx][k] = v }
            doc["stickers"] = arr
        }
    }

    func deleteSticker(id: String) {
        mutateDocument { doc in
            var arr = (doc["stickers"] as? [[String: Any]]) ?? []
            arr.removeAll { ($0["id"] as? String) == id }
            doc["stickers"] = arr
        }
        if selectedStickerId == id { selectedStickerId = nil }
    }

    func duplicateSticker(id: String) {
        guard let orig = stickersArray.first(where: { ($0["id"] as? String) == id }) else { return }
        var copy = orig
        let newId = "stk_\(UUID().uuidString.prefix(8))"
        copy["id"] = newId
        copy["x"] = ((orig["x"] as? NSNumber)?.doubleValue ?? 0) + 60
        copy["y"] = ((orig["y"] as? NSNumber)?.doubleValue ?? 0) + 60
        copy["zIndex"] = (stickersArray.compactMap { ($0["zIndex"] as? NSNumber)?.intValue }.max() ?? 100) + 1
        mutateDocument { doc in
            var arr = (doc["stickers"] as? [[String: Any]]) ?? []
            arr.append(copy)
            doc["stickers"] = arr
        }
        selectedStickerId = newId
    }

    func bringStickerToFront(id: String) {
        let maxZ = (stickersArray.compactMap { ($0["zIndex"] as? NSNumber)?.intValue }.max() ?? 100) + 1
        updateSticker(id: id, changes: ["zIndex": maxZ])
    }

    // MARK: - Atlas / Poster / Export Bridge Queries (Non-blocking!)

    func atlasSectionKey() -> String {
        styleId == "gallery" ? "gallery" : "photowall"
    }

    func atlasDict() -> [String: Any] {
        (nestedDict(atlasSectionKey())["atlas"] as? [String: Any]) ?? [:]
    }

    func setAtlasValue(_ key: String, _ value: Any?) {
        mutateDocument { doc in
            let secKey = (doc["styleId"] as? String) == "gallery" ? "gallery" : "photowall"
            var sec = (doc[secKey] as? [String: Any]) ?? [:]
            var atlas = (sec["atlas"] as? [String: Any]) ?? [:]
            if let value { atlas[key] = value } else { atlas.removeValue(forKey: key) }
            sec["atlas"] = atlas
            doc[secKey] = sec
        }
        refreshAtlasProofAsync()
    }

    func atlasMapPick(normX: Double, normY: Double) -> GpsCoordModel? {
        guard let coreRuntime else { return nil }
        let lw = Double(previewLogicalSize.width)
        let lh = Double(previewLogicalSize.height)
        let atlasJSON = (try? JSONHelpers.stringify(atlasDict())) ?? "{}"
        return try? coreRuntime.atlasMapPick(
            photosJSON: cachedPhotosJSON,
            atlasJSON: atlasJSON,
            width: lw,
            height: lh,
            x: normX * lw,
            y: normY * lh
        )
    }

    func refreshAtlasProofAsync(outputWidth: Int = 720) {
        guard !isPreviewMode, let coreRuntime, boolValue(atlasSectionKey(), "showRoute") else { return }
        let atlasJSON = (try? JSONHelpers.stringify(atlasDict())) ?? "{}"
        let lw = Double(previewLogicalSize.width)
        let lh = Double(previewLogicalSize.height)
        let isWall = styleId != "gallery"
        let key = "\(styleId)|\(photos.count)|\(atlasJSON)|\(Int(lw))x\(Int(lh))"
        if key == lastAtlasProofKey && cachedAtlasProofImage != nil { return }
        let photosJSON = cachedPhotosJSON
        atlasProofTask?.cancel()
        atlasProofTask = Task { [weak self] in
            let img = await Self.renderAtlasProofOffMain(
                coreRuntime: coreRuntime,
                photosJSON: photosJSON,
                atlasJSON: atlasJSON,
                lw: lw,
                lh: lh,
                isWall: isWall,
                outputWidth: outputWidth
            )
            guard !Task.isCancelled else { return }
            await MainActor.run {
                guard let self else { return }
                self.lastAtlasProofKey = key
                self.cachedAtlasProofImage = img
            }
        }
    }

    @concurrent
    private static func renderAtlasProofOffMain(
        coreRuntime: CoreLogicRuntime,
        photosJSON: String,
        atlasJSON: String,
        lw: Double,
        lh: Double,
        isWall: Bool,
        outputWidth: Int
    ) async -> NSImage? {
        guard let marksStr = try? coreRuntime.atlasArtJSON(atlasJSON: atlasJSON, width: lw, height: lh, photosJSON: photosJSON, wall: isWall),
              let cg = YohakuEngineAPI.renderAtlasProof(marksJSON: Data(marksStr.utf8), logicalWidth: lw, logicalHeight: lh, outputWidth: outputWidth) else {
            return nil
        }
        return NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
    }

    func minPhotosForDigits(_ digits: String) -> Int {
        coreRuntime?.minPhotosForDigits(digits) ?? 0
    }

    func runMeasureJpeg(quality: Double) {
        guard let exportService, !photos.isEmpty else { return }
        isMeasuringJpeg = true
        let docSnapshot = (try? JSONHelpers.stringify(documentDict)) ?? documentJSON
        let photosSnapshot = photos
        let layoutSnapshot = LayoutResultRaw(
            placed: placed,
            placedJSON: placedJSON,
            decorationsJSON: decorationsJSON,
            logicalWidth: Double(previewLogicalSize.width),
            logicalHeight: Double(previewLogicalSize.height)
        )
        Task { [weak self] in
            guard let self else { return }
            do {
                let res = try await exportService.measureJpeg(
                    docJSON: docSnapshot,
                    photos: photosSnapshot,
                    layout: layoutSnapshot,
                    jpegQuality: quality
                )
                self.measureJpegResult = res
                self.isMeasuringJpeg = false
                self.showToast(String(format: "实测 HDR %.1f MB · SDR %.1f MB", res.hdr, res.sdr))
            } catch {
                self.isMeasuringJpeg = false
                self.showToast("试编码失败: \(error.localizedDescription)")
            }
        }
    }

    func availableSystemFontFamilies() -> [String] {
        NSFontManager.shared.availableFontFamilies.sorted()
    }

    // MARK: - Live Photo Playback

    func togglePlayLive(photoId: String) {
        if playingLiveIds.contains(photoId) {
            playingLiveIds.remove(photoId)
        } else {
            playingLiveIds.insert(photoId)
            if let asset = photos.first(where: { $0.id == photoId }) {
                ensurePreviewVideo(for: asset)
            }
        }
    }

    func toggleLivePreviewAll() {
        livePreviewAll.toggle()
        if livePreviewAll {
            let candidates = placed.filter { p in
                !p.hidden && (photos.first(where: { $0.id == p.photoId })?.isLive == true)
            }.prefix(16)
            for item in candidates {
                playingLiveIds.insert(item.photoId)
                if let asset = photos.first(where: { $0.id == item.photoId }) {
                    ensurePreviewVideo(for: asset)
                }
            }
            showToast("实况预览已开启（最多同时 16 路）")
        } else {
            playingLiveIds.removeAll()
            showToast("实况预览已暂停")
        }
    }

    func ensurePreviewVideo(for asset: PhotoAssetModel) {
        guard asset.isLive, liveVideoURLCache[asset.id] == nil, !inFlightLiveVideos.contains(asset.id), let libraryService else { return }
        inFlightLiveVideos.insert(asset.id)
        Task { [weak self] in
            defer { Task { @MainActor in self?.inFlightLiveVideos.remove(asset.id) } }
            if let url = try? await libraryService.previewVideoURL(for: asset) {
                await MainActor.run {
                    self?.liveVideoURLCache[asset.id] = url
                }
            }
        }
    }

    func toggleCleanPreview() {
        cleanPreview.toggle()
        showToast(cleanPreview ? "净览模式（按 P 退出）" : "已恢复界面与标识")
    }

    func requestFitCanvas() {
        viewport.fitTrigger += 1
    }

    func zoomTo100() {
        viewport.zoom = 1.0
        viewport.panOffset = .zero
    }

    func showToast(_ message: String) {
        toastMessage = message
        toastTask?.cancel()
        toastTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2.2))
            if !Task.isCancelled {
                self?.toastMessage = nil
            }
        }
    }

    // MARK: - Folder Loading & Scanning

    func pickAndLoadFolder() {
        let panel = NSOpenPanel()
        panel.title = "选择旅行照片文件夹"
        panel.prompt = "载入图库"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        ProjectStoreService.saveBookmark(for: url)
        loadFolder(url)
    }

    func loadDefaultSampleFolderIfAvailable() {
        let sample = URL(fileURLWithPath: "/Users/jie/Pictures/2026")
        if FileManager.default.fileExists(atPath: sample.path) {
            loadFolder(sample)
        } else {
            pickAndLoadFolder()
        }
    }

    func loadFolder(_ url: URL) {
        guard let libraryService else { return }
        if let prev = activeSecurityURL {
            prev.stopAccessingSecurityScopedResource()
            activeSecurityURL = nil
        }
        if url.startAccessingSecurityScopedResource() {
            activeSecurityURL = url
        }

        isScanning = true
        scanError = nil
        scanDone = 0
        scanTotal = 1
        scanProgressText = "正在扫描文件夹..."

        Task { [weak self] in
            guard let self else { return }
            do {
                let scanned = try await libraryService.scanFolder(url) { done, total, msg in
                    Task { @MainActor in
                        self.scanDone = done
                        self.scanTotal = max(1, total)
                        self.scanProgressText = msg
                    }
                }
                let (pJSON, pData) = await Self.encodePhotosOffMain(scanned)
                YohakuEngineAPI.clearPreviewImageCache()
                AsyncThumbCache.clearAll()
                NativeSwatchCache.clearAll()
                self.photos = scanned
                self.cachedPhotosJSON = pJSON
                self.cachedPhotosData = pData
                self.stats = LibraryStatsModel.compute(from: scanned)
                self.loadedFolderPath = url.path
                self.isScanning = false
                self.libraryPage = 0
                self.splitBuffers = nil
                self.viewportTile = nil
                self.mutateDocument(pushHistory: false) { $0["folderPath"] = url.path }
                self.viewport.fitTrigger += 1
                self.refreshCacheSize()
                self.showToast("已载入 \(scanned.count) 张照片（HDR \(self.stats.hdrCount) · 实况 \(self.stats.liveCount)）")
            } catch {
                self.isScanning = false
                self.scanError = error.localizedDescription
                self.showToast("扫描失败: \(error.localizedDescription)")
            }
        }
    }

    @concurrent
    private static func encodePhotosOffMain(_ photos: [PhotoAssetModel]) async -> (String, Data) {
        let data = (try? JSONEncoder().encode(photos)) ?? Data("[]".utf8)
        let str = String(decoding: data, as: UTF8.self)
        return (str, data)
    }

    // MARK: - Filtered & Sorted Library

    var availableMonths: [String] {
        var set = Set<String>()
        for p in photos {
            if let dt = p.dateTaken, dt.count >= 7 {
                let prefix = String(dt.prefix(7)).replacingOccurrences(of: ":", with: "-")
                set.insert(prefix)
            }
        }
        return set.sorted()
    }

    var filteredPhotos: [PhotoAssetModel] {
        let heroes = Set(heroIds)
        var list = photos.filter { p in
            switch libraryFilter {
            case "hdr": if !p.isHDR { return false }
            case "live": if !p.isLive { return false }
            case "hero": if !heroes.contains(p.id) { return false }
            case "landscape": if p.aspect < 1.0 { return false }
            case "portrait": if p.aspect >= 1.0 { return false }
            default: break
            }
            if cameraFilter != "all" && p.cameraModel != cameraFilter { return false }
            if monthFilter != "all" {
                let m = p.dateTaken.map { String($0.prefix(7)).replacingOccurrences(of: ":", with: "-") } ?? ""
                if m != monthFilter { return false }
            }
            return true
        }
        switch librarySort {
        case "hue": list.sort { $0.oklch.h < $1.oklch.h }
        case "name": list.sort { $0.fileName.localizedStandardCompare($1.fileName) == .orderedAscending }
        default: list.sort { ($0.timestampMs ?? 0) < ($1.timestampMs ?? 0) }
        }
        return list
    }

    func thumbnail320URL(for photoId: String) -> URL? {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return caches
            .appendingPathComponent("com.yohaku.studio", isDirectory: true)
            .appendingPathComponent("thumbs320", isDirectory: true)
            .appendingPathComponent("\(photoId).jpg")
    }

    func thumbnailURLAsync(for asset: PhotoAssetModel, maxEdge: Int, wantHDR: Bool) async -> URL? {
        try? await libraryService?.thumbnailURL(for: asset, maxEdge: maxEdge, wantHDR: wantHDR)
    }

    // MARK: - Single-Channel Zero-Readback GPU Preview Pipeline

    func recomputeLayoutAndRender() {
        scheduleLayoutAndRender(isInteractiveDrag: false)
    }

    func scheduleLayoutAndRender(isInteractiveDrag: Bool) {
        guard !isPreviewMode, let coreRuntime else { return }
        renderRevision += 1
        let rev = renderRevision
        renderTask?.cancel()

        let docDataSnapshot = (try? JSONSerialization.data(withJSONObject: documentDict)) ?? Data(documentJSON.utf8)
        let photosJSON = cachedPhotosJSON
        let photosData = cachedPhotosData
        let photosList = photos
        let activeHDR = effectiveHDR
        let useRealSources = previewQuality.usesRealSources
        let quality = previewQuality
        let drawableLong = Double(max(viewport.drawableSize.width, viewport.drawableSize.height))
        let needSplit = (rightTab == .tone)
        let librarySvc = libraryService
        let atlasSecKey = atlasSectionKey()
        let showAtlas = boolValue(atlasSecKey, "showRoute")

        isRenderingPreview = true

        renderTask = Task { [weak self] in
            let waitMs: UInt64 = isInteractiveDrag ? 16 : 35
            try? await Task.sleep(for: .milliseconds(waitMs))
            guard !Task.isCancelled else { return }

            // Only use 480px HDR thumbs in `.fast` mode; `.hd`/`.original` read real source files directly (ZERO blurry thumbs320!)
            var overrides: [String: String] = [:]
            if !useRealSources, let librarySvc {
                let rawMap = await librarySvc.existingPreviewPathMap(for: photosList, preferEdge: 480)
                // Only keep entries pointing to 480hdr cache; otherwise let cachedLoadCIImage decode sharp bucket from real file
                overrides = rawMap.filter { $0.value.contains("thumbs480hdr") }
            }
            guard !Task.isCancelled else { return }

            let targetMaxEdge: Double = {
                if isInteractiveDrag { return 1150.0 }
                switch quality {
                case .fast: return max(1800.0, drawableLong)
                case .hd: return max(2800.0, min(3800.0, drawableLong * 1.25))
                case .original: return max(3600.0, min(4400.0, drawableLong * 1.5))
                }
            }()

            do {
                let output = try await Self.computeAndRenderOffMain(
                    coreRuntime: coreRuntime,
                    docData: docDataSnapshot,
                    photosJSON: photosJSON,
                    photosData: photosData,
                    activeHDR: activeHDR,
                    targetMaxEdge: targetMaxEdge,
                    overrides: overrides,
                    includeSplit: needSplit && !isInteractiveDrag,
                    includeAtlas: showAtlas
                )
                guard !Task.isCancelled else { return }

                await MainActor.run {
                    guard let self, self.renderRevision == rev else { return }
                    self.documentJSON = output.docJSON
                    self.placed = output.placed
                    self.placedJSON = output.placedJSON
                    self.decorationsJSON = output.decorationsJSON
                    self.decorationsSummary = output.decorationsSummary
                    self.previewLogicalSize = output.logicalSize
                    self.exportDims = output.exportDims
                    self.cachedSlices = output.slices
                    if let pg = output.planGrades { self.cachedPlanGrades = pg }
                    if let ap = output.atlasPlaces { self.cachedAtlasPlaces = ap }
                    if let split = output.splitBuffers { self.splitBuffers = split }
                    if let img = output.previewImage {
                        self.previewImage = img
                        self.previewImageIsHDR = output.previewIsHDR
                        self.previewScaleUsed = output.previewScale
                    }
                    if !isInteractiveDrag {
                        self.viewportTile = nil
                    }
                    self.isRenderingPreview = false
                }
            } catch {
                await MainActor.run {
                    guard let self, self.renderRevision == rev else { return }
                    self.isRenderingPreview = false
                }
            }
        }
    }

    @concurrent
    private static func computeAndRenderOffMain(
        coreRuntime: CoreLogicRuntime,
        docData: Data,
        photosJSON: String,
        photosData: Data,
        activeHDR: Bool,
        targetMaxEdge: Double,
        overrides: [String: String],
        includeSplit: Bool,
        includeAtlas: Bool
    ) async throws -> BackgroundRenderOutput {
        let docDict = (try JSONSerialization.jsonObject(with: docData) as? [String: Any]) ?? [:]
        let photosObj = (try JSONSerialization.jsonObject(with: photosData) as? [[String: Any]]) ?? []
        let docJSON = String(decoding: docData, as: UTF8.self)
        let layout = try coreRuntime.generateLayout(photosJSON: photosJSON, docJSON: docJSON)
        let dims = try? coreRuntime.computeExportDimensions(docJSON: docJSON, placedJSON: layout.placedJSON)

        var slices: [SliceRectModel] = []
        if let dims {
            let sliceDict = (docDict["slice"] as? [String: Any]) ?? [:]
            let sliceJSON = (try? JSONHelpers.stringify(sliceDict)) ?? "{\"enabled\":false,\"rows\":1,\"cols\":1,\"rowCuts\":[],\"colCuts\":[],\"overlapPx\":0,\"showGuides\":false}"
            slices = (try? coreRuntime.computeSlices(width: dims.canvasWidthPx, height: dims.canvasHeightPx, sliceJSON: sliceJSON)) ?? []
        }

        let decorSummary: [DecorationSummaryModel] = {
            guard let data = layout.decorationsJSON.data(using: .utf8) else { return [] }
            return (try? JSONDecoder().decode([DecorationSummaryModel].self, from: data)) ?? []
        }()

        let toneJSON = (try? JSONHelpers.stringify((docDict["tone"] as? [String: Any]) ?? [:])) ?? "{}"
        let planGrades = try? coreRuntime.planGrades(toneJSON: toneJSON, photosJSON: photosJSON)

        var atlasPlaces: AtlasPlaceNamesResult?
        if includeAtlas {
            let secKey = (docDict["styleId"] as? String) == "gallery" ? "gallery" : "photowall"
            let atlasDict = ((docDict[secKey] as? [String: Any])?["atlas"] as? [String: Any]) ?? [:]
            let atlasJSON = (try? JSONHelpers.stringify(atlasDict)) ?? "{}"
            atlasPlaces = try? coreRuntime.atlasPlaceNames(photosJSON: photosJSON, atlasJSON: atlasJSON)
        }

        let longLogical = max(layout.logicalWidth, layout.logicalHeight)
        let scale = max(0.18, min(1.0, targetMaxEdge / max(1.0, longLogical)))
        let tileW = max(1, Int(round(layout.logicalWidth * scale)))
        let tileH = max(1, Int(round(layout.logicalHeight * scale)))

        let placedObj = try JSONSerialization.jsonObject(with: Data(layout.placedJSON.utf8))
        let decorObj = try JSONSerialization.jsonObject(with: Data(layout.decorationsJSON.utf8))
        var params: [String: Any] = [
            "request": [
                "document": docDict,
                "photos": photosObj,
                "placed": placedObj,
                "decorations": decorObj,
                "staticFormats": ["uhdr-jpeg"],
                "liveFormats": [],
                "jpegQuality": 0.92,
                "videoMaxEdgePx": 1080,
                "videoDurationSec": 3.0,
                "videoChoreography": "wave",
                "videoTransfer": "pq",
            ],
            "exportScale": scale,
            "tileRect": ["x": 0, "y": 0, "width": tileW, "height": tileH],
            "outputPath": "/tmp/yohaku_preview_unused.jpg",
            "format": "uhdr-jpeg",
            "useHDR": activeHDR,
        ]
        if !overrides.isEmpty { params["assetPathOverrides"] = overrides }
        let manifestJSON = try coreRuntime.buildSceneManifestJSON(paramsJSON: JSONHelpers.stringify(params))
        let manifestData = Data(manifestJSON.utf8)

        let previewImg = try YohakuEngineAPI.renderInteractivePreview(
            manifestJSON: manifestData,
            activeHDR: activeHDR,
            useImageCache: true
        )

        var buf: SplitPreviewBuffers?
        if includeSplit {
            let split = try YohakuEngineAPI.renderSplitPreviewLayers(
                manifestJSON: manifestData,
                activeHDR: activeHDR,
                useImageCache: true
            )
            buf = SplitPreviewBuffers(
                background: split.background,
                photosHDR: split.photosHDR,
                photosSDR: split.photosSDR,
                foreground: split.foreground,
                atmosphereShadow: split.atmosphereShadow,
                atmosphereLight: split.atmosphereLight,
                topChrome: split.topChrome,
                scale: scale
            )
        }

        return BackgroundRenderOutput(
            placed: layout.placed,
            placedJSON: layout.placedJSON,
            decorationsJSON: layout.decorationsJSON,
            decorationsSummary: decorSummary,
            logicalSize: CGSize(width: layout.logicalWidth, height: layout.logicalHeight),
            exportDims: dims,
            slices: slices,
            previewImage: previewImg,
            previewIsHDR: activeHDR,
            previewScale: scale,
            splitBuffers: buf,
            planGrades: planGrades,
            atlasPlaces: atlasPlaces,
            docJSON: docJSON
        )
    }

    func ensureSplitBuffersForTone() {
        guard !isPreviewMode, let coreRuntime, !photos.isEmpty, splitBuffers == nil else { return }
        splitRevision += 1
        let rev = splitRevision
        splitTask?.cancel()

        let docDataSnapshot = (try? JSONSerialization.data(withJSONObject: documentDict)) ?? Data(documentJSON.utf8)
        let photosData = cachedPhotosData
        let placedStr = placedJSON
        let decorStr = decorationsJSON
        let activeHDR = effectiveHDR
        let lw = Double(previewLogicalSize.width)
        let lh = Double(previewLogicalSize.height)
        let drawableLong = Double(max(viewport.drawableSize.width, viewport.drawableSize.height))
        let targetMaxEdge = max(2000.0, min(3000.0, drawableLong))
        let scale = max(0.18, min(1.0, targetMaxEdge / max(1.0, max(lw, lh))))
        let tileW = max(1, Int(round(lw * scale)))
        let tileH = max(1, Int(round(lh * scale)))

        splitTask = Task { [weak self] in
            let buf = await Self.renderSplitOnlyOffMain(
                coreRuntime: coreRuntime,
                docData: docDataSnapshot,
                photosData: photosData,
                placedJSON: placedStr,
                decorationsJSON: decorStr,
                activeHDR: activeHDR,
                scale: scale,
                tileW: tileW,
                tileH: tileH
            )
            guard !Task.isCancelled else { return }
            await MainActor.run {
                guard let self, self.splitRevision == rev else { return }
                self.splitBuffers = buf
            }
        }
    }

    @concurrent
    private static func renderSplitOnlyOffMain(
        coreRuntime: CoreLogicRuntime,
        docData: Data,
        photosData: Data,
        placedJSON: String,
        decorationsJSON: String,
        activeHDR: Bool,
        scale: Double,
        tileW: Int,
        tileH: Int
    ) async -> SplitPreviewBuffers? {
        guard let docDict = (try? JSONSerialization.jsonObject(with: docData) as? [String: Any]),
              let photosObj = (try? JSONSerialization.jsonObject(with: photosData) as? [[String: Any]]),
              let placedObj = try? JSONSerialization.jsonObject(with: Data(placedJSON.utf8)),
              let decorObj = try? JSONSerialization.jsonObject(with: Data(decorationsJSON.utf8)) else { return nil }
        let params: [String: Any] = [
            "request": [
                "document": docDict,
                "photos": photosObj,
                "placed": placedObj,
                "decorations": decorObj,
                "staticFormats": ["uhdr-jpeg"],
                "liveFormats": [],
                "jpegQuality": 0.9,
                "videoMaxEdgePx": 1080,
                "videoDurationSec": 3.0,
                "videoChoreography": "wave",
                "videoTransfer": "pq",
            ],
            "exportScale": scale,
            "tileRect": ["x": 0, "y": 0, "width": tileW, "height": tileH],
            "outputPath": "/tmp/yohaku_split_unused.jpg",
            "format": "uhdr-jpeg",
            "useHDR": activeHDR,
        ]
        guard let manifestJSON = try? coreRuntime.buildSceneManifestJSON(paramsJSON: (try? JSONHelpers.stringify(params)) ?? "{}"),
              let split = try? YohakuEngineAPI.renderSplitPreviewLayers(manifestJSON: Data(manifestJSON.utf8), activeHDR: activeHDR, useImageCache: true) else {
            return nil
        }
        return SplitPreviewBuffers(
            background: split.background,
            photosHDR: split.photosHDR,
            photosSDR: split.photosSDR,
            foreground: split.foreground,
            atmosphereShadow: split.atmosphereShadow,
            atmosphereLight: split.atmosphereLight,
            topChrome: split.topChrome,
            scale: scale
        )
    }

    /// Viewport-culled crisp Retina tile rendered straight from REAL full-resolution source photos into GPU MTLTexture.
    func requestViewportTile(logicalRect: CGRect, targetScale: Double) {
        guard !isPreviewMode, let coreRuntime, !photos.isEmpty else { return }
        let clampedRect = logicalRect.intersection(CGRect(origin: .zero, size: previewLogicalSize))
        guard clampedRect.width >= 20, clampedRect.height >= 20 else { return }
        let tileScale = max(previewScaleUsed, min(2.0, targetScale))
        if let existing = viewportTile,
           existing.isHDR == effectiveHDR,
           existing.logicalRect.contains(clampedRect.insetBy(dx: 8, dy: 8)),
           abs(existing.scale - tileScale) < 0.08 {
            return
        }

        tileRevision += 1
        let rev = tileRevision
        viewportTileTask?.cancel()

        let docDataSnapshot = (try? JSONSerialization.data(withJSONObject: documentDict)) ?? Data(documentJSON.utf8)
        let photosData = cachedPhotosData
        let placedStr = placedJSON
        let decorStr = decorationsJSON
        let activeHDR = effectiveHDR

        let tx = max(0, Int(floor(clampedRect.minX * tileScale)))
        let ty = max(0, Int(floor(clampedRect.minY * tileScale)))
        let tw = max(1, min(3200, Int(ceil(clampedRect.width * tileScale))))
        let th = max(1, min(3200, Int(ceil(clampedRect.height * tileScale))))
        let actualLogical = CGRect(
            x: Double(tx) / tileScale,
            y: Double(ty) / tileScale,
            width: Double(tw) / tileScale,
            height: Double(th) / tileScale
        )

        isRenderingTile = true
        viewportTileTask = Task { [weak self] in
            do {
                let img = try await Self.renderTileOffMain(
                    coreRuntime: coreRuntime,
                    docData: docDataSnapshot,
                    photosData: photosData,
                    placedJSON: placedStr,
                    decorationsJSON: decorStr,
                    activeHDR: activeHDR,
                    tileScale: tileScale,
                    tx: tx, ty: ty, tw: tw, th: th
                )
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    guard let self, self.tileRevision == rev else { return }
                    self.viewportTile = ViewportTileBuffer(
                        image: img,
                        logicalRect: actualLogical,
                        scale: tileScale,
                        isHDR: activeHDR
                    )
                    self.isRenderingTile = false
                }
            } catch {
                await MainActor.run {
                    guard let self, self.tileRevision == rev else { return }
                    self.isRenderingTile = false
                }
            }
        }
    }

    @concurrent
    private static func renderTileOffMain(
        coreRuntime: CoreLogicRuntime,
        docData: Data,
        photosData: Data,
        placedJSON: String,
        decorationsJSON: String,
        activeHDR: Bool,
        tileScale: Double,
        tx: Int, ty: Int, tw: Int, th: Int
    ) async throws -> CIImage {
        let docDict = (try JSONSerialization.jsonObject(with: docData) as? [String: Any]) ?? [:]
        let photosObj = (try JSONSerialization.jsonObject(with: photosData) as? [[String: Any]]) ?? []
        let placedObj = try JSONSerialization.jsonObject(with: Data(placedJSON.utf8))
        let decorObj = try JSONSerialization.jsonObject(with: Data(decorationsJSON.utf8))
        let params: [String: Any] = [
            "request": [
                "document": docDict,
                "photos": photosObj,
                "placed": placedObj,
                "decorations": decorObj,
                "staticFormats": ["uhdr-jpeg"],
                "liveFormats": [],
                "jpegQuality": 0.92,
                "videoMaxEdgePx": 1080,
                "videoDurationSec": 3.0,
                "videoChoreography": "wave",
                "videoTransfer": "pq",
            ],
            "exportScale": tileScale,
            "tileRect": ["x": tx, "y": ty, "width": tw, "height": th],
            "outputPath": "/tmp/yohaku_tile_unused.jpg",
            "format": "uhdr-jpeg",
            "useHDR": activeHDR,
        ]
        let manifestJSON = try coreRuntime.buildSceneManifestJSON(paramsJSON: JSONHelpers.stringify(params))
        return try YohakuEngineAPI.renderInteractivePreview(
            manifestJSON: Data(manifestJSON.utf8),
            activeHDR: activeHDR,
            useImageCache: true
        )
    }

    // MARK: - Project Save / Load

    func saveCurrentProject() {
        do {
            let json = (try? JSONHelpers.stringify(documentDict)) ?? documentJSON
            let url = try projectStore.saveProject(name: docName, docJSON: json)
            refreshSavedProjects()
            showToast("已保存工程：\(url.lastPathComponent)")
        } catch {
            showToast("保存失败: \(error.localizedDescription)")
        }
    }

    func openProjectFilePanel() {
        let panel = NSOpenPanel()
        panel.title = "打开余白工程"
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        loadProject(from: url)
    }

    func loadProject(from url: URL) {
        do {
            let json = try projectStore.loadProject(from: url)
            applyRawDocument(json, pushHistory: true, rerender: true)
            let folder = (documentDict["folderPath"] as? String) ?? ""
            if !folder.isEmpty && folder != loadedFolderPath && FileManager.default.fileExists(atPath: folder) {
                loadFolder(URL(fileURLWithPath: folder))
            } else {
                showToast("已打开工程：\(url.lastPathComponent)")
            }
        } catch {
            showToast("打开工程失败: \(error.localizedDescription)")
        }
    }

    func refreshSavedProjects() {
        savedProjects = projectStore.listProjects()
    }

    func deleteSavedProject(_ project: SavedProjectSummary) {
        do {
            try projectStore.deleteProject(fileName: project.fileName)
            refreshSavedProjects()
            showToast("已删除工程")
        } catch {
            showToast("删除失败: \(error.localizedDescription)")
        }
    }

    func handleIncomingURL(_ url: URL) {
        var isDir: ObjCBool = false
        if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue {
            loadFolder(url)
        } else if url.pathExtension.lowercased() == "json" || url.path.lowercased().hasSuffix(".yohaku") {
            loadProject(from: url)
        }
    }

    // MARK: - Export

    func startExport(options: ExportOptionsModel) {
        guard let exportService, !photos.isEmpty else {
            showToast("请先载入照片后再导出")
            return
        }
        isExporting = true
        exportProgress = ExportProgressModel(
            status: .queued,
            stage: "准备导出",
            percent: 0,
            currentSlice: 0,
            totalSlices: 1,
            message: "正在构建渲染清单..."
        )

        var resolvedOptions = options
        resolvedOptions.outputRootURL = exportRootURL
        let docSnapshot = (try? JSONHelpers.stringify(documentDict)) ?? documentJSON
        let photosSnapshot = photos
        let layoutSnapshot = LayoutResultRaw(
            placed: placed,
            placedJSON: placedJSON,
            decorationsJSON: decorationsJSON,
            logicalWidth: Double(previewLogicalSize.width),
            logicalHeight: Double(previewLogicalSize.height)
        )

        Task { [weak self] in
            guard let self else { return }
            do {
                _ = try await exportService.runExport(
                    docJSON: docSnapshot,
                    photos: photosSnapshot,
                    layout: layoutSnapshot,
                    options: resolvedOptions
                ) { progress in
                    Task { @MainActor in
                        self.exportProgress = progress
                    }
                }
                self.isExporting = false
                self.showToast("导出完成")
            } catch {
                self.isExporting = false
                self.exportProgress = ExportProgressModel(
                    status: .error,
                    stage: "导出失败",
                    percent: 0,
                    currentSlice: 0,
                    totalSlices: 1,
                    message: error.localizedDescription,
                    error: error.localizedDescription
                )
                self.showToast("导出失败: \(error.localizedDescription)")
            }
        }
    }

    func revealInFinder(path: String) {
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
    }

    func importLivePhotoToPhotos(livpPath: String) {
        Task { [weak self] in
            do {
                try await YohakuEngineAPI.importLivePhotoToPhotos(livpPath: livpPath)
                self?.showToast("已导入 macOS 照片图库")
            } catch {
                self?.showToast("导入照片图库失败: \(error.localizedDescription)")
            }
        }
    }

    func pickExportDirectory() {
        let panel = NSOpenPanel()
        panel.title = "选择默认导出目录"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        exportRootURL = url
    }

    func refreshCacheSize() {
        guard let libraryService else { return }
        Task { [weak self] in
            let bytes = await libraryService.cacheSizeBytes()
            await MainActor.run {
                self?.cacheSizeBytes = bytes
            }
        }
    }

    func clearCache() {
        guard let libraryService else { return }
        Task { [weak self] in
            try? await libraryService.clearCache()
            YohakuEngineAPI.clearPreviewImageCache()
            AsyncThumbCache.clearAll()
            NativeSwatchCache.clearAll()
            await MainActor.run {
                self?.cacheSizeBytes = 0
                self?.showToast("已清理本地缩略图与校样缓存")
            }
        }
    }
}

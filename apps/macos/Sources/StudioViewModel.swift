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
        case .styles: return "样式"
        case .library: return "图库"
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
        case .material: return "材质"
        case .tone: return "调色"
        case .slice: return "切分"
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
    var preferredEdge: Int {
        switch self {
        case .fast: return 480
        case .hd: return 1280
        case .original: return 1280
        }
    }
}

@Observable
final class StudioViewModel {
    // MARK: - Core Services
    private var coreRuntime: CoreLogicRuntime?
    private var libraryService: PhotoLibraryService?
    private var exportService: ExportService?
    private let projectStore = ProjectStoreService()
    private var hotReloadWatcher: SharedCoreFileWatcher?
    private var renderTask: Task<Void, Never>?
    private var toastTask: Task<Void, Never>?
    private var renderRevision: Int = 0
    private var isPreviewMode: Bool = false
    private var activeSecurityURL: URL?

    // MARK: - Library & Scan State
    var photos: [PhotoAssetModel] = []
    var stats: LibraryStatsModel = .init()
    var isScanning: Bool = false
    var scanProgressText: String = ""
    var scanDone: Int = 0
    var scanTotal: Int = 0
    var scanError: String?
    var loadedFolderPath: String = ""

    // MARK: - Document & Layout State (Lossless JSON round-trip!)
    var documentJSON: String = "{}"
    var documentDict: [String: Any] = [:]
    var catalog: CatalogMetadata = .init()
    var placed: [PlacedPhotoModel] = []
    var placedJSON: String = "[]"
    var decorationsJSON: String = "[]"
    var exportDims: ExportDimensionsModel?
    var pastDocs: [String] = []
    var futureDocs: [String] = []

    // MARK: - Rendered Metal Preview Buffers
    var previewHDRImage: CIImage?
    var previewSDRImage: CIImage?
    var previewLogicalSize: CGSize = CGSize(width: 2400, height: 1800)
    var isRenderingPreview: Bool = false
    var previewScaleUsed: Double = 0.5

    // MARK: - UI & Interaction State
    var leftTab: StudioLeftTab = .styles
    var rightTab: StudioRightTab = .layout
    var leftOpen: Bool = true
    var rightOpen: Bool = true
    var interactionMode: StudioInteractionMode = .pan
    var cleanPreview: Bool = false
    var previewQuality: StudioPreviewQuality = .fast
    var trueHdrPreview: Bool = true
    var hdrPassthrough: Bool = false
    var selectedPhotoId: String?
    var showExportSheet: Bool = false
    var toastMessage: String?
    var savedProjects: [SavedProjectSummary] = []
    var coreHotReloadActive: Bool = false
    var lastHotReloadDate: Date?
    var engineBootError: String?

    // MARK: - Viewport Transform State
    var zoom: CGFloat = 1.0
    var panOffset: CGSize = .zero
    var fitTrigger: Int = 0

    // MARK: - Export State
    var exportRootURL: URL = ExportService.defaultExportsDirectory
    var exportProgress: ExportProgressModel?
    var isExporting: Bool = false

    // MARK: - Library Filter
    var libraryFilter: String = "all" // all | hdr | live
    var cameraFilter: String = "all"

    // MARK: - Cache Info
    var cacheSizeBytes: Int64 = 0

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
            self.recomputeLayoutAndRender()
            self.showToast("已热重载共享核心算法 (JSC)")
        } catch {
            self.showToast("共享核心热重载失败: \(error.localizedDescription)")
        }
    }

    private static func detectWorkspaceRoots() -> [URL] {
        var roots: [URL] = []
        // Compile-time source path -> apps/macos/Sources/StudioViewModel.swift -> 3 levels up
        let projectRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // Sources
            .deletingLastPathComponent() // macos
            .deletingLastPathComponent() // apps
            .deletingLastPathComponent() // Photo Wall
        roots.append(projectRoot)
        roots.append(URL(fileURLWithPath: FileManager.default.currentDirectoryPath))
        return roots
    }

    // MARK: - Document Helpers (Lossless JSON Dictionary Access)

    var docName: String { (documentDict["name"] as? String) ?? "未命名作品" }
    var styleId: String { (documentDict["styleId"] as? String) ?? "photowall" }
    var arrangement: String { (documentDict["arrangement"] as? String) ?? "seasonColorHybrid" }
    var seed: Int { (documentDict["seed"] as? NSNumber)?.intValue ?? 2026 }
    var materialRenderMode: String { (documentDict["materialRenderMode"] as? String) ?? "classic2d" }

    func nestedDict(_ key: String) -> [String: Any] {
        (documentDict[key] as? [String: Any]) ?? [:]
    }

    func stringValue(_ section: String, _ key: String, default fallback: String = "") -> String {
        (nestedDict(section)[key] as? String) ?? fallback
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

    func mutateDocument(pushHistory: Bool = true, rerender: Bool = true, _ transform: (inout [String: Any]) -> Void) {
        let previous = documentJSON
        var copy = documentDict
        transform(&copy)
        guard let nextJSON = try? JSONHelpers.stringify(copy) else { return }
        if pushHistory && !previous.isEmpty && previous != "{}" && previous != nextJSON {
            pastDocs.append(previous)
            if pastDocs.count > 40 { pastDocs.removeFirst() }
            futureDocs.removeAll()
        }
        documentDict = copy
        documentJSON = nextJSON
        if rerender {
            recomputeLayoutAndRender()
        }
    }

    func setNestedValue(_ section: String, _ key: String, _ value: Any, pushHistory: Bool = true) {
        mutateDocument(pushHistory: pushHistory) { doc in
            var sec = (doc[section] as? [String: Any]) ?? [:]
            sec[key] = value
            doc[section] = sec
        }
    }

    func togglePoolItem(_ section: String, _ key: String, item: String) {
        mutateDocument { doc in
            var sec = (doc[section] as? [String: Any]) ?? [:]
            var arr = (sec[key] as? [String]) ?? []
            if let idx = arr.firstIndex(of: item) {
                if arr.count > 1 { arr.remove(at: idx) }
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
        if rerender {
            recomputeLayoutAndRender()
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
    }

    func setArrangement(_ mode: String) {
        mutateDocument { $0["arrangement"] = mode }
    }

    func shuffleSeed() {
        mutateDocument { $0["seed"] = Int.random(in: 1...999_999) }
        showToast("已随机重排")
    }

    func setRatioPreset(id: String, w: Double, h: Double) {
        mutateDocument { doc in
            var canvas = (doc["canvas"] as? [String: Any]) ?? [:]
            canvas["ratioPreset"] = id
            canvas["aspectWidth"] = w
            canvas["aspectHeight"] = h
            doc["canvas"] = canvas
        }
        fitTrigger += 1
    }

    func setSliceGrid(rows: Int, cols: Int) {
        let r = max(1, min(6, rows))
        let c = max(1, min(6, cols))
        let rCuts = (1..<r).map { Double($0) / Double(r) }
        let cCuts = (1..<c).map { Double($0) / Double(c) }
        mutateDocument { doc in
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

    func toggleHero(photoId: String) {
        mutateDocument { doc in
            var arr = (doc["heroIds"] as? [String]) ?? []
            if let idx = arr.firstIndex(of: photoId) {
                arr.remove(at: idx)
            } else {
                arr.append(photoId)
            }
            doc["heroIds"] = arr
        }
    }

    func toggleHidden(photoId: String) {
        mutateDocument { doc in
            var arr = (doc["hiddenIds"] as? [String]) ?? []
            if let idx = arr.firstIndex(of: photoId) {
                arr.remove(at: idx)
            } else {
                arr.append(photoId)
            }
            doc["hiddenIds"] = arr
        }
    }

    func toggleCleanPreview() {
        cleanPreview.toggle()
        showToast(cleanPreview ? "净览模式（按 P 退出）" : "已恢复界面与标识")
    }

    func requestFitCanvas() {
        fitTrigger += 1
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
                self.photos = scanned
                self.stats = LibraryStatsModel.compute(from: scanned)
                self.loadedFolderPath = url.path
                self.isScanning = false
                self.mutateDocument(pushHistory: false) { $0["folderPath"] = url.path }
                self.fitTrigger += 1
                self.refreshCacheSize()
                self.showToast("已载入 \(scanned.count) 张照片（HDR \(self.stats.hdrCount) · 实况 \(self.stats.liveCount)）")

                // Background prewarm 480px HDR Gain Map thumbnails for snappy EDR preview
                let hdrItems = scanned.filter(\.isHDR)
                if !hdrItems.isEmpty {
                    Task {
                        let count = await libraryService.ensureHDRThumbnails(for: hdrItems, maxEdge: 480)
                        await MainActor.run {
                            if count > 0 {
                                self.recomputeLayoutAndRender()
                                self.refreshCacheSize()
                            }
                        }
                    }
                }
            } catch {
                self.isScanning = false
                self.scanError = error.localizedDescription
                self.showToast("扫描失败: \(error.localizedDescription)")
            }
        }
    }

    // MARK: - Filtered Library

    var filteredPhotos: [PhotoAssetModel] {
        photos.filter { p in
            if libraryFilter == "hdr" && !p.isHDR { return false }
            if libraryFilter == "live" && !p.isLive { return false }
            if cameraFilter != "all" && p.cameraModel != cameraFilter { return false }
            return true
        }
    }

    func thumbnail320URL(for photoId: String) -> URL? {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let url = caches
            .appendingPathComponent("com.yohaku.studio", isDirectory: true)
            .appendingPathComponent("thumbs320", isDirectory: true)
            .appendingPathComponent("\(photoId).jpg")
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    // MARK: - Layout + Metal HDR Preview Pipeline

    func recomputeLayoutAndRender() {
        guard !isPreviewMode, let coreRuntime else { return }
        do {
            let layout = try coreRuntime.generateLayout(photos: photos, docJSON: documentJSON)
            self.placed = layout.placed
            self.placedJSON = layout.placedJSON
            self.decorationsJSON = layout.decorationsJSON
            self.previewLogicalSize = CGSize(width: layout.logicalWidth, height: layout.logicalHeight)
            self.exportDims = try? coreRuntime.computeExportDimensions(docJSON: documentJSON, placedJSON: layout.placedJSON)
            scheduleMetalPreviewRender(layout: layout)
        } catch {
            showToast("布局计算失败: \(error.localizedDescription)")
        }
    }

    private func scheduleMetalPreviewRender(layout: LayoutResultRaw) {
        guard let coreRuntime, let libraryService else { return }
        renderRevision += 1
        let rev = renderRevision
        renderTask?.cancel()

        let docDictSnapshot = documentDict
        let photosSnapshot = photos
        let hdrEnabled = trueHdrPreview && !hdrPassthrough
        let preferEdge = previewQuality.preferredEdge
        let longLogical = max(layout.logicalWidth, layout.logicalHeight)
        let targetMaxEdge: Double = (previewQuality == .fast) ? 1400.0 : 2000.0
        let scale = max(0.15, min(1.0, targetMaxEdge / max(1.0, longLogical)))
        let tileW = max(1, Int(round(layout.logicalWidth * scale)))
        let tileH = max(1, Int(round(layout.logicalHeight * scale)))

        isRenderingPreview = true

        renderTask = Task { [weak self] in
            // Light debounce so dragging sliders feels silky without stalling GPU
            try? await Task.sleep(for: .milliseconds(90))
            guard !Task.isCancelled else { return }

            let overrides = await libraryService.existingPreviewPathMap(for: photosSnapshot, preferEdge: preferEdge)
            guard !Task.isCancelled else { return }

            do {
                let photosData = try JSONEncoder().encode(photosSnapshot)
                let photosObj = try JSONSerialization.jsonObject(with: photosData)
                let placedObj = try JSONSerialization.jsonObject(with: Data(layout.placedJSON.utf8))
                let decorObj = try JSONSerialization.jsonObject(with: Data(layout.decorationsJSON.utf8))

                let params: [String: Any] = [
                    "request": [
                        "document": docDictSnapshot,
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
                    "outputPath": "/tmp/yohaku_preview_unused.jpg",
                    "format": "uhdr-jpeg",
                    "useHDR": hdrEnabled,
                    "assetPathOverrides": overrides,
                ]
                let manifestJSON = try coreRuntime.buildSceneManifestJSON(paramsJSON: JSONHelpers.stringify(params))
                let manifestData = Data(manifestJSON.utf8)

                let rendered = try await Self.renderOnBackgroundPool(manifestData: manifestData)
                guard !Task.isCancelled else { return }

                await MainActor.run {
                    guard let self, self.renderRevision == rev else { return }
                    self.previewHDRImage = rendered.hdr
                    self.previewSDRImage = rendered.sdr
                    self.previewScaleUsed = scale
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
    private static func renderOnBackgroundPool(manifestData: Data) async throws -> (hdr: CIImage, sdr: CIImage) {
        let layers = try YohakuEngineAPI.renderPreviewLayers(manifestJSON: manifestData)
        // Materialize into compact textures off main actor so interactive MTKView pan/zoom runs at 120Hz!
        let ctx = YohakuEngineAPI.sharedCIContext
        let bounds = layers.sdr.extent
        let sdrOut: CIImage
        let hdrOut: CIImage
        if let sCG = ctx.createCGImage(layers.sdr, from: bounds, format: .RGBA8, colorSpace: YohakuEngineAPI.displayP3) {
            sdrOut = CIImage(cgImage: sCG)
        } else {
            sdrOut = layers.sdr
        }
        if let hCG = ctx.createCGImage(layers.hdr, from: bounds, format: .RGBAh, colorSpace: YohakuEngineAPI.extendedLinearDisplayP3) {
            hdrOut = CIImage(cgImage: hCG)
        } else {
            hdrOut = layers.hdr
        }
        return (hdrOut, sdrOut)
    }

    // MARK: - Project Save / Load

    func saveCurrentProject() {
        do {
            let url = try projectStore.saveProject(name: docName, docJSON: documentJSON)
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
        guard let exportService, let coreRuntime, !photos.isEmpty else {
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
        let docSnapshot = documentJSON
        let photosSnapshot = photos
        let layoutSnapshot = LayoutResultRaw(
            placed: placed,
            placedJSON: placedJSON,
            decorationsJSON: decorationsJSON,
            logicalWidth: Double(previewLogicalSize.width),
            logicalHeight: Double(previewLogicalSize.height)
        )
        _ = coreRuntime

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
        let url = URL(fileURLWithPath: path)
        NSWorkspace.shared.activateFileViewerSelecting([url])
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
            await MainActor.run {
                self?.cacheSizeBytes = 0
                self?.showToast("已清理本地缩略图与校样缓存")
            }
        }
    }
}

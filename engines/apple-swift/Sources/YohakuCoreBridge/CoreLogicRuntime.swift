import Foundation
import JavaScriptCore

/// In-process JavaScriptCore host executing the single-source `dist/shared/yohaku-core-logic.js` bundle.
/// All calls are serialized behind `lock` so the runtime is safe to share across background tasks.
public final class CoreLogicRuntime: @unchecked Sendable {
    private let lock = NSLock()
    private let atlasStore: AtlasBinaryStore?
    private var context: JSContext
    private var coreObject: JSValue
    private var loadedURL: URL?

    public init(bundleURL: URL, atlasStore: AtlasBinaryStore? = nil) throws {
        self.atlasStore = atlasStore
        self.loadedURL = bundleURL
        let (ctx, core) = try Self.makeContext(bundleURL: bundleURL, atlasStore: atlasStore)
        self.context = ctx
        self.coreObject = core
    }

    /// Discovers `yohaku-core-logic.js` and atlas binary tiles from the app bundle or dev workspace.
    public static func discover(
        bundle: Bundle = .main,
        fallbackWorkspaceRoots: [URL] = []
    ) throws -> CoreLogicRuntime {
        let atlas = AtlasBinaryStore.discover(bundle: bundle, fallbackDirs: fallbackWorkspaceRoots)
        if let resURL = bundle.url(forResource: "yohaku-core-logic", withExtension: "js") {
            return try CoreLogicRuntime(bundleURL: resURL, atlasStore: atlas)
        }
        for root in fallbackWorkspaceRoots {
            let candidates = [
                root.appendingPathComponent("dist/shared/yohaku-core-logic.js"),
                root.appendingPathComponent("yohaku-core-logic.js"),
            ]
            for url in candidates where FileManager.default.fileExists(atPath: url.path) {
                return try CoreLogicRuntime(bundleURL: url, atlasStore: atlas)
            }
        }
        throw CoreBridgeError.bundleNotFound("yohaku-core-logic.js")
    }

    public var bundleURL: URL? {
        lock.lock()
        defer { lock.unlock() }
        return loadedURL
    }

    /// Hot-reloads the JS core bundle without restarting the SwiftUI app (used in Debug mode).
    public func reload(from url: URL) throws {
        let (ctx, core) = try Self.makeContext(bundleURL: url, atlasStore: atlasStore)
        lock.lock()
        self.context = ctx
        self.coreObject = core
        self.loadedURL = url
        lock.unlock()
    }

    private static func makeContext(
        bundleURL: URL,
        atlasStore: AtlasBinaryStore?
    ) throws -> (JSContext, JSValue) {
        let source = try String(contentsOf: bundleURL, encoding: .utf8)
        guard let ctx = JSContext() else {
            throw CoreBridgeError.jsEvaluationFailed("Failed to initialize JSContext")
        }

        var lastError: String?
        ctx.exceptionHandler = { _, exc in
            lastError = exc?.toString() ?? "Unknown JS exception"
        }

        if let store = atlasStore {
            let tileReader: @convention(block) (String) -> String? = { key in
                store.readDecompressedTileJSON(for: key)
            }
            ctx.setObject(tileReader, forKeyedSubscript: "__yohakuReadAtlasTile" as NSString)
        }

        ctx.evaluateScript(source, withSourceURL: bundleURL)
        if let err = lastError {
            throw CoreBridgeError.jsEvaluationFailed(err)
        }

        guard let core = ctx.objectForKeyedSubscript("YohakuCore"), !core.isUndefined else {
            throw CoreBridgeError.jsEvaluationFailed("globalThis.YohakuCore missing after loading bundle")
        }

        if atlasStore != nil {
            core.invokeMethod("enableNativeAtlasTileBridge", withArguments: [])
            if let err = lastError {
                throw CoreBridgeError.jsEvaluationFailed("enableNativeAtlasTileBridge: \(err)")
            }
        }
        return (ctx, core)
    }

    private func invokeString(_ method: String, args: [Any]) throws -> String {
        lock.lock()
        defer { lock.unlock() }
        context.exception = nil
        guard let value = coreObject.invokeMethod(method, withArguments: args) else {
            throw CoreBridgeError.jsEvaluationFailed("\(method) returned nil")
        }
        if let exc = context.exception {
            context.exception = nil
            throw CoreBridgeError.jsEvaluationFailed("\(method): \(exc.toString() ?? "error")")
        }
        if value.isUndefined || value.isNull {
            throw CoreBridgeError.jsEvaluationFailed("\(method) returned undefined/null")
        }
        return value.toString()
    }

    // MARK: - Typed Bridge Methods

    public func createDefaultDocumentJSON(folderPath: String = "") throws -> String {
        try invokeString("createDefaultDocumentJSON", args: [folderPath])
    }

    public func loadCatalogMetadata() throws -> CatalogMetadata {
        let json = try invokeString("getCatalogMetadataJSON", args: [])
        return try JSONDecoder().decode(CatalogMetadata.self, from: Data(json.utf8))
    }

    public func computeCanvasLogicalSize(aspectWidth: Double, aspectHeight: Double) throws -> LogicalCanvasSize {
        let json = try invokeString("computeCanvasLogicalSizeJSON", args: [aspectWidth, aspectHeight])
        return try JSONDecoder().decode(LogicalCanvasSize.self, from: Data(json.utf8))
    }

    public func generateLayout(photos: [PhotoAssetModel], docJSON: String) throws -> LayoutResultRaw {
        let photosData = try JSONEncoder().encode(photos)
        let photosJSON = String(decoding: photosData, as: UTF8.self)
        return try generateLayout(photosJSON: photosJSON, docJSON: docJSON)
    }

    public func generateLayout(photosJSON: String, docJSON: String) throws -> LayoutResultRaw {
        let rawJSON = try invokeString("generateLayoutJSON", args: [photosJSON, docJSON])
        let dict = try JSONHelpers.parseDictionary(rawJSON)
        let placedObj = dict["placed"] ?? []
        let decorObj = dict["decorations"] ?? []
        let placedData = try JSONSerialization.data(withJSONObject: placedObj)
        let placed = try JSONDecoder().decode([PlacedPhotoModel].self, from: placedData)
        let placedJSON = String(decoding: placedData, as: UTF8.self)
        let decorationsJSON = try JSONHelpers.stringify(decorObj)

        let docDict = try JSONHelpers.parseDictionary(docJSON)
        let canvasDict = docDict["canvas"] as? [String: Any]
        let aw = (canvasDict?["aspectWidth"] as? NSNumber)?.doubleValue ?? 4
        let ah = (canvasDict?["aspectHeight"] as? NSNumber)?.doubleValue ?? 3
        let logical = try computeCanvasLogicalSize(aspectWidth: aw, aspectHeight: ah)

        return LayoutResultRaw(
            placed: placed,
            placedJSON: placedJSON,
            decorationsJSON: decorationsJSON,
            logicalWidth: logical.logicalWidth,
            logicalHeight: logical.logicalHeight
        )
    }

    public func computeExportDimensions(docJSON: String, placedJSON: String) throws -> ExportDimensionsModel {
        let json = try invokeString("computeExportDimensionsJSON", args: [docJSON, placedJSON])
        return try JSONDecoder().decode(ExportDimensionsModel.self, from: Data(json.utf8))
    }

    public func computeSlices(width: Int, height: Int, sliceJSON: String) throws -> [SliceRectModel] {
        let json = try invokeString("computeSlicesJSON", args: [width, height, sliceJSON])
        return try JSONDecoder().decode([SliceRectModel].self, from: Data(json.utf8))
    }

    public func buildSceneManifestJSON(paramsJSON: String) throws -> String {
        try invokeString("buildSceneManifestJSON", args: [paramsJSON])
    }

    public func buildLiveManifestJSON(paramsJSON: String) throws -> String {
        try invokeString("buildLiveManifestJSON", args: [paramsJSON])
    }

    public func videoDimensions(width: Int, height: Int, maxEdge: Int) throws -> (vidW: Int, vidH: Int) {
        let json = try invokeString("videoDimensionsJSON", args: [width, height, maxEdge])
        let dict = try JSONHelpers.parseDictionary(json)
        let w = (dict["vidW"] as? NSNumber)?.intValue ?? width
        let h = (dict["vidH"] as? NSNumber)?.intValue ?? height
        return (w, h)
    }

    public func applyMoodboardPreset(presetId: String, docJSON: String) throws -> String {
        try invokeString("applyMoodboardPresetJSON", args: [presetId, docJSON])
    }

    public func retainCropsJSON(docJSON: String) throws -> String {
        try invokeString("retainCropsJSON", args: [docJSON])
    }

    public func planGrades(toneJSON: String, photos: [PhotoAssetModel]) throws -> PlanGradesSummary {
        let photosJSON = String(decoding: try JSONEncoder().encode(photos), as: UTF8.self)
        return try planGrades(toneJSON: toneJSON, photosJSON: photosJSON)
    }

    public func planGrades(toneJSON: String, photosJSON: String) throws -> PlanGradesSummary {
        let json = try invokeString("planGradesJSON", args: [toneJSON, photosJSON])
        return try JSONDecoder().decode(PlanGradesSummary.self, from: Data(json.utf8))
    }

    public func atlasArtJSON(atlasJSON: String, width: Double, height: Double, photos: [PhotoAssetModel], wall: Bool) throws -> String {
        let photosJSON = String(decoding: try JSONEncoder().encode(photos), as: UTF8.self)
        return try atlasArtJSON(atlasJSON: atlasJSON, width: width, height: height, photosJSON: photosJSON, wall: wall)
    }

    public func atlasArtJSON(atlasJSON: String, width: Double, height: Double, photosJSON: String, wall: Bool) throws -> String {
        return try invokeString("atlasArtJSON", args: [atlasJSON, width, height, photosJSON, wall])
    }

    public func atlasMapPick(photos: [PhotoAssetModel], atlasJSON: String, width: Double, height: Double, x: Double, y: Double) throws -> GpsCoordModel? {
        let photosJSON = String(decoding: try JSONEncoder().encode(photos), as: UTF8.self)
        return try atlasMapPick(photosJSON: photosJSON, atlasJSON: atlasJSON, width: width, height: height, x: x, y: y)
    }

    public func atlasMapPick(photosJSON: String, atlasJSON: String, width: Double, height: Double, x: Double, y: Double) throws -> GpsCoordModel? {
        let json = try invokeString("atlasMapPickJSON", args: [photosJSON, atlasJSON, width, height, x, y])
        if json == "null" { return nil }
        return try JSONDecoder().decode(GpsCoordModel.self, from: Data(json.utf8))
    }

    public func atlasPlaceNames(photos: [PhotoAssetModel], atlasJSON: String) throws -> AtlasPlaceNamesResult {
        let photosJSON = String(decoding: try JSONEncoder().encode(photos), as: UTF8.self)
        return try atlasPlaceNames(photosJSON: photosJSON, atlasJSON: atlasJSON)
    }

    public func atlasPlaceNames(photosJSON: String, atlasJSON: String) throws -> AtlasPlaceNamesResult {
        let json = try invokeString("atlasPlaceNamesJSON", args: [photosJSON, atlasJSON])
        return try JSONDecoder().decode(AtlasPlaceNamesResult.self, from: Data(json.utf8))
    }

    public func exportSizes(slices: [SliceRectModel], settingsJSON: String) throws -> [ExportSizeEstimateModel] {
        let slicesJSON = String(decoding: try JSONEncoder().encode(slices), as: UTF8.self)
        let json = try invokeString("exportSizesJSON", args: [slicesJSON, settingsJSON])
        return try JSONDecoder().decode([ExportSizeEstimateModel].self, from: Data(json.utf8))
    }

    public func minPhotosForDigits(_ digits: String) -> Int {
        lock.lock()
        defer { lock.unlock() }
        guard let v = coreObject.invokeMethod("minPhotosForDigits", withArguments: [digits]) else { return 0 }
        return Int(v.toInt32())
    }
}

/// Watches `yohaku-core-logic.js`'s parent directory so atomic Vite rebuilds trigger instant JSC hot reload.
public final class SharedCoreFileWatcher: @unchecked Sendable {
    private var source: DispatchSourceFileSystemObject?
    private var fd: Int32 = -1
    private var lastModDate: Date?
    private let targetURL: URL
    private let queue = DispatchQueue(label: "com.yohaku.sharedcore.watcher")

    public init(bundleURL: URL, onReload: @escaping @Sendable (URL) -> Void) {
        self.targetURL = bundleURL
        self.lastModDate = (try? FileManager.default.attributesOfItem(atPath: bundleURL.path)[.modificationDate]) as? Date

        let parentPath = bundleURL.deletingLastPathComponent().path
        let descriptor = open(parentPath, O_EVTONLY)
        guard descriptor >= 0 else { return }
        self.fd = descriptor

        let src = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: descriptor,
            eventMask: [.write, .rename, .attrib],
            queue: queue
        )
        src.setEventHandler { [weak self] in
            guard let self else { return }
            let attrs = try? FileManager.default.attributesOfItem(atPath: self.targetURL.path)
            guard let mod = attrs?[.modificationDate] as? Date else { return }
            if self.lastModDate == nil || mod > self.lastModDate! {
                self.lastModDate = mod
                let url = self.targetURL
                self.queue.asyncAfter(deadline: .now() + 0.08) {
                    onReload(url)
                }
            }
        }
        src.setCancelHandler { [descriptor] in
            close(descriptor)
        }
        src.resume()
        self.source = src
    }

    public func stop() {
        source?.cancel()
        source = nil
    }

    deinit {
        stop()
    }
}

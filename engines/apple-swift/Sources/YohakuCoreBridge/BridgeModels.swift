import Foundation

// MARK: - Photo Library Models

public struct OklchColorModel: Codable, Sendable, Hashable {
    public var l: Double
    public var c: Double
    public var h: Double

    public init(l: Double, c: Double, h: Double) {
        self.l = l
        self.c = c
        self.h = h
    }
}

public struct GpsCoordModel: Codable, Sendable, Hashable {
    public var lat: Double
    public var lng: Double

    public init(lat: Double, lng: Double) {
        self.lat = lat
        self.lng = lng
    }
}

public struct PhotoMeterModel: Codable, Sendable, Hashable {
    public var low: Double
    public var mid: Double
    public var high: Double
    public var chroma: Double
    public var warm: Double
    public var green: Double

    public init(low: Double, mid: Double, high: Double, chroma: Double, warm: Double, green: Double) {
        self.low = low
        self.mid = mid
        self.high = high
        self.chroma = chroma
        self.warm = warm
        self.green = green
    }
}

public struct PhotoAssetModel: Codable, Sendable, Identifiable, Hashable {
    public var id: String
    public var filePath: String
    public var fileName: String
    public var width: Int
    public var height: Int
    public var aspect: Double
    public var fileSize: Int64
    public var mtimeMs: Double
    public var dateTaken: String?
    public var timestampMs: Double?
    public var cameraModel: String?
    public var lensModel: String?
    public var focalLength: String?
    public var aperture: String?
    public var shutterSpeed: String?
    public var iso: Int?
    public var gps: GpsCoordModel?
    public var isHDR: Bool
    public var headroom: Double
    public var isLive: Bool
    public var mp4Offset: Int64?
    public var mp4Length: Int64?
    public var presentationTimestampUs: Int64?
    public var videoDuration: Double?
    public var oklch: OklchColorModel
    public var dominantHex: String
    public var meter: PhotoMeterModel?

    public init(
        id: String,
        filePath: String,
        fileName: String,
        width: Int,
        height: Int,
        aspect: Double,
        fileSize: Int64,
        mtimeMs: Double,
        dateTaken: String? = nil,
        timestampMs: Double? = nil,
        cameraModel: String? = nil,
        lensModel: String? = nil,
        focalLength: String? = nil,
        aperture: String? = nil,
        shutterSpeed: String? = nil,
        iso: Int? = nil,
        gps: GpsCoordModel? = nil,
        isHDR: Bool = false,
        headroom: Double = 1.0,
        isLive: Bool = false,
        mp4Offset: Int64? = nil,
        mp4Length: Int64? = nil,
        presentationTimestampUs: Int64? = nil,
        videoDuration: Double? = nil,
        oklch: OklchColorModel = OklchColorModel(l: 0.5, c: 0, h: 0),
        dominantHex: String = "#808080",
        meter: PhotoMeterModel? = nil
    ) {
        self.id = id
        self.filePath = filePath
        self.fileName = fileName
        self.width = width
        self.height = height
        self.aspect = aspect
        self.fileSize = fileSize
        self.mtimeMs = mtimeMs
        self.dateTaken = dateTaken
        self.timestampMs = timestampMs
        self.cameraModel = cameraModel
        self.lensModel = lensModel
        self.focalLength = focalLength
        self.aperture = aperture
        self.shutterSpeed = shutterSpeed
        self.iso = iso
        self.gps = gps
        self.isHDR = isHDR
        self.headroom = headroom
        self.isLive = isLive
        self.mp4Offset = mp4Offset
        self.mp4Length = mp4Length
        self.presentationTimestampUs = presentationTimestampUs
        self.videoDuration = videoDuration
        self.oklch = oklch
        self.dominantHex = dominantHex
        self.meter = meter
    }
}

public struct LibraryStatsModel: Sendable, Hashable {
    public var total: Int
    public var hdrCount: Int
    public var liveCount: Int
    public var maxHeadroom: Double
    public var cameras: [String: Int]

    public init(
        total: Int = 0,
        hdrCount: Int = 0,
        liveCount: Int = 0,
        maxHeadroom: Double = 1.0,
        cameras: [String: Int] = [:]
    ) {
        self.total = total
        self.hdrCount = hdrCount
        self.liveCount = liveCount
        self.maxHeadroom = maxHeadroom
        self.cameras = cameras
    }

    public static func compute(from photos: [PhotoAssetModel]) -> LibraryStatsModel {
        var hdr = 0
        var live = 0
        var maxHR = 1.0
        var cams: [String: Int] = [:]
        for p in photos {
            if p.isHDR { hdr += 1 }
            if p.isLive { live += 1 }
            if p.headroom > maxHR { maxHR = p.headroom }
            if let cam = p.cameraModel, !cam.isEmpty {
                cams[cam, default: 0] += 1
            }
        }
        return LibraryStatsModel(
            total: photos.count,
            hdrCount: hdr,
            liveCount: live,
            maxHeadroom: maxHR,
            cameras: cams
        )
    }
}

// MARK: - Layout Models

public struct PlacedPhotoModel: Codable, Sendable, Identifiable, Hashable {
    public var id: String { photoId }
    public var photoId: String
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double
    public var rotation: Double
    public var zIndex: Int
    public var cropX: Double
    public var cropY: Double
    public var cropZoom: Double
    public var isHero: Bool
    public var hidden: Bool
    public var slotIndex: Int?
    public var frameOverride: String?
    public var fastenerOverride: String?
    public var fastenerColorOverride: String?
    public var tapeVariant: Int?
    public var captionOverride: String?
    public var locked: Bool?
    public var decorSeed: UInt32?
    public var chapterLabel: String?
    public var placardText: String?

    public init(
        photoId: String,
        x: Double,
        y: Double,
        width: Double,
        height: Double,
        rotation: Double = 0,
        zIndex: Int = 0,
        cropX: Double = 0,
        cropY: Double = 0,
        cropZoom: Double = 1,
        isHero: Bool = false,
        hidden: Bool = false
    ) {
        self.photoId = photoId
        self.x = x
        self.y = y
        self.width = width
        self.height = height
        self.rotation = rotation
        self.zIndex = zIndex
        self.cropX = cropX
        self.cropY = cropY
        self.cropZoom = cropZoom
        self.isHero = isHero
        self.hidden = hidden
    }
}

public struct LayoutResultRaw: Sendable {
    public var placed: [PlacedPhotoModel]
    public var placedJSON: String
    public var decorationsJSON: String
    public var logicalWidth: Double
    public var logicalHeight: Double

    public init(
        placed: [PlacedPhotoModel],
        placedJSON: String,
        decorationsJSON: String,
        logicalWidth: Double,
        logicalHeight: Double
    ) {
        self.placed = placed
        self.placedJSON = placedJSON
        self.decorationsJSON = decorationsJSON
        self.logicalWidth = logicalWidth
        self.logicalHeight = logicalHeight
    }
}

public struct LogicalCanvasSize: Codable, Sendable, Hashable {
    public var logicalWidth: Double
    public var logicalHeight: Double

    public init(logicalWidth: Double, logicalHeight: Double) {
        self.logicalWidth = logicalWidth
        self.logicalHeight = logicalHeight
    }
}

// MARK: - Catalog Metadata (Driven directly by shared/palettes.ts)

public struct PaletteSwatchModel: Codable, Sendable, Identifiable, Hashable {
    public var id: String
    public var label: String
    public var hex: String
    public var note: String?

    public init(id: String, label: String, hex: String, note: String? = nil) {
        self.id = id
        self.label = label
        self.hex = hex
        self.note = note
    }
}

public struct SurfacePresetModel: Codable, Sendable, Identifiable, Hashable {
    public var id: String
    public var label: String
    public var jpLabel: String?
    public var defaultTint: String?
    public var swatches: [String]?
    public var description: String?

    public init(
        id: String,
        label: String,
        jpLabel: String? = nil,
        defaultTint: String? = nil,
        swatches: [String]? = nil,
        description: String? = nil
    ) {
        self.id = id
        self.label = label
        self.jpLabel = jpLabel
        self.defaultTint = defaultTint
        self.swatches = swatches
        self.description = description
    }
}

public struct StyleMetaModel: Codable, Sendable, Identifiable, Hashable {
    public var id: String
    public var name: String
    public var jpName: String?
    public var tagline: String?
    public var freeform: Bool?
    public var featured: Bool?
    public var badge: String?

    public init(
        id: String,
        name: String,
        jpName: String? = nil,
        tagline: String? = nil,
        freeform: Bool? = nil,
        featured: Bool? = nil,
        badge: String? = nil
    ) {
        self.id = id
        self.name = name
        self.jpName = jpName
        self.tagline = tagline
        self.freeform = freeform
        self.featured = featured
        self.badge = badge
    }
}

public struct PresetMetaModel: Codable, Sendable, Identifiable, Hashable {
    public var id: String
    public var label: String
    public var jpLabel: String?
    public var desc: String?
    public var swatch: String?
    public var swatchGradient: String?

    public init(
        id: String,
        label: String,
        jpLabel: String? = nil,
        desc: String? = nil,
        swatch: String? = nil,
        swatchGradient: String? = nil
    ) {
        self.id = id
        self.label = label
        self.jpLabel = jpLabel
        self.desc = desc
        self.swatch = swatch
        self.swatchGradient = swatchGradient
    }
}

public struct FilmCartridgeMetaModel: Codable, Sendable, Identifiable, Hashable {
    public var id: String
    public var brand: String?
    public var name: String
    public var iso: String?
    public var code: String?
    public var edgeLabel: String?
    public var swatch: [String]?
    public var desc: String?

    public init(
        id: String,
        brand: String? = nil,
        name: String,
        iso: String? = nil,
        code: String? = nil,
        edgeLabel: String? = nil,
        swatch: [String]? = nil,
        desc: String? = nil
    ) {
        self.id = id
        self.brand = brand
        self.name = name
        self.iso = iso
        self.code = code
        self.edgeLabel = edgeLabel
        self.swatch = swatch
        self.desc = desc
    }
}

public struct CanvasRatioPresetModel: Codable, Sendable, Identifiable, Hashable {
    public var id: String
    public var label: String
    public var w: Double
    public var h: Double

    public init(id: String, label: String, w: Double, h: Double) {
        self.id = id
        self.label = label
        self.w = w
        self.h = h
    }
}

public struct CanvasTargetPresetModel: Codable, Sendable, Identifiable, Hashable {
    public var id: String
    public var label: String
    public var px: Int

    public init(id: String, label: String, px: Int) {
        self.id = id
        self.label = label
        self.px = px
    }
}

public struct GalleryMaterialMetaModel: Codable, Sendable, Hashable {
    public var label: String
    public var outer: String
    public var inner: String
    public var bevel: String
}

public struct MoodboardMetaModel: Codable, Sendable, Identifiable, Hashable {
    public var id: String
    public var name: String
    public var jpName: String?
    public var tagline: String?
    public var swatchColors: [String]?

    public init(
        id: String,
        name: String,
        jpName: String? = nil,
        tagline: String? = nil,
        swatchColors: [String]? = nil
    ) {
        self.id = id
        self.name = name
        self.jpName = jpName
        self.tagline = tagline
        self.swatchColors = swatchColors
    }
}

public struct StickerTemplateMetaModel: Codable, Sendable, Identifiable, Hashable {
    public var id: String
    public var label: String
    public var kind: String
    public var variant: String?
    public var widthRatio: Double?
    public var heightRatio: Double?
    public var title: String?
    public var subtitle: String?
    public var body: String?
    public var paperColor: String?
    public var inkColor: String?
    public var accentColor: String?
}

public struct FilmStockMetaModel: Codable, Sendable, Hashable {
    public var label: String
    public var base: String
    public var edgeText: String
    public var sprocketCut: String
    public var frameBg: String
}

public struct CatalogMetadata: Codable, Sendable {
    public var styles: [StyleMetaModel]
    public var arrangements: [PresetMetaModel]
    public var surfaces: [SurfacePresetModel]
    public var frames: [PresetMetaModel]
    public var fasteners: [PresetMetaModel]
    public var japaneseBgPalettes: [PaletteSwatchModel]
    public var washiTapeColors: [PaletteSwatchModel]
    public var atmospheres: [PresetMetaModel]
    public var filmStyles: [PresetMetaModel]
    public var filmCartridges: [FilmCartridgeMetaModel]
    public var filmStocks: [String: FilmStockMetaModel]?
    public var canvasFrames: [PresetMetaModel]
    public var tonePresets: [PresetMetaModel]
    public var canvasRatios: [CanvasRatioPresetModel]
    public var canvasTargets: [CanvasTargetPresetModel]
    public var galleryFrameMaterials: [String: GalleryMaterialMetaModel]
    public var moodboards: [MoodboardMetaModel]
    public var stickers: [StickerTemplateMetaModel]

    public init(
        styles: [StyleMetaModel] = [],
        arrangements: [PresetMetaModel] = [],
        surfaces: [SurfacePresetModel] = [],
        frames: [PresetMetaModel] = [],
        fasteners: [PresetMetaModel] = [],
        japaneseBgPalettes: [PaletteSwatchModel] = [],
        washiTapeColors: [PaletteSwatchModel] = [],
        atmospheres: [PresetMetaModel] = [],
        filmStyles: [PresetMetaModel] = [],
        filmCartridges: [FilmCartridgeMetaModel] = [],
        filmStocks: [String: FilmStockMetaModel]? = nil,
        canvasFrames: [PresetMetaModel] = [],
        tonePresets: [PresetMetaModel] = [],
        canvasRatios: [CanvasRatioPresetModel] = [],
        canvasTargets: [CanvasTargetPresetModel] = [],
        galleryFrameMaterials: [String: GalleryMaterialMetaModel] = [:],
        moodboards: [MoodboardMetaModel] = [],
        stickers: [StickerTemplateMetaModel] = []
    ) {
        self.styles = styles
        self.arrangements = arrangements
        self.surfaces = surfaces
        self.frames = frames
        self.fasteners = fasteners
        self.japaneseBgPalettes = japaneseBgPalettes
        self.washiTapeColors = washiTapeColors
        self.atmospheres = atmospheres
        self.filmStyles = filmStyles
        self.filmCartridges = filmCartridges
        self.filmStocks = filmStocks
        self.canvasFrames = canvasFrames
        self.tonePresets = tonePresets
        self.canvasRatios = canvasRatios
        self.canvasTargets = canvasTargets
        self.galleryFrameMaterials = galleryFrameMaterials
        self.moodboards = moodboards
        self.stickers = stickers
    }
}

public struct PlanGradesSummary: Codable, Sendable, Hashable {
    public var lifted: Int
    public var recovered: Int
    public var hdrCount: Int
    public var target: Double
    public var gainsDown: Int
    public var gainsUp: Int
    public var gradedIds: [String]

    public init(lifted: Int = 0, recovered: Int = 0, hdrCount: Int = 0, target: Double = 1.0, gainsDown: Int = 0, gainsUp: Int = 0, gradedIds: [String] = []) {
        self.lifted = lifted
        self.recovered = recovered
        self.hdrCount = hdrCount
        self.target = target
        self.gainsDown = gainsDown
        self.gainsUp = gainsUp
        self.gradedIds = gradedIds
    }
}

public struct AtlasPlaceNameEntry: Codable, Sendable, Identifiable, Hashable {
    public var id: String
    public var zh: String
    public var en: String
    public var displayName: String
    public var count: Int
}

public struct AtlasPlaceNamesResult: Codable, Sendable {
    public var names: [AtlasPlaceNameEntry]
    public var recognized: [AtlasPlaceNameEntry]
    public var locatedCount: Int

    public init(names: [AtlasPlaceNameEntry] = [], recognized: [AtlasPlaceNameEntry] = [], locatedCount: Int = 0) {
        self.names = names
        self.recognized = recognized
        self.locatedCount = locatedCount
    }
}

public struct ExportSizeEstimateModel: Codable, Sendable {
    public var hdr: Double
    public var sdr: Double
    public var heic: Double
    public var pq: Double
    public var sdrVideo: Double
    public var cover: Double
    public var motionVideo: Double
    public var motion: Double
    public var apple: Double
    public var measuredCover: Bool?
}

public struct JpegMeasurementModel: Codable, Sendable, Hashable {
    public var hdr: Double
    public var sdr: Double

    public init(hdr: Double, sdr: Double) {
        self.hdr = hdr
        self.sdr = sdr
    }
}

public struct DecorationSummaryModel: Codable, Sendable, Hashable {
    public var kind: String
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double
    public var rotation: Double?
}

// MARK: - Export & Slice Models

public struct SliceRectModel: Codable, Sendable, Identifiable, Hashable {
    public var id: Int { index }
    public var index: Int
    public var row: Int
    public var col: Int
    public var x: Int
    public var y: Int
    public var width: Int
    public var height: Int
    public var label: String
}

public struct EstimatedFileSizesModel: Codable, Sendable, Hashable {
    public var uhdrJpegMB: Double
    public var hdrHeicMB: Double
    public var sdrPngMB: Double
    public var png16MB: Double
    public var bigtiffMB: Double
    public var videoHdrMB: Double
    public var motionJpgEachMB: Double
}

public struct ExportDimensionsModel: Codable, Sendable, Hashable {
    public var canvasWidthPx: Int
    public var canvasHeightPx: Int
    public var exportScale: Double
    public var megapixels: Double
    public var avgPhotoWidthPx: Int
    public var avgPhotoHeightPx: Int
    public var perSliceWidthPx: Int
    public var perSliceHeightPx: Int
    public var qualityTierLabel: String
    public var exceedsJpegLimit: Bool
    public var recommendedGigapixel: Bool
    public var estimatedSizes: EstimatedFileSizesModel
}

public struct ExportedFileModel: Codable, Sendable, Identifiable, Hashable {
    public var id: String { path }
    public var path: String
    public var fileName: String
    public var format: String
    public var sliceIndex: Int?
    public var width: Int
    public var height: Int
    public var fileSizeBytes: Int64
    public var isHDR: Bool
    public var isLive: Bool
    public var animatedCount: Int?
    public var candidateCount: Int?

    public init(
        path: String,
        fileName: String,
        format: String,
        sliceIndex: Int? = nil,
        width: Int,
        height: Int,
        fileSizeBytes: Int64,
        isHDR: Bool,
        isLive: Bool,
        animatedCount: Int? = nil,
        candidateCount: Int? = nil
    ) {
        self.path = path
        self.fileName = fileName
        self.format = format
        self.sliceIndex = sliceIndex
        self.width = width
        self.height = height
        self.fileSizeBytes = fileSizeBytes
        self.isHDR = isHDR
        self.isLive = isLive
        self.animatedCount = animatedCount
        self.candidateCount = candidateCount
    }
}

public struct ExportProgressModel: Sendable {
    public enum Status: String, Sendable {
        case queued
        case running
        case completed
        case error
    }

    public var status: Status
    public var stage: String
    public var percent: Double
    public var currentSlice: Int
    public var totalSlices: Int
    public var message: String
    public var outputDir: String?
    public var outputFiles: [ExportedFileModel]
    public var error: String?

    public init(
        status: Status,
        stage: String,
        percent: Double,
        currentSlice: Int,
        totalSlices: Int,
        message: String,
        outputDir: String? = nil,
        outputFiles: [ExportedFileModel] = [],
        error: String? = nil
    ) {
        self.status = status
        self.stage = stage
        self.percent = percent
        self.currentSlice = currentSlice
        self.totalSlices = totalSlices
        self.message = message
        self.outputDir = outputDir
        self.outputFiles = outputFiles
        self.error = error
    }
}

public struct ExportOptionsModel: Sendable {
    public var staticFormats: [String]
    public var liveFormats: [String]
    public var jpegQuality: Double
    public var videoMaxEdgePx: Int
    public var videoDurationSec: Double
    public var videoChoreography: String
    public var videoTransfer: String
    public var motionSDR: Bool
    public var playbackEV: Double
    public var appleLiveCoverFormat: String
    public var liveCoverMaxEdge: Int?
    public var selectedSliceIndices: [Int]?
    public var outputRootURL: URL?

    public init(
        staticFormats: [String] = ["uhdr-jpeg"],
        liveFormats: [String] = [],
        jpegQuality: Double = 0.92,
        videoMaxEdgePx: Int = 2160,
        videoDurationSec: Double = 3.0,
        videoChoreography: String = "wave",
        videoTransfer: String = "pq",
        motionSDR: Bool = false,
        playbackEV: Double = 0.0,
        appleLiveCoverFormat: String = "heic",
        liveCoverMaxEdge: Int? = 4096,
        selectedSliceIndices: [Int]? = nil,
        outputRootURL: URL? = nil
    ) {
        self.staticFormats = staticFormats
        self.liveFormats = liveFormats
        self.jpegQuality = jpegQuality
        self.videoMaxEdgePx = videoMaxEdgePx
        self.videoDurationSec = videoDurationSec
        self.videoChoreography = videoChoreography
        self.videoTransfer = videoTransfer
        self.motionSDR = motionSDR
        self.playbackEV = playbackEV
        self.appleLiveCoverFormat = appleLiveCoverFormat
        self.liveCoverMaxEdge = liveCoverMaxEdge
        self.selectedSliceIndices = selectedSliceIndices
        self.outputRootURL = outputRootURL
    }
}

// MARK: - Project Store Models

public struct SavedProjectSummary: Sendable, Identifiable, Hashable {
    public var id: String { fileName }
    public var name: String
    public var fileName: String
    public var fileURL: URL
    public var updatedAt: Date
    public var styleId: String
    public var folderPath: String

    public init(
        name: String,
        fileName: String,
        fileURL: URL,
        updatedAt: Date,
        styleId: String,
        folderPath: String
    ) {
        self.name = name
        self.fileName = fileName
        self.fileURL = fileURL
        self.updatedAt = updatedAt
        self.styleId = styleId
        self.folderPath = folderPath
    }
}

// MARK: - Lossless JSON Dictionary Utilities

public enum JSONHelpers {
    public static func parseDictionary(_ json: String) throws -> [String: Any] {
        let data = Data(json.utf8)
        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw CoreBridgeError.invalidJSON("Expected top-level JSON object")
        }
        return obj
    }

    public static func stringify(_ obj: Any) throws -> String {
        let data = try JSONSerialization.data(withJSONObject: obj, options: [])
        guard let str = String(data: data, encoding: .utf8) else {
            throw CoreBridgeError.invalidJSON("UTF-8 encoding failed")
        }
        return str
    }
}

public enum CoreBridgeError: LocalizedError, Sendable {
    case bundleNotFound(String)
    case jsEvaluationFailed(String)
    case invalidJSON(String)
    case exportFailed(String)

    public var errorDescription: String? {
        switch self {
        case .bundleNotFound(let msg): return "共享核心脚本未找到: \(msg)"
        case .jsEvaluationFailed(let msg): return "JavaScriptCore 执行失败: \(msg)"
        case .invalidJSON(let msg): return "JSON 解析错误: \(msg)"
        case .exportFailed(let msg): return "导出失败: \(msg)"
        }
    }
}

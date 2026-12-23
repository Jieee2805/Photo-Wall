import Foundation

// MARK: - Scan Models

struct ScanRequest: Codable {
    let paths: [String]
    let cacheDir: String
    let thumbSize: Int?
}

struct OklchPayload: Codable {
    let l: Double
    let c: Double
    let h: Double
}

struct GpsPayload: Codable {
    let lat: Double
    let lng: Double
}

struct PhotoMeterPayload: Codable {
    let low: Double
    let mid: Double
    let high: Double
    let chroma: Double
    let warm: Double
    let green: Double
}

struct ScanPhotoResult: Codable {
    let id: String
    let filePath: String
    let fileName: String
    let width: Int
    let height: Int
    let aspect: Double
    let fileSize: Int64
    let mtimeMs: Double
    let dateTaken: String?
    let timestampMs: Double?
    let cameraModel: String?
    let lensModel: String?
    let focalLength: String?
    let aperture: String?
    let shutterSpeed: String?
    let iso: Int?
    let gps: GpsPayload?
    let isHDR: Bool
    let headroom: Double
    let isLive: Bool
    let mp4Offset: Int64?
    let mp4Length: Int64?
    let presentationTimestampUs: Int64?
    let videoDuration: Double?
    let oklch: OklchPayload
    let dominantHex: String
    let meter: PhotoMeterPayload?
    let error: String?
}

// MARK: - Render Manifest Models

struct RenderPhotoAsset: Codable {
    let id: String
    let filePath: String
    let width: Int
    let height: Int
    let aspect: Double
    let dateTaken: String?
    let cameraModel: String?
    let isHDR: Bool
    let headroom: Double
    let isLive: Bool
    let mp4Offset: Int64?
    let mp4Length: Int64?
    let presentationTimestampUs: Int64?
    let videoDuration: Double?
}

struct PrintMark: Codable {
    let contours: [[Double]]?
    let photoId: String?
    let zoom, cropX, cropY: Double?
    let points: [Double]?
    let kind, ink: String
    let x, y, w, h, alpha: Double
    let r: Double?
    let end, font, text: String?
}

struct RenderPlacedPhoto: Codable {
    let art: [PrintMark]?
    let photoTone: RenderToneConfig?
    let highlightGain: Double?
    let imprint: [PrintMark]?
    let photoId: String
    let x: Double
    let y: Double
    let width: Double
    let height: Double
    let rotation: Double
    let zIndex: Int
    let cropX: Double
    let cropY: Double
    let cropZoom: Double
    let isHero: Bool
    let hidden: Bool
    let frameOverride: String?
    let fastenerOverride: String?
    let fastenerColorOverride: String?
    let tapeVariant: Int?
    let captionOverride: String?
    let decorSeed: UInt32?
    let chapterLabel: String?
    let placardText: String?
}

struct RenderFilmFramePos: Codable {
    let x: Double
    let y: Double
    let w: Double
    let h: Double
    let num: Int
}

struct RenderDecoration: Codable {
    let art: [PrintMark]?
    let kind: String
    let x: Double
    let y: Double
    let width: Double
    let height: Double
    let label: String?
    let sublabel: String?
    let color: String?
    let rotation: Double?
    let orientation: String?
    let sprocketSide: String?
    let stripIndex: Int?
    let frameCount: Int?
    let sag: Double?
    let filmStyle: String?
    let framePositions: [RenderFilmFramePos]?
    let leadWidth: Double?
    let tailWidth: Double?
    let rollCapStart: String?
    let rollCapEnd: String?
}

struct RenderCanvasFrameConfig: Codable {
    let style: String       // "none" | "galleryMat" | "oakFrame" | "walnutFrame" | "champagneFrame" | "matteBlack" | "paperBorder" | "filmMask"
    let widthRatio: Double
    let matColor: String
    let innerLine: Bool
    let showCaption: Bool
    let captionText: String
}

struct RenderStandardConfig: Codable {
    let feather: Double?
    let edgeBlur: Double?
    let gap: Double
    let padding: Double
    let cornerRadius: Double
    let bgColor: String
    let borderWidth: Double
    let borderColor: String
    let tileShape: String?
}

struct RenderPhotoWallConfig: Codable {
    let lift: String?
    let fixing: String?
    let backgroundId: String?
    let backgroundMix: Double?
    let mountMode: String?
    let surface: String
    let surfaceTint: String
    let surfaceTextureStrength: Double
    let vignetteStrength: Double
    let density: Double
    let scaleVariance: Double
    let rotationJitter: Double
    let flowOrder: String?
    let frame: String
    let frameMix: Bool
    let frameBorderWidth: Double
    let frameColor: String
    let polaroidFormat: String?
    let polaroidCaption: Bool
    let showDateStamp: Bool?
    let showCameraStamp: Bool?
    let fastener: String
    let fastenerMix: Bool
    let fastenerColor: String
    let washiPalette: [String]
    let shadowElevation: Double
    let shadowStrength: Double?
    let shadowSoftness: Double
    let shadowWarmth: Double
    let lightAngle: Double
    let komorebi: Bool
    let komorebiStrength: Double
}

struct RenderAtmosphereConfig: Codable {
    let mode: String       // "none" | "komorebi" | "windowSun" | "venetianSoft" | "prismWarm" | "goldenRim"
    let intensity: Double
    let angle: Double
    let softness: Double
    let warmth: Double
    let grain: Double
}

struct RenderFilmConfig: Codable {
    let style: String?
    let subMode: String
    let orientation: String
    let stockColor: String
    let stripGap: Double
    let frameGap: Double
    let showSprockets: Bool
    let showEdgeCodes: Bool
    let showFrameNumbers: Bool?
    let showDxBarcode: Bool?
    let showExifStamp: Bool
    let showDateImprint: Bool?
    let lightboxGlow: Bool?
    let filmLabel: String
    let rowsPerSheet: Int
    let heroGreasePencil: Bool
    let cartridge: String?
    let leader: Bool?
    let singleRoll: Bool?
    let canisterPlacement: String?
    let edgeInk: String?
    let perforationScale: Double?
}

struct RenderZineConfig: Codable {
    let edition: String?
    let bgColor: String
    let accentColor: String
    let gap: Double
    let margin: Double
    let showMasthead: Bool
    let showChapterHeaders: Bool
    let mastheadTitle: String
    let mastheadSubtitle: String
    let heroFrequency: Double
}

struct RenderPolaroidConfig: Codable {
    let surface: String
    let surfaceTint: String
    let surfaceTextureStrength: Double
    let format: String
    let density: Double
    let rotationJitter: Double
    let paperTint: String
    let showDateStamp: Bool
    let showCameraStamp: Bool
    let garlandTwine: Bool?
    let shadowElevation: Double
    let komorebi: Bool
    let komorebiStrength: Double
    let lightAngle: Double
}

struct RenderChromaticConfig: Codable {
    let sortBy: String
    let tileShape: String?
    let bgColor: String
    let gap: Double
    let padding: Double
    let cornerRadius: Double
}

struct RenderPostcardConfig: Codable {
    let surface: String
    let surfaceTint: String
    let surfaceTextureStrength: Double
    let borderStyle: String
    let showPostmark: Bool
    let postmarkText: String
    let showStampCorner: Bool
    let gap: Double
    let rotationJitter: Double
    let paperTint: String
    let shadowElevation: Double
}

struct RenderCalendarConfig: Codable {
    let bgColor: String
    let accentColor: String?
}

struct RenderGalleryConfig: Codable {
    let wallColor: String
    let showWainscot: Bool
    let spotlightIntensity: Double
    let frameMaterial: String
    let matWidth: Double
    let showPlacards: Bool
    let galleryTitle: String
    let gap: Double
    let margin: Double
}

struct RenderToneConfig: Codable {
    let expandSDR: Double?
    let preset: String
    let strength: Double
    let exposure: Double
    let contrast: Double?
    let highlights: Double?
    let shadows: Double?
    let temperature: Double?
    let tint: Double?
    let saturation: Double?
    let fade: Double?
    let grain: Double?
    let liftShadows: Double
    let softContrast: Double
    let warmth: Double
    let hdrEnabled: Bool
    let hdrHeadroom: Double
}

struct RenderStampConfig: Codable {
    let enabled: Bool
    let title: String
    let subtitle: String
    let position: String
    let showStats: Bool
    let style: String
    let scale: Double
    let inkColor: String
}

struct RenderCanvasRect: Codable {
    let x: Double
    let y: Double
    let width: Double
    let height: Double
}

struct RenderOutputTarget: Codable {
    let format: String
    let outputPath: String
}

struct RenderSceneManifest: Codable {
    let styleId: String
    let materialRenderMode: String?
    let arrangement: String?
    let seed: Int
    let logicalWidth: Double
    let logicalHeight: Double
    let exportScale: Double
    let tileRect: RenderCanvasRect
    let outputPath: String
    let multiOutputs: [RenderOutputTarget]?
    let gainMapOutputPath: String?
    let sdrOutputPath: String?
    let format: String
    let quality: Double
    let useHDR: Bool
    let photoAspectMode: String?
    let canvasFrame: RenderCanvasFrameConfig?
    let standard: RenderStandardConfig
    let photowall: RenderPhotoWallConfig
    let atmosphere: RenderAtmosphereConfig?
    let film: RenderFilmConfig
    let zine: RenderZineConfig
    let polaroid: RenderPolaroidConfig?
    let chromatic: RenderChromaticConfig?
    let postcard: RenderPostcardConfig?
    let gallery: RenderGalleryConfig?
    let calendar: RenderCalendarConfig?
    let tone: RenderToneConfig
    let stamp: RenderStampConfig
    let totalPhotosCount: Int
    let totalHDRCount: Int
    let totalLiveCount: Int
    let assets: [RenderPhotoAsset]
    let placed: [RenderPlacedPhoto]
    let decorations: [RenderDecoration]
}

struct BatchThumbHDRItem: Codable {
    let gain: Double?
    let proof: RenderToneConfig?
    let srcPath: String
    let dstPath: String
}

struct BatchThumbHDRRequest: Codable {
    let maxEdge: Int
    let items: [BatchThumbHDRItem]
}

struct RenderLiveManifest: Codable {
    let scene: RenderSceneManifest
    let videoWidth: Int
    let videoHeight: Int
    let fps: Int
    let durationSec: Double
    let choreography: String
    let playbackEV: Double?
    let reportPath: String?
    let transfer: String
    let useHDR: Bool
    let tempDir: String
    let outputPath: String
}

struct PackageMotionRequest: Codable {
    let jpegPath: String
    let mp4Path: String
    let outputPath: String
    let presentationTimestampUs: Int64?
}

struct PackageAppleLiveRequest: Codable {
    let stillPath: String
    let stillFormat: String?
    let movPath: String
    let outputLivpPath: String
    let quality: Double?
    let assetIdentifier: String?
    let stillTimeSec: Double?
}

struct StitchHDRTile: Codable {
    let path: String
    let left: Double
    let top: Double
    let width: Double
    let height: Double
}

struct StitchGainMapRequest: Codable {
    let sdrImagePath: String
    let gainMapImagePath: String?
    let hdrTiles: [StitchHDRTile]?
    let fullWidth: Double?
    let fullHeight: Double?
    let outputPath: String
    let quality: Double
    let headroom: Double
    let format: String?
}

struct RenderPropRequest: Codable {
    let kind: String          // "canister" | "fastener"
    let stock: String?        // normalized FilmCartridgeId
    let lipSide: String?      // "left" | "right"
    let fastenerType: String? // "brassPin" | "corkPin" | "woodPushPin" | "mapPin" | "fineNail" | "woodenPeg" | "clip"
    let lightAngle: Double?   // degrees 0..360
    let colorHex: String?
    let variant: Int?         // 0..3 organic insertion angle variant
    let width: Int
    let height: Int
    let outputPath: String
}

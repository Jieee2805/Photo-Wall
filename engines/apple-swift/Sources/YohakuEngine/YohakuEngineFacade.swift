import Foundation
import AVFoundation
import CoreImage
import CoreGraphics
import Metal

/// Public in-process facade over the internal YohakuEngine Metal/CoreImage/SceneKit/AVFoundation stack.
/// Shared by `YohakuEngineCLI` (Node dev server) and the native macOS/iOS SwiftUI apps.
public enum YohakuEngineAPI {
    public static var metalDevice: MTLDevice? {
        HDRCompositor.metalDevice
    }

    public static var sharedCIContext: CIContext {
        HDRCompositor.sharedContext
    }

    public static var extendedLinearDisplayP3: CGColorSpace {
        HDRCompositor.linearP3
    }

    public static var displayP3: CGColorSpace {
        HDRCompositor.displayP3
    }

    public static func scanBatchJSON(_ requestData: Data) throws -> Data {
        let req = try JSONDecoder().decode(ScanRequest.self, from: requestData)
        let results = HDRCompositor.scanBatch(request: req)
        return try JSONEncoder().encode(results)
    }

    public static func generateThumbnail(srcPath: String, dstPath: String, maxEdge: Int) throws {
        try HDRCompositor.generateThumbnail(srcPath: srcPath, dstPath: dstPath, maxEdge: maxEdge)
    }

    public static func generateHDRThumbnail(
        srcPath: String,
        dstPath: String,
        maxEdge: Int,
        gain: Double = 1.0,
        proofJSON: Data? = nil
    ) throws {
        let proof = proofJSON.flatMap { try? JSONDecoder().decode(RenderToneConfig.self, from: $0) }
        try HDRCompositor.generateHDRThumbnail(
            srcPath: srcPath,
            dstPath: dstPath,
            maxEdge: maxEdge,
            gain: gain,
            proof: proof
        )
    }

    public static func batchGenerateHDRThumbnailsJSON(_ requestData: Data) throws -> (generated: Int, total: Int) {
        let req = try JSONDecoder().decode(BatchThumbHDRRequest.self, from: requestData)
        let count = HDRCompositor.batchGenerateHDRThumbnails(request: req)
        return (count, req.items.count)
    }

    public static func extractMP4(from photoPath: String, offset: Int64, length: Int64, to dstPath: String) throws {
        try MotionPhotoParser.extractMP4(
            from: photoPath,
            offset: offset,
            length: length,
            to: URL(fileURLWithPath: dstPath)
        )
    }

    public struct SplitPreviewLayers {
        public let background: CIImage
        public let photosHDR: CIImage
        public let photosSDR: CIImage
        public let foreground: CIImage
        public let atmosphereShadow: CIImage?
        public let atmosphereLight: CIImage?
        public let topChrome: CIImage
    }

    public static func clearPreviewImageCache() {
        HDRCompositor.clearPreviewImageCache()
    }

    public static func renderPreviewLayers(manifestJSON: Data, useImageCache: Bool = false) throws -> (hdr: CIImage, sdr: CIImage) {
        let manifest = try JSONDecoder().decode(RenderSceneManifest.self, from: manifestJSON)
        return HDRCompositor.renderLayers(manifest: manifest, useImageCache: useImageCache)
    }

    public static func renderInteractivePreview(
        manifestJSON: Data,
        activeHDR: Bool,
        useImageCache: Bool = true
    ) throws -> CIImage {
        let manifest = try JSONDecoder().decode(RenderSceneManifest.self, from: manifestJSON)
        return HDRCompositor.renderInteractivePreview(
            manifest: manifest,
            activeHDR: activeHDR,
            useImageCache: useImageCache
        )
    }

    public static func renderSplitPreviewLayers(
        manifestJSON: Data,
        activeHDR: Bool = true,
        useImageCache: Bool = true
    ) throws -> SplitPreviewLayers {
        let manifest = try JSONDecoder().decode(RenderSceneManifest.self, from: manifestJSON)
        let res = HDRCompositor.renderSplitPreviewLayers(
            manifest: manifest,
            activeHDR: activeHDR,
            useImageCache: useImageCache
        )
        return SplitPreviewLayers(
            background: res.background,
            photosHDR: res.photosHDR,
            photosSDR: res.photosSDR,
            foreground: res.foreground,
            atmosphereShadow: res.atmShadow,
            atmosphereLight: res.atmLight,
            topChrome: res.topChrome
        )
    }

    public static func applyLiveTone(to image: CIImage, toneJSON: Data, isHDR: Bool) -> CIImage {
        guard let tone = try? JSONDecoder().decode(RenderToneConfig.self, from: toneJSON) else { return image }
        return HDRCompositor.applyLiveTone(to: image, tone: tone, isHDR: isHDR)
    }

    // MARK: - Native High-DPI Visual Swatches

    public static func renderSurfaceSwatch(surface: String, tintHex: String, width: Int = 180, height: Int = 108) -> CGImage? {
        SwatchRenderer.renderSurfaceSwatch(surface: surface, tintHex: tintHex, width: width, height: height)
    }

    public static func renderFrameSwatch(frame: String, paperHex: String, borderWidth: Double, samplePhotoPath: String?, width: Int = 240, height: Int = 144) -> CGImage? {
        SwatchRenderer.renderFrameSwatch(frame: frame, paperHex: paperHex, borderWidth: borderWidth, samplePhotoPath: samplePhotoPath, width: width, height: height)
    }

    public static func renderFastenerSwatch(fastener: String, tintHex: String, usePbr3D: Bool = false, width: Int = 240, height: Int = 144) -> CGImage? {
        SwatchRenderer.renderFastenerSwatch(fastener: fastener, tintHex: tintHex, usePbr3D: usePbr3D, width: width, height: height)
    }

    public static func renderAtmosphereSwatch(mode: String, width: Int = 240, height: Int = 144) -> CGImage? {
        SwatchRenderer.renderAtmosphereSwatch(mode: mode, width: width, height: height)
    }

    public static func renderCanisterSwatch(stock: String, lipSide: String, usePbr3D: Bool = false, width: Int = 160, height: Int = 180) -> CGImage? {
        SwatchRenderer.renderCanisterSwatch(stock: stock, lipSide: lipSide, usePbr3D: usePbr3D, width: width, height: height)
    }

    public static func renderTonePresetSwatch(samplePhotoPath: String, toneJSON: Data, width: Int = 240, height: Int = 128) -> CGImage? {
        SwatchRenderer.renderTonePresetSwatch(samplePhotoPath: samplePhotoPath, toneJSON: toneJSON, width: width, height: height)
    }

    public static func renderAtlasProof(marksJSON: Data, logicalWidth: Double, logicalHeight: Double, outputWidth: Int = 720) -> CGImage? {
        SwatchRenderer.renderAtlasProof(marksJSON: marksJSON, logicalWidth: logicalWidth, logicalHeight: logicalHeight, outputWidth: outputWidth)
    }

    public static func renderSceneJSON(_ manifestData: Data) throws {
        let manifest = try JSONDecoder().decode(RenderSceneManifest.self, from: manifestData)
        try HDRCompositor.renderScene(manifest: manifest)
    }

    public static func renderLiveJSON(_ manifestData: Data) async throws {
        let manifest = try JSONDecoder().decode(RenderLiveManifest.self, from: manifestData)
        try await LiveVideoRenderer.render(manifest: manifest)
    }

    public static func packageMotionJSON(_ reqData: Data) throws {
        let req = try JSONDecoder().decode(PackageMotionRequest.self, from: reqData)
        try MotionPhotoParser.packageMotionPhoto(request: req)
    }

    public static func packageAppleLiveJSON(_ reqData: Data) async throws {
        let req = try JSONDecoder().decode(PackageAppleLiveRequest.self, from: reqData)
        try await MotionPhotoParser.packageAppleLivePhoto(request: req)
    }

    public static func importLivePhotoToPhotos(livpPath: String) async throws {
        try await MotionPhotoParser.importLivePhotoToPhotos(livpPath: livpPath)
    }

    public static func stitchGainMapJSON(_ reqData: Data) throws {
        let req = try JSONDecoder().decode(StitchGainMapRequest.self, from: reqData)
        try HDRCompositor.stitchGainMap(request: req)
    }

    public static func renderPropJSON(_ reqData: Data) throws {
        let req = try JSONDecoder().decode(RenderPropRequest.self, from: reqData)
        try PBRStudioRenderer.renderPropToFile(request: req)
    }

    /// Native AVFoundation / VideoToolbox MP4 preview proxy transcoder (replaces external `ffmpeg`).
    public static func transcodePreviewVideo(
        srcPhotoPath: String,
        mp4Offset: Int64,
        mp4Length: Int64,
        dstMP4Path: String
    ) async throws {
        let dstURL = URL(fileURLWithPath: dstMP4Path)
        let fm = FileManager.default
        if fm.fileExists(atPath: dstMP4Path) { return }
        try fm.createDirectory(at: dstURL.deletingLastPathComponent(), withIntermediateDirectories: true)

        let rawURL = dstURL.deletingLastPathComponent()
            .appendingPathComponent("raw_\(UUID().uuidString).mp4")
        defer { try? fm.removeItem(at: rawURL) }

        try MotionPhotoParser.extractMP4(from: srcPhotoPath, offset: mp4Offset, length: mp4Length, to: rawURL)

        let asset = AVURLAsset(url: rawURL)
        let preset = AVAssetExportPreset640x480
        guard let session = AVAssetExportSession(asset: asset, presetName: preset)
                ?? AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetMediumQuality) else {
            throw NSError(
                domain: "Yohaku",
                code: 51,
                userInfo: [NSLocalizedDescriptionKey: "Cannot create AVAssetExportSession for preview video"]
            )
        }
        session.shouldOptimizeForNetworkUse = true
        try? fm.removeItem(at: dstURL)
        try await session.export(to: dstURL, as: .mp4)
    }
}

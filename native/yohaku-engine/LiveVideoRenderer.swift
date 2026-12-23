import Foundation
import AVFoundation
import CoreImage
import CoreMedia
import CoreVideo

enum LiveVideoRenderer {

    struct LiveClipState {
        let frameBuffers: [CIImage]
        let startDelaySec: Double

        func frame(at time: Double) -> CIImage {
            let count = frameBuffers.count
            let phase = Int(max(0,time-startDelaySec)*18) % (2*count-2)
            return frameBuffers[phase < count ? phase : 2*count-2-phase]
        }
    }

    static func render(manifest: RenderLiveManifest) async throws {
        let outURL = URL(fileURLWithPath: manifest.outputPath)
        let fm = FileManager.default
        try fm.createDirectory(at: outURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try fm.createDirectory(at: URL(fileURLWithPath: manifest.tempDir), withIntermediateDirectories: true)
        if fm.fileExists(atPath: outURL.path) {
            try fm.removeItem(at: outURL)
        }

        // Ensure even dimensions for H.264/HEVC encoders
        let vw = max(64, (manifest.videoWidth / 2) * 2)
        let vh = max(64, (manifest.videoHeight / 2) * 2)
        let fps = max(15, min(60, manifest.fps))
        let totalFrames = max(15, Int(round(manifest.durationSec * Double(fps))))
        let useHDR = manifest.useHDR

        // Scale the scene manifest to match the video slice resolution precisely!
        let baseTile = manifest.scene.tileRect
        let videoScaleFactor = Double(vw) / max(1.0, baseTile.width)
        let scaledTile = RenderCanvasRect(
            x: baseTile.x * videoScaleFactor,
            y: baseTile.y * videoScaleFactor,
            width: Double(vw),
            height: Double(vh)
        )
        let vExportScale = manifest.scene.exportScale * videoScaleFactor

        let videoScene = RenderSceneManifest(
            styleId: manifest.scene.styleId,
            materialRenderMode: manifest.scene.materialRenderMode,
            arrangement: manifest.scene.arrangement,
            seed: manifest.scene.seed,
            logicalWidth: manifest.scene.logicalWidth,
            logicalHeight: manifest.scene.logicalHeight,
            exportScale: vExportScale,
            tileRect: scaledTile,
            outputPath: manifest.outputPath,
            multiOutputs: nil,
            gainMapOutputPath: nil,
            sdrOutputPath: nil,
            format: "sdr-png",
            quality: 0.92,
            useHDR: useHDR,
            photoAspectMode: manifest.scene.photoAspectMode,
            canvasFrame: manifest.scene.canvasFrame,
            standard: manifest.scene.standard,
            photowall: manifest.scene.photowall,
            atmosphere: manifest.scene.atmosphere,
            film: manifest.scene.film,
            zine: manifest.scene.zine,
            polaroid: manifest.scene.polaroid,
            chromatic: manifest.scene.chromatic,
            postcard: manifest.scene.postcard,
            gallery: manifest.scene.gallery,
            calendar: manifest.scene.calendar,
            tone: manifest.scene.tone,
            stamp: manifest.scene.stamp,
            totalPhotosCount: manifest.scene.totalPhotosCount,
            totalHDRCount: manifest.scene.totalHDRCount,
            totalLiveCount: manifest.scene.totalLiveCount,
            assets: manifest.scene.assets,
            placed: manifest.scene.placed,
            decorations: manifest.scene.decorations
        )

        var assetById: [String: RenderPhotoAsset] = [:]
        for a in videoScene.assets { assetById[a.id] = a }

        // Locate live photos intersecting this video slice
        let tileBounds = CGRect(x: scaledTile.x - 100, y: scaledTile.y - 100, width: scaledTile.width + 200, height: scaledTile.height + 200)
        let intersectingLive: [(RenderPlacedPhoto, RenderPhotoAsset)] = videoScene.placed
            .filter { !$0.hidden }
            .sorted { $0.zIndex < $1.zIndex }
            .compactMap { p in
                guard let a = assetById[p.photoId], a.isLive else { return nil }
                let ow = p.width * vExportScale
                let oh = p.height * vExportScale
                let diag = hypot(ow, oh) * 0.6
                let r = CGRect(x: p.x * vExportScale - diag, y: p.y * vExportScale - diag, width: diag * 2, height: diag * 2)
                return r.intersects(tileBounds) ? (p, a) : nil
            }

        let workingCtx = HDRCompositor.sharedContext
        let baseExtent = CGRect(x:0,y:0,width:vw,height:vh)
        var liveClips: [String:LiveClipState] = [:]
        let tempDirURL = URL(fileURLWithPath: manifest.tempDir)

        // Budget decoded pixels across the slice, never omit a clip to save memory.
        let area = intersectingLive.reduce(0.0) { sum, pair in
            sum + pair.0.width * pair.0.height * vExportScale * vExportScale
        }
        let frameLimit = min(45, Int(ceil(manifest.durationSec * 18)) + 1)
        let cacheScale = min(1, sqrt(150_000_000 / max(1, area * Double(frameLimit))))
        for (idx, (placed, asset)) in intersectingLive.enumerated() {
            guard let offset = asset.mp4Offset, let len = asset.mp4Length else { continue }
            let mp4URL = tempDirURL.appendingPathComponent("clip_\(asset.id).mp4")
            do {
                try MotionPhotoParser.extractMP4(from: asset.filePath, offset: offset, length: len, to: mp4URL)
            } catch {
                continue
            }

            let outerW = CGFloat(placed.width * vExportScale)
            let outerH = CGFloat(placed.height * vExportScale)
            let frameId: String = {
                if videoScene.styleId == "gallery" { return "galleryMat" }
                if videoScene.styleId == "photowall" { return placed.frameOverride ?? videoScene.photowall.frame }
                if videoScene.styleId == "polaroid" { return "polaroid" }
                return "borderless"
            }()
            let borderScale = videoScene.styleId == "photowall"
                ? videoScene.photowall.frameBorderWidth
                : videoScene.styleId == "gallery" ? (videoScene.gallery?.matWidth ?? 1.05) : ((videoScene.polaroid?.format ?? "mini") == "wide" ? 0.85 : 1.08)
            var innerRect = ProceduralMaterials.computeInnerPhotoRect(outerW: Double(outerW), outerH: Double(outerH), frame: frameId, borderScale: borderScale)
            if videoScene.styleId == "postcard" || (videoScene.styleId == "film" && videoScene.film.style == "slideMount") {
                let postcard = videoScene.styleId == "postcard"
                let ins = min(outerW, outerH)*0.055
                innerRect = CGRect(x:0,y:0,width:outerW,height:outerH).insetBy(dx: postcard ? ins : outerW*0.11, dy: postcard ? ins : outerH*0.13)
            }
            let bw = videoScene.styleId == "standard" ? CGFloat(videoScene.standard.borderWidth * vExportScale) : 0
            let targetInnerW = max(2, innerRect.width - bw * 2)
            let targetInnerH = max(2, innerRect.height - bw * 2)

            let cornerR: CGFloat = videoScene.styleId == "standard"
                ? (videoScene.standard.tileShape == "circle" ? min(targetInnerW,targetInnerH)*0.5 :
                   videoScene.standard.tileShape == "rounded" ? min(targetInnerW,targetInnerH)*0.14 :
                   CGFloat(max(0, videoScene.standard.cornerRadius * vExportScale - Double(bw))))
                : (videoScene.styleId == "chromatic" ? CGFloat((videoScene.chromatic?.cornerRadius ?? 0) * vExportScale) : 0) 
            // Decode small sized frames matching the live video slot resolution (massive speed & RAM win!)
            let cacheW = max(2, (targetInnerW * cacheScale).rounded())
            let cacheH = max(2, (targetInnerH * cacheScale).rounded())
            let frames = await decodeClipFrames(
                url: mp4URL,
                targetWidth: cacheW,
                targetHeight: cacheH,
                cropX: placed.cropX,
                cropY: placed.cropY,
                cropZoom: placed.cropZoom,
                tone: placed.photoTone ?? videoScene.tone,
                blur: videoScene.styleId == "standard" ? videoScene.standard.edgeBlur ?? 0 : 0, corner:cornerR * cacheScale,
                maxFrames: frameLimit
            )
            if frames.count < 2 { continue }

            // Compute choreography start delay
            let normX = max(0, min(1, placed.x / max(1, videoScene.logicalWidth)))
            let normY = max(0, min(1, placed.y / max(1, videoScene.logicalHeight)))
            let startDelay: Double
            switch manifest.choreography {
            case "wave":
                startDelay = (normX * 0.65 + normY * 0.35) * min(1.4, manifest.durationSec * 0.45)
            case "twinkle":
                var rng = ProceduralMaterials.RNG(seed: placed.decorSeed ?? UInt32(idx &* 2654435761))
                startDelay = rng.next() * max(0.2, manifest.durationSec * 0.55)
            default:
                startDelay = 0.0
            }

            liveClips[asset.id] = LiveClipState(frameBuffers:frames,startDelaySec:startDelay)
        }

        let stack = HDRCompositor.Playback(clips:Set(liveClips.keys))
        _ = HDRCompositor.renderLayers(manifest:videoScene,playback:stack)

        // Configure AVAssetWriter (10-bit HEVC PQ/HLG HDR or H.264/HEVC SDR)
        let ext = outURL.pathExtension.lowercased()
        let fileType: AVFileType = ext == "mov" ? .mov : .mp4
        let writer = try AVAssetWriter(outputURL: outURL, fileType: fileType)

        let videoSettings: [String: Any]
        let pixelFormat: OSType
        let outputColorSpace: CGColorSpace

        if useHDR {
            let isHLG = manifest.transfer == "hlg"
            pixelFormat = kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange
            outputColorSpace = isHLG
                ? CGColorSpace(name: CGColorSpace.itur_2100_HLG)!
                : CGColorSpace(name: CGColorSpace.itur_2100_PQ)!
            videoSettings = [
                AVVideoCodecKey: AVVideoCodecType.hevc,
                AVVideoWidthKey: vw,
                AVVideoHeightKey: vh,
                AVVideoColorPropertiesKey: [
                    AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_2020,
                    AVVideoTransferFunctionKey: isHLG ? AVVideoTransferFunction_ITU_R_2100_HLG : AVVideoTransferFunction_SMPTE_ST_2084_PQ,
                    AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_2020,
                ],
                AVVideoCompressionPropertiesKey: [
                    AVVideoAverageBitRateKey: max(12_000_000, Int(Double(vw * vh) * 4.5)),
                    AVVideoExpectedSourceFrameRateKey: fps,
                    AVVideoProfileLevelKey: "HEVC_Main10_AutoLevel",
                ],
            ]
        } else {
            pixelFormat = kCVPixelFormatType_32BGRA
            outputColorSpace = CGColorSpace(name: CGColorSpace.itur_709)!
            videoSettings = [
                AVVideoCodecKey: AVVideoCodecType.h264,
                AVVideoColorPropertiesKey: [
                    AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                    AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                    AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
                ],
                AVVideoWidthKey: vw,
                AVVideoHeightKey: vh,
                AVVideoCompressionPropertiesKey: [
                    AVVideoAverageBitRateKey: max(8_000_000, Int(Double(vw * vh) * 3.0)),
                    AVVideoExpectedSourceFrameRateKey: fps,
                ],
            ]
        }

        let input = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: input,
            sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: pixelFormat,
                kCVPixelBufferWidthKey as String: vw,
                kCVPixelBufferHeightKey as String: vh,
                kCVPixelBufferMetalCompatibilityKey as String: true,
            ]
        )
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? NSError(domain:"Yohaku",code:61) }
        writer.startSession(atSourceTime: .zero)

        for frameIdx in 0..<totalFrames {
            try autoreleasepool {
                while !input.isReadyForMoreMediaData {
                    guard writer.status == .writing else { throw writer.error ?? NSError(domain:"Yohaku",code:62) }
                    Thread.sleep(forTimeInterval: 0.004)
                }
                guard let pool = adaptor.pixelBufferPool else { throw NSError(domain:"Yohaku",code:63) }
                var pbOut: CVPixelBuffer?
                guard CVPixelBufferPoolCreatePixelBuffer(nil, pool, &pbOut) == kCVReturnSuccess,
                      let pb = pbOut else { throw NSError(domain:"Yohaku",code:64) }

                let tSec = Double(frameIdx) / Double(fps)
                // Only decoded IDs have a window. Failed clips keep their original still layer.
                var composed = stack.frame { id in liveClips[id]!.frame(at:tSec) }

                // Linear adjustment before the output transfer function. Still gain maps are untouched.
                if let ev = manifest.playbackEV, ev != 0 {
                    composed = composed.applyingFilter("CIExposureAdjust", parameters: [kCIInputEVKey: max(-1,min(1,ev))])
                }
                workingCtx.render(
                    composed,
                    to: pb,
                    bounds: baseExtent,
                    colorSpace: outputColorSpace
                )
                let pts = CMTime(value: CMTimeValue(frameIdx), timescale: CMTimeScale(fps))
                guard adaptor.append(pb, withPresentationTime: pts) else {
                    throw writer.error ?? NSError(domain:"Yohaku",code:65)
                }
            }
        }

        input.markAsFinished()
        await writer.finishWriting()
        if writer.status != .completed {
            throw writer.error ?? NSError(domain: "Yohaku", code: 60, userInfo: [NSLocalizedDescriptionKey: "AVAssetWriter failed encoding live video"])
        }
        if let path = manifest.reportPath {
            let report = ["animated": liveClips.count, "candidates": intersectingLive.count]
            try JSONEncoder().encode(report).write(to: URL(fileURLWithPath:path))
        }
    }

    /// Decodes video frames with `preferredTransform` applied (CRITICAL for Xiaomi 17 Ultra portrait-coded videos!)
    private static func decodeClipFrames(
        url: URL,
        targetWidth: CGFloat,
        targetHeight: CGFloat,
        cropX: Double,
        cropY: Double,
        cropZoom: Double,
        tone: RenderToneConfig, blur: Double, corner: CGFloat,
        maxFrames: Int
    ) async -> [CIImage] {
        let asset = AVURLAsset(url: url)
        guard let track = try? await asset.loadTracks(withMediaType: .video).first else { return [] }
        let preferred = (try? await track.load(.preferredTransform)) ?? .identity

        guard let reader = try? AVAssetReader(asset: asset) else { return [] }
        let outputSettings: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
        ]
        let trackOut = AVAssetReaderTrackOutput(track: track, outputSettings: outputSettings)
        trackOut.alwaysCopiesSampleData = false
        reader.add(trackOut)
        guard reader.startReading() else { return [] }

        var rawFrames: [CIImage] = []
        let ctx = HDRCompositor.sharedContext
        let targetRect = CGRect(x: 0, y: 0, width: targetWidth, height: targetHeight)
        var skipCounter = 0

        while let sb = trackOut.copyNextSampleBuffer() {
            // Subsample slightly if source clip is > 30fps or > maxFrames
            if skipCounter % 2 != 0 && rawFrames.count >= 8 {
                skipCounter += 1
                continue
            }
            skipCounter += 1
            autoreleasepool {
                guard let pb = CMSampleBufferGetImageBuffer(sb) else { return }
                var img = CIImage(cvPixelBuffer: pb)
                // Track matrices are y-down, Core Image is y-up. Conjugate by
                // the y flip before re-origining, or quarter turns play upside down.
                if !preferred.isIdentity {
                    let orientation = CGAffineTransform(a: preferred.a, b: -preferred.b,
                        c: -preferred.c, d: preferred.d, tx: 0, ty: 0)
                    img = img.transformed(by: orientation)
                    img = img.transformed(by: CGAffineTransform(translationX: -img.extent.minX, y: -img.extent.minY))
                }
                var fitted = HDRCompositor.fitCover(
                    source: img,
                    targetWidth: targetWidth,
                    targetHeight: targetHeight,
                    cropX: cropX,
                    cropY: cropY,
                    cropZoom: cropZoom
                )
                fitted = HDRCompositor.applyToneFilter(to: fitted, tone: tone, isHDR: false)
                fitted = HDRCompositor.edgeFocus(fitted, amount:blur, corner:corner)
                fitted = HDRCompositor.photoGrain(fitted, amount: tone.grain ?? 0)
                // Materialize small CGImage so AVAssetReader CVPixelBuffer pool doesn't stall
                if let cg = ctx.createCGImage(fitted, from: targetRect, format: .RGBA8, colorSpace: HDRCompositor.displayP3) {
                    rawFrames.append(CIImage(cgImage: cg))
                }
            }
            if rawFrames.count >= maxFrames { break }
        }
        reader.cancelReading()
        return rawFrames
    }
}

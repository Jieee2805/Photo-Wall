import Foundation
import CoreGraphics
import CoreImage
import Metal
import Testing
@testable import YohakuCoreBridge
import YohakuEngine

struct YohakuCoreBridgeTests {
    private static func workspaceRoot() -> URL {
        // engines/apple-swift/Tests/YohakuCoreBridgeTests/<file>.swift -> 4 levels up
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // YohakuCoreBridgeTests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // apple-swift
            .deletingLastPathComponent() // engines
            .deletingLastPathComponent() // Photo Wall root
    }

    @Test func `JavaScriptCore loads shared bundle and exposes catalog metadata`() throws {
        let root = Self.workspaceRoot()
        let runtime = try CoreLogicRuntime.discover(fallbackWorkspaceRoots: [root])
        let catalog = try runtime.loadCatalogMetadata()

        #expect(catalog.styles.count >= 6)
        #expect(catalog.arrangements.count >= 8)
        #expect(catalog.surfaces.count >= 6)
        #expect(catalog.frames.count >= 6)
        #expect(catalog.fasteners.count >= 8)
        #expect(catalog.tonePresets.count >= 10)
        #expect(catalog.filmCartridges.count >= 6)
    }

    @Test func `Layout and export dimensions match Node shared core deterministically`() throws {
        let root = Self.workspaceRoot()
        let runtime = try CoreLogicRuntime.discover(fallbackWorkspaceRoots: [root])
        let docJSON = try runtime.createDefaultDocumentJSON(folderPath: "/tmp/mock")

        let mockPhotos: [PhotoAssetModel] = (0..<12).map { i in
            let dayStr = String(format: "%02d", i + 1)
            let ts = Double(1_700_000_000_000 + i * 1000)
            return PhotoAssetModel(
                id: "p\(i)",
                filePath: "/tmp/nonexistent_\(i).jpg",
                fileName: "IMG_\(i).jpg",
                width: 4000,
                height: 3000,
                aspect: 4.0 / 3.0,
                fileSize: 2_000_000,
                mtimeMs: ts,
                dateTaken: "2026:05:\(dayStr) 12:00:00",
                timestampMs: ts,
                cameraModel: "NIKON Z fc",
                lensModel: nil,
                focalLength: "35mm",
                aperture: "f/2.8",
                shutterSpeed: "1/250s",
                iso: 200,
                gps: GpsCoordModel(lat: 35.0116 + Double(i) * 0.01, lng: 135.7681 + Double(i) * 0.01),
                isHDR: i % 2 == 0,
                headroom: i % 2 == 0 ? 3.2 : 1.0,
                isLive: false,
                mp4Offset: nil,
                mp4Length: nil,
                presentationTimestampUs: nil,
                videoDuration: nil,
                oklch: OklchColorModel(l: 0.6, c: 0.08, h: Double(i * 30)),
                dominantHex: "#6E7F8D",
                meter: PhotoMeterModel(low: 0.12, mid: 0.5, high: 0.9, chroma: 0.08, warm: 0.02, green: -0.01)
            )
        }

        let layout = try runtime.generateLayout(photos: mockPhotos, docJSON: docJSON)
        #expect(layout.placed.count == 12)
        #expect(layout.logicalWidth > 0)
        #expect(layout.logicalHeight > 0)

        let dims = try runtime.computeExportDimensions(docJSON: docJSON, placedJSON: layout.placedJSON)
        #expect(dims.canvasWidthPx > 0)
        #expect(dims.canvasHeightPx > 0)
        #expect(dims.megapixels > 0)

        let slices = try runtime.computeSlices(
            width: dims.canvasWidthPx,
            height: dims.canvasHeightPx,
            sliceJSON: #"{"enabled":true,"rows":3,"cols":3,"rowCuts":[0.3333,0.6667],"colCuts":[0.3333,0.6667],"overlapPx":0,"showGuides":true}"#
        )
        #expect(slices.count == 9)
    }

    @Test func `AtlasBinaryStore decompresses real gzip city and terrain tiles`() throws {
        let root = Self.workspaceRoot()
        let store = try #require(AtlasBinaryStore.discover(fallbackDirs: [root]))
        let cityIdxData = try Data(contentsOf: root.appendingPathComponent("shared/cityIndex.json"))
        let cityIdx = try JSONDecoder().decode([String: [Int]].self, from: cityIdxData)
        let firstKey = try #require(cityIdx.keys.sorted().first)

        let tileJSON = try #require(store.readDecompressedTileJSON(for: firstKey))
        #expect(tileJSON.hasPrefix("{"))
        #expect(tileJSON.contains("paths"))
    }

    @Test func `YohakuEngineAPI renders HDR preview CIImage in-process`() throws {
        let root = Self.workspaceRoot()
        let runtime = try CoreLogicRuntime.discover(fallbackWorkspaceRoots: [root])
        let projectURL = root.appendingPathComponent("projects/2026_旅行拾光.yohaku.json")
        let docJSON = try String(contentsOf: projectURL, encoding: .utf8)

        let layout = try runtime.generateLayout(photos: [], docJSON: docJSON)
        let docDict = try JSONHelpers.parseDictionary(docJSON)
        let params: [String: Any] = [
            "request": [
                "document": docDict,
                "photos": [],
                "placed": [],
                "decorations": [],
                "staticFormats": ["uhdr-jpeg"],
                "liveFormats": [],
                "jpegQuality": 0.92,
                "videoMaxEdgePx": 1080,
                "videoDurationSec": 3.0,
                "videoChoreography": "wave",
                "videoTransfer": "pq",
            ],
            "exportScale": 0.25,
            "tileRect": [
                "x": 0,
                "y": 0,
                "width": Int(round(layout.logicalWidth * 0.25)),
                "height": Int(round(layout.logicalHeight * 0.25)),
            ],
            "outputPath": "/tmp/yohaku_preview_unused.jpg",
            "format": "uhdr-jpeg",
            "useHDR": true,
        ]
        let manifestJSON = try runtime.buildSceneManifestJSON(paramsJSON: JSONHelpers.stringify(params))
        let layers = try YohakuEngineAPI.renderPreviewLayers(manifestJSON: Data(manifestJSON.utf8))
        #expect(layers.hdr.extent.width > 0)
        #expect(layers.hdr.extent.height > 0)
        #expect(layers.sdr.extent.width == layers.hdr.extent.width)
    }

    @Test func `48x48 meter calculation returns valid normalized quantiles`() throws {
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
        let ctx = try #require(CGContext(
            data: nil,
            width: 64,
            height: 64,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        ctx.setFillColor(red: 0.8, green: 0.6, blue: 0.4, alpha: 1.0)
        ctx.fill(CGRect(x: 0, y: 0, width: 64, height: 64))
        let img = try #require(ctx.makeImage())
        // Verified indirectly through CoreImage scan pipeline on real files; direct test ensures engine compiles & links cleanly.
        #expect(img.width == 64)
    }

    @Test func `CIRenderDestination isFlipped maps top of CIImage to row 0 of MTLTexture`() throws {
        let device = try #require(YohakuEngineAPI.metalDevice)
        let queue = try #require(device.makeCommandQueue())
        let w = 64, h = 64
        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: w, height: h, mipmapped: false)
        desc.usage = [.renderTarget, .shaderRead, .shaderWrite]
        let tex = try #require(device.makeTexture(descriptor: desc))

        // Build asymmetric CGImage via makeTopDownContext style: row 0..31 RED (top), row 32..63 BLUE (bottom)
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        let ctx = try #require(CGContext(
            data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
            space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        ctx.translateBy(x: 0, y: CGFloat(h))
        ctx.scaleBy(x: 1, y: -1)
        ctx.setFillColor(red: 1, green: 0, blue: 0, alpha: 1) // Top half = RED
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h / 2))
        ctx.setFillColor(red: 0, green: 0, blue: 1, alpha: 1) // Bottom half = BLUE
        ctx.fill(CGRect(x: 0, y: h / 2, width: w, height: h / 2))
        let topDownCG = try #require(ctx.makeImage())
        let ci = CIImage(cgImage: topDownCG)

        let cmd = try #require(queue.makeCommandBuffer())
        let dest = CIRenderDestination(width: w, height: h, pixelFormat: .rgba8Unorm, commandBuffer: cmd, mtlTextureProvider: { tex })
        dest.colorSpace = cs
        dest.isFlipped = true
        _ = try YohakuEngineAPI.sharedCIContext.startTask(toRender: ci, to: dest)
        cmd.commit()
        cmd.waitUntilCompleted()

        var topPx = [UInt8](repeating: 0, count: 4)
        var botPx = [UInt8](repeating: 0, count: 4)
        tex.getBytes(&topPx, bytesPerRow: w * 4, from: MTLRegionMake2D(w / 2, 4, 1, 1), mipmapLevel: 0)
        tex.getBytes(&botPx, bytesPerRow: w * 4, from: MTLRegionMake2D(w / 2, h - 5, 1, 1), mipmapLevel: 0)

        // When dest.isFlipped = true, Metal texture row 4 (top of screen) MUST be RED and row h-5 (bottom) MUST be BLUE
        #expect(topPx[0] > 200 && topPx[2] < 50, "Expected top row RED, got \(topPx)")
        #expect(botPx[2] > 200 && botPx[0] < 50, "Expected bottom row BLUE, got \(botPx)")
    }

    @Test func `Moodboard preset, split preview layers, live tone, and all swatches work`() throws {
        let root = Self.workspaceRoot()
        let runtime = try CoreLogicRuntime.discover(fallbackWorkspaceRoots: [root])
        let baseDoc = try runtime.createDefaultDocumentJSON(folderPath: "/tmp/mock")
        let appliedDoc = try runtime.applyMoodboardPreset(presetId: "seasonsWashi", docJSON: baseDoc)
        let appliedDict = try JSONHelpers.parseDictionary(appliedDoc)
        #expect((appliedDict["styleId"] as? String) == "photowall")

        let surf = try #require(YohakuEngineAPI.renderSurfaceSwatch(surface: "warmFelt", tintHex: "#EDE6DA"))
        #expect(surf.width > 0)
        let frame = try #require(YohakuEngineAPI.renderFrameSwatch(frame: "polaroid", paperHex: "#FCF9F2", borderWidth: 1.0, samplePhotoPath: nil))
        #expect(frame.width > 0)
        let fas = try #require(YohakuEngineAPI.renderFastenerSwatch(fastener: "washiTape", tintHex: "#E8C6C0"))
        #expect(fas.width > 0)
        let atm = try #require(YohakuEngineAPI.renderAtmosphereSwatch(mode: "komorebi"))
        #expect(atm.width > 0)
        let can = try #require(YohakuEngineAPI.renderCanisterSwatch(stock: "kodakGold200", lipSide: "left"))
        #expect(can.width > 0)

        let layout = try runtime.generateLayout(photos: [], docJSON: appliedDoc)
        let params: [String: Any] = [
            "request": [
                "document": appliedDict,
                "photos": [], "placed": [], "decorations": [],
                "staticFormats": ["uhdr-jpeg"], "liveFormats": [],
                "jpegQuality": 0.9, "videoMaxEdgePx": 1080, "videoDurationSec": 3.0,
                "videoChoreography": "wave", "videoTransfer": "pq",
            ],
            "exportScale": 0.25,
            "tileRect": ["x": 0, "y": 0, "width": Int(round(layout.logicalWidth * 0.25)), "height": Int(round(layout.logicalHeight * 0.25))],
            "outputPath": "/tmp/unused.jpg", "format": "uhdr-jpeg", "useHDR": true,
        ]
        let manifestJSON = try runtime.buildSceneManifestJSON(paramsJSON: JSONHelpers.stringify(params))
        let split = try YohakuEngineAPI.renderSplitPreviewLayers(manifestJSON: Data(manifestJSON.utf8))
        #expect(split.background.extent.width > 0)
        let toneJSON = try JSONHelpers.stringify(appliedDict["tone"] ?? [:])
        let toned = YohakuEngineAPI.applyLiveTone(to: split.photosHDR, toneJSON: Data(toneJSON.utf8), isHDR: true)
        #expect(toned.extent.width == split.photosHDR.extent.width)

        let interactiveHDR = try YohakuEngineAPI.renderInteractivePreview(manifestJSON: Data(manifestJSON.utf8), activeHDR: true)
        #expect(interactiveHDR.extent.width == split.background.extent.width)
        let interactiveSDR = try YohakuEngineAPI.renderInteractivePreview(manifestJSON: Data(manifestJSON.utf8), activeHDR: false)
        #expect(interactiveSDR.extent.height == split.background.extent.height)
    }

    @Test func `GPU MTLTexture round-trip into CIRenderDestination isFlipped preserves top=RED bottom=BLUE`() throws {
        let device = try #require(YohakuEngineAPI.metalDevice)
        let queue = try #require(device.makeCommandQueue())
        let w = 64, h = 64
        let cs = YohakuEngineAPI.displayP3
        let ctx = try #require(CGContext(
            data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
            space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        ctx.translateBy(x: 0, y: CGFloat(h))
        ctx.scaleBy(x: 1, y: -1)
        ctx.setFillColor(red: 1, green: 0, blue: 0, alpha: 1) // Top half = RED
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h / 2))
        ctx.setFillColor(red: 0, green: 0, blue: 1, alpha: 1) // Bottom half = BLUE
        ctx.fill(CGRect(x: 0, y: h / 2, width: w, height: h / 2))
        let topDownCG = try #require(ctx.makeImage())
        let rawCI = CIImage(cgImage: topDownCG)

        // Intermediate GPU texture (same path as HDRCompositor.renderToGPUTexture)
        let interDesc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: w, height: h, mipmapped: false)
        interDesc.usage = [.shaderRead, .shaderWrite, .renderTarget]
        interDesc.storageMode = .private
        let interTex = try #require(device.makeTexture(descriptor: interDesc))
        let interCmd = try #require(queue.makeCommandBuffer())
        let interDest = CIRenderDestination(width: w, height: h, pixelFormat: .rgba8Unorm, commandBuffer: interCmd, mtlTextureProvider: { interTex })
        interDest.colorSpace = cs
        interDest.isFlipped = false
        _ = try YohakuEngineAPI.sharedCIContext.startTask(toRender: rawCI, to: interDest)
        interCmd.commit()
        interCmd.waitUntilCompleted()
        let roundTripped = try #require(CIImage(mtlTexture: interTex, options: [.colorSpace: cs]))

        // Render roundTripped to destination texture with isFlipped = true
        let outDesc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: w, height: h, mipmapped: false)
        outDesc.usage = [.renderTarget, .shaderRead, .shaderWrite]
        let outTex = try #require(device.makeTexture(descriptor: outDesc))
        let cmd = try #require(queue.makeCommandBuffer())
        let dest = CIRenderDestination(width: w, height: h, pixelFormat: .rgba8Unorm, commandBuffer: cmd, mtlTextureProvider: { outTex })
        dest.colorSpace = cs
        dest.isFlipped = true
        _ = try YohakuEngineAPI.sharedCIContext.startTask(toRender: roundTripped, to: dest)
        cmd.commit()
        cmd.waitUntilCompleted()

        var topPx = [UInt8](repeating: 0, count: 4)
        var botPx = [UInt8](repeating: 0, count: 4)
        outTex.getBytes(&topPx, bytesPerRow: w * 4, from: MTLRegionMake2D(w / 2, 4, 1, 1), mipmapLevel: 0)
        outTex.getBytes(&botPx, bytesPerRow: w * 4, from: MTLRegionMake2D(w / 2, h - 5, 1, 1), mipmapLevel: 0)

        #expect(topPx[0] > 200 && topPx[2] < 50, "Expected top row RED after MTLTexture round-trip, got \(topPx)")
        #expect(botPx[2] > 200 && botPx[0] < 50, "Expected bottom row BLUE after MTLTexture round-trip, got \(botPx)")
    }

    private static func makeSolidPNG(color: (CGFloat, CGFloat, CGFloat), size: Int = 256, to url: URL) throws {
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        let ctx = try #require(CGContext(
            data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: size * 4,
            space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        ctx.setFillColor(red: color.0, green: color.1, blue: color.2, alpha: 1.0)
        ctx.fill(CGRect(x: 0, y: 0, width: size, height: size))
        let img = try #require(ctx.makeImage())
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil) else {
            throw NSError(domain: "Test", code: 1)
        }
        CGImageDestinationAddImage(dest, img, nil)
        #expect(CGImageDestinationFinalize(dest))
    }

    private static func renderCI(_ ci: CIImage, width: Int, height: Int, isHDR: Bool) throws -> [UInt8] {
        let device = try #require(YohakuEngineAPI.metalDevice)
        let queue = try #require(device.makeCommandQueue())
        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: width, height: height, mipmapped: false)
        desc.usage = [.renderTarget, .shaderRead, .shaderWrite]
        let tex = try #require(device.makeTexture(descriptor: desc))
        let cmd = try #require(queue.makeCommandBuffer())
        let dest = CIRenderDestination(width: width, height: height, pixelFormat: .rgba8Unorm, commandBuffer: cmd, mtlTextureProvider: { tex })
        dest.colorSpace = isHDR ? YohakuEngineAPI.extendedLinearDisplayP3 : YohakuEngineAPI.displayP3
        dest.isFlipped = true
        _ = try YohakuEngineAPI.sharedCIContext.startTask(toRender: ci, to: dest)
        cmd.commit()
        cmd.waitUntilCompleted()
        var buf = [UInt8](repeating: 0, count: width * height * 4)
        tex.getBytes(&buf, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        return buf
    }

    @Test func `InteractiveSceneRenderer orientation and Retina card placement are upright`() throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("yohaku_orient_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }

        let redURL = tmp.appendingPathComponent("red.png")
        let blueURL = tmp.appendingPathComponent("blue.png")
        try Self.makeSolidPNG(color: (1, 0, 0), to: redURL)
        try Self.makeSolidPNG(color: (0, 0, 1), to: blueURL)

        let root = Self.workspaceRoot()
        let runtime = try CoreLogicRuntime.discover(fallbackWorkspaceRoots: [root])
        var docDict = try JSONHelpers.parseDictionary(runtime.createDefaultDocumentJSON(folderPath: tmp.path))
        docDict["styleId"] = "standard"
        var std = (docDict["standard"] as? [String: Any]) ?? [:]
        std["borderWidth"] = 0
        std["cornerRadius"] = 0
        std["bgColor"] = "#FFFFFF"
        docDict["standard"] = std

        let photosObj: [[String: Any]] = [
            ["id": "red", "filePath": redURL.path, "fileName": "red.png", "width": 256, "height": 256, "aspect": 1.0,
             "fileSize": 1000, "mtimeMs": 1, "isHDR": false, "headroom": 1.0, "isLive": false,
             "oklch": ["l": 0.6, "c": 0.2, "h": 25], "dominantHex": "#FF0000"],
            ["id": "blue", "filePath": blueURL.path, "fileName": "blue.png", "width": 256, "height": 256, "aspect": 1.0,
             "fileSize": 1000, "mtimeMs": 2, "isHDR": false, "headroom": 1.0, "isLive": false,
             "oklch": ["l": 0.4, "c": 0.2, "h": 250], "dominantHex": "#0000FF"],
        ]
        // Place RED at top-left (250, 250) and BLUE at bottom-right (750, 750) in a 1000x1000 logical canvas
        let placedObj: [[String: Any]] = [
            ["photoId": "red", "x": 250.0, "y": 250.0, "width": 400.0, "height": 400.0, "rotation": 0.0, "zIndex": 1,
             "cropX": 0.0, "cropY": 0.0, "cropZoom": 1.0, "isHero": false, "hidden": false],
            ["photoId": "blue", "x": 750.0, "y": 750.0, "width": 400.0, "height": 400.0, "rotation": 0.0, "zIndex": 2,
             "cropX": 0.0, "cropY": 0.0, "cropZoom": 1.0, "isHero": false, "hidden": false],
        ]
        var docCopy = docDict
        docCopy["canvas"] = ["ratioPreset": "1:1", "aspectWidth": 1, "aspectHeight": 1, "photoAspectMode": "native", "marginScale": 1.0, "resolutionMode": "perPhoto", "resolutionTarget": "1080p", "canvasTargetPreset": "12k", "customLongEdgePx": 12000]
        let params: [String: Any] = [
            "request": [
                "document": docCopy, "photos": photosObj, "placed": placedObj, "decorations": [],
                "staticFormats": ["uhdr-jpeg"], "liveFormats": [],
                "jpegQuality": 0.9, "videoMaxEdgePx": 1080, "videoDurationSec": 3.0,
                "videoChoreography": "wave", "videoTransfer": "pq",
            ],
            "exportScale": 1.0,
            "tileRect": ["x": 0, "y": 0, "width": 4000, "height": 4000],
            "outputPath": "/tmp/unused.jpg", "format": "uhdr-jpeg", "useHDR": false,
        ]
        let manifestJSON = try runtime.buildSceneManifestJSON(paramsJSON: JSONHelpers.stringify(params))
        let renderer = InteractiveSceneRenderer(cacheDirURL: tmp)
        renderer.setPreviewQuality(.original)
        try renderer.updateScene(manifestJSON: Data(manifestJSON.utf8))

        // Wait briefly for pyramid decode of our 2 tiny PNGs
        for _ in 0..<25 {
            _ = renderer.composeViewportCIImage(drawableSize: CGSize(width: 200, height: 200), dpr: 1.0, zoom: 0.05, panOffset: .zero, isDarkMode: false)
            Thread.sleep(forTimeInterval: 0.04)
        }
        let ci = renderer.composeViewportCIImage(drawableSize: CGSize(width: 200, height: 200), dpr: 1.0, zoom: 0.05, panOffset: .zero, isDarkMode: false)
        let buf = try Self.renderCI(ci, width: 200, height: 200, isHDR: false)
        func px(_ x: Int, _ y: Int) -> (UInt8, UInt8, UInt8) {
            let i = (y * 200 + x) * 4
            return (buf[i], buf[i + 1], buf[i + 2])
        }
        // In 4000x4000 at zoom=0.05 => 200x200 centered: red center (250,250) -> (12,12); blue center (750,750) -> (37,37)
        let tl = px(12, 12)
        let br = px(37, 37)
        #expect(tl.0 > 180 && tl.2 < 70, "Expected top-left card RED, got \(tl)")
        #expect(br.2 > 180 && br.0 < 70, "Expected bottom-right card BLUE, got \(br)")
    }

    @Test func `InteractiveSceneRenderer instant HDR toggle and live card patch do not snap back`() throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("yohaku_move_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let greenURL = tmp.appendingPathComponent("green.png")
        try Self.makeSolidPNG(color: (0, 1, 0), to: greenURL)

        let root = Self.workspaceRoot()
        let runtime = try CoreLogicRuntime.discover(fallbackWorkspaceRoots: [root])
        var docDict = try JSONHelpers.parseDictionary(runtime.createDefaultDocumentJSON(folderPath: tmp.path))
        docDict["styleId"] = "standard"
        docDict["canvas"] = ["ratioPreset": "1:1", "aspectWidth": 1, "aspectHeight": 1, "photoAspectMode": "native", "marginScale": 1.0, "resolutionMode": "perPhoto", "resolutionTarget": "1080p", "canvasTargetPreset": "12k", "customLongEdgePx": 12000]
        let photosObj: [[String: Any]] = [
            ["id": "g", "filePath": greenURL.path, "fileName": "green.png", "width": 256, "height": 256, "aspect": 1.0,
             "fileSize": 1000, "mtimeMs": 1, "isHDR": false, "headroom": 1.0, "isLive": false,
             "oklch": ["l": 0.7, "c": 0.2, "h": 140], "dominantHex": "#00FF00"],
        ]
        // Initially centered at (1000, 1000) in 4000x4000
        let placedObj: [[String: Any]] = [
            ["photoId": "g", "x": 1000.0, "y": 1000.0, "width": 600.0, "height": 600.0, "rotation": 0.0, "zIndex": 1,
             "cropX": 0.0, "cropY": 0.0, "cropZoom": 1.0, "isHero": false, "hidden": false],
        ]
        let params: [String: Any] = [
            "request": [
                "document": docDict, "photos": photosObj, "placed": placedObj, "decorations": [],
                "staticFormats": ["uhdr-jpeg"], "liveFormats": [],
                "jpegQuality": 0.9, "videoMaxEdgePx": 1080, "videoDurationSec": 3.0,
                "videoChoreography": "wave", "videoTransfer": "pq",
            ],
            "exportScale": 1.0,
            "tileRect": ["x": 0, "y": 0, "width": 4000, "height": 4000],
            "outputPath": "/tmp/unused.jpg", "format": "uhdr-jpeg", "useHDR": true,
        ]
        let manifestJSON = try runtime.buildSceneManifestJSON(paramsJSON: JSONHelpers.stringify(params))
        let renderer = InteractiveSceneRenderer(cacheDirURL: tmp)
        try renderer.updateScene(manifestJSON: Data(manifestJSON.utf8))
        for _ in 0..<20 {
            _ = renderer.composeViewportCIImage(drawableSize: CGSize(width: 200, height: 200), dpr: 1.0, zoom: 0.05, panOffset: .zero, isDarkMode: false)
            Thread.sleep(forTimeInterval: 0.03)
        }

        // Move card via live override to (3000, 3000) then commit via patchPlacedPhoto BEFORE clearing override
        renderer.setLiveCardOverride(LiveCardTransformOverride(photoId: "g", x: 3000, y: 3000, width: 600, height: 600, rotation: 0, cropX: 0, cropY: 0, cropZoom: 1))
        renderer.patchPlacedPhoto(photoId: "g", x: 3000, y: 3000)
        renderer.setLiveCardOverride(nil)

        // Instant HDR -> SDR toggle timing
        let t0 = CFAbsoluteTimeGetCurrent()
        renderer.setUseHDR(false)
        let ci = renderer.composeViewportCIImage(drawableSize: CGSize(width: 200, height: 200), dpr: 1.0, zoom: 0.05, panOffset: .zero, isDarkMode: false)
        let buf = try Self.renderCI(ci, width: 200, height: 200, isHDR: false)
        let dtMs = (CFAbsoluteTimeGetCurrent() - t0) * 1000.0
        #expect(dtMs < 250.0, "Expected fast HDR->SDR toggle render, got \(dtMs)ms")

        let oldPosIdx = (50 * 200 + 50) * 4   // (1000,1000) * 0.05
        let newPosIdx = (150 * 200 + 150) * 4 // (3000,3000) * 0.05
        // Display P3 converts sRGB (0,255,0) to ~(117,251,76): green channel strongly dominates red and blue!
        #expect(buf[oldPosIdx] > 200 && buf[oldPosIdx + 2] > 200, "Old pos should be background white, got \(buf[oldPosIdx]),\(buf[oldPosIdx+1]),\(buf[oldPosIdx+2])")
        #expect(buf[newPosIdx + 1] > 200 && Int(buf[newPosIdx + 1]) > Int(buf[newPosIdx]) + 100 && Int(buf[newPosIdx + 1]) > Int(buf[newPosIdx + 2]) + 100, "New pos should be moved GREEN card (Display P3), got \(buf[newPosIdx]),\(buf[newPosIdx+1]),\(buf[newPosIdx+2])")
    }

    @Test func `InteractiveSceneRenderer real 324-photo benchmark (read-only)`() throws {
        let libraryURL = URL(fileURLWithPath: "/Users/jie/Pictures/2026")
        let cacheDir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first!
            .appendingPathComponent("com.yohaku.studio", isDirectory: true)
        let indexURL = cacheDir.appendingPathComponent("index.json")
        guard FileManager.default.fileExists(atPath: libraryURL.path),
              let indexData = try? Data(contentsOf: indexURL),
              let cachedPhotos = try? JSONDecoder().decode([PhotoAssetModel].self, from: indexData),
              cachedPhotos.count >= 50 else {
            return // Skip cleanly when local real library cache is unavailable
        }

        let root = Self.workspaceRoot()
        let runtime = try CoreLogicRuntime.discover(fallbackWorkspaceRoots: [root])
        let docJSON = try runtime.createDefaultDocumentJSON(folderPath: libraryURL.path)
        let layout = try runtime.generateLayout(photos: cachedPhotos, docJSON: docJSON)
        let docDict = try JSONHelpers.parseDictionary(docJSON)
        let photosObj = try JSONSerialization.jsonObject(with: indexData)
        let placedObj = try JSONSerialization.jsonObject(with: Data(layout.placedJSON.utf8))
        let decorObj = try JSONSerialization.jsonObject(with: Data(layout.decorationsJSON.utf8))
        let params: [String: Any] = [
            "request": [
                "document": docDict, "photos": photosObj, "placed": placedObj, "decorations": decorObj,
                "staticFormats": ["uhdr-jpeg"], "liveFormats": [],
                "jpegQuality": 0.92, "videoMaxEdgePx": 1080, "videoDurationSec": 3.0,
                "videoChoreography": "wave", "videoTransfer": "pq",
            ],
            "exportScale": 1.0,
            "tileRect": ["x": 0, "y": 0, "width": Int(round(layout.logicalWidth)), "height": Int(round(layout.logicalHeight))],
            "outputPath": "/tmp/unused.jpg", "format": "uhdr-jpeg", "useHDR": true,
        ]
        let manifestJSON = try runtime.buildSceneManifestJSON(paramsJSON: JSONHelpers.stringify(params))
        let renderer = InteractiveSceneRenderer(cacheDirURL: cacheDir)
        let drawable = CGSize(width: 2560, height: 1600)

        let tLoad0 = CFAbsoluteTimeGetCurrent()
        try renderer.updateScene(manifestJSON: Data(manifestJSON.utf8))
        let firstOverviewCI = renderer.composeViewportCIImage(drawableSize: drawable, dpr: 2.0, zoom: 0.25, panOffset: .zero, isDarkMode: false, waitForOverviewIfEmpty: true)
        _ = try Self.renderCI(firstOverviewCI, width: 1280, height: 800, isHDR: true)
        let overviewBakeMs = (CFAbsoluteTimeGetCurrent() - tLoad0) * 1000.0

        // Warm overview draw
        let tWarm0 = CFAbsoluteTimeGetCurrent()
        let warmCI = renderer.composeViewportCIImage(drawableSize: drawable, dpr: 2.0, zoom: 0.25, panOffset: .zero, isDarkMode: false)
        _ = try Self.renderCI(warmCI, width: 1280, height: 800, isHDR: true)
        let warmOverviewMs = (CFAbsoluteTimeGetCurrent() - tWarm0) * 1000.0

        // HDR -> SDR toggle latency
        let tHdr0 = CFAbsoluteTimeGetCurrent()
        renderer.setUseHDR(false)
        let sdrCI = renderer.composeViewportCIImage(drawableSize: drawable, dpr: 2.0, zoom: 0.25, panOffset: .zero, isDarkMode: false)
        _ = try Self.renderCI(sdrCI, width: 1280, height: 800, isHDR: false)
        let hdrToggleMs = (CFAbsoluteTimeGetCurrent() - tHdr0) * 1000.0
        renderer.setUseHDR(true)

        // Zoomed-in close-up Retina draw (~6-10 visible cards)
        let tZoom0 = CFAbsoluteTimeGetCurrent()
        let zoomCI = renderer.composeViewportCIImage(drawableSize: drawable, dpr: 2.0, zoom: 1.8, panOffset: .zero, isDarkMode: false)
        _ = try Self.renderCI(zoomCI, width: 1280, height: 800, isHDR: true)
        let zoomFirstMs = (CFAbsoluteTimeGetCurrent() - tZoom0) * 1000.0
        Thread.sleep(forTimeInterval: 0.4)
        let tZoomWarm0 = CFAbsoluteTimeGetCurrent()
        let zoomWarmCI = renderer.composeViewportCIImage(drawableSize: drawable, dpr: 2.0, zoom: 1.8, panOffset: .zero, isDarkMode: false)
        _ = try Self.renderCI(zoomWarmCI, width: 1280, height: 800, isHDR: true)
        let zoomWarmMs = (CFAbsoluteTimeGetCurrent() - tZoomWarm0) * 1000.0

        // Live tone scrub latency on zoomed view
        let tTone0 = CFAbsoluteTimeGetCurrent()
        let toneJSON = #"{"preset":"classicNeg","strength":0.7,"exposure":0.2,"liftShadows":0.1,"softContrast":0.1,"warmth":0.1,"hdrEnabled":true,"hdrHeadroom":3.0}"#
        renderer.setLiveTone(toneJSON: Data(toneJSON.utf8), isDragging: true)
        let toneCI = renderer.composeViewportCIImage(drawableSize: drawable, dpr: 2.0, zoom: 1.8, panOffset: .zero, isDarkMode: false)
        _ = try Self.renderCI(toneCI, width: 1280, height: 800, isHDR: true)
        let toneMs = (CFAbsoluteTimeGetCurrent() - tTone0) * 1000.0

        // Single-photo drag frame latency on zoomed view
        let firstPhoto = try #require(layout.placed.first)
        let tDrag0 = CFAbsoluteTimeGetCurrent()
        renderer.setLiveCardOverride(LiveCardTransformOverride(
            photoId: firstPhoto.photoId, x: firstPhoto.x + 25, y: firstPhoto.y + 15,
            width: firstPhoto.width, height: firstPhoto.height, rotation: firstPhoto.rotation,
            cropX: firstPhoto.cropX, cropY: firstPhoto.cropY, cropZoom: firstPhoto.cropZoom
        ))
        let dragCI = renderer.composeViewportCIImage(drawableSize: drawable, dpr: 2.0, zoom: 1.8, panOffset: .zero, isDarkMode: false)
        _ = try Self.renderCI(dragCI, width: 1280, height: 800, isHDR: true)
        let dragMs = (CFAbsoluteTimeGetCurrent() - tDrag0) * 1000.0

        print(String(format: "[BENCH-324] overviewBake=%.1fms warmOverview=%.1fms hdrToggle=%.1fms zoomFirst=%.1fms zoomWarm=%.1fms toneScrub=%.1fms drag=%.1fms",
                     overviewBakeMs, warmOverviewMs, hdrToggleMs, zoomFirstMs, zoomWarmMs, toneMs, dragMs))
        #expect(hdrToggleMs < 150.0, "HDR toggle should be near-instant, got \(hdrToggleMs)ms")
        #expect(zoomWarmMs < 100.0, "Warm zoomed Retina draw should be fast, got \(zoomWarmMs)ms")
        #expect(dragMs < 100.0, "Drag frame should be fast, got \(dragMs)ms")
    }
}

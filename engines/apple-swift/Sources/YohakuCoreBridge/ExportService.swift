import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import YohakuEngine

/// In-process export orchestrator replacing `server/exportPipeline.ts` for native Apple clients.
/// Directly invokes `YohakuEngineAPI` (Metal / CoreImage / AVFoundation) with zero Node.js or ffmpeg dependency.
public actor ExportService {
    private let core: CoreLogicRuntime

    public static var defaultExportsDirectory: URL {
        let pictures = FileManager.default.urls(for: .picturesDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Pictures")
        return pictures.appendingPathComponent("YOHAKU", isDirectory: true)
    }

    public init(core: CoreLogicRuntime) {
        self.core = core
    }

    public func initCore() -> CoreLogicRuntime { core }

    /// Full-resolution ImageIO probe returning real encoded HDR/SDR JPEG sizes (decimal MB).
    public func measureJpeg(
        docJSON: String,
        photos: [PhotoAssetModel],
        layout: LayoutResultRaw,
        jpegQuality: Double
    ) async throws -> JpegMeasurementModel {
        let dims = try core.computeExportDimensions(docJSON: docJSON, placedJSON: layout.placedJSON)
        let w = dims.canvasWidthPx
        let h = dims.canvasHeightPx
        guard min(w, h) >= 1, max(w, h) <= 12_000 else {
            throw CoreBridgeError.exportFailed("试编码支持长边不超过 12K 的未切片画布")
        }
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("yohaku_probe_\(UUID().uuidString.prefix(8))", isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }

        let hdrURL = dir.appendingPathComponent("hdr.jpg")
        let sdrURL = dir.appendingPathComponent("sdr.jpg")
        let docDict = try JSONHelpers.parseDictionary(docJSON)
        let photosObj = try JSONSerialization.jsonObject(with: JSONEncoder().encode(photos))
        let placedObj = try JSONSerialization.jsonObject(with: Data(layout.placedJSON.utf8))
        let decorObj = try JSONSerialization.jsonObject(with: Data(layout.decorationsJSON.utf8))
        let params: [String: Any] = [
            "request": [
                "document": docDict,
                "photos": photosObj,
                "placed": placedObj,
                "decorations": decorObj,
                "staticFormats": ["uhdr-jpeg"],
                "liveFormats": [],
                "jpegQuality": jpegQuality,
                "videoMaxEdgePx": 1920,
                "videoDurationSec": 3.0,
                "videoChoreography": "wave",
                "videoTransfer": "pq",
            ],
            "exportScale": dims.exportScale,
            "tileRect": ["x": 0, "y": 0, "width": w, "height": h],
            "outputPath": hdrURL.path,
            "format": "uhdr-jpeg",
            "useHDR": true,
            "multiOutputs": [
                ["format": "uhdr-jpeg", "outputPath": hdrURL.path],
                ["format": "sdr-jpeg", "outputPath": sdrURL.path],
            ],
        ]
        let manifestJSON = try core.buildSceneManifestJSON(paramsJSON: JSONHelpers.stringify(params))
        try YohakuEngineAPI.renderSceneJSON(Data(manifestJSON.utf8))
        let hdrMB = Double(Self.fileSize(of: hdrURL.path)) / 1_000_000.0
        let sdrMB = Double(Self.fileSize(of: sdrURL.path)) / 1_000_000.0
        return JpegMeasurementModel(hdr: hdrMB, sdr: sdrMB)
    }

    public func runExport(
        docJSON: String,
        photos: [PhotoAssetModel],
        layout: LayoutResultRaw,
        options: ExportOptionsModel,
        onProgress: @Sendable (ExportProgressModel) -> Void
    ) async throws -> [ExportedFileModel] {
        let fm = FileManager.default
        let docDict = try JSONHelpers.parseDictionary(docJSON)
        let docName = (docDict["name"] as? String) ?? "yohaku"
        let safeBase = Self.sanitizeFileName(docName)
        let toneDict = docDict["tone"] as? [String: Any]
        let docHdrEnabled = (toneDict?["hdrEnabled"] as? Bool) ?? true
        let hdrHeadroom = (toneDict?["hdrHeadroom"] as? NSNumber)?.doubleValue ?? 3.0
        let sliceDict = docDict["slice"] as? [String: Any]
        let sliceEnabled = (sliceDict?["enabled"] as? Bool) ?? false

        let dims = try core.computeExportDimensions(docJSON: docJSON, placedJSON: layout.placedJSON)
        let sliceJSON = sliceDict.flatMap { try? JSONHelpers.stringify($0) } ?? "{\"enabled\":false,\"rows\":1,\"cols\":1,\"rowCuts\":[],\"colCuts\":[],\"overlapPx\":0,\"showGuides\":false}"
        let allSlices = try core.computeSlices(width: dims.canvasWidthPx, height: dims.canvasHeightPx, sliceJSON: sliceJSON)
        let slices: [SliceRectModel]
        if let selected = options.selectedSliceIndices, !selected.isEmpty {
            let set = Set(selected)
            slices = allSlices.filter { set.contains($0.index) }
        } else {
            slices = allSlices
        }

        let stamp = Self.isoTimestamp()
        let rootDir = options.outputRootURL ?? Self.defaultExportsDirectory
        let outDir = rootDir.appendingPathComponent("\(safeBase)_\(stamp)", isDirectory: true)
        let tempDir = fm.temporaryDirectory.appendingPathComponent("yohaku_export_\(UUID().uuidString.prefix(8))", isDirectory: true)
        try fm.createDirectory(at: outDir, withIntermediateDirectories: true)
        try fm.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tempDir) }

        let totalUnits = max(1, slices.count * (options.staticFormats.count + options.liveFormats.count))
        var completedUnits = 0
        var outputFiles: [ExportedFileModel] = []

        func emit(_ sliceIndex: Int, _ stage: String, _ message: String, _ subRatio: Double = 0) {
            let pct = min(99.0, (Double(completedUnits) + subRatio) / Double(totalUnits) * 100.0)
            onProgress(ExportProgressModel(
                status: .running,
                stage: stage,
                percent: pct,
                currentSlice: sliceIndex,
                totalSlices: max(1, slices.count),
                message: message,
                outputDir: outDir.path,
                outputFiles: outputFiles
            ))
        }

        let photosData = try JSONEncoder().encode(photos)
        let photosObj = try JSONSerialization.jsonObject(with: photosData)
        let placedObj = try JSONSerialization.jsonObject(with: Data(layout.placedJSON.utf8))
        let decorObj = try JSONSerialization.jsonObject(with: Data(layout.decorationsJSON.utf8))

        let requestPayload: [String: Any] = [
            "document": docDict,
            "photos": photosObj,
            "placed": placedObj,
            "decorations": decorObj,
            "staticFormats": options.staticFormats,
            "liveFormats": options.liveFormats,
            "jpegQuality": options.jpegQuality,
            "videoMaxEdgePx": options.videoMaxEdgePx,
            "videoDurationSec": options.videoDurationSec,
            "videoChoreography": options.videoChoreography,
            "videoTransfer": options.videoTransfer,
            "motionSDR": options.motionSDR,
            "playbackEV": options.playbackEV,
            "appleLiveCoverFormat": options.appleLiveCoverFormat,
            "liveCoverMaxEdge": options.liveCoverMaxEdge as Any,
        ]

        func makeSceneManifest(
            exportScale: Double,
            tileRect: (x: Int, y: Int, w: Int, h: Int),
            outputPath: String,
            format: String,
            useHDR: Bool,
            gainMapOutputPath: String? = nil,
            multiOutputs: [[String: String]]? = nil
        ) throws -> Data {
            var params: [String: Any] = [
                "request": requestPayload,
                "exportScale": exportScale,
                "tileRect": ["x": tileRect.x, "y": tileRect.y, "width": tileRect.w, "height": tileRect.h],
                "outputPath": outputPath,
                "format": format,
                "useHDR": useHDR,
            ]
            if let gm = gainMapOutputPath { params["gainMapOutputPath"] = gm }
            if let multi = multiOutputs { params["multiOutputs"] = multi }
            let paramsJSON = try JSONHelpers.stringify(params)
            let manifestJSON = try core.buildSceneManifestJSON(paramsJSON: paramsJSON)
            return Data(manifestJSON.utf8)
        }

        func isExplicitHDR(_ fmt: String) -> Bool {
            fmt == "uhdr-jpeg" || fmt == "hdr-heic" || fmt == "hdr-png16"
        }

        for slice in slices {
            try Task.checkCancellation()
            let suffix = sliceEnabled && allSlices.count > 1 ? "_\(slice.label)" : ""
            let isLarge = max(slice.width, slice.height) > 12_000

            var reusableUhdrJpeg: String?
            var reusableHdrHeic: String?
            var clips: [Bool: String] = [:]
            var playbackCounts: [Bool: (animated: Int, candidates: Int)] = [:]

            var singlePass: [(fmt: String, fileName: String, outPath: String)] = []
            var tiledQueue: [(fmt: String, fileName: String, outPath: String)] = []

            for fmt in options.staticFormats {
                let ext: String = switch fmt {
                case "hdr-heic": ".heic"
                case "hdr-png16", "sdr-png": ".png"
                case "bigtiff": ".tif"
                case "deepzoom": ".dzi"
                default: ".jpg"
                }
                let tag: String = switch fmt {
                case "uhdr-jpeg": "_HDR"
                case "hdr-png16": "_HDR16"
                case "bigtiff": "_GIGA"
                default: ""
                }
                let fileName = "\(safeBase)\(suffix)\(tag)\(ext)"
                let outPath = outDir.appendingPathComponent(fileName).path

                if fmt == "hdr-png16" && max(slice.width, slice.height) > 16_000 {
                    throw CoreBridgeError.exportFailed("切片尺寸 \(slice.width)×\(slice.height) px 超过 16-bit HDR PNG 上限 (16,000 px)")
                }
                if fmt == "bigtiff" || fmt == "deepzoom" || (isLarge && fmt != "hdr-png16") {
                    tiledQueue.append((fmt, fileName, outPath))
                } else {
                    singlePass.append((fmt, fileName, outPath))
                }
            }

            if !singlePass.isEmpty {
                let names = singlePass.map { $0.fmt.uppercased() }.joined(separator: " + ")
                emit(slice.index, "切片 \(slice.label)/\(allSlices.count)", "Metal 单通道渲染 \(names) (\(slice.width)×\(slice.height))...")
                let batchHDR = docHdrEnabled || singlePass.contains(where: { isExplicitHDR($0.fmt) })
                let multi = singlePass.map { ["format": $0.fmt, "outputPath": $0.outPath] }
                let manifestData = try makeSceneManifest(
                    exportScale: dims.exportScale,
                    tileRect: (slice.x, slice.y, slice.width, slice.height),
                    outputPath: singlePass[0].outPath,
                    format: singlePass[0].fmt,
                    useHDR: batchHDR,
                    multiOutputs: multi
                )
                try YohakuEngineAPI.renderSceneJSON(manifestData)

                for item in singlePass {
                    if item.fmt == "uhdr-jpeg" { reusableUhdrJpeg = item.outPath }
                    if item.fmt == "hdr-heic" { reusableHdrHeic = item.outPath }
                    outputFiles.append(ExportedFileModel(
                        path: item.outPath,
                        fileName: item.fileName,
                        format: item.fmt,
                        sliceIndex: slice.index,
                        width: slice.width,
                        height: slice.height,
                        fileSizeBytes: Self.fileSize(of: item.outPath),
                        isHDR: isExplicitHDR(item.fmt),
                        isLive: false
                    ))
                    completedUnits += 1
                }
            }

            for item in tiledQueue {
                emit(slice.index, "切片 \(slice.label)/\(allSlices.count)", "分块渲染 \(item.fmt.uppercased()) (\(slice.width)×\(slice.height))...")
                try renderTiled(
                    slice: slice,
                    exportScale: dims.exportScale,
                    targetFormat: item.fmt,
                    outputPath: item.outPath,
                    tempDir: tempDir,
                    quality: options.jpegQuality,
                    headroom: hdrHeadroom,
                    makeManifest: makeSceneManifest,
                    onSubProgress: { ratio, msg in emit(slice.index, "切片 \(slice.label)", msg, ratio) }
                )
                if item.fmt == "uhdr-jpeg" { reusableUhdrJpeg = item.outPath }
                if item.fmt == "hdr-heic" { reusableHdrHeic = item.outPath }
                outputFiles.append(ExportedFileModel(
                    path: item.outPath,
                    fileName: item.fileName,
                    format: item.fmt,
                    sliceIndex: slice.index,
                    width: slice.width,
                    height: slice.height,
                    fileSizeBytes: Self.fileSize(of: item.outPath),
                    isHDR: isExplicitHDR(item.fmt),
                    isLive: false
                ))
                completedUnits += 1
            }

            // Live formats
            if !options.liveFormats.isEmpty {
                let (vidW, vidH) = try core.videoDimensions(
                    width: slice.width,
                    height: slice.height,
                    maxEdge: options.videoMaxEdgePx
                )

                func ensureLiveVideo(
                    hdrVideo: Bool,
                    targetPath: String,
                    transferOverride: String? = nil
                ) async throws -> (animated: Int, candidates: Int)? {
                    let reportURL = tempDir.appendingPathComponent("live-counts-\(slice.label)-\(hdrVideo).json")
                    let params: [String: Any] = [
                        "request": requestPayload,
                        "exportScale": dims.exportScale,
                        "tileRect": ["x": slice.x, "y": slice.y, "width": slice.width, "height": slice.height],
                        "videoWidth": vidW,
                        "videoHeight": vidH,
                        "fps": 30,
                        "durationSec": options.videoDurationSec,
                        "choreography": options.videoChoreography,
                        "transfer": transferOverride ?? options.videoTransfer,
                        "useHDR": hdrVideo,
                        "playbackEV": options.playbackEV,
                        "reportPath": reportURL.path,
                        "tempDir": tempDir.appendingPathComponent("clips").path,
                        "outputPath": targetPath,
                    ]
                    let lmJSON = try core.buildLiveManifestJSON(paramsJSON: JSONHelpers.stringify(params))
                    try await YohakuEngineAPI.renderLiveJSON(Data(lmJSON.utf8))
                    if let rData = try? Data(contentsOf: reportURL),
                       let rDict = try? JSONSerialization.jsonObject(with: rData) as? [String: Any] {
                        let a = (rDict["animated"] as? NSNumber)?.intValue ?? 0
                        let c = (rDict["candidates"] as? NSNumber)?.intValue ?? 0
                        return (a, c)
                    }
                    return nil
                }

                func resolveCover() -> (w: Int, h: Int, scale: Double, rect: (Int, Int, Int, Int), fullRes: Bool) {
                    let longEdge = max(slice.width, slice.height)
                    guard let cap = options.liveCoverMaxEdge, cap > 0, longEdge > cap else {
                        return (slice.width, slice.height, dims.exportScale, (slice.x, slice.y, slice.width, slice.height), true)
                    }
                    let ratio = Double(cap) / Double(longEdge)
                    let cw = max(1, Int((Double(slice.width) * ratio).rounded()))
                    let ch = max(1, Int((Double(slice.height) * ratio).rounded()))
                    let cx = Int((Double(slice.x) * ratio).rounded())
                    let cy = Int((Double(slice.y) * ratio).rounded())
                    return (cw, ch, dims.exportScale * ratio, (cx, cy, cw, ch), false)
                }

                for lfmt in options.liveFormats {
                    emit(slice.index, "实况合成 \(slice.label)/\(allSlices.count)", "正在合成 \(lfmt) (\(vidW)×\(vidH))...")
                    switch lfmt {
                    case "video-hdr-mp4":
                        let name = "\(safeBase)\(suffix)_LIVE_HDR.mp4"
                        let outPath = outDir.appendingPathComponent(name).path
                        let counts = try await ensureLiveVideo(hdrVideo: true, targetPath: outPath)
                        if let counts { playbackCounts[true] = counts }
                        clips[true] = outPath
                        outputFiles.append(ExportedFileModel(
                            path: outPath, fileName: name, format: lfmt, sliceIndex: slice.index,
                            width: vidW, height: vidH, fileSizeBytes: Self.fileSize(of: outPath),
                            isHDR: true, isLive: true, animatedCount: counts?.animated, candidateCount: counts?.candidates
                        ))

                    case "video-sdr-mp4":
                        let name = "\(safeBase)\(suffix)_LIVE.mp4"
                        let outPath = outDir.appendingPathComponent(name).path
                        let counts = try await ensureLiveVideo(hdrVideo: false, targetPath: outPath)
                        if let counts { playbackCounts[false] = counts }
                        clips[false] = outPath
                        outputFiles.append(ExportedFileModel(
                            path: outPath, fileName: name, format: lfmt, sliceIndex: slice.index,
                            width: vidW, height: vidH, fileSizeBytes: Self.fileSize(of: outPath),
                            isHDR: false, isLive: true, animatedCount: counts?.animated, candidateCount: counts?.candidates
                        ))

                    case "motion-jpg":
                        let cov = resolveCover()
                        let coverPath: String
                        if cov.fullRes, docHdrEnabled, let reuse = reusableUhdrJpeg, fm.fileExists(atPath: reuse) {
                            coverPath = reuse
                        } else {
                            coverPath = tempDir.appendingPathComponent("cover_\(slice.label).jpg").path
                            let m = try makeSceneManifest(
                                exportScale: cov.scale,
                                tileRect: cov.rect,
                                outputPath: coverPath,
                                format: docHdrEnabled ? "uhdr-jpeg" : "sdr-jpeg",
                                useHDR: docHdrEnabled,
                                gainMapOutputPath: nil,
                                multiOutputs: nil
                            )
                            try YohakuEngineAPI.renderSceneJSON(m)
                        }
                        let motionHDR = docHdrEnabled && !options.motionSDR
                        let mp4Path: String
                        if let existing = clips[motionHDR], fm.fileExists(atPath: existing) {
                            mp4Path = existing
                        } else {
                            mp4Path = tempDir.appendingPathComponent("motion_\(slice.label).mp4").path
                            if let counts = try await ensureLiveVideo(hdrVideo: motionHDR, targetPath: mp4Path) {
                                playbackCounts[motionHDR] = counts
                            }
                            clips[motionHDR] = mp4Path
                        }
                        let name = "\(safeBase)\(suffix)_MOTION\(docHdrEnabled ? "_HDR" : "").jpg"
                        let outPath = outDir.appendingPathComponent(name).path
                        let pkg: [String: Any] = [
                            "jpegPath": coverPath,
                            "mp4Path": mp4Path,
                            "outputPath": outPath,
                            "presentationTimestampUs": 0,
                        ]
                        try YohakuEngineAPI.packageMotionJSON(JSONSerialization.data(withJSONObject: pkg))
                        let counts = playbackCounts[motionHDR]
                        outputFiles.append(ExportedFileModel(
                            path: outPath, fileName: name, format: lfmt, sliceIndex: slice.index,
                            width: cov.w, height: cov.h, fileSizeBytes: Self.fileSize(of: outPath),
                            isHDR: docHdrEnabled, isLive: true, animatedCount: counts?.animated, candidateCount: counts?.candidates
                        ))

                    case "apple-live":
                        let stillFmt = options.appleLiveCoverFormat == "jpeg" ? "jpeg" : "heic"
                        let cov = resolveCover()
                        let coverPath: String
                        if cov.fullRes, stillFmt == "heic", let reuse = reusableHdrHeic, fm.fileExists(atPath: reuse) {
                            coverPath = reuse
                        } else if cov.fullRes, stillFmt == "jpeg", docHdrEnabled, let reuse = reusableUhdrJpeg, fm.fileExists(atPath: reuse) {
                            coverPath = reuse
                        } else {
                            let ext = stillFmt == "jpeg" ? "jpg" : "heic"
                            coverPath = tempDir.appendingPathComponent("apple_cover_\(slice.label).\(ext)").path
                            let renderFmt = stillFmt == "jpeg" ? (docHdrEnabled ? "uhdr-jpeg" : "sdr-jpeg") : "hdr-heic"
                            let m = try makeSceneManifest(
                                exportScale: cov.scale,
                                tileRect: cov.rect,
                                outputPath: coverPath,
                                format: renderFmt,
                                useHDR: renderFmt != "sdr-jpeg" && docHdrEnabled,
                                gainMapOutputPath: nil,
                                multiOutputs: nil
                            )
                            try YohakuEngineAPI.renderSceneJSON(m)
                        }
                        let movPath = tempDir.appendingPathComponent("apple_raw_\(slice.label).mov").path
                        if let counts = try await ensureLiveVideo(
                            hdrVideo: docHdrEnabled,
                            targetPath: movPath,
                            transferOverride: docHdrEnabled ? "hlg" : nil
                        ) {
                            playbackCounts[docHdrEnabled] = counts
                        }
                        let name = "\(safeBase)\(suffix)_LIVE\(docHdrEnabled ? "_HDR" : "").livp"
                        let outPath = outDir.appendingPathComponent(name).path
                        let pkg: [String: Any] = [
                            "stillPath": coverPath,
                            "stillFormat": stillFmt,
                            "movPath": movPath,
                            "outputLivpPath": outPath,
                            "quality": max(0.5, min(1.0, options.jpegQuality)),
                        ]
                        try await YohakuEngineAPI.packageAppleLiveJSON(JSONSerialization.data(withJSONObject: pkg))
                        let counts = playbackCounts[docHdrEnabled]
                        outputFiles.append(ExportedFileModel(
                            path: outPath, fileName: name, format: lfmt, sliceIndex: slice.index,
                            width: cov.w, height: cov.h, fileSizeBytes: Self.fileSize(of: outPath),
                            isHDR: docHdrEnabled, isLive: true, animatedCount: counts?.animated, candidateCount: counts?.candidates
                        ))

                    default:
                        break
                    }
                    completedUnits += 1
                }
            }
        }

        onProgress(ExportProgressModel(
            status: .completed,
            stage: "导出完成",
            percent: 100,
            currentSlice: slices.count,
            totalSlices: max(1, slices.count),
            message: "已成功生成 \(outputFiles.count) 个文件",
            outputDir: outDir.path,
            outputFiles: outputFiles
        ))
        return outputFiles
    }

    private func renderTiled(
        slice: SliceRectModel,
        exportScale: Double,
        targetFormat: String,
        outputPath: String,
        tempDir: URL,
        quality: Double,
        headroom: Double,
        makeManifest: (Double, (Int, Int, Int, Int), String, String, Bool, String?, [[String: String]]?) throws -> Data,
        onSubProgress: (Double, String) -> Void
    ) throws {
        let tileSize = 4096
        let cols = Int(ceil(Double(slice.width) / Double(tileSize)))
        let rows = Int(ceil(Double(slice.height) / Double(tileSize)))
        let total = max(1, rows * cols)
        let needGM = targetFormat == "uhdr-jpeg" || targetFormat == "hdr-heic"

        var sdrTiles: [(path: String, x: Int, y: Int, w: Int, h: Int)] = []
        var gmTiles: [[String: Any]] = []
        var done = 0

        for r in 0..<rows {
            for c in 0..<cols {
                let tx = c * tileSize
                let ty = r * tileSize
                let tw = min(tileSize, slice.width - tx)
                let th = min(tileSize, slice.height - ty)
                let tileOut = tempDir.appendingPathComponent("tile_\(slice.label)_\(r)_\(c).png").path
                let gmOut = needGM ? tempDir.appendingPathComponent("gm_\(slice.label)_\(r)_\(c).png").path : nil
                let mData = try makeManifest(
                    exportScale,
                    (slice.x + tx, slice.y + ty, tw, th),
                    tileOut,
                    "raw-tile",
                    needGM,
                    gmOut,
                    nil
                )
                try YohakuEngineAPI.renderSceneJSON(mData)
                sdrTiles.append((tileOut, tx, ty, tw, th))
                if let gmOut, FileManager.default.fileExists(atPath: gmOut) {
                    gmTiles.append(["path": gmOut, "left": tx, "top": ty, "width": tw, "height": th])
                }
                done += 1
                onSubProgress(Double(done) / Double(total) * 0.85, "分块渲染图块 (\(done)/\(total))...")
            }
        }

        onSubProgress(0.88, "正在拼合 \(slice.width)×\(slice.height) 超大图像...")
        guard let ctx = CGContext(
            data: nil,
            width: slice.width,
            height: slice.height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: YohakuEngineAPI.displayP3,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            throw CoreBridgeError.exportFailed("无法分配 \(slice.width)×\(slice.height) 拼合画布内存")
        }
        ctx.setFillColor(red: 246.0 / 255.0, green: 242.0 / 255.0, blue: 234.0 / 255.0, alpha: 1.0)
        ctx.fill(CGRect(x: 0, y: 0, width: slice.width, height: slice.height))

        for tile in sdrTiles {
            let url = URL(fileURLWithPath: tile.path)
            if let src = CGImageSourceCreateWithURL(url as CFURL, nil),
               let cg = CGImageSourceCreateImageAtIndex(src, 0, nil) {
                let yBottom = slice.height - tile.y - tile.h
                ctx.draw(cg, in: CGRect(x: tile.x, y: yBottom, width: tile.w, height: tile.h))
            }
        }
        guard let stitched = ctx.makeImage() else {
            throw CoreBridgeError.exportFailed("生成拼合图像失败")
        }

        let stitchedSDRURL = tempDir.appendingPathComponent("stitched_sdr_\(slice.label).jpg")
        if targetFormat == "deepzoom" {
            let dzBase = outputPath.replacingOccurrences(of: ".dzi", with: "", options: .caseInsensitive)
            try Self.writeDeepZoom(image: stitched, width: slice.width, height: slice.height, dzPrefix: dzBase, title: slice.label)
            return
        }

        let destType: UTType = (targetFormat == "sdr-png") ? .png : (targetFormat == "bigtiff" ? .tiff : .jpeg)
        let writeURL = (needGM && !gmTiles.isEmpty) ? stitchedSDRURL : URL(fileURLWithPath: outputPath)

        guard let dest = CGImageDestinationCreateWithURL(writeURL as CFURL, destType.identifier as CFString, 1, nil) else {
            throw CoreBridgeError.exportFailed("无法创建目标文件: \(writeURL.path)")
        }
        var destProps: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: max(0.5, min(1.0, quality)),
        ]
        if targetFormat == "bigtiff" {
            destProps[kCGImagePropertyTIFFDictionary] = [
                kCGImagePropertyTIFFCompression: 5, // LZW
            ]
        }
        CGImageDestinationAddImage(dest, stitched, destProps as CFDictionary)
        guard CGImageDestinationFinalize(dest) else {
            throw CoreBridgeError.exportFailed("写入图像文件失败")
        }

        if needGM && !gmTiles.isEmpty {
            let req: [String: Any] = [
                "sdrImagePath": stitchedSDRURL.path,
                "hdrTiles": gmTiles,
                "fullWidth": slice.width,
                "fullHeight": slice.height,
                "outputPath": outputPath,
                "quality": quality,
                "headroom": headroom,
                "format": targetFormat,
            ]
            try YohakuEngineAPI.stitchGainMapJSON(JSONSerialization.data(withJSONObject: req))
        }
    }

    private static func writeDeepZoom(image: CGImage, width: Int, height: Int, dzPrefix: String, title: String) throws {
        let fm = FileManager.default
        let tileSize = 512
        let filesDir = URL(fileURLWithPath: "\(dzPrefix)_files", isDirectory: true)
        try fm.createDirectory(at: filesDir, withIntermediateDirectories: true)
        let maxLevel = Int(ceil(log2(Double(max(width, height)))))
        let cs = YohakuEngineAPI.displayP3

        for level in 8...maxLevel {
            let scale = pow(2.0, Double(level - maxLevel))
            let lw = max(1, Int(ceil(Double(width) * scale)))
            let lh = max(1, Int(ceil(Double(height) * scale)))
            let levelDir = filesDir.appendingPathComponent("\(level)", isDirectory: true)
            try fm.createDirectory(at: levelDir, withIntermediateDirectories: true)
            guard let lCtx = CGContext(data: nil, width: lw, height: lh, bitsPerComponent: 8, bytesPerRow: 0, space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { continue }
            lCtx.interpolationQuality = .high
            lCtx.draw(image, in: CGRect(x: 0, y: 0, width: lw, height: lh))
            guard let levelImg = lCtx.makeImage() else { continue }
            let cols = Int(ceil(Double(lw) / Double(tileSize)))
            let rows = Int(ceil(Double(lh) / Double(tileSize)))
            for r in 0..<rows {
                for c in 0..<cols {
                    let tx = c * tileSize
                    let ty = r * tileSize
                    let tw = min(tileSize, lw - tx)
                    let th = min(tileSize, lh - ty)
                    guard let crop = levelImg.cropping(to: CGRect(x: tx, y: ty, width: tw, height: th)) else { continue }
                    let tileURL = levelDir.appendingPathComponent("\(c)_\(r).jpeg")
                    if let dest = CGImageDestinationCreateWithURL(tileURL as CFURL, UTType.jpeg.identifier as CFString, 1, nil) {
                        CGImageDestinationAddImage(dest, crop, [kCGImageDestinationLossyCompressionQuality: 0.88] as CFDictionary)
                        CGImageDestinationFinalize(dest)
                    }
                }
            }
        }
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <Image xmlns="http://schemas.microsoft.com/deepzoom/2008" Format="jpeg" Overlap="0" TileSize="\(tileSize)">
          <Size Width="\(width)" Height="\(height)"/>
        </Image>
        """
        try xml.write(toFile: "\(dzPrefix).dzi", atomically: true, encoding: .utf8)
        let baseName = URL(fileURLWithPath: dzPrefix).lastPathComponent
        let html = """
        <!doctype html><html lang="zh-CN"><head><meta charset="utf-8"/><title>\(title) — DeepZoom</title>
        <style>html,body{margin:0;height:100%;overflow:hidden;background:#eee;font-family:-apple-system,sans-serif}#stage{width:100%;height:100%;cursor:grab;position:relative}.tile{position:absolute;pointer-events:none}</style></head>
        <body><div id="stage"></div><script>const W=\(width),H=\(height),T=\(tileSize),B='\(baseName)_files',M=Math.ceil(Math.log2(Math.max(W,H))),s=document.getElementById('stage');let z=Math.min(innerWidth/W,innerHeight/H)*.92,px=(innerWidth-W*z)/2,py=(innerHeight-H*z)/2,d=false,lx=0,ly=0;function R(){const lv=Math.max(8,Math.min(M,Math.ceil(M+Math.log2(Math.max(z,1e-4))))),sc=2**(lv-M),lw=Math.ceil(W*sc),lh=Math.ceil(H*sc),td=T*z/sc,f=document.createDocumentFragment();for(let r=Math.max(0,Math.floor(-py/td));r<=Math.min(Math.ceil(lh/T)-1,Math.ceil((innerHeight-py)/td));r++)for(let c=Math.max(0,Math.floor(-px/td));c<=Math.min(Math.ceil(lw/T)-1,Math.ceil((innerWidth-px)/td));c++){const i=new Image();i.className='tile';i.src=B+'/'+lv+'/'+c+'_'+r+'.jpeg';i.style.left=(px+c*td)+'px';i.style.top=(py+r*td)+'px';i.style.width=(Math.min(T,lw-c*T)*z/sc+.5)+'px';i.style.height=(Math.min(T,lh-r*T)*z/sc+.5)+'px';f.appendChild(i);}s.innerHTML='';s.appendChild(f);}s.onwheel=e=>{e.preventDefault();const n=Math.max(.02,Math.min(4,z*Math.exp(-e.deltaY*.0018)));px=e.clientX-(e.clientX-px)*n/z;py=e.clientY-(e.clientY-py)*n/z;z=n;R();};s.onpointerdown=e=>{d=true;lx=e.clientX;ly=e.clientY;s.setPointerCapture(e.pointerId);};s.onpointermove=e=>{if(!d)return;px+=e.clientX-lx;py+=e.clientY-ly;lx=e.clientX;ly=e.clientY;R();};s.onpointerup=()=>d=false;onresize=R;R();</script></body></html>
        """
        try html.write(toFile: "\(dzPrefix)_viewer.html", atomically: true, encoding: .utf8)
    }

    private static func fileSize(of path: String) -> Int64 {
        ((try? FileManager.default.attributesOfItem(atPath: path)[.size]) as? Int64) ?? 0
    }

    private static func sanitizeFileName(_ raw: String) -> String {
        let allowed = raw.unicodeScalars.map { scalar -> String in
            let v = scalar.value
            let isAlnum = (v >= 0x30 && v <= 0x39) || (v >= 0x41 && v <= 0x5A) || (v >= 0x61 && v <= 0x7A)
            let isCJK = v >= 0x4E00 && v <= 0x9FA5
            let isDash = v == 0x5F || v == 0x2D
            return (isAlnum || isCJK || isDash) ? String(scalar) : "_"
        }.joined()
        let trimmed = String(allowed.prefix(48))
        return trimmed.isEmpty ? "yohaku" : trimmed
    }

    private static func isoTimestamp() -> String {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.dateFormat = "yyyy-MM-dd'T'HH-mm-ss"
        return fmt.string(from: Date())
    }
}

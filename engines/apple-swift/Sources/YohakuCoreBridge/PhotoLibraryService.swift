import Foundation
import YohakuEngine

/// Manages macOS-standard photo library scanning, persistent metadata index, and HDR/SDR thumbnail caches.
public actor PhotoLibraryService {
    public nonisolated let cacheDirectoryURL: URL
    private let indexFileURL: URL
    private let thumb320URL: URL
    private let thumb480HdrURL: URL
    private let thumb1280URL: URL
    private let thumb1280HdrURL: URL
    private let videoCompatURL: URL

    private var indexLoaded = false
    private var cacheByKey: [String: PhotoAssetModel] = [:]
    private var byId: [String: PhotoAssetModel] = [:]
    private var inFlightThumbs: [String: Task<URL?, Error>] = [:]

    private static let imageExtensions: Set<String> = [
        "jpg", "jpeg", "heic", "heif", "png", "webp", "tif", "tiff",
    ]

    public init(cacheDirectoryURL: URL? = nil) {
        let base: URL
        if let custom = cacheDirectoryURL {
            base = custom
        } else {
            let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            base = caches.appendingPathComponent("com.yohaku.studio", isDirectory: true)
        }
        self.cacheDirectoryURL = base
        self.indexFileURL = base.appendingPathComponent("index.json")
        self.thumb320URL = base.appendingPathComponent("thumbs320", isDirectory: true)
        self.thumb480HdrURL = base.appendingPathComponent("thumbs480hdr", isDirectory: true)
        self.thumb1280URL = base.appendingPathComponent("thumbs1280", isDirectory: true)
        self.thumb1280HdrURL = base.appendingPathComponent("thumbs1280hdr", isDirectory: true)
        self.videoCompatURL = base.appendingPathComponent("video-compat", isDirectory: true)
    }

    private func ensureDirectories() throws {
        let fm = FileManager.default
        for dir in [cacheDirectoryURL, thumb320URL, thumb480HdrURL, thumb1280URL, thumb1280HdrURL, videoCompatURL] {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        }
    }

    private func loadIndexIfNeeded() {
        guard !indexLoaded else { return }
        indexLoaded = true
        try? ensureDirectories()
        guard let data = try? Data(contentsOf: indexFileURL),
              let items = try? JSONDecoder().decode([PhotoAssetModel].self, from: data) else {
            return
        }
        for item in items {
            let key = Self.cacheKey(path: item.filePath, size: item.fileSize, mtimeMs: item.mtimeMs)
            cacheByKey[key] = item
            byId[item.id] = item
        }
    }

    private func saveIndex() {
        do {
            try ensureDirectories()
            let data = try JSONEncoder().encode(Array(cacheByKey.values))
            try data.write(to: indexFileURL, options: .atomic)
        } catch {
            // Non-fatal cache write failure
        }
    }

    private static func cacheKey(path: String, size: Int64, mtimeMs: Double) -> String {
        "\(path)|\(size)|\(Int64(mtimeMs))"
    }

    private static func discoverImages(in root: URL) -> [URL] {
        let fm = FileManager.default
        var results: [URL] = []

        func walk(_ dir: URL, depth: Int) {
            guard depth <= 4 else { return }
            guard let items = try? fm.contentsOfDirectory(
                at: dir,
                includingPropertiesForKeys: [.isDirectoryKey, .isRegularFileKey, .isHiddenKey],
                options: [.skipsHiddenFiles]
            ) else { return }

            for item in items {
                let vals = try? item.resourceValues(forKeys: [.isDirectoryKey, .isRegularFileKey])
                if vals?.isDirectory == true {
                    walk(item, depth: depth + 1)
                } else if vals?.isRegularFile == true {
                    if imageExtensions.contains(item.pathExtension.lowercased()) {
                        results.append(item)
                    }
                }
            }
        }

        walk(root, depth: 0)
        results.sort {
            $0.path.localizedStandardCompare($1.path) == .orderedAscending
        }
        return results
    }

    public func scanFolder(
        _ folderURL: URL,
        onProgress: (@Sendable (Int, Int, String) -> Void)? = nil
    ) async throws -> [PhotoAssetModel] {
        try ensureDirectories()
        loadIndexIfNeeded()

        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: folderURL.path, isDirectory: &isDir), isDir.boolValue else {
            throw CoreBridgeError.invalidJSON("路径不是有效文件夹: \(folderURL.path)")
        }

        onProgress?(0, 1, "正在枚举照片文件...")
        let urls = Self.discoverImages(in: folderURL)
        guard !urls.isEmpty else {
            return []
        }

        let fm = FileManager.default
        var cached: [PhotoAssetModel] = []
        var toScan: [String] = []

        for url in urls {
            let path = url.path
            if let attrs = try? fm.attributesOfItem(atPath: path),
               let size = attrs[.size] as? Int64,
               let modDate = attrs[.modificationDate] as? Date {
                let key = Self.cacheKey(path: path, size: size, mtimeMs: modDate.timeIntervalSince1970 * 1000.0)
                if let hit = cacheByKey[key],
                   hit.meter != nil,
                   fm.fileExists(atPath: thumb320URL.appendingPathComponent("\(hit.id).jpg").path) {
                    cached.append(hit)
                    continue
                }
            }
            toScan.append(path)
        }

        let total = urls.count
        var done = cached.count
        var fresh: [PhotoAssetModel] = []

        struct ScanBatchPayload: Encodable {
            let paths: [String]
            let cacheDir: String
            let thumbSize: Int
        }
        struct ScanRawItem: Decodable {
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
            let gps: GpsCoordModel?
            let isHDR: Bool
            let headroom: Double
            let isLive: Bool
            let mp4Offset: Int64?
            let mp4Length: Int64?
            let presentationTimestampUs: Int64?
            let videoDuration: Double?
            let oklch: OklchColorModel
            let dominantHex: String
            let meter: PhotoMeterModel?
            let error: String?
        }

        if !toScan.isEmpty {
            let chunkSize = 32
            for start in stride(from: 0, to: toScan.count, by: chunkSize) {
                try Task.checkCancellation()
                let end = min(start + chunkSize, toScan.count)
                let chunk = Array(toScan[start..<end])
                onProgress?(done, total, "正在解析 HDR / 实况与色彩 (\(done)/\(total))...")
                let reqData = try JSONEncoder().encode(
                    ScanBatchPayload(paths: chunk, cacheDir: cacheDirectoryURL.path, thumbSize: 320)
                )
                let outData = try YohakuEngineAPI.scanBatchJSON(reqData)
                let batch = try JSONDecoder().decode([ScanRawItem].self, from: outData)
                for item in batch {
                    if item.error == nil, item.width > 0, item.height > 0 {
                        let asset = PhotoAssetModel(
                            id: item.id,
                            filePath: item.filePath,
                            fileName: item.fileName,
                            width: item.width,
                            height: item.height,
                            aspect: item.aspect,
                            fileSize: item.fileSize,
                            mtimeMs: item.mtimeMs,
                            dateTaken: item.dateTaken,
                            timestampMs: item.timestampMs,
                            cameraModel: item.cameraModel,
                            lensModel: item.lensModel,
                            focalLength: item.focalLength,
                            aperture: item.aperture,
                            shutterSpeed: item.shutterSpeed,
                            iso: item.iso,
                            gps: item.gps,
                            isHDR: item.isHDR,
                            headroom: item.headroom,
                            isLive: item.isLive,
                            mp4Offset: item.mp4Offset,
                            mp4Length: item.mp4Length,
                            presentationTimestampUs: item.presentationTimestampUs,
                            videoDuration: item.videoDuration,
                            oklch: item.oklch,
                            dominantHex: item.dominantHex,
                            meter: item.meter
                        )
                        let key = Self.cacheKey(path: asset.filePath, size: asset.fileSize, mtimeMs: asset.mtimeMs)
                        cacheByKey[key] = asset
                        byId[asset.id] = asset
                        fresh.append(asset)
                    }
                    done += 1
                }
            }
            saveIndex()
        }

        let combined = (cached + fresh).sorted { a, b in
            let ta = a.timestampMs ?? 0
            let tb = b.timestampMs ?? 0
            if ta != tb { return ta < tb }
            return a.fileName.localizedStandardCompare(b.fileName) == .orderedAscending
        }
        onProgress?(total, total, "已完成扫描：\(combined.count) 张照片")
        return combined
    }

    public func cachedThumb320URL(for photoId: String) -> URL {
        thumb320URL.appendingPathComponent("\(photoId).jpg")
    }

    /// Returns existing cached thumbnail paths mapped by photoId for fast interactive Metal preview.
    public func existingPreviewPathMap(for photos: [PhotoAssetModel], preferEdge: Int) -> [String: String] {
        let fm = FileManager.default
        var map: [String: String] = [:]
        map.reserveCapacity(photos.count)
        for p in photos {
            if preferEdge >= 1280 {
                if p.isHDR {
                    let h1280 = thumb1280HdrURL.appendingPathComponent("\(p.id).jpg").path
                    if fm.fileExists(atPath: h1280) { map[p.id] = h1280; continue }
                }
                let s1280 = thumb1280URL.appendingPathComponent("\(p.id).jpg").path
                if fm.fileExists(atPath: s1280) { map[p.id] = s1280; continue }
            }
            if p.isHDR {
                let h480 = thumb480HdrURL.appendingPathComponent("\(p.id).jpg").path
                if fm.fileExists(atPath: h480) { map[p.id] = h480; continue }
            }
            let s320 = thumb320URL.appendingPathComponent("\(p.id).jpg").path
            if fm.fileExists(atPath: s320) {
                map[p.id] = s320
            } else {
                map[p.id] = p.filePath
            }
        }
        return map
    }

    public func ensureHDRThumbnails(for photos: [PhotoAssetModel], maxEdge: Int = 480) async -> Int {
        loadIndexIfNeeded()
        try? ensureDirectories()
        let dir = maxEdge <= 480 ? thumb480HdrURL : thumb1280HdrURL
        let fm = FileManager.default
        struct Item: Encodable {
            let srcPath: String
            let dstPath: String
        }
        struct BatchReq: Encodable {
            let maxEdge: Int
            let items: [Item]
        }
        let missing = photos.filter { $0.isHDR }.compactMap { p -> Item? in
            let dst = dir.appendingPathComponent("\(p.id).jpg").path
            if fm.fileExists(atPath: dst) { return nil }
            return Item(srcPath: p.filePath, dstPath: dst)
        }
        guard !missing.isEmpty else { return photos.filter(\.isHDR).count }
        guard let data = try? JSONEncoder().encode(BatchReq(maxEdge: maxEdge, items: missing)),
              let result = try? YohakuEngineAPI.batchGenerateHDRThumbnailsJSON(data) else {
            return 0
        }
        return result.generated
    }

    public func thumbnailURL(for asset: PhotoAssetModel, maxEdge: Int, wantHDR: Bool) async throws -> URL? {
        try ensureDirectories()
        let dir: URL
        let key: String
        if maxEdge <= 320 {
            dir = thumb320URL
            key = "320_\(asset.id)"
        } else if maxEdge <= 480 && wantHDR && asset.isHDR {
            dir = thumb480HdrURL
            key = "480h_\(asset.id)"
        } else if wantHDR && asset.isHDR {
            dir = thumb1280HdrURL
            key = "1280h_\(asset.id)"
        } else {
            dir = thumb1280URL
            key = "1280_\(asset.id)"
        }

        let target = dir.appendingPathComponent("\(asset.id).jpg")
        if FileManager.default.fileExists(atPath: target.path) {
            return target
        }
        if let pending = inFlightThumbs[key] {
            return try await pending.value
        }

        let task = Task<URL?, Error> {
            if wantHDR && asset.isHDR && maxEdge > 320 {
                try YohakuEngineAPI.generateHDRThumbnail(
                    srcPath: asset.filePath,
                    dstPath: target.path,
                    maxEdge: maxEdge
                )
            } else {
                try YohakuEngineAPI.generateThumbnail(
                    srcPath: asset.filePath,
                    dstPath: target.path,
                    maxEdge: maxEdge
                )
            }
            return FileManager.default.fileExists(atPath: target.path) ? target : nil
        }
        inFlightThumbs[key] = task
        defer { inFlightThumbs.removeValue(forKey: key) }
        return try await task.value
    }

    public func previewVideoURL(for asset: PhotoAssetModel) async throws -> URL? {
        guard asset.isLive, let offset = asset.mp4Offset, let length = asset.mp4Length else {
            return nil
        }
        try ensureDirectories()
        let dst = videoCompatURL.appendingPathComponent("\(asset.id)_p480.mp4")
        if FileManager.default.fileExists(atPath: dst.path) { return dst }
        try await YohakuEngineAPI.transcodePreviewVideo(
            srcPhotoPath: asset.filePath,
            mp4Offset: offset,
            mp4Length: length,
            dstMP4Path: dst.path
        )
        return dst
    }

    public func cacheSizeBytes() -> Int64 {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(
            at: cacheDirectoryURL,
            includingPropertiesForKeys: [.fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else { return 0 }
        var total: Int64 = 0
        for case let fileURL as URL in enumerator {
            if let size = try? fileURL.resourceValues(forKeys: [.fileSizeKey]).fileSize {
                total += Int64(size)
            }
        }
        return total
    }

    public func clearCache() throws {
        let fm = FileManager.default
        if fm.fileExists(atPath: cacheDirectoryURL.path) {
            try fm.removeItem(at: cacheDirectoryURL)
        }
        cacheByKey.removeAll()
        byId.removeAll()
        indexLoaded = false
        try ensureDirectories()
    }
}

import Foundation
import CoreImage
import CoreGraphics
import ImageIO

/// Fixed 3-tier resolution pyramid for interactive preview (zero dynamic bucket thrashing).
public enum ImagePyramidTier: Int, Comparable, Sendable {
    case thumb = 0
    case medium1280 = 1
    case original = 2

    public static func < (lhs: ImagePyramidTier, rhs: ImagePyramidTier) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

/// Interactive preview quality policy matching the original Web app.
public enum InteractivePreviewQuality: String, Sendable {
    case fast
    case hd
    case original
}

private final class CachedCIEntry: @unchecked Sendable {
    let image: CIImage
    let costBytes: Int
    init(image: CIImage, costBytes: Int) {
        self.image = image
        self.costBytes = costBytes
    }
}

/// Strictly bounded 3-tier RAM/disk pyramid cache for smooth 60–120fps viewport rendering.
/// - Tier 0 (`thumb`): `thumbs480hdr/<id>.jpg` (HDR) or `thumbs320/<id>.jpg` (SDR), with fallback downsample.
/// - Tier 1 (`medium1280`): `thumbs1280hdr/<id>.jpg` / `thumbs1280/<id>.jpg`, or 1280px downsample from original.
/// - Tier 2 (`original`): full native resolution JPEG/HEIC + Gain Map expanded once to RGBAh/RGBA8.
public final class ImagePyramidStore: @unchecked Sendable {
    private let lock = NSLock()
    private var cacheDirURL: URL

    private let thumbCache = NSCache<NSString, CachedCIEntry>()
    private let mediumCache = NSCache<NSString, CachedCIEntry>()
    private let originalCache = NSCache<NSString, CachedCIEntry>()

    private struct DecodeJob {
        let key: String
        let photoId: String
        let filePath: String
        let isHDR: Bool
        let useHDR: Bool
        let tier: ImagePyramidTier
        let priority: Int
        let generation: Int
    }

    private var pendingKeys = Set<String>()
    private var inFlightKeys = Set<String>()
    private var queue: [DecodeJob] = []
    private var activeWorkers = 0
    private let maxConcurrent = 4
    private let decodeQueue = DispatchQueue(label: "com.yohaku.pyramid.decode", qos: .userInitiated, attributes: .concurrent)

    private var generation = 0
    private var visibleIds = Set<String>()
    private var notifyScheduled = false
    private let onReady: @Sendable () -> Void

    public init(cacheDirURL: URL? = nil, onReady: @escaping @Sendable () -> Void = {}) {
        let defaultBase = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        self.cacheDirURL = cacheDirURL ?? defaultBase.appendingPathComponent("com.yohaku.studio", isDirectory: true)
        self.onReady = onReady

        thumbCache.countLimit = 800
        thumbCache.totalCostLimit = 380 * 1024 * 1024

        mediumCache.countLimit = 100
        mediumCache.totalCostLimit = 360 * 1024 * 1024

        originalCache.countLimit = 22
        originalCache.totalCostLimit = 500 * 1024 * 1024
    }

    public func setCacheDirectory(_ url: URL) {
        lock.lock()
        cacheDirURL = url
        lock.unlock()
    }

    public func clearAll() {
        lock.lock()
        generation += 1
        queue.removeAll()
        pendingKeys.removeAll()
        inFlightKeys.removeAll()
        thumbCache.removeAllObjects()
        mediumCache.removeAllObjects()
        originalCache.removeAllObjects()
        lock.unlock()
    }

    /// Updates the currently visible photo IDs so off-screen queued decodes are dropped immediately.
    public func setVisiblePhotoIds(_ ids: Set<String>) {
        lock.lock()
        visibleIds = ids
        if queue.count > 16 {
            queue.removeAll { job in
                job.tier != .thumb && !visibleIds.contains(job.photoId)
            }
            pendingKeys = Set(queue.map(\.key))
        }
        lock.unlock()
    }

    private func cacheKey(photoId: String, effectiveHDR: Bool, tier: ImagePyramidTier) -> String {
        "\(photoId)|\(effectiveHDR ? "H" : "S")|\(tier.rawValue)"
    }

    private func cache(for tier: ImagePyramidTier) -> NSCache<NSString, CachedCIEntry> {
        switch tier {
        case .thumb: return thumbCache
        case .medium1280: return mediumCache
        case .original: return originalCache
        }
    }

    /// Non-blocking lookup returning the sharpest image already resident in RAM (`< 0.01ms`).
    /// If `desiredTier` is missing, enqueues a background decode job (capped at 4 workers).
    func bestImage(
        photoId: String,
        filePath: String,
        isHDR: Bool,
        useHDR: Bool,
        desiredTier: ImagePyramidTier,
        enqueueMissing: Bool = true
    ) -> CIImage? {
        let effHDR = useHDR && isHDR

        // Check from desiredTier down to .thumb; for HDR also allow SDR fallback of higher tier only if thumb missing.
        var t = desiredTier.rawValue
        while t >= 0 {
            let tier = ImagePyramidTier(rawValue: t)!
            let key = cacheKey(photoId: photoId, effectiveHDR: effHDR, tier: tier) as NSString
            if let hit = cache(for: tier).object(forKey: key) {
                if enqueueMissing && tier < desiredTier {
                    enqueue(photoId: photoId, filePath: filePath, isHDR: isHDR, useHDR: useHDR, tier: desiredTier)
                }
                return hit.image
            }
            t -= 1
        }

        // Cross-mode RAM fallback while opposite HDR/SDR tier decodes (avoids blank flash on toggle).
        if effHDR {
            var alt = desiredTier.rawValue
            while alt >= 0 {
                let tier = ImagePyramidTier(rawValue: alt)!
                let sdrKey = cacheKey(photoId: photoId, effectiveHDR: false, tier: tier) as NSString
                if let hit = cache(for: tier).object(forKey: sdrKey) {
                    if enqueueMissing {
                        enqueue(photoId: photoId, filePath: filePath, isHDR: isHDR, useHDR: true, tier: desiredTier)
                    }
                    return hit.image
                }
                alt -= 1
            }
        }

        if enqueueMissing {
            enqueue(photoId: photoId, filePath: filePath, isHDR: isHDR, useHDR: useHDR, tier: desiredTier)
            if desiredTier > .thumb {
                enqueue(photoId: photoId, filePath: filePath, isHDR: isHDR, useHDR: useHDR, tier: .thumb)
            }
        }
        return nil
    }

    /// Synchronous Tier-0 load used ONLY on background queues when baking the full-wall overview.
    /// Never opens 50MP originals when cached `thumbs480hdr`/`thumbs320` exist on disk.
    func loadThumbSync(photoId: String, filePath: String, isHDR: Bool, useHDR: Bool) -> CIImage? {
        let effHDR = useHDR && isHDR
        let key = cacheKey(photoId: photoId, effectiveHDR: effHDR, tier: .thumb) as NSString
        if let hit = thumbCache.object(forKey: key) {
            return hit.image
        }
        let dir = currentCacheDir()
        if let entry = Self.decodeEntry(
            cacheDir: dir,
            photoId: photoId,
            filePath: filePath,
            isHDR: isHDR,
            useHDR: useHDR,
            tier: .thumb
        ) {
            thumbCache.setObject(entry, forKey: key, cost: entry.costBytes)
            return entry.image
        }
        return nil
    }

    func cachedThumbOnly(photoId: String, isHDR: Bool, useHDR: Bool) -> CIImage? {
        let effHDR = useHDR && isHDR
        let key = cacheKey(photoId: photoId, effectiveHDR: effHDR, tier: .thumb) as NSString
        if let hit = thumbCache.object(forKey: key) { return hit.image }
        if effHDR {
            let sdrKey = cacheKey(photoId: photoId, effectiveHDR: false, tier: .thumb) as NSString
            return thumbCache.object(forKey: sdrKey)?.image
        }
        return nil
    }

    private func currentCacheDir() -> URL {
        lock.lock()
        let dir = cacheDirURL
        lock.unlock()
        return dir
    }

    private func enqueue(photoId: String, filePath: String, isHDR: Bool, useHDR: Bool, tier: ImagePyramidTier) {
        let effHDR = useHDR && isHDR
        let key = cacheKey(photoId: photoId, effectiveHDR: effHDR, tier: tier)
        guard cache(for: tier).object(forKey: key as NSString) == nil else { return }

        lock.lock()
        if pendingKeys.contains(key) || inFlightKeys.contains(key) {
            lock.unlock()
            return
        }
        let priority: Int = (tier == .original) ? 30 : (tier == .medium1280 ? 20 : 10)
        let job = DecodeJob(
            key: key,
            photoId: photoId,
            filePath: filePath,
            isHDR: isHDR,
            useHDR: useHDR,
            tier: tier,
            priority: priority,
            generation: generation
        )
        pendingKeys.insert(key)
        if let idx = queue.firstIndex(where: { $0.priority < priority }) {
            queue.insert(job, at: idx)
        } else {
            queue.append(job)
        }
        pumpLocked()
        lock.unlock()
    }

    private func pumpLocked() {
        while activeWorkers < maxConcurrent && !queue.isEmpty {
            let job = queue.removeFirst()
            pendingKeys.remove(job.key)
            if job.generation != generation { continue }
            if job.tier != .thumb && !visibleIds.isEmpty && !visibleIds.contains(job.photoId) {
                continue
            }
            if cache(for: job.tier).object(forKey: job.key as NSString) != nil { continue }

            inFlightKeys.insert(job.key)
            activeWorkers += 1
            let dir = cacheDirURL

            decodeQueue.async { [weak self] in
                let entry = autoreleasepool {
                    Self.decodeEntry(
                        cacheDir: dir,
                        photoId: job.photoId,
                        filePath: job.filePath,
                        isHDR: job.isHDR,
                        useHDR: job.useHDR,
                        tier: job.tier
                    )
                }
                guard let self else { return }
                var shouldNotify = false
                self.lock.lock()
                self.inFlightKeys.remove(job.key)
                self.activeWorkers = max(0, self.activeWorkers - 1)
                if job.generation == self.generation, let entry {
                    self.cache(for: job.tier).setObject(entry, forKey: job.key as NSString, cost: entry.costBytes)
                    shouldNotify = true
                }
                self.pumpLocked()
                self.lock.unlock()

                if shouldNotify {
                    self.scheduleNotify()
                }
            }
        }
    }

    private func scheduleNotify() {
        lock.lock()
        if notifyScheduled {
            lock.unlock()
            return
        }
        notifyScheduled = true
        lock.unlock()

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.016) { [weak self] in
            guard let self else { return }
            self.lock.lock()
            self.notifyScheduled = false
            self.lock.unlock()
            self.onReady()
        }
    }

    private static func decodeEntry(
        cacheDir: URL,
        photoId: String,
        filePath: String,
        isHDR: Bool,
        useHDR: Bool,
        tier: ImagePyramidTier
    ) -> CachedCIEntry? {
        let fm = FileManager.default
        let effHDR = useHDR && isHDR

        switch tier {
        case .thumb:
            if effHDR {
                let h480 = cacheDir.appendingPathComponent("thumbs480hdr/\(photoId).jpg")
                if fm.fileExists(atPath: h480.path),
                   let ci = decodeHDRFile(url: h480, maxEdge: nil) {
                    return materialize(ci, isHDR: true)
                }
            } else {
                let s320 = cacheDir.appendingPathComponent("thumbs320/\(photoId).jpg")
                if fm.fileExists(atPath: s320.path),
                   let ci = decodeSDRFile(url: s320, maxEdge: nil) {
                    return materialize(ci, isHDR: false)
                }
            }
            guard !filePath.isEmpty, fm.fileExists(atPath: filePath) else { return nil }
            let srcURL = URL(fileURLWithPath: filePath)
            if effHDR, let ci = decodeHDRFile(url: srcURL, maxEdge: 480) {
                return materialize(ci, isHDR: true)
            }
            if let ci = decodeSDRFile(url: srcURL, maxEdge: 320) {
                return materialize(ci, isHDR: false)
            }
            return nil

        case .medium1280:
            if effHDR {
                let h1280 = cacheDir.appendingPathComponent("thumbs1280hdr/\(photoId).jpg")
                if fm.fileExists(atPath: h1280.path),
                   let ci = decodeHDRFile(url: h1280, maxEdge: nil) {
                    return materialize(ci, isHDR: true)
                }
            } else {
                let s1280 = cacheDir.appendingPathComponent("thumbs1280/\(photoId).jpg")
                if fm.fileExists(atPath: s1280.path),
                   let ci = decodeSDRFile(url: s1280, maxEdge: nil) {
                    return materialize(ci, isHDR: false)
                }
            }
            guard !filePath.isEmpty, fm.fileExists(atPath: filePath) else { return nil }
            let srcURL = URL(fileURLWithPath: filePath)
            if effHDR, let ci = decodeHDRFile(url: srcURL, maxEdge: 1280) {
                return materialize(ci, isHDR: true)
            }
            if let ci = decodeSDRFile(url: srcURL, maxEdge: 1280) {
                return materialize(ci, isHDR: false)
            }
            return nil

        case .original:
            guard !filePath.isEmpty, fm.fileExists(atPath: filePath) else { return nil }
            let srcURL = URL(fileURLWithPath: filePath)
            if effHDR, let ci = decodeHDRFile(url: srcURL, maxEdge: nil) {
                return materialize(ci, isHDR: true)
            }
            if let ci = decodeSDRFile(url: srcURL, maxEdge: nil) {
                return materialize(ci, isHDR: false)
            }
            return nil
        }
    }

    private static func decodeSDRFile(url: URL, maxEdge: Int?) -> CIImage? {
        if let maxEdge {
            guard let src = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
                  let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceThumbnailMaxPixelSize: maxEdge,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                  ] as CFDictionary) else {
                return nil
            }
            return CIImage(cgImage: cg)
        }
        guard let src = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              let ci = CIImage(contentsOf: url, options: [.applyOrientationProperty: true]) else {
            return nil
        }
        _ = src
        return ci
    }

    private static func decodeHDRFile(url: URL, maxEdge: Int?) -> CIImage? {
        if let maxEdge {
            guard let src = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
                  let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceThumbnailMaxPixelSize: maxEdge,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                  ] as CFDictionary) else {
                return nil
            }
            let sdrThumb = CIImage(cgImage: cg)
            if let gm = CIImage(contentsOf: url, options: [.auxiliaryHDRGainMap: true, .applyOrientationProperty: true]) {
                let gm0 = gm.transformed(by: CGAffineTransform(translationX: -gm.extent.minX, y: -gm.extent.minY))
                let sx = sdrThumb.extent.width / max(1, gm0.extent.width)
                let sy = sdrThumb.extent.height / max(1, gm0.extent.height)
                return sdrThumb.applyingGainMap(gm0.transformed(by: CGAffineTransform(scaleX: sx, y: sy)))
            }
            if let expanded = CIImage(contentsOf: url, options: [.expandToHDR: true, .applyOrientationProperty: true]) {
                let ex0 = expanded.transformed(by: CGAffineTransform(translationX: -expanded.extent.minX, y: -expanded.extent.minY))
                let sx = sdrThumb.extent.width / max(1, ex0.extent.width)
                let sy = sdrThumb.extent.height / max(1, ex0.extent.height)
                return ex0.transformed(by: CGAffineTransform(scaleX: sx, y: sy)).cropped(to: sdrThumb.extent)
            }
            return sdrThumb
        }

        if let expanded = CIImage(contentsOf: url, options: [.expandToHDR: true, .applyOrientationProperty: true]) {
            if expanded.contentHeadroom > 1.01 {
                return expanded
            }
            if let gm = CIImage(contentsOf: url, options: [.auxiliaryHDRGainMap: true, .applyOrientationProperty: true]),
               let base = CIImage(contentsOf: url, options: [.applyOrientationProperty: true]) {
                let gm0 = gm.transformed(by: CGAffineTransform(translationX: -gm.extent.minX, y: -gm.extent.minY))
                let b0 = base.transformed(by: CGAffineTransform(translationX: -base.extent.minX, y: -base.extent.minY))
                let sx = b0.extent.width / max(1, gm0.extent.width)
                let sy = b0.extent.height / max(1, gm0.extent.height)
                return b0.applyingGainMap(gm0.transformed(by: CGAffineTransform(scaleX: sx, y: sy)))
            }
            return expanded
        }
        return CIImage(contentsOf: url, options: [.applyOrientationProperty: true])
    }

    private static func materialize(_ image: CIImage, isHDR: Bool) -> CachedCIEntry? {
        let ext = image.extent
        let w = Int(ceil(ext.width))
        let h = Int(ceil(ext.height))
        guard w > 0, h > 0 else { return nil }
        let bpp = isHDR ? 8 : 4
        let format: CIFormat = isHDR ? .RGBAh : .RGBA8
        let cs = isHDR ? HDRCompositor.linearP3 : HDRCompositor.displayP3
        let shifted = (ext.minX != 0 || ext.minY != 0)
            ? image.transformed(by: CGAffineTransform(translationX: -ext.minX, y: -ext.minY))
            : image
        let targetRect = CGRect(x: 0, y: 0, width: w, height: h)
        if let cg = HDRCompositor.sharedContext.createCGImage(shifted, from: targetRect, format: format, colorSpace: cs) {
            return CachedCIEntry(image: CIImage(cgImage: cg), costBytes: w * h * bpp)
        }
        return CachedCIEntry(image: shifted.cropped(to: targetRect), costBytes: w * h * bpp)
    }
}

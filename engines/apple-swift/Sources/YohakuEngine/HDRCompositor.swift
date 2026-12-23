import Foundation
import CoreImage
import CoreGraphics
import ImageIO
import AppKit
import AVFoundation
import UniformTypeIdentifiers
import CryptoKit
import Metal

enum HDRCompositor {

    static let linearP3 = CGColorSpace(name: CGColorSpace.extendedLinearDisplayP3)!
    static let displayP3 = CGColorSpace(name: CGColorSpace.displayP3)!
    static let pq2100 = CGColorSpace(name: CGColorSpace.itur_2100_PQ)!
    static let srgb = CGColorSpace(name: CGColorSpace.sRGB)!

    static let metalDevice: MTLDevice? = MTLCreateSystemDefaultDevice()

    static let sharedContext: CIContext = {
        let opts: [CIContextOption: Any] = [
            .workingColorSpace: linearP3,
            .workingFormat: CIFormat.RGBAh,
            .cacheIntermediates: false,
            .priorityRequestLow: false,
        ]
        if let dev = metalDevice {
            return CIContext(mtlDevice: dev, options: opts)
        }
        return CIContext(options: opts)
    }()

    // MARK: - Stable File ID

    static func photoId(for path: String, size: Int64, mtimeMs: Double) -> String {
        let raw = "\(path)|\(size)|\(Int64(mtimeMs))"
        let digest = SHA256.hash(data: Data(raw.utf8))
        return digest.prefix(8).map { String(format: "%02x", $0) }.joined()
    }

    // MARK: - Batch Scan

    static func scanBatch(request: ScanRequest) -> [ScanPhotoResult] {
        let fm = FileManager.default
        let thumbDir = URL(fileURLWithPath: request.cacheDir).appendingPathComponent("thumbs320", isDirectory: true)
        try? fm.createDirectory(at: thumbDir, withIntermediateDirectories: true)
        let thumbSize = request.thumbSize ?? 320

        let count = request.paths.count
        var results = [ScanPhotoResult?](repeating: nil, count: count)
        let lock = NSLock()

        DispatchQueue.concurrentPerform(iterations: count) { idx in
            let path = request.paths[idx]
            let res = autoreleasepool {
                scanOne(path: path, thumbDir: thumbDir, thumbSize: thumbSize)
            }
            lock.lock()
            results[idx] = res
            lock.unlock()
        }

        return results.compactMap { $0 }
    }

    private static func scanOne(path: String, thumbDir: URL, thumbSize: Int) -> ScanPhotoResult {
        let url = URL(fileURLWithPath: path)
        let fm = FileManager.default
        let fileName = url.lastPathComponent
        let attrs = (try? fm.attributesOfItem(atPath: path)) ?? [:]
        let fileSize = (attrs[.size] as? Int64) ?? 0
        let modDate = (attrs[.modificationDate] as? Date) ?? Date()
        let mtimeMs = modDate.timeIntervalSince1970 * 1000.0
        let id = photoId(for: path, size: fileSize, mtimeMs: mtimeMs)

        guard let src = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [String: Any] else {
            return ScanPhotoResult(
                id: id, filePath: path, fileName: fileName,
                width: 0, height: 0, aspect: 1, fileSize: fileSize, mtimeMs: mtimeMs,
                dateTaken: nil, timestampMs: nil, cameraModel: nil, lensModel: nil,
                focalLength: nil, aperture: nil, shutterSpeed: nil, iso: nil, gps: nil,
                isHDR: false, headroom: 1.0, isLive: false,
                mp4Offset: nil, mp4Length: nil, presentationTimestampUs: nil, videoDuration: nil,
                oklch: OklchPayload(l: 0.5, c: 0, h: 0), dominantHex: "#808080",
                meter: nil,
                error: "Cannot decode image properties"
            )
        }

        // Handle EXIF Orientation (note: 110 Xiaomi photos have orientation 0 -> treat as 1!)
        let rawOrient = (props[kCGImagePropertyOrientation as String] as? Int) ?? 1
        let orient = (rawOrient >= 1 && rawOrient <= 8) ? rawOrient : 1
        let rawW = (props[kCGImagePropertyPixelWidth as String] as? Int) ?? 0
        let rawH = (props[kCGImagePropertyPixelHeight as String] as? Int) ?? 0
        let swapped = (orient == 5 || orient == 6 || orient == 7 || orient == 8)
        let w = swapped ? rawH : rawW
        let h = swapped ? rawW : rawH
        let aspect = h > 0 ? Double(w) / Double(h) : 1.0

        // Metadata
        let exif = props[kCGImagePropertyExifDictionary as String] as? [String: Any]
        let tiff = props[kCGImagePropertyTIFFDictionary as String] as? [String: Any]
        let gpsDict = props[kCGImagePropertyGPSDictionary as String] as? [String: Any]

        let dateTaken = (exif?[kCGImagePropertyExifDateTimeOriginal as String] as? String)
            ?? (tiff?[kCGImagePropertyTIFFDateTime as String] as? String)
        let timestampMs = parseExifDate(dateTaken) ?? mtimeMs
        let cameraModel = (tiff?[kCGImagePropertyTIFFModel as String] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let lensModel = (exif?[kCGImagePropertyExifLensModel as String] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)

        let focalLength: String? = {
            if let f = exif?[kCGImagePropertyExifFocalLength as String] as? Double {
                return String(format: "%.0fmm", f)
            }
            return nil
        }()
        let aperture: String? = {
            if let f = exif?[kCGImagePropertyExifFNumber as String] as? Double {
                return String(format: "f/%.1f", f)
            }
            return nil
        }()
        let shutterSpeed: String? = {
            if let t = exif?[kCGImagePropertyExifExposureTime as String] as? Double, t > 0 {
                return t >= 1 ? String(format: "%.1fs", t) : "1/\(Int(round(1.0 / t)))s"
            }
            return nil
        }()
        let iso: Int? = {
            if let arr = exif?[kCGImagePropertyExifISOSpeedRatings as String] as? [Int] { return arr.first }
            if let val = exif?[kCGImagePropertyExifISOSpeedRatings as String] as? Int { return val }
            return nil
        }()
        let gps: GpsPayload? = {
            guard let lat = gpsDict?[kCGImagePropertyGPSLatitude as String] as? Double,
                  let lng = gpsDict?[kCGImagePropertyGPSLongitude as String] as? Double else { return nil }
            let latRef = (gpsDict?[kCGImagePropertyGPSLatitudeRef as String] as? String) ?? "N"
            let lngRef = (gpsDict?[kCGImagePropertyGPSLongitudeRef as String] as? String) ?? "E"
            return GpsPayload(
                lat: latRef == "S" ? -lat : lat,
                lng: lngRef == "W" ? -lng : lng
            )
        }()

        // Detect HDR GainMap & real headroom using CoreImage (also check ImageIO aux data)
        var isHDR = false
        var headroom = 1.0
        if let gmAux = CGImageSourceCopyAuxiliaryDataInfoAtIndex(src, 0, kCGImageAuxiliaryDataTypeISOGainMap)
            ?? CGImageSourceCopyAuxiliaryDataInfoAtIndex(src, 0, kCGImageAuxiliaryDataTypeHDRGainMap) {
            _ = gmAux
            isHDR = true
        }
        if let hdrImg = CIImage(contentsOf: url, options: [.expandToHDR: true, .applyOrientationProperty: false]) {
            let hr = Double(hdrImg.contentHeadroom)
            if hr > 1.02 {
                isHDR = true
                headroom = min(8.0, hr)
            } else if isHDR {
                headroom = 2.0
            }
        }

        // Detect Xiaomi/Google Motion Photo (Live Photo)
        let motionInfo = MotionPhotoParser.inspect(url: url)

        // Generate cached 320px thumbnail (preserving GainMap if HDR!) + sample dominant OKLCH color & 48x48 meter
        let thumbPath = thumbDir.appendingPathComponent("\(id).jpg").path
        let colorSample: (OklchPayload, String, PhotoMeterPayload?)
        if !fm.fileExists(atPath: thumbPath) {
            colorSample = generateThumbAndSampleColor(src: src, dstPath: thumbPath, maxEdge: thumbSize, isHDR: isHDR)
        } else {
            colorSample = sampleColorFromFile(url: URL(fileURLWithPath: thumbPath))
        }

        return ScanPhotoResult(
            id: id,
            filePath: path,
            fileName: fileName,
            width: w,
            height: h,
            aspect: aspect,
            fileSize: fileSize,
            mtimeMs: mtimeMs,
            dateTaken: dateTaken,
            timestampMs: timestampMs,
            cameraModel: cameraModel,
            lensModel: lensModel,
            focalLength: focalLength,
            aperture: aperture,
            shutterSpeed: shutterSpeed,
            iso: iso,
            gps: gps,
            isHDR: isHDR,
            headroom: headroom,
            isLive: motionInfo.isLive,
            mp4Offset: motionInfo.mp4Offset,
            mp4Length: motionInfo.mp4Length,
            presentationTimestampUs: motionInfo.presentationTimestampUs,
            videoDuration: motionInfo.isLive ? 2.0 : nil,
            oklch: colorSample.0,
            dominantHex: colorSample.1,
            meter: colorSample.2,
            error: nil
        )
    }

    private static func parseExifDate(_ str: String?) -> Double? {
        guard let str = str, !str.isEmpty else { return nil }
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.dateFormat = "yyyy:MM:dd HH:mm:ss"
        if let d = fmt.date(from: str) {
            return d.timeIntervalSince1970 * 1000.0
        }
        return nil
    }

    static func generateThumbnail(srcPath: String, dstPath: String, maxEdge: Int) throws {
        let srcURL = URL(fileURLWithPath: srcPath)
        guard let src = CGImageSourceCreateWithURL(srcURL as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary) else {
            throw NSError(domain: "Yohaku", code: 30, userInfo: [NSLocalizedDescriptionKey: "Cannot open \(srcPath)"])
        }
        let isHDR = CGImageSourceCopyAuxiliaryDataInfoAtIndex(src, 0, kCGImageAuxiliaryDataTypeISOGainMap) != nil
            || CGImageSourceCopyAuxiliaryDataInfoAtIndex(src, 0, kCGImageAuxiliaryDataTypeHDRGainMap) != nil
        _ = generateThumbAndSampleColor(src: src, dstPath: dstPath, maxEdge: maxEdge, isHDR: isHDR)
    }

    private static func generateThumbAndSampleColor(
        src: CGImageSource,
        dstPath: String,
        maxEdge: Int,
        isHDR: Bool
    ) -> (OklchPayload, String, PhotoMeterPayload?) {
        let dstURL = URL(fileURLWithPath: dstPath)
        try? FileManager.default.createDirectory(at: dstURL.deletingLastPathComponent(), withIntermediateDirectories: true)

        let thumbOpts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: maxEdge,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: false,
        ]
        guard let cgThumb = CGImageSourceCreateThumbnailAtIndex(src, 0, thumbOpts as CFDictionary) else {
            return (OklchPayload(l: 0.5, c: 0, h: 0), "#808080", nil)
        }

        // Write JPEG thumbnail preserving GainMap when supported (so Safari/Chrome on XDR show real HDR thumbs!)
        var wroteWithGM = false
        if isHDR, let dest = CGImageDestinationCreateWithURL(dstURL as CFURL, UTType.jpeg.identifier as CFString, 1, nil) {
            let addOpts: [CFString: Any] = [
                kCGImageDestinationLossyCompressionQuality: 0.84,
                kCGImageDestinationImageMaxPixelSize: maxEdge,
                kCGImageDestinationPreserveGainMap: true,
            ]
            var err: Unmanaged<CFError>?
            // Try AddImageFromSource with gain map preservation first for tiny, fast HDR thumbs
            if let srcProps = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [String: Any] {
                let rawOrient = (srcProps[kCGImagePropertyOrientation as String] as? Int) ?? 1
                if rawOrient == 0 || rawOrient == 1 {
                    CGImageDestinationAddImageFromSource(dest, src, 0, addOpts as CFDictionary)
                    wroteWithGM = CGImageDestinationFinalize(dest)
                }
            }
            _ = err
        }

        if !wroteWithGM {
            if let dest = CGImageDestinationCreateWithURL(dstURL as CFURL, UTType.jpeg.identifier as CFString, 1, nil) {
                let opts: [CFString: Any] = [
                    kCGImageDestinationLossyCompressionQuality: 0.84
                ]
                CGImageDestinationAddImage(dest, cgThumb, opts as CFDictionary)
                CGImageDestinationFinalize(dest)
            }
        }

        let oklchSample = sampleDominantOklch(cgImage: cgThumb)
        let meter = computeMeter(cgImage: cgThumb)
        return (oklchSample.0, oklchSample.1, meter)
    }

    /// Generates a TRUE ISO 21496-1 Gain Map Ultra HDR JPEG preview thumbnail (exact headroom preserved!)
    // Extend the upper shoulder in linear light. Never apply to a native gain map.
    static func expandHighlights(_ image:CIImage, amount:Double) -> CIImage {
        guard amount > 0 else {return image}
        let v = CIVector(x:0,y:1,z:0,w:CGFloat(min(1,amount)*1.35))
        return image.applyingFilter("CIColorPolynomial",parameters:[
            "inputRedCoefficients":v,"inputGreenCoefficients":v,"inputBlueCoefficients":v])
    }

    static func generateHDRThumbnail(srcPath: String, dstPath: String, maxEdge: Int, gain: Double = 1, proof: RenderToneConfig? = nil) throws {
        let srcURL = URL(fileURLWithPath: srcPath)
        let dstURL = URL(fileURLWithPath: dstPath)
        try FileManager.default.createDirectory(at: dstURL.deletingLastPathComponent(), withIntermediateDirectories: true)

        guard let src = CGImageSourceCreateWithURL(srcURL as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              let cgThumb = CGImageSourceCreateThumbnailAtIndex(src, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceThumbnailMaxPixelSize: maxEdge,
                kCGImageSourceCreateThumbnailWithTransform: true,
              ] as CFDictionary) else {
            throw NSError(domain: "Yohaku", code: 31, userInfo: [NSLocalizedDescriptionKey: "Cannot create thumbnail from \(srcPath)"])
        }

        let sdrThumb = CIImage(cgImage: cgThumb)
        let qKey = CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String)
        var opts: [CIImageRepresentationOption: Any] = [qKey: 0.88]

        let cube = proof.map { buildColorCubeData(tone:$0) } ?? (Data(),1.0,true)
        let gradedSDR=applyToneFilter(to:sdrThumb,cubeInfo:cube,isHDR:false)
        var hdrThumb: CIImage?
        if let gm = CIImage(contentsOf: srcURL, options: [.auxiliaryHDRGainMap: true, .applyOrientationProperty: true]) {
            let gm0 = gm.transformed(by: CGAffineTransform(translationX: -gm.extent.minX, y: -gm.extent.minY))
            let gmScaled = gm0.transformed(by: CGAffineTransform(
                scaleX: sdrThumb.extent.width / max(1, gm0.extent.width),
                y: sdrThumb.extent.height / max(1, gm0.extent.height)
            ))
            hdrThumb = sdrThumb.applyingGainMap(gmScaled)
        } else if (proof?.expandSDR ?? 0)>0 {
            hdrThumb=sdrThumb
        } else if proof != nil, let expanded=CIImage(contentsOf:srcURL,options:[.expandToHDR:true,.applyOrientationProperty:true]) {
            // Some PQ/HLG sources contain expanded pixels instead of auxiliary gain data.
            hdrThumb=expanded.transformed(by:CGAffineTransform(
                translationX: -expanded.extent.minX, y: -expanded.extent.minY
            )).transformed(by:CGAffineTransform(
                scaleX:sdrThumb.extent.width/max(1,expanded.extent.width),
                y:sdrThumb.extent.height/max(1,expanded.extent.height)
            )).cropped(to:sdrThumb.extent)
        }
        if let hdrThumb {
            var result=applyToneFilter(to:hdrThumb,cubeInfo:cube,isHDR:true,gain:gain)
            if let proof=proof {
                result=expandHighlights(result,amount:proof.expandSDR ?? 0)
                let cap=CGFloat(max(1,proof.hdrHeadroom))
                result=result.applyingFilter("CIColorClamp",parameters:[
                    "inputMinComponents":CIVector(x:0,y:0,z:0,w:0),
                    "inputMaxComponents":CIVector(x:cap,y:cap,z:cap,w:1)
                ])
            }
            opts[.hdrImage] = result
        }

        guard let jpgData = sharedContext.jpegRepresentation(of: gradedSDR, colorSpace: displayP3, options: opts) else {
            throw NSError(domain: "Yohaku", code: 32, userInfo: [NSLocalizedDescriptionKey: "Failed encoding HDR thumbnail"])
        }
        try jpgData.write(to: dstURL, options: .atomic)
    }

    /// Generates many true ISO 21496-1 HDR thumbnails in parallel (480px for blazing viewport previews!)
    static func batchGenerateHDRThumbnails(request: BatchThumbHDRRequest) -> Int {
        let count = request.items.count
        if count == 0 { return 0 }
        let lock = NSLock()
        var okCount = 0
        let fm = FileManager.default
        DispatchQueue.concurrentPerform(iterations: count) { idx in
            let item = request.items[idx]
            if fm.fileExists(atPath: item.dstPath) {
                lock.lock(); okCount += 1; lock.unlock()
                return
            }
            autoreleasepool {
                do {
                    try generateHDRThumbnail(srcPath: item.srcPath, dstPath: item.dstPath, maxEdge: request.maxEdge, gain:item.gain ?? 1, proof:item.proof)
                    lock.lock(); okCount += 1; lock.unlock()
                } catch {
                    // skip corrupt file gracefully
                }
            }
        }
        return okCount
    }

    private static func sampleColorFromFile(url: URL) -> (OklchPayload, String, PhotoMeterPayload?) {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let cg = CGImageSourceCreateImageAtIndex(src, 0, nil) else {
            return (OklchPayload(l: 0.5, c: 0, h: 0), "#808080", nil)
        }
        let oklchSample = sampleDominantOklch(cgImage: cg)
        return (oklchSample.0, oklchSample.1, computeMeter(cgImage: cg))
    }

    static func computeMeter(cgImage: CGImage) -> PhotoMeterPayload? {
        let size = 48
        let total = size * size
        var bytes = [UInt8](repeating: 0, count: total * 4)
        guard let ctx = CGContext(
            data: &bytes,
            width: size,
            height: size,
            bitsPerComponent: 8,
            bytesPerRow: size * 4,
            space: srgb,
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else { return nil }
        ctx.interpolationQuality = .medium
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: size, height: size))

        var levels = [Double]()
        levels.reserveCapacity(total)
        var warm = 0.0
        var green = 0.0
        var neutral = 0.0
        var chroma = 0.0

        for i in 0..<total {
            let r = Double(bytes[i * 4]) / 255.0
            let g = Double(bytes[i * 4 + 1]) / 255.0
            let b = Double(bytes[i * 4 + 2]) / 255.0
            let y = 0.2126 * r + 0.7152 * g + 0.0722 * b
            let c = max(r, max(g, b)) - min(r, min(g, b))
            levels.append(y)
            chroma += c
            if y > 0.24 && y < 0.9 && c < 0.105 {
                warm += r - b
                green += g - (r + b) * 0.5
                neutral += 1.0
            }
        }
        levels.sort()
        func quantile(_ p: Double) -> Double {
            let idx = max(0, min(levels.count - 1, Int(floor(Double(levels.count) * p))))
            return levels[idx]
        }
        let countD = Double(levels.count)
        let weight = max(neutral, countD * 0.15)
        return PhotoMeterPayload(
            low: quantile(0.1),
            mid: quantile(0.5),
            high: quantile(0.96),
            chroma: chroma / countD,
            warm: warm / weight,
            green: green / weight
        )
    }

    private static func sampleDominantOklch(cgImage: CGImage) -> (OklchPayload, String) {
        let size = 16
        guard let (ctx, bytes) = ProceduralMaterials.makeTopDownBitmapBytes(width: size, height: size) else {
            return (OklchPayload(l: 0.5, c: 0, h: 0), "#808080")
        }
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: size, height: size))

        var sumR = 0.0, sumG = 0.0, sumB = 0.0, sumW = 0.0
        for i in 0..<(size * size) {
            let r = Double(bytes[i * 4]) / 255.0
            let g = Double(bytes[i * 4 + 1]) / 255.0
            let b = Double(bytes[i * 4 + 2]) / 255.0
            let mx = max(r, max(g, b))
            let mn = min(r, min(g, b))
            let sat = mx > 0.01 ? (mx - mn) / mx : 0.0
            // Weight more saturated pixels slightly higher so sky/foliage/autumn hues dominate cleanly
            let w = 0.35 + sat * 1.65
            sumR += r * w
            sumG += g * w
            sumB += b * w
            sumW += w
        }
        let r = max(0, min(1, sumR / max(1, sumW)))
        let g = max(0, min(1, sumG / max(1, sumW)))
        let b = max(0, min(1, sumB / max(1, sumW)))
        let hex = String(format: "#%02X%02X%02X", Int(round(r * 255)), Int(round(g * 255)), Int(round(b * 255)))
        let oklch = rgbToOklch(r: r, g: g, b: b)
        return (oklch, hex)
    }

    static func rgbToOklch(r: Double, g: Double, b: Double) -> OklchPayload {
        func toLin(_ v: Double) -> Double {
            v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
        }
        let lr = toLin(r), lg = toLin(g), lb = toLin(b)
        let l = 0.4122214708 * lr + 0.5363325363 * lg + 0.0514459929 * lb
        let m = 0.2119034982 * lr + 0.6806995451 * lg + 0.1073969566 * lb
        let s = 0.0883024619 * lr + 0.2817188376 * lg + 0.6299787005 * lb

        let l_ = cbrt(l), m_ = cbrt(m), s_ = cbrt(s)
        let L = 0.2104542553 * l_ + 0.7936177850 * m_ - 0.0040720468 * s_
        let A = 1.9779984951 * l_ - 2.4285922050 * m_ + 0.4505937099 * s_
        let B = 0.0259040371 * l_ + 0.7827717662 * m_ - 0.8086757660 * s_

        let C = hypot(A, B)
        var H = atan2(B, A) * 180.0 / .pi
        if H < 0 { H += 360.0 }
        return OklchPayload(l: L, c: C, h: H)
    }

    // MARK: - 10-Preset Japanese Film Color Grading (HDR-Preserving!)

    struct FilmGradeProfile {
        let exposure: Double
        let contrast: Double
        let highlights: Double
        let shadows: Double
        let temperature: Double
        let tint: Double
        let saturation: Double
        let fade: Double
        let shadowRGB: (Double, Double, Double)
        let highlightRGB: (Double, Double, Double)
        let mono: Bool
        let sCurve: Double
    }

    static func filmProfile(for id: String) -> FilmGradeProfile {
        switch id {
        case "airy":
            return FilmGradeProfile(exposure: 0.22, contrast: -0.14, highlights: 0.08, shadows: 0.20, temperature: -0.02, tint: -0.03, saturation: -0.12, fade: 0.06, shadowRGB: (-0.015, 0.015, 0.042), highlightRGB: (0.025, 0.020, 0.005), mono: false, sCurve: 0.06)
        case "classicNeg":
            return FilmGradeProfile(exposure: -0.04, contrast: 0.14, highlights: -0.10, shadows: 0.06, temperature: 0.08, tint: -0.04, saturation: -0.16, fade: 0.075, shadowRGB: (-0.035, 0.028, 0.048), highlightRGB: (0.065, 0.020, -0.032), mono: false, sCurve: 0.22)
        case "classicChrome":
            return FilmGradeProfile(exposure: 0.0, contrast: 0.10, highlights: -0.14, shadows: 0.10, temperature: -0.04, tint: -0.02, saturation: -0.28, fade: 0.045, shadowRGB: (-0.018, 0.012, 0.028), highlightRGB: (0.028, 0.022, -0.006), mono: false, sCurve: 0.18)
        case "pro400h":
            return FilmGradeProfile(exposure: 0.26, contrast: -0.12, highlights: 0.04, shadows: 0.22, temperature: -0.06, tint: -0.09, saturation: -0.08, fade: 0.055, shadowRGB: (-0.028, 0.032, 0.038), highlightRGB: (0.025, 0.032, 0.012), mono: false, sCurve: 0.08)
        case "portra400":
            return FilmGradeProfile(exposure: 0.12, contrast: -0.06, highlights: -0.04, shadows: 0.14, temperature: 0.12, tint: 0.03, saturation: -0.06, fade: 0.05, shadowRGB: (0.012, 0.004, -0.010), highlightRGB: (0.060, 0.032, -0.024), mono: false, sCurve: 0.14)
        case "warmCream":
            return FilmGradeProfile(exposure: 0.18, contrast: -0.12, highlights: -0.06, shadows: 0.18, temperature: 0.20, tint: 0.04, saturation: -0.14, fade: 0.085, shadowRGB: (0.028, 0.012, -0.016), highlightRGB: (0.072, 0.045, -0.028), mono: false, sCurve: 0.10)
        case "softMist":
            return FilmGradeProfile(exposure: 0.08, contrast: -0.22, highlights: -0.10, shadows: 0.26, temperature: -0.05, tint: 0.01, saturation: -0.32, fade: 0.115, shadowRGB: (0.012, 0.018, 0.032), highlightRGB: (0.018, 0.016, 0.020), mono: false, sCurve: 0.05)
        case "nordicBlue":
            return FilmGradeProfile(exposure: 0.08, contrast: 0.04, highlights: -0.08, shadows: 0.14, temperature: -0.20, tint: 0.02, saturation: -0.20, fade: 0.055, shadowRGB: (-0.032, 0.002, 0.058), highlightRGB: (-0.012, 0.018, 0.048), mono: false, sCurve: 0.14)
        case "monochrome":
            return FilmGradeProfile(exposure: 0.06, contrast: 0.18, highlights: -0.08, shadows: 0.10, temperature: 0.04, tint: 0, saturation: -1.0, fade: 0.055, shadowRGB: (0.008, 0.004, -0.004), highlightRGB: (0.018, 0.012, -0.006), mono: true, sCurve: 0.26)
        case "daylight": return FilmGradeProfile(exposure: 0.08, contrast: 0.11, highlights: -0.12, shadows: 0.08, temperature: 0.09, tint: -0.03, saturation: 0.14, fade: 0.022, shadowRGB: (-0.016, 0.005, 0.018), highlightRGB: (0.046, 0.013, -0.027), mono: false, sCurve: 0.16)
        case "tungsten": return FilmGradeProfile(exposure: 0.03, contrast: 0.22, highlights: -0.16, shadows: 0.06, temperature: -0.09, tint: 0.03, saturation: -0.09, fade: 0.024, shadowRGB: (-0.04, 0.023, 0.065), highlightRGB: (0.08, 0.016, -0.046), mono: false, sCurve: 0.22)
        case "slide50": return FilmGradeProfile(exposure: -0.08, contrast: 0.18, highlights: -0.08, shadows: -0.08, temperature: -0.02, tint: 0.02, saturation: 0.26, fade: 0.008, shadowRGB: (-0.023, 0.003, 0.033), highlightRGB: (0.03, 0.018, -0.013), mono: false, sCurve: 0.25)
        case "rose": return FilmGradeProfile(exposure: 0.22, contrast: -0.14, highlights: -0.18, shadows: 0.17, temperature: 0.06, tint: 0.13, saturation: -0.18, fade: 0.08, shadowRGB: (0.022, -0.011, 0.035), highlightRGB: (0.055, 0.005, 0.008), mono: false, sCurve: 0.07)
        case "chrome": return FilmGradeProfile(exposure: -0.07, contrast: 0.09, highlights: -0.12, shadows: 0.18, temperature: -0.12, tint: -0.04, saturation: 0.04, fade: 0.026, shadowRGB: (-0.02, 0.03, 0.036), highlightRGB: (0.025, 0.018, 0.024), mono: false, sCurve: 0.19)
        case "print": return FilmGradeProfile(exposure: 0.04, contrast: 0.23, highlights: -0.2, shadows: 0.07, temperature: 0.02, tint: 0, saturation: -1, fade: 0.024, shadowRGB: (0.006, 0.008, 0.012), highlightRGB: (0.016, 0.01, 0.003), mono: false, sCurve: 0.29)
        default:
            return FilmGradeProfile(exposure: 0, contrast: 0, highlights: 0, shadows: 0, temperature: 0, tint: 0, saturation: 0, fade: 0, shadowRGB: (0, 0, 0), highlightRGB: (0, 0, 0), mono: false, sCurve: 0)
        }
    }

    static func buildColorCubeData(tone: RenderToneConfig, dim: Int = 33) -> (data: Data, saturation: Double, isIdentity: Bool) {
        let prof = filmProfile(for: tone.preset)
        let s = max(0, min(1, tone.strength))
        let effExp = tone.exposure + prof.exposure * s
        let effCon = (tone.contrast ?? tone.softContrast) + prof.contrast * s
        let effHi = (tone.highlights ?? 0) + prof.highlights * s
        let effSh = (tone.shadows ?? tone.liftShadows) + prof.shadows * s
        let effTemp = (tone.temperature ?? tone.warmth) + prof.temperature * s
        let effTint = (tone.tint ?? 0) + prof.tint * s
        let effFade = max(0, min(0.35, (tone.fade ?? 0) + prof.fade * s))
        let effSCurve = prof.sCurve * s
        let mono = prof.mono && s > 0.35
        let effSat = mono ? max(0, 1.0 - s) : max(0, min(1.8, 1.0 + (tone.saturation ?? 0) + prof.saturation * s))

        let shR = prof.shadowRGB.0 * s, shG = prof.shadowRGB.1 * s, shB = prof.shadowRGB.2 * s
        let hiR = prof.highlightRGB.0 * s, hiG = prof.highlightRGB.1 * s, hiB = prof.highlightRGB.2 * s

        let isIdentity = abs(effExp) < 0.004 && abs(effCon) < 0.004 && abs(effHi) < 0.004 && abs(effSh) < 0.004 &&
            abs(effTemp) < 0.004 && abs(effTint) < 0.004 && abs(effFade) < 0.004 && abs(effSCurve) < 0.004 &&
            abs(effSat - 1.0) < 0.006 && (abs(shR) + abs(shG) + abs(shB) + abs(hiR) + abs(hiG) + abs(hiB)) < 0.004

        if isIdentity { return (Data(), 1.0, true) }

        let expMul = pow(2.0, effExp * 0.68)
        let conSlope = max(0.55, min(1.65, 1.0 + effCon * 0.88))
        let tempR = effTemp * 0.14, tempB = -effTemp * 0.14
        let tintG = -effTint * 0.10, tintRB = effTint * 0.05

        func gradeCh(_ x0: Double, _ shShift: Double, _ hiShift: Double, _ wbShift: Double) -> Double {
            // Smooth shoulder avoids a clipped plateau when lifting a dark frame.
            let exposed = x0 * expMul
            var y = exposed
            if expMul > 1 && exposed > 0.78 {
                let k = (exposed-0.78)/(expMul-0.78)
                y = 0.78 + (exposed-0.78)/(1+k*(expMul-1)/0.22)
            }
            y += effSh * 0.34 * pow(1 - y, 2.2) * y * 3.1
            y += effHi * 0.30 * pow(y, 2.0) * (1 - y) * 2.8
            if effSCurve > 0.002 {
                let sv = y * y * (3 - 2 * y)
                y += (sv - y) * effSCurve
            }
            y = (y - 0.48) * conSlope + 0.48
            let sm = (1 - y) * (1 - y)
            let hm = y * y
            y += shShift * sm + hiShift * hm + wbShift * (0.35 + 0.65 * sin(.pi * max(0, min(1, y))))
            y = effFade + y * (1 - effFade * 1.15)
            return max(0, min(1, y))
        }

        var floats = [Float]()
        floats.reserveCapacity(dim * dim * dim * 4)
        // Compute the film response curves once per axis, not per cube voxel.
        let axis = (0..<dim).map { Double($0)/Double(dim-1) }
        let reds = axis.map { gradeCh($0, shR, hiR, tempR + tintRB) }
        let greens = axis.map { gradeCh($0, shG, hiG, tintG) }
        let blues = axis.map { gradeCh($0, shB, hiB, tempB + tintRB) }
        for b0 in blues {
            for g0 in greens {
                for r0 in reds {
                    var r = r0, g = g0, b = b0
                    let luma = 0.2126 * r + 0.7152 * g + 0.0722 * b
                    r = max(0, min(1, luma + (r - luma) * effSat))
                    g = max(0, min(1, luma + (g - luma) * effSat))
                    b = max(0, min(1, luma + (b - luma) * effSat))
                    floats.append(Float(r))
                    floats.append(Float(g))
                    floats.append(Float(b))
                    floats.append(1.0)
                }
            }
        }
        return (floats.withUnsafeBufferPointer { Data(buffer: $0) }, effSat, false)
    }

    static func applyToneFilter(to image: CIImage, tone: RenderToneConfig, isHDR: Bool) -> CIImage {
        let cubeInfo = buildColorCubeData(tone: tone)
        return applyToneFilter(to: image, cubeInfo: cubeInfo, isHDR: isHDR)
    }

    static func applyToneFilter(to image: CIImage, cubeInfo: (data: Data, saturation: Double, isIdentity: Bool), isHDR: Bool, gain: Double = 1) -> CIImage {
        if cubeInfo.isIdentity && (!isHDR || gain == 1) { return image }
        let origExtent = image.extent

        // Separate HDR highlight excess (>1.0) so Japanese film looks keep bright HDR highlights glowing!
        var base = image
        var excess: CIImage? = nil
        if isHDR {
            if let clamp = CIFilter(name: "CIColorClamp") {
                clamp.setValue(image, forKey: kCIInputImageKey)
                clamp.setValue(CIVector(x: 0, y: 0, z: 0, w: 0), forKey: "inputMinComponents")
                clamp.setValue(CIVector(x: 1, y: 1, z: 1, w: 1), forKey: "inputMaxComponents")
                if let c = clamp.outputImage { base = c }
            }
            if let minus1 = CIFilter(name: "CIColorMatrix", parameters: [
                kCIInputImageKey: image,
                "inputBiasVector": CIVector(x: -1, y: -1, z: -1, w: 0),
            ])?.outputImage,
               let exClamp = CIFilter(name: "CIColorClamp", parameters: [
                kCIInputImageKey: minus1,
                "inputMinComponents": CIVector(x: 0, y: 0, z: 0, w: 0),
                "inputMaxComponents": CIVector(x: 100, y: 100, z: 100, w: 1),
               ])?.outputImage {
                let f=CGFloat(max(0.4,min(1.6,gain)))
                excess = gain == 1 ? exClamp : exClamp.applyingFilter("CIColorMatrix",parameters:[
                    "inputRVector":CIVector(x:f,y:0,z:0,w:0),
                    "inputGVector":CIVector(x:0,y:f,z:0,w:0),
                    "inputBVector":CIVector(x:0,y:0,z:f,w:0)
                ])
            }
        }

        if !cubeInfo.isIdentity, let cube = CIFilter(name: "CIColorCubeWithColorSpace") {
            cube.setValue(33, forKey: "inputCubeDimension")
            cube.setValue(cubeInfo.data, forKey: "inputCubeData")
            cube.setValue(displayP3, forKey: "inputColorSpace")
            cube.setValue(base, forKey: kCIInputImageKey)
            if let out = cube.outputImage { base = out }
        }

        if isHDR, let ex = excess, let add = CIFilter(name: "CIAdditionCompositing") {
            // Re-add HDR highlight sparkle cleanly on top of graded SDR base without doubling alpha
            // (Avoid settingAlphaOne(in:), which triggers a CoreImage/GainMap encoder bug zeroing bg)
            add.setValue(ex, forKey: kCIInputImageKey)
            add.setValue(base, forKey: kCIInputBackgroundImageKey)
            if let out = add.outputImage,
               let norm = CIFilter(name: "CIColorMatrix", parameters: [
                kCIInputImageKey: out,
                "inputRVector": CIVector(x: 2, y: 0, z: 0, w: 0),
                "inputGVector": CIVector(x: 0, y: 2, z: 0, w: 0),
                "inputBVector": CIVector(x: 0, y: 0, z: 2, w: 0),
                "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 0.5),
               ])?.outputImage {
                base = norm
            }
        }

        return base.cropped(to: origExtent)
    }

    // MARK: - Helper: Load Photo Fitted (Cover) into Inner Frame Rect

    static func fitCover(
        source: CIImage,
        targetWidth: CGFloat,
        targetHeight: CGFloat,
        cropX: Double,
        cropY: Double,
        cropZoom: Double
    ) -> CIImage {
        let srcExt = source.extent
        let sw = max(1, srcExt.width)
        let sh = max(1, srcExt.height)
        // Re-origin source to (0, 0)
        let normalized = source.transformed(by: CGAffineTransform(translationX: -srcExt.minX, y: -srcExt.minY))

        let zoom = CGFloat(max(1.0, cropZoom))
        let scaleCover = max(targetWidth / sw, targetHeight / sh) * zoom
        let scaled = normalized.transformed(by: CGAffineTransform(scaleX: scaleCover, y: scaleCover))

        let scaledW = sw * scaleCover
        let scaledH = sh * scaleCover
        let excessX = max(0, scaledW - targetWidth)
        let excessY = max(0, scaledH - targetHeight)

        // cropX/Y in -0.5..0.5 (note: Y flipped between UI top-down and CI bottom-up)
        let cx = max(-0.5, min(0.5, cropX))
        let cy = max(-0.5, min(0.5, cropY))
        let offsetX = (scaledW - targetWidth) * 0.5 + CGFloat(cx) * excessX
        let offsetY = (scaledH - targetHeight) * 0.5 - CGFloat(cy) * excessY

        return scaled
            .transformed(by: CGAffineTransform(translationX: -offsetX, y: -offsetY))
            .cropped(to: CGRect(x: 0, y: 0, width: targetWidth, height: targetHeight))
    }

    // MARK: - Helper: Create Clipped Mask CGImage for Frame Shape (Corner Radius / Deckle / Stamp)

    static func createClipMask(
        width: Int,
        height: Int,
        cornerRadius: CGFloat,
        frame: String,
        decorSeed: UInt32,
        feather: CGFloat = 0
    ) -> CGImage? {
        guard cornerRadius > 0.5 || feather > 0 else { return nil }
        guard let ctx = ProceduralMaterials.makeTopDownContext(width: width, height: height) else { return nil }
        let bounds = CGRect(x: 0, y: 0, width: width, height: height)
        ctx.setFillColor(CGColor(gray: 0, alpha: 1))
        ctx.fill(bounds)
        let steps = feather > 0 ? 48 : 1
        for step in 1...steps {
            let t = CGFloat(step) / CGFloat(steps)
            let inset = min(bounds.width,bounds.height) * feather * t
            let r = max(0, min(cornerRadius, min(bounds.width,bounds.height)/2) - inset)
            let smooth = t*t*(3-2*t)
            ctx.setFillColor(CGColor(gray: smooth, alpha: 1))
            ctx.addPath(CGPath(roundedRect: bounds.insetBy(dx: inset, dy: inset), cornerWidth:r, cornerHeight:r, transform:nil))
            ctx.fillPath()
        }
        return ctx.makeImage()
    }

    // Clamp to this photograph before convolution so nearby tiles and the
    // mounting paper cannot bleed into its edge. The centre is untouched.
    static func edgeFocus(_ input: CIImage, amount: Double, corner: CGFloat) -> CIImage {
        let box = input.extent
        guard amount > 0, let mask = createClipMask(
            width: max(1,Int(box.width.rounded())), height: max(1,Int(box.height.rounded())),
            cornerRadius: corner, frame: "borderless", decorSeed: 0, feather: 0.26) else { return input }
        let radius = min(box.width,box.height) * amount * 0.036
        let soft = input.clampedToExtent().applyingGaussianBlur(sigma:radius).cropped(to:box)
        let maskImage = CIImage(cgImage:mask).transformed(by:CGAffineTransform(
            scaleX:box.width/CGFloat(mask.width), y:box.height/CGFloat(mask.height)))
        return input.applyingFilter("CIBlendWithMask",parameters:[
            kCIInputBackgroundImageKey:soft,kCIInputMaskImageKey:maskImage
        ]).cropped(to:box)
    }

    // Grain belongs to the emulsion, never to the wall, mount or typography.
    static func photoGrain(_ image: CIImage, amount grainAmt: Double) -> CIImage {
            if grainAmt > 0.015, let noise = CIFilter(name: "CIRandomGenerator")?.outputImage {
                let scale = CGFloat(min(0.14, grainAmt * 0.18))
                let grainMul = CIFilter(name: "CIColorMatrix", parameters: [
                    kCIInputImageKey: noise,
                    "inputRVector": CIVector(x: scale * 0.33, y: scale * 0.33, z: scale * 0.33, w: 0),
                    "inputGVector": CIVector(x: scale * 0.33, y: scale * 0.33, z: scale * 0.33, w: 0),
                    "inputBVector": CIVector(x: scale * 0.33, y: scale * 0.33, z: scale * 0.33, w: 0),
                    "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 0),
                    "inputBiasVector": CIVector(x: 1 - scale * 0.5, y: 1 - scale * 0.5, z: 1 - scale * 0.5, w: 1),
                ])?.outputImage?.cropped(to: image.extent)
                if let gCI = grainMul, let mul = CIFilter(name: "CIMultiplyCompositing") {
                    mul.setValue(gCI, forKey: kCIInputImageKey)
                    mul.setValue(image, forKey: kCIInputBackgroundImageKey)
                    if let result = mul.outputImage { return result.cropped(to: image.extent) }
                }
            }
            return image
    }

    // MARK: - Main Scene / Tile Render Pipeline (HDR + SDR!)

    // Record the same ordered card stack as the still renderer. Only the image
    // inside a successfully decoded aperture changes between movie frames.
    final class Playback {
        let clips: Set<String>
        var steps: [(CIImage, (String) -> CIImage) -> CIImage] = []
        init(clips: Set<String>) { self.clips = clips }

        func frame(_ source: (String) -> CIImage) -> CIImage {
            var image = CIImage.empty()
            for step in steps { image = step(image, source) }
            return image
        }
    }

    static let previewImageCache: NSCache<NSString, CIImage> = {
        let c = NSCache<NSString, CIImage>()
        c.countLimit = 800
        return c
    }()

    static func clearPreviewImageCache() {
        previewImageCache.removeAllObjects()
    }

    static func renderToGPUTexture(_ image: CIImage, bounds: CGRect, isHDR: Bool) -> CIImage {
        let w = max(1, Int(ceil(bounds.width)))
        let h = max(1, Int(ceil(bounds.height)))
        let targetCS = isHDR ? linearP3 : displayP3
        guard let device = metalDevice else {
            if let cg = sharedContext.createCGImage(image, from: bounds, format: isHDR ? .RGBAh : .RGBA8, colorSpace: targetCS) {
                return CIImage(cgImage: cg)
            }
            return image.cropped(to: bounds)
        }
        let desc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: isHDR ? .rgba16Float : .rgba8Unorm,
            width: w,
            height: h,
            mipmapped: false
        )
        desc.usage = [.shaderRead, .renderTarget]
        desc.storageMode = .private
        guard let tex = device.makeTexture(descriptor: desc) else {
            return image.cropped(to: bounds)
        }
        let shifted = (bounds.minX != 0 || bounds.minY != 0)
            ? image.transformed(by: CGAffineTransform(translationX: -bounds.minX, y: -bounds.minY))
            : image
        let targetBounds = CGRect(x: 0, y: 0, width: w, height: h)
        if let queue = previewCommandQueue, let cmd = queue.makeCommandBuffer() {
            let dest = CIRenderDestination(width: w, height: h, pixelFormat: desc.pixelFormat, commandBuffer: cmd, mtlTextureProvider: { tex })
            dest.colorSpace = targetCS
            dest.isFlipped = false
            _ = try? sharedContext.startTask(toRender: shifted, to: dest)
            cmd.commit()
            cmd.waitUntilCompleted()
        } else {
            sharedContext.render(shifted, to: tex, commandBuffer: nil, bounds: targetBounds, colorSpace: targetCS)
        }
        return CIImage(mtlTexture: tex, options: [.colorSpace: targetCS])?.cropped(to: targetBounds) ?? image.cropped(to: bounds)
    }

    private static let previewCommandQueue: MTLCommandQueue? = metalDevice?.makeCommandQueue()

    static func cachedLoadCIImage(path: String, useHDR: Bool, isHDR: Bool, neededEdge: Int, nativeMaxEdge: Int) -> CIImage? {
        let bucket = neededEdge < nativeMaxEdge - 256 ? max(128, min(2048, ((neededEdge + 127) / 128) * 128)) : 0
        let key = "\(path)|\(useHDR && isHDR ? 1 : 0)|\(bucket)" as NSString
        if let hit = previewImageCache.object(forKey: key) {
            return hit
        }
        let photoURL = URL(fileURLWithPath: path)
        var loaded: CIImage?
        if bucket > 0,
           let imgSrc = CGImageSourceCreateWithURL(photoURL as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
           let thumbCG = CGImageSourceCreateThumbnailAtIndex(imgSrc, 0, [
               kCGImageSourceCreateThumbnailFromImageAlways: true,
               kCGImageSourceThumbnailMaxPixelSize: bucket,
               kCGImageSourceCreateThumbnailWithTransform: true,
           ] as CFDictionary) {
            let sdrThumb = CIImage(cgImage: thumbCG)
            if useHDR && isHDR {
                let rawHDR: CIImage
                if let gm = CIImage(contentsOf: photoURL, options: [.auxiliaryHDRGainMap: true, .applyOrientationProperty: true]) {
                    let gm0 = gm.transformed(by: CGAffineTransform(translationX: -gm.extent.minX, y: -gm.extent.minY))
                    let gmScaled = gm0.transformed(by: CGAffineTransform(
                        scaleX: sdrThumb.extent.width / max(1, gm0.extent.width),
                        y: sdrThumb.extent.height / max(1, gm0.extent.height)
                    ))
                    rawHDR = sdrThumb.applyingGainMap(gmScaled)
                } else {
                    rawHDR = CIImage(contentsOf: photoURL, options: [.expandToHDR: true, .applyOrientationProperty: true]) ?? sdrThumb
                }
                // Materialize once into cached CGImage so subsequent preview passes hit RAM (<0.1ms) without re-decoding JPEG/gain map
                if let hdrCG = sharedContext.createCGImage(rawHDR, from: sdrThumb.extent, format: .RGBAh, colorSpace: linearP3) {
                    loaded = CIImage(cgImage: hdrCG)
                } else {
                    loaded = rawHDR
                }
            } else {
                loaded = sdrThumb
            }
        } else {
            if useHDR && isHDR {
                let rawHDR = CIImage(contentsOf: photoURL, options: [.expandToHDR: true, .applyOrientationProperty: true])
                    ?? CIImage(contentsOf: photoURL, options: [.applyOrientationProperty: true])
                if let rawHDR,
                   let hdrCG = sharedContext.createCGImage(rawHDR, from: rawHDR.extent, format: .RGBAh, colorSpace: linearP3) {
                    loaded = CIImage(cgImage: hdrCG)
                } else {
                    loaded = rawHDR
                }
            } else {
                loaded = CIImage(contentsOf: photoURL, options: [.applyOrientationProperty: true])
            }
        }
        if let loaded {
            previewImageCache.setObject(loaded, forKey: key)
        }
        return loaded
    }

    static func applyLiveTone(to image: CIImage, tone: RenderToneConfig, isHDR: Bool) -> CIImage {
        let cube = buildColorCubeData(tone: tone)
        var result = applyToneFilter(to: image, cubeInfo: cube, isHDR: isHDR, gain: 1.0)
        if let grain = tone.grain, grain > 0.001 {
            result = photoGrain(result, amount: grain)
        }
        if isHDR {
            let maxHead = CGFloat(max(1.0, tone.hdrHeadroom))
            if let clampF = CIFilter(name: "CIColorClamp", parameters: [
                kCIInputImageKey: result,
                "inputMinComponents": CIVector(x: 0, y: 0, z: 0, w: 0),
                "inputMaxComponents": CIVector(x: maxHead, y: maxHead, z: maxHead, w: 1),
            ])?.outputImage {
                result = clampF.cropped(to: image.extent)
            }
        }
        return result.cropped(to: image.extent)
    }

    static func renderLayers(
        manifest: RenderSceneManifest,
        playback: Playback? = nil,
        onlyOverlayAfterZ: Int? = nil,
        skipOverlayAtOrAboveZ: Int? = nil,
        useImageCache: Bool = false
    ) -> (hdr: CIImage, sdr: CIImage) {
        let tw = Int(round(manifest.tileRect.width))
        let th = Int(round(manifest.tileRect.height))
        let tileCanvasRect = CGRect(x: 0, y: 0, width: tw, height: th)
        let fullW = manifest.logicalWidth * manifest.exportScale
        let fullH = manifest.logicalHeight * manifest.exportScale
        let s = manifest.exportScale
        let useHDR = manifest.useHDR && manifest.tone.hdrEnabled

        // Determine surface & background
        let isUnderlayPass = (onlyOverlayAfterZ == nil)
        var accHDR = CIImage(color: .clear).cropped(to: tileCanvasRect)
        var accSDR = CIImage(color: .clear).cropped(to: tileCanvasRect)

        let compositeOver: (CIImage, inout CIImage) -> Void = { top, base in
            base = top.composited(over: base).cropped(to: tileCanvasRect)
        }
        var recording = false
        let compositeBoth: (CIImage) -> Void = { top in
            if recording, let playback {
                playback.steps.append { base, _ in top.composited(over:base).cropped(to:tileCanvasRect) }
                return
            }
            if useHDR { compositeOver(top, &accHDR) }
            compositeOver(top, &accSDR)
        }

        if isUnderlayPass {
            var bgCG: CGImage? = nil
            switch manifest.styleId {
            case "photowall":
                bgCG = ProceduralMaterials.renderSurfaceTile(
                    surface: manifest.photowall.surface,
                    tintHex: manifest.photowall.surfaceTint,
                    strength: manifest.photowall.surfaceTextureStrength,
                    vignette: manifest.photowall.vignetteStrength,
                    tileRect: manifest.tileRect,
                    fullWidth: fullW,
                    fullHeight: fullH,
                    exportScale: s
                )
            case "polaroid":
                let pol = manifest.polaroid
                bgCG = ProceduralMaterials.renderSurfaceTile(
                    surface: pol?.surface ?? "linen",
                    tintHex: pol?.surfaceTint ?? "#E6E0D3",
                    strength: pol?.surfaceTextureStrength ?? 0.8,
                    vignette: 0.24,
                    tileRect: manifest.tileRect,
                    fullWidth: fullW,
                    fullHeight: fullH,
                    exportScale: s
                )
            case "film":
                let isLight = manifest.film.stockColor == "ivoryLight" || (manifest.film.style ?? "") == "slideMount"
                let glow = (manifest.film.lightboxGlow ?? true) && !isLight
                if glow {
                    if let lCtx = ProceduralMaterials.makeTopDownContext(width: tw, height: th) {
                        let cs = CGColorSpace(name: CGColorSpace.displayP3) ?? CGColorSpaceCreateDeviceRGB()
                        let gColors = [
                            ProceduralMaterials.cgColor("#FFFDF9"),
                            ProceduralMaterials.cgColor("#FCF7EA"),
                            ProceduralMaterials.cgColor("#F1EADB"),
                            ProceduralMaterials.cgColor("#E4DBCA"),
                        ] as CFArray
                        if let rg = CGGradient(colorsSpace: cs, colors: gColors, locations: [0.0, 0.45, 0.82, 1.0]) {
                            let cx = CGFloat(fullW * 0.5 - manifest.tileRect.x)
                            let cy = CGFloat(fullH * 0.48 - manifest.tileRect.y)
                            let r0 = CGFloat(min(fullW, fullH) * 0.12)
                            let r1 = CGFloat(hypot(fullW, fullH) * 0.62)
                            lCtx.drawRadialGradient(rg, startCenter: CGPoint(x: cx, y: cy), startRadius: r0, endCenter: CGPoint(x: cx, y: cy), endRadius: r1, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
                            bgCG = lCtx.makeImage()
                        }
                    }
                }
                if bgCG == nil {
                    let bgHex = isLight ? "#F6F3EC" : "#E5E0D7"
                    bgCG = ProceduralMaterials.renderSurfaceTile(
                        surface: "washi",
                        tintHex: bgHex,
                        strength: 0.34,
                        vignette: isLight ? 0.08 : 0.16,
                        tileRect: manifest.tileRect,
                        fullWidth: fullW,
                        fullHeight: fullH,
                        exportScale: s
                    )
                }
            case "zine":
                bgCG = ProceduralMaterials.renderSurfaceTile(
                    surface: "washi",
                    tintHex: manifest.zine.bgColor,
                    strength: 0.28,
                    vignette: 0.08,
                    tileRect: manifest.tileRect,
                    fullWidth: fullW,
                    fullHeight: fullH,
                    exportScale: s
                )
            case "chromatic":
                bgCG = ProceduralMaterials.renderSurfaceTile(
                    surface: "plaster",
                    tintHex: manifest.chromatic?.bgColor ?? "#FAF8F3",
                    strength: 0.12,
                    vignette: 0.0,
                    tileRect: manifest.tileRect,
                    fullWidth: fullW,
                    fullHeight: fullH,
                    exportScale: s
                )
            case "postcard":
                let pc = manifest.postcard
                bgCG = ProceduralMaterials.renderSurfaceTile(
                    surface: pc?.surface ?? "kraft",
                    tintHex: pc?.surfaceTint ?? "#E2D4BD",
                    strength: pc?.surfaceTextureStrength ?? 0.68,
                    vignette: 0.22,
                    tileRect: manifest.tileRect,
                    fullWidth: fullW,
                    fullHeight: fullH,
                    exportScale: s
                )
            case "gallery":
                bgCG = ProceduralMaterials.renderSurfaceTile(
                    surface: "plaster",
                    tintHex: manifest.gallery?.wallColor ?? "#F2EFE8",
                    strength: 0.28,
                    vignette: 0.16,
                    tileRect: manifest.tileRect,
                    fullWidth: fullW,
                    fullHeight: fullH,
                    exportScale: s
                )
            case "calendar":
                bgCG = ProceduralMaterials.renderSurfaceTile(
                    surface: "washi",
                    tintHex: manifest.calendar?.bgColor ?? "#F7F4EC",
                    strength: 0.24,
                    vignette: 0.05,
                    tileRect: manifest.tileRect,
                    fullWidth: fullW,
                    fullHeight: fullH,
                    exportScale: s
                )
            default: // standard
                bgCG = ProceduralMaterials.renderSurfaceTile(
                    surface: "plaster",
                    tintHex: manifest.standard.bgColor,
                    strength: 0.0,
                    vignette: 0.0,
                    tileRect: manifest.tileRect,
                    fullWidth: fullW,
                    fullHeight: fullH,
                    exportScale: s
                )
            }

            if let cg = bgCG {
                let bgCI = CIImage(cgImage: cg)
                if useHDR { accHDR = bgCI.cropped(to: tileCanvasRect) }
                accSDR = bgCI.cropped(to: tileCanvasRect)
            }

            if (manifest.styleId == "photowall" || manifest.styleId == "gallery"),
               let id=manifest.photowall.backgroundId,
               manifest.placed.contains(where:{$0.photoId==id && !$0.hidden}),
               let asset=manifest.assets.first(where:{$0.id==id}),
               let image=CIImage(contentsOf:URL(fileURLWithPath:asset.filePath),options:[.applyOrientationProperty:true]){
                let mix=CGFloat(manifest.photowall.backgroundMix ?? 0.45)
                let wallpaper=fitCover(source:image,targetWidth:fullW,targetHeight:fullH,cropX:0,cropY:0,cropZoom:1)
                    .transformed(by:CGAffineTransform(translationX:-manifest.tileRect.x,y:manifest.tileRect.height+manifest.tileRect.y-fullH))
                    .cropped(to:tileCanvasRect).applyingFilter("CIColorMatrix",parameters:["inputAVector":CIVector(x:0,y:0,z:0,w:mix)])
                accSDR=wallpaper.composited(over:accSDR)
                if useHDR {accHDR=wallpaper.composited(over:accHDR)}
            }

            // Decorations (film strips, zine headers, chapter lines)
            if !manifest.decorations.isEmpty,
               let dCtx = ProceduralMaterials.makeTopDownContext(width: tw, height: th) {
                dCtx.clear(CGRect(x: 0, y: 0, width: tw, height: th))
                // Reuse the vector outline as an alpha matte. Fit once in full
                // poster coordinates, then crop to this tile in each luminance plane.
                var masked = false
                if let d = manifest.decorations.first(where: { $0.kind == "poster" }),
                   let mark = d.art?.first, let id = mark.photoId,
                   let asset = manifest.assets.first(where: { $0.id == id }) {
                    let url = URL(fileURLWithPath:asset.filePath)
                    ProceduralMaterials.drawDecorations(ctx:dCtx,decorations:[d],styleId:manifest.styleId,
                        filmCfg:manifest.film,zineCfg:manifest.zine,tileRect:manifest.tileRect,exportScale:s,
                        usePbr3D:manifest.materialRenderMode == "pbr3d")
                    if let matte = dCtx.makeImage(), let src = CIImage(contentsOf:url,options:[.applyOrientationProperty:true]) {
                        let mask = CIImage(cgImage:matte)
                        func fill(_ image:CIImage, over base:CIImage) -> CIImage {
                            let fitted = fitCover(source:image,targetWidth:d.width*s,targetHeight:d.height*s,
                                cropX:mark.cropX ?? 0,cropY:mark.cropY ?? 0,cropZoom:mark.zoom ?? 1)
                                .transformed(by:CGAffineTransform(translationX:d.x*s-manifest.tileRect.x,
                                    y:manifest.tileRect.height+manifest.tileRect.y-(d.y+d.height)*s))
                            return fitted.applyingFilter("CIBlendWithAlphaMask",parameters:[
                                kCIInputBackgroundImageKey:base,kCIInputMaskImageKey:mask]).cropped(to:tileCanvasRect)
                        }
                        accSDR = fill(src,over:accSDR)
                        if useHDR {
                            let expanded = asset.isHDR ? CIImage(contentsOf:url,options:[.applyOrientationProperty:true,.expandToHDR:true]) : nil
                            accHDR = fill(expanded ?? src,over:accHDR)
                        }
                        masked = true
                    }
                    dCtx.clear(tileCanvasRect)
                }
                ProceduralMaterials.drawDecorations(
                    ctx: dCtx,
                    decorations: manifest.decorations.filter { $0.kind != "ephemera" && $0.kind != "sticker" && !(masked && $0.kind == "poster") },
                    styleId: manifest.styleId,
                    filmCfg: manifest.film,
                    zineCfg: manifest.zine,
                    tileRect: manifest.tileRect,
                    exportScale: s,
                    usePbr3D: manifest.materialRenderMode == "pbr3d"
                )
                if let dCG = dCtx.makeImage() {
                    let dCI = CIImage(cgImage: dCG)
                    compositeBoth(dCI)
                }
            }
        }

        // Index assets by id
        var assetById: [String: RenderPhotoAsset] = [:]
        for a in manifest.assets { assetById[a.id] = a }

        let sortedPlaced = manifest.placed.sorted { $0.zIndex < $1.zIndex }
        let isFreeform = (manifest.styleId == "photowall" || manifest.styleId == "polaroid")
        let isSlideMount = (manifest.styleId == "film" && (manifest.film.style ?? "") == "slideMount")
        let isHasselblad = (manifest.styleId == "film" && (manifest.film.style ?? "") == "hasselblad")

        let tileRectExpanded = CGRect(
            x: manifest.tileRect.x - 160 * s,
            y: manifest.tileRect.y - 160 * s,
            width: manifest.tileRect.width + 320 * s,
            height: manifest.tileRect.height + 320 * s
        )

        let flatten: (CIImage) -> CIImage = { image in
            guard let cg = sharedContext.createCGImage(image, from:tileCanvasRect,
                format:useHDR ? .RGBAh : .RGBA8, colorSpace:useHDR ? linearP3 : displayP3) else { return image }
            return CIImage(cgImage:cg)
        }
        let animated = playback?.clips ?? []
        if let playback {
            let paper = flatten(useHDR ? accHDR : accSDR)
            playback.steps.append { _, _ in paper }
            recording = true
        }
        let isPostcard = manifest.styleId == "postcard"
        let isGallery = manifest.styleId == "gallery"

        // Pre-filter visible items for this tile
        let visibleItems: [(RenderPlacedPhoto, RenderPhotoAsset)] = sortedPlaced.compactMap { item in
            if item.hidden { return nil }
            if let minZ = onlyOverlayAfterZ, item.zIndex < minZ { return nil }
            if let maxZ = skipOverlayAtOrAboveZ, item.zIndex >= maxZ { return nil }
            guard let asset = assetById[item.photoId] else { return nil }
            let outerW = item.width * s
            let outerH = item.height * s
            let diag = hypot(outerW, outerH) * 0.68
            let itemBounds = CGRect(x: item.x * s - diag, y: item.y * s - diag, width: diag * 2, height: diag * 2)
            return itemBounds.intersects(tileRectExpanded) ? (item, asset) : nil
        }

        // Precompute 33^3 3D color-grading LUT ONCE per render pass (avoids rebuilding per photo!)
        let baseCube = buildColorCubeData(tone: manifest.tone)

        // Process in parallel-decoded batches of 16 for 5x-8x speedup + flat RAM!
        let batchSize = 16
        let matLock = NSLock()
        struct PreppedPatch {
            let window: ((CIImage) -> CIImage)?
            let backing: CIImage?
            let photoSDR: CIImage?
            let photoHDR: CIImage?
            let overlay: CIImage?
        }

        var bStart = 0
        while bStart < visibleItems.count {
            let bEnd = min(visibleItems.count, bStart + batchSize)
            let batchSlice = Array(visibleItems[bStart..<bEnd])
            var prepped = [PreppedPatch?](repeating: nil, count: batchSlice.count)
            let pLock = NSLock()

            DispatchQueue.concurrentPerform(iterations: batchSlice.count) { bi in
                let (item, asset) = batchSlice[bi]
                let patch: PreppedPatch = autoreleasepool {
                    let outerW = item.width * s
                    let outerH = item.height * s
                    let cx = item.x * s
                    let cy = item.y * s
                    let frameId: String = {
                        if manifest.styleId == "photowall" { return item.frameOverride ?? manifest.photowall.frame }
                        if manifest.styleId == "polaroid" { return "polaroid" }
                        if isGallery { return "galleryMat" }
                        return "borderless"
                    }()
                    let borderScale: Double = {
                        if manifest.styleId == "photowall" { return manifest.photowall.frameBorderWidth }
                        if manifest.styleId == "polaroid" { return (manifest.polaroid?.format ?? "mini") == "wide" ? 0.85 : 1.08 }
                        if isGallery { return manifest.gallery?.matWidth ?? 1.1 }
                        return 1.0
                    }()
                    let innerRect: CGRect = {
                        if isPostcard {
                            let ins = min(outerW, outerH) * 0.055
                            return CGRect(x: ins, y: ins, width: max(4, outerW - ins * 2), height: max(4, outerH - ins * 2))
                        }
                        if isSlideMount {
                            let insX = outerW * 0.11
                            let insY = outerH * 0.13
                            return CGRect(x: insX, y: insY, width: max(4, outerW - insX * 2), height: max(4, outerH - insY * 2))
                        }
                        return ProceduralMaterials.computeInnerPhotoRect(outerW: outerW, outerH: outerH, frame: frameId, borderScale: borderScale)
                    }()

                    let frameColorHex = manifest.styleId == "polaroid" ? (manifest.polaroid?.paperTint ?? "#FCF9F2") : manifest.photowall.frameColor
                    let shadowElev = manifest.styleId == "photowall"
                        ? manifest.photowall.shadowElevation
                        : (manifest.styleId == "polaroid" ? (manifest.polaroid?.shadowElevation ?? 1.1) : (isPostcard ? (manifest.postcard?.shadowElevation ?? 0.9) : 0.0))
                    let shadowSoft = manifest.styleId == "photowall" ? manifest.photowall.shadowSoftness : 1.1
                    let shadowWarm = manifest.styleId == "photowall" ? manifest.photowall.shadowWarmth : 0.65
                    let lightAng = manifest.styleId == "photowall" ? manifest.photowall.lightAngle : (manifest.polaroid?.lightAngle ?? 132)

                    let padMargin = (isFreeform || isPostcard || isGallery) ? max(28.0 * s, min(outerW, outerH) * 0.25 * max(0.8, shadowElev)) : 8.0 * s
                    let patchW = max(2, Int(ceil(outerW + padMargin * 2)))
                    let patchH = max(2, Int(ceil(outerH + padMargin * 2)))
                    let localOuter = CGRect(x: padMargin, y: padMargin, width: outerW, height: outerH)
                    let localInner = CGRect(
                        x: padMargin + innerRect.minX,
                        y: padMargin + innerRect.minY,
                        width: innerRect.width,
                        height: innerRect.height
                    )

                    let tileCenterX = CGFloat(cx - manifest.tileRect.x)
                    let tileCenterY = CGFloat(manifest.tileRect.height - (cy - manifest.tileRect.y))
                    let rotRad = CGFloat(-item.rotation * .pi / 180.0)

                    let placePatch: (CIImage) -> CIImage = { img in
                        let t1 = CGAffineTransform(translationX: -CGFloat(patchW) * 0.5, y: -CGFloat(patchH) * 0.5)
                        let t2 = CGAffineTransform(rotationAngle: rotRad)
                        let t3 = CGAffineTransform(translationX: tileCenterX, y: tileCenterY)
                        return img.transformed(by: t1.concatenating(t2).concatenating(t3))
                    }

                    // 1. Frame Backing + Shadow
                    var backCI: CIImage? = nil
                    if isFreeform && frameId != "postcard" {
                        if let fCtx = ProceduralMaterials.makeTopDownContext(width: patchW, height: patchH) {
                            fCtx.clear(CGRect(x: 0, y: 0, width: patchW, height: patchH))
                            ProceduralMaterials.drawFrameBacking(
                                ctx: fCtx, outerRect: localOuter, innerRect: localInner,
                                frame: frameId, frameColorHex: frameColorHex, lift:manifest.photowall.lift,
                                shadowElevation: shadowElev, shadowStrength: manifest.photowall.shadowStrength ?? 1, shadowSoftness: shadowSoft, shadowWarmth: shadowWarm,
                                lightAngleDeg: lightAng, decorSeed: item.decorSeed ?? 12345, scale: CGFloat(s),
                                asset: asset,
                                showPolaroidCaption: manifest.styleId == "polaroid" ? ((manifest.polaroid?.showDateStamp ?? true) || (manifest.polaroid?.showCameraStamp ?? true)) : manifest.photowall.polaroidCaption,
                                showDateInCaption: manifest.styleId == "polaroid" ? (manifest.polaroid?.showDateStamp ?? true) : (manifest.photowall.showDateStamp ?? true),
                                captionOverride: item.captionOverride,
                                showCameraInCaption: manifest.styleId == "polaroid" ? (manifest.polaroid?.showCameraStamp ?? true) : (manifest.photowall.showCameraStamp ?? true)
                            )
                            if let cg = fCtx.makeImage() { backCI = placePatch(CIImage(cgImage: cg)) }
                        }
                    } else if (isSlideMount || isPostcard || frameId == "postcard"), let art = item.art {
                        if let ctx = ProceduralMaterials.makeTopDownContext(width: patchW, height: patchH) {
                            ctx.clear(CGRect(x:0,y:0,width:patchW,height:patchH))
                            let elevation = (isSlideMount ? 0.55 : shadowElev)*s
                            let strength = isFreeform ? manifest.photowall.shadowStrength ?? 1 : 1
                            let softness = isFreeform ? shadowSoft : 1
                            ctx.setShadow(offset:CGSize(width:3*elevation,height: -8*elevation),blur:16*elevation*softness,color:ProceduralMaterials.cgColor("#271b10",alpha:0.23*strength))
                            let r = (art.first?.r ?? 0)*s
                            ctx.setFillColor(ProceduralMaterials.cgColor(art.first?.ink ?? "#fbf6e7"))
                            ctx.addPath(CGPath(roundedRect:localOuter,cornerWidth:r,cornerHeight:r,transform:nil))
                            ctx.fillPath()
                            ctx.setShadow(offset:.zero,blur:0,color:nil)
                            ctx.translateBy(x:localOuter.minX,y:localOuter.minY)
                            ctx.scaleBy(x:s,y:s)
                            ProceduralMaterials.drawPrint(ctx,art)
                            if let cg=ctx.makeImage() { backCI = placePatch(CIImage(cgImage:cg)) }
                        }
                    } else if isGallery, let gal = manifest.gallery {
                        if let gCtx = ProceduralMaterials.makeTopDownContext(width: patchW, height: patchH) {
                            gCtx.clear(CGRect(x: 0, y: 0, width: patchW, height: patchH))
                            if let art = item.art {
                                let depth = min(outerW,outerH)*0.035
                                gCtx.setShadow(offset:CGSize(width:depth*0.5,height: -depth*1.5),blur:depth*2.4,color:ProceduralMaterials.cgColor("#261e18",alpha:0.28))
                                gCtx.setFillColor(ProceduralMaterials.cgColor("#654832"))
                                gCtx.fill(localOuter)
                                gCtx.setShadow(offset:.zero,blur:0,color:nil)
                                gCtx.saveGState()
                                gCtx.translateBy(x:localOuter.minX,y:localOuter.minY)
                                gCtx.scaleBy(x:s,y:s)
                                ProceduralMaterials.drawPrint(gCtx,art)
                                gCtx.restoreGState()
                                gCtx.setStrokeColor(ProceduralMaterials.cgColor("#402a16",alpha:0.3))
                                gCtx.setLineWidth(depth*0.22)
                                gCtx.stroke(localInner)
                            } else {
                                ProceduralMaterials.drawGalleryFrameBacking(ctx: gCtx, outerRect: localOuter, innerRect: localInner, material: gal.frameMaterial, placardText: item.placardText, showPlacard: gal.showPlacards, scale: CGFloat(s))
                            }
                            if let cg = gCtx.makeImage() { backCI = placePatch(CIImage(cgImage: cg)) }
                        }
                    } else if manifest.styleId == "standard" && manifest.standard.borderWidth > 0.1 {
                        if let bCtx = ProceduralMaterials.makeTopDownContext(width: patchW, height: patchH) {
                            bCtx.clear(CGRect(x: 0, y: 0, width: patchW, height: patchH))
                            let cr = manifest.standard.tileShape == "circle" ? min(outerW,outerH)*0.5 :
                                manifest.standard.tileShape == "rounded" ? min(outerW,outerH)*0.14 : min(min(outerW,outerH)*0.5, manifest.standard.cornerRadius * s)
                            bCtx.setFillColor(ProceduralMaterials.cgColor(manifest.standard.borderColor))
                            bCtx.addPath(CGPath(roundedRect: localOuter, cornerWidth: cr, cornerHeight: cr, transform: nil))
                            bCtx.fillPath()
                            if let cg = bCtx.makeImage() { backCI = placePatch(CIImage(cgImage: cg)) }
                        }
                    }

                    // 2. Photo Content
                    var outPSDR: CIImage? = nil
                    var outPHDR: CIImage? = nil
                    var window: ((CIImage) -> CIImage)?
                    do {
                        let toneCube = item.photoTone.map { buildColorCubeData(tone: $0) } ?? baseCube
                        let photoURL = URL(fileURLWithPath: asset.filePath)
                        let bw = manifest.styleId == "standard" ? CGFloat(manifest.standard.borderWidth * s) : 0
                        let photoTargetW = max(2, localInner.width - bw * 2)
                        let photoTargetH = max(2, localInner.height - bw * 2)
                        let photoCorner: CGFloat = {
                            if manifest.styleId == "standard" {
                                let ts = manifest.standard.tileShape ?? "rect"
                                if ts == "circle" { return min(photoTargetW, photoTargetH) * 0.5 }
                                if ts == "rounded" { return min(photoTargetW, photoTargetH) * 0.14 }
                                return CGFloat(max(0, manifest.standard.cornerRadius * s - bw))
                            }
                            if manifest.styleId == "chromatic" {
                                let ts = manifest.chromatic?.tileShape ?? "rect"
                                if ts == "circle" { return min(photoTargetW, photoTargetH) * 0.5 }
                                if ts == "rounded" { return min(photoTargetW, photoTargetH) * 0.14 }
                                return CGFloat((manifest.chromatic?.cornerRadius ?? 0) * s)
                            }
                            return 0
                        }()

                        let offsetX = localInner.minX + bw
                        let offsetY = CGFloat(patchH) - (localInner.maxY - bw)
                        let patchTransform = CGAffineTransform(translationX: offsetX, y: offsetY)
                            .concatenating(CGAffineTransform(translationX: -CGFloat(patchW) * 0.5, y: -CGFloat(patchH) * 0.5))
                            .concatenating(CGAffineTransform(rotationAngle: rotRad))
                            .concatenating(CGAffineTransform(translationX: tileCenterX, y: tileCenterY))

                        if animated.contains(asset.id) {
                            let feather = manifest.styleId == "standard" ? manifest.standard.feather ?? 0 : 0
                            let mask = (photoCorner > 0.5 || feather > 0) ? createClipMask(
                                width:max(1,Int(photoTargetW.rounded())),height:max(1,Int(photoTargetH.rounded())),
                                cornerRadius:photoCorner,frame:frameId,decorSeed:item.decorSeed ?? 1,feather:feather) : nil
                            let bounds = CGRect(x:0,y:0,width:photoTargetW,height:photoTargetH)
                            window = { frame in
                                var image = frame.transformed(by:CGAffineTransform(scaleX:photoTargetW/frame.extent.width,
                                    y:photoTargetH/frame.extent.height)).cropped(to:bounds)
                                if let mask {
                                    let matte = CIImage(cgImage:mask).transformed(by:CGAffineTransform(
                                        scaleX:photoTargetW/CGFloat(mask.width),y:photoTargetH/CGFloat(mask.height)))
                                    image = image.applyingFilter("CIBlendWithMask",parameters:[
                                        kCIInputMaskImageKey:matte,kCIInputBackgroundImageKey:CIImage(color:.clear).cropped(to:bounds)]).cropped(to:bounds)
                                }
                                return image.transformed(by:patchTransform)
                            }
                        } else {
                            let neededEdge = max(64, Int(ceil(max(photoTargetW, photoTargetH) * 1.5 * max(1, CGFloat(item.cropZoom)))))
                            let nativeMaxEdge = max(asset.width, asset.height)
                            var srcSDR: CIImage?
                            var srcHDR: CIImage?

                            if useImageCache {
                                srcSDR = cachedLoadCIImage(path: asset.filePath, useHDR: false, isHDR: asset.isHDR, neededEdge: neededEdge, nativeMaxEdge: nativeMaxEdge)
                                if useHDR {
                                    srcHDR = asset.isHDR
                                        ? cachedLoadCIImage(path: asset.filePath, useHDR: true, isHDR: true, neededEdge: neededEdge, nativeMaxEdge: nativeMaxEdge)
                                        : srcSDR
                                }
                            } else if neededEdge < nativeMaxEdge - 256,
                               let imgSrc = CGImageSourceCreateWithURL(photoURL as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
                               let thumbCG = CGImageSourceCreateThumbnailAtIndex(imgSrc, 0, [
                                kCGImageSourceCreateThumbnailFromImageAlways: true,
                                kCGImageSourceThumbnailMaxPixelSize: neededEdge,
                                kCGImageSourceCreateThumbnailWithTransform: true,
                               ] as CFDictionary) {
                                let sdrThumb = CIImage(cgImage: thumbCG)
                                srcSDR = sdrThumb
                                if useHDR {
                                    if asset.isHDR {
                                        if let gm = CIImage(contentsOf: photoURL, options: [.auxiliaryHDRGainMap: true, .applyOrientationProperty: true]) {
                                            let gm0 = gm.transformed(by: CGAffineTransform(translationX: -gm.extent.minX, y: -gm.extent.minY))
                                            let gmScaled = gm0.transformed(by: CGAffineTransform(
                                                scaleX: sdrThumb.extent.width / max(1, gm0.extent.width),
                                                y: sdrThumb.extent.height / max(1, gm0.extent.height)
                                            ))
                                            srcHDR = sdrThumb.applyingGainMap(gmScaled)
                                        } else {
                                            srcHDR = CIImage(contentsOf: photoURL, options: [.expandToHDR: true, .applyOrientationProperty: true]) ?? sdrThumb
                                        }
                                    } else {
                                        srcHDR = sdrThumb
                                    }
                                }
                            } else {
                                srcSDR = CIImage(contentsOf: photoURL, options: [.applyOrientationProperty: true])
                                if useHDR {
                                    srcHDR = CIImage(contentsOf: photoURL, options: [.expandToHDR: true, .applyOrientationProperty: true])
                                }
                            }

                            if let baseSDR = srcSDR {
                                var fitSDR = fitCover(source: baseSDR, targetWidth: photoTargetW, targetHeight: photoTargetH, cropX: item.cropX, cropY: item.cropY, cropZoom: item.cropZoom)
                                fitSDR = applyToneFilter(to: fitSDR, cubeInfo: toneCube, isHDR: false)

                                var fitHDR: CIImage? = nil
                                if useHDR {
                                    let baseHDR = srcHDR ?? baseSDR
                                    var hImg = fitCover(source: baseHDR, targetWidth: photoTargetW, targetHeight: photoTargetH, cropX: item.cropX, cropY: item.cropY, cropZoom: item.cropZoom)
                                    hImg = applyToneFilter(to: hImg, cubeInfo: toneCube, isHDR: true, gain: item.highlightGain ?? 1)
                                    if !asset.isHDR { hImg=expandHighlights(hImg,amount:manifest.tone.expandSDR ?? 0) }
                                    let maxHead = CGFloat(max(1.0, manifest.tone.hdrHeadroom))
                                    if maxHead < 8.0, let clampF = CIFilter(name: "CIColorClamp") {
                                        clampF.setValue(hImg, forKey: kCIInputImageKey)
                                        clampF.setValue(CIVector(x: 0, y: 0, z: 0, w: 0), forKey: "inputMinComponents")
                                        clampF.setValue(CIVector(x: maxHead, y: maxHead, z: maxHead, w: 1), forKey: "inputMaxComponents")
                                        if let clamped = clampF.outputImage { hImg = clamped }
                                    }
                                    fitHDR = hImg
                                }

                                let blur = manifest.styleId == "standard" ? manifest.standard.edgeBlur ?? 0 : 0
                                fitSDR = edgeFocus(fitSDR, amount:blur, corner:photoCorner)
                                fitHDR = fitHDR.map { edgeFocus($0, amount:blur, corner:photoCorner) }
                                let grain = manifest.tone.grain ?? 0
                                fitSDR = photoGrain(fitSDR, amount: grain)
                                fitHDR = fitHDR.map { photoGrain($0, amount: grain) }
                                let feather = manifest.styleId == "standard" ? manifest.standard.feather ?? 0 : 0
                                if photoCorner > 0.5 || feather > 0,
                                   let maskCG = createClipMask(width: max(1, Int(round(photoTargetW))), height: max(1, Int(round(photoTargetH))), cornerRadius: photoCorner, frame: frameId, decorSeed: item.decorSeed ?? 1, feather: feather) {
                                    let maskCI = CIImage(cgImage: maskCG).transformed(by: CGAffineTransform(scaleX: photoTargetW / CGFloat(maskCG.width), y: photoTargetH / CGFloat(maskCG.height)))
                                    let clear = CIImage(color: .clear).cropped(to: CGRect(x: 0, y: 0, width: photoTargetW, height: photoTargetH))
                                    if let blend = CIFilter(name: "CIBlendWithMask") {
                                        blend.setValue(fitSDR, forKey: kCIInputImageKey)
                                        blend.setValue(clear, forKey: kCIInputBackgroundImageKey)
                                        blend.setValue(maskCI, forKey: kCIInputMaskImageKey)
                                        if let out = blend.outputImage { fitSDR = out }
                                        if let hImg = fitHDR {
                                            blend.setValue(hImg, forKey: kCIInputImageKey)
                                            if let out = blend.outputImage { fitHDR = out }
                                        }
                                    }
                                }

                                // Materialize compact per-photo patch before rotating/compositing into large canvas
                                // Prevents Metal 3D-LUT texture binding overflow (black tiles / horizontal cuts) on Apple Silicon!
                                let needMatSDR = (playback != nil && !useHDR) || !toneCube.isIdentity || photoCorner > 0.5 || feather > 0 || grain > 0 || blur > 0
                                if needMatSDR || useHDR {
                                    matLock.lock()
                                    if needMatSDR, let mS = sharedContext.createCGImage(fitSDR, from: fitSDR.extent, format: .RGBA8, colorSpace: displayP3) {
                                        fitSDR = CIImage(cgImage: mS)
                                    }
                                    if useHDR, let hImg = fitHDR, let mH = sharedContext.createCGImage(hImg, from: hImg.extent, format: .RGBAh, colorSpace: linearP3) {
                                        fitHDR = CIImage(cgImage: mH)
                                    }
                                    matLock.unlock()
                                }

                                outPSDR = fitSDR.transformed(by: patchTransform)
                                if let hImg = fitHDR { outPHDR = hImg.transformed(by: patchTransform) }
                            }
                        }
                    }

                    // 3. Overlays: Fasteners / Postcard stamps & postmark / Film amber date / Contact sheet pencil
                    var overCI: CIImage? = nil
                    let needsFastener = isFreeform && (manifest.styleId == "photowall" || (manifest.styleId == "polaroid" && (manifest.polaroid?.garlandTwine ?? false)))
                    let fastenerId = manifest.styleId == "photowall" ? (item.fastenerOverride ?? manifest.photowall.fastener) : (item.fastenerOverride ?? "woodenPeg")
                    let needFilmDate = manifest.styleId == "film" && (manifest.film.showDateImprint ?? false) && (asset.dateTaken != nil)
                    let needContactPencil = isHasselblad && manifest.film.heroGreasePencil && item.isHero

                    if (needsFastener && fastenerId != "none") || isPostcard || frameId == "postcard" || needFilmDate || needContactPencil || isHasselblad {
                        if let tCtx = ProceduralMaterials.makeTopDownContext(width: patchW, height: patchH) {
                            tCtx.clear(CGRect(x: 0, y: 0, width: patchW, height: patchH))
                            if let art = item.imprint {
                                tCtx.saveGState()
                                tCtx.translateBy(x:localOuter.minX,y:localOuter.minY)
                                tCtx.scaleBy(x:s,y:s)
                                ProceduralMaterials.drawPrint(tCtx,art)
                                tCtx.restoreGState()
                            }
                            if needsFastener && fastenerId != "none" {
                                let fix=manifest.photowall.mountMode=="twine" ? nil : manifest.photowall.fixing
                                let dx:Double=fix=="left" ? -0.31 : fix=="right" ? 0.31 : fix=="varied" ? (Double((item.decorSeed ?? 0)%7)-3)*0.095 : 0
                                let offsets:[Double]=fastenerId=="photoCorners" ? [0] : fix=="pair" ? [-0.31,0.31] : [dx]
                                for offset in offsets {
                                tCtx.saveGState()
                                tCtx.translateBy(x:offset*outerW,y:0)
                                ProceduralMaterials.drawFastener(
                                    ctx: tCtx, outerRect: localOuter, innerRect: localInner,
                                    fastener: fastenerId,
                                    colorHex: item.fastenerColorOverride ?? manifest.photowall.fastenerColor,
                                    tapeVariant: fix == nil ? (item.tapeVariant ?? 0) : 0,
                                    lightAngleDeg: lightAng, decorSeed: item.decorSeed ?? 12345, scale: CGFloat(s),
                                    usePbr3D: manifest.materialRenderMode == "pbr3d"
                                )
                                tCtx.restoreGState()
                                }
                            }
                            if isHasselblad {
                                // Iconic twin tiny V-notches along the left edge of each Hasselblad 6x6 frame!
                                let ns = max(2.5, min(outerW, outerH) * 0.022)
                                tCtx.setFillColor(ProceduralMaterials.cgColor(manifest.film.stockColor == "ivoryLight" ? "#F5F2EB" : "#1E1D1B"))
                                for nyFrac in [0.14, 0.24] {
                                    let ny = localInner.minY + localInner.height * CGFloat(nyFrac)
                                    tCtx.beginPath()
                                    tCtx.move(to: CGPoint(x: localInner.minX - 0.5, y: ny - ns * 0.7))
                                    tCtx.addLine(to: CGPoint(x: localInner.minX + ns * 1.1, y: ny))
                                    tCtx.addLine(to: CGPoint(x: localInner.minX - 0.5, y: ny + ns * 0.7))
                                    tCtx.closePath()
                                    tCtx.fillPath()
                                }
                            }
                            if needContactPencil {
                                tCtx.setStrokeColor(ProceduralMaterials.cgColor("#D16652", alpha: 0.85))
                                tCtx.setLineWidth(max(2.0, min(outerW, outerH) * 0.025))
                                tCtx.strokeEllipse(in: localInner.insetBy(dx: -6 * CGFloat(s), dy: -6 * CGFloat(s)))
                            }
                            if let cg = tCtx.makeImage() { overCI = placePatch(CIImage(cgImage: cg)) }
                        }
                    }

                    return PreppedPatch(window: window, backing: backCI, photoSDR: outPSDR, photoHDR: outPHDR, overlay: overCI)
                }
                pLock.lock()
                prepped[bi] = patch
                pLock.unlock()
            }

            // Composite batch sequentially in exact zIndex order
            for (index, patch) in prepped.enumerated() {
                guard let p = patch else { continue }
                if let b = p.backing { compositeBoth(b) }
                if let playback {
                    if let window = p.window {
                        let id = batchSlice[index].1.id
                        playback.steps.append { base, source in
                            window(source(id)).composited(over:base).cropped(to:tileCanvasRect)
                        }
                    } else if let photo = useHDR ? p.photoHDR : p.photoSDR { compositeBoth(photo) }
                } else {
                    if let ps = p.photoSDR { compositeOver(ps, &accSDR) }
                    if useHDR, let ph = p.photoHDR { compositeOver(ph, &accHDR) }
                }
                if let o = p.overlay { compositeBoth(o) }

            }

            if let playback {
                playback.steps.append { image, _ in flatten(image) }
                bStart = bEnd
                continue
            }
            // Flush DAG once per batch of 16
            if let sCG = sharedContext.createCGImage(accSDR, from: tileCanvasRect, format: .RGBA8, colorSpace: displayP3) {
                accSDR = CIImage(cgImage: sCG)
            }
            if useHDR, let hCG = sharedContext.createCGImage(accHDR, from: tileCanvasRect, format: .RGBAh, colorSpace: linearP3) {
                accHDR = CIImage(cgImage: hCG)
            }
            bStart = bEnd
        }


        // Optical Gaussian-Blurred Atmospheric Lighting & Grain & Master Canvas Outer Frame & Stamp
        let shouldDrawTopChrome = (skipOverlayAtOrAboveZ == nil)
        if shouldDrawTopChrome {
            let atmMode: String
            let atmInt: Double
            let atmAng: Double
            let atmSoft: Double
            let atmWarm: Double
            if let atm = manifest.atmosphere {
                atmMode = atm.mode
                atmInt = atm.intensity
                atmAng = atm.angle
                atmSoft = atm.softness
                atmWarm = atm.warmth
            } else {
                let komoOn = (manifest.styleId == "photowall" && manifest.photowall.komorebi)
                atmMode = komoOn ? "komorebi" : "none"
                atmInt = manifest.photowall.komorebiStrength
                atmAng = manifest.photowall.lightAngle
                atmSoft = 0.85
                atmWarm = 0.66
            }

            if atmMode != "none" && atmInt > 0.01 {
                let masks = ProceduralMaterials.makeAtmosphereMasks(
                    mode: atmMode,
                    intensity: atmInt,
                    angleDeg: atmAng,
                    softness: atmSoft,
                    warmth: atmWarm,
                    fullWidth: fullW,
                    fullHeight: fullH
                )
                let blurRad = max(2.0, (atmMode == "komorebi" ? 9.0 : atmMode == "venetianSoft" ? 10.0 : 16.0) * atmSoft)
                let mapToTile: (CGImage) -> CIImage = { cg in
                    let raw = CIImage(cgImage: cg)
                    let blurred = raw.clampedToExtent()
                        .applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: blurRad])
                        .cropped(to: raw.extent)
                    let sx = CGFloat(fullW / max(1.0, Double(cg.width)))
                    let sy = CGFloat(fullH / max(1.0, Double(cg.height)))
                    return blurred
                        .transformed(by: CGAffineTransform(scaleX: sx, y: sy))
                        .transformed(by: CGAffineTransform(translationX: -CGFloat(manifest.tileRect.x), y: CGFloat(manifest.tileRect.height - (fullH - manifest.tileRect.y))))
                        .cropped(to: tileCanvasRect)
                }

                // Record lighting after the final card, before seals and stamps.
                func light(_ op: @escaping (CIImage,Bool)->CIImage) {
                    if let playback {
                        playback.steps.append { image, _ in op(image,useHDR).cropped(to:tileCanvasRect) }
                    } else {
                        accSDR = op(accSDR,false).cropped(to:tileCanvasRect)
                        if useHDR { accHDR = op(accHDR,true).cropped(to:tileCanvasRect) }
                    }
                }
                if let shCG = masks.shadow {
                    let white = CIImage(color:.white).cropped(to:tileCanvasRect)
                    let shadow = mapToTile(shCG).composited(over:white).cropped(to:tileCanvasRect)
                    light { image,hdr in
                        shadow.applyingFilter(hdr ? "CIMultiplyCompositing" : "CIMultiplyBlendMode",
                            parameters:[kCIInputBackgroundImageKey:image])
                    }
                }
                if let liCG = masks.light {
                    let glow = mapToTile(liCG)
                    let overBlack = glow.composited(over:CIImage(color:.black).cropped(to:tileCanvasRect))
                    light { image,hdr in
                        let params = [kCIInputBackgroundImageKey:image]
                        if !hdr { return glow.applyingFilter("CIScreenBlendMode",parameters:params) }
                        return overBlack.applyingFilter("CIAdditionCompositing",parameters:params)
                            .applyingFilter("CIColorMatrix",parameters:[
                                "inputRVector": CIVector(x:2,y:0,z:0,w:0),
                                "inputGVector": CIVector(x:0,y:2,z:0,w:0),
                                "inputBVector": CIVector(x:0,y:0,z:2,w:0),
                                "inputAVector": CIVector(x:0,y:0,z:0,w:0.5)])
                    }
                }
            }

            // Printed seals & freeform stickers sit on top of the mounted photos, in both luminance planes.
            let topDecorations = manifest.decorations.filter { $0.kind == "ephemera" || $0.kind == "sticker" }
            if !topDecorations.isEmpty, let ctx = ProceduralMaterials.makeTopDownContext(width: tw, height: th) {
                ctx.clear(CGRect(x: 0, y: 0, width: tw, height: th))
                ProceduralMaterials.drawDecorations(ctx: ctx, decorations: topDecorations, styleId: manifest.styleId,
                    filmCfg: manifest.film, zineCfg: manifest.zine, tileRect: manifest.tileRect, exportScale: s,
                    usePbr3D: manifest.materialRenderMode == "pbr3d")
                if let cg = ctx.makeImage() { compositeBoth(CIImage(cgImage: cg)) }
            }

            // Master Canvas Outer Frame (drawn ABOVE lighting & photos, BELOW year-end stamp!)
            if let cf = manifest.canvasFrame, cf.style != "none",
               let cfCtx = ProceduralMaterials.makeTopDownContext(width: tw, height: th) {
                cfCtx.clear(CGRect(x: 0, y: 0, width: tw, height: th))
                ProceduralMaterials.drawCanvasOuterFrame(
                    ctx: cfCtx,
                    frame: cf,
                    tileRect: manifest.tileRect,
                    fullWidth: fullW,
                    fullHeight: fullH,
                    exportScale: s
                )
                if let cfCG = cfCtx.makeImage() {
                    compositeBoth(CIImage(cgImage: cfCG))
                }
            }

            if manifest.stamp.enabled {
                if let sCtx = ProceduralMaterials.makeTopDownContext(width: tw, height: th) {
                    sCtx.clear(CGRect(x: 0, y: 0, width: tw, height: th))
                    ProceduralMaterials.drawYearEndStamp(
                        ctx: sCtx,
                        stamp: manifest.stamp,
                        totalPhotos: manifest.totalPhotosCount,
                        totalHDR: manifest.totalHDRCount,
                        totalLive: manifest.totalLiveCount,
                        tileRect: manifest.tileRect,
                        fullWidth: fullW,
                        fullHeight: fullH,
                        exportScale: s
                    )
                    if let sCG = sCtx.makeImage() {
                        compositeBoth(CIImage(cgImage: sCG))
                    }
                }
            }
        }

        // Final HDR headroom clamp so ISO GainMap AlternateHeadroom stays exact (~3.000x, never inflated by grain/sunlight!)
        if let playback, useHDR {
            let limit = CGFloat(max(1,manifest.tone.hdrHeadroom))
            playback.steps.append { image,_ in image.applyingFilter("CIColorClamp", parameters:[
                "inputMinComponents":CIVector(x:0,y:0,z:0,w:0),
                "inputMaxComponents":CIVector(x:limit,y:limit,z:limit,w:1)]) }
        }
        let outSDR = accSDR.cropped(to: tileCanvasRect)
        var outHDR = useHDR ? accHDR.cropped(to: tileCanvasRect) : outSDR
        if useHDR {
            let maxHead = CGFloat(max(1.0, manifest.tone.hdrHeadroom))
            if let clampF = CIFilter(name: "CIColorClamp", parameters: [
                kCIInputImageKey: outHDR,
                "inputMinComponents": CIVector(x: 0, y: 0, z: 0, w: 0),
                "inputMaxComponents": CIVector(x: maxHead, y: maxHead, z: maxHead, w: 1),
            ])?.outputImage {
                outHDR = clampF.cropped(to: tileCanvasRect)
            }
        }
        return (outHDR, outSDR)
    }

    // MARK: - Single-Channel Zero-Readback GPU Interactive Preview

    static func renderInteractivePreview(
        manifest: RenderSceneManifest,
        activeHDR: Bool,
        useImageCache: Bool = true
    ) -> CIImage {
        let tw = max(1, Int(round(manifest.tileRect.width)))
        let th = max(1, Int(round(manifest.tileRect.height)))
        let tileCanvasRect = CGRect(x: 0, y: 0, width: tw, height: th)
        let fullW = manifest.logicalWidth * manifest.exportScale
        let fullH = manifest.logicalHeight * manifest.exportScale
        let s = manifest.exportScale
        let useHDR = activeHDR && manifest.useHDR && manifest.tone.hdrEnabled

        var acc = CIImage(color: .clear).cropped(to: tileCanvasRect)

        // 1. Background surface
        let bgCG: CGImage?
        switch manifest.styleId {
        case "photowall":
            bgCG = ProceduralMaterials.renderSurfaceTile(
                surface: manifest.photowall.surface, tintHex: manifest.photowall.surfaceTint,
                strength: manifest.photowall.surfaceTextureStrength, vignette: manifest.photowall.vignetteStrength,
                tileRect: manifest.tileRect, fullWidth: fullW, fullHeight: fullH, exportScale: s
            )
        case "polaroid":
            let pol = manifest.polaroid
            bgCG = ProceduralMaterials.renderSurfaceTile(
                surface: pol?.surface ?? "linen", tintHex: pol?.surfaceTint ?? "#E6E0D3",
                strength: pol?.surfaceTextureStrength ?? 0.8, vignette: 0.24,
                tileRect: manifest.tileRect, fullWidth: fullW, fullHeight: fullH, exportScale: s
            )
        case "film":
            let isLight = manifest.film.stockColor == "ivoryLight" || (manifest.film.style ?? "") == "slideMount"
            let glow = (manifest.film.lightboxGlow ?? true) && !isLight
            var lightCG: CGImage?
            if glow, let lCtx = ProceduralMaterials.makeTopDownContext(width: tw, height: th) {
                let cs = CGColorSpace(name: CGColorSpace.displayP3) ?? CGColorSpaceCreateDeviceRGB()
                let gColors = [ProceduralMaterials.cgColor("#FFFDF9"), ProceduralMaterials.cgColor("#FCF7EA"), ProceduralMaterials.cgColor("#F1EADB"), ProceduralMaterials.cgColor("#E4DBCA")] as CFArray
                if let rg = CGGradient(colorsSpace: cs, colors: gColors, locations: [0.0, 0.45, 0.82, 1.0]) {
                    let cx = CGFloat(fullW * 0.5 - manifest.tileRect.x)
                    let cy = CGFloat(fullH * 0.48 - manifest.tileRect.y)
                    lCtx.drawRadialGradient(rg, startCenter: CGPoint(x: cx, y: cy), startRadius: CGFloat(min(fullW, fullH) * 0.12), endCenter: CGPoint(x: cx, y: cy), endRadius: CGFloat(hypot(fullW, fullH) * 0.62), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
                    lightCG = lCtx.makeImage()
                }
            }
            bgCG = lightCG ?? ProceduralMaterials.renderSurfaceTile(
                surface: "washi", tintHex: isLight ? "#F6F3EC" : "#E5E0D7",
                strength: 0.34, vignette: isLight ? 0.08 : 0.16,
                tileRect: manifest.tileRect, fullWidth: fullW, fullHeight: fullH, exportScale: s
            )
        case "zine":
            bgCG = ProceduralMaterials.renderSurfaceTile(surface: "washi", tintHex: manifest.zine.bgColor, strength: 0.28, vignette: 0.08, tileRect: manifest.tileRect, fullWidth: fullW, fullHeight: fullH, exportScale: s)
        case "postcard":
            bgCG = ProceduralMaterials.renderSurfaceTile(surface: manifest.postcard?.surface ?? "kraft", tintHex: manifest.postcard?.surfaceTint ?? "#E2D4BD", strength: manifest.postcard?.surfaceTextureStrength ?? 0.68, vignette: 0.22, tileRect: manifest.tileRect, fullWidth: fullW, fullHeight: fullH, exportScale: s)
        case "gallery":
            bgCG = ProceduralMaterials.renderSurfaceTile(surface: "plaster", tintHex: manifest.gallery?.wallColor ?? "#F2EFE8", strength: 0.28, vignette: 0.16, tileRect: manifest.tileRect, fullWidth: fullW, fullHeight: fullH, exportScale: s)
        case "calendar":
            bgCG = ProceduralMaterials.renderSurfaceTile(surface: "washi", tintHex: manifest.calendar?.bgColor ?? "#F7F4EC", strength: 0.24, vignette: 0.05, tileRect: manifest.tileRect, fullWidth: fullW, fullHeight: fullH, exportScale: s)
        default:
            bgCG = ProceduralMaterials.renderSurfaceTile(surface: "plaster", tintHex: manifest.standard.bgColor, strength: 0.0, vignette: 0.0, tileRect: manifest.tileRect, fullWidth: fullW, fullHeight: fullH, exportScale: s)
        }
        if let bgCG {
            acc = CIImage(cgImage: bgCG).cropped(to: tileCanvasRect)
        }

        if (manifest.styleId == "photowall" || manifest.styleId == "gallery"),
           let id = manifest.photowall.backgroundId,
           manifest.placed.contains(where: { $0.photoId == id && !$0.hidden }),
           let asset = manifest.assets.first(where: { $0.id == id }),
           let img = cachedLoadCIImage(path: asset.filePath, useHDR: false, isHDR: asset.isHDR, neededEdge: Int(max(fullW, fullH)), nativeMaxEdge: max(asset.width, asset.height)) {
            let mix = CGFloat(manifest.photowall.backgroundMix ?? 0.45)
            let wp = fitCover(source: img, targetWidth: fullW, targetHeight: fullH, cropX: 0, cropY: 0, cropZoom: 1)
                .transformed(by: CGAffineTransform(translationX: -manifest.tileRect.x, y: manifest.tileRect.height + manifest.tileRect.y - fullH))
                .cropped(to: tileCanvasRect)
                .applyingFilter("CIColorMatrix", parameters: ["inputAVector": CIVector(x: 0, y: 0, z: 0, w: mix)])
            acc = wp.composited(over: acc).cropped(to: tileCanvasRect)
        }

        // Underlay decorations (including poster photo mask)
        if !manifest.decorations.isEmpty, let dCtx = ProceduralMaterials.makeTopDownContext(width: tw, height: th) {
            dCtx.clear(tileCanvasRect)
            var masked = false
            if let d = manifest.decorations.first(where: { $0.kind == "poster" }),
               let mark = d.art?.first, let id = mark.photoId,
               let asset = manifest.assets.first(where: { $0.id == id }) {
                ProceduralMaterials.drawDecorations(ctx: dCtx, decorations: [d], styleId: manifest.styleId, filmCfg: manifest.film, zineCfg: manifest.zine, tileRect: manifest.tileRect, exportScale: s, usePbr3D: manifest.materialRenderMode == "pbr3d")
                if let matte = dCtx.makeImage(),
                   let src = cachedLoadCIImage(path: asset.filePath, useHDR: useHDR, isHDR: asset.isHDR, neededEdge: Int(max(d.width, d.height) * s * 1.4), nativeMaxEdge: max(asset.width, asset.height)) {
                    let mask = CIImage(cgImage: matte)
                    let fitted = fitCover(source: src, targetWidth: d.width * s, targetHeight: d.height * s, cropX: mark.cropX ?? 0, cropY: mark.cropY ?? 0, cropZoom: mark.zoom ?? 1)
                        .transformed(by: CGAffineTransform(translationX: d.x * s - manifest.tileRect.x, y: manifest.tileRect.height + manifest.tileRect.y - (d.y + d.height) * s))
                    acc = fitted.applyingFilter("CIBlendWithAlphaMask", parameters: [kCIInputBackgroundImageKey: acc, kCIInputMaskImageKey: mask]).cropped(to: tileCanvasRect)
                    masked = true
                }
                dCtx.clear(tileCanvasRect)
            }
            ProceduralMaterials.drawDecorations(
                ctx: dCtx,
                decorations: manifest.decorations.filter { $0.kind != "ephemera" && $0.kind != "sticker" && !(masked && $0.kind == "poster") },
                styleId: manifest.styleId, filmCfg: manifest.film, zineCfg: manifest.zine,
                tileRect: manifest.tileRect, exportScale: s, usePbr3D: manifest.materialRenderMode == "pbr3d"
            )
            if let dCG = dCtx.makeImage() {
                acc = CIImage(cgImage: dCG).composited(over: acc).cropped(to: tileCanvasRect)
            }
        }

        var assetById: [String: RenderPhotoAsset] = [:]
        for a in manifest.assets { assetById[a.id] = a }
        let sortedPlaced = manifest.placed.sorted { $0.zIndex < $1.zIndex }
        let isFreeform = (manifest.styleId == "photowall" || manifest.styleId == "polaroid")
        let isSlideMount = (manifest.styleId == "film" && (manifest.film.style ?? "") == "slideMount")
        let isPostcard = manifest.styleId == "postcard"
        let isGallery = manifest.styleId == "gallery"
        let isHasselblad = (manifest.styleId == "film" && (manifest.film.style ?? "") == "hasselblad")
        let tileRectExpanded = CGRect(x: manifest.tileRect.x - 160 * s, y: manifest.tileRect.y - 160 * s, width: manifest.tileRect.width + 320 * s, height: manifest.tileRect.height + 320 * s)

        let visibleItems: [(RenderPlacedPhoto, RenderPhotoAsset)] = sortedPlaced.compactMap { item in
            if item.hidden { return nil }
            guard let asset = assetById[item.photoId] else { return nil }
            let diag = hypot(item.width * s, item.height * s) * 0.68
            return CGRect(x: item.x * s - diag, y: item.y * s - diag, width: diag * 2, height: diag * 2).intersects(tileRectExpanded) ? (item, asset) : nil
        }

        let baseCube = buildColorCubeData(tone: manifest.tone)
        let batchSize = 32
        let matLock = NSLock()
        struct PreviewPatch {
            let backing: CIImage?
            let photo: CIImage?
            let overlay: CIImage?
        }

        var bStart = 0
        while bStart < visibleItems.count {
            let bEnd = min(visibleItems.count, bStart + batchSize)
            let batchSlice = Array(visibleItems[bStart..<bEnd])
            var prepped = [PreviewPatch?](repeating: nil, count: batchSlice.count)
            let pLock = NSLock()

            DispatchQueue.concurrentPerform(iterations: batchSlice.count) { bi in
                let (item, asset) = batchSlice[bi]
                let patch: PreviewPatch = autoreleasepool {
                    let outerW = item.width * s
                    let outerH = item.height * s
                    let cx = item.x * s
                    let cy = item.y * s
                    let frameId: String = manifest.styleId == "photowall" ? (item.frameOverride ?? manifest.photowall.frame) : (manifest.styleId == "polaroid" ? "polaroid" : (isGallery ? "galleryMat" : "borderless"))
                    let borderScale: Double = manifest.styleId == "photowall" ? manifest.photowall.frameBorderWidth : (isGallery ? (manifest.gallery?.matWidth ?? 1.1) : 1.0)
                    let innerRect: CGRect = {
                        if isPostcard {
                            let ins = min(outerW, outerH) * 0.055
                            return CGRect(x: ins, y: ins, width: max(4, outerW - ins * 2), height: max(4, outerH - ins * 2))
                        }
                        if isSlideMount {
                            return CGRect(x: outerW * 0.11, y: outerH * 0.13, width: max(4, outerW * 0.78), height: max(4, outerH * 0.74))
                        }
                        return ProceduralMaterials.computeInnerPhotoRect(outerW: outerW, outerH: outerH, frame: frameId, borderScale: borderScale)
                    }()
                    let shadowElev = manifest.styleId == "photowall" ? manifest.photowall.shadowElevation : (isPostcard ? (manifest.postcard?.shadowElevation ?? 0.9) : 0.0)
                    let shadowSoft = manifest.styleId == "photowall" ? manifest.photowall.shadowSoftness : 1.1
                    let lightAng = manifest.styleId == "photowall" ? manifest.photowall.lightAngle : 132
                    let padMargin = (isFreeform || isPostcard || isGallery) ? max(28.0 * s, min(outerW, outerH) * 0.25 * max(0.8, shadowElev)) : 8.0 * s
                    let patchW = max(2, Int(ceil(outerW + padMargin * 2)))
                    let patchH = max(2, Int(ceil(outerH + padMargin * 2)))
                    let localOuter = CGRect(x: padMargin, y: padMargin, width: outerW, height: outerH)
                    let localInner = CGRect(x: padMargin + innerRect.minX, y: padMargin + innerRect.minY, width: innerRect.width, height: innerRect.height)
                    let tileCenterX = CGFloat(cx - manifest.tileRect.x)
                    let tileCenterY = CGFloat(manifest.tileRect.height - (cy - manifest.tileRect.y))
                    let rotRad = CGFloat(-item.rotation * .pi / 180.0)
                    let placePatch: (CIImage) -> CIImage = { img in
                        img.transformed(by: CGAffineTransform(translationX: -CGFloat(patchW) * 0.5, y: -CGFloat(patchH) * 0.5)
                            .concatenating(CGAffineTransform(rotationAngle: rotRad))
                            .concatenating(CGAffineTransform(translationX: tileCenterX, y: tileCenterY)))
                    }

                    var backCI: CIImage?
                    if isFreeform && frameId != "postcard", let fCtx = ProceduralMaterials.makeTopDownContext(width: patchW, height: patchH) {
                        fCtx.clear(CGRect(x: 0, y: 0, width: patchW, height: patchH))
                        ProceduralMaterials.drawFrameBacking(
                            ctx: fCtx, outerRect: localOuter, innerRect: localInner,
                            frame: frameId, frameColorHex: manifest.photowall.frameColor, lift: manifest.photowall.lift,
                            shadowElevation: shadowElev, shadowStrength: manifest.photowall.shadowStrength ?? 1, shadowSoftness: shadowSoft, shadowWarmth: manifest.photowall.shadowWarmth,
                            lightAngleDeg: lightAng, decorSeed: item.decorSeed ?? 12345, scale: CGFloat(s),
                            asset: asset, showPolaroidCaption: manifest.photowall.polaroidCaption,
                            showDateInCaption: manifest.photowall.showDateStamp ?? true, captionOverride: item.captionOverride,
                            showCameraInCaption: manifest.photowall.showCameraStamp ?? true
                        )
                        if let cg = fCtx.makeImage() { backCI = placePatch(CIImage(cgImage: cg)) }
                    } else if (isSlideMount || isPostcard || frameId == "postcard"), let art = item.art, let ctx = ProceduralMaterials.makeTopDownContext(width: patchW, height: patchH) {
                        ctx.clear(CGRect(x: 0, y: 0, width: patchW, height: patchH))
                        let elevation = (isSlideMount ? 0.55 : shadowElev) * s
                        ctx.setShadow(offset: CGSize(width: 3 * elevation, height: -8 * elevation), blur: 16 * elevation * (isFreeform ? shadowSoft : 1), color: ProceduralMaterials.cgColor("#271b10", alpha: 0.23 * (isFreeform ? (manifest.photowall.shadowStrength ?? 1) : 1)))
                        let r = (art.first?.r ?? 0) * s
                        ctx.setFillColor(ProceduralMaterials.cgColor(art.first?.ink ?? "#fbf6e7"))
                        ctx.addPath(CGPath(roundedRect: localOuter, cornerWidth: r, cornerHeight: r, transform: nil))
                        ctx.fillPath()
                        ctx.setShadow(offset: .zero, blur: 0, color: nil)
                        ctx.translateBy(x: localOuter.minX, y: localOuter.minY)
                        ctx.scaleBy(x: s, y: s)
                        ProceduralMaterials.drawPrint(ctx, art)
                        if let cg = ctx.makeImage() { backCI = placePatch(CIImage(cgImage: cg)) }
                    } else if isGallery, let gal = manifest.gallery, let gCtx = ProceduralMaterials.makeTopDownContext(width: patchW, height: patchH) {
                        gCtx.clear(CGRect(x: 0, y: 0, width: patchW, height: patchH))
                        if let art = item.art {
                            let depth = min(outerW, outerH) * 0.035
                            gCtx.setShadow(offset: CGSize(width: depth * 0.5, height: -depth * 1.5), blur: depth * 2.4, color: ProceduralMaterials.cgColor("#261e18", alpha: 0.28))
                            gCtx.setFillColor(ProceduralMaterials.cgColor("#654832"))
                            gCtx.fill(localOuter)
                            gCtx.setShadow(offset: .zero, blur: 0, color: nil)
                            gCtx.saveGState()
                            gCtx.translateBy(x: localOuter.minX, y: localOuter.minY)
                            gCtx.scaleBy(x: s, y: s)
                            ProceduralMaterials.drawPrint(gCtx, art)
                            gCtx.restoreGState()
                        } else {
                            ProceduralMaterials.drawGalleryFrameBacking(ctx: gCtx, outerRect: localOuter, innerRect: localInner, material: gal.frameMaterial, placardText: item.placardText, showPlacard: gal.showPlacards, scale: CGFloat(s))
                        }
                        if let cg = gCtx.makeImage() { backCI = placePatch(CIImage(cgImage: cg)) }
                    } else if manifest.styleId == "standard" && manifest.standard.borderWidth > 0.1, let bCtx = ProceduralMaterials.makeTopDownContext(width: patchW, height: patchH) {
                        bCtx.clear(CGRect(x: 0, y: 0, width: patchW, height: patchH))
                        let cr = manifest.standard.tileShape == "circle" ? min(outerW, outerH) * 0.5 : (manifest.standard.tileShape == "rounded" ? min(outerW, outerH) * 0.14 : min(min(outerW, outerH) * 0.5, manifest.standard.cornerRadius * s))
                        bCtx.setFillColor(ProceduralMaterials.cgColor(manifest.standard.borderColor))
                        bCtx.addPath(CGPath(roundedRect: localOuter, cornerWidth: cr, cornerHeight: cr, transform: nil))
                        bCtx.fillPath()
                        if let cg = bCtx.makeImage() { backCI = placePatch(CIImage(cgImage: cg)) }
                    }

                    var outPhoto: CIImage?
                    let toneCube = item.photoTone.map { buildColorCubeData(tone: $0) } ?? baseCube
                    let bw = manifest.styleId == "standard" ? CGFloat(manifest.standard.borderWidth * s) : 0
                    let photoTargetW = max(2, localInner.width - bw * 2)
                    let photoTargetH = max(2, localInner.height - bw * 2)
                    let photoCorner: CGFloat = manifest.styleId == "standard" ? (manifest.standard.tileShape == "circle" ? min(photoTargetW, photoTargetH) * 0.5 : (manifest.standard.tileShape == "rounded" ? min(photoTargetW, photoTargetH) * 0.14 : CGFloat(max(0, manifest.standard.cornerRadius * s - bw)))) : 0
                    let offsetX = localInner.minX + bw
                    let offsetY = CGFloat(patchH) - (localInner.maxY - bw)
                    let patchTransform = CGAffineTransform(translationX: offsetX, y: offsetY)
                        .concatenating(CGAffineTransform(translationX: -CGFloat(patchW) * 0.5, y: -CGFloat(patchH) * 0.5))
                        .concatenating(CGAffineTransform(rotationAngle: rotRad))
                        .concatenating(CGAffineTransform(translationX: tileCenterX, y: tileCenterY))

                    let neededEdge = max(64, Int(ceil(max(photoTargetW, photoTargetH) * 1.5 * max(1, CGFloat(item.cropZoom)))))
                    let nativeMaxEdge = max(asset.width, asset.height)
                    let src = useImageCache
                        ? cachedLoadCIImage(path: asset.filePath, useHDR: useHDR, isHDR: asset.isHDR, neededEdge: neededEdge, nativeMaxEdge: nativeMaxEdge)
                        : CIImage(contentsOf: URL(fileURLWithPath: asset.filePath), options: useHDR && asset.isHDR ? [.expandToHDR: true, .applyOrientationProperty: true] : [.applyOrientationProperty: true])

                    if let base = src {
                        var fit = fitCover(source: base, targetWidth: photoTargetW, targetHeight: photoTargetH, cropX: item.cropX, cropY: item.cropY, cropZoom: item.cropZoom)
                        fit = applyToneFilter(to: fit, cubeInfo: toneCube, isHDR: useHDR, gain: useHDR ? (item.highlightGain ?? 1) : 1)
                        if useHDR && !asset.isHDR { fit = expandHighlights(fit, amount: manifest.tone.expandSDR ?? 0) }
                        if useHDR {
                            let maxHead = CGFloat(max(1.0, manifest.tone.hdrHeadroom))
                            if maxHead < 8.0, let clampF = CIFilter(name: "CIColorClamp", parameters: [
                                kCIInputImageKey: fit,
                                "inputMinComponents": CIVector(x: 0, y: 0, z: 0, w: 0),
                                "inputMaxComponents": CIVector(x: maxHead, y: maxHead, z: maxHead, w: 1),
                            ])?.outputImage { fit = clampF }
                        }
                        let blur = manifest.styleId == "standard" ? (manifest.standard.edgeBlur ?? 0) : 0
                        fit = edgeFocus(fit, amount: blur, corner: photoCorner)
                        let grain = manifest.tone.grain ?? 0
                        fit = photoGrain(fit, amount: grain)
                        let feather = manifest.styleId == "standard" ? (manifest.standard.feather ?? 0) : 0
                        if photoCorner > 0.5 || feather > 0,
                           let maskCG = createClipMask(width: max(1, Int(round(photoTargetW))), height: max(1, Int(round(photoTargetH))), cornerRadius: photoCorner, frame: frameId, decorSeed: item.decorSeed ?? 1, feather: feather) {
                            let maskCI = CIImage(cgImage: maskCG).transformed(by: CGAffineTransform(scaleX: photoTargetW / CGFloat(maskCG.width), y: photoTargetH / CGFloat(maskCG.height)))
                            let clear = CIImage(color: .clear).cropped(to: CGRect(x: 0, y: 0, width: photoTargetW, height: photoTargetH))
                            if let blend = CIFilter(name: "CIBlendWithMask", parameters: [
                                kCIInputImageKey: fit, kCIInputBackgroundImageKey: clear, kCIInputMaskImageKey: maskCI,
                            ])?.outputImage { fit = blend }
                        }
                        // Only materialize compact patch when LUT/mask/blur/grain requires binding isolation
                        let needsMat = !toneCube.isIdentity || photoCorner > 0.5 || feather > 0 || grain > 0 || blur > 0
                        if needsMat {
                            matLock.lock()
                            if let cg = sharedContext.createCGImage(fit, from: fit.extent, format: useHDR ? .RGBAh : .RGBA8, colorSpace: useHDR ? linearP3 : displayP3) {
                                fit = CIImage(cgImage: cg)
                            }
                            matLock.unlock()
                        }
                        outPhoto = fit.transformed(by: patchTransform)
                    }

                    var overCI: CIImage?
                    let needsFastener = isFreeform && manifest.styleId == "photowall"
                    let fastenerId = item.fastenerOverride ?? manifest.photowall.fastener
                    let needContactPencil = isHasselblad && manifest.film.heroGreasePencil && item.isHero
                    if (needsFastener && fastenerId != "none") || isPostcard || frameId == "postcard" || needContactPencil || isHasselblad {
                        if let tCtx = ProceduralMaterials.makeTopDownContext(width: patchW, height: patchH) {
                            tCtx.clear(CGRect(x: 0, y: 0, width: patchW, height: patchH))
                            if let art = item.imprint {
                                tCtx.saveGState()
                                tCtx.translateBy(x: localOuter.minX, y: localOuter.minY)
                                tCtx.scaleBy(x: s, y: s)
                                ProceduralMaterials.drawPrint(tCtx, art)
                                tCtx.restoreGState()
                            }
                            if needsFastener && fastenerId != "none" {
                                let fix = manifest.photowall.mountMode == "twine" ? nil : manifest.photowall.fixing
                                let dx: Double = fix == "left" ? -0.31 : fix == "right" ? 0.31 : fix == "varied" ? (Double((item.decorSeed ?? 0) % 7) - 3) * 0.095 : 0
                                let offsets: [Double] = fastenerId == "photoCorners" ? [0] : fix == "pair" ? [-0.31, 0.31] : [dx]
                                for offset in offsets {
                                    tCtx.saveGState()
                                    tCtx.translateBy(x: offset * outerW, y: 0)
                                    ProceduralMaterials.drawFastener(
                                        ctx: tCtx, outerRect: localOuter, innerRect: localInner, fastener: fastenerId,
                                        colorHex: item.fastenerColorOverride ?? manifest.photowall.fastenerColor,
                                        tapeVariant: fix == nil ? (item.tapeVariant ?? 0) : 0,
                                        lightAngleDeg: lightAng, decorSeed: item.decorSeed ?? 12345,
                                        scale: CGFloat(s), usePbr3D: manifest.materialRenderMode == "pbr3d"
                                    )
                                    tCtx.restoreGState()
                                }
                            }
                            if isHasselblad {
                                let ns = max(2.5, min(outerW, outerH) * 0.022)
                                tCtx.setFillColor(ProceduralMaterials.cgColor(manifest.film.stockColor == "ivoryLight" ? "#F5F2EB" : "#1E1D1B"))
                                for nyFrac in [0.14, 0.24] {
                                    let ny = localInner.minY + localInner.height * CGFloat(nyFrac)
                                    tCtx.beginPath()
                                    tCtx.move(to: CGPoint(x: localInner.minX - 0.5, y: ny - ns * 0.7))
                                    tCtx.addLine(to: CGPoint(x: localInner.minX + ns * 1.1, y: ny))
                                    tCtx.addLine(to: CGPoint(x: localInner.minX - 0.5, y: ny + ns * 0.7))
                                    tCtx.closePath()
                                    tCtx.fillPath()
                                }
                            }
                            if needContactPencil {
                                tCtx.setStrokeColor(ProceduralMaterials.cgColor("#D16652", alpha: 0.85))
                                tCtx.setLineWidth(max(2.0, min(outerW, outerH) * 0.025))
                                tCtx.strokeEllipse(in: localInner.insetBy(dx: -6 * CGFloat(s), dy: -6 * CGFloat(s)))
                            }
                            if let cg = tCtx.makeImage() { overCI = placePatch(CIImage(cgImage: cg)) }
                        }
                    }

                    return PreviewPatch(backing: backCI, photo: outPhoto, overlay: overCI)
                }
                pLock.lock()
                prepped[bi] = patch
                pLock.unlock()
            }

            for p in prepped.compactMap({ $0 }) {
                if let b = p.backing { acc = b.composited(over: acc).cropped(to: tileCanvasRect) }
                if let ph = p.photo { acc = ph.composited(over: acc).cropped(to: tileCanvasRect) }
                if let o = p.overlay { acc = o.composited(over: acc).cropped(to: tileCanvasRect) }
            }
            acc = renderToGPUTexture(acc, bounds: tileCanvasRect, isHDR: useHDR)
            bStart = bEnd
        }

        // Atmosphere lighting
        let atmMode: String = manifest.atmosphere?.mode ?? ((manifest.styleId == "photowall" && manifest.photowall.komorebi) ? "komorebi" : "none")
        let atmInt: Double = manifest.atmosphere?.intensity ?? manifest.photowall.komorebiStrength
        let atmAng: Double = manifest.atmosphere?.angle ?? manifest.photowall.lightAngle
        let atmSoft: Double = manifest.atmosphere?.softness ?? 0.85
        let atmWarm: Double = manifest.atmosphere?.warmth ?? 0.66
        if atmMode != "none" && atmInt > 0.01 {
            let masks = ProceduralMaterials.makeAtmosphereMasks(mode: atmMode, intensity: atmInt, angleDeg: atmAng, softness: atmSoft, warmth: atmWarm, fullWidth: fullW, fullHeight: fullH)
            let blurRad = max(2.0, (atmMode == "komorebi" ? 9.0 : atmMode == "venetianSoft" ? 10.0 : 16.0) * atmSoft)
            let mapToTile: (CGImage) -> CIImage = { cg in
                let raw = CIImage(cgImage: cg)
                let blurred = raw.clampedToExtent().applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: blurRad]).cropped(to: raw.extent)
                return blurred
                    .transformed(by: CGAffineTransform(scaleX: CGFloat(fullW / max(1.0, Double(cg.width))), y: CGFloat(fullH / max(1.0, Double(cg.height)))))
                    .transformed(by: CGAffineTransform(translationX: -CGFloat(manifest.tileRect.x), y: CGFloat(manifest.tileRect.height - (fullH - manifest.tileRect.y))))
                    .cropped(to: tileCanvasRect)
            }
            if let shCG = masks.shadow {
                let shadow = mapToTile(shCG).composited(over: CIImage(color: .white).cropped(to: tileCanvasRect)).cropped(to: tileCanvasRect)
                acc = shadow.applyingFilter(useHDR ? "CIMultiplyCompositing" : "CIMultiplyBlendMode", parameters: [kCIInputBackgroundImageKey: acc]).cropped(to: tileCanvasRect)
            }
            if let liCG = masks.light {
                let glow = mapToTile(liCG)
                if !useHDR {
                    acc = glow.applyingFilter("CIScreenBlendMode", parameters: [kCIInputBackgroundImageKey: acc]).cropped(to: tileCanvasRect)
                } else {
                    let overBlack = glow.composited(over: CIImage(color: .black).cropped(to: tileCanvasRect))
                    acc = overBlack.applyingFilter("CIAdditionCompositing", parameters: [kCIInputBackgroundImageKey: acc])
                        .applyingFilter("CIColorMatrix", parameters: [
                            "inputRVector": CIVector(x: 2, y: 0, z: 0, w: 0),
                            "inputGVector": CIVector(x: 0, y: 2, z: 0, w: 0),
                            "inputBVector": CIVector(x: 0, y: 0, z: 2, w: 0),
                            "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 0.5),
                        ]).cropped(to: tileCanvasRect)
                }
            }
        }

        // Top chrome (seals, stickers, outer frame, stamp)
        let topDecorations = manifest.decorations.filter { $0.kind == "ephemera" || $0.kind == "sticker" }
        if !topDecorations.isEmpty, let ctx = ProceduralMaterials.makeTopDownContext(width: tw, height: th) {
            ctx.clear(tileCanvasRect)
            ProceduralMaterials.drawDecorations(ctx: ctx, decorations: topDecorations, styleId: manifest.styleId, filmCfg: manifest.film, zineCfg: manifest.zine, tileRect: manifest.tileRect, exportScale: s, usePbr3D: manifest.materialRenderMode == "pbr3d")
            if let cg = ctx.makeImage() { acc = CIImage(cgImage: cg).composited(over: acc).cropped(to: tileCanvasRect) }
        }
        if let cf = manifest.canvasFrame, cf.style != "none", let cfCtx = ProceduralMaterials.makeTopDownContext(width: tw, height: th) {
            cfCtx.clear(tileCanvasRect)
            ProceduralMaterials.drawCanvasOuterFrame(ctx: cfCtx, frame: cf, tileRect: manifest.tileRect, fullWidth: fullW, fullHeight: fullH, exportScale: s)
            if let cfCG = cfCtx.makeImage() { acc = CIImage(cgImage: cfCG).composited(over: acc).cropped(to: tileCanvasRect) }
        }
        if manifest.stamp.enabled, let sCtx = ProceduralMaterials.makeTopDownContext(width: tw, height: th) {
            sCtx.clear(tileCanvasRect)
            ProceduralMaterials.drawYearEndStamp(ctx: sCtx, stamp: manifest.stamp, totalPhotos: manifest.totalPhotosCount, totalHDR: manifest.totalHDRCount, totalLive: manifest.totalLiveCount, tileRect: manifest.tileRect, fullWidth: fullW, fullHeight: fullH, exportScale: s)
            if let sCG = sCtx.makeImage() { acc = CIImage(cgImage: sCG).composited(over: acc).cropped(to: tileCanvasRect) }
        }

        if useHDR {
            let maxHead = CGFloat(max(1.0, manifest.tone.hdrHeadroom))
            if let clampF = CIFilter(name: "CIColorClamp", parameters: [
                kCIInputImageKey: acc,
                "inputMinComponents": CIVector(x: 0, y: 0, z: 0, w: 0),
                "inputMaxComponents": CIVector(x: maxHead, y: maxHead, z: maxHead, w: 1),
            ])?.outputImage { acc = clampF.cropped(to: tileCanvasRect) }
        }
        return renderToGPUTexture(acc, bounds: tileCanvasRect, isHDR: useHDR)
    }

    // MARK: - Split Layers for 120fps Live GPU Tone Dragging

    static func renderSplitPreviewLayers(
        manifest: RenderSceneManifest,
        activeHDR: Bool = true,
        useImageCache: Bool = true
    ) -> (background: CIImage, photosHDR: CIImage, photosSDR: CIImage, foreground: CIImage, atmShadow: CIImage?, atmLight: CIImage?, topChrome: CIImage) {
        let tw = max(1, Int(round(manifest.tileRect.width)))
        let th = max(1, Int(round(manifest.tileRect.height)))
        let tileCanvasRect = CGRect(x: 0, y: 0, width: tw, height: th)
        let fullW = manifest.logicalWidth * manifest.exportScale
        let fullH = manifest.logicalHeight * manifest.exportScale
        let s = manifest.exportScale
        let useHDR = activeHDR && manifest.useHDR && manifest.tone.hdrEnabled

        var accBg = CIImage(color: .clear).cropped(to: tileCanvasRect)
        var accPhotosSDR = CIImage(color: .clear).cropped(to: tileCanvasRect)
        var accPhotosHDR = CIImage(color: .clear).cropped(to: tileCanvasRect)
        var accFg = CIImage(color: .clear).cropped(to: tileCanvasRect)
        var accTopChrome = CIImage(color: .clear).cropped(to: tileCanvasRect)

        // 1. Background surface
        let bgCG: CGImage?
        switch manifest.styleId {
        case "photowall":
            bgCG = ProceduralMaterials.renderSurfaceTile(
                surface: manifest.photowall.surface, tintHex: manifest.photowall.surfaceTint,
                strength: manifest.photowall.surfaceTextureStrength, vignette: manifest.photowall.vignetteStrength,
                tileRect: manifest.tileRect, fullWidth: fullW, fullHeight: fullH, exportScale: s
            )
        case "film":
            let isLight = manifest.film.stockColor == "ivoryLight" || (manifest.film.style ?? "") == "slideMount"
            let glow = (manifest.film.lightboxGlow ?? true) && !isLight
            var lightCG: CGImage?
            if glow, let lCtx = ProceduralMaterials.makeTopDownContext(width: tw, height: th) {
                let cs = CGColorSpace(name: CGColorSpace.displayP3) ?? CGColorSpaceCreateDeviceRGB()
                let gColors = [ProceduralMaterials.cgColor("#FFFDF9"), ProceduralMaterials.cgColor("#FCF7EA"), ProceduralMaterials.cgColor("#F1EADB"), ProceduralMaterials.cgColor("#E4DBCA")] as CFArray
                if let rg = CGGradient(colorsSpace: cs, colors: gColors, locations: [0.0, 0.45, 0.82, 1.0]) {
                    let cx = CGFloat(fullW * 0.5 - manifest.tileRect.x)
                    let cy = CGFloat(fullH * 0.48 - manifest.tileRect.y)
                    lCtx.drawRadialGradient(rg, startCenter: CGPoint(x: cx, y: cy), startRadius: CGFloat(min(fullW, fullH) * 0.12), endCenter: CGPoint(x: cx, y: cy), endRadius: CGFloat(hypot(fullW, fullH) * 0.62), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
                    lightCG = lCtx.makeImage()
                }
            }
            bgCG = lightCG ?? ProceduralMaterials.renderSurfaceTile(
                surface: "washi", tintHex: isLight ? "#F6F3EC" : "#E5E0D7",
                strength: 0.34, vignette: isLight ? 0.08 : 0.16,
                tileRect: manifest.tileRect, fullWidth: fullW, fullHeight: fullH, exportScale: s
            )
        case "zine":
            bgCG = ProceduralMaterials.renderSurfaceTile(surface: "washi", tintHex: manifest.zine.bgColor, strength: 0.28, vignette: 0.08, tileRect: manifest.tileRect, fullWidth: fullW, fullHeight: fullH, exportScale: s)
        case "postcard":
            bgCG = ProceduralMaterials.renderSurfaceTile(surface: manifest.postcard?.surface ?? "kraft", tintHex: manifest.postcard?.surfaceTint ?? "#E2D4BD", strength: manifest.postcard?.surfaceTextureStrength ?? 0.68, vignette: 0.22, tileRect: manifest.tileRect, fullWidth: fullW, fullHeight: fullH, exportScale: s)
        case "gallery":
            bgCG = ProceduralMaterials.renderSurfaceTile(surface: "plaster", tintHex: manifest.gallery?.wallColor ?? "#F2EFE8", strength: 0.28, vignette: 0.16, tileRect: manifest.tileRect, fullWidth: fullW, fullHeight: fullH, exportScale: s)
        case "calendar":
            bgCG = ProceduralMaterials.renderSurfaceTile(surface: "washi", tintHex: manifest.calendar?.bgColor ?? "#F7F4EC", strength: 0.24, vignette: 0.05, tileRect: manifest.tileRect, fullWidth: fullW, fullHeight: fullH, exportScale: s)
        default:
            bgCG = ProceduralMaterials.renderSurfaceTile(surface: "plaster", tintHex: manifest.standard.bgColor, strength: 0.0, vignette: 0.0, tileRect: manifest.tileRect, fullWidth: fullW, fullHeight: fullH, exportScale: s)
        }
        if let bgCG {
            accBg = CIImage(cgImage: bgCG).cropped(to: tileCanvasRect)
        }

        if (manifest.styleId == "photowall" || manifest.styleId == "gallery"),
           let id = manifest.photowall.backgroundId,
           manifest.placed.contains(where: { $0.photoId == id && !$0.hidden }),
           let asset = manifest.assets.first(where: { $0.id == id }),
           let img = cachedLoadCIImage(path: asset.filePath, useHDR: false, isHDR: asset.isHDR, neededEdge: Int(max(fullW, fullH)), nativeMaxEdge: max(asset.width, asset.height)) {
            let mix = CGFloat(manifest.photowall.backgroundMix ?? 0.45)
            let wp = fitCover(source: img, targetWidth: fullW, targetHeight: fullH, cropX: 0, cropY: 0, cropZoom: 1)
                .transformed(by: CGAffineTransform(translationX: -manifest.tileRect.x, y: manifest.tileRect.height + manifest.tileRect.y - fullH))
                .cropped(to: tileCanvasRect)
                .applyingFilter("CIColorMatrix", parameters: ["inputAVector": CIVector(x: 0, y: 0, z: 0, w: mix)])
            accBg = wp.composited(over: accBg).cropped(to: tileCanvasRect)
        }

        // Underlay decorations
        if !manifest.decorations.isEmpty, let dCtx = ProceduralMaterials.makeTopDownContext(width: tw, height: th) {
            dCtx.clear(tileCanvasRect)
            ProceduralMaterials.drawDecorations(
                ctx: dCtx,
                decorations: manifest.decorations.filter { $0.kind != "ephemera" && $0.kind != "sticker" },
                styleId: manifest.styleId,
                filmCfg: manifest.film, zineCfg: manifest.zine,
                tileRect: manifest.tileRect, exportScale: s,
                usePbr3D: manifest.materialRenderMode == "pbr3d"
            )
            if let dCG = dCtx.makeImage() {
                accBg = CIImage(cgImage: dCG).composited(over: accBg).cropped(to: tileCanvasRect)
            }
        }

        var assetById: [String: RenderPhotoAsset] = [:]
        for a in manifest.assets { assetById[a.id] = a }
        let sortedPlaced = manifest.placed.sorted { $0.zIndex < $1.zIndex }
        let isFreeform = (manifest.styleId == "photowall" || manifest.styleId == "polaroid")
        let isSlideMount = (manifest.styleId == "film" && (manifest.film.style ?? "") == "slideMount")
        let isPostcard = manifest.styleId == "postcard"
        let isGallery = manifest.styleId == "gallery"
        let isHasselblad = (manifest.styleId == "film" && (manifest.film.style ?? "") == "hasselblad")
        let tileRectExpanded = CGRect(x: manifest.tileRect.x - 160 * s, y: manifest.tileRect.y - 160 * s, width: manifest.tileRect.width + 320 * s, height: manifest.tileRect.height + 320 * s)

        let visibleItems: [(RenderPlacedPhoto, RenderPhotoAsset)] = sortedPlaced.compactMap { item in
            if item.hidden { return nil }
            guard let asset = assetById[item.photoId] else { return nil }
            let diag = hypot(item.width * s, item.height * s) * 0.68
            return CGRect(x: item.x * s - diag, y: item.y * s - diag, width: diag * 2, height: diag * 2).intersects(tileRectExpanded) ? (item, asset) : nil
        }

        struct SplitPatch {
            let backing: CIImage?
            let photoSDR: CIImage?
            let photoHDR: CIImage?
            let overlay: CIImage?
        }

        let batchSize = 16
        let matLock = NSLock()
        var bStart = 0
        while bStart < visibleItems.count {
            let bEnd = min(visibleItems.count, bStart + batchSize)
            let batchSlice = Array(visibleItems[bStart..<bEnd])
            var prepped = [SplitPatch?](repeating: nil, count: batchSlice.count)
            let pLock = NSLock()

            DispatchQueue.concurrentPerform(iterations: batchSlice.count) { bi in
                let (item, asset) = batchSlice[bi]
                let patch: SplitPatch = autoreleasepool {
                    let outerW = item.width * s
                    let outerH = item.height * s
                    let cx = item.x * s
                    let cy = item.y * s
                    let frameId: String = manifest.styleId == "photowall" ? (item.frameOverride ?? manifest.photowall.frame) : (isGallery ? "galleryMat" : "borderless")
                    let borderScale: Double = manifest.styleId == "photowall" ? manifest.photowall.frameBorderWidth : (isGallery ? (manifest.gallery?.matWidth ?? 1.1) : 1.0)
                    let innerRect: CGRect = {
                        if isPostcard {
                            let ins = min(outerW, outerH) * 0.055
                            return CGRect(x: ins, y: ins, width: max(4, outerW - ins * 2), height: max(4, outerH - ins * 2))
                        }
                        if isSlideMount {
                            return CGRect(x: outerW * 0.11, y: outerH * 0.13, width: max(4, outerW * 0.78), height: max(4, outerH * 0.74))
                        }
                        return ProceduralMaterials.computeInnerPhotoRect(outerW: outerW, outerH: outerH, frame: frameId, borderScale: borderScale)
                    }()
                    let shadowElev = manifest.styleId == "photowall" ? manifest.photowall.shadowElevation : (isPostcard ? (manifest.postcard?.shadowElevation ?? 0.9) : 0.0)
                    let shadowSoft = manifest.styleId == "photowall" ? manifest.photowall.shadowSoftness : 1.1
                    let padMargin = (isFreeform || isPostcard || isGallery) ? max(28.0 * s, min(outerW, outerH) * 0.25 * max(0.8, shadowElev)) : 8.0 * s
                    let patchW = max(2, Int(ceil(outerW + padMargin * 2)))
                    let patchH = max(2, Int(ceil(outerH + padMargin * 2)))
                    let localOuter = CGRect(x: padMargin, y: padMargin, width: outerW, height: outerH)
                    let localInner = CGRect(x: padMargin + innerRect.minX, y: padMargin + innerRect.minY, width: innerRect.width, height: innerRect.height)
                    let tileCenterX = CGFloat(cx - manifest.tileRect.x)
                    let tileCenterY = CGFloat(manifest.tileRect.height - (cy - manifest.tileRect.y))
                    let rotRad = CGFloat(-item.rotation * .pi / 180.0)
                    let placePatch: (CIImage) -> CIImage = { img in
                        img.transformed(by: CGAffineTransform(translationX: -CGFloat(patchW) * 0.5, y: -CGFloat(patchH) * 0.5)
                            .concatenating(CGAffineTransform(rotationAngle: rotRad))
                            .concatenating(CGAffineTransform(translationX: tileCenterX, y: tileCenterY)))
                    }

                    var backCI: CIImage?
                    if isFreeform && frameId != "postcard", let fCtx = ProceduralMaterials.makeTopDownContext(width: patchW, height: patchH) {
                        fCtx.clear(CGRect(x: 0, y: 0, width: patchW, height: patchH))
                        ProceduralMaterials.drawFrameBacking(
                            ctx: fCtx, outerRect: localOuter, innerRect: localInner,
                            frame: frameId, frameColorHex: manifest.photowall.frameColor, lift: manifest.photowall.lift,
                            shadowElevation: shadowElev, shadowStrength: manifest.photowall.shadowStrength ?? 1, shadowSoftness: shadowSoft, shadowWarmth: manifest.photowall.shadowWarmth,
                            lightAngleDeg: manifest.photowall.lightAngle, decorSeed: item.decorSeed ?? 12345, scale: CGFloat(s),
                            asset: asset, showPolaroidCaption: manifest.photowall.polaroidCaption,
                            showDateInCaption: manifest.photowall.showDateStamp ?? true, captionOverride: item.captionOverride,
                            showCameraInCaption: manifest.photowall.showCameraStamp ?? true
                        )
                        if let cg = fCtx.makeImage() { backCI = placePatch(CIImage(cgImage: cg)) }
                    } else if (isSlideMount || isPostcard || frameId == "postcard"), let art = item.art, let ctx = ProceduralMaterials.makeTopDownContext(width: patchW, height: patchH) {
                        ctx.clear(CGRect(x: 0, y: 0, width: patchW, height: patchH))
                        let elevation = (isSlideMount ? 0.55 : shadowElev) * s
                        ctx.setShadow(offset: CGSize(width: 3 * elevation, height: -8 * elevation), blur: 16 * elevation * (isFreeform ? shadowSoft : 1), color: ProceduralMaterials.cgColor("#271b10", alpha: 0.23 * (isFreeform ? (manifest.photowall.shadowStrength ?? 1) : 1)))
                        let r = (art.first?.r ?? 0) * s
                        ctx.setFillColor(ProceduralMaterials.cgColor(art.first?.ink ?? "#fbf6e7"))
                        ctx.addPath(CGPath(roundedRect: localOuter, cornerWidth: r, cornerHeight: r, transform: nil))
                        ctx.fillPath()
                        ctx.setShadow(offset: .zero, blur: 0, color: nil)
                        ctx.translateBy(x: localOuter.minX, y: localOuter.minY)
                        ctx.scaleBy(x: s, y: s)
                        ProceduralMaterials.drawPrint(ctx, art)
                        if let cg = ctx.makeImage() { backCI = placePatch(CIImage(cgImage: cg)) }
                    } else if isGallery, let gal = manifest.gallery, let gCtx = ProceduralMaterials.makeTopDownContext(width: patchW, height: patchH) {
                        gCtx.clear(CGRect(x: 0, y: 0, width: patchW, height: patchH))
                        if let art = item.art {
                            let depth = min(outerW, outerH) * 0.035
                            gCtx.setShadow(offset: CGSize(width: depth * 0.5, height: -depth * 1.5), blur: depth * 2.4, color: ProceduralMaterials.cgColor("#261e18", alpha: 0.28))
                            gCtx.setFillColor(ProceduralMaterials.cgColor("#654832"))
                            gCtx.fill(localOuter)
                            gCtx.setShadow(offset: .zero, blur: 0, color: nil)
                            gCtx.saveGState()
                            gCtx.translateBy(x: localOuter.minX, y: localOuter.minY)
                            gCtx.scaleBy(x: s, y: s)
                            ProceduralMaterials.drawPrint(gCtx, art)
                            gCtx.restoreGState()
                        } else {
                            ProceduralMaterials.drawGalleryFrameBacking(ctx: gCtx, outerRect: localOuter, innerRect: localInner, material: gal.frameMaterial, placardText: item.placardText, showPlacard: gal.showPlacards, scale: CGFloat(s))
                        }
                        if let cg = gCtx.makeImage() { backCI = placePatch(CIImage(cgImage: cg)) }
                    } else if manifest.styleId == "standard" && manifest.standard.borderWidth > 0.1, let bCtx = ProceduralMaterials.makeTopDownContext(width: patchW, height: patchH) {
                        bCtx.clear(CGRect(x: 0, y: 0, width: patchW, height: patchH))
                        let cr = manifest.standard.tileShape == "circle" ? min(outerW, outerH) * 0.5 : (manifest.standard.tileShape == "rounded" ? min(outerW, outerH) * 0.14 : min(min(outerW, outerH) * 0.5, manifest.standard.cornerRadius * s))
                        bCtx.setFillColor(ProceduralMaterials.cgColor(manifest.standard.borderColor))
                        bCtx.addPath(CGPath(roundedRect: localOuter, cornerWidth: cr, cornerHeight: cr, transform: nil))
                        bCtx.fillPath()
                        if let cg = bCtx.makeImage() { backCI = placePatch(CIImage(cgImage: cg)) }
                    }

                    // Ungraded photo pixels for instant live GPU LUT grading
                    var outPSDR: CIImage?
                    var outPHDR: CIImage?
                    let bw = manifest.styleId == "standard" ? CGFloat(manifest.standard.borderWidth * s) : 0
                    let photoTargetW = max(2, localInner.width - bw * 2)
                    let photoTargetH = max(2, localInner.height - bw * 2)
                    let photoCorner: CGFloat = manifest.styleId == "standard" ? (manifest.standard.tileShape == "circle" ? min(photoTargetW, photoTargetH) * 0.5 : (manifest.standard.tileShape == "rounded" ? min(photoTargetW, photoTargetH) * 0.14 : CGFloat(max(0, manifest.standard.cornerRadius * s - bw)))) : 0
                    let offsetX = localInner.minX + bw
                    let offsetY = CGFloat(patchH) - (localInner.maxY - bw)
                    let patchTransform = CGAffineTransform(translationX: offsetX, y: offsetY)
                        .concatenating(CGAffineTransform(translationX: -CGFloat(patchW) * 0.5, y: -CGFloat(patchH) * 0.5))
                        .concatenating(CGAffineTransform(rotationAngle: rotRad))
                        .concatenating(CGAffineTransform(translationX: tileCenterX, y: tileCenterY))

                    let neededEdge = max(64, Int(ceil(max(photoTargetW, photoTargetH) * 1.5 * max(1, CGFloat(item.cropZoom)))))
                    let nativeMaxEdge = max(asset.width, asset.height)
                    let srcSDR: CIImage? = !useHDR
                        ? (useImageCache ? cachedLoadCIImage(path: asset.filePath, useHDR: false, isHDR: asset.isHDR, neededEdge: neededEdge, nativeMaxEdge: nativeMaxEdge) : CIImage(contentsOf: URL(fileURLWithPath: asset.filePath), options: [.applyOrientationProperty: true]))
                        : nil
                    let srcHDR: CIImage? = useHDR
                        ? (useImageCache ? cachedLoadCIImage(path: asset.filePath, useHDR: true, isHDR: asset.isHDR, neededEdge: neededEdge, nativeMaxEdge: nativeMaxEdge) : CIImage(contentsOf: URL(fileURLWithPath: asset.filePath), options: asset.isHDR ? [.expandToHDR: true, .applyOrientationProperty: true] : [.applyOrientationProperty: true]))
                        : nil

                    if let base = (useHDR ? srcHDR : srcSDR) {
                        var fit = fitCover(source: base, targetWidth: photoTargetW, targetHeight: photoTargetH, cropX: item.cropX, cropY: item.cropY, cropZoom: item.cropZoom)
                        let feather = manifest.styleId == "standard" ? (manifest.standard.feather ?? 0) : 0
                        if photoCorner > 0.5 || feather > 0, let maskCG = createClipMask(width: max(1, Int(round(photoTargetW))), height: max(1, Int(round(photoTargetH))), cornerRadius: photoCorner, frame: frameId, decorSeed: item.decorSeed ?? 1, feather: feather) {
                            let maskCI = CIImage(cgImage: maskCG).transformed(by: CGAffineTransform(scaleX: photoTargetW / CGFloat(maskCG.width), y: photoTargetH / CGFloat(maskCG.height)))
                            let clear = CIImage(color: .clear).cropped(to: CGRect(x: 0, y: 0, width: photoTargetW, height: photoTargetH))
                            if let blend = CIFilter(name: "CIBlendWithMask", parameters: [kCIInputImageKey: fit, kCIInputBackgroundImageKey: clear, kCIInputMaskImageKey: maskCI])?.outputImage {
                                fit = blend
                            }
                            matLock.lock()
                            if let cg = sharedContext.createCGImage(fit, from: fit.extent, format: useHDR ? .RGBAh : .RGBA8, colorSpace: useHDR ? linearP3 : displayP3) {
                                fit = CIImage(cgImage: cg)
                            }
                            matLock.unlock()
                        }
                        if useHDR {
                            outPHDR = fit.transformed(by: patchTransform)
                        } else {
                            outPSDR = fit.transformed(by: patchTransform)
                        }
                    }

                    var overCI: CIImage?
                    let needsFastener = isFreeform && manifest.styleId == "photowall"
                    let fastenerId = item.fastenerOverride ?? manifest.photowall.fastener
                    if (needsFastener && fastenerId != "none") || isPostcard || frameId == "postcard" || isHasselblad {
                        if let tCtx = ProceduralMaterials.makeTopDownContext(width: patchW, height: patchH) {
                            tCtx.clear(CGRect(x: 0, y: 0, width: patchW, height: patchH))
                            if let art = item.imprint {
                                tCtx.saveGState()
                                tCtx.translateBy(x: localOuter.minX, y: localOuter.minY)
                                tCtx.scaleBy(x: s, y: s)
                                ProceduralMaterials.drawPrint(tCtx, art)
                                tCtx.restoreGState()
                            }
                            if needsFastener && fastenerId != "none" {
                                let fix = manifest.photowall.mountMode == "twine" ? nil : manifest.photowall.fixing
                                let dx: Double = fix == "left" ? -0.31 : fix == "right" ? 0.31 : fix == "varied" ? (Double((item.decorSeed ?? 0) % 7) - 3) * 0.095 : 0
                                let offsets: [Double] = fastenerId == "photoCorners" ? [0] : fix == "pair" ? [-0.31, 0.31] : [dx]
                                for offset in offsets {
                                    tCtx.saveGState()
                                    tCtx.translateBy(x: offset * outerW, y: 0)
                                    ProceduralMaterials.drawFastener(
                                        ctx: tCtx, outerRect: localOuter, innerRect: localInner, fastener: fastenerId,
                                        colorHex: item.fastenerColorOverride ?? manifest.photowall.fastenerColor,
                                        tapeVariant: fix == nil ? (item.tapeVariant ?? 0) : 0,
                                        lightAngleDeg: manifest.photowall.lightAngle, decorSeed: item.decorSeed ?? 12345,
                                        scale: CGFloat(s), usePbr3D: manifest.materialRenderMode == "pbr3d"
                                    )
                                    tCtx.restoreGState()
                                }
                            }
                            if let cg = tCtx.makeImage() { overCI = placePatch(CIImage(cgImage: cg)) }
                        }
                    }

                    return SplitPatch(backing: backCI, photoSDR: outPSDR, photoHDR: outPHDR, overlay: overCI)
                }
                pLock.lock()
                prepped[bi] = patch
                pLock.unlock()
            }

            for p in prepped.compactMap({ $0 }) {
                if let b = p.backing { accBg = b.composited(over: accBg).cropped(to: tileCanvasRect) }
                if let ps = p.photoSDR { accPhotosSDR = ps.composited(over: accPhotosSDR).cropped(to: tileCanvasRect) }
                if useHDR, let ph = p.photoHDR { accPhotosHDR = ph.composited(over: accPhotosHDR).cropped(to: tileCanvasRect) }
                if let o = p.overlay { accFg = o.composited(over: accFg).cropped(to: tileCanvasRect) }
            }
            accBg = renderToGPUTexture(accBg, bounds: tileCanvasRect, isHDR: false)
            if useHDR {
                accPhotosHDR = renderToGPUTexture(accPhotosHDR, bounds: tileCanvasRect, isHDR: true)
            } else {
                accPhotosSDR = renderToGPUTexture(accPhotosSDR, bounds: tileCanvasRect, isHDR: false)
            }
            accFg = renderToGPUTexture(accFg, bounds: tileCanvasRect, isHDR: false)
            bStart = bEnd
        }

        // Atmosphere masks
        var atmShadow: CIImage?
        var atmLight: CIImage?
        let atmMode = manifest.atmosphere?.mode ?? "none"
        let atmInt = manifest.atmosphere?.intensity ?? 0
        if atmMode != "none" && atmInt > 0.01 {
            let masks = ProceduralMaterials.makeAtmosphereMasks(
                mode: atmMode, intensity: atmInt, angleDeg: manifest.atmosphere?.angle ?? 132,
                softness: manifest.atmosphere?.softness ?? 0.85, warmth: manifest.atmosphere?.warmth ?? 0.66,
                fullWidth: fullW, fullHeight: fullH
            )
            let blurRad = max(2.0, (atmMode == "komorebi" ? 9.0 : atmMode == "venetianSoft" ? 10.0 : 16.0) * (manifest.atmosphere?.softness ?? 0.85))
            let mapToTile: (CGImage) -> CIImage = { cg in
                let raw = CIImage(cgImage: cg)
                let blurred = raw.clampedToExtent().applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: blurRad]).cropped(to: raw.extent)
                return blurred
                    .transformed(by: CGAffineTransform(scaleX: CGFloat(fullW / max(1.0, Double(cg.width))), y: CGFloat(fullH / max(1.0, Double(cg.height)))))
                    .transformed(by: CGAffineTransform(translationX: -CGFloat(manifest.tileRect.x), y: CGFloat(manifest.tileRect.height - (fullH - manifest.tileRect.y))))
                    .cropped(to: tileCanvasRect)
            }
            if let shCG = masks.shadow { atmShadow = mapToTile(shCG).composited(over: CIImage(color: .white).cropped(to: tileCanvasRect)).cropped(to: tileCanvasRect) }
            if let liCG = masks.light { atmLight = mapToTile(liCG).cropped(to: tileCanvasRect) }
        }

        // Top chrome (seals, stickers, outer frame, stamp)
        let topDecorations = manifest.decorations.filter { $0.kind == "ephemera" || $0.kind == "sticker" }
        if !topDecorations.isEmpty, let ctx = ProceduralMaterials.makeTopDownContext(width: tw, height: th) {
            ctx.clear(tileCanvasRect)
            ProceduralMaterials.drawDecorations(ctx: ctx, decorations: topDecorations, styleId: manifest.styleId, filmCfg: manifest.film, zineCfg: manifest.zine, tileRect: manifest.tileRect, exportScale: s, usePbr3D: manifest.materialRenderMode == "pbr3d")
            if let cg = ctx.makeImage() { accTopChrome = CIImage(cgImage: cg).composited(over: accTopChrome).cropped(to: tileCanvasRect) }
        }
        if let cf = manifest.canvasFrame, cf.style != "none", let cfCtx = ProceduralMaterials.makeTopDownContext(width: tw, height: th) {
            cfCtx.clear(tileCanvasRect)
            ProceduralMaterials.drawCanvasOuterFrame(ctx: cfCtx, frame: cf, tileRect: manifest.tileRect, fullWidth: fullW, fullHeight: fullH, exportScale: s)
            if let cfCG = cfCtx.makeImage() { accTopChrome = CIImage(cgImage: cfCG).composited(over: accTopChrome).cropped(to: tileCanvasRect) }
        }
        if manifest.stamp.enabled, let sCtx = ProceduralMaterials.makeTopDownContext(width: tw, height: th) {
            sCtx.clear(tileCanvasRect)
            ProceduralMaterials.drawYearEndStamp(ctx: sCtx, stamp: manifest.stamp, totalPhotos: manifest.totalPhotosCount, totalHDR: manifest.totalHDRCount, totalLive: manifest.totalLiveCount, tileRect: manifest.tileRect, fullWidth: fullW, fullHeight: fullH, exportScale: s)
            if let sCG = sCtx.makeImage() { accTopChrome = CIImage(cgImage: sCG).composited(over: accTopChrome).cropped(to: tileCanvasRect) }
        }

        return (
            renderToGPUTexture(accBg, bounds: tileCanvasRect, isHDR: false),
            useHDR ? renderToGPUTexture(accPhotosHDR, bounds: tileCanvasRect, isHDR: true) : accPhotosSDR,
            useHDR ? accPhotosSDR : renderToGPUTexture(accPhotosSDR, bounds: tileCanvasRect, isHDR: false),
            renderToGPUTexture(accFg, bounds: tileCanvasRect, isHDR: false),
            atmShadow.map { renderToGPUTexture($0, bounds: tileCanvasRect, isHDR: false) },
            atmLight.map { renderToGPUTexture($0, bounds: tileCanvasRect, isHDR: false) },
            renderToGPUTexture(accTopChrome, bounds: tileCanvasRect, isHDR: false)
        )
    }

    // MARK: - Scene Export Dispatcher

    static func renderScene(manifest: RenderSceneManifest) throws {
        let (hdrCI, sdrCI) = renderLayers(manifest: manifest)
        let qKey = CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String)
        let quality = max(0.5, min(1.0, manifest.quality))
        let useHDR = manifest.useHDR && manifest.tone.hdrEnabled

        // Materialize once if writing multiple formats from the same Metal pass (2x faster!)
        let targets: [RenderOutputTarget] = {
            if let multi = manifest.multiOutputs, !multi.isEmpty { return multi }
            return [RenderOutputTarget(format: manifest.format, outputPath: manifest.outputPath)]
        }()

        let bounds = sdrCI.extent
        let flatSDR: CIImage
        let flatHDR: CIImage
        if let sCG = sharedContext.createCGImage(sdrCI, from: bounds, format: .RGBA8, colorSpace: displayP3) {
            flatSDR = CIImage(cgImage: sCG)
        } else {
            flatSDR = sdrCI
        }
        if useHDR, let hCG = sharedContext.createCGImage(hdrCI, from: bounds, format: .RGBAh, colorSpace: linearP3) {
            flatHDR = CIImage(cgImage: hCG)
        } else {
            flatHDR = useHDR ? hdrCI : flatSDR
        }

        for tgt in targets {
            let outURL = URL(fileURLWithPath: tgt.outputPath)
            try FileManager.default.createDirectory(at: outURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            switch tgt.format {
            case "uhdr-jpeg":
                var opts: [CIImageRepresentationOption: Any] = [qKey: quality]
                if useHDR { opts[.hdrImage] = flatHDR }
                guard let data = sharedContext.jpegRepresentation(of: flatSDR, colorSpace: displayP3, options: opts) else {
                    throw NSError(domain: "Yohaku", code: 40, userInfo: [NSLocalizedDescriptionKey: "Failed to encode Ultra HDR JPEG"])
                }
                try data.write(to: outURL, options: .atomic)

            case "hdr-heic":
                if useHDR {
                    var opts: [CIImageRepresentationOption: Any] = [qKey: quality, .hdrImage: flatHDR]
                    if let data = sharedContext.heifRepresentation(of: flatSDR, format: .RGBA8, colorSpace: displayP3, options: opts) {
                        try data.write(to: outURL, options: .atomic)
                    } else {
                        opts = [qKey: quality]
                        let data = try sharedContext.heif10Representation(of: flatHDR, colorSpace: pq2100, options: opts)
                        try data.write(to: outURL, options: .atomic)
                    }
                } else {
                    guard let data = sharedContext.heifRepresentation(of: flatSDR, format: .RGBA8, colorSpace: displayP3, options: [qKey: quality]) else {
                        throw NSError(domain: "Yohaku", code: 41, userInfo: [NSLocalizedDescriptionKey: "Failed to encode HEIC"])
                    }
                    try data.write(to: outURL, options: .atomic)
                }

            case "hdr-png16":
                guard let data = sharedContext.pngRepresentation(
                    of: useHDR ? flatHDR : flatSDR,
                    format: .RGBA16,
                    colorSpace: useHDR ? pq2100 : displayP3,
                    options: [:]
                ) else {
                    throw NSError(domain: "Yohaku", code: 42, userInfo: [NSLocalizedDescriptionKey: "Failed to encode 16-bit PNG"])
                }
                try data.write(to: outURL, options: .atomic)

            case "sdr-jpeg":
                guard let data = sharedContext.jpegRepresentation(of: flatSDR, colorSpace: displayP3, options: [qKey: quality]) else {
                    throw NSError(domain: "Yohaku", code: 43, userInfo: [NSLocalizedDescriptionKey: "Failed to encode JPEG"])
                }
                try data.write(to: outURL, options: .atomic)

            case "sdr-png":
                guard let data = sharedContext.pngRepresentation(of: flatSDR, format: .RGBA8, colorSpace: displayP3, options: [:]) else {
                    throw NSError(domain: "Yohaku", code: 44, userInfo: [NSLocalizedDescriptionKey: "Failed to encode PNG"])
                }
                try data.write(to: outURL, options: .atomic)

            case "tiff16":
                guard let data = sharedContext.tiffRepresentation(
                    of: useHDR ? flatHDR : flatSDR,
                    format: .RGBA16,
                    colorSpace: useHDR ? pq2100 : displayP3,
                    options: [:]
                ) else {
                    throw NSError(domain: "Yohaku", code: 45, userInfo: [NSLocalizedDescriptionKey: "Failed to encode 16-bit TIFF"])
                }
                try data.write(to: outURL, options: .atomic)

            case "tiff8":
                guard let data = sharedContext.tiffRepresentation(of: flatSDR, format: .RGBA8, colorSpace: displayP3, options: [:]) else {
                    throw NSError(domain: "Yohaku", code: 46, userInfo: [NSLocalizedDescriptionKey: "Failed to encode 8-bit TIFF"])
                }
                try data.write(to: outURL, options: .atomic)

            case "raw-tile":
                guard let sdrData = sharedContext.pngRepresentation(of: flatSDR, format: .RGBA8, colorSpace: displayP3, options: [:]) else {
                    throw NSError(domain: "Yohaku", code: 47, userInfo: [NSLocalizedDescriptionKey: "Failed to encode raw SDR tile"])
                }
                try sdrData.write(to: outURL, options: .atomic)
                if let gmPath = manifest.gainMapOutputPath {
                    let gmURL = URL(fileURLWithPath: gmPath)
                    try FileManager.default.createDirectory(at: gmURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                    let smallHDR = flatHDR.transformed(by: CGAffineTransform(scaleX: 0.25, y: 0.25))
                    let gmRect = CGRect(x: 0, y: 0, width: max(1, round(smallHDR.extent.width)), height: max(1, round(smallHDR.extent.height)))
                    let clampedSmall = smallHDR.cropped(to: gmRect)
                    if let pqPNG = sharedContext.pngRepresentation(of: clampedSmall, format: .RGBA16, colorSpace: pq2100, options: [:]) {
                        try pqPNG.write(to: gmURL, options: .atomic)
                    }
                }

            default:
                throw NSError(domain: "Yohaku", code: 49, userInfo: [NSLocalizedDescriptionKey: "Unsupported format: \(tgt.format)"])
            }
        }
    }

    // MARK: - Stitch Gigapixel SDR + PQ16 HDR Tiles into ISO 21496-1 Ultra HDR JPEG

    static func stitchGainMap(request: StitchGainMapRequest) throws {
        let sdrURL = URL(fileURLWithPath: request.sdrImagePath)
        let outURL = URL(fileURLWithPath: request.outputPath)
        guard let sdr = CIImage(contentsOf: sdrURL) else {
            throw NSError(domain: "Yohaku", code: 50, userInfo: [NSLocalizedDescriptionKey: "Cannot load SDR image"])
        }
        let headroom = CGFloat(max(1.0, min(6.0, request.headroom)))

        let hdrFull: CIImage
        if let tiles = request.hdrTiles, !tiles.isEmpty {
            let fullW = CGFloat(request.fullWidth ?? Double(sdr.extent.width))
            let fullH = CGFloat(request.fullHeight ?? Double(sdr.extent.height))
            let smallW = max(1, round(fullW * 0.25))
            let smallH = max(1, round(fullH * 0.25))
            let smallRect = CGRect(x: 0, y: 0, width: smallW, height: smallH)

            var accHDR = CIImage(color: .black).cropped(to: smallRect)
            for t in tiles {
                let tURL = URL(fileURLWithPath: t.path)
                guard let tileCI = CIImage(contentsOf: tURL) else { continue }
                let orig = tileCI.transformed(by: CGAffineTransform(translationX: -tileCI.extent.minX, y: -tileCI.extent.minY))
                let targetTW = max(1, CGFloat(t.width * 0.25))
                let targetTH = max(1, CGFloat(t.height * 0.25))
                let sx = targetTW / max(1, orig.extent.width)
                let sy = targetTH / max(1, orig.extent.height)
                let tx = CGFloat(t.left * 0.25)
                let ty = smallH - CGFloat((t.top + t.height) * 0.25)
                let placed = orig
                    .transformed(by: CGAffineTransform(scaleX: sx, y: sy))
                    .transformed(by: CGAffineTransform(translationX: tx, y: ty))
                accHDR = placed.composited(over: accHDR).cropped(to: smallRect)
            }

            let matSmall: CIImage
            if let hCG = sharedContext.createCGImage(accHDR, from: smallRect, format: .RGBAh, colorSpace: linearP3) {
                matSmall = CIImage(cgImage: hCG)
            } else {
                matSmall = accHDR
            }
            hdrFull = matSmall
                .transformed(by: CGAffineTransform(
                    scaleX: sdr.extent.width / max(1, smallW),
                    y: sdr.extent.height / max(1, smallH)
                ))
                .cropped(to: sdr.extent)
        } else if let gmPath = request.gainMapImagePath,
                  let gm = CIImage(contentsOf: URL(fileURLWithPath: gmPath)) {
            let gm0 = gm.transformed(by: CGAffineTransform(translationX: -gm.extent.minX, y: -gm.extent.minY))
            hdrFull = gm0
                .transformed(by: CGAffineTransform(
                    scaleX: sdr.extent.width / max(1, gm0.extent.width),
                    y: sdr.extent.height / max(1, gm0.extent.height)
                ))
                .cropped(to: sdr.extent)
        } else {
            throw NSError(domain: "Yohaku", code: 50, userInfo: [NSLocalizedDescriptionKey: "Missing HDR tiles or gain map path"])
        }

        var clampedHDR = hdrFull
        if let clampF = CIFilter(name: "CIColorClamp", parameters: [
            kCIInputImageKey: hdrFull,
            "inputMinComponents": CIVector(x: 0, y: 0, z: 0, w: 0),
            "inputMaxComponents": CIVector(x: headroom, y: headroom, z: headroom, w: 1),
        ])?.outputImage {
            clampedHDR = clampF.cropped(to: sdr.extent)
        }

        let qKey = CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String)
        let qVal = max(0.6, min(1.0, request.quality))
        let outFmt = request.format ?? "uhdr-jpeg"
        let data: Data
        if outFmt == "hdr-heic" {
            let opts: [CIImageRepresentationOption: Any] = [qKey: qVal, .hdrImage: clampedHDR]
            if let heic = sharedContext.heifRepresentation(of: sdr, format: .RGBA8, colorSpace: displayP3, options: opts) {
                data = heic
            } else {
                data = try sharedContext.heif10Representation(of: clampedHDR, colorSpace: pq2100, options: [qKey: qVal])
            }
        } else {
            let opts: [CIImageRepresentationOption: Any] = [qKey: qVal, .hdrImage: clampedHDR]
            guard let jpg = sharedContext.jpegRepresentation(of: sdr, colorSpace: displayP3, options: opts) else {
                throw NSError(domain: "Yohaku", code: 51, userInfo: [NSLocalizedDescriptionKey: "Failed to encode stitched Ultra HDR JPEG"])
            }
            data = jpg
        }
        try FileManager.default.createDirectory(at: outURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: outURL, options: .atomic)
    }
}

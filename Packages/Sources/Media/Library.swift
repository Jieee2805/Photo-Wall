import Core
import CoreGraphics
import CryptoKit
import Foundation
import ImageIO
import UniformTypeIdentifiers

package struct Source: Sendable {
  package var previewKey: String?
  package var verification: Verification?
  package var clip: EmbeddedClip?
  package var original: URL?, preview: URL?, movie: URL?
  package init(original: URL? = nil, preview: URL? = nil, movie: URL? = nil) {
    self.original = original
    self.preview = preview
    self.movie = movie
  }
}
package struct Entry: Sendable {
  package let asset: Asset, source: Source
  package init(_ a: Asset, _ s: Source) {
    asset = a
    source = s
  }
}
package enum Library {
  package static func find(_ urls: [URL]) -> [URL] {
    var result: [URL] = []
    for url in urls {
      if (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
        if let enumerator = FileManager.default.enumerator(
          at: url, includingPropertiesForKeys: [.isRegularFileKey],
          options: [.skipsHiddenFiles, .skipsPackageDescendants])
        {
          for case let file as URL in enumerator {
            if Task.isCancelled { return [] }
            if isImage(file) { result.append(file) }
          }
        }
      } else if isImage(url) {
        result.append(url)
      }
    }
    return Array(Set(result)).sorted {
      let comparison = $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent)
      return comparison == .orderedSame ? $0.path < $1.path : comparison == .orderedAscending
    }
  }
  private static func isImage(_ url: URL) -> Bool {
    UTType(filenameExtension: url.pathExtension)?.conforms(to: .image) == true
  }
  package static func fingerprint(_ url: URL) throws -> String {
    let stream = try FileHandle(forReadingFrom: url)
    defer { try? stream.close() }
    var hash = SHA256()
    while let block = try stream.read(upToCount: 1024 * 1024), !block.isEmpty {
      try Task.checkCancellation()
      hash.update(data: block)
    }
    return hash.finalize().map { String(format: "%02x", $0) }.joined()
  }
  package static func thumbnail(_ url: URL, _ limit: Int) -> CGImage? {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
    return thumb(source, limit)
  }
  private static func thumb(_ source: CGImageSource, _ limit: Int) -> CGImage? {
    CGImageSourceCreateThumbnailAtIndex(
      source, 0,
      [
        kCGImageSourceCreateThumbnailFromImageAlways: true,
        kCGImageSourceDecodeRequest: kCGImageSourceDecodeToSDR,
        kCGImageSourceCreateThumbnailWithTransform: true,
        kCGImageSourceShouldCacheImmediately: true, kCGImageSourceThumbnailMaxPixelSize: limit,
      ] as CFDictionary)
  }
  package static func extractMotion(_ url: URL, into movie: URL) throws -> Bool {
    guard let n = try motionLength(url) else { return false }
    _ = try EmbeddedClip(size: n, destination: movie).materialize(url)
    return true
  }
  static func motionLength(_ url: URL) throws -> UInt64? {
    guard ["jpg", "jpeg"].contains(url.pathExtension.lowercased()) else { return nil }
    let f = try FileHandle(forReadingFrom: url)
    defer { try? f.close() }
    let data = try f.read(upToCount: 131072) ?? Data()
    guard
      data.range(of: Data("MotionPhoto".utf8)) != nil
        || data.range(of: Data("MicroVideo".utf8)) != nil
    else { return nil }
    var lengths = [UInt64]()
    for token in ["MicroVideoOffset=\"", "Item:Length=\""] {
      let marker = Data(token.utf8)
      var start = data.startIndex
      while let match = data.range(of: marker, in: start..<data.endIndex) {
        start = match.upperBound
        let number = data[start...].prefix(20).prefix { (48...57).contains($0) }
        if let length = UInt64(String(decoding: number, as: UTF8.self)) { lengths.append(length) }
      }
    }
    let end = try f.seekToEnd()
    for size in lengths where size > 12 && size < end && size <= 1_073_741_824 {
      try f.seek(toOffset: end - size)
      guard let head = try f.read(upToCount: 8), head.suffix(4) == Data("ftyp".utf8) else {
        continue
      }
      return size
    }
    return nil
  }
  package static func overview(_ url: URL, edge: Int) throws -> Preview {
    try overview(url, edge: edge, source: nil)
  }
  private static func overview(_ url: URL, edge: Int, source existing: CGImageSource?) throws
    -> Preview
  {
    if edge >= Preview.edge * 8, let (image, hdr) = OverviewDecoder.decode(url) {
      return try Preview(image, hdr: hdr, base: hdr ? thumbnail(url, Preview.edge) : nil)
    }
    guard let source = existing ?? CGImageSourceCreateWithURL(url as CFURL, nil),
      let image = expanded(source, Preview.edge) ?? thumb(source, Preview.edge)
    else { throw StudioError("无法解码 " + url.lastPathComponent) }
    let hdr =
      image.contentHeadroom > 1
      || CGImageSourceCopyAuxiliaryDataInfoAtIndex(source, 0, kCGImageAuxiliaryDataTypeHDRGainMap)
        != nil
      || CGImageSourceCopyAuxiliaryDataInfoAtIndex(source, 0, kCGImageAuxiliaryDataTypeISOGainMap)
        != nil
    return try Preview(image, hdr: hdr, base: hdr ? thumb(source, Preview.edge) : nil)
  }
  static func expanded(_ source: CGImageSource, _ limit: Int) -> CGImage? {
    CGImageSourceCreateThumbnailAtIndex(
      source, 0,
      [
        kCGImageSourceCreateThumbnailFromImageAlways: true,
        kCGImageSourceCreateThumbnailWithTransform: true,
        kCGImageSourceShouldCacheImmediately: true, kCGImageSourceThumbnailMaxPixelSize: limit,
        kCGImageSourceDecodeRequest: kCGImageSourceDecodeToHDR,
      ] as CFDictionary)
  }
  package static func inspect(_ url: URL, cache: URL) throws -> Entry {
    let result = try prepare(url, cache: cache, stamp: FileStamp(url), cached: nil)
    var asset = result.0.asset
    var src = result.0.source
    asset.fingerprint = try src.verifiedDigest()
    src.movie = try src.movieURL()
    return Entry(asset, src)
  }
  // Read complete JPEG headers only. A truncated APP segment must fall back to
  // the original source so EXIF dates, orientation and GPS cannot silently disappear.
  static func headerProperties(_ url: URL) -> [String: Any]? {
    guard ["jpg", "jpeg"].contains(url.pathExtension.lowercased()),
      let f = try? FileHandle(forReadingFrom: url)
    else { return nil }
    defer { try? f.close() }
    guard let data = try? f.read(upToCount: 131072), data.starts(with: [0xff, 0xd8]) else {
      return nil
    }
    var i = 2
    while i + 4 <= data.count && data[i] == 0xff {
      if data[i + 1] == 0xda {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
          let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any],
          properties[kCGImagePropertyPixelWidth as String] != nil,
          properties[kCGImagePropertyPixelHeight as String] != nil,
          properties["{Exif}"] != nil
        else { return nil }
        return properties
      }
      let length = Int(data[i + 2]) * 256 + Int(data[i + 3])
      if length < 2 { return nil }
      i += 2 + length
    }
    return nil
  }
  private static let gregorian = Calendar(identifier: .gregorian)
  /// Lock-free parser for standard EXIF `"yyyy:MM:dd HH:mm:ss"` timestamps.
  private static func parseExifDate(_ text: String) -> Date? {
    let bytes = Array(text.utf8)
    guard bytes.count >= 19, bytes[4] == 58, bytes[7] == 58, bytes[10] == 32,
      bytes[13] == 58, bytes[16] == 58
    else { return nil }
    func num(_ start: Int, _ count: Int) -> Int? {
      var v = 0
      for i in start..<(start + count) {
        let b = bytes[i]
        guard b >= 48 && b <= 57 else { return nil }
        v = v * 10 + Int(b - 48)
      }
      return v
    }
    guard let y = num(0, 4), let m = num(5, 2), let d = num(8, 2),
      let hh = num(11, 2), let mm = num(14, 2), let ss = num(17, 2),
      (1...12).contains(m), (1...31).contains(d), (0...23).contains(hh),
      (0...59).contains(mm), (0...60).contains(ss)
    else { return nil }
    return gregorian.date(
      from: DateComponents(year: y, month: m, day: d, hour: hh, minute: mm, second: ss))
  }
  private static func averageSRGB(_ preview: Preview) -> (Double, Double, Double) {
    let count = preview.width * preview.height
    guard count > 0, preview.pixels.count >= count * 8 else { return (0.5, 0.5, 0.5) }
    var sr = 0.0, sg = 0.0, sb = 0.0, n = 0.0
    let stridePx = max(1, count / 4096)
    preview.pixels.withUnsafeBytes { raw in
      let vals = raw.bindMemory(to: Float16.self)
      var i = 0
      while i < count {
        let base = i * 4
        let r = Double(vals[base])
        let g = Double(vals[base + 1])
        let b = Double(vals[base + 2])
        if r.isFinite && g.isFinite && b.isFinite {
          sr += min(1, max(0, r))
          sg += min(1, max(0, g))
          sb += min(1, max(0, b))
          n += 1
        }
        i += stridePx
      }
    }
    guard n > 0 else { return (0.5, 0.5, 0.5) }
    func oetf(_ x: Double) -> Double {
      x <= 0.0031308 ? 12.92 * x : 1.055 * pow(x, 1.0 / 2.4) - 0.055
    }
    return (oetf(sr / n), oetf(sg / n), oetf(sb / n))
  }
  static func prepare(_ url: URL, cache: URL, stamp: FileStamp, cached: Preview?) throws -> (
    Entry, Preview
  ) {
    var source: CGImageSource?
    let dict: [String: Any]
    if let fast = headerProperties(url) {
      dict = fast
    } else {
      guard let s = CGImageSourceCreateWithURL(url as CFURL, nil),
        let props = CGImageSourceCopyPropertiesAtIndex(s, 0, nil) as? [String: Any]
      else { throw StudioError("无法读取 " + url.lastPathComponent) }
      source = s
      dict = props
    }
    let edge = max(
      dict[kCGImagePropertyPixelWidth as String] as? Int ?? 0,
      dict[kCGImagePropertyPixelHeight as String] as? Int ?? 0)
    let preview = try cached ?? overview(url, edge: edge, source: source)
    guard preview.valid else {
      if cached != nil { return try prepare(url, cache: cache, stamp: stamp, cached: nil) }
      throw StudioError("无法读取预览")
    }
    var a = Asset()
    a.name = url.lastPathComponent
    a.width = dict[kCGImagePropertyPixelWidth as String] as? Int ?? preview.width
    a.height = dict[kCGImagePropertyPixelHeight as String] as? Int ?? preview.height
    if (dict[kCGImagePropertyOrientation as String] as? Int ?? 1) > 4 {
      let w = a.width
      a.width = a.height
      a.height = w
    }
    let exif = dict["{Exif}"] as? [String: Any] ?? [:]
    let gps = dict["{GPS}"] as? [String: Any] ?? [:]
    let tiff = dict["{TIFF}"] as? [String: Any] ?? [:]
    a.camera = tiff["Model"] as? String ?? ""
    a.lens = exif["LensModel"] as? String ?? ""
    var exposure = [String]()
    if let mm = exif["FocalLength"] as? Double { exposure.append(String(format: "%.4g mm", mm)) }
    if let f = exif["FNumber"] as? Double { exposure.append(String(format: "ƒ/%.3g", f)) }
    if let seconds = exif["ExposureTime"] as? Double, seconds > 0 {
      exposure.append(
        seconds < 1 ? String(format: "1/%.0f s", 1 / seconds) : String(format: "%.3g s", seconds))
    }
    if let iso = (exif["ISOSpeedRatings"] as? [Int])?.first {
      exposure.append("ISO " + String(iso))
    }
    a.exposure = exposure.joined(separator: " · ")
    if let x = gps["Longitude"] as? Double, let y = gps["Latitude"] as? Double {
      a.lat = y * ((gps["LatitudeRef"] as? String) == "S" ? -1 : 1)
      a.lon = x * ((gps["LongitudeRef"] as? String) == "W" ? -1 : 1)
    }
    let stamps = [exif["DateTimeOriginal"], exif["DateTimeDigitized"]]
    a.date = stamps.compactMap { ($0 as? String).flatMap(parseExifDate) }.first
      ?? (try? url.resourceValues(forKeys: [.creationDateKey]).creationDate)
      ?? (tiff["DateTime"] as? String).flatMap(parseExifDate)
    if let time = a.date {
      a.month = gregorian.component(.month, from: time)
    }
    a.hdr = preview.hdr
    a.meter = preview.meter
    let (rf, gf, bf) = averageSRGB(preview)
    let r = rf * 255
    let g = gf * 255
    let b = bf * 255
    a.light = (0.21 * r + 0.72 * g + 0.07 * b) / 255
    a.perceptual = PerceptualColor(red: rf, green: gf, blue: bf)
    a.hue = (atan2(sqrt(3) * (g - b), 2 * r - g - b) + Double.pi) / (2 * Double.pi)
    let peer = ["mov", "MOV", "mp4", "MP4"].map {
      url.deletingPathExtension().appendingPathExtension($0)
    }.first { FileManager.default.fileExists(atPath: $0.path) }
    let jpeg = cache.appendingPathComponent(a.id.uuidString + ".jpg")
    try preview.jpeg.write(to: jpeg)
    var src = Source(original: url, preview: jpeg, movie: peer)
    src.verification = Verification(stamp)
    src.previewKey = stamp.key
    a.movie = peer?.lastPathComponent
    if peer == nil, let size = try motionLength(url) {
      let destination = cache.appendingPathComponent(a.id.uuidString + ".mp4")
      src.clip = EmbeddedClip(size: size, destination: destination)
      a.embeddedMovie = true
      a.movie = destination.lastPathComponent
    }
    return (Entry(a, src), preview)
  }
}

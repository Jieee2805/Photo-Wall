import Core
import CoreGraphics
import CryptoKit
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Preview bytes contain no EXIF, filenames, bookmarks or location. Both consumers use
/// the same orientation-correct linear P3 pixels, even if the original uses PQ.
package final class Preview: NSObject, Codable, Sendable {
  package let width: Int, height: Int, pixels: Data, hdr: Bool
  let jpeg: Data
  static let edge = 256
  private static let space = CGColorSpace(name: CGColorSpace.extendedLinearDisplayP3)!
  private static let p3 = CGColorSpace(name: CGColorSpace.displayP3)!
  private static let format =
    CGBitmapInfo.floatComponents.rawValue | CGBitmapInfo.byteOrder16Little.rawValue
    | CGImageAlphaInfo.premultipliedLast.rawValue
  var valid: Bool {
    (1...Self.edge).contains(width) && (1...Self.edge).contains(height)
      && pixels.count == width * height * 8 && jpeg.starts(with: [0xff, 0xd8])
      && jpeg.suffix(2) == Data([0xff, 0xd9])
  }
  package init(_ image: CGImage, hdr: Bool, base: CGImage? = nil) throws {
    width = image.width
    height = image.height
    self.hdr = hdr
    guard
      let ctx = CGContext(
        data: nil, width: image.width, height: image.height, bitsPerComponent: 16,
        bytesPerRow: image.width * 8, space: Self.space, bitmapInfo: Self.format),
      let ptr = ctx.data
    else { throw StudioError("预览缓冲区不足") }
    ctx.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    pixels = Data(bytes: ptr, count: image.width * image.height * 8)
    let data = NSMutableData()
    guard
      let output = CGImageDestinationCreateWithData(
        data, UTType.jpeg.identifier as CFString, 1, nil),
      let sdr = CGContext(
        data: nil, width: image.width, height: image.height, bitsPerComponent: 8,
        bytesPerRow: 0, space: Self.p3,
        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
    else { throw StudioError("无法创建预览") }
    sdr.draw(base ?? image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    guard let flat = sdr.makeImage() else { throw StudioError("预览转换失败") }
    CGImageDestinationAddImage(
      output, flat, [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary)
    guard CGImageDestinationFinalize(output) else { throw StudioError("预览写入失败") }
    jpeg = data as Data
  }
  package var sample: CGImage? {
    guard let src = CGImageSourceCreateWithData(jpeg as CFData, nil) else { return nil }
    return CGImageSourceCreateImageAtIndex(
      src, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
  }
}

/// Use an opaque key even inside the sandbox. Re-stat before signing a pending import.
package struct FileStamp: Equatable, Sendable {
  package let key: String
  package init(_ url: URL) throws {
    var v = stat()
    guard stat(url.path, &v) == 0 else { throw StudioError("原片不可用") }
    let parts = [
      String(v.st_dev), String(v.st_ino), String(v.st_size), String(v.st_mtimespec.tv_sec),
      String(v.st_mtimespec.tv_nsec), String(v.st_ctimespec.tv_sec), String(v.st_ctimespec.tv_nsec),
    ]
    key = SHA256.hash(data: Data(("linear-p3-v3-256-" + parts.joined(separator: "-")).utf8))
      .map { String(format: "%02x", $0) }.joined()
  }
}

/// NSCache is thread safe. All persistent writes, accounting and eviction are serialized
/// by PreviewDisk. The immutable preview remains valid across eviction.
package final class PreviewStore: @unchecked Sendable {
  package static let shared = PreviewStore()
  private let memory = NSCache<NSString, Preview>()
  package let disk: PreviewDisk
  private var observer: NSObjectProtocol?
  package init(root: URL = URL.cachesDirectory.appending(path: "com.yohaku.workspace/Previews-v1"))
  {
    disk = PreviewDisk(root)
    memory.totalCostLimit = ResourceBudget.cpu
    observer = NotificationCenter.default.addObserver(
      forName: ResourceBudget.changed, object: nil, queue: nil
    ) { [weak self] _ in
      self?.memory.totalCostLimit = ResourceBudget.cpu
      if ResourceBudget.constrained { self?.memory.removeAllObjects() }
    }
  }
  deinit { if let observer { NotificationCenter.default.removeObserver(observer) } }
  package func cached(_ key: String) -> Preview? { memory.object(forKey: key as NSString) }
  package func lookup(_ key: String) async -> Preview? {
    if let hit = cached(key) { return hit }
    guard let data = await disk.read(key),
      let decoded = try? PropertyListDecoder().decode(Preview.self, from: data), decoded.valid
    else { return nil }
    retain(decoded, key: key)
    return decoded
  }
  func retain(_ preview: Preview, key: String) {
    memory.setObject(
      preview, forKey: key as NSString, cost: preview.pixels.count + preview.jpeg.count)
  }
  package func clearMemory() { memory.removeAllObjects() }
}

package actor PreviewDisk {
  let root: URL
  private var entries = [String: (bytes: Int, access: Date)]()
  private var used = 0
  private var limit = 0
  private var loaded = false
  init(_ root: URL) { self.root = root }

  package func configure() -> (used: Int, limit: Int) {
    let fm = FileManager.default
    try? fm.createDirectory(at: root, withIntermediateDirectories: true)
    if !loaded {
      let keys: Set<URLResourceKey> = [
        .fileSizeKey, .contentModificationDateKey, .isRegularFileKey, .isSymbolicLinkKey,
      ]
      let files =
        (try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: Array(keys))) ?? []
      for file in files where file.pathExtension == "preview" {
        guard let info = try? file.resourceValues(forKeys: keys), info.isRegularFile == true,
          info.isSymbolicLink != true
        else { continue }
        let n = info.fileSize ?? 0
        entries[file.deletingPathExtension().lastPathComponent] = (
          n, info.contentModificationDate ?? .distantPast
        )
        used += n
      }
      loaded = true
    }
    let volume = try? root.resourceValues(forKeys: [
      .volumeTotalCapacityKey, .volumeAvailableCapacityForOpportunisticUsageKey,
    ])
    let custom = UserDefaults.standard.object(forKey: "diskGiB") as? Int ?? -1
    limit = ResourceBudget.storage(
      total: volume?.volumeTotalCapacity ?? 0,
      available: Int(volume?.volumeAvailableCapacityForOpportunisticUsage ?? 0), customGiB: custom)
    if used > limit { trim(to: limit * 9 / 10) }
    return (used, limit)
  }
  private func file(_ key: String) -> URL { root.appending(path: key + ".preview") }
  func read(_ key: String) -> Data? {
    if !loaded { _ = configure() }
    guard limit > 0, let entry = entries[key], entry.bytes < 2_000_000 else { return nil }
    guard FileManager.default.fileExists(atPath: file(key).path) else {
      entries[key] = nil
      used -= entry.bytes
      return nil
    }
    if Date().timeIntervalSince(entry.access) > 60 {
      entries[key]?.access = Date()
      try? FileManager.default.setAttributes(
        [.modificationDate: Date()], ofItemAtPath: file(key).path)
    }
    return try? Data(contentsOf: file(key))
  }
  func write(_ data: Data, key: String) {
    if !loaded { _ = configure() }
    guard data.count <= limit, !Task.isCancelled else { return }
    if used + data.count > limit { trim(to: max(0, limit * 9 / 10 - data.count)) }
    do {
      try data.write(to: file(key), options: .atomic)
      used += data.count - (entries[key]?.bytes ?? 0)
      entries[key] = (data.count, Date())
    } catch { /* A disposable cache must never prevent a valid import. */  }
  }
  private func trim(to target: Int) {
    for (key, entry) in entries.sorted(by: { $0.value.access < $1.value.access }) {
      if used <= target { break }
      do { try FileManager.default.removeItem(at: file(key)) } catch {
        if FileManager.default.fileExists(atPath: file(key).path) { continue }
      }
      used -= entry.bytes
      entries[key] = nil
    }
  }
  package func clear() {
    if !loaded { _ = configure() }
    trim(to: 0)
  }
}

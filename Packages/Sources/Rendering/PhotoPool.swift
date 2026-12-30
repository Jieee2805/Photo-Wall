import Core
import CoreImage
import Foundation
import Media
import Metal
import Synchronization

// NSCache and CIContext support concurrent access. Texture contents become immutable
// before publication. Decoder operations never read or mutate the scene.
final class PhotoPool: @unchecked Sendable {
  let placeholder: MTLTexture
  let gpu: MTLDevice
  let ci: CIContext
  private let uploadQueue: MTLCommandQueue?
  let space = CGColorSpace(name: CGColorSpace.extendedLinearDisplayP3)!
  let cache = TextureBudget.shared.details
  let previews = TextureBudget.shared.previews
  let jobs = OperationQueue()
  let pending = Mutex(Set<String>())
  private let ciLock = NSLock()
  private static let p3 = CGColorSpace(name: CGColorSpace.displayP3)!
  private struct Demand {
    var old = Set<String>()
    var now = Set<String>()
  }
  private let visible = Mutex(Demand())
  func beginFrame() {
    visible.withLock {
      $0.old = $0.now
      $0.now = []
    }
  }
  var outstanding: Int { pending.withLock { $0.count } }
  let errors = Mutex([String: Date]())
  let levels = [128, 256, 384, 768, 1536, 3072, 4608, 6144, 9216, 12288, 16384]
  init(_ gpu: MTLDevice, _ ci: CIContext, _ placeholder: MTLTexture) {
    self.gpu = gpu
    self.ci = ci
    uploadQueue = gpu.makeCommandQueue()
    self.placeholder = placeholder
    jobs.maxConcurrentOperationCount = 4
    jobs.qualityOfService = .userInitiated
  }
  func beginUpload() throws -> MTLCommandBuffer {
    guard let command = uploadQueue?.makeCommandBuffer() else { throw StudioError("照片解码队列不可用") }
    return command
  }
  func finishUpload(_ command: MTLCommandBuffer) throws {
    command.commit()
    command.waitUntilCompleted()
    guard command.status == .completed else { throw command.error ?? StudioError("照片解码失败") }
  }
  func upload(_ src: CIImage, limit: Int, batch: MTLCommandBuffer? = nil) throws -> MTLTexture {
    let scale = min(1, CGFloat(limit) / max(src.extent.width, src.extent.height))
    let w = max(1, Int(src.extent.width * scale))
    let h = max(1, Int(src.extent.height * scale))
    guard let t = gpu.makeTexture(descriptor: MetalStudio.descriptor(w, h)) else {
      throw StudioError("纹理内存不足")
    }
    let image = src.transformed(
      by: CGAffineTransform(translationX: -src.extent.minX, y: -src.extent.minY)
    ).transformed(by: CGAffineTransform(scaleX: scale, y: scale))
    let bounds = CGRect(x: 0, y: 0, width: w, height: h)
    // Composite over clear so recycled Metal textures never retain stale pixels at edges or transparent areas.
    let flipped = image
      .transformed(by: CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: CGFloat(h)))
      .composited(over: CIImage(color: .clear).cropped(to: bounds))
    // Core Image targets use bottom-left coordinates. The quad sampler addresses row zero at the top.
    if let batch {
      ciLock.withLock {
        ci.render(flipped, to: t, commandBuffer: batch, bounds: bounds, colorSpace: space)
      }
      return t
    }
    let command = try beginUpload()
    ciLock.withLock {
      ci.render(flipped, to: t, commandBuffer: command, bounds: bounds, colorSpace: space)
    }
    // Release ciLock before GPU wait so multiple decode workers overlap on the GPU.
    try finishUpload(command)
    return t
  }
  func decode(_ a: Asset, _ url: URL, _ level: Int, _ original: Bool, _ required: Bool) throws
    -> MTLTexture
  {
    let maxEdge = max(a.width, a.height)
    let ratio = Double(maxEdge) / Double(max(1, level))
    let sub = required ? 1 : (ratio >= 8 ? 8 : ratio >= 4 ? 4 : ratio >= 2 ? 2 : 1)
    if original && a.hdr,
      let ci = GainMapDecode.expanded(url, subsample: sub)
    {
      return try upload(ci, limit: level)
    }
    guard let image = Library.thumbnail(url, level) else { throw StudioError("无法解码 " + a.name) }
    return try uploadSDR(image)
  }
  private func uploadSDR(_ image: CGImage) throws -> MTLTexture {
    let w = image.width
    let h = image.height
    let desc = MTLTextureDescriptor.texture2DDescriptor(
      pixelFormat: .rgba8Unorm_srgb, width: w, height: h, mipmapped: false)
    desc.storageMode = .shared
    desc.usage = .shaderRead
    guard
      let buffer = CGContext(
        data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
        space: Self.p3,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
      let texture = gpu.makeTexture(descriptor: desc), let bytes = buffer.data
    else { throw StudioError("无法分配照片纹理") }
    switch image.alphaInfo {
    case .none, .noneSkipFirst, .noneSkipLast: break
    default: buffer.clear(CGRect(x: 0, y: 0, width: w, height: h))
    }
    buffer.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
    buffer.flush()
    withExtendedLifetime(buffer) {
      texture.replace(
        region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: bytes, bytesPerRow: w * 4)
    }
    return texture
  }
  private func uploadPreview(_ image: Preview, limit: Int) throws -> MTLTexture {
    if max(image.width, image.height) > limit {
      let raw = CIImage(
        bitmapData: image.pixels, bytesPerRow: image.width * 8,
        size: CGSize(width: image.width, height: image.height), format: .RGBAh, colorSpace: space)
      return try upload(raw, limit: limit)
    }
    guard
      let texture = gpu.makeTexture(descriptor: MetalStudio.descriptor(image.width, image.height))
    else {
      throw StudioError("无法创建预览纹理")
    }
    image.pixels.withUnsafeBytes { bytes in
      texture.replace(
        region: MTLRegionMake2D(0, 0, image.width, image.height), mipmapLevel: 0,
        withBytes: bytes.baseAddress!, bytesPerRow: image.width * 8)
    }
    return texture
  }

  // Called before acquiring a drawable. Existing packages have only an SDR JPEG;
  // regenerate their expanded overview from a verified original when available.
  func prepare(_ assets: [Asset], _ refs: [UUID: Source], _ store: PreviewStore, hdr: Bool) async {
    let workers = min(8, ResourceBudget.workers)
    let edge = TextureBudget.edge(count: assets.count, bytes: previews.totalCostLimit)
    await withTaskGroup(of: Void.self) { group in
      for lane in 0..<workers {
        group.addTask { [self] in
          for index in stride(from: lane, to: assets.count, by: workers) {
            if Task.isCancelled { return }
            let a = assets[index]
            guard let src = refs[a.id] else { continue }
            let key = overviewKey(a, src, hdr)
            if previews.object(forKey: key as NSString) != nil { continue }
            var shared: Preview?
            if let id = src.previewKey { shared = await store.lookup(id) }
            let texture: MTLTexture? = autoreleasepool {
              if let shared {
                if hdr || !a.hdr { return try? uploadPreview(shared, limit: edge) }
                if let base = shared.sample, max(base.width, base.height) <= edge {
                  return try? uploadSDR(base)
                }
              }
              if hdr && a.hdr, let url = src.original,
                let image = try? Library.overview(url, edge: max(a.width, a.height))
              {
                return try? uploadPreview(image, limit: edge)
              }
              // Legacy embedded JPEGs can be clipped HDR. Match the detail decoder.
              if !hdr && a.hdr, let url = src.original,
                let tex = try? decode(a, url, edge, false, false) { return tex }
              if let url = src.preview { return try? decode(a, url, edge, false, false) }
              return nil
            }
            if let texture {
              previews.setObject(
                Texture(texture), forKey: key as NSString, cost: texture.allocatedSize)
            }
          }
        }
      }
    }
  }
  private func overviewKey(_ a: Asset, _ src: Source, _ hdr: Bool) -> String {
    let id = src.previewKey ?? (a.id.uuidString + a.fingerprint)
    return id + (hdr && a.hdr && src.original != nil ? "-hdr" : "-sdr")
  }
  func load(
    _ a: Asset, _ src: Source?, _ target: Int, _ required: Bool, _ update: (@Sendable () -> Void)?,
    hdr: Bool
  ) throws -> MTLTexture {
    guard let src else { throw StudioError("素材引用缺失 " + a.name) }
    let limit = min(target, max(a.width, a.height))
    let level = levels.first { $0 >= limit } ?? 16384
    if required && src.original == nil { throw StudioError("请重新关联 " + a.name) }
    let identity = overviewKey(a, src, hdr)
    let overview = !required && limit <= 256
    let original = src.original != nil && (required || level > 256 || a.hdr)
    let base = identity + (original ? "-original" : "-preview")
    let key = overview ? identity : base + String(level)
    let bucket = overview ? previews : cache
    if let hit = bucket.object(forKey: key as NSString) { return hit.item }
    // Panning back across a decode threshold should keep the resident detail.
    // Never substitute a preview for the exact source requested by export.
    if !required && !overview {
      for higher in levels where higher > level {
        if let hit = cache.object(forKey: (base + String(higher)) as NSString) { return hit.item }
      }
    }
    guard let url = original ? src.original : src.preview else {
      throw StudioError("素材离线 " + a.name)
    }
    let size = overview ? 256 : level
    var asset = a
    asset.hdr = a.hdr && hdr
    let input = asset
    guard let update else {
      let tex = try autoreleasepool { try decode(input, url, size, original, required) }
      bucket.setObject(Texture(tex), forKey: key as NSString, cost: tex.allocatedSize)
      return tex
    }
    _ = visible.withLock { $0.now.insert(key) }
    let backoff = errors.withLock { $0[key].map { Date().timeIntervalSince($0) < 4 } ?? false }
    if !backoff && pending.withLock({ $0.insert(key).inserted }) {
      let operation = BlockOperation { [weak self] in
        guard let self else { return }
        defer { _ = self.pending.withLock { $0.remove(key) } }
        guard self.visible.withLock({ $0.now.contains(key) || $0.old.contains(key) }) else {
          return
        }
        do {
          let texture = try autoreleasepool { try self.decode(input, url, size, original, false) }
          let target = overview ? self.previews : self.cache
          target.setObject(Texture(texture), forKey: key as NSString, cost: texture.allocatedSize)
          self.errors.withLock { _ = $0.removeValue(forKey: key) }
          update()
        } catch {
          self.errors.withLock {
            if $0.count >= 512 { $0.removeAll(keepingCapacity: true) }
            $0[key] = Date()
          }
        }
      }
      operation.queuePriority = level >= 768 ? .veryHigh : .normal
      jobs.addOperation(operation)
    }
    for smaller in levels.reversed() where smaller < level && smaller > 256 {
      if let tex = cache.object(forKey: (base + String(smaller)) as NSString) { return tex.item }
    }
    return previews.object(forKey: identity as NSString)?.item ?? placeholder
  }
}

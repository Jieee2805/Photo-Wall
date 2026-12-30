import Composition
import Core
import CoreImage
import Foundation
import ImageIO
import Media
import Metal
import Rendering
import UniformTypeIdentifiers

package struct Options: Sendable {
  package var formats: Set<Format> = [.jpeg], quality = 0.92, videoEdge = 1920, hlg = false,
    videoEV = 0.0, coverJPEG = false, motionSDR = true
  package var archiveLivePhoto = false
  package var coverEdge = 0, liveHDR = false, compressedTIFF = true
  /// nil means all. An explicit empty selection must never export the whole wall.
  package var indices: Set<Int>?
  package var videoIndices: Set<Int>?
  package init() {}
}
package struct Output: Sendable {
  package var details: [URL: FileDetails] = [:]
  package var files: [URL] = [], errors: [String] = [], liveCounts: [URL: Int] = [:]
  package var pairedMovies: [URL: URL] = [:]
  package var skipped: [URL: [String]] = [:]
  package init() {}
}
package final class Writer {
  let project: Project, scene: Spread, sources: [UUID: Source], gpu: MetalStudio, options: Options
  let ctx = CIContext(options: [.cacheIntermediates: false])
  let srgb = CGColorSpace(name: CGColorSpace.sRGB)!
  let p3 = CGColorSpace(name: CGColorSpace.displayP3)!
  private struct MasterKey: Hashable {
    let x: Int
    let y: Int
    let hdr: Bool
  }
  private var masterBlocks = [(key: MasterKey, texture: MTLTexture)]()
  private func cachedMasterBlock(x: Int, y: Int, rect: CGRect, hdr: Bool) throws -> MTLTexture {
    let key = MasterKey(x: x, y: y, hdr: hdr)
    if let i = masterBlocks.firstIndex(where: { $0.key == key }) {
      let hit = masterBlocks.remove(at: i)
      masterBlocks.append(hit)
      return hit.texture
    }
    let texture = try gpu.draw(
      project, spread: scene, sources: sources, view: Viewport(rect, hdr: hdr, quality: 16384),
      width: Int(rect.width), height: Int(rect.height), export: true)
    if masterBlocks.count >= 4 { masterBlocks.removeFirst() }
    masterBlocks.append((key, texture))
    return texture
  }
  private func clearMasterBlocks() { masterBlocks.removeAll(keepingCapacity: false) }
  package init(
    _ p: Project, _ refs: [UUID: Source], _ settings: Options,
    verifying: (Double) -> Void = { _ in }
  ) throws {
    project = try p.checked()
    sources = refs
    scene = Spread(p)
    options = settings
    gpu = try MetalStudio()
    guard !scene.cards.isEmpty else { throw StudioError("请先添加照片") }
    let inputs = p.assets.filter {
      if $0.posterOnly == true {
        return p.usesDigitBands && p.finish.digitFill == .photo && p.finish.posterPhoto?.id == $0.id
          && p.digitMinimum > 0 && scene.cards.count >= p.digitMinimum
      }
      return p.edits[$0.id]?.hidden != true || $0.id == p.decor.background
    }
    for (index, a) in inputs.enumerated() {
      verifying(Double(index) / Double(inputs.count))
      try Task.checkCancellation()
      guard let u = refs[a.id]?.original, FileManager.default.isReadableFile(atPath: u.path) else {
        throw StudioError("原片离线，请重新关联 " + a.name)
      }
      if a.fingerprint.isEmpty {
        guard let src = refs[a.id] else { throw StudioError("原片未校验") }
        _ = try src.verifiedDigest()
      } else if try Library.fingerprint(u) != a.fingerprint {
        throw StudioError("原片已被修改，请重新关联 " + a.name)
      }
    }
  }
  func raster(
    _ box: CGRect, scale: Double = 1, hdr: Bool = false, frames: [UUID: CIImage] = [:],
    progress: (Double) -> Void = { _ in }
  )
    throws -> CIImage
  {
    try Task.checkCancellation()
    let w = max(1, Int((box.width * scale).rounded()))
    let h = max(1, Int((box.height * scale).rounded()))
    guard w * h <= Options.pixelBudget && max(w, h) <= 16384 else {
      throw StudioError("该格式单片过大，请增加切片或降低分辨率")
    }
    if scale == 1 && frames.isEmpty
      && (scene.longEdge > 4096 || scene.size.width * scene.size.height > 8_000_000)
    {
      // Align every output to the master grid. Drawing a tile with a different projection
      // changes edge coverage and grain. Copy just the requested portion of each block.
      var rgba = Data(count: w * h * 8)
      let step = 2048
      var pixels = 0.0
      for y in stride(from: Int(box.minY) / step * step, to: Int(box.maxY), by: step) {
        for x in stride(from: Int(box.minX) / step * step, to: Int(box.maxX), by: step) {
          try Task.checkCancellation()
          let r = CGRect(x: x, y: y, width: step, height: step).intersection(scene.bounds)
          let visible = r.intersection(box)
          guard !visible.isEmpty else { continue }
          try autoreleasepool {
            let block = try cachedMasterBlock(x: x, y: y, rect: r, hdr: hdr)
            let region = MTLRegionMake2D(
              Int(visible.minX - r.minX), Int(visible.minY - r.minY), Int(visible.width),
              Int(visible.height))
            let index = Int(visible.minY - box.minY) * w + Int(visible.minX - box.minX)
            rgba.withUnsafeMutableBytes { bytes in
              block.getBytes(
                bytes.baseAddress!.advanced(by: index * 8), bytesPerRow: w * 8, from: region,
                mipmapLevel: 0)
            }
          }
          pixels += visible.width * visible.height
          progress(pixels / Double(w * h))
        }
      }
      return CIImage(
        bitmapData: rgba, bytesPerRow: w * 8, size: CGSize(width: w, height: h), format: .RGBAh,
        colorSpace: CGColorSpace(name: CGColorSpace.extendedLinearDisplayP3)!)
    }
    let texture = try gpu.draw(
      project, spread: scene, sources: sources, view: Viewport(box, hdr: hdr, quality: 16384),
      width: w, height: h, export: true, frames: frames)
    progress(1)
    return frames.isEmpty ? gpu.read(texture) : gpu.movieImage(texture)
  }
  package func write(_ folder: URL, progress: @Sendable (Double) -> Void = { _ in }) async throws
    -> Output
  {
    let fm = FileManager.default
    let grid = project.slices.tiles(scene.size)
    let selected = options.indices ?? Set(grid.indices)
    guard !options.formats.isEmpty, !selected.isEmpty, selected.isSubset(of: grid.indices) else {
      throw StudioError("请至少选择一种格式和一张有效切片")
    }
    let tiles = grid.enumerated().filter { selected.contains($0.offset) }
    guard !tiles.isEmpty, tiles.allSatisfy({ !$0.element.isEmpty && !$0.element.isNull }) else {
      throw StudioError("切片尺寸小于一个像素，请提高分辨率或合并切片")
    }
    let jobs = Format.allCases.filter(options.formats.contains).flatMap { format in
      tiles.compactMap { index, tile -> (Format, Int, CGRect)? in
        guard !format.video || (options.videoIndices?.contains(index) ?? true) else {
          return nil
        }
        return (format, index, tile)
      }
    }
    guard !jobs.isEmpty else { throw StudioError("所选区域没有可导出的内容") }
    // Keep partial files private and on the destination volume. Cancellation
    // before publication never touches a file already present in the folder.
    let staging = folder.appendingPathComponent(".YOHAKU-" + UUID().uuidString, isDirectory: true)
    try fm.createDirectory(at: staging, withIntermediateDirectories: false)
    defer { try? fm.removeItem(at: staging) }
    var result = Output()
    var done = 0
    var artifacts = [URL]()
    var covers = [Int: (Format, URL)]()
    let prefix = "YOHAKU-" + String(UUID().uuidString.prefix(8))
    defer { clearMasterBlocks() }
    for (fmt, index, tile) in jobs {
      try Task.checkCancellation()
      let name = prefix + String(format: "-%02d-", index + 1) + fmt.filenameTag
      let splitLive = fmt == .live && !options.archiveLivePhoto
      let suffix = splitLive ? (options.coverJPEG ? "jpg" : "heic") : fmt.suffix
      let url = folder.appendingPathComponent(name + "." + suffix)
      let temporary = staging.appendingPathComponent(url.lastPathComponent)
      guard !fm.fileExists(atPath: url.path) else { throw StudioError("文件名冲突，原文件保留") }
      do {
        guard options.fits(fmt, tile) else {
          throw StudioError("单幅超出设备预算，请增加拆分数量或减小画布尺寸。")
        }
        let available = try? folder.resourceValues(forKeys: [.volumeAvailableCapacityKey])
          .volumeAvailableCapacity
        let minimum =
          fmt == .tiff && !options.compressedTIFF ? options.pixels(fmt, tile) * 3 : 65536
        try Options.checkSpace(bytes: Int64(minimum), available: available.map(Int64.init))
        if fmt.video {
          let wantedCover: Format = fmt == .live && !options.coverJPEG ? .heic : .gain
          let existing = covers[index].flatMap { $0.0 == wantedCover ? $0.1 : nil }
          let playback = try await moving(fmt, tile, temporary, existingCover: existing) {
            fraction in
            progress((Double(done) + fraction) / Double(jobs.count))
          }
          result.liveCounts[url] = playback.played
          if !playback.skipped.isEmpty { result.skipped[url] = playback.skipped }
        } else {
          try autoreleasepool {
            try still(fmt, tile, temporary) { fraction in
              progress((Double(done) + fraction) / Double(jobs.count))
            }
          }
          if fmt == .gain || fmt == .heic { covers[index] = (fmt, temporary) }
        }
        var bytes = try? temporary.resourceValues(forKeys: [.fileSizeKey]).fileSize
        if splitLive {
          let movie = url.deletingPathExtension().appendingPathExtension("mov")
          let stagedMovie = staging.appendingPathComponent(movie.lastPathComponent)
          let movieBytes = try stagedMovie.resourceValues(forKeys: [.fileSizeKey]).fileSize
          bytes = bytes.flatMap { still in movieBytes.map { still + $0 } }
          result.pairedMovies[url] = movie
          artifacts.append(movie)
        }
        result.details[url] = FileDetails(
          size: options.outputSize(fmt, tile), bytes: bytes,
          video: fmt.video ? options.videoDescription(fmt) : nil)
        if fmt == .zoom {
          let stem = url.deletingPathExtension()
          artifacts.append(folder.appendingPathComponent(stem.lastPathComponent + "_files"))
          artifacts.append(stem.appendingPathExtension("dzi"))
        }
        artifacts.append(url)
        result.files.append(url)
      } catch {
        if error is CancellationError { throw error }
        result.errors.append(
          fmt.rawValue + " #" + String(index + 1) + "  " + error.localizedDescription)
      }
      done += 1
      progress(Double(done) / Double(jobs.count))
    }
    // A same-volume move refuses collisions. Roll back only successful moves.
    var published = [URL]()
    do {
      for url in artifacts {
        try Task.checkCancellation()
        try fm.moveItem(at: staging.appendingPathComponent(url.lastPathComponent), to: url)
        published.append(url)
      }
      try Task.checkCancellation()
    } catch {
      for url in published { try? fm.removeItem(at: url) }
      throw error
    }
    return result
  }
  private func rasterSDRP3(
    _ box: CGRect, scale: Double, progress: (Double) -> Void
  ) throws -> CIImage {
    let w = max(1, Int((box.width * scale).rounded()))
    let h = max(1, Int((box.height * scale).rounded()))
    if scale == 1
      && (scene.longEdge > 4096 || scene.size.width * scene.size.height > 8_000_000)
    {
      // Convert each 2048x2048 SDR master block directly to 8-bit Display P3 to avoid
      // allocating a multi-GB full-canvas RGBAh intermediate on 12K/16K exports.
      var rgba8 = Data(count: w * h * 4)
      let step = 2048
      var pixels = 0.0
      for y in stride(from: Int(box.minY) / step * step, to: Int(box.maxY), by: step) {
        for x in stride(from: Int(box.minX) / step * step, to: Int(box.maxX), by: step) {
          try Task.checkCancellation()
          let r = CGRect(x: x, y: y, width: step, height: step).intersection(scene.bounds)
          let visible = r.intersection(box)
          guard !visible.isEmpty else { continue }
          try autoreleasepool {
            let block = try cachedMasterBlock(x: x, y: y, rect: r, hdr: false)
            let bw = Int(r.width)
            let bh = Int(r.height)
            var blockRGBA = [UInt8](repeating: 0, count: bw * bh * 4)
            let ciBlock = gpu.movieImage(block)
            ctx.render(
              ciBlock, toBitmap: &blockRGBA, rowBytes: bw * 4, bounds: ciBlock.extent,
              format: .RGBA8, colorSpace: p3)
            let srcX = Int(visible.minX - r.minX)
            let srcY = Int(visible.minY - r.minY)
            let dstX = Int(visible.minX - box.minX)
            let dstY = Int(visible.minY - box.minY)
            let copyW = Int(visible.width)
            let copyH = Int(visible.height)
            rgba8.withUnsafeMutableBytes { dstRaw in
              let dst = dstRaw.baseAddress!.assumingMemoryBound(to: UInt8.self)
              blockRGBA.withUnsafeBufferPointer { srcBuf in
                let src = srcBuf.baseAddress!
                for row in 0..<copyH {
                  memcpy(
                    dst.advanced(by: ((dstY + row) * w + dstX) * 4),
                    src.advanced(by: ((srcY + row) * bw + srcX) * 4),
                    copyW * 4)
                }
              }
            }
          }
          pixels += visible.width * visible.height
          progress(pixels / Double(w * h))
        }
      }
      return CIImage(
        bitmapData: rgba8, bytesPerRow: w * 4, size: CGSize(width: w, height: h),
        format: .RGBA8, colorSpace: p3)
    }
    return try autoreleasepool {
      let sdr = try raster(box, scale: scale, progress: progress)
      guard
        let image = ctx.createCGImage(
          sdr, from: sdr.extent, format: .RGBA8, colorSpace: p3, deferred: false)
      else { throw StudioError("无法生成 SDR 基图") }
      return CIImage(cgImage: image)
    }
  }
  func still(
    _ f: Format, _ r: CGRect, _ u: URL, scale: Double = 1, progress: (Double) -> Void = { _ in }
  ) throws {
    defer { clearMasterBlocks() }
    if f == .zoom {
      try pyramid(r, u)
      return
    }
    if f == .tiff {
      if options.compressedTIFF { try tiledTIFF(r, u) } else { try bigTiff(r, u) }
      return
    }
    if f == .gain || f == .heic {
      let base = try rasterSDRP3(r, scale: scale) { progress($0 * 0.4) }
      clearMasterBlocks()
      let image = try raster(r, scale: scale, hdr: true) { progress(0.4 + $0 * 0.43) }
      try Task.checkCancellation()
      try encode(image, f, u, sdr: base, tile: r)
      return
    }
    let image = try raster(r, hdr: f != .jpeg && f != .png) { progress($0 * 0.8) }
    try encode(image, f, u, tile: r)
  }
  func encode(
    _ image: CIImage, _ f: Format, _ u: URL, sdr: CIImage? = nil, tile: CGRect? = nil
  ) throws {
    let quality = CIImageRepresentationOption(
      rawValue: kCGImageDestinationLossyCompressionQuality as String)
    var opt: [CIImageRepresentationOption: Any] = [quality: options.quality]
    switch f {
    case .jpeg: try ctx.writeJPEGRepresentation(of: image, to: u, colorSpace: srgb, options: opt)
    case .png: try ctx.writePNGRepresentation(of: image, to: u, format: .RGBA8, colorSpace: srgb)
    case .pq:
      try ctx.writePNGRepresentation(
        of: image, to: u, format: .RGBA16,
        colorSpace: CGColorSpace(name: CGColorSpace.itur_2100_PQ)!)
    case .gain, .heic:
      let base =
        sdr
        ?? image.applyingFilter(
          "CIColorClamp", parameters: ["inputMaxComponents": CIVector(x: 1, y: 1, z: 1, w: 1)])
      opt[.hdrImage] = image
      if f == .gain {
        try ctx.writeJPEGRepresentation(of: base, to: u, colorSpace: p3, options: opt)
      } else {
        try ctx.writeHEIFRepresentation(
          of: base, to: u, format: .RGBA8, colorSpace: p3, options: opt)
      }
      let expectsHDR = tile.map { area in
        scene.cards.contains { $0.asset.hdr && $0.intersects(area) }
      } ?? scene.cards.contains { $0.asset.hdr }
      if expectsHDR,
        let src = CGImageSourceCreateWithURL(u as CFURL, nil),
        CGImageSourceCopyAuxiliaryDataInfoAtIndex(src, 0, kCGImageAuxiliaryDataTypeISOGainMap)
          == nil
          && CGImageSourceCopyAuxiliaryDataInfoAtIndex(src, 0, kCGImageAuxiliaryDataTypeHDRGainMap)
            == nil
      {
        throw StudioError("未检测到所需的 HDR 增益图")
      }
    default: throw StudioError("输出格式不匹配")
    }
  }
}

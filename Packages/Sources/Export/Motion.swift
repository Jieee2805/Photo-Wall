import AVFoundation
import Core
import CoreImage
import Foundation
import ImageIO
import Media
import VideoToolbox

extension Writer {
  func moving(
    _ format: Format, _ tile: CGRect, _ url: URL, existingCover: URL?, progress: (Double) -> Void
  ) async throws -> PlaybackSummary {
    let fm = FileManager.default
    let dir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try fm.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: dir) }
    let live = format == .live
    let paired = live || format == .motion
    let hdr = options.isHDRVideo(format)
    let size = options.videoSize(tile, paired: paired)
    let w = Int(size.width)
    let h = Int(size.height)
    let scale = min(1, CGFloat(paired ? 3840 : options.videoEdge) / max(tile.width, tile.height))
    let identifier = UUID().uuidString
    let movie = dir.appendingPathComponent(live ? "YOHAKU.mov" : "YOHAKU.mp4")
    let writer = try AVAssetWriter(outputURL: movie, fileType: live ? .mov : .mp4)
    var settings: [String: Any] = [
      AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: options.bitRate(format, size)],
      AVVideoWidthKey: w, AVVideoHeightKey: h,
      AVVideoCodecKey: hdr ? AVVideoCodecType.hevc : AVVideoCodecType.h264,
    ]
    settings[AVVideoColorPropertiesKey] = [
      AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
      AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
      AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
    ]
    let hlg = live || options.hlg
    let transfer =
      hlg
      ? AVVideoTransferFunction_ITU_R_2100_HLG : AVVideoTransferFunction_SMPTE_ST_2084_PQ
    if hdr {
      settings[AVVideoColorPropertiesKey] = [
        AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_2020,
        AVVideoTransferFunctionKey: transfer, AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_2020,
      ]
      settings[AVVideoCompressionPropertiesKey] = [
        AVVideoAverageBitRateKey: options.bitRate(format, size),
        AVVideoProfileLevelKey: kVTProfileLevel_HEVC_Main10_AutoLevel,
      ]
    }
    let input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
    guard writer.canAdd(input) else { throw StudioError("当前设备无法编码目标格式") }
    let receiver = writer.inputPixelBufferReceiver(for: input, pixelBufferAttributes: nil)
    var timed: AVAssetWriterInput.MetadataReceiver?
    if live {
      let item = AVMutableMetadataItem()
      item.identifier = .quickTimeMetadataContentIdentifier
      item.value = identifier as NSString
      writer.metadata = [item]
      var description: CMFormatDescription?
      let spec: [NSString: Any] = [
        kCMMetadataFormatDescriptionMetadataSpecificationKey_Identifier as NSString:
          "mdta/com.apple.quicktime.still-image-time",
        kCMMetadataFormatDescriptionMetadataSpecificationKey_DataType as NSString:
          "com.apple.metadata.datatype.int8",
      ]
      let status = CMMetadataFormatDescriptionCreateWithMetadataSpecifications(
        allocator: kCFAllocatorDefault, metadataType: kCMMetadataFormatType_Boxed,
        metadataSpecifications: [spec] as CFArray, formatDescriptionOut: &description)
      guard status == 0 else { throw StudioError("无法创建实况时间标记") }
      let track = AVAssetWriterInput(
        mediaType: .metadata, outputSettings: nil, sourceFormatHint: description)
      timed = writer.inputMetadataReceiver(for: track)
    }
    try writer.start()
    defer { if writer.status == .writing { writer.cancelWriting() } }
    writer.startSession(atSourceTime: .zero)
    if let timed {
      let marker = AVMutableMetadataItem()
      marker.keySpace = .quickTimeMetadata
      marker.key = "com.apple.quicktime.still-image-time" as NSString
      marker.dataType = "com.apple.metadata.datatype.int8"
      marker.value = NSNumber(value: Int8(0))
      try await timed.append(
        AVTimedMetadataGroup(
          items: [marker],
          timeRange: CMTimeRange(start: .zero, duration: CMTime(value: 1, timescale: 30))))
      timed.finish()
    }
    var clips = [MotionClip]()
    var summary = PlaybackSummary()
    for card in scene.cards where card.intersects(tile) {
      try Task.checkCancellation()
      guard card.asset.movie != nil || sources[card.id]?.hasMovie == true else { continue }
      do {
        guard let asset = try sources[card.id]?.movieURL() else { throw StudioError("视频离线") }
        let demand = max(card.box.width, card.box.height) * scale * card.edit.zoom
        clips.append(
          MotionClip(
            id: card.id, url: asset, edge: min(4096, max(64, Int(ceil(demand * 1.1 / 32)) * 32)),
            phase: card.phase(project.liveMode, in: scene.size)))
      } catch {
        try Task.checkCancellation()
        summary.skipped.append(card.asset.name + "  " + error.localizedDescription)
      }
    }
    func requirePlayable() throws {
      guard !clips.isEmpty else {
        throw StudioError("当前区域没有可播放的实况素材 " + summary.skipped.joined(separator: "、"))
      }
    }
    try requirePlayable()
    // SDR input to the video writer is 8-bit BGRA. Supply display-referred
    // sRGB pixels. The video settings above still signal the Rec.709 stream.
    let cs = CGColorSpace(
      name: hdr
        ? (hlg ? CGColorSpace.itur_2100_HLG : CGColorSpace.itur_2100_PQ)
        : CGColorSpace.sRGB)!
    let fps: Int32 = 30
    let count = max(1, Int(project.duration * Double(fps)))
    // Read short sequential windows per movie. Bound decoded memory even on a
    // full wall and avoid reopening the decoder for every individual frame.
    let tracks = Dictionary(grouping: clips) { $0.track(count) }
    let bytes = tracks.keys.reduce(0) { $0 + $1.edge * $1.edge * 8 }
    let budget = min(768 << 20, ResourceBudget.cpu / 2)
    let window = max(1, min(count, budget / max(1, bytes) - 1))
    var lastGood = [UUID: CGImage]()
    // The encoder may still own earlier frames. The pool recycles only buffers
    // it has released, with the same dimensions and component type throughout.
    var attributes = CVPixelBufferCreationAttributes(
      pixelFormatType: .init(
        rawValue: hdr ? kCVPixelFormatType_64RGBAHalf : kCVPixelFormatType_32BGRA),
      size: .init(width: w, height: h))
    attributes.backing = .ioSurface
    let pool = try CVMutablePixelBuffer.Pool(pixelBufferAttributes: attributes)
    var batch = [UUID: [CGImage]]()
    var failed = Set<UUID>()
    var played = Set<UUID>()
    for i in 0..<count {
      try Task.checkCancellation()
      let offset = i % window
      if offset == 0 {
        batch.removeAll(keepingCapacity: true)
        let range = i..<min(i + window, count)
        batch = try await MotionClip.decode(tracks, range: range, total: count) { portion in
          progress(
            (Double(i) + 0.55 * Double(range.count) * portion) / Double(count)
              * (paired ? 0.78 : 0.98))
        }
        for clip in clips {
          if let last = batch[clip.id]?.last {
            lastGood[clip.id] = last
            played.insert(clip.id)
          } else {
            failed.insert(clip.id)
            // Hold the last video sample on a short read instead of flashing a still.
            if let held = lastGood[clip.id] {
              batch[clip.id] = Array(repeating: held, count: range.count)
            }
          }
        }
        guard !batch.isEmpty else { throw StudioError("当前切片的实况视频均无法解码") }
      }
      let buffer = try autoreleasepool { () -> CVMutablePixelBuffer in
        let frames = batch.mapValues { CIImage(cgImage: $0[offset]) }
        let raster = try raster(tile, scale: scale, hdr: hdr, frames: frames)
        var img = raster.transformed(
          by: CGAffineTransform(
            scaleX: Double(w) / raster.extent.width, y: Double(h) / raster.extent.height)
        )
        // Adjust the linear composite before the output transfer function. Still
        // covers and their gain maps always follow the unmodified photo path.
        if options.playbackEV != 0 {
          img = img.applyingFilter(
            "CIExposureAdjust", parameters: [kCIInputEVKey: options.playbackEV])
        }
        let buffer = try pool.makeMutablePixelBuffer()
        buffer.withUnsafeBuffer {
          ctx.render(img, to: $0, bounds: CGRect(x: 0, y: 0, width: w, height: h), colorSpace: cs)
        }
        return buffer
      }
      try await receiver.append(
        CVReadOnlyPixelBuffer(buffer), with: CMTime(value: Int64(i), timescale: fps))
      let decoded = Double(min(window, count - i + offset))
      progress(
        (Double(i - offset) + 0.55 * decoded + 0.45 * Double(offset + 1)) / Double(count)
          * (paired ? 0.78 : 0.98))
    }
    batch.removeAll()
    for card in scene.cards where failed.contains(card.id) {
      summary.skipped.append(card.asset.name + " 部分帧无法解码")
    }
    receiver.finish()
    await writer.finishWriting()
    guard writer.status == .completed else { throw writer.error ?? StudioError("视频编码失败") }
    summary.played = played.subtracting(failed).count
    if !paired {
      try fm.copyItem(at: movie, to: url)
      return summary
    }
    let cover = dir.appendingPathComponent(
      live && !options.coverJPEG ? "YOHAKU.heic" : "YOHAKU.jpg")
    if let existingCover, options.scaleForCover(tile) == 1 {
      try fm.copyItem(at: existingCover, to: cover)
    } else {
      try still(
        cover.pathExtension == "jpg" ? .gain : .heic, tile, cover,
        scale: options.scaleForCover(tile)
      ) {
        progress(0.78 + 0.20 * $0)
      }
    }
    progress(0.98)
    try Task.checkCancellation()
    if live {
      let tagged = dir.appendingPathComponent("cover." + cover.pathExtension)
      guard let source = CGImageSourceCreateWithURL(cover as CFURL, nil),
        let type = CGImageSourceGetType(source),
        let dest = CGImageDestinationCreateWithURL(tagged as CFURL, type, 1, nil)
      else { throw StudioError("实况封面生成失败") }
      CGImageDestinationAddImageFromSource(
        dest, source, 0, [kCGImagePropertyMakerAppleDictionary: ["17": identifier]] as CFDictionary)
      for key in [kCGImageAuxiliaryDataTypeISOGainMap, kCGImageAuxiliaryDataTypeHDRGainMap] {
        if let map = CGImageSourceCopyAuxiliaryDataInfoAtIndex(source, 0, key) {
          CGImageDestinationAddAuxiliaryDataInfo(dest, key, map)
        }
      }
      guard CGImageDestinationFinalize(dest) else { throw StudioError("实况封面写入失败") }
      if options.archiveLivePhoto {
        try LiveArchive.save(tagged, movie, to: url)
      } else {
        // Both resources remain in Writer's private staging directory until publication.
        try fm.moveItem(at: tagged, to: url)
        try fm.moveItem(at: movie, to: url.deletingPathExtension().appendingPathExtension("mov"))
      }
    } else {
      try LiveArchive.motionJPEG(cover, movie, to: url)
    }
    return summary
  }
}

struct PlaybackSummary {
  var played = 0
  var skipped = [String]()
}

private struct MotionClip: Sendable {
  let id: UUID, url: URL, edge: Int, phase: Double
  struct Track: Hashable, Sendable {
    let url: URL
    let edge, shift: Int
  }
  func track(_ total: Int) -> Track {
    Track(url: url, edge: edge, shift: Int((phase * Double(total)).rounded()) % total)
  }
  static func decode(
    _ tracks: [Track: [Self]], range: Range<Int>, total: Int, progress: (Double) -> Void
  )
    async throws -> [UUID: [CGImage]]
  {
    let clips = Array(tracks.keys)
    return try await withThrowingTaskGroup(of: (Track, [CGImage]?).self) { group in
      var index = 0
      func enqueue() {
        guard index < clips.count else { return }
        let clip = clips[index]
        index += 1
        group.addTask {
          let positions = range.map { i in
            Double((i + clip.shift + total) % total) / Double(total)
          }
          do {
            return (
              clip, try await MovieFrames.read(clip.url, edge: clip.edge, positions: positions)
            )
          } catch {
            try Task.checkCancellation()
            return (clip, nil)
          }
        }
      }
      for _ in 0..<min(ResourceBudget.workers, 6) { enqueue() }
      var result = [UUID: [CGImage]]()
      var done = 0
      for try await (id, images) in group {
        try Task.checkCancellation()
        for card in tracks[id] ?? [] { result[card.id] = images }
        done += 1
        progress(Double(done) / Double(clips.count))
        enqueue()
      }
      return result
    }
  }
}

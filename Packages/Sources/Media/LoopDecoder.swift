import AVFoundation
import Core
import CoreImage

/// Decode a preview loop in display order. Sample at most once per source
/// frame. Long clips and uncommon tracks fall back to requested-time sampling.
package enum LoopDecoder {
  private static let p3 = CGColorSpace(name: CGColorSpace.displayP3)!
  package static func read(_ url: URL, edge: Int, count: Int) async throws -> [CGImage] {
    do {
      let movie = AVURLAsset(url: url)
      guard let track = try await movie.loadTracks(withMediaType: .video).first
      else { throw StudioError("缺少视频轨道") }
      let range = try await track.load(.timeRange)
      let duration = range.duration.seconds
      guard duration.isFinite, duration > 0, duration <= 8 else { throw StudioError("超出实况预览时长") }
      let matrix = try await track.load(.preferredTransform)
      let rotation = CGAffineTransform(
        a: matrix.a, b: -matrix.b, c: -matrix.c, d: matrix.d, tx: 0, ty: 0)
      let reader = try AVAssetReader(asset: movie)
      let output = AVAssetReaderTrackOutput(
        track: track,
        outputSettings: [
          kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
        ])
      output.alwaysCopiesSampleData = false
      guard reader.canAdd(output) else { throw StudioError("无法读取实况视频") }
      let provider = reader.outputProvider(for: output)
      try reader.start()
      defer { if reader.status == .reading { reader.cancelReading() } }
      var images = [CGImage]()
      var next = 0
      while let sample = try await provider.next() {
        try Task.checkCancellation()
        guard case .pixelBuffer(let pixel) = sample.content else { continue }
        let seconds = sample.presentationTimeStamp.seconds - range.start.seconds
        guard seconds.isFinite else { continue }
        let index = min(count - 1, max(0, Int((seconds / duration * Double(count)).rounded())))
        if index < next { continue }
        let frame: CGImage? = pixel.withUnsafeBuffer { buffer in
          let image = CIImage(cvPixelBuffer: buffer).transformed(by: rotation)
          let k = min(1, CGFloat(edge) / max(image.extent.width, image.extent.height))
          let scaled = image.transformed(
            by: CGAffineTransform(translationX: -image.extent.minX, y: -image.extent.minY)
          )
          .transformed(by: CGAffineTransform(scaleX: k, y: k))
          let bounds = CGRect(
            x: 0, y: 0, width: max(1, scaled.extent.width.rounded()),
            height: max(1, scaled.extent.height.rounded()))
          return OverviewDecoder.context.createCGImage(
            scaled, from: bounds, format: .RGBA8,
            colorSpace: Self.p3, deferred: false)
        }
        guard let frame else { continue }
        images.append(frame)
        next = index + 1
        if next == count { break }
      }
      guard !images.isEmpty, reader.status != .failed else { throw StudioError("无法生成实况预览") }
      return images
    } catch {
      try Task.checkCancellation()
      return try await MovieFrames.read(
        url, edge: edge, positions: (0..<count).map { Double($0) / Double(count) })
    }
  }
}

import AVFoundation
import Core

/// One generator per batch. Requests are sorted by source time, even when
/// a phase offset wraps in the middle of a playback interval.
package enum MovieFrames {
  package static func read(_ url: URL, edge: Int, positions: [Double]) async throws -> [CGImage] {
    try Task.checkCancellation()
    guard !positions.isEmpty else { return [] }
    let asset = AVURLAsset(url: url)
    guard let track = try await asset.loadTracks(withMediaType: .video).first else {
      throw StudioError("未找到视频轨道")
    }
    let range = try await track.load(.timeRange)
    let length = range.duration.seconds
    guard length.isFinite, length > 0, range.start.seconds.isFinite else {
      throw StudioError("视频时长无效")
    }
    let decoder = AVAssetImageGenerator(asset: asset)
    decoder.appliesPreferredTrackTransform = true
    decoder.maximumSize = CGSize(width: edge, height: edge)
    let epsilon = CMTime.zero
    decoder.requestedTimeToleranceAfter = epsilon
    decoder.requestedTimeToleranceBefore = epsilon
    let times = positions.map { progress in
      CMTime(
        seconds: range.start.seconds + min(max(0, length - 1 / 60000.0), length * progress),
        preferredTimescale: 60000)
    }
    let unique = Dictionary(grouping: times, by: \.value).values.compactMap(\.first).sorted()
    var output = [Int64: CGImage]()
    for await result in decoder.images(for: unique) {
      if Task.isCancelled {
        decoder.cancelAllCGImageGeneration()
        throw CancellationError()
      }
      if case .success(let requested, let image, _) = result {
        output[requested.convertScale(60000, method: .default).value] = image
      }
    }
    if output.count < unique.count {
      // Short tracks and nonuniform frame rates can miss the last requested time.
      // Retry only those timestamps, permitting the nearest playable sample.
      decoder.requestedTimeToleranceBefore = CMTime(value: 1, timescale: 20)
      decoder.requestedTimeToleranceAfter = CMTime(value: 1, timescale: 20)
      for time in unique where output[time.value] == nil {
        try Task.checkCancellation()
        if let image = try? await decoder.image(at: time).image {
          output[time.value] = image
        } else if let nearby = output.keys.min(by: { abs($0 - time.value) < abs($1 - time.value) }),
          abs(nearby - time.value) < 6000
        {
          output[time.value] = output[nearby]
        } else {
          throw StudioError("视频取帧失败")
        }
      }
    }
    return try times.map { time in
      guard let image = output[time.value] else { throw StudioError("缺少视频帧") }
      return image
    }
  }
}

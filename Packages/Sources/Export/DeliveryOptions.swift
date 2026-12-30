import Core
import Foundation

extension Format {
  /// Limit the editor and Settings to supported delivery choices. Keep older
  /// encoders reachable by existing internal archival and regression tools.
  package static let stillChoices: [Format] = [.jpeg, .gain, .png]
  package static let movingChoices: [Format] = [.motion, .live, .movie, .hdrMovie]
  package static let deliveryChoices = stillChoices + movingChoices

  package static func preferred(_ raw: String?) -> Format {
    guard let raw, let f = Format(rawValue: raw), deliveryChoices.contains(f) else { return .jpeg }
    return f
  }
  package var deliveryTitle: String {
    switch self {
    case .jpeg: "JPG  SDR"
    case .gain: "JPG  HDR"
    case .png: "PNG  SDR"
    case .motion: "安卓动态照片"
    case .live: "Apple 实况照片"
    case .movie: "MP4  SDR"
    case .hdrMovie: "MP4  HDR"
    default: rawValue
    }
  }

  var filenameTag: String {
    switch self {
    case .jpeg: "SDR"
    case .gain: "HDR"
    case .png: "PNG"
    case .motion: "MOTION"
    case .live: "LIVE"
    case .movie: "VIDEO_SDR"
    case .hdrMovie: "VIDEO_HDR"
    default: String(index + 1)
    }
  }
}

extension Options {
  package var paired: Bool { !formats.isDisjoint(with: [.motion, .live]) }
  package var hasVideo: Bool { formats.contains(where: \.video) }
  package var adjustableCurve: Bool {
    formats.contains(.hdrMovie) || (formats.contains(.motion) && !motionSDR)
  }
  package func isHDRVideo(_ f: Format) -> Bool {
    f == .hdrMovie || (f == .live && liveHDR) || (f == .motion && !motionSDR)
  }
  package func videoDescription(_ f: Format) -> String {
    if !isHDRVideo(f) { return "H.264  SDR Rec.709" }
    return (f == .live || hlg) ? "HEVC 10 位  HLG" : "HEVC 10 位  PQ"
  }
  func videoScale(_ tile: CGRect, format: Format) -> CGFloat {
    let edge: Int
    switch format {
    case .motion, .live: edge = 3840
    default: edge = videoEdge
    }
    return min(1, CGFloat(edge) / max(1, tile.width, tile.height))
  }
  package func videoSize(_ tile: CGRect, format: Format = .movie) -> CGSize {
    let k = videoScale(tile, format: format)
    func even(_ x: CGFloat) -> Int { max(2, Int(x * k) / 2 * 2) }
    return CGSize(width: even(tile.width), height: even(tile.height))
  }
  func bitRate(_ format: Format, _ size: CGSize) -> Int {
    let pixels = Double(size.width * size.height)
    return Int(isHDRVideo(format) ? max(2e6, pixels * 4.5) : max(1.5e6, pixels * 4.25))
  }
  package func outputSize(_ format: Format, _ tile: CGRect) -> CGSize {
    if format == .movie || format == .hdrMovie { return videoSize(tile) }
    let k = format == .motion || format == .live ? scaleForCover(tile) : 1
    return CGSize(
      width: max(1, (tile.width * k).rounded()), height: max(1, (tile.height * k).rounded()))
  }
  package var playbackEV: Double { (min(1, max(-1, videoEV)) * 10).rounded() / 10 }
}

/// Same decimal MB and non-linear JPEG quality breakpoints as the web Demo.
/// These are estimates, not allocation requirements or a size guarantee.
package struct DeliveryEstimate {
  private let jpeg, gain, heic: Double
  private let settings: Options
  private let seconds: Double
  package init(_ settings: Options, seconds: Double) {
    self.settings = settings
    self.seconds = seconds
    let points: [(Double, SIMD3<Double>)] = [
      (0.40, .init(0.11, 0.08, 0.12)), (0.75, .init(0.21, 0.13, 0.21)),
      (0.85, .init(0.28, 0.16, 0.31)), (0.92, .init(0.36, 0.20, 0.48)),
      (0.95, .init(0.44, 0.24, 0.60)), (0.98, .init(0.55, 0.28, 0.77)),
      (0.99, .init(0.72, 0.30, 0.90)), (1, .init(1.03, 0.31, 1.05)),
    ]
    let q = min(1, max(0.4, settings.quality))
    let index = points.firstIndex { $0.0 >= q } ?? (points.count - 1)
    let a = points[max(0, index - 1)]
    let b = points[index]
    let rate = a.1 + (b.1 - a.1) * ((q - a.0) / max(0.001, b.0 - a.0))
    jpeg = rate.x
    gain = rate.x + rate.y
    heic = rate.z
  }

  package func megabytes(_ format: Format, _ tile: CGRect) -> Double {
    let mp = Double(settings.pixels(format, tile)) / 1e6
    switch format {
    case .jpeg: return mp * jpeg
    case .gain: return mp * gain
    case .png: return mp * 1.45
    case .live, .motion, .movie, .hdrMovie:
      let video = settings.videoSize(tile, format: format)
      let rate = Double(settings.bitRate(format, video))
      let cover = format == .live && !settings.coverJPEG ? heic : gain
      return rate * seconds / 8e6 + ((format == .live || format == .motion) ? mp * cover : 0)
    default: return 0
    }
  }
}

package struct FileDetails: Sendable {
  package let size: CGSize
  package let bytes: Int?
  package let video: String?
}

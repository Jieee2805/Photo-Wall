import CoreImage
import Foundation
import ImageIO
import Synchronization

/// A small subset of ISO maps expands even a neutral midtone above the declared
/// headroom, unequally across channels. Check the *paired* SDR rendition before
/// attenuating excess gain. Never white-balance from the picture's color alone.
package enum GainMapDecode {
  private typealias RGB = SIMD3<Float>
  private static let factors = Mutex([String: RGB]())
  private static let linear = CGColorSpace(name: CGColorSpace.extendedLinearSRGB)!

  private static func read(_ url: URL, _ hdr: Bool, _ factor: Int) -> CIImage? {
    var options: [CIImageOption: Any] = [.applyOrientationProperty: true, .expandToHDR: hdr]
    if factor > 1 {
      options[CIImageOption(rawValue: kCGImageSourceSubsampleFactor as String)] = factor
    }
    return CIImage(contentsOf: url, options: options)
  }

  private static func mean(_ image: CIImage) -> RGB {
    let pixel = image.applyingFilter(
      "CIAreaAverage",
      parameters: [
        kCIInputExtentKey: CIVector(cgRect: image.extent)
      ])
    var rgba = SIMD4<Float>.zero
    OverviewDecoder.context.render(
      pixel, toBitmap: &rgba, rowBytes: 16,
      bounds: CGRect(x: 0, y: 0, width: 1, height: 1), format: .RGBAf, colorSpace: linear)
    return RGB(rgba.x, rgba.y, rgba.z)
  }

  private static func measure(_ url: URL, _ sample: CIImage) -> RGB {
    let h = sample.contentHeadroom
    let peak = mean(sample)
    guard h >= 2, peak.min() > 0.30 * h, peak.max() > 0.60 * h,
      let source = CGImageSourceCreateWithURL(url as CFURL, nil),
      CGImageSourceCopyAuxiliaryDataInfoAtIndex(source, 0, kCGImageAuxiliaryDataTypeISOGainMap)
        != nil,
      let base = read(url, false, 8)
    else { return .one }
    let sdr = mean(base)
    guard sdr.min() > 0.15, sdr.max() < 1.5 * sdr.min() else { return .one }
    let gain = peak / sdr
    guard gain.min() > h * 0.8, gain.max() > h * 1.22, gain.max() > 1.3 * gain.min() else {
      return .one
    }
    return RGB(repeating: min(h, gain.min())) / gain
  }

  package static func expanded(_ url: URL, subsample: Int = 1) -> CIImage? {
    guard let image = read(url, true, subsample) else { return nil }
    guard image.contentHeadroom >= 2, let key = try? FileStamp(url).key else { return image }
    let scale: RGB
    if let cached = factors.withLock({ $0[key] }) {
      scale = cached
    } else {
      guard let small = subsample == 8 ? image : read(url, true, 8) else { return image }
      scale = measure(url, small)
      factors.withLock {
        if $0.count >= 4096 { $0.removeAll(keepingCapacity: true) }
        $0[key] = scale
      }
    }
    guard scale != .one else { return image }
    return image.applyingFilter(
      "CIColorMatrix",
      parameters: [
        "inputRVector": CIVector(x: CGFloat(scale.x), y: 0, z: 0, w: 0),
        "inputGVector": CIVector(x: 0, y: CGFloat(scale.y), z: 0, w: 0),
        "inputBVector": CIVector(x: 0, y: 0, z: CGFloat(scale.z), w: 0),
      ])
  }

  package static func proof(_ url: URL, edge: Int) -> CGImage? {
    guard let image = expanded(url) else { return nil }
    let k = min(1, Double(edge) / max(image.extent.width, image.extent.height))
    let scaled = image.transformed(by: CGAffineTransform(scaleX: k, y: k))
    return OverviewDecoder.context.createCGImage(
      scaled, from: scaled.extent,
      format: .RGBAh, colorSpace: OverviewDecoder.space)
  }
}

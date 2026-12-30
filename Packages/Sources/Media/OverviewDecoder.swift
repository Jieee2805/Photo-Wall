import CoreImage
import Foundation

/// Use the same expansion and orientation policy as original-resolution rendering.
/// Subsampling happens at decode time, before the image is rendered to linear P3.
enum OverviewDecoder {
  static let context = CIContext(options: [.cacheIntermediates: false])
  static let space = CGColorSpace(name: CGColorSpace.extendedLinearDisplayP3)!
  static func decode(_ url: URL) -> (CGImage, Bool)? {
    guard
      let image = GainMapDecode.expanded(url, subsample: 8),
      !image.extent.isEmpty, !image.extent.isInfinite
    else { return nil }
    let width = max(image.extent.width, image.extent.height)
    let k = min(1, Double(Preview.edge) / width)
    let scaled = image.transformed(
      by: CGAffineTransform(translationX: -image.extent.minX, y: -image.extent.minY)
    )
    .transformed(by: CGAffineTransform(scaleX: k, y: k))
    let bounds = CGRect(
      x: 0, y: 0, width: max(1, scaled.extent.width.rounded()),
      height: max(1, scaled.extent.height.rounded()))
    guard let cg = context.createCGImage(scaled, from: bounds, format: .RGBAh, colorSpace: space)
    else { return nil }
    return (cg, image.contentHeadroom > 1)
  }
}

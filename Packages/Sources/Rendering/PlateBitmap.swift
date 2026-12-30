import CoreGraphics
import Foundation

/// Owned, immutable premultiplied sRGB RGBA8 pixels ready for direct GPU upload.
struct PlatePixels: Sendable {
  let width: Int
  let height: Int
  let bytesPerRow: Int
  let bytes: Data
}

/// A transparent sRGB plate owns its bytes from the first draw through the last
/// read. Only the immutable snapshot crosses a renderer or cache boundary.
enum PlateBitmap {
  static func make(_ width: Int, _ height: Int) -> CGContext? {
    guard width > 0, height > 0, width <= 16384, height <= 16384,
      let space = CGColorSpace(name: CGColorSpace.sRGB),
      let bytes = calloc(height, width * 4)
    else { return nil }
    guard
      let context = CGContext(
        data: bytes, width: width, height: height,
        bitsPerComponent: 8, bytesPerRow: width * 4, space: space,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue,
        releaseCallback: { _, data in free(data) }, releaseInfo: nil)
    else {
      free(bytes)
      return nil
    }
    return context
  }

  static func copyPixels(_ context: CGContext) -> PlatePixels? {
    context.flush()
    guard let bytes = context.data else { return nil }
    let data = Data(bytes: bytes, count: context.bytesPerRow * context.height)
    return PlatePixels(
      width: context.width, height: context.height,
      bytesPerRow: context.bytesPerRow, bytes: data)
  }

  static func snapshot(_ context: CGContext) -> CGImage? {
    context.flush()
    guard let bytes = context.data, let space = context.colorSpace,
      let provider = CGDataProvider(
        data: Data(
          bytes: bytes,
          count: context.bytesPerRow * context.height) as CFData)
    else { return nil }
    return CGImage(
      width: context.width, height: context.height, bitsPerComponent: 8,
      bitsPerPixel: 32, bytesPerRow: context.bytesPerRow, space: space,
      bitmapInfo: context.bitmapInfo, provider: provider, decode: nil,
      shouldInterpolate: true, intent: .defaultIntent)
  }
}

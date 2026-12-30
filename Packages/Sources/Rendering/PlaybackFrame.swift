import Core
import CoreGraphics
import Foundation
import Metal

/// Small presentation-only images. A strip contains no file paths or metadata.
package struct PlaybackFrame: Sendable {
  private static let p3 = CGColorSpace(name: CGColorSpace.displayP3)!
  let width, height: Int
  let bytes: Data
  package init(_ image: CGImage) throws {
    width = image.width
    height = image.height
    let w = image.width
    let h = image.height
    var data = Data(count: w * h * 4)
    try data.withUnsafeMutableBytes { bytes in
      guard
        let context = CGContext(
          data: bytes.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
          space: Self.p3,
          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
      else { throw StudioError("无法创建实况预览") }
      context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
    }
    bytes = data
  }
}

extension MetalStudio {
  /// Called by the serial paint worker only after the previous GPU fence.
  /// Existing textures are reused without allocating a CI render pass per clip.
  package func updatePlayback(_ frames: [UUID: PlaybackFrame]) throws {
    guard drainGPU() else { throw StudioError("等待实况预览帧超时") }
    if frames.isEmpty {
      playback.removeAll(keepingCapacity: true)
      return
    }
    for id in playback.keys where frames[id] == nil { playback[id] = nil }
    for (id, frame) in frames {
      let w = frame.width
      let h = frame.height
      if playback[id]?.width != w || playback[id]?.height != h {
        let desc = MTLTextureDescriptor.texture2DDescriptor(
          pixelFormat: .rgba8Unorm_srgb,
          width: w, height: h, mipmapped: false)
        desc.storageMode = .shared
        desc.usage = .shaderRead
        playback[id] = device.makeTexture(descriptor: desc)
      }
      guard let texture = playback[id] else { throw StudioError("实况预览纹理不足") }
      frame.bytes.withUnsafeBytes { data in
        texture.replace(
          region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: data.baseAddress!,
          bytesPerRow: w * 4)
      }
    }
  }
}

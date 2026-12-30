import Composition
import Core
import CoreImage
import Foundation
import Media
import Metal

extension Numerals {
  /// The filtered poster texture meets opaque, pixel-aligned photo edges.
  /// Bleed by one texel at zero gutter so the paper cannot show through.
  static func printPath(_ p: Project, area: CGRect, scale: Double) -> CGPath? {
    guard let path = outline(p, area) else { return nil }
    guard p.filledDigits, p.gap == 0, scale > 0 else { return path }
    let edge = path.copy(strokingWithWidth: 2.5 / scale, lineCap: .butt, lineJoin: .miter,
      miterLimit: 2)
    return path.union(edge)
  }
}

extension MetalStudio {
  /// A separate image plane in the negative space. Crop and mask use the
  /// full document's coordinates even when only a small tile is requested.
  func posterPhoto(
    _ p: Project, _ scene: Spread, _ sources: [UUID: Source], _ view: Viewport,
    _ scale: Double, _ required: Bool
  ) throws -> (Quad, MTLTexture)? {
    guard !p.usesDigitBands || p.finish.digitFill == .photo,
      p.digitMinimum > 0,
      let fill = p.finish.posterPhoto,
      let asset = p.assets.first(where: {
        $0.id == fill.id && p.edits[$0.id]?.hidden != true && $0.id != p.decor.background
      })
    else { return nil }
    let full = scene.bounds
    let tile = full.intersection(view.rect)
    guard !tile.isEmpty else { return nil }
    let margin = p.craft.inset + (1 - 2 * p.craft.inset) * p.margin
    let pad = min(full.width, full.height) * margin
    var area = full.insetBy(dx: pad, dy: pad)
    if p.hasTitle && p.style == .minimal {
      area = area.divided(atDistance: area.height * 0.105, from: .minYEdge).remainder
    }
    let k = min(scale, 6144 / max(tile.width, tile.height))
    guard let path = Numerals.printPath(p, area: scene.posterArea ?? area, scale: k) else { return nil }
    let w = max(1, Int((tile.width * k).rounded()))
    let h = max(1, Int((tile.height * k).rounded()))
    guard
      let mask = CGContext(
        data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0)
    else { throw StudioError("无法生成海报蒙版") }
    mask.translateBy(x: 0, y: CGFloat(h))
    mask.scaleBy(x: Double(w) / tile.width, y: -Double(h) / tile.height)
    mask.translateBy(x: -tile.minX, y: -tile.minY)
    mask.setFillColor(gray: 1, alpha: 1)
    if !p.usesDigitBands { mask.addRect(full) }
    mask.addPath(path)
    mask.fillPath(using: .evenOdd)
    let limit = min(view.quality, Int(scene.longEdge * k * fill.zoom))
    let input = try picture(asset, sources[asset.id], limit, required, view.hdr)
    guard let cg = mask.makeImage(),
      let image = CIImage(mtlTexture: input, options: [.colorSpace: working])
    else {
      throw StudioError("无法读取海报背景照片")
    }
    let upright = image.oriented(.downMirrored)
    let ink = path.boundingBoxOfPath
    let target =
      p.usesDigitBands
      ? CGRect(x: area.minX, y: ink.minY, width: area.width, height: ink.height) : full
    let fit =
      max(target.width / upright.extent.width, target.height / upright.extent.height) * fill.zoom
    let x = target.minX + (target.width - upright.extent.width * fit) * (1 + fill.x) / 2
    let y = target.minY + (target.height - upright.extent.height * fit) * (1 + fill.y) / 2
    let sx = Double(w) / tile.width
    let sy = Double(h) / tile.height
    let matrix = CGAffineTransform(
      a: fit * sx, b: 0, c: 0, d: fit * sy, tx: (x - tile.minX) * sx,
      ty: (tile.maxY - y - upright.extent.height * fit) * sy)
    let bounds = CGRect(x: 0, y: 0, width: w, height: h)
    let photo = upright.clampedToExtent().transformed(by: matrix).cropped(to: bounds)
    let result = photo.applyingFilter(
      "CIBlendWithMask",
      parameters: [
        kCIInputMaskImageKey: CIImage(cgImage: cg),
        kCIInputBackgroundImageKey: CIImage(color: .clear).cropped(to: bounds),
      ])
    let texture = try upload(result, limit: max(w, h))
    var quad = Quad(tile, view.rect, 0, texture)
    quad.style.x = -1
    quad.accent.w = 1
    return (quad, texture)
  }
}

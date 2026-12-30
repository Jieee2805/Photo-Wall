import Composition
import Core
import Metal

extension MetalStudio {
  /// Each piece has its own pixel demand. Translating, rotating and fading it
  /// do not rerasterize the drawing or rebuild the full-page type layer.
  func illustrations(_ p: Project, _ scene: Spread, _ view: CGRect, _ scale: Double) throws -> [(
    Quad, MTLTexture
  )] {
    if p.stickers.isEmpty {
      if !printCache.art.isEmpty { printCache.art.removeAll(keepingCapacity: true) }
      return []
    }
    let activeIDs = Set(p.stickers.map(\.id))
    if printCache.art.count > activeIDs.count {
      printCache.art = printCache.art.filter { activeIDs.contains($0.key) }
    }
    var result = [(Quad, MTLTexture)]()
    for item in p.stickers {
      let size = scene.size
      let extent = CGSize(width: size.width * item.width, height: size.width * item.relativeHeight)
      let side = max(extent.width, extent.height)
      let center = CGPoint(x: size.width * item.x, y: size.height * item.y)
      let pad = side * 0.26
      let rect = CGRect(
        x: center.x - extent.width / 2, y: center.y - extent.height / 2, width: extent.width,
        height: extent.height
      ).insetBy(dx: -pad, dy: -pad)
      let radius = hypot(rect.width, rect.height) * 0.5
      guard view.insetBy(dx: -radius, dy: -radius).contains(center) else { continue }
      let level = [256, 512, 1024, 2048, 3072].first { Double($0) >= side * scale * 1.08 } ?? 4096
      var model = item
      model.x = 0.5
      model.y = 0.5
      model.opacity = 1
      model.angle = 0
      let texture: MTLTexture
      if let prev = printCache.art[item.id], prev.model == model, prev.edge == level {
        texture = prev.texture
      } else {
        let k = Double(level) / side
        let w = Int(ceil(rect.width * k))
        let h = Int(ceil(rect.height * k))
        texture = try inkTexture(w, h) { press in
          press.c.translateBy(x: Double(w) / 2, y: Double(h) / 2)
          press.c.scaleBy(x: k, y: k)
          press.c.translateBy(x: -size.width / 2, y: -size.height / 2)
          press.sticker(model, size)
        }
        if printCache.art.count >= 12
          || printCache.art.values.reduce(0, { $0 + $1.texture.allocatedSize })
            + texture.allocatedSize > 96 * 1024 * 1024
        {
          printCache.art.removeAll(keepingCapacity: true)
        }
        printCache.art[item.id] = (model, level, texture)
      }
      var quad = Quad(rect, view, item.angle * .pi / 180, texture)
      quad.style.x = -1
      quad.accent.w = Float(item.opacity)
      result.append((quad, texture))
    }
    return result
  }
}

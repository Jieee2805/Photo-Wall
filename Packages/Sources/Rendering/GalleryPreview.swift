import Composition
import Core
import Foundation
import Metal

extension MetalStudio {
  // Only while adjusting geometry. Scale a shared sample of the current
  // moulding instead of engraving each frame again for every slider event.
  func galleryPreview(_ card: Card, _ p: Project, _ rect: CGRect) throws -> (Quad, MTLTexture) {
    let material = GalleryStudio.materialIndex(p)
    let ratio = max(1, min(256, Int((card.box.width / max(1, card.box.height) * 32).rounded())))
    let mat = p.finish.matColor ?? 0xfaf7f1
    let rail = p.finish.railWidth ?? 1
    let key = "gallery-preview/\(p.seed)/\(material)/\(ratio)/\(mat)/\(rail)/\(p.decor.frameSize)" as NSString
    let texture: MTLTexture
    if let cached = printCache.shared.object(forKey: key) {
      texture = cached.item
    } else {
      let w = min(256, 8 * ratio), h = min(256, 8192 / ratio)
      let edge = max(1, min(w, h) / 4)
      var sample = card
      sample.rotation = 0
      sample.asset.id = UUID(uuid: (0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0))
      sample.box = CGRect(x: edge, y: edge, width: w, height: h)
      texture = try srgbPlateTexture(w + 2 * edge, h + 2 * edge) { ctx in
        GalleryStudio.drawPhysicalGalleryFrame(ctx, card: sample, p: p, matIndex: material, scale: 1)
      }
      printCache.shared.setObject(Texture(texture), forKey: key, cost: texture.allocatedSize)
    }
    let pad = min(card.box.width, card.box.height) / 4
    var quad = Quad(card.box.insetBy(dx: -pad, dy: -pad), rect, card.rotation, texture)
    quad.style.x = -1
    quad.accent.w = 1
    return (quad, texture)
  }
}

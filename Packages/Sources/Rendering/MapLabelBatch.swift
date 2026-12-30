import Composition
import Core
import Foundation
import Metal

/// Freeze only the non-map geometry during a label-size gesture. The draw
/// actor owns this batch. Weak texture references allow normal pool eviction.
struct MapLabelBatch {
  private struct Item {
    let quad: Quad
    weak var texture: MTLTexture?
  }
  private let project: Project
  private let view: Viewport
  private let width: Int
  private let box: CGRect
  private let index: Int
  private let items: [Item]

  init?(
    _ p: Project, scene: Spread, view: Viewport, width: Int, work: ScreenBatch, texture: MTLTexture?
  ) {
    guard let texture, let box = scene.mapRect(p),
      let index = work.items.firstIndex(where: { $0.1 === texture })
    else { return nil }
    project = Self.key(p)
    self.view = view
    self.width = width
    self.box = box
    self.index = index
    items = work.items.map { Item(quad: $0.0, texture: $0.1) }
  }

  private static func key(_ p: Project) -> Project {
    // Materialize defaults on both sides, including a previously missing details block.
    var key = p
    key.atlas.cartography.labelSize = 1
    return key
  }

  func update(_ p: Project, scene: Spread, camera: Viewport, width: Int, renderer: MetalStudio)
    throws -> ScreenBatch?
  {
    guard camera.rect == view.rect, self.width == width, camera.hdr == view.hdr,
      camera.quality == view.quality, camera.bypass == view.bypass,
      camera.hdrAmount == view.hdrAmount,
      camera.selection == view.selection, box == scene.mapRect(p)
    else { return nil }
    guard Self.key(p) == project else { return nil }
    var result = [(Quad, MTLTexture)]()
    result.reserveCapacity(items.count)
    for (i, item) in items.enumerated() {
      if i == index {
        let texture = try renderer.mapLayer(
          p, box, Double(width) / camera.rect.width, preview: true, adjusting: true)
        var quad = item.quad
        quad.image = texture.gpuResourceID
        quad.stock.w = texture.pixelFormat == .rgba8Unorm ? 1 : 0
        quad.axes.z = Float(texture.width) / Float(texture.height)
        result.append((quad, texture))
      } else {
        guard let live = item.texture else { return nil }
        result.append((item.quad, live))
      }
    }
    return ScreenBatch(items: result)
  }
}

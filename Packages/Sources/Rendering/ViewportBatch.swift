import Composition
import Core
import CoreImage
import Foundation
import Media
import Metal

// The draw actor holds the resources strongly only through submission. A paused
// window cannot pin textures evicted from the shared budgets.
package struct ScreenBatch {
  let items: [(Quad, MTLTexture)]
}

struct ViewportBatch {
  private struct Item {
    let quad: Quad
    weak var texture: MTLTexture?
  }
  private let items: [Item]
  private let view: Viewport
  private let density: Double

  init(_ work: ScreenBatch, _ view: Viewport, pixels: Int) {
    density = Double(pixels) / view.rect.width
    items = work.items.map { Item(quad: $0.0, texture: $0.1) }
    self.view = view
  }

  func project(
    _ next: Viewport, bounds: CGRect, width: Int, maxMagnification: Double = 1.85
  ) -> ScreenBatch? {
    // Never stretch a fit-to-window batch across an entire deep zoom.
    let magnification = Double(width) / next.rect.width / density
    guard next.adaptiveMotion == view.adaptiveMotion,
      next.adjustingLayout == view.adjustingLayout, next.editingMap == view.editingMap,
      magnification <= (next.adaptiveMotion ? maxMagnification : 1.03) else { return nil }
    guard next.interacting, next.revision != nil, next.revision == view.revision,
      next.hdr == view.hdr, next.bypass == view.bypass, next.quality == view.quality,
      next.hdrAmount == view.hdrAmount, next.selection == view.selection,
      view.rect.contains(next.rect.intersection(bounds))
    else { return nil }
    let a = view.rect
    let b = next.rect
    let sx = Float(a.width / b.width)
    let sy = Float(a.height / b.height)

    // Reproject the original geometry, never the preceding frame. Texture UVs,
    // lighting and paper coordinates remain in object space.
    let move = F4(
      Float(2 * (a.midX - b.midX) / b.width),
      Float(2 * (b.midY - a.midY) / b.height), 0, 0)
    var result = [(Quad, MTLTexture)]()
    result.reserveCapacity(items.count)
    for item in items {

      var q = item.quad
      q.center = q.center * F4(sx, sy, sx, sy) + move
      q.axes.x *= sx
      q.axes.y *= sy
      // Match place() in Studio.msl, including the extended shadow/AA quad.
      let halfSpan = q.finish.w * 0.5
      if abs(q.center.x) > 1.01 + (abs(q.center.z) + abs(q.axes.x)) * halfSpan
        || abs(q.center.y) > 1.01 + (abs(q.center.w) + abs(q.axes.y)) * halfSpan
      {
        continue
      }
      guard let texture = item.texture else { return nil }
      result.append((q, texture))
    }
    return ScreenBatch(items: result)
  }
}

extension Spread {
  // Ignore legacy poster settings outside Minimal without rewriting saved documents.
  func renderingProject(_ project: Project) -> Project {
    guard !project.decor.digits.isEmpty,
      project.style != .minimal || cards.count < project.digitMinimum
    else { return project }
    var copy = project
    copy.decor.digits = ""
    return copy
  }
}

extension MetalStudio {
  package func prepareScreen(
    _ project: Project, _ scene: Spread, _ sources: [UUID: Source], _ view: Viewport, width: Int,
    frames: [UUID: CIImage]
  ) throws -> ScreenBatch {
    if frames.isEmpty,
      let hit = screenBatch?.project(view, bounds: scene.bounds, width: width, maxMagnification: 1.85)
        ?? overviewBatch?.project(view, bounds: scene.bounds, width: width, maxMagnification: 2.25),
      !hit.items.isEmpty
    {
      return hit
    }
    let p = scene.renderingProject(project)
    let editing =
      view.editingMap && view.interacting && view.revision != nil && frames.isEmpty
      && playback.isEmpty
    if editing,
      let reuse = try labelBatch?.update(
        p, scene: scene, camera: view, width: width, renderer: self)
    {
      return reuse
    }
    labelBatch = nil
    screenBatch = nil
    // A small overscan keeps outward pinches and pans reusable too. Preserve
    // pixels per canvas unit, then project back to the exact drawable.
    var camera = view
    let overscan = view.revision != nil && frames.isEmpty
      && (view.interacting || view.rect.width < scene.size.width * 0.6)
    if overscan {
      camera.rect = view.rect.insetBy(dx: -view.rect.width * 0.12, dy: -view.rect.height * 0.12)
    }
    let pixels = Int((Double(width) * camera.rect.width / view.rect.width).rounded())
    // quads builds all plates before drawable acquisition. Avoid a duplicate
    // walk and a second cache lookup for every visible frame and pin.
    pool.beginFrame()
    let batch = try ScreenBatch(items: quads(p, scene, sources, camera, pixels, false, frames))
    if view.revision != nil, frames.isEmpty {
      let cache = ViewportBatch(batch, camera, pixels: pixels)
      if !batch.items.contains(where: { $0.1 === pool.placeholder }) {
        screenBatch = cache
        if pool.outstanding == 0 && camera.rect.contains(scene.bounds) { overviewBatch = cache }
      }
      if overscan {
        var exact = view
        exact.interacting = true
        guard let result = cache.project(exact, bounds: scene.bounds, width: width) else {
          return try ScreenBatch(items: quads(p, scene, sources, view, width, false, frames))
        }
        if editing && pool.outstanding == 0 {
          labelBatch = MapLabelBatch(
            p, scene: scene, view: view, width: width, work: result, texture: printCache.map?.3)
        }
        return result
      }
    }
    return batch
  }
}

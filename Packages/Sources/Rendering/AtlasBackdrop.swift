import Core
import CoreGraphics
import Foundation

/// Renderer-local preview layers. The map substrate, route and labels renew
/// independently. Export always redraws at the requested resolution.
final class AtlasBackdrop {
  private struct Geography: Equatable {
    let layer, theme: Int
    let style: MapLook
    let roads, names, english: Bool
    let panel: CGRect
    let cx, cy, s, k, panX, panY: Double
  }
  private var source: MapDirectoryInput?
  private var hidden: Set<String>?
  private var sites = [MapVisit]()
  private var key: Geography?
  private var image: CGImage?
  // One isolated preview plate, at most 8 MiB. Nothing from the surrounding
  // canvas is present in this bitmap. Export never calls this path.
  private struct Plate {
    let key: Project
    let transform: CGAffineTransform
    let width, height, stride: Int
    let pixels: Data
  }
  private var plate: Plate?
  private(set) var plateHits = 0

  private func plateKey(_ p: Project) -> Project {
    var key = p
    key.atlas.cartography.labelSize = 1
    return key
  }

  func restoreBase(_ p: Project, on c: CGContext) -> Bool {
    guard let plate, c.width == plate.width, c.height == plate.height,
      c.bytesPerRow == plate.stride, c.ctm == plate.transform, plate.key == plateKey(p),
      let destination = c.data
    else {
      self.plate = nil
      return false
    }
    // Both contexts are private sRGB RGBA8 bitmaps with identical stride. A
    // direct copy avoids a second compositing pass and any shared COW storage.
    c.flush()
    plate.pixels.copyBytes(
      to: destination.assumingMemoryBound(to: UInt8.self), count: plate.pixels.count)
    plateHits += 1
    return true
  }

  func storeBase(_ p: Project, on c: CGContext) {
    let count = c.bytesPerRow * c.height
    guard c.bitsPerPixel == 32, count <= 8 * 1024 * 1024, let pixels = c.data else { return }
    c.flush()
    plate = Plate(
      key: plateKey(p), transform: c.ctm, width: c.width, height: c.height,
      stride: c.bytesPerRow, pixels: Data(bytes: pixels, count: count))
  }

  private var marked: (Atlas, CGRect, CGImage, Press.Marks)?
  private(set) var routeDraws = 0
  private(set) var draws = 0

  func visits(_ p: Project) -> [MapVisit] {
    let input = MapDirectoryInput(p)
    if input != source || hidden != p.atlas.cartography.hiddenCities {
      marked = nil
      source = input
      hidden = p.atlas.cartography.hiddenCities
      sites = MapVisit.resolve(p)
    }
    return sites
  }

  func paint(
    on press: Press, projection g: MapProjection, atlas a: Atlas,
    palette: AtlasPalette, unit: Double
  ) {
    let d = a.cartography
    let current = Geography(
      layer: a.base, theme: a.theme, style: d.look, roads: d.roads ?? true,
      names: d.localNames, english: d.english, panel: g.panel, cx: g.cx, cy: g.cy,
      s: g.s, k: g.k, panX: g.panX, panY: g.panY)
    let rect = g.panel.integral
    let width = Int(rect.width)
    let height = Int(rect.height)
    if current != key || image == nil {
      marked = nil
      guard width > 0, height > 0, width * height <= 8_388_608,
        let layer = PlateBitmap.make(width, height)
      else {
        press.geography(g, a, palette, unit)
        return
      }
      layer.translateBy(x: -rect.minX, y: rect.maxY)
      layer.scaleBy(x: 1, y: -1)
      Press(c: layer).geography(g, a, palette, unit)
      image = PlateBitmap.snapshot(layer)
      key = current
      draws += 1
    }
    guard let image else {
      press.geography(g, a, palette, unit)
      return
    }
    composite(image, rect, on: press)
  }

  func route(
    on press: Press, projection g: MapProjection, atlas a: Atlas, palette: AtlasPalette,
    unit: Double, rect: CGRect
  ) -> Press.Marks {
    var route = a
    route.labels = false
    route.cartography.labelSize = 1
    route.cartography.labelLimit = 0
    route.cartography.allLabels = false
    route.cartography.font = ""
    route.cartography.bilingual = nil
    let bounds = rect.integral
    if let (previous, box, overlay, marks) = marked, previous == route, box == bounds {
      composite(overlay, bounds, on: press)
      return marks
    }
    guard bounds.width * bounds.height <= 4_194_304, !bounds.isEmpty,
      let canvas = PlateBitmap.make(Int(bounds.width), Int(bounds.height))
    else { return press.atlasMarks(g, a, palette, unit, rect) }
    canvas.translateBy(x: -bounds.minX, y: bounds.maxY)
    canvas.scaleBy(x: 1, y: -1)
    let marks = Press(c: canvas).atlasMarks(g, a, palette, unit, rect)
    guard let overlay = PlateBitmap.snapshot(canvas) else {
      return press.atlasMarks(g, a, palette, unit, rect)
    }
    marked = (route, bounds, overlay, marks)
    routeDraws += 1
    composite(overlay, bounds, on: press)
    return marks
  }

  private func composite(_ image: CGImage, _ rect: CGRect, on press: Press) {
    press.c.saveGState()
    press.c.translateBy(x: rect.minX, y: rect.maxY)
    press.c.scaleBy(x: 1, y: -1)
    press.c.draw(image, in: CGRect(origin: .zero, size: rect.size))
    press.c.restoreGState()
  }
}

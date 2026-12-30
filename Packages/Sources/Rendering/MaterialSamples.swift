import Composition
import Core
import CoreImage
import Foundation

package enum SampleDesign: Hashable, Sendable {
  case paper(Frame, Bool, Bool)
  case pin(Pin, Bool, Bool)
  case map(MapLook)
  case surface(Surface)
  case film(FilmLook)
  case light(Int)
  case border(Surround)
}

/// Each editor owns a transient sample set. Shared samples have only a synthetic subject.
package actor MaterialSamples {
  package static let shared = MaterialSamples()
  private var samples = [SampleDesign: CGImage]()
  private var staticSamples = [SampleDesign: CGImage]()
  package init() {}
  private var sourceID: UUID?
  private var studio: MetalStudio?
  private let subject: CIImage = {
    let ctx = CGContext(
      data: nil, width: 640, height: 480, bitsPerComponent: 8, bytesPerRow: 0,
      space: CGColorSpace(name: CGColorSpace.sRGB)!,
      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let sky = CGGradient(
      colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
      colors: [color(0xdccab0), color(0x7594a7)] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(sky, start: .zero, end: CGPoint(x: 0, y: 480), options: [])
    ctx.setFillColor(color(0xffedbf))
    ctx.fillEllipse(in: CGRect(x: 393, y: 260, width: 92, height: 92))
    for (i, hex) in [0x7a9295, 0x48696e, 0x28454e].enumerated() {
      ctx.move(to: .zero)
      for j in 0...45 {
        let x = Double(j) * 15
        let offset = Double(i)
        let y =
          222 - offset * 61 + cos(0.012 * x + offset * 1.6) * 53 + sin(0.041 * x) * 12 + cos(
            0.19 * x) * 7
        ctx.addLine(to: CGPoint(x: x, y: y))
      }
      ctx.addLine(to: CGPoint(x: 640, y: 0))
      ctx.setFillColor(color(hex))
      ctx.fillPath()
    }
    return CIImage(cgImage: ctx.makeImage()!)
  }()
  package func image(_ frame: Frame, _ pin: Pin, detail: Bool, minimal: Bool = false) throws
    -> CGImage?
  {
    try preview(detail ? .pin(pin, minimal, false) : .paper(frame, minimal, false))
  }
  package func preview(_ design: SampleDesign, photo: CGImage? = nil, id: UUID? = nil) throws
    -> CGImage?
  {
    try Task.checkCancellation()
    if case .surface(let surface) = design {
      if let hit = staticSamples[design] { return hit }
      guard let tile = WallSurfaceTiles.renderTile(surface: surface, tint: surface.color, strength: 0.85) else {
        return nil
      }
      // Crisp 216×162 macro swatch showing ~1.2 tile repeats cleanly with zero Metal cold-start stall
      let sw = 216, sh = 162
      guard let ctx = CGContext(
        data: nil, width: sw, height: sh, bitsPerComponent: 8, bytesPerRow: sw * 4,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
      else { return nil }
      ctx.interpolationQuality = .high
      // Draw a 340×255 crop of the 512×512 seamless tile so wool/washi/cotton/linen fibers stay tactile & clear
      if let crop = tile.cropping(to: CGRect(x: 64, y: 64, width: 340, height: 255)) {
        ctx.draw(crop, in: CGRect(x: 0, y: 0, width: sw, height: sh))
      } else {
        ctx.draw(tile, in: CGRect(x: 0, y: 0, width: sw, height: sh))
      }
      if let cg = ctx.makeImage() {
        staticSamples[design] = cg
        return cg
      }
      return nil
    }
    let isStatic: Bool = switch design {
    case .map, .border: true
    default: false
    }
    if isStatic, let hit = staticSamples[design] { return hit }
    if !isStatic {
      if id != sourceID {
        samples.removeAll(keepingCapacity: true)
        sourceID = id
      }
      if let hit = samples[design] { return hit }
    }
    if studio == nil { studio = try MetalStudio() }
    guard let studio else { return nil }
    var asset = Asset()
    asset.id = UUID(uuid: (0, 0, 0, 0, 0, 0, 64, 0, 128, 0, 0, 0, 0, 0, 0, 1))
    asset.width = 640
    asset.height = 480
    asset.camera = "YOHAKU"
    asset.exposure = "F2 · 35 mm"
    var p = Project()
    p.wallLayoutVersion = 4
    p.stock.seal = false
    p.stock.placement = .center
    p.decor.depth = false
    p.edge = 640
    p.assets = [asset]
    p.jitter = 0
    p.variance = 0
    p.gap = 0
    p.margin = 0.06
    p.decor.surface = .gallery
    p.craft.tint[.gallery] = 0xbcbcbc
    p.decor.pin = .none
    var scene = Spread(p)
    var rect = scene.bounds
    let box = CGRect(x: 44, y: 40, width: 552, height: 400)
    scene.cards[0].box = box
    scene.cards[0].rotation = 0
    var width = 216
    switch design {
    case .film(let look):
      p.style = .minimal
      p.finish.preset = look.index
      p.decor.shape = 0
      scene.cards[0].frame = .plain
      scene.cards[0].box = rect.insetBy(dx: -2, dy: -2)
      width = 160
    case .light(let index):
      p.decor.surface = .linen
      p.decor.atmosphere = index
      p.decor.strength = 0.94
      scene.cards[0].box = box.insetBy(dx: 75, dy: 65)
      scene.cards[0].rotation = 0.1
    case .border(let surround):
      p.craft.surround = surround
      p.craft.rim = 0.08
      rect = CGRect(x: 0, y: 0, width: 250, height: 188)
      scene.cards[0].box = box.insetBy(dx: 12, dy: 12)
    case .paper(let frame, let flat, let depth):
      p.finish.minimal = flat
      p.decor.depth = depth
      scene.cards[0].frame = frame
      let foot = [Frame.instant, .memo, .art, .film].contains(frame)
      let right = frame == .post || frame == .film
      scene.cards[0].rotation = foot ? 0 : -0.046
      rect = CGRect(x: right ? 348 : 18, y: foot ? 262 : 19, width: 276, height: 207)
    case .pin(let pin, let flat, let depth):
      p.finish.minimal = flat
      p.decor.depth = depth
      scene.cards[0].pin = pin
      scene.cards[0].tapeVariant = 0
      scene.cards[0].box.origin.y = 130
      var cx = 320.0
      var cy = 146.0
      if pin == .corner {
        cx = 95
        cy = 178
      }
      if pin == .wire { cx = box.minX + box.width * (scene.cards[0].raised(p.seed) ? 0.84 : 0.16) }
      if pin == .fold {
        scene.cards[0].box = CGRect(x: 40, y: 30, width: 440, height: 400)
        cx = 466
        cy = 316
      }
      let w: Double = pin == .fold || pin == .washi || pin == .tape ? 270 : pin == .nail ? 113 : 182
      rect = CGRect(x: cx - w * 0.5, y: cy - w * 0.375, width: w, height: w * 0.75)
    case .surface:
      return nil
    case .map(let look):
      width = 326
      scene.cards = []
      scene.mapBox = rect.insetBy(dx: 10, dy: 12)
      p.atlas.shown = true
      p.atlas.base = 1
      p.atlas.cartography.look = look
      p.atlas.cartography.pins = false
      p.atlas.title = "旅行拾光"
      p.atlas.labels = false
      p.atlas.cartography.places = [
        (116.4, 39.9), (117.2, 39.08), (120.17, 30.27), (121.47, 31.23), (118.8, 32.06),
      ].map { x, y in
        var place = Place()
        place.lon = x
        place.lat = y
        place.name = ""
        return place
      }
    }
    try Task.checkCancellation()
    let texture = try studio.draw(
      p, spread: scene, sources: [:], view: Viewport(rect, hdr: false), width: width,
      height: width * 3 / 4, frames: [asset.id: photo.map { CIImage(cgImage: $0) } ?? subject])
    let image = studio.read(texture)
    let cg = studio.context.createCGImage(image, from: image.extent)
    if isStatic {
      staticSamples[design] = cg
    } else {
      samples[design] = cg
    }
    return cg
  }
}

import Core
import Foundation

package struct PaperGeometry {
  let side, foot: Double
  package init(_ frame: Frame, scale: Double) {
    let base: (Double, Double)
    switch frame {
    case .plain: base = (0, 0)
    case .gloss: base = (0.036, 0.036)
    case .clean: base = (0.058, 0.068)
    case .arch: base = (0.064, 0.072)
    case .instant: base = (0.055, 0.215)
    case .art: base = (0.044, 0.195)
    case .memo: base = (0.028, 0.152)
    case .mat: base = (0.065, 0.075)
    case .deckle: base = (0.048, 0.048)
    case .lace: base = (0.056, 0.056)
    case .black: base = (0.066, 0.082)
    case .press: base = (0.072, 0.095)
    case .kraft: base = (0.058, 0.088)
    case .film: base = (0.052, 0.145)
    case .post: base = (0.062, 0.062)
    case .stamp: base = (0.072, 0.072)
    case .wood: base = (0.055, 0.055)
    case .metal: base = (0.03, 0.03)
    }
    let factor = min(2.2, max(frame == .post ? 0.72 : 0.3, scale))
    side = base.0 * factor
    foot = base.1 * factor
  }
  func outerRatio(_ ratio: Double) -> Double {
    let s = min(1, ratio)
    return (ratio + 2 * side * s) / (1 + (side + foot) * s)
  }
  package func aperture(_ size: CGSize) -> CGRect {
    let s = min(size.width / (1 + 2 * side), size.height / (1 + side + foot))
    return CGRect(
      x: s * side, y: s * side, width: size.width - 2 * s * side,
      height: size.height - (side + foot) * s)
  }
}
extension Spread {
  package func longEdge(forShort target: Int) -> Int {
    let lengths = cards.map { min($0.box.width, $0.box.height) }.sorted()
    let unit = 4000 / size.width
    let median = lengths.isEmpty ? 280 : max(12, lengths[lengths.count / 2] * unit)
    return Int(
      min(
        100000, max(2400, (max(size.width, size.height) * unit * Double(target) / median).rounded())
      ))
  }
}

extension Spread {
  package var longEdge: Double { max(size.width, size.height) }
  mutating func resolveShortEdge(_ target: Int) {
    let factor = Double(longEdge(forShort: target)) / longEdge
    let transform = CGAffineTransform(scaleX: factor, y: factor)
    for i in cards.indices { cards[i].box = cards[i].box.applying(transform) }
    // Every decoration lives in the same coordinate system as the photo apertures.
    for i in filmStrips.indices {
      filmStrips[i].rect = filmStrips[i].rect.applying(transform)
      filmStrips[i].leadWidth *= factor
      filmStrips[i].tailWidth *= factor
      for j in filmStrips[i].frames.indices {
        filmStrips[i].frames[j].rect = filmStrips[i].frames[j].rect.applying(transform)
      }
    }
    for i in zineSpreads.indices { zineSpreads[i].rect = zineSpreads[i].rect.applying(transform) }
    for i in zineHeroes.indices { zineHeroes[i].rect = zineHeroes[i].rect.applying(transform) }
    for i in zineChapters.indices { zineChapters[i].rect = zineChapters[i].rect.applying(transform) }
    for i in calendarCells.indices {
      calendarCells[i].rect = calendarCells[i].rect.applying(transform)
      calendarCells[i].headerHeight *= factor
    }
    galleryHeader = galleryHeader?.applying(transform)
    galleryWainscot = galleryWainscot?.applying(transform)
    mapBox = mapBox?.applying(transform)
    posterArea = posterArea?.applying(transform)
    ropes = ropes.map { $0.applying(transform) }
    size = CGSize(width: (size.width * factor).rounded(), height: (size.height * factor).rounded())
  }
  /// Reserved panels participate in layout. A floating map shares its bounds
  /// across hit testing, editing and both render paths.
  package func mapRect(_ p: Project) -> CGRect? {
    guard p.atlas.shown else { return nil }
    if let mapBox { return mapBox }
    guard !p.printedWall else { return nil }
    let a = p.atlas
    let w = size.width * a.size
    let h = w / max(0.3, min(4, p.stock.ratio))
    return CGRect(x: size.width * a.x - w / 2, y: size.height * a.y - h / 2, width: w, height: h)
  }
  package func containsMap(_ point: CGPoint, _ p: Project) -> Bool {
    mapRect(p)?.containsRotated(point, p.atlas.angle) == true
  }
}
extension CGRect {
  package func containsRotated(_ p: CGPoint, _ degrees: Double) -> Bool {
    let r = degrees * .pi / 180
    let x = p.x - midX
    let y = p.y - midY
    return abs(x * cos(r) + y * sin(r)) <= width / 2 && abs(y * cos(r) - x * sin(r)) <= height / 2
  }
}
extension Card {
  package func cropDelta(_ delta: CGSize, _ p: Project) -> CGPoint {
    let aperture = PaperGeometry(frame, scale: p.decor.frameSize).aperture(box.size)
    let fit =
      max(aperture.width / Double(asset.width), aperture.height / Double(asset.height)) * edit.zoom
    let dx = delta.width * cos(rotation) + delta.height * sin(rotation)
    let dy = delta.height * cos(rotation) - delta.width * sin(rotation)
    func pan(_ move: Double, _ overflow: Double) -> Double {
      overflow > 0.001 ? 2 * move / overflow : 0
    }
    return CGPoint(
      x: pan(dx, Double(asset.width) * fit - aperture.width),
      y: pan(dy, Double(asset.height) * fit - aperture.height))
  }
}
extension Project {
  package mutating func exchange(_ a: UUID, _ b: UUID) {
    guard printedWall, edits[a]?.locked != true, edits[b]?.locked != true else { return }
    var ids = WallOrder.ordered(self).map(\.id)
    guard let i = ids.firstIndex(of: a), let j = ids.firstIndex(of: b) else { return }
    ids.swapAt(i, j)
    let visible = Set(ids)
    var index = ids.makeIterator()
    let retained = Set(assets.map(\.id))
    let slots = stock.slots.filter { retained.contains($0) }.map { id in
      visible.contains(id) ? index.next() ?? id : id
    }
    stock.slots = slots + Array(index)
  }
}

/// Gallery mat and moulding insets are measured against the outer short edge.
package struct GalleryGeometry {
  private let inset: Double

  package init(_ project: Project) {
    let mat = max(0.4, min(2, project.decor.frameSize))
    let rail = max(0.4, min(1.4, project.finish.railWidth ?? 1))
    let moulding = min(0.068, 0.044 * rail, 0.062 * mat)
    inset = max(moulding * 1.45, min(0.24, 0.108 * mat))
  }

  package func aperture(_ box: CGRect) -> CGRect {
    let pad = min(box.width, box.height) * inset
    return box.insetBy(dx: pad, dy: pad)
  }

  func outerRatio(_ source: Double) -> Double {
    let pad = 2 * inset * min(1, source) / (1 - 2 * inset)
    return (source + pad) / (1 + pad)
  }
}

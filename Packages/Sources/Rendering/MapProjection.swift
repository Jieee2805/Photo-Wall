import Core
import Foundation

/// One coordinate convention for printed sites, the viewport and inverse picking.
package struct MapProjection: Sendable {
  let sites: [MapVisit]
  let count: Int
  let panel: CGRect
  let reference, cx, cy, k, s, width, height, panX, panY: Double
  package init(_ p: Project, _ size: CGSize) {
    self.init(p, size, visits: nil)
  }
  init(_ p: Project, _ size: CGSize, visits: [MapVisit]?) {
    let a = p.atlas
    let d = a.cartography
    let all = visits ?? MapVisit.resolve(p)
    let filtered = d.focus.map { key in all.filter { $0.key == key } } ?? []
    let points = filtered.isEmpty ? all : filtered
    count = points.reduce(0) { $0 + $1.count }
    sites = MapVisit.group(points, byCity: d.group)
    width = size.width
    height = size.height
    let unit = min(size.width / 1.32, size.height)
    let bleed = min(size.width, size.height) * p.stock.overlap
    let instant = d.look == .instant
    let pad =
      unit
      * (instant
        ? 0.044
        : d.look == .classic
          ? 0.034 : d.look == .editorial ? 0.030 : d.look == .fold ? 0.036 : 0.038)
    let top =
      instant
      ? max(pad, bleed + pad * 0.6)
      : d.showTitle ? bleed + unit * (d.look == .editorial ? 0.138 : 0.132) : pad
    let foot = instant && d.showTitle ? max(unit * 0.165, bleed + unit * 0.145) : pad
    panel = CGRect(
      x: pad - width / 2, y: top - height / 2, width: width - pad * 2, height: height - top - foot)
    // The largest empty arc is outside the map. This also handles trips crossing ±180°.
    let xs = points.map { $0.lon }.sorted()
    let ys = points.map { $0.lat }
    var start = xs.first ?? -180
    var gap = xs.isEmpty ? 0 : start + 360 - (xs.last ?? start)
    for (a, b) in zip(xs, xs.dropFirst()) where b - a > gap {
      start = b
      gap = b - a
    }
    reference = start + (360 - gap) * 0.5
    cx = reference
    let north = ys.max() ?? 90
    let south = ys.min() ?? -90
    cy = (north + south) / 2
    k = max(0.15, cos(cy * .pi / 180))
    let sx = (panel.width - 1.75 * bleed) * 0.74 / max(0.055, (360 - gap) * k)
    let sy = (panel.height - bleed) * 0.65 / max(0.055, north - south)
    s = min(sx, sy) * a.zoom
    panX = a.panX * width
    panY = a.panY * height + panel.midY
  }
  func unwrap(_ x: Double) -> Double { x + 360 * ((reference - x) / 360).rounded() }
  func point(_ x: Double, _ y: Double) -> CGPoint {
    CGPoint(x: (x - cx) * s * k + panX, y: (cy - y) * s + panY)
  }
  package func pick(_ point: CGPoint, _ box: CGRect, _ angle: Double) -> Place? {
    let dx = point.x - box.midX
    let dy = point.y - box.midY
    let t = angle * .pi / 180
    let x = dx * cos(t) + dy * sin(t)
    let y = dy * cos(t) - dx * sin(t)
    guard panel.contains(CGPoint(x: x, y: y)) else { return nil }
    var place = Place()
    place.lon = (cx + (x - panX) / (s * k)).remainder(dividingBy: 360)
    place.lat = cy - (y - panY) / s
    guard abs(place.lat) <= 90 else { return nil }
    place.name = LocalNames.closest(place.lon, place.lat) ?? "新地点"
    return place
  }
}

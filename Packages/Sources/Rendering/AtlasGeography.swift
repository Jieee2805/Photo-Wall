import Core
import CoreGraphics
import Foundation

/// Decode only features intersecting the current map, in geographic coordinates.
/// The immutable index is shared across map samples and all editor windows.
private struct Feature: Sendable {
  let kind: Int
  let west, south, east, north, units: Double
  let name, latin: String
  let line: String
  static let world = load(false)
  static let regions = load(true)
  private static func load(_ admin: Bool) -> [Feature] {
    let rows: [[Any]] =
      admin
      ? (AtlasResources.regionsJSON ?? []) + AtlasResources.worldRegions()
      : (AtlasResources.earthJSON?["layers"] as? [[Any]] ?? [])
    let i = admin ? 0 : 1
    return rows.compactMap { a in
      guard a.count > i + 4, let w = a[i] as? Double, let s = a[i + 1] as? Double,
        let e = a[i + 2] as? Double,
        let n = a[i + 3] as? Double, let line = a.last as? String
      else { return nil }
      return Feature(
        kind: admin ? 5 : a[0] as? Int ?? 0, west: w, south: s, east: e, north: n,
        units: admin ? (a[6] as? Double ?? 100000) : 1000,
        name: admin ? (a[4] as? String ?? "") : "",
        latin: admin ? (a[5] as? String ?? "") : "",
        line: line)
    }
  }
  func append(_ g: MapProjection, to path: CGMutablePath) -> Bool {
    let shift = 360 * ((g.cx - (west + east) / 2) / 360).rounded()
    let a = g.point(west + shift, north)
    let b = g.point(east + shift, south)
    guard b.x >= g.panel.minX, a.x <= g.panel.maxX, b.y >= g.panel.minY, a.y <= g.panel.maxY else {
      return false
    }
    let tolerance = max(0.64, g.panel.width * 0.00065)
    guard max(b.x - a.x, b.y - a.y) > tolerance else { return false }
    var last: CGPoint?
    var count = 0
    decodeLine(line, units) { x, y in
      let q = g.point(x + shift, y)
      if let previous = last {
        guard abs(q.x - previous.x) + abs(q.y - previous.y) > tolerance else { return }
        path.addLine(to: q)
      } else {
        path.move(to: q)
      }
      last = q
      count += 1
    }
    if kind == 0 || kind == 1 || kind == 3 || kind == 5 { path.closeSubpath() }
    return count >= 2
  }
}

extension Press {
  func geography(_ g: MapProjection, _ a: Atlas, _ palette: AtlasPalette, _ unit: Double) {
    let look = a.cartography.look
    let ink = palette.ink
    let outline = a.base == 4
    let minimal = a.base == 2
    let paths = (0...4).map { _ in CGMutablePath() }
    let detailed = g.panel.height / g.s < 4 && a.base == 1 && a.cartography.roads != false
    for f in Feature.world where f.kind < 3 || detailed {
      if a.base == 0 && f.kind >= 2 { continue }
      _ = f.append(g, to: paths[f.kind])
    }
    func strokePath(_ index: Int, _ col: Int, _ alpha: Double, _ width: Double) {
      c.addPath(paths[index])
      c.setStrokeColor(color(col, alpha))
      c.setLineWidth(max(0.5, unit * width))
      c.strokePath()
    }

    c.setLineJoin(.round)
    c.setLineCap(.round)

    // === 1. Style-Specific Coastal Bathymetry / Elevation / Offset Plate Shadow ===
    if !outline {
      switch look {
      case .fold:
        // 3-layer coastal bathymetry shallow-water ripples
        strokePath(0, palette.isDark ? 0x82becd : 0xfffdf6, palette.isDark ? 0.10 : 0.30, 0.0145)
        strokePath(0, palette.isDark ? 0xa0d2dc : ink, palette.isDark ? 0.12 : 0.075, 0.0072)
        strokePath(0, palette.isDark ? 0x0e1820 : ink, palette.isDark ? 0.42 : 0.14, 0.0032)
      case .editorial:
        // Authentic Risograph offset screen-print plate shadow!
        c.saveGState()
        c.translateBy(x: max(1.2, unit * 0.0042), y: max(1.4, unit * 0.0048))
        c.addPath(paths[0])
        c.setFillColor(color(ink, palette.isDark ? 0.30 : 0.16))
        c.fillPath()
        c.restoreGState()
      case .clean, .instant:
        // 2-step soft coastal elevation & shallow-water feather
        strokePath(0, palette.isDark ? 0x5c9ac2 : 0xffffff, palette.isDark ? 0.10 : 0.46, 0.0115)
        strokePath(0, palette.isDark ? 0x000000 : 0x223e4e, palette.isDark ? 0.34 : 0.11, 0.0046)
      case .radar:
        // Luminous cyan radar shoreline bloom
        strokePath(0, 0x62c2e6, 0.14, 0.009)
      case .classic:
        break
      }
    }

    // === 2. Landmasses & Lakes ===
    if !outline || look == .radar {
      c.addPath(paths[0])
      c.setFillColor(color(palette.land))
      c.fillPath()
      c.addPath(paths[1])
      c.setFillColor(color(palette.sea))
      c.fillPath()
    }

    // Coastline & lake strokes
    if !minimal {
      let coastCol = look == .radar ? 0x7ad0ee : ink
      let coastAlpha =
        look == .radar
        ? 0.40
        : look == .editorial
          ? 0.72
          : look == .classic
            ? (outline ? 0.55 : 0.14)
            : look == .clean
              ? (palette.isDark ? 0.24 : 0.16)
              : (outline ? 0.62 : 0.28)
      let coastWidth =
        look == .editorial || outline ? 0.0020 : look == .clean ? 0.0012 : 0.0015
      strokePath(0, coastCol, coastAlpha, coastWidth)
      strokePath(1, ink, look == .classic ? 0.14 : 0.22, 0.0012)
    }

    // Rivers
    if a.base != 0 && !minimal {
      let riverCol = look == .radar ? 0x5ca8ca : outline ? ink : palette.sea
      let riverAlpha = look == .radar ? 0.24 : outline ? 0.26 : 0.92
      let riverW = g.panel.height / g.s < 1 ? 0.0048 : 0.0020
      strokePath(2, riverCol, riverAlpha, riverW)
    }

    // Urban blocks & regional roads
    if detailed {
      c.addPath(paths[3])
      c.setFillColor(color(ink, 0.055))
      c.fillPath()
      strokePath(4, ink, 0.18, 0.0014)
    }

    // === 3. Administrative Regions (`a.base == 0`) with soft tint fills & dashed boundaries ===
    if a.base == 0 && g.panel.height / g.s < 40 {
      let detail = min(1.0, (3 * g.s) / max(1, g.panel.height))
      let tintBank: [(Int, Double)] =
        palette.isDark
        ? [(0xffd69a, 0.06), (0x82c4cc, 0.07), (0xbad6ae, 0.06), (0xdab0a4, 0.06)]
        : [(palette.accent, 0.07), (palette.sea, 0.14), (ink, 0.04), (0xd4bc8e, 0.12)]
      let allRegions = CGMutablePath()
      for f in Feature.regions {
        let p = CGMutablePath()
        if f.append(g, to: p) {
          let idx = Int(f.name.utf16.first ?? 0) % tintBank.count
          c.addPath(p)
          c.setFillColor(color(tintBank[idx].0, tintBank[idx].1))
          c.fillPath()
          allRegions.addPath(p)
        }
      }
      c.saveGState()
      c.addPath(allRegions)
      c.setStrokeColor(color(ink, 0.14 + 0.24 * detail))
      c.setLineWidth(max(0.45, unit * (0.00065 + 0.00085 * detail)))
      c.setLineDash(phase: 0, lengths: [max(2.0, unit * 0.005), max(1.5, unit * 0.003)])
      c.strokePath()
      c.restoreGState()
    }

    // === 4. City Detail Tiles & Relief ===
    if a.base == 3 || (a.cartography.roads != false && a.base == 1 && g.panel.height / g.s < 2.6) {
      c.saveGState()
      c.setAlpha(0.74)
      detailTiles(
        a.base == 3, g.panel, g.s, g.cx, g.point, ink, names: a.cartography.localNames,
        english: a.cartography.english)
      c.restoreGState()
    }
  }
}

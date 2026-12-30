import Core
import CoreGraphics
import Foundation

struct AtlasPalette {
  let paper, sea, land, ink, accent: Int
  let isDark: Bool

  private static func shift(_ hex: Int, _ dr: Int, _ dg: Int, _ db: Int) -> Int {
    let r = max(0, min(255, ((hex >> 16) & 255) + dr))
    let g = max(0, min(255, ((hex >> 8) & 255) + dg))
    let b = max(0, min(255, (hex & 255) + db))
    return (r << 16) | (g << 8) | b
  }

  init(_ a: Atlas) {
    let d = a.cartography
    let bases = [
      [0xfcfaf3, 0xbdd5d1, 0xe6e7d6, 0x284845, 0xbc4d33],  // jade
      [0xfaf9f6, 0xced6db, 0xf3f2ed, 0x263540, 0x315979],  // ink
      [0xfcf3e0, 0xdbccb1, 0xf5ebd4, 0x644735, 0xa43b26],  // sand
      [0x192c39, 0x203848, 0x475f68, 0xfff5d8, 0xffb76a],  // night
    ]
    let themeIdx = max(0, min(3, a.theme))
    var v = bases[themeIdx]
    var dark = themeIdx == 3

    switch d.look {
    case .radar:
      dark = true
      v =
        themeIdx == 2
        ? [0x15120f, 0x100e0c, 0x26201a, 0xf6ece0, 0xf2a950]
        : themeIdx == 1
          ? [0x11161c, 0x0d1217, 0x1e2731, 0xe8f0f6, 0x7ac8f5]
          : [0x0e161f, 0x0b121a, 0x1b2938, 0xe6f1fa, 0xf5b856]
    case .clean:
      v =
        [
          [0xffffff, 0xdce9ee, 0xf7f8f5, 0x1e2528, 0xd4573b],
          [0xffffff, 0xe4e9ee, 0xf8f9fa, 0x1c232b, 0x2b6cb0],
          [0xfdfcfa, 0xe6e1d8, 0xf7f4ee, 0x23201d, 0xc45b3f],
          [0x191d23, 0x141b24, 0x252c36, 0xf2f5f8, 0x5eb5f7],
        ][themeIdx]
      dark = themeIdx == 3
    case .instant:
      dark = false
      if themeIdx == 3 {
        v = [0xfcfbf7, 0x1f3443, 0x3b525d, 0x2b2825, v[4]]
      } else {
        v = [0xfcfbf7, Self.shift(v[1], 10, 10, 8), Self.shift(v[2], 8, 8, 6), 0x34302c, v[4]]
      }
    case .editorial:
      v =
        [
          [0xfaf6ec, 0xc4dbd3, 0xfcf9f0, 0x1e3a36, 0xd44e32],
          [0xf7f6f1, 0xd4dce2, 0xfcfbf8, 0x1c2630, 0x2a5b84],
          [0xfaf3e4, 0xe9d6b6, 0xfdf9f0, 0x2e241c, 0xc4472b],
          [0x1b222a, 0x1f2a35, 0x334652, 0xf6f1e4, 0xf28a5b],
        ][themeIdx]
      dark = themeIdx == 3
    case .classic, .fold:
      break
    }
    paper = v[0]
    sea = v[1]
    land = v[2]
    ink = v[3]
    accent = v[4]
    isDark = dark
  }

  static func shiftColor(_ hex: Int, _ dr: Int, _ dg: Int, _ db: Int, _ alpha: Double = 1) -> CGColor
  {
    color(shift(hex, dr, dg, db), alpha)
  }
}

private func formatDegree(_ val: Double, _ pos: String, _ neg: String) -> String {
  let absVal = abs(val)
  let deg =
    absVal >= 10 || abs(absVal - absVal.rounded()) < 0.05
    ? "\(Int(absVal.rounded()))°" : String(format: "%.1f°", absVal)
  return "\(deg)\(val >= 0 ? pos : neg)"
}

private func gridStepFor(_ pixelsPerDeg: Double, _ unit: Double) -> Double {
  let steps = [0.01, 0.025, 0.05, 0.1, 0.25, 0.5, 1, 2, 5, 10, 15, 30, 60, 90]
  return steps.first { $0 * pixelsPerDeg > unit * 0.20 } ?? 90
}

extension Press {
  /// 1:1 port of Demo's `renderPhysicalAtlas` across all 6 map styles (`classic`, `fold`,
  /// `clean`, `radar`, `editorial`, `instant`), 4 themes, 5 basemaps, neatlines, fold creases,
  /// macro 3D pins, style-specific compasses/scale bars, and collision-free bilingual labels.
  func map(_ p: Project, _ size: CGSize, withShadow: Bool = false, cache: AtlasBackdrop? = nil) {
    let a = p.atlas
    let d = a.cartography
    let look = d.look
    let w = size.width * a.size
    let h = w / p.stock.ratio
    let g = MapProjection(p, CGSize(width: w, height: h), visits: cache?.visits(p))
    let unit = min(w / 1.32, h)
    let palette = AtlasPalette(a)
    let box = CGRect(x: -w / 2, y: -h / 2, width: w, height: h)
    let isOak = d.frame && d.borderStyle == 3
    let outerR =
      isOak
      ? 0
      : unit * (look == .clean ? 0.036 : look == .radar ? 0.032 : look == .instant ? 0.010 : 0)
    let sheet = CGPath(roundedRect: box, cornerWidth: outerR, cornerHeight: outerR, transform: nil)
    let cs = CGColorSpace(name: CGColorSpace.sRGB)!

    // Inner map viewport geometry (vintageFold reserves space for alternating degree neatline!)
    let hasNeatline = look == .fold && d.frame
    let neatW = hasNeatline ? max(2.2, unit * 0.0068) : 0
    let innerRect = g.panel.insetBy(dx: neatW, dy: neatW)
    let innerR =
      look == .clean ? unit * 0.022 : look == .radar ? unit * 0.018 : look == .instant
        ? unit * 0.008 : 0
    let innerPath = CGPath(
      roundedRect: innerRect, cornerWidth: innerR, cornerHeight: innerR, transform: nil)

    c.saveGState()
    defer { c.restoreGState() }
    c.translateBy(x: size.width * a.x, y: size.height * a.y)
    c.rotate(by: a.angle * .pi / 180)

    let restored = withShadow && cache?.restoreBase(p, on: c) == true
    if restored {
      c.addPath(sheet)
      c.clip()
    } else {
      if withShadow {
        mapShadow(sheet, box, unit, look, isOak, palette)
        // Finish translucent shadow draws before narrowing the clip to the paper.
        c.flush()
      }

      c.addPath(sheet)
      c.clip()

      // === 1. Style-Specific Card Substrate ===
      c.setFillColor(color(palette.paper))
      c.fill(box)

      if look == .radar {
        if let bg = CGGradient(
          colorsSpace: cs,
          colors: [
            AtlasPalette.shiftColor(palette.paper, 6, 8, 10),
            color(palette.paper),
            AtlasPalette.shiftColor(palette.paper, -5, -6, -8),
          ] as CFArray, locations: [0, 0.5, 1])
        {
          c.drawLinearGradient(
            bg, start: CGPoint(x: box.minX, y: box.minY), end: CGPoint(x: box.maxX, y: box.maxY),
            options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        }
      } else if look == .instant {
        if let sheen = CGGradient(
          colorsSpace: cs,
          colors: [
            color(0xffffff, 0.28), color(0xffffff, 0.04), color(0xffffff, 0.16), color(0x786854, 0.08),
          ] as CFArray, locations: [0, 0.42, 0.55, 1])
        {
          c.drawLinearGradient(
            sheen, start: CGPoint(x: box.minX, y: box.minY),
            end: CGPoint(x: box.minX + w * 0.9, y: box.minY + h * 0.85),
            options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        }
        let footH = max(8.0, box.maxY - g.panel.maxY)
        let podTop = box.maxY - footH * 0.30
        if let pod = CGGradient(
          colorsSpace: cs,
          colors: [color(0x786854, 0), color(0xfffefa, 0.24), color(0x5c4e3e, 0.11)] as CFArray,
          locations: [0, 0.55, 1])
        {
          c.drawLinearGradient(
            pod, start: CGPoint(x: 0, y: podTop), end: CGPoint(x: 0, y: box.maxY),
            options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        }
      } else if look == .fold || look == .editorial {
        if let sheetGrad = CGGradient(
          colorsSpace: cs,
          colors: [
            palette.isDark ? color(0xfffaee, 0.04) : color(0xfffef9, 0.34),
            color(0xffffff, 0),
            palette.isDark ? color(0x000000, 0.18) : color(0x685842, 0.075),
          ] as CFArray, locations: [0, 0.52, 1])
        {
          c.drawLinearGradient(
            sheetGrad, start: CGPoint(x: box.minX, y: box.minY),
            end: CGPoint(x: box.minX + w * 0.85, y: box.maxY),
            options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        }
        // Fine archival cotton paper fibers
        var rng = DemoRNG(0xa71a_5261)
        let fibers = min(220, max(80, Int((unit * 0.22).rounded())))
        c.saveGState()
        c.setLineCap(.round)
        for i in 0..<fibers {
          let fx = box.minX + rng.next() * w
          let fy = box.minY + rng.next() * h
          let fl = unit * (0.008 + rng.next() * 0.022)
          let fa = rng.next() * .pi * 2
          c.setStrokeColor(
            palette.isDark
              ? (i % 2 == 1 ? color(0xfffaec, 0.025) : color(0x000000, 0.12))
              : (i % 3 == 0 ? color(0xfffefa, 0.36) : color(0x746048, 0.062)))
          c.setLineWidth(max(0.35, unit * 0.0008))
          c.move(to: CGPoint(x: fx, y: fy))
          c.addLine(to: CGPoint(x: fx + cos(fa) * fl, y: fy + sin(fa) * fl))
          c.strokePath()
        }
        c.restoreGState()
      }

      // Polaroid 4-slope recessed emulsion pocket bezel outside map window
      if look == .instant {
        let step = max(1.0, unit * 0.006)
        let outer = innerRect.insetBy(dx: -step, dy: -step)
        func bevel(_ pts: [CGPoint], _ hex: Int, _ alpha: Double) {
          c.setFillColor(color(hex, alpha))
          c.beginPath()
          c.move(to: pts[0])
          for pt in pts.dropFirst() { c.addLine(to: pt) }
          c.closePath()
          c.fillPath()
        }
        bevel(
          [
            CGPoint(x: outer.minX, y: outer.minY), CGPoint(x: outer.maxX, y: outer.minY),
            CGPoint(x: innerRect.maxX, y: innerRect.minY),
            CGPoint(x: innerRect.minX, y: innerRect.minY),
          ], 0x362c22, 0.16)
        bevel(
          [
            CGPoint(x: outer.minX, y: outer.minY), CGPoint(x: innerRect.minX, y: innerRect.minY),
            CGPoint(x: innerRect.minX, y: innerRect.maxY), CGPoint(x: outer.minX, y: outer.maxY),
          ], 0x362c22, 0.12)
        bevel(
          [
            CGPoint(x: outer.minX, y: outer.maxY), CGPoint(x: outer.maxX, y: outer.maxY),
            CGPoint(x: innerRect.maxX, y: innerRect.maxY),
            CGPoint(x: innerRect.minX, y: innerRect.maxY),
          ], 0xffffff, 0.82)
        bevel(
          [
            CGPoint(x: outer.maxX, y: outer.minY), CGPoint(x: innerRect.maxX, y: innerRect.minY),
            CGPoint(x: innerRect.maxX, y: innerRect.maxY), CGPoint(x: outer.maxX, y: outer.maxY),
          ], 0xfffefa, 0.62)
      }
    }

    // === 2. Map Viewport Content (Ocean, Land, Graticule, Routes, Pins, Labels, Legend) ===
    var lonTicks: [(x: Double, label: String)] = []
    var latTicks: [(y: Double, label: String)] = []
    let dxDeg = gridStepFor(g.s * g.k, unit)
    let dyDeg = gridStepFor(g.s, unit)
    let lonMin = g.cx - (innerRect.width * 0.5 + g.panX - innerRect.midX) / max(1e-6, g.s * g.k)
    var lonVal = ceil(lonMin / dxDeg) * dxDeg
    var guardIter = 0
    while guardIter < 120 {
      guardIter += 1
      let gx = g.point(lonVal, g.cy).x
      if gx >= innerRect.maxX { break }
      if gx > innerRect.minX + 2 {
        var wrapped = lonVal.remainder(dividingBy: 360)
        if wrapped > 180 { wrapped -= 360 }
        if wrapped < -180 { wrapped += 360 }
        lonTicks.append((gx, formatDegree(wrapped, "E", "W")))
      }
      lonVal += dxDeg
    }
    let latMin = g.cy - (innerRect.maxY - g.panY) / max(1e-6, g.s)
    var latVal = ceil(latMin / dyDeg) * dyDeg
    guardIter = 0
    while guardIter < 120 {
      guardIter += 1
      let gy = g.point(g.cx, latVal).y
      if gy <= innerRect.minY { break }
      if gy < innerRect.maxY - 2 && abs(latVal) <= 89.9 {
        latTicks.append((gy, formatDegree(latVal, "N", "S")))
      }
      latVal += dyDeg
    }

    c.saveGState()
    c.addPath(innerPath)
    c.clip()

    if !restored {
      // Ocean background per style
      paintOcean(innerRect, a, palette, unit, cs)
      // Continents, coasts, lakes, rivers, admin regions, city tiles
      if let cache {
        cache.paint(on:self, projection:g, atlas:a, palette:palette, unit:unit)
      } else {
        geography(g, a, palette, unit)
      }

      // Graticule lines (classic/fold/clean/editorial/instant) or telemetry '+' crosshairs ONLY (flightRadar)
      if d.grid {
        if look == .radar {
          let arm = max(2.5, unit * 0.0085)
          c.setStrokeColor(color(0x78ceee, 0.26))
          c.setLineWidth(max(0.5, unit * 0.0012))
          for lt in lonTicks {
            for la in latTicks {
              c.move(to: CGPoint(x: lt.x - arm, y: la.y))
              c.addLine(to: CGPoint(x: lt.x + arm, y: la.y))
              c.move(to: CGPoint(x: lt.x, y: la.y - arm))
              c.addLine(to: CGPoint(x: lt.x, y: la.y + arm))
            }
          }
          c.strokePath()
        } else {
          c.setStrokeColor(color(palette.ink, palette.isDark ? 0.11 : 0.095))
          c.setLineWidth(max(0.4, unit * 0.0009))
          for lt in lonTicks {
            c.move(to: CGPoint(x: lt.x, y: innerRect.minY))
            c.addLine(to: CGPoint(x: lt.x, y: innerRect.maxY))
          }
          for la in latTicks {
            c.move(to: CGPoint(x: innerRect.minX, y: la.y))
            c.addLine(to: CGPoint(x: innerRect.maxX, y: la.y))
          }
          c.strokePath()
        }
      }

      // Subtle ambient vignette inside vintageFold / polaroidCard map window
      if (look == .fold || look == .instant) && a.base != 4 {
        if let vig = CGGradient(
          colorsSpace: cs,
          colors: [color(0x000000, 0), palette.isDark ? color(0x060c12, 0.28) : color(0x403426, 0.07)]
            as CFArray, locations: [0, 1])
        {
          let center = CGPoint(x: innerRect.midX, y: innerRect.midY)
          c.drawRadialGradient(
            vig, startCenter: center, startRadius: min(innerRect.width, innerRect.height) * 0.34,
            endCenter: center, endRadius: hypot(innerRect.width, innerRect.height) * 0.56,
            options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        }
      }
      if withShadow { cache?.storeBase(p, on:c) }
    }

    // Routes, 3D pins/markers, non-overlapping labels, compass & scale bar
    atlasRoute(g, a, palette, unit, innerRect, cache:cache)
    atlasLegend(g, a, palette, unit, innerRect)

    // Style-specific viewport finishing accents
    if look == .radar {
      // Avionics HUD corner viewfinder brackets
      let br = max(6.0, unit * 0.024)
      let ins = max(4.0, unit * 0.016)
      c.setStrokeColor(color(0x80d6f4, 0.42))
      c.setLineWidth(max(0.75, unit * 0.0018))
      let x0 = innerRect.minX + ins, y0 = innerRect.minY + ins
      let x1 = innerRect.maxX - ins, y1 = innerRect.maxY - ins
      c.move(to: CGPoint(x: x0, y: y0 + br)); c.addLine(to: CGPoint(x: x0, y: y0)); c.addLine(to: CGPoint(x: x0 + br, y: y0))
      c.move(to: CGPoint(x: x1 - br, y: y0)); c.addLine(to: CGPoint(x: x1, y: y0)); c.addLine(to: CGPoint(x: x1, y: y0 + br))
      c.move(to: CGPoint(x: x0, y: y1 - br)); c.addLine(to: CGPoint(x: x0, y: y1)); c.addLine(to: CGPoint(x: x0 + br, y: y1))
      c.move(to: CGPoint(x: x1 - br, y: y1)); c.addLine(to: CGPoint(x: x1, y: y1)); c.addLine(to: CGPoint(x: x1, y: y1 - br))
      c.strokePath()
    } else if look == .instant {
      // Glossy instant-film diagonal emulsion sheen + top-left recessed lip shadow
      if let em = CGGradient(
        colorsSpace: cs,
        colors: [
          color(0xffffff, 0.14), color(0xffffff, 0.03), color(0xffffff, 0.10), color(0xffffff, 0),
          color(0x181410, 0.05),
        ] as CFArray, locations: [0, 0.28, 0.46, 0.62, 1])
      {
        c.drawLinearGradient(
          em, start: CGPoint(x: innerRect.minX, y: innerRect.minY),
          end: CGPoint(x: innerRect.minX + innerRect.width * 0.85, y: innerRect.maxY),
          options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
      }
      c.setStrokeColor(color(0x16120e, 0.18))
      c.setLineWidth(max(1.2, unit * 0.0042))
      c.move(to: CGPoint(x: innerRect.minX, y: innerRect.maxY))
      c.addLine(to: CGPoint(x: innerRect.minX, y: innerRect.minY))
      c.addLine(to: CGPoint(x: innerRect.maxX, y: innerRect.minY))
      c.strokePath()
    }

    // Inner viewport hairline edge (skip on classic to preserve original crisp bleed unless d.frame is true with classic border)
    if d.frame && look != .fold {
      c.addPath(innerPath)
      let strokeCol: CGColor
      switch look {
      case .radar: strokeCol = color(0x7ad0ee, 0.22)
      case .clean: strokeCol = palette.isDark ? color(0xffffff, 0.10) : color(0x000000, 0.08)
      case .editorial: strokeCol = color(palette.ink, 0.85)
      case .instant: strokeCol = color(0x221c16, 0.24)
      case .classic: strokeCol = color(palette.ink, 0.22)
      case .fold: strokeCol = color(palette.ink, 0.16)
      }
      c.setStrokeColor(strokeCol)
      c.setLineWidth(max(0.7, unit * (look == .editorial ? 0.0024 : 0.0016)))
      c.strokePath()
    }
    c.restoreGState()  // end inner map clip

    // === 3. VintageFold Alternating Degree Neatline Frame & Coordinate Ticks ===
    if hasNeatline {
      c.saveGState()
      let neatBand = CGMutablePath()
      neatBand.addRect(g.panel)
      neatBand.addRect(innerRect)
      c.setFillColor(color(palette.paper))
      c.addPath(neatBand)
      c.fillPath(using: .evenOdd)

      func drawNeatBars(
        _ ticks: [Double], _ start: Double, _ end: Double, _ horiz: Bool, _ fixed: Double
      ) {
        let stops = [start] + ticks.filter { $0 > start + 1 && $0 < end - 1 } + [end]
        c.setFillColor(color(palette.ink, palette.isDark ? 0.52 : 0.68))
        for i in 0..<(stops.count - 1) where i % 2 == 0 {
          if horiz {
            c.fill(CGRect(x: stops[i], y: fixed, width: stops[i + 1] - stops[i], height: neatW))
          } else {
            c.fill(CGRect(x: fixed, y: stops[i], width: neatW, height: stops[i + 1] - stops[i]))
          }
        }
      }
      let lonXs = lonTicks.map(\.x).sorted()
      let latYs = latTicks.map(\.y).sorted()
      drawNeatBars(lonXs, innerRect.minX, innerRect.maxX, true, g.panel.minY)
      drawNeatBars(lonXs, innerRect.minX, innerRect.maxX, true, g.panel.maxY - neatW)
      drawNeatBars(latYs, innerRect.minY, innerRect.maxY, false, g.panel.minX)
      drawNeatBars(latYs, innerRect.minY, innerRect.maxY, false, g.panel.maxX - neatW)

      c.setStrokeColor(color(palette.ink, 0.72))
      c.setLineWidth(max(0.75, unit * 0.0018))
      c.stroke(g.panel)
      c.setLineWidth(max(0.55, unit * 0.0012))
      c.stroke(innerRect)

      // Degree labels along top & left neatline margins
      let coordH = max(7.0, unit * 0.021)
      let padLeft = g.panel.minX - box.minX
      for lt in lonTicks where lt.x > innerRect.minX + unit * 0.06 && lt.x < innerRect.maxX - unit * 0.06 {
        text(
          lt.label,
          CGRect(
            x: lt.x - unit * 0.045, y: g.panel.minY - coordH - unit * 0.002, width: unit * 0.09,
            height: coordH), palette.ink, "Menlo", 0.72, alpha: 0.56)
      }
      if padLeft > (isOak ? unit * 0.019 : 0) + coordH * 0.75 {
        for lt in latTicks where lt.y > innerRect.minY + unit * 0.05 && lt.y < innerRect.maxY - unit * 0.05 {
          c.saveGState()
          c.translateBy(x: g.panel.minX - coordH * 0.56, y: lt.y)
          c.rotate(by: -.pi * 0.5)
          text(
            lt.label,
            CGRect(x: -unit * 0.045, y: -coordH * 0.5, width: unit * 0.09, height: coordH),
            palette.ink, "Menlo", 0.72, alpha: 0.56)
          c.restoreGState()
        }
      }
      c.restoreGState()
    }

    // === 4. Style-Specific Header / Polaroid Bottom Chin ===
    if d.showTitle { atlasHeading(g, a, palette, unit, box) }

    // === 5. Subtle Single-Cross Paper Fold Crease (ONLY on vintageFold — NEVER 3 vertical stripes!) ===
    if look == .fold && !isOak {
      let foldW = max(4.0, unit * 0.022)
      let creaseColors: [CGColor] = [
        color(0x000000, 0),
        palette.isDark ? color(0x000000, 0.12) : color(0x362a1c, 0.042),
        palette.isDark ? color(0xfffaec, 0.06) : color(0xfffef8, 0.16),
        color(0x000000, 0),
      ]
      if let crease = CGGradient(
        colorsSpace: cs, colors: creaseColors as CFArray, locations: [0, 0.45, 0.52, 1])
      {
        c.saveGState()
        c.clip(to: CGRect(x: -foldW, y: box.minY, width: foldW * 2, height: h))
        c.drawLinearGradient(
          crease, start: CGPoint(x: -foldW, y: 0), end: CGPoint(x: foldW, y: 0), options: [])
        c.restoreGState()
        c.saveGState()
        c.clip(to: CGRect(x: box.minX, y: -foldW, width: w, height: foldW * 2))
        c.drawLinearGradient(
          crease, start: CGPoint(x: 0, y: -foldW), end: CGPoint(x: 0, y: foldW), options: [])
        c.restoreGState()
      }
    }

    // === 6. Optional Outer Sheet Border (Keyline / Double / Oak) & Card Bezel Rim ===
    let bStyle = d.frame ? d.borderStyle ?? 1 : 0
    if bStyle == 3 {
      let rail = max(5.0, unit * 0.019)
      c.saveGState()
      c.translateBy(x: box.minX, y: box.minY)
      drawMapOakMoulding(w, h, rail, cs)
      c.restoreGState()
    } else if bStyle == 1 || bStyle == 2 {
      let offsets = bStyle == 2 ? [unit * 0.008, unit * 0.015] : [unit * 0.010]
      for (i, off) in offsets.enumerated() {
        let rRect = box.insetBy(dx: off, dy: off)
        let cr = max(0, outerR - off)
        c.setStrokeColor(color(palette.ink, i == 0 ? 0.52 : 0.28))
        c.setLineWidth(max(0.6, unit * (i == 0 ? 0.0016 : 0.0010)))
        c.addPath(CGPath(roundedRect: rRect, cornerWidth: cr, cornerHeight: cr, transform: nil))
        c.strokePath()
      }
    }

    if bStyle != 3 {
      c.saveGState()
      if look == .radar {
        c.setStrokeColor(color(0x9cd8f6, 0.24))
        c.setLineWidth(max(0.8, unit * 0.0024))
        c.addPath(sheet)
        c.strokePath()
        if let topSpec = CGGradient(
          colorsSpace: cs,
          colors: [color(0xffffff, 0), color(0xdcf4ff, 0.28), color(0xffffff, 0)] as CFArray,
          locations: [0, 0.5, 1])
        {
          c.saveGState()
          c.clip(to: CGRect(x: box.minX + outerR, y: box.minY, width: w - outerR * 2, height: max(1.2, unit * 0.0024)))
          c.drawLinearGradient(
            topSpec, start: CGPoint(x: box.minX + w * 0.08, y: box.minY),
            end: CGPoint(x: box.minX + w * 0.92, y: box.minY), options: [])
          c.restoreGState()
        }
      } else if look == .clean {
        c.setStrokeColor(palette.isDark ? color(0xffffff, 0.12) : color(0x000000, 0.09))
        c.setLineWidth(max(0.7, unit * 0.0020))
        c.addPath(sheet)
        c.strokePath()
      } else {
        c.setStrokeColor(palette.isDark ? color(0xfffaec, 0.16) : color(0xfffefa, 0.74))
        c.setLineWidth(max(0.5, unit * 0.0018))
        c.move(to: CGPoint(x: box.minX + 0.5, y: box.maxY))
        c.addLine(to: CGPoint(x: box.minX + 0.5, y: box.minY + 0.5))
        c.addLine(to: CGPoint(x: box.maxX, y: box.minY + 0.5))
        c.strokePath()
        c.setStrokeColor(color(palette.ink, 0.12))
        c.setLineWidth(max(0.4, unit * 0.0014))
        c.addPath(sheet)
        c.strokePath()
      }
      c.restoreGState()
    }

    // === 7. Conditional Subtle Data-Source Colophon (NEVER forced onto every clean/polaroid/classic street map!) ===
    if look != .instant && look != .clean {
      let source = [
        a.base == 0 ? "geoBoundaries · Natural Earth" : "",
        a.base == 3 ? "Terrain Relief" : "",
      ].filter { !$0.isEmpty }.joined(separator: "  ·  ")
      if !source.isEmpty {
        let padBottom = max(4.0, box.maxY - g.panel.maxY)
        text(
          source,
          CGRect(
            x: g.panel.minX, y: g.panel.maxY + padBottom * 0.18, width: g.panel.width,
            height: max(6.0, min(padBottom * 0.65, unit * 0.022))), palette.ink, "Menlo", 0.68,
          alpha: 0.48)
      }
    }
  }

  private func paintOcean(
    _ rect: CGRect, _ a: Atlas, _ palette: AtlasPalette, _ unit: Double, _ cs: CGColorSpace
  ) {
    let look = a.cartography.look
    if a.base == 4 && look != .radar {
      c.setFillColor(color(palette.paper))
      c.fill(rect)
      return
    }
    switch look {
    case .classic:
      c.setFillColor(color(palette.sea))
      c.fill(rect)
    case .radar:
      if let g = CGGradient(
        colorsSpace: cs,
        colors: [color(0x132433), color(0x0d1722), color(0x080e15)] as CFArray,
        locations: [0, 0.58, 1])
      {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        c.drawRadialGradient(
          g, startCenter: center, startRadius: unit * 0.04, endCenter: center,
          endRadius: hypot(rect.width, rect.height) * 0.58,
          options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
      } else {
        c.setFillColor(color(palette.sea))
        c.fill(rect)
      }
      // Concentric radar range rings
      c.setStrokeColor(color(0x74ccea, 0.068))
      c.setLineWidth(max(0.5, unit * 0.0011))
      let m = min(rect.width, rect.height)
      for frac in [0.22, 0.42, 0.64] {
        let r = m * frac
        c.strokeEllipse(in: CGRect(x: rect.midX - r, y: rect.midY - r, width: r * 2, height: r * 2))
      }
    case .editorial:
      c.setFillColor(color(palette.sea))
      c.fill(rect)
      // Crisp Risograph staggered halftone dot screen (batched into one path)
      let pitch = max(4.5, unit * 0.0115)
      let r = max(0.55, pitch * 0.145)
      let dots = CGMutablePath()
      var row = 0
      var gy = rect.minY + pitch * 0.5
      while gy < rect.maxY {
        let ox = Double(row % 2) * pitch * 0.5
        var gx = rect.minX + ox
        while gx < rect.maxX {
          dots.addEllipse(in: CGRect(x: gx - r, y: gy - r, width: r * 2, height: r * 2))
          gx += pitch
        }
        gy += pitch
        row += 1
      }
      c.setFillColor(color(palette.ink, palette.isDark ? 0.10 : 0.075))
      c.addPath(dots)
      c.fillPath()
    case .clean, .instant:
      if let g = CGGradient(
        colorsSpace: cs,
        colors: [
          AtlasPalette.shiftColor(palette.sea, 5, 5, 4),
          AtlasPalette.shiftColor(palette.sea, -5, -4, -3),
        ] as CFArray, locations: [0, 1])
      {
        c.drawLinearGradient(
          g, start: CGPoint(x: rect.minX, y: rect.minY),
          end: CGPoint(x: rect.maxX, y: rect.maxY),
          options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
      } else {
        c.setFillColor(color(palette.sea))
        c.fill(rect)
      }
    case .fold:
      if let g = CGGradient(
        colorsSpace: cs,
        colors: [
          AtlasPalette.shiftColor(
            palette.sea, palette.isDark ? 8 : 10, palette.isDark ? 10 : 9, palette.isDark ? 12 : 6),
          color(palette.sea),
          AtlasPalette.shiftColor(
            palette.sea, palette.isDark ? -8 : -14, palette.isDark ? -7 : -12,
            palette.isDark ? -6 : -10),
        ] as CFArray, locations: [0, 0.68, 1])
      {
        c.drawRadialGradient(
          g, startCenter: CGPoint(x: rect.minX + rect.width * 0.48, y: rect.minY + rect.height * 0.45),
          startRadius: min(rect.width, rect.height) * 0.12,
          endCenter: CGPoint(x: rect.midX, y: rect.midY),
          endRadius: hypot(rect.width, rect.height) * 0.62,
          options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
      }
      // Subtle copperplate horizontal ocean micro-etching
      let step = max(3.2, unit * 0.0052)
      c.setStrokeColor(palette.isDark ? color(0xfff8e6, 0.025) : color(palette.ink, 0.028))
      c.setLineWidth(max(0.4, unit * 0.0007))
      var hy = rect.minY + step
      while hy < rect.maxY {
        c.move(to: CGPoint(x: rect.minX, y: hy))
        c.addLine(to: CGPoint(x: rect.maxX, y: hy))
        hy += step
      }
      c.strokePath()
    }
  }

  private func drawMapOakMoulding(_ w: Double, _ h: Double, _ b: Double, _ cs: CGColorSpace) {
    let stops: [(CGFloat, Int)] = [
      (0.00, 0x6f4e30), (0.05, 0xb68e62), (0.14, 0xe2c39a), (0.28, 0xc8a072),
      (0.52, 0xbd9262), (0.72, 0xa77b4c), (0.84, 0xceaa7d), (0.92, 0x876039), (1.00, 0x51361e),
    ]
    guard
      let grad = CGGradient(
        colorsSpace: cs, colors: stops.map { color($0.1) } as CFArray, locations: stops.map(\.0))
    else { return }
    let lightAngle = 132.0 * .pi / 180.0
    c.saveGState()
    for i in 0..<4 {
      let len = i % 2 == 1 ? h : w
      let inc = sin(lightAngle - Double(i) * .pi * 0.5)
      c.saveGState()
      let trap = CGMutablePath()
      trap.move(to: .zero)
      trap.addLine(to: CGPoint(x: len, y: 0))
      trap.addLine(to: CGPoint(x: len - b, y: b))
      trap.addLine(to: CGPoint(x: b, y: b))
      trap.closeSubpath()
      c.addPath(trap)
      c.clip()
      c.drawLinearGradient(
        grad, start: .zero, end: CGPoint(x: 0, y: b),
        options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
      if inc < -0.05 {
        c.setFillColor(color(0x140c06, -inc * 0.16))
        c.fill(CGRect(x: 0, y: 0, width: len, height: b))
      }
      c.restoreGState()
      c.translateBy(x: len, y: 0)
      c.rotate(by: .pi * 0.5)
    }
    c.restoreGState()
    c.setStrokeColor(color(0x301d0e, 0.56))
    c.setLineWidth(max(0.7, b * 0.04))
    for (p0, p1) in [
      (CGPoint(x: 0, y: 0), CGPoint(x: b, y: b)),
      (CGPoint(x: w, y: 0), CGPoint(x: w - b, y: b)),
      (CGPoint(x: 0, y: h), CGPoint(x: b, y: h - b)),
      (CGPoint(x: w, y: h), CGPoint(x: w - b, y: h - b)),
    ] {
      c.move(to: p0); c.addLine(to: p1)
    }
    c.strokePath()
  }

  private func atlasHeading(
    _ g: MapProjection, _ a: Atlas, _ palette: AtlasPalette, _ unit: Double, _ box: CGRect
  ) {
    let d = a.cartography
    let v = g.panel
    let ink = palette.ink
    let topH = v.minY - box.minY
    let footH = box.maxY - v.maxY
    let y = d.look == .instant ? v.maxY + footH * 0.52 : box.minY + topH * 0.52
    let name = a.title.isEmpty ? (d.english ? "MY JOURNEY" : PrintDefaults.journey) : a.title
    let count = String(format: "%03d", g.count)
    let mode = ["ROUTE", "POINTS", "DENSITY", "PLACES", "VOYAGE"][max(0, min(4, a.mode))]
    let defaultSerif = "HiraMinProN-W3"
    let userFont = d.font == "PingFangSC-Medium" ? nil : d.font

    switch d.look {
    case .classic:
      let font = userFont ?? defaultSerif
      text(
        name, CGRect(x: v.minX, y: y - unit * 0.044, width: v.width * 0.38, height: unit * 0.088),
        ink, font, 0.72, alignment: 0, alpha: 0.94)
      c.setStrokeColor(color(palette.accent))
      c.setLineWidth(max(0.8, unit * 0.003))
      c.move(to: CGPoint(x: box.minX + box.width * 0.415, y: y))
      c.addLine(to: CGPoint(x: box.minX + box.width * 0.58, y: y))
      c.strokePath()
      text(
        "\(mode)   /   \(count)",
        CGRect(
          x: v.midX + v.width * 0.12, y: y - unit * 0.030, width: v.width * 0.38,
          height: unit * 0.060), ink, "HelveticaNeue", 0.64, alignment: 0, alpha: 0.88)

    case .fold:
      let font = userFont ?? defaultSerif
      text(
        name,
        CGRect(
          x: v.minX + unit * 0.008, y: y - unit * 0.044, width: v.width * 0.42, height: unit * 0.088
        ), ink, font, 0.72, alignment: -1, alpha: 0.94)
      let lineStart = v.minX + v.width * 0.44
      let lineEnd = v.minX + v.width * 0.62
      let midX = (lineStart + lineEnd) * 0.5
      c.setStrokeColor(color(palette.accent, 0.72))
      c.setLineWidth(max(0.75, unit * 0.0022))
      c.move(to: CGPoint(x: lineStart, y: y))
      c.addLine(to: CGPoint(x: midX - unit * 0.012, y: y))
      c.move(to: CGPoint(x: midX + unit * 0.012, y: y))
      c.addLine(to: CGPoint(x: lineEnd, y: y))
      c.strokePath()
      // Central diamond emblem
      let dm = max(2.2, unit * 0.0065)
      c.setFillColor(color(palette.accent))
      c.beginPath()
      c.move(to: CGPoint(x: midX, y: y - dm))
      c.addLine(to: CGPoint(x: midX + dm, y: y))
      c.addLine(to: CGPoint(x: midX, y: y + dm))
      c.addLine(to: CGPoint(x: midX - dm, y: y))
      c.closePath()
      c.fillPath()
      text(
        "\(mode)  ·  \(count)",
        CGRect(
          x: v.maxX - v.width * 0.36 - unit * 0.008, y: y - unit * 0.028, width: v.width * 0.36,
          height: unit * 0.056), ink, "Menlo", 0.62, alignment: 1, alpha: 0.84)

    case .clean:
      let font = userFont ?? "PingFangSC-Semibold"
      text(
        name,
        CGRect(
          x: v.minX + unit * 0.008, y: y - unit * 0.040, width: v.width * 0.54, height: unit * 0.080
        ), ink, font, 0.70, alignment: -1, alpha: 0.94)
      let pillW = unit * 0.245
      let pillH = unit * 0.056
      let pill = CGRect(x: v.maxX - pillW - unit * 0.004, y: y - pillH * 0.5, width: pillW, height: pillH)
      c.setFillColor(color(palette.accent, palette.isDark ? 0.22 : 0.11))
      c.addPath(CGPath(roundedRect: pill, cornerWidth: pillH * 0.5, cornerHeight: pillH * 0.5, transform: nil))
      c.fillPath()
      let dotR = max(2.0, unit * 0.007)
      c.setFillColor(color(palette.accent))
      c.fillEllipse(
        in: CGRect(x: pill.minX + unit * 0.024 - dotR, y: y - dotR, width: dotR * 2, height: dotR * 2))
      text(
        "\(mode) · \(count)",
        CGRect(
          x: pill.minX + unit * 0.044, y: pill.minY + pillH * 0.14, width: pillW - unit * 0.064,
          height: pillH * 0.72), palette.accent, "PingFangSC-Semibold", 0.68, alignment: 1)

    case .radar:
      let font = userFont ?? "PingFangSC-Semibold"
      let dotR = max(2.4, unit * 0.0085)
      c.saveGState()
      c.setShadow(offset: .zero, blur: dotR * 2.5, color: color(palette.accent, 0.85))
      c.setFillColor(color(palette.accent))
      c.fillEllipse(
        in: CGRect(x: v.minX + dotR * 0.4, y: y - dotR, width: dotR * 2, height: dotR * 2))
      c.restoreGState()
      text(
        name,
        CGRect(
          x: v.minX + dotR * 4.0, y: y - unit * 0.036, width: v.width * 0.46, height: unit * 0.072),
        0xf0f7fc, font, 0.70, alignment: -1)
      text(
        "FLIGHT LOG  ·  \(count) WPT",
        CGRect(
          x: v.maxX - v.width * 0.46 - unit * 0.006, y: y - unit * 0.024, width: v.width * 0.46,
          height: unit * 0.048), 0x92d2ee, "Menlo", 0.60, alignment: 1, alpha: 0.84)

    case .editorial:
      let font = userFont ?? "PingFangSC-Semibold"
      let ty = y - unit * 0.006
      text(
        name,
        CGRect(
          x: v.minX + unit * 0.006, y: ty - unit * 0.044, width: v.width * 0.56,
          height: unit * 0.088), ink, font, 0.75, alignment: -1)
      let bw = unit * 0.225
      let bh = unit * 0.052
      let badge = CGRect(x: v.maxX - bw, y: ty - bh * 0.5, width: bw, height: bh)
      c.setFillColor(color(ink))
      c.fill(badge)
      text(
        "\(mode) / \(count)", badge.insetBy(dx: unit * 0.012, dy: bh * 0.14), palette.paper,
        "Menlo-Bold", 0.70)
      // Accent bar + thin continuation rule directly above map
      let barY = v.minY - max(2.5, unit * 0.011)
      let barH = max(2.0, unit * 0.0065)
      c.setFillColor(color(palette.accent))
      c.fill(CGRect(x: v.minX, y: barY, width: v.width * 0.24, height: barH))
      c.setFillColor(color(ink, 0.20))
      c.fill(
        CGRect(
          x: v.minX + v.width * 0.24, y: barY + barH * 0.55, width: v.width * 0.76,
          height: max(0.6, barH * 0.30)))

    case .instant:
      let font = userFont ?? defaultSerif
      text(
        name,
        CGRect(
          x: v.minX + unit * 0.006, y: y - unit * 0.042, width: v.width * 0.52, height: unit * 0.084
        ), 0x2e2a26, font, 0.70, alignment: -1, alpha: 0.90)
      var wrappedLon = g.cx.remainder(dividingBy: 360)
      if wrappedLon > 180 { wrappedLon -= 360 }
      if wrappedLon < -180 { wrappedLon += 360 }
      let coord =
        "\(formatDegree(g.cy, "N", "S"))  \(formatDegree(wrappedLon, "E", "W"))   ·   \(count)"
      text(
        coord,
        CGRect(
          x: v.maxX - v.width * 0.44 - unit * 0.006, y: y - unit * 0.025, width: v.width * 0.44,
          height: unit * 0.050), 0x5c544a, "Menlo", 0.62, alignment: 1, alpha: 0.70)
    }
  }
}

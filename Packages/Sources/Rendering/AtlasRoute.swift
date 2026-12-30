import Core
import CoreGraphics
import Foundation

extension Press {
  func atlasRoute(
    _ g: MapProjection, _ a: Atlas, _ palette: AtlasPalette, _ u: Double, _ innerRect: CGRect,
    cache: AtlasBackdrop? = nil
  ) {
    let marks = cache?.route(on:self,projection:g,atlas:a,palette:palette,unit:u,rect:innerRect)
      ?? atlasMarks(g,a,palette,u,innerRect)
    if a.labels {
      atlasLabels(g,a,palette,u,marks.radius,innerRect,marks.occupied,marks.fibers)
    }
  }

  struct Marks {
    let radius:Double
    let occupied:[CGRect]
    let fibers:[[CGPoint]]
  }
  func atlasMarks(_ g:MapProjection,_ a:Atlas,_ palette:AtlasPalette,_ u:Double,_ innerRect:CGRect) -> Marks {
    let d = a.cartography
    let look = d.look
    let projected = g.sites.map { g.point(g.unwrap($0.lon), $0.lat) }
    let ink = palette.ink
    let accent = d.thread == 0xbc5840 ? palette.accent : d.thread
    let radius = u * (d.pins ? 0.0125 : 0.0076) * max(0.4, min(2.0, d.pointScale ?? 1))
    let visible = innerRect.insetBy(dx: radius * 2, dy: radius * 2)
    let route = projected.filter(visible.contains)

    let size = a.mode == 2 ? u * 0.044 : radius * (d.pins ? 1.85 : 0.94)
    let grouped = d.group && g.sites.contains { !$0.key.isEmpty }
    let markers = MapMarkers.merge(
      projected, g.sites.map(\.count), visible, cell: grouped ? nil : size)
    let points = markers.map(\.point)

    let thread = a.mode == 4
    let cord = max(0.9, u * 0.0024 * d.threadWidth)
    var fibers: [[CGPoint]] = []
    var radarPlanes: [(x: Double, y: Double, ang: Double, len: Double)] = []

    // === 1. Style-Specific Routes & Suspended Waxed Thread ===
    if a.mode == 0 || a.mode == 4 {
      var seen = Set<String>()
      for (q, r) in zip(route, route.dropFirst()) {
        let delta = CGPoint(x: r.x - q.x, y: r.y - q.y)
        let len = hypot(delta.x, delta.y)
        guard len > radius * 1.4 else { continue }
        let key = [q, r].map {
          "\(Int(($0.x / radius).rounded())),\(Int(($0.y / radius).rounded()))"
        }.sorted().joined(separator: "/")
        guard seen.insert(key).inserted else { continue }

        let bend = thread ? min(u * 0.036, len * 0.055) : -min(u * 0.098, len * 0.145)
        let ctrl = CGPoint(x: (q.x + r.x) * 0.5, y: (q.y + r.y) * 0.5 + 2 * bend)

        // Exact 32-segment sampled polyline for label collision avoidance
        var poly: [CGPoint] = []
        poly.reserveCapacity(33)
        for i in 0...32 {
          let t = Double(i) / 32.0
          let omt = 1 - t
          poly.append(
            CGPoint(
              x: omt * omt * q.x + 2 * omt * t * ctrl.x + t * t * r.x,
              y: omt * omt * q.y + 2 * omt * t * ctrl.y + t * t * r.y))
        }
        fibers.append(poly)

        let path = CGMutablePath()
        path.move(to: q)
        path.addQuadCurve(to: r, control: ctrl)

        c.saveGState()
        c.setLineCap(.round)
        func strokeCurve(_ hex: Int, _ scale: Double, _ opacity: Double) {
          c.addPath(path)
          c.setLineWidth(max(0.45, cord * scale))
          c.setStrokeColor(color(hex, opacity))
          c.strokePath()
        }

        if thread {
          // Stacked contact and penumbra strokes remain visible in a reduced map.
          c.saveGState()
          c.translateBy(x: cord * 0.55, y: cord * 1.35)
          strokeCurve(0x37200e, 2.4, 0.09)
          strokeCurve(0x37200e, 1.55, 0.16)
          strokeCurve(0x271809, 0.92, 0.18)
          c.restoreGState()

          c.saveGState()
          c.translateBy(x: 0, y: cord * 0.22)
          let shade =
            (max(0, ((accent >> 16) & 255) - 56) << 16)
            | (max(0, ((accent >> 8) & 255) - 42) << 8)
            | max(0, (accent & 255) - 32)
          strokeCurve(shade, 1.18, 0.92)
          c.restoreGState()

          strokeCurve(accent, 1.0, 1.0)
          threadFibers(q, ctrl, r, len, cord)
          c.saveGState()
          c.translateBy(x: 0, y: -cord * 0.20)
          strokeCurve(0xfff4dc, 0.22, 0.42)
          c.restoreGState()
        } else if look == .radar {
          // 3-pass glowing aerospace flight arc
          strokeCurve(accent, 5.2, 0.14)
          strokeCurve(accent, 2.2, 0.36)
          strokeCurve(0xfff1c7, 0.78, 1.0)
          if len > u * 0.13 {
            let mx = 0.25 * q.x + 0.5 * ctrl.x + 0.25 * r.x
            let my = 0.25 * q.y + 0.5 * ctrl.y + 0.25 * r.y
            radarPlanes.append((mx, my, atan2(delta.y, delta.x), len))
          }
        } else if look == .editorial {
          // Bold Risograph dot-dash journey arc with crisp paper knockout
          strokeCurve(palette.paper, 2.6, 0.90)
          c.setLineDash(phase: 0, lengths: [cord * 0.2, cord * 3.0])
          strokeCurve(accent, 1.25, 1.0)
          c.setLineDash(phase: 0, lengths: [])
        } else if look == .clean {
          // Modern Apple Maps shadowed solid arc + white-haloed directional dart
          c.saveGState()
          c.setShadow(
            offset: CGSize(width: 0, height: -cord * 0.9), blur: cord * 2.5,
            color: color(accent, 0.28))
          strokeCurve(accent, 1.05, 1.0)
          c.restoreGState()
          if len > u * 0.10 {
            let mx = 0.25 * q.x + 0.5 * ctrl.x + 0.25 * r.x
            let my = 0.25 * q.y + 0.5 * ctrl.y + 0.25 * r.y
            let ang = atan2(delta.y, delta.x)
            let cs = max(2.8, cord * 2.35)
            c.saveGState()
            c.translateBy(x: mx, y: my)
            c.rotate(by: ang)
            let dart = CGMutablePath()
            dart.move(to: CGPoint(x: cs * 0.72, y: 0))
            dart.addLine(to: CGPoint(x: -cs * 0.58, y: -cs * 0.58))
            dart.addLine(to: CGPoint(x: -cs * 0.26, y: 0))
            dart.addLine(to: CGPoint(x: -cs * 0.58, y: cs * 0.58))
            dart.closeSubpath()
            c.setLineJoin(.round)
            c.addPath(dart)
            c.setStrokeColor(color(palette.paper, 0.96))
            c.setLineWidth(max(1.4, cord * 1.45))
            c.strokePath()
            c.addPath(dart)
            c.setFillColor(color(accent))
            c.fillPath()
            c.restoreGState()
          }
        } else if look == .classic {
          // Original clean solid curved route line with subtle paper halo
          strokeCurve(palette.paper, 1.7, 0.82)
          strokeCurve(accent, 0.86, 0.86)
        } else {
          // vintageFold / polaroidCard: dashed arc with paper halo + open chevron
          strokeCurve(palette.paper, 2.1, 0.80)
          c.setLineDash(phase: 0, lengths: [cord * 3.4, cord * 2.0])
          strokeCurve(accent, 0.92, 0.88)
          c.setLineDash(phase: 0, lengths: [])
          if len > u * 0.10 {
            let mx = 0.25 * q.x + 0.5 * ctrl.x + 0.25 * r.x
            let my = 0.25 * q.y + 0.5 * ctrl.y + 0.25 * r.y
            let ang = atan2(delta.y, delta.x)
            let cs = max(2.8, cord * 2.35)
            c.saveGState()
            c.translateBy(x: mx, y: my)
            c.rotate(by: ang)
            c.move(to: CGPoint(x: -cs * 0.7, y: -cs * 0.65))
            c.addLine(to: CGPoint(x: cs * 0.55, y: 0))
            c.addLine(to: CGPoint(x: -cs * 0.7, y: cs * 0.65))
            c.setStrokeColor(color(palette.paper, 0.90))
            c.setLineWidth(cord * 1.6)
            c.strokePath()
            c.move(to: CGPoint(x: -cs * 0.7, y: -cs * 0.65))
            c.addLine(to: CGPoint(x: cs * 0.55, y: 0))
            c.addLine(to: CGPoint(x: -cs * 0.7, y: cs * 0.65))
            c.setStrokeColor(color(accent))
            c.setLineWidth(cord * 0.9)
            c.strokePath()
            c.restoreGState()
          }
        }
        c.restoreGState()
      }
    }

    // Crisp vector airplanes on top 3 longest flightRadar arcs
    if look == .radar && !radarPlanes.isEmpty {
      for pl in radarPlanes.sorted(by: { $0.len > $1.len }).prefix(3) {
        drawVectorAirplane(pl.x, pl.y, pl.ang, max(6.5, u * 0.024), 0xfff7dc, accent)
      }
    }

    // === 2. Style-Specific Markers & 1:1 Macro 3D Pins ===
    let cs = CGColorSpace(name: CGColorSpace.sRGB)!
    func circle(_ center: CGPoint, _ r: Double, _ hex: Int, _ opacity: Double = 1) {
      c.setFillColor(color(hex, opacity))
      c.fillEllipse(in: CGRect(x: center.x - r, y: center.y - r, width: 2 * r, height: 2 * r))
    }

    let maxCount = Double(markers.map(\.count).max() ?? 1)
    for (i, q) in points.enumerated() where visible.contains(q) {
      let weight = log1p(Double(markers[i].count)) / log1p(max(1, maxCount))
      let natural = radius * (0.82 + weight * 0.42)
      var r = natural
      if points.count < 450 && d.pins {
        for (j, other) in points.enumerated() where j != i {
          r = max(natural * 0.54, min(r, hypot(q.x - other.x, q.y - other.y) * 0.45))
        }
      }
      if a.mode == 2 {
        let sz = max(
          6.0,
          min(
            radius * (7.5 + weight * 10.5),
            min(
              min(q.x - innerRect.minX, innerRect.maxX - q.x),
              min(q.y - innerRect.minY, innerRect.maxY - q.y))))
        if let grad = CGGradient(
          colorsSpace: cs,
          colors: [
            color(0xfff5b0, min(0.95, 0.36 + 0.55 * weight)),
            color(0xffa33d, 0.28 + 0.52 * weight),
            color(accent, 0.24 + 0.36 * weight),
            color(accent, 0),
          ] as CFArray, locations: [0, 0.32, 0.68, 1])
        {
          c.drawRadialGradient(
            grad, startCenter: q, startRadius: 0, endCenter: q, endRadius: sz, options: [])
        }
      } else if d.pins {
        drawMacroAtlasPin(q.x, q.y, r, marker: d.marker, metalHex: d.metal, thread: thread, accent: accent, cord: cord, cs: cs)
      } else if look == .radar {
        // Luminous radar pulse beacon
        if let pulse = CGGradient(
          colorsSpace: cs,
          colors: [color(accent, 0.65), color(accent, 0.18), color(accent, 0)] as CFArray,
          locations: [0, 0.42, 1])
        {
          c.drawRadialGradient(
            pulse, startCenter: q, startRadius: 0, endCenter: q, endRadius: r * 3.2, options: [])
        }
        c.setStrokeColor(color(accent, 0.55))
        c.setLineWidth(max(0.55, r * 0.16))
        c.strokeEllipse(in: CGRect(x: q.x - r * 1.65, y: q.y - r * 1.65, width: r * 3.3, height: r * 3.3))
        circle(q, r * 0.72, 0xfff9e2)
      } else if look == .editorial {
        // Risograph poster dot with crisp ink ring
        circle(q, r * 1.55, palette.paper)
        c.setStrokeColor(color(ink))
        c.setLineWidth(max(0.75, r * 0.24))
        c.strokeEllipse(in: CGRect(x: q.x - r * 1.55, y: q.y - r * 1.55, width: r * 3.1, height: r * 3.1))
        circle(q, r * 0.98, accent)
      } else if look == .clean {
        // Apple Maps floating dot with white collar & drop shadow
        c.saveGState()
        c.setShadow(
          offset: CGSize(width: 0, height: -r * 0.25), blur: max(2.0, r * 0.9),
          color: color(0x121c28, 0.28))
        circle(q, r * 1.48, 0xffffff)
        c.restoreGState()
        circle(q, r * 0.98, accent)
      } else {
        // classic / vintageFold / polaroidCard concentric cartographic dot
        circle(q, r * 2.15, accent, 0.16)
        circle(q, r * 1.38, palette.paper, 0.96)
        c.setStrokeColor(color(ink, 0.22))
        c.setLineWidth(max(0.45, r * 0.14))
        c.strokeEllipse(in: CGRect(x: q.x - r * 1.38, y: q.y - r * 1.38, width: r * 2.76, height: r * 2.76))
        circle(q, r * 0.96, accent)
        if a.mode != 1 { circle(q, r * 0.36, palette.paper) }
      }
    }

    // === 3. Reserved Regions & Non-Overlapping City Labels ===
    var occupied = points.map {
      CGRect(
        x: $0.x - radius * 2.3, y: $0.y - radius * 2.3, width: radius * 4.6, height: radius * 4.6)
    }
    if d.compass {
      occupied.append(
        CGRect(
          x: innerRect.maxX - u * 0.140, y: innerRect.minY, width: u * 0.140, height: u * 0.185))
    }
    if d.scale {
      occupied.append(
        CGRect(
          x: innerRect.minX, y: innerRect.maxY - u * 0.120, width: innerRect.width * 0.23,
          height: u * 0.120))
    }
    return Marks(radius:radius,occupied:occupied,fibers:fibers)
  }

  /// 1:1 port of Demo's `drawMacroAtlasPin` across all 6 pin materials (`0=brass`, `1=red`, `2=silver`,
  /// `3=porcelain`, `4=wood`, `5=glass`) with puncture pinhole, lollipop shadow, thread coils & steel shaft.
  private func drawMacroAtlasPin(
    _ x: Double, _ y: Double, _ r: Double, marker: Int, metalHex: Int, thread: Bool, accent: Int,
    cord: Double, cs: CGColorSpace
  ) {
    c.saveGState()
    defer { c.restoreGState() }
    c.translateBy(x: x, y: y)

    let hx = -r * 0.20
    let hy = -r * 0.56
    let shX = 0.62 * r * 1.28
    let shY = 0.78 * r * 1.28

    // 1. Entry paper puncture pinhole
    let pinR = max(0.5, r * 0.15)
    c.setFillColor(color(0x140e08, 0.68))
    c.fillEllipse(in: CGRect(x: -pinR, y: -pinR, width: pinR * 2, height: pinR * 2))

    // 2. Physically accurate lollipop cast shadow starting AT pinhole (0, 0)
    c.saveGState()
    c.setLineCap(.round)
    c.setStrokeColor(color(0x181008, 0.28))
    c.setLineWidth(max(0.6, r * 0.16))
    c.move(to: .zero)
    c.addLine(to: CGPoint(x: shX, y: shY))
    c.strokePath()
    if let ballSh = CGGradient(
      colorsSpace: cs,
      colors: [color(0x160e06, 0.44), color(0x160e06, 0.18), color(0x160e06, 0)] as CFArray,
      locations: [0, 0.52, 1])
    {
      c.drawRadialGradient(
        ballSh, startCenter: CGPoint(x: shX, y: shY), startRadius: 0,
        endCenter: CGPoint(x: shX, y: shY), endRadius: r * 1.22, options: [])
    }
    c.restoreGState()

    // 3. Wrapped waxed cotton thread coils anchored around needle base
    if thread {
      for i in 0..<2 {
        let wr = r * (0.42 + Double(i) * 0.14)
        let dy = Double(i) * r * 0.04
        c.setStrokeColor(color(0x1a0c06, 0.45))
        c.setLineWidth(max(0.8, min(cord * 1.25, r * 0.28)))
        c.strokeEllipse(in: CGRect(x: -wr, y: dy - wr, width: wr * 2, height: wr * 2))
        c.setStrokeColor(color(accent))
        c.setLineWidth(max(0.6, min(cord * 0.92, r * 0.20)))
        c.strokeEllipse(in: CGRect(x: -wr, y: -dy - wr, width: wr * 2, height: wr * 2))
      }
    }

    // 4. Slender polished cylindrical steel pin shaft
    c.saveGState()
    c.setLineCap(.round)
    c.setStrokeColor(color(0x3b4046))
    c.setLineWidth(max(0.7, r * 0.22))
    c.move(to: .zero); c.addLine(to: CGPoint(x: hx, y: hy)); c.strokePath()
    c.setStrokeColor(color(0xe5eaef))
    c.setLineWidth(max(0.35, r * 0.085))
    c.move(to: CGPoint(x: -r * 0.03, y: 0)); c.addLine(to: CGPoint(x: hx - r * 0.03, y: hy)); c.strokePath()
    c.restoreGState()

    // 5. Material-accurate 3D pin head at (hx, hy)
    c.translateBy(x: hx, y: hy)
    func sphere(_ rad: Double, _ stops: [(CGFloat, Int)]) {
      guard
        let g = CGGradient(
          colorsSpace: cs, colors: stops.map { color($0.1) } as CFArray, locations: stops.map(\.0))
      else { return }
      c.saveGState()
      c.addEllipse(in: CGRect(x: -rad, y: -rad, width: rad * 2, height: rad * 2))
      c.clip()
      c.drawRadialGradient(
        g, startCenter: CGPoint(x: -rad * 0.36, y: -rad * 0.36), startRadius: rad * 0.04,
        endCenter: .zero, endRadius: rad,
        options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
      c.restoreGState()
    }
    func specular(_ alpha: Double, _ rx: Double = 0.20, _ ry: Double = 0.11) {
      c.saveGState()
      c.translateBy(x: -r * 0.34, y: -r * 0.36)
      c.rotate(by: -0.65)
      c.setFillColor(color(0xffffff, alpha))
      c.fillEllipse(in: CGRect(x: -r * rx, y: -r * ry, width: r * rx * 2, height: r * ry * 2))
      c.restoreGState()
    }

    switch marker {
    case 4:  // wood
      sphere(r, [(0.0, 0xfff1ce), (0.35, 0xe4b87c), (0.72, 0xb67e46), (1.0, 0x5a381c)])
      c.saveGState()
      c.addEllipse(in: CGRect(x: -r * 0.96, y: -r * 0.96, width: r * 1.92, height: r * 1.92))
      c.clip()
      for k in -4...4 {
        c.setStrokeColor(k % 2 != 0 ? color(0x543012, 0.28) : color(0xfff4d6, 0.22))
        c.setLineWidth(max(0.35, r * 0.048))
        let y0 = Double(k) * r * 0.21
        c.move(to: CGPoint(x: -r, y: y0))
        c.addQuadCurve(
          to: CGPoint(x: r, y: y0 - r * 0.06),
          control: CGPoint(x: 0, y: y0 + r * 0.14 * sin(Double(k))))
        c.strokePath()
      }
      c.restoreGState()
      specular(0.44)

    case 5:  // glass
      sphere(r, [(0.0, 0xe8fff9), (0.30, 0x88cfc5), (0.72, 0x357975), (1.0, 0x1b3a3c)])
      if let caustic = CGGradient(
        colorsSpace: cs,
        colors: [color(0xdafff8, 0.78), color(0x82e8d8, 0.28), color(0x82e8d8, 0)] as CFArray,
        locations: [0, 0.55, 1])
      {
        c.saveGState()
        c.addEllipse(in: CGRect(x: -r * 0.95, y: -r * 0.95, width: r * 1.9, height: r * 1.9))
        c.clip()
        c.drawRadialGradient(
          caustic, startCenter: CGPoint(x: r * 0.28, y: r * 0.32), startRadius: 0,
          endCenter: CGPoint(x: r * 0.28, y: r * 0.32), endRadius: r * 0.56, options: [])
        c.restoreGState()
      }
      specular(0.92, 0.19, 0.11)

    case 3:  // porcelain
      sphere(r, [(0.0, 0xffffff), (0.38, 0xf6f2ea), (0.78, 0xd2cbc0), (1.0, 0x787166)])
      specular(0.92, 0.21, 0.12)
      c.setStrokeColor(color(0xfffaef, 0.52))
      c.setLineWidth(max(0.4, r * 0.07))
      c.addArc(center: .zero, radius: r * 0.80, startAngle: 0.25, endAngle: 1.35, clockwise: false)
      c.strokePath()

    case 1:  // red enamel
      sphere(r, [(0.0, 0xffae88), (0.24, 0xd9533d), (0.68, 0x96281c), (1.0, 0x44100a)])
      specular(0.88)
      c.setStrokeColor(color(0xffbe98, 0.48))
      c.setLineWidth(max(0.4, r * 0.065))
      c.addArc(center: .zero, radius: r * 0.80, startAngle: 0.22, endAngle: 1.35, clockwise: false)
      c.strokePath()

    case 2:  // brushed silver
      sphere(
        r, [(0.0, 0xffffff), (0.32, 0xe2e6ea), (0.68, 0x8e969e), (0.88, 0xc8cfd6), (1.0, 0x3c434a)])
      c.setLineWidth(max(0.3, r * 0.02))
      for k in 1...5 {
        let cr = r * (0.20 + Double(k) * 0.12)
        c.setStrokeColor(k % 2 != 0 ? color(0x2a3036, 0.22) : color(0xffffff, 0.34))
        c.strokeEllipse(in: CGRect(x: -r * 0.05 - cr, y: -r * 0.05 - cr, width: cr * 2, height: cr * 2))
      }
      specular(0.90)

    default:  // 0: turned brass (honors custom d.metal hex if user customized it!)
      let custom = metalHex != 0xb28231
      let hi = custom ? 0xfffcf2 : 0xfff8d4
      let mid = custom ? metalHex : 0xecc166
      let dark = custom ? 0x443122 : 0x4e300e
      sphere(r, [(0.0, hi), (0.28, mid), (0.64, custom ? metalHex : 0x9b6824), (0.84, custom ? mid : 0xd6a64e), (1.0, dark)])
      c.setLineWidth(max(0.3, r * 0.02))
      for k in 1...6 {
        let cr = r * (0.16 + Double(k) * 0.11)
        c.setStrokeColor(k % 2 != 0 ? color(0x42240a, 0.26) : color(0xfff6c6, 0.34))
        c.strokeEllipse(in: CGRect(x: -r * 0.05 - cr, y: -r * 0.05 - cr, width: cr * 2, height: cr * 2))
      }
      specular(0.88)
      c.setStrokeColor(color(0xffe8a2, 0.56))
      c.setLineWidth(max(0.4, r * 0.065))
      c.addArc(center: .zero, radius: r * 0.80, startAngle: 0.20, endAngle: 1.38, clockwise: false)
      c.strokePath()
    }
  }

  private func drawVectorAirplane(
    _ x: Double, _ y: Double, _ angle: Double, _ sz: Double, _ fillHex: Int, _ glowHex: Int
  ) {
    c.saveGState()
    c.translateBy(x: x, y: y)
    c.rotate(by: angle)
    c.setShadow(offset: .zero, blur: sz * 0.9, color: color(glowHex, 0.85))
    c.setFillColor(color(fillHex))
    let pts: [(Double, Double)] = [
      (0.62, 0), (0.14, 0.11), (-0.16, 0.58), (-0.30, 0.58), (-0.12, 0.11), (-0.44, 0.09),
      (-0.56, 0.28), (-0.65, 0.28), (-0.56, 0), (-0.65, -0.28), (-0.56, -0.28), (-0.44, -0.09),
      (-0.12, -0.11), (-0.30, -0.58), (-0.16, -0.58), (0.14, -0.11),
    ]
    c.beginPath()
    c.move(to: CGPoint(x: pts[0].0 * sz, y: pts[0].1 * sz))
    for pt in pts.dropFirst() { c.addLine(to: CGPoint(x: pt.0 * sz, y: pt.1 * sz)) }
    c.closePath()
    c.fillPath()
    c.restoreGState()
  }

  /// 1:1 port of Demo's `drawStyledScaleBar` & `drawStyledCompass` across all 6 map styles.
  func atlasLegend(
    _ g: MapProjection, _ a: Atlas, _ palette: AtlasPalette, _ u: Double, _ innerRect: CGRect
  ) {
    let d = a.cartography
    let look = d.look
    let ink = palette.ink
    let cs = CGColorSpace(name: CGColorSpace.sRGB)!

    // === 1. Style-Specific Scale Bar ===
    if d.scale {
      let target = innerRect.width * 0.145 * 111.2 / max(1e-6, g.s)
      let magnitude = pow(10, floor(log10(max(0.001, target))))
      let km = (target / magnitude >= 5 ? 5 : target / magnitude >= 2 ? 2 : 1) * magnitude
      let len = km * g.s / 111.2
      let barH = max(2.8, u * 0.0102)
      let sx = innerRect.minX + u * 0.036
      let sy = innerRect.maxY - u * 0.036
      let label = km >= 1 ? "\(Int(km.rounded())) km" : "\(Int((km * 1000).rounded())) m"

      c.saveGState()
      if look == .classic {
        let tickH = max(3.2, barH * 1.35)
        c.setStrokeColor(color(ink, 0.88))
        c.setLineWidth(max(1.1, barH * 0.42))
        c.setLineCap(.square)
        c.move(to: CGPoint(x: sx, y: sy - tickH))
        c.addLine(to: CGPoint(x: sx, y: sy))
        c.addLine(to: CGPoint(x: sx + len, y: sy))
        c.addLine(to: CGPoint(x: sx + len, y: sy - tickH))
        c.strokePath()
        text(
          label,
          CGRect(
            x: sx - u * 0.02, y: sy - tickH * 1.15 - barH * 3.0, width: len + u * 0.04,
            height: barH * 2.8), ink, "HelveticaNeue-Medium", 0.82, alpha: 0.90)
      } else if look == .clean || look == .instant || look == .radar {
        let padX = barH * 1.6
        let boxH = barH * 4.4
        let pill = CGRect(x: sx - padX, y: sy - boxH + barH, width: len + padX * 2, height: boxH)
        let fillCol =
          look == .radar
          ? color(0x0a121a, 0.78)
          : palette.isDark ? color(0x1c2128, 0.84) : color(0xffffff, 0.88)
        let strokeCol =
          look == .radar
          ? color(0x7ad0ec, 0.28)
          : palette.isDark ? color(0xffffff, 0.12) : color(0x000000, 0.08)
        c.setFillColor(fillCol)
        c.addPath(CGPath(roundedRect: pill, cornerWidth: boxH * 0.5, cornerHeight: boxH * 0.5, transform: nil))
        c.fillPath()
        c.setStrokeColor(strokeCol)
        c.setLineWidth(max(0.5, barH * 0.14))
        c.addPath(CGPath(roundedRect: pill, cornerWidth: boxH * 0.5, cornerHeight: boxH * 0.5, transform: nil))
        c.strokePath()

        let lineY = sy - barH * 0.45
        c.setStrokeColor(color(ink, 0.72))
        c.setLineWidth(max(0.8, barH * 0.28))
        c.move(to: CGPoint(x: sx, y: lineY - barH * 0.65))
        c.addLine(to: CGPoint(x: sx, y: lineY))
        c.addLine(to: CGPoint(x: sx + len, y: lineY))
        c.addLine(to: CGPoint(x: sx + len, y: lineY - barH * 0.65))
        c.strokePath()
        let font = look == .radar ? "Menlo" : "HelveticaNeue-Medium"
        let labelRect = CGRect(x: sx, y: pill.minY + barH * 0.35, width: len, height: barH * 2.2)
        if len > barH * 11 {
          text("0", labelRect, ink, font, 0.82, alignment: -1, alpha: 0.86)
          text(label, labelRect, ink, font, 0.82, alignment: 1, alpha: 0.86)
        } else {
          text(label, labelRect, ink, font, 0.82, alignment: 0, alpha: 0.86)
        }
      } else {
        // vintageFold & editorialArt: crisp 4-segment alternating graphic scale bar
        let padX = barH * 1.4
        let boxH = barH * 5.0
        let box = CGRect(x: sx - padX, y: sy - boxH + barH * 1.2, width: len + padX * 2, height: boxH)
        c.setFillColor(color(palette.paper, 0.80))
        c.addPath(CGPath(roundedRect: box, cornerWidth: barH * 0.6, cornerHeight: barH * 0.6, transform: nil))
        c.fillPath()
        let sw = len / 4.0
        for i in 0..<4 {
          c.setFillColor(i % 2 == 0 ? color(ink, 0.84) : color(palette.paper, 0.92))
          c.fill(CGRect(x: sx + Double(i) * sw, y: sy - barH, width: sw, height: barH))
        }
        c.setStrokeColor(color(ink, 0.78))
        c.setLineWidth(max(0.55, barH * 0.18))
        c.stroke(CGRect(x: sx, y: sy - barH, width: len, height: barH))
        for frac in [0.0, 0.5, 1.0] {
          let tx = sx + len * frac
          c.move(to: CGPoint(x: tx, y: sy - barH))
          c.addLine(to: CGPoint(x: tx, y: sy - barH * 1.75))
        }
        c.strokePath()
        let labelRect = CGRect(x: sx, y: sy - barH * 4.0, width: len, height: barH * 2.1)
        if len > barH * 11 {
          text("0", labelRect, ink, "Menlo", 0.82, alignment: -1, alpha: 0.86)
          text(label, labelRect, ink, "Menlo", 0.82, alignment: 1, alpha: 0.86)
        } else {
          text(label, labelRect, ink, "Menlo", 0.82, alignment: 0, alpha: 0.86)
        }
      }
      c.restoreGState()
    }

    // === 2. Style-Specific Compass Rose ===
    guard d.compass else { return }
    let cx = innerRect.maxX - u * (look == .classic ? 0.056 : 0.068)
    let cy = innerRect.minY + u * (look == .classic ? 0.095 : 0.092)
    let r = max(11.0, u * (look == .classic ? 0.048 : 0.044))

    c.saveGState()
    defer { c.restoreGState() }
    c.translateBy(x: cx, y: cy)

    switch look {
    case .classic:
      text("N", CGRect(x: -r * 0.6, y: -r * 1.48, width: r * 1.2, height: r * 0.9), ink, "HelveticaNeue-Medium", 0.76, alpha: 0.88)
      c.setFillColor(color(ink, 0.89))
      c.beginPath()
      c.move(to: CGPoint(x: 0, y: -r * 0.48))
      c.addLine(to: CGPoint(x: r * 0.42, y: r * 0.64))
      c.addLine(to: CGPoint(x: 0, y: r * 0.38))
      c.addLine(to: CGPoint(x: -r * 0.42, y: r * 0.64))
      c.closePath()
      c.fillPath()

    case .clean, .instant:
      let rad = r * 0.88
      let disk = CGRect(x: -rad, y: -rad, width: rad * 2, height: rad * 2)
      c.saveGState()
      c.setShadow(offset: CGSize(width: 0, height: -r * 0.12), blur: r * 0.55, color: color(0x14181e, 0.14))
      c.setFillColor(palette.isDark ? color(0x1e242c, 0.88) : color(0xffffff, 0.92))
      c.fillEllipse(in: disk)
      c.restoreGState()
      c.setStrokeColor(palette.isDark ? color(0xffffff, 0.14) : color(0x000000, 0.08))
      c.setLineWidth(max(0.6, r * 0.032))
      c.strokeEllipse(in: disk)

      // North accent triangle + South muted triangle + center hub
      c.setFillColor(color(palette.accent))
      c.beginPath()
      c.move(to: CGPoint(x: 0, y: -r * 0.45))
      c.addLine(to: CGPoint(x: r * 0.17, y: r * 0.04))
      c.addLine(to: CGPoint(x: -r * 0.17, y: r * 0.04))
      c.closePath()
      c.fillPath()
      c.setFillColor(color(ink, 0.22))
      c.beginPath()
      c.move(to: CGPoint(x: 0, y: r * 0.54))
      c.addLine(to: CGPoint(x: r * 0.17, y: r * 0.04))
      c.addLine(to: CGPoint(x: -r * 0.17, y: r * 0.04))
      c.closePath()
      c.fillPath()
      c.setFillColor(palette.isDark ? color(0x1d2126) : color(0xffffff))
      c.fillEllipse(in: CGRect(x: -r * 0.075, y: r * 0.04 - r * 0.075, width: r * 0.15, height: r * 0.15))
      text("N", CGRect(x: -r * 0.4, y: -r * 0.86, width: r * 0.8, height: r * 0.38), ink, "HelveticaNeue-Bold", 0.72, alpha: 0.78)

    case .radar:
      let rad = r * 0.96
      let disk = CGRect(x: -rad, y: -rad, width: rad * 2, height: rad * 2)
      c.setFillColor(color(0x0a121a, 0.82))
      c.fillEllipse(in: disk)
      // Luminous radar phosphor sweep quadrant
      if let sweep = CGGradient(
        colorsSpace: cs, colors: [color(0x74d0f0, 0.04), color(0x74d0f0, 0.24)] as CFArray,
        locations: [0, 1])
      {
        c.saveGState()
        c.beginPath()
        c.move(to: .zero)
        c.addArc(center: .zero, radius: r * 0.90, startAngle: -.pi * 0.82, endAngle: -.pi * 0.50, clockwise: false)
        c.closePath()
        c.clip()
        c.drawRadialGradient(
          sweep, startCenter: .zero, startRadius: r * 0.08, endCenter: .zero, endRadius: r * 0.90,
          options: [.drawsBeforeStartLocation])
        c.restoreGState()
      }
      c.setStrokeColor(color(0x7ad0ec, 0.44))
      c.setLineWidth(max(0.65, r * 0.032))
      c.strokeEllipse(in: disk)
      c.setStrokeColor(color(0x7ad0ec, 0.16))
      c.setLineWidth(max(0.4, r * 0.02))
      c.strokeEllipse(in: CGRect(x: -r * 0.54, y: -r * 0.54, width: r * 1.08, height: r * 1.08))
      for i in 0..<24 {
        let ang = Double(i) / 24.0 * .pi * 2
        let major = i % 6 == 0
        let r0 = r * (major ? 0.66 : 0.78)
        let r1 = r * 0.92
        c.setStrokeColor(major ? color(0xffd67a, 0.85) : color(0x7ad0ec, 0.34))
        c.setLineWidth(max(0.45, r * (major ? 0.035 : 0.02)))
        c.move(to: CGPoint(x: cos(ang) * r0, y: sin(ang) * r0))
        c.addLine(to: CGPoint(x: cos(ang) * r1, y: sin(ang) * r1))
        c.strokePath()
      }
      c.setFillColor(color(palette.accent))
      c.beginPath()
      c.move(to: CGPoint(x: 0, y: -r * 0.62))
      c.addLine(to: CGPoint(x: r * 0.16, y: -r * 0.22))
      c.addLine(to: CGPoint(x: -r * 0.16, y: -r * 0.22))
      c.closePath()
      c.fillPath()
      text("000°", CGRect(x: -r * 0.52, y: -r * 0.02, width: r * 1.04, height: r * 0.38), 0xe9f4fa, "Menlo-Bold", 0.74)
      text("N", CGRect(x: -r * 0.4, y: -r * 1.42, width: r * 0.8, height: r * 0.44), palette.accent, "Menlo-Bold", 0.72)

    case .editorial:
      let rad = r * 0.88
      let disk = CGRect(x: -rad, y: -rad, width: rad * 2, height: rad * 2)
      c.setFillColor(color(palette.paper, 0.92))
      c.fillEllipse(in: disk)
      c.setStrokeColor(color(ink, 0.90))
      c.setLineWidth(max(0.9, r * 0.055))
      c.strokeEllipse(in: disk)
      c.setFillColor(color(palette.accent))
      c.beginPath()
      c.move(to: CGPoint(x: 0, y: -r * 0.64))
      c.addLine(to: CGPoint(x: r * 0.24, y: r * 0.28))
      c.addLine(to: CGPoint(x: 0, y: r * 0.10))
      c.addLine(to: CGPoint(x: -r * 0.24, y: r * 0.28))
      c.closePath()
      c.fillPath()
      text("N", CGRect(x: -r * 0.4, y: -r * 1.42, width: r * 0.8, height: r * 0.50), ink, "HelveticaNeue-Bold", 0.76)

    case .fold:
      // Engraved 8-point split-blade antique cartographic wind rose
      if let halo = CGGradient(
        colorsSpace: cs,
        colors: [color(palette.paper, 0.72), color(palette.paper, 0.36), color(palette.paper, 0)]
          as CFArray, locations: [0, 0.68, 1])
      {
        c.drawRadialGradient(
          halo, startCenter: .zero, startRadius: r * 0.25, endCenter: .zero, endRadius: r * 1.38,
          options: [.drawsBeforeStartLocation])
      }
      c.setStrokeColor(color(ink, 0.56))
      c.setLineWidth(max(0.65, r * 0.032))
      c.strokeEllipse(in: CGRect(x: -r * 0.72, y: -r * 0.72, width: r * 1.44, height: r * 1.44))
      c.setStrokeColor(color(ink, 0.26))
      c.setLineWidth(max(0.45, r * 0.018))
      c.strokeEllipse(in: CGRect(x: -r * 0.61, y: -r * 0.61, width: r * 1.22, height: r * 1.22))
      for i in 0..<16 {
        let ang = Double(i) / 16.0 * .pi * 2
        let major = i % 4 == 0
        let r0 = r * (major ? 0.56 : 0.63)
        let r1 = r * 0.72
        c.setStrokeColor(color(ink, major ? 0.55 : 0.32))
        c.setLineWidth(max(0.4, r * (major ? 0.025 : 0.016)))
        c.move(to: CGPoint(x: cos(ang) * r0, y: sin(ang) * r0))
        c.addLine(to: CGPoint(x: cos(ang) * r1, y: sin(ang) * r1))
        c.strokePath()
      }
      func splitBlade(_ ang: Double, _ len: Double, _ hw: Double, _ dark: CGColor, _ light: CGColor) {
        c.saveGState()
        c.rotate(by: ang)
        c.setFillColor(dark)
        c.beginPath()
        c.move(to: .zero); c.addLine(to: CGPoint(x: 0, y: -len)); c.addLine(to: CGPoint(x: -hw, y: -hw * 1.05)); c.closePath()
        c.fillPath()
        c.setFillColor(light)
        c.beginPath()
        c.move(to: .zero); c.addLine(to: CGPoint(x: 0, y: -len)); c.addLine(to: CGPoint(x: hw, y: -hw * 1.05)); c.closePath()
        c.fillPath()
        c.setStrokeColor(color(ink, 0.52))
        c.setLineWidth(max(0.45, r * 0.018))
        c.move(to: CGPoint(x: 0, y: -len))
        c.addLine(to: CGPoint(x: hw, y: -hw * 1.05))
        c.addLine(to: .zero)
        c.addLine(to: CGPoint(x: -hw, y: -hw * 1.05))
        c.closePath()
        c.strokePath()
        c.restoreGState()
      }
      for i in 0..<4 {
        splitBlade(.pi * 0.25 + Double(i) * .pi * 0.5, r * 0.62, r * 0.11, color(ink, 0.52), color(palette.paper, 0.92))
      }
      for i in 0..<4 {
        let isN = i == 0
        splitBlade(
          Double(i) * .pi * 0.5, r * (isN ? 0.98 : 0.82), r * (isN ? 0.175 : 0.155),
          isN ? color(palette.accent, 0.94) : color(ink, 0.86), color(palette.paper, 0.96))
      }
      c.setFillColor(color(palette.paper))
      c.fillEllipse(in: CGRect(x: -r * 0.11, y: -r * 0.11, width: r * 0.22, height: r * 0.22))
      c.setStrokeColor(color(ink, 0.72))
      c.setLineWidth(max(0.5, r * 0.025))
      c.strokeEllipse(in: CGRect(x: -r * 0.11, y: -r * 0.11, width: r * 0.22, height: r * 0.22))
      c.setFillColor(color(palette.accent))
      c.fillEllipse(in: CGRect(x: -r * 0.048, y: -r * 0.048, width: r * 0.096, height: r * 0.096))
      text("N", CGRect(x: -r * 0.5, y: -r * 1.54, width: r, height: r * 0.58), ink, "Georgia-Bold", 0.76, alpha: 0.90)
    }
  }
}

extension Press {
  fileprivate func threadFibers(
    _ start: CGPoint, _ mid: CGPoint, _ end: CGPoint, _ length: Double, _ width: Double
  ) {
    let n = min(120, max(6, Int((length / max(2.5, width * 2.8)).rounded())))
    let light = CGMutablePath()
    let shade = CGMutablePath()
    for i in 1..<n {
      let t = Double(i) / Double(n)
      let w = 1 - t
      let x = w * w * start.x + 2 * w * t * mid.x + t * t * end.x
      let y = w * w * start.y + 2 * w * t * mid.y + t * t * end.y
      let a =
        atan2(
          w * (mid.y - start.y) + t * (end.y - mid.y), w * (mid.x - start.x) + t * (end.x - mid.x))
        + 1.03
      let dx = cos(a) * width * 0.47
      let dy = sin(a) * width * 0.47
      let path = i.isMultiple(of: 2) ? light : shade
      path.move(to: CGPoint(x: x - dx, y: y - dy))
      path.addLine(to: CGPoint(x: x + dx, y: y + dy))
    }
    c.setLineWidth(max(0.35, width * 0.26))
    for (path, ink) in [(light, color(0xfff4da, 0.52)), (shade, color(0x2a1008, 0.34))] {
      c.setStrokeColor(ink)
      c.addPath(path)
      c.strokePath()
    }
  }
}

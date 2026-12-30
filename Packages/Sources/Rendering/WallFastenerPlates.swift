import Core
import CoreGraphics
import Foundation

/// 1:1 CoreGraphics port of Demo `wallMaterials.ts` fasteners for BOTH Classic Skeuomorphic
/// (`minimal == false`) and Japanese Minimalist (`minimal == true`) modes, plus Demo's
/// `drawMacroTapeStrip` for offline Atlas map mounting tape.
/// Replaces Codex's traced `VectorPlate` hardware sprites and static `Stock/mapTape.png`.
enum WallFastenerPlates {
  private static let srgb = CGColorSpace(name: CGColorSpace.sRGB)!

  private static func rgba(_ hex: Int, _ alpha: Double = 1) -> CGColor {
    let r = CGFloat((hex >> 16) & 255) / 255
    let g = CGFloat((hex >> 8) & 255) / 255
    let b = CGFloat(hex & 255) / 255
    return CGColor(srgbRed: r, green: g, blue: b, alpha: CGFloat(max(0, min(1, alpha))))
  }

  private static func grad(
    _ ctx: CGContext, _ start: CGPoint, _ end: CGPoint, _ stops: [(CGFloat, Int, Double)]
  ) {
    let colors = stops.map { rgba($0.1, $0.2) } as CFArray
    let locs = stops.map(\.0)
    guard let g = CGGradient(colorsSpace: srgb, colors: colors, locations: locs) else { return }
    ctx.drawLinearGradient(g, start: start, end: end, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
  }

  private static func radial(
    _ ctx: CGContext, _ start: CGPoint, _ startR: CGFloat, _ end: CGPoint, _ endR: CGFloat,
    _ stops: [(CGFloat, Int, Double)]
  ) {
    let colors = stops.map { rgba($0.1, $0.2) } as CFArray
    let locs = stops.map(\.0)
    guard let g = CGGradient(colorsSpace: srgb, colors: colors, locations: locs) else { return }
    ctx.drawRadialGradient(
      g, startCenter: start, startRadius: startR, endCenter: end, endRadius: endR,
      options: [.drawsBeforeStartLocation])
  }

  // MARK: - 1. Tape Strips (Washi, Frosted Scotch, Map Mounting Tape)

  /// Renders a horizontal tape strip centered at `(canvasW/2, canvasH/2)` with logical size `(tw, th)`.
  /// `canvasW = tw * 1.32`, `canvasH = th * 2.2` leaves ample room for torn edges & soft contact shadow.
  static func drawTape(
    in ctx: CGContext, size: CGSize, width tw: CGFloat, height th: CGFloat,
    colorHex: Int, frosted: Bool, minimal: Bool, seed: UInt32
  ) {
    ctx.saveGState()
    defer { ctx.restoreGState() }
    ctx.translateBy(x: size.width * 0.5, y: size.height * 0.5)
    let hw = tw * 0.5
    let hh = th * 0.5

    if minimal {
      let r = min(1.0, th * 0.04)
      let path = CGPath(roundedRect: CGRect(x: -hw, y: -hh, width: tw, height: th), cornerWidth: r, cornerHeight: r, transform: nil)
      if !frosted {
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -max(0.8, th * 0.045)), blur: max(1.0, th * 0.10), color: rgba(0x2a241c, 0.10))
        ctx.addPath(path)
        ctx.setFillColor(rgba(colorHex, 0.80))
        ctx.fillPath()
        ctx.restoreGState()

        ctx.saveGState()
        ctx.addPath(path)
        ctx.clip()
        grad(ctx, CGPoint(x: -hw, y: -hh), CGPoint(x: hw, y: hh), [
          (0.0, 0xfffefa, 0.18), (0.55, 0xfffefa, 0.03), (1.0, 0x544838, 0.05),
        ])
        ctx.restoreGState()

        ctx.addPath(path)
        ctx.setStrokeColor(rgba(0x5c4e3c, 0.085))
        ctx.setLineWidth(max(0.5, th * 0.015))
        ctx.strokePath()
      } else {
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -max(0.8, th * 0.045)), blur: max(1.0, th * 0.10), color: rgba(0x2e261e, 0.10))
        ctx.addPath(path)
        ctx.setFillColor(rgba(0xf0ece2, 0.58))
        ctx.fillPath()
        ctx.restoreGState()

        ctx.saveGState()
        ctx.addPath(path)
        ctx.clip()
        grad(ctx, CGPoint(x: -hw, y: -hh), CGPoint(x: hw, y: hh), [
          (0.0, 0xffffff, 0.40), (0.38, 0xffffff, 0.08), (0.64, 0xffffff, 0.46), (1.0, 0xcec6ba, 0.18),
        ])
        ctx.restoreGState()

        ctx.addPath(path)
        ctx.setStrokeColor(rgba(0x888074, 0.24))
        ctx.setLineWidth(max(0.5, th * 0.018))
        ctx.strokePath()
      }
      return
    }

    // Classic Realistic `drawMacroTapeStrip` (wallMaterials.ts)
    var rng = DemoRNG(seed ^ 0x7a9e_4201)
    var rngEnd = DemoRNG(seed ^ 0x99e1)
    let teeth = frosted ? max(12, Int((th * 0.22).rounded())) : 22
    let tapePath = CGMutablePath()
    tapePath.move(to: CGPoint(x: -hw, y: -hh))
    tapePath.addLine(to: CGPoint(x: hw, y: -hh))
    for i in 1...teeth {
      let ty = -hh + CGFloat(i) / CGFloat(teeth) * th
      let dx: CGFloat = frosted
        ? (i % 2 == 0 ? 1 : -1) * th * 0.048
        : CGFloat((rngEnd.next() - 0.5) * 2.0 + sin(Double(i) * 1.7) * 0.35) * th * 0.088
      tapePath.addLine(to: CGPoint(x: hw + dx, y: ty))
    }
    tapePath.addLine(to: CGPoint(x: -hw, y: hh))
    for i in 1..<teeth {
      let ty = hh - CGFloat(i) / CGFloat(teeth) * th
      let dx: CGFloat = frosted
        ? (i % 2 == 0 ? -1 : 1) * th * 0.048
        : CGFloat((rngEnd.next() - 0.5) * 2.0 + cos(Double(i) * 1.9) * 0.35) * th * 0.088
      tapePath.addLine(to: CGPoint(x: -hw + dx, y: ty))
    }
    tapePath.closeSubpath()

    // 1. Grounded contact shadow + translucent paper body
    ctx.saveGState()
    ctx.setShadow(
      offset: CGSize(width: th * 0.025, height: -th * 0.060),
      blur: max(1.4, th * 0.14),
      color: frosted ? rgba(0x241e18, 0.12) : rgba(0x2e241a, 0.18))
    ctx.addPath(tapePath)
    ctx.setFillColor(frosted ? rgba(0xfcfaf6, 0.52) : rgba(colorHex, 0.80))
    ctx.fillPath()
    ctx.restoreGState()

    // 2. Interior texture & physics
    ctx.saveGState()
    ctx.addPath(tapePath)
    ctx.clip()

    if !frosted {
      // Bright milky kozo paper lift
      ctx.setFillColor(rgba(colorHex, 0.38))
      ctx.fill(CGRect(x: -hw - th, y: -hh, width: tw + th * 2, height: th))

      // Subtle Japanese washi surface print motifs
      let patType = Int(seed % 4)
      if patType == 0 {
        ctx.setStrokeColor(rgba(0xfffdf6, 0.34))
        ctx.setLineWidth(max(0.6, th * 0.055))
        var x = -hw - th
        while x < hw + th {
          ctx.move(to: CGPoint(x: x, y: -hh))
          ctx.addLine(to: CGPoint(x: x, y: hh))
          x += th * 0.28
        }
        ctx.strokePath()
      } else if patType == 1 {
        ctx.setStrokeColor(rgba(0xfffdf6, 0.28))
        ctx.setLineWidth(max(0.6, th * 0.09))
        var x = -hw - th * 2
        while x < hw + th * 2 {
          ctx.move(to: CGPoint(x: x, y: -hh))
          ctx.addLine(to: CGPoint(x: x + th * 0.65, y: hh))
          x += th * 0.44
        }
        ctx.strokePath()
      } else if patType == 2 {
        ctx.setStrokeColor(rgba(0xfffdf6, 0.22))
        ctx.setLineWidth(max(0.5, th * 0.036))
        var x = -hw - th
        while x < hw + th {
          ctx.move(to: CGPoint(x: x, y: -hh)); ctx.addLine(to: CGPoint(x: x, y: hh))
          x += th * 0.30
        }
        var y = -hh + th * 0.25
        while y < hh {
          ctx.move(to: CGPoint(x: -hw - th, y: y)); ctx.addLine(to: CGPoint(x: hw + th, y: y))
          y += th * 0.25
        }
        ctx.strokePath()
      }

      // Uneven translucent adhesive contact mottling
      for i in 0..<8 {
        let mx = CGFloat(rng.next() - 0.5) * tw * 0.9
        let my = CGFloat(rng.next() - 0.5) * th * 0.7
        let mr = th * CGFloat(0.28 + rng.next() * 0.45)
        radial(ctx, CGPoint(x: mx, y: my), 0, CGPoint(x: mx, y: my), mr, [
          (0.0, i % 2 == 1 ? 0xfffdf6 : 0x5c422a, i % 2 == 1 ? 0.16 : 0.08),
          (1.0, 0xfffdf6, 0.0),
        ])
      }

      // Long kozo mulberry fibers along tape axis
      ctx.setLineCap(.round)
      for i in 0..<95 {
        let fx = CGFloat(rng.next() - 0.5) * tw * 1.05
        let fy = CGFloat(rng.next() - 0.5) * th
        let flen = th * CGFloat(0.12 + rng.next() * 0.42)
        let fang = CGFloat(rng.next() - 0.5) * 0.55
        ctx.setStrokeColor(i % 3 == 0 ? rgba(0x624a30, 0.18) : rgba(0xfffef8, 0.34))
        ctx.setLineWidth(max(0.4, th * CGFloat(0.010 + rng.next() * 0.012)))
        ctx.move(to: CGPoint(x: fx, y: fy))
        ctx.addQuadCurve(
          to: CGPoint(x: fx + cos(fang) * flen, y: fy + sin(fang) * flen),
          control: CGPoint(
            x: fx + cos(fang) * flen * 0.5,
            y: fy + sin(fang) * flen * 0.5 + CGFloat(rng.next() - 0.5) * th * 0.08))
        ctx.strokePath()
      }

      // White torn-paper pulp fringe at both hand-torn ends
      for sign: CGFloat in [-1, 1] {
        let ex = sign * hw
        let r = CGRect(x: sign > 0 ? ex - th * 0.22 : ex - th * 0.14, y: -hh, width: th * 0.36, height: th)
        ctx.saveGState()
        ctx.clip(to: r)
        grad(ctx, CGPoint(x: ex, y: 0), CGPoint(x: ex - sign * th * 0.20, y: 0), [
          (0.0, 0xfffdf7, 0.72), (0.45, 0xfffdf7, 0.22), (1.0, 0xfffdf7, 0.0),
        ])
        ctx.restoreGState()
      }

      // Raised-paper-step air-gap highlight where tape crosses photo edge
      let stepY = -hh * 0.08
      ctx.setStrokeColor(rgba(0xfffef8, 0.38))
      ctx.setLineWidth(max(0.7, th * 0.044))
      ctx.move(to: CGPoint(x: -hw * 0.95, y: stepY))
      ctx.addCurve(
        to: CGPoint(x: hw * 0.95, y: stepY),
        control1: CGPoint(x: -hw * 0.35, y: stepY - th * 0.025),
        control2: CGPoint(x: hw * 0.35, y: stepY + th * 0.022))
      ctx.strokePath()
      ctx.setStrokeColor(rgba(0x483624, 0.16))
      ctx.setLineWidth(max(0.5, th * 0.025))
      ctx.move(to: CGPoint(x: -hw * 0.95, y: stepY + th * 0.038))
      ctx.addCurve(
        to: CGPoint(x: hw * 0.95, y: stepY + th * 0.038),
        control1: CGPoint(x: -hw * 0.35, y: stepY + th * 0.015),
        control2: CGPoint(x: hw * 0.35, y: stepY + th * 0.060))
      ctx.strokePath()
    } else {
      // Frosted matte Scotch Magic Tape
      ctx.setFillColor(rgba(0xfaf8f3, 0.22))
      ctx.fill(CGRect(x: -hw - th, y: -hh, width: tw + th * 2, height: th))
      grad(ctx, CGPoint(x: -hw, y: -hh), CGPoint(x: hw, y: hh), [
        (0.00, 0xffffff, 0.12), (0.18, 0xffffff, 0.44), (0.32, 0xffffff, 0.08),
        (0.54, 0xffffff, 0.58), (0.65, 0xffffff, 0.12), (0.84, 0xffffff, 0.34), (1.00, 0xdad4ca, 0.18),
      ])
      for i in 0..<56 {
        let sx = CGFloat(rng.next() - 0.5) * tw
        let sy = CGFloat(rng.next() - 0.5) * th
        let sl = th * CGFloat(0.14 + rng.next() * 0.34)
        ctx.setStrokeColor(i % 2 == 1 ? rgba(0xffffff, 0.30) : rgba(0x7c7468, 0.10))
        ctx.setLineWidth(max(0.4, th * 0.013))
        ctx.move(to: CGPoint(x: sx, y: sy))
        ctx.addLine(to: CGPoint(x: sx + sl, y: sy + CGFloat(rng.next() - 0.5) * th * 0.06))
        ctx.strokePath()
      }
      // Iconic milky air-pocket ridge over photo step
      let airY = -hh * 0.06
      let airRect = CGRect(x: -hw * 0.96, y: airY - th * 0.08, width: tw * 0.96, height: th * 0.18)
      ctx.saveGState()
      ctx.clip(to: airRect)
      grad(ctx, CGPoint(x: 0, y: airY - th * 0.08), CGPoint(x: 0, y: airY + th * 0.10), [
        (0.0, 0xffffff, 0.0), (0.45, 0xffffff, 0.72), (0.72, 0x68625a, 0.18), (1.0, 0xffffff, 0.0),
      ])
      ctx.restoreGState()
    }

    // Crisp glossy top catchlight & subtle bottom thickness edge
    ctx.setFillColor(frosted ? rgba(0xffffff, 0.68) : rgba(0xfffefa, 0.52))
    ctx.fill(CGRect(x: -hw - th, y: -hh, width: tw + th * 2, height: max(0.6, th * 0.035)))
    ctx.setFillColor(frosted ? rgba(0x625c54, 0.11) : rgba(0x70563c, 0.12))
    ctx.fill(CGRect(x: -hw - th, y: hh - max(0.6, th * 0.04), width: tw + th * 2, height: max(0.6, th * 0.04)))
    ctx.restoreGState()

    ctx.addPath(tapePath)
    ctx.setStrokeColor(frosted ? rgba(0x888278, 0.16) : rgba(0x7a5e44, 0.13))
    ctx.setLineWidth(max(0.5, th * 0.020))
    ctx.strokePath()
  }

  // MARK: - 2. Pins (Brass, Cork, Wood Push, Map, Fine Nail)

  /// Renders a pin centered at `(size.width/2, size.height/2)` with logical head radius `r`.
  static func drawPin(
    in ctx: CGContext, size: CGSize, pin: Pin, radius r: CGFloat,
    lightAngleDeg: Double, tintHex: Int, minimal: Bool, seed: UInt32
  ) {
    let ang = lightAngleDeg * .pi / 180.0
    let dx = CGFloat(cos(ang))
    let dy = CGFloat(sin(ang))
    var rng = DemoRNG(seed ^ 0x91a4_2026)

    ctx.saveGState()
    defer { ctx.restoreGState() }
    ctx.translateBy(x: size.width * 0.5, y: size.height * 0.5)
    ctx.scaleBy(x: r, y: r)

    func disc(_ cx: CGFloat, _ cy: CGFloat, _ rad: CGFloat, _ col: CGColor) {
      ctx.setFillColor(col)
      ctx.fillEllipse(in: CGRect(x: cx - rad, y: cy - rad, width: rad * 2, height: rad * 2))
    }
    func sphere(_ cx: CGFloat, _ cy: CGFloat, _ rad: CGFloat, _ hexes: [Int]) {
      let stops = hexes.enumerated().map { (CGFloat($0.offset) / CGFloat(max(1, hexes.count - 1)), $0.element, 1.0) }
      radial(ctx, CGPoint(x: cx - dx * rad * 0.42, y: cy - dy * rad * 0.42), 0, CGPoint(x: cx, y: cy), rad, stops)
    }

    if minimal {
      func softShadow(_ ox: CGFloat, _ oy: CGFloat, _ rad: CGFloat, _ alpha: Double = 0.16) {
        radial(ctx, CGPoint(x: ox, y: oy), 0, CGPoint(x: ox, y: oy), rad, [
          (0.0, 0x2a2218, alpha), (0.6, 0x2a2218, alpha * 0.35), (1.0, 0x2a2218, 0.0),
        ])
      }
      switch pin {
      case .nail:
        softShadow(dx * 0.38, dy * 0.38, 1.05, 0.18)
        radial(ctx, CGPoint(x: -dx * 0.3, y: -dy * 0.3), 0.05, .zero, 0.86, [
          (0.0, 0xfafcfe, 1), (0.55, 0xd4dae0, 1), (1.0, 0xaeb6bf, 1),
        ])
        ctx.setStrokeColor(rgba(0x68707a, 0.22)); ctx.setLineWidth(0.04)
        ctx.strokeEllipse(in: CGRect(x: -0.84, y: -0.84, width: 1.68, height: 1.68))
      case .brass:
        softShadow(dx * 0.42, dy * 0.42, 1.24, 0.20)
        radial(ctx, CGPoint(x: -dx * 0.34, y: -dy * 0.34), 0.04, .zero, 1.0, [
          (0.0, 0xfff8d4, 1), (0.48, 0xebc974, 1), (1.0, 0xc59c46, 1),
        ])
        ctx.setStrokeColor(rgba(0x8a6a2e, 0.28)); ctx.setLineWidth(0.045)
        ctx.strokeEllipse(in: CGRect(x: -0.96, y: -0.96, width: 1.92, height: 1.92))
        ctx.setStrokeColor(rgba(0xfffef4, 0.78)); ctx.setLineWidth(0.065)
        let hi = atan2(-dy, -dx)
        ctx.addArc(center: .zero, radius: 0.72, startAngle: hi - 0.75, endAngle: hi + 0.75, clockwise: false)
        ctx.strokePath()
      case .cork:
        softShadow(dx * 0.42, dy * 0.42, 1.22, 0.18)
        radial(ctx, CGPoint(x: -dx * 0.30, y: -dy * 0.30), 0.05, .zero, 1.0, [
          (0.0, 0xeed3aa, 1), (0.58, 0xd7b07e, 1), (1.0, 0xba8e5c, 1),
        ])
        let dots: [(CGFloat, CGFloat, CGFloat)] = [
          (-0.36, -0.22, 0.10), (0.28, -0.30, 0.08), (0.06, 0.05, 0.09),
          (-0.24, 0.34, 0.085), (0.36, 0.24, 0.095), (-0.04, -0.44, 0.075),
        ]
        for (i, d) in dots.enumerated() {
          disc(d.0, d.1, d.2, i % 2 == 0 ? rgba(0x805832, 0.24) : rgba(0xfff4e0, 0.34))
        }
        ctx.setStrokeColor(rgba(0x88623c, 0.26)); ctx.setLineWidth(0.042)
        ctx.strokeEllipse(in: CGRect(x: -0.96, y: -0.96, width: 1.92, height: 1.92))
      case .push:
        softShadow(dx * 0.46, dy * 0.46, 1.26, 0.18)
        disc(0, 0, 1.00, rgba(0xe8d2b0))
        ctx.setStrokeColor(rgba(0x886844, 0.22)); ctx.setLineWidth(0.04)
        ctx.strokeEllipse(in: CGRect(x: -1, y: -1, width: 2, height: 2))
        let cx = -dx * 0.16, cy = -dy * 0.16
        disc(cx + dx * 0.14, cy + dy * 0.14, 0.70, rgba(0x785a38, 0.16))
        radial(ctx, CGPoint(x: cx - dx * 0.22, y: cy - dy * 0.22), 0.04, CGPoint(x: cx, y: cy), 0.72, [
          (0.0, 0xfff9ee, 1), (0.62, 0xf5e4c8, 1), (1.0, 0xe0c49a, 1),
        ])
        ctx.setStrokeColor(rgba(0x886844, 0.22)); ctx.setLineWidth(0.036)
        ctx.strokeEllipse(in: CGRect(x: cx - 0.70, y: cy - 0.70, width: 1.40, height: 1.40))
      default:  // .map
        softShadow(dx * 0.56, dy * 0.56, 1.22, 0.22)
        ctx.setStrokeColor(rgba(0x9ea6b0)); ctx.setLineWidth(0.11); ctx.setLineCap(.round)
        ctx.move(to: CGPoint(x: -0.08, y: 0.68)); ctx.addLine(to: CGPoint(x: 0.08, y: -0.18)); ctx.strokePath()
        let baseTint = tintHex == 0xe8c6c0 ? 0xeae0d2 : tintHex
        radial(ctx, CGPoint(x: 0.08 - dx * 0.30, y: -0.18 - dy * 0.30), 0.05, CGPoint(x: 0.08, y: -0.18), 0.96, [
          (0.0, 0xffffff, 1), (0.48, 0xf8f2e8, 1), (0.82, baseTint, 1), (1.0, 0xbeb2a4, 1),
        ])
        ctx.setStrokeColor(rgba(0x928676, 0.32)); ctx.setLineWidth(0.05)
        ctx.strokeEllipse(in: CGRect(x: 0.08 - 0.92, y: -0.18 - 0.92, width: 1.84, height: 1.84))
        disc(0.08 - dx * 0.28, -0.18 - dy * 0.28, 0.15, rgba(0xffffff, 0.92))
      }
      return
    }

    // Classic Realistic `drawPin` (wallMaterials.ts)
    switch pin {
    case .cork:
      radial(ctx, CGPoint(x: dx * 0.80, y: dy * 0.80), 0, CGPoint(x: dx * 0.80, y: dy * 0.80), 1.50, [
        (0.0, 0x2c1e12, 0.38), (0.55, 0x2c1e12, 0.16), (1.0, 0x2c1e12, 0.0),
      ])
      sphere(dx * 0.08, dy * 0.08, 1.07, [0xfcf0c8, 0xdbb670, 0x94733c])
      disc(0, 0, 0.99, rgba(0x8e6b46))
      ctx.saveGState()
      ctx.addEllipse(in: CGRect(x: -0.95, y: -0.95, width: 1.90, height: 1.90))
      ctx.clip()
      sphere(0, 0, 0.98, [0xf7e4c4, 0xe4c494, 0xc29b6c, 0x98744c])
      for _ in 0..<64 {
        let a = rng.next() * .pi * 2
        let rad = sqrt(rng.next()) * 0.90
        let sx = CGFloat(cos(a) * rad), sy = CGFloat(sin(a) * rad)
        let rw = CGFloat(0.11 + rng.next() * 0.22), rh = CGFloat(0.08 + rng.next() * 0.16)
        ctx.saveGState()
        ctx.translateBy(x: sx, y: sy); ctx.rotate(by: CGFloat(rng.next() * .pi))
        let m = rng.next()
        ctx.setFillColor(
          m < 0.30 ? rgba(0x946c44, 0.72) : m < 0.68 ? rgba(0xf6deb8, 0.88) : rgba(0xd0a674, 0.84))
        let p = CGMutablePath()
        p.move(to: CGPoint(x: -rw * 0.48, y: -rh * 0.32))
        p.addLine(to: CGPoint(x: rw * 0.36, y: -rh * 0.50))
        p.addLine(to: CGPoint(x: rw * 0.52, y: rh * 0.22))
        p.addLine(to: CGPoint(x: -rw * 0.24, y: rh * 0.48))
        p.closeSubpath()
        ctx.addPath(p); ctx.fillPath()
        ctx.addPath(p); ctx.setStrokeColor(rgba(0x6e4e2e, 0.28)); ctx.setLineWidth(0.018); ctx.strokePath()
        ctx.restoreGState()
      }
      for _ in 0..<16 {
        let a = rng.next() * .pi * 2
        let rad = sqrt(rng.next()) * 0.84
        disc(CGFloat(cos(a) * rad), CGFloat(sin(a) * rad), CGFloat(0.022 + rng.next() * 0.030), rgba(0x5c3e24, 0.38))
      }
      radial(ctx, CGPoint(x: -dx * 0.38, y: -dy * 0.38), 0.08, .zero, 1.05, [
        (0.0, 0xfffcf0, 0.40), (0.62, 0xfffcf0, 0.0), (1.0, 0x543a22, 0.28),
      ])
      ctx.restoreGState()
      ctx.setStrokeColor(rgba(0xfffaec, 0.42)); ctx.setLineWidth(0.045)
      let hi = atan2(-dy, -dx)
      ctx.addArc(center: .zero, radius: 0.93, startAngle: hi - 0.9, endAngle: hi + 0.9, clockwise: false)
      ctx.strokePath()

    case .push:
      for (off, rad, al) in [(0.40 as CGFloat, 1.22 as CGFloat, 0.34), (1.12, 1.05, 0.26)] {
        radial(ctx, CGPoint(x: dx * off, y: dy * off), 0, CGPoint(x: dx * off, y: dy * off), rad, [
          (0.0, 0x2a1c10, al), (0.6, 0x2a1c10, al * 0.40), (1.0, 0x2a1c10, 0.0),
        ])
      }
      sphere(0, 0, 1.04, [0xfff6de, 0xe8c99c, 0xc69e70, 0x926e48])
      ctx.setStrokeColor(rgba(0x684a2c, 0.26)); ctx.setLineWidth(0.038)
      ctx.strokeEllipse(in: CGRect(x: -1.02, y: -1.02, width: 2.04, height: 2.04))
      disc(dx * 0.06, dy * 0.06, 0.74, rgba(0x583c22, 0.36))
      sphere(-dx * 0.12, -dy * 0.12, 0.56, [0xd6b082, 0xaa8256, 0x7a5838])
      let capX = -dx * 0.28, capY = -dy * 0.28
      disc(capX + dx * 0.18, capY + dy * 0.18, 0.72, rgba(0x50341c, 0.24))
      ctx.saveGState()
      ctx.addEllipse(in: CGRect(x: capX - 0.74, y: capY - 0.74, width: 1.48, height: 1.48))
      ctx.clip()
      sphere(capX, capY, 0.76, [0xfff9ea, 0xf6dbae, 0xdfb884, 0xa88052])
      for k in 0..<6 {
        ctx.setStrokeColor(k % 2 == 1 ? rgba(0x7c542c, 0.14) : rgba(0xfffcee, 0.28))
        ctx.setLineWidth(CGFloat(0.024 + rng.next() * 0.020))
        ctx.saveGState()
        ctx.translateBy(x: capX + 0.08, y: capY - 0.05); ctx.rotate(by: 0.4)
        let rx = 0.16 + CGFloat(k) * 0.11, ry = 0.13 + CGFloat(k) * 0.10
        ctx.strokeEllipse(in: CGRect(x: -rx, y: -ry, width: rx * 2, height: ry * 2))
        ctx.restoreGState()
      }
      ctx.saveGState()
      ctx.translateBy(x: capX - dx * 0.24, y: capY - dy * 0.24)
      ctx.rotate(by: atan2(dy, dx))
      ctx.setFillColor(rgba(0xfffdf5, 0.50))
      ctx.fillEllipse(in: CGRect(x: -0.18, y: -0.11, width: 0.36, height: 0.22))
      ctx.restoreGState()
      ctx.restoreGState()
      ctx.setStrokeColor(rgba(0x745230, 0.22)); ctx.setLineWidth(0.030)
      ctx.strokeEllipse(in: CGRect(x: capX - 0.74, y: capY - 0.74, width: 1.48, height: 1.48))

    case .nail:
      let pinX: CGFloat = 0.08, pinY: CGFloat = 0.62
      let headX: CGFloat = -0.06, headY: CGFloat = -0.34
      let shX = pinX + dx * 1.38, shY = pinY + dy * 1.38
      disc(pinX, pinY, 0.17, rgba(0x26201a, 0.52))
      ctx.setStrokeColor(rgba(0xfffdf8, 0.62)); ctx.setLineWidth(0.045)
      let a0 = atan2(dy, dx)
      ctx.addArc(center: CGPoint(x: pinX, y: pinY), radius: 0.22, startAngle: a0 - 0.9, endAngle: a0 + 0.9, clockwise: false)
      ctx.strokePath()
      ctx.setLineCap(.round)
      ctx.setStrokeColor(rgba(0x26201a, 0.26)); ctx.setLineWidth(0.17)
      ctx.move(to: CGPoint(x: pinX, y: pinY)); ctx.addLine(to: CGPoint(x: shX, y: shY)); ctx.strokePath()
      radial(ctx, CGPoint(x: shX, y: shY), 0, CGPoint(x: shX, y: shY), 0.94, [
        (0.0, 0x26201a, 0.34), (0.55, 0x26201a, 0.12), (1.0, 0x26201a, 0.0),
      ])
      for (col, lw, off) in [(0x687078, 0.20 as CGFloat, 0.0 as CGFloat), (0xe6ebf0, 0.098, -0.025), (0xffffff, 0.042, -0.04)] {
        ctx.setStrokeColor(rgba(col)); ctx.setLineWidth(lw)
        ctx.move(to: CGPoint(x: pinX + off, y: pinY)); ctx.addLine(to: CGPoint(x: headX + off, y: headY)); ctx.strokePath()
      }
      let hr: CGFloat = 0.84
      sphere(headX, headY, hr, [0xfafcfe, 0xd4dae1, 0x9ba3ad, 0x606770])
      ctx.saveGState()
      ctx.addEllipse(in: CGRect(x: headX - hr * 0.78, y: headY - hr * 0.78, width: hr * 1.56, height: hr * 1.56))
      ctx.clip()
      grad(ctx, CGPoint(x: headX - dx, y: headY - dy), CGPoint(x: headX + dx, y: headY + dy), [
        (0.0, 0x8e96a0, 1), (0.25, 0xf8fafc, 1), (0.50, 0xaab2bc, 1), (0.75, 0xe2e7ec, 1), (1.0, 0x7a828c, 1),
      ])
      for k in 0..<10 {
        let a = CGFloat(rng.next() * .pi)
        ctx.setStrokeColor(k % 2 == 1 ? rgba(0xffffff, 0.38) : rgba(0x424850, 0.16))
        ctx.setLineWidth(0.022)
        ctx.move(to: CGPoint(x: headX - cos(a) * hr, y: headY - sin(a) * hr))
        ctx.addLine(to: CGPoint(x: headX + cos(a) * hr, y: headY + sin(a) * hr))
        ctx.strokePath()
      }
      ctx.restoreGState()
      ctx.setStrokeColor(rgba(0xffffff, 0.84)); ctx.setLineWidth(0.055)
      let hi = atan2(-dy, -dx)
      ctx.addArc(center: CGPoint(x: headX, y: headY), radius: hr * 0.84, startAngle: hi - 0.85, endAngle: hi + 0.85, clockwise: false)
      ctx.strokePath()

    case .brass:
      radial(ctx, CGPoint(x: dx * 0.74, y: dy * 0.74), 0, CGPoint(x: dx * 0.74, y: dy * 0.74), 1.50, [
        (0.0, 0x2e2010, 0.42), (0.50, 0x2e2010, 0.18), (1.0, 0x2e2010, 0.0),
      ])
      radial(ctx, CGPoint(x: -dx * 0.55, y: -dy * 0.55), 0.6, CGPoint(x: -dx * 0.55, y: -dy * 0.55), 1.45, [
        (0.0, 0xf8da88, 0.22), (1.0, 0xf8da88, 0.0),
      ])
      sphere(0, 0, 1.04, [0xfff9dc, 0xf0ca7a, 0xb48844, 0xe4bc6a, 0x7e5c2a])
      ctx.setStrokeColor(rgba(0x684a22, 0.42)); ctx.setLineWidth(0.055)
      ctx.strokeEllipse(in: CGRect(x: -dx * 0.06 - 0.80, y: -dy * 0.06 - 0.80, width: 1.60, height: 1.60))
      let bx = -dx * 0.11, by = -dy * 0.11
      sphere(bx, by, 0.79, [0xfffbe2, 0xf5d488, 0xc49a50, 0xe4be6e, 0x886632])
      ctx.setLineWidth(0.014)
      for k in 0..<14 {
        let rr = 0.14 + CGFloat(k) * 0.045
        ctx.setStrokeColor(k % 2 == 1 ? rgba(0x6a4a1e, 0.18) : rgba(0xfffada, 0.42))
        ctx.strokeEllipse(in: CGRect(x: bx - rr, y: by - rr, width: rr * 2, height: rr * 2))
      }
      ctx.saveGState()
      ctx.rotate(by: atan2(dy, dx))
      ctx.saveGState()
      ctx.translateBy(x: -0.44, y: -0.04); ctx.rotate(by: 0.12)
      ctx.setFillColor(rgba(0xfffef6, 0.84))
      ctx.fillEllipse(in: CGRect(x: -0.095, y: -0.185, width: 0.19, height: 0.37))
      ctx.restoreGState()
      disc(-0.34, 0.24, 0.048, rgba(0xfffffc, 0.90))
      ctx.setLineWidth(0.062); ctx.setStrokeColor(rgba(0xfff4c4, 0.62))
      ctx.addArc(center: .zero, radius: 0.86, startAngle: -0.52, endAngle: 0.72, clockwise: false)
      ctx.strokePath()
      ctx.restoreGState()

    default:  // .map
      let pinX: CGFloat = -0.14, pinY: CGFloat = 0.92
      let headX: CGFloat = 0.14, headY: CGFloat = -0.32
      let shX = pinX + dx * 1.44, shY = pinY + dy * 1.44
      disc(pinX, pinY, 0.14, rgba(0x261e16, 0.52))
      ctx.setLineCap(.round)
      ctx.setStrokeColor(rgba(0x2a2016, 0.24)); ctx.setLineWidth(0.14)
      ctx.move(to: CGPoint(x: pinX, y: pinY)); ctx.addLine(to: CGPoint(x: shX, y: shY)); ctx.strokePath()
      radial(ctx, CGPoint(x: shX, y: shY), 0, CGPoint(x: shX, y: shY), 1.26, [
        (0.0, 0x2a2016, 0.34), (0.52, 0x2a2016, 0.14), (1.0, 0x2a2016, 0.0),
      ])
      ctx.setStrokeColor(rgba(0x6e747c)); ctx.setLineWidth(0.15)
      ctx.move(to: CGPoint(x: pinX, y: pinY)); ctx.addLine(to: CGPoint(x: headX, y: headY)); ctx.strokePath()
      ctx.setStrokeColor(rgba(0xf5f8fb)); ctx.setLineWidth(0.068)
      ctx.move(to: CGPoint(x: pinX - 0.025, y: pinY)); ctx.addLine(to: CGPoint(x: headX - 0.025, y: headY)); ctx.strokePath()
      let baseTint = tintHex == 0xe8c6c0 ? 0xf3ece2 : tintHex
      sphere(headX, headY, 0.98, [0xffffff, 0xfdfbf7, baseTint, 0xa69a8e])
      ctx.saveGState()
      ctx.translateBy(x: headX, y: headY); ctx.rotate(by: atan2(dy, dx))
      ctx.saveGState()
      ctx.translateBy(x: -0.40, y: -0.05); ctx.rotate(by: 0.18)
      ctx.setFillColor(rgba(0xffffff, 0.92))
      ctx.fillEllipse(in: CGRect(x: -0.10, y: -0.19, width: 0.20, height: 0.38))
      ctx.restoreGState()
      disc(-0.31, 0.22, 0.050, rgba(0xffffff, 0.90))
      ctx.setLineWidth(0.068); ctx.setStrokeColor(rgba(0xfffaee, 0.56))
      ctx.addArc(center: .zero, radius: 0.78, startAngle: -0.58, endAngle: 0.68, clockwise: false)
      ctx.strokePath()
      ctx.restoreGState()
    }
  }

  // MARK: - 3. Clamps (Wooden Peg & Brass Wire Paperclip)

  /// Renders `woodenPeg` (`peg == true`) or tubular brass `clip` (`peg == false`) upright at center.
  static func drawClamp(
    in ctx: CGContext, size: CGSize, peg: Bool, unit: CGFloat,
    lightAngleDeg: Double, minimal: Bool, seed: UInt32
  ) {
    let ang = lightAngleDeg * .pi / 180.0
    let dx = CGFloat(cos(ang))
    let dy = CGFloat(sin(ang))
    var rng = DemoRNG(seed ^ 0xc1a4_9921)

    ctx.saveGState()
    defer { ctx.restoreGState() }
    ctx.translateBy(x: size.width * 0.5, y: size.height * 0.5)
    ctx.scaleBy(x: unit, y: unit)

    if minimal {
      if peg {
        let body = CGMutablePath()
        body.move(to: CGPoint(x: -0.38, y: -1.58))
        body.addLine(to: CGPoint(x: 0.38, y: -1.58))
        body.addQuadCurve(to: CGPoint(x: 0.43, y: -1.48), control: CGPoint(x: 0.43, y: -1.58))
        body.addLine(to: CGPoint(x: 0.36, y: 1.48))
        body.addQuadCurve(to: CGPoint(x: 0.26, y: 1.56), control: CGPoint(x: 0.35, y: 1.56))
        body.addLine(to: CGPoint(x: -0.26, y: 1.56))
        body.addQuadCurve(to: CGPoint(x: -0.36, y: 1.48), control: CGPoint(x: -0.35, y: 1.56))
        body.addLine(to: CGPoint(x: -0.43, y: -1.48))
        body.addQuadCurve(to: CGPoint(x: -0.38, y: -1.58), control: CGPoint(x: -0.43, y: -1.58))
        body.closeSubpath()

        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: dx * unit * 0.12, height: -dy * unit * 0.16), blur: max(1.0, unit * 0.18), color: rgba(0x2a2218, 0.14))
        ctx.addPath(body); ctx.setFillColor(rgba(0xefe0c6)); ctx.fillPath()
        ctx.restoreGState()

        ctx.saveGState()
        ctx.addPath(body); ctx.clip()
        grad(ctx, CGPoint(x: -0.42, y: 0), CGPoint(x: 0.42, y: 0), [
          (0.0, 0xe8d2b0, 1), (0.38, 0xf6e8ce, 1), (1.0, 0xdec39c, 1),
        ])
        ctx.restoreGState()
        ctx.addPath(body); ctx.setStrokeColor(rgba(0x7c6040, 0.18)); ctx.setLineWidth(0.025); ctx.strokePath()

        let bar = CGPath(roundedRect: CGRect(x: -0.45, y: -0.14, width: 0.90, height: 0.28), cornerWidth: 0.07, cornerHeight: 0.07, transform: nil)
        ctx.addPath(bar); ctx.setFillColor(rgba(0xd6d8dc)); ctx.fillPath()
        ctx.setFillColor(rgba(0xffffff, 0.65)); ctx.fill(CGRect(x: -0.40, y: -0.07, width: 0.80, height: 0.06))
        ctx.addPath(bar); ctx.setStrokeColor(rgba(0x5c6066, 0.26)); ctx.setLineWidth(0.022); ctx.strokePath()
      } else {
        let topEdgeY: CGFloat = -0.20
        let backCrown = CGMutablePath()
        backCrown.move(to: CGPoint(x: -0.33, y: topEdgeY))
        backCrown.addLine(to: CGPoint(x: -0.33, y: -0.64))
        backCrown.addCurve(to: CGPoint(x: 0.33, y: -0.64), control1: CGPoint(x: -0.33, y: -1.12), control2: CGPoint(x: 0.33, y: -1.12))
        backCrown.addLine(to: CGPoint(x: 0.33, y: topEdgeY))

        let frontLoop = CGMutablePath()
        frontLoop.move(to: CGPoint(x: 0.33, y: topEdgeY - 0.02))
        frontLoop.addLine(to: CGPoint(x: 0.33, y: 0.72))
        frontLoop.addCurve(to: CGPoint(x: -0.19, y: 0.72), control1: CGPoint(x: 0.33, y: 1.12), control2: CGPoint(x: -0.19, y: 1.12))
        frontLoop.addLine(to: CGPoint(x: -0.19, y: -0.38))
        frontLoop.addCurve(to: CGPoint(x: 0.16, y: -0.38), control1: CGPoint(x: -0.19, y: -0.64), control2: CGPoint(x: 0.16, y: -0.64))
        frontLoop.addLine(to: CGPoint(x: 0.16, y: 0.48))

        ctx.setLineCap(.round); ctx.setLineJoin(.round)
        func strokeClean(_ p: CGPath) {
          ctx.saveGState()
          ctx.setShadow(offset: CGSize(width: dx * unit * 0.08, height: -dy * unit * 0.11), blur: max(0.8, unit * 0.11), color: rgba(0x2a2218, 0.15))
          ctx.addPath(p); ctx.setLineWidth(0.12); ctx.setStrokeColor(rgba(0xdfc48c)); ctx.strokePath()
          ctx.restoreGState()
          ctx.addPath(p); ctx.setLineWidth(0.125); ctx.setStrokeColor(rgba(0x927644, 0.34)); ctx.strokePath()
          ctx.addPath(p); ctx.setLineWidth(0.105); ctx.setStrokeColor(rgba(0xebd4a2)); ctx.strokePath()
          ctx.addPath(p); ctx.setLineWidth(0.032); ctx.setStrokeColor(rgba(0xfffdf4, 0.72)); ctx.strokePath()
        }
        ctx.saveGState()
        ctx.clip(to: CGRect(x: -1.2, y: -1.6, width: 2.4, height: topEdgeY + 1.6))
        strokeClean(backCrown)
        ctx.restoreGState()
        strokeClean(frontLoop)
      }
      return
    }

    // Classic Realistic `drawClamp` (wallMaterials.ts)
    if peg {
      let body = CGMutablePath()
      body.move(to: CGPoint(x: -0.40, y: -1.66))
      body.addLine(to: CGPoint(x: 0.40, y: -1.66))
      body.addQuadCurve(to: CGPoint(x: 0.46, y: -1.56), control: CGPoint(x: 0.46, y: -1.66))
      body.addLine(to: CGPoint(x: 0.45, y: -0.32))
      body.addLine(to: CGPoint(x: 0.39, y: -0.22))
      body.addLine(to: CGPoint(x: 0.39, y: 0.22))
      body.addLine(to: CGPoint(x: 0.43, y: 0.30))
      body.addLine(to: CGPoint(x: 0.38, y: 1.54))
      body.addQuadCurve(to: CGPoint(x: 0.28, y: 1.62), control: CGPoint(x: 0.37, y: 1.62))
      body.addLine(to: CGPoint(x: -0.28, y: 1.62))
      body.addQuadCurve(to: CGPoint(x: -0.38, y: 1.54), control: CGPoint(x: -0.37, y: 1.62))
      body.addLine(to: CGPoint(x: -0.43, y: 0.30))
      body.addLine(to: CGPoint(x: -0.39, y: 0.22))
      body.addLine(to: CGPoint(x: -0.39, y: -0.22))
      body.addLine(to: CGPoint(x: -0.45, y: -0.32))
      body.addLine(to: CGPoint(x: -0.46, y: -1.56))
      body.addQuadCurve(to: CGPoint(x: -0.40, y: -1.66), control: CGPoint(x: -0.46, y: -1.66))
      body.closeSubpath()

      // Dual-layer cast shadow
      ctx.saveGState()
      ctx.setShadow(offset: CGSize(width: dx * unit * 0.22, height: -dy * unit * 0.28), blur: max(1.5, unit * 0.26), color: rgba(0x2a1e12, 0.26))
      ctx.addPath(body); ctx.setFillColor(rgba(0xa6835a)); ctx.fillPath()
      ctx.setShadow(offset: CGSize(width: dx * unit * 0.05, height: -dy * unit * 0.07), blur: max(0.8, unit * 0.07), color: rgba(0x22180e, 0.20))
      ctx.addPath(body); ctx.fillPath()
      ctx.restoreGState()

      // Luminous Japanese hinoki wood grain + ergonomic sculpted shading
      ctx.saveGState()
      ctx.addPath(body); ctx.clip()
      grad(ctx, CGPoint(x: -0.46, y: 0), CGPoint(x: 0.46, y: 0), [
        (0.00, 0xb08b62, 1), (0.14, 0xeed5af, 1), (0.28, 0xfff3dc, 1), (0.43, 0xf7e3c2, 1),
        (0.57, 0xeed4aa, 1), (0.71, 0xdfbf90, 1), (0.86, 0xc39e72, 1), (1.00, 0x9a764e, 1),
      ])
      for i in 0..<22 {
        let gx = CGFloat(rng.next() * 0.84 - 0.42)
        let sway = CGFloat(rng.next() - 0.5) * 0.09
        ctx.setStrokeColor(i % 3 == 0 ? rgba(0xfffaec, 0.48) : rgba(0x744a26, 0.16))
        ctx.setLineWidth(CGFloat(0.009 + rng.next() * 0.018))
        ctx.move(to: CGPoint(x: gx, y: -1.68))
        ctx.addCurve(
          to: CGPoint(x: gx + sway * 0.3, y: 1.65),
          control1: CGPoint(x: gx + sway, y: -0.55),
          control2: CGPoint(x: gx - sway * 0.75, y: 0.65))
        ctx.strokePath()
      }
      ctx.setFillColor(rgba(0x6e4624, 0.20))
      for _ in 0..<24 {
        ctx.fill(CGRect(x: CGFloat(rng.next() * 0.76 - 0.38), y: CGFloat(rng.next() * 3.0 - 1.5), width: 0.016, height: CGFloat(0.045 + rng.next() * 0.07)))
      }
      grad(ctx, CGPoint(x: 0, y: -1.66), CGPoint(x: 0, y: 1.62), [
        (0.00, 0xfffcf0, 0.48), (0.16, 0xfff8e6, 0.08), (0.33, 0x704826, 0.16), (0.50, 0x422814, 0.28),
        (0.67, 0xfff2d8, 0.24), (0.84, 0xfff8e8, 0.06), (1.00, 0x684424, 0.24),
      ])
      let hollow = CGPath(roundedRect: CGRect(x: -0.32, y: -1.28, width: 0.64, height: 0.80), cornerWidth: 0.16, cornerHeight: 0.16, transform: nil)
      ctx.saveGState(); ctx.addPath(hollow); ctx.clip()
      grad(ctx, CGPoint(x: 0, y: -1.28), CGPoint(x: 0, y: -0.48), [
        (0.0, 0x5c3a1c, 0.12), (0.55, 0xfffaec, 0.18), (1.0, 0x5c3a1c, 0.06),
      ])
      ctx.restoreGState()
      ctx.setFillColor(rgba(0xfffaec, 0.54)); ctx.fill(CGRect(x: -0.37, y: -1.62, width: 0.055, height: 3.16))
      ctx.setFillColor(rgba(0x603e20, 0.22)); ctx.fill(CGRect(x: 0.32, y: -1.62, width: 0.065, height: 3.16))
      ctx.setFillColor(rgba(0xfffaec, 0.74)); ctx.fill(CGRect(x: -0.38, y: -1.64, width: 0.76, height: 0.045))
      ctx.setFillColor(rgba(0x54361c, 0.34)); ctx.fill(CGRect(x: -0.36, y: 1.54, width: 0.72, height: 0.08))
      ctx.restoreGState()

      ctx.addPath(body); ctx.setStrokeColor(rgba(0x624224, 0.26)); ctx.setLineWidth(0.024); ctx.strokePath()

      // Torsion spring pocket + stainless steel coils
      ctx.addPath(CGPath(roundedRect: CGRect(x: -0.42, y: -0.23, width: 0.84, height: 0.48), cornerWidth: 0.04, cornerHeight: 0.04, transform: nil))
      ctx.setFillColor(rgba(0x382618, 0.38)); ctx.fillPath()

      // Right side coil loop
      ctx.saveGState()
      ctx.addEllipse(in: CGRect(x: 0.46 - 0.095, y: -0.21, width: 0.19, height: 0.42)); ctx.clip()
      grad(ctx, CGPoint(x: 0.39, y: -0.18), CGPoint(x: 0.56, y: 0.18), [
        (0.0, 0x585652, 1), (0.25, 0xe2dfda, 1), (0.50, 0xffffff, 1), (0.75, 0x9a9790, 1), (1.0, 0x4a4844, 1),
      ])
      ctx.restoreGState()
      ctx.setFillColor(rgba(0x484540))
      ctx.fillEllipse(in: CGRect(x: 0.46 - 0.036, y: -0.095, width: 0.072, height: 0.19))

      // Left wire hook arm
      let hookPath = CGPath(roundedRect: CGRect(x: -0.51, y: -0.20, width: 0.11, height: 0.40), cornerWidth: 0.05, cornerHeight: 0.05, transform: nil)
      ctx.saveGState(); ctx.addPath(hookPath); ctx.clip()
      grad(ctx, CGPoint(x: -0.52, y: -0.18), CGPoint(x: -0.38, y: 0.18), [
        (0.0, 0x5c5a56, 1), (0.33, 0xece9e4, 1), (0.67, 0xa4a19a, 1), (1.0, 0x4e4c48, 1),
      ])
      ctx.restoreGState()

      for j in [-1.5 as CGFloat, -0.5, 0.5, 1.5] {
        ctx.saveGState()
        ctx.translateBy(x: 0, y: j * 0.106); ctx.rotate(by: -0.075)
        ctx.addPath(CGPath(roundedRect: CGRect(x: -0.48, y: -0.022, width: 0.96, height: 0.105), cornerWidth: 0.048, cornerHeight: 0.048, transform: nil))
        ctx.setFillColor(rgba(0x201a14, 0.34)); ctx.fillPath()
        let coil = CGPath(roundedRect: CGRect(x: -0.49, y: -0.050, width: 0.98, height: 0.098), cornerWidth: 0.048, cornerHeight: 0.048, transform: nil)
        ctx.saveGState(); ctx.addPath(coil); ctx.clip()
        grad(ctx, CGPoint(x: 0, y: -0.052), CGPoint(x: 0, y: 0.052), [
          (0.0, 0x666460, 1), (0.25, 0xdddad4, 1), (0.50, 0xffffff, 1), (0.75, 0xb2afa8, 1), (1.0, 0x5e5c58, 1),
        ])
        ctx.restoreGState()
        ctx.setFillColor(rgba(0xffffff, 0.82)); ctx.fill(CGRect(x: -0.42, y: -0.024, width: 0.84, height: 0.018))
        ctx.restoreGState()
      }
    } else {
      // 3D Tubular Vintage Champagne-Brass Paperclip wrapping OVER photo top edge!
      let topEdgeY: CGFloat = -0.20
      let backCrown = CGMutablePath()
      backCrown.move(to: CGPoint(x: -0.34, y: topEdgeY))
      backCrown.addLine(to: CGPoint(x: -0.34, y: -0.64))
      backCrown.addCurve(to: CGPoint(x: 0.34, y: -0.64), control1: CGPoint(x: -0.34, y: -1.16), control2: CGPoint(x: 0.34, y: -1.16))
      backCrown.addLine(to: CGPoint(x: 0.34, y: topEdgeY))

      let frontLoop = CGMutablePath()
      frontLoop.move(to: CGPoint(x: 0.34, y: topEdgeY - 0.14))
      frontLoop.addLine(to: CGPoint(x: 0.34, y: 0.74))
      frontLoop.addCurve(to: CGPoint(x: -0.20, y: 0.74), control1: CGPoint(x: 0.34, y: 1.16), control2: CGPoint(x: -0.20, y: 1.16))
      frontLoop.addLine(to: CGPoint(x: -0.20, y: -0.40))
      frontLoop.addCurve(to: CGPoint(x: 0.17, y: -0.40), control1: CGPoint(x: -0.20, y: -0.68), control2: CGPoint(x: 0.17, y: -0.68))
      frontLoop.addLine(to: CGPoint(x: 0.17, y: 0.50))

      ctx.setLineCap(.round); ctx.setLineJoin(.round)
      func strokeBrass(_ path: CGPath, elevated: Bool) {
        ctx.saveGState()
        ctx.setShadow(
          offset: CGSize(width: dx * unit * (elevated ? 0.20 : 0.11), height: -dy * unit * (elevated ? 0.25 : 0.14)),
          blur: max(1.0, unit * (elevated ? 0.20 : 0.12)),
          color: rgba(0x2a1e12, elevated ? 0.25 : 0.32))
        ctx.addPath(path); ctx.setLineWidth(0.146); ctx.setStrokeColor(rgba(0x84683e)); ctx.strokePath()
        ctx.restoreGState()

        ctx.addPath(path); ctx.setLineWidth(0.150); ctx.setStrokeColor(rgba(0x886b40)); ctx.strokePath()

        ctx.saveGState()
        ctx.addPath(path); ctx.setLineWidth(0.118); ctx.replacePathWithStrokedPath(); ctx.clip()
        grad(ctx, CGPoint(x: -0.34, y: -1.1), CGPoint(x: 0.36, y: 1.1), [
          (0.00, 0xcca866, 1), (0.14, 0xfff0bf, 1), (0.28, 0xb68f4e, 1), (0.43, 0xf8e4a4, 1),
          (0.57, 0xa88346, 1), (0.71, 0xf0dc9a, 1), (0.86, 0xfff5cc, 1), (1.00, 0xba9452, 1),
        ])
        ctx.restoreGState()

        ctx.saveGState()
        ctx.translateBy(x: -dx * 0.015, y: -dy * 0.015)
        ctx.addPath(path); ctx.setLineWidth(0.056); ctx.replacePathWithStrokedPath(); ctx.clip()
        grad(ctx, CGPoint(x: -0.34, y: -1.0), CGPoint(x: 0.34, y: 1.0), [
          (0.00, 0xfff9da, 1), (0.25, 0xe8c57b, 1), (0.50, 0xfffbe2, 1), (0.75, 0xdcb66a, 1), (1.00, 0xfff8d8, 1),
        ])
        ctx.restoreGState()

        ctx.saveGState()
        ctx.translateBy(x: -dx * 0.028, y: -dy * 0.028)
        ctx.addPath(path); ctx.setLineWidth(0.024); ctx.setStrokeColor(rgba(0xfffef4, 0.92)); ctx.strokePath()
        ctx.restoreGState()
      }

      ctx.saveGState()
      ctx.clip(to: CGRect(x: -1.2, y: -1.6, width: 2.4, height: topEdgeY + 1.6))
      strokeBrass(backCrown, elevated: true)
      ctx.restoreGState()

      ctx.setFillColor(rgba(0x2a1e12, 0.24))
      ctx.fillEllipse(in: CGRect(x: -0.34 - 0.11, y: topEdgeY + 0.02 - 0.04, width: 0.22, height: 0.08))
      strokeBrass(frontLoop, elevated: false)

      ctx.setFillColor(rgba(0x927240)); ctx.fillEllipse(in: CGRect(x: 0.17 - 0.066, y: 0.50 - 0.066, width: 0.132, height: 0.132))
      ctx.setFillColor(rgba(0xfff0be)); ctx.fillEllipse(in: CGRect(x: 0.155 - 0.036, y: 0.485 - 0.036, width: 0.072, height: 0.072))
    }
  }

  // MARK: - 4. Editorial Moodboard Fasteners (Wire Paperclip, Enamel Magnet, Folded Tape, Photo Corners)

  /// Matte-black architectural wire paperclip clipped across top corner (`drawWirePaperclip`).
  static func drawWirePaperclip(
    in ctx: CGContext, size: CGSize, unit: CGFloat, lightAngleDeg: Double, minimal: Bool
  ) {
    let ang = lightAngleDeg * .pi / 180.0
    let dx = CGFloat(cos(ang)), dy = CGFloat(sin(ang))
    ctx.saveGState()
    defer { ctx.restoreGState() }
    ctx.translateBy(x: size.width * 0.5, y: size.height * 0.5)
    ctx.scaleBy(x: unit, y: unit)

    let edgeY: CGFloat = -0.22
    let backLoop = CGMutablePath()
    backLoop.move(to: CGPoint(x: -0.32, y: edgeY))
    backLoop.addLine(to: CGPoint(x: -0.32, y: -0.78))
    backLoop.addCurve(to: CGPoint(x: 0.32, y: -0.78), control1: CGPoint(x: -0.32, y: -1.28), control2: CGPoint(x: 0.32, y: -1.28))
    backLoop.addLine(to: CGPoint(x: 0.32, y: edgeY))

    let frontLoop = CGMutablePath()
    frontLoop.move(to: CGPoint(x: 0.32, y: edgeY - 0.02))
    frontLoop.addLine(to: CGPoint(x: 0.32, y: 0.78))
    frontLoop.addCurve(to: CGPoint(x: -0.22, y: 0.78), control1: CGPoint(x: 0.32, y: 1.24), control2: CGPoint(x: -0.22, y: 1.24))
    frontLoop.addLine(to: CGPoint(x: -0.22, y: -0.44))
    frontLoop.addCurve(to: CGPoint(x: 0.14, y: -0.44), control1: CGPoint(x: -0.22, y: -0.74), control2: CGPoint(x: 0.14, y: -0.74))
    frontLoop.addLine(to: CGPoint(x: 0.14, y: 0.46))

    ctx.setLineCap(.round); ctx.setLineJoin(.round)
    func paintWire(_ p: CGPath, shadow: Bool) {
      if shadow {
        ctx.saveGState()
        ctx.setShadow(
          offset: CGSize(width: dx * unit * 0.12, height: -dy * unit * 0.16),
          blur: max(0.8, unit * (minimal ? 0.12 : 0.18)),
          color: minimal ? rgba(0x1a1816, 0.16) : rgba(0x141210, 0.34))
        ctx.addPath(p); ctx.setLineWidth(0.122); ctx.setStrokeColor(rgba(0x1e1d1c)); ctx.strokePath()
        ctx.restoreGState()
      }
      ctx.addPath(p); ctx.setLineWidth(0.122); ctx.setStrokeColor(rgba(minimal ? 0x292826 : 0x1e1d1b)); ctx.strokePath()
      if !minimal {
        ctx.saveGState()
        ctx.translateBy(x: -0.02, y: -0.02)
        ctx.addPath(p); ctx.setLineWidth(0.032); ctx.setStrokeColor(rgba(0xfffcf8, 0.34)); ctx.strokePath()
        ctx.restoreGState()
      }
    }
    ctx.saveGState()
    ctx.clip(to: CGRect(x: -1.4, y: -1.8, width: 2.8, height: edgeY + 1.8))
    paintWire(backLoop, shadow: false)
    ctx.restoreGState()
    paintWire(frontLoop, shadow: true)
  }

  /// Glossy ceramic-white enamel magnet dot (`drawEnamelMagnet`).
  static func drawEnamelMagnet(
    in ctx: CGContext, size: CGSize, radius r: CGFloat, lightAngleDeg: Double, minimal: Bool
  ) {
    let ang = lightAngleDeg * .pi / 180.0
    let dx = CGFloat(cos(ang)), dy = CGFloat(sin(ang))
    ctx.saveGState()
    defer { ctx.restoreGState() }
    ctx.translateBy(x: size.width * 0.5, y: size.height * 0.5)

    // 1. Grounded drop shadow
    ctx.saveGState()
    ctx.setShadow(
      offset: CGSize(width: dx * r * 0.24, height: -dy * r * 0.34),
      blur: max(1.2, r * (minimal ? 0.32 : 0.44)),
      color: minimal ? rgba(0x221e1a, 0.18) : rgba(0x1c1814, 0.32))
    ctx.setFillColor(rgba(0xeae7e0))
    ctx.fillEllipse(in: CGRect(x: -r, y: -r, width: r * 2, height: r * 2))
    ctx.restoreGState()

    // 2. 2mm bevel wall
    ctx.saveGState()
    ctx.addEllipse(in: CGRect(x: -r, y: -r, width: r * 2, height: r * 2)); ctx.clip()
    grad(ctx, CGPoint(x: -dx * r, y: -dy * r), CGPoint(x: dx * r, y: dy * r), [
      (0.0, 0xffffff, 1), (0.55, 0xe4e2dc, 1), (1.0, 0xa5a29b, 1),
    ])
    ctx.restoreGState()

    // 3. Smooth porcelain dome face
    let faceR = r * 0.89
    radial(ctx, CGPoint(x: -dx * faceR * 0.36, y: -dy * faceR * 0.36), faceR * 0.05, .zero, faceR, [
      (0.0, 0xffffff, 1), (0.58, 0xf9f8f5, 1), (0.88, 0xeceae4, 1), (1.0, 0xdcd9d1, 1),
    ])

    if !minimal {
      ctx.setStrokeColor(rgba(0xffffff, 0.88))
      ctx.setLineWidth(max(0.6, r * 0.08)); ctx.setLineCap(.round)
      let hi = atan2(-dy, -dx)
      ctx.addArc(center: .zero, radius: faceR * 0.72, startAngle: hi - 0.65, endAngle: hi + 0.65, clockwise: false)
      ctx.strokePath()
    }
    ctx.setStrokeColor(rgba(0x544e48, 0.18)); ctx.setLineWidth(max(0.5, r * 0.05))
    ctx.strokeEllipse(in: CGRect(x: -r, y: -r, width: r * 2, height: r * 2))
  }

  /// Folded-corner lifted masking tape strip (`drawFoldedTape`).
  static func drawFoldedTape(
    in ctx: CGContext, size: CGSize, width tw: CGFloat, height th: CGFloat,
    colorHex: Int, minimal: Bool, mirror: Bool
  ) {
    let tapeCol = colorHex == 0xe8c6c0 ? 0xe4dec9 : colorHex
    ctx.saveGState()
    defer { ctx.restoreGState() }
    ctx.translateBy(x: size.width * 0.5, y: size.height * 0.5)
    if mirror { ctx.scaleBy(x: -1, y: 1) }

    let hw = tw * 0.5, hh = th * 0.5
    let foldY = -hh * 0.18
    let mainBody = CGMutablePath()
    mainBody.move(to: CGPoint(x: -hw, y: -hh))
    mainBody.addLine(to: CGPoint(x: hw, y: -hh + tw * 0.14))
    mainBody.addLine(to: CGPoint(x: hw, y: hh))
    mainBody.addLine(to: CGPoint(x: -hw * 0.96, y: hh - tw * 0.08))
    mainBody.closeSubpath()

    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: tw * 0.05, height: -tw * 0.09), blur: max(1.0, tw * 0.18), color: rgba(0x2a2218, 0.16))
    ctx.addPath(mainBody); ctx.setFillColor(rgba(tapeCol, minimal ? 0.78 : 0.74)); ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState(); ctx.addPath(mainBody); ctx.clip()
    grad(ctx, CGPoint(x: -hw, y: -hh), CGPoint(x: hw, y: hh), [
      (0.0, 0xfffef8, 0.28), (0.52, 0xfffdf6, 0.04), (1.0, 0x5c4c38, 0.08),
    ])
    ctx.restoreGState()

    // Crease shadow under folded ear
    let flapShadow = CGMutablePath()
    flapShadow.move(to: CGPoint(x: -hw * 0.85, y: -hh + tw * 0.22))
    flapShadow.addLine(to: CGPoint(x: hw * 1.12, y: foldY + tw * 0.12))
    flapShadow.addLine(to: CGPoint(x: hw * 0.96, y: foldY + tw * 0.52))
    flapShadow.addLine(to: CGPoint(x: -hw * 0.82, y: foldY + tw * 0.24))
    flapShadow.closeSubpath()
    ctx.addPath(flapShadow); ctx.setFillColor(rgba(0x362c20, 0.16)); ctx.fillPath()

    // Folded-over upper ear
    let flap = CGMutablePath()
    flap.move(to: CGPoint(x: -hw * 0.92, y: -hh + tw * 0.12))
    flap.addLine(to: CGPoint(x: hw * 1.02, y: -hh + tw * 0.14))
    flap.addLine(to: CGPoint(x: hw * 0.98, y: foldY + tw * 0.14))
    flap.addLine(to: CGPoint(x: -hw * 0.88, y: foldY + tw * 0.36))
    flap.closeSubpath()
    ctx.saveGState(); ctx.addPath(flap); ctx.clip()
    grad(ctx, CGPoint(x: -hw, y: -hh), CGPoint(x: hw, y: foldY + tw * 0.25), [
      (0.0, tapeCol, 0.94), (0.55, 0xfffdf7, 0.88), (1.0, tapeCol, 0.82),
    ])
    ctx.restoreGState()

    // Bright fold ridge highlight
    ctx.setStrokeColor(rgba(0xfffffc, 0.78)); ctx.setLineWidth(max(0.6, tw * 0.045))
    ctx.move(to: CGPoint(x: -hw * 0.88, y: foldY + tw * 0.36))
    ctx.addLine(to: CGPoint(x: hw * 0.98, y: foldY + tw * 0.14))
    ctx.strokePath()

    ctx.addPath(mainBody); ctx.setStrokeColor(rgba(0x544838, 0.14)); ctx.setLineWidth(max(0.4, tw * 0.022)); ctx.strokePath()
  }

  /// Renders ONE archival photo corner pocket (`corner`: 0=TL, 1=TR, 2=BL, 3=BR).
  /// The photo's corner vertex lies at `(originX, originY)` inset by `0.24 * size` from the outer corner.
  static func drawPhotoCorner(
    in ctx: CGContext, size: CGFloat, corner: Int, colorHex: Int,
    lightAngleDeg: Double, minimal: Bool, seed: UInt32
  ) {
    let sx: CGFloat = (corner == 1 || corner == 3) ? -1 : 1
    let sy: CGFloat = (corner == 2 || corner == 3) ? -1 : 1
    let ang = lightAngleDeg * .pi / 180.0
    let dx = CGFloat(cos(ang)), dy = CGFloat(sin(ang))
    let s = size * 0.62
    let ox = sx > 0 ? size * 0.24 : size * 0.76
    let oy = sy > 0 ? size * 0.24 : size * 0.76

    ctx.saveGState()
    defer { ctx.restoreGState() }
    ctx.translateBy(x: ox, y: oy)
    ctx.scaleBy(x: sx, y: sy)

    if minimal {
      let baseHex = colorHex == 0xe8c6c0 ? 0xefe8da : colorHex
      let pad = s * 0.04
      let tri = CGMutablePath()
      tri.move(to: CGPoint(x: -pad, y: -pad))
      tri.addLine(to: CGPoint(x: s, y: -pad))
      tri.addLine(to: CGPoint(x: -pad, y: s))
      tri.closeSubpath()

      ctx.saveGState()
      ctx.setShadow(
        offset: CGSize(width: dx * s * 0.03, height: -dy * s * 0.045),
        blur: max(1.0, s * 0.10), color: rgba(0x2a241c, 0.11))
      ctx.addPath(tri); ctx.setFillColor(rgba(baseHex)); ctx.fillPath()
      ctx.restoreGState()

      ctx.saveGState(); ctx.addPath(tri); ctx.clip()
      grad(ctx, CGPoint(x: -pad, y: -pad), CGPoint(x: s * 0.55, y: s * 0.55), [
        (0.0, 0xfffefa, 0.22), (1.0, 0x5c4e3e, 0.06),
      ])
      ctx.restoreGState()
      ctx.addPath(tri); ctx.setStrokeColor(rgba(0x605242, 0.14)); ctx.setLineWidth(max(0.5, s * 0.024)); ctx.strokePath()
      return
    }

    // Classic Realistic `drawArchivalPhotoCorners`
    let baseHex = colorHex == 0xe8c6c0 ? 0xe6dac6 : colorHex
    let br = min(255, ((baseHex >> 16) & 255) + 24)
    let bg = min(255, ((baseHex >> 8) & 255) + 22)
    let bb = min(255, (baseHex & 255) + 18)
    let tabHex = (br << 16) | (bg << 8) | bb
    var rng = DemoRNG(seed ^ 0xc0a4_e500 ^ UInt32(corner * 73))

    // 1. Translucent gummed backing tab peeking outside corner
    let tabOut = s * 0.14
    let tab = CGMutablePath()
    tab.move(to: CGPoint(x: -tabOut, y: -tabOut))
    tab.addLine(to: CGPoint(x: s * 0.72, y: -tabOut))
    tab.addLine(to: CGPoint(x: -tabOut, y: s * 0.72))
    tab.closeSubpath()
    ctx.addPath(tab); ctx.setFillColor(rgba(tabHex, 0.46)); ctx.fillPath()

    // 2. Pocket-lip shadow cast onto photo corner
    ctx.setStrokeColor(rgba(0x221a12, 0.22)); ctx.setLineWidth(max(1.2, s * 0.075))
    ctx.move(to: CGPoint(x: s + s * 0.03, y: -s * 0.02))
    ctx.addLine(to: CGPoint(x: -s * 0.02, y: s + s * 0.03))
    ctx.strokePath()

    // 3. Main folded archival pocket silhouette
    let pad = s * 0.06
    let pocket = CGMutablePath()
    pocket.move(to: CGPoint(x: -pad, y: -pad))
    pocket.addLine(to: CGPoint(x: s, y: -pad))
    pocket.addLine(to: CGPoint(x: s, y: s * 0.04))
    pocket.addLine(to: CGPoint(x: s * 0.04, y: s))
    pocket.addLine(to: CGPoint(x: -pad, y: s))
    pocket.closeSubpath()

    ctx.saveGState()
    ctx.setShadow(
      offset: CGSize(width: dx * s * 0.05, height: -dy * s * 0.07),
      blur: max(1.2, s * 0.13), color: rgba(0x241c14, 0.22))
    ctx.addPath(pocket); ctx.setFillColor(rgba(baseHex)); ctx.fillPath()
    ctx.restoreGState()

    // 4. Folded pocket directional bevel & linen micro-grain
    ctx.saveGState(); ctx.addPath(pocket); ctx.clip()
    grad(ctx, CGPoint(x: -pad, y: -pad), CGPoint(x: s * 0.52, y: s * 0.52), [
      (0.00, 0x624e38, 0.13), (0.32, 0xfffdf8, 0.22), (0.76, 0xfffefa, 0.34),
      (0.92, 0x544230, 0.16), (1.00, 0xfffefa, 0.74),
    ])
    for i in 0..<18 {
      let fx = CGFloat(rng.next()) * s * 0.85
      let fy = CGFloat(rng.next()) * (s * 0.85 - fx)
      ctx.setFillColor(i % 2 == 1 ? rgba(0x544434, 0.07) : rgba(0xfffefa, 0.28))
      ctx.fill(CGRect(x: fx, y: fy, width: max(0.7, s * 0.06), height: max(0.5, s * 0.025)))
    }
    let ins = s * 0.16
    ctx.setStrokeColor(rgba(0x544230, 0.20)); ctx.setLineWidth(max(0.5, s * 0.026))
    ctx.move(to: CGPoint(x: s - ins, y: -pad)); ctx.addLine(to: CGPoint(x: -pad, y: s - ins)); ctx.strokePath()
    ctx.setStrokeColor(rgba(0xfffefa, 0.54)); ctx.setLineWidth(max(0.45, s * 0.022))
    ctx.move(to: CGPoint(x: s - ins + s * 0.025, y: -pad)); ctx.addLine(to: CGPoint(x: -pad, y: s - ins + s * 0.025)); ctx.strokePath()
    ctx.setStrokeColor(rgba(0xfffef8, 0.78)); ctx.setLineWidth(max(0.6, s * 0.036))
    ctx.move(to: CGPoint(x: s, y: s * 0.02)); ctx.addLine(to: CGPoint(x: s * 0.02, y: s)); ctx.strokePath()
    ctx.restoreGState()

    ctx.addPath(pocket); ctx.setStrokeColor(rgba(0x4e3e2e, 0.18)); ctx.setLineWidth(max(0.5, s * 0.026)); ctx.strokePath()
  }
}

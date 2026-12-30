import Composition
import Core
import CoreGraphics
import Foundation
import Metal

extension Press {
  func wallOrnaments(_ p: Project, _ scene: Spread) {
    let v = p.craft
    if p.decor.mount == 2 { editorial(p, scene.size) }
    if p.stock.seal {
      for corner in v.sealCorner == 4 ? [0, 3] : [v.sealCorner] { journey(scene, v, corner) }
    }
    if v.signature > 0 { year(v, scene) }
    if v.surround != .none { surround(v, scene.bounds, seed: p.seed) }
  }

  /// 1:1 CoreGraphics port of Demo `editorialBoardArt.ts` (`drawTornCottonNoteArt`,
  /// `drawBotanicalSprigArt`, `drawHandwrittenTagArt`) for Mount Mode 2 (手账编辑板).
  private func editorial(_ p: Project, _ size: CGSize) {
    let w = size.width
    let h = size.height
    let unit = min(w, h)
    let cs = CGColorSpace(name: CGColorSpace.sRGB)!
    let px = hypot(c.ctm.a, c.ctm.b)

    if p.craft.scrap {
      let sw = unit * 0.265
      let sh = sw * 0.72
      let cx = w * 0.50
      let cy = h * 0.51
      c.saveGState()
      c.translateBy(x: cx, y: cy)
      c.rotate(by: -5.0 * .pi / 180.0)
      c.translateBy(x: -sw * 0.5, y: -sh * 0.5)

      // Hand-torn handmade cotton-rag paper contour with torn upper-left diagonal fiber edge
      var rng = DemoRNG(UInt32(truncatingIfNeeded: p.seed ^ 0x7094a3))
      let s = min(sw, sh)
      var pts: [CGPoint] = []
      func addEdge(_ x0: Double, _ y0: Double, _ x1: Double, _ y1: Double, _ rough: Double, _ segs: Int) {
        let dx = x1 - x0, dy = y1 - y0
        let len = max(1, hypot(dx, dy))
        let nx = -dy / len, ny = dx / len
        for i in 0..<segs {
          let t = Double(i) / Double(segs)
          let wave = i == 0 ? 0.0 : (rng.next() - 0.5) * 2 * rough * s + sin(t * .pi * 5 + rng.next()) * rough * s * 0.4
          pts.append(CGPoint(x: x0 + dx * t + nx * wave, y: y0 + dy * t + ny * wave))
        }
      }
      addEdge(sw * 0.04, sh * 0.24, sw * 0.34, sh * 0.03, 0.024, 18)
      addEdge(sw * 0.34, sh * 0.03, sw * 0.98, sh * 0.05, 0.010, 16)
      addEdge(sw * 0.98, sh * 0.05, sw * 0.97, sh * 0.97, 0.008, 16)
      addEdge(sw * 0.97, sh * 0.97, sw * 0.04, sh * 0.96, 0.009, 18)
      addEdge(sw * 0.04, sh * 0.96, sw * 0.04, sh * 0.24, 0.011, 14)
      let torn = CGMutablePath()
      if let first = pts.first {
        torn.move(to: first)
        for pt in pts.dropFirst() { torn.addLine(to: pt) }
        torn.closeSubpath()
      }

      c.saveGState()
      c.setShadow(
        offset: CGSize(width: s * 0.012 * px, height: -s * 0.022 * px),
        blur: max(3, s * 0.055 * px), color: color(0x221e1a, 0.14))
      c.addPath(torn); c.setFillColor(color(0xe6ecef)); c.fillPath()
      c.restoreGState()

      c.saveGState()
      c.addPath(torn); c.clip()
      if let wash = CGGradient(
        colorsSpace: cs,
        colors: [color(0xe6ecef, 1), color(0xe6ecef, 0.96), color(0xdce2e6, 1)] as CFArray,
        locations: [0, 0.55, 1])
      {
        c.drawLinearGradient(
          wash, start: .zero, end: CGPoint(x: sw, y: sh),
          options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
      }
      var fRng = DemoRNG(UInt32(truncatingIfNeeded: p.seed ^ 0x19a2f))
      for _ in 0..<120 {
        let fx = fRng.next() * sw, fy = fRng.next() * sh
        let fl = s * (0.015 + fRng.next() * 0.032), fa = fRng.next() * .pi * 2
        c.setStrokeColor(fRng.next() > 0.5 ? color(0xffffff, 0.22) : color(0x3c424a, 0.055))
        c.setLineWidth(max(0.4, s * 0.0022))
        c.move(to: CGPoint(x: fx, y: fy))
        c.addLine(to: CGPoint(x: fx + cos(fa) * fl, y: fy + sin(fa) * fl))
        c.strokePath()
      }
      c.restoreGState()

      // Fuzzy white deckle cotton fiber edge
      c.addPath(torn); c.setLineJoin(.round)
      c.setStrokeColor(color(0xfffffd, 0.78)); c.setLineWidth(max(1.0, s * 0.014)); c.strokePath()
      c.addPath(torn)
      c.setStrokeColor(color(0x484e56, 0.12)); c.setLineWidth(max(0.45, s * 0.0028)); c.strokePath()

      let rawQuote = p.finish.quote.trimmingCharacters(in: .whitespacesAndNewlines)
      let lines = (rawQuote.isEmpty ? "LIVE IN\nTHE MOMENT" : rawQuote)
        .components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
      let lineH = min(sh * 0.17, sw * 0.12)
      let startY = sh * 0.52 - Double(lines.count) * lineH * 0.5
      let face = p.craft.titleFont != "Georgia" ? p.craft.titleFont : "AvenirNext-Regular"
      var noteStyle = p.craft
      noteStyle.tracking = max(0.18, p.craft.tracking)
      for (idx, ln) in lines.enumerated() {
        text(
          ln, CGRect(x: sw * 0.12, y: startY + Double(idx) * lineH, width: sw * 0.80, height: lineH * 0.92),
          0x25292e, face, 0.78, style: noteStyle)
      }
      c.restoreGState()
    }

    if p.finish.botanical {
      let bw = unit * 0.12
      let bh = bw * 1.48
      let s = min(bw, bh)
      c.saveGState()
      c.translateBy(x: w * 0.625, y: h * 0.49)
      c.rotate(by: 16.0 * .pi / 180.0)
      c.translateBy(x: -bw * 0.5, y: -bh * 0.5)

      func drawSprig(shadow: Bool) {
        var rng = DemoRNG(UInt32(truncatingIfNeeded: p.seed ^ 0x5f104a))
        c.saveGState()
        if shadow { c.translateBy(x: s * 0.022, y: s * 0.032) }
        func branch(_ x0: Double, _ y0: Double, _ cx: Double, _ cy: Double, _ x1: Double, _ y1: Double, _ thick: Double) {
          c.setStrokeColor(shadow ? color(0x241e16, 0.16) : color(0x5b5342))
          c.setLineWidth(max(0.6, thick)); c.setLineCap(.round)
          c.move(to: CGPoint(x: x0, y: y0))
          c.addQuadCurve(to: CGPoint(x: x1, y: y1), control: CGPoint(x: cx, y: cy))
          c.strokePath()
        }
        branch(bw * 0.58, bh * 0.94, bw * 0.52, bh * 0.48, bw * 0.68, bh * 0.14, s * 0.015)
        let sub: [(Double, Double, Double, Double, Double, Double, Double)] = [
          (0.54, 0.62, 0.40, 0.44, 0.22, 0.28, 0.010),
          (0.53, 0.50, 0.46, 0.30, 0.36, 0.15, 0.009),
          (0.56, 0.44, 0.72, 0.34, 0.86, 0.22, 0.009),
          (0.58, 0.32, 0.70, 0.24, 0.80, 0.12, 0.008),
          (0.43, 0.42, 0.28, 0.36, 0.14, 0.33, 0.007),
          (0.55, 0.55, 0.68, 0.48, 0.82, 0.40, 0.0075),
          (0.48, 0.34, 0.42, 0.22, 0.49, 0.09, 0.007),
          (0.62, 0.26, 0.58, 0.16, 0.64, 0.07, 0.0065),
        ]
        for b in sub { branch(bw * b.0, bh * b.1, bw * b.2, bh * b.3, bw * b.4, bh * b.5, s * b.6) }

        for (lx, ly, ang, len) in [(0.54, 0.66, -0.75, 0.14), (0.56, 0.58, 0.62, 0.12), (0.44, 0.46, -1.15, 0.10)] {
          c.saveGState()
          c.translateBy(x: bw * lx, y: bh * ly); c.rotate(by: ang)
          let l = s * len
          c.setFillColor(shadow ? color(0x241e16, 0.13) : color(0x716a54))
          c.beginPath()
          c.move(to: .zero)
          c.addQuadCurve(to: CGPoint(x: l, y: 0), control: CGPoint(x: l * 0.45, y: -l * 0.16))
          c.addQuadCurve(to: .zero, control: CGPoint(x: l * 0.45, y: l * 0.16))
          c.closePath(); c.fillPath()
          c.restoreGState()
        }

        let tips: [(Double, Double, Int)] = [
          (0.22, 0.28, 7), (0.14, 0.33, 5), (0.36, 0.15, 8), (0.49, 0.09, 6),
          (0.64, 0.07, 6), (0.68, 0.14, 7), (0.80, 0.12, 7), (0.86, 0.22, 8),
          (0.82, 0.40, 5), (0.32, 0.26, 5), (0.54, 0.21, 6), (0.72, 0.29, 6),
        ]
        for (txN, tyN, count) in tips {
          let tx = bw * txN, ty = bh * tyN
          for k in 0..<count {
            let a = Double(k) / Double(count) * .pi * 2 + rng.next() * 0.6
            let dist = s * (0.012 + rng.next() * 0.052)
            let fx = tx + cos(a) * dist, fy = ty + sin(a) * dist
            let fr = s * (0.016 + rng.next() * 0.016)
            c.setStrokeColor(shadow ? color(0x241e16, 0.12) : color(0x6c6450))
            c.setLineWidth(max(0.45, s * 0.004))
            c.move(to: CGPoint(x: tx, y: ty)); c.addLine(to: CGPoint(x: fx, y: fy)); c.strokePath()
            if shadow {
              c.setFillColor(color(0x221c14, 0.14))
              c.fillEllipse(in: CGRect(x: fx - fr * 1.15, y: fy - fr * 1.15, width: fr * 2.3, height: fr * 2.3))
            } else {
              c.setFillColor(color(0x6e634d))
              c.fillEllipse(in: CGRect(x: fx - fr * 0.58, y: fy + fr * 0.35 - fr * 0.58, width: fr * 1.16, height: fr * 1.16))
              for pt in 0..<5 {
                let pa = Double(pt) / 5.0 * .pi * 2 + rng.next() * 0.3
                c.saveGState()
                c.translateBy(x: fx + cos(pa) * fr * 0.52, y: fy + sin(pa) * fr * 0.52)
                c.rotate(by: pa)
                c.setFillColor(color(pt % 2 == 0 ? 0xf7f3e9 : 0xede6d6))
                c.fillEllipse(in: CGRect(x: -fr * 0.54, y: -fr * 0.36, width: fr * 1.08, height: fr * 0.72))
                c.restoreGState()
              }
              c.setFillColor(color(0xa8946e))
              c.fillEllipse(in: CGRect(x: fx - fr * 0.24, y: fy - fr * 0.24, width: fr * 0.48, height: fr * 0.48))
            }
          }
        }
        c.restoreGState()
      }

      drawSprig(shadow: true)
      drawSprig(shadow: false)

      // Semi-transparent frosted vellum tape holding lower stem onto board
      let tw = bw * 0.44, th = bh * 0.22
      c.saveGState()
      c.translateBy(x: bw * 0.55, y: bh * 0.72); c.rotate(by: -0.08)
      let tp = CGPath(roundedRect: CGRect(x: -tw * 0.5, y: -th * 0.5, width: tw, height: th), cornerWidth: 1.5, cornerHeight: 1.5, transform: nil)
      c.addPath(tp); c.setFillColor(color(0xeae5da, 0.58)); c.fillPath()
      c.saveGState(); c.addPath(tp); c.clip()
      if let tg = CGGradient(
        colorsSpace: cs,
        colors: [color(0xfffffc, 0.34), color(0xfffffc, 0.06), color(0x50483e, 0.08), color(0xfffef8, 0.22)] as CFArray,
        locations: [0, 0.45, 0.55, 1])
      {
        c.drawLinearGradient(
          tg, start: CGPoint(x: -tw * 0.5, y: -th * 0.5), end: CGPoint(x: tw * 0.5, y: th * 0.5),
          options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
      }
      c.restoreGState()
      c.addPath(tp); c.setStrokeColor(color(0xfffffc, 0.45)); c.setLineWidth(max(0.5, s * 0.004)); c.strokePath()
      c.restoreGState()
      c.restoreGState()
    }

    if !p.craft.tag.trimmingCharacters(in: .whitespaces).isEmpty {
      let tw = unit * 0.145
      let th = tw * 0.42
      c.saveGState()
      c.translateBy(x: w * 0.53, y: h * 0.593)
      c.rotate(by: -0.035)
      text(
        p.craft.tag, CGRect(x: -tw * 0.5, y: -th * 0.5, width: tw, height: th * 0.74),
        0x2b2825, "SnellRoundhand", 0.85, alpha: 0.88)
      c.setStrokeColor(color(0x2b2825, 0.42))
      c.setLineWidth(max(0.7, th * 0.028)); c.setLineCap(.round)
      c.move(to: CGPoint(x: -tw * 0.30, y: th * 0.28))
      c.addQuadCurve(to: CGPoint(x: tw * 0.32, y: th * 0.22), control: CGPoint(x: tw * 0.02, y: th * 0.19))
      c.strokePath()
      c.restoreGState()
    }
  }

  func year(_ v: WallCraft, _ scene: Spread) {
    let w = scene.size.width
    let h = scene.size.height
    let s = min(w, h)
    let width = s * 0.31 * v.signatureScale
    let height = width * 0.4
    let x = [
      w / 2, w / 2, w - width / 2 - s * (v.inset + 0.025), w / 2, width / 2 + s * (v.inset + 0.025),
    ][v.position]
    let inset = height / 2 + s * (v.inset + 0.022)
    let y = [inset, h / 2, h - inset, h - inset, inset][v.position]
    c.saveGState()
    defer { c.restoreGState() }
    c.translateBy(x: x, y: y)
    if v.signature == 2 {
      let px = hypot(c.ctm.a, c.ctm.b)
      c.saveGState()
      c.setShadow(
        offset: CGSize(width: 0, height: -height * 0.03 * px), blur: height * 0.12 * px,
        color: color(0x281e14, 0.18))
      c.setFillColor(color(0xfefbf2, 0.96))
      c.fill(CGRect(x: -width / 2, y: -height / 2, width: width, height: height))
      c.restoreGState()
      c.setStrokeColor(color(v.signatureInk, 0.18))
      c.setLineWidth(max(0.8, height * 0.008))
      c.stroke(CGRect(x: -width / 2, y: -height / 2, width: width, height: height))
    } else if v.signature == 3 {
      // Demo vermilion square Japanese chop seal (`余白`) alongside title
      let sealS = height * 0.44
      let sx = -width * 0.48
      let sy = -sealS * 0.56
      c.setStrokeColor(color(0xb23e2e, 0.92))
      c.setLineWidth(max(1.4, sealS * 0.07))
      c.stroke(CGRect(x: sx, y: sy, width: sealS, height: sealS))
      text(
        "余白", CGRect(x: sx, y: sy + sealS * 0.08, width: sealS, height: sealS * 0.84),
        0xb23e2e, "HiraMinProN-W6", 0.56, alpha: 0.94)
      c.translateBy(x: sealS * 0.52, y: 0)
    }
    let box = CGRect(x: -width * 0.38, y: -height * 0.4, width: width * 0.76, height: height * 0.46)
    text(v.year, box, v.signatureInk, v.signatureFont, 0.86)
    text(
      v.subhead, CGRect(x: box.minX, y: height * 0.05, width: box.width, height: height * 0.18),
      v.signatureInk, v.signatureFont, 0.68, alpha: 0.78)
    if v.statistics {
      let line =
        v.customStats.isEmpty
        ? "\(scene.cards.count) FRAMES   ·   \(Set(scene.cards.map{$0.asset.month}).subtracting([0]).count) MONTHS"
        : v.customStats
      text(
        line, CGRect(x: box.minX, y: height * 0.24, width: box.width, height: height * 0.14),
        v.signatureInk, "Menlo", 0.68, alpha: 0.64)
    }
  }

  /// 1:1 port of Demo's `drawPhysicalCanvasOuterFrame` (`physicalFrames.ts:2327-2526`):
  /// 45°-mitered architectural mouldings (oak, walnut, champagne, matteBlack), textured cotton matboard,
  /// 45° bevel-cut inner aperture, hand-filed darkroom `filmMask`, letterpress `paperBorder`, double French keyline.
  func surround(_ v: WallCraft, _ bounds: CGRect, seed: UInt64) {
    let W = bounds.width
    let H = bounds.height
    let inset = min(W, H) * v.inset
    guard inset > 0.5 else { return }
    let isFramed = [Surround.oak, .walnut, .gold, .black].contains(v.surround)
    let outerBand = isFramed ? inset * 0.42 : 0
    let lightAngle = 132.0 * .pi / 180.0
    let cs = CGColorSpace(name: CGColorSpace.sRGB)!

    c.saveGState()
    defer { c.restoreGState() }

    // Clip to outer frame band excluding central artwork window
    c.saveGState()
    let bandPath = CGMutablePath()
    bandPath.addRect(bounds)
    bandPath.addRect(bounds.insetBy(dx: inset, dy: inset))
    c.addPath(bandPath)
    c.clip(using: .evenOdd)

    if v.surround == .film {
      c.setFillColor(color(0x1b1a18))
      c.fill(bounds)
      if let sheen = CGGradient(
        colorsSpace: cs,
        colors: [color(0xfffaf0, 0.05), color(0x000000, 0), color(0x000000, 0.22)] as CFArray,
        locations: [0, 0.5, 1])
      {
        c.drawLinearGradient(
          sheen, start: .zero, end: CGPoint(x: W, y: H),
          options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
      }
      var rng = DemoRNG(UInt32(truncatingIfNeeded: seed ^ 0xf11a))
      for i in 0..<240 {
        let x = rng.next() * W
        let y = rng.next() * H
        if x > inset && x < W - inset && y > inset && y < H - inset { continue }
        c.setFillColor(i % 2 == 1 ? color(0xfffaf2, 0.045) : color(0x000000, 0.24))
        let sz = max(1.2, inset * 0.025)
        c.fill(CGRect(x: x, y: y, width: sz, height: sz))
      }
    } else {
      let matHex = v.surround == .paper ? 0xfcf9f2 : 0xfaf7f0
      c.setFillColor(color(matHex))
      c.fill(bounds)
      // Subtle cold-press cotton rag matboard tooth
      var rng = DemoRNG(UInt32(truncatingIfNeeded: seed ^ 0x6a11))
      let specks = min(500, max(120, Int((W + H) * 0.14)))
      for i in 0..<specks {
        let x = rng.next() * W
        let y = rng.next() * H
        if x > inset && x < W - inset && y > inset && y < H - inset { continue }
        let r = max(0.5, inset * (0.008 + rng.next() * 0.012))
        c.setFillColor(i % 2 == 0 ? color(0x70604c, 0.045) : color(0xffffff, 0.22))
        c.fillEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
      }
      if isFramed {
        drawOuterMiteredMoulding(W, H, outerBand, v.surround, seed, lightAngle, cs)
      }
    }
    c.restoreGState()

    // Inner aperture finish
    if v.surround == .film {
      // Hand-filed darkroom negative-carrier rough border rim
      var rng = DemoRNG(UInt32(truncatingIfNeeded: seed ^ 0xfa1ed))
      c.saveGState()
      c.setStrokeColor(color(0x181715))
      c.setLineWidth(max(1.8, inset * 0.032))
      let path = CGMutablePath()
      let step = max(6.0, min(W, H) * 0.0048)
      func traceRough(_ x0: Double, _ y0: Double, _ x1: Double, _ y1: Double) {
        let len = hypot(x1 - x0, y1 - y0)
        let n = max(40, Int((len / step).rounded()))
        let nx = -(y1 - y0) / max(1, len)
        let ny = (x1 - x0) / max(1, len)
        var drift = 0.0
        for i in 1...n {
          let t = Double(i) / Double(n)
          drift = drift * 0.65 + (rng.next() - 0.5) * max(1.2, inset * 0.016)
          let j = drift + (rng.next() - 0.5) * max(0.8, inset * 0.012)
          path.addLine(to: CGPoint(x: x0 + (x1 - x0) * t + nx * j, y: y0 + (y1 - y0) * t + ny * j))
        }
      }
      path.move(to: CGPoint(x: inset, y: inset))
      traceRough(inset, inset, W - inset, inset)
      traceRough(W - inset, inset, W - inset, H - inset)
      traceRough(W - inset, H - inset, inset, H - inset)
      traceRough(inset, H - inset, inset, inset)
      path.closeSubpath()
      c.addPath(path)
      c.strokePath()
      c.restoreGState()
    } else if v.surround == .paper {
      // Subtle fine-art letterpress plate-mark indentation
      let pm = max(1.5, inset * 0.032)
      c.setLineWidth(pm)
      c.setStrokeColor(color(0x4e4030, 0.22))
      c.move(to: CGPoint(x: inset, y: H - inset))
      c.addLine(to: CGPoint(x: inset, y: inset))
      c.addLine(to: CGPoint(x: W - inset, y: inset))
      c.strokePath()
      c.setStrokeColor(color(0xffffff, 0.86))
      c.move(to: CGPoint(x: W - inset, y: inset))
      c.addLine(to: CGPoint(x: W - inset, y: H - inset))
      c.addLine(to: CGPoint(x: inset, y: H - inset))
      c.strokePath()
    } else {
      // Museum 45° precision bevel-cut mat core around artwork
      let bw = max(2.2, min(14.0, (inset - outerBand) * 0.085))
      let ix = inset, iy = inset, iw = W - inset * 2, ih = H - inset * 2
      func slope(_ pts: [(Double, Double)], _ hex: Int, _ alpha: Double) {
        c.setFillColor(color(hex, alpha))
        c.beginPath()
        c.move(to: CGPoint(x: pts[0].0, y: pts[0].1))
        for pt in pts.dropFirst() { c.addLine(to: CGPoint(x: pt.0, y: pt.1)) }
        c.closePath()
        c.fillPath()
      }
      slope([(ix - bw, iy - bw), (ix + iw + bw, iy - bw), (ix + iw, iy), (ix, iy)], 0x9e9384, 0.42)
      slope([(ix - bw, iy - bw), (ix, iy), (ix, iy + ih), (ix - bw, iy + ih + bw)], 0xb2a798, 0.30)
      slope([(ix - bw, iy + ih + bw), (ix, iy + ih), (ix + iw, iy + ih), (ix + iw + bw, iy + ih + bw)], 0xfffdf7, 0.96)
      slope([(ix + iw + bw, iy - bw), (ix + iw + bw, iy + ih + bw), (ix + iw, iy + ih), (ix + iw, iy)], 0xfaf5eb, 0.84)
      c.setStrokeColor(color(0x3a2e22, 0.24))
      c.setLineWidth(max(0.6, bw * 0.14))
      c.stroke(CGRect(x: ix, y: iy, width: iw, height: ih))
    }

    // Optional classic double French-line ruled gallery inlay
    if v.keyline {
      let off = max(5.0, (inset - outerBand) * 0.24)
      c.setStrokeColor(v.surround == .film ? color(0xfffcf4, 0.16) : color(0x5c4e3e, 0.32))
      c.setLineWidth(max(0.9, min(2.4, inset * 0.012)))
      c.stroke(bounds.insetBy(dx: inset - off, dy: inset - off))
      if v.surround != .film {
        let off2 = off + max(2.5, inset * 0.035)
        c.setStrokeColor(color(0x5c4e3e, 0.16))
        c.setLineWidth(max(0.6, inset * 0.006))
        c.stroke(bounds.insetBy(dx: inset - off2, dy: inset - off2))
      }
    }

    // Bottom gallery caption centered inside lower mat band
    if !v.footer.isEmpty {
      let matH = max(12.0, inset - outerBand)
      let footer = CGRect(
        x: inset * 0.8, y: H - outerBand - matH * 0.82, width: W - inset * 1.6, height: matH * 0.64)
      text(
        v.footer, footer, v.surround == .film ? 0xe8e2d6 : 0x4a443d, "HiraMinProN-W3", 0.56,
        alpha: 0.86)
    }
  }

  private func drawOuterMiteredMoulding(
    _ w: Double, _ h: Double, _ b: Double, _ surround: Surround, _ seed: UInt64,
    _ lightAngle: Double, _ cs: CGColorSpace
  ) {
    guard b > 0.5 else { return }
    let stops: [(CGFloat, Int)]
    let isWood: Bool
    let isChampagne: Bool
    switch surround {
    case .walnut:
      isWood = true; isChampagne = false
      stops = [
        (0.00, 0x2a1b12), (0.06, 0x583d2c), (0.15, 0x86634b), (0.30, 0x694b37),
        (0.54, 0x5a3f2d), (0.74, 0x473022), (0.85, 0x6f503b), (0.93, 0x3b261a), (1.00, 0x1e120b),
      ]
    case .gold:
      isWood = false; isChampagne = true
      stops = [
        (0.00, 0x6c5e49), (0.05, 0xefe4ca), (0.12, 0xfff9e8), (0.20, 0xc7b697),
        (0.44, 0xb5a282), (0.68, 0xd7c8aa), (0.82, 0xf7eed7), (0.90, 0x948367),
        (0.96, 0x5d4f3b), (1.00, 0x3c3225),
      ]
    case .black:
      isWood = false; isChampagne = false
      stops = [
        (0.00, 0x121110), (0.06, 0x3c3936), (0.13, 0x534f4b), (0.22, 0x2b2927),
        (0.55, 0x242220), (0.80, 0x1e1d1b), (0.88, 0x3d3a37), (0.94, 0x181715), (1.00, 0x0b0a09),
      ]
    default:  // .oak
      isWood = true; isChampagne = false
      stops = [
        (0.00, 0x6f4e30), (0.05, 0xb68e62), (0.14, 0xe2c39a), (0.28, 0xc8a072),
        (0.52, 0xbd9262), (0.72, 0xa77b4c), (0.84, 0xceaa7d), (0.92, 0x876039), (1.00, 0x51361e),
      ]
    }
    guard
      let profileGrad = CGGradient(
        colorsSpace: cs, colors: stops.map { color($0.1) } as CFArray,
        locations: stops.map { $0.0 })
    else { return }

    var rng = DemoRNG(UInt32(truncatingIfNeeded: seed ^ 0x700d42))
    c.saveGState()
    for i in 0..<4 {
      let len = i % 2 == 1 ? h : w
      let incidence = sin(lightAngle - Double(i) * .pi * 0.5)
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
        profileGrad, start: .zero, end: CGPoint(x: 0, y: b),
        options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])

      if isWood {
        let grainLines = min(32, max(12, Int((b * 0.8).rounded())))
        let amp = (surround == .walnut ? 0.42 : 0.32) * b
        for j in 0..<grainLines {
          let y0 = (Double(j) / Double(grainLines)) * b + (rng.next() - 0.5) * (b / Double(grainLines))
          let w1 = (rng.next() - 0.5) * amp
          let w2 = (rng.next() - 0.5) * amp
          let yEnd = y0 + (rng.next() - 0.5) * b * 0.14
          c.setStrokeColor(
            j % 3 == 0
              ? color(surround == .walnut ? 0xc49a76 : 0xffefd0, 0.24)
              : color(surround == .walnut ? 0x160c06 : 0x482c14, surround == .walnut ? 0.32 : 0.22))
          c.setLineWidth(max(0.4, b * (0.012 + rng.next() * 0.028)))
          c.beginPath()
          c.move(to: CGPoint(x: 0, y: y0))
          c.addCurve(
            to: CGPoint(x: len, y: yEnd), control1: CGPoint(x: len * 0.32, y: y0 + w1),
            control2: CGPoint(x: len * 0.68, y: y0 + w2))
          c.strokePath()
        }
      } else if isChampagne {
        let brushCount = min(48, max(18, Int((b * 1.4).rounded())))
        for j in 0..<brushCount {
          let y = (Double(j) / Double(brushCount)) * b
          c.setStrokeColor(j % 2 == 0 ? color(0xfffbee, 0.28) : color(0x3e3222, 0.14))
          c.setLineWidth(max(0.3, b * 0.008))
          c.move(to: CGPoint(x: 0, y: y))
          c.addLine(to: CGPoint(x: len, y: y))
          c.strokePath()
        }
        c.setFillColor(color(0xfffdf5, 0.42))
        c.fill(CGRect(x: 0, y: b * 0.10, width: len, height: max(0.6, b * 0.032)))
      }

      // Directional shading across perpendicular rails
      if incidence > 0.05 {
        c.setFillColor(color(0xfffaf0, incidence * 0.10))
        c.fill(CGRect(x: 0, y: 0, width: len, height: b))
      } else if incidence < -0.05 {
        c.setFillColor(color(0x140c06, -incidence * 0.18))
        c.fill(CGRect(x: 0, y: 0, width: len, height: b))
      }
      c.restoreGState()

      c.translateBy(x: len, y: 0)
      c.rotate(by: .pi * 0.5)
    }
    c.restoreGState()

    // Crisp 45° miter join hairlines + inner rabbet cast shadow onto matboard
    c.setStrokeColor(color(0x1a1008, 0.52))
    c.setLineWidth(max(0.7, b * 0.018))
    for (p0, p1) in [
      (CGPoint(x: 0, y: 0), CGPoint(x: b, y: b)),
      (CGPoint(x: w, y: 0), CGPoint(x: w - b, y: b)),
      (CGPoint(x: 0, y: h), CGPoint(x: b, y: h - b)),
      (CGPoint(x: w, y: h), CGPoint(x: w - b, y: h - b)),
    ] {
      c.move(to: p0)
      c.addLine(to: p1)
    }
    c.strokePath()

    // Soft cast shadow from inner moulding rabbet onto mat
    let rabbet = max(2.0, b * 0.22)
    if let topSh = CGGradient(
      colorsSpace: cs, colors: [color(0x1e140c, 0.26), color(0x1e140c, 0)] as CFArray,
      locations: [0, 1])
    {
      c.saveGState()
      c.clip(to: CGRect(x: b, y: b, width: w - b * 2, height: h - b * 2))
      c.drawLinearGradient(
        topSh, start: CGPoint(x: 0, y: b), end: CGPoint(x: 0, y: b + rabbet), options: [])
      c.drawLinearGradient(
        topSh, start: CGPoint(x: b, y: 0), end: CGPoint(x: b + rabbet, y: 0), options: [])
      c.restoreGState()
    }
  }
}

extension MetalStudio {
  /// 1:1 CoreGraphics port of Demo's `drawPhysicalPostcardImprint` (`physicalFrames.ts:2125-2320`):
  /// continuous scalloped die-cut ukiyo-e Mt. Fuji sunrise postage stamp + broken-ink double-ring postmark
  /// with 3 smooth sinusoidal killer waves. Rendered into local box `[w - 0.5*s, w] × [0, 0.3*s]`.
  func postalCorner(_ v: WallCraft, _ projected: Double) throws -> MTLTexture? {
    guard v.showStamp || v.showCancel else { return nil }
    let factor = projected > 3200 ? 3 : projected > 1500 ? 2 : 1
    let key =
      "mail-v3/\(factor)/\(v.showStamp)/\(v.showCancel)/\(v.stampFont)/\(v.postInk)/\([v.stamp,v.postage,v.cancel,v.top,v.bottom])"
      as NSString
    if let old = printCache.shared.object(forKey: key) { return old.item }
    let result = try inkTexture(800 * factor, 480 * factor) { press in
      let c = press.c
      c.scaleBy(x: Double(factor), y: Double(factor))
      // Coordinate frame: width 800 = 0.5*s, height 480 = 0.3*s => s = 1600
      let s = 1600.0
      let u = s * 0.156  // 249.6
      let sw = u
      let sh = u * 1.24  // 309.5
      let sx = 800.0 - s * 0.048 - u  // right margin 0.048*s
      let sy = s * 0.048
      let cs = CGColorSpace(name: CGColorSpace.sRGB)!
      var rng = DemoRNG(0x9057_CA42)

      if v.showStamp {
        // Continuous scalloped postage stamp teeth
        let stampPath = CGMutablePath()
        let toothPitch = u * 0.115
        func addEdge(_ x0: Double, _ y0: Double, _ x1: Double, _ y1: Double) {
          let len = hypot(x1 - x0, y1 - y0)
          let count = max(5, Int((len / toothPitch).rounded()))
          let ux = (x1 - x0) / len
          let uy = (y1 - y0) / len
          let nx = -uy
          let ny = ux
          let step = len / Double(count)
          let r = step * 0.30
          for i in 0..<count {
            let mid = (Double(i) + 0.5) * step
            let p1x = x0 + ux * (mid - r), p1y = y0 + uy * (mid - r)
            let p2x = x0 + ux * (mid + r), p2y = y0 + uy * (mid + r)
            stampPath.addLine(to: CGPoint(x: p1x, y: p1y))
            stampPath.addCurve(
              to: CGPoint(x: p2x, y: p2y),
              control1: CGPoint(x: p1x + nx * r * 1.25, y: p1y + ny * r * 1.25),
              control2: CGPoint(x: p2x + nx * r * 1.25, y: p2y + ny * r * 1.25))
          }
          stampPath.addLine(to: CGPoint(x: x1, y: y1))
        }
        stampPath.move(to: CGPoint(x: sx, y: sy))
        addEdge(sx, sy, sx + sw, sy)
        addEdge(sx + sw, sy, sx + sw, sy + sh)
        addEdge(sx + sw, sy + sh, sx, sy + sh)
        addEdge(sx, sy + sh, sx, sy)
        stampPath.closeSubpath()

        // Grounded micro-shadow under affixed gummed stamp
        c.saveGState()
        c.setShadow(
          offset: CGSize(width: u * 0.018 * Double(factor), height: -u * 0.026 * Double(factor)),
          blur: max(2.0, u * 0.055 * Double(factor)),
          color: color(0x20160e, 0.30))
        c.setFillColor(color(0xfbf3df))
        c.addPath(stampPath)
        c.fillPath()
        c.restoreGState()

        c.saveGState()
        c.addPath(stampPath)
        c.clip()
        c.setFillColor(color(0xfbf3df))
        c.fill(CGRect(x: sx, y: sy, width: sw, height: sh))
        c.setStrokeColor(color(0x82684a, 0.28))
        c.setLineWidth(max(0.8, u * 0.012))
        c.addPath(stampPath)
        c.strokePath()

        // Engraved inner ukiyo-e Mt. Fuji sunrise art
        let ax = sx + sw * 0.11
        let ay = sy + sh * 0.095
        let aw = sw * 0.78
        let ah = sh * 0.67
        c.saveGState()
        c.clip(to: CGRect(x: ax, y: ay, width: aw, height: ah))

        if let sky = CGGradient(
          colorsSpace: cs,
          colors: [color(0x8fafb0), color(0xdce0d1), color(0xeedec0)] as CFArray,
          locations: [0, 0.56, 1])
        {
          c.drawLinearGradient(
            sky, start: CGPoint(x: ax, y: ay), end: CGPoint(x: ax, y: ay + ah),
            options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        }
        // Engraved intaglio horizontal sky hatching
        c.setStrokeColor(color(0x425e62, 0.24))
        c.setLineWidth(max(0.5, ah * 0.012))
        var ly = ay + ah * 0.06
        while ly < ay + ah * 0.56 {
          c.move(to: CGPoint(x: ax, y: ly))
          c.addLine(to: CGPoint(x: ax + aw, y: ly))
          ly += ah * 0.052
        }
        c.strokePath()

        // Vermilion woodblock sun
        c.setFillColor(color(0xc0563e))
        let sunR = aw * 0.155
        c.fillEllipse(
          in: CGRect(x: ax + aw * 0.70 - sunR, y: ay + ah * 0.30 - sunR, width: sunR * 2, height: sunR * 2))

        // Curved woodblock Mt. Fuji peak
        c.setFillColor(color(0x536f78))
        c.beginPath()
        c.move(to: CGPoint(x: ax - 1, y: ay + ah * 0.80))
        c.addQuadCurve(
          to: CGPoint(x: ax + aw * 0.36, y: ay + ah * 0.34),
          control: CGPoint(x: ax + aw * 0.24, y: ay + ah * 0.60))
        c.addLine(to: CGPoint(x: ax + aw * 0.44, y: ay + ah * 0.34))
        c.addQuadCurve(
          to: CGPoint(x: ax + aw + 1, y: ay + ah * 0.80),
          control: CGPoint(x: ax + aw * 0.58, y: ay + ah * 0.62))
        c.closePath()
        c.fillPath()

        // Scalloped snow cap
        c.setFillColor(color(0xfcf7ea))
        c.beginPath()
        c.move(to: CGPoint(x: ax + aw * 0.36, y: ay + ah * 0.34))
        c.addLine(to: CGPoint(x: ax + aw * 0.44, y: ay + ah * 0.34))
        c.addLine(to: CGPoint(x: ax + aw * 0.50, y: ay + ah * 0.48))
        c.addLine(to: CGPoint(x: ax + aw * 0.45, y: ay + ah * 0.45))
        c.addLine(to: CGPoint(x: ax + aw * 0.40, y: ay + ah * 0.50))
        c.addLine(to: CGPoint(x: ax + aw * 0.35, y: ay + ah * 0.46))
        c.addLine(to: CGPoint(x: ax + aw * 0.30, y: ay + ah * 0.49))
        c.closePath()
        c.fillPath()

        // Foreground coastal pine ridge + water ripples
        c.setFillColor(color(0x365356))
        c.beginPath()
        c.move(to: CGPoint(x: ax - 1, y: ay + ah))
        c.addLine(to: CGPoint(x: ax - 1, y: ay + ah * 0.78))
        c.addQuadCurve(
          to: CGPoint(x: ax + aw * 0.65, y: ay + ah * 0.76),
          control: CGPoint(x: ax + aw * 0.35, y: ay + ah * 0.68))
        c.addQuadCurve(
          to: CGPoint(x: ax + aw + 1, y: ay + ah * 0.72),
          control: CGPoint(x: ax + aw * 0.85, y: ay + ah * 0.81))
        c.addLine(to: CGPoint(x: ax + aw + 1, y: ay + ah))
        c.closePath()
        c.fillPath()

        c.setStrokeColor(color(0xfaf2e0, 0.36))
        c.setLineWidth(max(0.5, ah * 0.014))
        for k in 0..<3 {
          let wy = ay + ah * (0.85 + Double(k) * 0.05)
          c.move(to: CGPoint(x: ax + aw * (0.14 + Double(k) * 0.08), y: wy))
          c.addLine(to: CGPoint(x: ax + aw * (0.76 - Double(k) * 0.06), y: wy))
        }
        c.strokePath()
        c.restoreGState()

        // Engraved inner border
        c.setStrokeColor(color(0x484e44, 0.72))
        c.setLineWidth(max(0.7, u * 0.011))
        c.stroke(CGRect(x: ax, y: ay, width: aw, height: ah))

        // Stamp denomination footer
        let label = [v.stamp, v.postage].filter { !$0.isEmpty }.joined(separator: " · ")
        press.text(
          label.isEmpty ? "POST · 85" : label,
          CGRect(x: sx + sw * 0.08, y: sy + sh * 0.78, width: sw * 0.84, height: sh * 0.17),
          v.postInk, v.stampFont, 0.56, alpha: 0.90)
        c.restoreGState()
      }

      if v.showCancel {
        // Organic rubber-stamp circular double-ring postmark canceling left edge of stamp
        let cx = 800.0 - 0.278 * s  // 355.2
        let cy = 0.158 * s          // 252.8
        let r = 0.094 * s           // 150.4
        c.saveGState()
        c.setLineCap(.round)
        for (rad, lw) in [(r, r * 0.050), (r * 0.81, r * 0.026)] {
          let segs = 48
          for i in 0..<segs {
            let a0 = Double(i) / Double(segs) * .pi * 2
            let a1 = (Double(i) + 0.94) / Double(segs) * .pi * 2
            c.setStrokeColor(color(v.postInk, 0.44 + rng.next() * 0.34))
            c.setLineWidth(max(0.8, lw * (0.86 + rng.next() * 0.26)))
            c.beginPath()
            c.addArc(center: CGPoint(x: cx, y: cy), radius: rad, startAngle: a0, endAngle: a1, clockwise: false)
            c.strokePath()
          }
        }
        // Center horizontal divider bars
        c.setStrokeColor(color(v.postInk, 0.68))
        c.setLineWidth(max(0.8, r * 0.032))
        for k in [-1.0, 1.0] {
          c.move(to: CGPoint(x: cx - r * 0.68, y: cy + k * r * 0.245))
          c.addLine(to: CGPoint(x: cx + r * 0.68, y: cy + k * r * 0.245))
        }
        c.strokePath()

        // 3 smooth sinusoidal killer waves extending left
        c.setStrokeColor(color(v.postInk, 0.54))
        c.setLineWidth(max(0.8, r * 0.038))
        for row in -1...1 {
          let wy = cy + Double(row) * r * 0.23
          let xStart = cx - r * 2.08
          let xEnd = cx - r * 1.04
          c.beginPath()
          for t in 0...28 {
            let f = Double(t) / 28.0
            let px = xStart + f * (xEnd - xStart)
            let py = wy + sin(f * .pi * 4) * r * 0.068
            if t == 0 { c.move(to: CGPoint(x: px, y: py)) } else { c.addLine(to: CGPoint(x: px, y: py)) }
          }
          c.strokePath()
        }

        // Rubber-stamp typography (top, center, bottom)
        press.text(
          v.cancel.isEmpty ? "2026 · 旅" : v.cancel,
          CGRect(x: cx - r * 0.69, y: cy - r * 0.21, width: r * 1.38, height: r * 0.42),
          v.postInk, v.stampFont, 0.62, alpha: 0.84)
        press.text(
          v.top.isEmpty ? "POST" : v.top,
          CGRect(x: cx - r * 0.46, y: cy - r * 0.64, width: r * 0.92, height: r * 0.30),
          v.postInk, v.stampFont, 0.56, alpha: 0.74)
        press.text(
          v.bottom.isEmpty ? "AIR" : v.bottom,
          CGRect(x: cx - r * 0.54, y: cy + r * 0.32, width: r * 1.08, height: r * 0.30),
          v.postInk, v.stampFont, 0.56, alpha: 0.74)
        c.restoreGState()
      }
    }
    printCache.shared.setObject(Texture(result), forKey: key, cost: result.allocatedSize)
    return result
  }
}

import Composition
import Core
import CoreGraphics
import CoreText
import Foundation

/// 1:1 CoreGraphics renderer for the Retro Film Contact Sheet (`Style.film`) template:
/// - Backlit glass light-table glow OR washi paper backdrop
/// - 4 authentic film stock bases (`obsidian`, `warmSepia`, `softSlate`, `ivoryLight`)
/// - Continuous horizontal & vertical 35mm / 120 / Hasselblad / Cinema strips
/// - Authentic ISO 1007 KS-1870 portrait sprocket perforations with backlit halation
/// - 2-track optical DX barcodes, frame numbers (`1A ▲`), brand edge codes, camera gate rabbet masks
/// - Curved 35mm leader tongue (`START ▶` / `◀ END`)
/// - All 10 real-world 35mm film canisters in BOTH 3D SceneKit PBR (`decor.depth == true`) and Classic 2D
/// - Molded Kodachrome/Fujichrome slide mount (`decor.film == 2`)
/// - Hasselblad twin left-edge V-notches + red grease-pencil hero oval + warm amber LED date imprint
enum FilmStudio {
  private static let srgb = CGColorSpace(name: CGColorSpace.sRGB)!
  private static let gregorian = Calendar(identifier: .gregorian)

  struct StockPalette {
    let base: Int
    let frameBg: Int
    let edgeText: Int
    let sprocketCut: Int
    let isLight: Bool
  }

  static func stock(_ idx: Int) -> StockPalette {
    switch idx {
    case 1: StockPalette(base: 0x2f2620, frameBg: 0x1c1510, edgeText: 0xe8c07d, sprocketCut: 0xf2ede4, isLight: false)
    case 2: StockPalette(base: 0x273033, frameBg: 0x192023, edgeText: 0xb7d4c9, sprocketCut: 0xecece7, isLight: false)
    case 3: StockPalette(base: 0xf5f2eb, frameBg: 0xe9e3d7, edgeText: 0x6f6457, sprocketCut: 0xddd6ca, isLight: true)
    default: StockPalette(base: 0x1e1d1b, frameBg: 0x121110, edgeText: 0xd9ae68, sprocketCut: 0xefece6, isLight: false)
    }
  }

  private static func rgba(_ hex: Int, _ alpha: Double = 1) -> CGColor {
    CGColor(
      colorSpace: srgb,
      components: [
        CGFloat((hex >> 16) & 255) / 255,
        CGFloat((hex >> 8) & 255) / 255,
        CGFloat(hex & 255) / 255,
        CGFloat(max(0, min(1, alpha))),
      ])!
  }

  private static func makeLine(
    _ text: String, font: CTFont, color: CGColor, tracking: CGFloat = 0
  ) -> (line: CTLine, width: CGFloat, asc: CGFloat, desc: CGFloat) {
    let attr = NSAttributedString(string: text, attributes: [
      .init(kCTFontAttributeName as String): font,
      .init(kCTForegroundColorAttributeName as String): color,
      .init(kCTKernAttributeName as String): tracking,
    ])
    let line = CTLineCreateWithAttributedString(attr)
    var asc: CGFloat = 0, desc: CGFloat = 0, lead: CGFloat = 0
    let w = CGFloat(CTLineGetTypographicBounds(line, &asc, &desc, &lead))
    return (line, w, asc, desc)
  }

  private static func drawLine(
    _ ctx: CGContext, _ line: CTLine, width w: CGFloat, asc: CGFloat, desc: CGFloat,
    at pt: CGPoint, maxWidth: CGFloat = 0, align: Int = 0
  ) {
    let sc = maxWidth > 0 && w > maxWidth ? maxWidth / w : 1
    ctx.saveGState()
    let dx = align == 0 ? -w * sc * 0.5 : align > 0 ? -w * sc : 0
    ctx.translateBy(x: pt.x + dx, y: pt.y + (asc - desc) * 0.5 * sc)
    ctx.scaleBy(x: sc, y: -sc)
    ctx.textPosition = .zero
    CTLineDraw(line, ctx)
    ctx.restoreGState()
  }

  private static func drawText(
    _ ctx: CGContext, _ text: String, at pt: CGPoint, fontName: String, size: CGFloat,
    hex: Int, alpha: Double = 1, tracking: CGFloat = 0, maxWidth: CGFloat = 0, align: Int = 0
  ) {
    guard !text.isEmpty, size >= 1.8 else { return }
    let font = CTFontCreateWithName(fontName as CFString, size, nil)
    let shaped = makeLine(text, font: font, color: rgba(hex, alpha), tracking: tracking)
    drawLine(ctx, shaped.line, width: shaped.width, asc: shaped.asc, desc: shaped.desc,
      at: pt, maxWidth: maxWidth, align: align)
  }

  // MARK: - Underlay Pass (Drawn BEHIND photos!)

  static func drawUnderlay(_ ctx: CGContext, _ p: Project, _ spread: Spread, _ factor: Double) {
    let d = p.decor
    let f = p.finish
    let stockIdx = f.filmStock ?? (d.film == 2 ? 3 : 0)
    let pal = stock(stockIdx)
    let canSpec = FilmCanisterStudio.spec(d.roll)
    let edgeInk: Int = {
      if let custom = f.edgeInk { return custom }
      if pal.isLight { return pal.edgeText }
      if d.can { return canSpec.edgeInk }
      if d.film == 4 { return 0xf08868 }
      if d.film == 1 { return 0x9ce0b4 }
      return pal.edgeText
    }()

    let visible = ctx.boundingBoxOfClipPath
    // Slide Mounts (decor.film == 2)
    if d.film == 2 {
      for (i, card) in spread.cards.enumerated() {
        guard visible.intersects(card.box.insetBy(dx: -card.box.width * 0.5, dy: -card.box.height * 0.5))
        else { continue }
        drawPhysicalSlideMount(ctx, p, card, index: i, stock: pal, edgeInk: edgeInk, factor: factor)
      }
      return
    }

    let lightbox = f.filmGlow
    let perfScale = CGFloat(max(0.6, min(1.3, f.perfScale ?? 1.0)))
    let label = f.rollName.trimmingCharacters(in: .whitespaces).isEmpty ? canSpec.edgeLabel : f.rollName

    for strip in spread.filmStrips {
      let r = strip.rect
      let pad = min(r.width, r.height) * 1.5
      guard visible.intersects(r.insetBy(dx: -pad, dy: -pad)) else { continue }
      let v = strip.vertical
      let w = v ? r.height : r.width
      let h = v ? r.width : r.height
      let lead = CGFloat(strip.leadWidth)
      let tail = CGFloat(strip.tailWidth)
      let bodyStart = lead - (strip.startCap == 2 ? h * 0.14 : 0)
      let bodyEnd = max(bodyStart + 1, CGFloat(w) - tail + (strip.endCap == 2 ? h * 0.14 : 0))
      let bodyW = bodyEnd - bodyStart

      // 1. Strip backdrop (lightbox warm bleed OR crisp drop shadow)
      ctx.saveGState()
      ctx.translateBy(x: r.minX, y: r.minY)
      if v {
        ctx.translateBy(x: r.width, y: 0)
        ctx.rotate(by: .pi * 0.5)
      }
      let stripClip = ctx.boundingBoxOfClipPath.insetBy(dx: -h * 0.5, dy: -h * 0.5)
      let visMinX = stripClip.minX
      let visMaxX = stripClip.maxX

      let bodyRect = CGRect(x: bodyStart, y: 0, width: bodyW, height: h)
      if lightbox {
        let glows: [(CGFloat, Double)] = [
          (max(6, h * 0.08), 0.16),
          (max(3.5, h * 0.045), 0.28),
          (max(1.5, h * 0.02), 0.44),
        ]
        for (spreadR, alpha) in glows {
          let gr = bodyRect.insetBy(dx: -spreadR, dy: -spreadR)
          ctx.setFillColor(rgba(0xfff8da, alpha))
          ctx.addPath(CGPath(
            roundedRect: gr, cornerWidth: 2 + spreadR * 0.5, cornerHeight: 2 + spreadR * 0.5,
            transform: nil))
          ctx.fillPath()
        }
        let contact = bodyRect.offsetBy(dx: 0, dy: 2).insetBy(dx: -1.5, dy: -1.5)
        ctx.setFillColor(rgba(0x231e19, 0.14))
        ctx.addPath(CGPath(roundedRect: contact, cornerWidth: 3.5, cornerHeight: 3.5, transform: nil))
        ctx.fillPath()
      } else {
        let baseShadow = bodyRect.offsetBy(dx: 0, dy: max(2, h * 0.016))
        for (padR, alpha) in [(max(3, h * 0.024), 0.10), (max(1, h * 0.01), 0.18)] {
          let sr = baseShadow.insetBy(dx: -padR, dy: -padR)
          ctx.setFillColor(rgba(0x1a1510, alpha))
          ctx.addPath(CGPath(
            roundedRect: sr, cornerWidth: 2 + padR * 0.5, cornerHeight: 2 + padR * 0.5,
            transform: nil))
          ctx.fillPath()
        }
      }
      ctx.setFillColor(rgba(pal.base))
      ctx.addPath(CGPath(roundedRect: bodyRect, cornerWidth: 2, cornerHeight: 2, transform: nil))
      ctx.fillPath()

      // Acetate body sheen & bottom depth
      ctx.saveGState()
      ctx.clip(to: bodyRect)
      if let topSheen = CGGradient(
        colorsSpace: srgb,
        colors: [rgba(0xffffff, pal.isLight ? 0.04 : 0.07), rgba(0xffffff, 0)] as CFArray,
        locations: [0, 1])
      {
        ctx.drawLinearGradient(topSheen, start: CGPoint(x: bodyStart, y: 0), end: CGPoint(x: bodyStart, y: h * 0.32), options: [])
      }
      if let botShade = CGGradient(
        colorsSpace: srgb,
        colors: [rgba(0x0d0a08, 0), rgba(0x0d0a08, 0.22)] as CFArray,
        locations: [0, 1])
      {
        ctx.drawLinearGradient(botShade, start: CGPoint(x: bodyStart, y: h * 0.74), end: CGPoint(x: bodyStart, y: h), options: [])
      }
      ctx.restoreGState()

      let firstFrameSpan = strip.frames.first.map { v ? $0.rect.width : $0.rect.height } ?? (h * 0.72)
      let rim = max(2.0, (h - firstFrameSpan) * 0.5)

      // Glossy triacetate cut-edge highlights
      ctx.setStrokeColor(rgba(0xfff6e6, pal.isLight ? 0.18 : 0.28))
      ctx.setLineWidth(max(0.6, rim * 0.022))
      ctx.move(to: CGPoint(x: bodyStart, y: h * 0.007)); ctx.addLine(to: CGPoint(x: bodyEnd, y: h * 0.007)); ctx.strokePath()
      ctx.setStrokeColor(rgba(0x080604, 0.46))
      ctx.setLineWidth(max(0.6, rim * 0.028))
      ctx.move(to: CGPoint(x: bodyStart, y: h * 0.993)); ctx.addLine(to: CGPoint(x: bodyEnd, y: h * 0.993)); ctx.strokePath()

      // 2. ISO 1007 KS-1870 Portrait Sprocket Perforations (batched per strip)
      if strip.showSprockets {
        let ph = rim * 0.49 * perfScale
        let pw = ph * 0.71
        let pitch = max(pw * 2.40, rim * 0.855)
        let corner = pw * 0.26
        let innerY = rim * 0.635
        let count = max(1, Int((bodyW / pitch).rounded()))
        let step = bodyW / CGFloat(count)
        let rimThick = max(0.5, pw * 0.085)
        let firstIdx = max(0, Int(floor((visMinX - bodyStart - pw) / step)))
        let lastIdx = min(count - 1, Int(ceil((visMaxX - bodyStart + pw) / step)))
        if firstIdx <= lastIdx {
          let g1 = max(1.0, ph * 0.28)
          let g2 = max(0.5, ph * 0.13)
          let pixelHoleW = pw * CGFloat(factor)
          if pixelHoleW < 6.0 {
            let cap = (lastIdx - firstIdx + 1) * 2
            var glowOuterRects = [CGRect]()
            var glowInnerRects = [CGRect]()
            var rimRects = [CGRect]()
            var holeRects = [CGRect]()
            if lightbox {
              glowOuterRects.reserveCapacity(cap)
              glowInnerRects.reserveCapacity(cap)
            }
            rimRects.reserveCapacity(cap)
            holeRects.reserveCapacity(cap)
            for side in 0..<2 {
              let cy = side == 0 ? innerY : (h - innerY)
              for i in firstIdx...lastIdx {
                let cx = bodyStart + (CGFloat(i) + 0.5) * step
                let px = cx - pw * 0.5, py = cy - ph * 0.5
                let holeRect = CGRect(x: px, y: py, width: pw, height: ph)
                if lightbox {
                  glowOuterRects.append(holeRect.insetBy(dx: -g1, dy: -g1))
                  glowInnerRects.append(holeRect.insetBy(dx: -g2, dy: -g2))
                }
                rimRects.append(CGRect(
                  x: px - rimThick, y: py - rimThick * 1.1,
                  width: pw + rimThick * 2, height: ph + rimThick * 2.2))
                holeRects.append(holeRect)
              }
            }
            if lightbox {
              ctx.setFillColor(rgba(0xfff5cd, 0.24))
              ctx.fill(glowOuterRects)
              ctx.setFillColor(rgba(0xfffae4, 0.44))
              ctx.fill(glowInnerRects)
            }
            ctx.setFillColor(rgba(0x040302, 0.72))
            ctx.fill(rimRects)
            ctx.setFillColor(lightbox ? rgba(0xfffff8) : rgba(pal.sprocketCut))
            ctx.fill(holeRects)
          } else {
            let glowOuterPath = lightbox ? CGMutablePath() : nil
            let glowInnerPath = lightbox ? CGMutablePath() : nil
            let rimPath = CGMutablePath()
            let holePath = CGMutablePath()
            let rimCorner = corner * 1.15
            for side in 0..<2 {
              let cy = side == 0 ? innerY : (h - innerY)
              for i in firstIdx...lastIdx {
                let cx = bodyStart + (CGFloat(i) + 0.5) * step
                let px = cx - pw * 0.5, py = cy - ph * 0.5
                let holeRect = CGRect(x: px, y: py, width: pw, height: ph)
                if let glowOuterPath, let glowInnerPath {
                  glowOuterPath.addRoundedRect(
                    in: holeRect.insetBy(dx: -g1, dy: -g1),
                    cornerWidth: corner + g1 * 0.5, cornerHeight: corner + g1 * 0.5)
                  glowInnerPath.addRoundedRect(
                    in: holeRect.insetBy(dx: -g2, dy: -g2),
                    cornerWidth: corner + g2 * 0.5, cornerHeight: corner + g2 * 0.5)
                }
                rimPath.addRoundedRect(
                  in: CGRect(
                    x: px - rimThick, y: py - rimThick * 1.1,
                    width: pw + rimThick * 2, height: ph + rimThick * 2.2),
                  cornerWidth: rimCorner, cornerHeight: rimCorner)
                holePath.addRoundedRect(
                  in: holeRect, cornerWidth: corner, cornerHeight: corner)
              }
            }
            if let glowOuterPath, let glowInnerPath {
              ctx.setFillColor(rgba(0xfff5cd, 0.24))
              ctx.addPath(glowOuterPath)
              ctx.fillPath()
              ctx.setFillColor(rgba(0xfffae4, 0.44))
              ctx.addPath(glowInnerPath)
              ctx.fillPath()
            }
            ctx.addPath(rimPath); ctx.setFillColor(rgba(0x040302, 0.72)); ctx.fillPath()
            ctx.addPath(holePath)
            ctx.setFillColor(lightbox ? rgba(0xfffff8) : rgba(pal.sprocketCut))
            ctx.fillPath()
          }
        }
      }

      // 3. Camera gate aperture rabbet mask around each frame
      var rebateRects = [CGRect]()
      var glowRects = [CGRect]()
      rebateRects.reserveCapacity(strip.frames.count)
      if lightbox { glowRects.reserveCapacity(strip.frames.count) }
      for fp in strip.frames {
        let lx = v ? (fp.rect.minY - r.minY) : (fp.rect.minX - r.minX)
        let span = v ? fp.rect.height : fp.rect.width
        guard lx + span + rim >= visMinX && lx - rim <= visMaxX else { continue }
        rebateRects.append(
          CGRect(x: lx - rim * 0.048, y: rim * 0.952, width: span + rim * 0.096, height: h - rim * 1.904))
        if lightbox {
          glowRects.append(
            CGRect(x: lx - rim * 0.018, y: rim * 0.978, width: span + rim * 0.036, height: h - rim * 1.956))
        }
      }
      if !rebateRects.isEmpty {
        ctx.setFillColor(rgba(pal.frameBg, 0.94))
        ctx.fill(rebateRects)
      }
      if lightbox && !glowRects.isEmpty {
        let glowPath = CGMutablePath()
        for gr in glowRects { glowPath.addRect(gr) }
        ctx.setStrokeColor(rgba(0xfff8e0, 0.24))
        ctx.setLineWidth(max(0.5, rim * 0.025))
        ctx.addPath(glowPath)
        ctx.strokePath()
      }

      // 4. Outer-lane brand edge codes, 2-track DX optical barcode, alignment arrows & frame numbers
      let outerCenter = rim * (strip.showSprockets ? 0.205 : 0.50)
      let botY = h - outerCenter
      let fs = rim * (strip.showSprockets ? 0.22 : 0.40)
      let stockHash = label.unicodeScalars.reduce(17) { ($0 &* 31 &+ Int($1.value)) & 0xffff }
      let drawLabels = fs >= 1.8 && fs * CGFloat(factor) >= 1.5
      let edgeFontName = p.font.isEmpty ? "HelveticaNeue-Bold" : p.font
      let inkColor = rgba(edgeInk, 0.94)
      let edgeCTFont = drawLabels && d.code && !label.isEmpty
        ? CTFontCreateWithName(edgeFontName as CFString, fs, nil) : nil
      let labelShaped = edgeCTFont.map {
        makeLine(label, font: $0, color: inkColor, tracking: fs * 0.08)
      }
      let numCTFont = drawLabels && d.numbers
        ? CTFontCreateWithName("Menlo-Bold" as CFString, fs, nil) : nil
      var inkRects = [CGRect]()
      let arrowPath = CGMutablePath()

      for fp in strip.frames {
        let lx = v ? (fp.rect.minY - r.minY) : (fp.rect.minX - r.minX)
        let span = v ? fp.rect.height : fp.rect.width
        guard lx + span + rim >= visMinX && lx - rim <= visMaxX else { continue }

        if d.code {
          let dot = fs * 0.24
          inkRects.append(CGRect(x: lx + span * 0.045, y: outerCenter - dot * 0.5, width: dot, height: dot))
          if let labelShaped {
            drawLine(ctx, labelShaped.line, width: labelShaped.width, asc: labelShaped.asc,
              desc: labelShaped.desc, at: CGPoint(x: lx + span * 0.33, y: outerCenter),
              maxWidth: span * 0.52)
          }
        }
        if f.dx {
          let bcStart = lx + span * (d.code ? 0.635 : 0.28)
          let bcSpan = span * 0.31
          let cells = 36
          let dx = bcSpan / CGFloat(cells)
          let clockY = outerCenter - fs * 0.44
          let clockH = max(0.7, fs * 0.16)
          let dataY = outerCenter - fs * 0.17
          let dataH = max(1.0, fs * 0.62)
          for j in 0..<cells {
            if j % 2 == 0 {
              inkRects.append(CGRect(x: bcStart + CGFloat(j) * dx, y: clockY, width: dx * 0.86, height: clockH))
            }
            let isGuard = j < 2 || j == 15 || j == 16 || j > 33
            let bit = isGuard || (((stockHash &+ fp.num &* 263 &+ j &* 13) >> (j % 9)) & 1) == 1
            if bit {
              inkRects.append(CGRect(x: bcStart + CGFloat(j) * dx, y: dataY, width: dx * (isGuard ? 0.92 : 0.80), height: dataH))
            }
          }
          if d.numbers {
            let sx = lx + span * 0.82, sw = span * 0.13
            for k in 0..<7 where k % 2 == 0 || (fp.num + k) % 3 == 0 {
              let wb = (k == 0 || k == 6) ? sw * 0.09 : sw * 0.06
              inkRects.append(CGRect(x: sx + CGFloat(k) * (sw / 7), y: botY - fs * 0.10, width: wb, height: fs * 0.22))
            }
          }
        }
        if d.numbers {
          if let numCTFont {
            let nShaped = makeLine("\(fp.num)", font: numCTFont, color: inkColor)
            drawLine(ctx, nShaped.line, width: nShaped.width, asc: nShaped.asc, desc: nShaped.desc,
              at: CGPoint(x: lx + span * 0.18, y: botY), maxWidth: span * 0.22)
          }
          // Upward ▲ arrow
          let aw = fs * 0.27, ah = fs * 0.24
          let ax = lx + span * 0.315
          arrowPath.move(to: CGPoint(x: ax - aw, y: botY + ah))
          arrowPath.addLine(to: CGPoint(x: ax, y: botY - ah))
          arrowPath.addLine(to: CGPoint(x: ax + aw, y: botY + ah))
          arrowPath.move(to: CGPoint(x: ax - aw * 0.72, y: botY + ah * 0.85))
          arrowPath.addLine(to: CGPoint(x: ax + aw * 0.72, y: botY + ah * 0.85))
          if strip.showSprockets {
            if let numCTFont {
              let aShaped = makeLine("\(fp.num)A", font: numCTFont, color: inkColor)
              drawLine(ctx, aShaped.line, width: aShaped.width, asc: aShaped.asc, desc: aShaped.desc,
                at: CGPoint(x: lx + span * 0.56, y: botY), maxWidth: span * 0.26)
            }
            let rx = lx + span * 0.71
            arrowPath.move(to: CGPoint(x: rx - aw * 0.65, y: botY - ah * 0.85))
            arrowPath.addLine(to: CGPoint(x: rx + aw * 0.75, y: botY))
            arrowPath.addLine(to: CGPoint(x: rx - aw * 0.65, y: botY + ah * 0.85))
          }
        }
      }
      if !inkRects.isEmpty {
        ctx.setFillColor(rgba(edgeInk, 0.85))
        ctx.fill(inkRects)
      }
      if !arrowPath.isEmpty {
        ctx.setStrokeColor(rgba(edgeInk, 0.92))
        ctx.setLineWidth(max(0.65, fs * 0.14))
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        ctx.addPath(arrowPath)
        ctx.strokePath()
      }

      // 5. Film Hardware: Leader Tongue & 3D PBR / Classic 2D Film Canister!
      if lead > 4 && strip.startCap > 0 {
        if strip.startCap == 3 {
          let canDepth = min(lead * 0.58, h * 0.94)
          let overlap = canDepth * 0.16
          let tongueLen = max(8, lead - canDepth + overlap)
          ctx.saveGState()
          ctx.translateBy(x: canDepth - overlap, y: 0)
          drawLeaderTongue(ctx, len: tongueLen, h: h, stock: pal, edgeInk: edgeInk, lightbox: lightbox, showSprockets: strip.showSprockets, perfScale: perfScale, sideStart: true, totalW: tongueLen)
          ctx.restoreGState()
          drawCanister(ctx, slotX: 0, slotW: canDepth, stripH: h, roll: d.roll, sideStart: true, factor: factor, usePBR3D: d.depth)
        } else if strip.startCap == 1 {
          drawLeaderTongue(ctx, len: lead, h: h, stock: pal, edgeInk: edgeInk, lightbox: lightbox, showSprockets: strip.showSprockets, perfScale: perfScale, sideStart: true, totalW: w)
        } else if strip.startCap == 2 {
          drawCanister(ctx, slotX: 0, slotW: lead, stripH: h, roll: d.roll, sideStart: true, factor: factor, usePBR3D: d.depth)
        }
      }
      if tail > 4 && strip.endCap > 0 {
        if strip.endCap == 1 {
          drawLeaderTongue(ctx, len: tail, h: h, stock: pal, edgeInk: edgeInk, lightbox: lightbox, showSprockets: strip.showSprockets, perfScale: perfScale, sideStart: false, totalW: w)
        } else if strip.endCap == 2 {
          drawCanister(ctx, slotX: w - tail, slotW: tail, stripH: h, roll: d.roll, sideStart: false, factor: factor, usePBR3D: d.depth)
        }
      }

      ctx.restoreGState()
    }
  }

  // MARK: - Foreground Pass (Drawn ABOVE photos: Hasselblad V-notches, grease pencil, LED date imprint)

  static func drawForeground(_ ctx: CGContext, _ p: Project, _ spread: Spread, _ factor: Double = 1.0) {
    let d = p.decor
    let f = p.finish
    let stockIdx = f.filmStock ?? (d.film == 2 ? 3 : 0)
    let pal = stock(stockIdx)
    let isHasselblad = d.film == 3
    let isSlide = d.film == 2

    let visible = ctx.boundingBoxOfClipPath
    for card in spread.cards where card.intersects(visible.insetBy(dx: -card.box.width, dy: -card.box.height)) {
      let b = card.box
      let inner: CGRect = isSlide ? SlideGeometry.aperture(b) : b
      let s = min(inner.width, inner.height)

      ctx.saveGState()
      ctx.translateBy(x: b.midX, y: b.midY)
      ctx.rotate(by: card.rotation)
      ctx.translateBy(x: -b.midX, y: -b.midY)

      // Hasselblad 6×6 iconic twin left-edge V-notches + red grease pencil hero oval
      if isHasselblad {
        let ns = max(3.0, s * 0.026)
        ctx.setFillColor(rgba(pal.base))
        for frac in [0.14, 0.24] {
          let ny = inner.minY + inner.height * frac
          ctx.beginPath()
          ctx.move(to: CGPoint(x: inner.minX - 1, y: ny - ns * 0.7))
          ctx.addLine(to: CGPoint(x: inner.minX + ns * 1.1, y: ny))
          ctx.addLine(to: CGPoint(x: inner.minX - 1, y: ny + ns * 0.7))
          ctx.closePath(); ctx.fillPath()
        }
        if (f.heroGreasePencil ?? true) && card.edit.hero {
          ctx.setStrokeColor(rgba(0xd16652, 0.85))
          ctx.setLineWidth(max(2.2, s * 0.022))
          ctx.strokeEllipse(in: inner.insetBy(dx: -inner.width * 0.04, dy: -inner.height * 0.04))
        }
      }

      // Authentic warm amber 7-segment LED date imprint (`'26 02 03`) in bottom-right of photo
      if f.date || f.camera || card.edit.caption != nil {
        var stamp = ""
        if let manual = card.edit.caption, !manual.isEmpty {
          stamp = manual
        } else {
          if f.date {
            if let dt = card.asset.date {
              let yy = gregorian.component(.year, from: dt) % 100
              let mm = gregorian.component(.month, from: dt)
              let dd = gregorian.component(.day, from: dt)
              stamp = String(format: "'%02d %02d %02d", yy, mm, dd)
            } else {
              stamp = "'26 01 01"
            }
          }
          if f.camera && !card.asset.camera.isEmpty {
            stamp = stamp.isEmpty ? card.asset.camera : "\(stamp)  \(card.asset.camera)"
          }
        }
        if !stamp.isEmpty && s > 24 {
          let fs = max(5.0, min(s * 0.055, inner.width * 0.068))
          let pt = CGPoint(x: inner.maxX - s * 0.06, y: inner.maxY - s * 0.08)
          ctx.saveGState()
          ctx.setShadow(
            offset: .zero, blur: max(2.0, fs * 0.45 * CGFloat(factor)), color: rgba(0xff5a18, 0.85))
          drawText(ctx, stamp, at: pt, fontName: "Menlo-Bold", size: fs, hex: 0xff9a42, alpha: 0.94, tracking: fs * 0.10, maxWidth: inner.width * 0.72, align: 1)
          ctx.restoreGState()
        }
      }

      ctx.restoreGState()
    }
  }

  // MARK: - 35mm Leader Tongue (`drawLeaderTongue`)

  private static func drawLeaderTongue(
    _ ctx: CGContext, len: CGFloat, h: CGFloat, stock: StockPalette, edgeInk: Int,
    lightbox: Bool, showSprockets: Bool, perfScale: CGFloat, sideStart: Bool, totalW: CGFloat
  ) {
    guard len > 4, h > 4 else { return }
    ctx.saveGState()
    if !sideStart {
      ctx.translateBy(x: totalW, y: 0)
      ctx.scaleBy(x: -1, y: 1)
    }
    let rNose = min(h * 0.085, len * 0.14)
    let tipH = h * 0.50
    let sStart = len * 0.24
    let sEnd = len * 0.72
    let path = CGMutablePath()
    path.move(to: CGPoint(x: len + 1.5, y: 0))
    path.addLine(to: CGPoint(x: rNose, y: 0))
    path.addQuadCurve(to: CGPoint(x: 0, y: rNose), control: .zero)
    path.addLine(to: CGPoint(x: 0, y: tipH - rNose))
    path.addQuadCurve(to: CGPoint(x: rNose, y: tipH), control: CGPoint(x: 0, y: tipH))
    path.addLine(to: CGPoint(x: sStart, y: tipH))
    path.addCurve(
      to: CGPoint(x: sEnd, y: h),
      control1: CGPoint(x: sStart + (sEnd - sStart) * 0.52, y: tipH),
      control2: CGPoint(x: sStart + (sEnd - sStart) * 0.42, y: h))
    path.addLine(to: CGPoint(x: len + 1.5, y: h))
    path.closeSubpath()

    ctx.saveGState()
    ctx.translateBy(x: h * 0.008, y: h * (lightbox ? 0.012 : 0.024))
    ctx.addPath(path)
    ctx.setFillColor(rgba(0x1c140c, lightbox ? 0.14 : 0.22))
    ctx.fillPath()
    ctx.restoreGState()
    ctx.addPath(path)
    ctx.setFillColor(rgba(stock.base))
    ctx.fillPath()

    ctx.saveGState(); ctx.addPath(path); ctx.clip()
    if let g = CGGradient(
      colorsSpace: srgb,
      colors: [rgba(0xfff8e8, 0.13), rgba(0xffffff, 0.03), rgba(0x0a0704, 0.06), rgba(0x0a0704, 0.26)] as CFArray,
      locations: [0, 0.24, 0.76, 1])
    {
      ctx.drawLinearGradient(g, start: .zero, end: CGPoint(x: 0, y: h), options: [])
    }
    ctx.setStrokeColor(rgba(0xffeddb, 0.24)); ctx.setLineWidth(max(0.6, h * 0.006))
    ctx.move(to: CGPoint(x: 0, y: h * 0.01)); ctx.addLine(to: CGPoint(x: len + 1, y: h * 0.01)); ctx.strokePath()
    ctx.restoreGState()

    if showSprockets {
      let rim = h * 0.15
      let ph = rim * 0.44 * perfScale
      let pw = ph * 0.78
      let step = rim * 0.82
      func punch(_ cx: CGFloat, _ cy: CGFloat) {
        let px = cx - pw * 0.5, py = cy - ph * 0.5
        let holeRect = CGRect(x: px, y: py, width: pw, height: ph)
        let cr = ph * 0.20
        if lightbox {
          let glowPad = max(1.0, rim * 0.18)
          let glow = CGPath(
            roundedRect: holeRect.insetBy(dx: -glowPad, dy: -glowPad),
            cornerWidth: cr + glowPad * 0.5, cornerHeight: cr + glowPad * 0.5, transform: nil)
          ctx.addPath(glow); ctx.setFillColor(rgba(0xfff6d6, 0.36)); ctx.fillPath()
        }
        let hole = CGPath(roundedRect: holeRect, cornerWidth: cr, cornerHeight: cr, transform: nil)
        ctx.addPath(hole); ctx.setFillColor(lightbox ? rgba(0xfaf7f0) : rgba(stock.sprocketCut)); ctx.fillPath()
      }
      let topCount = max(2, Int((len - rim * 0.3) / step))
      for i in 0..<topCount {
        let cx = len - (CGFloat(i) + 0.5) * step
        if cx - pw * 0.5 < rNose * 0.55 { break }
        punch(cx, rim * 0.35)
      }
      let botCount = max(1, Int((len - sEnd - rim * 0.1) / step))
      for i in 0..<botCount {
        let cx = len - (CGFloat(i) + 0.5) * step
        if cx - pw * 0.5 < sEnd + rim * 0.12 { break }
        punch(cx, h - rim * 0.35)
      }
    }

    ctx.saveGState()
    let tx = len * 0.54, ty = h * 0.31
    if !sideStart {
      ctx.translateBy(x: tx, y: ty); ctx.scaleBy(x: -1, y: 1); ctx.translateBy(x: -tx, y: -ty)
    }
    let fs = max(5, min(h * 0.068, len * 0.105))
    drawText(ctx, sideStart ? "START ▶" : "◀ END", at: CGPoint(x: tx, y: ty), fontName: "Menlo-Bold", size: fs, hex: edgeInk, alpha: 0.78)
    ctx.restoreGState()
    ctx.restoreGState()
  }

  // MARK: - 3D PBR & Classic 2D 35mm Film Canister (All 10 Real-World Stocks!)

  private static func drawCanister(
    _ ctx: CGContext, slotX: CGFloat, slotW: CGFloat, stripH: CGFloat,
    roll: Int, sideStart: Bool, factor: Double, usePBR3D: Bool
  ) {
    guard slotW > 8, stripH > 8 else { return }
    let lipRight = sideStart
    let stripSpanV = FilmCanisterStudio.stripBotV - FilmCanisterStudio.stripTopV
    let spriteH = stripH / stripSpanV
    let spriteW = spriteH * FilmCanisterStudio.canisterAspect
    let pixelH = spriteH * CGFloat(factor)
    let renderW = pixelH > 900 ? 768 : pixelH > 460 ? 512 : 320

    if usePBR3D, let pbr = FilmCanisterStudio.cachedCanisterImage(roll: roll, lipRight: lipRight, width: renderW) {
      let seamX = sideStart ? (slotX + slotW) : slotX
      let seamU = sideStart ? FilmCanisterStudio.seamURight : FilmCanisterStudio.seamULeft
      let spriteX = seamX - seamU * spriteW
      let spriteY = -FilmCanisterStudio.stripTopV * spriteH

      // Soft AO shadow cast onto adjacent 35mm strip emerging from velvet mouth
      let aoW = stripH * 0.24
      if let ao = CGGradient(
        colorsSpace: srgb,
        colors: [rgba(0x060504, 0.62), rgba(0x0c0906, 0.20), rgba(0x0c0906, 0.0)] as CFArray,
        locations: [0, 0.42, 1])
      {
        ctx.saveGState()
        let aoRect = sideStart ? CGRect(x: seamX - 1, y: 0, width: aoW + 1, height: stripH) : CGRect(x: seamX - aoW, y: 0, width: aoW + 1, height: stripH)
        ctx.clip(to: aoRect)
        ctx.drawLinearGradient(ao, start: CGPoint(x: seamX, y: 0), end: CGPoint(x: sideStart ? seamX + aoW : seamX - aoW, y: 0), options: [])
        ctx.restoreGState()
      }
      ctx.saveGState()
      ctx.translateBy(x: spriteX, y: spriteY + spriteH)
      ctx.scaleBy(x: 1, y: -1)
      ctx.draw(pbr, in: CGRect(x: 0, y: 0, width: spriteW, height: spriteH))
      ctx.restoreGState()
      return
    }

    // Classic 2D Authentic Canister covering ALL 10 real-world film stocks!
    let spec = FilmCanisterStudio.spec(roll)
    let (bodyHex, accentHex, darkHex) = spec.swatches
    let lightText = [3, 5, 7, 9].contains(spec.index)
    let inkHex = lightText ? 0xf7f6f0 : 0x151311
    let headerHex = [3, 7, 9].contains(spec.index) ? 0x111214 : darkHex

    ctx.saveGState()
    ctx.translateBy(x: slotX, y: 0)

    let lipW = min(slotW * 0.14, stripH * 0.105)
    let cylW = min(slotW - lipW * 0.85, stripH * 0.72)
    let cylX = lipRight ? slotW - lipW * 0.78 - cylW : lipW * 0.78
    let lipX = lipRight ? slotW - lipW - 3 : -1
    let canH = stripH * 1.18
    let canTop = (stripH - canH) * 0.5
    let canBot = canTop + canH
    let capH = canH * 0.082
    let arc = cylW * 0.048
    let spoolW = cylW * 0.37
    let spoolH = canH * 0.135
    let spoolX = cylX + (cylW - spoolW) * 0.5
    let spoolTop = canTop - spoolH + arc * 0.35

    // AO shadow onto emerging film strip
    let seamX = lipRight ? slotW : 0
    let aoDir: CGFloat = lipRight ? 1 : -1
    if let ao = CGGradient(
      colorsSpace: srgb,
      colors: [rgba(0x080604, 0.58), rgba(0x0c0906, 0.20), rgba(0x0c0906, 0)] as CFArray,
      locations: [0, 0.42, 1])
    {
      ctx.saveGState()
      let aoR = lipRight ? CGRect(x: slotW - 2, y: 0, width: cylW * 0.28 + 2, height: stripH) : CGRect(x: -cylW * 0.28, y: 0, width: cylW * 0.28 + 2, height: stripH)
      ctx.clip(to: aoR)
      ctx.drawLinearGradient(ao, start: CGPoint(x: seamX, y: 0), end: CGPoint(x: seamX + aoDir * cylW * 0.28, y: 0), options: [])
      ctx.restoreGState()
    }

    // Cast shadow (Y-flipped context: negative height casts downward)
    ctx.saveGState()
    let sc = CGFloat(factor)
    ctx.setShadow(
      offset: CGSize(width: stripH * 0.02 * sc, height: -stripH * 0.04 * sc),
      blur: max(2, stripH * 0.065 * sc), color: rgba(0x16100a, 0.32))
    ctx.setFillColor(rgba(0x181512))
    ctx.addPath(CGPath(roundedRect: CGRect(x: cylX, y: canTop, width: cylW, height: canH), cornerWidth: arc * 1.2, cornerHeight: arc * 1.2, transform: nil))
    ctx.addPath(CGPath(roundedRect: CGRect(x: spoolX, y: spoolTop, width: spoolW, height: spoolH + 4), cornerWidth: spoolW * 0.12, cornerHeight: spoolW * 0.12, transform: nil))
    ctx.addPath(CGPath(roundedRect: CGRect(x: lipX, y: 0, width: lipW + 4, height: stripH), cornerWidth: 2, cornerHeight: 2, transform: nil))
    ctx.fillPath()
    ctx.restoreGState()

    // Velvet light-trap lip
    let flangeR = CGRect(x: lipX, y: canTop + capH * 0.55, width: lipW + 4, height: canH - capH * 1.1)
    ctx.saveGState()
    ctx.addPath(CGPath(roundedRect: flangeR, cornerWidth: lipW * 0.25, cornerHeight: lipW * 0.25, transform: nil)); ctx.clip()
    if let fg = CGGradient(
      colorsSpace: srgb,
      colors: (lipRight ? [0x080706, 0x1d1b19, 0x544f4a, 0x282522, 0x0c0b0a] : [0x0c0b0a, 0x282522, 0x544f4a, 0x1d1b19, 0x080706]).map { rgba($0) } as CFArray,
      locations: [0, 0.28, 0.52, 0.75, 1])
    {
      ctx.drawLinearGradient(fg, start: CGPoint(x: lipX, y: 0), end: CGPoint(x: lipX + lipW + 4, y: 0), options: [])
    }
    ctx.restoreGState()

    // Knurled top spool
    let spoolR = CGRect(x: spoolX, y: spoolTop + arc * 0.6, width: spoolW, height: canTop + 3 - (spoolTop + arc * 0.6))
    ctx.saveGState(); ctx.clip(to: spoolR)
    if let sg = CGGradient(
      colorsSpace: srgb,
      colors: [0x0b0b0c, 0x323438, 0x5f6166, 0x25262a, 0x0f1012, 0x2d2e32].map { rgba($0) } as CFArray,
      locations: [0, 0.20, 0.32, 0.45, 0.82, 1])
    {
      ctx.drawLinearGradient(sg, start: CGPoint(x: spoolX, y: 0), end: CGPoint(x: spoolX + spoolW, y: 0), options: [])
    }
    for i in 1..<7 {
      let fx = spoolX + spoolW * CGFloat(i) / 7
      ctx.setStrokeColor(i <= 2 ? rgba(0xfffcf4, 0.20) : rgba(0x000000, 0.45))
      ctx.setLineWidth(max(0.5, spoolW * 0.025))
      ctx.move(to: CGPoint(x: fx, y: spoolTop + arc * 0.95)); ctx.addLine(to: CGPoint(x: fx, y: canTop - 1)); ctx.strokePath()
    }
    ctx.restoreGState()
    ctx.setFillColor(rgba(0x1e1f22)); ctx.fillEllipse(in: CGRect(x: spoolX, y: spoolTop, width: spoolW, height: arc * 1.24))

    // Cylindrical barrel & litho artwork
    let bodyTop = canTop + capH * 0.85, bodyH = canH - capH * 1.7
    let barrel = CGMutablePath()
    barrel.move(to: CGPoint(x: cylX, y: bodyTop))
    barrel.addQuadCurve(to: CGPoint(x: cylX + cylW, y: bodyTop), control: CGPoint(x: cylX + cylW * 0.5, y: bodyTop - arc * 0.6))
    barrel.addLine(to: CGPoint(x: cylX + cylW, y: bodyTop + bodyH))
    barrel.addQuadCurve(to: CGPoint(x: cylX, y: bodyTop + bodyH), control: CGPoint(x: cylX + cylW * 0.5, y: bodyTop + bodyH + arc * 0.65))
    barrel.closeSubpath()

    ctx.saveGState(); ctx.addPath(barrel); ctx.clip()
    ctx.setFillColor(rgba(bodyHex)); ctx.fill(CGRect(x: cylX, y: bodyTop - arc, width: cylW, height: bodyH + arc * 2))
    ctx.setFillColor(rgba(headerHex))
    ctx.fill(CGRect(x: cylX, y: bodyTop - arc, width: cylW, height: bodyH * 0.075 + arc))
    ctx.fill(CGRect(x: cylX, y: bodyTop + bodyH * 0.925, width: cylW, height: bodyH * 0.085 + arc))

    let dxW = cylW * 0.19
    let dxX = lipRight ? cylX + cylW - dxW - cylW * 0.025 : cylX + cylW * 0.025
    let labelLeft = lipRight ? cylX : dxX + dxW
    let labelW = cylW - dxW - cylW * 0.025

    // Stock accent stripe
    let stripeW = labelW * 0.22
    let stripeX = lipRight ? labelLeft : labelLeft + labelW - stripeW
    ctx.setFillColor(rgba(accentHex))
    ctx.fill(CGRect(x: stripeX, y: bodyTop + bodyH * 0.075, width: stripeW, height: bodyH * 0.85))

    // 2×6 DX matrix
    ctx.setFillColor(rgba(0x141517)); ctx.fill(CGRect(x: dxX, y: bodyTop + bodyH * 0.075, width: dxW, height: bodyH * 0.85))
    let cellH = (bodyH * 0.38) / 6, cellW = dxW * 0.36
    for r in 0..<6 {
      for c in 0..<2 {
        let cond = r == 0 || ((r * 3 + c * 5 + spec.index) % 3) != 0
        ctx.setFillColor(rgba(cond ? 0xd8dbdf : 0x1e1d1b))
        ctx.fill(CGRect(x: dxX + dxW * 0.10 + CGFloat(c) * (cellW + dxW * 0.08), y: bodyTop + bodyH * 0.12 + CGFloat(r) * cellH + 1, width: cellW, height: max(1, cellH - 2)))
      }
    }

    // Upright rotated typography
    ctx.saveGState()
    ctx.translateBy(x: labelLeft + labelW * 0.56, y: bodyTop + bodyH * 0.50)
    ctx.rotate(by: .pi * 0.5)
    drawText(ctx, spec.brand, at: CGPoint(x: 0, y: -labelW * 0.18), fontName: "HelveticaNeue-Bold", size: max(5.5, min(bodyH * 0.12, labelW * 0.21)), hex: inkHex)
    drawText(ctx, spec.name, at: CGPoint(x: 0, y: labelW * 0.08), fontName: "HelveticaNeue-Bold", size: max(6.5, min(bodyH * 0.15, labelW * 0.24)), hex: inkHex)
    drawText(ctx, "ISO \(spec.iso) · 36 EXP", at: CGPoint(x: 0, y: labelW * 0.28), fontName: "Menlo-Regular", size: max(4, min(bodyH * 0.045, labelW * 0.08)), hex: inkHex, alpha: 0.78)
    ctx.restoreGState()

    // 3D cylindrical specular lighting wrap
    if let cylG = CGGradient(
      colorsSpace: srgb,
      colors: [
        rgba(0x080604, 0.58), rgba(0x080604, 0.24), rgba(0xfffaeb, 0.05), rgba(0xfffdf4, 0.22),
        rgba(0xfffcf0, 0.08), rgba(0x000000, 0.02), rgba(0x080604, 0.24), rgba(0x080604, 0.50), rgba(0xfff4da, 0.14),
      ] as CFArray,
      locations: [0, 0.11, 0.24, 0.32, 0.40, 0.60, 0.79, 0.93, 1])
    {
      ctx.drawLinearGradient(cylG, start: CGPoint(x: cylX, y: 0), end: CGPoint(x: cylX + cylW, y: 0), options: [])
    }
    ctx.restoreGState()

    // Crimped black steel end caps
    for isTop in [true, false] {
      let y0 = isTop ? canTop : canBot - capH, y1 = isTop ? canTop + capH : canBot
      let cap = CGMutablePath()
      cap.move(to: CGPoint(x: cylX - 1.5, y: y0))
      cap.addQuadCurve(to: CGPoint(x: cylX + cylW + 1.5, y: y0), control: CGPoint(x: cylX + cylW * 0.5, y: y0 + (isTop ? -arc * 0.85 : -arc * 0.35)))
      cap.addLine(to: CGPoint(x: cylX + cylW + 1.5, y: y1))
      cap.addQuadCurve(to: CGPoint(x: cylX - 1.5, y: y1), control: CGPoint(x: cylX + cylW * 0.5, y: y1 + (isTop ? -arc * 0.5 : arc * 0.85)))
      cap.closeSubpath()
      ctx.saveGState(); ctx.addPath(cap); ctx.clip()
      if let cg = CGGradient(
        colorsSpace: srgb,
        colors: [0x070708, 0x2c2c30, 0x83858c, 0x262629, 0x0a0a0c, 0x34353a, 0x101012].map { rgba($0) } as CFArray,
        locations: [0, 0.18, 0.28, 0.36, 0.76, 0.92, 1])
      {
        ctx.drawLinearGradient(cg, start: CGPoint(x: cylX - 1.5, y: 0), end: CGPoint(x: cylX + cylW + 1.5, y: 0), options: [])
      }
      ctx.restoreGState()
      let beadY = isTop ? y1 - capH * 0.22 : y0 + capH * 0.22
      ctx.setStrokeColor(rgba(0xfffcf5, 0.38)); ctx.setLineWidth(max(0.7, capH * 0.12))
      ctx.move(to: CGPoint(x: cylX, y: beadY))
      ctx.addQuadCurve(to: CGPoint(x: cylX + cylW, y: beadY), control: CGPoint(x: cylX + cylW * 0.5, y: beadY + (isTop ? -arc * 0.45 : arc * 0.45)))
      ctx.strokePath()
    }
    ctx.restoreGState()
  }

  // MARK: - Molded 35mm Reversal Slide Mount (`drawPhysicalSlideMount`)

  private static func drawPhysicalSlideMount(
    _ ctx: CGContext, _ p: Project, _ card: Card, index: Int, stock: StockPalette, edgeInk: Int,
    factor: Double
  ) {
    let b = card.box
    let w = b.width, h = b.height
    let s = min(w, h)
    let window = SlideGeometry.aperture(CGRect(origin: .zero, size: b.size))
    let ix = window.minX, iy = window.minY
    let iw = window.width, ih = window.height
    let outerR = s * 0.042
    let light = stock.isLight
    var rng = DemoRNG(UInt32(truncatingIfNeeded: p.seed ^ UInt64(index * 131 + 314)))

    ctx.saveGState()
    ctx.translateBy(x: b.midX, y: b.midY)
    ctx.rotate(by: card.rotation)
    ctx.translateBy(x: -w * 0.5, y: -h * 0.5)

    let bodyPath = CGPath(roundedRect: CGRect(x: 0, y: 0, width: w, height: h), cornerWidth: outerR, cornerHeight: outerR, transform: nil)
    let sc = CGFloat(factor)
    ctx.saveGState()
    ctx.setShadow(
      offset: CGSize(width: s * 0.010 * sc, height: -s * 0.024 * sc),
      blur: max(3, s * 0.055 * sc), color: rgba(0x1c140c, 0.26))
    ctx.addPath(bodyPath); ctx.setFillColor(rgba(light ? 0xd7d0c2 : stock.frameBg)); ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState(); ctx.addPath(bodyPath); ctx.clip()
    if let bg = CGGradient(
      colorsSpace: srgb,
      colors: (light ? [0xfffdf7, 0xf5f1e7, 0xe5dec9] : [stock.base, stock.base, stock.frameBg]).map { rgba($0) } as CFArray,
      locations: [0, 0.48, 1])
    {
      ctx.drawLinearGradient(bg, start: .zero, end: CGPoint(x: w * 0.85, y: h), options: [])
    }

    // Satin bead-blasted matte styrene stipple (batched into two paths)
    let darkStipple = CGMutablePath()
    let lightStipple = CGMutablePath()
    let dotR = max(0.35, s * 0.0016)
    for i in 0..<120 {
      let px = CGFloat(rng.next()) * w, py = CGFloat(rng.next()) * h
      if px > ix && px < ix + iw && py > iy && py < iy + ih { continue }
      let rect = CGRect(x: px - dotR, y: py - dotR, width: dotR * 2, height: dotR * 2)
      if i % 2 == 1 { darkStipple.addEllipse(in: rect) } else { lightStipple.addEllipse(in: rect) }
    }
    ctx.setFillColor(light ? rgba(0x5c5042, 0.048) : rgba(0x000000, 0.16))
    ctx.addPath(darkStipple); ctx.fillPath()
    ctx.setFillColor(light ? rgba(0xffffff, 0.24) : rgba(0xfffaf2, 0.055))
    ctx.addPath(lightStipple); ctx.fillPath()

    // Outer chamfer highlight & contour
    let rim = max(0.8, s * 0.0075)
    ctx.addPath(CGPath(roundedRect: CGRect(x: rim * 0.5, y: rim * 0.5, width: w - rim, height: h - rim), cornerWidth: max(1, outerR - rim * 0.5), cornerHeight: max(1, outerR - rim * 0.5), transform: nil))
    ctx.setStrokeColor(light ? rgba(0xffffff, 0.88) : rgba(0xfffaf2, 0.18)); ctx.setLineWidth(rim); ctx.strokePath()
    ctx.addPath(bodyPath); ctx.setStrokeColor(light ? rgba(0x5c4e3c, 0.28) : rgba(0x000000, 0.55)); ctx.setLineWidth(max(0.7, s * 0.005)); ctx.strokePath()

    // Stepped 3D recessed film-gate bevel window
    let bevel = max(2.0, s * 0.022)
    let bx = ix - bevel, by = iy - bevel, bw = iw + bevel * 2, bh = ih + bevel * 2
    func fillBevel(_ pts: [(CGFloat, CGFloat)], _ hex: Int, _ al: Double) {
      ctx.beginPath()
      ctx.move(to: CGPoint(x: pts[0].0, y: pts[0].1))
      for pt in pts.dropFirst() { ctx.addLine(to: CGPoint(x: pt.0, y: pt.1)) }
      ctx.closePath(); ctx.setFillColor(rgba(hex, al)); ctx.fillPath()
    }
    fillBevel([(bx, by), (bx + bw, by), (ix + iw, iy), (ix, iy)], light ? 0x544838 : 0x000000, light ? 0.34 : 0.68)
    fillBevel([(bx, by), (ix, iy), (ix, iy + ih), (bx, by + bh)], light ? 0x544838 : 0x000000, light ? 0.24 : 0.52)
    fillBevel([(bx, by + bh), (bx + bw, by + bh), (ix + iw, iy + ih), (ix, iy + ih)], light ? 0xffffff : 0xfffaf0, light ? 0.92 : 0.22)
    fillBevel([(bx + bw, by), (ix + iw, iy), (ix + iw, iy + ih), (bx + bw, by + bh)], light ? 0xfffdf8 : 0xfffaf0, light ? 0.72 : 0.14)
    ctx.setFillColor(rgba(0x151311))
    ctx.fill(CGRect(x: ix - bevel * 0.24, y: iy - bevel * 0.24, width: iw + bevel * 0.48, height: ih + bevel * 0.48))

    // Embossed thumb-grip knurling ridges on left & right rails
    for sideX in [ix * 0.46, w - ix * 0.46] {
      let rw = ix * 0.44, rh = max(1.0, s * 0.0085)
      for j in -4...4 {
        let cy = h * 0.5 + CGFloat(j) * s * 0.025
        ctx.addPath(CGPath(roundedRect: CGRect(x: sideX - rw * 0.5, y: cy - rh * 0.5, width: rw, height: rh), cornerWidth: rh * 0.5, cornerHeight: rh * 0.5, transform: nil))
        ctx.setFillColor(light ? rgba(0x483a2c, 0.22) : rgba(0x000000, 0.48)); ctx.fillPath()
        ctx.addPath(CGPath(roundedRect: CGRect(x: sideX - rw * 0.5, y: cy + rh * 0.35, width: rw, height: rh * 0.65), cornerWidth: rh * 0.3, cornerHeight: rh * 0.3, transform: nil))
        ctx.setFillColor(light ? rgba(0xffffff, 0.88) : rgba(0xfffaf0, 0.16)); ctx.fillPath()
      }
    }

    // Hot-stamped mount typography & glossy red enamel orientation dot
    let label = p.finish.rollName.trimmingCharacters(in: .whitespaces).isEmpty ? "POSITIVE SLIDE" : p.finish.rollName
    if p.decor.code {
      let fs = s * 0.044
      drawText(ctx, label, at: CGPoint(x: w * 0.5, y: iy * 0.51), fontName: "Menlo-Bold", size: fs, hex: edgeInk, alpha: 0.90, tracking: fs * 0.12, maxWidth: w * 0.68)
    }
    if p.finish.date, let dt = card.asset.date {
      let str = dt.formatted(.iso8601.year().month()).replacingOccurrences(of: "-", with: ".")
      drawText(ctx, str, at: CGPoint(x: w * 0.5, y: h - iy * 0.50), fontName: "Menlo-Regular", size: s * 0.036, hex: edgeInk, alpha: 0.80, tracking: s * 0.004, maxWidth: w * 0.48)
    }
    if p.decor.numbers {
      let serial = String(format: "%03d", p.decor.first + index)
      drawText(ctx, serial, at: CGPoint(x: w * 0.86, y: h - iy * 0.50), fontName: "Menlo-Bold", size: s * 0.036, hex: edgeInk, alpha: 0.85, maxWidth: w * 0.16)
      let dotX = w * 0.086, dotY = h - iy * 0.50, dotR = s * 0.012
      if let dg = CGGradient(colorsSpace: srgb, colors: [rgba(0xe07a5f), rgba(0xb44732), rgba(0x7a2718)] as CFArray, locations: [0, 0.55, 1]) {
        ctx.drawRadialGradient(dg, startCenter: CGPoint(x: dotX - dotR * 0.3, y: dotY - dotR * 0.3), startRadius: 0, endCenter: CGPoint(x: dotX, y: dotY), endRadius: dotR, options: [])
      }
      ctx.setFillColor(rgba(0xfff8f0, 0.55))
      ctx.fillEllipse(in: CGRect(x: dotX - dotR * 0.56, y: dotY - dotR * 0.56, width: dotR * 0.48, height: dotR * 0.48))
    }

    ctx.restoreGState()
    ctx.restoreGState()
  }
}

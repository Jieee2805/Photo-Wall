import Core
import CoreGraphics
import CoreText
import Foundation

/// 1:1 port of Demo's non-overlapping cartographic label placement, leader lines,
/// Risograph magazine pill badges (`editorial`), and crisp CoreGraphics stroke-halo text.
extension Press {
  @discardableResult func atlasLabels(
    _ g: MapProjection, _ a: Atlas, _ palette: AtlasPalette, _ u: Double, _ radius: Double,
    _ innerRect: CGRect, _ reserved: [CGRect], _ fibers: [[CGPoint]]
  ) -> Int {
    let d = a.cartography
    let look = d.look
    let v = innerRect.insetBy(dx: max(6.0, u * 0.012), dy: max(6.0, u * 0.012))
    var occupied = reserved
    var count = 0
    let fs = u * (a.mode == 3 ? 0.031 : 0.027) * d.labelSize
    let defaultFace =
      look == .clean || look == .radar
      ? "PingFangSC-Semibold"
      : look == .editorial ? "PingFangSC-Semibold" : "HiraMinProN-W3"
    let face = d.font == "PingFangSC-Medium" ? defaultFace : d.font
    let labels = MapVisit.group(g.sites, byCity: !d.group).sorted { $0.count > $1.count }

    let baseCandidates: [(Double, Double)] = [
      (1, 0), (-1, 0), (0, -1), (0, 1),
      (1, -1), (-1, 1), (-1, -1), (1, 1),
      (0, -2), (0, 2), (1, 2), (-1, 2), (-1, -2), (1, -2), (2, 0), (-2, 0),
    ]

    func clearThread(_ rect: CGRect) -> Bool {
      for poly in fibers {
        guard poly.count >= 2 else { continue }
        for i in 1..<poly.count {
          let p0 = poly[i - 1]
          let p1 = poly[i]
          if min(p0.x, p1.x) < rect.maxX && max(p0.x, p1.x) > rect.minX
            && min(p0.y, p1.y) < rect.maxY && max(p0.y, p1.y) > rect.minY
          {
            return false
          }
        }
      }
      return true
    }

    var fonts = [String: [Double: CTFont]]()
    func haloText(
      _ str: String, _ center: CGPoint, _ maxW: Double, _ size: Double, _ fontName: String,
      _ fillHex: Int, _ fillAlpha: Double, _ haloHex: Int, _ haloAlpha: Double
    ) {
      guard !str.isEmpty, maxW > 2, size > 1 else { return }
      let ctFont = fonts[fontName]?[size] ?? DemoFontResolver.font(fontName, size: size)
      fonts[fontName, default: [:]][size] = ctFont
      let strokeAttr = NSAttributedString(
        string: str,
        attributes: [
          .init(kCTFontAttributeName as String): ctFont,
          .init(kCTStrokeColorAttributeName as String): color(haloHex, haloAlpha),
          .init(kCTStrokeWidthAttributeName as String): 24.0,
        ])
      let fillAttr = NSAttributedString(
        string: str,
        attributes: [
          .init(kCTFontAttributeName as String): ctFont,
          .init(kCTForegroundColorAttributeName as String): color(fillHex, fillAlpha),
        ])
      let strokeLine = CTLineCreateWithAttributedString(strokeAttr)
      let fillLine = CTLineCreateWithAttributedString(fillAttr)
      let width = CTLineGetTypographicBounds(fillLine, nil, nil, nil)
      let scale = min(1.0, maxW / max(1.0, width))

      c.saveGState()
      c.translateBy(x: center.x, y: center.y)
      c.scaleBy(x: scale, y: -scale)
      c.setLineJoin(.round)
      c.setMiterLimit(2)
      c.textMatrix = .identity
      let baselineY = (CTFontGetDescent(ctFont) - CTFontGetAscent(ctFont)) * 0.5
      c.textPosition = CGPoint(x: -width * 0.5, y: baselineY)
      CTLineDraw(strokeLine, c)
      c.textPosition = CGPoint(x: -width * 0.5, y: baselineY)
      CTLineDraw(fillLine, c)
      c.restoreGState()
    }

    let haloHex = look == .radar ? palette.sea : palette.paper
    let haloAlpha = palette.isDark ? 0.86 : 0.92

    for site in labels where !site.name.isEmpty {
      if !d.allLabels && count >= d.labelLimit { break }
      let q = g.point(g.unwrap(site.lon), site.lat)
      guard v.contains(q) else { continue }
      let title = site.name + (a.mode == 3 && site.count > 0 ? "  \(site.count)" : "")
      let latin =
        (d.bilingual ?? true) && !d.english && site.name != site.latin
        ? site.latin.uppercased() : ""
      let units = max(
        title.unicodeScalars.reduce(0.0) { $0 + ($1.value > 255 ? 1.08 : 0.66) },
        Double(latin.count) * 0.36)
      let editorial = look == .editorial
      let hw = min(innerRect.width * 0.22, fs * (0.34 + units * 0.50) + (editorial ? fs * 0.36 : 0))
      let hh =
        fs * (latin.isEmpty ? (editorial ? 0.92 : 0.76) : (editorial ? 1.24 : 1.08))

      var chosen: (rect: CGRect, cdx: Double, cdy: Double)?
      let ringSteps = d.allLabels ? 14 * 24 : 4 * 24
      for index in 0..<(baseCandidates.count + ringSteps) {
        let cdx: Double
        let cdy: Double
        if index < baseCandidates.count {
          cdx = baseCandidates[index].0
          cdy = baseCandidates[index].1
        } else {
          let n = index - baseCandidates.count
          let ring = Double(n / 24 + 1)
          let theta = (Double(n % 24) + ring * 0.37) * .pi / 12.0
          let dist = u * (0.046 + ring * 0.021)
          cdx = (cos(theta) * dist) / (hw + radius * 2.6)
          cdy = (sin(theta) * dist) / (hh + radius * 2.6)
        }
        let cx = q.x + cdx * (hw + radius * 2.6)
        let cy = q.y + cdy * (hh + radius * 2.6)
        let rect = CGRect(x: cx - hw, y: cy - hh, width: 2 * hw, height: 2 * hh)
        guard v.contains(rect), !occupied.contains(where: { $0.intersects(rect) }) else { continue }
        guard clearThread(rect) else { continue }
        chosen = (rect, cdx, cdy)
        break
      }

      guard let match = chosen else { continue }
      let rect = match.rect
      occupied.append(rect.insetBy(dx: -fs * 0.22, dy: -fs * 0.28))
      count += 1

      let dx = rect.midX - q.x
      let dy = rect.midY - q.y
      let dist = hypot(dx, dy)
      let needsLeader =
        abs(match.cdx * match.cdy) > 0.01
        || abs(match.cdx) + abs(match.cdy) > 1.01
        || dist > u * 0.066

      c.saveGState()
      if needsLeader && dist > radius * 1.8 {
        let f = (radius * 1.75) / max(0.001, dist)
        let kf = min(hw / max(0.001, abs(dx)), hh / max(0.001, abs(dy)))
        let lx0 = q.x + dx * f
        let ly0 = q.y + dy * f
        let lx1 = rect.midX - dx * kf
        let ly1 = rect.midY - dy * kf
        c.setStrokeColor(color(palette.ink, 0.48))
        c.setLineWidth(max(0.55, u * 0.0011))
        c.move(to: CGPoint(x: lx0, y: ly0))
        c.addLine(to: CGPoint(x: lx1, y: ly1))
        c.strokePath()
        if look != .classic {
          let dotR = max(0.85, u * 0.0017)
          c.setFillColor(color(palette.ink, 0.62))
          c.fillEllipse(in: CGRect(x: lx1 - dotR, y: ly1 - dotR, width: dotR * 2, height: dotR * 2))
        }
      }

      if editorial {
        // Unified two-line Risograph magazine pill badge enclosing both CJK & Latin!
        let pillW = max(hw * 1.88, fs * 2.2)
        let pillH = latin.isEmpty ? fs * 1.38 : fs * 1.96
        let pillR = latin.isEmpty ? pillH * 0.48 : min(pillH * 0.34, fs * 0.56)
        let pillRect = CGRect(
          x: rect.midX - pillW * 0.5, y: rect.midY - pillH * 0.5, width: pillW, height: pillH)
        c.setFillColor(color(palette.ink, palette.isDark ? 0.46 : 0.20))
        c.addPath(
          CGPath(
            roundedRect: pillRect.offsetBy(dx: 1.6, dy: 1.8), cornerWidth: pillR,
            cornerHeight: pillR, transform: nil))
        c.fillPath()

        let bubble = CGPath(
          roundedRect: pillRect, cornerWidth: pillR, cornerHeight: pillR, transform: nil)
        c.setFillColor(color(palette.paper))
        c.addPath(bubble)
        c.fillPath()
        c.setStrokeColor(color(palette.ink, 0.84))
        c.setLineWidth(max(0.7, u * 0.0016))
        c.addPath(bubble)
        c.strokePath()

        let titleY = rect.midY - (latin.isEmpty ? -fs * 0.03 : fs * 0.30)
        text(
          title,
          CGRect(
            x: rect.midX - pillW * 0.44, y: titleY - fs * 0.52, width: pillW * 0.88,
            height: fs * 1.04),
          palette.ink, face, 0.84)
        if !latin.isEmpty {
          let subFs = fs * 0.41
          text(
            latin,
            CGRect(
              x: rect.midX - pillW * 0.44, y: rect.midY + fs * 0.48 - subFs * 0.65,
              width: pillW * 0.88, height: subFs * 1.3), palette.ink, "Menlo-Bold", 0.84,
            alpha: 0.64)
        }
      } else {
        haloText(
          title, CGPoint(x: rect.midX, y: rect.midY - (latin.isEmpty ? 0 : fs * 0.25)),
          hw * 2, fs, face, palette.ink, 0.94, haloHex, haloAlpha)
        if !latin.isEmpty {
          haloText(
            latin, CGPoint(x: rect.midX, y: rect.midY + fs * 0.54), hw * 2, fs * 0.44, "Menlo",
            palette.ink, look == .radar ? 0.68 : 0.72, haloHex, haloAlpha)
        }
      }
      c.restoreGState()
    }
    return count
  }
}

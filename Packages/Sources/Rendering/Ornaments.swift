import Composition
import Core
import CoreGraphics
import Foundation

extension Press {
  func ornaments(_ p: Project, _ s: Spread, _ ink: Int) {
    let f = p.finish
    let w = s.size.width
    let h = s.size.height
    let unit = min(w, h)
    let pad = unit * p.margin
    text(
      f.signature, CGRect(x: w * 0.66, y: h - pad * 0.85, width: w * 0.30, height: unit * 0.027),
      ink, p.font)
    if p.style == .wall && p.decor.mount != 2 {
      text(
        f.quote, CGRect(x: pad, y: h - pad * 0.94, width: w * 0.51, height: unit * 0.032), ink,
        p.font)
    }
    switch p.style {
    case .calendar, .gallery, .film, .book:
      break
    case .wall:
      if f.season {
        var seen = Set<Int>()
        for card in s.cards where card.asset.month > 0 {
          let season = card.asset.month % 12 / 3
          guard seen.insert(season).inserted else { continue }
          let rect = CGRect(
            x: card.box.minX, y: card.box.minY, width: unit * 0.085, height: unit * 0.032)
          c.setFillColor(color(0xfffdf4))
          c.fill(rect)
          text(["冬 WINTER", "春 SPRING", "夏 SUMMER", "秋 FALL"][season], rect, ink, p.font, 0.48)
        }
      }
      if f.stamp {
        c.saveGState()
        c.translateBy(x: w * 0.895, y: h * 0.86)
        c.rotate(by: -0.23)
        c.setAlpha(0.84)
        let r = unit * 0.084
        c.setStrokeColor(color(f.stampInk))
        for scale in [1.0, 0.92] {
          c.setLineWidth(r * (scale == 1 ? 0.035 : 0.012))
          c.strokeEllipse(
            in: CGRect(x: -r * scale, y: -r * scale, width: 2 * r * scale, height: 2 * r * scale))
        }
        text(
          f.stampText, CGRect(x: -r * 0.82, y: -r * 0.37, width: 1.64 * r, height: r * 0.7),
          f.stampInk, p.font)
        text(
          "Y O H A K U", CGRect(x: -r * 0.62, y: r * 0.34, width: r * 1.24, height: r * 0.24),
          f.stampInk)
        c.restoreGState()
      }
      if f.botanical && p.decor.mount != 2 {
        c.saveGState()
        c.translateBy(x: pad, y: h * 0.87)
        c.rotate(by: 0.36)
        c.setStrokeColor(color(0x526037))
        c.setLineWidth(unit * 0.002)
        c.move(to: .zero)
        c.addLine(to: CGPoint(x: 0, y: -unit * 0.21))
        c.strokePath()
        for i in 0..<11 {
          c.saveGState()
          c.translateBy(x: 0, y: -unit * (0.024 + 0.016 * Double(i)))
          c.rotate(by: i % 2 == 0 ? 0.9 : -0.85)
          c.setFillColor(color(i % 2 == 0 ? 0x7c8b59 : 0x536749, 0.91))
          c.fillEllipse(
            in: CGRect(
              x: -unit * 0.012, y: -unit * 0.065, width: unit * 0.024, height: unit * 0.065))
          c.restoreGState()
        }
        c.restoreGState()
      }
    default: break
    }
  }
}

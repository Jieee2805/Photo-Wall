import Core
import CoreGraphics
import Foundation

extension Press {
  /// Render the contact shadow and paper backing before clipping to the sheet.
  func mapShadow(
    _ sheet: CGPath, _ box: CGRect, _ unit: Double, _ look: MapLook, _ oak: Bool,
    _ palette: AtlasPalette
  ) {
    let w = box.width
    let h = box.height
    func cast(
      _ path: CGPath, _ dx: Double, _ dy: Double, _ radius: Double, _ ink: CGColor, _ fill: CGColor
    ) {
      let px = hypot(c.ctm.a, c.ctm.b)
      c.setFillColor(fill)
      c.setShadow(offset: CGSize(width: dx * px, height: -dy * px), blur: radius * px, color: ink)
      c.addPath(path)
      c.fillPath()
    }
    c.saveGState()
    defer { c.restoreGState() }
    if oak {
      cast(
        sheet, unit * 0.005, unit * 0.012, max(4, unit * 0.025), color(0x1c140c, 0.28),
        color(0x5a3e24))
    } else if look == .clean || look == .radar {
      let paper = color(look == .radar ? 0x0e161f : 0xffffff)
      cast(
        sheet, 0, unit * 0.009, max(4, unit * 0.022),
        look == .radar ? color(0x060a10, 0.34) : color(0x181c24, 0.16), paper)
      cast(
        sheet, 0, unit * 0.002, max(1.5, unit * 0.005),
        look == .radar ? color(0x060a10, 0.28) : color(0x181c24, 0.10), paper)
    } else {
      let curl = CGMutablePath()
      curl.move(to: CGPoint(x: box.minX + w * 0.04, y: box.minY + h * 0.72))
      curl.addQuadCurve(
        to: CGPoint(x: box.minX + w * 0.96, y: box.minY + h * 0.72),
        control: CGPoint(x: box.midX, y: box.minY + h * 0.90))
      curl.addLine(to: CGPoint(x: box.minX + w * 0.995, y: box.minY + h * 0.995))
      curl.addQuadCurve(
        to: CGPoint(x: box.minX + w * 0.005, y: box.minY + h * 0.995),
        control: CGPoint(x: box.midX, y: box.minY + h * 0.97))
      curl.closeSubpath()
      cast(
        curl, unit * 0.003, unit * 0.008, max(3, unit * 0.019), color(0x261c12, 0.18),
        color(0x2a2016, 0.85))
      cast(
        sheet, unit * 0.0015, unit * 0.003, max(1.5, unit * 0.006), color(0x1e160e, 0.20),
        color(palette.paper))
    }
  }
}

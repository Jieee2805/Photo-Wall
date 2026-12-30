import Composition
import Core
import CoreGraphics
import Foundation

extension Press {
  func lettering(_ art: LineArt, _ s: Sticker, _ w: Double) {
    c.setStrokeColor(color(s.ink, 0.85))
    c.setLineCap(.round)
    if art == .handwriting {
      text(
        s.title, CGRect(x: -w * 0.5, y: -w * 0.2, width: w, height: w * 0.4), s.ink, s.font, 0.67)
      c.setLineWidth(w * 0.003)
      c.move(to: CGPoint(x: -w * 0.4, y: w * 0.1))
      c.addQuadCurve(to: CGPoint(x: w * 0.41, y: w * 0.07), control: CGPoint(x: 0, y: w * 0.056))
      c.strokePath()
      return
    }
    let r = w * 0.327
    c.translateBy(x: w * 0.167, y: 0)
    for radius in [r, r * 0.8] {
      c.setLineWidth(radius == r ? w * 0.012 : w * 0.006)
      c.strokeEllipse(in: CGRect(x: -radius, y: -radius, width: radius * 2, height: radius * 2))
    }
    c.setLineWidth(w * 0.002)
    for i in 0..<96 {
      let angle = Double(i) * Double.pi / 48
      c.move(to: CGPoint(x: cos(angle) * r * 0.83, y: sin(angle) * r * 0.83))
      c.addLine(to: CGPoint(x: cos(angle) * r * 0.97, y: sin(angle) * r * 0.97))
    }
    c.strokePath()
    c.setLineWidth(w * 0.005)
    for sign in [-1.0, 1.0] {
      c.move(to: CGPoint(x: -r * 0.75, y: r * 0.23 * sign))
      c.addLine(to: CGPoint(x: r * 0.75, y: r * 0.23 * sign))
    }
    c.strokePath()
    text(
      s.title, CGRect(x: -r * 0.7, y: -r * 0.23, width: r * 1.4, height: r * 0.46), s.ink,
      "Georgia", 0.57)
    for (i, word) in ["POSTMARK", s.subtitle].enumerated() {
      text(
        word,
        CGRect(x: -r * 0.55, y: (i == 0 ? -0.62 : 0.29) * r, width: r * 1.1, height: r * 0.33),
        s.ink, "Menlo-Bold", 0.5)
    }
    c.setLineWidth(w * 0.007)
    for row in 0..<4 {
      let y = (Double(row) - 1.5) * r * 0.2
      for i in 0...52 {
        let p = CGPoint(x: -2.03 * r + Double(i) * r / 52, y: y + sin(Double(i) * 0.31) * r * 0.085)
        if i == 0 { c.move(to: p) } else { c.addLine(to: p) }
      }
      c.strokePath()
    }
  }
  func journey(_ scene: Spread, _ v: WallCraft, _ corner: Int) {
    let side = min(scene.size.width, scene.size.height)
    let pad = side * v.inset
    let w = (side - 2 * pad) * 0.068 * v.sealScale
    let top = corner >= 2
    let left = corner == 1 || corner == 3
    let x = pad + w / 2 + (scene.size.width - 2 * pad - w) * v.sealX
    let y = pad + w / 2 + (scene.size.height - 2 * pad - w) * v.sealY
    c.saveGState()
    defer { c.restoreGState() }
    c.translateBy(x: left ? x : scene.size.width - x, y: top ? y : scene.size.height - y)
    let disk = CGRect(x: -w / 2, y: -w / 2, width: w, height: w)
    c.setFillColor(color(0x321806, 0.19))
    c.fillEllipse(
      in: disk.insetBy(dx: w * 0.015, dy: w * 0.015).offsetBy(dx: w * 0.003, dy: w * 0.015))
    c.setFillColor(color(0xfdfbee, 0.94))
    c.fillEllipse(in: disk)
    c.setStrokeColor(color(0xf3e6d2, 0.92))
    c.setLineWidth(max(0.8, w * 0.008))
    c.strokeEllipse(in: disk.insetBy(dx: w * 0.004, dy: w * 0.004))
    c.setLineCap(.round)
    var rng = PrintRandom(4051)
    for (radius, width) in [(0.454, 0.018), (0.414, 0.006), (0.329, 0.009)] {
      c.setLineWidth(w * width)
      for j in 0..<144 {
        let theta = Double(j) * .pi / 72
        let r = w * (radius + 0.002 * rng.next())
        c.setStrokeColor(color(v.sealInk, 0.44 + 0.51 * rng.next()))
        c.move(to: CGPoint(x: r * cos(theta), y: r * sin(theta)))
        c.addLine(to: CGPoint(x: r * cos(theta + 0.046), y: r * sin(theta + 0.046)))
        c.strokePath()
      }
    }
    c.setStrokeColor(color(v.sealInk, 0.78))
    for i in 0..<48 {
      let a = Double(i) * .pi / 24
      let r = i % 6 == 0 ? 0.402 : 0.39
      c.setLineWidth(w * (i % 6 == 0 ? 0.012 : 0.005))
      c.move(to: CGPoint(x: w * 0.355 * cos(a), y: w * 0.355 * sin(a)))
      c.addLine(to: CGPoint(x: w * r * cos(a), y: w * r * sin(a)))
      c.strokePath()
    }
    c.setLineWidth(w * 0.01)
    for y in [-0.103, 0.095] {
      c.move(to: CGPoint(x: -0.267 * w, y: w * y))
      c.addLine(to: CGPoint(x: 0.267 * w, y: w * y))
      c.strokePath()
    }
    let main = v.sealMiddle.isEmpty ? (top ? "旅途记忆" : "JOURNEY") : v.sealMiddle
    let sub = v.sealBottom.isEmpty ? (top ? "YOHAKU" : "\(scene.cards.count) FRAMES") : v.sealBottom
    let defaultFont = v.sealFont == "Georgia-Bold" || v.sealFont.isEmpty
    let topFont = defaultFont ? "HiraMinProN-W3" : v.sealFont
    let midFont = defaultFont ? "HiraMinProN-W6" : v.sealFont
    let botFont = defaultFont ? "Menlo-Regular" : v.sealFont
    text(
      v.sealTitle, CGRect(x: -0.19 * w, y: -0.251 * w, width: 0.38 * w, height: w * 0.132),
      v.sealInk, topFont, 0.63)
    text(
      main, CGRect(x: -0.27 * w, y: -0.096 * w, width: 0.54 * w, height: 0.192 * w), v.sealInk,
      midFont, 0.67)
    text(
      sub, CGRect(x: -0.23 * w, y: 0.116 * w, width: 0.46 * w, height: 0.12 * w), v.sealInk,
      botFont, 0.53)
  }
}

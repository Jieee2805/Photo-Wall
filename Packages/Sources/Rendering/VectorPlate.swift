import CoreGraphics
import Foundation
import Synchronization

/// Build-time illustration records, never read from documents. Coordinates refer to
/// the original design grid. Only compiled-in stock names participate in this cache.
struct VectorPlate: Sendable {
  private static let library = Mutex<[String: VectorPlate]>([:])
  private let values: [Float]
  static func named(_ name: String) -> Self? {
    if let plate = library.withLock({ $0[name] }) { return plate }
    guard
      let url = Bundle.module.url(forResource: name, withExtension: "plate", subdirectory: "Stock"),
      let blob = try? NSData(contentsOf: url).decompressed(using: .lzfse),
      blob.length.isMultiple(of: 4), blob.length > 0
    else { return nil }
    let plate = Self(
      values: (blob as Data).withUnsafeBytes { Array($0.bindMemory(to: Float.self)) })
    library.withLock { $0[name] = plate }
    return plate
  }
  func paint(_ c: CGContext, colors: [Int: Int] = [:]) {
    c.saveGState()
    defer { c.restoreGState() }
    let scale = hypot(c.ctm.a, c.ctm.b)
    var i = 0
    func read() -> CGFloat {
      defer { i += 1 }
      return CGFloat(values[i])
    }
    func point() -> CGPoint { CGPoint(x: read(), y: read()) }
    func ink() -> CGColor {
      let key = Int(read())
      return color(colors[key] ?? key, read())
    }
    while i < values.count {
      let length = Int(read())
      let end = i + length
      let action = Int(read())
      if action == 3 {
        c.saveGState()
        continue
      }
      if action == 4 {
        c.restoreGState()
        continue
      }
      let matrix = CGAffineTransform(
        a: read(), b: read(), c: read(), d: read(), tx: read(), ty: read())
      let rule: CGPathFillRule = read() == 0 ? .winding : .evenOdd
      let alpha = read()
      let width = read()
      let cap = CGLineCap(rawValue: Int32(read())) ?? .butt
      let join = CGLineJoin(rawValue: Int32(read())) ?? .miter
      let blend = Int(read())
      let offset = CGSize(width: read() * scale, height: -read() * scale)
      let blur = read() * scale
      let shadow = ink()
      let phase = read()
      let dash = (0..<Int(read())).map { _ in read() }
      let axes = (0..<Int(read())).map { _ in read() }
      var solid: CGColor?
      var gradient: CGGradient?
      if axes.isEmpty {
        solid = ink()
      } else {
        let stops = (0..<Int(read())).map { _ in (read(), ink()) }.sorted { $0.0 < $1.0 }
        gradient = CGGradient(
          colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: stops.map { $0.1 } as CFArray,
          locations: stops.map { $0.0 })
      }
      let path = CGMutablePath()
      while i < end {
        switch Int(read()) {
        case 0: path.move(to: point())
        case 1: path.addLine(to: point())
        case 2:
          let control = point()
          path.addQuadCurve(to: point(), control: control)
        case 3:
          let a = point()
          let b = point()
          path.addCurve(to: point(), control1: a, control2: b)
        case 4:
          path.addArc(
            center: point(), radius: read(), startAngle: read(), endAngle: read(),
            clockwise: read() > 0)
        case 5:
          let o = point()
          let rx = read()
          let ry = read()
          let theta = read()
          let t = CGAffineTransform(translationX: o.x, y: o.y).rotated(by: theta).scaledBy(
            x: rx, y: ry)
          path.addArc(
            center: .zero, radius: 1, startAngle: read(), endAngle: read(), clockwise: read() > 0,
            transform: t)
        case 6: path.addRect(CGRect(x: read(), y: read(), width: read(), height: read()))
        case 7:
          let box = CGRect(x: read(), y: read(), width: read(), height: read())
          let r = read()
          path.addRoundedRect(in: box, cornerWidth: r, cornerHeight: r)
        case 8: path.closeSubpath()
        default: return
        }
      }
      if action == 0 {
        var transform = matrix
        if let transformed = path.copy(using: &transform) {
          c.addPath(transformed)
          c.clip(using: rule)
        }
        continue
      }
      c.saveGState()
      c.concatenate(matrix)
      c.setAlpha(alpha)
      if shadow.alpha > 0 { c.setShadow(offset: offset, blur: blur, color: shadow) }
      if blend == 1 { c.setBlendMode(.multiply) }
      if blend == 2 { c.setBlendMode(.destinationOut) }
      c.addPath(path)
      if action == 2 {
        c.setLineWidth(width)
        c.setLineJoin(join)
        c.setLineCap(cap)
        if !dash.isEmpty { c.setLineDash(phase: phase, lengths: dash) }
      }
      if let solid {
        if action == 2 {
          c.setStrokeColor(solid)
          c.strokePath()
        } else {
          c.setFillColor(solid)
          c.fillPath(using: rule)
        }
      } else if let gradient {
        if action == 2 { c.replacePathWithStrokedPath() }
        c.clip(using: rule)
        let o = CGPoint(x: axes[0], y: axes[1])
        let flags: CGGradientDrawingOptions = [.drawsBeforeStartLocation, .drawsAfterEndLocation]
        if axes.count == 4 {
          c.drawLinearGradient(
            gradient, start: o, end: CGPoint(x: axes[2], y: axes[3]), options: flags)
        } else {
          c.drawRadialGradient(
            gradient, startCenter: o, startRadius: axes[2],
            endCenter: CGPoint(x: axes[3], y: axes[4]), endRadius: axes[5], options: flags)
        }
      }
      c.restoreGState()
    }
  }
}

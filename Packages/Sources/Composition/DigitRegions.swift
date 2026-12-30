import Core
import CoreGraphics
import Foundation

extension NumberSpace {
  /// Merge shared edges before antialiasing. Round the final contour, including
  /// its holes, never the individual rectangles that make up a stroke.
  static func outline(_ area: CGRect, _ p: Project) -> CGPath? {
    let rects = bands(area, p, nil)
    guard let first = rects.first else { return nil }
    var path = CGPath(rect: first, transform: nil)
    for rect in rects.dropFirst() {
      path = path.union(CGPath(rect: rect, transform: nil))
    }
    let radius =
      (p.finish.posterRadius ?? 0)
      + (p.finish.squareNumbers ? 0 : path.boundingBoxOfPath.height * 0.108)
    guard radius > 0, p.filledDigits else { return path }
    let result = CGMutablePath()
    var loop = [CGPoint]()
    path.applyWithBlock { ptr in
      let element = ptr.pointee
      switch element.type {
      case .moveToPoint: loop = [element.points[0]]
      case .addLineToPoint: loop.append(element.points[0])
      case .closeSubpath:
        if loop.first == loop.last && !loop.isEmpty { loop.removeLast() }
        round(loop, radius, into: result)
      default: break
      }
    }
    return result
  }

  private static func round(_ loop: [CGPoint], _ radius: Double, into path: CGMutablePath) {
    let points = loop.indices.compactMap { i -> CGPoint? in
      let a = loop[(i + loop.count - 1) % loop.count]
      let b = loop[i]
      let c = loop[(i + 1) % loop.count]
      let cross = (b.x - a.x) * (c.y - b.y) - (b.y - a.y) * (c.x - b.x)
      return abs(cross) > 0.0001 ? b : nil
    }
    let n = points.count
    guard n >= 3 else { return }
    for i in points.indices {
      let a = points[(i + n - 1) % n]
      let b = points[i]
      let c = points[(i + 1) % n]
      let before = hypot(a.x - b.x, a.y - b.y)
      let after = hypot(c.x - b.x, c.y - b.y)
      let r = min(radius, before / 2, after / 2)
      let entry = CGPoint(x: b.x + (a.x - b.x) * r / before, y: b.y + (a.y - b.y) * r / before)
      let end = CGPoint(x: b.x + (c.x - b.x) * r / after, y: b.y + (c.y - b.y) * r / after)
      if i == 0 { path.move(to: entry) } else { path.addLine(to: entry) }
      path.addQuadCurve(to: end, control: b)
    }
    path.closeSubpath()
  }
}

extension NumberSpace {
  /// For unfilled rounded numerals only, represent the brush sweep by a
  /// bounded number of horizontal spans so photos still have straight edges.
  static func roundedRows(
    _ points: [CGPoint], radius: Double, pitch: Double, top: Double, count: Int
  ) -> [CGRect] {
    let closed = points.first == points.last
    let nodes = closed ? Array(points.dropLast()) : points
    var curve = [CGPoint]()
    for i in nodes.indices {
      let b = nodes[i]
      if !closed && (i == 0 || i == nodes.count - 1) {
        curve.append(b)
        continue
      }
      func toward(_ point: CGPoint) -> CGPoint {
        let dx = point.x - b.x
        let dy = point.y - b.y
        let k = min(0.73, 0.76 * pitch / hypot(dx, dy))
        return CGPoint(x: b.x + k * dx, y: b.y + k * dy)
      }
      let a = toward(nodes[(i + nodes.count - 1) % nodes.count])
      let c = toward(nodes[(i + 1) % nodes.count])
      for step in 0...8 {
        let t = Double(step) / 8
        let s = 1 - t
        curve.append(
          CGPoint(
            x: s * s * a.x + 2 * s * t * b.x + t * t * c.x,
            y: s * s * a.y + 2 * s * t * b.y + t * t * c.y))
      }
    }
    if closed, let start = curve.first { curve.append(start) }
    let rows = min(22, max(6, Int((sqrt(Double(count)) / 2).rounded())))
    let dy = (pitch * 4 + radius * 2) / Double(rows)
    var spans = [[ClosedRange<Double>]](repeating: [], count: rows)
    for (a, b) in zip(curve, curve.dropFirst()) {
      let n = Int(ceil(hypot(b.x - a.x, b.y - a.y) * 20 / pitch)) + 1
      for j in 0...n {
        let t = Double(j) / Double(n)
        let x = a.x + (b.x - a.x) * t
        let y = a.y + (b.y - a.y) * t
        for k in 0..<rows {
          let distance = abs(top + (Double(k) + 0.5) * dy - y)
          if distance >= radius { continue }
          let dx = sqrt(radius * radius - distance * distance)
          spans[k].append((x - dx)...(x + dx))
        }
      }
    }
    var result = [CGRect]()
    for (k, row) in spans.enumerated() {
      let y = top + Double(k) * dy
      for span in row.sorted(by: { $0.lowerBound < $1.lowerBound }) {
        if let last = result.last, last.minY == y, span.lowerBound <= last.maxX + pitch * 0.07 {
          result[result.count - 1].size.width = max(last.width, span.upperBound - last.minX)
        } else {
          result.append(
            CGRect(x: span.lowerBound, y: y, width: span.upperBound - span.lowerBound, height: dy))
        }
      }
    }
    return result
  }
}

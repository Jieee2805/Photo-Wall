import Core
import Foundation

/// Construct empty bands before laying out paper. A whole rotated card must fit its region.
enum NumberSpace {
  static let contours = [
    ["012587630"], ["147", "01", "678"], ["012543678"], ["01258", "345", "678"], ["0345", "258"],
    ["210345876"], ["2103678543"], ["01258"], ["012587630", "345"], ["8765210345"],
  ]
  static func titleArea(_ area: CGRect, _ obstacle: CGRect) -> CGRect {
    let top = area.divided(atDistance: obstacle.minY - area.minY, from: .minYEdge).slice
    let bottom = area.divided(atDistance: area.maxY - obstacle.maxY, from: .maxYEdge).slice
    return top.height > bottom.height ? top : bottom
  }
  static func bands(_ area: CGRect, _ p: Project, _ map: CGRect?, count: Int? = nil) -> [CGRect] {
    let digits = p.decor.digits.compactMap(\.wholeNumberValue).filter {
      contours.indices.contains($0)
    }
    guard !digits.isEmpty else { return map.map { [$0] } ?? [] }
    let space = map.map { titleArea(area, $0) } ?? area
    let poster = p.filledDigits
    let scale = p.usesDigitBands ? p.decor.numberSize : p.decor.numberSize / 0.55
    let weight = p.usesDigitBands ? p.decor.numberWeight : 0.69 + p.decor.numberWeight
    let pitch =
      min(
        space.width / (4 * Double(digits.count) + (poster ? -0.1 : 1.25)),
        space.height / (poster ? 6.05 : 6.65))
      * min(poster ? 1 : 1.12, max(0.55, scale))
    guard pitch > 0 else { return [] }
    let r = pitch * min(1.28, max(0.38, weight)) * 0.5
    var obstacles = map.map { [$0] } ?? []
    let y0 = space.midY - 2 * pitch
    for (i, n) in digits.enumerated() {
      let x0 = space.midX + Double(4 * i - 2 * digits.count + 1) * pitch
      for path in contours[n] {
        let points = path.compactMap(\.wholeNumberValue).map {
          CGPoint(x: x0 + Double($0 % 3) * pitch, y: y0 + Double($0 / 3) * 2 * pitch)
        }
        if p.usesDigitBands && !poster && !p.finish.squareNumbers {
          obstacles += roundedRows(
            points, radius: r, pitch: pitch, top: y0 - r, count: count ?? p.visible.count)
          continue
        }
        for (a, b) in zip(points, points.dropFirst()) {
          let segment = CGRect(
            x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
          if poster || p.finish.squareNumbers {
            obstacles.append(segment.insetBy(dx: -r, dy: -r))
          } else {
            obstacles.append(segment.insetBy(dx: -0.85 * r, dy: -0.85 * r))
            obstacles.append(segment.insetBy(dx: -r, dy: -0.55 * r))
            obstacles.append(segment.insetBy(dx: -0.55 * r, dy: -r))
          }
        }
      }
    }
    return obstacles
  }

  static func regions(_ area: CGRect, _ p: Project, _ map: CGRect?, _ count: Int) -> [CGRect] {
    let obstacles = bands(area, p, map, count: count)
    return freeRegions(area, excluding: obstacles)
  }
  static func freeRegions(_ area: CGRect, excluding obstacles: [CGRect]) -> [CGRect] {
    let edges = obstacles.flatMap { [$0.minY, $0.maxY] }.filter { $0 > area.minY && $0 < area.maxY }
    let cuts = Set(edges + [area.minY, area.maxY]).sorted()
    var zones = [CGRect]()
    for (top, end) in zip(cuts, cuts.dropFirst()) where end - top > 0.001 {
      let middle = (top + end) / 2
      var cursor = area.minX
      func add(_ x: Double) {
        guard x - cursor > 0.01 else { return }
        if let i = zones.firstIndex(where: {
          abs($0.maxY - top) < 0.002 && abs($0.minX - cursor) < 0.01 && abs($0.maxX - x) < 0.01
        }) {
          zones[i].size.height = end - zones[i].minY
        } else {
          zones.append(CGRect(x: cursor, y: top, width: x - cursor, height: end - top))
        }
      }
      for block in obstacles.filter({ $0.minY < middle && $0.maxY > middle }).sorted(by: {
        $0.minX < $1.minX
      }) {
        add(min(area.maxX, block.minX))
        cursor = max(cursor, block.maxX)
      }
      add(area.maxX)
    }
    return zones
  }
}

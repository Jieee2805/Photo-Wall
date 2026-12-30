import Core
import Foundation

struct MapReservation {
  let paper, blocked: CGRect
  init(_ p: Project, _ area: CGRect, _ canvas: CGSize, _ count: Int) {
    let ratio = p.stock.ratio
    let angle = p.atlas.angle * .pi / 180
    let c = abs(cos(angle))
    let s = abs(sin(angle))
    let w = area.width
    let h = area.height
    let wall = p.style == .wall
    let lettering = p.digitMinimum > 0 && count >= p.digitMinimum
    let height = min(
      w * p.atlas.size / ratio, w * (wall ? 0.9 : 0.72) / (ratio * c + s),
      h * (lettering ? 0.44 : wall ? 0.86 : 0.72) / (ratio * s + c))
    let width = height * ratio
    let short = min(width, height)
    let gap = short * 0.048
    let mw = height * (ratio * c + s) + 2 * gap
    let mh = height * (ratio * s + c) + 2 * gap
    let x =
      p.stock.anchored ? max(0, min(w - mw, p.atlas.x * canvas.width - area.minX - mw / 2)) : w - mw
    let y =
      p.stock.anchored ? max(0, min(h - mh, p.atlas.y * canvas.height - area.minY - mh / 2)) : 0
    paper = CGRect(
      x: area.minX + x + (mw - width) / 2, y: area.minY + y + (mh - height) / 2, width: width,
      height: height)
    let edge = p.stock.overlap > 0 ? gap + short * p.stock.overlap : 0
    let limit = min(w * 0.085, h * 0.085, sqrt(w * h / Double(max(1, count))) * 0.58)
    let l = x < limit ? 0 : x + edge
    let r = w - x - mw < limit ? w : x + mw - edge
    let t = y < limit ? 0 : y + edge
    let b = h - y - mh < limit ? h : y + mh - edge
    blocked = CGRect(x: area.minX + l, y: area.minY + t, width: r - l, height: b - t)
  }
}
struct PrintSlot {
  static func allocate(_ regions: [CGRect], count n: Int, exact: Bool) -> [(CGRect, Int)] {
    guard !regions.isEmpty, n > 0 else { return [] }
    var zones = regions
    func area(_ r: CGRect) -> Double { r.width * r.height }
    let minSide = sqrt(zones.reduce(0) { $0 + area($1) } / Double(n)) * 0.24
    let valid = zones.filter { min($0.width, $0.height) > minSide }
    if !exact && !valid.isEmpty { zones = valid }
    zones = Array(zones.sorted { area($0) > area($1) }.prefix(n))
    var counts = zones.map { _ in 1 }
    for _ in zones.count..<n {
      var best = 0
      for i in zones.indices.dropFirst()
      where area(zones[i]) / Double(counts[i]) >= area(zones[best]) / Double(counts[best]) {
        best = i
      }
      counts[best] += 1
    }
    return Array(zip(zones, counts))
  }

  let box, region: CGRect
  static func make(
    _ a: CGRect, _ blocked: CGRect?, _ n: Int, _ seed: UInt64, columns: Int
  )
    -> [Self]
  {
    var zones = [a]
    if let b = blocked {
      zones = [
        CGRect(x: a.minX, y: a.minY, width: a.width, height: b.minY - a.minY),
        CGRect(x: a.minX, y: b.minY, width: b.minX - a.minX, height: b.height),
        CGRect(x: b.maxX, y: b.minY, width: a.maxX - b.maxX, height: b.height),
        CGRect(x: a.minX, y: b.maxY, width: a.width, height: a.maxY - b.maxY),
      ].filter { $0.width > 0.001 && $0.height > 0.001 }
    }
    if zones.isEmpty { zones = [a] }
    let allocations = allocate(zones, count: n, exact: false)
    var slots = [Self]()
    var rng = PrintRandom(seed)
    for (z, count) in allocations {
      func split(_ r: CGRect, _ k: Int) {
        if k == 1 {
          slots.append(Self(box: r, region: z))
          return
        }
        let first = max(1, min(k - 1, Int((Double(k) * (0.35 + 0.3 * rng.next())).rounded())))
        let fraction = (Double(first) + (rng.next() - 0.5) * 0.35) / Double(k)
        let horizontal = r.width > r.height * (0.84 + 0.32 * rng.next())
        let halves = r.divided(
          atDistance: (horizontal ? r.width : r.height) * fraction,
          from: horizontal ? .minXEdge : .minYEdge)
        split(halves.slice, first)
        split(halves.remainder, k - first)
      }
      if columns == 0 {
        split(z, count)
      } else {
        let rows = WallLayout.counts(count, columns: columns, aspect: z.width / z.height, mean: 1)
        let h = z.height / Double(rows.count)
        for (j, k) in rows.enumerated() {
          let w = z.width / Double(k)
          for i in 0..<k {
            slots.append(
              Self(
                box: CGRect(
                  x: z.minX + Double(i) * w, y: z.minY + Double(j) * h, width: w, height: h),
                region: z))
          }
        }
      }
    }
    return slots.sorted { ($0.box.midY, $0.box.midX) < ($1.box.midY, $1.box.midX) }
  }
}

import Core
import Foundation

/// Ordered contiguous rows. Weight is the effective photo aspect along the row.
/// Keep the running remainder so that partitioning stays linear for large libraries.
enum RowPacking {
  static func partition(_ weights: [Double], count: Int) -> [Range<Int>] {
    let n = weights.count
    var remaining = weights.reduce(0, +)
    var start = 0
    var rows: [Range<Int>] = []
    for left in stride(from: min(n, max(1, count)), through: 1, by: -1) {
      if left == 1 {
        rows.append(start..<n)
        break
      }
      let target = remaining / Double(left)
      var end = start
      var mass = 0.0
      while n - end >= left {
        let w = weights[end]
        if end > start && mass + 0.52 * w > target { break }
        mass += w
        end += 1
      }
      rows.append(start..<end)
      remaining -= mass
      start = end
    }
    return rows
  }

  static func nativeAspect(_ a: Asset) -> Double {
    Double(max(1, a.width)) / Double(max(1, a.height))
  }

  static func aspect(_ a: Asset, _ mode: Int) -> Double {
    let native = nativeAspect(a)
    switch mode {
    case 1: return native < 0.99 ? 0.75 : native > 1.01 ? 4 / 3 : 1
    case 2: return 1
    case 3: return native < 0.99 ? 2 / 3 : native > 1.01 ? 1.5 : 1
    default: return native
    }
  }
}

extension Spread {
  /// Fit rows to both edges. Spatial sorting can change which photos occupy a row,
  /// so compute widths again from the assigned aspects before committing cards.
  mutating func packJustifiedRows(
    _ photos: [Asset], _ aspects: [Double], in box: CGRect,
    gap: Double, p: Project, ranks: [UUID: Int]? = nil
  ) {
    let n = photos.count
    guard n > 0, box.width > 0, box.height > 0 else { return }
    let ideal = sqrt(aspects.reduce(0, +) * box.height / box.width)
    let count = p.columns > 0 ? (n + p.columns - 1) / p.columns : Int(ideal.rounded())
    let rows = RowPacking.partition(aspects, count: count)
    let longest = rows.map(\.count).max() ?? 1
    let gutter = min(
      max(0, gap), box.width * 0.45 / Double(longest), box.height * 0.45 / Double(rows.count))
    func slots(_ ids: [Int]) -> [CGRect] {
      let heights = rows.map { row in
        (box.width - Double(row.count - 1) * gutter) / row.reduce(0.0) { $0 + aspects[ids[$1]] }
      }
      let scale = (box.height - Double(rows.count - 1) * gutter) / heights.reduce(0, +)
      var rects = [CGRect]()
      rects.reserveCapacity(n)
      // Keep framed works proportional. Center any spare space around the
      // exhibition, never between the print and the inside of its frame.
      let framed = p.style == .gallery || p.style == .film
      let fit = min(1, scale)
      var y = box.minY + (framed ? max(0, scale - fit) * heights.reduce(0, +) / 2 : 0)
      for (r, row) in rows.enumerated() {
        let h = framed ? heights[r] * fit : r == rows.count - 1 ? box.maxY - y : heights[r] * scale
        let rowSpace = box.width - Double(row.count - 1) * gutter
        var x = box.minX + (framed ? rowSpace * (1 - fit) / 2 : 0)
        for i in row {
          let w = framed ? h * aspects[ids[i]]
            : i + 1 == row.upperBound ? box.maxX - x : heights[r] * aspects[ids[i]]
          rects.append(CGRect(x: x, y: y, width: w, height: h))
          x += w + gutter
        }
        y += h + gutter
      }
      return rects
    }
    var ids = Array(photos.indices)
    if let ranks {
      ids.sort { ranks[photos[$0].id, default: $0] < ranks[photos[$1].id, default: $1] }
    } else if p.order != .time && p.order != .random {
      let centers = slots(ids).map { CGPoint(x: $0.midX, y: $0.midY) }
      let order = Layout.slotOrder(centers, p, box, box.height / Double(rows.count))
      for (i, slot) in order.enumerated() { ids[slot] = i }
    }
    let rects = slots(ids)
    for i in ids.indices {
      let asset = photos[ids[i]]
      let cell = rects[i]
      let e = p.edits[asset.id] ?? Adjustment()
      let w = cell.width * e.scale
      let h = cell.height * e.scale
      let rect = CGRect(
        x: cell.midX - w / 2 + e.x * size.width, y: cell.midY - h / 2 + e.y * size.height, width: w,
        height: h)
      cards.append(
        Card(
          asset: asset, edit: e, box: rect, rotation: e.angle * .pi / 180, frame: .plain, pin: .none)
      )
    }
  }
}

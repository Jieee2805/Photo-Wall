import Core
import Foundation

/// The rows are only an initial packing. Assignment follows the selected colour/time path.
/// Manual edits are applied last so a drag never displaces its neighbours.
enum WallLayout {
  static func counts(_ n: Int, columns: Int, aspect: Double, mean: Double) -> [Int] {
    guard n > 0 else { return [] }
    let rows: Int
    if columns > 0 {
      rows = (n + columns - 1) / columns
    } else {
      let ideal = sqrt(Double(n) * mean / aspect)
      let maximum = max(1, n / 2)
      let center = min(maximum, max(1, Int(ideal.rounded())))
      // Minimize wasted space in both narrow and wide rows, including the remainder.
      func loss(_ count: Int) -> Double {
        let short = n / count
        let extra = n % count
        func cost(_ width: Int) -> Double {
          let fit = aspect * Double(count) / (Double(width) * mean)
          return abs(log(fit))
        }
        return (cost(short) * Double(count - extra) + cost(short + 1) * Double(extra))
          / Double(count)
      }
      rows = (max(1, center - 2)...min(maximum, center + 2)).min { loss($0) < loss($1) } ?? center
    }
    return (0..<rows).map { (($0 + 1) * n / rows) - ($0 * n / rows) }
  }

  static func make(_ list: [Asset], _ p: Project, _ area: CGRect, _ canvas: CGSize, _ tile: Double)
    -> [Card]
  {
    let ratios: [Double] = list.map {
      p.aspect == 0
        ? max(0.001, Double($0.width) / Double(max(1, $0.height)))
        : ($0.width > $0.height ? max(tile, 1 / tile) : min(tile, 1 / tile))
    }
    let mean = ratios.reduce(0) { $0 + min(2.4, max(0.42, $1)) } / Double(list.count)
    let rows = counts(list.count, columns: p.columns, aspect: area.width / area.height, mean: mean)
    let pitch = area.height / Double(rows.count)
    var random = Generator(state: p.seed ^ 0x7f4a_7c15)
    let noise = min(0.38, p.variance * 1.85)
    var anchors = [CGPoint]()
    for (r, count) in rows.enumerated() {
      let step = area.width / Double(count)
      let stagger = random.unit() * noise
      for col in 0..<count {
        anchors.append(
          CGPoint(
            x: area.minX + (Double(col) + 0.5 + stagger) * step,
            y: area.minY + (Double(r) + 0.5) * pitch))
      }
    }
    let order = Layout.slotOrder(anchors, p, area, pitch)
    var assigned = Array(list.indices)
    for i in list.indices { assigned[order[i]] = i }
    // Offset adjacent columns together. Taper at the top and bottom so the outer
    // silhouette stays filled without forcing every interior centre onto a row.
    let phase = random.unit() * Double.pi
    var result = [Card]()
    var start = 0
    for (r, count) in rows.enumerated() {
      if Task.isCancelled { return [] }
      let end = start + count
      let weights = assigned[start..<end].map { i in
        let hero = p.edits[list[i].id]?.hero == true
        return pow(min(2.4, max(0.42, ratios[i])), 0.68) * (1 + noise * random.unit())
          * (hero ? 1.28 : 1)
      }
      let unit = area.width / weights.reduce(0, +)
      var x = area.minX
      for (j, weight) in weights.enumerated() {
        let i = assigned[start + j]
        let a = list[i]
        let edit = p.edits[a.id] ?? Adjustment()
        let w = unit * weight
        let angle = p.jitter * random.unit() * .pi / 180
        let height = pitch * (1 + noise * random.unit()) * (edit.hero ? 1.28 : 1)
        let scale = (1 - p.gap) * (1 + noise * 0.28)
        let cw = min(w, height * ratios[i]) * scale
        let ch = cw / ratios[i]
        let cx = x + w * (0.5 + noise * 0.34 * random.unit())
        let row = Double(r) + 0.5
        let u = (cx - area.minX) / pitch
        let taper = min(1, min(row - 0.5, Double(rows.count) - row - 0.5) * 0.4)
        let drift = 1.65 * sin(0.86 * u + phase + 0.17 * row) + 0.95 * sin(1.83 * u - phase)
        let cy =
          area.minY + pitch * (row + noise * random.unit() + min(noise, 0.18) * taper * drift)
        let frame =
          p.decor.frames.isEmpty ? p.decor.frame : p.decor.frames[i % p.decor.frames.count]
        let pin = p.decor.pins.isEmpty ? p.decor.pin : p.decor.pins[i % p.decor.pins.count]
        var card = Card(
          asset: a, edit: edit, box: CGRect(x: cx - cw / 2, y: cy - ch / 2, width: cw, height: ch),
          rotation: angle, frame: edit.frame ?? frame, pin: edit.pin ?? pin)
        constrain(&card, area)
        result.append(card)
        x += w
      }
      start = end
    }
    if noise > 0 || p.gap < 0 {
      relax(&result, area, pitch, overlap: min(0.30, max(0.055, -p.gap + 0.04)))
    }
    return order.map { index in
      var c = result[index]
      let e = c.edit
      let center = c.center
      let w = c.box.width * e.scale
      let h = c.box.height * e.scale
      c.box = CGRect(
        x: center.x + e.x * canvas.width - w / 2,
        y: center.y + e.y * canvas.height - h / 2, width: w, height: h)
      c.rotation += e.angle * .pi / 180
      return c
    }
  }

  private static func constrain(_ c: inout Card, _ area: CGRect) {
    let u = abs(cos(c.rotation))
    let v = abs(sin(c.rotation))
    let w = u * c.box.width + v * c.box.height
    let h = v * c.box.width + u * c.box.height
    let k = min(1, area.width / w, area.height / h)
    let x = max(area.minX + w * k / 2, min(area.maxX - w * k / 2, c.center.x))
    let y = max(area.minY + h * k / 2, min(area.maxY - h * k / 2, c.center.y))
    c.box = CGRect(
      x: x - c.box.width * k / 2, y: y - c.box.height * k / 2, width: c.box.width * k,
      height: c.box.height * k)
  }

  // Fixed traversal order makes ties deterministic. Only nearby buckets participate.
  private static func relax(_ cards: inout [Card], _ rect: CGRect, _ pitch: Double, overlap: Double)
  {
    let cellWidth = rect.width / ceil(Double(cards.count) * pitch / rect.height)
    for _ in 0..<3 {
      if Task.isCancelled { return }
      var grid = [SIMD2<Int>: [Int]]()
      for i in cards.indices {
        var a = cards[i]
        let cell = SIMD2(
          Int((a.center.x - rect.minX) / cellWidth), Int((a.center.y - rect.minY) / pitch))
        for dy in -1...1 {
          for dx in -1...1 {
            guard let neighbours = grid[cell &+ SIMD2(dx, dy)] else { continue }
            for j in neighbours {
              let b = cards[j]
              let shared = a.box.intersection(b.box)
              if shared.isNull { continue }
              let allowed = overlap * min(a.box.width * a.box.height, b.box.width * b.box.height)
              guard shared.width * shared.height > allowed else { continue }
              let horizontal = shared.width < shared.height
              let push =
                0.48
                * (horizontal
                  ? shared.width - allowed / shared.height : shared.height - allowed / shared.width)
              let x = horizontal ? (a.center.x < b.center.x ? -push : push) : 0
              let y = horizontal ? 0 : (a.center.y < b.center.y ? -push : push)
              a.box = a.box.offsetBy(dx: x, dy: y)
              cards[j].box = b.box.offsetBy(dx: -x, dy: -y)
              constrain(&cards[j], rect)
            }
          }
        }
        constrain(&a, rect)
        cards[i] = a
        grid[cell, default: []].append(i)
      }
    }
  }
}

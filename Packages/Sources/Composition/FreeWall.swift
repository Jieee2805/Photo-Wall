import Core
import Foundation

extension Spread {
  /// The distribution is computed on the complete work area. Manual edits are applied last.
  mutating func freeWall(_ list: [Asset], _ p: Project, _ area: CGRect) {
    let n = list.count
    let twine = p.decor.mount == 1
    let board = p.decor.mount == 2
    let aspect = area.width / area.height
    let cols = max(
      1,
      min(
        n, p.columns > 0 ? p.columns : Int(sqrt(Double(n) * aspect * (board ? 0.92 : 1)).rounded()))
    )
    let rows =
      twine && p.columns == 0
      ? min(n, max(1, Int(sqrt(Double(n) * 1.15 / aspect).rounded()))) : (n + cols - 1) / cols
    let rh = area.height / Double(rows)
    let sag = min(rh * 0.155, size.width * 0.022)
    var slots = [PrintSlot]()
    for row in 0..<rows {
      let count = (n - slots.count + rows - row - 1) / (rows - row)
      let step = area.width / Double(count)
      if twine {
        ropes.append(
          CGRect(
            x: area.minX, y: area.minY + (Double(row) + 0.14) * rh, width: area.width, height: sag))
      }
      for col in 0..<count {
        var rng = PrintRandom(
          p.seed ^ (UInt64(slots.count + (board ? 31 : 17)) &* (board ? 0x9e37_79b1 : 0x85eb_ca6b)))
        let dx = (rng.next() - 0.5) * (twine ? 0 : board ? 0.18 : 0.24)
        let dy =
          twine
          ? 0
          : (rng.next() - 0.5) * (board ? 0.14 : 0.22) + (board ? (col % 2 == 0 ? -0.09 : 0.09) : 0)
        let box = CGRect(
          x: area.minX + (Double(col) + dx) * step, y: area.minY + (Double(row) + dy) * rh,
          width: step, height: rh)
        slots.append(PrintSlot(box: box, region: area))
      }
    }
    let ordered = WallOrder.slots(slots, p, area)
    for (a, slot) in zip(list, ordered) {
      if Task.isCancelled { return }
      var rng = PrintRandom(p.seed, id: a.id)
      let edit = p.edits[a.id] ?? Adjustment()
      let frame = edit.frame ?? rng.pick(p.decor.frames, p.decor.frame)
      let pin = edit.pin ?? rng.pick(p.decor.pins, p.decor.pin)
      let color = edit.tapeColor ?? rng.pick(p.stock.colors, p.decor.tint)
      let ratio = Self.paperRatio(a, frame, p)
      let box = slot.box
      let change = (2 * rng.next() - 1) * p.variance
      let density = 1 - p.gap * (board ? 0.68 : 0.92)
      let target = box.width * rh * min(1.62, max(0.32, (board ? 1.04 : 0.88) * density * density))
      var h = sqrt(target / ratio) * (1 + change) * (edit.hero ? 1.225 : 1)
      let angle = (2 * rng.next() - 1) * (twine ? min(10, p.jitter * 0.72) : p.jitter) * .pi / 180
      let x = box.midX + (twine ? (rng.next() - 0.5) * box.width * 0.08 : 0)
      if twine {
        let base = min(rh * 0.72, box.width * 0.90 / ratio)
        let ceiling = min(rh * 0.94, box.width * 1.5 / ratio)
        let desired = (1 - p.gap) * exp(change * 1.25) * sqrt(box.width * base / ratio)
        h = ceiling * tanh(desired * 1.42 / ceiling)
      } else {
        let scale = density * (1 + change)
        let maxW = area.width * (n <= 6 ? 0.52 : n <= 20 ? 0.34 : 0.22)
        let maxH = area.height * (n <= 6 ? 0.58 : n <= 20 ? 0.38 : 0.24)
        let c = abs(cos(angle))
        let s = abs(sin(angle))
        h = min(
          h, maxW * scale / ratio, maxH * scale, area.width / (c * ratio + s),
          area.height / (s * ratio + c))
      }
      let w = h * ratio
      let placement = edit.placement ?? p.stock.placement
      let variant = placement == .automatic ? Int(rng.next() * 6) % 3 : placement.index - 1
      var card = Card(
        asset: a, edit: edit, box: CGRect(x: x - w / 2, y: box.midY - h / 2, width: w, height: h),
        rotation: angle, frame: frame, pin: pin, tapeColor: color, tapeVariant: variant)
      if twine {
        let rope = ropes[min(rows - 1, max(0, Int((box.midY - area.minY) / rh)))]
        let anchors = card.anchors(p)
        let dx = anchors.count == 1 ? (anchors[0] - 0.5) * w : 0
        let t = (x + dx * cos(angle) + h / 2 * sin(angle) - rope.minX) / rope.width
        let contact = rope.minY + 4 * rope.height * t * (1 - t)
        card.box.origin.y = contact - dx * sin(angle) + h / 2 * (cos(angle) - 1)
      }
      cards.append(card)
    }
    if !twine { settle(area, p.gap) }
    for i in cards.indices {
      let card = cards[i]
      let e = card.edit
      let w = (e.paperSize.map { $0.width * size.width } ?? card.box.width) * e.scale
      let h = (e.paperSize.map { $0.height * size.height } ?? card.box.height) * e.scale
      cards[i].box = CGRect(
        x: card.center.x + e.x * size.width - w / 2, y: card.center.y + e.y * size.height - h / 2,
        width: w, height: h)
      cards[i].rotation += e.angle * .pi / 180
    }
  }

  private mutating func settle(_ area: CGRect, _ gap: Double) {
    let n = cards.count
    let cell = max(
      0.001, 1.45 * cards.reduce(0) { $0 + hypot($1.box.width, $1.box.height) } / Double(n))
    var boxes = cards.map(\.box)
    let rounds = n > 500 ? 10 : 18
    let radii = cards.map { card in
      let c = abs(cos(card.rotation))
      let s = abs(sin(card.rotation))
      return CGSize(
        width: (card.box.width * c + card.box.height * s) / 2,
        height: (card.box.height * c + card.box.width * s) / 2)
    }
    // Reuse the grid for all passes. Reverse insertion produces the original
    // ascending neighbour order, including cards crossing a cell mid-pass.
    let cols = min(4096, Int(area.maxX / cell) + 2)
    let rows = min(4096, Int(area.maxY / cell) + 2)
    func key(_ box: CGRect) -> Int {
      let x = max(0, min(cols - 1, Int(box.midX / cell)))
      let y = max(0, min(rows - 1, Int(box.midY / cell)))
      return y * cols + x
    }
    var heads = [Int](repeating: -1, count: cols * rows)
    var next = [Int](repeating: -1, count: n)
    for pass in 0..<rounds {
      if Task.isCancelled { return }
      for i in heads.indices { heads[i] = -1 }
      for i in boxes.indices.reversed() {
        let cellIndex = key(boxes[i])
        next[i] = heads[cellIndex]
        heads[cellIndex] = i
      }
      let step = 0.14 * (1 - Double(pass) / Double(rounds + 4))
      for i in boxes.indices {
        let a = boxes[i]
        let k = key(a)
        for x in -1...1 {
          for y in -1...1 {
            let neighbor = k + x + y * cols
            guard heads.indices.contains(neighbor), (0..<cols).contains(k % cols + x) else { continue }
            var node = heads[neighbor]
            while node >= 0 {
              let j = node
              node = next[j]
              guard j > i else { continue }
              let b = boxes[j]
              let dx = b.midX - a.midX
              let dy = b.midY - a.midY
              let ox = (a.width + b.width) * 0.5 * (1 + gap * 0.55) - abs(dx)
              let oy = (a.height + b.height) * 0.5 * (1 + gap * 0.55) - abs(dy)
              guard ox > 0 && oy > 0 else { continue }
              let fx = ox * step * (dx >= 0 ? -1 : 1) * (ox < oy ? 1 : 0.28)
              let fy = oy * step * (dy >= 0 ? -1 : 1) * (oy <= ox ? 1 : 0.28)
              boxes[i].origin.x += fx
              boxes[j].origin.x -= fx
              boxes[i].origin.y += fy
              boxes[j].origin.y -= fy
            }
          }
        }
        let r = radii[i]
        let b = boxes[i]
        boxes[i].origin.x = max(area.minX + r.width, min(area.maxX - r.width, b.midX)) - b.width / 2
        boxes[i].origin.y =
          max(area.minY + r.height, min(area.maxY - r.height, b.midY)) - b.height / 2
      }
    }
    for i in cards.indices { cards[i].box = boxes[i] }
  }
}

import Core
import Foundation

extension Spread {
  mutating func printWall(_ list: [Asset], _ p: Project, _ area: CGRect) {
    if !p.atlas.shown && (p.decor.mount != 0 || p.wallLayoutVersion == 4) {
      freeWall(list, p, area)
      return
    }
    let reserved = p.atlas.shown ? MapReservation(p, area, size, list.count) : nil
    mapBox = reserved?.paper
    let twine = p.decor.mount == 1
    let raw = PrintSlot.make(
      area, reserved?.blocked, list.count, p.seed,
      columns: twine
        ? max(
          1,
          p.columns == 0
            ? Int(sqrt(Double(list.count) * area.width / area.height).rounded()) : p.columns)
        : p.columns)
    var lines = Set<CGRect>()
    let slots = WallOrder.slots(raw, p, area)
    for (a, slot) in zip(list, slots) {
      if Task.isCancelled { return }
      let edit = p.edits[a.id] ?? Adjustment()
      var rng = PrintRandom(p.seed, id: a.id)
      let frame = edit.frame ?? rng.pick(p.decor.frames, p.decor.frame)
      let rotation = (2 * rng.next() - 1) * p.jitter
      let box = slot.box
      let z = slot.region
      let short = min(box.width, box.height)
      let ratio = Self.paperRatio(a, frame, p)
      let scale =
        sqrt(box.width * box.height) * 1.06 * (1 - 0.96 * p.gap)
        * (1 + (2 * rng.next() - 1) * p.variance) * (edit.hero ? 1.17 : 1)
      let root = sqrt(ratio)
      let fitted = p.wallLayoutVersion == 4 && p.aspect == 0
        ? min(scale, box.width * 1.51 / root, box.height * 1.51 * root) : scale
      let w = min(box.width * 1.51, fitted * root)
      let h = min(box.height * 1.51, fitted / root)
      let c = abs(cos(rotation * .pi / 180))
      let s = abs(sin(rotation * .pi / 180))
      let bw = w * c + h * s
      let bh = w * s + h * c
      let fit =
        twine
        ? min(1, box.width * 0.91 / bw, box.height * 0.74 / bh)
        : min(1, z.width / bw, z.height / bh)
      let dx = bw * fit / 2
      let dy = bh * fit / 2
      let x = max(z.minX + dx, min(z.maxX - dx, box.midX + short * (rng.next() - 0.5) * 0.12))
      var y = max(z.minY + dy, min(z.maxY - dy, box.midY + short * (rng.next() - 0.5) * 0.12))
      let width = (edit.paperSize.map { $0.width * size.width } ?? w * fit) * edit.scale
      let height = (edit.paperSize.map { $0.height * size.height } ?? h * fit) * edit.scale
      if twine {
        let rope = CGRect(
          x: z.minX, y: box.minY + box.height * 0.14, width: z.width,
          height: min(box.height * 0.12, z.width * 0.015))
        if lines.insert(rope).inserted { ropes.append(rope) }
        let t = (x + sin(rotation * .pi / 180) * height / 2 - rope.minX) / rope.width
        y = rope.minY + 4 * rope.height * t * (1 - t) + c * height / 2
      }
      let rect = CGRect(
        x: x - width / 2 + edit.x * size.width, y: y - height / 2 + edit.y * size.height,
        width: width, height: height)
      let pin = rng.pick(p.decor.pins, p.decor.pin)
      let color = rng.pick(p.stock.colors, p.decor.tint)
      let placement = edit.placement ?? p.stock.placement
      let variant = placement == .automatic ? Int(rng.next() * 6) % 3 : placement.index - 1
      cards.append(
        Card(
          asset: a, edit: edit, box: rect, rotation: (rotation + edit.angle) * .pi / 180,
          frame: frame, pin: edit.pin ?? pin, tapeColor: edit.tapeColor ?? color,
          tapeVariant: variant))
    }
  }
  static func paperRatio(_ a: Asset, _ frame: Frame, _ p: Project) -> Double {
    if p.wallLayoutVersion == 4 && p.aspect == 0
      && (frame != .instant || p.craft.instant == WallCraft.nativeInstant)
    {
      let source = Double(max(1, a.width)) / Double(max(1, a.height))
      return PaperGeometry(frame, scale: p.decor.frameSize).outerRatio(source)
    }
    let native = max(0.35, min(3.2, Double(a.width) / Double(max(1, a.height))))
    let ratio: Double
    switch p.aspect {
    case 1: ratio = native < 0.99 ? 0.75 : native > 1.01 ? 4 / 3 : 1
    case 2: ratio = 1
    case 3: ratio = native < 0.99 ? 2 / 3 : native > 1.01 ? 1.5 : 1
    default: ratio = frame == .instant ? [0.75, 1, 1.5][p.craft.instant == WallCraft.nativeInstant ? 0 : p.craft.instant] : native
    }
    return min(2, max(0.5, PaperGeometry(frame, scale: p.decor.frameSize).outerRatio(ratio)))
  }
}

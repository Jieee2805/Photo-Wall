import Core
import CoreGraphics
import Foundation

package struct Card: Sendable, Identifiable {
  package var asset: Asset, edit: Adjustment, box: CGRect, rotation: Double, frame: Frame, pin: Pin
  package var tapeColor = 0xf0e8d8, tapeVariant = 0
  package var id: UUID { asset.id }
  package var center: CGPoint { CGPoint(x: box.midX, y: box.midY) }
  package func intersects(_ r: CGRect) -> Bool {
    let u = cos(rotation)
    let v = sin(rotation)
    let dx = center.x - r.midX
    let dy = center.y - r.midY
    let ax = abs(u)
    let ay = abs(v)
    return 2 * abs(dx) < r.width + ax * box.width + ay * box.height
      && 2 * abs(dy) < r.height + ay * box.width + ax * box.height
      && 2 * abs(u * dx + v * dy) < box.width + ax * r.width + ay * r.height
      && 2 * abs(u * dy - v * dx) < box.height + ax * r.height + ay * r.width
  }
  package func phase(_ mode: Int, in size: CGSize) -> Double {
    if mode == 0 { return 0 }
    if mode == 1 {
      return max(0, min(1, 0.6 * center.x / size.width + 0.4 * center.y / size.height)) * 0.6
    }
    let value = id.uuid
    return Double(Int(value.0) * 256 + Int(value.1)) / 65536
  }
  package func hit(_ point: CGPoint) -> Bool {
    let dx = point.x - box.midX
    let dy = point.y - box.midY
    let x = cos(rotation) * dx + sin(rotation) * dy + box.width / 2
    let y = cos(rotation) * dy - sin(rotation) * dx + box.height / 2
    guard x > 0, y > 0, x < box.width, y < box.height else { return false }
    guard frame == .stamp || frame == .lace || frame == .deckle else { return true }
    let unit = min(box.width, box.height)
    func cut(_ pos: Double, _ extent: Double) -> Double {
      if frame == .deckle {
        let u = pos / unit
        return unit * (0.0105 + 0.004 * sin(u * 74) + 0.003 * cos(u * 191))
      }
      let steps = max(4, (extent / (unit * (frame == .stamp ? 0.049 : 0.044))).rounded())
      let pitch = extent / steps
      let along = (pos / pitch).truncatingRemainder(dividingBy: 1) - 0.5
      return pitch
        * (frame == .stamp
          ? sqrt(max(0, 0.298 * 0.298 - along * along)) : 0.0825 * (1 + cos(along * 2 * .pi)))
    }
    return min(x, box.width - x) >= cut(y, box.height)
      && min(y, box.height - y) >= cut(x, box.width)
  }
}
package struct Spread: Sendable {
  package var mapBox: CGRect?
  package var posterArea: CGRect?
  package var ropes: [CGRect] = []
  package var filmStrips: [FilmStripBand] = []
  package var zineSpreads: [ZineSpreadBox] = []
  package var zineHeroes: [ZineHeroBox] = []
  package var zineChapters: [ZineChapterBox] = []
  package var calendarCells: [CalendarCellBox] = []
  package var galleryWainscot: CGRect?
  package var galleryHeader: CGRect?
  package var size: CGSize
  package var cards: [Card] = []
  package var bounds: CGRect { CGRect(origin: .zero, size: size) }
  package init(_ project: Project) {
    let s = project.size
    size = CGSize(width: s.width.rounded(), height: s.height.rounded())
    let inset = project.craft.inset
    let pad = min(size.width, size.height) * (inset + (1 - 2 * inset) * project.margin)
    var area = bounds.insetBy(dx: pad, dy: pad)
    let top = project.hasTitle && project.style == .minimal
    if top { area = area.divided(atDistance: area.height * 0.105, from: .minYEdge).remainder }
    let ordered = project.printedWall ? WallOrder.ordered(project) : Layout.ordered(project)
    guard !ordered.isEmpty else { return }
    let assignment = SlotAssignment(project, ordered: ordered)
    let photos = assignment?.measuredSlots(ordered) ?? ordered
    let map = reserveTemplateMap(project, in: &area, count: photos.count)
    if project.style == .minimal { posterArea = area }
    if project.printedWall {
      printWall(photos, project, area)
    } else if project.usesDigitBands, project.digitMinimum > 0, photos.count >= project.digitMinimum {
      layoutRegions(photos, ordered: ordered, project, area, blocked: map, digits: true)
    } else if project.style == .minimal && poster(photos,project,area) {
      // The existing vector mask clips these rectangles in canvas coordinates.
    } else if project.style == .film || (project.style == .minimal && map != nil) {
      layoutRegions(photos, ordered: ordered, project, area, blocked: map, digits: false)
    } else if project.style == .wall {
      arrange(photos, project, area)
    } else {
      // Freeze only the reading order. Recomputing a spatial sort from the new
      // widths would move unrelated photos when just two are exchanged.
      var ranks: [UUID: Int]?
      if assignment != nil && project.order != .time && project.order != .random {
        var draft = self
        draft.layoutPage(ordered, project, area, ranks: nil)
        ranks = Dictionary(uniqueKeysWithValues: draft.cards.enumerated().map { ($1.id, $0) })
      }
      layoutPage(photos, project, area, ranks: ranks)
    }
    assignment?.bind(&cards, project: project)
    cards = cards.sorted { $0.edit.z < $1.edit.z }
    if let target = project.stock.targetShort { resolveShortEdge(target) }
  }

  private mutating func layoutPage(
    _ photos: [Asset], _ project: Project, _ area: CGRect, ranks: [UUID: Int]?
  ) {
    switch project.style {
    case .minimal where project.finish.adaptive && project.decor.shape != 2
      && (project.digitMinimum == 0 || photos.count < project.digitMinimum):
      packJustifiedRows(photos, photos.map { RowPacking.aspect($0, project.aspect) },
        in: area, gap: project.gap * size.width, p: project, ranks: ranks)
    case .gallery: layoutGalleryTemplate(photos, project, area, ranks: ranks)
    case .book: layoutBookTemplate(photos, project, area, ranks: ranks)
    case .calendar: layoutCalendarTemplate(photos, project, area, ranks: ranks)
    default: arrange(photos, project, area)
    }
  }

  mutating func arrange(_ list: [Asset], _ p: Project, _ rect: CGRect) {
    guard !list.isEmpty else { return }
    let n = list.count
    let d = p.decor
    let wall = p.style == .wall
    let tileRatio = [1.25, 0.75, 1.0, 1.5][min(3, max(0, p.aspect))]
    if wall && d.mount == 0 && p.wallLayoutVersion == 2 {
      cards = WallLayout.make(list, p, rect, size, tileRatio)
      return
    }
    var columns =
      p.columns > 0
      ? p.columns : max(1, Int(sqrt(Double(n) * rect.width / rect.height / tileRatio).rounded()))
    columns = max(1, min(n, columns))
    let rows = (n + columns - 1) / columns
    var w = rect.width / Double(columns)
    var h = rect.height / Double(rows)
    var slots = [CGPoint]()
    slots.reserveCapacity(n)
    for i in 0..<n {
      let col = i % columns
      let row = i / columns
      let offset = row == rows - 1 ? Double(columns * rows - n) / 2 : 0
      slots.append(
        CGPoint(
          x: rect.minX + (Double(col) + 0.5 + offset) * w, y: rect.minY + (Double(row) + 0.5) * h))
    }
    if let (points, side) = Numerals.grid(for: p, in: rect, count: n) {
      slots = points
      w = side
      h = side
    }
    let order = Layout.slotOrder(slots, p, rect, max(w, h))
    slots = order.map { slots[$0] }
    var random = Generator(state: p.seed)
    for (i, a) in list.enumerated() {
      let e = p.edits[a.id] ?? Adjustment()
      var center = slots[i]
      let gap = wall ? p.gap : p.gap * 0.65
      let scale =
        (1 - gap) * e.scale * (e.hero ? 1.32 : 1) * (wall ? 1 + p.variance * random.unit() : 1)
      var cw = w * scale
      var ch = h * scale
      if p.style == .minimal && d.shape == 2 {
        cw = min(cw, ch)
        ch = cw
      }
      if wall || (p.style == .minimal && p.finish.adaptive && d.shape != 2) {
        let ratio =
          p.aspect == 0
          ? Double(a.width) / max(1, Double(a.height))
          : (a.width > a.height ? max(tileRatio, 1 / tileRatio) : min(tileRatio, 1 / tileRatio))
        cw = min(cw, ch * ratio)
        ch = cw / max(0.01, ratio)
        if wall {
          center.x += w * random.unit() * p.variance
          center.y += h * random.unit() * p.variance
          if d.mount == 1 {
            center.y += h * 0.14 * sin(Double.pi * (center.x - rect.minX) / rect.width)
          }
          if d.mount == 2 { center.x += w * 0.06 * (i % 2 == 0 ? -1 : 1) }
        }
      }
      center.x += e.x * size.width
      center.y += e.y * size.height
      let box = CGRect(x: center.x - cw / 2, y: center.y - ch / 2, width: cw, height: ch)
      var frame: Frame = wall ? d.frame : .plain
      if wall && !d.frames.isEmpty { frame = d.frames[i % d.frames.count] }
      let pin: Pin = wall ? (d.pins.isEmpty ? d.pin : d.pins[i % d.pins.count]) : .none
      let angle = e.angle + (wall ? p.jitter * random.unit() : 0)
      cards.append(
        Card(
          asset: a, edit: e, box: box, rotation: angle * .pi / 180, frame: wall ? (e.frame ?? frame) : .plain,
          pin: wall ? (e.pin ?? pin) : .none))
    }
  }
}
struct Generator {
  var state: UInt64
  mutating func unit() -> Double {
    state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
    return Double(state >> 32) / 2_147_483_648 - 1
  }
}
package enum Layout {
  static func slotOrder(_ slots: [CGPoint], _ p: Project, _ rect: CGRect, _ pitch: Double) -> [Int]
  {
    if p.style == .minimal || p.style == .film {
      return flow(slots, p.order, rect, pitch)
    }
    func key(_ v: CGPoint) -> Double {
      let x = v.x - rect.midX
      let y = v.y - rect.midY
      switch p.order {
      case .diagonal: return x + y
      case .radial: return hypot(x, y)
      case .orbit: return floor(hypot(x, y) / pitch) * 7 + atan2(y, x)
      case .vertical: return v.x * 100000 + v.y
      case .clock, .season, .mix: return atan2(x, -y)
      default: return 0
      }
    }
    if [.clock, .season, .mix, .vertical, .diagonal, .orbit, .radial].contains(p.order) {
      let keys = slots.map(key)
      return slots.indices.sorted { keys[$0] < keys[$1] }
    }
    return Array(slots.indices)
  }
  package static func ordered(_ p: Project) -> [Asset] {
    if (p.style == .minimal || p.style == .film) && p.order != .random {
      return WallOrder.ranked(p.visible, order: p.order, reverse: p.reverse)
    }
    var a = p.visible
    if p.order == .random {
      var generator = Generator(state: p.seed)
      for i in a.indices.reversed() {
        let j = min(i, Int((generator.unit() + 1) * 0.5 * Double(i + 1)))
        a.swapAt(i, j)
      }
    } else {
      func key(_ item: Asset) -> Double {
        switch p.order {
        case .time: return item.date?.timeIntervalSince1970 ?? 0
        case .up: return item.light
        case .down: return -item.light
        case .mix: return floor(Double(item.month % 12) / 3) + item.hue
        case .season: return Double(item.month)
        default: return item.hue
        }
      }
      let keys = a.map(key)
      a = a.indices.sorted { keys[$0] < keys[$1] }.map { a[$0] }
    }
    if p.reverse { a.reverse() }
    return a
  }
}
extension Card {
  package func raised(_ seed: UInt64) -> Bool {
    withUnsafeBytes(of: id.uuid) { bytes in
      bytes.reduce(UInt32(truncatingIfNeeded: seed)) { ($0 ^ UInt32($1)) &* 16_777_619 } & 1 == 1
    }
  }
  package func hardwareTurn(_ p: Project, _ index: Int) -> Double {
    var rng = PrintRandom(p.seed ^ (index == 0 ? 0x438b : 0x230f), id: id)
    let clamp = pin == .peg || pin == .clip
    let minimal = p.finish.minimal && !p.decor.depth
    let span = clamp ? (minimal ? 9.0 : 14.0) : pin == .washi || pin == .tape ? 7 : 11
    // Remove the design plate’s own tilt before applying this photo’s stable variation.
    let neutral = clamp ? (minimal ? 5.78 : 9.0) : 0
    return ((rng.next() * 2 - 1) * span - neutral) * .pi / 180
  }
  package func anchors(_ p: Project) -> [Double] {
    if pin == .washi || pin == .corner || pin == .fold { return [0.5] }
    var rng = PrintRandom(p.seed, id: id)
    let mode = p.finish.fastening == 4 ? Int(rng.next() * 3) : p.finish.fastening
    let jitter =
      p.finish.fastening == 4 || (mode == 0 && p.decor.mount != 1) ? (rng.next() - 0.5) * 0.12 : 0
    switch mode {
    case 1: return [0.18 + jitter]
    case 2: return [0.82 + jitter]
    case 3: return [0.18 + jitter, 0.82 - jitter]
    default: return [0.5 + jitter]
    }
  }
}

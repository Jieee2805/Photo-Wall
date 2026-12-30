import Core
import Foundation

extension Layout {
  /// Assign a rank to a position in the whole composition, including disconnected
  /// rows between strokes and the frames of separate film strips.
  static func flow(_ points: [CGPoint], _ order: Order, _ area: CGRect, _ pitch: Double) -> [Int] {
    guard order != .random, order != .time else { return Array(points.indices) }
    let keys = points.map { point -> Double in
      let x = (point.x - area.midX) / max(1, area.width)
      let y = (point.y - area.midY) / max(1, area.height)
      let angle = atan2(y, x) + Double.pi
      switch order {
      case .horizontal: return x
      case .vertical: return y
      case .up: return x - y
      case .down, .diagonal: return x + y
      case .radial: return hypot(x, y)
      case .orbit:
        let distance = hypot(point.x - area.midX, point.y - area.midY)
        return floor(distance / max(1, pitch)) * 7 + angle
      case .clock, .mix, .season: return angle
      case .time, .random: return 0
      }
    }
    return keys.indices.sorted { keys[$0] < keys[$1] }
  }
}

extension Spread {
  /// Continuous layouts need a complete page. Grids and film can also use the
  /// regions on either side of a rotated map. Gallery reserves its own header.
  mutating func reserveTemplateMap(_ p: Project, in area: inout CGRect, count: Int) -> CGRect? {
    guard p.atlas.shown, p.style != .wall, p.style != .gallery else { return nil }
    let map = MapReservation(p, area, size, count)
    mapBox = map.paper
    let b = map.blocked.intersection(area)
    let digits = p.digitMinimum > 0 && count >= p.digitMinimum
    if (p.style == .minimal && (p.usesDigitBands || !digits)) || p.style == .film {
      return b
    }
    let candidates = [
      area.divided(atDistance: b.minY - area.minY, from: .minYEdge).slice,
      area.divided(atDistance: area.maxY - b.maxY, from: .maxYEdge).slice,
      area.divided(atDistance: b.minX - area.minX, from: .minXEdge).slice,
      area.divided(atDistance: area.maxX - b.maxX, from: .maxXEdge).slice,
    ]
    area = candidates.max { $0.width * $0.height < $1.width * $1.height } ?? area
    return nil
  }

  mutating func layoutRegions(
    _ photos: [Asset], ordered: [Asset], _ p: Project, _ area: CGRect, blocked: CGRect?, digits: Bool
  ) {
    let zones: [CGRect]
    if digits {
      zones = NumberSpace.regions(area, p, blocked, photos.count)
      if let blocked { posterArea = NumberSpace.titleArea(area, blocked) }
    } else {
      zones = NumberSpace.freeRegions(area, excluding: blocked.map { [$0] } ?? [])
    }
    let groups = PrintSlot.allocate(zones, count: photos.count, exact: digits && p.filledDigits)
      .sorted { a, b in a.0.minY == b.0.minY ? a.0.minX < b.0.minX : a.0.minY < b.0.minY }
    var local = p
    local.order = .time  // The caller owns the global permutation.
    if digits { local.columns = 0 }
    if !digits { local.decor.digits = "" }

    func fill(_ spread: inout Spread, _ list: [Asset], _ options: Project) {
      var start = 0
      for (rect, count) in groups {
        let group = count == list.count ? list : Array(list[start..<(start + count)])
        if options.style == .film {
          var roll = options
          roll.decor.first += start
          spread.layoutFilmTemplate(group, roll, rect)
        } else if !digits && (!options.finish.adaptive || options.decor.shape == 2) {
          spread.arrange(group, options, rect)
        } else {
          let gap = min(
            max(0, options.gap * spread.size.width), min(rect.width, rect.height) * 0.15)
          let box = rect.insetBy(dx: gap / 2, dy: gap / 2)
          let aspects = group.map {
            options.finish.adaptive ? RowPacking.aspect($0, options.aspect) : 1
          }
          spread.packJustifiedRows(group, aspects, in: box, gap: gap, p: options)
        }
        start += count
      }
    }

    var assigned = photos
    if p.order != .random && p.order != .time {
      var draft = self
      var plain = local
      plain.edits = [:]
      // Manual swaps must not change the reference positions used for spatial sorting.
      fill(&draft, ordered, plain)
      let pitch = sqrt(area.width * area.height / Double(photos.count))
      let order = Layout.flow(draft.cards.map(\.center), p.order, area, pitch)
      for (i, slot) in order.enumerated() { assigned[slot] = photos[i] }
    }
    // Refit after assignment so the aspect of every aperture follows its photo.
    fill(&self, assigned, local)
  }
}

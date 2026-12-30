import Core
import Foundation

/// Fixed 32-bit stream shared by the file format and the Web reference.
package struct PrintRandom {
  var state: UInt32
  package init(_ seed: UInt64, id: UUID? = nil) {
    state = UInt32(truncatingIfNeeded: seed)
    if let id {
      state ^= id.uuidString.utf16.reduce(UInt32(2_166_136_261)) { ($0 ^ UInt32($1)) &* 16_777_619 }
    }
  }
  package mutating func next() -> Double {
    state &+= 0x6d2b_79f5
    var t = (state ^ (state >> 15)) &* (1 | state)
    t ^= t &+ ((t ^ (t >> 7)) &* (61 | t))
    return Double(t ^ (t >> 14)) / 4_294_967_296
  }
  mutating func pick<T>(_ items: [T], _ fallback: T) -> T {
    items.isEmpty ? fallback : items[Int(next() * Double(items.count))]
  }
}
enum WallOrder {
  static func ranked(_ photos: [Asset], order: Order, reverse: Bool) -> [Asset] {
    let sorted = photos.map { ($0, score($0, order)) }.sorted { $0.1 < $1.1 }.map { $0.0 }
    return reverse ? Array(sorted.reversed()) : sorted
  }
  static func ordered(_ p: Project) -> [Asset] {
    var photos = p.visible
    if p.order == .random {
      var rng = PrintRandom(p.seed)
      for i in photos.indices.dropFirst().reversed() {
        photos.swapAt(i, Int(rng.next() * Double(i + 1)))
      }
    } else {
      photos = ranked(photos, order: p.order, reverse: false)
    }
    if p.reverse { photos.reverse() }
    if !p.stock.slots.isEmpty {
      let index = Dictionary(uniqueKeysWithValues: p.stock.slots.enumerated().map { ($1, $0) })
      photos.sort { index[$0.id, default: Int.max] < index[$1.id, default: Int.max] }
    }
    return photos
  }
  private static func score(_ a: Asset, _ order: Order) -> (Int, Double, Double, String) {
    let month = max(1, a.month) % 12
    let season = month / 3
    let time = a.date?.timeIntervalSince1970 ?? 0
    let col = a.perceptual ?? PerceptualColor(a.light, 0.1, a.hue * 360)
    func hue(_ offset: Double) -> Double {
      (col.h - offset + 360).truncatingRemainder(dividingBy: 360)
    }
    switch order {
    case .time: return (0, time, 0, a.name)
    case .season: return (season, Double(month), time, "")
    case .mix:
      let key = [
        hue(190) * 0.65 - col.l * 140, hue(320) * 0.75 + col.l * 40,
        hue(95) * 0.8 + (1 - col.l) * 35, hue(35) * 0.7 + (1 - col.l) * 45,
      ]
      return (season, key[season], 0, "")
    case .diagonal, .radial: return (0, -col.l, hue(215), "")
    default: return col.c < 0.032 ? (0, -col.l, 0, "") : (1, hue(215), -col.l, "")
    }
  }
  static func slots(_ slots: [PrintSlot], _ p: Project, _ area: CGRect) -> [PrintSlot] {
    if p.order == .random || p.order == .time { return slots }
    func key(_ i: Int) -> Double {
      let u = (slots[i].box.midX - area.minX) / area.width
      let v = (slots[i].box.midY - area.minY) / area.height
      var rng = PrintRandom(p.seed ^ (UInt64(i + 1) &* 0x9e37_79b1))
      let f = (rng.next() - 0.5) * 0.056
      let r = hypot(u - 0.5, v - 0.5)
      switch p.order {
      case .horizontal: return u + f * 0.7 + (v - 0.5) * 0.06
      case .vertical: return v + f * 0.5 + u * 0.035
      case .up, .down: return (u + (p.order == .up ? 1 - v : v)) * 0.5 + f * 0.4
      case .orbit: return r + f * 0.38
      case .diagonal: return (u + v) * 0.5 + f * 0.6
      case .radial: return r + f * 0.4
      default:
        let a = (atan2(v - 0.5, u - 0.5) + Double.pi) / (2 * Double.pi)
        return (1 + a + f * (r < 0.14 ? 1.9 : 1)).truncatingRemainder(dividingBy: 1)
      }
    }
    let keys = slots.indices.map(key)
    return slots.indices.sorted { keys[$0] < keys[$1] }.map { slots[$0] }
  }
}

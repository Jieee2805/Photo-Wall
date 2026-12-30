import Core
import Foundation

extension Card {
  // Express the second rectangle in the first card's coordinate system.
  // intersects then tests the separating axes of both rotated papers.
  func overlaps(_ other: Card) -> Bool {
    let dx = other.center.x - center.x, dy = other.center.y - center.y
    let c = cos(rotation), s = sin(rotation)
    var local = other
    local.rotation -= rotation
    local.box.origin = CGPoint(
      x: center.x + c * dx + s * dy - other.box.width / 2,
      y: center.y - s * dx + c * dy - other.box.height / 2)
    return local.intersects(box)
  }
}

extension Spread {
  package func stepping(_ selection: Set<UUID>, forward: Bool) -> [UUID]? {
    let active = cards.indices.filter { selection.contains(cards[$0].id) && !cards[$0].edit.locked }
    guard !active.isEmpty else { return nil }
    var order = cards.map(\.id)
    let step = forward ? 1 : -1
    if active.count == 1, let index = active.first {
      let scan = stride(from: index + step, to: forward ? cards.count : -1, by: step)
      guard let target = scan.first(where: { cards[index].overlaps(cards[$0]) }) else { return nil }
      let id = order.remove(at: index)
      order.insert(id, at: target)
    } else {
      // Preserve the relative order and spacing of disjoint multi-selections.
      let moving = Set(active.map { order[$0] })
      var changed = false
      for i in forward ? Array(active.reversed()) : active {
        let next = i + step
        if order.indices.contains(next), !moving.contains(order[next]) {
          order.swapAt(i, next)
          changed = true
        }
      }
      guard changed else { return nil }
    }
    return order
  }

  // A step supplies a complete permutation. Ties and implicit template boosts
  // need the original layout order, so leave those to the normal solver.
  func reranked(from old: Project, to p: Project) -> Spread? {
    guard p.edits.count >= cards.count, !cards.isEmpty else { return nil }
    var ranks = Set<Int>()
    for id in Set(p.edits.keys).union(old.edits.keys) {
      let edit = p.edits[id] ?? Adjustment()
      var prior = old.edits[id] ?? Adjustment()
      prior.z = edit.z
      guard prior == edit else { return nil }
    }
    var updated = self
    for i in cards.indices {
      guard let z = p.edits[cards[i].id]?.z, z != 0, ranks.insert(z).inserted else { return nil }
      updated.cards[i].edit.z = z
    }
    updated.cards.sort { $0.edit.z < $1.edit.z }
    return updated
  }
}

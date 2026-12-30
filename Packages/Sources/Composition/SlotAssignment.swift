import Core
import Foundation

/// Keep the slot's sort key, chapter and hero role, but measure its new occupant.
/// Actual assets are restored before the scene is exposed to rendering or hit testing.
struct SlotAssignment {
  private let occupants: [UUID: Asset]

  init?(_ project: Project, ordered: [Asset]) {
    guard project.style != .wall, !project.photoSlots.isEmpty else { return nil }
    let assets = Dictionary(uniqueKeysWithValues: ordered.map { ($0.id, $0) })
    occupants = project.visibleAssignments(Set(assets.keys)).compactMapValues { assets[$0] }
    if occupants.isEmpty { return nil }
  }

  func measuredSlots(_ ordered: [Asset]) -> [Asset] {
    ordered.map { slot in
      guard let occupant = occupants[slot.id] else { return slot }
      var measured = slot
      measured.width = occupant.width
      measured.height = occupant.height
      return measured
    }
  }

  func bind(_ cards: inout [Card], project: Project) {
    for i in cards.indices {
      guard let asset = occupants[cards[i].id] else { continue }
      let slot = cards[i]
      var edit = project.edits[asset.id] ?? Adjustment()
      edit.z = slot.edit.z
      cards[i].asset = asset
      cards[i].edit = edit
      cards[i].rotation += (edit.angle - slot.edit.angle) * .pi / 180
    }
  }
}

extension Spread {
  package func swapTarget(at point: CGPoint, excluding source: UUID) -> UUID? {
    guard let hit = cards.last(where: { $0.hit(point) }), hit.id != source, !hit.edit.locked
    else { return nil }
    return hit.id
  }
}

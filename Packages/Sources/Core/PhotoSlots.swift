import Foundation

extension Project {
  /// Keys identify the original occupants of solved slots. Store only changed
  /// assignments so imports and automatic layout remain independent of edits.
  package var photoSlots: [UUID: UUID] {
    get { stock.photoSlots ?? [:] }
    set {
      guard !newValue.isEmpty || stock.photoSlots != nil else { return }
      stock.photoSlots = newValue.isEmpty ? nil : newValue
    }
  }

  package mutating func swapPhotos(_ a: UUID, _ b: UUID) {
    guard style != .wall, a != b, edits[a]?.locked != true, edits[b]?.locked != true else { return }
    let ids = Set(visible.map(\.id))
    guard ids.contains(a), ids.contains(b) else { return }
    var map = photoSlots
    let first = map.first { $0.value == a }?.key ?? a
    let second = map.first { $0.value == b }?.key ?? b
    map[first] = first == b ? nil : b
    map[second] = second == a ? nil : a
    photoSlots = map
    // Earlier builds allowed a free offset. Return the two slots to the grid.
    for id in [first, second] where edits[id] != nil && edits[id]?.locked != true {
      edits[id]?.x = 0
      edits[id]?.y = 0
    }
  }

  /// Splice the selected photos out of their exchange cycles. Keep locked
  /// occupants and the slots they currently occupy fixed.
  package mutating func restorePhotoSlots(_ selection: Set<UUID>? = nil) {
    let map = photoSlots
    guard !map.isEmpty else { return }
    let retained = Set(map.compactMap { slot, occupant -> UUID? in
      let selected = selection?.contains(slot) ?? true
      return !selected || edits[slot]?.locked == true || edits[occupant]?.locked == true
        ? slot : nil
    })
    photoSlots = visibleAssignments(retained)
  }

  /// Skip hidden or removed occupants within each permutation cycle. This keeps
  /// every remaining asset unique and restores its assignment on unhide.
  package func visibleAssignments(_ ids: Set<UUID>) -> [UUID: UUID] {
    let map = photoSlots
    var result = [UUID: UUID]()
    for (slot, occupant) in map where ids.contains(slot) {
      var id = occupant
      var remaining = map.count
      while !ids.contains(id), let next = map[id], remaining > 0 {
        id = next
        remaining -= 1
      }
      if slot != id && ids.contains(id) { result[slot] = id }
    }
    return result
  }
}

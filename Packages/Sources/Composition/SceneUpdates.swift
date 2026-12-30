import Core
import Foundation

extension Project {
  /// Only fields read by Layout, Numerals and WallLayout participate in geometry.
  /// Per-card adjustments stay in the key because they are also carried by Card.
  package func sharesLayout(with previous: Project) -> Bool {
    let d = decor
    let old = previous.decor
    guard photoSlots == previous.photoSlots, stock.targetShort == previous.stock.targetShort, seed == previous.seed,
      order == previous.order, style == previous.style,
      wallLayoutVersion == previous.wallLayoutVersion, reverse == previous.reverse,
      size == previous.size, craft.inset == previous.craft.inset, margin == previous.margin, columns == previous.columns,
      gap == previous.gap, aspect == previous.aspect, jitter == previous.jitter,
      variance == previous.variance, hasTitle == previous.hasTitle,
      d.background == old.background, d.frame == old.frame, d.frames == old.frames,
      d.pin == old.pin, d.pins == old.pins, d.mount == old.mount, d.shape == old.shape,
      d.digits == old.digits, d.numberSize == old.numberSize, d.numberWeight == old.numberWeight,
      usesDigitBands == previous.usesDigitBands, filledDigits == previous.filledDigits,
      finish.squareNumbers == previous.finish.squareNumbers,
      finish.adaptive == previous.finish.adaptive
    else { return false }
    let sharesAtlas =
      atlas.shown == previous.atlas.shown
      && (!atlas.shown
        || (atlas.size == previous.atlas.size && atlas.x == previous.atlas.x
          && atlas.y == previous.atlas.y && atlas.angle == previous.atlas.angle
          && stock.anchored == previous.stock.anchored && stock.ratio == previous.stock.ratio
          && stock.overlap == previous.stock.overlap))
    if style != .wall && !sharesAtlas { return false }
    switch style {
    case .wall where printedWall:
      let earlier = previous.stock
      guard craft.instant == previous.craft.instant,
        d.mount != 1 || finish.fastening == previous.finish.fastening, d.frameSize == old.frameSize,
        stock.colors == earlier.colors, d.tint == old.tint,
        stock.placement == earlier.placement, stock.slots == earlier.slots,
        sharesAtlas
      else { return false }
    case .calendar:
      if d.empty != old.empty || d.counts != old.counts || d.japanese != old.japanese
        || finish.emptyMonth != previous.finish.emptyMonth
        || finish.showTitle != previous.finish.showTitle
      {
        return false
      }
    case .film:
      if d.depth != old.depth || finish.filmFrameGap != previous.finish.filmFrameGap || d.first != old.first
        || d.vertical != old.vertical || d.can != old.can || d.film != old.film
        || d.perforated != old.perforated
        || finish.singleRoll != previous.finish.singleRoll
        || finish.canAtEnd != previous.finish.canAtEnd
        || finish.leader != previous.finish.leader
        || finish.rebateScale != previous.finish.rebateScale
      {
        return false
      }
    case .gallery:
      if finish.wainscot != previous.finish.wainscot
        || finish.railWidth != previous.finish.railWidth
        || finish.labels != previous.finish.labels
        || finish.showTitle != previous.finish.showTitle
        || d.frameSize != old.frameSize
      {
        return false
      }
    case .book:
      if d.spread != old.spread || d.edition != old.edition
        || finish.heroEvery != previous.finish.heroEvery
        || finish.zineSpreadCols != previous.finish.zineSpreadCols
        || finish.chapterHeaders != previous.finish.chapterHeaders
        || finish.showTitle != previous.finish.showTitle
        || finish.watermark != previous.finish.watermark
        || finish.zineBottomWatermark != previous.finish.zineBottomWatermark
        || finish.zineAccent != previous.finish.zineAccent
        || finish.colorDots != previous.finish.colorDots
        || finish.chapter != previous.finish.chapter
        || headline != previous.headline || subtitle != previous.subtitle
      {
        return false
      }
    default: break
    }
    return edits == previous.edits && assets == previous.assets
  }
}

/// Presentation-only interpolation. The target scene stays authoritative for edits and export.
package struct WallTransition {
  /// Changing aspect and lighting during interpolation creates fresh paper
  /// textures per card per tick. Large walls switch in one complete frame.
  package static func canAnimate(_ source: Spread, _ target: Spread) -> Bool {
    source.size == target.size && source.cards.count == target.cards.count
      && (1...64).contains(target.cards.count)
  }

  private let from: [UUID: Card]
  package init(_ scene: Spread) {
    from = Dictionary(uniqueKeysWithValues: scene.cards.map { ($0.id, $0) })
  }
  package func frame(to scene: Spread, progress: Double) -> Spread {
    if progress >= 1 { return scene }
    let t = progress * progress * (3 - 2 * progress)
    func mix(_ a: Double, _ b: Double) -> Double { a + (b - a) * t }
    var result = scene
    for i in result.cards.indices {
      var c = result.cards[i]
      guard let old = from[c.id] else { continue }
      c.box = CGRect(
        x: mix(old.box.minX, c.box.minX), y: mix(old.box.minY, c.box.minY),
        width: mix(old.box.width, c.box.width), height: mix(old.box.height, c.box.height))
      c.rotation = mix(old.rotation, c.rotation)
      result.cards[i] = c
    }
    return result
  }
}

extension Spread {
  /// Preserve the solved slots for edits that only affect sampling or printed text.
  package func updatingContent(from old: Project, to p: Project) -> Spread? {
    guard p.edits != old.edits else { return nil }
    var normalized = p
    normalized.edits = old.edits
    guard normalized.sharesLayout(with: old) else { return nil }
    if let reordered = reranked(from: old, to: p) { return reordered }
    guard p.printedWall else { return nil }
    var result = self
    for id in Set(p.edits.keys).union(old.edits.keys) {
      let edit = p.edits[id] ?? Adjustment()
      var previous = old.edits[id] ?? Adjustment()
      if previous == edit { continue }
      previous.grade = edit.grade
      previous.cropX = edit.cropX
      previous.cropY = edit.cropY
      previous.zoom = edit.zoom
      previous.caption = edit.caption
      previous.locked = edit.locked
      previous.x = edit.x
      previous.y = edit.y
      if ((p.decor.mount == 1 && p.atlas.shown)
        || p.stock.targetShort != nil)
        && previous.scale != edit.scale
      {
        return nil
      }
      previous.scale = edit.scale
      previous.angle = edit.angle
      guard previous == edit else { return nil }
    }
    for i in result.cards.indices {
      let card = cards[i]
      let before = card.edit
      let after = p.edits[card.id] ?? Adjustment()
      if before == after { continue }
      let factor = after.scale / before.scale
      let w = card.box.width * factor
      let h = card.box.height * factor
      result.cards[i].box = CGRect(
        x: card.center.x + (after.x - before.x) * size.width - w / 2,
        y: card.center.y + (after.y - before.y) * size.height - h / 2, width: w, height: h)
      result.cards[i].rotation += (after.angle - before.angle) * .pi / 180
      result.cards[i].edit = after
    }
    return result
  }
}

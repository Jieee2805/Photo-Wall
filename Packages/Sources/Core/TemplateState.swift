import Foundation

/// A transform is relative to one template's slots. Crop, grade, visibility,
/// lock and content still follow the photo across templates.
private struct CardTransform: Codable, Equatable, Sendable {
  let x, y, angle, scale: Double
  let z: Int
  let paperSize: CGSize?

  static let identity = CardTransform(Adjustment())

  init(_ edit: Adjustment) {
    x = edit.x
    y = edit.y
    angle = edit.angle
    scale = edit.scale
    z = edit.z
    paperSize = edit.paperSize
  }

  func apply(to edit: inout Adjustment) {
    edit.x = x
    edit.y = y
    edit.angle = angle
    edit.scale = scale
    edit.z = z
    edit.paperSize = paperSize
  }
}

extension Project {
  package var canResetCardTransforms: Bool {
    !photoSlots.isEmpty || edits.values.contains { !$0.locked && CardTransform($0) != .identity }
  }

  package mutating func resetCardTransforms() {
    restorePhotoSlots()
    clearTransforms(includingLocked: false)
  }

  fileprivate mutating func clearTransforms(includingLocked: Bool) {
    for (id, var edit) in edits where includingLocked || !edit.locked {
      guard CardTransform(edit) != .identity else { continue }
      CardTransform.identity.apply(to: &edit)
      edits[id] = edit == Adjustment() ? nil : edit
    }
  }
}

package struct TemplateState: Codable, Equatable, Sendable {
  let decor: Decor, atlas: Atlas, printOptions: Finishing?, stock: WallSettings?, craft: WallCraft?
  let margin, gap, jitter, variance: Double
  let columns, aspect, ink, info: Int
  let headline, subtitle, font: String
  let order: Order, reverse: Bool, seed: UInt64
  let stickers: [Sticker]
  // Absent in earlier documents. The active template always uses Project.edits.
  private let transforms: [UUID: CardTransform]?
  init(_ p: Project) {
    decor = p.decor
    atlas = p.atlas
    printOptions = p.printOptions
    stock = p.wallSettings
    craft = p.craftOptions
    margin = p.margin
    gap = p.gap
    jitter = p.jitter
    variance = p.variance
    columns = p.columns
    aspect = p.aspect
    ink = p.ink
    info = p.info
    headline = p.headline
    subtitle = p.subtitle
    font = p.font
    order = p.order
    reverse = p.reverse
    seed = p.seed
    stickers = p.stickers
    let local = p.edits.compactMapValues { edit -> CardTransform? in
      let transform = CardTransform(edit)
      return transform == .identity ? nil : transform
    }
    transforms = local.isEmpty ? nil : local
  }
  func restore(_ p: inout Project) {
    p.decor = decor
    p.atlas = atlas
    p.printOptions = printOptions
    p.wallSettings = stock
    p.craftOptions = craft
    p.margin = margin
    p.gap = gap
    p.jitter = jitter
    p.variance = variance
    p.columns = columns
    p.aspect = aspect
    p.ink = ink
    p.info = info
    p.headline = headline
    p.subtitle = subtitle
    p.font = font
    p.order = order
    p.reverse = reverse
    p.seed = seed
    p.stickers = stickers
    p.clearTransforms(includingLocked: true)
    if let transforms {
      for (id, transform) in transforms {
        transform.apply(to: &p.edits[id, default: Adjustment()])
      }
    }
  }
  static func defaults(_ style: Style, depth: Bool) -> Self {
    var p = Project()
    p.style = style
    p.decor.depth = depth
    if style != .wall { p.stock.overlap = 0 }
    p.decor.frame =
      style == .wall ? .gloss : style == .film ? .film : style == .gallery ? .mat : .plain
    p.decor.pin = style == .wall ? .brass : .none
    switch style {
    case .minimal:
      p.prepareDigits()
      p.finish.adaptive = true
      p.gap = 0.004
    case .film:
      p.decor.paper = 0x363534
      p.gap = 0.007
      p.finish.singleRoll = true
      p.finish.leader = true
    case .gallery:
      p.gap = Project.galleryGap
      p.font = "HiraMinProN-W3"
      p.craft.tracking = 0.14
    case .book:
      p.decor.spread = 0
      p.font = ""
      p.finish.chapterHeaders = true
      p.finish.heroEvery = 3
      p.finish.chapter = "FRAMES"
      p.headline = "2026  岁末拾光"
      p.subtitle = "A YEAR OF LIGHT, MOTION & STILLNESS"
      p.gap = 0.006
    case .calendar:
      p.font = ""
      p.gap = 0.0065
      p.decor.japanese = false
      p.headline = PrintDefaults.calendar
      p.subtitle = "ANNUAL CHRONICLE"
    default: break
    }
    return Self(p)
  }
}
extension Project {
  package static let galleryGap = 0.15
  package mutating func switchTemplate(_ target: Style) {
    guard target != style else { return }
    var memory = templates ?? [:]
    // Film remembers its own material without changing the other templates.
    let depth = style == .film ? (depthBeforeFilm ?? decor.depth) : decor.depth
    depthBeforeFilm = target == .film ? depth : nil
    let sharedFilm = finish
    let sharedBalance = craft
    let sharedTargetShort = stock.targetShort
    let defaults = TemplateState.defaults(style, depth: style == .film || depth)
    let baseFinish = Finishing()
    let baseCraft = WallCraft()
    let baseStock = WallSettings()
    var normalized = self
    if normalized.printOptions != nil {
      normalized.printOptions?.preset = baseFinish.preset
      normalized.printOptions?.strength = baseFinish.strength
      if defaults.printOptions == nil && normalized.printOptions == baseFinish {
        normalized.printOptions = nil
      }
    }
    if normalized.craftOptions != nil {
      normalized.craftOptions?.autoColor = baseCraft.autoColor
      normalized.craftOptions?.liftShadows = baseCraft.liftShadows
      if defaults.craft == nil && normalized.craftOptions == baseCraft {
        normalized.craftOptions = nil
      }
    }
    if normalized.wallSettings != nil {
      normalized.wallSettings?.targetShort = baseStock.targetShort
      if defaults.stock == nil && normalized.wallSettings == baseStock {
        normalized.wallSettings = nil
      }
    }
    let current = TemplateState(self)
    let isDefault = TemplateState(normalized) == defaults
    memory[style] = isDefault ? nil : current
    let next = memory.removeValue(forKey: target)
    (next ?? .defaults(target, depth: target == .film || depth)).restore(&self)
    if target == .wall, next == nil, let savedWallDecor { decor = savedWallDecor }
    if target == .wall { savedWallDecor = nil }
    // These v1 fields live in template records on disk but are global editing controls.
    if finish.preset != sharedFilm.preset || finish.strength != sharedFilm.strength {
      finish.preset = sharedFilm.preset
      finish.strength = sharedFilm.strength
    }
    if craft.autoColor != sharedBalance.autoColor || craft.liftShadows != sharedBalance.liftShadows {
      craft.autoColor = sharedBalance.autoColor
      craft.liftShadows = sharedBalance.liftShadows
    }
    if stock.targetShort != sharedTargetShort {
      stock.targetShort = sharedTargetShort
    }
    if target != .film { decor.depth = depth }
    templates = memory.isEmpty ? nil : memory
    style = target
  }
}

extension Project {
  package mutating func prepareDigits() {
    finish.digitFill = .gradient
    finish.squareNumbers = true
    decor.numberWeight = 0.87
    decor.numberSize = 0.85
  }
}

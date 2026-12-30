import Composition
import Core
import CoreGraphics
import CoreText
import Foundation
import Metal

let sRGBSpace = CGColorSpace(name: CGColorSpace.sRGB)!
func color(_ hex: Int, _ alpha: Double = 1) -> CGColor {
  CGColor(
    srgbRed: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255,
    blue: CGFloat(hex & 255) / 255, alpha: CGFloat(max(0, min(1, alpha))))
}
struct Press {
  let c: CGContext
  func text(
    _ value: String, _ rect: CGRect, _ ink: Int, _ typeface: String = "PingFangSC-Medium",
    _ ratio: Double = 0.7, style: WallCraft? = nil, alignment: Int = 0, alpha: Double = 1
  ) {
    guard !value.isEmpty, rect.width > 1, rect.height > 1 else { return }
    let font = DemoFontResolver.font(
      typeface, size: rect.height * ratio * (style?.letterScale ?? 1),
      bold: style?.bold == true, italic: style?.italic == true)
    let string = NSAttributedString(
      string: value,
      attributes: [
        .init(kCTFontAttributeName as String): font,
        .init(kCTKernAttributeName as String): (style?.tracking ?? 0) * CTFontGetSize(font),
        .init(kCTForegroundColorAttributeName as String): color(ink, alpha),
      ])
    let line = CTLineCreateWithAttributedString(string)
    let width = CTLineGetTypographicBounds(line, nil, nil, nil)
    let scale = min(1, rect.width / max(1, width))
    c.saveGState()
    defer { c.restoreGState() }
    c.translateBy(x: rect.midX + Double(alignment) * (rect.width - width * scale) / 2, y: rect.midY)
    c.scaleBy(x: scale, y: -scale)
    c.textMatrix =
      style?.italic == true ? CGAffineTransform(a: 1, b: 0, c: 0.18, d: 1, tx: 0, ty: 0) : .identity
    c.textPosition = CGPoint(x: -width / 2, y: (CTFontGetDescent(font) - CTFontGetAscent(font)) / 2)
    CTLineDraw(line, c)
  }
  func sticker(_ s: Sticker, _ size: CGSize) {
    c.saveGState()
    defer { c.restoreGState() }
    let w = size.width * s.width
    let h = size.width * s.relativeHeight
    c.translateBy(x: size.width * s.x, y: size.height * s.y)
    c.rotate(by: s.angle * .pi / 180)
    c.setAlpha(s.opacity)
    if let edit = s.design, let decal = Decal.find(edit.variant) {
      printDecal(decal, edit, s, w, h)
      return
    }
    if let art = s.lineArt {
      lettering(art, s, w)
      return
    }
    c.setFillColor(color(s.paper))
    c.setStrokeColor(color(s.ink))
    c.setLineWidth(w * 0.008)
    let box = CGRect(x: -w / 2, y: -h / 2, width: w, height: h)
    switch s.kind {
    case .text: break
    case .object, .seal:
      c.fillEllipse(in: box)
      c.strokeEllipse(in: box.insetBy(dx: w * 0.044, dy: h * 0.044))
    case .ticket, .post:
      c.fill(box)
      c.setLineDash(phase: 0, lengths: [w * 0.024, w * 0.012])
      c.stroke(box.insetBy(dx: 0.035 * w, dy: 0.035 * w))
    case .note, .tag:
      c.fill(box)
      c.fill(CGRect(x: -w * 0.08, y: -h * 0.56, width: w * 0.16, height: h * 0.12))
    }
    text(
      s.title,
      CGRect(
        x: -0.41 * w, y: -h * 0.31, width: w * 0.82, height: h * (s.subtitle.isEmpty ? 0.62 : 0.42)),
      s.ink, s.font)
    text(
      s.subtitle, CGRect(x: -0.4 * w, y: 0.1 * h, width: 0.8 * w, height: h * 0.21), s.ink, s.font)
  }
  func paint(_ p: Project, _ spread: Spread, _ scale: Double = 1.0) {
    let w = spread.size.width
    let h = spread.size.height
    let d = p.decor
    let pad = min(w,h) * (p.craft.inset + (1 - 2 * p.craft.inset) * p.margin)
    var area = spread.bounds.insetBy(dx: pad, dy: pad)
    if p.hasTitle && p.style == .minimal {
      area = area.divided(atDistance: area.height * 0.105, from: .minYEdge).remainder
    }
    if p.style == .minimal, !(p.usesDigitBands && !p.filledDigits), let shape = Numerals.printPath(p, area: spread.posterArea ?? area, scale: scale) {
      c.saveGState()
      if p.usesDigitBands && p.finish.digitFill != .gradient {
        let solid = p.finish.digitFill == .solid ? (p.finish.posterSolid ?? 0xf6efe0) : d.paper
        c.setFillColor(color(solid))
        c.addPath(shape)
        c.fillPath()
      } else if p.filledDigits || (p.style == .minimal && p.finish.posterGradient == true) {
        let bounds = p.filledDigits ? shape.boundingBoxOfPath : spread.bounds
        if !p.filledDigits { c.addRect(spread.bounds) }
        c.addPath(shape)
        c.clip(using: .evenOdd)
        let topHex = p.finish.posterTop ?? 0xff779d
        let botHex = p.finish.posterBottom ?? 0xffe25b
        if let grad = CGGradient(
          colorsSpace: sRGBSpace,
          colors: [color(topHex), color(botHex)] as CFArray,
          locations: [0, 1])
        {
          c.drawLinearGradient(
            grad, start: CGPoint(x: 0,y: bounds.minY), end: CGPoint(x: 0, y: bounds.maxY), options: [])
        }
      } else {
        c.setFillColor(color(d.paper))
        c.addRect(spread.bounds)
        c.addPath(shape)
        c.fillPath(using: .evenOdd)
      }
      c.restoreGState()
    }
    let ink = p.style == .calendar && d.theme == 2 ? 0xf5eee2 : p.ink
    let y = min(w, h) * (p.margin + (p.printedWall ? p.craft.inset : 0))
    ornaments(p, spread, ink)
    if p.hasTitle && p.style == .minimal {
      text(p.headline, CGRect(x: y, y: y, width: w - 2 * y, height: h * 0.051), ink, p.font)
      text(
        p.subtitle, CGRect(x: y, y: y + h * 0.051, width: w - 2 * y, height: h * 0.025), ink, p.font
      )
    }
    if p.style == .book {
      ZineStudio.drawForeground(c, p, spread, scale)
    }
    if p.style == .gallery {
      GalleryStudio.drawForeground(c, p, spread, scale)
    }
    if !p.printedWall && p.style == .wall && d.mount == 1 {
      let rows = Dictionary(grouping: spread.cards) {
        Int(($0.box.midY / $0.box.height).rounded(.down))
      }
      for row in rows.values where row.count > 1 {
        let cards = row.sorted { $0.center.x < $1.center.x }
        c.setStrokeColor(color(0x886548))
        c.setLineWidth(cards[0].box.height * 0.012)
        c.addLines(between: cards.map { CGPoint(x: $0.box.midX, y: $0.box.minY) })
        c.strokePath()
      }
    }
    if p.style == .film {
      FilmStudio.drawForeground(c, p, spread, scale)
    }
    for item in spread.cards where !p.printedWall && p.style != .film && p.style != .gallery && p.style != .book {
      let photo = item.asset
      if p.info == 0 && item.edit.caption == nil && item.frame != .post {
        continue
      }
      let options: [String] = [
        "", photo.name, photo.camera, photo.exposure,
        photo.date?.formatted(date: .abbreviated, time: .omitted) ?? "", photo.lens,
        photo.lat.map { String(format: "%.3f, %.3f", $0, photo.lon ?? 0) } ?? "",
      ]
      var note: String = item.edit.caption ?? options[min(6, max(0, p.info))]
      if item.frame == .post && note.isEmpty { note = "POST CARD" }
      if note.isEmpty { continue }
      c.saveGState()
      c.translateBy(x: item.center.x, y: item.center.y)
      c.rotate(by: item.rotation)
      let inside = [Frame.instant, .memo, .art, .film].contains(item.frame)
      text(
        note,
        CGRect(
          x: -item.box.width * 0.43, y: item.box.height * (inside ? 0.35 : 0.49),
          width: item.box.width * 0.86, height: item.box.height * 0.085), p.ink, p.font, 0.57)
      c.restoreGState()
    }

    if spread.mapBox != nil || !p.atlas.shown || p.printedWall { finishingTouches(p, spread) }
  }

  func finishingTouches(_ p: Project, _ spread: Spread) {
    let d = p.decor
    let w = spread.size.width, h = spread.size.height
    if p.printedWall {
      wallOrnaments(p, spread)
    } else {
      for sticker in p.stickers { self.sticker(sticker, spread.size) }
      if p.craft.signature > 0 { year(p.craft, spread) }
      if p.craft.surround != .none { surround(p.craft, spread.bounds, seed: p.seed) }
    }
    if d.border > 0 {
      c.setStrokeColor(color(p.ink))
      c.setLineWidth(2 * d.border * min(w, h))
      c.stroke(spread.bounds)
    }
  }
}
extension MetalStudio {
  /// Compact deterministic geometry fingerprint so underlay/overlay caches invalidate immediately
  /// whenever card boxes, film strips, book spreads, calendar cells, or map boxes change.
  private func spreadFingerprint(_ spread: Spread) -> UInt64 {
    var h: UInt64 = 14_695_981_039_346_656_037
    func mix(_ v: UInt64) {
      h ^= v
      h &*= 1_099_511_628_211
    }
    func mixD(_ v: Double) {
      mix(v.bitPattern)
    }
    mixD(spread.size.width)
    mixD(spread.size.height)
    mix(UInt64(spread.cards.count))
    for card in spread.cards {
      // Captions, labels and film dates can change with unchanged geometry.
      withUnsafeBytes(of: card.id.uuid) { bytes in
        mix(bytes.loadUnaligned(as: UInt64.self))
        mix(bytes.loadUnaligned(fromByteOffset: 8, as: UInt64.self))
      }
      mixD(card.box.minX)
      mixD(card.box.minY)
      mixD(card.box.width)
      mixD(card.box.height)
      mixD(card.rotation * 100.0)
      mix(UInt64(card.frame.index))
      mix(UInt64(card.tapeVariant))
    }
    mix(UInt64(spread.filmStrips.count))
    mix(UInt64(spread.zineSpreads.count))
    mix(UInt64(spread.calendarCells.count))
    if let mb = spread.mapBox {
      mix(1)
      mixD(mb.minX); mixD(mb.minY); mixD(mb.width); mixD(mb.height)
    } else {
      mix(0)
    }
    return h
  }

  static func drawUnderlay(
    _ ctx: CGContext, _ p: Project, _ spread: Spread, _ area: CGRect, _ factor: Double
  ) {
    ctx.scaleBy(x: factor, y: factor)
    ctx.translateBy(x: -area.minX, y: -area.minY)
    switch p.style {
    case .film:
      FilmStudio.drawUnderlay(ctx, p, spread, factor)
    case .gallery:
      GalleryStudio.drawUnderlay(ctx, p, spread, factor)
    case .book:
      ZineStudio.drawUnderlay(ctx, p, spread, factor)
    case .calendar:
      CalendarStudio.drawUnderlay(ctx, p, spread, factor)
    default: break
    }
  }

  static func paintPlatePixels(
    kind: PlateRefinement.Kind, project p: Project, spread: Spread,
    area: CGRect, factor: Double, width: Int, height: Int
  ) throws -> PlatePixels {
    guard let srgbCtx = PlateBitmap.make(width, height) else { throw StudioError("无法创建印刷贴图") }
    srgbCtx.translateBy(x: 0, y: Double(height))
    srgbCtx.scaleBy(x: 1, y: -1)
    let pixels = Self.drawingLock.withLock { () -> PlatePixels? in
      switch kind {
      case .underlay:
        Self.drawUnderlay(srgbCtx, p, spread, area, factor)
      case .overlay:
        srgbCtx.scaleBy(x: factor, y: factor)
        srgbCtx.translateBy(x: -area.minX, y: -area.minY)
        Press(c: srgbCtx).paint(p, spread, factor)
      }
      return PlateBitmap.copyPixels(srgbCtx)
    }
    guard let pixels else { throw StudioError("无法生成印刷贴图") }
    return pixels
  }

  /// Template-specific physical underlay layer drawn cleanly BEHIND all photo cards
  /// (Film strips + 2D/3D canisters + leader + slide mounts; Gallery wainscot + arches + spotlights + frames;
  ///  Book spreads + watermarks + hero block; Calendar cells).
  func underlay(
    _ p: Project, _ spread: Spread, _ scale: Double, _ area: CGRect,
    refine: (@Sendable () -> Void)? = nil
  ) throws -> (MTLTexture, CGRect)? {
    let needsUnderlay =
      (p.style == .film && (!spread.filmStrips.isEmpty || p.decor.film == 2))
      || p.style == .gallery
      || p.style == .book
      || (p.style == .calendar && !spread.calendarCells.isEmpty)
    guard needsUnderlay else {
      motionUnderlay = nil
      printCache.underlayDetail = nil
      return nil
    }
    let edge = min(6144, max(1024, Int((spread.longEdge * scale / 1024).rounded(.up)) * 1024))
    let tile = area != spread.bounds
    let factor = tile ? scale : Double(edge) / spread.longEdge
    let w = max(1, Int((area.width * factor).rounded()))
    let h = max(1, Int((area.height * factor).rounded()))
    let fp = spreadFingerprint(spread)
    let key = underlayCacheKey(p, spread, fp, area, factor)
    let keyString = key as String
    if printCache.underlayDetail?.key != keyString { printCache.underlayDetail = nil }
    if let hit = printCache.shared.object(forKey: key) { return (hit.item, area) }
    if !tile && edge <= 2048, let hit = motionUnderlay, hit.geometry == fp, hit.area == area,
      hit.scale == factor, hit.project == p
    {
      return (hit.texture, area)
    }
    if max(w, h) > 2048, let refine {
      if let detail = printCache.underlayDetail, detail.key == keyString, let ready = detail.result {
        printCache.underlayDetail = nil
        let layer = try uploadPlatePixels(try ready.get())
        printCache.shared.setObject(Texture(layer), forKey: key, cost: layer.allocatedSize)
        return (layer, area)
      }
      if printCache.underlayDetail == nil {
        printCache.underlayDetail = PlateRefinement(
          kind: .underlay, key: keyString, matchProject: p, drawProject: p, spread: spread,
          area: area, factor: factor, width: w, height: h, notify: refine)
      }
      let compactFactor = 2048 / spread.longEdge
      let compactKey = underlayCacheKey(p, spread, fp, spread.bounds, compactFactor)
      if let hit = printCache.shared.object(forKey: compactKey) {
        return (hit.item, spread.bounds)
      }
      if let hit = motionUnderlay, hit.geometry == fp, hit.area == spread.bounds,
        hit.scale == compactFactor, hit.project == p
      {
        return (hit.texture, spread.bounds)
      }
      let cw = max(1, Int((spread.bounds.width * compactFactor).rounded()))
      let ch = max(1, Int((spread.bounds.height * compactFactor).rounded()))
      let compact = try srgbPlateTexture(cw, ch) { ctx in
        Self.drawUnderlay(ctx, p, spread, spread.bounds, compactFactor)
      }
      printCache.shared.setObject(Texture(compact), forKey: compactKey, cost: compact.allocatedSize)
      motionUnderlay = Overlay(
        project: p, geometry: fp, area: spread.bounds, scale: compactFactor, texture: compact)
      return (compact, spread.bounds)
    }
    let layer = try srgbPlateTexture(w, h) { ctx in
      Self.drawUnderlay(ctx, p, spread, area, factor)
    }
    printCache.shared.setObject(Texture(layer), forKey: key, cost: layer.allocatedSize)
    if !tile && edge <= 2048 {
      motionUnderlay = Overlay(
        project: p, geometry: fp, area: area, scale: factor, texture: layer)
    }
    return (layer, area)
  }

  private func underlayCacheKey(
    _ p: Project, _ spread: Spread, _ fp: UInt64, _ area: CGRect, _ factor: Double
  ) -> NSString {
    let d = p.decor
    let f = p.finish
    let aStr = "\(area.minX.bitPattern)_\(area.minY.bitPattern)_\(area.width.bitPattern)_\(area.height.bitPattern)_\(factor.bitPattern)"
    return "underlay-v3/\(p.style.index)/\(fp)/\(spread.cards.count)/\(p.seed)/\(p.order.rawValue)/\(p.reverse)/\(p.columns)/\(p.aspect)/\(d.frame.index)/\(d.surface.index)/\(f.minimal)/\(p.craft.inset)/\(p.craft.letterScale)/\(p.craft.tracking)/\(p.craft.bold)/\(p.craft.italic)/\(p.atlas.shown)/\(d.film)/\(d.roll)/\(d.depth)/\(d.can)/\(d.vertical)/\(d.perforated)/\(d.code)/\(d.numbers)/\(d.first)/\(d.paper)/\(d.lights)/\(d.niche)/\(d.frameSize)/\(d.edition)/\(d.spread)/\(d.theme)/\(d.empty)/\(d.counts)/\(d.japanese)/\(f.filmStock ?? -1)/\(f.filmGlow)/\(f.leader)/\(f.singleRoll)/\(f.canAtEnd)/\(f.dx)/\(f.rollName)/\(f.edgeInk ?? -1)/\(f.perfScale ?? 1)/\(f.date)/\(f.galleryMaterial ?? -1)/\(f.matColor ?? -1)/\(f.railWidth ?? 1)/\(f.wainscot)/\(f.lamps)/\(f.zineAccent ?? -1)/\(f.zineSpreadCols ?? 0)/\(f.zineBottomWatermark ?? "")/\(f.zineKicker ?? "")/\(f.watermark)/\(f.quote)/\(f.issue)/\(f.chapter)/\(f.colorDots)/\(f.verticalTitle)/\(f.chapterHeaders)/\(f.showTitle)/\(f.calendarFrame)/\(f.calendarStyle ?? 0)/\(f.calendarAccent ?? 0)/\(f.emptyMonth)/\(p.margin)/\(p.gap)/\(p.width)x\(p.height)/\(p.headline)/\(p.subtitle)/\(p.font)/\(p.ink)/\(aStr)" as NSString
  }

  // A floating map sits above captions and below stickers and page trim.
  func trimAboveMap(_ p: Project, _ spread: Spread, _ scale: Double, _ area: CGRect) throws -> MTLTexture? {
    guard !p.stickers.isEmpty || p.craft.signature > 0 || p.craft.surround != .none || p.decor.border > 0
    else { printCache.trim = nil; return nil }
    var key = p
    key.templates = nil
    key.atlas = Atlas()
    let factor = area == spread.bounds ? min(6144, max(1024, ceil(spread.longEdge * scale / 1024) * 1024)) / spread.longEdge : scale
    if let (previous, region, density, texture) = printCache.trim,
      previous == key, region == area, factor == density { return texture }
    let w = max(1, Int((area.width * factor).rounded()))
    let h = max(1, Int((area.height * factor).rounded()))
    let layer = try srgbPlateTexture(w, h) { ctx in
      ctx.scaleBy(x: factor, y: factor)
      ctx.translateBy(x: -area.minX, y: -area.minY)
      Press(c: ctx).finishingTouches(p, spread)
    }
    printCache.trim = (key, area, factor, layer)
    return layer
  }

  func overlay(
    _ p: Project, _ spread: Spread, _ scale: Double, _ area: CGRect,
    refine: (@Sendable () -> Void)? = nil
  ) throws -> (MTLTexture, CGRect)? {
    let d = p.decor
    let hasCaption = p.edits.values.contains(where: { $0.caption != nil })
    let needsFilmForeground =
      p.style == .film && (d.film == 3 || p.finish.date || p.finish.camera || hasCaption)
    let needsCalendarForeground =
      p.style == .calendar
      && (p.info != 0 || hasCaption
        || spread.cards.contains(where: { $0.frame == .post }))
    let needsStyleOverlay =
      p.style == .gallery || p.style == .book || needsFilmForeground || needsCalendarForeground
    guard
      (p.printedWall
        && (p.stock.seal || p.craft.signature != 0 || p.craft.surround != .none || d.mount == 2))
        || (!p.printedWall && (!p.stickers.isEmpty || p.craft.signature != 0 || p.craft.surround != .none))
        || !p.headline.isEmpty
        || !p.subtitle.isEmpty || (!p.printedWall && p.info != 0)
        || p.finish.hasOrnaments || d.border > 0 || (d.mount == 1 && !p.printedWall)
        || (p.digitMinimum > 0 && (!p.usesDigitBands || p.filledDigits))
        || (!p.printedWall && hasCaption)
        || needsStyleOverlay
    else {
      motionOverlay = nil
      lastOverlay = nil
      printCache.overlayDetail = nil
      return nil
    }
    let edge = min(6144, max(1024, Int((spread.longEdge * scale / 1024).rounded(.up)) * 1024))
    let tile = area != spread.bounds
    var key = p
    key.templates = nil
    // Floating maps are independent quads. Retain location metadata used by captions.
    if !p.printedWall {
      let names = p.atlas.names
      let places = p.atlas.cartography.places
      let assignments = p.atlas.cartography.assignments
      key.atlas = Atlas()
      key.atlas.shown = p.atlas.shown
      if p.atlas.shown {
        key.atlas.size = p.atlas.size
        key.atlas.angle = p.atlas.angle
        key.atlas.x = p.atlas.x
        key.atlas.y = p.atlas.y
      }
      key.atlas.names = names
      key.atlas.cartography.places = places
      key.atlas.cartography.assignments = assignments
    }
    if p.printedWall {
      // Metadata and card labels are separate quads. Only the count affects the corner seal.
      key.gap = 0
      key.jitter = 0
      key.variance = 0
      key.edits = [:]
      key.stickers = []
      key.info = spread.cards.count
      if d.mount != 2 { key.atlas = Atlas() }
      key.stock.overlap = 0
      key.stock.ratio = 1
      key.stock.warmth = 0
      key.decor.frameSize = 1
    }
    key.grade = Grade()
    key.autoLight = 0
    if key.craftOptions != nil {
      key.craft.liftShadows = 0
      key.craft.autoColor = 0
      key.craft.direction = 0
      key.craft.diffusion = 0
      key.craft.warmth = 0
      key.craft.grain = 0
    }
    key.slices = Slices()
    key.shadowBoost = nil
    key.followHDR = nil
    key.expand = 0
    key.hdrBalance = 0
    key.headroom = 0
    key.decor.light = 0
    if p.style != .gallery { key.decor.lights = 0 }
    key.decor.shadow = 0
    key.decor.lift = 0
    key.decor.softness = 0
    key.decor.texture = 0
    key.decor.strength = 0
    key.finish.preset = 0
    key.finish.strength = 0
    let fp: UInt64 = p.printedWall ? UInt64(spread.cards.count) : spreadFingerprint(spread)
    let factor = tile ? scale : Double(edge) / spread.longEdge
    // Keep the compact full-page overlay when the settled viewport replaces
    // its high-resolution tile. Re-entering a pan must not rebuild the page.
    let compact = !tile && edge <= 2048
    if let hit = compact ? motionOverlay : lastOverlay,
      hit.geometry == fp, hit.area == area, hit.scale == factor, hit.project == key {
      return (hit.texture, area)
    }
    let w = max(1, Int((area.width * factor).rounded()))
    let h = max(1, Int((area.height * factor).rounded()))
    let ticketKey =
      "ov/\(fp)/\(area.minX.bitPattern)_\(area.minY.bitPattern)_\(area.width.bitPattern)_\(area.height.bitPattern)_\(factor.bitPattern)/\(w)x\(h)"
    if let old = printCache.overlayDetail,
      old.key != ticketKey || old.matchProject != key
    {
      printCache.overlayDetail = nil
    }
    if max(w, h) > 2048, let refine {
      if let detail = printCache.overlayDetail, detail.key == ticketKey,
        detail.matchProject == key, let ready = detail.result
      {
        printCache.overlayDetail = nil
        let layer = try uploadPlatePixels(try ready.get())
        lastOverlay = Overlay(project: key, geometry: fp, area: area, scale: factor, texture: layer)
        return (layer, area)
      }
      if printCache.overlayDetail == nil {
        printCache.overlayDetail = PlateRefinement(
          kind: .overlay, key: ticketKey, matchProject: key, drawProject: p, spread: spread,
          area: area, factor: factor, width: w, height: h, notify: refine)
      }
      let compactFactor = 2048 / spread.longEdge
      if let hit = motionOverlay, hit.geometry == fp, hit.area == spread.bounds,
        hit.scale == compactFactor, hit.project == key
      {
        return (hit.texture, spread.bounds)
      }
      let cw = max(1, Int((spread.bounds.width * compactFactor).rounded()))
      let ch = max(1, Int((spread.bounds.height * compactFactor).rounded()))
      let compactLayer = try srgbPlateTexture(cw, ch) { ctx in
        ctx.scaleBy(x: compactFactor, y: compactFactor)
        ctx.translateBy(x: -spread.bounds.minX, y: -spread.bounds.minY)
        Press(c: ctx).paint(p, spread, compactFactor)
      }
      motionOverlay = Overlay(
        project: key, geometry: fp, area: spread.bounds, scale: compactFactor, texture: compactLayer)
      return (compactLayer, spread.bounds)
    }
    let layer = try srgbPlateTexture(w, h) { ctx in
      ctx.scaleBy(x: factor, y: factor)
      ctx.translateBy(x: -area.minX, y: -area.minY)
      Press(c: ctx).paint(p, spread, factor)
    }
    let entry = Overlay(project: key, geometry: fp, area: area, scale: factor, texture: layer)
    if compact { motionOverlay = entry } else { lastOverlay = entry }
    return (layer, area)
  }
}

extension Spread {
  // Keep the original page transform. Snap the overscan in screen pixels so
  // a short pan reuses the same wall print without losing detail at high zoom.
  func overlayArea(_ viewport: CGRect, _ scale: Double) -> CGRect {
    guard longEdge * scale > 6144 else { return bounds }
    let block = 512 / scale
    let x = floor(viewport.minX / block) * block
    let y = floor(viewport.minY / block) * block
    return CGRect(x: x, y: y, width: viewport.width + block, height: viewport.height + block)
  }
}

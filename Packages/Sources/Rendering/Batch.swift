import Composition
import Core
import CoreImage
import Foundation
import Media
import Metal

extension MetalStudio {
  static func mapExtent(_ box: CGRect, degrees: Double) -> CGRect {
    // Include the tape above the map and the outer frame shadow.
    let pad = min(box.width, box.height) * 0.16
    let local = box.offsetBy(dx: -box.midX, dy: -box.midY).insetBy(dx: -pad, dy: -pad)
    return local.applying(CGAffineTransform(rotationAngle: degrees * .pi / 180))
      .offsetBy(dx: box.midX, dy: box.midY)
  }
  func upload(_ src: CIImage, limit: Int) throws -> MTLTexture {
    try pool.upload(src, limit: limit)
  }
  func picture(_ a: Asset, _ src: Source?, _ limit: Int, _ required: Bool, _ hdr: Bool) throws
    -> MTLTexture
  {
    try pool.load(a, src, limit, required, required ? nil : invalidate, hdr: hdr)
  }
  func quads(
    _ p: Project, _ spread: Spread, _ sources: [UUID: Source], _ view: Viewport, _ width: Int,
    _ required: Bool, _ frames: [UUID: CIImage]
  ) throws -> [(Quad, MTLTexture)] {
    let d = p.decor
    let finishing = p.finish
    let autoEnabled = !view.bypass && p.needsMeter
    if autoEnabled {
      let visible = spread.cards.map(\.asset)
      if printCache.plan?.0 != visible { printCache.plan = (visible, GradePlan(visible)) }
    }
    let plan = autoEnabled ? printCache.plan?.1 : nil
    let grading = PhotoGrading(p, view, plan)
    let rect = view.rect
    let scale = CGFloat(width) / rect.width
    var batch: [(Quad, MTLTexture)] = []
    let lamp = Float(d.light * Double.pi / 180)
    let bg = p.assets.first { $0.id == d.background }
    var paper =
      try bg.map {
        try picture($0, sources[$0.id], Int(spread.size.width * scale), required, view.hdr)
      }
      ?? blank
    let ground = p.printedWall && bg == nil
    let wallTint =
      d.surface == .linen ? p.stock.linen : p.craft.tint[d.surface] ?? d.surface.color
    if ground {
      paper = try wallSurfaceTexture(d.surface, tint: wallTint, strength: d.texture)
    } else if bg == nil {
      switch p.style {
      case .film:
        let isLight = (finishing.filmStock ?? (d.film == 2 ? 3 : 0)) == 3 || d.film == 2
        if !finishing.filmGlow || isLight {
          paper = try wallSurfaceTexture(.washi, tint: isLight ? 0xf6f3ec : 0xe5e0d7, strength: 0.34)
        }
      case .gallery:
        paper = try wallSurfaceTexture(.gallery, tint: d.paper, strength: 0.28)
      case .book:
        let r = Double((d.paper >> 16) & 255), g = Double((d.paper >> 8) & 255), b = Double(d.paper & 255)
        let luma = 0.299 * r + 0.587 * g + 0.114 * b
        if luma >= 72 {
          paper = try wallSurfaceTexture(.washi, tint: d.paper, strength: 0.26)
        }
      case .calendar:
        let calBg = [0xf7f4ec, 0xd6e3df, 0x243946, 0xefdbcf][min(3, max(0, d.theme))]
        let tint = d.theme == 0 ? d.paper : calBg
        if d.theme != 2 {
          paper = try wallSurfaceTexture(.washi, tint: tint, strength: 0.24)
        }
      default: break
      }
    }
    var back = Quad(spread.bounds, rect, 0, paper)
    back.style = F4(-3, 0, 0, lamp)
    back.accent = rgb(p.style == .wall ? d.surface.color : d.paper)
    back.tone = F4(
      0,
      Float(
        finishing.lamps > 0
          ? Double(finishing.lamps) : max(1, Double(spread.cards.count).squareRoot().rounded())),
      0, Float(d.surface.index))
    if p.style == .calendar && d.theme > 0 {
      back.accent = rgb([0xf7f4ec, 0xd6e3df, 0x243946, 0xefdbcf][min(3, d.theme)])
    }
    if p.style == .film && finishing.filmGlow && (finishing.filmStock ?? (d.film == 2 ? 3 : 0)) != 3 && d.film != 2 {
      back.accent = rgb(0xf8f3e6)
    }
    back.stock = F4(
      0, p.style == .film && finishing.filmGlow ? 1 : 0, 0, 0)
    back.grade = F4(
      Float(d.texture), bg == nil ? 0 : Float(d.mix), 0, Float(d.strength))
    let usesSurfaceTile = ground || (bg == nil && paper !== blank)
    if usesSurfaceTile {
      back.accent = rgb(ground ? wallTint : d.paper)
      let long = max(1.0, max(spread.size.width, spread.size.height))
      let span: Float = 4000 / 320
      back.aperture = F4(
        Float(spread.size.width / long) * span, Float(spread.size.height / long) * span,
        ground ? Float(p.stock.vignette) : 0, 1)
    }
    batch.append((back, paper))
    // A moving viewport reuses a single full-page plate. On settle the normal
    // high resolution tile path takes over, independent of the export path.
    let moving = view.interacting && !required
    let drafting = moving && view.adjustingLayout
    let gallery = drafting && p.style == .gallery
    let compact = gallery || (drafting && p.style == .film)
    let plateScale = moving ? (compact ? 1024.0 : 2048.0) / spread.longEdge : scale
    let plateRefine: (@Sendable () -> Void)? =
      view.revision != nil && !required && !moving ? invalidate : nil
    let printArea =
      required
      ? (spread.longEdge * scale > 6144 ? rect : spread.bounds) : spread.overlayArea(rect, plateScale)
    var baseScene = spread
    var baseStyle = p
    if gallery {
      // The architectural backdrop is independent of spacing. Frames are
      // placed below each aperture using the current card geometry instead.
      baseScene.cards = []
      baseStyle.gap = 0
    }
    let clip = spread.bounds.intersection(rect)
    let plateArea = compact && !clip.isEmpty ? clip : printArea
    if let (under, underArea) = try underlay(
      baseStyle, baseScene, plateScale, plateArea, refine: plateRefine)
    {
      var uq = Quad(underArea, rect, 0, under)
      uq.style.x = -1
      uq.accent.w = 1
      batch.append((uq, under))
    }
    for rope in spread.ropes {
      var q = Quad(rope.insetBy(dx: 0, dy: -rope.height * 0.18), rect, 0, blank)
      q.style.x = -6
      q.stock.z = p.finish.minimal && !p.decor.depth ? 1 : 0
      batch.append((q, blank))
    }
    func appendMap(_ box: CGRect) throws {
      guard rect.intersects(Self.mapExtent(box, degrees: p.atlas.angle)) else { return }
      let layer = try mapLayer(
        p, box, scale, preview: !required, adjusting: view.editingMap || moving,
        refine: view.revision != nil && !required && !moving ? invalidate : nil)
      let mapPad = min(box.width, box.height) * Self.mapShadowPadRatio
      var map = Quad(box.insetBy(dx: -mapPad, dy: -mapPad), rect, p.atlas.angle * .pi / 180, layer)
      map.style.x = -1
      map.finish.w = 1
      map.accent.w = 1
      batch.append((map, layer))
      if p.printedWall && ![MapLook.clean, .radar].contains(p.atlas.cartography.look)
        && !(p.atlas.cartography.frame && p.atlas.cartography.borderStyle == 3)
      {
        batch.append(try mapMount(box, rect, scale, p.atlas.angle * .pi / 180, p.atlas))
      }
    }
    let mapRect = spread.mapRect(p)
    if mapRect == nil {
      printCache.map = nil
      printCache.detail = nil
    }
    if let box = spread.mapBox { try appendMap(box) }
    let videoUpload = try frames.isEmpty ? nil : pool.beginUpload()
    for (slot, card) in spread.cards.enumerated() {
      let b = card.box
      let e = card.edit
      let a = card.asset
      let ax = abs(cos(card.rotation))
      let ay = abs(sin(card.rotation))
      let padX = (ax * b.width + ay * b.height) * 0.69
      let padY = (ax * b.height + ay * b.width) * 0.69
      guard
        abs(b.midX - rect.midX) < padX + rect.width * 0.5
          && abs(b.midY - rect.midY) < padY + rect.height * 0.5
      else { continue }
      // The large quad includes shadow and hardware. Test the actual photo aperture on
      // both sets of axes before requesting a high-resolution texture for a neighbouring card.
      if gallery { batch.append(try galleryPreview(card, p, rect)) }
      let isSlide = p.style == .film && d.film == 2
      let isGallery = p.style == .gallery
      let isZineInset = p.style == .book && card.tapeVariant == 1
      let cardBox = isSlide
        ? SlideGeometry.aperture(b)
        : isGallery
          ? GalleryStudio.apertureRect(for: b, p)
          : isZineInset ? ZineStudio.insetRect(for: b) : b
      let ratio = Double(max(1, a.width)) / Double(max(1, a.height))
      let rim = [
        0.0, 0.025, 0.065, 0.054, 0.054, 0.054, 0.054, 0.105, 0.054, 0.054, 0.054, 0.054, 0.054,
        0.054, 0.054, 0.054, 0.054, 0.026,
      ][card.frame.index]
      let border = min(0.42 * min(cardBox.width, cardBox.height), rim * cardBox.height * d.frameSize)
      let opening =
        p.printedWall
        ? PaperGeometry(card.frame, scale: d.frameSize).aperture(cardBox.size)
        : CGRect(origin: .zero, size: cardBox.size).insetBy(dx: border, dy: border)
      let shiftY = opening.midY - cardBox.height / 2
      let dx = rect.midX - cardBox.midX + sin(card.rotation) * shiftY
      let dy = rect.midY - cardBox.midY - cos(card.rotation) * shiftY
      let hw = opening.width * 0.5 + 1 / scale
      let hh = opening.height * 0.5 + 1 / scale
      let localX = abs(cos(card.rotation) * dx + sin(card.rotation) * dy)
      let localY = abs(cos(card.rotation) * dy - sin(card.rotation) * dx)
      let samplesPhoto =
        abs(dx) < ax * hw + ay * hh + rect.width / 2
        && abs(dy) < ay * hw + ax * hh + rect.height / 2
        && localX < hw + (ax * rect.width + ay * rect.height) / 2
        && localY < hh + (ay * rect.width + ax * rect.height) / 2
      let demand = Int(
        max(opening.width * max(1, 1 / ratio), opening.height * max(1, ratio)) * scale * e.zoom)
      let limit = min(view.quality, max(1, moving && view.adaptiveMotion ? demand * 3 / 4 : demand))
      let image =
        try samplesPhoto
        ? (playback[a.id] ?? frames[a.id].map { try pool.upload($0, limit: limit, batch: videoUpload) }
          ?? picture(a, sources[a.id], limit, required, view.hdr)) : blank
      if p.printedWall {
        // Keep the material level stable during camera motion. Photo demand
        // and aperture antialiasing still use the actual drawable density.
        let materialScale = moving ? min(scale, 4096 / spread.longEdge) : scale
        // Pass 1: Authentic CoreGraphics paper/frame backing + asymmetric curl/drop shadow
        if let backTex = try wallFrameBacking(
          card: card, p: p, scale: materialScale, export: required, moving: moving, drafting: drafting)
        {
          let pad = min(b.width, b.height) * WallFramePlates.padRatio
          var bq = Quad(b.insetBy(dx: -pad, dy: -pad), rect, card.rotation, backTex)
          bq.style.x = -1
          bq.accent = F4(1, 1, 1, 1)
          bq.finish.w = 1
          batch.append((bq, backTex))
        }
        // Pass 2: Pure GPU HDR/SDR photo opening (zero plastic shader, zero double shadow)
        let ox = opening.midX - b.width * 0.5
        let oy = opening.midY - b.height * 0.5
        let wx = b.midX + ox * cos(card.rotation) - oy * sin(card.rotation)
        let wy = b.midY + ox * sin(card.rotation) + oy * cos(card.rotation)
        let photoBox = CGRect(
          x: wx - opening.width * 0.5, y: wy - opening.height * 0.5,
          width: opening.width, height: opening.height)
        var q = Quad(photoBox, rect, card.rotation, image)
        // Mip dimensions may round differently. Use the source aspect for a matching opening.
        if p.aspect == 0 && abs(opening.width / opening.height - ratio) < 1e-7 {
          q.axes.z = q.axes.w
        }
        q.style = F4(card.frame == .arch ? 3 : 0, 0, 0, lamp - Float(card.rotation))
        q.crop = F4(Float(e.cropX), Float(e.cropY), Float(e.zoom), 0)
        q.aperture = F4(0, 0, 1, 1)
        q.effects = F4.zero
        let instantR = card.frame == .instant
          ? Float(0.007 * min(b.width, b.height) / max(1, min(opening.width, opening.height)))
          : 0
        let edgeAA = 1 + Float(2.5 / max(1, scale * min(opening.width, opening.height)))
        q.finish = F4(instantR, 0, 0, edgeAA)
        q.optics = F4(0, 0, 0, 0)
        q.accent = rgb(d.tint, view.selection.contains(a.id) ? 1 : 0)
        q.paper.x = 0
        grading.apply(to: &q, asset: a, local: e.grade)
        batch.append((q, image))
        // Pass 3: Recessed aperture inner drop shadow + whisper-subtle curved paper sheen
        // (skip sub-pixel 2% sheen on tiny < 96px overview cards to keep 1,000-photo walls silky 60fps; always draw on zoom & export)
        if required || max(b.width, b.height) * scale >= 96,
          let frontTex = try wallFrameOverlay(
            card: card, p: p, scale: materialScale, export: required, moving: moving, drafting: drafting)
        {
          var fq = Quad(b, rect, card.rotation, frontTex)
          fq.style.x = -1
          fq.accent = F4(1, 1, 1, 1)
          fq.finish.w = 1
          batch.append((fq, frontTex))
        }
        // Pass 4: Postcard stamp, Photo Info imprint, and Classic/Minimal/3D PBR fasteners
        try printDetails(card, p, opening, rect, materialScale, &batch)
        continue
      }
      var q = Quad(cardBox, rect, card.rotation, image)
      let nativeFilm = p.style == .film && d.film != 3
      if p.aspect == 0 && (isGallery || nativeFilm) { q.axes.z = q.axes.w }
      let useWallCardChrome = p.style == .wall
      q.style = F4(
        useWallCardChrome ? Float(card.frame.index) : 0,
        useWallCardChrome ? Float(card.pin.index) : 0,
        d.depth ? 1 : 0, lamp - Float(card.rotation)
      )
      q.crop = F4(Float(e.cropX), Float(e.cropY), Float(e.zoom), Float(border / cardBox.height))
      let minimal = p.style == .minimal
      q.effects = F4(
        minimal ? Float(finishing.feather) : 0, minimal ? Float(finishing.blur) : 0,
        minimal ? Float(finishing.outline) : 0, 0)
      q.stroke = rgb(finishing.outlineColor)
      q.stock = F4(
        Float(finishing.fastening == 4 ? slot % 3 : finishing.fastening), finishing.dx ? 1 : 0,
        p.style == .wall && finishing.minimal ? 1 : 0, 0)
      let radius = d.shape == 2 ? 0.5 : d.shape == 1 ? max(0.035, d.radius) : 0
      q.finish = F4(Float(radius), Float(d.shape), 0, 1.38)
      // Adjacent rectangles share a raster edge. Two independently blended
      // half-covered pixels would expose the background along every join.
      if minimal && p.gap == 0 && radius == 0 && card.rotation == 0 && finishing.feather == 0 {
        q.finish.w = 1
        q.effects.w = 1
      }
      let cardShadow = (p.style == .minimal || p.style == .film || p.style == .gallery || p.style == .book || p.style == .calendar) ? 0 : d.shadow
      q.optics = F4(
        Float(cardShadow), Float(d.lift), Float(d.softness),
        0)
      q.accent = rgb(d.tint, view.selection.contains(a.id) ? 1 : 0)
      q.paper.x = d.perforated ? (p.style == .film && d.vertical ? 2 : 1) : 0
      grading.apply(to: &q, asset: a, local: e.grade)
      batch.append((q, image))
    }
    if let videoUpload { try pool.finishUpload(videoUpload) }
    var overlayProject = p
    if let fill = try posterPhoto(p, spread, sources, view, scale, required) {
      batch.append(fill)
      overlayProject.decor.digits = ""
    }
    if let (layer, layerArea) = try overlay(
      overlayProject, spread, plateScale, plateArea, refine: plateRefine)
    {
      var q = Quad(layerArea, rect, 0, layer)
      q.style.x = -1
      q.accent.w = 1
      batch.append((q, layer))
    }
    if spread.mapBox == nil, let box = mapRect {
      try appendMap(box)
      if let trim = try trimAboveMap(p, spread, plateScale, printArea) {
        var q = Quad(printArea, rect, 0, trim)
        q.style.x = -1
        q.accent.w = 1
        batch.append((q, trim))
      }
    } else { printCache.trim = nil }
    if p.printedWall {
      batch += try illustrations(p, spread, rect, scale)
    } else if !printCache.art.isEmpty {
      printCache.art.removeAll(keepingCapacity: true)
    }
    if let atm = try atmosphereTextures(p, spread.size) {
      var shadow = Quad(spread.bounds, rect, 0, atm.shadow)
      shadow.style = F4(-5, 0, 0, 0)
      shadow.grade = F4(Float(d.strength), Float(p.craft.grain), Float(p.craft.warmth), 0)
      batch.append((shadow, atm.shadow))
      var light = Quad(spread.bounds, rect, 0, atm.light)
      light.style = F4(-8, 0, 0, 0)
      light.grade = F4(Float(d.strength), Float(p.craft.grain), Float(p.craft.warmth), 0)
      batch.append((light, atm.light))
    }
    printCache.detail?.start()
    printCache.underlayDetail?.start()
    printCache.overlayDetail?.start()
    return batch
  }
}

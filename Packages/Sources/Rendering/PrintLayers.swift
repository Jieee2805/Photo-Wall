import Composition
import Core
import CoreGraphics
import Foundation
import Metal

/// Owned by one serial MetalStudio. The bundled sprites contain no photos or text from a project.
final class PrintCache {
  let shared = TextureBudget.shared.details
  var art = [UUID: (model: Sticker, edge: Int, texture: MTLTexture)]()
  var plan: ([Asset], GradePlan)?
  var trim: (Project, CGRect, Double, MTLTexture)?
  var map: (Project, Int, Bool, MTLTexture)?
  let geography = AtlasBackdrop()
  var detail: MapRefinement?
  var underlayDetail: PlateRefinement?
  var overlayDetail: PlateRefinement?

}
extension MetalStudio {
  package func prepareStock(_ p: Project, _ scene: Spread, _ scale: Double, _ viewport: CGRect)
    throws
  {
    guard p.printedWall else { return }
    if p.decor.background == nil {
      let wallTint =
        p.decor.surface == .linen
        ? p.stock.linen : p.craft.tint[p.decor.surface] ?? p.decor.surface.color
      _ = try wallSurfaceTexture(p.decor.surface, tint: wallTint, strength: p.decor.texture)
    }
    _ = try atmosphereTextures(p, scene.size)
    for card in scene.cards {
      let size = min(card.box.width, card.box.height)
      guard card.intersects(viewport.insetBy(dx: -size * 0.25, dy: -size * 0.25)) else { continue }
      _ = try wallFrameBacking(card: card, p: p, scale: scale, export: false)
      _ = try wallFrameOverlay(card: card, p: p, scale: scale, export: false)
      if p.decor.depth && PBRFastenerStudio.supports3D(card.pin) {
        let variant = Int((p.seed &+ UInt64(card.asset.id.uuid.0)) % 4)
        let anchors = card.anchors(p)
        for (index, _) in anchors.enumerated() {
          let isClamp = card.pin == .peg || card.pin == .clip
          let turn = isClamp ? card.hardwareTurn(p, index) : 0
          let ratio = Self.pbrSizeRatio(card.pin)
          let spriteSide =
            size * ratio
            * (isClamp ? PBRFastenerStudio.clampSpriteScale : PBRFastenerStudio.pinSpriteScale)
          _ = try pbrFastenerTexture(
            pin: card.pin, lightAngle: p.decor.light - (card.rotation + turn) * 180 / .pi,
            tintHex: card.tapeColor, projectedPx: spriteSide * scale, variant: variant)
        }
      } else if card.pin != .none {
        let minimal = p.finish.minimal && !p.decor.depth
        let localLight = p.decor.light - card.rotation * 180 / .pi
        _ = try warmFastenerPlate(
          card.pin, minimal: minimal, lightAngle: localLight, colorHex: card.tapeColor,
          projected: size * scale, seed: UInt32(truncatingIfNeeded: p.seed ^ UInt64(card.asset.id.uuid.0)))
      }
      if card.frame == .post { _ = try postalCorner(p.craft, size * scale) }
    }
    if !p.stickers.isEmpty { _ = try illustrations(p, scene, viewport, scale) }
    _ = try overlay(p, scene, scale, scene.overlayArea(viewport, scale))
    if let box = scene.mapBox {
      let frosted = p.atlas.cartography.look == .instant
      let isDark = p.atlas.theme == 3
      let tapeHex = frosted ? 0xece6d6 : isDark ? 0xaec0ce : p.atlas.theme == 2 ? 0xd3b68e : 0xdfd2b8
      _ = try tapePlate(
        colorHex: tapeHex, frosted: frosted, minimal: false,
        projected: min(box.width, box.height) * 0.34 * scale, seed: 0x4a70)
      _ = try mapLayer(p, box, scale, preview: true)
    } else {
      printCache.map = nil
    }
  }
  private func warmFastenerPlate(
    _ pin: Pin, minimal: Bool, lightAngle: Double, colorHex: Int, projected: Double, seed: UInt32
  ) throws -> MTLTexture? {
    switch pin {
    case .none: return nil
    case .washi: return try tapePlate(colorHex: colorHex, frosted: false, minimal: minimal, projected: projected * 0.42, seed: seed % 4)
    case .tape: return try tapePlate(colorHex: 0xf4f2ec, frosted: true, minimal: minimal, projected: projected * 0.40, seed: 0)
    case .brass, .cork, .push, .map, .nail:
      let padFactor: Double = (pin == .map || pin == .nail) ? 6.8 : 4.6
      return try pinPlate(pin, minimal: minimal, lightAngle: lightAngle, tintHex: colorHex, projected: projected * Self.pbrSizeRatio(pin) * padFactor)
    case .peg, .clip:
      return try clampPlate(peg: pin == .peg, minimal: minimal, lightAngle: lightAngle, projected: projected * Self.pbrSizeRatio(pin) * 4.2)
    case .wire:
      return try wirePlate(minimal: minimal, lightAngle: lightAngle, projected: projected * 0.095 * 4.2)
    case .magnet:
      return try magnetPlate(minimal: minimal, lightAngle: lightAngle, projected: projected * 0.052 * 4.2)
    case .fold:
      return try foldPlate(colorHex: colorHex, minimal: minimal, mirror: false, projected: projected * 0.42)
    case .corner:
      return try cornerPlate(corner: 0, colorHex: colorHex, minimal: minimal, lightAngle: lightAngle, projected: projected * 0.22)
    }
  }
  private func quantAngle(_ deg: Double) -> Int {
    ((Int((deg / 15.0).rounded()) * 15) % 360 + 360) % 360
  }
  private func plateLevel(_ projected: Double, minEdge: Int = 128, maxEdge: Int = 1024) -> Int {
    let levels = [128, 256, 512, 1024]
    let pick = levels.first { Double($0) >= projected * 1.35 } ?? maxEdge
    return max(minEdge, min(maxEdge, pick))
  }
  private func tapePlate(
    colorHex: Int, frosted: Bool, minimal: Bool, projected: Double, seed: UInt32
  ) throws -> MTLTexture {
    let w = plateLevel(projected, minEdge: 256, maxEdge: 1024)
    let h = max(96, Int((Double(w) * 0.42).rounded()))
    let patSeed = frosted ? 0 : (seed % 4)
    let key = "demoTape/\(frosted ? 1 : 0)/\(minimal ? 1 : 0)/\(colorHex)/\(patSeed)/\(w)x\(h)" as NSString
    if let hit = printCache.shared.object(forKey: key) { return hit.item }
    let t = try inkTexture(w, h) { press in
      WallFastenerPlates.drawTape(
        in: press.c, size: CGSize(width: w, height: h),
        width: CGFloat(w) * 0.76, height: CGFloat(h) * 0.48,
        colorHex: colorHex, frosted: frosted, minimal: minimal, seed: patSeed &+ 17)
    }
    printCache.shared.setObject(Texture(t), forKey: key, cost: t.allocatedSize)
    return t
  }
  private func pinPlate(
    _ pin: Pin, minimal: Bool, lightAngle: Double, tintHex: Int, projected: Double
  ) throws -> MTLTexture {
    let padFactor: Double = (pin == .map || pin == .nail) ? 6.8 : 4.6
    let side = plateLevel(projected, minEdge: 128, maxEdge: 512)
    let qa = quantAngle(lightAngle)
    let colorKey = pin == .map ? tintHex : 0
    let key = "demoPin/\(pin.index)/\(minimal ? 1 : 0)/\(qa)/\(colorKey)/\(side)" as NSString
    if let hit = printCache.shared.object(forKey: key) { return hit.item }
    let t = try inkTexture(side, side) { press in
      WallFastenerPlates.drawPin(
        in: press.c, size: CGSize(width: side, height: side), pin: pin,
        radius: CGFloat(side) / CGFloat(padFactor), lightAngleDeg: Double(qa), tintHex: tintHex,
        minimal: minimal, seed: UInt32(pin.index * 97 + 13))
    }
    printCache.shared.setObject(Texture(t), forKey: key, cost: t.allocatedSize)
    return t
  }
  private func clampPlate(
    peg: Bool, minimal: Bool, lightAngle: Double, projected: Double
  ) throws -> MTLTexture {
    let side = plateLevel(projected, minEdge: 192, maxEdge: 768)
    let qa = quantAngle(lightAngle)
    let key = "demoClamp/\(peg ? 1 : 0)/\(minimal ? 1 : 0)/\(qa)/\(side)" as NSString
    if let hit = printCache.shared.object(forKey: key) { return hit.item }
    let t = try inkTexture(side, side) { press in
      WallFastenerPlates.drawClamp(
        in: press.c, size: CGSize(width: side, height: side), peg: peg,
        unit: CGFloat(side) / 4.2, lightAngleDeg: Double(qa), minimal: minimal, seed: peg ? 101 : 202)
    }
    printCache.shared.setObject(Texture(t), forKey: key, cost: t.allocatedSize)
    return t
  }
  private func wirePlate(minimal: Bool, lightAngle: Double, projected: Double) throws -> MTLTexture {
    let side = plateLevel(projected, minEdge: 192, maxEdge: 512)
    let qa = quantAngle(lightAngle)
    let key = "demoWire/\(minimal ? 1 : 0)/\(qa)/\(side)" as NSString
    if let hit = printCache.shared.object(forKey: key) { return hit.item }
    let t = try inkTexture(side, side) { press in
      WallFastenerPlates.drawWirePaperclip(
        in: press.c, size: CGSize(width: side, height: side), unit: CGFloat(side) / 4.2,
        lightAngleDeg: Double(qa), minimal: minimal)
    }
    printCache.shared.setObject(Texture(t), forKey: key, cost: t.allocatedSize)
    return t
  }
  private func magnetPlate(minimal: Bool, lightAngle: Double, projected: Double) throws -> MTLTexture {
    let side = plateLevel(projected, minEdge: 128, maxEdge: 512)
    let qa = quantAngle(lightAngle)
    let key = "demoMagnet/\(minimal ? 1 : 0)/\(qa)/\(side)" as NSString
    if let hit = printCache.shared.object(forKey: key) { return hit.item }
    let t = try inkTexture(side, side) { press in
      WallFastenerPlates.drawEnamelMagnet(
        in: press.c, size: CGSize(width: side, height: side), radius: CGFloat(side) / 4.2,
        lightAngleDeg: Double(qa), minimal: minimal)
    }
    printCache.shared.setObject(Texture(t), forKey: key, cost: t.allocatedSize)
    return t
  }
  private func foldPlate(colorHex: Int, minimal: Bool, mirror: Bool, projected: Double) throws -> MTLTexture {
    let side = plateLevel(projected, minEdge: 192, maxEdge: 768)
    let key = "demoFold/\(minimal ? 1 : 0)/\(mirror ? 1 : 0)/\(colorHex)/\(side)" as NSString
    if let hit = printCache.shared.object(forKey: key) { return hit.item }
    let t = try inkTexture(side, side) { press in
      let th = CGFloat(side) * 0.72
      let tw = th * 0.36
      WallFastenerPlates.drawFoldedTape(
        in: press.c, size: CGSize(width: side, height: side), width: tw, height: th,
        colorHex: colorHex, minimal: minimal, mirror: mirror)
    }
    printCache.shared.setObject(Texture(t), forKey: key, cost: t.allocatedSize)
    return t
  }
  private func cornerPlate(
    corner: Int, colorHex: Int, minimal: Bool, lightAngle: Double, projected: Double
  ) throws -> MTLTexture {
    let side = plateLevel(projected, minEdge: 128, maxEdge: 512)
    let qa = quantAngle(lightAngle)
    let key = "demoCorner/\(corner)/\(minimal ? 1 : 0)/\(qa)/\(colorHex)/\(side)" as NSString
    if let hit = printCache.shared.object(forKey: key) { return hit.item }
    let t = try inkTexture(side, side) { press in
      WallFastenerPlates.drawPhotoCorner(
        in: press.c, size: CGFloat(side), corner: corner, colorHex: colorHex,
        lightAngleDeg: Double(qa), minimal: minimal, seed: UInt32(corner * 31 + 7))
    }
    printCache.shared.setObject(Texture(t), forKey: key, cost: t.allocatedSize)
    return t
  }
  static let mapShadowPadRatio: Double = 0.055

  func mapMount(
    _ box: CGRect, _ view: CGRect, _ scale: Double, _ angle: Double, _ atlas: Atlas
  ) throws -> (Quad, MTLTexture) {
    let look = atlas.cartography.look
    let frosted = look == .instant
    let isDark = atlas.theme == 3
    let tapeHex = frosted ? 0xece6d6 : isDark ? 0xaec0ce : atlas.theme == 2 ? 0xd3b68e : 0xdfd2b8
    let short = min(box.width, box.height)
    let tw = min(box.width * 0.24, short * 0.34) * (frosted ? 0.94 : 1.0)
    let th = short * 0.062 * (frosted ? 0.88 : 1.0)
    let quadW = tw / 0.76
    let quadH = th / 0.48
    let tape = try tapePlate(
      colorHex: tapeHex, frosted: frosted, minimal: false,
      projected: quadW * scale, seed: 0x4a70)
    let distance = box.height / 2 + th * 0.14
    let center = CGPoint(x: box.midX + sin(angle) * distance, y: box.midY - cos(angle) * distance)
    let rect = CGRect(
      x: center.x - quadW / 2, y: center.y - quadH / 2, width: quadW, height: quadH)
    let tilt = (look == .classic ? 0.0 : frosted ? 1.4 : -1.2) * .pi / 180.0
    var quad = Quad(rect, view, angle + tilt, tape)
    quad.style.x = -1
    quad.accent.w = 1
    return (quad, tape)
  }
  func mapLayer(
    _ p: Project, _ box: CGRect, _ scale: Double, preview: Bool, adjusting: Bool = false,
    refine: (@Sendable () -> Void)? = nil
  ) throws -> MTLTexture {
    // Reuse the highest resident level while panning or zooming. The final
    // settled viewport can upgrade it. Never resample an export from a preview.
    let demand = Int(ceil(box.width * scale / 512)) * 512
    let level = preview && adjusting ? min(1024, max(640, Int(ceil(box.width * scale / 128)) * 128)) : max(preview ? 1024 : 512, min(4096, demand))
    var key = Project()
    key.style = p.style
    key.assets = p.visible
    key.atlas = p.atlas
    key.wallLayoutVersion = p.wallLayoutVersion
    key.stock.ratio = max(0.3, min(4, box.width / max(1, box.height)))
    key.stock.overlap = p.stock.overlap
    key.atlas.size = 1
    key.atlas.x = 0.5
    key.atlas.y = 0.5
    key.atlas.angle = 0
    if printCache.detail?.key != key { printCache.detail = nil }
    let resident = printCache.map.flatMap { previous in
      previous.2 == preview && previous.0 == key ? previous : nil
    }
    if let (_, n, _, t) = resident, n == level || (preview && (adjusting || n > level)) {
      return t
    }
    let target: Int
    let pixels: PlatePixels
    if preview, !adjusting, level > 1024, let refine {
      if let detail = printCache.detail, detail.level >= level, let ready = detail.result {
        printCache.detail = nil
        target = detail.level
        pixels = try ready.get()
      } else {
        if (printCache.detail?.level ?? 0) < level {
          printCache.detail = MapRefinement(key: key, level: level, notify: refine)
        }
        if let resident { return resident.3 }
        target = 1024
        pixels = try Self.mapPixels(key, target, cache: printCache.geography)
      }
    } else {
      target = level
      pixels = try Self.mapPixels(key, level, cache: preview ? printCache.geography : nil)
    }
    let texture = try uploadPlatePixels(pixels)
    printCache.map = (key, target, preview, texture)
    return texture
  }

  static func mapPixels(_ key: Project, _ level: Int, cache: AtlasBackdrop?) throws -> PlatePixels {
    let ratio = key.stock.ratio
    let padRatioW = min(1.0, 1.0 / ratio) * Self.mapShadowPadRatio
    let mapW = Double(level) / (1.0 + 2.0 * padRatioW)
    let padPx = (Double(level) - mapW) * 0.5
    let mapH = mapW / ratio
    let texH = max(8, Int((mapH + 2.0 * padPx).rounded()))
    guard let srgbCtx = PlateBitmap.make(level, texH) else { throw StudioError("无法创建印刷贴图") }
    srgbCtx.translateBy(x: 0, y: Double(texH))
    srgbCtx.scaleBy(x: 1, y: -1)
    let pixels = Self.drawingLock.withLock { () -> PlatePixels? in
      srgbCtx.translateBy(x: padPx, y: padPx)
      Press(c: srgbCtx).map(key, CGSize(width: mapW, height: mapH), withShadow: true, cache: cache)
      return PlateBitmap.copyPixels(srgbCtx)
    }
    guard let pixels else { throw StudioError("无法生成印刷贴图") }
    return pixels
  }

  // Concurrent sRGB plate painting across studios reproduced stripes in the
  // transparent parts of map layers. Only guard the offscreen paint callback.
  // Cache hits, GPU upload and presentation stay outside.
  static let drawingLock = NSLock()

  /// Composite in sRGB (1:1 HTML5 Canvas 2D alpha blending) and upload directly as
  /// premultiplied `.rgba8Unorm`; Studio.msl converts to linear Display P3 on the GPU.
  func srgbPlateTexture(_ w: Int, _ h: Int, _ paint: (CGContext) -> Void) throws -> MTLTexture {
    guard let srgbCtx = PlateBitmap.make(w, h) else { throw StudioError("无法创建印刷贴图") }
    srgbCtx.translateBy(x: 0, y: Double(h))
    srgbCtx.scaleBy(x: 1, y: -1)
    Self.drawingLock.withLock {
      paint(srgbCtx)
      srgbCtx.flush()
    }
    guard let bytes = srgbCtx.data else { throw StudioError("无法生成印刷贴图") }
    let desc = MTLTextureDescriptor.texture2DDescriptor(
      pixelFormat: .rgba8Unorm, width: w, height: h, mipmapped: false)
    desc.storageMode = .shared
    desc.usage = .shaderRead
    guard let tex = device.makeTexture(descriptor: desc) else { throw StudioError("无法创建印刷贴图") }
    withExtendedLifetime(srgbCtx) {
      tex.replace(
        region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0,
        withBytes: bytes, bytesPerRow: srgbCtx.bytesPerRow)
    }
    return tex
  }
  /// Upload owned premultiplied sRGB RGBA8 plate pixels directly to GPU `.rgba8Unorm`.
  func uploadPlatePixels(_ pixels: PlatePixels) throws -> MTLTexture {
    let desc = MTLTextureDescriptor.texture2DDescriptor(
      pixelFormat: .rgba8Unorm, width: pixels.width, height: pixels.height, mipmapped: false)
    desc.storageMode = .shared
    desc.usage = .shaderRead
    guard let tex = device.makeTexture(descriptor: desc) else { throw StudioError("无法创建印刷贴图") }
    pixels.bytes.withUnsafeBytes { raw in
      guard let base = raw.baseAddress else { return }
      tex.replace(
        region: MTLRegionMake2D(0, 0, pixels.width, pixels.height), mipmapLevel: 0,
        withBytes: base, bytesPerRow: pixels.bytesPerRow)
    }
    return tex
  }
  /// Upload an already-composited sRGB CGImage directly as premultiplied `.rgba8Unorm`.
  func uploadSRGBCGImage(_ image: CGImage) throws -> MTLTexture {
    let w = image.width
    let h = image.height
    guard let srgbCtx = PlateBitmap.make(w, h) else { throw StudioError("无法创建印刷贴图") }
    Self.drawingLock.withLock {
      srgbCtx.setBlendMode(.copy)
      srgbCtx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
      srgbCtx.flush()
    }
    guard let bytes = srgbCtx.data else { throw StudioError("无法生成印刷贴图") }
    let desc = MTLTextureDescriptor.texture2DDescriptor(
      pixelFormat: .rgba8Unorm, width: w, height: h, mipmapped: false)
    desc.storageMode = .shared
    desc.usage = .shaderRead
    guard let tex = device.makeTexture(descriptor: desc) else { throw StudioError("无法创建印刷贴图") }
    withExtendedLifetime(srgbCtx) {
      tex.replace(
        region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0,
        withBytes: bytes, bytesPerRow: srgbCtx.bytesPerRow)
    }
    return tex
  }
  /// Write 16-bit premultiplied linear Display P3 bytes directly to GPU with zero shadow/dark-frame banding.
  func linear16Texture(_ w: Int, _ h: Int, _ paint: (CGContext) -> Void) throws -> MTLTexture {
    let desc = MTLTextureDescriptor.texture2DDescriptor(
      pixelFormat: .rgba16Unorm, width: w, height: h, mipmapped: false)
    desc.storageMode = .shared
    desc.usage = .shaderRead
    let bitmapInfo = CGBitmapInfo.byteOrder16Little.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
    guard let tex = device.makeTexture(descriptor: desc),
      let ctx = CGContext(
        data: nil, width: w, height: h, bitsPerComponent: 16, bytesPerRow: w * 8,
        space: CGColorSpace(name: CGColorSpace.linearDisplayP3)!,
        bitmapInfo: bitmapInfo), let bytes = ctx.data
    else { throw StudioError("无法创建装裱贴图") }
    ctx.clear(CGRect(x: 0, y: 0, width: w, height: h))
    ctx.translateBy(x: 0, y: Double(h))
    ctx.scaleBy(x: 1, y: -1)
    Self.drawingLock.withLock {
      paint(ctx)
      ctx.flush()
    }
    withExtendedLifetime(ctx) {
      tex.replace(
        region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: bytes, bytesPerRow: w * 8)
    }
    return tex
  }
  private func wallFrameLevel(_ projected: Double, export: Bool, maxInteractive: Int = 1280) -> Int {
    let levels = export ? [256, 512, 1024, 1536, 2048] : [128, 256, 512, 1024, maxInteractive]
    return levels.first { Double($0) >= projected * 1.12 } ?? (export ? 2048 : maxInteractive)
  }
  private func wallFrameKey(
    card: Card, p: Project, scale: Double, export: Bool, isOverlay: Bool
  ) -> (WallFramePlates.Key, Double) {
    let b = card.box
    let d = p.decor
    let minimal = p.finish.minimal && !d.depth
    let aspect = b.width / max(1, b.height)
    let aspectBucket = max(20, min(500, Int((aspect * 100.0).rounded())))
    let bucketAspect = Double(aspectBucket) / 100.0
    let padRatio = isOverlay ? 0.0 : WallFramePlates.padRatio
    let projected = max(b.width, b.height) * (1 + 2 * padRatio) * scale
    let level = wallFrameLevel(projected, export: export, maxInteractive: isOverlay ? 1024 : 1280)
    let lightBucket = quantAngle(d.light - card.rotation * 180 / .pi)
    let shadowBucket = Int((max(0, min(1, d.shadow)) * 20).rounded())
    let liftBucket = Int((max(0, min(1, d.lift)) * 20).rounded())
    let softBucket = Int((max(0, min(1, d.softness)) * 20).rounded())
    let warmBucket = Int((max(0, min(1, p.stock.warmth)) * 8).rounded())
    let borderBucket = Int((max(0.3, min(2.2, d.frameSize)) * 40).rounded())
    let variant = Int((p.seed ^ UInt64(card.asset.id.uuid.0)) % 4)
    let key = WallFramePlates.Key(
      frame: card.frame,
      minimal: minimal,
      aspectBucket: aspectBucket,
      borderBucket: borderBucket,
      frameColor: card.frame == .post ? p.craft.postPaper : p.stock.border,
      postStyle: card.frame == .post ? p.craft.postcard : 0,
      postPaper: card.frame == .post ? p.craft.postPaper : 0,
      lightBucket: lightBucket,
      shadowBucket: isOverlay ? 0 : shadowBucket,
      liftBucket: isOverlay ? 0 : liftBucket,
      softBucket: isOverlay ? 0 : softBucket,
      warmBucket: isOverlay ? 0 : warmBucket,
      variant: variant,
      level: level)
    return (key, bucketAspect)
  }
  func wallFrameBacking(
    card: Card, p: Project, scale: Double, export: Bool, moving: Bool = false, drafting: Bool = false
  ) throws -> MTLTexture? {
    if card.frame == .plain && (p.decor.shadow <= 0.005 || p.decor.lift <= 0.005) { return nil }
    let (k, bucketAspect) = wallFrameKey(card: card, p: p, scale: scale, export: export, isOverlay: false)
    let cacheKey = "wfBack-v3/\(k.cacheKey)" as NSString
    if let hit = printCache.shared.object(forKey: cacheKey) { return hit.item }
    if moving && !export {
      for candidate in [256, 512, 1024, 1280, 128] where candidate > k.level || (drafting && candidate < k.level) {
        var higher = k
        higher.level = candidate
        if let hit = printCache.shared.object(forKey: "wfBack-v3/\(higher.cacheKey)" as NSString) {
          return hit.item
        }
      }
    }
    let baseW = bucketAspect >= 1 ? bucketAspect : 1.0
    let baseH = bucketAspect >= 1 ? 1.0 : 1.0 / bucketAspect
    let basePad = WallFramePlates.padRatio
    let unit = Double(k.level) / max(baseW + 2 * basePad, baseH + 2 * basePad)
    let texCardW = max(8.0, (baseW * unit).rounded())
    let texCardH = max(8.0, (baseH * unit).rounded())
    let texPad = max(4.0, (basePad * unit).rounded(.up))
    let texW = Int(texCardW + 2 * texPad)
    let texH = Int(texCardH + 2 * texPad)
    let texSize = CGSize(width: texCardW, height: texCardH)
    let texOpening = PaperGeometry(card.frame, scale: p.decor.frameSize).aperture(texSize)
    let seed = UInt32(truncatingIfNeeded: k.variant &* 2_654_435_761 &+ card.frame.index &* 97 &+ 13)
    let t = try srgbPlateTexture(texW, texH) { ctx in
      WallFramePlates.drawBacking(
        in: ctx, cardSize: texSize, pad: CGFloat(texPad), opening: texOpening,
        frame: card.frame, minimal: k.minimal, frameColor: k.frameColor,
        postStyle: k.postStyle, postPaper: k.postPaper, lightAngleDeg: Double(k.lightBucket),
        shadowStrength: Double(k.shadowBucket) / 20.0, shadowLift: Double(k.liftBucket) / 20.0,
        shadowSoftness: Double(k.softBucket) / 20.0, shadowWarmth: Double(k.warmBucket) / 8.0,
        seed: seed)
    }
    printCache.shared.setObject(Texture(t), forKey: cacheKey, cost: t.allocatedSize)
    return t
  }
  func wallFrameOverlay(
    card: Card, p: Project, scale: Double, export: Bool, moving: Bool = false, drafting: Bool = false
  ) throws -> MTLTexture? {
    let minimal = p.finish.minimal && !p.decor.depth
    if minimal && card.frame != .wood && card.frame != .metal { return nil }
    if card.frame == .plain && p.decor.shadow <= 0.005 { return nil }
    let (k, bucketAspect) = wallFrameKey(card: card, p: p, scale: scale, export: export, isOverlay: true)
    let cacheKey = "wfFront-v1/\(k.cacheKey)" as NSString
    if let hit = printCache.shared.object(forKey: cacheKey) { return hit.item }
    if moving && !export {
      for candidate in [256, 512, 1024, 128] where candidate > k.level || (drafting && candidate < k.level) {
        var higher = k
        higher.level = candidate
        if let hit = printCache.shared.object(forKey: "wfFront-v1/\(higher.cacheKey)" as NSString) {
          return hit.item
        }
      }
    }
    let baseW = bucketAspect >= 1 ? bucketAspect : 1.0
    let baseH = bucketAspect >= 1 ? 1.0 : 1.0 / bucketAspect
    let unit = Double(k.level) / max(baseW, baseH)
    let texW = max(8, Int((baseW * unit).rounded()))
    let texH = max(8, Int((baseH * unit).rounded()))
    let texSize = CGSize(width: texW, height: texH)
    let texOpening = PaperGeometry(card.frame, scale: p.decor.frameSize).aperture(texSize)
    let seed = UInt32(truncatingIfNeeded: k.variant &* 2_654_435_761 &+ card.frame.index &* 97 &+ 13)
    let t = try linear16Texture(texW, texH) { ctx in
      WallFramePlates.drawFrontOverlay(
        in: ctx, cardSize: texSize, opening: texOpening, frame: card.frame, minimal: k.minimal,
        lightAngleDeg: Double(k.lightBucket), seed: seed)
    }
    printCache.shared.setObject(Texture(t), forKey: cacheKey, cost: t.allocatedSize)
    return t
  }
  /// Composite CoreGraphics plates in sRGB (matching HTML5 Canvas 2D), then convert to 16-bit linear P3.
  func inkTexture(_ w: Int, _ h: Int, _ paint: (Press) -> Void) throws -> MTLTexture {
    try srgbPlateTexture(w, h) { ctx in paint(Press(c: ctx)) }
  }
  func printDetails(
    _ card: Card, _ p: Project, _ opening: CGRect, _ view: CGRect, _ scale: Double,
    _ batch: inout [(Quad, MTLTexture)]
  ) throws {
    let b = card.box
    let w = b.width
    let h = b.height
    let s = min(w, h)
    let angle = card.rotation
    func put(
      _ texture: MTLTexture, _ local: CGRect, _ uv: F4 = F4(0, 0, 1, 1),
      _ tint: F4 = F4(repeating: 1), turn: Double = 0
    ) {
      let pivot = local.minY + s / 6
      let offset = local.midY - pivot
      let x = local.midX - w / 2 - sin(turn) * offset
      let y = pivot - h / 2 + cos(turn) * offset
      let box = CGRect(
        x: b.midX + x * cos(angle) - y * sin(angle) - local.width / 2,
        y: b.midY + x * sin(angle) + y * cos(angle) - local.height / 2, width: local.width,
        height: local.height)
      var q = Quad(box, view, angle + turn, texture)
      q.style.x = -4
      q.aperture = uv
      q.accent = tint
      batch.append((q, texture))
    }
    if card.frame == .post, let corner = try postalCorner(p.craft, s * scale) {
      put(
        corner, CGRect(x: w - s * 0.5, y: 0, width: s * 0.5, height: s * 0.3),
        F4(0, 0, 1, 1))
    }
    let hasFoot = [Frame.memo, .instant, .art, .film].contains(card.frame)
    if hasFoot || card.edit.caption != nil {
      let height = hasFoot ? h - opening.maxY : s * 0.1
      let box = CGRect(
        x: opening.minX, y: hasFoot ? opening.maxY : opening.maxY - height, width: opening.width,
        height: height)
      if let t = try imprint(card, p, box, scale, hasFoot) { put(t, box) }
    }
    if p.decor.depth && PBRFastenerStudio.supports3D(card.pin) {
      let isClamp = card.pin == .peg || card.pin == .clip
      let ratio = Self.pbrSizeRatio(card.pin)
      let base = s * ratio
      let spriteSide =
        base * (isClamp ? PBRFastenerStudio.clampSpriteScale : PBRFastenerStudio.pinSpriteScale)
      let variant = Int((p.seed &+ UInt64(card.asset.id.uuid.0)) % 4)
      let anchors = card.anchors(p)
      for (index, anchor) in anchors.enumerated() {
        let turn = isClamp ? card.hardwareTurn(p, index) : 0
        let localLight = p.decor.light - (angle + turn) * 180 / .pi
        guard
          let tex = try pbrFastenerTexture(
            pin: card.pin, lightAngle: localLight, tintHex: card.tapeColor,
            projectedPx: spriteSide * scale, variant: variant)
        else { continue }
        let cx = w * anchor
        let cy = isClamp ? base * 0.20 : base * 1.15
        let dx = cx - w / 2
        let dy = cy - h / 2
        let box = CGRect(
          x: b.midX + dx * cos(angle) - dy * sin(angle) - spriteSide / 2,
          y: b.midY + dx * sin(angle) + dy * cos(angle) - spriteSide / 2,
          width: spriteSide, height: spriteSide)
        var q = Quad(box, view, angle + turn, tex)
        q.style.x = -4
        q.aperture = F4(0, 0, 1, 1)
        q.accent = F4(repeating: 1)
        batch.append((q, tex))
      }
      return
    }
    guard card.pin != .none else { return }
    let minimal = p.finish.minimal && !p.decor.depth
    let cardSeed = UInt32(truncatingIfNeeded: p.seed ^ UInt64(card.asset.id.uuid.0))

    func emitPlate(
      _ tex: MTLTexture, centerX cx: Double, centerY cy: Double, width qw: Double, height qh: Double,
      extraAngle: Double = 0
    ) {
      let dx = cx - w / 2
      let dy = cy - h / 2
      let box = CGRect(
        x: b.midX + dx * cos(angle) - dy * sin(angle) - qw / 2,
        y: b.midY + dx * sin(angle) + dy * cos(angle) - qh / 2,
        width: qw, height: qh)
      var q = Quad(box, view, angle + extraAngle, tex)
      q.style.x = -4
      q.aperture = F4(0, 0, 1, 1)
      q.accent = F4(repeating: 1)
      batch.append((q, tex))
    }

    switch card.pin {
    case .none:
      break
    case .washi:
      let twBase = s * 0.36
      let thBase = max(5.0, s * 0.082)
      let t = try tapePlate(
        colorHex: card.tapeColor, frosted: false, minimal: minimal,
        projected: (twBase / 0.76) * scale, seed: cardSeed)
      if card.tapeVariant == 0 {
        let tw = twBase * 1.18, th = thBase
        let tilt = card.hardwareTurn(p, 0) * (minimal ? 0.55 : 0.85)
        emitPlate(t, centerX: w * 0.5, centerY: th * 0.12, width: tw / 0.76, height: th / 0.48, extraAngle: tilt)
      } else if card.tapeVariant == 1 {
        let tw = twBase * 0.92, th = thBase * 0.88
        emitPlate(t, centerX: s * 0.06, centerY: s * 0.05, width: tw / 0.76, height: th / 0.48, extraAngle: -42 * .pi / 180)
        emitPlate(t, centerX: w - s * 0.06, centerY: s * 0.05, width: tw / 0.76, height: th / 0.48, extraAngle: 41 * .pi / 180)
      } else {
        let tw = twBase * 0.90, th = thBase * 0.85
        emitPlate(t, centerX: s * 0.06, centerY: s * 0.05, width: tw / 0.76, height: th / 0.48, extraAngle: -43 * .pi / 180)
        emitPlate(t, centerX: w - s * 0.06, centerY: h - s * 0.05, width: tw / 0.76, height: th / 0.48, extraAngle: -43 * .pi / 180)
      }

    case .tape:
      let tw = s * 0.37, th = max(5.0, s * 0.075)
      let t = try tapePlate(
        colorHex: 0xf4f2ec, frosted: true, minimal: minimal,
        projected: (tw / 0.76) * scale, seed: cardSeed)
      for (index, anchor) in card.anchors(p).enumerated() {
        let tilt = card.hardwareTurn(p, index) * (minimal ? 0.6 : 1.0)
        emitPlate(t, centerX: w * anchor, centerY: th * 0.08, width: tw / 0.76, height: th / 0.48, extraAngle: tilt)
      }

    case .brass, .cork, .push, .map, .nail:
      let r = s * Self.pbrSizeRatio(card.pin)
      let padFactor: Double = (card.pin == .map || card.pin == .nail) ? 6.8 : 4.6
      let spriteSide = r * padFactor
      let localLight = p.decor.light - angle * 180 / .pi
      let t = try pinPlate(
        card.pin, minimal: minimal, lightAngle: localLight,
        tintHex: card.tapeColor, projected: spriteSide * scale)
      for anchor in card.anchors(p) {
        emitPlate(t, centerX: w * anchor, centerY: r * 1.15, width: spriteSide, height: spriteSide)
      }

    case .peg, .clip:
      let peg = card.pin == .peg
      let unit = s * Self.pbrSizeRatio(card.pin)
      let spriteSide = unit * 4.2
      let neutral = (minimal ? 5.78 : 9.0) * .pi / 180
      for (index, anchor) in card.anchors(p).enumerated() {
        let turn = card.hardwareTurn(p, index) + neutral
        let localLight = p.decor.light - (angle + turn) * 180 / .pi
        let t = try clampPlate(peg: peg, minimal: minimal, lightAngle: localLight, projected: spriteSide * scale)
        emitPlate(t, centerX: w * anchor, centerY: unit * 0.20, width: spriteSide, height: spriteSide, extraAngle: turn)
      }

    case .wire:
      let unit = max(7.5, s * 0.095)
      let spriteSide = unit * 4.2
      let right = card.raised(p.seed)
      let cx = right ? w * 0.84 : w * 0.16
      let cy = unit * 0.22
      let turn = (right ? 24.0 : -26.0) * .pi / 180
      let localLight = p.decor.light - (angle + turn) * 180 / .pi
      let t = try wirePlate(minimal: minimal, lightAngle: localLight, projected: spriteSide * scale)
      emitPlate(t, centerX: cx, centerY: cy, width: spriteSide, height: spriteSide, extraAngle: turn)

    case .magnet:
      let r = max(4.5, s * 0.052)
      let spriteSide = r * 4.2
      let localLight = p.decor.light - angle * 180 / .pi
      let t = try magnetPlate(minimal: minimal, lightAngle: localLight, projected: spriteSide * scale)
      for anchor in card.anchors(p) {
        emitPlate(t, centerX: w * anchor, centerY: r * 1.45, width: spriteSide, height: spriteSide)
      }

    case .fold:
      let th = max(24.0, s * 0.40)
      let tw = max(10.0, s * 0.145)
      let spriteSide = th / 0.72
      let cx = w - tw * 0.10
      let cy = h * 0.72
      let turn = -6.0 * .pi / 180
      let t = try foldPlate(colorHex: card.tapeColor, minimal: minimal, mirror: true, projected: spriteSide * scale)
      emitPlate(t, centerX: cx, centerY: cy, width: spriteSide, height: spriteSide, extraAngle: turn)

    case .corner:
      let cornerSpan = max(7.0, min(opening.width, opening.height) * 0.12)
      let quadSide = cornerSpan / 0.62
      let localLight = p.decor.light - angle * 180 / .pi
      let vertices: [(CGPoint, CGFloat, CGFloat)] = [
        (CGPoint(x: opening.minX, y: opening.minY), 0.24, 0.24),
        (CGPoint(x: opening.maxX, y: opening.minY), 0.76, 0.24),
        (CGPoint(x: opening.minX, y: opening.maxY), 0.24, 0.76),
        (CGPoint(x: opening.maxX, y: opening.maxY), 0.76, 0.76),
      ]
      for (i, (pt, vx, vy)) in vertices.enumerated() {
        let t = try cornerPlate(
          corner: i, colorHex: card.tapeColor, minimal: minimal,
          lightAngle: localLight, projected: quadSide * scale)
        let cx = pt.x + (0.5 - Double(vx)) * quadSide
        let cy = pt.y + (0.5 - Double(vy)) * quadSide
        emitPlate(t, centerX: cx, centerY: cy, width: quadSide, height: quadSide)
      }
    }
  }
  private static func pbrSizeRatio(_ pin: Pin) -> Double {
    switch pin {
    case .brass: 0.042
    case .cork: 0.044
    case .push: 0.048
    case .map: 0.032
    case .nail: 0.024
    case .peg: 0.076
    case .clip: 0.092
    default: 0.042
    }
  }
  private func imprint(_ card: Card, _ p: Project, _ box: CGRect, _ scale: Double, _ onPaper: Bool)
    throws -> MTLTexture?
  {
    let a = card.asset
    if card.frame == .film && onPaper && card.edit.caption == nil {
      let date = a.date?.formatted(.iso8601.year().month().day()).replacingOccurrences(
        of: "-", with: ".")
      let number = String(format: "%02dA", Int(a.id.uuid.15) % 36 + 1)
      let mark = (date.map { $0 + "  ·  " } ?? "NO. ") + number
      let aspect = max(0.25, box.width / max(1.0, box.height))
      let rawW = max(512.0, min(2048.0, (box.width * scale * 1.15 / 128.0).rounded(.up) * 128.0))
      let cappedW = min(rawW, 1024.0 * aspect)
      let width = max(64, Int(cappedW.rounded()))
      let height = max(16, Int((Double(width) / aspect).rounded()))
      let key = "proof-v3-\(mark)-\(width)-\(height)" as NSString
      if let t = printCache.shared.object(forKey: key) { return t.item }
      let layer = try inkTexture(width, height) { press in
        let logicalW = 1000.0
        let logicalH = logicalW / aspect
        press.c.saveGState()
        press.c.scaleBy(x: Double(width) / logicalW, y: Double(height) / logicalH)
        PhotoInfoRenderer.drawFittedText(
          in: press.c, mark, anchorX: logicalW * 0.98, centerY: logicalH * 0.50,
          maxWidth: logicalW * 0.65, fontSize: min(logicalH * 0.28, logicalW * 0.044),
          fontName: "Menlo-Regular", bold: false, italic: false, trackingEm: 0.10,
          color: color(0xd6cab6, 0.56), align: 1)
        press.c.restoreGState()
      }
      printCache.shared.setObject(Texture(layer), forKey: key, cost: layer.allocatedSize)
      return layer
    }

    // 1:1 Demo `composePhotoInfo` field grouping & column assembly
    func fieldValue(_ field: ImprintField) -> String {
      switch field {
      case .date:
        return a.date?.formatted(.iso8601.year().month().day()).replacingOccurrences(
          of: "-", with: ".") ?? ""
      case .time:
        guard let d = a.date else { return "" }
        let s = d.formatted(.iso8601.time(includingFractionalSeconds: false))
        return String(s.prefix(5))
      case .camera:
        return a.camera.replacingOccurrences(of: " by Leica", with: " · Leica")
          .trimmingCharacters(in: .whitespaces)
      case .lens: return a.lens.trimmingCharacters(in: .whitespaces)
      case .name: return a.name.replacingOccurrences(of: #"\.[^.]+$"#, with: "", options: .regularExpression)
      case .exposure: return a.exposure.trimmingCharacters(in: .whitespaces)
      case .city:
        if let name = p.atlas.names[a.id] ?? p.atlas.cartography.location(a)?.name { return name }
        guard let x = a.lon, let y = a.lat else { return "" }
        return LocalNames.closest(x, y) ?? ""
      case .gps:
        guard let x = a.lon, let y = a.lat else { return "" }
        return String(
          format: "%.3f°%@ %.3f°%@", abs(y), y >= 0 ? "N" : "S", abs(x), x >= 0 ? "E" : "W")
      case .venue: return p.craft.venue.trimmingCharacters(in: .whitespaces)
      case .author: return p.craft.author.trimmingCharacters(in: .whitespaces)
      }
    }
    func fieldLabel(_ field: ImprintField) -> String {
      switch field {
      case .city: "PLACE"
      case .venue: "VENUE"
      case .author: "NOTE"
      case .date: "DATE"
      case .time: "TIME"
      case .camera: "CAMERA"
      case .lens: "LENS"
      case .exposure: "EXIF"
      case .gps: "COORD"
      case .name: "FILE"
      }
    }

    var primary = ""
    var corner = ""
    var secondary = ""
    var footnote = ""
    var columns: [(label: String, value: String)] = []

    if let manual = card.edit.caption?.trimmingCharacters(in: .whitespacesAndNewlines),
      !manual.isEmpty
    {
      let lines = manual.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        .filter { !$0.isEmpty }
      primary = lines.first ?? manual
      secondary = lines.count > 1 ? lines[1] : ""
      corner = lines.count > 2 ? lines[2] : ""
      columns = lines.enumerated().map { (i, val) in (i == 0 ? "NOTE" : "INFO", val) }
    } else {
      let selected = p.stock.fields
      var values = [ImprintField: String]()
      values.reserveCapacity(selected.count)
      var active = [(ImprintField, String)]()
      active.reserveCapacity(selected.count)
      for f in selected {
        let val = fieldValue(f)
        if !val.isEmpty {
          values[f] = val
          active.append((f, val))
        }
      }
      guard !active.isEmpty else { return nil }
      func get(_ f: ImprintField) -> String { values[f] ?? "" }
      let story = [get(.author), get(.city), get(.venue), get(.name)].filter { !$0.isEmpty }
      let time = [get(.date), get(.time)].filter { !$0.isEmpty }
      let gear = [get(.camera), get(.lens)].filter { !$0.isEmpty }
      let spec = [get(.exposure), get(.gps)].filter { !$0.isEmpty }

      if !story.isEmpty {
        primary = story[0]
        if story.count > 1 {
          corner = ([story.dropFirst().joined(separator: " · "), time.joined(separator: " ")]
            .filter { !$0.isEmpty }).joined(separator: " · ")
        } else {
          corner = time.joined(separator: " ")
        }
        secondary = gear.joined(separator: " · ")
        footnote = spec.joined(separator: "  ·  ")
      } else if !gear.isEmpty {
        primary = gear[0]
        corner = time.joined(separator: " ")
        secondary = ([gear.dropFirst().joined(separator: " · "), spec.first ?? ""]
          .filter { !$0.isEmpty }).joined(separator: "  ·  ")
        footnote = spec.dropFirst().joined(separator: "  ·  ")
      } else if !time.isEmpty {
        primary = time.joined(separator: "  ")
        secondary = spec.joined(separator: "  ·  ")
      } else {
        primary = spec.first ?? ""
        secondary = spec.dropFirst().joined(separator: "  ·  ")
      }
      if secondary.isEmpty && !footnote.isEmpty {
        secondary = footnote
        footnote = ""
      }
      columns = active.prefix(4).map { (fieldLabel($0.0), $0.1) }
    }

    guard !primary.isEmpty || !corner.isEmpty || !secondary.isEmpty else { return nil }
    // Zoom-invariant texture sizing: keep exact `texW / texH == box.width / box.height` at EVERY zoom scale!
    let aspect = max(0.25, box.width / max(1.0, box.height))
    let rawW = max(512.0, min(2048.0, (box.width * scale * 1.15 / 128.0).rounded(.up) * 128.0))
    let cappedW = min(rawW, 1024.0 * aspect)
    let width = max(64, Int(cappedW.rounded()))
    let height = max(16, Int((Double(width) / aspect).rounded()))
    let v = p.craft
    let colKey = columns.map { "\($0.label)=\($0.value)" }.joined(separator: "|")
    let key =
      "imp-v3|\(v.bold)|\(v.italic)|\(v.tracking)|\(v.letterScale)|\(v.imprint)|\(v.titleFont)|\(v.infoFont)|\(width)|\(height)|\(onPaper)|\(p.ink)|\(primary)|\(corner)|\(secondary)|\(footnote)|\(colKey)"
      as NSString
    if let t = printCache.shared.object(forKey: key) { return t.item }

    let composed = PhotoInfoRenderer.Composed(
      primary: primary, corner: corner, secondary: secondary, footnote: footnote, columns: columns)
    let t = try inkTexture(width, height) { press in
      // Render in fixed logical width = 1000 so glyph proportions are 100% invariant across ALL zoom levels!
      let logicalW = 1000.0
      let logicalH = logicalW / aspect
      let uniScale = Double(width) / logicalW
      press.c.saveGState()
      press.c.scaleBy(x: uniScale, y: Double(height) / logicalH)
      PhotoInfoRenderer.drawStructured(
        in: press.c, info: composed, craft: v, inkHex: p.ink,
        box: CGRect(x: 0, y: 0, width: logicalW, height: logicalH), onPaper: onPaper)
      press.c.restoreGState()
    }
    printCache.shared.setObject(Texture(t), forKey: key, cost: width * height * 4)
    return t
  }
}

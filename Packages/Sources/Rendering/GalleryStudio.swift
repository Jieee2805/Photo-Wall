import Composition
import Core
import CoreGraphics
import CoreText
import Foundation

/// 1:1 port of Demo's Museum Gallery Exhibition Wall renderer (`physicalFrames.ts` + `editorialBoardArt.ts` + `drawPhotoInfo.ts`):
/// - All 7 `GALLERY_FRAME_MATERIALS`: oak, walnut, maple, champagne, matteBlack, walnutBrass, linenFloat
/// - 45°-mitered stepped wood/brushed-metal/matte-metal moulding with species-accurate wood grain, pores & rabbet shadow
/// - Acid-free cotton rag matboard texture + Belgian raw linen weave (`linenFloat`) + 45° bevel-cut mat aperture core
/// - Recessed architectural plaster arch niches (`decor.niche`) + physical 45°-mitered wainscot paneling (`finish.wainscot`)
/// - Overhead exhibition track spotlights (`decor.lights` & `finish.lamps`)
/// - Exhibition masthead header + museum foam-core exhibition placards (`finish.labels`) using `PhotoInfo` fields.
package enum GalleryStudio {

  public struct MaterialSpec: Sendable {
    public let index: Int
    public let id: String
    public let label: String
    public let outerHex: Int
    public let innerHex: Int
    public let bevelHex: Int
  }

  public static let materials: [MaterialSpec] = [
    MaterialSpec(index: 0, id: "oak", label: "白橡木", outerHex: 0xb8976f, innerHex: 0x8c6b46, bevelHex: 0xd2b794),
    MaterialSpec(index: 1, id: "walnut", label: "胡桃木", outerHex: 0x5d4432, innerHex: 0x3d2b1f, bevelHex: 0x7d5f47),
    MaterialSpec(index: 2, id: "maple", label: "浅枫木", outerHex: 0xd8c09b, innerHex: 0xb89c73, bevelHex: 0xe7d5b8),
    MaterialSpec(index: 3, id: "champagne", label: "香槟金", outerHex: 0xc6b496, innerHex: 0x8e7d60, bevelHex: 0xe0d2b8),
    MaterialSpec(index: 4, id: "matteBlack", label: "哑光黑", outerHex: 0x2e2c2a, innerHex: 0x1a1918, bevelHex: 0x4a4744),
    MaterialSpec(index: 5, id: "walnutBrass", label: "胡桃铜线", outerHex: 0x533b2a, innerHex: 0xc9a96a, bevelHex: 0x7b5b42),
    MaterialSpec(index: 6, id: "linenFloat", label: "亚麻悬浮", outerHex: 0xddd5c7, innerHex: 0xf5f2ea, bevelHex: 0xebe4d8),
  ]

  public static let wallSwatches: [Int] = [0xf2efe8, 0xe9e5dc, 0xdfe4df, 0xdde2e6, 0xe8ddd7, 0x353330]

  public static func materialIndex(_ p: Project) -> Int {
    if let explicit = p.finish.galleryMaterial {
      return min(6, max(0, explicit))
    }
    switch p.decor.frame {
    case .metal: return 3
    case .film: return 4
    case .kraft: return 6
    default: return 0
    }
  }

  public static func isDarkWall(_ hex: Int) -> Bool {
    let r = Double((hex >> 16) & 255)
    let g = Double((hex >> 8) & 255)
    let b = Double(hex & 255)
    return (0.299 * r + 0.587 * g + 0.114 * b) < 92
  }

  /// Exact inner photo aperture inside a gallery frame box (shared by `Batch.swift` and `GalleryStudio`!).
  package static func apertureRect(for box: CGRect, _ p: Project) -> CGRect {
    GalleryGeometry(p).aperture(box)
  }

  // MARK: - Underlay (Arches + Wainscot + Spotlights + Framed Mouldings & Matboards)

  static func drawUnderlay(_ ctx: CGContext, _ p: Project, _ spread: Spread, _ scale: Double) {
    let dark = isDarkWall(p.decor.paper)
    let insetPx = min(spread.size.width, spread.size.height) * p.craft.inset
    let full = spread.bounds.insetBy(dx: insetPx, dy: insetPx)

    // 1. Optional Architectural Plaster Arch Niches (`decor.niche`)
    if p.decor.niche {
      let archH = full.height - (spread.galleryWainscot?.height ?? 0)
      drawGalleryArchWall(
        ctx,
        rect: CGRect(x: full.minX, y: full.minY, width: full.width, height: max(100, archH)),
        dark: dark)
    }

    // 2. Physical Architectural Wainscot Paneling (`finish.wainscot`)
    if let wainscot = spread.galleryWainscot {
      drawPhysicalWainscot(ctx, rect: wainscot, dark: dark)
    }

    // 3. Soft Overhead Gallery Track Spotlights (`decor.lights` & `finish.lamps`)
    let lightIntensity = max(0.0, min(1.0, p.decor.lights))
    if lightIntensity > 0.02 {
      let count = p.finish.lamps > 0 ? min(8, max(1, p.finish.lamps)) : min(5, max(2, Int((full.width / 900).rounded())))
      let margin = min(spread.size.width, spread.size.height) * p.margin
      let spanW = max(100, full.width - margin * 2)
      let cs = sRGBSpace
      ctx.saveGState()
      for i in 0..<count {
        let lx = full.minX + margin + ((Double(i) + 0.5) / Double(count)) * spanW
        let ly = full.minY
        let coneW = (spanW / Double(count)) * 0.85
        let coneH = full.height * 0.78
        ctx.saveGState()
        ctx.translateBy(x: lx, y: ly)
        ctx.scaleBy(x: 1.0, y: coneH / max(1, coneW))
        let alpha = (dark ? 0.22 : 0.28) * lightIntensity
        if let grad = CGGradient(
          colorsSpace: cs,
          colors: [
            rgba(0xfff9ea, alpha),
            rgba(0xfff5dc, alpha * 0.42),
            rgba(0xfff5dc, 0),
          ] as CFArray,
          locations: [0, 0.46, 1])
        {
          ctx.drawRadialGradient(
            grad, startCenter: .zero, startRadius: 0,
            endCenter: CGPoint(x: 0, y: coneW * 0.28), endRadius: coneW,
            options: [.drawsAfterEndLocation])
        }
        ctx.restoreGState()
      }
      ctx.restoreGState()
    }

    // 4. Museum Framed Artworks (Shadow + Depth Lip + Matboard + 45° Moulding + 45° Bevel Cut)
    let matIdx = materialIndex(p)
    let visible = ctx.boundingBoxOfClipPath
    for card in spread.cards where card.intersects(visible.insetBy(dx: -card.box.width, dy: -card.box.height)) {
      drawPhysicalGalleryFrame(ctx, card: card, p: p, matIndex: matIdx, scale: scale)
    }
  }

  // MARK: - Foreground (Inner Aperture Shadow + Exhibition Masthead + Foam-Core Placards)

  static func drawForeground(_ ctx: CGContext, _ p: Project, _ spread: Spread, _ scale: Double) {
    let dark = isDarkWall(p.decor.paper)
    let matIdx = materialIndex(p)
    let matSpec = materials[min(6, max(0, matIdx))]
    let lightAngle = 132.0 * .pi / 180.0

    // 1. Subtle Recessed Inner Aperture Shadow onto every framed photograph + Museum Placard below
    let visible = ctx.boundingBoxOfClipPath
    for (idx, card) in spread.cards.enumerated() {
      guard card.intersects(visible.insetBy(dx: -card.box.width, dy: -card.box.height)) else { continue }
      let b = card.box
      let ap = apertureRect(for: b, p)
      let short = min(b.width, b.height)
      ctx.saveGState()
      ctx.translateBy(x: b.midX, y: b.midY)
      ctx.rotate(by: card.rotation)
      ctx.translateBy(x: -b.width * 0.5, y: -b.height * 0.5)

      let localAp = CGRect(
        x: ap.minX - b.minX, y: ap.minY - b.minY, width: ap.width, height: ap.height)
      drawApertureInnerShadow(
        ctx, rect: localAp, depth: short * 0.014, lightAngleRad: lightAngle, strength: 0.26)

      if p.finish.labels || !(card.edit.caption?.trimmingCharacters(in: .whitespaces).isEmpty ?? true) {
        drawGalleryPlacard(
          ctx, card: card, index: idx, p: p, itemW: b.width, itemH: b.height,
          accentHex: matSpec.innerHex, scale: scale)
      }
      ctx.restoreGState()
    }

    // 2. Exhibition Masthead (`galleryHeader`)
    if let head = spread.galleryHeader, p.finish.showTitle {
      drawMasthead(ctx, rect: head, p: p, count: spread.cards.count, dark: dark, besideMap: spread.mapBox != nil)
    }
  }

  // MARK: - Exhibition Masthead

  private static func drawMasthead(
    _ ctx: CGContext, rect: CGRect, p: Project, count: Int, dark: Bool, besideMap: Bool
  ) {
    let inkHex = p.ink != 0x2b2825 ? p.ink : (dark ? 0xfaf4e9 : 0x3c3831)
    let subHex = dark ? 0xd2cabd : 0x6e665c
    let title = p.headline.trimmingCharacters(in: .whitespaces).isEmpty ? "光影展览" : p.headline
    let venue = p.finish.venue.trimmingCharacters(in: .whitespaces)
    let sub: String
    if !p.subtitle.trimmingCharacters(in: .whitespaces).isEmpty {
      sub = p.subtitle
    } else if besideMap {
      sub = "\(count)   /   WORKS"
    } else {
      sub = "\(count) EXHIBITED WORKS · CURATED WITH YOHAKU"
    }
    let align: Int = besideMap ? -1 : 0
    let fontName = p.font.isEmpty ? "STSongti-SC-Regular" : p.font
    let titleFs = max(18, min(rect.height * 0.42, rect.width * 0.068)) * p.craft.letterScale
    let subFs = max(9.5, min(rect.height * 0.145, titleFs * 0.34))

    ctx.saveGState()
    if !venue.isEmpty {
      drawText(
        ctx, venue.uppercased(),
        in: CGRect(x: rect.minX, y: rect.minY + rect.height * 0.06, width: rect.width, height: subFs * 1.4),
        fontName: "HelveticaNeue-Medium", size: subFs * 0.92,
        color: rgba(subHex, 0.80), tracking: 0.22, align: align)
    }
    let titleY = venue.isEmpty ? rect.minY + rect.height * 0.08 : rect.minY + rect.height * 0.20
    drawText(
      ctx, title,
      in: CGRect(x: rect.minX, y: titleY, width: rect.width, height: titleFs * 1.12),
      fontName: fontName, size: titleFs,
      color: rgba(inkHex, 0.94), tracking: max(0.06, p.craft.tracking), align: align,
      bold: p.craft.bold, italic: p.craft.italic)

    let subY = titleY + titleFs * 1.08
    drawText(
      ctx, sub,
      in: CGRect(x: rect.minX, y: subY, width: rect.width, height: subFs * 1.35),
      fontName: "HelveticaNeue", size: subFs,
      color: rgba(subHex, 0.78), tracking: 0.16, align: align)

    // Architectural exhibition gallery hairline divider cleanly below subtitle
    if p.decor.rail || !besideMap {
      let lineY = max(rect.maxY - 1, subY + subFs * 1.65)
      ctx.setStrokeColor(rgba(inkHex, p.decor.rail ? 0.28 : 0.12))
      ctx.setLineWidth(max(0.8, rect.height * (p.decor.rail ? 0.014 : 0.008)))
      ctx.move(to: CGPoint(x: rect.minX, y: lineY))
      ctx.addLine(to: CGPoint(x: rect.maxX, y: lineY))
      ctx.strokePath()
    }
    ctx.restoreGState()
  }

  // MARK: - Museum Physical Frame (`drawPhysicalGalleryFrame`)

  static func drawPhysicalGalleryFrame(
    _ ctx: CGContext, card: Card, p: Project, matIndex: Int, scale: Double
  ) {
    let box = card.box
    let w = box.width
    let h = box.height
    let short = min(w, h)
    guard short > 6 else { return }

    let spec = materials[min(6, max(0, matIndex))]
    let matScale = max(0.4, min(2.0, p.decor.frameSize))
    let railW = max(0.4, min(1.4, p.finish.railWidth ?? 1.0))
    let b = min(0.068, min(0.044 * railW, 0.062 * matScale)) * short
    let ap = apertureRect(for: box, p)
    let inner = CGRect(x: ap.minX - box.minX, y: ap.minY - box.minY, width: ap.width, height: ap.height)
    let lightAngle = 132.0 * .pi / 180.0
    let depth = short * 0.036
    let idSeed: UInt32 = withUnsafeBytes(of: card.asset.id.uuid) { bytes in
      bytes.reduce(UInt32(truncatingIfNeeded: p.seed)) { ($0 ^ UInt32($1)) &* 16_777_619 }
    }
    let seed = idSeed ^ 0x7771

    ctx.saveGState()
    ctx.translateBy(x: box.midX, y: box.midY)
    ctx.rotate(by: card.rotation)
    ctx.translateBy(x: -w * 0.5, y: -h * 0.5)

    // 1. Dual-layer exhibition gallery wall shadow (overhead track spotlight cast + grounded contact)
    ctx.saveGState()
    ctx.setShadow(
      offset: CGSize(width: depth * 0.42 * scale, height: -depth * 1.45 * scale),
      blur: max(3, depth * 2.8 * scale),
      color: rgba(0x1a120c, 0.28))
    ctx.setFillColor(rgba(spec.innerHex, 1))
    ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))

    ctx.setShadow(
      offset: CGSize(width: depth * 0.14 * scale, height: -depth * 0.38 * scale),
      blur: max(1.5, depth * 0.55 * scale),
      color: rgba(0x160e08, 0.26))
    ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
    ctx.restoreGState()

    // 2. Outer frame physical thickness lip (bottom & right depth)
    let edge = max(1.2, short * 0.008)
    ctx.setFillColor(matIndex == 4 ? rgba(0x0d0c0b, 1) : rgba(spec.innerHex, 0.96))
    ctx.fill(CGRect(x: edge * 0.45, y: edge * 0.85, width: w, height: h))

    // 3. Acid-free cotton matboard fill (or Belgian raw linen for `linenFloat`)
    let userMat = p.finish.matColor ?? 0xfaf7f1
    let matHex = matIndex == 6 ? (userMat == 0xfaf7f1 ? 0xeae3d5 : userMat) : userMat
    ctx.setFillColor(rgba(matHex, 1))
    ctx.fill(CGRect(x: b * 0.9, y: b * 0.9, width: max(2, w - b * 1.8), height: max(2, h - b * 1.8)))
    drawMatBoardTexture(ctx, w: w, h: h, inner: inner, seed: seed, intensity: 1.0)

    if matIndex == 6 {
      // Authentic Belgian woven raw-linen crosshatch strictly on float mat
      ctx.saveGState()
      let ring = CGMutablePath()
      ring.addRect(CGRect(x: b, y: b, width: max(1, w - b * 2), height: max(1, h - b * 2)))
      ring.addRect(inner)
      ctx.addPath(ring)
      ctx.clip(using: .evenOdd)
      let step = max(2.2, short * 0.0085)
      ctx.setStrokeColor(rgba(0x706250, 0.09))
      ctx.setLineWidth(max(0.45, step * 0.24))
      var x = b
      while x < w - b {
        ctx.move(to: CGPoint(x: x, y: b))
        ctx.addLine(to: CGPoint(x: x, y: h - b))
        x += step
      }
      ctx.strokePath()
      ctx.setStrokeColor(rgba(0xfffdf8, 0.24))
      var y = b
      while y < h - b {
        ctx.move(to: CGPoint(x: b, y: y))
        ctx.addLine(to: CGPoint(x: w - b, y: y))
        y += step
      }
      ctx.strokePath()
      ctx.restoreGState()
    }

    // 4. Stepped 45°-mitered architectural moulding + rabbet cast shadow
    drawMiteredMoulding(ctx, w: w, h: h, b: b, matIndex: matIndex, seed: seed, lightAngle: lightAngle)

    // 4b. Walnut + Brass metallic gold inner fillet slip!
    if matIndex == 5 {
      let fw = max(1.2, b * 0.16)
      let fx = b + fw * 0.5
      let fy = b + fw * 0.5
      let spanW = max(1, w - b * 2 - fw)
      let spanH = max(1, h - b * 2 - fw)
      ctx.saveGState()
      ctx.setLineWidth(fw)
      ctx.addRect(CGRect(x: fx, y: fy, width: spanW, height: spanH))
      ctx.replacePathWithStrokedPath()
      ctx.clip()
      if let g = CGGradient(
        colorsSpace: sRGBSpace,
        colors: [
          rgba(0xfff4c8, 1), rgba(0xc8a054, 1), rgba(0xf5df9b, 1), rgba(0x9b7432, 1), rgba(0xdec078, 1),
        ] as CFArray,
        locations: [0, 0.32, 0.55, 0.84, 1])
      {
        ctx.drawLinearGradient(
          g, start: CGPoint(x: fx, y: fy), end: CGPoint(x: fx + spanW, y: fy + spanH), options: [])
      }
      ctx.restoreGState()
    }

    // 5. 45° precision bevel-cut archival mat core (or recessed shadow-gap float reveal for `linenFloat`)
    if matIndex == 6 {
      let gap = max(2.0, short * 0.012)
      ctx.setStrokeColor(rgba(0x2a221a, 0.24))
      ctx.setLineWidth(gap)
      ctx.stroke(inner.insetBy(dx: -gap * 0.5, dy: -gap * 0.5))
      ctx.setStrokeColor(rgba(0xfffefa, 0.85))
      ctx.setLineWidth(max(0.6, short * 0.003))
      ctx.stroke(inner.insetBy(dx: -0.5, dy: -0.5))
    } else {
      let bevelW = min(max(1.6, short * 0.011), max(1.2, (inner.minX - b) * 0.28))
      drawBevelMatCut(ctx, inner: inner, bevel: bevelW, lightAngle: lightAngle, coreHex: 0xfffdf7)
    }

    ctx.restoreGState()
  }

  // MARK: - 45°-Mitered Architectural Picture Frame Moulding

  private struct MouldingSpec {
    enum Kind { case wood, brushedMetal, matteMetal }
    let kind: Kind
    let stops: [(CGFloat, Int)]
    let grainDark: (Int, Double)
    let grainLight: (Int, Double)
    let poreColor: (Int, Double)?
    let cathedralAmp: Double
    let outerRimLight: (Int, Double)
    let innerRabbetDark: (Int, Double)
    let miterDark: (Int, Double)
    let miterLight: (Int, Double)
  }

  private static func mouldingSpec(_ index: Int) -> MouldingSpec {
    switch index {
    case 1: // walnut
      return MouldingSpec(
        kind: .wood,
        stops: [
          (0.00, 0x2a1b12), (0.06, 0x583d2c), (0.15, 0x86634b), (0.30, 0x694b37),
          (0.54, 0x5a3f2d), (0.74, 0x473022), (0.85, 0x6f503b), (0.93, 0x3b261a), (1.00, 0x1e120b),
        ],
        grainDark: (0x160c06, 0.34), grainLight: (0xc49a76, 0.22), poreColor: (0x100905, 0.42),
        cathedralAmp: 0.42, outerRimLight: (0xebccae, 0.34), innerRabbetDark: (0x0e0804, 0.68),
        miterDark: (0x120a06, 0.68), miterLight: (0xdab694, 0.24))
    case 2: // maple
      return MouldingSpec(
        kind: .wood,
        stops: [
          (0.00, 0x9e815b), (0.06, 0xd9c09a), (0.15, 0xf4e5c8), (0.30, 0xe3cca7),
          (0.54, 0xd9be94), (0.74, 0xc5a77c), (0.85, 0xead5b3), (0.93, 0xaa8c63), (1.00, 0x785e3d),
        ],
        grainDark: (0x7a5a34, 0.16), grainLight: (0xfffaee, 0.32), poreColor: (0x6e4e2c, 0.18),
        cathedralAmp: 0.22, outerRimLight: (0xfffcf2, 0.62), innerRabbetDark: (0x42301c, 0.44),
        miterDark: (0x5c442a, 0.45), miterLight: (0xfffaec, 0.38))
    case 3: // champagne brushedMetal
      return MouldingSpec(
        kind: .brushedMetal,
        stops: [
          (0.00, 0x6c5e49), (0.05, 0xefe4ca), (0.12, 0xfff9e8), (0.20, 0xc7b697),
          (0.44, 0xb5a282), (0.68, 0xd7c8aa), (0.82, 0xf7eed7),
          (0.90, 0x948367), (0.96, 0x5d4f3b), (1.00, 0x3c3225),
        ],
        grainDark: (0x3e3222, 0.15), grainLight: (0xfffbee, 0.32), poreColor: nil,
        cathedralAmp: 0, outerRimLight: (0xfffdf5, 0.78), innerRabbetDark: (0x201810, 0.62),
        miterDark: (0x2e251a, 0.58), miterLight: (0xfffbee, 0.52))
    case 4: // matteBlack
      return MouldingSpec(
        kind: .matteMetal,
        stops: [
          (0.00, 0x121110), (0.06, 0x3c3936), (0.13, 0x534f4b), (0.22, 0x2b2927),
          (0.55, 0x242220), (0.80, 0x1e1d1b), (0.88, 0x3d3a37), (0.94, 0x181715), (1.00, 0x0b0a09),
        ],
        grainDark: (0x000000, 0.24), grainLight: (0xfffcf6, 0.075), poreColor: nil,
        cathedralAmp: 0, outerRimLight: (0xfffaf2, 0.24), innerRabbetDark: (0x000000, 0.75),
        miterDark: (0x000000, 0.72), miterLight: (0xfffaf4, 0.16))
    case 5: // walnutBrass
      return MouldingSpec(
        kind: .wood,
        stops: [
          (0.00, 0x22150d), (0.06, 0x4e3524), (0.15, 0x7a5942), (0.32, 0x5f4330),
          (0.54, 0x4b3323), (0.74, 0x3d281b), (0.82, 0xc8a464), (0.89, 0xf3df9f),
          (0.95, 0x9e793b), (1.00, 0x2b1b10),
        ],
        grainDark: (0x140b06, 0.34), grainLight: (0xdab884, 0.24), poreColor: (0x0e0804, 0.40),
        cathedralAmp: 0.36, outerRimLight: (0xf2d8ae, 0.38), innerRabbetDark: (0x160e08, 0.62),
        miterDark: (0x140c06, 0.65), miterLight: (0xf8e2a4, 0.36))
    case 6: // linenFloat
      return MouldingSpec(
        kind: .wood,
        stops: [
          (0.00, 0xafa493), (0.08, 0xe7e0d3), (0.20, 0xf5f0e6), (0.52, 0xe6dec9),
          (0.82, 0xd7cebc), (0.93, 0xb7ac9a), (1.00, 0x8e8271),
        ],
        grainDark: (0x746858, 0.14), grainLight: (0xfffefa, 0.36), poreColor: nil,
        cathedralAmp: 0.08, outerRimLight: (0xfffefa, 0.72), innerRabbetDark: (0x483e30, 0.38),
        miterDark: (0x625646, 0.32), miterLight: (0xfffdf8, 0.52))
    default: // oak
      return MouldingSpec(
        kind: .wood,
        stops: [
          (0.00, 0x6f4e30), (0.05, 0xb68e62), (0.14, 0xe2c39a), (0.28, 0xc8a072),
          (0.52, 0xbd9262), (0.72, 0xa77b4c), (0.84, 0xceaa7d), (0.92, 0x876039), (1.00, 0x51361e),
        ],
        grainDark: (0x482c14, 0.22), grainLight: (0xffefd0, 0.28), poreColor: (0x361f0d, 0.34),
        cathedralAmp: 0.32, outerRimLight: (0xfff4da, 0.52), innerRabbetDark: (0x2a1a0c, 0.58),
        miterDark: (0x301d0e, 0.58), miterLight: (0xfff0d2, 0.30))
    }
  }

  static func drawMiteredMoulding(
    _ ctx: CGContext, w: Double, h: Double, b: Double, matIndex: Int, seed: UInt32, lightAngle: Double
  ) {
    guard b > 0.5 else { return }
    let spec = mouldingSpec(matIndex)
    var rng = DemoRNG(seed ^ 0x700d42)
    let cs = sRGBSpace
    let dx = cos(lightAngle)
    let dy = sin(lightAngle)

    ctx.saveGState()
    for i in 0..<4 {
      let len = i % 2 == 1 ? h : w
      let incidence = sin(lightAngle - Double(i) * .pi / 2.0)

      ctx.saveGState()
      ctx.beginPath()
      ctx.move(to: CGPoint(x: 0, y: 0))
      ctx.addLine(to: CGPoint(x: len, y: 0))
      ctx.addLine(to: CGPoint(x: len - b, y: b))
      ctx.addLine(to: CGPoint(x: b, y: b))
      ctx.closePath()
      ctx.clip()

      // 1. Cross-section moulding gradient
      if let g = CGGradient(
        colorsSpace: cs,
        colors: spec.stops.map { rgba($0.1, 1) } as CFArray,
        locations: spec.stops.map(\.0))
      {
        ctx.drawLinearGradient(g, start: .zero, end: CGPoint(x: 0, y: b), options: [])
      }

      // 2. Species grain & vessel pores OR brushed/matte metal striations
      switch spec.kind {
      case .wood:
        let grainLines = min(32, max(12, Int((b * 0.85).rounded())))
        let amp = spec.cathedralAmp * b
        for j in 0..<grainLines {
          let y0 = (Double(j) / Double(grainLines)) * b + (rng.next() - 0.5) * (b / Double(grainLines))
          let w1 = (rng.next() - 0.5) * amp
          let w2 = (rng.next() - 0.5) * amp
          let yEnd = y0 + (rng.next() - 0.5) * b * 0.14
          ctx.setStrokeColor(j % 3 == 0 ? rgba(spec.grainLight.0, spec.grainLight.1) : rgba(spec.grainDark.0, spec.grainDark.1))
          ctx.setLineWidth(max(0.35, b * (0.012 + rng.next() * 0.030)))
          ctx.move(to: CGPoint(x: 0, y: y0))
          ctx.addCurve(
            to: CGPoint(x: len, y: yEnd),
            control1: CGPoint(x: len * 0.32, y: y0 + w1),
            control2: CGPoint(x: len * 0.68, y: y0 + w2))
          ctx.strokePath()
        }
        if let pore = spec.poreColor {
          let pores = min(72, max(20, Int((len / max(6, b * 0.5)).rounded())))
          ctx.setStrokeColor(rgba(pore.0, pore.1))
          ctx.setLineCap(.round)
          for _ in 0..<pores {
            let px = rng.next() * len
            let py = b * (0.08 + rng.next() * 0.84)
            let plen = b * (0.14 + rng.next() * 0.42)
            ctx.setLineWidth(max(0.35, b * (0.008 + rng.next() * 0.014)))
            ctx.move(to: CGPoint(x: px, y: py))
            ctx.addLine(to: CGPoint(x: px + plen, y: py + (rng.next() - 0.5) * b * 0.03))
            ctx.strokePath()
          }
        }
        if let crown = CGGradient(
          colorsSpace: cs,
          colors: [
            rgba(0xfff8e6, 0),
            rgba(0xfff8e8, 0.08 + max(0, incidence) * 0.10),
            rgba(0xfff8e6, 0),
          ] as CFArray,
          locations: [0, 0.45, 1])
        {
          ctx.drawLinearGradient(
            crown, start: CGPoint(x: 0, y: b * 0.12), end: CGPoint(x: 0, y: b * 0.42), options: [])
        }

      case .brushedMetal:
        if let aniso = CGGradient(
          colorsSpace: cs,
          colors: [
            rgba(0x2a2014, 0.20), rgba(0xfffaec, 0.22), rgba(0xfffcf2, 0.03),
            rgba(0xfffdf4, 0.34), rgba(0x362a1c, 0.12), rgba(0xfff8e6, 0.20), rgba(0x261d12, 0.24),
          ] as CFArray,
          locations: [0, 0.18, 0.38, 0.54, 0.72, 0.88, 1])
        {
          ctx.drawLinearGradient(aniso, start: .zero, end: CGPoint(x: len, y: b * 0.25), options: [])
        }
        let brushCount = min(56, max(20, Int((b * 1.6).rounded())))
        for j in 0..<brushCount {
          let y = (Double(j) / Double(brushCount)) * b + (rng.next() - 0.5) * 0.5
          ctx.setStrokeColor(j % 2 == 0 ? rgba(spec.grainLight.0, spec.grainLight.1) : rgba(spec.grainDark.0, spec.grainDark.1))
          ctx.setLineWidth(max(0.28, b * (0.006 + rng.next() * 0.010)))
          ctx.move(to: CGPoint(x: 0, y: y))
          ctx.addLine(to: CGPoint(x: len, y: y))
          ctx.strokePath()
        }
        ctx.setFillColor(rgba(0xfffdf5, 0.42))
        ctx.fill(CGRect(x: 0, y: b * 0.10, width: len, height: max(0.5, b * 0.032)))
        ctx.setFillColor(rgba(0xfffcf0, 0.30))
        ctx.fill(CGRect(x: 0, y: b * 0.81, width: len, height: max(0.45, b * 0.025)))

      case .matteMetal:
        if let aniso = CGGradient(
          colorsSpace: cs,
          colors: [
            rgba(0x000000, 0.16), rgba(0xfffcf6, 0.07), rgba(0x000000, 0.04),
            rgba(0xfffaf2, 0.09), rgba(0x000000, 0.18),
          ] as CFArray,
          locations: [0, 0.28, 0.55, 0.78, 1])
        {
          ctx.drawLinearGradient(aniso, start: .zero, end: CGPoint(x: len, y: b * 0.2), options: [])
        }
        let specks = min(140, max(40, Int((len * 0.3).rounded())))
        for s in 0..<specks {
          ctx.setFillColor(s % 2 == 1 ? rgba(spec.grainLight.0, spec.grainLight.1) : rgba(spec.grainDark.0, spec.grainDark.1))
          ctx.fill(CGRect(x: rng.next() * len, y: rng.next() * b, width: max(0.7, b * 0.035), height: max(0.5, b * 0.018)))
        }
        ctx.setFillColor(rgba(0xfffcf6, 0.15))
        ctx.fill(CGRect(x: 0, y: b * 0.11, width: len, height: max(0.45, b * 0.026)))
        ctx.setFillColor(rgba(0xfffcf6, 0.09))
        ctx.fill(CGRect(x: 0, y: b * 0.87, width: len, height: max(0.4, b * 0.022)))
      }

      // 3. Directional lighting across perpendicular rails
      if incidence > 0 {
        ctx.setFillColor(rgba(0xfff6e0, 0.14 * incidence))
      } else {
        ctx.setFillColor(rgba(0x1c120a, -0.26 * incidence))
      }
      ctx.fill(CGRect(x: 0, y: 0, width: len, height: b))

      // 4. Outer catchlight & inner rabbet shadow lip
      ctx.setFillColor(incidence > -0.15 ? rgba(spec.outerRimLight.0, spec.outerRimLight.1) : rgba(0xfffaf0, 0.10))
      ctx.fill(CGRect(x: 0, y: 0, width: len, height: max(0.55, b * 0.038)))
      ctx.setFillColor(rgba(spec.innerRabbetDark.0, spec.innerRabbetDark.1))
      ctx.fill(CGRect(x: 0, y: b - max(0.65, b * 0.055), width: len, height: max(0.65, b * 0.055)))

      ctx.restoreGState()

      // 5. Precision 45° miter join seam
      ctx.saveGState()
      ctx.setStrokeColor(rgba(spec.miterDark.0, spec.miterDark.1))
      ctx.setLineWidth(max(0.65, b * 0.028))
      ctx.move(to: .zero)
      ctx.addLine(to: CGPoint(x: b, y: b))
      ctx.strokePath()
      ctx.setStrokeColor(rgba(spec.miterLight.0, spec.miterLight.1))
      ctx.setLineWidth(max(0.45, b * 0.018))
      ctx.move(to: CGPoint(x: b * 0.035, y: 0))
      ctx.addLine(to: CGPoint(x: b + b * 0.035, y: b))
      ctx.strokePath()
      ctx.restoreGState()

      ctx.translateBy(x: len, y: 0)
      ctx.rotate(by: .pi / 2.0)
    }
    ctx.restoreGState()

    // 6. Raised moulding rabbet directional shadow onto matboard
    if w > b * 2.2 && h > b * 2.2 {
      let innerBox = CGRect(x: b, y: b, width: w - b * 2, height: h - b * 2)
      let maxD = max(2.5, b * 0.56)
      let minD = max(1.4, b * 0.18)
      ctx.saveGState()
      ctx.clip(to: innerBox)

      func sideShadow(_ side: Int, _ exposure: Double) {
        let lit = max(0, exposure)
        let d = minD + (maxD - minD) * lit
        let a = 0.13 + 0.30 * lit
        guard let g = CGGradient(
          colorsSpace: cs,
          colors: [rgba(0x160e08, a), rgba(0x1a120c, a * 0.34), rgba(0x1a120c, 0)] as CFArray,
          locations: [0, 0.42, 1])
        else { return }
        switch side {
        case 0: // top
          ctx.drawLinearGradient(g, start: CGPoint(x: 0, y: innerBox.minY), end: CGPoint(x: 0, y: innerBox.minY + d), options: [])
        case 1: // bottom
          ctx.drawLinearGradient(g, start: CGPoint(x: 0, y: innerBox.maxY), end: CGPoint(x: 0, y: innerBox.maxY - d), options: [])
        case 2: // left
          ctx.drawLinearGradient(g, start: CGPoint(x: innerBox.minX, y: 0), end: CGPoint(x: innerBox.minX + d, y: 0), options: [])
        default: // right
          ctx.drawLinearGradient(g, start: CGPoint(x: innerBox.maxX, y: 0), end: CGPoint(x: innerBox.maxX - d, y: 0), options: [])
        }
      }
      sideShadow(0, dy)
      sideShadow(1, -dy)
      sideShadow(2, dx)
      sideShadow(3, -dx)
      ctx.restoreGState()
    }
  }

  // MARK: - Cotton Rag Matboard & 45° Bevel Cut

  static func drawMatBoardTexture(
    _ ctx: CGContext, w: Double, h: Double, inner: CGRect, seed: UInt32, intensity: Double
  ) {
    let short = min(w, h)
    var rng = DemoRNG(seed ^ 0x41a7b0)
    let cs = sRGBSpace
    ctx.saveGState()
    let ring = CGMutablePath()
    ring.addRect(CGRect(x: 0, y: 0, width: w, height: h))
    ring.addRect(inner)
    ctx.addPath(ring)
    ctx.clip(using: .evenOdd)

    if let sheen = CGGradient(
      colorsSpace: cs,
      colors: [rgba(0xfffdf6, 0.20 * intensity), rgba(0xfffcf5, 0), rgba(0x62523e, 0.08 * intensity)] as CFArray,
      locations: [0, 0.5, 1])
    {
      ctx.drawLinearGradient(sheen, start: .zero, end: CGPoint(x: w * 0.72, y: h), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }

    let pebbles = min(220, max(75, Int((short * 0.55).rounded())))
    for i in 0..<pebbles {
      let px = rng.next() * w
      let py = rng.next() * h
      if inner.contains(CGPoint(x: px, y: py)) { continue }
      let r = max(0.45, short * (0.0014 + rng.next() * 0.0024))
      let a = (0.055 + rng.next() * 0.075) * intensity
      ctx.setFillColor(i % 2 == 0 ? rgba(0x66543e, a) : rgba(0xfffdf8, a * 1.5))
      ctx.fillEllipse(in: CGRect(x: px - r, y: py - r, width: r * 2, height: r * 2))
    }

    let fibers = min(110, max(45, Int((short * 0.26).rounded())))
    ctx.setLineCap(.round)
    for i in 0..<fibers {
      let fx = rng.next() * w
      let fy = rng.next() * h
      if inner.contains(CGPoint(x: fx, y: fy)) { continue }
      let len = short * (0.009 + rng.next() * 0.022)
      let ang = rng.next() * .pi * 2
      let a = (0.068 + rng.next() * 0.092) * intensity
      ctx.setStrokeColor(i % 3 == 0 ? rgba(0xfffefa, a * 1.75) : rgba(0x6e583e, a))
      ctx.setLineWidth(max(0.38, short * (0.0006 + rng.next() * 0.0008)))
      ctx.move(to: CGPoint(x: fx, y: fy))
      ctx.addQuadCurve(
        to: CGPoint(x: fx + cos(ang) * len, y: fy + sin(ang) * len),
        control: CGPoint(x: fx + cos(ang + 0.35) * len * 0.5, y: fy + sin(ang + 0.35) * len * 0.5))
      ctx.strokePath()
    }
    ctx.restoreGState()
  }

  static func drawBevelMatCut(
    _ ctx: CGContext, inner: CGRect, bevel: Double, lightAngle: Double, coreHex: Int
  ) {
    guard bevel > 0.35 else { return }
    let ox = inner.minX - bevel, oy = inner.minY - bevel
    let ow = inner.width + bevel * 2, oh = inner.height + bevel * 2
    let dx = cos(lightAngle), dy = sin(lightAngle)
    let cr = Double((coreHex >> 16) & 255)
    let cg = Double((coreHex >> 8) & 255)
    let cb = Double(coreHex & 255)
    func shade(_ delta: Double) -> CGColor {
      CGColor(
        srgbRed: max(0, min(1, (cr + delta) / 255)),
        green: max(0, min(1, (cg + delta * 0.96) / 255)),
        blue: max(0, min(1, (cb + delta * 0.90) / 255)),
        alpha: 1)
    }
    func trap(_ pts: [CGPoint], _ lit: Double) {
      ctx.beginPath()
      ctx.move(to: pts[0])
      for pt in pts.dropFirst() { ctx.addLine(to: pt) }
      ctx.closePath()
      ctx.setFillColor(shade(lit > 0 ? 12 + lit * 16 : -22 + lit * 42))
      ctx.fillPath()
    }
    ctx.saveGState()
    trap([CGPoint(x: ox, y: oy), CGPoint(x: ox + ow, y: oy), CGPoint(x: inner.maxX, y: inner.minY), CGPoint(x: inner.minX, y: inner.minY)], -dy)
    trap([CGPoint(x: ox, y: oy + oh), CGPoint(x: ox + ow, y: oy + oh), CGPoint(x: inner.maxX, y: inner.maxY), CGPoint(x: inner.minX, y: inner.maxY)], dy)
    trap([CGPoint(x: ox, y: oy), CGPoint(x: inner.minX, y: inner.minY), CGPoint(x: inner.minX, y: inner.maxY), CGPoint(x: ox, y: oy + oh)], -dx)
    trap([CGPoint(x: ox + ow, y: oy), CGPoint(x: inner.maxX, y: inner.minY), CGPoint(x: inner.maxX, y: inner.maxY), CGPoint(x: ox + ow, y: oy + oh)], dx)

    ctx.setStrokeColor(rgba(0x403224, 0.22))
    ctx.setLineWidth(max(0.45, bevel * 0.14))
    ctx.stroke(CGRect(x: ox, y: oy, width: ow, height: oh))

    ctx.setStrokeColor(rgba(0x483a2c, 0.24))
    ctx.setLineWidth(max(0.4, bevel * 0.12))
    for (p0, p1) in [
      (CGPoint(x: ox, y: oy), CGPoint(x: inner.minX, y: inner.minY)),
      (CGPoint(x: ox + ow, y: oy), CGPoint(x: inner.maxX, y: inner.minY)),
      (CGPoint(x: ox, y: oy + oh), CGPoint(x: inner.minX, y: inner.maxY)),
      (CGPoint(x: ox + ow, y: oy + oh), CGPoint(x: inner.maxX, y: inner.maxY)),
    ] {
      ctx.move(to: p0)
      ctx.addLine(to: p1)
    }
    ctx.strokePath()

    ctx.setStrokeColor(rgba(0x1e160e, 0.34))
    ctx.setLineWidth(max(0.55, bevel * 0.22))
    ctx.stroke(inner)
    ctx.restoreGState()
  }

  static func drawApertureInnerShadow(
    _ ctx: CGContext, rect: CGRect, depth: Double, lightAngleRad: Double, strength: Double
  ) {
    guard depth > 0.3, rect.width > 2, rect.height > 2 else { return }
    let dx = cos(lightAngleRad), dy = sin(lightAngleRad)
    let cs = sRGBSpace
    ctx.saveGState()
    ctx.clip(to: rect)
    func edge(_ side: Int, _ exp: Double) {
      let lit = max(0, exp)
      let a = strength * (0.28 + 0.86 * lit)
      let span = (side < 2 ? rect.height : rect.width) * 0.14
      let d = min(span, depth * (0.28 + 0.96 * lit))
      guard let g = CGGradient(
        colorsSpace: cs,
        colors: [rgba(0x140e08, a), rgba(0x18100a, a * 0.30), rgba(0x18100a, 0)] as CFArray,
        locations: [0, 0.45, 1])
      else { return }
      switch side {
      case 0:
        ctx.drawLinearGradient(g, start: CGPoint(x: 0, y: rect.minY), end: CGPoint(x: 0, y: rect.minY + d), options: [])
      case 1:
        ctx.drawLinearGradient(g, start: CGPoint(x: 0, y: rect.maxY), end: CGPoint(x: 0, y: rect.maxY - d), options: [])
      case 2:
        ctx.drawLinearGradient(g, start: CGPoint(x: rect.minX, y: 0), end: CGPoint(x: rect.minX + d, y: 0), options: [])
      default:
        ctx.drawLinearGradient(g, start: CGPoint(x: rect.maxX, y: 0), end: CGPoint(x: rect.maxX - d, y: 0), options: [])
      }
    }
    edge(0, dy)
    edge(1, -dy)
    edge(2, dx)
    edge(3, -dx)
    ctx.restoreGState()
  }

  // MARK: - Architectural Plaster Arch Wall (`drawGalleryArchWall`)

  private static func drawGalleryArchWall(_ ctx: CGContext, rect: CGRect, dark: Bool) {
    let w = rect.width, h = rect.height
    let count = w / max(1, h) > 1.35 ? 3 : 2
    let gap = w * 0.048
    let archW = (w - gap * Double(count + 1)) / Double(count)
    let archTop = h * 0.022
    let archH = h * 0.96
    let r = archW * 0.5
    let cs = sRGBSpace

    ctx.saveGState()
    ctx.translateBy(x: rect.minX, y: rect.minY)
    for i in 0..<count {
      let ax = gap + Double(i) * (archW + gap)
      let p = CGMutablePath()
      p.move(to: CGPoint(x: ax, y: archTop + archH))
      p.addLine(to: CGPoint(x: ax, y: archTop + r))
      p.addArc(center: CGPoint(x: ax + r, y: archTop + r), radius: r, startAngle: .pi, endAngle: 0, clockwise: false)
      p.addLine(to: CGPoint(x: ax + archW, y: archTop + archH))
      p.closeSubpath()

      ctx.saveGState()
      ctx.addPath(p)
      ctx.clip()
      let cols: [CGColor] = dark
        ? [rgba(0x000000, 0.34), rgba(0x000000, 0.12), rgba(0xfffaf0, 0.05)]
        : [rgba(0x40362a, 0.115), rgba(0x40362a, 0.042), rgba(0xfffefa, 0.22)]
      if let g = CGGradient(colorsSpace: cs, colors: cols as CFArray, locations: [0, 0.42, 1]) {
        ctx.drawLinearGradient(
          g, start: CGPoint(x: ax, y: archTop), end: CGPoint(x: ax + archW * 0.85, y: archTop + archH * 0.55),
          options: [.drawsAfterEndLocation])
      }
      ctx.restoreGState()

      ctx.addPath(p)
      ctx.setStrokeColor(dark ? rgba(0xfffcf5, 0.11) : rgba(0x746858, 0.20))
      ctx.setLineWidth(max(1.2, min(w, h) * 0.0026))
      ctx.strokePath()
    }
    ctx.restoreGState()
  }

  // MARK: - Architectural Wainscot Paneling (`drawPhysicalWainscot`)

  private static func drawPhysicalWainscot(_ ctx: CGContext, rect: CGRect, dark: Bool) {
    let w = rect.width, h = rect.height
    guard w > 4, h > 4 else { return }
    let cs = sRGBSpace

    ctx.saveGState()
    ctx.translateBy(x: rect.minX, y: rect.minY)
    ctx.clip(to: CGRect(x: 0, y: 0, width: w, height: h))

    // 1. Base wainscot wall tone
    let baseCols: [CGColor] = dark
      ? [rgba(0x403c37, 0.84), rgba(0x2a2724, 0.94)]
      : [rgba(0xe9e3d8, 1), rgba(0xe4ddd1, 1), rgba(0xdbd2c4, 1)]
    let baseLocs: [CGFloat] = dark ? [0, 1] : [0, 0.55, 1]
    if let g = CGGradient(colorsSpace: cs, colors: baseCols as CFArray, locations: baseLocs) {
      ctx.drawLinearGradient(g, start: .zero, end: CGPoint(x: 0, y: h), options: [])
    }

    // 2. Stepped top chair-rail cornice moulding
    let railH = h * 0.068
    let railCols: [CGColor] = dark
      ? [rgba(0x6b665f, 1), rgba(0x534f49, 1), rgba(0x3e3b37, 1), rgba(0x5a554f, 1), rgba(0x292724, 1)]
      : [rgba(0xfcf9f2, 1), rgba(0xf4efe4, 1), rgba(0xcfc5b5, 1), rgba(0xf1eae0, 1), rgba(0xb5a894, 1)]
    if let rg = CGGradient(colorsSpace: cs, colors: railCols as CFArray, locations: [0, 0.26, 0.54, 0.75, 1]) {
      ctx.saveGState()
      ctx.clip(to: CGRect(x: 0, y: 0, width: w, height: railH))
      ctx.drawLinearGradient(rg, start: .zero, end: CGPoint(x: 0, y: railH), options: [])
      ctx.restoreGState()
    }

    // Cast shadow beneath chair rail
    if let sh = CGGradient(
      colorsSpace: cs,
      colors: [
        dark ? rgba(0x000000, 0.42) : rgba(0x443626, 0.22),
        dark ? rgba(0x000000, 0.14) : rgba(0x443626, 0.06),
        rgba(0x000000, 0),
      ] as CFArray,
      locations: [0, 0.45, 1])
    {
      ctx.saveGState()
      ctx.clip(to: CGRect(x: 0, y: railH, width: w, height: h * 0.085))
      ctx.drawLinearGradient(sh, start: CGPoint(x: 0, y: railH), end: CGPoint(x: 0, y: railH + h * 0.085), options: [])
      ctx.restoreGState()
    }

    // 3. Recessed 45°-mitered beveled wall panels
    let panels = max(2, Int((w / (h * 1.48)).rounded()))
    let padX = h * 0.075
    let pt = h * 0.17
    let pb = h * 0.85
    let trimW = max(2.2, h * 0.017)

    func miterRing(
      _ x: Double, _ y: Double, _ rw: Double, _ rh: Double, _ bw: Double,
      top: CGColor, left: CGColor, bot: CGColor, right: CGColor, seam: CGColor
    ) {
      let x2 = x + rw, y2 = y + rh
      let ix = x + bw, iy = y + bw, ix2 = x2 - bw, iy2 = y2 - bw
      guard ix2 > ix, iy2 > iy else { return }
      func fillTrap(_ pts: [CGPoint], _ col: CGColor) {
        ctx.beginPath()
        ctx.move(to: pts[0])
        for pt in pts.dropFirst() { ctx.addLine(to: pt) }
        ctx.closePath()
        ctx.setFillColor(col)
        ctx.fillPath()
      }
      fillTrap([CGPoint(x: x, y: y), CGPoint(x: x2, y: y), CGPoint(x: ix2, y: iy), CGPoint(x: ix, y: iy)], top)
      fillTrap([CGPoint(x: x, y: y), CGPoint(x: ix, y: iy), CGPoint(x: ix, y: iy2), CGPoint(x: x, y: y2)], left)
      fillTrap([CGPoint(x: x, y: y2), CGPoint(x: ix, y: iy2), CGPoint(x: ix2, y: iy2), CGPoint(x: x2, y: y2)], bot)
      fillTrap([CGPoint(x: x2, y: y), CGPoint(x: x2, y: y2), CGPoint(x: ix2, y: iy2), CGPoint(x: ix2, y: iy)], right)

      ctx.setStrokeColor(seam)
      ctx.setLineWidth(max(0.45, bw * 0.08))
      for (p0, p1) in [
        (CGPoint(x: x, y: y), CGPoint(x: ix, y: iy)),
        (CGPoint(x: x2, y: y), CGPoint(x: ix2, y: iy)),
        (CGPoint(x: x, y: y2), CGPoint(x: ix, y: iy2)),
        (CGPoint(x: x2, y: y2), CGPoint(x: ix2, y: iy2)),
      ] {
        ctx.move(to: p0)
        ctx.addLine(to: p1)
      }
      ctx.strokePath()
    }

    for i in 0..<panels {
      let l = (Double(i) * w) / Double(panels) + padX
      let r = (Double(i + 1) * w) / Double(panels) - padX
      let pw = r - l
      let ph = pb - pt
      guard pw >= trimW * 6 else { continue }

      if let fg = CGGradient(
        colorsSpace: cs,
        colors: (dark
          ? [rgba(0x000000, 0.16), rgba(0x000000, 0.08), rgba(0xfffaf0, 0.03)]
          : [rgba(0x625442, 0.065), rgba(0x625442, 0.025), rgba(0xfffdf8, 0.18)]) as CFArray,
        locations: [0, 0.55, 1])
      {
        ctx.saveGState()
        ctx.clip(to: CGRect(x: l, y: pt, width: pw, height: ph))
        ctx.drawLinearGradient(fg, start: CGPoint(x: l, y: pt), end: CGPoint(x: l, y: pb), options: [])
        ctx.restoreGState()
      }

      miterRing(
        l, pt, pw, ph, trimW,
        top: dark ? rgba(0x000000, 0.44) : rgba(0x7a6c58, 0.34),
        left: dark ? rgba(0x000000, 0.30) : rgba(0x847662, 0.22),
        bot: dark ? rgba(0xfffaf0, 0.15) : rgba(0xfffdf8, 0.82),
        right: dark ? rgba(0xfffaf0, 0.09) : rgba(0xfffdf8, 0.58),
        seam: dark ? rgba(0x000000, 0.22) : rgba(0x6e604c, 0.12))

      let gPad = trimW * 1.45
      let beadW = trimW * 0.62
      miterRing(
        l + gPad, pt + gPad, pw - gPad * 2, ph - gPad * 2, beadW,
        top: dark ? rgba(0xfffaf0, 0.14) : rgba(0xfffefa, 0.80),
        left: dark ? rgba(0xfffaf0, 0.08) : rgba(0xfffefa, 0.54),
        bot: dark ? rgba(0x000000, 0.38) : rgba(0x7a6c58, 0.30),
        right: dark ? rgba(0x000000, 0.26) : rgba(0x847662, 0.20),
        seam: dark ? rgba(0x000000, 0.18) : rgba(0x6e604c, 0.10))
    }

    // 4. Floor baseboard plinth
    let baseH = h * 0.085
    if let bg = CGGradient(
      colorsSpace: cs,
      colors: (dark
        ? [rgba(0x5a5650, 1), rgba(0x3e3b37, 1), rgba(0x242220, 1)]
        : [rgba(0xfaf7f0, 1), rgba(0xefe9de, 1), rgba(0xcec3b2, 1)]) as CFArray,
      locations: [0, 0.24, 1])
    {
      ctx.saveGState()
      ctx.clip(to: CGRect(x: 0, y: h - baseH, width: w, height: baseH))
      ctx.drawLinearGradient(bg, start: CGPoint(x: 0, y: h - baseH), end: CGPoint(x: 0, y: h), options: [])
      ctx.restoreGState()
    }
    ctx.setFillColor(dark ? rgba(0x000000, 0.4) : rgba(0x544634, 0.18))
    ctx.fill(CGRect(x: 0, y: h - baseH - 1.5, width: w, height: 1.5))

    ctx.restoreGState()
  }

  // MARK: - Museum Foam-Core Exhibition Placard (`drawGalleryPlacard`)

  private static func drawGalleryPlacard(
    _ ctx: CGContext, card: Card, index: Int, p: Project, itemW: Double, itemH: Double,
    accentHex: Int, scale: Double
  ) {
    let (primary, secondary) = composePlacardLines(card: card, index: index, p: p)
    guard !primary.isEmpty || !secondary.isEmpty else { return }

    let s = min(itemW, itemH)
    let multiRow = !secondary.isEmpty
    let ph = min(max(15.0, s * (multiRow ? 0.108 : 0.082)), multiRow ? 34.0 : 24.0)
    let pw = min(itemW * 0.88, max(ph * 6.8, itemW * 0.64))
    let px = (itemW - pw) * 0.5
    let py = itemH + max(4.0, ph * 0.24)
    let rad = min(2.2, ph * 0.07)
    let cardRect = CGRect(x: px, y: py, width: pw, height: ph)
    let path = CGPath(roundedRect: cardRect, cornerWidth: rad, cornerHeight: rad, transform: nil)
    let cs = sRGBSpace

    ctx.saveGState()
    // Dual-layer museum wall placard shadow
    ctx.saveGState()
    ctx.setShadow(
      offset: CGSize(width: ph * 0.02 * scale, height: -max(1.2, ph * 0.11 * scale)),
      blur: max(2.5, ph * 0.30 * scale),
      color: rgba(0x221a12, 0.14))
    ctx.addPath(path)
    ctx.setFillColor(rgba(0xfaf6ee, 1))
    ctx.fillPath()
    ctx.setShadow(
      offset: CGSize(width: 0, height: -max(0.5, ph * 0.038 * scale)),
      blur: max(0.9, ph * 0.075 * scale),
      color: rgba(0x221a12, 0.16))
    ctx.addPath(path)
    ctx.fillPath()
    ctx.restoreGState()

    // Cotton card fill + spotlight catchlight + delicate hairline border
    ctx.saveGState()
    ctx.addPath(path)
    ctx.clip()
    if let g = CGGradient(
      colorsSpace: cs,
      colors: [rgba(0xfffdf9, 1), rgba(0xfaf6ee, 1), rgba(0xf3ede3, 1)] as CFArray,
      locations: [0, 0.55, 1])
    {
      ctx.drawLinearGradient(g, start: CGPoint(x: px, y: py), end: CGPoint(x: px, y: py + ph), options: [])
    }
    ctx.setStrokeColor(rgba(0xffffff, 0.86))
    ctx.setLineWidth(max(0.55, ph * 0.024))
    ctx.move(to: CGPoint(x: px + rad, y: py + 0.5))
    ctx.addLine(to: CGPoint(x: px + pw - rad, y: py + 0.5))
    ctx.strokePath()
    ctx.setStrokeColor(rgba(0x625444, 0.14))
    ctx.setLineWidth(max(0.5, ph * 0.018))
    ctx.addPath(path)
    ctx.strokePath()
    ctx.restoreGState()

    // Vertical museum accent rule + structured two-tier typography
    let barW = max(1.1, min(2.4, ph * 0.036))
    let barX = px + ph * 0.22
    ctx.setFillColor(rgba(accentHex, 0.62))
    ctx.fill(CGRect(x: barX, y: py + ph * 0.22, width: barW, height: ph * 0.56))

    let tx = barX + barW + max(5, ph * 0.18)
    let availW = px + pw - tx - ph * 0.18
    let fontName = p.craft.titleFont.isEmpty ? "STSongti-SC-Regular" : p.craft.titleFont
    if multiRow {
      let fs1 = min(ph * 0.29, pw * 0.068) * p.craft.letterScale
      let fs2 = min(ph * 0.21, pw * 0.048) * p.craft.letterScale
      drawText(
        ctx, primary,
        in: CGRect(x: tx, y: py + ph * 0.15, width: availW, height: ph * 0.36),
        fontName: fontName, size: fs1, color: rgba(0x3c352d, 0.90), tracking: 0.05, align: -1)
      drawText(
        ctx, secondary,
        in: CGRect(x: tx, y: py + ph * 0.54, width: availW, height: ph * 0.30),
        fontName: "HelveticaNeue", size: fs2, color: rgba(0x3c352d, 0.62), tracking: 0.04, align: -1)
    } else {
      let fs1 = min(ph * 0.38, pw * 0.072) * p.craft.letterScale
      drawText(
        ctx, primary,
        in: CGRect(x: tx, y: py + ph * 0.22, width: availW, height: ph * 0.56),
        fontName: fontName, size: fs1, color: rgba(0x3c352d, 0.90), tracking: 0.05, align: -1)
    }
    ctx.restoreGState()
  }

  private static func composePlacardLines(card: Card, index: Int, p: Project) -> (String, String) {
    if let manual = card.edit.caption?.trimmingCharacters(in: .whitespacesAndNewlines), !manual.isEmpty {
      let parts = manual.split(separator: "\n", maxSplits: 1).map(String.init)
      return (parts[0], parts.count > 1 ? parts[1] : "")
    }
    let a = card.asset
    func val(_ f: ImprintField) -> String {
      switch f {
      case .date:
        return a.date?.formatted(.iso8601.year().month().day()).replacingOccurrences(of: "-", with: ".") ?? ""
      case .time:
        return a.date.map { String($0.formatted(.iso8601.time(includingFractionalSeconds: false)).prefix(5)) } ?? ""
      case .camera:
        return a.camera.trimmingCharacters(in: .whitespaces)
      case .lens:
        return a.lens.trimmingCharacters(in: .whitespaces)
      case .exposure:
        return a.exposure.trimmingCharacters(in: .whitespaces)
      case .name:
        return a.name.replacingOccurrences(of: #"\.[^.]+$"#, with: "", options: .regularExpression)
      case .city:
        if let n = p.atlas.names[a.id] ?? p.atlas.cartography.location(a)?.name { return n }
        guard let lon = a.lon, let lat = a.lat else { return "" }
        return LocalNames.closest(lon, lat) ?? ""
      case .gps:
        guard let lon = a.lon, let lat = a.lat else { return "" }
        return String(format: "%.3f°%@ %.3f°%@", abs(lat), lat >= 0 ? "N" : "S", abs(lon), lon >= 0 ? "E" : "W")
      case .venue:
        return p.finish.venue.isEmpty ? p.craft.venue : p.finish.venue
      case .author:
        return p.craft.author.trimmingCharacters(in: .whitespaces)
      }
    }

    let fields = p.stock.fields.isEmpty ? [.date, .camera, .exposure] : p.stock.fields
    var primaryParts: [String] = []
    var secondaryParts: [String] = []
    for f in fields {
      let v = val(f)
      guard !v.isEmpty else { continue }
      if [.city, .author, .venue, .name, .date].contains(f) && primaryParts.count < 2 {
        primaryParts.append(v)
      } else {
        secondaryParts.append(v)
      }
    }
    if primaryParts.isEmpty && !secondaryParts.isEmpty {
      primaryParts.append(secondaryParts.removeFirst())
    }
    if primaryParts.isEmpty {
      primaryParts.append("WORK NO. \(String(format: "%02d", index + 1))")
    }
    return (primaryParts.joined(separator: "  ·  "), secondaryParts.joined(separator: "  ·  "))
  }

  // MARK: - Helpers

  private static func rgba(_ hex: Int, _ alpha: Double) -> CGColor {
    color(hex, alpha)
  }

  private static func drawText(
    _ ctx: CGContext, _ text: String, in rect: CGRect, fontName: String, size: Double,
    color: CGColor, tracking: Double = 0, align: Int = 0, bold: Bool = false, italic: Bool = false
  ) {
    guard !text.isEmpty, size > 2, rect.width > 2 else { return }
    let font = DemoFontResolver.font(fontName, size: max(3, size), bold: bold, italic: italic)
    let attrs: [NSAttributedString.Key: Any] = [
      .init(kCTFontAttributeName as String): font,
      .init(kCTKernAttributeName as String): tracking * size,
      .init(kCTForegroundColorAttributeName as String): color,
    ]
    let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attrs))
    let w = CTLineGetTypographicBounds(line, nil, nil, nil)
    let sx = min(1.0, rect.width / max(1, w))
    let x: Double = switch align {
    case -1: rect.minX
    case 1: rect.maxX - w * sx
    default: rect.midX - w * sx * 0.5
    }
    ctx.saveGState()
    ctx.translateBy(x: x, y: rect.midY)
    ctx.scaleBy(x: sx, y: -sx)
    if italic {
      ctx.textMatrix = CGAffineTransform(a: 1, b: 0, c: 0.16, d: 1, tx: 0, ty: 0)
    }
    ctx.textPosition = CGPoint(x: 0, y: (CTFontGetDescent(font) - CTFontGetAscent(font)) * 0.5)
    CTLineDraw(line, ctx)
    ctx.restoreGState()
  }
}

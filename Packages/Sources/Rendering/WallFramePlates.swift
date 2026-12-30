import Core
import CoreGraphics
import Foundation

/// 1:1 CoreGraphics port of Demo's Photo Wall physical paper & rigid frame renderer
/// (`client/src/canvas/wallMaterials.ts` + `client/src/canvas/physicalFrames.ts`).
/// Replaces Codex's `Emulsion.msl` fragment-shader approximation with genuine Demo materials across
/// ALL 15 kept Photo Wall frames (`plain`, `gloss`, `instant`, `art`, `memo`, `deckle`, `lace`,
/// `black`, `press`, `kraft`, `film`, `post`, `stamp`, `wood`, `metal`) + legacy fallbacks
/// (`clean`, `arch`, `mat`), in both Classic Realistic and Japanese Minimalist modes.
enum WallFramePlates {

  /// Uniform outer shadow bleed fraction around card box (relative to short side) so multi-layer
  /// paper curl shadows, rigid frame depth shadows, and deckle stray whiskers never clip!
  static let padRatio: Double = 0.22

  private static func paperShadow(_ warmth:Double, _ opacity:Double) -> CGColor {
    CGColor(srgbRed:0.045 + warmth * 0.31, green:0.095 + warmth * 0.06,
      blue:0.25 - warmth * 0.22, alpha:min(1, max(0,opacity)))
  }

  struct Key: Hashable {
    let frame: Frame
    let minimal: Bool
    let aspectBucket: Int        // Int((w/h * 24).rounded())
    let borderBucket: Int        // Int((frameSize * 20).rounded())
    let frameColor: Int
    let postStyle: Int
    let postPaper: Int
    let lightBucket: Int         // quantized to 15°
    let shadowBucket: Int        // 0..10
    let liftBucket: Int          // 0..10
    let softBucket: Int          // 0..10
    let warmBucket: Int          // 0..4
    let variant: Int             // 0..3 deterministic curl/grain variation
    var level: Int               // quantized texture long edge (256..2048)
    var cacheKey: String {
      "\(frame.index)/\(minimal ? 1 : 0)/\(aspectBucket)/\(borderBucket)/\(frameColor)/\(postStyle)/\(postPaper)/\(lightBucket)/\(shadowBucket)/\(liftBucket)/\(softBucket)/\(warmBucket)/\(variant)/\(level)"
    }
  }

  /// Renders the physical backing paper/frame + authentic drop/curl shadow into a padded CGContext.
  /// `cardRect` inside the context is `(pad, pad, w, h)` and `opening` is in card-local `[0..w, 0..h]`.
  static func drawBacking(
    in ctx: CGContext,
    cardSize: CGSize,
    pad: CGFloat,
    opening: CGRect,
    frame: Frame,
    minimal: Bool,
    frameColor: Int,
    postStyle: Int,
    postPaper: Int,
    lightAngleDeg: Double,
    shadowStrength: Double,
    shadowLift: Double,
    shadowSoftness: Double,
    shadowWarmth: Double,
    seed: UInt32
  ) {
    let w = Double(cardSize.width)
    let h = Double(cardSize.height)
    let short = min(w, h)
    guard short > 4 else { return }

    ctx.saveGState()
    ctx.translateBy(x: pad, y: pad)

    if frame == .post {
      drawPostcardMount(
        ctx, w: w, h: h, opening: opening, minimal: minimal,
        paperHex: postPaper, borderStyle: postStyle,
        lightAngleDeg: lightAngleDeg, shadowStrength: shadowStrength,
        shadowLift: shadowLift, shadowSoftness: shadowSoftness, shadowWarmth: shadowWarmth, seed: seed)
      ctx.restoreGState()
      return
    }

    if minimal {
      drawMinimalFrame(
        ctx, w: w, h: h, opening: opening, frame: frame,
        frameColor: frameColor, lightAngleDeg: lightAngleDeg,
        shadowStrength: shadowStrength, shadowLift: shadowLift,
        shadowSoftness: shadowSoftness, shadowWarmth: shadowWarmth, seed: seed)
    } else {
      drawRealisticFrame(
        ctx, w: w, h: h, opening: opening, frame: frame,
        frameColor: frameColor, lightAngleDeg: lightAngleDeg,
        shadowStrength: shadowStrength, shadowLift: shadowLift,
        shadowSoftness: shadowSoftness, shadowWarmth: shadowWarmth,
        seed: seed)
    }
    ctx.restoreGState()
  }

  /// Renders the transparent foreground pass drawn cleanly OVER the HDR/SDR photo opening:
  /// 1) Physically recessed inner aperture drop shadow (`drawApertureInnerShadow`) for rigid/matted/Polaroid/film frames
  /// 2) Whisper-subtle curved photographic paper surface sheen & corner-flex light roll (`drawPhotoPaperSurfaceSheen`,
  ///    peak alpha <= 0.085 so HDR headroom stays completely intact!).
  static func drawFrontOverlay(
    in ctx: CGContext,
    cardSize: CGSize,
    opening: CGRect,
    frame: Frame,
    minimal: Bool,
    lightAngleDeg: Double,
    seed: UInt32
  ) {
    let w = Double(cardSize.width)
    let h = Double(cardSize.height)
    let short = min(w, h)
    guard short > 4 else { return }
    let ang = lightAngleDeg * .pi / 180.0
    let rigid = frame == .wood || frame == .metal
    let recessed: Bool = switch frame {
    case .mat, .instant, .wood, .metal, .film, .arch: true
    default: false
    }

    // 1. Recessed inner aperture drop shadow on photo edges
    if recessed && !(minimal && !rigid) {
      let depthPx = rigid ? short * 0.014 : short * 0.0046
      let alpha = rigid ? (minimal ? 0.14 : 0.26) : 0.095
      GalleryStudio.drawApertureInnerShadow(
        ctx, rect: opening, depth: depthPx, lightAngleRad: ang, strength: alpha)
    }

    // 2. Whisper-subtle curved photo-paper surface sheen & corner-flex light roll (Realistic paper only)
    guard !minimal && !rigid else { return }
    let curlAmp: Double = 0.72
    let curlPattern = Int(seed % 4)
    let isGlossy: Bool = [.gloss, .plain, .instant, .film, .memo].contains(frame)
    let isLuster: Bool = [.black, .lace, .art].contains(frame)
    let cs = CGColorSpace(name: CGColorSpace.sRGB)!

    ctx.saveGState()
    let clip = paperPath(w: w, h: h, frame: frame, seed: seed)
    ctx.addPath(clip)
    ctx.clip()

    if isGlossy || isLuster {
      let gx0 = cos(ang) < 0 ? w : 0
      let gx1 = cos(ang) < 0 ? 0 : w
      // Physically calibrated for linear Display P3 compositing (matches HTML5 sRGB Canvas subtlety 1:1)
      let peak = isGlossy ? 0.024 : 0.014
      if let g = CGGradient(
        colorsSpace: cs,
        colors: [
          rgba(0xfffefa, 0), rgba(0xfffefa, peak * 0.45), rgba(0xffffff, peak),
          rgba(0xfffefa, 0), rgba(0x1c1610, 0.018),
        ] as CFArray,
        locations: [0, 0.24, 0.42, 0.64, 1])
      {
        ctx.drawLinearGradient(
          g, start: CGPoint(x: gx0, y: 0), end: CGPoint(x: gx1, y: h),
          options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
      }
    }

    let bendHi = (isGlossy ? 0.028 : isLuster ? 0.019 : 0.013) * curlAmp
    let bendLo = (isGlossy ? 0.020 : 0.016) * curlAmp
    func cornerFlex(_ cx: Double, _ cy: Double, _ rad: Double) {
      if let fg = CGGradient(
        colorsSpace: cs,
        colors: [
          rgba(0xfffef8, bendHi), rgba(0xfffdf6, bendHi * 0.30),
          rgba(0x2c2218, bendLo), rgba(0x2c2218, 0),
        ] as CFArray,
        locations: [0, 0.48, 0.76, 1])
      {
        ctx.drawRadialGradient(
          fg, startCenter: CGPoint(x: cx, y: cy), startRadius: 0,
          endCenter: CGPoint(x: cx, y: cy), endRadius: rad, options: [.drawsBeforeStartLocation])
      }
    }

    switch curlPattern {
    case 0:
      cornerFlex(w * 0.96, h * 0.96, short * 0.42)
      cornerFlex(w * 0.04, h * 0.96, short * 0.38)
    case 1:
      cornerFlex(w * 0.96, h * 0.96, short * 0.52)
    case 2:
      cornerFlex(w * 0.04, h * 0.96, short * 0.50)
    default:
      if let bg = CGGradient(
        colorsSpace: cs,
        colors: [
          rgba(0x2c2218, 0), rgba(0x2c2218, bendLo * 0.85),
          rgba(0xfffef8, bendHi * 0.72), rgba(0xfffef8, bendHi * 0.35),
        ] as CFArray,
        locations: [0, 0.42, 0.84, 1])
      {
        ctx.saveGState()
        ctx.clip(to: CGRect(x: 0, y: h * 0.65, width: w, height: h * 0.35))
        ctx.drawLinearGradient(bg, start: CGPoint(x: 0, y: h * 0.65), end: CGPoint(x: 0, y: h), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        ctx.restoreGState()
      }
    }

    if frame == .plain {
      let rim = max(0.45, short * 0.0024)
      ctx.setStrokeColor(rgba(0xffffff, 0.42))
      ctx.setLineWidth(rim)
      ctx.move(to: CGPoint(x: rim * 0.5, y: h))
      ctx.addLine(to: CGPoint(x: rim * 0.5, y: rim * 0.5))
      ctx.addLine(to: CGPoint(x: w, y: rim * 0.5))
      ctx.strokePath()
      ctx.setStrokeColor(rgba(0x201a14, 0.14))
      ctx.setLineWidth(max(0.35, short * 0.0018))
      ctx.stroke(CGRect(x: 0, y: 0, width: w, height: h))
    }

    ctx.restoreGState()
  }

  // MARK: - Continuous Paper Perimeter Path (1:1 Demo `paperPath`)

  static func paperPath(w: Double, h: Double, frame: Frame, seed: UInt32) -> CGPath {
    let short = min(w, h)
    if frame != .stamp && frame != .deckle && frame != .lace {
      let r: Double = switch frame {
      case .instant, .film: short * 0.008
      case .mat, .black, .press, .art, .arch: short * 0.004
      case .gloss, .memo: short * 0.0035
      case .clean: short * 0.0018
      case .kraft: short * 0.003
      default: 0
      }
      if r <= 0.1 {
        return CGPath(rect: CGRect(x: 0, y: 0, width: w, height: h), transform: nil)
      }
      return CGPath(roundedRect: CGRect(x: 0, y: 0, width: w, height: h), cornerWidth: r, cornerHeight: r, transform: nil)
    }

    let p = CGMutablePath()
    var rng = DemoRNG(seed ^ 0xdeca_1e00)
    p.move(to: .zero)
    for side in 0..<4 {
      let len = side % 2 == 1 ? h : w
      func pt(_ u: Double, _ v: Double) -> CGPoint {
        switch side {
        case 0: CGPoint(x: u, y: v)
        case 1: CGPoint(x: w - v, y: u)
        case 2: CGPoint(x: w - u, y: h - v)
        default: CGPoint(x: v, y: h - u)
        }
      }
      if frame == .stamp {
        let count = max(4, Int((len / (short * 0.049)).rounded()))
        let step = len / Double(count)
        let r = step * 0.298
        for i in 0..<count {
          let x = (Double(i) + 0.5) * step
          p.addLine(to: pt(x - r, 0))
          p.addCurve(to: pt(x + r, 0), control1: pt(x - r, 1.29 * r), control2: pt(x + r, 1.29 * r))
        }
      } else if frame == .lace {
        let count = max(6, Int((len / (short * 0.044)).rounded()))
        let step = len / Double(count)
        let amp = step * 0.165
        for i in 0..<count {
          let x0 = Double(i) * step
          let xm = x0 + step * 0.5
          let x1 = Double(i + 1) * step
          p.addCurve(to: pt(xm, amp), control1: pt(x0 + step * 0.18, 0), control2: pt(xm - step * 0.18, amp))
          p.addCurve(to: pt(x1, 0), control1: pt(xm + step * 0.18, amp), control2: pt(x1 - step * 0.18, 0))
        }
      } else {
        // Hand-torn deckle edge
        let n = min(380, max(32, Int(ceil((len / short) * 145))))
        var drift = 0.0
        for i in 1..<n {
          drift = drift * 0.80 + (rng.next() - 0.5) * 0.0072
          let u = ((Double(i) + rng.next() * 0.58) * len) / Double(n)
          let v = (drift + (rng.next() - 0.5) * 0.0068) * short
          p.addLine(to: pt(u, v))
        }
      }
      p.addLine(to: pt(len, 0))
    }
    p.closeSubpath()
    return p
  }

  private static func archAperturePath(_ r: CGRect) -> CGPath {
    let rad = min(r.width * 0.48, r.height * 0.44)
    let p = CGMutablePath()
    p.move(to: CGPoint(x: r.minX, y: r.maxY))
    p.addLine(to: CGPoint(x: r.minX, y: r.minY + rad))
    p.addQuadCurve(to: CGPoint(x: r.minX + rad, y: r.minY), control: CGPoint(x: r.minX, y: r.minY))
    p.addLine(to: CGPoint(x: r.maxX - rad, y: r.minY))
    p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.minY + rad), control: CGPoint(x: r.maxX, y: r.minY))
    p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
    p.closeSubpath()
    return p
  }

  // MARK: - 1. Japanese Minimalist Mode (1:1 Demo `drawWallFrameMinimal`)

  private static func drawMinimalFrame(
    _ ctx: CGContext, w: Double, h: Double, opening: CGRect, frame: Frame,
    frameColor: Int, lightAngleDeg: Double, shadowStrength: Double,
    shadowLift: Double, shadowSoftness: Double, shadowWarmth: Double, seed: UInt32
  ) {
    let short = min(w, h)
    let path = paperPath(w: w, h: h, frame: frame, seed: seed)
    let ang = lightAngleDeg * .pi / 180.0
    let dx = cos(ang), dy = sin(ang)
    let soft = 0.15 + shadowSoftness * 1.45
    let elev = max(0.0, shadowLift * 2.0) * (short / 220.0)
    let str = max(0, shadowStrength * 2.6)

    // Calm, even Japanese editorial drop shadow (note: CGContext is Y-down, so CGShadow Y is negated!)
    if elev > 0.015 && str > 0.01 {
      ctx.saveGState()
      ctx.setFillColor(rgba(frame == .film ? 0x2a2927 : frameColor, 1))
      ctx.setShadow(
        offset: CGSize(width: dx * 2.2 * elev, height: -dy * 3.6 * elev),
        blur: max(2.2, 10.5 * elev * soft),
        color: paperShadow(shadowWarmth, min(0.14, 0.095 * (shadowLift * 2.0)) * str))
      ctx.addPath(path); ctx.fillPath()

      ctx.setShadow(
        offset: CGSize(width: dx * 0.5 * elev, height: -dy * elev),
        blur: max(1.0, 2.2 * soft * (short / 220.0)),
        color: paperShadow(shadowWarmth, min(0.11, 0.075 * (shadowLift * 2.0)) * str))
      ctx.addPath(path); ctx.fillPath()
      ctx.restoreGState()
    }

    if frame == .plain { return }

    let baseHex: Int = switch frame {
    case .film: 0x2c2b29
    case .kraft: 0xe5d3ba
    case .gloss, .memo, .clean: 0xffffff
    default: frameColor
    }
    ctx.setFillColor(rgba(baseHex, 1))
    ctx.addPath(path); ctx.fillPath()

    ctx.saveGState()
    ctx.addPath(path); ctx.clip()

    let ix = Double(opening.minX), iy = Double(opening.minY)
    let iw = Double(opening.width), ih = Double(opening.height)

    switch frame {
    case .art:
      let chinTop = iy + ih
      let chinH = h - chinTop
      if chinH > short * 0.06 {
        let tickY = chinTop + chinH * 0.12
        let tickLen = min(iw * 0.045, short * 0.020)
        ctx.setStrokeColor(rgba(0x746656, 0.20))
        ctx.setLineWidth(max(0.45, short * 0.0018))
        ctx.move(to: CGPoint(x: ix, y: tickY)); ctx.addLine(to: CGPoint(x: ix + tickLen, y: tickY))
        ctx.move(to: CGPoint(x: ix + iw - tickLen, y: tickY)); ctx.addLine(to: CGPoint(x: ix + iw, y: tickY))
        ctx.strokePath()
      }
    case .black:
      let rebate = max(1.4, min(ix * 0.22, short * 0.0115))
      ctx.setFillColor(rgba(0x2b2927, 1))
      ctx.fill(CGRect(x: ix - rebate, y: iy - rebate, width: iw + rebate * 2, height: ih + rebate * 2))
    case .press:
      let px = ix * 0.48, py = iy * 0.48
      let pw = w - px * 2, ph = h - py - (h - iy - ih) * 0.44
      let pr = max(1.0, short * 0.006)
      ctx.setStrokeColor(rgba(0x706252, 0.16))
      ctx.setLineWidth(max(0.5, short * 0.0022))
      ctx.addPath(CGPath(roundedRect: CGRect(x: px, y: py, width: pw, height: ph), cornerWidth: pr, cornerHeight: pr, transform: nil))
      ctx.strokePath()
    case .kraft:
      let pad = max(1.6, min(ix * 0.28, short * 0.015))
      ctx.setFillColor(rgba(0xfdfbf7, 1))
      ctx.fill(CGRect(x: ix - pad, y: iy - pad, width: iw + pad * 2, height: ih + pad * 2))
    case .film:
      ctx.setStrokeColor(rgba(0xebe4d8, 0.16))
      ctx.setLineWidth(max(0.45, short * 0.0022))
      ctx.stroke(CGRect(x: ix - 0.3, y: iy - 0.3, width: iw + 0.6, height: ih + 0.6))
    case .mat:
      let off = min(max(1.2, short * 0.006), ix * 0.16)
      ctx.setStrokeColor(rgba(0x685c4e, 0.14))
      ctx.setLineWidth(max(0.45, short * 0.0020))
      ctx.stroke(CGRect(x: ix - off, y: iy - off, width: iw + off * 2, height: ih + off * 2))
    case .arch:
      let off = min(max(1.8, short * 0.009), ix * 0.22)
      ctx.addPath(archAperturePath(CGRect(x: ix - off, y: iy - off, width: iw + off * 2, height: ih + off * 2)))
      ctx.setStrokeColor(rgba(0x685c4e, 0.16))
      ctx.setLineWidth(max(0.45, short * 0.0020))
      ctx.strokePath()
    case .stamp:
      let ox = ix * 0.66, oy = iy * 0.66
      ctx.setStrokeColor(rgba(0x887258, 0.28))
      ctx.setLineWidth(max(0.5, short * 0.0024))
      ctx.stroke(CGRect(x: ox, y: oy, width: w - ox * 2, height: h - oy * 2))
    case .deckle:
      ctx.addPath(path)
      ctx.setStrokeColor(rgba(0xfffefa, 0.82))
      ctx.setLineWidth(max(1.0, short * 0.012))
      ctx.strokePath()
    case .wood, .metal:
      let isWood = frame == .wood
      let railW = isWood ? ix * 0.66 : ix * 0.96
      let topC = isWood ? 0xe4cca8 : 0xe2dacb
      let leftC = isWood ? 0xdfc49c : 0xddd4c4
      let rightC = isWood ? 0xcfaf84 : 0xcec4b2
      let botC = isWood ? 0xc9a87c : 0xc8beb0
      func rail(_ pts: [CGPoint], _ hex: Int) {
        ctx.beginPath()
        ctx.move(to: pts[0]); for pt in pts.dropFirst() { ctx.addLine(to: pt) }
        ctx.closePath(); ctx.setFillColor(rgba(hex, 1)); ctx.fillPath()
      }
      rail([.zero, CGPoint(x: w, y: 0), CGPoint(x: w - railW, y: railW), CGPoint(x: railW, y: railW)], topC)
      rail([.zero, CGPoint(x: railW, y: railW), CGPoint(x: railW, y: h - railW), CGPoint(x: 0, y: h)], leftC)
      rail([CGPoint(x: w, y: 0), CGPoint(x: w, y: h), CGPoint(x: w - railW, y: h - railW), CGPoint(x: w - railW, y: railW)], rightC)
      rail([CGPoint(x: 0, y: h), CGPoint(x: railW, y: h - railW), CGPoint(x: w - railW, y: h - railW), CGPoint(x: w, y: h)], botC)
      ctx.setStrokeColor(isWood ? rgba(0x684c2e, 0.16) : rgba(0x5c5244, 0.16))
      ctx.setLineWidth(max(0.45, short * 0.002))
      for (p0, p1) in [
        (CGPoint.zero, CGPoint(x: railW, y: railW)),
        (CGPoint(x: w, y: 0), CGPoint(x: w - railW, y: railW)),
        (CGPoint(x: 0, y: h), CGPoint(x: railW, y: h - railW)),
        (CGPoint(x: w, y: h), CGPoint(x: w - railW, y: h - railW)),
      ] {
        ctx.move(to: p0); ctx.addLine(to: p1)
      }
      ctx.strokePath()
      ctx.stroke(CGRect(x: railW, y: railW, width: w - railW * 2, height: h - railW * 2))
    default: break
    }

    ctx.setStrokeColor(frame == .film ? rgba(0xfffcf5, 0.10) : rgba(0x5c5042, 0.075))
    ctx.setLineWidth(max(0.4, short * 0.0020))
    ctx.addPath(path); ctx.strokePath()

    if frame != .film && frame != .black {
      ctx.setStrokeColor(rgba(0x302a24, 0.065))
      ctx.setLineWidth(max(0.35, short * 0.0018))
      if frame == .arch {
        ctx.addPath(archAperturePath(opening.insetBy(dx: -0.2, dy: -0.2))); ctx.strokePath()
      } else {
        ctx.stroke(opening.insetBy(dx: -0.2, dy: -0.2))
      }
    }

    ctx.restoreGState()
  }

  // MARK: - 2. Classic Realistic Mode (1:1 Demo `drawWallFrame` + `physicalFrames.ts`)

  private static func drawRealisticFrame(
    _ ctx: CGContext, w: Double, h: Double, opening: CGRect, frame: Frame,
    frameColor: Int, lightAngleDeg: Double, shadowStrength: Double,
    shadowLift: Double, shadowSoftness: Double, shadowWarmth: Double,
    seed: UInt32
  ) {
    let short = min(w, h)
    let path = paperPath(w: w, h: h, frame: frame, seed: seed)
    let ang = lightAngleDeg * .pi / 180.0
    let dx = cos(ang), dy = sin(ang)
    let soft = 0.18 + shadowSoftness * 1.9
    let rigid = frame == .wood || frame == .metal
    let thickCard = frame == .mat || frame == .kraft
    let mediumCard = [.instant, .film, .press, .post, .art].contains(frame)
    let relief: Double = rigid ? 1.0 : thickCard ? 0.42 : mediumCard ? 0.35 : 0.27
    // Scale relative to Demo's reference card size (~220px) so shadow looks identical at every resolution!
    let pxScale = short / 220.0
    let elevUser = max(0.0, shadowLift * 2.1)
    let elev = elevUser * (rigid ? 1 : 0.68 + relief)
    let str = max(0, shadowStrength * 2.6)

    let shR = CGFloat((34.0 + 20.0 * shadowWarmth) / 255.0)
    let shG = CGFloat((30.0 + 10.0 * shadowWarmth) / 255.0)
    let shB = CGFloat((28.0 - 5.0 * shadowWarmth) / 255.0)
    func shCol(_ a: Double) -> CGColor {
      paperShadow(shadowWarmth, a * str)
    }

    // 1. Multi-layer physical paper/frame shadows
    if elev > 0.015 && str > 0.01 {
      func cast(_ ox: Double, _ oy: Double, _ blur: Double, _ alpha: Double) {
        ctx.saveGState()
        ctx.setFillColor(rgba(frameColor, 1))
        ctx.setShadow(
          offset: CGSize(width: dx * ox * elev * pxScale, height: -dy * oy * elev * pxScale),
          blur: max(0.8, blur * pxScale),
          color: shCol(alpha))
        ctx.addPath(path); ctx.fillPath()
        ctx.restoreGState()
      }

      if rigid {
        cast(8.2, 10.2, 20.0 * elev * soft, min(0.30, 0.16 * elev + 0.04))
        cast(1.5, 2.2, 4.0 * max(0.6, soft * 0.6), min(0.34, 0.20 * elev))

        // Visible side moulding thickness lip on shadow-facing edges
        let edge = short * 0.011
        ctx.saveGState()
        ctx.translateBy(x: dx * edge, y: dy * edge)
        ctx.setFillColor(rgba(frame == .wood ? 0x5a3e24 : 0x584b39, 1))
        ctx.addPath(path); ctx.fillPath()
        ctx.restoreGState()
      } else {
        // Authentic thin photo-paper organic asymmetric lower-corner curl shadow!
        let curlStrength = 0.68 * elevUser * str
        let paperFlex = thickCard ? 0.58 : mediumCard ? 0.76 : 1.0
        let curlEff = curlStrength * paperFlex

        if curlEff > 0.04 {
          let curlMode = Int(seed % 4)
          let isNotched = frame == .lace || frame == .stamp || frame == .deckle
          let inset = isNotched ? max(4.5, short * 0.028) : max(1.2, short * 0.008)
          let edgeInset = isNotched ? max(3.5, short * 0.024) : inset * 0.35
          let liftBlur = max(1.8, short * (0.022 + 0.011 * curlEff) * soft)
          let liftY = max(1.2, short * (0.012 + 0.009 * curlEff) * max(0.35, abs(dy))) + (isNotched ? edgeInset * 0.88 : 0)
          let liftX = dx * short * (0.006 + 0.006 * curlEff)
          let curlAlpha = min(0.18, 0.125 * curlEff)

          ctx.saveGState()
          ctx.setFillColor(CGColor(srgbRed: shR, green: shG, blue: shB, alpha: 0.85))
          ctx.setShadow(
            offset: CGSize(width: liftX, height: -liftY),
            blur: liftBlur,
            color: CGColor(srgbRed: shR, green: shG, blue: shB, alpha: CGFloat(curlAlpha)))
          switch curlMode {
          case 0:
            for isRight in [false, true] {
              ctx.beginPath()
              if isRight {
                ctx.move(to: CGPoint(x: w - inset, y: h * 0.58))
                ctx.addQuadCurve(to: CGPoint(x: w * 0.54, y: h - inset), control: CGPoint(x: w * 0.88, y: h * 0.84))
                ctx.addLine(to: CGPoint(x: w - edgeInset, y: h - edgeInset))
              } else {
                ctx.move(to: CGPoint(x: inset, y: h * 0.60))
                ctx.addQuadCurve(to: CGPoint(x: w * 0.46, y: h - inset), control: CGPoint(x: w * 0.12, y: h * 0.85))
                ctx.addLine(to: CGPoint(x: edgeInset, y: h - edgeInset))
              }
              ctx.closePath(); ctx.fillPath()
            }
          case 1:
            ctx.beginPath()
            ctx.move(to: CGPoint(x: w - inset, y: h * 0.42))
            ctx.addQuadCurve(to: CGPoint(x: w * 0.34, y: h - inset), control: CGPoint(x: w * 0.84, y: h * 0.80))
            ctx.addLine(to: CGPoint(x: w - edgeInset, y: h - edgeInset))
            ctx.closePath(); ctx.fillPath()
          case 2:
            ctx.beginPath()
            ctx.move(to: CGPoint(x: inset, y: h * 0.44))
            ctx.addQuadCurve(to: CGPoint(x: w * 0.66, y: h - inset), control: CGPoint(x: w * 0.16, y: h * 0.80))
            ctx.addLine(to: CGPoint(x: edgeInset, y: h - edgeInset))
            ctx.closePath(); ctx.fillPath()
          default:
            ctx.beginPath()
            ctx.move(to: CGPoint(x: w * 0.12, y: h - inset * 1.45))
            ctx.addQuadCurve(to: CGPoint(x: w * 0.88, y: h - inset * 1.45), control: CGPoint(x: w * 0.50, y: h * 0.82))
            ctx.addLine(to: CGPoint(x: w * 0.84, y: h - edgeInset))
            ctx.addQuadCurve(to: CGPoint(x: w * 0.16, y: h - edgeInset), control: CGPoint(x: w * 0.50, y: h - edgeInset * 0.92))
            ctx.closePath(); ctx.fillPath()
          }
          ctx.restoreGState()
        }

        // Whisper-light ambient grounding + tight flush paper contact shadow
        let ambDist = thickCard ? 6.3 : mediumCard ? 5.7 : 4.9
        let ambBlur = thickCard ? 9.0 : mediumCard ? 7.2 : 5.4
        let ambAlpha = thickCard ? 0.092 : mediumCard ? 0.078 : 0.066
        cast(ambDist * 0.82, ambDist, ambBlur * elev * soft, min(0.24, 1.8 * ambAlpha * min(1.4, elevUser)))

        let conDist = thickCard ? 1.15 : mediumCard ? 0.92 : 0.72
        let conBlur = thickCard ? 2.4 : mediumCard ? 2.0 : 1.6
        let conAlpha = thickCard ? 0.165 : mediumCard ? 0.145 : 0.122
        cast(conDist * 0.85, conDist, conBlur * max(0.65, soft * 0.6), min(0.19, conAlpha * min(1.18, elevUser)))
      }
    }

    if frame == .plain { return }

    // 2. Base paper fill + clipped frame craftsmanship
    ctx.setFillColor(rgba(frameColor, 1))
    ctx.addPath(path); ctx.fillPath()

    ctx.saveGState()
    ctx.addPath(path); ctx.clip()

    switch frame {
    case .gloss:
      drawGlossyPrintDetails(ctx, w: w, h: h, inner: opening, lightAngle: ang, seed: seed)
    case .instant:
      drawPolaroidFrameDetails(ctx, w: w, h: h, inner: opening, lightAngle: ang, seed: seed)
    case .art:
      drawArtCardDetails(ctx, w: w, h: h, inner: opening, seed: seed)
    case .memo:
      drawMemoStripDetails(ctx, w: w, h: h, inner: opening, lightAngle: ang, seed: seed)
    case .lace:
      drawVintageScallopDetails(ctx, path: path, w: w, h: h, inner: opening, seed: seed)
    case .black:
      drawBarytaBorderDetails(ctx, w: w, h: h, inner: opening, seed: seed)
    case .press:
      drawLetterpressPlateDetails(ctx, w: w, h: h, inner: opening, lightAngle: ang, seed: seed)
    case .kraft:
      drawKraftMountDetails(ctx, w: w, h: h, inner: opening, lightAngle: ang, seed: seed)
    case .film:
      drawFilmFrameDetails(ctx, w: w, h: h, inner: opening, lightAngle: ang, seed: seed)
    case .deckle:
      GalleryStudio.drawMatBoardTexture(ctx, w: w, h: h, inner: opening, seed: seed, intensity: 1.25)
      drawDeckleEdgeDetails(ctx, path: path, w: w, h: h, short: short, seed: seed)
      let lip = max(0.6, min(Double(opening.minX) * 0.14, short * 0.004))
      ctx.setStrokeColor(rgba(0x4a3524, 0.28))
      ctx.setLineWidth(lip)
      ctx.stroke(opening.insetBy(dx: -lip * 0.5, dy: -lip * 0.5))
    case .stamp:
      GalleryStudio.drawMatBoardTexture(ctx, w: w, h: h, inner: opening, seed: seed, intensity: 1.10)
      drawStampFrameDetails(ctx, path: path, w: w, h: h, inner: opening, short: short)
      let lip = max(0.6, short * 0.0035)
      ctx.setStrokeColor(rgba(0x483826, 0.28))
      ctx.setLineWidth(lip)
      ctx.stroke(opening.insetBy(dx: -lip * 0.5, dy: -lip * 0.5))
    case .wood, .metal:
      GalleryStudio.drawMatBoardTexture(ctx, w: w, h: h, inner: opening, seed: seed, intensity: 0.95)
      let railW = frame == .wood ? Double(opening.minX) * 0.66 : Double(opening.minX) * 0.96
      GalleryStudio.drawMiteredMoulding(
        ctx, w: w, h: h, b: railW, matIndex: frame == .metal ? 3 : 0, seed: seed, lightAngle: ang)
      if frame == .wood {
        let bevelW = min(max(1.2, short * 0.0085), max(0.9, (Double(opening.minX) - railW) * 0.34))
        GalleryStudio.drawBevelMatCut(ctx, inner: opening, bevel: bevelW, lightAngle: ang, coreHex: 0xfffdf7)
      } else {
        ctx.setStrokeColor(rgba(0x1a140e, 0.45))
        ctx.setLineWidth(max(0.65, short * 0.004))
        ctx.stroke(opening)
      }
    case .mat:
      GalleryStudio.drawMatBoardTexture(ctx, w: w, h: h, inner: opening, seed: seed, intensity: 1.05)
      drawPaperCutRim(ctx, w: w, h: h, short: short)
      let bevelW = min(max(0.75, short * 0.0052), Double(opening.minX) * 0.14)
      GalleryStudio.drawBevelMatCut(ctx, inner: opening, bevel: bevelW, lightAngle: ang, coreHex: 0xfffdf8)
    case .clean:
      ctx.setFillColor(rgba(0xffffff, 1))
      ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
      GalleryStudio.drawMatBoardTexture(ctx, w: w, h: h, inner: opening, seed: seed, intensity: 0.36)
      drawPaperCutRim(ctx, w: w, h: h, short: short)
      ctx.setStrokeColor(rgba(0x2c2620, 0.08))
      ctx.setLineWidth(max(0.35, short * 0.0016))
      ctx.stroke(opening.insetBy(dx: -0.15, dy: -0.15))
    case .arch:
      GalleryStudio.drawMatBoardTexture(ctx, w: w, h: h, inner: opening, seed: seed, intensity: 0.92)
      drawPaperCutRim(ctx, w: w, h: h, short: short)
      let outerOff = min(max(2.0, short * 0.011), Double(opening.minX) * 0.28)
      ctx.addPath(archAperturePath(opening.insetBy(dx: -outerOff, dy: -outerOff)))
      ctx.setStrokeColor(rgba(0x74624e, 0.18))
      ctx.setLineWidth(max(0.45, short * 0.0020))
      ctx.strokePath()
      let innerArch = archAperturePath(opening)
      ctx.addPath(innerArch)
      ctx.setStrokeColor(rgba(0xfffefa, 0.88))
      ctx.setLineWidth(max(1.2, short * 0.0072))
      ctx.strokePath()
      ctx.addPath(innerArch)
      ctx.setStrokeColor(rgba(0x403426, 0.22))
      ctx.setLineWidth(max(0.5, short * 0.0024))
      ctx.strokePath()
    case .plain, .post:
      break
    }

    ctx.restoreGState()

    // Stray protruding fine cotton hair tips outside the torn deckle edge!
    if frame == .deckle {
      var rngOut = DemoRNG(seed ^ 0xde91_ee00)
      ctx.saveGState()
      ctx.setLineCap(.round)
      let outFibers = min(96, max(40, Int((short * 0.22).rounded())))
      for i in 0..<outFibers {
        let side = i % 4
        let u = rngOut.next()
        let px = side == 0 ? u * w : side == 1 ? w : side == 2 ? u * w : 0
        let py = side == 0 ? 0 : side == 1 ? u * h : side == 2 ? h : u * h
        let outward = side == 0 ? -Double.pi * 0.5 : side == 1 ? 0 : side == 2 ? Double.pi * 0.5 : Double.pi
        let a = outward + (rngOut.next() - 0.5) * 1.1
        let len = short * (0.004 + rngOut.next() * 0.010)
        ctx.setStrokeColor(rgba(0xfffdf8, 0.68))
        ctx.setLineWidth(max(0.35, short * 0.0014))
        ctx.move(to: CGPoint(x: px, y: py))
        ctx.addLine(to: CGPoint(x: px + cos(a) * len, y: py + sin(a) * len))
        ctx.strokePath()
      }
      ctx.restoreGState()
    }
  }

  // MARK: - Frame-Specific Artisanal Craftsmanship (1:1 `physicalFrames.ts`)

  private static func drawPaperCutRim(_ ctx: CGContext, w: Double, h: Double, short: Double) {
    let rim = max(0.42, short * 0.0024)
    ctx.setStrokeColor(rgba(0xffffff, 0.78))
    ctx.setLineWidth(rim)
    ctx.move(to: CGPoint(x: rim * 0.5, y: h))
    ctx.addLine(to: CGPoint(x: rim * 0.5, y: rim * 0.5))
    ctx.addLine(to: CGPoint(x: w, y: rim * 0.5))
    ctx.strokePath()
    ctx.setStrokeColor(rgba(0x605242, 0.095))
    ctx.setLineWidth(max(0.35, short * 0.0019))
    ctx.stroke(CGRect(x: 0, y: 0, width: w, height: h))
  }

  private static func drawGlossyPrintDetails(
    _ ctx: CGContext, w: Double, h: Double, inner: CGRect, lightAngle: Double, seed: UInt32
  ) {
    let short = min(w, h)
    let cs = CGColorSpace(name: CGColorSpace.sRGB)!
    var rng = DemoRNG(seed ^ 0x9105_5700)

    ctx.setFillColor(rgba(0xfffffd, 0.45))
    ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))

    let gx0 = cos(lightAngle) < 0 ? w : 0
    let gx1 = cos(lightAngle) < 0 ? 0 : w
    if let g = CGGradient(
      colorsSpace: cs,
      colors: [
        rgba(0xffffff, 0.42), rgba(0xffffff, 0.06), rgba(0xffffff, 0.32),
        rgba(0xffffff, 0.02), rgba(0x746c62, 0.08),
      ] as CFArray,
      locations: [0, 0.24, 0.42, 0.54, 1])
    {
      ctx.drawLinearGradient(g, start: CGPoint(x: gx0, y: 0), end: CGPoint(x: gx1, y: h), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }

    ctx.saveGState()
    let ring = CGMutablePath()
    ring.addRect(CGRect(x: 0, y: 0, width: w, height: h))
    ring.addRect(inner)
    ctx.addPath(ring); ctx.clip(using: .evenOdd)
    let specks = min(110, max(36, Int((short * 0.24).rounded())))
    for i in 0..<specks {
      let sz = max(0.45, short * 0.0018)
      ctx.setFillColor(i % 2 == 1 ? rgba(0xffffff, 0.18) : rgba(0x5a544e, 0.028))
      ctx.fill(CGRect(x: rng.next() * w, y: rng.next() * h, width: sz, height: sz))
    }
    ctx.restoreGState()

    drawPaperCutRim(ctx, w: w, h: h, short: short)
    ctx.setStrokeColor(rgba(0x2a241e, 0.12))
    ctx.setLineWidth(max(0.4, short * 0.0022))
    ctx.stroke(inner.insetBy(dx: -0.25, dy: -0.25))
  }

  private static func drawPolaroidFrameDetails(
    _ ctx: CGContext, w: Double, h: Double, inner: CGRect, lightAngle: Double, seed: UInt32
  ) {
    let short = min(w, h)
    let cs = CGColorSpace(name: CGColorSpace.sRGB)!
    var rng = DemoRNG(seed ^ 0x901a_0100)

    // Semi-gloss coated instant-film satin sheen (smooth resin paper — ZERO checkerboard fabric!)
    if let sheen = CGGradient(
      colorsSpace: cs,
      colors: [
        rgba(0xfffefa, 0.30), rgba(0xfffdf8, 0.06), rgba(0xffffff, 0.20),
        rgba(0xfffdf8, 0.02), rgba(0x80705c, 0.10),
      ] as CFArray,
      locations: [0, 0.28, 0.46, 0.56, 1])
    {
      ctx.drawLinearGradient(sheen, start: .zero, end: CGPoint(x: w * 0.9, y: h * 0.85), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }

    ctx.saveGState()
    let ring = CGMutablePath()
    ring.addRect(CGRect(x: 0, y: 0, width: w, height: h))
    ring.addRect(inner)
    ctx.addPath(ring); ctx.clip(using: .evenOdd)
    let specks = min(150, max(50, Int((short * 0.32).rounded())))
    for i in 0..<specks {
      let r = max(0.35, short * 0.0011)
      ctx.setFillColor(i % 2 == 1 ? rgba(0x5a4e40, 0.032) : rgba(0xffffff, 0.09))
      ctx.fillEllipse(in: CGRect(x: rng.next() * w - r, y: rng.next() * h - r, width: r * 2, height: r * 2))
    }

    // Subtle tactile bottom developer-pod cushion band
    let chinH = h - Double(inner.maxY)
    if chinH > short * 0.08,
      let pod = CGGradient(
        colorsSpace: cs,
        colors: [rgba(0x786854, 0), rgba(0xfffefa, 0.22), rgba(0x5c4e3e, 0.14)] as CFArray,
        locations: [0, 0.55, 1])
    {
      ctx.drawLinearGradient(pod, start: CGPoint(x: 0, y: h - chinH * 0.32), end: CGPoint(x: 0, y: h), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }
    ctx.restoreGState()

    drawPaperCutRim(ctx, w: w, h: h, short: short)

    // Delicate stamped emulsion pocket slope (0.25mm recessed lip)
    let step = max(0.55, short * 0.0032)
    let dx = cos(lightAngle), dy = sin(lightAngle)
    let ox = Double(inner.minX) - step, oy = Double(inner.minY) - step
    let ow = Double(inner.width) + step * 2, oh = Double(inner.height) + step * 2
    let ix = Double(inner.minX), iy = Double(inner.minY), iw = Double(inner.width), ih = Double(inner.height)

    ctx.setStrokeColor(rgba(0xffffff, 0.48))
    ctx.setLineWidth(max(0.4, step * 0.36))
    ctx.stroke(CGRect(x: ix - step * 1.05, y: iy - step * 1.05, width: iw + step * 2.1, height: ih + step * 2.1))

    func slope(_ pts: [CGPoint], _ col: CGColor) {
      ctx.beginPath(); ctx.move(to: pts[0])
      for pt in pts.dropFirst() { ctx.addLine(to: pt) }
      ctx.closePath(); ctx.setFillColor(col); ctx.fillPath()
    }
    slope([CGPoint(x: ox, y: oy), CGPoint(x: ox + ow, y: oy), CGPoint(x: ix + iw, y: iy), CGPoint(x: ix, y: iy)], rgba(0x362c22, 0.065 + max(0, dy) * 0.065))
    slope([CGPoint(x: ox, y: oy), CGPoint(x: ix, y: iy), CGPoint(x: ix, y: iy + ih), CGPoint(x: ox, y: oy + oh)], dx > 0 ? rgba(0x362c22, 0.06 + dx * 0.06) : rgba(0xfffefa, 0.48))
    slope([CGPoint(x: ox, y: oy + oh), CGPoint(x: ox + ow, y: oy + oh), CGPoint(x: ix + iw, y: iy + ih), CGPoint(x: ix, y: iy + ih)], rgba(0xffffff, 0.62))
    slope([CGPoint(x: ox + ow, y: oy), CGPoint(x: ix + iw, y: iy), CGPoint(x: ix + iw, y: iy + ih), CGPoint(x: ox + ow, y: oy + oh)], dx < 0 ? rgba(0x362c22, 0.06 - dx * 0.06) : rgba(0xfffefa, 0.42))

    let sealR = min(2.4, short * 0.007)
    ctx.setStrokeColor(rgba(0x1c1814, 0.18))
    ctx.setLineWidth(max(0.45, short * 0.0024))
    ctx.addPath(CGPath(roundedRect: inner, cornerWidth: sealR, cornerHeight: sealR, transform: nil))
    ctx.strokePath()
  }

  private static func drawArtCardDetails(_ ctx: CGContext, w: Double, h: Double, inner: CGRect, seed: UInt32) {
    let short = min(w, h)
    let cs = CGColorSpace(name: CGColorSpace.sRGB)!
    GalleryStudio.drawMatBoardTexture(ctx, w: w, h: h, inner: inner, seed: seed ^ 0xa47c_a400, intensity: 0.56)
    if let wash = CGGradient(
      colorsSpace: cs,
      colors: [rgba(0xfffefb, 0.22), rgba(0xfffefa, 0), rgba(0x70604c, 0.045)] as CFArray,
      locations: [0, 0.55, 1])
    {
      ctx.drawLinearGradient(wash, start: .zero, end: CGPoint(x: w * 0.85, y: h), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }
    drawPaperCutRim(ctx, w: w, h: h, short: short)
    ctx.setStrokeColor(rgba(0x362c22, 0.12))
    ctx.setLineWidth(max(0.4, short * 0.002))
    ctx.stroke(inner.insetBy(dx: -0.2, dy: -0.2))

    let chinTop = Double(inner.maxY), chinH = h - chinTop
    if chinH > short * 0.06 {
      let tickY = chinTop + chinH * 0.12
      let tickLen = min(Double(inner.width) * 0.045, short * 0.022)
      ctx.setStrokeColor(rgba(0x6e5e4c, 0.22))
      ctx.setLineWidth(max(0.45, short * 0.0018))
      ctx.move(to: CGPoint(x: Double(inner.minX), y: tickY)); ctx.addLine(to: CGPoint(x: Double(inner.minX) + tickLen, y: tickY))
      ctx.move(to: CGPoint(x: Double(inner.maxX) - tickLen, y: tickY)); ctx.addLine(to: CGPoint(x: Double(inner.maxX), y: tickY))
      ctx.strokePath()
    }
  }

  private static func drawMemoStripDetails(
    _ ctx: CGContext, w: Double, h: Double, inner: CGRect, lightAngle: Double, seed: UInt32
  ) {
    let short = min(w, h)
    let cs = CGColorSpace(name: CGColorSpace.sRGB)!
    var rng = DemoRNG(seed ^ 0x5741_9000)

    ctx.setFillColor(rgba(0xfffffe, 0.52))
    ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
    let gx0 = cos(lightAngle) < 0 ? w : 0
    let gx1 = cos(lightAngle) < 0 ? 0 : w
    if let g = CGGradient(
      colorsSpace: cs,
      colors: [
        rgba(0xffffff, 0.34), rgba(0xffffff, 0.03), rgba(0xffffff, 0.22),
        rgba(0xffffff, 0), rgba(0x686056, 0.045),
      ] as CFArray,
      locations: [0, 0.32, 0.48, 0.60, 1])
    {
      ctx.drawLinearGradient(g, start: CGPoint(x: gx0, y: 0), end: CGPoint(x: gx1, y: h), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }

    ctx.saveGState()
    let ring = CGMutablePath()
    ring.addRect(CGRect(x: 0, y: 0, width: w, height: h)); ring.addRect(inner)
    ctx.addPath(ring); ctx.clip(using: .evenOdd)
    let specks = min(96, max(32, Int((short * 0.22).rounded())))
    for i in 0..<specks {
      let sz = max(0.4, short * 0.0015)
      ctx.setFillColor(i % 2 == 1 ? rgba(0xffffff, 0.16) : rgba(0x544e48, 0.022))
      ctx.fill(CGRect(x: rng.next() * w, y: rng.next() * h, width: sz, height: sz))
    }
    ctx.restoreGState()

    drawPaperCutRim(ctx, w: w, h: h, short: short)
    ctx.setStrokeColor(rgba(0x26221e, 0.11))
    ctx.setLineWidth(max(0.38, short * 0.0018))
    ctx.stroke(inner.insetBy(dx: -0.2, dy: -0.2))
  }

  private static func drawVintageScallopDetails(
    _ ctx: CGContext, path: CGPath, w: Double, h: Double, inner: CGRect, seed: UInt32
  ) {
    let short = min(w, h)
    let cs = CGColorSpace(name: CGColorSpace.sRGB)!
    var rng = DemoRNG(seed ^ 0x5ca1_1000)

    ctx.setFillColor(rgba(0xf6eedc, 0.58))
    ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
    if let pat = CGGradient(
      colorsSpace: cs,
      colors: [rgba(0xfffcf4, 0.18), rgba(0xd6c09c, 0.08), rgba(0xa8885e, 0.24)] as CFArray,
      locations: [0, 0.72, 1])
    {
      ctx.drawRadialGradient(
        pat, startCenter: CGPoint(x: w * 0.5, y: h * 0.5), startRadius: short * 0.28,
        endCenter: CGPoint(x: w * 0.5, y: h * 0.5), endRadius: hypot(w, h) * 0.56, options: [])
    }
    GalleryStudio.drawMatBoardTexture(ctx, w: w, h: h, inner: inner, seed: seed ^ 0x1958, intensity: 0.72)

    ctx.saveGState()
    let ring = CGMutablePath()
    ring.addRect(CGRect(x: 0, y: 0, width: w, height: h)); ring.addRect(inner)
    ctx.addPath(ring); ctx.clip(using: .evenOdd)
    for _ in 0..<28 {
      let r = max(0.45, short * (0.0014 + rng.next() * 0.0022))
      ctx.setFillColor(rgba(0x94744a, 0.06 + rng.next() * 0.08))
      ctx.fillEllipse(in: CGRect(x: rng.next() * w - r, y: rng.next() * h - r, width: r * 2, height: r * 2))
    }
    ctx.restoreGState()

    if let sheen = CGGradient(
      colorsSpace: cs,
      colors: [rgba(0xfffdf6, 0.26), rgba(0xfffdf6, 0), rgba(0x6e583c, 0.08)] as CFArray,
      locations: [0, 0.5, 1])
    {
      ctx.drawLinearGradient(sheen, start: .zero, end: CGPoint(x: w * 0.8, y: h * 0.9), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }
    ctx.addPath(path)
    ctx.setStrokeColor(rgba(0xfffdf6, 0.68))
    ctx.setLineWidth(max(0.55, short * 0.0048)); ctx.strokePath()
    ctx.addPath(path)
    ctx.setStrokeColor(rgba(0x886e4c, 0.14))
    ctx.setLineWidth(max(0.35, short * 0.0022)); ctx.strokePath()
    ctx.setStrokeColor(rgba(0x483828, 0.20))
    ctx.setLineWidth(max(0.45, short * 0.0024))
    ctx.stroke(inner.insetBy(dx: -0.4, dy: -0.4))
  }

  private static func drawBarytaBorderDetails(_ ctx: CGContext, w: Double, h: Double, inner: CGRect, seed: UInt32) {
    let short = min(w, h)
    let cs = CGColorSpace(name: CGColorSpace.sRGB)!
    var rng = DemoRNG(seed ^ 0xba47_a100)

    GalleryStudio.drawMatBoardTexture(ctx, w: w, h: h, inner: inner, seed: seed ^ 0xba47, intensity: 0.85)
    if let pearl = CGGradient(
      colorsSpace: cs,
      colors: [rgba(0xfffefa, 0.28), rgba(0xfffef9, 0.06), rgba(0xfffdf6, 0.16), rgba(0x6e6252, 0.08)] as CFArray,
      locations: [0, 0.38, 0.62, 1])
    {
      ctx.drawLinearGradient(pearl, start: .zero, end: CGPoint(x: w * 0.85, y: h), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }
    drawPaperCutRim(ctx, w: w, h: h, short: short)

    // Hand-filed darkroom negative-carrier black rebate!
    let rebate = max(1.6, min(Double(inner.minX) * 0.24, short * 0.0135))
    let rx = Double(inner.minX) - rebate, ry = Double(inner.minY) - rebate
    let rw = Double(inner.width) + rebate * 2, rh = Double(inner.height) + rebate * 2

    func filedPath(_ jitterScale: Double) -> CGPath {
      let p = CGMutablePath()
      let step = max(2.6, short * 0.014)
      func trace(_ x0: Double, _ y0: Double, _ x1: Double, _ y1: Double) {
        let len = hypot(x1 - x0, y1 - y0)
        let n = max(14, Int((len / step).rounded()))
        let nx = -(y1 - y0) / len, ny = (x1 - x0) / len
        var drift = 0.0
        for i in 1...n {
          let t = Double(i) / Double(n)
          let cw = min(1.0, min(t, 1.0 - t) * 7.0)
          drift = drift * 0.62 + (rng.next() - 0.5) * rebate * 0.24 * jitterScale
          let j = (drift + (rng.next() - 0.5) * rebate * 0.16 * jitterScale) * (0.45 + 0.55 * cw)
          p.addLine(to: CGPoint(x: x0 + (x1 - x0) * t + nx * j, y: y0 + (y1 - y0) * t + ny * j))
        }
      }
      p.move(to: CGPoint(x: rx, y: ry))
      trace(rx, ry, rx + rw, ry)
      trace(rx + rw, ry, rx + rw, ry + rh)
      trace(rx + rw, ry + rh, rx, ry + rh)
      trace(rx, ry + rh, rx, ry)
      p.closeSubpath()
      return p
    }

    let softBleed = filedPath(1.15)
    let crisp = filedPath(0.85)
    ctx.setFillColor(rgba(0x1a1816, 0.22)); ctx.addPath(softBleed); ctx.fillPath()
    ctx.setFillColor(rgba(0x1b1a18, 1)); ctx.addPath(crisp); ctx.fillPath()
    ctx.setStrokeColor(rgba(0x12110f, 0.62)); ctx.setLineWidth(max(0.6, rebate * 0.22)); ctx.addPath(crisp); ctx.strokePath()
  }

  private static func drawLetterpressPlateDetails(
    _ ctx: CGContext, w: Double, h: Double, inner: CGRect, lightAngle: Double, seed: UInt32
  ) {
    let short = min(w, h)
    let dx = cos(lightAngle), dy = sin(lightAngle)
    GalleryStudio.drawMatBoardTexture(ctx, w: w, h: h, inner: inner, seed: seed ^ 0x91a7e, intensity: 1.32)
    drawPaperCutRim(ctx, w: w, h: h, short: short)

    let px = Double(inner.minX) * 0.46, py = Double(inner.minY) * 0.46
    let pw = w - px * 2, ph = h - py - (h - Double(inner.maxY)) * 0.42
    let pr = max(1.4, short * 0.0085)
    let ridge = max(0.95, short * 0.0056)

    let platePath = CGPath(roundedRect: CGRect(x: px, y: py, width: pw, height: ph), cornerWidth: pr, cornerHeight: pr, transform: nil)
    ctx.setFillColor(rgba(0x62523e, 0.024)); ctx.addPath(platePath); ctx.fillPath()

    ctx.setStrokeColor(rgba(0xfffefa, 0.52)); ctx.setLineWidth(ridge * 1.3)
    ctx.addPath(CGPath(roundedRect: CGRect(x: px - ridge * 0.45, y: py - ridge * 0.45, width: pw + ridge * 0.9, height: ph + ridge * 0.9), cornerWidth: pr + ridge * 0.35, cornerHeight: pr + ridge * 0.35, transform: nil))
    ctx.strokePath()

    ctx.setLineCap(.round)
    func grooveEdge(_ x0: Double, _ y0: Double, _ x1: Double, _ y1: Double, _ exp: Double) {
      let lit = -exp
      ctx.setStrokeColor(lit > 0 ? rgba(0xfffefa, 0.44 + lit * 0.28) : rgba(0x5c4a34, 0.10 + (-lit) * 0.14))
      ctx.setLineWidth(ridge * 0.68)
      ctx.move(to: CGPoint(x: x0, y: y0)); ctx.addLine(to: CGPoint(x: x1, y: y1)); ctx.strokePath()
    }
    grooveEdge(px + pr, py, px + pw - pr, py, dy)
    grooveEdge(px + pr, py + ph, px + pw - pr, py + ph, -dy)
    grooveEdge(px, py + pr, px, py + ph - pr, dx)
    grooveEdge(px + pw, py + pr, px + pw, py + ph - pr, -dx)

    ctx.setStrokeColor(rgba(0x66543e, 0.11)); ctx.setLineWidth(max(0.35, short * 0.0018))
    ctx.addPath(platePath); ctx.strokePath()

    // Blind embossed studio circular chop in lower-right plate margin
    let botSpace = py + ph - Double(inner.maxY)
    if botSpace > short * 0.028 {
      let cs = min(botSpace * 0.52, short * 0.026)
      let cx = Double(inner.maxX) - cs * 0.6, cy = Double(inner.maxY) + botSpace * 0.52
      let r = cs * 0.5
      ctx.setLineWidth(max(0.5, cs * 0.09))
      ctx.setStrokeColor(rgba(0x604e38, 0.22))
      ctx.strokeEllipse(in: CGRect(x: cx - dx * cs * 0.05 - r, y: cy - dy * cs * 0.05 - r, width: cs, height: cs))
      ctx.setStrokeColor(rgba(0xfffefa, 0.75))
      ctx.strokeEllipse(in: CGRect(x: cx + dx * cs * 0.05 - r, y: cy + dy * cs * 0.05 - r, width: cs, height: cs))
    }

    ctx.setStrokeColor(rgba(0x483a2a, 0.20)); ctx.setLineWidth(max(0.45, short * 0.0026))
    ctx.stroke(inner.insetBy(dx: -0.3, dy: -0.3))
  }

  private static func drawKraftMountDetails(
    _ ctx: CGContext, w: Double, h: Double, inner: CGRect, lightAngle: Double, seed: UInt32
  ) {
    let short = min(w, h)
    let cs = CGColorSpace(name: CGColorSpace.sRGB)!
    var rng = DemoRNG(seed ^ 0x4af7_0100)
    let dx = cos(lightAngle), dy = sin(lightAngle)

    if let bg = CGGradient(
      colorsSpace: cs,
      colors: [rgba(0xdfc8a6, 1), rgba(0xd3b790, 1), rgba(0xc5a57b, 1)] as CFArray,
      locations: [0, 0.52, 1])
    {
      ctx.drawLinearGradient(bg, start: .zero, end: CGPoint(x: w * 0.85, y: h), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }

    for i in 0..<12 {
      let mx = rng.next() * w, my = rng.next() * h, mr = short * (0.14 + rng.next() * 0.24)
      if let mg = CGGradient(
        colorsSpace: cs,
        colors: [i % 2 == 1 ? rgba(0xf8ecd6, 0.16) : rgba(0x6e4c2c, 0.10), rgba(0xc8aa82, 0)] as CFArray,
        locations: [0, 1])
      {
        ctx.drawRadialGradient(mg, startCenter: CGPoint(x: mx, y: my), startRadius: 0, endCenter: CGPoint(x: mx, y: my), endRadius: mr, options: [])
      }
    }

    ctx.saveGState()
    let ring = CGMutablePath()
    ring.addRect(CGRect(x: 0, y: 0, width: w, height: h)); ring.addRect(inner)
    ctx.addPath(ring); ctx.clip(using: .evenOdd)
    ctx.setLineCap(.round)
    let fiberCount = min(200, max(80, Int((short * 0.48).rounded())))
    for i in 0..<fiberCount {
      let fx = rng.next() * w, fy = rng.next() * h
      let fl = short * (0.008 + rng.next() * 0.028)
      let ang = (rng.next() > 0.72 ? Double.pi * 0.5 : 0) + (rng.next() - 0.5) * 0.65
      ctx.setStrokeColor(i % 3 == 0 ? rgba(0xfaeed8, 0.28) : rgba(0x604024, 0.22))
      ctx.setLineWidth(max(0.4, short * (0.0008 + rng.next() * 0.0012)))
      ctx.move(to: CGPoint(x: fx, y: fy))
      ctx.addLine(to: CGPoint(x: fx + cos(ang) * fl, y: fy + sin(ang) * fl))
      ctx.strokePath()
    }
    let shives = min(56, max(20, Int((short * 0.14).rounded())))
    for i in 0..<shives {
      let sx = rng.next() * w, sy = rng.next() * h
      let sw = max(0.9, short * (0.004 + rng.next() * 0.008))
      let sh = max(0.45, short * (0.0016 + rng.next() * 0.0026))
      ctx.saveGState()
      ctx.translateBy(x: sx, y: sy); ctx.rotate(by: rng.next() * .pi)
      ctx.setFillColor(i % 4 == 0 ? rgba(0xf8ecd6, 0.34) : rgba(0x482e18, 0.34))
      ctx.fill(CGRect(x: -sw * 0.5, y: -sh * 0.5, width: sw, height: sh))
      ctx.restoreGState()
    }
    ctx.restoreGState()

    ctx.setStrokeColor(rgba(0xfff4e0, 0.36)); ctx.setLineWidth(max(0.45, short * 0.0028))
    ctx.move(to: CGPoint(x: 0.5, y: h)); ctx.addLine(to: CGPoint(x: 0.5, y: 0.5)); ctx.addLine(to: CGPoint(x: w, y: 0.5)); ctx.strokePath()
    ctx.setStrokeColor(rgba(0x5c4024, 0.16)); ctx.setLineWidth(max(0.4, short * 0.0024))
    ctx.stroke(CGRect(x: 0, y: 0, width: w, height: h))

    // Crisp cream photographic print glued ON TOP of kraft cardstock with real tight shadow!
    let printPad = max(1.8, min(Double(inner.minX) * 0.28, short * 0.016))
    let printRect = inner.insetBy(dx: -printPad, dy: -printPad)
    ctx.saveGState()
    ctx.setShadow(
      offset: CGSize(width: dx * short * 0.0032, height: -dy * short * 0.0040),
      blur: max(1.0, short * 0.006),
      color: rgba(0x2a1a0c, 0.30))
    ctx.setFillColor(rgba(0xfcf9f1, 1))
    ctx.fill(printRect)
    ctx.restoreGState()
    ctx.setStrokeColor(rgba(0x54402a, 0.14)); ctx.setLineWidth(max(0.35, short * 0.0018))
    ctx.stroke(printRect)
  }

  private static func drawFilmFrameDetails(
    _ ctx: CGContext, w: Double, h: Double, inner: CGRect, lightAngle: Double, seed: UInt32
  ) {
    let short = min(w, h)
    let cs = CGColorSpace(name: CGColorSpace.sRGB)!
    var rng = DemoRNG(seed ^ 0x0b1a_c400)
    let dx = cos(lightAngle), dy = sin(lightAngle)

    if let bg = CGGradient(
      colorsSpace: cs,
      colors: [rgba(0x282624, 1), rgba(0x201e1c, 1), rgba(0x161514, 1)] as CFArray,
      locations: [0, 0.42, 1])
    {
      ctx.drawLinearGradient(bg, start: .zero, end: CGPoint(x: w * 0.85, y: h), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }
    if let sheen = CGGradient(
      colorsSpace: cs,
      colors: [
        rgba(0xfffaf2, 0.065), rgba(0xfffaf2, 0.01), rgba(0xfffaf2, 0.055),
        rgba(0x000000, 0), rgba(0x000000, 0.16),
      ] as CFArray,
      locations: [0, 0.36, 0.50, 0.62, 1])
    {
      ctx.drawLinearGradient(sheen, start: .zero, end: CGPoint(x: w, y: h * 0.85), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }

    ctx.saveGState()
    let ring = CGMutablePath()
    ring.addRect(CGRect(x: 0, y: 0, width: w, height: h)); ring.addRect(inner)
    ctx.addPath(ring); ctx.clip(using: .evenOdd)
    let specks = min(160, max(56, Int((short * 0.36).rounded())))
    for i in 0..<specks {
      let sz = max(0.45, short * 0.0018)
      ctx.setFillColor(i % 2 == 1 ? rgba(0xfffaf2, 0.036) : rgba(0x000000, 0.22))
      ctx.fill(CGRect(x: rng.next() * w, y: rng.next() * h, width: sz, height: sz))
    }
    ctx.restoreGState()

    let rim = max(0.45, short * 0.0026)
    ctx.setStrokeColor(rgba(0xe8e2d8, 0.18)); ctx.setLineWidth(rim)
    ctx.move(to: CGPoint(x: rim * 0.5, y: h)); ctx.addLine(to: CGPoint(x: rim * 0.5, y: rim * 0.5)); ctx.addLine(to: CGPoint(x: w, y: rim * 0.5)); ctx.strokePath()

    let step = max(0.5, short * 0.0030)
    let ix = Double(inner.minX), iy = Double(inner.minY), iw = Double(inner.width), ih = Double(inner.height)
    let ox = ix - step, oy = iy - step, ow = iw + step * 2, oh = ih + step * 2
    func slope(_ pts: [CGPoint], _ col: CGColor) {
      ctx.beginPath(); ctx.move(to: pts[0]); for pt in pts.dropFirst() { ctx.addLine(to: pt) }
      ctx.closePath(); ctx.setFillColor(col); ctx.fillPath()
    }
    slope([CGPoint(x: ox, y: oy), CGPoint(x: ox + ow, y: oy), CGPoint(x: ix + iw, y: iy), CGPoint(x: ix, y: iy)], rgba(0x000000, 0.28 + max(0, dy) * 0.12))
    slope([CGPoint(x: ox, y: oy), CGPoint(x: ix, y: iy), CGPoint(x: ix, y: iy + ih), CGPoint(x: ox, y: oy + oh)], dx > 0 ? rgba(0x000000, 0.24) : rgba(0xfffaf2, 0.08))
    slope([CGPoint(x: ox, y: oy + oh), CGPoint(x: ox + ow, y: oy + oh), CGPoint(x: ix + iw, y: iy + ih), CGPoint(x: ix, y: iy + ih)], rgba(0xfffaf2, 0.10))
    slope([CGPoint(x: ox + ow, y: oy), CGPoint(x: ix + iw, y: iy), CGPoint(x: ix + iw, y: iy + ih), CGPoint(x: ox + ow, y: oy + oh)], dx < 0 ? rgba(0x000000, 0.24) : rgba(0xfffaf2, 0.07))

    ctx.setStrokeColor(rgba(0xded4c2, 0.15)); ctx.setLineWidth(max(0.45, short * 0.0022))
    ctx.stroke(inner.insetBy(dx: -0.25, dy: -0.25))
  }

  private static func drawDeckleEdgeDetails(
    _ ctx: CGContext, path: CGPath, w: Double, h: Double, short: Double, seed: UInt32
  ) {
    var rng = DemoRNG(seed ^ 0xd3c4_1e00)
    ctx.addPath(path); ctx.setStrokeColor(rgba(0xfffdf7, 0.72)); ctx.setLineWidth(max(1.4, short * 0.022)); ctx.strokePath()
    ctx.addPath(path); ctx.setStrokeColor(rgba(0xfffefa, 0.92)); ctx.setLineWidth(max(0.9, short * 0.010)); ctx.strokePath()
    ctx.addPath(path); ctx.setStrokeColor(rgba(0x846c52, 0.16)); ctx.setLineWidth(max(0.5, short * 0.004)); ctx.strokePath()

    ctx.setLineCap(.round)
    let whiskers = min(120, max(48, Int((short * 0.28).rounded())))
    for i in 0..<whiskers {
      let side = i % 4
      let t = rng.next()
      let px = side == 0 ? t * w : side == 1 ? w : side == 2 ? t * w : 0
      let py = side == 0 ? 0 : side == 1 ? t * h : side == 2 ? h : t * h
      let inward = side == 0 ? Double.pi * 0.5 : side == 1 ? Double.pi : side == 2 ? -Double.pi * 0.5 : 0
      let ang = inward + (rng.next() - 0.5) * 1.4
      let len = short * (0.006 + rng.next() * 0.016)
      ctx.setStrokeColor(i % 3 == 0 ? rgba(0x92785c, 0.22) : rgba(0xfffdf8, 0.78))
      ctx.setLineWidth(max(0.35, short * 0.0014))
      ctx.move(to: CGPoint(x: px, y: py)); ctx.addLine(to: CGPoint(x: px + cos(ang) * len, y: py + sin(ang) * len)); ctx.strokePath()
    }
  }

  private static func drawStampFrameDetails(
    _ ctx: CGContext, path: CGPath, w: Double, h: Double, inner: CGRect, short: Double
  ) {
    ctx.addPath(path); ctx.setStrokeColor(rgba(0xfffef9, 0.76)); ctx.setLineWidth(max(0.7, short * 0.0055)); ctx.strokePath()
    let ox = Double(inner.minX) * 0.64, oy = Double(inner.minY) * 0.64
    let rw = w - ox * 2, rh = h - oy * 2
    let inset2 = max(1.2, short * 0.0085)

    ctx.setStrokeColor(rgba(0x8a6e4e, 0.44)); ctx.setLineWidth(max(0.55, short * 0.0032))
    ctx.stroke(CGRect(x: ox, y: oy, width: rw, height: rh))
    ctx.setStrokeColor(rgba(0x8a6e4e, 0.26)); ctx.setLineWidth(max(0.4, short * 0.0018))
    ctx.stroke(CGRect(x: ox + inset2, y: oy + inset2, width: rw - inset2 * 2, height: rh - inset2 * 2))

    let cs = inset2 * 1.35
    ctx.setFillColor(rgba(0x8a6e4e, 0.34))
    for (cx, cy) in [(ox, oy), (ox + rw - cs, oy), (ox, oy + rh - cs), (ox + rw - cs, oy + rh - cs)] {
      ctx.fill(CGRect(x: cx, y: cy, width: cs, height: cs))
    }
  }

  // MARK: - 3. Vintage Postcard Backing (1:1 Demo `drawPhysicalPostcardMount`)

  private static func drawPostcardMount(
    _ ctx: CGContext, w: Double, h: Double, opening: CGRect, minimal: Bool,
    paperHex: Int, borderStyle: Int, lightAngleDeg: Double,
    shadowStrength: Double, shadowLift: Double, shadowSoftness: Double, shadowWarmth: Double, seed: UInt32
  ) {
    let s = min(w, h)
    let ang = lightAngleDeg * .pi / 180.0
    let dx = cos(ang), dy = sin(ang)
    let pxScale = s / 220.0
    let elev = max(0.0, shadowLift * 2.1)
    let soft = 0.18 + shadowSoftness * 1.9
    let str = max(0, shadowStrength * 2.6)
    let rect = CGRect(x: 0, y: 0, width: w, height: h)

    if minimal {
      if elev > 0.015 && str > 0.01 {
        ctx.saveGState()
        ctx.setFillColor(rgba(paperHex, 1))
        ctx.setShadow(
          offset: CGSize(width: dx * 2.0 * elev * pxScale, height: -dy * 3.4 * elev * pxScale),
          blur: max(2.2, 10.0 * elev * soft * pxScale),
          color: paperShadow(shadowWarmth, min(0.13, 0.095 * elev) * str))
        ctx.fill(rect)
        ctx.restoreGState()
      }
      ctx.setFillColor(rgba(paperHex, 1)); ctx.fill(rect)
      ctx.saveGState(); ctx.clip(to: rect)
      if borderStyle == 0 {
        drawAirmailChevrons(ctx, w: w, h: h, s: s, minimal: true)
      } else if borderStyle == 2 {
        let a1 = s * 0.016, a2 = s * 0.025
        ctx.setStrokeColor(rgba(0x88765e, 0.44)); ctx.setLineWidth(max(0.55, s * 0.0024))
        ctx.stroke(CGRect(x: a1, y: a1, width: w - a1 * 2, height: h - a1 * 2))
        ctx.setStrokeColor(rgba(0x88765e, 0.24)); ctx.setLineWidth(max(0.4, s * 0.0014))
        ctx.stroke(CGRect(x: a2, y: a2, width: w - a2 * 2, height: h - a2 * 2))
      }
      ctx.setStrokeColor(rgba(0x5c5042, 0.08)); ctx.setLineWidth(max(0.4, s * 0.0018)); ctx.stroke(rect)
      ctx.setStrokeColor(rgba(0x40362c, 0.10)); ctx.stroke(opening)
      ctx.restoreGState()
      return
    }

    // Realistic supple postcard curl lift + flush contact shadow
    if elev > 0.015 && str > 0.01 {
      ctx.saveGState()
      ctx.setShadow(
        offset: CGSize(width: dx * 1.6 * elev * pxScale, height: -max(1.6, dy * 3.4 * elev * pxScale)),
        blur: max(2.0, 8.5 * elev * soft * pxScale),
        color: paperShadow(shadowWarmth, 0.13 * str * min(1.0, elev)))
      ctx.setFillColor(rgba(0x8b7b68, 1))
      ctx.beginPath()
      ctx.move(to: CGPoint(x: w * 0.04, y: h * 0.74))
      ctx.addQuadCurve(to: CGPoint(x: w * 0.96, y: h * 0.74), control: CGPoint(x: w * 0.5, y: h * 0.90))
      ctx.addLine(to: CGPoint(x: w * 0.99, y: h * 0.99))
      ctx.addQuadCurve(to: CGPoint(x: w * 0.01, y: h * 0.99), control: CGPoint(x: w * 0.5, y: h * 0.96))
      ctx.closePath(); ctx.fillPath()

      ctx.setShadow(
        offset: CGSize(width: dx * 0.8 * elev * pxScale, height: -dy * 1.1 * elev * pxScale),
        blur: max(1.0, 2.6 * soft * pxScale),
        color: paperShadow(shadowWarmth, 0.15 * str))
      ctx.setFillColor(rgba(paperHex, 1)); ctx.fill(rect)

      ctx.setShadow(
        offset: CGSize(width: dx * 2.0 * elev * pxScale, height: -dy * 2.6 * elev * pxScale),
        blur: max(1.8, 6.8 * elev * soft * pxScale),
        color: rgba(0x241a10, 0.075 * str))
      ctx.fill(rect)
      ctx.restoreGState()
    }

    ctx.saveGState(); ctx.clip(to: rect)
    ctx.setFillColor(rgba(paperHex, 1)); ctx.fill(rect)
    GalleryStudio.drawMatBoardTexture(ctx, w: w, h: h, inner: opening, seed: seed ^ 0x2026, intensity: 0.95)
    drawPaperCutRim(ctx, w: w, h: h, short: s)

    if borderStyle == 0 {
      drawAirmailChevrons(ctx, w: w, h: h, s: s, minimal: false)
    } else if borderStyle == 2 {
      let a1 = s * 0.016, a2 = s * 0.026
      ctx.setStrokeColor(rgba(0x806a4c, 0.72)); ctx.setLineWidth(max(0.65, s * 0.0032))
      ctx.stroke(CGRect(x: a1, y: a1, width: w - a1 * 2, height: h - a1 * 2))
      ctx.setStrokeColor(rgba(0x806a4c, 0.44)); ctx.setLineWidth(max(0.45, s * 0.0018))
      ctx.stroke(CGRect(x: a2, y: a2, width: w - a2 * 2, height: h - a2 * 2))
    }

    ctx.setStrokeColor(rgba(0x423426, 0.22)); ctx.setLineWidth(max(0.6, s * 0.0035))
    ctx.stroke(opening)
    ctx.restoreGState()
  }

  private static func drawAirmailChevrons(_ ctx: CGContext, w: Double, h: Double, s: Double, minimal: Bool) {
    let pitch = w / Double(max(4, 2 * Int((w / (0.143 * s)).rounded())))
    let th = (minimal ? 0.015 : 0.017) * s
    func row(_ y: Double) {
      let count = Int(ceil(w / pitch)) + 1
      for i in -1..<count {
        let x = (Double(i) + 0.08) * pitch
        let pw = pitch * (minimal ? 0.58 : 0.60)
        let isBlue = ((i % 2) + 2) % 2 == 1
        let col = minimal
          ? (isBlue ? rgba(0x7490a4, 0.68) : rgba(0xce846e, 0.68))
          : (isBlue ? rgba(0x3a566c, 0.84) : rgba(0xb6563a, 0.84))
        ctx.beginPath()
        ctx.move(to: CGPoint(x: x, y: y))
        ctx.addLine(to: CGPoint(x: x + pw, y: y))
        ctx.addLine(to: CGPoint(x: x + pw + th * 1.15, y: y + th))
        ctx.addLine(to: CGPoint(x: x + th * 1.15, y: y + th))
        ctx.closePath()
        ctx.setFillColor(col); ctx.fillPath()
        if !minimal {
          ctx.setStrokeColor(isBlue ? rgba(0x223646, 0.22) : rgba(0x803220, 0.22))
          ctx.setLineWidth(max(0.4, th * 0.12))
          ctx.strokePath()
        }
      }
    }
    row(s * 0.008)
    row(h - s * 0.008 - th)
  }

  private static func rgba(_ hex: Int, _ alpha: Double) -> CGColor {
    CGColor(
      srgbRed: CGFloat((hex >> 16) & 255) / 255,
      green: CGFloat((hex >> 8) & 255) / 255,
      blue: CGFloat(hex & 255) / 255,
      alpha: CGFloat(max(0, min(1, alpha))))
  }
}

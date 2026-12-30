import Core
import CoreGraphics
import CoreImage
import Foundation
import Metal

/// Optical Gaussian-blurred shadow & sunlight overlay masks matching Web Demo's
/// `getAtmosphereMasks` (`renderCollage.ts:261-425`) across all 6 lighting presets.
enum AtmosphereMasks {
  private static func rgba(_ r: Double, _ g: Double, _ b: Double, _ a: Double) -> CGColor {
    CGColor(
      srgbRed: CGFloat(max(0, min(255, r)) / 255.0),
      green: CGFloat(max(0, min(255, g)) / 255.0),
      blue: CGFloat(max(0, min(255, b)) / 255.0),
      alpha: CGFloat(max(0, min(1, a))))
  }

  private static func drawLeaf(_ c: CGContext, _ len: Double, _ wid: Double) {
    c.beginPath()
    c.move(to: .zero)
    c.addQuadCurve(to: CGPoint(x: len, y: 0), control: CGPoint(x: len * 0.42, y: -wid))
    c.addQuadCurve(to: .zero, control: CGPoint(x: len * 0.42, y: wid))
    c.closePath()
    c.fillPath()
  }

  private static func blur(_ image: CGImage, radius: Double, width: Int, height: Int) -> CIImage {
    let input = CIImage(cgImage: image)
    let rect = CGRect(x: 0, y: 0, width: width, height: height)
    guard radius > 0.25 else { return input }
    // Clamp edge alpha cleanly to transparent outside bounds, then apply optical Gaussian blur.
    let blurred = input
      .applyingGaussianBlur(sigma: radius)
      .cropped(to: rect)
    return blurred
  }

  static func render(
    mode: Int, intensity: Double, angleDeg: Double, softness: Double, warmth: Double,
    canvasSize: CGSize
  ) -> (shadow: CIImage, light: CIImage)? {
    guard (1...6).contains(mode), intensity > 0.01 else { return nil }
    let aspect = canvasSize.height / max(1, canvasSize.width)
    let mw = 768
    let mh = max(192, min(1024, Int((Double(mw) * aspect).rounded())))
    let w = Double(mw)
    let h = Double(mh)
    let diag = hypot(w, h)
    let inten = max(0, min(1, intensity))
    let soft = max(0.08, min(1.5, softness))
    let wr = max(0, min(1, warmth))
    let cs = CGColorSpace(name: CGColorSpace.sRGB)!

    guard
      let sCtx = CGContext(
        data: nil, width: mw, height: mh, bitsPerComponent: 8, bytesPerRow: mw * 4,
        space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
      let lCtx = CGContext(
        data: nil, width: mw, height: mh, bitsPerComponent: 8, bytesPerRow: mw * 4,
        space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { return nil }

    for ctx in [sCtx, lCtx] {
      ctx.clear(CGRect(x: 0, y: 0, width: w, height: h))
      ctx.translateBy(x: 0, y: h)
      ctx.scaleBy(x: 1, y: -1)
    }

    let theta = (angleDeg - 132.0) * .pi / 180.0
    func project(_ u: Double, _ v: Double) -> CGPoint {
      CGPoint(
        x: w * (0.5 + (u - 0.5) * cos(theta) - (v - 0.5) * sin(theta)),
        y: h * (0.5 + (v - 0.5) * cos(theta) + (u - 0.5) * sin(theta)))
    }
    func sunlight(_ alpha: Double) -> CGColor {
      rgba(255, 251 - 22 * wr, 244 - 69 * wr, alpha)
    }
    func coolShadow(_ alpha: Double) -> CGColor {
      rgba(39 - 8 * wr, 47 - 4 * wr, 65 + 11 * wr, alpha)
    }

    switch mode {
    case 2: // shoji (纸窗)
      let p = project(0.12, 0.25)
      if let g = CGGradient(colorsSpace: cs, colors: [sunlight(0.24 * inten), sunlight(0)] as CFArray, locations: [0, 1]) {
        lCtx.drawRadialGradient(g, startCenter: p, startRadius: 0, endCenter: p, endRadius: diag * 0.61, options: [])
      }
      for i in -2...6 {
        sCtx.setStrokeColor(coolShadow(inten * 0.22 * max(0.1, 1 - abs(Double(i)) * 0.16)))
        sCtx.setLineWidth(diag * (i % 3 == 0 ? 0.018 : 0.007))
        sCtx.beginPath()
        sCtx.move(to: project(0.14 + Double(i) * 0.19, -0.3))
        sCtx.addLine(to: project(0.38 + Double(i) * 0.24, 1.3))
        sCtx.strokePath()
      }

    case 3: // windowSun (窗光)
      sCtx.setFillColor(coolShadow(0.42 * inten))
      sCtx.fill(CGRect(x: 0, y: 0, width: w, height: h))
      let pts = [project(0.14, 0.08), project(0.72, 0.14), project(0.90, 0.92), project(0.26, 0.84)]
      let pane = CGMutablePath()
      pane.move(to: pts[0])
      for pt in pts.dropFirst() { pane.addLine(to: pt) }
      pane.closeSubpath()

      sCtx.saveGState()
      sCtx.setBlendMode(.destinationOut)
      sCtx.setFillColor(rgba(0, 0, 0, 1))
      sCtx.addPath(pane)
      sCtx.fillPath()
      sCtx.restoreGState()

      sCtx.setStrokeColor(coolShadow(0.42 * inten))
      sCtx.setLineWidth(diag * 0.022)
      sCtx.beginPath()
      sCtx.move(to: CGPoint(x: (pts[0].x + pts[1].x) * 0.5, y: (pts[0].y + pts[1].y) * 0.5))
      sCtx.addLine(to: CGPoint(x: (pts[3].x + pts[2].x) * 0.5, y: (pts[3].y + pts[2].y) * 0.5))
      sCtx.move(to: CGPoint(x: (pts[0].x + pts[3].x) * 0.5, y: (pts[0].y + pts[3].y) * 0.5))
      sCtx.addLine(to: CGPoint(x: (pts[1].x + pts[2].x) * 0.5, y: (pts[1].y + pts[2].y) * 0.5))
      sCtx.strokePath()

      lCtx.saveGState()
      lCtx.addPath(pane)
      lCtx.clip()
      if let lg = CGGradient(
        colorsSpace: cs,
        colors: [sunlight(0.30 * inten), rgba(255, 230, 184, 0.10 * inten)] as CFArray,
        locations: [0, 1])
      {
        lCtx.drawLinearGradient(lg, start: pts[0], end: pts[2], options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
      }
      lCtx.restoreGState()

    case 4: // venetianSoft (百叶)
      sCtx.saveGState()
      sCtx.translateBy(x: w * 0.5, y: h * 0.5)
      sCtx.rotate(by: (angleDeg - 90.0) * .pi / 180.0)
      let span = diag * 1.1
      let slats = 14
      let pitch = span / Double(slats)
      for i in 0..<slats {
        let y = -span * 0.5 + Double(i) * pitch
        let falloff = max(0.08, 1.0 - (Double(i) / Double(slats)) * 0.88)
        sCtx.setFillColor(coolShadow(0.36 * inten * falloff))
        sCtx.fill(CGRect(x: -span * 0.6, y: y, width: span * 1.2, height: pitch * 0.44))
      }
      sCtx.restoreGState()
      if let lg = CGGradient(
        colorsSpace: cs, colors: [sunlight(0.24 * inten), rgba(255, 234, 194, 0)] as CFArray, locations: [0, 1])
      {
        lCtx.drawLinearGradient(lg, start: .zero, end: CGPoint(x: w * 0.85, y: h * 0.85), options: [])
      }

    case 5: // prismWarm (棱镜)
      let origin = project(0.12, 0.10)
      if let beam = CGGradient(
        colorsSpace: cs,
        colors: [sunlight(0.24 * inten), rgba(255, 230, 189, 0.07 * inten), rgba(255, 230, 189, 0)] as CFArray,
        locations: [0, 0.45, 1])
      {
        lCtx.drawRadialGradient(beam, startCenter: origin, startRadius: 0, endCenter: origin, endRadius: diag * 0.62, options: [])
      }
      let specs: [(Double, Double, Double, Double, Double)] = [
        (250, 173, 173, 0.20, 0.16),
        (252, 224, 158, 0.24, 0.18),
        (184, 235, 199, 0.27, 0.20),
        (173, 209, 250, 0.30, 0.22),
      ]
      for (r, g, b, cx, cy) in specs {
        let pt = project(cx, cy)
        if let grad = CGGradient(
          colorsSpace: cs, colors: [rgba(r, g, b, 0.22 * inten), rgba(r, g, b, 0)] as CFArray, locations: [0, 1])
        {
          lCtx.drawRadialGradient(grad, startCenter: pt, startRadius: 0, endCenter: pt, endRadius: diag * 0.13, options: [])
        }
      }
      if let shg = CGGradient(
        colorsSpace: cs, colors: [rgba(41, 48, 64, 0), rgba(41, 48, 64, 0.20 * inten)] as CFArray, locations: [0.35, 1])
      {
        sCtx.drawRadialGradient(
          shg, startCenter: origin, startRadius: diag * 0.2,
          endCenter: project(0.85, 0.85), endRadius: diag * 0.8, options: [.drawsAfterEndLocation])
      }

    case 6: // goldenRim (金边)
      if let wg = CGGradient(
        colorsSpace: cs,
        colors: [
          rgba(255, 199 + 30 * (1 - wr), 122 + 72 * (1 - wr), 0.36 * inten),
          rgba(255, 209, 143, 0.12 * inten),
          rgba(255, 219, 173, 0),
        ] as CFArray,
        locations: [0, 0.42, 1])
      {
        lCtx.drawLinearGradient(
          wg, start: project(0, 0), end: project(1, 0.88),
          options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
      }
      if let cg = CGGradient(
        colorsSpace: cs, colors: [coolShadow(0), coolShadow(0.30 * inten)] as CFArray, locations: [0.38, 1])
      {
        sCtx.drawLinearGradient(
          cg, start: project(0.1, 0.1), end: project(1, 1),
          options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
      }

    default: // 1 = komorebi (树影)
      var rng = DemoRNG(0x2026_B07A)
      let branches: [(Double, Double, Double, Double, Double, Double, Int)] = [
        (-w * 0.05, h * 0.06, w * 0.18, h * 0.20, w * 0.36, h * 0.08, 16),
        (-w * 0.04, h * 0.44, w * 0.14, h * 0.52, w * 0.29, h * 0.38, 12),
        (w * 1.05, h * 0.18, w * 0.84, h * 0.28, w * 0.72, h * 0.14, 13),
        (w * 0.88, h * 1.04, w * 0.76, h * 0.84, w * 0.92, h * 0.70, 11),
      ]
      sCtx.saveGState()
      sCtx.translateBy(x: w * 0.5, y: h * 0.5)
      sCtx.scaleBy(x: w, y: h)
      sCtx.rotate(by: theta)
      sCtx.scaleBy(x: 1 / w, y: 1 / h)
      sCtx.translateBy(x: -w * 0.5, y: -h * 0.5)
      sCtx.setStrokeColor(rgba(38, 48, 43, 0.34 * inten))
      sCtx.setFillColor(rgba(38, 48, 43, 0.30 * inten))
      sCtx.setLineCap(.round)
      for (x0, y0, cx, cy, x2, y2, leaves) in branches {
        sCtx.setLineWidth(max(3, diag * 0.009))
        sCtx.beginPath()
        sCtx.move(to: CGPoint(x: x0, y: y0))
        sCtx.addQuadCurve(to: CGPoint(x: x2, y: y2), control: CGPoint(x: cx, y: cy))
        sCtx.strokePath()
        for i in 0..<leaves {
          let t = 0.08 + rng.next() * 0.90
          let omt = 1 - t
          let bx = omt * omt * x0 + 2 * omt * t * cx + t * t * x2
          let by = omt * omt * y0 + 2 * omt * t * cy + t * t * y2
          let side = i % 2 == 0 ? 1.0 : -1.0
          let tangent = atan2(omt * (cy - y0) + t * (y2 - cy), omt * (cx - x0) + t * (x2 - cx))
          let ang = tangent + side * (0.42 + rng.next() * 1.05)
          let lLen = diag * (0.055 + rng.next() * 0.05)
          let lWid = lLen * (0.24 + rng.next() * 0.12)
          sCtx.saveGState()
          sCtx.translateBy(x: bx, y: by)
          sCtx.rotate(by: ang)
          drawLeaf(sCtx, lLen, lWid)
          sCtx.restoreGState()
        }
      }
      sCtx.restoreGState()

      for _ in 0..<14 {
        let p = project(0.08 + rng.next() * 0.84, 0.08 + rng.next() * 0.82)
        let r = diag * (0.06 + rng.next() * 0.10) * max(0.65, soft)
        if let g = CGGradient(
          colorsSpace: cs,
          colors: [rgba(255, 240 + 10 * (1 - wr), 199 + 40 * (1 - wr), 0.18 * inten), rgba(255, 237, 194, 0)] as CFArray,
          locations: [0, 1])
        {
          lCtx.drawRadialGradient(g, startCenter: p, startRadius: 0, endCenter: p, endRadius: r, options: [])
        }
      }
    }

    guard let sImg = sCtx.makeImage(), let lImg = lCtx.makeImage() else { return nil }
    let baseRadius: Double = mode == 1 ? 9 : mode == 4 ? 10 : 16
    let blurPx = max(1.5, baseRadius * soft)
    return (blur(sImg, radius: blurPx, width: mw, height: mh), blur(lImg, radius: blurPx, width: mw, height: mh))
  }
}

extension MetalStudio {
  func atmosphereTextures(_ p: Project, _ canvasSize: CGSize) throws -> (shadow: MTLTexture, light: MTLTexture)? {
    let mode = p.decor.atmosphere
    let strength = p.decor.strength
    guard p.printedWall, (1...6).contains(mode), strength > 0.01 else { return nil }
    let angle = Int(p.craft.direction.rounded())
    let soft = Int((p.craft.diffusion * 100).rounded())
    let warm = Int((p.craft.warmth * 100).rounded())
    let inten = Int((strength * 100).rounded())
    let ratio = Int(((canvasSize.height / max(1, canvasSize.width)) * 100).rounded())
    let baseKey = "atm-v2/\(mode)/\(inten)/\(angle)/\(soft)/\(warm)/\(ratio)"
    let sKey = (baseKey + "/s") as NSString
    let lKey = (baseKey + "/l") as NSString
    if let sh = printCache.shared.object(forKey: sKey), let li = printCache.shared.object(forKey: lKey) {
      return (sh.item, li.item)
    }
    guard
      let pair = AtmosphereMasks.render(
        mode: mode, intensity: Double(inten) / 100, angleDeg: Double(angle),
        softness: Double(soft) / 100, warmth: Double(warm) / 100, canvasSize: canvasSize)
    else { return nil }
    let w = Int(pair.shadow.extent.width)
    let h = Int(pair.shadow.extent.height)
    let limit = max(w, h)
    let sTex = try upload(pair.shadow, limit: limit)
    let lTex = try upload(pair.light, limit: limit)
    printCache.shared.setObject(Texture(sTex), forKey: sKey, cost: sTex.allocatedSize)
    printCache.shared.setObject(Texture(lTex), forKey: lKey, cost: lTex.allocatedSize)
    return (sTex, lTex)
  }
}

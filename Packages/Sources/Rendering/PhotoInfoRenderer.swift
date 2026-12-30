import Core
import CoreGraphics
import CoreText
import Foundation
import Synchronization

/// Resolves any Demo text preset or local macOS font name into a CoreText `CTFont` equipped with
/// an explicit `kCTFontCascadeListAttribute` CJK+Latin fallback chain matching `shared/textStyles.ts`
/// 1:1 — so selecting Latin display presets (`Baskerville`, `HelveticaNeue-Bold`, `AvenirNext-Regular`,
/// `Menlo-Regular`, `DINCondensed-Bold`) pairs Chinese/Japanese glyphs with their intended Songti /
/// Mincho / PingFang Semibold / Kaiti counterparts instead of falling back to plain system Sans.
enum DemoFontResolver {
  private static func canonicalName(_ raw: String, bold: Bool, light: Bool) -> String {
    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    if trimmed.isEmpty { return bold ? "HiraMinProN-W6" : "HiraMinProN-W3" }
    switch trimmed {
    case "HiraginoMinchoProN-W3", "Hiragino Mincho ProN", "HiraMinProN-W3":
      return bold ? "HiraMinProN-W6" : "HiraMinProN-W3"
    case "HiraMinProN-W6":
      return "HiraMinProN-W6"
    case "Baskerville":
      return bold ? "Baskerville-Bold" : "Baskerville"
    case "Georgia":
      return bold ? "Georgia-Bold" : "Georgia"
    case "HelveticaNeue", "Helvetica Neue":
      return bold ? "HelveticaNeue-Bold" : (light ? "HelveticaNeue-Light" : "HelveticaNeue")
    case "HelveticaNeue-Bold":
      return "HelveticaNeue-Bold"
    case "HelveticaNeue-Light":
      return bold ? "HelveticaNeue-Medium" : "HelveticaNeue-Light"
    case "AvenirNext-Regular", "Avenir Next":
      return bold ? "AvenirNext-DemiBold" : "AvenirNext-Regular"
    case "STKaiti", "Kaiti SC", "KaitiSC-Regular":
      return "STKaiti"
    case "Menlo", "Menlo-Regular":
      return bold ? "Menlo-Bold" : "Menlo-Regular"
    case "Menlo-Bold":
      return "Menlo-Bold"
    case "HiraMaruProN-W4", "Hiragino Maru Gothic ProN":
      return "HiraMaruProN-W4"
    case "DINCondensed-Bold", "DIN Condensed":
      return "DINCondensed-Bold"
    case "PingFangSC-Regular", "PingFang SC":
      return bold ? "PingFangSC-Semibold" : (light ? "PingFangSC-Light" : "PingFangSC-Regular")
    case "PingFangSC-Light":
      return bold ? "PingFangSC-Medium" : "PingFangSC-Light"
    case "STSongti-SC-Regular", "Songti SC":
      return bold ? "STSongti-SC-Bold" : "STSongti-SC-Regular"
    default:
      return trimmed
    }
  }

  /// Returns exact CJK+Latin fallback PostScript names matching Demo `TEXT_STYLE_PRESETS`.
  private static func cascadeNames(for primary: String, bold: Bool, light: Bool) -> [String] {
    let low = primary.lowercased()
    if low.contains("hiramin") || low.contains("mincho") || low.contains("song") {
      return bold
        ? ["STSongti-SC-Bold", "HiraMinProN-W6", "STSong", "Georgia-Bold"]
        : ["STSongti-SC-Regular", "HiraMinProN-W3", "STSong", "Georgia"]
    }
    if low.contains("baskerville") || low.contains("georgia") || low.contains("didot")
      || low.contains("palatino") || low.contains("charter") || low.contains("hoefler")
    {
      return bold
        ? ["STSongti-SC-Bold", "HiraMinProN-W6", "Georgia-Bold"]
        : ["STSongti-SC-Regular", "HiraMinProN-W3", "Georgia"]
    }
    if low.contains("kaiti") || low.contains("snell") || low.contains("savoye")
      || low.contains("bradley") || low.contains("noteworthy") || low.contains("chancery")
    {
      return ["STKaiti", "Noteworthy-Light", "BradleyHandITCTT-Bold", "HiraMinProN-W3"]
    }
    if low.contains("menlo") || low.contains("courier") || low.contains("mono") {
      return bold
        ? ["CourierNewPS-BoldMT", "PingFangSC-Semibold", "HiraginoSans-W6"]
        : ["CourierNewPSMT", "PingFangSC-Regular", "HiraginoSans-W3"]
    }
    if low.contains("hiramaru") || low.contains("rounded") {
      return ["HiraMaruProN-W4", "ArialRoundedMTBold", "PingFangSC-Regular"]
    }
    if low.contains("dincondensed") || low.contains("condensed") {
      return ["AvenirNextCondensed-Bold", "PingFangSC-Semibold", "HiraginoSans-W6"]
    }
    if low.contains("helveticaneue-bold") || low.contains("bold") || bold {
      return ["PingFangSC-Semibold", "HiraginoSans-W6", "STSongti-SC-Bold"]
    }
    if low.contains("avenir") || low.contains("helvetica") || low.contains("futura") || low.contains("optima") {
      return light
        ? ["PingFangSC-Light", "HiraginoSansGB-W3", "HiraginoSans-W3"]
        : ["PingFangSC-Regular", "HiraginoSansGB-W3", "HiraginoSans-W3"]
    }
    return light
      ? ["PingFangSC-Light", "HiraMinProN-W3"]
      : ["PingFangSC-Regular", "HiraMinProN-W3"]
  }

  private struct FontKey: Hashable, Sendable {
    let primary: String
    let sizeTenths: Int
    let bold: Bool
    let italic: Bool
    let light: Bool
  }
  // CTFont is immutable and thread-safe once created.
  private final class FontCache: @unchecked Sendable {
    var table = [FontKey: CTFont]()
  }
  private static let cache = Mutex(FontCache())

  static func font(
    _ name: String, size: Double, bold: Bool = false, italic: Bool = false, light: Bool = false
  ) -> CTFont {
    let sz = max(2.5, size)
    let primary = canonicalName(name, bold: bold, light: light)
    let key = FontKey(
      primary: primary, sizeTenths: Int((sz * 10).rounded()),
      bold: bold, italic: italic, light: light)
    if let hit = cache.withLock({ $0.table[key] }) { return hit }
    let roundedSize = Double(key.sizeTenths) / 10.0
    let fallbacks = cascadeNames(for: primary, bold: bold, light: light)
      .filter { $0 != primary }
      .map { CTFontDescriptorCreateWithNameAndSize($0 as CFString, roundedSize) }
    var attrs: [CFString: Any] = [
      kCTFontNameAttribute: primary as CFString,
      kCTFontSizeAttribute: roundedSize as CFNumber,
    ]
    if !fallbacks.isEmpty {
      attrs[kCTFontCascadeListAttribute] = fallbacks as CFArray
    }
    let desc = CTFontDescriptorCreateWithAttributes(attrs as CFDictionary)
    var ct = CTFontCreateWithFontDescriptor(desc, roundedSize, nil)
    if bold {
      if let b = CTFontCreateCopyWithSymbolicTraits(ct, roundedSize, nil, .traitBold, .traitBold) {
        ct = b
      }
    }
    if italic {
      if let it = CTFontCreateCopyWithSymbolicTraits(ct, roundedSize, nil, .traitItalic, .traitItalic) {
        ct = it
      }
    }
    cache.withLock { box in
      if box.table.count >= 256 { box.table.removeAll(keepingCapacity: true) }
      box.table[key] = ct
    }
    return ct
  }
}

/// 1:1 CoreGraphics port of Demo `client/src/canvas/drawPhotoInfo.ts` (`drawStructuredPhotoInfo` +
/// `drawPolaroidPhotoInfo`) rendered in exact zoom-invariant logical box coordinates so zooming in
/// and out NEVER widens or narrows glyphs!
enum PhotoInfoRenderer {
  struct Composed {
    var primary: String
    var corner: String
    var secondary: String
    var footnote: String
    var columns: [(label: String, value: String)]
    var hasContent: Bool {
      !primary.isEmpty || !corner.isEmpty || !secondary.isEmpty || !footnote.isEmpty
    }
  }

  private static func rgba(_ hex: Int, _ alpha: Double) -> CGColor {
    CGColor(
      srgbRed: CGFloat((hex >> 16) & 255) / 255,
      green: CGFloat((hex >> 8) & 255) / 255,
      blue: CGFloat(hex & 255) / 255,
      alpha: CGFloat(max(0, min(1, alpha))))
  }

  /// 1:1 port of Demo `drawFittedText`: uniformly shrinks font size when text exceeds `maxW`
  /// (ZERO horizontal-only squashing!), with exact `textAlign` (-1 left, 0 center, +1 right)
  /// and exact middle baseline alignment.
  static func drawFittedText(
    in ctx: CGContext,
    _ text: String,
    anchorX x: Double,
    centerY y: Double,
    maxWidth maxW: Double,
    fontSize rawSize: Double,
    fontName: String,
    bold: Bool,
    italic: Bool,
    light: Bool = false,
    trackingEm: Double,
    color: CGColor,
    align: Int
  ) {
    guard !text.isEmpty, maxW > 2 else { return }
    var sz = max(3.5, rawSize)

    func makeLine(_ size: Double) -> (CTFont, CTLine, Double) {
      let font = DemoFontResolver.font(fontName, size: size, bold: bold, italic: italic, light: light)
      let attrs: [NSAttributedString.Key: Any] = [
        .init(kCTFontAttributeName as String): font,
        .init(kCTKernAttributeName as String): size * trackingEm,
        .init(kCTForegroundColorAttributeName as String): color,
      ]
      let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attrs))
      let w = CTLineGetTypographicBounds(line, nil, nil, nil)
      return (font, line, w)
    }

    var (font, line, measured) = makeLine(sz)
    if measured > maxW && measured > 0 {
      sz = max(3.0, sz * (maxW / measured))
      (font, line, measured) = makeLine(sz)
      if measured > maxW && measured > 0 {
        sz = max(2.5, sz * (maxW / measured))
        (font, line, measured) = makeLine(sz)
      }
    }

    let drawX: Double = switch align {
    case -1: x
    case 1: x - measured
    default: x - measured * 0.5
    }

    // Apply synthetic italic slant only if the resolved font lacks a true italic trait
    let needsSyntheticItalic = italic && !CTFontGetSymbolicTraits(font).contains(.traitItalic)

    ctx.saveGState()
    ctx.translateBy(x: drawX, y: y)
    ctx.scaleBy(x: 1, y: -1)
    ctx.textMatrix = needsSyntheticItalic
      ? CGAffineTransform(a: 1, b: 0, c: 0.17, d: 1, tx: 0, ty: 0)
      : .identity
    ctx.textPosition = CGPoint(x: 0, y: (CTFontGetDescent(font) - CTFontGetAscent(font)) * 0.5)
    CTLineDraw(line, ctx)
    ctx.restoreGState()
  }

  /// Renders all 5 Demo Photo Info layouts (`0: editorialSplit`, `1: museumCard`, `2: handwrittenNote`,
  /// `3: filmSpec`, `4: minimalStack`) in logical `box` units with exact Demo typography & colors.
  static func drawStructured(
    in ctx: CGContext,
    info: Composed,
    craft v: WallCraft,
    inkHex rawInk: Int,
    box: CGRect,
    onPaper: Bool
  ) {
    guard info.hasContent, box.width >= 12, box.height >= 8 else { return }

    // Fill soft warm translucent strip when rendered directly over a borderless photo
    if !onPaper {
      ctx.setFillColor(rgba(0xfdf9ef, 0.88))
      ctx.fill(CGRect(origin: .zero, size: box.size))
    }

    // Inset vertical breathing room matching Demo `drawPolaroidPhotoInfo`: y + 0.10h, h * 0.80
    let innerBox = onPaper
      ? CGRect(x: box.minX, y: box.minY + box.height * 0.10, width: box.width, height: box.height * 0.80)
      : CGRect(x: box.minX, y: box.minY + box.height * 0.08, width: box.width, height: box.height * 0.84)

    let x = Double(innerBox.minX)
    let y = Double(innerBox.minY)
    let w = Double(innerBox.width)
    let h = Double(innerBox.height)

    // Default Demo Polaroid ink (#4A433B warm charcoal) & accent (#8B7B68 warm taupe)
    // unless the user explicitly changed `p.ink` away from Project's default `0x273330`.
    let inkHex = rawInk == 0x273330 ? 0x4a433b : rawInk
    let accentHex = 0x8b7b68

    let hasCustomPrimary = !v.titleFont.isEmpty && v.titleFont != "Georgia"
    let hasCustomSub = !v.infoFont.isEmpty && v.infoFont != "Menlo"

    let primaryFont: String = hasCustomPrimary
      ? v.titleFont
      : (v.imprint == 2 ? "STKaiti" : v.imprint == 3 ? "Menlo-Regular" : "HiraMinProN-W3")
    let monoFont: String = hasCustomSub
      ? v.infoFont
      : (hasCustomPrimary ? v.titleFont : "Menlo-Regular")
    let subFont: String = hasCustomSub
      ? v.infoFont
      : (hasCustomPrimary ? v.titleFont : "HelveticaNeue-Light")

    let defaultTracking: Double = v.imprint == 3 ? 0.08 : 0.06
    let tracking = abs(v.tracking) > 0.001 ? v.tracking : defaultTracking
    let sc = max(0.5, min(2.2, v.letterScale))
    let hasSecondRow = !info.secondary.isEmpty || !info.footnote.isEmpty

    let padX = max(4.0, w * 0.03)
    let innerX = x + padX
    let innerW = max(10.0, w - padX * 2)

    switch v.imprint {
    case 3:  // filmSpec (暗房参数栏)
      let cols = info.columns.isEmpty ? [("INFO", info.primary)] : Array(info.columns.prefix(4))
      let colCount = max(1, cols.count)
      let ruleY = y + h * 0.14
      ctx.setStrokeColor(rgba(inkHex, 0.22))
      ctx.setLineWidth(max(0.6, h * 0.018))
      ctx.move(to: CGPoint(x: innerX, y: ruleY))
      ctx.addLine(to: CGPoint(x: innerX + innerW, y: ruleY))
      ctx.strokePath()

      let weights = cols.map { max(7.0, min(24.0, Double($0.value.count) + 2.5)) }
      let weightSum = max(1.0, weights.reduce(0, +))
      var cursorX = innerX

      for (i, col) in cols.enumerated() {
        let colW = innerW * weights[i] / weightSum
        let labelFs = min(h * 0.155, colW * 0.16) * sc
        let valFs = min(h * 0.225, colW * 0.20) * sc
        if i > 0 {
          ctx.setStrokeColor(rgba(inkHex, 0.14))
          ctx.setLineWidth(max(0.5, h * 0.014))
          ctx.move(to: CGPoint(x: cursorX, y: y + h * 0.26))
          ctx.addLine(to: CGPoint(x: cursorX, y: y + h * 0.84))
          ctx.strokePath()
        }
        let alignCenter = colCount == 1
        let tx = alignCenter ? cursorX + colW * 0.5 : cursorX + max(4.0, colW * 0.06)
        let avail = alignCenter ? colW * 0.92 : colW * 0.88
        let align = alignCenter ? 0 : -1
        drawFittedText(
          in: ctx, col.label, anchorX: tx, centerY: y + h * 0.36, maxWidth: avail,
          fontSize: labelFs, fontName: monoFont, bold: false, italic: v.italic,
          trackingEm: 0.14, color: rgba(accentHex, 0.78), align: align)
        drawFittedText(
          in: ctx, col.value, anchorX: tx, centerY: y + h * 0.68, maxWidth: avail,
          fontSize: valFs, fontName: monoFont, bold: v.bold, italic: v.italic,
          trackingEm: max(0.02, tracking * 0.45), color: rgba(inkHex, 0.88), align: align)
        cursorX += colW
      }

    case 1:  // museumCard (展馆铭牌)
      let barW = max(1.1, min(3.2, h * 0.030))
      let barX = innerX + max(1.0, h * 0.04)
      let barRect = CGRect(x: barX, y: y + h * 0.24, width: barW, height: h * 0.52)
      ctx.setFillColor(rgba(accentHex, 0.58))
      ctx.addPath(CGPath(roundedRect: barRect, cornerWidth: barW * 0.5, cornerHeight: barW * 0.5, transform: nil))
      ctx.fillPath()

      let tx = barX + barW + max(6.0, h * 0.22)
      let availW = max(8.0, innerX + innerW - tx)
      let row1Y = hasSecondRow ? y + h * 0.35 : y + h * 0.50
      let row2Y = y + h * 0.70
      let fs1 = min(h * (hasSecondRow ? 0.27 : 0.34), w * 0.064) * sc
      let fs2 = min(h * 0.185, w * 0.045) * sc

      if !info.corner.isEmpty {
        drawFittedText(
          in: ctx, info.primary, anchorX: tx, centerY: row1Y, maxWidth: availW * 0.64,
          fontSize: fs1, fontName: primaryFont, bold: v.bold, italic: v.italic,
          trackingEm: tracking, color: rgba(inkHex, 0.90), align: -1)
        drawFittedText(
          in: ctx, info.corner, anchorX: innerX + innerW, centerY: row1Y, maxWidth: availW * 0.33,
          fontSize: fs1 * 0.76, fontName: monoFont, bold: false, italic: v.italic,
          trackingEm: 0.09, color: rgba(accentHex, 0.78), align: 1)
      } else {
        drawFittedText(
          in: ctx, info.primary, anchorX: tx, centerY: row1Y, maxWidth: availW,
          fontSize: fs1, fontName: primaryFont, bold: v.bold, italic: v.italic,
          trackingEm: tracking, color: rgba(inkHex, 0.90), align: -1)
      }
      if hasSecondRow {
        let subText = [info.secondary, info.footnote].filter { !$0.isEmpty }.joined(separator: "   ·   ")
        drawFittedText(
          in: ctx, subText, anchorX: tx, centerY: row2Y, maxWidth: availW,
          fontSize: fs2, fontName: subFont, bold: false, italic: v.italic, light: !hasCustomPrimary && !hasCustomSub,
          trackingEm: 0.04, color: rgba(inkHex, 0.60), align: -1)
      }

    case 2:  // handwrittenNote (手账落款)
      let subParts = [info.corner, info.secondary, info.footnote].filter { !$0.isEmpty }
      let hasSub = !subParts.isEmpty
      let fs1 = min(h * (hasSub ? 0.30 : 0.38), w * 0.075) * sc
      let fs2 = min(h * 0.17, w * 0.044) * sc
      drawFittedText(
        in: ctx, info.primary, anchorX: x + w * 0.5, centerY: hasSub ? y + h * 0.24 : y + h * 0.50,
        maxWidth: innerW * 0.94, fontSize: fs1, fontName: primaryFont, bold: v.bold, italic: v.italic,
        trackingEm: max(0.04, tracking), color: rgba(inkHex, 0.88), align: 0)
      if hasSub {
        let line2 = subParts.prefix(2).joined(separator: "  /  ")
        let line3 = subParts.dropFirst(2).joined(separator: " · ")
        let dashW = min(innerW * 0.14, h * 0.50)
        ctx.setStrokeColor(rgba(accentHex, 0.34))
        ctx.setLineWidth(max(0.5, h * 0.013))
        ctx.move(to: CGPoint(x: x + w * 0.5 - dashW * 0.5, y: y + h * 0.47))
        ctx.addLine(to: CGPoint(x: x + w * 0.5 + dashW * 0.5, y: y + h * 0.47))
        ctx.strokePath()

        drawFittedText(
          in: ctx, line2, anchorX: x + w * 0.5, centerY: line3.isEmpty ? y + h * 0.72 : y + h * 0.68,
          maxWidth: innerW * 0.92, fontSize: fs2, fontName: monoFont, bold: false, italic: v.italic,
          trackingEm: 0.06, color: rgba(inkHex, 0.64), align: 0)
        if !line3.isEmpty {
          drawFittedText(
            in: ctx, line3, anchorX: x + w * 0.5, centerY: y + h * 0.89,
            maxWidth: innerW * 0.88, fontSize: fs2 * 0.88, fontName: monoFont, bold: false, italic: v.italic,
            trackingEm: 0.05, color: rgba(inkHex, 0.52), align: 0)
        }
      }

    case 4:  // minimalStack (极简叠排)
      let row2Parts = [info.corner, info.secondary, info.footnote].filter { !$0.isEmpty }
      let hasRow2 = !row2Parts.isEmpty
      let fs1 = min(h * (hasRow2 ? 0.28 : 0.35), w * 0.066) * sc
      let fs2 = min(h * 0.185, w * 0.045) * sc
      drawFittedText(
        in: ctx, info.primary, anchorX: x + w * 0.5, centerY: hasRow2 ? y + h * 0.35 : y + h * 0.50,
        maxWidth: innerW * 0.94, fontSize: fs1, fontName: primaryFont, bold: v.bold, italic: v.italic,
        trackingEm: max(0.06, tracking), color: rgba(inkHex, 0.88), align: 0)
      if hasRow2 {
        drawFittedText(
          in: ctx, row2Parts.joined(separator: "   ·   "), anchorX: x + w * 0.5, centerY: y + h * 0.71,
          maxWidth: innerW * 0.92, fontSize: fs2, fontName: subFont, bold: false, italic: v.italic,
          light: !hasCustomPrimary && !hasCustomSub, trackingEm: 0.06, color: rgba(inkHex, 0.58), align: 0)
      }

    default:  // 0: editorialSplit (报刊双栏)
      let row1Y = hasSecondRow ? y + h * 0.34 : y + h * 0.50
      let row2Y = y + h * 0.72
      let fs1 = min(h * (hasSecondRow ? 0.27 : 0.34), w * 0.068) * sc
      let fs2 = min(h * 0.19, w * 0.048) * sc

      if !info.primary.isEmpty && !info.corner.isEmpty {
        drawFittedText(
          in: ctx, info.primary, anchorX: innerX, centerY: row1Y, maxWidth: innerW * 0.60,
          fontSize: fs1, fontName: primaryFont, bold: v.bold, italic: v.italic,
          trackingEm: tracking, color: rgba(inkHex, 0.90), align: -1)
        drawFittedText(
          in: ctx, info.corner, anchorX: innerX + innerW, centerY: row1Y, maxWidth: innerW * 0.36,
          fontSize: fs1 * 0.82, fontName: monoFont, bold: false, italic: v.italic,
          trackingEm: 0.08, color: rgba(accentHex, 0.84), align: 1)
      } else {
        drawFittedText(
          in: ctx, info.primary.isEmpty ? info.corner : info.primary, anchorX: innerX,
          centerY: row1Y, maxWidth: innerW, fontSize: fs1, fontName: primaryFont,
          bold: v.bold, italic: v.italic, trackingEm: tracking, color: rgba(inkHex, 0.90), align: -1)
      }

      if hasSecondRow {
        ctx.setStrokeColor(rgba(inkHex, 0.12))
        ctx.setLineWidth(max(0.5, h * 0.014))
        ctx.move(to: CGPoint(x: innerX, y: y + h * 0.54))
        ctx.addLine(to: CGPoint(x: innerX + innerW, y: y + h * 0.54))
        ctx.strokePath()

        if !info.secondary.isEmpty && !info.footnote.isEmpty {
          let wL = max(6.0, Double(info.secondary.count))
          let wR = max(6.0, Double(info.footnote.count))
          let shareL = max(0.28, min(0.64, wL / (wL + wR)))
          drawFittedText(
            in: ctx, info.secondary, anchorX: innerX, centerY: row2Y, maxWidth: innerW * (shareL - 0.02),
            fontSize: fs2, fontName: subFont, bold: false, italic: v.italic,
            light: !hasCustomPrimary && !hasCustomSub, trackingEm: 0.04, color: rgba(inkHex, 0.68), align: -1)
          drawFittedText(
            in: ctx, info.footnote, anchorX: innerX + innerW, centerY: row2Y,
            maxWidth: innerW * (1 - shareL - 0.02), fontSize: fs2 * 0.94, fontName: monoFont,
            bold: false, italic: v.italic, trackingEm: 0.03, color: rgba(inkHex, 0.60), align: 1)
        } else {
          drawFittedText(
            in: ctx, info.secondary.isEmpty ? info.footnote : info.secondary, anchorX: innerX,
            centerY: row2Y, maxWidth: innerW, fontSize: fs2, fontName: subFont,
            bold: false, italic: v.italic, light: !hasCustomPrimary && !hasCustomSub,
            trackingEm: 0.05, color: rgba(inkHex, 0.64), align: -1)
        }
      }
    }
  }
}

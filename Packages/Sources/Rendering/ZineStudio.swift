import Composition
import Core
import CoreGraphics
import CoreText
import Foundation

/// 1:1 port of Demo's Editorial Travel Zine & Art-Book Open-Spreads renderer (`zineSpreadRenderer.ts` + `palettes.ts`):
/// - All 7 `ZINE_EDITION_PRESETS` (`&Premium`, `BRUTUS`, `Kinfolk`, `雪境北疆`, `暗夜光影`, `日系画报`, `青瓷静韵`)
/// - Giant translucent background display watermarks (`drawZineWatermark`)
/// - Exhibition Hero Title Block (`drawZineHeroBlock` — noir copper calligraphy vs misty ghosted serif backdrop)
/// - Open 2-Page Spread Sheets (`drawZineSpreadUnderlay` — coverIndex, panoramaNote, cascadeOverlay,
///   splitEditorial, triptychHorizon, filmHeader with mini 35mm sprockets, darkNocturne with accent circle badge)
/// - Crisp gallery-white editorial inset frames (`#FCFBF8` + studio shadow)
/// - filmHeader vertical white overlay (`drawZineSpreadForeground`).
package enum ZineStudio {

  public struct EditionSpec: Sendable {
    public let index: Int
    public let id: String
    public let label: String
    public let jpLabel: String
    public let desc: String
    public let bgHex: Int
    public let pageHex: Int
    public let darkPageHex: Int
    public let inkHex: Int
    public let accentHex: Int
    public let watermarkHex: Int
    public let darkCanvas: Bool
    public let defaultWatermark: String
    public let defaultBottomWatermark: String
    public let defaultQuote: String
  }

  public static let editions: [EditionSpec] = [
    EditionSpec(
      index: 0, id: "premium", label: "&Premium", jpLabel: "温润日常",
      desc: "经典暖白棉纸 · 温和森绿印色",
      bgHex: 0xf7f4ed, pageHex: 0xfcfbf7, darkPageHex: 0x272c2a, inkHex: 0x35322d,
      accentHex: 0x6e7d71, watermarkHex: 0xdce0d9, darkCanvas: false,
      defaultWatermark: "", defaultBottomWatermark: "", defaultQuote: ""),
    EditionSpec(
      index: 1, id: "brutus", label: "BRUTUS", jpLabel: "杂志视觉",
      desc: "强视觉主图比例 · 粗犷无衬线刊头",
      bgHex: 0xf5f2ec, pageHex: 0xffffff, darkPageHex: 0x1d1e21, inkHex: 0x232220,
      accentHex: 0x9e4b39, watermarkHex: 0xe5ddd6, darkCanvas: false,
      defaultWatermark: "", defaultBottomWatermark: "", defaultQuote: ""),
    EditionSpec(
      index: 2, id: "kinfolk", label: "Kinfolk", jpLabel: "克制留白",
      desc: "大呼吸感极简排布 · 沉静灰棕基调",
      bgHex: 0xf3efe8, pageHex: 0xfaf8f3, darkPageHex: 0x2a2724, inkHex: 0x3a352f,
      accentHex: 0x7c6d5d, watermarkHex: 0xe2dcd2, darkCanvas: false,
      defaultWatermark: "", defaultBottomWatermark: "", defaultQuote: ""),
    EditionSpec(
      index: 3, id: "snowbound", label: "雪境北疆", jpLabel: "WINTER ZINE",
      desc: "冷雾冰灰展台 · 普鲁士蓝竖排诗意画册",
      bgHex: 0xeaeff3, pageHex: 0xfafbfd, darkPageHex: 0x1d2d3f, inkHex: 0x1b3554,
      accentHex: 0x6c92b5, watermarkHex: 0xd0dce6, darkCanvas: false,
      defaultWatermark: "世界尽头", defaultBottomWatermark: "冷酷仙境",
      defaultQuote: "这里就是尽头，世界到此为止，再无他处。"),
    EditionSpec(
      index: 4, id: "noirZine", label: "暗夜光影", jpLabel: "NOIR BOOK",
      desc: "哑黑画廊展台 · 红铜手写体与黑白对开页",
      bgHex: 0x0e0f12, pageHex: 0xfaf9f6, darkPageHex: 0x191c22, inkHex: 0xf2efe9,
      accentHex: 0xc46d45, watermarkHex: 0x242730, darkCanvas: true,
      defaultWatermark: "TRAVEL ARCHIVE", defaultBottomWatermark: "NOIR EDITION",
      defaultQuote: "A quiet study of twilight horizons, mountain light, and passing miles."),
    EditionSpec(
      index: 5, id: "casaTokyo", label: "日系画报", jpLabel: "CASA TOKYO",
      desc: "越前和纸米白 · 墨蓝与朱赤杂志对开",
      bgHex: 0xf4f0e6, pageHex: 0xfdfbf6, darkPageHex: 0x222830, inkHex: 0x24292e,
      accentHex: 0xb5503a, watermarkHex: 0xe2d8c8, darkCanvas: false,
      defaultWatermark: PrintDefaults.journal, defaultBottomWatermark: "DAILY JOURNAL",
      defaultQuote: "在慢下来的午后，收藏每一道掠过窗台的微光。"),
    EditionSpec(
      index: 6, id: "celadonArt", label: PrintDefaults.celadon, jpLabel: "CELADON",
      desc: "洞石灰白画册 · 青瓷与古铜雅致配色",
      bgHex: 0xeeece5, pageHex: 0xfaf9f5, darkPageHex: 0x26302b, inkHex: 0x2d3430,
      accentHex: 0x5b7466, watermarkHex: 0xdcdfd7, darkCanvas: false,
      defaultWatermark: PrintDefaults.celadon, defaultBottomWatermark: "STILLNESS",
      defaultQuote: "器物与风景皆有余韵，留白之处即是心境。"),
  ]

  public static func edition(_ index: Int) -> EditionSpec {
    editions[min(editions.count - 1, max(0, index))]
  }

  public static func isDarkHex(_ hex: Int) -> Bool {
    let r = Double((hex >> 16) & 255)
    let g = Double((hex >> 8) & 255)
    let b = Double(hex & 255)
    return (0.299 * r + 0.587 * g + 0.114 * b) < 115
  }

  /// Inset rect for `editorialClean` matted cards (`card.tapeVariant == 1`) inside Zine spreads.
  package static func insetRect(for box: CGRect) -> CGRect {
    let pad = max(2.0, min(box.width, box.height) * 0.036)
    return box.insetBy(dx: pad, dy: pad)
  }

  // MARK: - Underlay (Watermarks + Hero/Masthead + Open 2-Page Spreads + Chapters + White Inset Mats)

  static func drawUnderlay(_ ctx: CGContext, _ p: Project, _ spread: Spread, _ scale: Double) {
    let ed = edition(p.decor.edition)
    let darkCanvas = isDarkHex(p.decor.paper)

    let visible = ctx.boundingBoxOfClipPath
    // Sleek matte obsidian studio vignette for dark editions (`noirZine`)
    // Start radius MUST be 0 so no hard dark center circle appears!
    if darkCanvas {
      let w = spread.size.width, h = spread.size.height
      if let vg = CGGradient(
        colorsSpace: sRGBSpace,
        colors: [rgba(0xfffcf6, 0.040), rgba(0x000000, 0), rgba(0x000000, 0.26)] as CFArray,
        locations: [0, 0.58, 1])
      {
        ctx.drawRadialGradient(
          vg, startCenter: CGPoint(x: w * 0.5, y: h * 0.42), startRadius: 0,
          endCenter: CGPoint(x: w * 0.5, y: h * 0.5), endRadius: hypot(w, h) * 0.65,
          options: [.drawsAfterEndLocation])
      }
    }

    // 1. Giant atmospheric background display watermarks
    for hero in spread.zineHeroes where hero.isWatermark
      && visible.intersects(hero.rect.insetBy(dx: -hero.rect.width * 0.2, dy: -hero.rect.height * 0.2))
    {
      drawWatermark(ctx, hero: hero, p: p, ed: ed, darkCanvas: darkCanvas)
    }

    // 2. Hero title block or Classic magazine masthead
    for hero in spread.zineHeroes where !hero.isWatermark
      && visible.intersects(hero.rect.insetBy(dx: -hero.rect.width * 0.2, dy: -hero.rect.height * 0.2))
    {
      if hero.classicMasthead {
        drawClassicMasthead(ctx, hero: hero, p: p, ed: ed, darkCanvas: darkCanvas)
      } else {
        drawHeroBlock(ctx, hero: hero, p: p, ed: ed, darkCanvas: darkCanvas)
      }
    }

    // 3. Open 2-Page Art-Book Spreads (`spreadBook`)
    for sp in spread.zineSpreads
      where visible.intersects(sp.rect.insetBy(dx: -sp.rect.width * 0.15, dy: -sp.rect.height * 0.15))
    {
      drawSpreadUnderlay(ctx, sp: sp, p: p, ed: ed, scale: scale, darkCanvas: darkCanvas)
    }

    // 4. Month Chapter Headers (for classic / index / panorama / columns / editorialMix / poeticStream)
    for ch in spread.zineChapters
      where visible.intersects(ch.rect.insetBy(dx: -ch.rect.width * 0.1, dy: -ch.rect.height * 0.2))
    {
      drawChapterHeader(ctx, ch: ch, p: p, ed: ed, darkCanvas: darkCanvas)
    }

    // 5. Crisp gallery-white editorial inset mat backing (`editorialClean`, `card.tapeVariant == 1`);
    // outer elevation shadow is rendered once on the foreground ring so overlapping bleed photos don't double-shadow.
    for card in spread.cards where card.tapeVariant == 1
      && card.intersects(visible.insetBy(dx: -card.box.width * 0.25, dy: -card.box.height * 0.25))
    {
      let b = card.box
      ctx.saveGState()
      ctx.translateBy(x: b.midX, y: b.midY)
      ctx.rotate(by: card.rotation)
      ctx.translateBy(x: -b.width * 0.5, y: -b.height * 0.5)
      ctx.setFillColor(rgba(0xfcfbf8, 1))
      ctx.fill(CGRect(x: 0, y: 0, width: b.width, height: b.height))
      ctx.restoreGState()
    }
  }

  // MARK: - Foreground (Inset Editorial Mat Rings + `filmHeader` Title + Index Numbers)

  static func drawForeground(_ ctx: CGContext, _ p: Project, _ spread: Spread, _ scale: Double) {
    let visible = ctx.boundingBoxOfClipPath
    // 0. Draw hollow crisp white gallery mat border OVER overlapping background bleed photos for `editorialClean` inset cards!
    for card in spread.cards where card.tapeVariant == 1
      && card.intersects(visible.insetBy(dx: -card.box.width * 0.25, dy: -card.box.height * 0.25))
    {
      let b = card.box
      let inner = insetRect(for: b)
      let short = min(b.width, b.height)
      ctx.saveGState()
      ctx.translateBy(x: b.midX, y: b.midY)
      ctx.rotate(by: card.rotation)
      ctx.translateBy(x: -b.width * 0.5, y: -b.height * 0.5)

      let ring = CGMutablePath()
      ring.addRect(CGRect(x: 0, y: 0, width: b.width, height: b.height))
      ring.addRect(CGRect(x: inner.minX - b.minX, y: inner.minY - b.minY, width: inner.width, height: inner.height))

      ctx.saveGState()
      ctx.setShadow(
        offset: CGSize(width: 0, height: -max(1.2, short * 0.016 * scale)),
        blur: max(2.5, short * 0.042 * scale),
        color: rgba(0x12161c, 0.22))
      ctx.addPath(ring)
      ctx.setFillColor(rgba(0xfcfbf8, 1))
      ctx.fillPath(using: .evenOdd)
      ctx.restoreGState()

      ctx.setStrokeColor(rgba(0x2a2622, 0.09))
      ctx.setLineWidth(max(0.5, short * 0.0025))
      ctx.stroke(CGRect(x: 0, y: 0, width: b.width, height: b.height))
      ctx.restoreGState()
    }

    // 1. `filmHeader` vertical white overlay titles
    for sp in spread.zineSpreads
      where visible.intersects(sp.rect.insetBy(dx: -sp.rect.width * 0.1, dy: -sp.rect.height * 0.1))
    {
      drawSpreadForeground(ctx, sp: sp, p: p, scale: scale)
    }

    // 3. Index catalog numbers for `decor.spread == 1` (`index`)
    if p.decor.spread == 1 {
      let darkCanvas = isDarkHex(p.decor.paper)
      let inkHex = darkCanvas ? 0xeae5dc : 0x4a453e
      for (i, card) in spread.cards.enumerated()
        where card.intersects(visible.insetBy(dx: -card.box.width * 0.2, dy: -card.box.height * 0.3))
      {
        let b = card.box
        let fs = max(6.5, min(14.0, min(b.width, b.height) * 0.055))
        drawText(
          ctx, String(format: "%02d", i + 1),
          in: CGRect(x: b.minX, y: b.maxY + 2, width: b.width, height: fs * 1.35),
          fontName: "Menlo", size: fs, color: rgba(inkHex, 0.62), tracking: 0.12, align: -1)
      }
    }
  }

  // MARK: - Watermark, Hero & Masthead

  private static func drawWatermark(
    _ ctx: CGContext, hero: ZineHeroBox, p: Project, ed: EditionSpec, darkCanvas: Bool
  ) {
    let text = hero.text.trimmingCharacters(in: .whitespaces)
    guard !text.isEmpty else { return }
    let r = hero.rect
    let fs = min(r.height * 0.84, r.width / max(1.6, Double(text.count) * 0.92)) * p.craft.letterScale
    let col = darkCanvas ? rgba(0xb6becc, 0.14) : rgba(ed.watermarkHex, 0.72)
    let fontName = p.font.isEmpty ? "STSongti-SC-Bold" : p.font
    drawText(
      ctx, text, in: r, fontName: fontName, size: fs, color: col,
      tracking: 0.12, align: hero.rightAligned ? 1 : -1, bold: true)
  }

  private static func drawHeroBlock(
    _ ctx: CGContext, hero: ZineHeroBox, p: Project, ed: EditionSpec, darkCanvas: Bool
  ) {
    let r = hero.rect
    let w = r.width, h = r.height
    let inkHex = p.ink != 0x2b2825 && p.ink != 0x273330 ? p.ink : (darkCanvas ? 0xf3efe8 : ed.inkHex)
    let accentHex = p.finish.zineAccent ?? ed.accentHex
    let kicker = (p.finish.zineKicker ?? "").trimmingCharacters(in: .whitespaces).isEmpty
      ? (p.finish.issue.isEmpty ? "VOL. 01 · 2026" : p.finish.issue)
      : (p.finish.zineKicker ?? "")
    let isNoir = p.decor.edition == 4 || darkCanvas
    let titleFont = p.font.isEmpty ? "STSongti-SC-Bold" : p.font

    ctx.saveGState()
    ctx.translateBy(x: r.minX, y: r.minY)

    if isNoir {
      // Noir Book (copper script + clean monospace/serif title!)
      let titleFs = min(h * 0.19, w * 0.086) * p.craft.letterScale
      let subFs = max(9.0, titleFs * 0.40)
      let scriptFs = min(h * 0.44, titleFs * 1.95)

      drawText(
        ctx, hero.text,
        in: CGRect(x: w * 0.05, y: h * 0.16, width: w * 0.90, height: titleFs * 1.3),
        fontName: titleFont, size: titleFs, color: rgba(inkHex, 0.96), tracking: 0.11, align: -1)
      drawText(
        ctx, hero.subtext,
        in: CGRect(x: w * 0.05, y: h * 0.36, width: w * 0.88, height: subFs * 1.4),
        fontName: "Menlo", size: subFs, color: rgba(inkHex, 0.74), tracking: 0.09, align: -1)
      let scriptWord = p.finish.issue.trimmingCharacters(in: .whitespaces).isEmpty ? "Zine" : p.finish.issue
      drawText(
        ctx, scriptWord,
        in: CGRect(x: w * 0.09, y: h * 0.48, width: w * 0.78, height: scriptFs * 1.15),
        fontName: "SnellRoundhand", size: scriptFs, color: rgba(accentHex, 0.56), tracking: 0, align: -1, italic: true)
      ctx.setFillColor(rgba(accentHex, 0.78))
      ctx.fill(CGRect(x: w * 0.05, y: h * 0.84, width: w * 0.16, height: max(1.2, h * 0.007)))
      drawText(
        ctx, kicker,
        in: CGRect(x: w * 0.05, y: h * 0.87, width: w * 0.82, height: max(10, subFs * 1.1)),
        fontName: "Menlo-Bold", size: max(8.0, subFs * 0.72), color: rgba(inkHex, 0.50), tracking: 0.12, align: -1)
    } else {
      // Misty ghosted English serif backdrop + commanding classical serif main title!
      let titleFs = min(h * 0.42, (w * 0.84) / max(2.0, Double(hero.text.count) * 0.84)) * p.craft.letterScale
      let words = hero.subtext.split { !$0.isLetter && !$0.isNumber }.map(String.init).filter { $0.count >= 3 }
      let ghostWord = words.count >= 2 ? "\(words[0]) \(words[1])" : (words.first ?? (p.decor.edition == 3 ? "Winter" : "Journal"))
      let ghostFs = min(h * 0.36, (w * 0.92) / max(4.0, Double(ghostWord.count) * 0.56))

      drawText(
        ctx, ghostWord,
        in: CGRect(x: 0, y: h * 0.18, width: w, height: h * 0.54),
        fontName: "Didot", size: ghostFs, color: rgba(accentHex, 0.19), tracking: 0.05, align: 0)
      drawText(
        ctx, hero.text,
        in: CGRect(x: w * 0.04, y: h * 0.22, width: w * 0.92, height: h * 0.46),
        fontName: titleFont, size: titleFs, color: rgba(inkHex, 0.94), tracking: max(0.10, p.craft.tracking), align: 0, bold: true)

      let subFs = max(10.0, min(h * 0.095, titleFs * 0.24))
      drawText(
        ctx, hero.subtext,
        in: CGRect(x: w * 0.08, y: h * 0.70, width: w * 0.84, height: subFs * 1.5),
        fontName: "Baskerville", size: subFs, color: rgba(accentHex, 0.84), tracking: 0.14, align: 0)

      let kickFs = max(8.0, subFs * 0.68)
      drawText(
        ctx, kicker,
        in: CGRect(x: w * 0.12, y: h * 0.85, width: w * 0.76, height: kickFs * 1.5),
        fontName: "Menlo", size: kickFs, color: rgba(inkHex, 0.46), tracking: 0.16, align: 0)
    }

    ctx.restoreGState()
  }

  private static func drawClassicMasthead(
    _ ctx: CGContext, hero: ZineHeroBox, p: Project, ed: EditionSpec, darkCanvas: Bool
  ) {
    let r = hero.rect
    let inkHex = p.ink != 0x2b2825 && p.ink != 0x273330 ? p.ink : (darkCanvas ? 0xf3efe8 : ed.inkHex)
    let accentHex = p.finish.zineAccent ?? ed.accentHex
    let kicker = (p.finish.zineKicker ?? "").trimmingCharacters(in: .whitespaces).isEmpty
      ? "YOHAKU     /     \(ed.id.uppercased())      ·      \(p.finish.issue.isEmpty ? "VOL. 01" : p.finish.issue)"
      : (p.finish.zineKicker ?? "")
    let titleFont = p.font.isEmpty ? (p.decor.edition == 1 ? "HelveticaNeue-Bold" : "HiraMinProN-W3") : p.font

    ctx.saveGState()
    let kickFs = r.height * 0.095
    drawText(
      ctx, kicker,
      in: CGRect(x: r.minX, y: r.minY + r.height * 0.03, width: r.width, height: r.height * 0.22),
      fontName: "Menlo", size: kickFs, color: rgba(accentHex, 0.86), tracking: 0, align: 0)

    let titleFs = r.height * (p.decor.edition == 1 ? 0.45 : 0.359) * p.craft.letterScale
    drawText(
      ctx, hero.text,
      in: CGRect(x: r.minX, y: r.minY + r.height * 0.198, width: r.width, height: r.height * 0.50),
      fontName: titleFont, size: titleFs, color: rgba(inkHex, 0.94),
      tracking: p.craft.tracking, align: 0, bold: p.decor.edition == 1 || p.craft.bold)

    let subFs = r.height * 0.103
    drawText(
      ctx, hero.subtext,
      in: CGRect(x: r.minX, y: r.minY + r.height * 0.657, width: r.width, height: r.height * 0.20),
      fontName: "Menlo", size: subFs, color: rgba(inkHex, 0.58), tracking: 0, align: 0)

    ctx.setStrokeColor(rgba(inkHex, 0.18))
    ctx.setLineWidth(max(0.8, r.height * 0.012))
    ctx.move(to: CGPoint(x: r.minX, y: r.maxY - 1))
    ctx.addLine(to: CGPoint(x: r.maxX, y: r.maxY - 1))
    ctx.strokePath()
    ctx.restoreGState()
  }

  private static func drawChapterHeader(
    _ ctx: CGContext, ch: ZineChapterBox, p: Project, ed: EditionSpec, darkCanvas: Bool
  ) {
    let r = ch.rect
    let inkHex = darkCanvas ? 0xf2efe9 : ed.inkHex
    let accentHex = p.finish.zineAccent ?? ed.accentHex
    let fs = max(9.0, r.height * 0.34)
    let subFs = max(7.5, r.height * 0.22)

    ctx.saveGState()
    drawText(
      ctx, ch.label,
      in: CGRect(x: r.minX, y: r.minY + r.height * 0.20, width: r.width * 0.65, height: r.height * 0.50),
      fontName: p.font.isEmpty ? "STSongti-SC-Bold" : p.font, size: fs,
      color: rgba(inkHex, 0.88), tracking: 0.12, align: -1)
    drawText(
      ctx, ch.sublabel,
      in: CGRect(x: r.minX + r.width * 0.55, y: r.minY + r.height * 0.26, width: r.width * 0.45, height: r.height * 0.42),
      fontName: "Menlo", size: subFs, color: rgba(accentHex, 0.80), tracking: 0.14, align: 1)

    if !ch.palette.isEmpty {
      let dotR = max(2.0, r.height * 0.085)
      let cy = r.minY + r.height * 0.52
      let startX = r.midX - Double(ch.palette.count - 1) * dotR * 1.4
      for (i, hex) in ch.palette.prefix(4).enumerated() {
        ctx.setFillColor(rgba(hex, 0.85))
        ctx.fillEllipse(in: CGRect(x: startX + Double(i) * dotR * 2.8 - dotR, y: cy - dotR, width: dotR * 2, height: dotR * 2))
      }
    }

    ctx.setStrokeColor(rgba(inkHex, 0.14))
    ctx.setLineWidth(max(0.6, r.height * 0.02))
    ctx.move(to: CGPoint(x: r.minX, y: r.maxY - r.height * 0.12))
    ctx.addLine(to: CGPoint(x: r.maxX, y: r.maxY - r.height * 0.12))
    ctx.strokePath()
    ctx.restoreGState()
  }

  // MARK: - Open 2-Page Spread Sheet (`drawZineSpreadUnderlay`)

  private static func drawSpreadUnderlay(
    _ ctx: CGContext, sp: ZineSpreadBox, p: Project, ed: EditionSpec, scale: Double, darkCanvas: Bool
  ) {
    let r = sp.rect
    let w = r.width, h = r.height, s = min(w, h)
    let pageHex = sp.darkPage ? ed.darkPageHex : ed.pageHex
    let inkHex = sp.darkPage ? 0xf2efe9 : (isDarkHex(ed.inkHex) ? ed.inkHex : 0x1e2228)
    let accentHex = sp.palette.first ?? p.finish.zineAccent ?? ed.accentHex
    let pm = s * 0.058
    let midX = w * 0.5
    let cs = sRGBSpace
    let quoteStr = p.finish.quote.trimmingCharacters(in: .whitespaces).isEmpty ? ed.defaultQuote : p.finish.quote
    let titleFont = p.font.isEmpty ? "STSongti-SC-Bold" : p.font

    ctx.saveGState()
    ctx.translateBy(x: r.minX, y: r.minY)

    // 1. Dual-layer overhead studio elevation shadow
    ctx.saveGState()
    ctx.setShadow(
      offset: CGSize(width: 0, height: -max(2.0, s * 0.012 * scale)),
      blur: max(6.0, s * 0.036 * scale),
      color: rgba(0x0c0e12, darkCanvas ? 0.55 : 0.17))
    ctx.setFillColor(rgba(pageHex, 1))
    ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
    ctx.setShadow(
      offset: CGSize(width: 0, height: -max(1.0, s * 0.004 * scale)),
      blur: max(2.0, s * 0.010 * scale),
      color: rgba(0x0c0e12, darkCanvas ? 0.40 : 0.12))
    ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
    ctx.restoreGState()

    // 2. Open 2-page paper body + page-arch paper sheen
    ctx.setFillColor(rgba(pageHex, 1))
    ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
    if let sheen = CGGradient(
      colorsSpace: cs,
      colors: [
        sp.darkPage ? rgba(0xffffff, 0.03) : rgba(0xffffff, 0.45),
        rgba(0xffffff, 0),
        sp.darkPage ? rgba(0x000000, 0.22) : rgba(0x1e1a16, 0.08),
        sp.darkPage ? rgba(0xffffff, 0.04) : rgba(0xffffff, 0.28),
        sp.darkPage ? rgba(0x000000, 0.08) : rgba(0x1c1814, 0.03),
      ] as CFArray,
      locations: [0, 0.46, 0.50, 0.54, 1])
    {
      ctx.saveGState()
      ctx.clip(to: CGRect(x: 0, y: 0, width: w, height: h))
      ctx.drawLinearGradient(sheen, start: .zero, end: CGPoint(x: w, y: 0), options: [])
      ctx.restoreGState()
    }

    // 3. Variant-specific art direction
    let palette = sp.palette.isEmpty ? [accentHex, 0x8ca4b8, 0xc6b39a, 0x435568] : sp.palette
    let showDots = p.finish.colorDots
    let vertical = p.finish.verticalTitle

    switch sp.variant {
    case 0: // coverIndex
      ctx.setFillColor(rgba(palette[0], sp.darkPage ? 0.24 : 0.16))
      ctx.fill(CGRect(x: 0, y: 0, width: midX, height: h))

      // Subtle architectural coordinate grid on upper right page
      let gx0 = midX + pm * 0.65, gy0 = pm * 0.85, gw = midX - pm * 1.4, gh = h * 0.34
      ctx.setStrokeColor(rgba(inkHex, 0.10))
      ctx.setLineWidth(max(0.5, s * 0.0022))
      for i in 0...6 {
        let lx = gx0 + (gw * Double(i)) / 6.0
        ctx.move(to: CGPoint(x: lx, y: gy0))
        ctx.addLine(to: CGPoint(x: lx, y: gy0 + gh))
      }
      for j in 0...4 {
        let ly = gy0 + (gh * Double(j)) / 4.0
        ctx.move(to: CGPoint(x: gx0, y: ly))
        ctx.addLine(to: CGPoint(x: gx0 + gw, y: ly))
      }
      ctx.strokePath()

      if !sp.label.isEmpty && s * scale >= 28 {
        let tFs = max(7.0, s * 0.072)
        if vertical {
          drawVerticalText(ctx, sp.label, cx: w - pm * 1.05, topY: gy0 + pm * 0.15, maxH: gh * 1.15, size: tFs, fontName: titleFont, color: rgba(inkHex, 0.90))
        } else {
          drawText(ctx, sp.label, in: CGRect(x: gx0, y: gy0 + pm * 0.15, width: gw, height: tFs * 1.3), fontName: titleFont, size: tFs, color: rgba(inkHex, 0.90), align: -1)
        }
      }

      if showDots {
        let dotR = max(1.8, s * 0.014)
        let dotGap = dotR * 3.4
        let startX = midX * 0.5 - Double(min(4, palette.count) - 1) * dotGap * 0.5
        let dotY = h - pm * 1.65
        for (i, hex) in palette.prefix(4).enumerated() {
          ctx.setFillColor(rgba(hex, 1))
          ctx.fillEllipse(in: CGRect(x: startX + Double(i) * dotGap - dotR, y: dotY - dotR, width: dotR * 2, height: dotR * 2))
        }
      }

    case 1: // panoramaNote
      let colX = w * 0.72
      let colW = w - colX
      ctx.setFillColor(rgba(pageHex, 1))
      ctx.fill(CGRect(x: colX, y: 0, width: colW, height: h))
      ctx.setStrokeColor(rgba(inkHex, 0.22))
      ctx.setLineWidth(max(0.5, s * 0.0024))
      ctx.move(to: CGPoint(x: colX + colW * 0.18, y: pm * 1.4))
      ctx.addLine(to: CGPoint(x: colX + colW * 0.18, y: h - pm * 2.2))
      ctx.strokePath()
      if s * scale >= 26 {
        let tFs = max(6.0, s * 0.056)
        if vertical {
          drawVerticalText(ctx, sp.label.isEmpty ? "旅途纪事" : sp.label, cx: colX + colW * 0.58, topY: pm * 1.4, maxH: h * 0.44, size: tFs, fontName: titleFont, color: rgba(inkHex, 0.88))
          if !quoteStr.isEmpty {
            drawVerticalText(ctx, String(quoteStr.prefix(14)), cx: colX + colW * 0.36, topY: pm * 2.0, maxH: h * 0.56, size: max(4.5, s * 0.032), fontName: "STSongti-SC-Regular", color: rgba(inkHex, 0.65))
          }
        } else {
          drawText(ctx, sp.label.isEmpty ? "NOTES" : sp.label, in: CGRect(x: colX + colW * 0.24, y: pm * 1.4, width: colW * 0.68, height: tFs * 1.4), fontName: titleFont, size: tFs, color: rgba(inkHex, 0.88), align: -1)
        }
      }

    case 3: // splitEditorial
      let lx = pm * 1.2
      let lw = midX - pm * 2.1
      ctx.setFillColor(rgba(inkHex, 1))
      ctx.fill(CGRect(x: lx, y: pm * 0.95, width: lw * 0.16, height: max(2.0, s * 0.016)))
      if s * scale >= 24 {
        let hFs = max(7.0, s * 0.072)
        drawText(ctx, sp.label.isEmpty ? "CHAPTER" : sp.label, in: CGRect(x: lx, y: pm * 1.85, width: lw, height: hFs * 1.2), fontName: titleFont, size: hFs, color: rgba(inkHex, 0.94), align: -1, bold: true)
        let sFs = max(4.5, hFs * 0.42)
        drawText(ctx, sp.sublabel.isEmpty ? "ARCHIVE EDITION" : sp.sublabel, in: CGRect(x: lx, y: pm * 1.85 + hFs * 1.24, width: lw, height: sFs * 1.3), fontName: "HelveticaNeue-Medium", size: sFs, color: rgba(accentHex, 0.92), align: -1)
        let q = quoteStr.isEmpty ? "Light falls quietly across the open road." : quoteStr
        let qFs = max(4.0, s * 0.026)
        drawText(ctx, String(q.prefix(32)), in: CGRect(x: lx, y: pm * 1.85 + hFs * 2.05, width: lw, height: qFs * 1.5), fontName: "STSongti-SC-Regular", size: qFs, color: rgba(inkHex, 0.56), align: -1)
      }
      if showDots {
        let dotR = max(1.5, s * 0.011)
        let dy = h * 0.46
        for (i, hex) in palette.prefix(4).enumerated() {
          ctx.setFillColor(rgba(hex, 1))
          ctx.fillEllipse(in: CGRect(x: lx + Double(i) * dotR * 3.1, y: dy - dotR, width: dotR * 2, height: dotR * 2))
        }
      }

    case 5: // filmHeader — miniature 35mm perforated strip across top 23.5%
      let stripH = h * 0.235
      ctx.setFillColor(rgba(0x181716, 1))
      ctx.fill(CGRect(x: 0, y: 0, width: w, height: stripH))
      let rimM = stripH * 0.16
      let ph = rimM * 0.54
      let pw = ph * 0.72
      let pitch = max(pw * 2.35, rimM * 0.92)
      let cnt = max(6, Int((w / pitch).rounded()))
      ctx.setFillColor(rgba(0xf6f3ec, 0.88))
      for i in 0..<cnt {
        let px = (Double(i) + 0.5) * (w / Double(cnt)) - pw * 0.5
        let cr = pw * 0.22
        ctx.addPath(CGPath(roundedRect: CGRect(x: px, y: rimM * 0.24, width: pw, height: ph), cornerWidth: cr, cornerHeight: cr, transform: nil))
        ctx.addPath(CGPath(roundedRect: CGRect(x: px, y: stripH - rimM * 0.24 - ph, width: pw, height: ph), cornerWidth: cr, cornerHeight: cr, transform: nil))
      }
      ctx.fillPath()

    case 6: // darkNocturne — accent circle badge
      let badgeR = s * 0.078
      let bx = midX + (sp.seed % 2 == 0 ? -s * 0.04 : s * 0.02)
      let by = h * 0.46
      ctx.setFillColor(rgba(palette[0], 0.88))
      ctx.fillEllipse(in: CGRect(x: bx - badgeR, y: by - badgeR, width: badgeR * 2, height: badgeR * 2))
      let dotR = s * 0.024
      ctx.setFillColor(rgba(palette.count > 1 ? palette[1] : accentHex, 0.55))
      ctx.fillEllipse(in: CGRect(x: w - pm * 1.4 - dotR, y: pm * 1.4 - dotR, width: dotR * 2, height: dotR * 2))
      if !sp.label.isEmpty && s * scale >= 24 {
        let fs = max(5.0, s * 0.036)
        drawText(ctx, sp.label, in: CGRect(x: bx - badgeR * 0.78, y: by - fs * 0.7, width: badgeR * 1.56, height: fs * 1.4), fontName: titleFont, size: fs, color: rgba(0xfaf8f4, 1), align: 0, bold: true)
      }

    default: // 2: cascadeOverlay, 4: triptychHorizon
      let lx = pm * 1.1
      let ly = h - pm * 2.6
      if !sp.label.isEmpty && s * scale >= 24 {
        let fs = max(5.5, s * 0.048)
        drawText(ctx, sp.label, in: CGRect(x: lx, y: ly, width: midX - pm * 2.2, height: fs * 1.3), fontName: titleFont, size: fs, color: rgba(inkHex, 0.92), align: -1)
        if !sp.sublabel.isEmpty {
          let sFs = max(4.0, fs * 0.54)
          drawText(ctx, sp.sublabel, in: CGRect(x: lx, y: ly + fs * 1.1, width: midX - pm * 2.2, height: sFs * 1.3), fontName: "Menlo", size: sFs, color: rgba(accentHex, 0.82), align: -1)
        }
      }
      if showDots {
        let dotR = max(1.4, s * 0.010)
        for (i, hex) in palette.prefix(4).enumerated() {
          ctx.setFillColor(rgba(hex, 1))
          ctx.fillEllipse(in: CGRect(x: w - pm * 1.1 - Double(i) * dotR * 3.0 - dotR, y: h - pm * 1.35 - dotR, width: dotR * 2, height: dotR * 2))
        }
      }
    }

    // 4. Crisp outer page hairline & page folios (`01` / `02`)
    ctx.setStrokeColor(sp.darkPage ? rgba(0xffffff, 0.08) : rgba(0x201c18, 0.08))
    ctx.setLineWidth(max(0.5, s * 0.002))
    ctx.stroke(CGRect(x: 0, y: 0, width: w, height: h))

    if sp.pageStart > 0 && s * scale >= 30 {
      let fFs = max(4.5, s * 0.026)
      drawText(ctx, String(format: "%02d", sp.pageStart), in: CGRect(x: pm * 0.85, y: h - pm * 0.45 - fFs * 1.2, width: s * 0.14, height: fFs * 1.2), fontName: "Menlo", size: fFs, color: rgba(inkHex, 0.42), align: -1)
      drawText(ctx, String(format: "%02d", sp.pageStart + 1), in: CGRect(x: w - pm * 0.85 - s * 0.14, y: h - pm * 0.45 - fFs * 1.2, width: s * 0.14, height: fFs * 1.2), fontName: "Menlo", size: fFs, color: rgba(inkHex, 0.42), align: 1)
    }

    ctx.restoreGState()
  }

  // MARK: - Vertical spread titles (`drawZineSpreadForeground`)

  private static func drawSpreadForeground(
    _ ctx: CGContext, sp: ZineSpreadBox, p: Project, scale: Double
  ) {
    let r = sp.rect
    let w = r.width, h = r.height, s = min(w, h)
    ctx.saveGState()
    ctx.translateBy(x: r.minX, y: r.minY)

    // For `filmHeader` spreads, crisp white vertical overlay title along right rim
    if sp.variant == 5 && !sp.label.isEmpty && s * scale >= 28 {
      let fs = max(5.5, s * 0.044)
      ctx.saveGState()
      ctx.translateBy(x: w - s * 0.048, y: h * 0.64)
      ctx.rotate(by: -.pi * 0.5)
      ctx.setShadow(offset: .zero, blur: max(2.0, fs * 0.35 * scale), color: rgba(0x0a0c10, 0.62))
      drawText(
        ctx, sp.label,
        in: CGRect(x: -h * 0.28, y: -fs * 0.7, width: h * 0.56, height: fs * 1.4),
        fontName: "Georgia-BoldItalic", size: fs, color: rgba(0xfffdf8, 0.92), align: 0, italic: true)
      ctx.restoreGState()
    }

    ctx.restoreGState()
  }

  // MARK: - Typography Helpers

  private static func drawVerticalText(
    _ ctx: CGContext, _ text: String, cx: Double, topY: Double, maxH: Double,
    size: Double, fontName: String, color: CGColor
  ) {
    let chars = Array(text.trimmingCharacters(in: .whitespaces))
    guard !chars.isEmpty, maxH > 4 else { return }
    let step = min(size * 1.18, maxH / Double(chars.count))
    let actualFs = min(size, step * 0.92)
    for (i, ch) in chars.enumerated() {
      drawText(
        ctx, String(ch),
        in: CGRect(x: cx - actualFs * 0.8, y: topY + Double(i) * step, width: actualFs * 1.6, height: step),
        fontName: fontName, size: actualFs, color: color, align: 0)
    }
  }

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

import Composition
import Core
import CoreGraphics
import CoreText
import Foundation

/// 1:1 port of Demo's Japanese 12-Month Chronicle Calendar renderer:
/// - 4 curated color themes (`棉白`, `青灰`, `冬夜`, `陶土`) + custom paper & accent colors
/// - 3 editorial layout styles (`经典编年`, `画册月签`, `海报历`)
/// - 3 card border treatments (`无边框`, `极细眉线`, `和纸卡片` with soft studio elevation shadow)
/// - Crisp year masthead, bilingual month headers (`01 · JAN · 孟春`), count pills,
///   and quiet empty-month `余白 · 留白` typography.
package enum CalendarStudio {

  public struct ThemeSpec: Sendable {
    public let index: Int
    public let label: String
    public let bgHex: Int
    public let cardHex: Int
    public let inkHex: Int
    public let accentHex: Int
    public let dark: Bool
  }

  public static let themes: [ThemeSpec] = [
    ThemeSpec(index: 0, label: "棉白", bgHex: 0xf7f4ec, cardHex: 0xfefcf7, inkHex: 0x2b2825, accentHex: 0x5c726d, dark: false),
    ThemeSpec(index: 1, label: "青灰", bgHex: 0xd6e3df, cardHex: 0xeaf1ee, inkHex: 0x233330, accentHex: 0x3f615b, dark: false),
    ThemeSpec(index: 2, label: "冬夜", bgHex: 0x243946, cardHex: 0x2d4554, inkHex: 0xf5eee2, accentHex: 0xd4a973, dark: true),
    ThemeSpec(index: 3, label: "陶土", bgHex: 0xefdbcf, cardHex: 0xf9eee6, inkHex: 0x3b2c24, accentHex: 0xa65a42, dark: false),
  ]

  public static func theme(_ index: Int) -> ThemeSpec {
    themes[min(themes.count - 1, max(0, index))]
  }

  private static func isDarkBg(_ p: Project) -> Bool {
    if p.decor.theme == 2 { return true }
    let bg = p.decor.theme == 0 ? p.decor.paper : theme(p.decor.theme).bgHex
    let r = Double((bg >> 16) & 255), g = Double((bg >> 8) & 255), b = Double(bg & 255)
    return (0.299 * r + 0.587 * g + 0.114 * b) < 110
  }

  // MARK: - Underlay (Year Masthead + 12 Month Cards, Headers & Empty-Month Poetry)

  static func drawUnderlay(_ ctx: CGContext, _ p: Project, _ spread: Spread, _ scale: Double) {
    let th = theme(p.decor.theme)
    let dark = isDarkBg(p)
    let inkHex = dark ? 0xf5eee2 : (p.ink != 0x273330 && p.ink != 0x2b2825 ? p.ink : th.inkHex)
    let accentHex = p.finish.calendarAccent ?? th.accentHex
    let calStyle = min(2, max(0, p.finish.calendarStyle ?? 0))  // 0 classic, 1 editorialBook, 2 posterStrip
    let cardBorder = min(2, max(0, p.finish.calendarFrame))      // 0 none, 1 hairline, 2 card

    // 1. Year Masthead Header
    if let head = spread.galleryHeader, p.finish.showTitle {
      drawYearHeader(ctx, rect: head, p: p, inkHex: inkHex, accentHex: accentHex, calStyle: calStyle)
    }

    // 2. 12 Month Cells
    let visible = ctx.boundingBoxOfClipPath
    for cell in spread.calendarCells where visible.intersects(cell.rect.insetBy(dx: -cell.rect.width * 0.2, dy: -cell.rect.height * 0.2)) {
      drawMonthCell(
        ctx, cell: cell, p: p, th: th, dark: dark, inkHex: inkHex, accentHex: accentHex,
        calStyle: calStyle, cardBorder: cardBorder, scale: scale)
    }
  }

  private static func drawYearHeader(
    _ ctx: CGContext, rect: CGRect, p: Project, inkHex: Int, accentHex: Int, calStyle: Int
  ) {
    let kicker = (p.finish.zineKicker ?? "").trimmingCharacters(in: .whitespaces).isEmpty
      ? "YOHAKU   /   ANNUAL CHRONICLE"
      : (p.finish.zineKicker ?? "")
    let title = p.headline.trimmingCharacters(in: .whitespaces).isEmpty ? PrintDefaults.calendar : p.headline
    let sub = p.subtitle.trimmingCharacters(in: .whitespaces).isEmpty ? "ANNUAL CHRONICLE" : p.subtitle
    let fontName = p.font.isEmpty ? (calStyle == 2 ? "HelveticaNeue-Bold" : "HiraMinProN-W3") : p.font
    let h = rect.height
    let width = rect.width*0.94
    let x = calStyle == 0 ? rect.minX+min(h*0.15,rect.width*0.04) : rect.midX-width/2
    func line(_ at: Double, _ fraction: Double) -> CGRect {
      CGRect(x:x,y:rect.minY+h*(at-fraction/2),width:width,height:h*fraction)
    }
    ctx.saveGState()
    drawText(ctx,kicker,in:line(calStyle == 0 ? 0.14 : calStyle == 1 ? 0.21 : 0.23,0.16),
      fontName:"Menlo",size:h*(calStyle == 1 ? 0.09 : 0.095),color:rgba(accentHex,0.84),
      tracking:calStyle == 0 ? 0 : 0.20,align:0)
    let titleFs = h*(calStyle == 0 ? 0.359 : calStyle == 1 ? 0.38 : 0.40)*p.craft.letterScale
    drawText(ctx,title,in:line(calStyle == 0 ? 0.448 : 0.52,0.46),
      fontName:fontName,size:titleFs,color:rgba(inkHex,0.94),
      tracking:calStyle == 2 ? 0.08 : p.craft.tracking,align:0,bold:calStyle == 2 || p.craft.bold,
      italic:calStyle == 1 || p.craft.italic)
    drawText(ctx,sub,in:line(calStyle == 0 ? 0.757 : calStyle == 1 ? 0.80 : 0.82,0.16),
      fontName:"Menlo",size:h*(calStyle == 0 ? 0.103 : 0.095),color:rgba(accentHex,0.80),tracking:0,align:0)

    // Editorial bottom rule
    ctx.setStrokeColor(rgba(accentHex, calStyle == 2 ? 0.42 : 0.22))
    ctx.setLineWidth(max(0.8, rect.height * (calStyle == 2 ? 0.022 : 0.010)))
    ctx.move(to: CGPoint(x: rect.minX, y: rect.maxY - 1))
    ctx.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - 1))
    ctx.strokePath()
    ctx.restoreGState()
  }

  private static func drawMonthCell(
    _ ctx: CGContext, cell: CalendarCellBox, p: Project, th: ThemeSpec, dark: Bool,
    inkHex: Int, accentHex: Int, calStyle: Int, cardBorder: Int, scale: Double
  ) {
    let r = cell.rect
    let s = min(r.width, r.height)
    let hh = cell.headerHeight
    let padX = max(6.0, min(18.0, s * 0.044))
    let radius = cardBorder == 2 ? max(4.0, min(14.0, s * 0.024)) : 0.0
    let path = CGPath(roundedRect: r, cornerWidth: radius, cornerHeight: radius, transform: nil)

    ctx.saveGState()

    // 1. Cell Container (0: none, 1: hairline, 2: washi card w/ soft elevation shadow)
    if cardBorder == 2 {
      ctx.saveGState()
      ctx.setShadow(
        offset: CGSize(width: 0, height: -max(1.5, s * 0.010 * scale)),
        blur: max(4.0, s * 0.032 * scale),
        color: rgba(0x181410, dark ? 0.34 : 0.10))
      ctx.addPath(path)
      ctx.setFillColor(rgba(th.cardHex, dark ? 0.92 : 0.95))
      ctx.fillPath()
      ctx.restoreGState()

      ctx.addPath(path)
      ctx.setStrokeColor(rgba(inkHex, dark ? 0.14 : 0.10))
      ctx.setLineWidth(max(0.6, s * 0.0024))
      ctx.strokePath()
    } else if cardBorder == 1 {
      // Crisp top accent hairline + subtle border
      ctx.setStrokeColor(rgba(inkHex, 0.12))
      ctx.setLineWidth(max(0.6, s * 0.002))
      ctx.stroke(r)
      ctx.setFillColor(rgba(accentHex, 0.56))
      ctx.fill(CGRect(x: r.minX, y: r.minY, width: r.width, height: max(1.4, s * 0.0055)))
    }

    // 2. Month Header Band
    let numFs = max(12.0, min(hh * (calStyle == 2 ? 0.62 : 0.52), r.width * 0.14)) * p.craft.letterScale
    let subFs = max(7.5, min(hh * 0.26, numFs * 0.52))
    let fontName = p.font.isEmpty ? (calStyle == 2 ? "HelveticaNeue-Bold" : "HiraMinProN-W3") : p.font

    if calStyle == 2 {
      // Poster Strip: bold filled accent pill header bar
      let barH = hh * 0.72
      ctx.setFillColor(rgba(accentHex, dark ? 0.24 : 0.12))
      ctx.fill(CGRect(x: r.minX + padX * 0.5, y: r.minY + hh * 0.14, width: r.width - padX, height: barH))
      drawText(
        ctx, "\(cell.label)  \(cell.sublabel)",
        in: CGRect(x: r.minX + padX, y: r.minY + hh * 0.14, width: r.width - padX * 3.6, height: barH),
        fontName: fontName, size: numFs * 0.72, color: rgba(inkHex, 0.92), tracking: 0.08, align: -1, bold: true)
    } else if calStyle == 1 {
      // Editorial Book: giant numeral on left + stacked English/Japanese tab + thin divider rule
      drawText(
        ctx, cell.label,
        in: CGRect(x: r.minX + padX, y: r.minY + hh * 0.10, width: numFs * 1.65, height: hh * 0.76),
        fontName: "Didot-Bold", size: numFs * 1.08, color: rgba(accentHex, 0.90), tracking: 0.04, align: -1, bold: true)
      drawText(
        ctx, cell.sublabel,
        in: CGRect(x: r.minX + padX + numFs * 1.55, y: r.minY + hh * 0.26, width: r.width - padX * 3.4 - numFs * 1.55, height: hh * 0.46),
        fontName: fontName, size: subFs * 1.08, color: rgba(inkHex, 0.78), tracking: 0.10, align: -1)
    } else {
      // Classic Chronicle: crisp numeral + bilingual sublabel + delicate separator hairline
      drawText(
        ctx, cell.label,
        in: CGRect(x: r.minX + padX, y: r.minY + hh * 0.16, width: numFs * 1.55, height: hh * 0.66),
        fontName: fontName, size: numFs, color: rgba(inkHex, 0.92), tracking: 0.04, align: -1, bold: true)
      drawText(
        ctx, cell.sublabel,
        in: CGRect(x: r.minX + padX + numFs * 1.48, y: r.minY + hh * 0.28, width: r.width - padX * 3.2 - numFs * 1.48, height: hh * 0.44),
        fontName: "HelveticaNeue-Medium", size: subFs, color: rgba(inkHex, 0.58), tracking: 0.12, align: -1)
    }

    // Optional month photo count badge on the right
    if p.decor.counts {
      let badgeFs = max(7.0, subFs * 0.92)
      let countText = cell.count == 0 ? "—" : "\(cell.count)"
      drawText(
        ctx, countText,
        in: CGRect(x: r.maxX - padX - badgeFs * 3.4, y: r.minY + hh * 0.26, width: badgeFs * 3.4, height: hh * 0.46),
        fontName: "Menlo", size: badgeFs, color: rgba(accentHex, 0.78), tracking: 0.08, align: 1)
    }

    // Delicate rule beneath month header
    ctx.setStrokeColor(rgba(inkHex, dark ? 0.16 : 0.12))
    ctx.setLineWidth(max(0.55, s * 0.002))
    ctx.move(to: CGPoint(x: r.minX + padX, y: r.minY + hh))
    ctx.addLine(to: CGPoint(x: r.maxX - padX, y: r.minY + hh))
    ctx.strokePath()

    // 3. Quiet empty-month poetry placeholder (`余白 · 留白`)
    if cell.count == 0 {
      let emptyText = p.finish.emptyMonth.trimmingCharacters(in: .whitespaces).isEmpty
        ? "余白 · 留白"
        : p.finish.emptyMonth
      let eFs = max(9.0, min(s * 0.068, 22.0))
      drawText(
        ctx, emptyText,
        in: CGRect(x: r.minX + padX, y: r.minY + hh, width: r.width - padX * 2, height: r.height - hh),
        fontName: "STSongti-SC-Regular", size: eFs, color: rgba(inkHex, 0.28), tracking: 0.24, align: 0)
    }

    ctx.restoreGState()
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

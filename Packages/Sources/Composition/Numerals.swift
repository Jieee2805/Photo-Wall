import Core
import CoreText
import Foundation

package enum Numerals {
  package static func outline(_ project: Project, _ area: CGRect) -> CGPath? {
    let d = project.decor
    guard project.digitMinimum > 0, project.visible.count >= project.digitMinimum else
    {
      return nil
    }
    if project.usesDigitBands { return NumberSpace.outline(area, project) }
    let font = CTFontCreateWithName(
      (project.finish.squareNumbers ? "Menlo-Bold" : "HelveticaNeue-Bold") as CFString, 100, nil)
    var codes = Array(d.digits.utf16)
    var glyphs = [CGGlyph](repeating: 0, count: d.digits.utf16.count)
    guard CTFontGetGlyphsForCharacters(font, &codes, &glyphs, codes.count) else { return nil }
    let path = CGMutablePath()
    var offset = 0.0
    for glyph in glyphs {
      guard let g = CTFontCreatePathForGlyph(font, glyph, nil) else { continue }
      let b = g.boundingBoxOfPath
      path.addPath(g, transform: CGAffineTransform(translationX: offset - b.minX, y: 0))
      offset += b.width + 10
    }
    let rect = path.boundingBoxOfPath
    guard !rect.isEmpty else { return nil }
    let scale = min(area.height * d.numberSize / rect.height, area.width * 0.88 / rect.width)
    var matrix = CGAffineTransform(
      a: scale, b: 0, c: 0, d: -scale, tx: area.midX - scale * rect.midX,
      ty: area.midY + scale * rect.midY)
    guard let body = path.copy(using: &matrix) else { return nil }
    let rim = body.copy(
      strokingWithWidth: scale * (0.2 + 8 * d.numberWeight), lineCap: .round, lineJoin: .round,
      miterLimit: 1)
    return body.union(rim)
  }
  static func grid(for project: Project, in area: CGRect, count: Int) -> ([CGPoint], Double)? {
    guard count >= project.digitMinimum, let path = outline(project, area) else { return nil }
    let base = path.boundingBoxOfPath
    var step = sqrt(base.width * base.height * 0.36 / Double(count))
    for _ in 0..<16 {
      if Task.isCancelled { return nil }
      let cols = max(1, Int(ceil(base.width / step)))
      let rows = max(1, Int(ceil(base.height / step)))
      var list = [CGPoint]()
      for row in 0..<rows {
        for col in 0..<cols {
          let q = CGPoint(
            x: base.minX + (Double(col) + 0.5) * base.width / Double(cols),
            y: base.minY + (Double(row) + 0.5) * base.height / Double(rows))
          if path.contains(q) { list.append(q) }
        }
      }
      if list.count >= count {
        let points = (0..<count).map {
          list[min(list.count - 1, Int((Double($0) + 0.5) * Double(list.count) / Double(count)))]
        }
        return (points, step * 1.14)
      }
      step *= 0.88
    }
    return nil
  }
}

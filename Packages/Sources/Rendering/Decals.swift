import Core
import CoreText
import Foundation

package struct Decal: Decodable, Sendable, Identifiable {
  package let variant, label, kind, paperColor: String
  let inkColor, accentColor: String
  let widthRatio, heightRatio, width, height: Double
  let calls: [Run]
  let hit: Data
  package func covers(_ u: Double, _ v: Double) -> Bool {
    guard u >= 0, u < 1, v >= 0, v < 1, hit.count == 512 else { return false }
    let x = Int(u * 64)
    let y = Int(v * 64)
    for row in max(0, y - 1)...min(63, y + 1) {
      for col in max(0, x - 1)...min(63, x + 1) {
        let bit = row * 64 + col
        if hit[bit / 8] & (1 << (bit % 8)) != 0 { return true }
      }
    }
    return false
  }
  package var id: String { variant }
  package var category: LabelKind {
    switch kind {
    case "ticket": .ticket
    case "postage": .post
    case "stamp": .seal
    case "note": .note
    case "tag": .tag
    case "object": .object
    default: .text
    }
  }
  package var fields: [String] {
    var seen = Set<String>()
    return calls.map(\.value).filter { seen.insert($0).inserted }
  }
  package func make() -> Sticker {
    var s = Sticker()
    s.kind = category
    s.title = label
    s.font = ""
    s.width = widthRatio
    s.lettering.variant = variant
    s.lettering.height = heightRatio
    s.lettering.accent = hex(accentColor)
    s.paper = hex(paperColor)
    s.ink = hex(inkColor)
    return s
  }
  package static let catalog: [Self] = {
    guard
      let url = Bundle.module.url(
        forResource: "catalog", withExtension: "json", subdirectory: "Stock"),
      let data = try? Data(contentsOf: url),
      let list = try? JSONDecoder().decode([Self].self, from: data)
    else { return [] }
    return list
  }()
  package static func find(_ id: String) -> Self? { catalog.first { $0.id == id } }
  struct Run: Decodable, Sendable {
    let value, font, align, ink: String
    let x, y, limit, alpha, spacing: Double
    let matrix: [Double]
    var face: (String, Double) {
      let parts = font.components(separatedBy: "px")
      let weight = parts[0].split(separator: " ")
      let bold = weight.contains("bold") || (Int(weight.first ?? "") ?? 0) >= 600
      let size = Double(weight.last ?? "") ?? 30
      if font.contains("Menlo") { return (bold ? "Menlo-Bold" : "Menlo", size) }
      if font.contains("Snell") { return ("SnellRoundhand", size) }
      if font.contains("Mincho") { return (bold ? "HiraMinProN-W6" : "HiraMinProN-W3", size) }
      return (
        weight.contains("bold")
          ? "AvenirNext-Bold" : bold ? "AvenirNext-DemiBold" : "AvenirNext-Regular", size
      )
    }
  }
}
private func hex(_ str: String) -> Int { Int(str.dropFirst(), radix: 16) ?? 0 }

extension Press {
  func printDecal(_ d: Decal, _ edit: DecalEdit, _ sticker: Sticker, _ w: Double, _ h: Double) {
    c.translateBy(x: -w / 2, y: -h / 2)
    c.scaleBy(x: w / d.width, y: h / d.height)
    c.beginTransparencyLayer(auxiliaryInfo: nil)
    defer { c.endTransparencyLayer() }
    var colors = [Int: Int]()
    for (original, replacement) in [
      (d.paperColor, sticker.paper), (d.inkColor, sticker.ink), (d.accentColor, edit.accent),
    ]
    where original.hasPrefix("#") && hex(original) != replacement {
      colors[hex(original)] = replacement
    }
    VectorPlate.named("decal-" + d.variant)?.paint(c, colors: colors)
    for run in d.calls {
      let m = run.matrix
      guard m.count == 6 else { continue }
      let (face, size) = run.face
      let name = edit.fonts[run.value] ?? (sticker.font.isEmpty ? face : sticker.font)
      let font = DemoFontResolver.font(name, size: size * edit.scale)
      let components = run.ink.split(whereSeparator: { !"0123456789.".contains($0) }).compactMap {
        Double($0)
      }
      var ink = hex(run.ink)
      var alpha = run.alpha
      if run.ink.hasPrefix("rgb"), components.count >= 3 {
        ink = Int(components[0]) * 65536 + Int(components[1]) * 256 + Int(components[2])
        if components.count > 3 { alpha *= components[3] }
      }
      if ink == hex(d.inkColor) {
        ink = sticker.ink
      } else if ink == hex(d.accentColor) {
        ink = edit.accent
      } else if ink == hex(d.paperColor) {
        ink = sticker.paper
      }
      var value = edit.words[run.value] ?? run.value
      if edit.words[run.value] == nil && value.contains("→") {
        for word in edit.words.keys.sorted() where value.contains(word) {
          value = value.replacingOccurrences(of: word, with: edit.words[word] ?? word)
        }
      }
      let str = NSAttributedString(
        string: value,
        attributes: [
          .init(kCTFontAttributeName as String): font,
          .init(kCTForegroundColorAttributeName as String): color(ink, alpha),
          .init(kCTKernAttributeName as String): run.spacing + size * edit.tracking,
        ])
      let line = CTLineCreateWithAttributedString(str)
      let width = CTLineGetTypographicBounds(line, nil, nil, nil)
      c.saveGState()
      c.concatenate(CGAffineTransform(a: m[0], b: m[1], c: m[2], d: m[3], tx: m[4], ty: m[5]))
      c.translateBy(x: run.x, y: run.y)
      let fit = min(1, run.limit / max(1, width))
      c.scaleBy(x: fit, y: -fit)
      c.textMatrix = .identity
      c.textPosition = CGPoint(
        x: run.align == "center" ? -width / 2 : run.align == "right" ? -width : 0,
        y: (CTFontGetDescent(font) - CTFontGetAscent(font)) / 2)
      CTLineDraw(line, c)
      c.restoreGState()
    }
  }
}

// Reuse the same vector art and text layout in the inspector and the canvas.
extension MaterialSamples {
  package func designs() -> [Decal] { Decal.catalog }
  package func sample(_ d: Decal, edge: Int = 240) -> CGImage? {
    let k = Double(edge) / max(d.width, d.height)
    let w = Int(ceil(d.width * k * 1.28))
    let h = Int(ceil(d.height * k * 1.28))
    guard
      let ctx = CGContext(
        data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { return nil }
    ctx.translateBy(x: Double(w) / 2, y: Double(h) / 2)
    ctx.scaleBy(x: k, y: -k)
    let s = d.make()
    Press(c: ctx).printDecal(d, s.lettering, s, d.width, d.height)
    return ctx.makeImage()
  }
}

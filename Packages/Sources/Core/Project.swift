import CoreGraphics
import Foundation

package struct Asset: Identifiable, Codable, Hashable, Sendable {
  package var id = UUID()
  package var name = ""
  package var posterOnly: Bool?
  package var fingerprint = ""
  package var width = 0, height = 0, month = 0
  package var date: Date?
  package var camera = "", lens = "", exposure = "", movie: String?
  package var lat: Double?, lon: Double?
  package var meter: Meter?
  package var perceptual: PerceptualColor?
  package var hue = 0.0, light = 0.5
  package var embeddedMovie: Bool?
  package var hdr = false
  package init() {}
}
package struct Grade: Codable, Equatable, Sendable {
  package var ev = 0.0, contrast = 1.0, saturation = 1.0, warmth = 0.0, shadows = 0.0,
    highlights = 0.0, tint = 0.0, fade = 0.0, grain = 0.0
  package init() {}
}
package struct Adjustment: Codable, Equatable, Sendable {
  package var x = 0.0, y = 0.0, scale = 1.0, angle = 0.0, zoom = 1.0, cropX = 0.0, cropY = 0.0
  package var hidden = false, hero = false, locked = false
  package var z = 0
  package var paperSize: CGSize?
  package var placement: TapePlacement?, tapeColor: Int?
  package var caption: String?, frame: Frame?, pin: Pin?
  package var grade = Grade()
  package init() {}
}
package struct Sticker: Identifiable, Codable, Equatable, Sendable {
  package var id = UUID(), kind: LabelKind = .text
  package var design: DecalEdit?
  package var lineArt: LineArt?
  package var title = "旅行记", subtitle = "", font = "PingFangSC-Semibold", ink = 0x233532,
    paper = 0xf7efe2
  package var x = 0.5, y = 0.5, width = 0.22, angle = 0.0, opacity = 1.0
  package init() {}
}
package struct Decor: Codable, Equatable, Sendable {
  package var frame: Frame = .gloss, pin: Pin = .brass, surface: Surface = .cotton
  package var frames: [Frame] = [], pins: [Pin] = []
  package var depth = true, light = 45.0, shadow = 0.5, softness = 0.5, lift = 0.5,
    texture = 0.27
  package var mount = 0, frameSize = 1.0, tint = 0xb7836d, atmosphere = 0, strength = 0.22
  package var film = 0, roll = 0, vertical = false, can = true, perforated = true, code = true,
    numbers = true, first = 1
  package var edition = 0, spread = 0, theme = 0, empty = true, counts = true,
    japanese = false
  package var rail = true, lights = 0.45, niche = false
  package var digits = "", numberSize = 0.55, numberWeight = 0.18
  package var border = 0.0, radius = 0.0, shape = 0, paper = 0xf6f6f5
  package var background: UUID?, mix = 0.3
  package init() {}
}
package struct Atlas: Codable, Equatable, Sendable {
  package var shown = false, x = 0.75, y = 0.24, size = 0.35, angle = 0.0, mode = 0, theme = 0,
    base = 0
  package var zoom = 1.0, panX = 0.0, panY = 0.0, title = "足迹", labels = true
  package var details: Cartography?
  package var names: [UUID: String] = [:], excluded: Set<UUID> = []
  package init() {}
}
package struct Slices: Codable, Equatable, Sendable {
  package var rows: [Double] = [], cols: [Double] = [], overlap = 0
  package init() {}
  package static func cuts(_ count: Int) -> [Double] {
    (1..<max(1, count)).map { Double($0) / Double(count) }
  }
  package func tiles(_ size: CGSize) -> [CGRect] {
    let xs = [0] + cols + [1]
    let ys = [0] + rows + [1]
    let full = CGRect(origin: .zero, size: size)
    var result: [CGRect] = []
    for j in ys.indices.dropLast() {
      for i in xs.indices.dropLast() {
        let x = (xs[i] * size.width).rounded()
        let y = (ys[j] * size.height).rounded()
        let w = (xs[i + 1] * size.width).rounded() - x
        let h = (ys[j + 1] * size.height).rounded() - y
        let cell = CGRect(x: x, y: y, width: w, height: h)
        result.append(cell.insetBy(dx: -CGFloat(overlap), dy: -CGFloat(overlap)).intersection(full))
      }
    }
    return result
  }
}
package struct Project: Codable, Equatable, Sendable {
  // Missing in original v1 documents. Only an explicit reshuffle opts those in.
  package var wallLayoutVersion: Int? = 2
  package var wallSettings: WallSettings?, savedWallDecor: Decor?
  package var depthBeforeFilm: Bool?
  package var templates: [Style: TemplateState]?
  package var craftOptions: WallCraft?
  package var printOptions: Finishing?
  package var version = 1, name = "未命名作品"
  package var assets: [Asset] = [], edits: [UUID: Adjustment] = [:], stickers: [Sticker] = []
  package var style: Style = .wall, order: Order = .time, reverse = false, seed: UInt64 = 42
  package var width = 4.0, height = 3.0, edge = 4096, columns = 0, aspect = 0
  package static let marginUnit = 0.032
  package static let defaultMargin = marginUnit * 0.20
  package var margin = Project.defaultMargin, gap = 0.0, jitter = 5.0, variance = 0.10
  package var decor = Decor(), grade = Grade(), atlas = Atlas(), slices = Slices()
  package var headline = "", subtitle = "", font = "PingFangSC-Medium", info = 0, ink = 0x273330
  package var followHDR: Bool?
  package var shadowBoost: Double?
  package var autoLight = 0.0, hdrBalance = 0.0, expand = 0.0, headroom = 4.0
  package var liveMode = 1, duration = 3.0
  package init() {}
  package var size: CGSize {
    let r = width / max(height, 0.01)
    return CGSize(width: min(1, r) * Double(edge), height: min(1, 1 / r) * Double(edge))
  }
  package var libraryAssets: [Asset] { assets.filter { $0.posterOnly != true } }
  package var visible: [Asset] {
    assets.filter { $0.posterOnly != true && edits[$0.id]?.hidden != true && $0.id != decor.background }
  }
  package mutating func adjust(_ ids: Set<UUID>, _ f: (inout Adjustment) -> Void) {
    for id in ids where edits[id]?.locked != true { f(&edits[id, default: Adjustment()]) }
  }
  package func checked() throws -> Self {
    if let photo = finish.posterPhoto {
      guard (1...4).contains(photo.zoom), abs(photo.x) <= 1, abs(photo.y) <= 1 else {
        throw StudioError("海报取景参数超出范围")
      }
    }
    if let templates {
      for (style, profile) in templates {
        var sample = Project()
        sample.style = style
        profile.restore(&sample)
        _ = try sample.checked()
      }
    }
    guard photoSlots.count <= 100000, Set(photoSlots.keys) == Set(photoSlots.values) else {
      throw StudioError("照片版位记录无效")
    }
    try checkCraft()
    guard version == 1, (1...4).contains(wallLayoutVersion ?? 1),
      Set(assets.map(\.id)).count == assets.count,
      Set(stickers.map(\.id)).count == stickers.count, (1...100000).contains(edge), width > 0,
      height > 0, size.width >= 1, size.height >= 1, (0...2000).contains(columns),
      (0...0.4).contains(margin), (0...0.025).contains(finish.filmFrameGap ?? 0.0025), assets.count <= 100000
    else { throw StudioError("作品版本或数据无效，原文件保持不变") }
    for edit in edits.values {
      guard let size = edit.paperSize else { continue }
      guard (0.00001...4).contains(size.width), (0.00001...4).contains(size.height) else {
        throw StudioError("自定纸张尺寸无效")
      }
    }
    let d = decor
    guard (0.67...3).contains(stock.ratio), (0...0.12).contains(stock.overlap),
      (0...1).contains(stock.vignette), (0...1).contains(stock.warmth),
      (1...100000).contains(stock.targetShort ?? 1), stock.colors.count <= 64,
      Set(stock.slots).count == stock.slots.count, stock.slots.count <= 100000
    else { throw StudioError("照片墙参数无效") }
    guard (0...50).contains(finish.heroEvery), (0...4).contains(finish.fastening),
      (0...24).contains(finish.lamps), FilmLook.allCases.indices.contains(finish.preset),
      (0...1).contains(shadowBoost ?? 0), (0...1).contains(autoLight), (0...1).contains(hdrBalance), (0...3).contains(expand),
      (0...1).contains(finish.strength)
    else { throw StudioError("印制设置无效") }
    guard abs(d.light) < 1e6, abs(jitter) < 1e6, abs(atlas.angle) < 1e6, abs(atlas.panX) < 1e6,
      abs(atlas.panY) < 1e6, (0.05...3).contains(d.frameSize), (0...3).contains(d.theme),
      (0...6).contains(d.edition), (0...9).contains(d.roll),
      (0...4).contains(d.film), (0...6).contains(d.spread), (0...9999).contains(d.first),
      (0...3).contains(atlas.theme), (0...4).contains(atlas.mode), (0...4).contains(atlas.base),
      (0.01...2).contains(atlas.size), (0.01...1000).contains(atlas.zoom),
      (0...1024).contains(slices.overlap), (0.1...60).contains(duration),
      (-0.5...0.95).contains(gap), (0...0.5).contains(variance), (0.1...100000).contains(width),
      (0.1...100000).contains(height),
      (0.01...2).contains(d.numberSize), (0...1.28).contains(d.numberWeight), (0...160).contains(finish.posterRadius ?? 0), d.digits.count <= 6,
      d.digits.allSatisfy({ (0...9).contains($0.wholeNumberValue ?? -1) }),
      stickers.allSatisfy({ (0.001...4).contains($0.width) && abs($0.x) < 100 && abs($0.y) < 100 }),
      edits.values.allSatisfy({
        abs($0.angle) < 1e6 && (0.001...100).contains($0.scale) && (1...100).contains($0.zoom)
          && abs($0.x) < 100
          && abs($0.y) < 100 && abs(Double($0.z)) < 1e10
      })
    else { throw StudioError("作品参数超出范围") }
    for a in assets {
      if let m = a.movie {
        guard m == (m as NSString).lastPathComponent,
          ["mov", "mp4"].contains((m as NSString).pathExtension.lowercased())
        else { throw StudioError("实况视频引用无效") }
      }
      guard abs(a.lat ?? 0) <= 90, abs(a.lon ?? 0) <= 180, a.width <= 500000, a.height <= 500000,
        a.name == (a.name as NSString).lastPathComponent, !a.name.isEmpty,
        ![".", ".."].contains(a.name), a.width > 0, a.height > 0, (0...12).contains(a.month)
      else { throw StudioError("素材记录无效") }
    }
    for cuts in [slices.cols, slices.rows] {
      guard cuts.count <= 8, Set(cuts).count == cuts.count, cuts == cuts.sorted(),
        cuts.allSatisfy({ $0 > 0 && $0 < 1 })
      else { throw StudioError("切片边界无效") }
    }
    return self
  }
}

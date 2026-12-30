import Foundation

package enum Surround: String, Choice {
  case none = "无"
  case mat = "衬卡"
  case oak = "橡木"
  case walnut = "胡桃"
  case gold = "香槟"
  case black = "哑黑"
  case paper = "纸边"
  case film = "胶片"
}
package enum MapLook: String, Choice {
  case classic = "经典"
  case fold = "复古折图"
  case clean = "极简"
  case radar = "飞行雷达"
  case editorial = "艺术画册"
  case instant = "拍立得"
}
package struct Place: Codable, Equatable, Sendable, Identifiable {
  package var id = UUID(), name = "新地点", lat = 0.0, lon = 0.0, radius = 5.0
  package init() {}
}
package struct Cartography: Codable, Equatable, Sendable {
  package var look = MapLook.classic, grid = true, compass = true, scale = true, frame = false
  package var thread = 0xbc5840, metal = 0xb28231, pins = true, group = true
  package var showTitle = true, localNames = true, allLabels = false, english = false
  package var labelSize = 1.0, threadWidth = 1.0, labelLimit = 32, marker = 0,
    font = "PingFangSC-Medium"
  // Optional to preserve earlier documents. City keys come from the offline gazetteer.
  package var bilingual: Bool?, pointScale: Double?, cityNames: [String: String]?,
    hiddenCities: Set<String>?, focus: String?, borderStyle: Int?, roads: Bool?
  package var places: [Place] = [], assignments: [UUID: UUID] = [:]
  package init() {}
  package func location(_ asset: Asset) -> Place? {
    if let id = assignments[asset.id] { return places.first { $0.id == id } }
    guard let x = asset.lon, let y = asset.lat else { return nil }
    let k = cos(y * .pi / 180)
    var distance = Double.infinity
    var result: Place?
    for place in places {
      let d = 111 * hypot((x - place.lon).remainder(dividingBy: 360) * k, y - place.lat)
      if d <= place.radius && d < distance {
        result = place
        distance = d
      }
    }
    return result
  }
}
extension Atlas {
  package var cartography: Cartography {
    get { details ?? Cartography() }
    set { details = newValue }
  }
}
package struct DecalEdit: Codable, Equatable, Sendable {
  package var variant = "", height = 0.1, accent = 0x39586a
  package var words: [String: String] = [:], fonts: [String: String] = [:]
  package var scale = 1.0, tracking = 0.0
  package init() {}
}
extension Sticker {
  package var lettering: DecalEdit {
    get { design ?? DecalEdit() }
    set { design = newValue }
  }
  package var relativeHeight: Double {
    design?.height ?? width * (kind == .seal || kind == .post ? 0.96 : 0.43)
  }
}
package struct WallCraft: Codable, Equatable, Sendable {
  package var surround = Surround.none, rim = 0.042, keyline = true, footer = ""
  // Values 0...2 are persisted mini, square and wide formats.
  package static let nativeInstant = 3
  package var tint: [Surface: Int] = [:], instant = WallCraft.nativeInstant
  package var autoColor = 0.0, liftShadows = 0.0
  package var direction = 0.0, diffusion = 0.5, warmth = 0.55, grain = 0.0
  package var letterScale = 1.0, tracking = 0.0, bold = false, italic = false
  package var imprint = 0, titleFont = "Georgia", infoFont = "Menlo", author = "", venue = ""
  package var signature = 0, position = 2, year = "2026", signatureFont = "Georgia-Bold",
    statistics = true
  package var signatureInk = 0x392e24, signatureScale = 1.0, subhead = "YEAR IN PHOTOS",
    customStats = ""
  package var sealScale = 1.0, sealX = 0.015, sealY = 0.02, sealFont = "Georgia-Bold"
  package var scrap = true, tag = "#moments", postInk = 0x445361, postPaper = 0xfcf9f2
  package var showStamp = true, showCancel = true, top = "POST", bottom = "2026"
  package var sealCorner = 0, sealTitle = "记　念", sealMiddle = "", sealBottom = "",
    sealInk = 0x943f28
  package var postcard = 0, stamp = "YOHAKU", postage = "85", cancel = "JOURNEY",
    stampFont = "Georgia-Bold"
  package init() {}
  package var inset: Double { surround == .none ? 0 : rim }
}
extension Project {
  package var craft: WallCraft {
    get { craftOptions ?? WallCraft() }
    set { craftOptions = newValue }
  }
  func checkCraft() throws {
    let v = craft
    let map = atlas.cartography
    guard (0.25...4).contains(v.letterScale), abs(v.tracking) <= 1,
      (0.1...4).contains(v.signatureScale), (0.1...4).contains(v.sealScale), abs(v.sealX) <= 1,
      abs(v.sealY) <= 1, (0...2).contains(decor.mount), (0...6).contains(decor.atmosphere),
      (0...0.16).contains(v.rim), (0...WallCraft.nativeInstant).contains(v.instant),
      (0...4).contains(v.imprint), (0...3).contains(v.signature), (0...4).contains(v.position),
      (0...4).contains(v.sealCorner), (0...2).contains(v.postcard), abs(v.direction) < 1e6,
      [v.diffusion, v.warmth, v.grain, v.autoColor, v.liftShadows].allSatisfy({
        (0...1).contains($0)
      }),
      (0...3).contains(map.borderStyle ?? 0), (0.4...2).contains(map.pointScale ?? 1),
      (0...5).contains(map.marker), (0.2...4).contains(map.labelSize),
      (0.1...6).contains(map.threadWidth), (1...2000).contains(map.labelLimit),
      map.places.count <= 2000, Set(map.places.map(\.id)).count == map.places.count,
      map.places.allSatisfy({
        abs($0.lat) <= 90 && abs($0.lon) <= 180 && (0...20000).contains($0.radius)
      }),
      stickers.allSatisfy({ s in
        guard let d = s.design else { return true }
        return (0.001...4).contains(d.height) && (0.1...5).contains(d.scale) && abs(d.tracking) <= 2
          && !d.variant.isEmpty && d.variant.count <= 64
      })
    else { throw StudioError("装裱、地点或贴纸参数无效") }
  }
}

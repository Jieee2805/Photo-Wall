import Foundation

package enum TapePlacement: String, Choice {
  case automatic = "随机贴法"
  case center = "顶中"
  case corners = "双上角"
  case diagonal = "对角"
}
package enum LineArt: String, Choice {
  case postmark = "双环邮戳"
  case handwriting = "钢笔手写"
}
package enum ImprintField: String, Choice {
  case date = "日期"
  case camera = "相机"
  case exposure = "拍摄参数"
  case lens = "镜头"
  case name = "文件名"
  case time = "时间"
  case city = "城市"
  case gps = "经纬度"
  case venue = "地点"
  case author = "署名"
}
package struct WallSettings: Codable, Equatable, Sendable {
  package static let palette = [
    0xf0e8d8, 0xe8c6c0, 0xb9c7b0, 0xaec0ce, 0xd3a68a, 0xe4ce99, 0xc6beca, 0xcca982,
  ]
  package var colors = palette
  package var placement = TapePlacement.automatic
  package var fields: [ImprintField] = [.date, .camera, .exposure]
  package var border = 0xfcf9f2, linen = 0xdcd5c8
  package var vignette = 0.22, warmth = 0.5
  package var seal = true
  package var ratio = 1.36, overlap = 0.035, anchored = false
  var photoSlots: [UUID: UUID]?
  package var slots: [UUID] = []
  package var targetShort: Int?
  package init() {}
}
extension Project {
  package var printedWall: Bool {
    style == .wall && (wallLayoutVersion ?? 1) >= 3
  }
  package var digitMinimum: Int { style == .minimal && !decor.digits.isEmpty ? decor.digits.count * 9 + 8 : 0 }
  package var stock: WallSettings {
    get { wallSettings ?? WallSettings() }
    set { wallSettings = newValue }
  }
}

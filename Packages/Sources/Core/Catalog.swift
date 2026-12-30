import Foundation

package protocol Choice: RawRepresentable, CaseIterable, Identifiable, Hashable, Codable, Sendable
where RawValue == String, AllCases == [Self] {}
extension Choice {
  package var id: String { rawValue }
  package var index: Int { Self.allCases.firstIndex(of: self) ?? 0 }
}
package enum Style: String, Choice {
  case wall = "拟物照片墙"
  case minimal = "标准极简拼图"
  case film = "复古胶卷印样"
  case gallery = "美术馆展厅"
  case book = "画册杂志排印"
  case calendar = "十二月编年历"
  package var symbol: String {
    ["square.on.square.angled", "square.grid.2x2", "film", "building.columns", "book", "calendar"][
      index]
  }
}
package enum Order: String, Choice {
  case mix = "四季与色彩"
  case season = "四季环绕"
  case clock = "色相环"
  case horizontal = "横向渐变"
  case vertical = "纵向渐变"
  case down = "明到暗"
  case up = "暗到明"
  case orbit = "色彩轨道"
  case diagonal = "对角渐变"
  case radial = "中心辐射"
  case time = "时间顺序"
  case random = "随机散落"
}
package enum Frame: String, Choice {
  case plain = "无边框"
  case gloss = "窄白边"
  case clean = "画廊宽白"
  case arch = "拱门画册"
  case instant = "经典拍立得"
  case art = "画册明信片"
  case memo = "底签纸"
  case mat = "留白卡纸"
  case deckle = "撕边手账"
  case lace = "波浪花边"
  case black = "暗房黑边"
  case press = "压痕棉纸"
  case kraft = "牛皮台纸"
  case film = "胶片黑框"
  case post = "旅途明信片"
  case stamp = "邮票齿孔"
  case wood = "原木细框"
  case metal = "香槟金属"
}
package enum Pin: String, Choice {
  case none = "无"
  case washi = "和纸胶带"
  case tape = "磨砂胶带"
  case fold = "折角胶带"
  case wire = "回形针"
  case magnet = "珐琅磁贴"
  case brass = "黄铜钉"
  case map = "地图钉"
  case cork = "软木钉"
  case nail = "细钉"
  case push = "木图钉"
  case peg = "木夹"
  case clip = "金属夹"
  case corner = "相角"
}
package enum LabelKind: String, Choice {
  case text = "文字"
  case ticket = "机票"
  case post = "邮票"
  case seal = "印章"
  case note = "便笺"
  case tag = "标签"
  case object = "物件"
}
package enum Format: String, Choice {
  case jpeg = "JPEG"
  case png = "PNG"
  case gain = "Ultra HDR JPEG"
  case heic = "HDR HEIC"
  case pq = "16-bit HDR PNG"
  case tiff = "BigTIFF"
  case zoom = "Deep Zoom"
  case movie = "SDR MP4"
  case hdrMovie = "HDR MP4"
  case motion = "动态 JPG"
  case live = "Apple 实况"
  package var suffix: String {
    ["jpg", "png", "jpg", "heic", "png", "tif", "html", "mp4", "mp4", "jpg", "livp"][index]
  }
  package var video: Bool { index >= 7 }
}
package enum Surface: String, Choice {
  case warm = "暖白毛毡"
  case sage = "青雾羊毛毡"
  case cork = "软木板"
  case kraft = "牛皮纸"
  case washi = "和纸"
  case linen = "亚麻布"
  case gallery = "石膏墙"
  case cotton = "水彩棉纸"
  package var color: Int {
    // 1:1 Demo SURFACE_PRESETS defaultTint hexes
    [0xede6da, 0xcbd3c8, 0xcfaf86, 0xd8c2a2, 0xf6f2ea, 0xe6e0d3, 0xf0ede7, 0xf6f5f0][index]
  }
}
package struct StudioError: LocalizedError, Sendable {
  package let errorDescription: String?
  package init(_ reason: String) { errorDescription = reason }
}

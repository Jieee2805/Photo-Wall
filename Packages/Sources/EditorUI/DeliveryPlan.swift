import Composition
import Core
import Export
import Foundation
import Media

/// Derived once from the same full scene as the export sheet. Selection and
/// compression changes never rerun layout or enumerate the original files.
struct DeliveryPlan {
  let tiles: [CGRect]
  let motionTiles: Set<Int>
  let liveCount: Int
  let averagePhoto: CGSize

  init(grid: Slices, scene: Spread, sources: [UUID: Source]) {
    let cells = grid.tiles(scene.size)
    tiles = cells
    let clips = scene.cards.filter { $0.asset.movie != nil || sources[$0.id]?.hasMovie == true }
    liveCount = clips.count
    motionTiles = Set(cells.indices.filter { i in clips.contains { $0.intersects(cells[i]) } })
    let count = CGFloat(max(1, scene.cards.count))
    averagePhoto = CGSize(
      width: (scene.cards.reduce(0) { $0 + $1.box.width } / count).rounded(),
      height: (scene.cards.reduce(0) { $0 + $1.box.height } / count).rounded())
  }

  func invalidReason(_ opts: Options) -> String? {
    let chosen = opts.indices ?? Set(tiles.indices)
    guard !chosen.isEmpty else { return "请至少选择一张切片" }
    guard !opts.formats.isEmpty else { return "请至少选择一种格式" }
    for i in chosen.sorted() {
      guard tiles.indices.contains(i), !tiles[i].isEmpty else { return "切片尺寸无效，请重新拆分" }
      if let f = Format.deliveryChoices.first(where: {
        opts.formats.contains($0) && (!$0.video || motionTiles.contains(i))
          && !opts.fits($0, tiles[i])
      }) {
        return "\(f.deliveryTitle) 第 \(i+1) 片超出设备预算，请增加拆分数量或减小画布尺寸"
      }
    }
    if opts.hasVideo && chosen.isDisjoint(with: motionTiles) {
      return "选区没有实况素材，请选择含实况的切片或取消动态格式"
    }
    return nil
  }
}

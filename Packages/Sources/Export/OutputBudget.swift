import Core
import Foundation

extension Options {
  // Reserve space for the final raster, intermediate base image, encoder and
  // graphics working set. Streaming formats never allocate the complete raster.
  package static var pixelBudget: Int {
    min(16384 * 16384, Int(ProcessInfo.processInfo.physicalMemory / 64))
  }
  func scaleForCover(_ box: CGRect) -> CGFloat {
    coverEdge > 0 ? min(1, CGFloat(coverEdge) / max(box.width, box.height)) : 1
  }
  package func pixels(_ format: Format, _ tile: CGRect) -> Int {
    let size = outputSize(format, tile)
    return Int(size.width * size.height)
  }
  package func fits(_ format: Format, _ tile: CGRect) -> Bool {
    if [.tiff, .zoom, .movie, .hdrMovie].contains(format) { return true }
    let k = format == .motion || format == .live ? scaleForCover(tile) : 1
    return max(tile.width, tile.height) * k <= 16384 && pixels(format, tile) <= Self.pixelBudget
  }
  package static func checkSpace(bytes: Int64, available: Int64?) throws {
    if let available, available >= 0, available < bytes {
      throw StudioError("目标磁盘剩余空间不足，请更换目录或释放空间。")
    }
  }
}

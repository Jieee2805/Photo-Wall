import Core
import CoreImage
import Foundation
import zlib

extension Writer {
  // 512 px Deflate tiles, grouped by 2048 px render block. Offsets are indexed
  // in image order, independently of the order in which blocks finish.
  func tiledTIFF(_ box: CGRect, _ url: URL) throws {
    let width = Int(box.width)
    let height = Int(box.height)
    let edge = 512
    let cols = (width + edge - 1) / edge
    let rows = (height + edge - 1) / edge
    let count = cols * rows
    let tags = 11
    let start = 16 + 8 + 20 * tags + 8
    var offsets = [UInt64](repeating: 0, count: count)
    var sizes = offsets
    let header = start + (count == 1 ? 0 : 16 * count)
    try Data(count: header).write(to: url, options: .withoutOverwriting)
    let file = try FileHandle(forWritingTo: url)
    defer { try? file.close() }
    var offset = try file.seekToEnd()
    let block = edge * 4
    var rgb = [UInt8](repeating: 0, count: edge * edge * 3)
    var buffer = [UInt8](repeating: 0, count: Int(compressBound(uLong(rgb.count))))
    for y in stride(from: 0, to: height, by: block) {
      for x in stride(from: 0, to: width, by: block) {
        try autoreleasepool {
          let w = min(block, width - x)
          let h = min(block, height - y)
          let source = try raster(
            CGRect(
              x: box.minX + Double(x), y: box.minY + Double(y), width: Double(w), height: Double(h))
          )
          var rgba = [UInt8](repeating: 0, count: w * h * 4)
          ctx.render(
            source, toBitmap: &rgba, rowBytes: 4 * w, bounds: source.extent, format: .RGBA8,
            colorSpace: srgb)
          for j in stride(from: 0, to: h, by: edge) {
            for i in stride(from: 0, to: w, by: edge) {
              try Task.checkCancellation()
              let tileW = min(edge, w - i)
              let tileH = min(edge, h - j)
              if tileW < edge || tileH < edge {
                rgb.withUnsafeMutableBufferPointer { $0.initialize(repeating: 0) }
              }
              for v in 0..<tileH {
                for u in 0..<tileW {
                  let src = ((v + j) * w + u + i) * 4
                  let dst = (v * edge + u) * 3
                  rgb[dst] = rgba[src]
                  rgb[dst + 1] = rgba[src + 1]
                  rgb[dst + 2] = rgba[src + 2]
                }
              }
              var bytes = uLong(buffer.count)
              guard compress2(&buffer, &bytes, rgb, uLong(rgb.count), Z_BEST_SPEED) == Z_OK else {
                throw StudioError("BigTIFF 瓦片压缩失败")
              }
              let index = ((y + j) / edge) * cols + (x + i) / edge
              offsets[index] = offset
              sizes[index] = UInt64(bytes)
              try file.write(contentsOf: buffer.prefix(Int(bytes)))
              offset += UInt64(bytes)
            }
          }
        }
      }
    }
    var data = Data([73, 73, 43, 0, 8, 0, 0, 0])
    data.appendLE(UInt64(16))
    data.appendLE(UInt64(tags))
    func field(_ tag: UInt16, _ type: UInt16, _ value: UInt64, _ n: Int = 1) {
      data.appendLE(tag)
      data.appendLE(type)
      data.appendLE(UInt64(n))
      data.appendLE(value)
    }
    field(256, 4, UInt64(width))
    field(257, 4, UInt64(height))
    field(258, 3, 0x0008_0008_0008, 3)
    field(259, 3, 8)
    field(262, 3, 2)
    field(277, 3, 3)
    field(284, 3, 1)
    field(322, 4, UInt64(edge))
    field(323, 4, UInt64(edge))
    field(324, 16, count == 1 ? offsets[0] : UInt64(start), count)
    field(325, 16, count == 1 ? sizes[0] : UInt64(start + 8 * count), count)
    data.appendLE(UInt64(0))
    if count > 1 {
      for value in offsets { data.appendLE(value) }
      for value in sizes { data.appendLE(value) }
    }
    try file.seek(toOffset: 0)
    try file.write(contentsOf: data)
  }
}

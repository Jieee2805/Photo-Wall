import Core
import Foundation

/// Parse the MP index of our Core Image JPEG. The secondary offset is relative to
/// the TIFF header. Prefixing APP1 moves both by the same amount.
struct GainMapIndex {
  private let sizeField: Int
  private let primary: Int
  let auxiliary: Int
  init?(_ data: Data) throws {
    guard data.starts(with: [255, 216]) else { throw StudioError("动态封面不是 JPEG") }
    var cursor = 2
    func be(_ offset: Int, _ bytes: Int) -> Int {
      data[offset..<(offset + bytes)].reduce(0) { ($0 << 8) | Int($1) }
    }
    let error = StudioError("HDR 封面的 MPF 目录不完整，未生成动态照片")
    while cursor + 8 < data.count, data[cursor] == 255, data[cursor + 1] != 218 {
      let end = cursor + 2 + be(cursor + 2, 2)
      guard end <= data.count, end >= cursor + 4 else { throw error }
      defer { cursor = end }
      guard data[cursor + 1] == 226, be(cursor + 4, 4) == 0x4d50_4600 else { continue }
      let base = cursor + 8
      guard base + 8 <= end, be(base, 4) == 0x4d4d_002a else { throw error }
      let ifd = base + be(base + 4, 4)
      guard ifd + 2 <= end else { throw error }
      for i in 0..<be(ifd, 2) {
        let tag = ifd + 2 + i * 12
        guard tag + 12 <= end else { throw error }
        guard be(tag, 2) == 0xb002 else { continue }
        let entries = base + be(tag + 8, 4)
        guard be(tag + 4, 4) == 32, entries + 32 <= end else { throw error }
        sizeField = entries + 4
        primary = be(sizeField, 4)
        auxiliary = be(entries + 20, 4)
        let start = base + be(entries + 24, 4)
        guard start == primary, auxiliary >= 4, start + auxiliary == data.count,
          be(start, 2) == 0xffd8
        else { throw error }
        return
      }
      throw error
    }
    return nil
  }
  func extendPrimary(_ image: inout Data, by count: Int) throws {
    guard let size = UInt32(exactly: primary + count) else { throw StudioError("动态封面过大") }
    withUnsafeBytes(of: size.bigEndian) {
      image.replaceSubrange(sizeField..<(sizeField + 4), with: $0)
    }
  }
}

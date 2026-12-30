import CoreGraphics
import Foundation
import zlib

enum AtlasResources {
  static var folder: URL? {
    #if DEBUG || YOHAKU_TEST_ATLAS
      if let path = ProcessInfo.processInfo.environment["YOHAKU_ATLAS"] {
        return URL(fileURLWithPath: path, isDirectory: true)
      }
    #endif
    return Bundle.main.resourceURL?.appendingPathComponent("Atlas")
  }
  private static func loadJSON(_ name: String) -> Any? {
    guard let file = folder?.appendingPathComponent(name),
      let data = try? Data(contentsOf: file, options: .mappedIfSafe)
    else { return nil }
    return try? JSONSerialization.jsonObject(with: data)
  }
  // Single-consumer layers are released after conversion to typed features.
  static func worldRegions() -> [[Any]] { loadJSON("worldRegions.json") as? [[Any]] ?? [] }
  static func worldTowns() -> [[Any]] { loadJSON("worldTowns.json") as? [[Any]] ?? [] }

  // Immutable JSON shared between AtlasGeography and LocalNames.
  nonisolated(unsafe) static let earthJSON: [String: Any]? = loadJSON("earth.json") as? [String: Any]
  nonisolated(unsafe) static let regionsJSON: [[Any]]? = loadJSON("regions.json") as? [[Any]]
}
// The two offline packs contain independent gzip members, indexed by Slippy Map tile.
struct TilePack: Sendable {
  struct TileKey: Sendable {
    let key: String
    let z: Int?
    let i: Int
    let j: Int
  }
  let index: [String: [Int]]
  let sortedKeys: [TileKey]
  let bytes: Data
  init?(_ name: String, _ index: String) {
    guard let folder = AtlasResources.folder,
      let data = try? Data(contentsOf: folder.appendingPathComponent(index + ".json")),
      let value = try? JSONDecoder().decode([String: [Int]].self, from: data),
      let bytes = try? Data(
        contentsOf: folder.appendingPathComponent(name + ".bin"), options: .mappedIfSafe)
    else { return nil }
    self.index = value
    self.sortedKeys = value.keys.sorted().compactMap { key in
      let parts = key.split(separator: "-").compactMap { Int($0) }
      guard let i = parts.suffix(2).first, let j = parts.last else { return nil }
      return TileKey(key: key, z: parts.count >= 3 ? parts.first : nil, i: i, j: j)
    }
    self.bytes = bytes
  }
  static let relief = TilePack("terrain", "terrainIndex")
  static let streets = TilePack("cities", "cityIndex")
  func payload(_ key: String) -> Data? {
    guard let entry = index[key], entry.count == 2, entry[0] >= 0, entry[1] > 0,
      entry[0] + entry[1] <= bytes.count
    else { return nil }
    return bytes.withUnsafeBytes { raw in
      var z = z_stream()
      guard inflateInit2_(&z, 31, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)) == Z_OK else {
        return nil
      }
      defer { inflateEnd(&z) }
      z.next_in = UnsafeMutablePointer(
        mutating: raw.bindMemory(to: UInt8.self).baseAddress!.advanced(by: entry[0]))
      z.avail_in = UInt32(entry[1])
      var out = Data(count: 2 * 1024 * 1024)
      let ok = out.withUnsafeMutableBytes { dst in
        z.next_out = dst.bindMemory(to: UInt8.self).baseAddress!
        z.avail_out = UInt32(dst.count)
        return inflate(&z, Z_FINISH) == Z_STREAM_END
      }
      // Return an owned slice copy instead of pinning the 2 MB scratch buffer.
      return ok ? Data(out.prefix(Int(z.total_out))) : nil
    }
  }
}

extension Press {
  func detailTiles(
    _ terrain: Bool, _ area: CGRect, _ scale: Double, _ center: Double,
    _ project: (Double, Double) -> CGPoint, _ ink: Int, names: Bool, english: Bool
  ) {
    guard let pack = terrain ? TilePack.relief : TilePack.streets else { return }
    func latitude(_ y: Double, _ n: Double) -> Double {
      atan(sinh(.pi * (1 - 2 * y / n))) * 180 / .pi
    }
    let level =
      scale < area.width / 65 ? 2 : scale < area.width / 13 ? 5 : scale < area.width / 2 ? 7 : 10
    let levels = terrain ? [10, 7, 5, 2].filter { $0 <= level } : [11]
    for z in levels {
      let n = pow(2.0, Double(z))
      var any = false
      for tile in pack.sortedKeys {
        guard !terrain || tile.z == z else { continue }
        let west = Double(tile.i) / n * 360 - 180
        let shift = 360 * ((center - west) / 360).rounded()
        let a = project(west + shift, latitude(Double(tile.j), n))
        let b = project(west + shift + 360 / n, latitude(Double(tile.j + 1), n))
        let rect = CGRect(x: a.x, y: a.y, width: b.x - a.x, height: b.y - a.y)
        guard rect.intersects(area), rect.width > area.width / 12, let data = pack.payload(tile.key)
        else { continue }
        any = true
        c.saveGState()
        c.clip(to: rect)
        if terrain {
          contours(data, rect, ink, area.width)
        } else {
          streets(data, rect, ink, area.width, names, english)
        }
        c.restoreGState()
      }
      if any { break }
    }
  }
  private func streets(
    _ data: Data, _ tile: CGRect, _ ink: Int, _ width: Double, _ names: Bool, _ english: Bool
  ) {
    guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
      let paths = object["paths"] as? [[Any]]
    else { return }
    func point(_ x: Int, _ y: Int) -> CGPoint {
      CGPoint(
        x: tile.minX + tile.width * Double(x) / 4096, y: tile.minY + tile.height * Double(y) / 4096)
    }
    c.setLineJoin(.round)
    for row in paths {
      guard let kind = row.first as? Int, let list = row.last as? [Int], list.count >= 4 else {
        continue
      }
      c.beginPath()
      c.move(to: point(list[0], list[1]))
      for i in stride(from: 2, to: list.count - 1, by: 2) {
        c.addLine(to: point(list[i], list[i + 1]))
      }
      if kind <= 1 {
        c.setFillColor(color(kind == 0 ? 0x83aab5 : 0x79a286, 0.57))
        c.fillPath()
      } else {
        c.setStrokeColor(color(ink, kind < 4 ? 0.18 : 0.48))
        c.setLineWidth(width * (kind < 4 ? 0.0008 : 0.002))
        c.strokePath()
      }
    }
    if names && tile.width > width * 0.35, let labels = object["labels"] as? [[Any]] {
      var areas = [CGRect]()
      for row in labels.prefix(80) {
        guard row.count >= 4, let x = row[0] as? Int, let y = row[1] as? Int,
          let title = row[english ? 3 : 2] as? String, !title.isEmpty
        else { continue }
        let pos = point(x, y)
        let box = CGRect(
          x: pos.x - width * 0.046, y: pos.y - width * 0.01, width: width * 0.092,
          height: width * 0.02)
        if areas.contains(where: { $0.intersects(box) }) { continue }
        areas.append(box)
        text(title, box, ink, "PingFangSC-Regular", 0.54)
      }
    }
  }
  private func contours(_ data: Data, _ tile: CGRect, _ ink: Int, _ width: Double) {
    guard let grid = try? JSONDecoder().decode([Int].self, from: data), grid.count == 65536 else {
      return
    }
    let step = max(20, (grid.max() ?? 0) / 16)
    let dx = tile.width / 256
    let dy = tile.height / 256
    c.setStrokeColor(color(ink, 0.43))
    c.setLineWidth(width * 0.001)
    c.beginPath()
    for y in 0..<255 {
      for x in 0..<255 {
        let i = y * 256 + x
        let h = grid[i] / step
        let q = CGPoint(x: tile.minX + dx * Double(x), y: tile.minY + dy * Double(y))
        if h != grid[i + 1] / step {
          c.move(to: q)
          c.addLine(to: CGPoint(x: q.x, y: q.y + dy))
        }
        if h != grid[i + 256] / step {
          c.move(to: q)
          c.addLine(to: CGPoint(x: q.x + dx, y: q.y))
        }
      }
    }
    c.strokePath()
  }
}

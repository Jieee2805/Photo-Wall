import Core
import Foundation

struct CityName: Sendable {
  let name, key: String
}

enum LocalNames {
  private struct Region: Sendable {
    let bounds: CGRect, city: CityName, polygon: [CGPoint]
    func contains(_ q: CGPoint) -> Bool {
      guard bounds.contains(q), var previous = polygon.last else { return false }
      var inside = false
      for pt in polygon {
        if (pt.y > q.y) != (previous.y > q.y)
          && q.x < pt.x + (previous.x - pt.x) * (q.y - pt.y) / (previous.y - pt.y)
        {
          inside.toggle()
        }
        previous = pt
      }
      return inside
    }
  }
  private struct Town: Sendable {
    let x, y: Double
    let city: CityName
  }
  // Preserve source order for counties sharing a boundary. Rings are immutable;
  // the latitude index restricts ray casting to the local candidates.
  private static let regions: [Int: [Region]] = {
    var index = [Int: [Region]]()
    for row in AtlasResources.regionsJSON ?? [] {
      guard row.count == 8, let x = row[0] as? Double, let y = row[1] as? Double,
        let east = row[2] as? Double, let north = row[3] as? Double,
        let name = row[4] as? String, let key = row[5] as? String, let unit = row[6] as? Double,
        let path = row[7] as? String
      else { continue }
      var points = [CGPoint]()
      decodeLine(path, unit) { x, y in points.append(CGPoint(x: x, y: y)) }
      let region = Region(
        bounds: CGRect(x: x, y: y, width: east - x, height: north - y),
        city: CityName(name: name, key: key), polygon: points)
      for lat in Int(floor(y))...Int(floor(north)) { index[lat, default: []].append(region) }
    }
    return index
  }()
  private static let towns: [Int: [Town]] = {
    let coast: [[Any]] = [
      [113.37, 22.13, "珠海", "Zhuhai"], [113.56, 22.27, "珠海", "Zhuhai"],
      [113.53, 22.11, "珠海", "Zhuhai"], [109.12, 21.04, "北海", "Beihai"],
    ]
    // Province polygons are for drawing only. A province must never replace a city.
    let earth = AtlasResources.earthJSON
    var towns = [Town]()
    for row in coast + (earth?["cities"] as? [[Any]] ?? []) + AtlasResources.worldTowns() {
      guard row.count >= 4, let x = row[0] as? Double, let y = row[1] as? Double,
        let name = row[2] as? String, let key = row[3] as? String,
        !["macau", "macao", "hong kong"].contains(key.lowercased())
      else { continue }
      towns.append(Town(x: x, y: y, city: CityName(name: name, key: key)))
    }
    return Dictionary(grouping: towns) { Int(floor($0.y)) }
  }()
  static func city(_ x: Double, _ y: Double) -> CityName? {
    let band = Int(floor(y))
    let q = CGPoint(x: x, y: y)
    if let region = regions[band]?.first(where: { $0.contains(q) }) { return region.city }
    let k = cos(y * .pi / 180)
    var best = 26.0
    var result: CityName?
    for lat in (band - 1)...(band + 1) {
      for t in towns[lat] ?? [] where abs(t.y - y) < 0.24 {
        let distance = hypot(t.y - y, (x - t.x).remainder(dividingBy: 360) * k) * 111.2
        if distance < best {
          best = distance
          result = t.city
        }
      }
    }
    return result
  }
  static func closest(_ x: Double, _ y: Double) -> String? { city(x, y)?.name }
}

func decodeLine(_ line: String, _ unit: Double, _ accept: (Double, Double) -> Void) {
  var x = 0
  var y = 0
  var bits = 0
  var n = 0
  var horizontal = true
  for byte in line.utf8 {
    let v = Int(byte) - 63
    n |= (v & 31) << bits
    if v >= 32 {
      bits += 5
      continue
    }
    let delta = (n >> 1) ^ -(n & 1)
    if horizontal {
      x += delta
    } else {
      y += delta
      accept(Double(x) / unit, Double(y) / unit)
    }
    horizontal.toggle()
    bits = 0
    n = 0
  }
}

package struct MapVisit: Sendable {
  let lon, lat: Double
  package let name, key: String
  let latin: String
  package let count: Int
  let fixed: Place?
  static func resolve(_ p: Project) -> [MapVisit] {
    let a = p.atlas
    let d = a.cartography
    var visits = [MapVisit]()
    var included = Set<UUID>()
    let assets = p.visible.sorted { l, r in
      let x = l.date ?? Date.distantFuture
      let y = r.date ?? Date.distantFuture
      return x == y ? l.id.uuidString < r.id.uuidString : x < y
    }
    for photo in assets where !a.excluded.contains(photo.id) {
      let match = d.location(photo)
      if let place = match {
        if a.excluded.contains(place.id) { continue }
        included.insert(place.id)
      }
      let fixed = d.assignments[photo.id] == nil ? nil : match
      guard let x = fixed?.lon ?? photo.lon, let y = fixed?.lat ?? photo.lat, abs(x) <= 180,
        abs(y) <= 90
      else { continue }
      let city =
        match.map { CityName(name: $0.name, key: $0.id.uuidString) } ?? LocalNames.city(x, y)
      let alias = a.names[photo.id].flatMap { $0.isEmpty ? nil : $0 }
      let key = alias ?? city?.key ?? ""
      if d.hiddenCities?.contains(key) == true { continue }
      let latin = match == nil ? city?.key ?? "" : ""
      let raw = city?.name ?? ""
      let name = alias ?? d.cityNames?[key] ?? (d.english && !latin.isEmpty ? latin : raw)
      visits.append(
        MapVisit(lon: x, lat: y, name: name, key: key, latin: latin, count: 1, fixed: match))
    }
    for place in d.places where !included.contains(place.id) && !a.excluded.contains(place.id) {
      let key = place.id.uuidString
      if d.hiddenCities?.contains(key) == true { continue }
      visits.append(
        MapVisit(
          lon: place.lon, lat: place.lat, name: d.cityNames?[key] ?? place.name, key: key,
          latin: "", count: 0, fixed: place))
    }
    return visits
  }
  static func group(_ visits: [MapVisit], byCity: Bool) -> [MapVisit] {
    guard byCity, visits.contains(where: { !$0.key.isEmpty }) else { return visits }
    var result = [MapVisit]()
    var slots = [String: Int]()
    for v in visits {
      // A point outside the gazetteer is still a real stop. Empty keys are
      // independent coordinates, never a shared city.
      guard !v.key.isEmpty else { result.append(v); continue }
      if let i = slots[v.key] {
        let a = result[i]
        let count = a.count + v.count
        let weight = Double(v.count) / Double(max(1, count))
        let x = a.lon + (v.lon - a.lon).remainder(dividingBy: 360) * weight
        let y = a.lat + (v.lat - a.lat) * weight
        result[i] = MapVisit(
          lon: v.fixed?.lon ?? x, lat: v.fixed?.lat ?? y, name: v.name, key: v.key, latin: v.latin,
          count: count, fixed: v.fixed)
      } else {
        slots[v.key] = result.count
        result.append(
          MapVisit(
            lon: v.fixed?.lon ?? v.lon, lat: v.fixed?.lat ?? v.lat, name: v.name, key: v.key,
            latin: v.latin, count: v.count, fixed: v.fixed))
      }
    }
    return result
  }
  package static func directory(_ project: Project) -> [MapVisit] {
    var p = project
    p.atlas.cartography.hiddenCities = nil
    return group(resolve(p), byCity: true).filter { !$0.key.isEmpty }.sorted { $0.count > $1.count }
  }
}

struct MapMarkers {
  var point: CGPoint
  var count: Int
  static func merge(_ points: [CGPoint], _ weights: [Int], _ visible: CGRect, cell: Double?)
    -> [Self]
  {
    var slots = [SIMD2<Int>: Int]()
    var results = [Self]()
    for (q, n) in zip(points, weights) where visible.contains(q) {
      if let cell, cell > 0 {
        let key = SIMD2(Int((q.x / cell).rounded()), Int((q.y / cell).rounded()))
        if let i = slots[key] {
          let prev = results[i]
          let total = prev.count + n
          let t = total == 0 ? 0.5 : Double(n) / Double(total)
          let x = prev.point.x + (q.x - prev.point.x) * t
          let y = prev.point.y + (q.y - prev.point.y) * t
          results[i] = Self(point: CGPoint(x: x, y: y), count: total)
          continue
        }
        slots[key] = results.count
      }
      results.append(Self(point: q, count: n))
    }
    return results
  }
}

/// Route, type and background edits never require a new offline city lookup.
package struct MapDirectoryInput: Equatable, Sendable {
  private let photos: [Asset]
  private let excluded: Set<UUID>
  private let names: [UUID: String]
  private let places: [Place]
  private let assigned: [UUID: UUID]
  private let cities: [String: String]?
  private let english: Bool
  package init(_ project: Project) {
    photos = project.visible
    let a = project.atlas
    let d = a.cartography
    excluded = a.excluded
    names = a.names
    places = d.places
    assigned = d.assignments
    cities = d.cityNames
    english = d.english
  }
}

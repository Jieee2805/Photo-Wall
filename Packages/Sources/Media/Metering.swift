import Core
import Foundation

extension Preview {
  /// Sample the existing linear P3 overview. The peak is an estimate, not file metadata.
  var meter: Meter? {
    var levels = [Double]()
    var chroma = 0.0
    var warm = 0.0
    var green = 0.0
    var peak = 1.0
    pixels.withUnsafeBytes { raw in
      let values = raw.bindMemory(to: Float16.self)
      let step = max(1, Int(sqrt(Double(width * height) / 1024)))
      for y in stride(from: 0, to: height, by: step) {
        for x in stride(from: 0, to: width, by: step) {
          let i = 4 * (y * width + x)
          guard i + 3 < values.count, values[i + 3] > 0 else { continue }
          let r = Double(values[i])
          let g = Double(values[i + 1])
          let b = Double(values[i + 2])
          guard r.isFinite, g.isFinite, b.isFinite else { continue }
          peak = max(peak, r, g, b)
          levels.append(sqrt(max(0, min(1, 0.229 * r + 0.692 * g + 0.079 * b))))
          let red = sqrt(max(0, min(1, r)))
          let blue = sqrt(max(0, min(1, b)))
          let gr = sqrt(max(0, min(1, g)))
          chroma += max(red, gr, blue) - min(red, gr, blue)
          warm += red - blue
          green += gr - (red + blue) / 2
        }
      }
    }
    guard !levels.isEmpty else { return nil }
    levels.sort()
    let n = Double(levels.count)
    return Meter(
      levels[levels.count / 20], levels[levels.count / 2], levels[levels.count * 19 / 20],
      chroma / n, warm / n, green / n, peak)
  }
}

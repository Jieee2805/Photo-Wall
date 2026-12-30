import Foundation

/// OKLCH. Hue in degrees. Keep legacy hue/light separate for existing grading and layout.
package struct PerceptualColor: Codable, Hashable, Sendable {
  package let l, c, h: Double
  package init(_ light: Double, _ chroma: Double, _ hue: Double) {
    l = light
    c = chroma
    h = hue
  }
  package init(red: Double, green: Double, blue: Double) {
    func linear(_ channel: Double) -> Double {
      channel <= 0.04045 ? channel / 12.92 : pow((channel + 0.055) / 1.055, 2.4)
    }
    let r = linear(red)
    let g = linear(green)
    let b = linear(blue)
    let x = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b)
    let y = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b)
    let z = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)
    let a = 1.9779984951 * x - 2.428592205 * y + 0.4505937099 * z
    let t = 0.0259040371 * x + 0.7827717662 * y - 0.808675766 * z
    self.init(
      0.2104542553 * x + 0.793617785 * y - 0.0040720468 * z, hypot(a, t),
      (atan2(t, a) * 180 / .pi + 360).truncatingRemainder(dividingBy: 360))
  }
}

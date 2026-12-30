import Foundation

package struct Meter: Codable, Hashable, Sendable {
  package let low, mid, high, chroma, warm, green, peak: Double
  package init(
    _ low: Double, _ mid: Double, _ high: Double, _ chroma: Double, _ warm: Double, _ green: Double,
    _ peak: Double
  ) {
    self.low = low
    self.mid = mid
    self.high = high
    self.chroma = chroma
    self.warm = warm
    self.green = green
    self.peak = peak
  }
}

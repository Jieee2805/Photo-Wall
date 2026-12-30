import Foundation

/// Statistics for the full spread, never a viewport or export tile.
package struct GradePlan: Sendable {
  private let pivot, target: Double
  private let hdrExcess: [Double]

  /// Match the median of the balanced HDR highlight peaks, not exposure of midtones.
  package func expansion(strength: Double) -> Double {
    guard !hdrExcess.isEmpty else { return target }
    func excess(_ i: Int) -> Double {
      let excess = hdrExcess[i]
      return excess * exp2(strength * min(1, max(-2, log2(target / excess))))
    }
    return min(3, (excess(hdrExcess.count / 2) + excess((hdrExcess.count - 1) / 2)) / 2)
  }
  private let transitions: [UUID: SIMD3<Double>]

  package init(_ assets: [Asset]) {
    func medianSorted(_ sorted: [Double], fallback: Double) -> Double {
      guard !sorted.isEmpty else { return fallback }
      return (sorted[sorted.count / 2] + sorted[(sorted.count - 1) / 2]) / 2
    }
    let mids = assets.compactMap { $0.hdr ? nil : Self.mid($0) }.sorted()
    pivot = min(0.62, max(0.42, 0.65 * medianSorted(mids, fallback: 0.5) + 0.35 * 0.5))
    let sortedStops = assets.compactMap { asset -> Double? in
      guard asset.hdr, let peak = asset.meter?.peak, peak > 1.001 else { return nil }
      return log2(peak - 1)
    }.sorted()
    // Blend a display-referred reference with the median *excess* radiance.
    // A single photograph still has a meaningful reference white.
    hdrExcess = sortedStops.map { exp2($0) }
    let reference = log2(1.5)
    let center = sortedStops.count < 2 ? reference : medianSorted(sortedStops, fallback: reference)
    target = min(3, max(0.55, exp2(0.7 * center + 0.3 * reference)))

    var shifts = [UUID: SIMD3<Double>]()
    shifts.reserveCapacity(assets.count)
    for (i, a) in assets.enumerated() {
      guard let own = a.meter else { continue }
      var mean = SIMD3<Double>.zero
      var weight = 0.0
      // Overlapping five-photo windows soften changes in red/blue cast,
      // green/magenta cast and chroma without averaging any image pixels.
      for j in max(0, i - 2)...min(assets.count - 1, i + 2) where j != i {
        guard let m = assets[j].meter else { continue }
        let w = (abs(j - i) == 1 ? 1.0 : 0.5) / (1 + 3 * abs(m.mid - own.mid))
        mean += SIMD3(m.warm, m.green, m.chroma) * w
        weight += w
      }
      if weight > 0 { mean /= weight } else { mean.z = own.chroma }
      let cast = mean - SIMD3(own.warm, own.green, own.chroma)
      // Reduce correction for strongly coloured subjects. Avoid manufacturing
      // colour in nearly monochrome photos.
      let confidence = min(1, own.chroma * 25) / (1 + 4 * max(0, own.chroma - 0.18))
      func limit(_ x: Double) -> Double { 0.18 * tanh(x / 0.18) * confidence }
      shifts[a.id] = SIMD3(limit(cast.x * 1.25), limit(cast.y * 1.5), limit(cast.z))
    }
    transitions = shifts
  }
  private static func mid(_ a: Asset) -> Double {
    a.meter?.mid ?? a.perceptual?.l ?? a.light
  }
  package func exposure(_ a: Asset, strength: Double) -> Double {
    guard !a.hdr, strength > 0 else { return 0 }
    let l = Self.mid(a)
    let error = 2 * log2((pivot + 0.06) / (max(0, l) + 0.06))
    let high = a.meter?.high ?? 0.8
    let guardHighlights = error > 0 ? max(0.3, min(1, (1.08 - high) * 3)) : 1
    return strength * 0.85 * tanh(error) * guardHighlights * min(1, max(0, l * 12))
  }
  package func color(_ a: Asset, strength: Double) -> SIMD3<Double> {
    (transitions[a.id] ?? .zero) * strength
  }
  package func gain(_ a: Asset, strength: Double) -> Double {
    guard a.hdr, strength > 0, let peak = a.meter?.peak, peak > 1.001 else { return 1 }
    let stops = log2(target / (peak - 1))
    return exp2(strength * min(1, max(-2, stops)))
  }
}

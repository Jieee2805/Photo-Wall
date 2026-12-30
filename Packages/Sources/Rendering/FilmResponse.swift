import Core
import Foundation

/// Original, display-referred RGB sensitometry. These are creative responses,
/// not manufacturer measurements or spectral data for a specific emulsion.
struct FilmResponse {
  let negative, paper, dye: F4

  init(_ look: FilmLook, strength: Double) {
    // Sensitivity offsets in stops, inter-layer inhibition, negative slope,
    // print slope, minimum reflectance, shadow/highlight toning, grain.
    func stock(
      stops: SIMD3<Float>, coupling: Float,
      negativeSlope slope: Float, printSlope contrast: Float, black floor: Float,
      shadows cool: Float, highlights warm: Float, grain: Float
    ) -> (F4, F4, F4) {
      // Normalize the paper white once per batch, not once per fragment.
      let density = 2 / (1 + exp2(-slope * log2(1 / Float(0.18)))) - 1
      let white = 1 + exp2(2.55 - contrast * density)
      return (
        F4(exp2(stops.x), exp2(stops.y), exp2(stops.z), coupling),
        F4(slope, contrast, floor, white),
        F4(cool, warm, grain, Float(strength))
      )
    }
    (negative, paper, dye) =
      switch look {
      case .original: (.zero, .zero, .zero)
      case .daylight:
        stock(
          stops: SIMD3(0.08, 0.04, -0.035), coupling: 0.03, negativeSlope: 0.35, printSlope: 11.9,
          black: 0.003, shadows: 0.025, highlights: 0.036, grain: 0.013)
      case .tungsten:
        stock(
          stops: SIMD3(-0.18, 0.015, 0.19), coupling: -0.05, negativeSlope: 0.33, printSlope: 12.4,
          black: 0.004, shadows: 0.16, highlights: 0.035, grain: 0.026)
      case .slide:
        stock(
          stops: SIMD3(-0.035, 0.005, 0.045), coupling: 0.19, negativeSlope: 0.40, printSlope: 13.4,
          black: 0.001, shadows: 0.035, highlights: 0.014, grain: 0.009)
      case .rose:
        stock(
          stops: SIMD3(0.15, -0.035, 0.08), coupling: -0.11, negativeSlope: 0.32, printSlope: 11.7,
          black: 0.011, shadows: -0.085, highlights: 0.06, grain: 0.022)
      case .chrome:
        stock(
          stops: SIMD3(-0.14, -0.03, -0.07), coupling: -0.21, negativeSlope: 0.4, printSlope: 12.8,
          black: 0.004, shadows: 0.18, highlights: 0.105, grain: 0.018)
      case .paper:
        stock(
          stops: SIMD3(0.05, -0.02, -0.12), coupling: -0.16, negativeSlope: 0.31, printSlope: 12.3,
          black: 0.015, shadows: -0.075, highlights: 0.13, grain: 0.033)
      case .air:
        stock(
          stops: SIMD3(0.16, 0.25, 0.26), coupling: -0.2, negativeSlope: 0.30, printSlope: 11.4,
          black: 0.01, shadows: 0.075, highlights: -0.015, grain: 0.008)
      case .negative:
        stock(
          stops: SIMD3(0.04, -0.04, -0.18), coupling: -0.19, negativeSlope: 0.37, printSlope: 13.2,
          black: 0.013, shadows: 0.22, highlights: 0.18, grain: 0.041)
      case .positive:
        stock(
          stops: SIMD3(-0.09, -0.07, 0.035), coupling: -0.11, negativeSlope: 0.38, printSlope: 12.6,
          black: 0.002, shadows: 0.035, highlights: -0.05, grain: 0.016)
      case .green:
        stock(
          stops: SIMD3(0.04, 0.145, 0.095), coupling: -0.17, negativeSlope: 0.32, printSlope: 12.0,
          black: 0.007, shadows: 0.145, highlights: 0.015, grain: 0.022)
      case .portrait:
        stock(
          stops: SIMD3(0.16, 0.08, 0.01), coupling: -0.1, negativeSlope: 0.34, printSlope: 12.15,
          black: 0.006, shadows: 0.065, highlights: 0.082, grain: 0.025)
      case .cream:
        stock(
          stops: SIMD3(0.22, 0.11, -0.11), coupling: -0.22, negativeSlope: 0.29, printSlope: 11.6,
          black: 0.015, shadows: -0.14, highlights: 0.155, grain: 0.012)
      case .mist:
        stock(
          stops: SIMD3(0.12, 0.12, 0.15), coupling: -0.26, negativeSlope: 0.28, printSlope: 11.5,
          black: 0.026, shadows: 0.07, highlights: 0.025, grain: 0.017)
      case .nordic:
        stock(
          stops: SIMD3(-0.15, 0.04, 0.15), coupling: -0.24, negativeSlope: 0.36, printSlope: 12.1,
          black: 0.006, shadows: 0.23, highlights: -0.045, grain: 0.014)
      case .silver:
        stock(
          stops: SIMD3(0, 0, 0), coupling: -1, negativeSlope: 0.39, printSlope: 13.25, black: 0.003,
          shadows: 0, highlights: 0, grain: 0.048)
      }
  }
}

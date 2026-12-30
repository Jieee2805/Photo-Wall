import Core

/// Bind identical grading uniforms for the printed-wall aperture and all other
/// photo quads. The material, border and overlay passes never enter this path.
struct PhotoGrading {
  let project: Project
  let plan: GradePlan?
  let film: FilmResponse
  let hdrMix: Float
  let bypass: Bool
  private let sdrExpansion: Double

  init(_ p: Project, _ view: Viewport, _ plan: GradePlan?) {
    project = p
    sdrExpansion = p.followHDR == true ? plan?.expansion(strength: p.hdrBalance) ?? 1.5 : p.expand
    self.plan = view.bypass ? nil : plan
    bypass = view.bypass
    hdrMix = view.hdr ? Float(view.hdrAmount) : 0
    film = FilmResponse(view.bypass ? .original : p.finish.filmLook, strength: p.finish.strength)
  }

  func apply(to q: inout Quad, asset: Asset, local: Grade) {
    let g = bypass ? Grade() : project.grade
    let l = bypass ? Grade() : local
    q.grade = F4(
      Float(g.ev + l.ev), Float(g.contrast * l.contrast),
      Float(g.saturation * l.saturation), Float(g.warmth + l.warmth))
    q.tone = F4(
      Float(g.shadows + l.shadows), Float(g.highlights + l.highlights),
      Float(g.tint + l.tint), Float(g.fade + l.fade))
    q.finish.z = Float(g.grain + l.grain)
    q.negative = film.negative
    q.printCurve = film.paper
    q.dye = film.dye
    let shifts = plan?.color(asset, strength: project.toneBalance) ?? .zero
    let exposure = plan?.exposure(asset, strength: project.sdrBalance) ?? 0
    q.balance = F4(Float(shifts.x), Float(shifts.y), Float(shifts.z), Float(exposure))
    let nativeGain = asset.hdr ? plan?.gain(asset, strength: project.hdrBalance) ?? 1 : 0
    let expansion = asset.hdr || bypass ? 0 : sdrExpansion
    q.dynamicRange = F4(
      Float(nativeGain), Float(expansion), hdrMix, bypass ? 0 : Float(project.shadowBoost ?? 0))
  }
}

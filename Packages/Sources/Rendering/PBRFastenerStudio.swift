import AppKit
import Core
import CoreGraphics
import Foundation
import Metal
import SceneKit
import Synchronization

/// Hardware-accelerated SceneKit + Metal 3D PBR fastener studio ported 1:1 from the Web Demo's
/// `PBRStudioRenderer.swift`. Renders transparent RGBA studio sprites for the 7 physical 3D
/// photo wall fasteners (`brassPin`, `corkPin`, `woodPushPin`, `mapPin`, `fineNail`, `woodenPeg`, `clip`)
/// with studio HDRI reflections, brushed-metal & wood/cork normal maps, and directional shadows.
enum PBRFastenerStudio {
  // Exact Demo sprite scale multipliers (`pbrProps.ts:24-25`).
  static let pinSpriteScale: Double = 3.45
  static let clampSpriteScale: Double = 3.70

  private struct CacheState: @unchecked Sendable {
    var device: MTLDevice?
    var fastenerHDRI: CGImage?
    var capNormal: CGImage?
    var wireNormal: CGImage?
    var corkTextures: (CGImage, CGImage)?
    var woodPinTextures: (CGImage, CGImage)?
    var woodPegTextures: (CGImage, CGImage)?
  }

  /// Synchronizes lazy immutable GPU/image caches across render workers.
  /// All cached CGImage / MTLDevice handles are immutable once created.
  private static let state = Mutex(CacheState())

  static func supports3D(_ pin: Pin) -> Bool {
    switch pin {
    case .brass, .cork, .push, .map, .nail, .peg, .clip: true
    default: false
    }
  }

  private static func pinName(_ pin: Pin) -> String {
    switch pin {
    case .brass: "brassPin"
    case .cork: "corkPin"
    case .push: "woodPushPin"
    case .map: "mapPin"
    case .nail: "fineNail"
    case .peg: "woodenPeg"
    case .clip: "clip"
    default: "brassPin"
    }
  }

  static func renderFastener(
    pin: Pin, lightAngle: Double, tintHex: Int, size: Int, variant: Int
  ) -> CGImage? {
    guard supports3D(pin) else { return nil }
    let device = state.withLock { s -> MTLDevice? in
      if s.device == nil { s.device = MTLCreateSystemDefaultDevice() }
      return s.device
    }
    guard let device else { return nil }
    let qAngle = (Int((lightAngle / 15.0).rounded()) * 15 % 360 + 360) % 360
    let normVar = ((variant % 4) + 4) % 4
    let scene = buildFastenerScene(
      type: pinName(pin), lightAngleDeg: Double(qAngle), tintHex: tintHex, variant: normVar)
    return snapshotTransparent(scene: scene, cameraName: "mainCam", device: device, width: size, height: size)
  }

  private static func snapshotTransparent(
    scene: SCNScene, cameraName: String, device: MTLDevice, width: Int, height: Int
  ) -> CGImage? {
    let renderer = SCNRenderer(device: device, options: nil)
    renderer.scene = scene
    if let cam = scene.rootNode.childNode(withName: cameraName, recursively: true) {
      renderer.pointOfView = cam
    }
    SCNTransaction.flush()
    let nsImg = renderer.snapshot(
      atTime: 0, with: CGSize(width: width, height: height), antialiasingMode: .multisampling4X)
    var rect = NSRect(origin: .zero, size: nsImg.size)
    guard let rawCG = nsImg.cgImage(forProposedRect: &rect, context: nil, hints: nil) else { return nil }

    let cs = CGColorSpace(name: CGColorSpace.sRGB)!
    let bytesPerRow = width * 4
    guard
      let ctx = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: bytesPerRow,
        space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { return rawCG }
    ctx.clear(CGRect(x: 0, y: 0, width: width, height: height))
    ctx.draw(rawCG, in: CGRect(x: 0, y: 0, width: width, height: height))

    if let data = ctx.data {
      let p = data.bindMemory(to: UInt8.self, capacity: bytesPerRow * height)
      for i in stride(from: 0, to: bytesPerRow * height, by: 4) where p[i + 3] <= 4 {
        p[i] = 0; p[i + 1] = 0; p[i + 2] = 0; p[i + 3] = 0
      }
    }
    return ctx.makeImage()
  }

  // MARK: - Studio Linear HDR Environment

  private static func makeFastenerHDRI() -> CGImage {
    let w = 512, h = 256
    var floats = [Float](repeating: 0, count: w * h * 4)

    func addSoftbox(
      _ u0: Float, _ v0: Float, _ rx: Float, _ ry: Float, _ power: Float,
      _ r: Float, _ g: Float, _ b: Float, _ falloff: Float
    ) {
      for y in 0..<h {
        let v = (Float(y) + 0.5) / Float(h)
        let dy = abs(v - v0) / ry
        if dy > 1.8 { continue }
        for x in 0..<w {
          let u = (Float(x) + 0.5) / Float(w)
          var du = abs(u - u0)
          if du > 0.5 { du = 1.0 - du }
          du /= rx
          if du > 1.8 { continue }
          let d = max(0, 1.0 - pow(max(du, dy), falloff))
          if d <= 0 { continue }
          let k = pow(d, 1.7) * power
          let idx = (y * w + x) * 4
          floats[idx] += k * r
          floats[idx + 1] += k * g
          floats[idx + 2] += k * b
        }
      }
    }

    for y in 0..<h {
      let v = Float(y) / Float(h)
      let horizon = exp(-pow((v - 0.52) * 3.4, 2.0)) * 0.16
      let sky = max(0, 0.45 - v) * 0.14
      let table = max(0, v - 0.58) * 0.36
      let baseR: Float = 0.038 + horizon * 1.02 + sky * 0.96 + table * 1.06
      let baseG: Float = 0.039 + horizon * 1.00 + sky * 0.99 + table * 0.99
      let baseB: Float = 0.044 + horizon * 0.96 + sky * 1.06 + table * 0.90
      for x in 0..<w {
        let idx = (y * w + x) * 4
        floats[idx] = baseR; floats[idx + 1] = baseG; floats[idx + 2] = baseB; floats[idx + 3] = 1.0
      }
    }

    addSoftbox(0.28, 0.34, 0.14, 0.22, 1.85, 1.0, 0.95, 0.87, 2.3)
    addSoftbox(0.48, 0.10, 0.36, 0.12, 0.72, 0.98, 0.97, 0.94, 2.2)
    addSoftbox(0.76, 0.42, 0.048, 0.30, 1.25, 0.86, 0.92, 1.0, 2.6)

    let cs = CGColorSpace(name: CGColorSpace.extendedLinearSRGB)!
    let bitmapInfo = CGBitmapInfo(
      rawValue: CGBitmapInfo.floatComponents.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        | CGImageAlphaInfo.last.rawValue)
    let data = floats.withUnsafeBufferPointer { Data(buffer: $0) }
    let provider = CGDataProvider(data: data as CFData)!
    return CGImage(
      width: w, height: h, bitsPerComponent: 32, bitsPerPixel: 128, bytesPerRow: w * 16,
      space: cs, bitmapInfo: bitmapInfo, provider: provider, decode: nil, shouldInterpolate: true,
      intent: .defaultIntent)!
  }

  private static func getFastenerStudioHDRI() -> CGImage {
    if let hit = state.withLock({ $0.fastenerHDRI }) { return hit }
    let img = makeFastenerHDRI()
    return state.withLock { s in
      if let hit = s.fastenerHDRI { return hit }
      s.fastenerHDRI = img
      return img
    }
  }

  private static func getCapNormalMap() -> CGImage {
    state.withLock { s in
      if let hit = s.capNormal { return hit }
      let size = 512
      let cs = CGColorSpaceCreateDeviceRGB()
      let ctx = CGContext(
        data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: size * 4,
        space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
      let p = ctx.data!.bindMemory(to: UInt8.self, capacity: size * size * 4)
      let half = Float(size) * 0.5
      for y in 0..<size {
        for x in 0..<size {
          let dx = (Float(x) + 0.5 - half) / half
          let dy = (Float(y) + 0.5 - half) / half
          let r = max(0.001, hypot(dx, dy))
          let ripple = sin(r * 220.0) * 0.045 + sin(r * 95.0) * 0.025
          let nx = (dx / r) * ripple
          let ny = (dy / r) * ripple
          let nz = sqrt(max(0.01, 1.0 - nx * nx - ny * ny))
          let i = (y * size + x) * 4
          p[i] = UInt8(max(0, min(255, (nx * 0.5 + 0.5) * 255)))
          p[i + 1] = UInt8(max(0, min(255, (ny * 0.5 + 0.5) * 255)))
          p[i + 2] = UInt8(max(0, min(255, (nz * 0.5 + 0.5) * 255)))
          p[i + 3] = 255
        }
      }
      let img = ctx.makeImage()!
      s.capNormal = img
      return img
    }
  }

  private static func getBrushedWireNormalMap() -> CGImage {
    state.withLock { s in
      if let hit = s.wireNormal { return hit }
      let w = 256, h = 512
      var rng = DemoRNG(0xB4A5_5123)
      let cs = CGColorSpaceCreateDeviceRGB()
      let ctx = CGContext(
        data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
        space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
      let p = ctx.data!.bindMemory(to: UInt8.self, capacity: w * h * 4)
      var streaks = [Float](repeating: 0, count: w)
      for x in 0..<w { streaks[x] = Float(rng.range(-0.14, 0.14)) }
      for y in 0..<h {
        for x in 0..<w {
          let nx = streaks[x] + Float(rng.range(-0.025, 0.025))
          let ny = Float(sin(Double(y) * 0.25) * 0.02 + rng.range(-0.015, 0.015))
          let nz = sqrt(max(0.1, 1.0 - nx * nx - ny * ny))
          let i = (y * w + x) * 4
          p[i] = UInt8(max(0, min(255, (nx * 0.5 + 0.5) * 255)))
          p[i + 1] = UInt8(max(0, min(255, (ny * 0.5 + 0.5) * 255)))
          p[i + 2] = UInt8(max(0, min(255, (nz * 0.5 + 0.5) * 255)))
          p[i + 3] = 255
        }
      }
      let img = ctx.makeImage()!
      s.wireNormal = img
      return img
    }
  }

  // MARK: - Procedural Surface Maps

  private static func heightToNormal(_ heightImg: CGImage, strength: Float) -> CGImage {
    let w = heightImg.width, h = heightImg.height
    let cs = CGColorSpaceCreateDeviceRGB()
    let srcCtx = CGContext(
      data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
      space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    srcCtx.draw(heightImg, in: CGRect(x: 0, y: 0, width: w, height: h))
    let dstCtx = CGContext(
      data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
      space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let sp = srcCtx.data!.bindMemory(to: UInt8.self, capacity: w * h * 4)
    let dp = dstCtx.data!.bindMemory(to: UInt8.self, capacity: w * h * 4)
    func lum(_ x: Int, _ y: Int) -> Float {
      let cx = (x + w) % w, cy = (y + h) % h
      return Float(sp[(cy * w + cx) * 4]) / 255.0
    }
    for y in 0..<h {
      for x in 0..<w {
        let gx = (lum(x + 1, y) - lum(x - 1, y)) * strength
        let gy = (lum(x, y + 1) - lum(x, y - 1)) * strength
        var nx = -gx, ny = -gy, nz: Float = 1.0
        let len = sqrt(nx * nx + ny * ny + nz * nz)
        nx /= len; ny /= len; nz /= len
        let i = (y * w + x) * 4
        dp[i] = UInt8(max(0, min(255, (nx * 0.5 + 0.5) * 255)))
        dp[i + 1] = UInt8(max(0, min(255, (ny * 0.5 + 0.5) * 255)))
        dp[i + 2] = UInt8(max(0, min(255, (nz * 0.5 + 0.5) * 255)))
        dp[i + 3] = 255
      }
    }
    return dstCtx.makeImage()!
  }

  private static func getCorkTextures() -> (CGImage, CGImage) {
    state.withLock { s in
      if let hit = s.corkTextures { return hit }
      let size = 512
      var rng = DemoRNG(0xC09C_2026)
      let cs = CGColorSpace(name: CGColorSpace.sRGB)!
      let aCtx = CGContext(
        data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: size * 4,
        space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
      let hCtx = CGContext(
        data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: size * 4,
        space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
      aCtx.setFillColor(color(0xB1814C))
      aCtx.fill(CGRect(x: 0, y: 0, width: size, height: size))
      hCtx.setFillColor(CGColor(srgbRed: 0.65, green: 0.65, blue: 0.65, alpha: 1))
      hCtx.fill(CGRect(x: 0, y: 0, width: size, height: size))
      for _ in 0..<680 {
        let x = CGFloat(rng.range(0, Double(size)))
        let y = CGFloat(rng.range(0, Double(size)))
        let rw = CGFloat(rng.range(4, 24))
        let rh = CGFloat(rng.range(3, 16))
        let mode = rng.next()
        let fillA: CGColor
        let fillH: CGColor
        if mode < 0.25 {
          fillA = color(0x5A371B, rng.range(0.5, 0.88))
          fillH = CGColor(srgbRed: 0.14, green: 0.14, blue: 0.14, alpha: 0.8)
        } else if mode < 0.65 {
          fillA = color(0xD8B181, rng.range(0.35, 0.72))
          fillH = CGColor(srgbRed: 0.88, green: 0.88, blue: 0.88, alpha: 0.6)
        } else {
          fillA = color(0x9E7043, rng.range(0.3, 0.65))
          fillH = CGColor(srgbRed: 0.44, green: 0.44, blue: 0.44, alpha: 0.5)
        }
        let rot = CGFloat(rng.range(0, .pi))
        let r = CGRect(x: -rw / 2, y: -rh / 2, width: rw, height: rh)
        aCtx.saveGState(); aCtx.translateBy(x: x, y: y); aCtx.rotate(by: rot)
        aCtx.setFillColor(fillA); aCtx.fillEllipse(in: r); aCtx.restoreGState()
        hCtx.saveGState(); hCtx.translateBy(x: x, y: y); hCtx.rotate(by: rot)
        hCtx.setFillColor(fillH); hCtx.fillEllipse(in: r); hCtx.restoreGState()
      }
      let res = (aCtx.makeImage()!, heightToNormal(hCtx.makeImage()!, strength: 2.2))
      s.corkTextures = res
      return res
    }
  }

  private static func buildWoodTextures(baseHex: Int, grainHex: Int) -> (CGImage, CGImage) {
    let size = 512
    let cs = CGColorSpace(name: CGColorSpace.sRGB)!
    let aCtx = CGContext(
      data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: size * 4,
      space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let hCtx = CGContext(
      data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: size * 4,
      space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    aCtx.setFillColor(color(baseHex))
    aCtx.fill(CGRect(x: 0, y: 0, width: size, height: size))
    hCtx.setFillColor(CGColor(srgbRed: 0.55, green: 0.55, blue: 0.55, alpha: 1))
    hCtx.fill(CGRect(x: 0, y: 0, width: size, height: size))
    var rng = DemoRNG(0x300D_2026)
    for i in 0..<72 {
      let x = CGFloat(i) / 72.0 * CGFloat(size) + CGFloat(rng.range(-4, 4))
      let lw = CGFloat(rng.range(1.2, 4.2))
      let a = rng.range(0.10, 0.34)
      let p = CGMutablePath()
      p.move(to: CGPoint(x: x, y: 0))
      p.addCurve(
        to: CGPoint(x: x + CGFloat(rng.range(-8, 8)), y: CGFloat(size)),
        control1: CGPoint(x: x + CGFloat(rng.range(-18, 18)), y: CGFloat(size) * 0.33),
        control2: CGPoint(x: x + CGFloat(rng.range(-18, 18)), y: CGFloat(size) * 0.66))
      aCtx.setStrokeColor(color(i % 4 == 0 ? 0xF6DFB8 : grainHex, a))
      aCtx.setLineWidth(lw); aCtx.addPath(p); aCtx.strokePath()
      let hv: CGFloat = i % 4 == 0 ? 0.72 : 0.36
      hCtx.setStrokeColor(CGColor(srgbRed: hv, green: hv, blue: hv, alpha: CGFloat(a)))
      hCtx.setLineWidth(lw); hCtx.addPath(p); hCtx.strokePath()
    }
    return (aCtx.makeImage()!, heightToNormal(hCtx.makeImage()!, strength: 1.5))
  }

  private static func getWoodTextures(peg: Bool) -> (CGImage, CGImage) {
    state.withLock { s in
      if peg {
        if let hit = s.woodPegTextures { return hit }
        let res = buildWoodTextures(baseHex: 0xCAA06D, grainHex: 0x7A4C24)
        s.woodPegTextures = res
        return res
      } else {
        if let hit = s.woodPinTextures { return hit }
        let res = buildWoodTextures(baseHex: 0xC59763, grainHex: 0x744924)
        s.woodPinTextures = res
        return res
      }
    }
  }

  // MARK: - Lathe & Swept Tube Meshes

  private static func buildLatheGeometry(profile: [(r: Float, y: Float)], segments: Int = 96) -> SCNGeometry {
    var positions: [SCNVector3] = []
    var normals: [SCNVector3] = []
    var uvs: [CGPoint] = []
    var indices: [UInt32] = []

    var profNormals: [(nr: Float, ny: Float)] = []
    let count = profile.count
    for i in 0..<count {
      let prev = profile[max(0, i - 1)]
      let next = profile[min(count - 1, i + 1)]
      var nr = next.y - prev.y
      var ny = -(next.r - prev.r)
      let len = hypot(nr, ny)
      if len > 1e-6 { nr /= len; ny /= len } else { nr = 0; ny = 1 }
      profNormals.append((nr, ny))
    }

    let maxR = max(0.001, profile.map(\.r).max() ?? 1.0)
    for s in 0...segments {
      let u = Float(s) / Float(segments)
      let theta = u * Float.pi * 2.0
      let ct = cos(theta), st = sin(theta)
      for i in 0..<count {
        let p = profile[i], n = profNormals[i]
        positions.append(SCNVector3(p.r * ct, p.y, p.r * st))
        normals.append(SCNVector3(n.nr * ct, n.ny, n.nr * st))
        uvs.append(CGPoint(x: CGFloat(0.5 + (p.r / maxR) * 0.49 * ct), y: CGFloat(0.5 + (p.r / maxR) * 0.49 * st)))
      }
    }

    for s in 0..<segments {
      for i in 0..<(count - 1) {
        let a = UInt32(s * count + i)
        let b = UInt32((s + 1) * count + i)
        let c = UInt32((s + 1) * count + i + 1)
        let d = UInt32(s * count + i + 1)
        indices.append(contentsOf: [a, d, c, a, c, b])
      }
    }

    return SCNGeometry(
      sources: [
        SCNGeometrySource(vertices: positions),
        SCNGeometrySource(normals: normals),
        SCNGeometrySource(textureCoordinates: uvs),
      ],
      elements: [SCNGeometryElement(indices: indices, primitiveType: .triangles)])
  }

  private static func buildTubeGeometry(points: [SCNVector3], radius: Float, radialSegments: Int = 20) -> SCNGeometry {
    let n = points.count
    var positions: [SCNVector3] = []
    var normals: [SCNVector3] = []
    var uvs: [CGPoint] = []
    var indices: [UInt32] = []

    func sub(_ a: SCNVector3, _ b: SCNVector3) -> SCNVector3 { SCNVector3(a.x - b.x, a.y - b.y, a.z - b.z) }
    func add(_ a: SCNVector3, _ b: SCNVector3) -> SCNVector3 { SCNVector3(a.x + b.x, a.y + b.y, a.z + b.z) }
    func mul(_ a: SCNVector3, _ s: Float) -> SCNVector3 { let g = CGFloat(s); return SCNVector3(a.x * g, a.y * g, a.z * g) }
    func cross(_ a: SCNVector3, _ b: SCNVector3) -> SCNVector3 {
      SCNVector3(a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x)
    }
    func norm(_ a: SCNVector3) -> SCNVector3 {
      let l = sqrt(a.x * a.x + a.y * a.y + a.z * a.z)
      return l > 1e-6 ? SCNVector3(a.x / l, a.y / l, a.z / l) : SCNVector3(0, 1, 0)
    }
    func dot(_ a: SCNVector3, _ b: SCNVector3) -> Float { Float(a.x * b.x + a.y * b.y + a.z * b.z) }

    var prevNormal = SCNVector3(0, 0, 1)
    for i in 0..<n {
      let pPrev = i > 0 ? points[i - 1] : points[i]
      let pNext = i < n - 1 ? points[i + 1] : points[i]
      let tangent = norm(sub(pNext, pPrev))
      var N = sub(prevNormal, mul(tangent, dot(prevNormal, tangent)))
      if sqrt(Float(N.x * N.x + N.y * N.y + N.z * N.z)) < 0.01 {
        let ref = abs(Float(tangent.z)) < 0.9 ? SCNVector3(0, 0, 1) : SCNVector3(1, 0, 0)
        N = cross(tangent, ref)
      }
      N = norm(N)
      let B = norm(cross(tangent, N))
      prevNormal = N

      let v = Float(i) / Float(max(1, n - 1))
      for s in 0...radialSegments {
        let u = Float(s) / Float(radialSegments)
        let theta = u * Float.pi * 2.0
        let dir = norm(add(mul(N, cos(theta)), mul(B, sin(theta))))
        positions.append(add(points[i], mul(dir, radius)))
        normals.append(dir)
        uvs.append(CGPoint(x: CGFloat(u), y: CGFloat(v)))
      }
    }

    let stride = radialSegments + 1
    for i in 0..<(n - 1) {
      for s in 0..<radialSegments {
        let a = UInt32(i * stride + s)
        let b = UInt32((i + 1) * stride + s)
        let c = UInt32((i + 1) * stride + s + 1)
        let d = UInt32(i * stride + s + 1)
        // Outward-facing CCW winding: (c - a) x (b - a) = +dir
        indices.append(contentsOf: [a, c, b, a, d, c])
      }
    }
    if n >= 2 {
      for isStart in [true, false] {
        let ci = isStart ? 0 : (n - 1)
        let centerIdx = UInt32(positions.count)
        let t = isStart ? norm(sub(points[0], points[1])) : norm(sub(points[n - 1], points[n - 2]))
        positions.append(points[ci]); normals.append(t); uvs.append(CGPoint(x: 0.5, y: 0.5))
        let base = UInt32(ci * stride)
        for s in 0..<radialSegments {
          let v0 = base + UInt32(s), v1 = base + UInt32(s + 1)
          if isStart { indices.append(contentsOf: [centerIdx, v1, v0]) }
          else { indices.append(contentsOf: [centerIdx, v0, v1]) }
        }
      }
    }

    return SCNGeometry(
      sources: [
        SCNGeometrySource(vertices: positions),
        SCNGeometrySource(normals: normals),
        SCNGeometrySource(textureCoordinates: uvs),
      ],
      elements: [SCNGeometryElement(indices: indices, primitiveType: .triangles)])
  }

  // MARK: - 3D PBR Photo Wall Fastener Scene

  private static func buildFastenerScene(
    type: String, lightAngleDeg: Double, tintHex: Int, variant: Int
  ) -> SCNScene {
    let scene = SCNScene()
    scene.background.contents = NSColor.clear
    scene.lightingEnvironment.contents = getFastenerStudioHDRI()
    scene.lightingEnvironment.intensity = 1.05

    let steelMat = SCNMaterial()
    steelMat.lightingModel = .physicallyBased
    steelMat.diffuse.contents = NSColor(srgbRed: 0.58, green: 0.61, blue: 0.65, alpha: 1)
    steelMat.metalness.contents = 0.88
    steelMat.roughness.contents = 0.42
    steelMat.clearCoat.contents = 0.0
    steelMat.normal.contents = getCapNormalMap()
    steelMat.normal.intensity = 0.45

    let brassMat = SCNMaterial()
    brassMat.lightingModel = .physicallyBased
    brassMat.diffuse.contents = NSColor(srgbRed: 0.78, green: 0.58, blue: 0.23, alpha: 1)
    brassMat.metalness.contents = 0.90
    brassMat.roughness.contents = 0.28
    brassMat.clearCoat.contents = 0.26
    brassMat.clearCoatRoughness.contents = 0.22
    brassMat.normal.contents = getCapNormalMap()
    brassMat.normal.intensity = 0.42

    let wireBrassMat = SCNMaterial()
    wireBrassMat.lightingModel = .physicallyBased
    wireBrassMat.diffuse.contents = NSColor(srgbRed: 0.94, green: 0.77, blue: 0.38, alpha: 1)
    wireBrassMat.metalness.contents = 0.95
    wireBrassMat.roughness.contents = 0.16
    wireBrassMat.clearCoat.contents = 0.65
    wireBrassMat.clearCoatRoughness.contents = 0.08
    wireBrassMat.normal.contents = getBrushedWireNormalMap()
    wireBrassMat.normal.intensity = 0.14

    let nailSteelMat = SCNMaterial()
    nailSteelMat.lightingModel = .physicallyBased
    nailSteelMat.diffuse.contents = NSColor(srgbRed: 0.72, green: 0.75, blue: 0.80, alpha: 1)
    nailSteelMat.metalness.contents = 0.88
    nailSteelMat.roughness.contents = 0.30
    nailSteelMat.clearCoat.contents = 0.18
    nailSteelMat.clearCoatRoughness.contents = 0.22
    nailSteelMat.normal.contents = getCapNormalMap()
    nailSteelMat.normal.intensity = 0.38

    let pinTilts: [(Float, Float)] = [(-0.22, 0.20), (-0.26, -0.24), (-0.10, 0.08), (0.16, -0.28)]
    let tilt = pinTilts[variant % 4]

    let holder = SCNNode()
    scene.rootNode.addChildNode(holder)

    var camFOV: CGFloat = 19
    var camPos = SCNVector3(0, 0, 8.8)
    var camTarget = SCNVector3(0, 0, 0)
    var keyZ: Float = 5.4
    var keyIntensity: CGFloat = 560
    var fillIntensity: CGFloat = 170
    var shadowRadius: CGFloat = 6.0
    var shadowOpacity: CGFloat = 0.42

    switch type {
    case "brassPin":
      let shank = SCNNode(geometry: SCNCylinder(radius: 0.052, height: 0.34))
      shank.geometry?.materials = [steelMat]
      shank.eulerAngles.x = .pi * 0.5
      shank.position = SCNVector3(0, 0, 0.14)
      shank.castsShadow = true
      holder.addChildNode(shank)
      let prof: [(r: Float, y: Float)] = [
        (0.00, 0.00), (0.72, 0.00), (0.78, 0.04), (0.80, 0.09), (0.76, 0.14),
        (0.64, 0.18), (0.50, 0.25), (0.33, 0.33), (0.14, 0.37), (0.00, 0.38),
      ]
      let head = SCNNode(geometry: buildLatheGeometry(profile: prof))
      head.geometry?.materials = [brassMat]
      head.eulerAngles.x = .pi * 0.5
      head.position = SCNVector3(0, 0, 0.24)
      head.castsShadow = true
      holder.addChildNode(head)
      holder.eulerAngles = SCNVector3(tilt.0, tilt.1, 0)

    case "corkPin":
      let cork = getCorkTextures()
      let corkMat = SCNMaterial()
      corkMat.lightingModel = .physicallyBased
      corkMat.diffuse.contents = cork.0
      corkMat.normal.contents = cork.1
      corkMat.normal.intensity = 1.15
      corkMat.metalness.contents = 0.0
      corkMat.roughness.contents = 0.94
      let shank = SCNNode(geometry: SCNCylinder(radius: 0.05, height: 0.28))
      shank.geometry?.materials = [steelMat]
      shank.eulerAngles.x = .pi * 0.5
      shank.position = SCNVector3(0, 0, 0.12)
      shank.castsShadow = true
      holder.addChildNode(shank)
      let collar = SCNNode(geometry: SCNTorus(ringRadius: 0.72, pipeRadius: 0.072))
      collar.geometry?.materials = [brassMat]
      collar.eulerAngles.x = .pi * 0.5
      collar.position = SCNVector3(0, 0, 0.22)
      collar.castsShadow = true
      holder.addChildNode(collar)
      let cap = SCNNode(geometry: SCNCylinder(radius: 0.69, height: 0.34))
      cap.geometry?.materials = [corkMat]
      cap.eulerAngles.x = .pi * 0.5
      cap.position = SCNVector3(0, 0, 0.36)
      cap.castsShadow = true
      holder.addChildNode(cap)
      holder.eulerAngles = SCNVector3(tilt.0 * 0.85, tilt.1 * 0.85, 0)

    case "woodPushPin":
      let wood = getWoodTextures(peg: false)
      let woodMat = SCNMaterial()
      woodMat.lightingModel = .physicallyBased
      woodMat.diffuse.contents = wood.0
      woodMat.normal.contents = wood.1
      woodMat.normal.intensity = 0.72
      woodMat.roughness.contents = 0.50
      woodMat.clearCoat.contents = 0.22
      woodMat.clearCoatRoughness.contents = 0.30
      let prof: [(r: Float, y: Float)] = [
        (0.00, 0.00), (0.68, 0.00), (0.74, 0.08), (0.58, 0.16),
        (0.30, 0.30), (0.26, 0.48), (0.40, 0.62), (0.54, 0.72),
        (0.50, 0.82), (0.25, 0.86), (0.00, 0.86),
      ]
      let pin = SCNNode(geometry: buildLatheGeometry(profile: prof))
      pin.geometry?.materials = [woodMat]
      pin.eulerAngles.x = .pi * 0.5
      pin.position = SCNVector3(0, 0, 0.18)
      pin.castsShadow = true
      holder.addChildNode(pin)
      let needle = SCNNode(geometry: SCNCylinder(radius: 0.048, height: 0.42))
      needle.geometry?.materials = [steelMat]
      needle.eulerAngles.x = .pi * 0.5
      needle.position = SCNVector3(0, 0, 0.10)
      needle.castsShadow = true
      holder.addChildNode(needle)
      holder.eulerAngles = SCNVector3(tilt.0 * 0.9, tilt.1 * 0.9, 0)

    case "mapPin":
      camPos = SCNVector3(0.55, -2.25, 8.2)
      camTarget = SCNVector3(0, 0.14, 0.36)
      keyIntensity = 660
      fillIntensity = 240
      let hex = (tintHex == 0xE8C6C0 || tintHex == 0) ? 0xEEE8DC : tintHex
      let pearlMat = SCNMaterial()
      pearlMat.lightingModel = .physicallyBased
      pearlMat.diffuse.contents = NSColor(
        srgbRed: CGFloat((hex >> 16) & 255) / 255,
        green: CGFloat((hex >> 8) & 255) / 255,
        blue: CGFloat(hex & 255) / 255, alpha: 1)
      pearlMat.metalness.contents = 0.04
      pearlMat.roughness.contents = 0.22
      pearlMat.clearCoat.contents = 0.52
      pearlMat.clearCoatRoughness.contents = 0.14
      let needle = SCNNode(geometry: SCNCylinder(radius: 0.055, height: 0.88))
      needle.geometry?.materials = [nailSteelMat]
      needle.eulerAngles.x = .pi * 0.5
      needle.position = SCNVector3(0, 0, 0.42)
      needle.castsShadow = true
      holder.addChildNode(needle)
      let collar = SCNNode(geometry: SCNTorus(ringRadius: 0.17, pipeRadius: 0.048))
      collar.geometry?.materials = [brassMat]
      collar.eulerAngles.x = .pi * 0.5
      collar.position = SCNVector3(0, 0, 0.52)
      collar.castsShadow = true
      holder.addChildNode(collar)
      let sphere = SCNSphere(radius: 0.52)
      sphere.segmentCount = 96
      sphere.materials = [pearlMat]
      let head = SCNNode(geometry: sphere)
      head.position = SCNVector3(0, 0, 0.88)
      head.castsShadow = true
      holder.addChildNode(head)
      holder.eulerAngles = SCNVector3(tilt.0 * 1.15 - 0.14, tilt.1 * 1.15 + 0.08, 0)

    case "fineNail":
      camPos = SCNVector3(0.48, -2.15, 8.2)
      camTarget = SCNVector3(0, 0.12, 0.32)
      keyIntensity = 600
      fillIntensity = 240
      let needle = SCNNode(geometry: SCNCylinder(radius: 0.068, height: 0.78))
      needle.geometry?.materials = [nailSteelMat]
      needle.eulerAngles.x = .pi * 0.5
      needle.position = SCNVector3(0, 0, 0.38)
      needle.castsShadow = true
      holder.addChildNode(needle)
      let prof: [(r: Float, y: Float)] = [
        (0.00, 0.00), (0.46, 0.00), (0.49, 0.04), (0.46, 0.10),
        (0.36, 0.16), (0.20, 0.20), (0.00, 0.21),
      ]
      let head = SCNNode(geometry: buildLatheGeometry(profile: prof))
      head.geometry?.materials = [nailSteelMat]
      head.eulerAngles.x = .pi * 0.5
      head.position = SCNVector3(0, 0, 0.72)
      head.castsShadow = true
      holder.addChildNode(head)
      holder.eulerAngles = SCNVector3(tilt.0 * 1.15 - 0.16, tilt.1 * 1.15 + 0.06, 0)

    case "woodenPeg":
      // Authentic front-facing Japanese hinoki clothespin: front & back jaws stacked along Z,
      // recessed spring waist, and 4 gleaming stainless steel torsion coils wrapping OUTSIDE.
      camFOV = 22
      camPos = SCNVector3(0.45, -1.05, 9.8)
      camTarget = SCNVector3(0, 0, 0.24)
      keyZ = 4.6
      keyIntensity = 760
      fillIntensity = 260
      shadowRadius = 4.2
      shadowOpacity = 0.48
      let wood = getWoodTextures(peg: true)
      let woodMat = SCNMaterial()
      woodMat.lightingModel = .physicallyBased
      woodMat.diffuse.contents = wood.0
      woodMat.normal.contents = wood.1
      woodMat.normal.intensity = 0.68
      woodMat.roughness.contents = 0.64

      let pegSteelMat = SCNMaterial()
      pegSteelMat.lightingModel = .physicallyBased
      pegSteelMat.diffuse.contents = NSColor(srgbRed: 0.85, green: 0.87, blue: 0.90, alpha: 1)
      pegSteelMat.metalness.contents = 0.94
      pegSteelMat.roughness.contents = 0.18
      pegSteelMat.clearCoat.contents = 0.40
      pegSteelMat.clearCoatRoughness.contents = 0.12

      // Back wooden jaw (behind the photo top edge)
      let backJaw = SCNBox(width: 0.80, height: 2.46, length: 0.20, chamferRadius: 0.048)
      backJaw.materials = [woodMat]
      let backNode = SCNNode(geometry: backJaw)
      backNode.position = SCNVector3(0, 0, 0.10)
      backNode.castsShadow = true
      holder.addChildNode(backNode)

      // Front wooden jaw sculpted into upper finger-grip, recessed spring waist, and lower tip
      let upperJaw = SCNBox(width: 0.84, height: 1.04, length: 0.24, chamferRadius: 0.055)
      upperJaw.materials = [woodMat]
      let upperNode = SCNNode(geometry: upperJaw)
      upperNode.position = SCNVector3(0, 0.74, 0.36)
      upperNode.eulerAngles.x = -0.035
      upperNode.castsShadow = true
      holder.addChildNode(upperNode)

      let waistJaw = SCNBox(width: 0.76, height: 0.56, length: 0.20, chamferRadius: 0.035)
      waistJaw.materials = [woodMat]
      let waistNode = SCNNode(geometry: waistJaw)
      waistNode.position = SCNVector3(0, 0.0, 0.32)
      waistNode.castsShadow = true
      holder.addChildNode(waistNode)

      let lowerJaw = SCNBox(width: 0.78, height: 1.06, length: 0.23, chamferRadius: 0.052)
      lowerJaw.materials = [woodMat]
      let lowerNode = SCNNode(geometry: lowerJaw)
      lowerNode.position = SCNVector3(0, -0.74, 0.34)
      lowerNode.eulerAngles.x = 0.03
      lowerNode.castsShadow = true
      holder.addChildNode(lowerNode)

      // Fulcrum pin bar nestled between front and back jaws
      let axle = SCNNode(geometry: SCNCylinder(radius: 0.072, height: 0.94))
      axle.geometry?.materials = [pegSteelMat]
      axle.eulerAngles.z = .pi * 0.5
      axle.position = SCNVector3(0, 0, 0.22)
      holder.addChildNode(axle)

      // 4 gleaming stainless torsion-spring straps wrapping cleanly OUTSIDE the front waist (z = 0.47)
      for idx in [-1.5 as Float, -0.5, 0.5, 1.5] {
        let cy = idx * 0.108
        let strapPts: [SCNVector3] = [
          SCNVector3(-0.46, cy - 0.025, 0.14),
          SCNVector3(-0.47, cy - 0.020, 0.34),
          SCNVector3(-0.44, cy - 0.015, 0.46),
          SCNVector3(-0.20, cy - 0.006, 0.48),
          SCNVector3(0.00, cy, 0.485),
          SCNVector3(0.20, cy + 0.006, 0.48),
          SCNVector3(0.44, cy + 0.015, 0.46),
          SCNVector3(0.47, cy + 0.020, 0.34),
          SCNVector3(0.46, cy + 0.025, 0.14),
        ]
        let coil = SCNNode(geometry: buildTubeGeometry(points: strapPts, radius: 0.044, radialSegments: 16))
        coil.geometry?.materials = [pegSteelMat]
        coil.castsShadow = true
        holder.addChildNode(coil)
      }

      // Iconic right-side circular torsion coil eye + left wire anchor clip
      let sideEye = SCNNode(geometry: SCNTorus(ringRadius: 0.135, pipeRadius: 0.044))
      sideEye.geometry?.materials = [pegSteelMat]
      sideEye.eulerAngles.z = .pi * 0.5
      sideEye.position = SCNVector3(0.48, 0.0, 0.28)
      sideEye.castsShadow = true
      holder.addChildNode(sideEye)

      let leftHookPts: [SCNVector3] = [
        SCNVector3(-0.47, -0.17, 0.16),
        SCNVector3(-0.50, -0.12, 0.30),
        SCNVector3(-0.50, 0.12, 0.30),
        SCNVector3(-0.47, 0.17, 0.16),
      ]
      let leftHook = SCNNode(geometry: buildTubeGeometry(points: leftHookPts, radius: 0.044, radialSegments: 14))
      leftHook.geometry?.materials = [pegSteelMat]
      leftHook.castsShadow = true
      holder.addChildNode(leftHook)

      let liftRoll: Float = [0.0, 0.06, -0.06, 0.03][variant % 4]
      holder.eulerAngles = SCNVector3(0.05, liftRoll, 0)

    default: // clip
      scene.lightingEnvironment.contents = getFastenerStudioHDRI()
      scene.lightingEnvironment.intensity = 1.32
      camFOV = 22
      camPos = SCNVector3(0.75, -1.75, 8.2)
      camTarget = SCNVector3(0, 0.04, 0.24)
      keyZ = 4.4
      keyIntensity = 960
      fillIntensity = 340
      shadowRadius = 2.8
      shadowOpacity = 0.52
      let rawPts: [(Float, Float, Float)] = [
        (-0.46, 0.38, 0.08), (-0.46, -0.58, 0.08), (-0.34, -0.88, 0.11), (-0.02, -0.96, 0.15),
        (0.30, -0.88, 0.20), (0.44, -0.58, 0.26), (0.44, 0.66, 0.38), (0.34, 0.94, 0.44),
        (0.08, 1.02, 0.44), (-0.16, 0.94, 0.38), (-0.24, 0.68, 0.28), (-0.24, -0.34, 0.16),
        (-0.16, -0.56, 0.14), (0.02, -0.60, 0.12), (0.18, -0.54, 0.16), (0.22, -0.32, 0.23),
        (0.22, 0.46, 0.34),
      ]
      var smooth: [SCNVector3] = []
      func interp(
        _ a: (Float, Float, Float), _ b: (Float, Float, Float),
        _ c: (Float, Float, Float), _ d: (Float, Float, Float), _ t: Float
      ) -> SCNVector3 {
        let t2 = t * t, t3 = t2 * t
        func cat(_ p0: Float, _ p1: Float, _ p2: Float, _ p3: Float) -> Float {
          0.5 * ((2 * p1) + (-p0 + p2) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t2 + (-p0 + 3 * p1 - 3 * p2 + p3) * t3)
        }
        return SCNVector3(cat(a.0, b.0, c.0, d.0), cat(a.1, b.1, c.1, d.1), cat(a.2, b.2, c.2, d.2))
      }
      for i in 0..<(rawPts.count - 1) {
        let p0 = rawPts[max(0, i - 1)], p1 = rawPts[i]
        let p2 = rawPts[i + 1], p3 = rawPts[min(rawPts.count - 1, i + 2)]
        for s in 0..<8 { smooth.append(interp(p0, p1, p2, p3, Float(s) / 8.0)) }
      }
      if let last = rawPts.last { smooth.append(SCNVector3(last.0, last.1, last.2)) }
      let wireNode = SCNNode(geometry: buildTubeGeometry(points: smooth, radius: 0.088, radialSegments: 24))
      wireNode.geometry?.materials = [wireBrassMat]
      wireNode.castsShadow = true
      holder.addChildNode(wireNode)
      let liftRoll: Float = [0.0, 0.07, -0.06, -0.04][variant % 4]
      holder.eulerAngles = SCNVector3(0.06, liftRoll, 0)
    }

    let sp = SCNPlane(width: 8.0, height: 8.0)
    let spMat = SCNMaterial()
    spMat.lightingModel = .shadowOnly
    spMat.diffuse.contents = NSColor.white
    sp.materials = [spMat]
    let spNode = SCNNode(geometry: sp)
    spNode.position = SCNVector3(0, 0, -0.01)
    spNode.castsShadow = false
    spNode.opacity = shadowOpacity
    scene.rootNode.addChildNode(spNode)

    let rad = Float((lightAngleDeg + 180.0) * .pi / 180.0)
    let keyNode = SCNNode()
    let keyLight = SCNLight()
    keyLight.type = .directional
    keyLight.intensity = keyIntensity
    keyLight.castsShadow = true
    keyLight.shadowMode = .forward
    keyLight.shadowRadius = shadowRadius
    keyLight.shadowSampleCount = 16
    keyLight.shadowMapSize = CGSize(width: 1024, height: 1024)
    keyLight.orthographicScale = 3.2
    keyLight.shadowBias = 0.04
    keyLight.zNear = 0.5
    keyLight.zFar = 20.0
    keyLight.shadowColor = NSColor(srgbRed: 0.10, green: 0.07, blue: 0.04, alpha: 0.88)
    keyNode.light = keyLight
    keyNode.position = SCNVector3(cos(rad) * 3.8, -sin(rad) * 3.8, keyZ)
    keyNode.look(at: SCNVector3(0, 0, 0))
    scene.rootNode.addChildNode(keyNode)

    let fillNode = SCNNode()
    let fillLight = SCNLight()
    fillLight.type = .directional
    fillLight.intensity = fillIntensity
    fillLight.temperature = 7200
    fillNode.light = fillLight
    fillNode.position = SCNVector3(-cos(rad) * 3.6, sin(rad) * 3.6, 3.2)
    fillNode.look(at: SCNVector3(0, 0, 0))
    scene.rootNode.addChildNode(fillNode)

    let camNode = SCNNode()
    camNode.name = "mainCam"
    let cam = SCNCamera()
    cam.fieldOfView = camFOV
    camNode.camera = cam
    camNode.position = camPos
    camNode.look(at: camTarget)
    scene.rootNode.addChildNode(camNode)

    return scene
  }
}

extension MetalStudio {
  /// Returns a cached GPU texture for a 3D SceneKit PBR hardware fastener sprite.
  func pbrFastenerTexture(
    pin: Pin, lightAngle: Double, tintHex: Int, projectedPx: Double, variant: Int
  ) throws -> MTLTexture? {
    guard PBRFastenerStudio.supports3D(pin) else { return nil }
    let size = projectedPx <= 220 ? 256 : projectedPx <= 360 ? 384 : 512
    let qAngle = (Int((lightAngle / 15.0).rounded()) * 15 % 360 + 360) % 360
    let colorKey = pin == .map ? tintHex : 0
    let normVar = ((variant % 4) + 4) % 4
    let key = "pbr3d-v2/\(pin.index)/\(qAngle)/\(colorKey)/\(size)/\(normVar)" as NSString
    if let hit = printCache.shared.object(forKey: key) { return hit.item }
    guard
      let cg = PBRFastenerStudio.renderFastener(
        pin: pin, lightAngle: Double(qAngle), tintHex: tintHex, size: size, variant: normVar)
    else { return nil }
    let tex = try uploadSRGBCGImage(cg)
    printCache.shared.setObject(Texture(tex), forKey: key, cost: tex.allocatedSize)
    return tex
  }
}

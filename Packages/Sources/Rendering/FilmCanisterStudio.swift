import AppKit
import Core
import CoreGraphics
import CoreText
import Foundation
import Media
import Metal
import SceneKit
import Synchronization

/// 1:1 port of Demo `PBRStudioRenderer.swift`'s ISO 1007 35mm Film Canister 3D SceneKit + Metal PBR studio
/// covering all 10 real-world stocks:
/// 0: kodakGold200, 1: kodakPortra400, 2: kodakUltramax400, 3: kodakTrix400, 4: kodakEktar100,
/// 5: fujiSuperia400, 6: fujiC200, 7: fujiVelvia50, 8: ilfordHp5, 9: cinestill800t.
/// Thread-safety: all shared caches are protected by `lock`.
package enum FilmCanisterStudio {
  package static let canisterAspect: CGFloat = 1280.0 / 1920.0
  package static let seamULeft: CGFloat = 0.145
  package static let seamURight: CGFloat = 0.855
  package static let stripTopV: CGFloat = 0.215
  package static let stripBotV: CGFloat = 0.785

  package struct StockSpec: Sendable {
    package let index: Int
    package let id: String
    package let brand: String
    package let name: String
    package let iso: Int
    package let desc: String
    package let edgeLabel: String
    package let edgeInk: Int
    package let swatches: (Int, Int, Int)
  }

  package static let specs: [StockSpec] = [
    StockSpec(index: 0, id: "kodakGold200", brand: "Kodak", name: "GOLD 200", iso: 200, desc: "经典暖金日系人像 · 黄金日光", edgeLabel: "KODAK 200-8  GOLD", edgeInk: 0xf0be54, swatches: (0xf4b41a, 0xc9241b, 0x161412)),
    StockSpec(index: 1, id: "kodakPortra400", brand: "Kodak", name: "PORTRA 400", iso: 400, desc: "专业人像香槟金 · 柔润肤色", edgeLabel: "KODAK 400  PORTRA", edgeInk: 0xe6b86a, swatches: (0xdfc592, 0xc92a1e, 0x2b2018)),
    StockSpec(index: 2, id: "kodakUltramax400", brand: "Kodak", name: "ULTRAMAX 400", iso: 400, desc: "明黄皇家蓝撞色 · 复古街拍", edgeLabel: "KODAK 400 GC", edgeInk: 0xf4c44e, swatches: (0xf7ba14, 0x1448a0, 0xce241b)),
    StockSpec(index: 3, id: "kodakTrix400", brand: "Kodak", name: "TRI-X 400", iso: 400, desc: "纪实黑白大师 · 哑黑黄条", edgeLabel: "KODAK 400TX  5063", edgeInk: 0xe6e4dc, swatches: (0x191a1c, 0xf4b81a, 0xc8ccd2)),
    StockSpec(index: 4, id: "kodakEktar100", brand: "Kodak", name: "EKTAR 100", iso: 100, desc: "极细颗粒风光负片 · 铂银赤红", edgeLabel: "KODAK EKTAR 100", edgeInk: 0xf08c68, swatches: (0xcfd4da, 0xc9231b, 0x171616)),
    StockSpec(index: 5, id: "fujiSuperia400", brand: "FUJIFILM", name: "SUPERIA 400", iso: 400, desc: "经典富士翡翠绿 · 日系青绿", edgeLabel: "FUJI SUPERIA 400", edgeInk: 0x9ce0b4, swatches: (0x0f7e4b, 0x2aba6e, 0xdf2826)),
    StockSpec(index: 6, id: "fujiC200", brand: "FUJICOLOR", name: "C200", iso: 200, desc: "清爽清新双色绿白 · 日常随拍", edgeLabel: "FUJI C200  CA", edgeInk: 0xa6e6bc, swatches: (0x198d56, 0xf6f5f0, 0xdf2826)),
    StockSpec(index: 7, id: "fujiVelvia50", brand: "FUJICHROME", name: "Velvia 50", iso: 50, desc: "专业反转正片 · 鎏金黑绸", edgeLabel: "FUJI RVP 50  VELVIA", edgeInk: 0xe5c172, swatches: (0x141518, 0xd4a84e, 0xc82e58)),
    StockSpec(index: 8, id: "ilfordHp5", brand: "ILFORD", name: "HP5 PLUS 400", iso: 400, desc: "英伦黑白经典 · 象牙白赤红", edgeLabel: "ILFORD HP5 PLUS", edgeInk: 0xe4e2da, swatches: (0xf4f3ee, 0x151618, 0xc82027)),
    StockSpec(index: 9, id: "cinestill800t", brand: "CineStill", name: "800T", iso: 800, desc: "电影灯光卷 · 霓虹绯红夜景", edgeLabel: "CINESTILL 800T", edgeInk: 0xf3a23b, swatches: (0xc22723, 0x161b26, 0xf3a23b)),
  ]

  package static func spec(_ index: Int) -> StockSpec {
    specs[max(0, min(specs.count - 1, index))]
  }

  private static let lock = NSLock()
  private static let renderLock = NSLock()
  nonisolated(unsafe) private static var deviceCache: MTLDevice?
  nonisolated(unsafe) private static var hdriCache: CGImage?
  nonisolated(unsafe) private static var capNormalCache: CGImage?
  nonisolated(unsafe) private static var velvetNormalCache: CGImage?
  private struct SpriteStore {
    var images: [String: (image: CGImage, cost: Int)] = [:]
    var order: [String] = []
    var totalCost = 0
    mutating func get(_ key: String) -> CGImage? {
      guard let entry = images[key] else { return nil }
      if let idx = order.firstIndex(of: key) {
        order.remove(at: idx)
        order.append(key)
      }
      return entry.image
    }
    mutating func set(_ key: String, _ image: CGImage, cost: Int, limit: Int) {
      if let old = images.removeValue(forKey: key) {
        totalCost -= old.cost
        if let idx = order.firstIndex(of: key) { order.remove(at: idx) }
      }
      images[key] = (image, cost)
      order.append(key)
      totalCost += cost
      while totalCost > limit, order.count > 1 {
        let victim = order.removeFirst()
        if let removed = images.removeValue(forKey: victim) { totalCost -= removed.cost }
      }
    }
    mutating func removeAll() {
      images.removeAll()
      order.removeAll()
      totalCost = 0
    }
  }
  private static let spriteCache = Mutex(SpriteStore())
  private static let budgetObserver: Void = {
    _ = NotificationCenter.default.addObserver(
      forName: ResourceBudget.changed, object: nil, queue: nil
    ) { _ in
      if ResourceBudget.constrained { FilmCanisterStudio.spriteCache.withLock { $0.removeAll() } }
    }
  }()

  private static func getDevice() -> MTLDevice? {
    _ = budgetObserver
    lock.lock()
    defer { lock.unlock() }
    if deviceCache == nil { deviceCache = MTLCreateSystemDefaultDevice() }
    return deviceCache
  }

  package static func cachedCanisterImage(roll: Int, lipRight: Bool, width: Int) -> CGImage? {
    let s = spec(roll)
    let w = max(160, min(1024, width))
    let h = Int((CGFloat(w) / canisterAspect).rounded())
    let lipSide = lipRight ? "right" : "left"
    let key = "can3d|\(s.id)|\(lipSide)|\(w)x\(h)"
    if let hit = spriteCache.withLock({ $0.get(key) }) { return hit }

    guard let device = getDevice() else { return nil }
    // Serialize offscreen SceneKit snapshots across draw & PlateRefinement threads.
    return renderLock.withLock {
      if let hit = spriteCache.withLock({ $0.get(key) }) { return hit }
      let scene = buildFilmCanisterScene(stock: s.id, lipSide: lipSide)
      guard let rendered = snapshotTransparent(scene: scene, device: device, width: w, height: h)
      else { return nil }
      spriteCache.withLock { $0.set(key, rendered, cost: w * h * 4, limit: 64 * 1024 * 1024) }
      return rendered
    }
  }

  private static func snapshotTransparent(
    scene: SCNScene, device: MTLDevice, width: Int, height: Int
  ) -> CGImage? {
    let renderer = SCNRenderer(device: device, options: nil)
    renderer.scene = scene
    if let cam = scene.rootNode.childNode(withName: "mainCam", recursively: true) {
      renderer.pointOfView = cam
    }
    SCNTransaction.flush()
    let nsImg = renderer.snapshot(
      atTime: 0, with: CGSize(width: width, height: height), antialiasingMode: .multisampling4X)
    var rect = NSRect(origin: .zero, size: nsImg.size)
    guard let rawCG = nsImg.cgImage(forProposedRect: &rect, context: nil, hints: nil) else {
      return nil
    }
    let cs = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
    let bpr = width * 4
    guard
      let ctx = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: bpr, space: cs,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { return rawCG }
    ctx.clear(CGRect(x: 0, y: 0, width: width, height: height))
    ctx.draw(rawCG, in: CGRect(x: 0, y: 0, width: width, height: height))
    if let data = ctx.data {
      let p = data.bindMemory(to: UInt8.self, capacity: bpr * height)
      for i in stride(from: 0, to: bpr * height, by: 4) where p[i + 3] <= 4 {
        p[i] = 0; p[i + 1] = 0; p[i + 2] = 0; p[i + 3] = 0
      }
    }
    return ctx.makeImage()
  }

  private static func getStudioHDRI() -> CGImage {
    lock.lock()
    if let hit = hdriCache { lock.unlock(); return hit }
    lock.unlock()
    let w = 256, h = 128
    var floats = [Float](repeating: 0, count: w * h * 4)
    func addSoftbox(_ u0: Float, _ v0: Float, _ rx: Float, _ ry: Float, _ power: Float, _ r: Float, _ g: Float, _ b: Float, _ falloff: Float = 2.2) {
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
          let k = pow(d, 1.6) * power
          let idx = (y * w + x) * 4
          floats[idx] += k * r; floats[idx + 1] += k * g; floats[idx + 2] += k * b
        }
      }
    }
    for y in 0..<h {
      let v = Float(y) / Float(h)
      let horizon = exp(-pow((v - 0.50) * 3.8, 2.0)) * 0.14
      let sky = max(0, 0.5 - v) * 0.18
      let table = max(0, v - 0.55) * 0.44
      for x in 0..<w {
        let idx = (y * w + x) * 4
        floats[idx] = 0.045 + horizon * 1.02 + sky * 0.96 + table * 1.05
        floats[idx + 1] = 0.046 + horizon * 1.00 + sky * 0.99 + table * 1.00
        floats[idx + 2] = 0.052 + horizon * 0.97 + sky * 1.06 + table * 0.92
        floats[idx + 3] = 1.0
      }
    }
    addSoftbox(0.40, 0.42, 0.042, 0.38, 3.2, 1.0, 0.98, 0.94, 2.8)
    addSoftbox(0.32, 0.24, 0.16, 0.20, 1.9, 1.0, 0.95, 0.87, 2.2)
    addSoftbox(0.67, 0.45, 0.036, 0.36, 1.9, 0.86, 0.92, 1.0, 2.6)
    addSoftbox(0.50, 0.08, 0.48, 0.14, 1.2, 0.99, 0.98, 0.95, 2.0)

    let cs = CGColorSpace(name: CGColorSpace.extendedLinearSRGB) ?? CGColorSpaceCreateDeviceRGB()
    let info = CGBitmapInfo(rawValue: CGBitmapInfo.floatComponents.rawValue | CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.last.rawValue)
    let data = floats.withUnsafeBufferPointer { Data(buffer: $0) }
    let img = CGImage(
      width: w, height: h, bitsPerComponent: 32, bitsPerPixel: 128, bytesPerRow: w * 16,
      space: cs, bitmapInfo: info, provider: CGDataProvider(data: data as CFData)!,
      decode: nil, shouldInterpolate: true, intent: .defaultIntent)!
    lock.lock(); hdriCache = img; lock.unlock()
    return img
  }

  private static func getCapNormalMap() -> CGImage {
    lock.lock()
    if let hit = capNormalCache { lock.unlock(); return hit }
    lock.unlock()
    let size = 256
    let cs = CGColorSpaceCreateDeviceRGB()
    let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: size * 4, space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let p = ctx.data!.bindMemory(to: UInt8.self, capacity: size * size * 4)
    let half = Float(size) * 0.5
    for y in 0..<size {
      for x in 0..<size {
        let dx = (Float(x) + 0.5 - half) / half, dy = (Float(y) + 0.5 - half) / half
        let r = max(0.001, hypot(dx, dy))
        let ripple = sin(r * 220.0) * 0.045 + sin(r * 95.0) * 0.025
        let nx = (dx / r) * ripple, ny = (dy / r) * ripple
        let nz = sqrt(max(0.01, 1.0 - nx * nx - ny * ny))
        let i = (y * size + x) * 4
        p[i] = UInt8(max(0, min(255, (nx * 0.5 + 0.5) * 255)))
        p[i + 1] = UInt8(max(0, min(255, (ny * 0.5 + 0.5) * 255)))
        p[i + 2] = UInt8(max(0, min(255, (nz * 0.5 + 0.5) * 255)))
        p[i + 3] = 255
      }
    }
    let img = ctx.makeImage()!
    lock.lock(); capNormalCache = img; lock.unlock()
    return img
  }

  private static func getVelvetNormalMap() -> CGImage {
    lock.lock()
    if let hit = velvetNormalCache { lock.unlock(); return hit }
    lock.unlock()
    let size = 128
    var rng = DemoRNG(0xbeef_2026)
    let cs = CGColorSpaceCreateDeviceRGB()
    let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: size * 4, space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let p = ctx.data!.bindMemory(to: UInt8.self, capacity: size * size * 4)
    for i in 0..<(size * size) {
      let nx = Float(rng.next() * 0.76 - 0.38), ny = Float(rng.next() * 0.76 - 0.38)
      let nz = sqrt(max(0.1, 1.0 - nx * nx - ny * ny))
      let k = i * 4
      p[k] = UInt8(max(0, min(255, (nx * 0.5 + 0.5) * 255)))
      p[k + 1] = UInt8(max(0, min(255, (ny * 0.5 + 0.5) * 255)))
      p[k + 2] = UInt8(max(0, min(255, (nz * 0.5 + 0.5) * 255)))
      p[k + 3] = 255
    }
    let img = ctx.makeImage()!
    lock.lock(); velvetNormalCache = img; lock.unlock()
    return img
  }

  private static func buildLathe(profile: [(r: Float, y: Float)], segments: Int = 96) -> SCNGeometry {
    var pos: [SCNVector3] = [], nor: [SCNVector3] = [], uvs: [CGPoint] = [], idx: [UInt32] = []
    let count = profile.count
    var pn: [(Float, Float)] = []
    for i in 0..<count {
      let prev = profile[max(0, i - 1)], next = profile[min(count - 1, i + 1)]
      var nr = next.y - prev.y, ny = -(next.r - prev.r)
      let l = hypot(nr, ny)
      if l > 1e-6 { nr /= l; ny /= l } else { nr = 0; ny = 1 }
      pn.append((nr, ny))
    }
    let maxR = max(0.001, profile.map(\.r).max() ?? 1.0)
    for s in 0...segments {
      let th = Float(s) / Float(segments) * .pi * 2
      let ct = cos(th), st = sin(th)
      for i in 0..<count {
        let p = profile[i], n = pn[i]
        pos.append(SCNVector3(p.r * ct, p.y, p.r * st))
        nor.append(SCNVector3(n.0 * ct, n.1, n.0 * st))
        uvs.append(CGPoint(x: CGFloat(0.5 + (p.r / maxR) * 0.49 * ct), y: CGFloat(0.5 + (p.r / maxR) * 0.49 * st)))
      }
    }
    for s in 0..<segments {
      for i in 0..<(count - 1) {
        let a = UInt32(s * count + i), b = UInt32((s + 1) * count + i)
        let c = UInt32((s + 1) * count + i + 1), d = UInt32(s * count + i + 1)
        idx.append(contentsOf: [a, d, c, a, c, b])
      }
    }
    return SCNGeometry(
      sources: [SCNGeometrySource(vertices: pos), SCNGeometrySource(normals: nor), SCNGeometrySource(textureCoordinates: uvs)],
      elements: [SCNGeometryElement(indices: idx, primitiveType: .triangles)])
  }

  private struct Visual {
    let iso: Int, baseHex: Int, metalness: CGFloat, roughness: CGFloat
    let clearCoat: CGFloat, clearCoatRoughness: CGFloat, dxBgHex: Int
  }

  private static func visualFor(_ stock: String) -> Visual {
    switch stock {
    case "kodakPortra400": Visual(iso: 400, baseHex: 0xdfc592, metalness: 0.30, roughness: 0.36, clearCoat: 0.46, clearCoatRoughness: 0.14, dxBgHex: 0x1a1613)
    case "kodakUltramax400": Visual(iso: 400, baseHex: 0xf7ba14, metalness: 0.28, roughness: 0.20, clearCoat: 0.86, clearCoatRoughness: 0.06, dxBgHex: 0x141518)
    case "kodakTrix400": Visual(iso: 400, baseHex: 0x191a1c, metalness: 0.24, roughness: 0.34, clearCoat: 0.44, clearCoatRoughness: 0.16, dxBgHex: 0x111214)
    case "kodakEktar100": Visual(iso: 100, baseHex: 0xcfd4da, metalness: 0.80, roughness: 0.20, clearCoat: 0.74, clearCoatRoughness: 0.08, dxBgHex: 0x151618)
    case "fujiSuperia400": Visual(iso: 400, baseHex: 0x0f7e4b, metalness: 0.54, roughness: 0.20, clearCoat: 0.88, clearCoatRoughness: 0.06, dxBgHex: 0x0b1711)
    case "fujiC200": Visual(iso: 200, baseHex: 0x198d56, metalness: 0.42, roughness: 0.22, clearCoat: 0.82, clearCoatRoughness: 0.07, dxBgHex: 0x0c1812)
    case "fujiVelvia50": Visual(iso: 50, baseHex: 0x141518, metalness: 0.48, roughness: 0.22, clearCoat: 0.84, clearCoatRoughness: 0.06, dxBgHex: 0x0d0e10)
    case "ilfordHp5": Visual(iso: 400, baseHex: 0xf4f3ee, metalness: 0.10, roughness: 0.44, clearCoat: 0.28, clearCoatRoughness: 0.22, dxBgHex: 0x141517)
    case "cinestill800t": Visual(iso: 800, baseHex: 0x161b26, metalness: 0.26, roughness: 0.30, clearCoat: 0.56, clearCoatRoughness: 0.14, dxBgHex: 0x101319)
    default: Visual(iso: 200, baseHex: 0xf6b618, metalness: 0.28, roughness: 0.20, clearCoat: 0.86, clearCoatRoughness: 0.06, dxBgHex: 0x161412)
    }
  }

  private static func dxGrid(_ iso: Int) -> [[Bool]] {
    switch iso {
    case 50: [[true, true], [true, false], [true, true], [true, false], [true, false], [false, false]]
    case 100: [[true, true], [false, true], [true, true], [true, false], [true, false], [false, false]]
    case 200: [[true, true], [true, true], [false, false], [true, false], [true, false], [false, false]]
    case 800: [[true, true], [true, true], [false, true], [true, false], [true, false], [true, false]]
    default: [[true, true], [true, true], [true, false], [true, false], [true, false], [false, false]]
    }
  }

  private static func buildTextures(stock: String, lipSide: String) -> (albedo: CGImage, metal: CGImage, rough: CGImage, vis: Visual) {
    let W = 1024, H = 512
    let sc: CGFloat = 0.5
    let vis = visualFor(stock)
    let cs = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
    let aCtx = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: W * 4, space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let mCtx = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: W * 4, space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let rCtx = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: W * 4, space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    for ctx in [aCtx, mCtx, rCtx] {
      ctx.translateBy(x: 0, y: CGFloat(H))
      ctx.scaleBy(x: sc, y: -sc)
    }
    func c(_ hex: Int, _ alpha: CGFloat = 1) -> CGColor { color(hex, Double(alpha)) }
    func gray(_ v: CGFloat) -> CGColor { CGColor(colorSpace: cs, components: [v, v, v, 1])! }

    let full = CGRect(x: 0, y: 0, width: 2048, height: 1024)
    aCtx.setFillColor(c(vis.baseHex)); aCtx.fill(full)
    mCtx.setFillColor(gray(vis.metalness)); mCtx.fill(full)
    rCtx.setFillColor(gray(vis.roughness)); rCtx.fill(full)

    let lipLeft = lipSide == "left"
    let dxW: CGFloat = 166
    let dxX: CGFloat = lipLeft ? 556 : 1326
    let bandH: CGFloat = 56
    let dxH: CGFloat = 1024 - bandH * 2
    let midY: CGFloat = 512
    let labelStart: CGFloat = lipLeft ? 1408 : 640
    let labelEnd: CGFloat = lipLeft ? (dxX + dxW) : dxX
    func fx(_ t: CGFloat) -> CGFloat { labelStart + (labelEnd - labelStart) * t }
    func fRect(_ t0: CGFloat, _ span: CGFloat, _ y0: CGFloat = bandH, _ h0: CGFloat = dxH) -> CGRect {
      let xA = fx(t0), xB = fx(t0 + span)
      return CGRect(x: min(xA, xB), y: y0, width: abs(xB - xA), height: h0)
    }
    func fillBand(_ t0: CGFloat, _ span: CGFloat, _ hex: Int, _ alpha: CGFloat = 1, y0: CGFloat = bandH, h0: CGFloat = dxH, metal: CGFloat? = nil, rough: CGFloat? = nil) {
      let r = fRect(t0, span, y0, h0)
      aCtx.setFillColor(c(hex, alpha)); aCtx.fill(r)
      if let m = metal { mCtx.setFillColor(gray(m)); mCtx.fill(r) }
      if let ro = rough { rCtx.setFillColor(gray(ro)); rCtx.fill(r) }
    }
    func drawRotText(_ text: String, x: CGFloat, y: CGFloat, fontName: String, size: CGFloat, hex: Int, tracking: CGFloat = 0) {
      let font = CTFontCreateWithName(fontName as CFString, size, nil)
      let attr = NSAttributedString(string: text, attributes: [
        .init(kCTFontAttributeName as String): font,
        .init(kCTForegroundColorAttributeName as String): c(hex),
        .init(kCTKernAttributeName as String): tracking,
      ])
      let line = CTLineCreateWithAttributedString(attr)
      var asc: CGFloat = 0, desc: CGFloat = 0, lead: CGFloat = 0
      let w = CGFloat(CTLineGetTypographicBounds(line, &asc, &desc, &lead))
      aCtx.saveGState()
      aCtx.translateBy(x: x, y: y)
      aCtx.rotate(by: .pi * 0.5)
      aCtx.translateBy(x: -w * 0.5, y: (asc - desc) * 0.5)
      aCtx.scaleBy(x: 1, y: -1)
      aCtx.textPosition = .zero
      CTLineDraw(line, aCtx)
      aCtx.restoreGState()
    }

    aCtx.setFillColor(c(vis.dxBgHex))
    aCtx.fill(CGRect(x: 0, y: 0, width: 2048, height: bandH))
    aCtx.fill(CGRect(x: 0, y: 1024 - bandH, width: 2048, height: bandH))

    // DX 2x6 conductive pads + barcode
    let dxRect = CGRect(x: dxX, y: bandH, width: dxW, height: dxH)
    aCtx.setFillColor(c(vis.dxBgHex)); aCtx.fill(dxRect)
    mCtx.setFillColor(gray(0.05)); mCtx.fill(dxRect)
    rCtx.setFillColor(gray(0.54)); rCtx.fill(dxRect)
    let grid = dxGrid(vis.iso)
    let cellW = (dxW - 45) * 0.5, cellH: CGFloat = 60, startY = bandH + 26
    for row in 0..<6 {
      for col in 0..<2 {
        let r = CGRect(x: dxX + 16 + CGFloat(col) * (cellW + 13), y: startY + CGFloat(row) * 72, width: cellW, height: cellH)
        if grid[row][col] {
          aCtx.saveGState(); aCtx.clip(to: r)
          if let pg = CGGradient(colorsSpace: cs, colors: [c(0xeff1f5), c(0xbac0ca), c(0xf2f3f6), c(0xa6adb7)] as CFArray, locations: [0, 0.42, 0.72, 1]) {
            aCtx.drawLinearGradient(pg, start: r.origin, end: CGPoint(x: r.maxX, y: r.maxY), options: [])
          }
          aCtx.restoreGState()
          mCtx.setFillColor(gray(0.98)); mCtx.fill(r)
          rCtx.setFillColor(gray(0.16)); rCtx.fill(r)
        } else {
          aCtx.setFillColor(c(0x191817)); aCtx.fill(r)
        }
      }
    }
    let barY0 = startY + 6 * 72 + 18
    for k in 0..<16 where k < 2 || k > 13 || ((k * 7 + vis.iso) % 3 != 0) {
      aCtx.setFillColor(c(0xf0eee7))
      aCtx.fill(CGRect(x: dxX + 24, y: barY0 + CGFloat(k) * 8.2, width: 66, height: (k < 2 || k > 13 || k % 4 == 0) ? 4.8 : 2.6))
    }
    let dxBoxY = bandH + 652
    aCtx.setStrokeColor(c(0xece8df, 0.85)); aCtx.setLineWidth(2.4)
    aCtx.stroke(CGRect(x: dxX + dxW * 0.5 - 22, y: dxBoxY, width: 44, height: 46))
    drawRotText("DX", x: dxX + dxW * 0.5, y: dxBoxY + 23, fontName: "HelveticaNeue-Bold", size: 22, hex: 0xf0ece4, tracking: 1.2)
    drawRotText(stock == "cinestill800t" ? "800T · 36" : "\(vis.iso)  36 EXP", x: dxX + dxW * 0.5, y: bandH + dxH - 94, fontName: "Menlo-Bold", size: 23, hex: 0xf2eee4, tracking: 0.8)

    switch stock {
    case "kodakGold200":
      fillBand(-0.26, 0.33, 0x161412, metal: 0.14, rough: 0.34)
      fillBand(0.07, 0.032, 0xc9241b, metal: 0.18, rough: 0.24)
      fillBand(0.125, 0.205, 0xc9241b, y0: bandH + 62, h0: dxH - 124, metal: 0.16, rough: 0.22)
      fillBand(0.46, 0.22, 0xdc820e, 0.20)
      fillBand(0.955, 0.045, 0xc9241b, metal: 0.18, rough: 0.24)
      drawRotText("Kodak", x: fx(0.228), y: midY, fontName: "HelveticaNeue-Bold", size: 112, hex: 0xf8cb3c, tracking: 2)
      drawRotText("GOLD", x: fx(0.43), y: midY, fontName: "HelveticaNeue-Bold", size: 70, hex: 0xc9241b, tracking: 9)
      drawRotText("200", x: fx(0.64), y: midY, fontName: "HelveticaNeue-Bold", size: 164, hex: 0x151311, tracking: -3)
      drawRotText("GB 135-36  ·  COLOR PRINT FILM", x: fx(0.83), y: midY, fontName: "HelveticaNeue-Medium", size: 26, hex: 0x1b1713, tracking: 1.4)
      drawRotText("PROCESS C-41   ·   36 EXP", x: fx(0.898), y: midY, fontName: "Menlo-Bold", size: 20, hex: 0xb82018, tracking: 1.8)
    case "kodakPortra400":
      fillBand(-0.26, 0.43, 0x2b2018, metal: 0.16, rough: 0.36)
      fillBand(0.17, 0.025, 0xb87b3a, metal: 0.65, rough: 0.24)
      fillBand(0.24, 0.16, 0xc92a1e, y0: bandH + 66, h0: dxH * 0.27, metal: 0.15, rough: 0.26)
      fillBand(0.79, 0.015, 0x5b3f25, 0.72, y0: bandH + 74, h0: dxH - 148)
      fillBand(0.955, 0.045, 0x4b331d, metal: 0.18, rough: 0.34)
      drawRotText("KODAK PROFESSIONAL", x: fx(0.082), y: midY, fontName: "HelveticaNeue-Bold", size: 30, hex: 0xf2d27c, tracking: 4)
      drawRotText("Kodak", x: fx(0.32), y: bandH + 66 + dxH * 0.135, fontName: "HelveticaNeue-Bold", size: 54, hex: 0xf8d86c, tracking: 1)
      drawRotText("PORTRA", x: fx(0.49), y: bandH + dxH * 0.59, fontName: "HelveticaNeue-CondensedBold", size: 104, hex: 0x291d13, tracking: 7)
      drawRotText("400", x: fx(0.68), y: bandH + dxH * 0.59, fontName: "HelveticaNeue-Bold", size: 114, hex: 0xc92a1e, tracking: 1)
      drawRotText("COLOR NEGATIVE FILM  ·  135-36", x: fx(0.848), y: midY, fontName: "HelveticaNeue-Medium", size: 22, hex: 0x3b2a1a, tracking: 2.4)
      drawRotText("PROCESS C-41   ·   ISO 400/27°", x: fx(0.908), y: midY, fontName: "Menlo-Bold", size: 19, hex: 0x5c4026, tracking: 1.6)
    case "kodakUltramax400":
      fillBand(-0.28, 0.34, 0x1448a0, metal: 0.28, rough: 0.20)
      fillBand(0.06, 0.028, 0xce241b, metal: 0.20, rough: 0.22)
      fillBand(0.685, 0.035, 0xce241b, metal: 0.20, rough: 0.22)
      fillBand(0.72, 0.28, 0x1448a0, metal: 0.30, rough: 0.20)
      drawRotText("Kodak", x: fx(0.215), y: midY, fontName: "HelveticaNeue-Bold", size: 120, hex: 0x12100e, tracking: 2)
      drawRotText("400", x: fx(0.455), y: midY, fontName: "HelveticaNeue-Bold", size: 198, hex: 0x12100e, tracking: -4)
      drawRotText("GC 135-36  ·  35mm COLOR PRINT", x: fx(0.62), y: midY, fontName: "HelveticaNeue-Medium", size: 23, hex: 0x1a1713, tracking: 1.2)
      drawRotText("ULTRAMAX", x: fx(0.86), y: midY, fontName: "HelveticaNeue-Bold", size: 58, hex: 0xffffff, tracking: 7)
    case "kodakTrix400":
      fillBand(-0.26, 0.47, 0xf4b81a, metal: 0.22, rough: 0.24)
      fillBand(0.21, 0.025, 0xc9241b, metal: 0.18, rough: 0.24)
      fillBand(0.78, 0.014, 0xe8e7e2, 0.38, y0: bandH + 72, h0: dxH - 144)
      fillBand(0.945, 0.055, 0xc8ccd2, metal: 0.90, rough: 0.22)
      drawRotText("KODAK PROFESSIONAL", x: fx(0.105), y: midY, fontName: "HelveticaNeue-Bold", size: 32, hex: 0x141311, tracking: 3.5)
      drawRotText("400TX", x: fx(0.42), y: midY, fontName: "HelveticaNeue-Bold", size: 148, hex: 0xf6f5f0, tracking: 2)
      drawRotText("TRI-X 400", x: fx(0.65), y: midY, fontName: "HelveticaNeue-Bold", size: 78, hex: 0xf4b81a, tracking: 5)
      drawRotText("BLACK & WHITE FILM  ·  5063", x: fx(0.848), y: midY, fontName: "HelveticaNeue-Medium", size: 22, hex: 0xe2e1dc, tracking: 2.2)
      drawRotText("135-36   ·   ISO 400/27°", x: fx(0.902), y: midY, fontName: "Menlo-Bold", size: 19, hex: 0xb8b9bc, tracking: 1.6)
    case "kodakEktar100":
      fillBand(-0.26, 0.45, 0x171616, metal: 0.18, rough: 0.34)
      fillBand(0.19, 0.032, 0xf4b81a, metal: 0.35, rough: 0.22)
      fillBand(0.24, 0.026, 0xc9231b, y0: bandH + 64, h0: dxH - 128, metal: 0.22, rough: 0.22)
      fillBand(0.95, 0.05, 0xc9231b, metal: 0.22, rough: 0.22)
      drawRotText("KODAK PROFESSIONAL", x: fx(0.095), y: midY, fontName: "HelveticaNeue-Bold", size: 31, hex: 0xf4b81a, tracking: 3.5)
      drawRotText("EKTAR", x: fx(0.43), y: midY, fontName: "HelveticaNeue-Bold", size: 126, hex: 0xc9231b, tracking: 5)
      drawRotText("100", x: fx(0.66), y: midY, fontName: "HelveticaNeue-Bold", size: 150, hex: 0x151517, tracking: -2)
      drawRotText("WORLD'S FINEST GRAIN", x: fx(0.838), y: midY, fontName: "HelveticaNeue-Bold", size: 22, hex: 0x232428, tracking: 2.8)
      drawRotText("EK 135-36  ·  PROCESS C-41", x: fx(0.898), y: midY, fontName: "Menlo-Bold", size: 19, hex: 0x3c3d42, tracking: 1.6)
    case "fujiSuperia400":
      fillBand(-0.26, 0.50, 0x084d31, metal: 0.48, rough: 0.22)
      aCtx.saveGState()
      for (t0, t1, t2, t3, hex, al) in [(0.22 as CGFloat, 0.46 as CGFloat, 0.68 as CGFloat, 0.42 as CGFloat, 0x2aba6e, 0.44 as CGFloat), (0.48, 0.55, 0.77, 0.70, 0x84e098, 0.28)] {
        aCtx.beginPath()
        aCtx.move(to: CGPoint(x: fx(t0), y: bandH)); aCtx.addLine(to: CGPoint(x: fx(t1), y: bandH))
        aCtx.addLine(to: CGPoint(x: fx(t2), y: bandH + dxH)); aCtx.addLine(to: CGPoint(x: fx(t3), y: bandH + dxH))
        aCtx.closePath(); aCtx.setFillColor(c(hex, al)); aCtx.fillPath()
      }
      aCtx.restoreGState()
      fillBand(0.24, 0.055, 0xdf2826, y0: bandH + 64, h0: dxH * 0.22, metal: 0.18, rough: 0.20)
      fillBand(0.945, 0.055, 0x07442b, metal: 0.45, rough: 0.22)
      drawRotText("FUJIFILM", x: fx(0.125), y: midY, fontName: "HelveticaNeue-Bold", size: 84, hex: 0xffffff, tracking: 8)
      drawRotText("SUPERIA", x: fx(0.43), y: midY, fontName: "HelveticaNeue-Bold", size: 94, hex: 0xf7f9f5, tracking: 7)
      drawRotText("X-TRA  400", x: fx(0.64), y: midY, fontName: "HelveticaNeue-Bold", size: 88, hex: 0xe2f7dc, tracking: 4)
      drawRotText("4th COLOR LAYER  ·  CH 135-36", x: fx(0.838), y: midY, fontName: "HelveticaNeue-Medium", size: 22, hex: 0xddf2e6, tracking: 2)
      drawRotText("PROCESS CN-16 / C-41", x: fx(0.898), y: midY, fontName: "Menlo-Bold", size: 19, hex: 0xbbe6ce, tracking: 1.6)
    case "fujiC200":
      fillBand(0.36, 0.64, 0xf6f5f0, metal: 0.14, rough: 0.32)
      fillBand(0.32, 0.045, 0x6dc66a, metal: 0.30, rough: 0.22)
      fillBand(0.39, 0.055, 0xdf2826, y0: bandH + 64, h0: dxH * 0.20, metal: 0.16, rough: 0.22)
      fillBand(0.955, 0.045, 0x198d56, metal: 0.38, rough: 0.22)
      drawRotText("FUJICOLOR", x: fx(0.16), y: midY, fontName: "HelveticaNeue-Bold", size: 78, hex: 0xffffff, tracking: 7)
      drawRotText("C200", x: fx(0.585), y: midY, fontName: "HelveticaNeue-Bold", size: 164, hex: 0x0e6e42, tracking: -1)
      drawRotText("COLOR NEGATIVE  ·  CA 135-36", x: fx(0.828), y: midY, fontName: "HelveticaNeue-Medium", size: 22, hex: 0x254a37, tracking: 2)
      drawRotText("ISO 200/24°   ·   PROCESS C-41", x: fx(0.892), y: midY, fontName: "Menlo-Bold", size: 19, hex: 0x3c6650, tracking: 1.4)
    case "fujiVelvia50":
      fillBand(-0.22, 0.275, 0xd4a84e, metal: 0.90, rough: 0.18)
      let sH = dxH / 3.0
      fillBand(0.055, 0.032, 0xc82e58, y0: bandH, h0: sH, metal: 0.45, rough: 0.20)
      fillBand(0.055, 0.032, 0x168c5a, y0: bandH + sH, h0: sH, metal: 0.45, rough: 0.20)
      fillBand(0.055, 0.032, 0x1f60b0, y0: bandH + sH * 2, h0: dxH - sH * 2, metal: 0.45, rough: 0.20)
      fillBand(0.76, 0.018, 0xd4a84e, y0: bandH + 74, h0: dxH - 148, metal: 0.90, rough: 0.18)
      fillBand(0.955, 0.045, 0xd4a84e, metal: 0.90, rough: 0.18)
      drawRotText("FUJICHROME", x: fx(0.22), y: midY, fontName: "HelveticaNeue-Bold", size: 58, hex: 0xe5c172, tracking: 8)
      drawRotText("Velvia 50", x: fx(0.49), y: midY, fontName: "Georgia-BoldItalic", size: 118, hex: 0xf7f4ec, tracking: 2)
      drawRotText("RVP 50", x: fx(0.675), y: midY, fontName: "Menlo-Bold", size: 48, hex: 0xe5c172, tracking: 4)
      drawRotText("DAYLIGHT COLOR REVERSAL", x: fx(0.838), y: midY, fontName: "HelveticaNeue-Medium", size: 21, hex: 0xd5d2c8, tracking: 2.4)
      drawRotText("PROCESS E-6 / CR-56  ·  36 EXP", x: fx(0.898), y: midY, fontName: "Menlo-Bold", size: 19, hex: 0xb8b4a8, tracking: 1.4)
    case "ilfordHp5":
      fillBand(-0.26, 0.53, 0x151618, metal: 0.12, rough: 0.40)
      fillBand(0.27, 0.048, 0xc82027, metal: 0.15, rough: 0.26)
      fillBand(0.91, 0.022, 0x151618, metal: 0.12, rough: 0.40)
      fillBand(0.932, 0.068, 0xc2c7ce, metal: 0.94, rough: 0.20)
      drawRotText("ILFORD", x: fx(0.135), y: midY, fontName: "HelveticaNeue-Bold", size: 88, hex: 0xf8f8f6, tracking: 11)
      drawRotText("HP5 PLUS", x: fx(0.49), y: midY, fontName: "HelveticaNeue-Bold", size: 98, hex: 0x151618, tracking: 4)
      drawRotText("400", x: fx(0.695), y: midY, fontName: "HelveticaNeue-Bold", size: 126, hex: 0xc82027, tracking: 1)
      drawRotText("BLACK & WHITE FILM", x: fx(0.822), y: midY, fontName: "HelveticaNeue-Bold", size: 22, hex: 0x222326, tracking: 2.8)
      drawRotText("ISO 400/27°  ·  36 EXP", x: fx(0.878), y: midY, fontName: "Menlo-Bold", size: 19, hex: 0x45474d, tracking: 1.6)
    default:  // cinestill800t
      fillBand(-0.26, 0.56, 0xc22723, metal: 0.20, rough: 0.24)
      fillBand(0.30, 0.032, 0xf3a23b, metal: 0.45, rough: 0.22)
      for i in 0..<10 {
        fillBand(0.018, 0.032, 0x161b26, 0.36, y0: bandH + 46 + CGFloat(i) * ((dxH - 92) / 10.0), h0: 46)
      }
      fillBand(0.95, 0.05, 0xc22723, metal: 0.20, rough: 0.24)
      drawRotText("CineStill", x: fx(0.165), y: midY, fontName: "HelveticaNeue-Bold", size: 78, hex: 0xffffff, tracking: 3)
      drawRotText("800T", x: fx(0.525), y: midY, fontName: "HelveticaNeue-Bold", size: 172, hex: 0xf7f4ec, tracking: -2)
      drawRotText("TUNGSTEN  3200K", x: fx(0.72), y: midY, fontName: "HelveticaNeue-Bold", size: 35, hex: 0xf3a23b, tracking: 5)
      drawRotText("MOTION PICTURE EMULSION", x: fx(0.838), y: midY, fontName: "HelveticaNeue-Medium", size: 21, hex: 0xdce3ee, tracking: 2.2)
      drawRotText("CS 800T  ·  PROCESS C-41", x: fx(0.898), y: midY, fontName: "Menlo-Bold", size: 19, hex: 0xa6b3c8, tracking: 1.6)
    }

    aCtx.setFillColor(c(0x000000, 0.28))
    aCtx.fill(CGRect(x: 0, y: bandH, width: 12, height: dxH))
    aCtx.fill(CGRect(x: 2036, y: bandH, width: 12, height: dxH))

    return (aCtx.makeImage()!, mCtx.makeImage()!, rCtx.makeImage()!, vis)
  }

  private static func buildFilmCanisterScene(stock: String, lipSide: String) -> SCNScene {
    let scene = SCNScene()
    scene.background.contents = NSColor.clear
    scene.lightingEnvironment.contents = getStudioHDRI()
    scene.lightingEnvironment.intensity = 1.26

    let lipLeft = lipSide == "left"
    let lipSign: Float = lipLeft ? -1.0 : 1.0
    let canNode = SCNNode()
    canNode.position = SCNVector3(lipLeft ? 0.03 : -0.03, 0, 0)
    scene.rootNode.addChildNode(canNode)

    let tex = buildTextures(stock: stock, lipSide: lipSide)
    let barrel = SCNCylinder(radius: 1.03, height: 3.24)
    barrel.radialSegmentCount = 96
    let barrelMat = SCNMaterial()
    barrelMat.lightingModel = .physicallyBased
    barrelMat.diffuse.contents = tex.albedo
    barrelMat.metalness.contents = tex.metal
    barrelMat.roughness.contents = tex.rough
    barrelMat.clearCoat.contents = tex.vis.clearCoat
    barrelMat.clearCoatRoughness.contents = tex.vis.clearCoatRoughness
    let plainSteel = SCNMaterial()
    plainSteel.lightingModel = .physicallyBased
    plainSteel.diffuse.contents = NSColor(srgbRed: 0.08, green: 0.085, blue: 0.095, alpha: 1)
    plainSteel.metalness.contents = 0.86; plainSteel.roughness.contents = 0.22
    barrel.materials = [barrelMat, plainSteel, plainSteel]
    let barrelNode = SCNNode(geometry: barrel)
    barrelNode.castsShadow = true
    canNode.addChildNode(barrelNode)

    let capMat = SCNMaterial()
    capMat.lightingModel = .physicallyBased
    capMat.diffuse.contents = NSColor(srgbRed: 0.055, green: 0.058, blue: 0.065, alpha: 1)
    capMat.metalness.contents = 0.84; capMat.roughness.contents = 0.15
    capMat.clearCoat.contents = 0.96; capMat.clearCoatRoughness.contents = 0.05
    capMat.normal.contents = getCapNormalMap(); capMat.normal.intensity = 0.35

    let crimpMat = SCNMaterial()
    crimpMat.lightingModel = .physicallyBased
    crimpMat.diffuse.contents = NSColor(srgbRed: 0.22, green: 0.23, blue: 0.25, alpha: 1)
    crimpMat.metalness.contents = 0.95; crimpMat.roughness.contents = 0.20

    let rs: Float = 1.03
    let capProfile: [(r: Float, y: Float)] = [
      (0.992 * rs, 0), (1.015 * rs, 0.008), (1.028 * rs, 0.032), (1.032 * rs, 0.072),
      (1.026 * rs, 0.115), (1.035 * rs, 0.150), (1.038 * rs, 0.185), (1.032 * rs, 0.218),
      (1.012 * rs, 0.242), (0.985 * rs, 0.248), (0.955 * rs, 0.236), (0.920 * rs, 0.218),
      (0.840 * rs, 0.212), (0.680 * rs, 0.214), (0.560 * rs, 0.224), (0.505 * rs, 0.240),
      (0.470 * rs, 0.246), (0.448 * rs, 0.230),
    ]
    let topCapGeo = buildLathe(profile: capProfile, segments: 96)
    topCapGeo.materials = [capMat]
    let topCap = SCNNode(geometry: topCapGeo); topCap.position = SCNVector3(0, 1.56, 0); topCap.castsShadow = true
    canNode.addChildNode(topCap)
    let botCap = SCNNode(geometry: topCapGeo); botCap.position = SCNVector3(0, -1.56, 0); botCap.scale = SCNVector3(1, -1, 1); botCap.castsShadow = true
    canNode.addChildNode(botCap)

    let ringGeo = SCNTorus(ringRadius: CGFloat(1.012 * rs), pipeRadius: 0.015)
    ringGeo.materials = [crimpMat]
    for yPos: Float in [1.56, -1.56] {
      let rn = SCNNode(geometry: ringGeo); rn.position = SCNVector3(0, yPos, 0); canNode.addChildNode(rn)
    }

    let absMat = SCNMaterial()
    absMat.lightingModel = .physicallyBased
    absMat.diffuse.contents = NSColor(srgbRed: 0.095, green: 0.098, blue: 0.110, alpha: 1)
    absMat.metalness.contents = 0.06; absMat.roughness.contents = 0.40
    absMat.clearCoat.contents = 0.16; absMat.clearCoatRoughness.contents = 0.34
    let boreMat = SCNMaterial()
    boreMat.lightingModel = .physicallyBased
    boreMat.diffuse.contents = NSColor(srgbRed: 0.02, green: 0.02, blue: 0.025, alpha: 1)
    boreMat.roughness.contents = 0.90

    let spoolGeo = buildLathe(profile: [
      (0.465, 0), (0.450, 0.04), (0.442, 0.38), (0.432, 0.42), (0.396, 0.44),
      (0.334, 0.44), (0.318, 0.41), (0.318, 0.12), (0, 0.12),
    ], segments: 72)
    spoolGeo.materials = [absMat]
    let spool = SCNNode(geometry: spoolGeo); spool.position = SCNVector3(0, 1.72, 0); spool.castsShadow = true
    canNode.addChildNode(spool)

    let ribGeo = SCNBox(width: 0.028, height: 0.34, length: 0.044, chamferRadius: 0.007)
    ribGeo.materials = [absMat]
    for k in 0..<24 {
      let a = Float(k) / 24.0 * .pi * 2
      let rib = SCNNode(geometry: ribGeo)
      rib.position = SCNVector3(cos(a) * 0.445, 1.93, sin(a) * 0.445)
      rib.eulerAngles.y = CGFloat(-a + .pi * 0.5)
      canNode.addChildNode(rib)
    }
    let boreDisc = SCNNode(geometry: SCNCylinder(radius: 0.312, height: 0.04))
    boreDisc.geometry?.materials = [boreMat]; boreDisc.position = SCNVector3(0, 1.86, 0); canNode.addChildNode(boreDisc)
    let forkBar = SCNNode(geometry: SCNBox(width: 0.59, height: 0.16, length: 0.068, chamferRadius: 0.014))
    forkBar.geometry?.materials = [absMat]; forkBar.position = SCNVector3(0, 1.99, 0); forkBar.eulerAngles.y = 0.42; canNode.addChildNode(forkBar)
    let botSpool = SCNNode(geometry: SCNCylinder(radius: 0.34, height: 0.16))
    botSpool.geometry?.materials = [absMat]; botSpool.position = SCNVector3(0, -1.78, 0); botSpool.castsShadow = true; canNode.addChildNode(botSpool)

    // Light-trap velvet lip
    let lipLen: Float = 0.38
    let lipCenterLocalX = lipSign * 1.095
    let lipOuterEdgeX = lipSign * (1.095 + lipLen * 0.5 - 0.015)
    let shellMat = SCNMaterial()
    shellMat.lightingModel = .physicallyBased
    shellMat.diffuse.contents = NSColor(srgbRed: 0.065, green: 0.068, blue: 0.076, alpha: 1)
    shellMat.metalness.contents = 0.84; shellMat.roughness.contents = 0.18
    shellMat.clearCoat.contents = 0.92; shellMat.clearCoatRoughness.contents = 0.07
    let velvetMat = SCNMaterial()
    velvetMat.lightingModel = .physicallyBased
    velvetMat.diffuse.contents = NSColor(srgbRed: 0.022, green: 0.020, blue: 0.022, alpha: 1)
    velvetMat.roughness.contents = 0.98
    velvetMat.normal.contents = getVelvetNormalMap(); velvetMat.normal.intensity = 0.90

    let cheekGeo = SCNBox(width: CGFloat(lipLen), height: 3.10, length: 0.068, chamferRadius: 0.024)
    cheekGeo.materials = [shellMat]
    let beadGeo = SCNCylinder(radius: 0.036, height: 3.08); beadGeo.materials = [shellMat]
    for zOff: Float in [0.105, -0.105] {
      let ch = SCNNode(geometry: cheekGeo); ch.position = SCNVector3(lipCenterLocalX, 0, zOff); ch.castsShadow = true; canNode.addChildNode(ch)
      let bd = SCNNode(geometry: beadGeo); bd.position = SCNVector3(lipOuterEdgeX, 0, zOff); canNode.addChildNode(bd)
    }
    let tabGeo = SCNBox(width: CGFloat(lipLen + 0.02), height: 0.13, length: 0.28, chamferRadius: 0.032)
    tabGeo.materials = [capMat]
    for yOff: Float in [1.56, -1.56] {
      let tb = SCNNode(geometry: tabGeo); tb.position = SCNVector3(lipCenterLocalX, yOff, 0); canNode.addChildNode(tb)
    }
    let velGeo = SCNBox(width: CGFloat(lipLen - 0.02), height: 3.02, length: 0.145, chamferRadius: 0.01)
    velGeo.materials = [velvetMat]
    let velNode = SCNNode(geometry: velGeo); velNode.position = SCNVector3(lipCenterLocalX + lipSign * 0.025, 0, 0); canNode.addChildNode(velNode)

    let sp = SCNPlane(width: 10, height: 10)
    let spMat = SCNMaterial(); spMat.lightingModel = .shadowOnly; spMat.diffuse.contents = NSColor.white; sp.materials = [spMat]
    let spNode = SCNNode(geometry: sp); spNode.position = SCNVector3(0, -0.05, -1.08); spNode.castsShadow = false; spNode.opacity = 0.36
    scene.rootNode.addChildNode(spNode)

    let keyNode = SCNNode(); let key = SCNLight()
    key.type = .directional; key.intensity = 720; key.temperature = 5800
    key.castsShadow = true; key.shadowMode = .forward; key.shadowRadius = 11; key.shadowSampleCount = 16
    key.shadowMapSize = CGSize(width: 1024, height: 1024); key.orthographicScale = 4.2; key.shadowBias = 0.04
    key.zNear = 0.5; key.zFar = 20; key.shadowColor = NSColor(srgbRed: 0.08, green: 0.06, blue: 0.04, alpha: 0.85)
    keyNode.light = key; keyNode.position = SCNVector3(-3.0, 3.6, 7.2); keyNode.look(at: SCNVector3(0, 0, 0))
    scene.rootNode.addChildNode(keyNode)

    let fillNode = SCNNode(); let fill = SCNLight()
    fill.type = .directional; fill.intensity = 220; fill.temperature = 7200
    fillNode.light = fill; fillNode.position = SCNVector3(4.5, 1.5, 6.0); fillNode.look(at: SCNVector3(0, 0, 0))
    scene.rootNode.addChildNode(fillNode)

    let camNode = SCNNode(); camNode.name = "mainCam"
    let cam = SCNCamera(); cam.fieldOfView = 14; cam.zNear = 2; cam.zFar = 50
    camNode.camera = cam; camNode.position = SCNVector3(0, 3.85, 22.0); camNode.look(at: SCNVector3(0, 0.04, 0))
    scene.rootNode.addChildNode(camNode)
    return scene
  }
}

import Foundation
import SceneKit
import Metal
import AppKit
import CoreGraphics
import CoreText
import ImageIO
import UniformTypeIdentifiers

// MARK: - Hardware-Accelerated SceneKit + Metal 3D PBR Studio Renderer
// Produces photorealistic transparent RGBA studio renders for:
//  - 6 authentic real-world 35mm film canisters (ISO 1007 geometry + 2048x1024 PBR label/DX maps)
//  - 7 photo wall 3D hardware fasteners (brassPin, corkPin, woodPushPin, mapPin, fineNail, woodenPeg, clip)
// Zero external dependencies; works 100% offline inside the native macOS binary.

enum PBRStudioRenderer {
    // Shared exact anchor constants matching client/src/canvas/pbrProps.ts verbatim!
    static let canisterAspect: CGFloat = 1280.0 / 1920.0
    static let seamULeft: CGFloat = 0.145
    static let seamURight: CGFloat = 0.855
    static let stripTopV: CGFloat = 0.215
    static let stripBotV: CGFloat = 0.785

    private static let lock = NSLock()
    private static var deviceCache: MTLDevice?
    private static var hdriCache: CGImage?
    private static var fastenerHdriCache: CGImage?
    private static var capNormalCache: CGImage?
    private static var wireNormalCache: CGImage?
    private static var velvetNormalCache: CGImage?
    private static var spriteCache: [String: CGImage] = [:]

    static func normalizeStock(_ raw: String?) -> String {
        switch raw {
        case "honey", "kodakGold200": return "kodakGold200"
        case "kodakPortra400": return "kodakPortra400"
        case "kodakUltramax400": return "kodakUltramax400"
        case "fern", "fujiSuperia400": return "fujiSuperia400"
        case "carbon", "ilfordHp5": return "ilfordHp5"
        case "cinestill", "cinestill800t": return "cinestill800t"
        default: return "kodakGold200"
        }
    }

    private static func getDevice() -> MTLDevice? {
        lock.lock()
        defer { lock.unlock() }
        if deviceCache == nil {
            deviceCache = MTLCreateSystemDefaultDevice()
        }
        return deviceCache
    }

    static func renderPropToFile(request req: RenderPropRequest) throws {
        let w = max(64, min(2048, req.width))
        let h = max(64, min(2048, req.height))
        let cg: CGImage?
        if req.kind == "canister" {
            cg = cachedCanisterCGImage(
                stock: normalizeStock(req.stock),
                lipSide: req.lipSide == "right" ? "right" : "left",
                width: w,
                height: h
            )
        } else {
            cg = cachedFastenerCGImage(
                type: req.fastenerType ?? "brassPin",
                lightAngle: req.lightAngle ?? 132.0,
                colorHex: req.colorHex ?? "#E8C6C0",
                size: min(w, h),
                variant: req.variant ?? 0
            )
        }
        guard let img = cg else {
            throw NSError(domain: "YohakuPBR", code: 1, userInfo: [NSLocalizedDescriptionKey: "Failed to render 3D PBR prop"])
        }
        let url = URL(fileURLWithPath: req.outputPath)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
            throw NSError(domain: "YohakuPBR", code: 2, userInfo: [NSLocalizedDescriptionKey: "Failed to create PNG destination"])
        }
        CGImageDestinationAddImage(dest, img, nil)
        guard CGImageDestinationFinalize(dest) else {
            throw NSError(domain: "YohakuPBR", code: 3, userInfo: [NSLocalizedDescriptionKey: "Failed to finalize PNG"])
        }
    }

    static func cachedCanisterCGImage(stock: String, lipSide: String, width: Int, height: Int) -> CGImage? {
        let normStock = normalizeStock(stock)
        let normLip = lipSide == "right" ? "right" : "left"
        let key = "can|\(normStock)|\(normLip)|\(width)x\(height)"
        lock.lock()
        if let hit = spriteCache[key] {
            lock.unlock()
            return hit
        }
        lock.unlock()

        guard let device = getDevice() else { return nil }
        let scene = buildFilmCanisterScene(stock: normStock, lipSide: normLip)
        guard let rendered = snapshotTransparent(scene: scene, cameraName: "mainCam", device: device, width: width, height: height, cleanFloorThreshold: 4) else {
            return nil
        }

        lock.lock()
        spriteCache[key] = rendered
        lock.unlock()
        return rendered
    }

    static func cachedFastenerCGImage(type: String, lightAngle: Double, colorHex: String, size: Int, variant: Int = 0) -> CGImage? {
        let qAngle = (Int((lightAngle / 15.0).rounded()) * 15 % 360 + 360) % 360
        let cleanHex = colorHex.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let normVar = ((variant % 4) + 4) % 4
        let key = "fas|\(type)|\(qAngle)|\(cleanHex)|\(size)|v\(normVar)"
        lock.lock()
        if let hit = spriteCache[key] {
            lock.unlock()
            return hit
        }
        lock.unlock()

        guard let device = getDevice() else { return nil }
        let scene = buildFastenerScene(type: type, lightAngleDeg: Double(qAngle), colorHex: cleanHex, variant: normVar)
        guard let rendered = snapshotTransparent(scene: scene, cameraName: "mainCam", device: device, width: size, height: size, cleanFloorThreshold: 4) else {
            return nil
        }

        lock.lock()
        spriteCache[key] = rendered
        lock.unlock()
        return rendered
    }

    private static func snapshotTransparent(
        scene: SCNScene,
        cameraName: String,
        device: MTLDevice,
        width: Int,
        height: Int,
        cleanFloorThreshold: UInt8
    ) -> CGImage? {
        let renderer = SCNRenderer(device: device, options: nil)
        renderer.scene = scene
        if let cam = scene.rootNode.childNode(withName: cameraName, recursively: true) {
            renderer.pointOfView = cam
        }
        SCNTransaction.flush()
        let nsImg = renderer.snapshot(atTime: 0, with: CGSize(width: width, height: height), antialiasingMode: .multisampling4X)
        var rect = NSRect(origin: .zero, size: nsImg.size)
        guard let rawCG = nsImg.cgImage(forProposedRect: &rect, context: nil, hints: nil) else { return nil }

        // Copy into deterministic sRGB premultipliedLast RGBA8 buffer and clear faint shadow-catcher quantization noise on edges
        let cs = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let bytesPerRow = width * 4
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return rawCG }
        ctx.clear(CGRect(x: 0, y: 0, width: width, height: height))
        ctx.draw(rawCG, in: CGRect(x: 0, y: 0, width: width, height: height))

        if let data = ctx.data {
            let p = data.bindMemory(to: UInt8.self, capacity: bytesPerRow * height)
            for i in stride(from: 0, to: bytesPerRow * height, by: 4) {
                if p[i + 3] <= cleanFloorThreshold {
                    p[i] = 0; p[i + 1] = 0; p[i + 2] = 0; p[i + 3] = 0
                }
            }
        }
        return ctx.makeImage()
    }

    // MARK: - Studio Linear HDR Environment (512x256 float equirectangular)

    private static func getStudioHDRI() -> CGImage {
        lock.lock()
        if let hit = hdriCache {
            lock.unlock()
            return hit
        }
        lock.unlock()

        let w = 512, h = 256
        var floats = [Float](repeating: 0, count: w * h * 4)

        func addSoftbox(u0: Float, v0: Float, rx: Float, ry: Float, power: Float, r: Float, g: Float, b: Float, falloff: Float = 2.0) {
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
                    floats[idx] += k * r
                    floats[idx + 1] += k * g
                    floats[idx + 2] += k * b
                }
            }
        }

        // Rich dark studio cyclorama base so metals read with crisp contrast
        for y in 0..<h {
            let v = Float(y) / Float(h)
            let horizon = exp(-pow((v - 0.50) * 3.8, 2.0)) * 0.14
            let sky = max(0, 0.5 - v) * 0.18
            let table = max(0, v - 0.55) * 0.44
            let baseR: Float = 0.045 + horizon * 1.02 + sky * 0.96 + table * 1.05
            let baseG: Float = 0.046 + horizon * 1.00 + sky * 0.99 + table * 1.00
            let baseB: Float = 0.052 + horizon * 0.97 + sky * 1.06 + table * 0.92
            for x in 0..<w {
                let idx = (y * w + x) * 4
                floats[idx] = baseR
                floats[idx + 1] = baseG
                floats[idx + 2] = baseB
                floats[idx + 3] = 1.0
            }
        }

        // Primary vertical strip softbox (tamed to 3.2 so steel caps hold rich tonal depth without clipping)
        addSoftbox(u0: 0.40, v0: 0.42, rx: 0.042, ry: 0.38, power: 3.2, r: 1.0, g: 0.98, b: 0.94, falloff: 2.8)
        // Secondary broader warm key diffused softbox on upper-left
        addSoftbox(u0: 0.32, v0: 0.24, rx: 0.16, ry: 0.20, power: 1.9, r: 1.0, g: 0.95, b: 0.87, falloff: 2.2)
        // Cool right-edge rim strip defining cylindrical silhouette against light paper
        addSoftbox(u0: 0.67, v0: 0.45, rx: 0.036, ry: 0.36, power: 1.9, r: 0.86, g: 0.92, b: 1.0, falloff: 2.6)
        // Overhead soft diffuser illuminating top crimped cap deck and knurled spool ribs
        addSoftbox(u0: 0.50, v0: 0.08, rx: 0.48, ry: 0.14, power: 1.2, r: 0.99, g: 0.98, b: 0.95, falloff: 2.0)

        let cs = CGColorSpace(name: CGColorSpace.extendedLinearSRGB) ?? CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo(rawValue: CGBitmapInfo.floatComponents.rawValue | CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.last.rawValue)
        let data = floats.withUnsafeBufferPointer { Data(buffer: $0) }
        let provider = CGDataProvider(data: data as CFData)!
        let img = CGImage(
            width: w, height: h,
            bitsPerComponent: 32, bitsPerPixel: 128, bytesPerRow: w * 16,
            space: cs, bitmapInfo: bitmapInfo, provider: provider,
            decode: nil, shouldInterpolate: true, intent: .defaultIntent
        )!

        lock.lock()
        hdriCache = img
        lock.unlock()
        return img
    }

    // Dedicated grazed off-axis HDRI for small hardware fasteners (eliminates blown-out white glare!)
    private static func getFastenerStudioHDRI() -> CGImage {
        lock.lock()
        if let hit = fastenerHdriCache { lock.unlock(); return hit }
        lock.unlock()

        let w = 512, h = 256
        var floats = [Float](repeating: 0, count: w * h * 4)

        func addSoftbox(u0: Float, v0: Float, rx: Float, ry: Float, power: Float, r: Float, g: Float, b: Float, falloff: Float = 2.4) {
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

        // Deep charcoal cyclorama so brushed brass, gunmetal & satin porcelain show full dynamic gradients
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
                floats[idx] = baseR
                floats[idx + 1] = baseG
                floats[idx + 2] = baseB
                floats[idx + 3] = 1.0
            }
        }

        // Grazed off-axis warm key softbox (never straight overhead along camera axis)
        addSoftbox(u0: 0.28, v0: 0.34, rx: 0.14, ry: 0.22, power: 1.85, r: 1.0, g: 0.95, b: 0.87, falloff: 2.3)
        // Restrained overhead diffused fill for satin top planes
        addSoftbox(u0: 0.48, v0: 0.10, rx: 0.36, ry: 0.12, power: 0.72, r: 0.98, g: 0.97, b: 0.94, falloff: 2.2)
        // Cool right grazing rim carving out bevel contours and wire thickness
        addSoftbox(u0: 0.76, v0: 0.42, rx: 0.048, ry: 0.30, power: 1.25, r: 0.86, g: 0.92, b: 1.0, falloff: 2.6)

        let cs = CGColorSpace(name: CGColorSpace.extendedLinearSRGB) ?? CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo(rawValue: CGBitmapInfo.floatComponents.rawValue | CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.last.rawValue)
        let data = floats.withUnsafeBufferPointer { Data(buffer: $0) }
        let provider = CGDataProvider(data: data as CFData)!
        let img = CGImage(
            width: w, height: h,
            bitsPerComponent: 32, bitsPerPixel: 128, bytesPerRow: w * 16,
            space: cs, bitmapInfo: bitmapInfo, provider: provider,
            decode: nil, shouldInterpolate: true, intent: .defaultIntent
        )!

        lock.lock(); fastenerHdriCache = img; lock.unlock()
        return img
    }

    // Longitudinal drawn-wire brushed brass normal map (for cylindrical paperclip wires)
    private static func getBrushedWireNormalMap() -> CGImage {
        lock.lock()
        if let hit = wireNormalCache { lock.unlock(); return hit }
        lock.unlock()
        let w = 256, h = 512
        var rng = ProceduralMaterials.RNG(seed: 0xB4A55123)
        let cs = CGColorSpaceCreateDeviceRGB()
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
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
        lock.lock(); wireNormalCache = img; lock.unlock()
        return img
    }

    // Radial lathe-turned cap normal map (concentric machining sheen)
    private static func getCapNormalMap() -> CGImage {
        lock.lock()
        if let hit = capNormalCache { lock.unlock(); return hit }
        lock.unlock()
        let size = 512
        let cs = CGColorSpaceCreateDeviceRGB()
        let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: size * 4, space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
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
        lock.lock(); capNormalCache = img; lock.unlock()
        return img
    }

    // Fine velvet micro-pile normal map for light-trap mouth plush
    private static func getVelvetNormalMap() -> CGImage {
        lock.lock()
        if let hit = velvetNormalCache { lock.unlock(); return hit }
        lock.unlock()
        let size = 256
        var rng = ProceduralMaterials.RNG(seed: 0xBEEF2026)
        let cs = CGColorSpaceCreateDeviceRGB()
        let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: size * 4, space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let p = ctx.data!.bindMemory(to: UInt8.self, capacity: size * size * 4)
        for i in 0..<(size * size) {
            let nx = Float(rng.range(-0.38, 0.38))
            let ny = Float(rng.range(-0.38, 0.38))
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

    // Radial alpha-faded shadow catcher texture so shadow edges never clip sharply
    private static func makeShadowCatcherMask(size: Int = 256) -> CGImage {
        let cs = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: size * 4, space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let g = CGGradient(
            colorsSpace: cs,
            colors: [
                CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.46),
                CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.42),
                CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.0),
            ] as CFArray,
            locations: [0.0, 0.62, 0.96]
        )!
        let c = CGPoint(x: size / 2, y: size / 2)
        ctx.drawRadialGradient(g, startCenter: c, startRadius: 0, endCenter: c, endRadius: CGFloat(size) * 0.5, options: [])
        return ctx.makeImage()!
    }

    // MARK: - Lathe Geometry Helper (for precision crimped steel caps & turned pins)

    private static func buildLatheGeometry(profile: [(r: Float, y: Float)], segments: Int = 128) -> SCNGeometry {
        var positions: [SCNVector3] = []
        var normals: [SCNVector3] = []
        var uvs: [CGPoint] = []
        var indices: [UInt32] = []

        // Compute outward radial profile normals via finite differences
        var profNormals: [(nr: Float, ny: Float)] = []
        let count = profile.count
        for i in 0..<count {
            let prev = profile[max(0, i - 1)]
            let next = profile[min(count - 1, i + 1)]
            let dr = next.r - prev.r
            let dy = next.y - prev.y
            // For profile traversed bottom-to-top, outward normal is (dy, -dr)
            var nr = dy
            var ny = -dr
            let len = hypot(nr, ny)
            if len > 1e-6 { nr /= len; ny /= len } else { nr = 0; ny = 1 }
            profNormals.append((nr, ny))
        }

        let maxR = max(0.001, profile.map(\.r).max() ?? 1.0)
        for s in 0...segments {
            let u = Float(s) / Float(segments)
            let theta = u * Float.pi * 2.0
            let ct = cos(theta)
            let st = sin(theta)
            for i in 0..<count {
                let p = profile[i]
                let n = profNormals[i]
                positions.append(SCNVector3(p.r * ct, p.y, p.r * st))
                normals.append(SCNVector3(n.nr * ct, n.ny, n.nr * st))
                // Planar radial UV for spun-metal concentric normal maps
                uvs.append(CGPoint(x: CGFloat(0.5 + (p.r / maxR) * 0.49 * ct), y: CGFloat(0.5 + (p.r / maxR) * 0.49 * st)))
            }
        }

        let stride = count
        for s in 0..<segments {
            for i in 0..<(count - 1) {
                let a = UInt32(s * stride + i)
                let b = UInt32((s + 1) * stride + i)
                let c = UInt32((s + 1) * stride + i + 1)
                let d = UInt32(s * stride + i + 1)
                indices.append(a); indices.append(d); indices.append(c)
                indices.append(a); indices.append(c); indices.append(b)
            }
        }

        let posSrc = SCNGeometrySource(vertices: positions)
        let norSrc = SCNGeometrySource(normals: normals)
        let uvSrc = SCNGeometrySource(textureCoordinates: uvs)
        let elem = SCNGeometryElement(indices: indices, primitiveType: .triangles)
        return SCNGeometry(sources: [posSrc, norSrc, uvSrc], elements: [elem])
    }

    // Swept circular tube along a 3D spline polyline (for helical peg spring & wire paperclip)
    private static func buildTubeGeometry(points: [SCNVector3], radius: Float, radialSegments: Int = 20, closed: Bool = false) -> SCNGeometry {
        let n = points.count
        var positions: [SCNVector3] = []
        var normals: [SCNVector3] = []
        var uvs: [CGPoint] = []
        var indices: [UInt32] = []

        func sub(_ a: SCNVector3, _ b: SCNVector3) -> SCNVector3 { SCNVector3(a.x - b.x, a.y - b.y, a.z - b.z) }
        func add(_ a: SCNVector3, _ b: SCNVector3) -> SCNVector3 { SCNVector3(a.x + b.x, a.y + b.y, a.z + b.z) }
        func mul(_ a: SCNVector3, _ s: Float) -> SCNVector3 { let gs = CGFloat(s); return SCNVector3(a.x * gs, a.y * gs, a.z * gs) }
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
            let pPrev = i > 0 ? points[i - 1] : (closed ? points[n - 1] : points[i])
            let pNext = i < n - 1 ? points[i + 1] : (closed ? points[0] : points[i])
            let tangent = norm(sub(pNext, pPrev))
            // Parallel transport frame to prevent twisting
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
        let ringCount = closed ? n : (n - 1)
        for i in 0..<ringCount {
            let nextI = (i + 1) % n
            for s in 0..<radialSegments {
                let a = UInt32(i * stride + s)
                let b = UInt32(nextI * stride + s)
                let c = UInt32(nextI * stride + s + 1)
                let d = UInt32(i * stride + s + 1)
                indices.append(a); indices.append(b); indices.append(c)
                indices.append(a); indices.append(c); indices.append(d)
            }
        }

        // End caps for open wire/spring
        if !closed && n >= 2 {
            for isStart in [true, false] {
                let ci = isStart ? 0 : (n - 1)
                let centerIdx = UInt32(positions.count)
                let t = isStart ? norm(sub(points[0], points[1])) : norm(sub(points[n - 1], points[n - 2]))
                positions.append(points[ci])
                normals.append(t)
                uvs.append(CGPoint(x: 0.5, y: 0.5))
                let base = UInt32(ci * stride)
                for s in 0..<radialSegments {
                    let v0 = base + UInt32(s)
                    let v1 = base + UInt32(s + 1)
                    if isStart {
                        indices.append(centerIdx); indices.append(v1); indices.append(v0)
                    } else {
                        indices.append(centerIdx); indices.append(v0); indices.append(v1)
                    }
                }
            }
        }

        return SCNGeometry(
            sources: [SCNGeometrySource(vertices: positions), SCNGeometrySource(normals: normals), SCNGeometrySource(textureCoordinates: uvs)],
            elements: [SCNGeometryElement(indices: indices, primitiveType: .triangles)]
        )
    }

    // MARK: - 2048x1024 Authentic Real-World 35mm Film Canister PBR Textures

    private struct CanisterTextureSet {
        let albedo: CGImage
        let metalness: CGImage
        let roughness: CGImage
        let normal: CGImage
        let clearCoat: CGFloat
        let clearCoatRoughness: CGFloat
    }

    private struct StockVisual {
        let iso: Int
        let baseHex: String
        let metalness: CGFloat
        let roughness: CGFloat
        let clearCoat: CGFloat
        let clearCoatRoughness: CGFloat
        let dxBgHex: String
    }

    private static func visualForStock(_ stock: String) -> StockVisual {
        switch stock {
        case "kodakPortra400":
            return StockVisual(iso: 400, baseHex: "#D1AD64", metalness: 0.28, roughness: 0.42, clearCoat: 0.32, clearCoatRoughness: 0.18, dxBgHex: "#191614")
        case "kodakUltramax400":
            return StockVisual(iso: 400, baseHex: "#F4B618", metalness: 0.24, roughness: 0.24, clearCoat: 0.80, clearCoatRoughness: 0.08, dxBgHex: "#141416")
        case "fujiSuperia400":
            return StockVisual(iso: 400, baseHex: "#0D6A47", metalness: 0.46, roughness: 0.23, clearCoat: 0.82, clearCoatRoughness: 0.07, dxBgHex: "#0B1611")
        case "ilfordHp5":
            return StockVisual(iso: 400, baseHex: "#DFDDD6", metalness: 0.06, roughness: 0.56, clearCoat: 0.18, clearCoatRoughness: 0.28, dxBgHex: "#141416")
        case "cinestill800t":
            return StockVisual(iso: 800, baseHex: "#E5DDD0", metalness: 0.08, roughness: 0.50, clearCoat: 0.24, clearCoatRoughness: 0.24, dxBgHex: "#171514")
        default: // kodakGold200
            return StockVisual(iso: 200, baseHex: "#F5B316", metalness: 0.26, roughness: 0.22, clearCoat: 0.80, clearCoatRoughness: 0.08, dxBgHex: "#161412")
        }
    }

    // Authentic ISO 1007 DX 2x6 conductive pad matrix (row 0 = top)
    // True = bare silver conductive steel, False = black insulated lacquer
    private static func dxGrid(for iso: Int) -> [[Bool]] {
        // Row 0: common ground (always silver, silver)
        // Rows 1..2 encode ISO speed (S1..S5)
        // Rows 3..5 encode 36 exp. length & latitude (+-1..+3 stops)
        switch iso {
        case 200:
            return [
                [true,  true],
                [true,  true],
                [false, false],
                [true,  false],
                [true,  false],
                [false, false],
            ]
        case 800:
            return [
                [true,  true],
                [true,  true],
                [false, true],
                [true,  false],
                [true,  false],
                [true,  false],
            ]
        default: // 400
            return [
                [true,  true],
                [true,  true],
                [true,  false],
                [true,  false],
                [true,  false],
                [false, false],
            ]
        }
    }

    private static func buildCanisterTextures(stock: String, lipSide: String) -> CanisterTextureSet {
        let W = 2048, H = 1024
        let vis = visualForStock(stock)
        let cs = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()

        let aCtx = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: W * 4, space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let mCtx = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: W * 4, space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let rCtx = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: W * 4, space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let nCtx = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: W * 4, space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!

        // Flip albedo vertically into top-down design coordinates (since CoreGraphics origin is bottom-left)
        // SceneKit maps texture y=0 to top of cylinder when flipY is default, wait:
        // In SceneKit, CGImage top (row 0) maps to +Y (top of SCNCylinder)! So top-down drawing maps naturally!
        func setupTopDown(_ ctx: CGContext) {
            ctx.translateBy(x: 0, y: CGFloat(H))
            ctx.scaleBy(x: 1, y: -1)
        }
        setupTopDown(aCtx)
        setupTopDown(mCtx)
        setupTopDown(rCtx)

        func c(_ hex: String, _ alpha: CGFloat = 1) -> CGColor { ProceduralMaterials.cgColor(hex, alpha: alpha) }
        func gray(_ v: CGFloat) -> CGColor { CGColor(colorSpace: cs, components: [v, v, v, 1])! }

        // Fill base maps
        aCtx.setFillColor(c(vis.baseHex))
        aCtx.fill(CGRect(x: 0, y: 0, width: W, height: H))
        mCtx.setFillColor(gray(vis.metalness))
        mCtx.fill(CGRect(x: 0, y: 0, width: W, height: H))
        rCtx.setFillColor(gray(vis.roughness))
        rCtx.fill(CGRect(x: 0, y: 0, width: W, height: H))

        // Subtle brushed vertical steel micro-normal map (neutral blue=128,128,255)
        var rng = ProceduralMaterials.RNG(seed: 0x35F11B)
        let np = nCtx.data!.bindMemory(to: UInt8.self, capacity: W * H * 4)
        for y in 0..<H {
            let band = Float(sin(Double(y) * 0.65) * 0.015 + sin(Double(y) * 2.1) * 0.008)
            for x in 0..<W {
                let micro = Float(rng.range(-0.016, 0.016))
                let nx = micro
                let ny = band + Float(rng.range(-0.008, 0.008))
                let nz = sqrt(max(0.1, 1.0 - nx * nx - ny * ny))
                let idx = (y * W + x) * 4
                np[idx] = UInt8(max(0, min(255, (nx * 0.5 + 0.5) * 255)))
                np[idx + 1] = UInt8(max(0, min(255, (ny * 0.5 + 0.5) * 255)))
                np[idx + 2] = UInt8(max(0, min(255, (nz * 0.5 + 0.5) * 255)))
                np[idx + 3] = 255
            }
        }

        // Front arc orientation:
        // With cylinder.eulerAngles.y = .pi:
        //   u = 0.00/1.00 = back seam (-Z)
        //   u = 0.25 (x = 512)  = LEFT screen edge (-X)
        //   u = 0.50 (x = 1024) = FRONT CENTER (+Z) facing camera
        //   u = 0.75 (x = 1536) = RIGHT screen edge (+X)
        // So place the DX column on the lip side (`x ≈ 545` for left, `x ≈ 1345` for right)
        // and place the authentic hero label cleanly centered on the visible front barrel!
        let lipLeft = lipSide == "left"
        let dxX: CGFloat = lipLeft ? 548 : 1342
        let dxW: CGFloat = 166
        let heroCenterX: CGFloat = lipLeft ? 1052 : 996
        let heroSpanW: CGFloat = 650

        // Top & bottom thin crimp transition bands (clean dark collar borders)
        let bandH: CGFloat = 56
        aCtx.setFillColor(c(vis.dxBgHex))
        aCtx.fill(CGRect(x: 0, y: 0, width: CGFloat(W), height: bandH))
        aCtx.fill(CGRect(x: 0, y: CGFloat(H) - bandH, width: CGFloat(W), height: bandH))

        // Helper for rotated crisp label typography on the cylindrical canvas
        func drawRotText(
            _ text: String,
            center: CGPoint,
            angleDeg: CGFloat,
            fontName: String,
            size: CGFloat,
            color: CGColor,
            tracking: CGFloat = 0,
            align: ProceduralMaterials.TextAlign = .center
        ) {
            aCtx.saveGState()
            aCtx.translateBy(x: center.x, y: center.y)
            aCtx.rotate(by: angleDeg * .pi / 180.0)
            ProceduralMaterials.drawTopDownText(
                ctx: aCtx, text: text, center: .zero,
                fontName: fontName, fontSize: size, color: color, tracking: tracking, align: align
            )
            aCtx.restoreGState()
        }

        // Authentic DX 2x6 conductive stainless steel grid
        let dxTop: CGFloat = bandH
        let dxH: CGFloat = CGFloat(H) - bandH * 2
        aCtx.setFillColor(c(vis.dxBgHex))
        aCtx.fill(CGRect(x: dxX, y: dxTop, width: dxW, height: dxH))
        mCtx.setFillColor(gray(0.06))
        mCtx.fill(CGRect(x: dxX, y: dxTop, width: dxW, height: dxH))
        rCtx.setFillColor(gray(0.55))
        rCtx.fill(CGRect(x: dxX, y: dxTop, width: dxW, height: dxH))

        let grid = dxGrid(for: vis.iso)
        let padX: CGFloat = 18
        let cellGapX: CGFloat = 14
        let cellGapY: CGFloat = 16
        let cellW = (dxW - padX * 2 - cellGapX) * 0.5
        let cellH: CGFloat = 68
        let gridStartY: CGFloat = dxTop + 34
        for row in 0..<6 {
            for col in 0..<2 {
                let conductive = grid[row][col]
                let gx = dxX + padX + CGFloat(col) * (cellW + cellGapX)
                let gy = gridStartY + CGFloat(row) * (cellH + cellGapY)
                let rect = CGRect(x: gx, y: gy, width: cellW, height: cellH)
                if conductive {
                    // Bare stamped stainless-steel DX pad
                    aCtx.saveGState()
                    let pg = CGGradient(colorsSpace: cs, colors: [c("#E7E9ED"), c("#C6CBD2"), c("#EFEFF2")] as CFArray, locations: [0, 0.5, 1])!
                    aCtx.clip(to: rect)
                    aCtx.drawLinearGradient(pg, start: CGPoint(x: gx, y: gy), end: CGPoint(x: gx + cellW, y: gy + cellH), options: [])
                    aCtx.restoreGState()
                    aCtx.setStrokeColor(c("#787D86", 0.55))
                    aCtx.setLineWidth(1.5)
                    aCtx.stroke(rect)
                    mCtx.setFillColor(gray(0.97))
                    mCtx.fill(rect)
                    rCtx.setFillColor(gray(0.18))
                    rCtx.fill(rect)
                } else {
                    aCtx.setFillColor(c("#1A1918"))
                    aCtx.fill(rect)
                    aCtx.setStrokeColor(c("#383633", 0.5))
                    aCtx.setLineWidth(1.2)
                    aCtx.stroke(rect)
                }
            }
        }

        // Authentic DX barcode + vertical ISO/exp text inside DX black strip
        let dxTextAngle: CGFloat = 90
        let barY0 = gridStartY + 6 * (cellH + cellGapY) + 18
        for k in 0..<18 {
            let bit = k == 0 || k == 1 || k == 16 || k == 17 || ((k * 7 + vis.iso) % 3 != 0)
            if bit {
                let by = barY0 + CGFloat(k) * 7.2
                if by + 5 < dxTop + dxH - 295 {
                    aCtx.setFillColor(c("#ECEAE3"))
                    aCtx.fill(CGRect(x: dxX + 26, y: by, width: 42, height: 3.6))
                }
            }
        }
        drawRotText(
            stock == "cinestill800t" ? "800T · 36" : "\(vis.iso)  36 exp.",
            center: CGPoint(x: dxX + dxW * 0.52, y: dxTop + dxH - 112),
            angleDeg: dxTextAngle, fontName: "Menlo-Bold", size: 28, color: c("#F2EEE4"), tracking: 1.2
        )
        drawRotText(
            "DX",
            center: CGPoint(x: dxX + dxW * 0.52, y: dxTop + dxH - 252),
            angleDeg: dxTextAngle, fontName: "HelveticaNeue-Bold", size: 28, color: c("#E4E0D8"), tracking: 2
        )

        // Hero graphic wrap (drawn cleanly upright for both lip sides, zero mirroring!)
        let brandEdgeX: CGFloat = lipLeft ? heroCenterX + 195 : heroCenterX - 195
        let specEdgeX: CGFloat = lipLeft ? heroCenterX - 165 : heroCenterX + 165
        let accentX: CGFloat = lipLeft ? dxX + dxW : dxX - 18

        switch stock {
        case "kodakGold200":
            // Iconic Kodak crimson edge bar + black structural frame + crisp rotated Kodak wordmark & 200
            aCtx.setFillColor(c("#C9241B"))
            aCtx.fill(CGRect(x: accentX, y: bandH, width: 18, height: dxH))
            let redStripX = lipLeft ? brandEdgeX + 76 : brandEdgeX - 96
            aCtx.setFillColor(c("#C9241B"))
            aCtx.fill(CGRect(x: redStripX, y: bandH, width: 20, height: dxH))
            aCtx.setFillColor(c("#161412"))
            aCtx.fill(CGRect(x: lipLeft ? redStripX + 20 : redStripX - 66, y: bandH, width: 66, height: dxH))

            // Hero rotated wordmark & ISO
            drawRotText("Kodak", center: CGPoint(x: brandEdgeX - (lipLeft ? 6 : -6), y: 512), angleDeg: 90, fontName: "HelveticaNeue-Bold", size: 140, color: c("#151311"), tracking: 2)
            drawRotText("GOLD", center: CGPoint(x: heroCenterX + (lipLeft ? 74 : -74), y: 512), angleDeg: 90, fontName: "HelveticaNeue-Bold", size: 64, color: c("#C9241B"), tracking: 10)
            drawRotText("200", center: CGPoint(x: heroCenterX - (lipLeft ? 34 : -34), y: 512), angleDeg: 90, fontName: "HelveticaNeue-Bold", size: 162, color: c("#151311"), tracking: -2)
            drawRotText("GB 135-36  ·  color print film", center: CGPoint(x: specEdgeX, y: 512), angleDeg: 90, fontName: "HelveticaNeue-Medium", size: 32, color: c("#1A1714"), tracking: 1.5)
            drawRotText("PROCESS C-41   ·   36 EXP", center: CGPoint(x: specEdgeX + (lipLeft ? -44 : 44), y: 512), angleDeg: 90, fontName: "Menlo-Bold", size: 22, color: c("#C9241B"), tracking: 2)

            // Back-side micro label for realism during reflections
            drawRotText("EASTMAN KODAK CO. · ROCHESTER, NY", center: CGPoint(x: 240, y: 512), angleDeg: 90, fontName: "Menlo-Regular", size: 20, color: c("#1B1714", 0.72), tracking: 2)

        case "kodakPortra400":
            // Satin champagne-gold lacquer, classic espresso brown bands, iconic red Kodak badge
            aCtx.setFillColor(c("#5B3F25"))
            aCtx.fill(CGRect(x: accentX, y: bandH, width: 16, height: dxH))
            let darkBarX = lipLeft ? brandEdgeX + 82 : brandEdgeX - 110
            aCtx.setFillColor(c("#2A221B"))
            aCtx.fill(CGRect(x: darkBarX, y: bandH, width: 28, height: dxH))
            // Red rectangular Kodak badge block
            let badgeW: CGFloat = 104, badgeH: CGFloat = 340
            let badgeX = brandEdgeX - (lipLeft ? 50 : 54)
            aCtx.setFillColor(c("#C92A1E"))
            aCtx.fill(CGRect(x: badgeX, y: 342, width: badgeW, height: badgeH))
            drawRotText("Kodak", center: CGPoint(x: badgeX + badgeW * 0.5, y: 512), angleDeg: 90, fontName: "HelveticaNeue-Bold", size: 84, color: c("#F7D469"), tracking: 1)

            drawRotText("PORTRA", center: CGPoint(x: heroCenterX + (lipLeft ? 28 : -28), y: 512), angleDeg: 90, fontName: "HelveticaNeue-CondensedBold", size: 112, color: c("#2A1E14"), tracking: 8)
            drawRotText("400", center: CGPoint(x: heroCenterX - (lipLeft ? 68 : -68), y: 512), angleDeg: 90, fontName: "HelveticaNeue-Bold", size: 116, color: c("#C92A1E"), tracking: 2)
            aCtx.setFillColor(c("#5B3F25", 0.55))
            aCtx.fill(CGRect(x: specEdgeX + (lipLeft ? 28 : -32), y: 120, width: 4, height: CGFloat(H) - 240))
            drawRotText("PROFESSIONAL COLOR NEGATIVE", center: CGPoint(x: specEdgeX, y: 512), angleDeg: 90, fontName: "HelveticaNeue-Medium", size: 24, color: c("#3B2B1B"), tracking: 3.5)
            drawRotText("135-36   ·   PROCESS C-41", center: CGPoint(x: specEdgeX + (lipLeft ? -36 : 36), y: 512), angleDeg: 90, fontName: "Menlo-Bold", size: 21, color: c("#5B3F25"), tracking: 2)

        case "kodakUltramax400":
            // Iconic yellow + royal cobalt blue + crimson Kodak UltraMax 400 split cassette!
            let blueX: CGFloat = lipLeft ? dxX + dxW : heroCenterX - 310
            aCtx.setFillColor(c("#16469A"))
            if lipLeft {
                aCtx.fill(CGRect(x: 0, y: bandH, width: 548, height: dxH))
                aCtx.fill(CGRect(x: dxX + dxW, y: bandH, width: 122, height: dxH))
                aCtx.fill(CGRect(x: 1620, y: bandH, width: 428, height: dxH))
            } else {
                aCtx.fill(CGRect(x: 0, y: bandH, width: 430, height: dxH))
                aCtx.fill(CGRect(x: dxX - 122, y: bandH, width: 122, height: dxH))
                aCtx.fill(CGRect(x: 1508, y: bandH, width: 540, height: dxH))
            }
            _ = blueX
            // Thin crisp crimson divider line
            aCtx.setFillColor(c("#CA231A"))
            aCtx.fill(CGRect(x: lipLeft ? dxX + dxW + 122 : dxX - 134, y: bandH, width: 12, height: dxH))
            aCtx.fill(CGRect(x: lipLeft ? 1608 : 430, y: bandH, width: 12, height: dxH))

            // Vertical blue-panel label text
            drawRotText("ULTRAMAX", center: CGPoint(x: lipLeft ? dxX + dxW + 62 : dxX - 62, y: 512), angleDeg: 90, fontName: "HelveticaNeue-Bold", size: 54, color: c("#FFFFFF"), tracking: 8)
            // Giant black Kodak + 400 right down the yellow front face!
            drawRotText("Kodak", center: CGPoint(x: brandEdgeX - (lipLeft ? 6 : -6), y: 512), angleDeg: 90, fontName: "HelveticaNeue-Bold", size: 154, color: c("#11100E"), tracking: 2)
            drawRotText("400", center: CGPoint(x: heroCenterX - (lipLeft ? 12 : -12), y: 512), angleDeg: 90, fontName: "HelveticaNeue-Bold", size: 224, color: c("#11100E"), tracking: -4)
            drawRotText("35mm color print film · GC 135-36", center: CGPoint(x: specEdgeX + (lipLeft ? 28 : -28), y: 512), angleDeg: 90, fontName: "HelveticaNeue-Medium", size: 29, color: c("#11100E"), tracking: 1)

        case "fujiSuperia400":
            // Authentic Fujifilm emerald metallic green with darker pine chevron block + crisp white wordmark & red accent
            aCtx.setFillColor(c("#093E2A"))
            aCtx.fill(CGRect(x: accentX, y: bandH, width: 22, height: dxH))
            let stripeX: CGFloat = lipLeft ? 1190 : 810
            aCtx.setFillColor(c("#083B28"))
            aCtx.fill(CGRect(x: stripeX, y: bandH, width: 82, height: dxH))
            // Diagonal emerald-lime highlight band
            aCtx.saveGState()
            aCtx.beginPath()
            aCtx.move(to: CGPoint(x: heroCenterX - 310, y: bandH))
            aCtx.addLine(to: CGPoint(x: heroCenterX - 180, y: bandH))
            aCtx.addLine(to: CGPoint(x: heroCenterX - 60, y: bandH + dxH))
            aCtx.addLine(to: CGPoint(x: heroCenterX - 190, y: bandH + dxH))
            aCtx.closePath()
            aCtx.setFillColor(c("#1A8E5F", 0.72))
            aCtx.fillPath()
            aCtx.restoreGState()

            // Crisp white FUJIFILM badge + iconic red dot square
            drawRotText("FUJIFILM", center: CGPoint(x: brandEdgeX - (lipLeft ? 18 : -18), y: 512), angleDeg: 90, fontName: "HelveticaNeue-Bold", size: 102, color: c("#F7F6F0"), tracking: 10)
            aCtx.setFillColor(c("#DF2826"))
            aCtx.fill(CGRect(x: lipLeft ? heroCenterX + 82 : heroCenterX - 122, y: 120, width: 40, height: 150))

            drawRotText("SUPERIA", center: CGPoint(x: heroCenterX + (lipLeft ? 22 : -22), y: 512), angleDeg: 90, fontName: "HelveticaNeue-Bold", size: 96, color: c("#F7F6F0"), tracking: 9)
            drawRotText("X-TRA  400", center: CGPoint(x: heroCenterX - (lipLeft ? 82 : -82), y: 512), angleDeg: 90, fontName: "HelveticaNeue-Bold", size: 92, color: c("#E7F3E6"), tracking: 4)
            drawRotText("CH 135-36  ·  PROCESS CN-16 / C-41", center: CGPoint(x: specEdgeX + (lipLeft ? -2 : 2), y: 512), angleDeg: 90, fontName: "Menlo-Bold", size: 22, color: c("#D5EAE0"), tracking: 1.8)

        case "ilfordHp5":
            // Iconic stark Ilford HP5 Plus 400: matte white + crisp black architectural blocks + silver sheen stripe
            aCtx.setFillColor(c("#151517"))
            aCtx.fill(CGRect(x: lipLeft ? brandEdgeX - 42 : brandEdgeX - 88, y: bandH, width: 130, height: dxH))
            // Silver brushed band alongside DX
            aCtx.setFillColor(c("#A5A9AF"))
            aCtx.fill(CGRect(x: accentX, y: bandH, width: 22, height: dxH))
            mCtx.setFillColor(gray(0.82))
            mCtx.fill(CGRect(x: accentX, y: bandH, width: 22, height: dxH))
            rCtx.setFillColor(gray(0.26))
            rCtx.fill(CGRect(x: accentX, y: bandH, width: 22, height: dxH))

            // Fine black hairline frame
            aCtx.setFillColor(c("#161618"))
            aCtx.fill(CGRect(x: lipLeft ? dxX + dxW + 22 : dxX - 28, y: bandH, width: 6, height: dxH))

            // Crisp white ILFORD wordmark in the black stripe
            drawRotText("ILFORD", center: CGPoint(x: lipLeft ? brandEdgeX + 22 : brandEdgeX - 22, y: 512), angleDeg: 90, fontName: "HelveticaNeue-Bold", size: 92, color: c("#F7F7F5"), tracking: 12)
            drawRotText("HP5", center: CGPoint(x: heroCenterX + (lipLeft ? -6 : 6), y: 380), angleDeg: 90, fontName: "HelveticaNeue-Bold", size: 136, color: c("#151517"), tracking: 3)
            drawRotText("PLUS", center: CGPoint(x: heroCenterX + (lipLeft ? -6 : 6), y: 695), angleDeg: 90, fontName: "HelveticaNeue-Bold", size: 68, color: c("#4B4D52"), tracking: 8)
            drawRotText("400", center: CGPoint(x: specEdgeX + (lipLeft ? 32 : -32), y: 512), angleDeg: 90, fontName: "HelveticaNeue-Bold", size: 118, color: c("#151517"), tracking: 2)
            drawRotText("BLACK & WHITE  ·  36 EXP", center: CGPoint(x: specEdgeX + (lipLeft ? -44 : 44), y: 512), angleDeg: 90, fontName: "Menlo-Bold", size: 22, color: c("#3A3B3F"), tracking: 2.2)

        default: // cinestill800t
            // Iconic CineStill 800Tungsten: warm ivory-cream + crimson cinema band + bold 800T typography
            aCtx.setFillColor(c("#B62A22"))
            aCtx.fill(CGRect(x: accentX, y: bandH, width: 22, height: dxH))
            let redHeaderX = lipLeft ? brandEdgeX + 22 : brandEdgeX - 110
            aCtx.setFillColor(c("#B62A22"))
            aCtx.fill(CGRect(x: redHeaderX, y: bandH, width: 88, height: dxH))
            // Diagonal subtle cinema sprocket hatch inside cream band
            aCtx.setFillColor(c("#1D1A18"))
            aCtx.fill(CGRect(x: lipLeft ? redHeaderX + 88 : redHeaderX - 14, y: bandH, width: 14, height: dxH))

            drawRotText("CineStill", center: CGPoint(x: redHeaderX + 44, y: 512), angleDeg: 90, fontName: "HelveticaNeue-Bold", size: 64, color: c("#F7F3EA"), tracking: 3)
            drawRotText("800T", center: CGPoint(x: heroCenterX + (lipLeft ? -16 : 16), y: 512), angleDeg: 90, fontName: "HelveticaNeue-Bold", size: 196, color: c("#B62A22"), tracking: -2)
            drawRotText("TUNGSTEN · C-41", center: CGPoint(x: specEdgeX + (lipLeft ? 32 : -32), y: 512), angleDeg: 90, fontName: "HelveticaNeue-Bold", size: 32, color: c("#1D1A18"), tracking: 5)
            drawRotText("MOTION PICTURE EMULSION  ·  36 EXP", center: CGPoint(x: specEdgeX + (lipLeft ? -22 : 22), y: 512), angleDeg: 90, fontName: "Menlo-Bold", size: 19, color: c("#4B423D"), tracking: 1.5)
        }

        // Subtle printed sheen variation along the back overlap crimp seam (u=0)
        aCtx.setFillColor(c("#000000", 0.25))
        aCtx.fill(CGRect(x: 0, y: bandH, width: 12, height: dxH))
        aCtx.fill(CGRect(x: CGFloat(W - 12), y: bandH, width: 12, height: dxH))

        return CanisterTextureSet(
            albedo: aCtx.makeImage()!,
            metalness: mCtx.makeImage()!,
            roughness: rCtx.makeImage()!,
            normal: nCtx.makeImage()!,
            clearCoat: vis.clearCoat,
            clearCoatRoughness: vis.clearCoatRoughness
        )
    }

    // MARK: - 3D ISO 1007 35mm Film Canister Scene

    private static func buildFilmCanisterScene(stock: String, lipSide: String) -> SCNScene {
        let scene = SCNScene()
        scene.background.contents = NSColor.clear
        scene.lightingEnvironment.contents = getStudioHDRI()
        scene.lightingEnvironment.intensity = 1.22

        let lipLeft = lipSide == "left"
        let lipSign: Float = lipLeft ? -1.0 : 1.0
        let root = SCNNode()
        scene.rootNode.addChildNode(root)

        // Position barrel slightly opposite lip so velvet mouth tip lands exactly at x = lipSign * 1.283 (seamU = 0.145 / 0.855)
        let barrelOffsetX: Float = lipLeft ? 0.14 : -0.14
        let canNode = SCNNode()
        canNode.position = SCNVector3(barrelOffsetX, 0.0, 0.0)
        root.addChildNode(canNode)

        // 1. Main steel cylinder barrel (radius = 1.0, height = 3.24)
        let tex = buildCanisterTextures(stock: stock, lipSide: lipSide)
        let barrel = SCNCylinder(radius: 1.0, height: 3.24)
        barrel.radialSegmentCount = 128
        barrel.heightSegmentCount = 1
        let barrelMat = SCNMaterial()
        barrelMat.lightingModel = .physicallyBased
        barrelMat.diffuse.contents = tex.albedo
        barrelMat.metalness.contents = tex.metalness
        barrelMat.roughness.contents = tex.roughness
        barrelMat.normal.contents = tex.normal
        barrelMat.normal.intensity = 0.45
        barrelMat.clearCoat.contents = tex.clearCoat
        barrelMat.clearCoatRoughness.contents = tex.clearCoatRoughness
        let plainSteel = SCNMaterial()
        plainSteel.lightingModel = .physicallyBased
        plainSteel.diffuse.contents = NSColor(srgbRed: 0.08, green: 0.085, blue: 0.095, alpha: 1)
        plainSteel.metalness.contents = 0.85
        plainSteel.roughness.contents = 0.22
        barrel.materials = [barrelMat, plainSteel, plainSteel]
        let barrelNode = SCNNode(geometry: barrel)
        barrelNode.eulerAngles.y = 0 // places u=0.5 directly facing camera (+Z), overlap seam hidden in back (-Z)!
        barrelNode.castsShadow = true
        canNode.addChildNode(barrelNode)

        // 2. Precision rolled & crimped glossy black lacquered steel end caps (26-point lathe x 128)
        let capMat = SCNMaterial()
        capMat.lightingModel = .physicallyBased
        capMat.diffuse.contents = NSColor(srgbRed: 0.055, green: 0.058, blue: 0.064, alpha: 1)
        capMat.metalness.contents = 0.82
        capMat.roughness.contents = 0.16
        capMat.clearCoat.contents = 0.96
        capMat.clearCoatRoughness.contents = 0.055
        capMat.normal.contents = getCapNormalMap()
        capMat.normal.intensity = 0.35

        let crimpRimMat = SCNMaterial()
        crimpRimMat.lightingModel = .physicallyBased
        crimpRimMat.diffuse.contents = NSColor(srgbRed: 0.18, green: 0.19, blue: 0.21, alpha: 1)
        crimpRimMat.metalness.contents = 0.94
        crimpRimMat.roughness.contents = 0.22

        let capProfile: [(r: Float, y: Float)] = [
            (0.992, 0.000),
            (1.015, 0.008),
            (1.028, 0.032),
            (1.032, 0.072),
            (1.026, 0.115),
            (1.035, 0.150),
            (1.038, 0.185),
            (1.032, 0.218),
            (1.012, 0.242),
            (0.985, 0.248),
            (0.955, 0.236),
            (0.920, 0.218),
            (0.840, 0.212),
            (0.680, 0.214),
            (0.560, 0.224),
            (0.505, 0.240),
            (0.470, 0.246),
            (0.448, 0.230),
        ]
        let topCapGeo = buildLatheGeometry(profile: capProfile, segments: 128)
        topCapGeo.materials = [capMat]
        let topCapNode = SCNNode(geometry: topCapGeo)
        topCapNode.position = SCNVector3(0, 1.56, 0)
        topCapNode.castsShadow = true
        canNode.addChildNode(topCapNode)

        let botCapNode = SCNNode(geometry: topCapGeo)
        botCapNode.position = SCNVector3(0, -1.56, 0)
        botCapNode.scale = SCNVector3(1, -1, 1)
        botCapNode.castsShadow = true
        canNode.addChildNode(botCapNode)

        // Subtle metallic bevel ring at top & bottom crimp seams
        let ringGeo = SCNTorus(ringRadius: 1.012, pipeRadius: 0.015)
        ringGeo.ringSegmentCount = 128
        ringGeo.pipeSegmentCount = 16
        ringGeo.materials = [crimpRimMat]
        for yPos: Float in [1.56, -1.56] {
            let rn = SCNNode(geometry: ringGeo)
            rn.position = SCNVector3(0, yPos, 0)
            canNode.addChildNode(rn)
        }

        // 3. Molded matte-satin ABS black knurled spool core + recessed bore + 3D rewind fork key
        let absMat = SCNMaterial()
        absMat.lightingModel = .physicallyBased
        absMat.diffuse.contents = NSColor(srgbRed: 0.095, green: 0.098, blue: 0.108, alpha: 1)
        absMat.metalness.contents = 0.05
        absMat.roughness.contents = 0.42
        absMat.clearCoat.contents = 0.14
        absMat.clearCoatRoughness.contents = 0.35

        let boreMat = SCNMaterial()
        boreMat.lightingModel = .physicallyBased
        boreMat.diffuse.contents = NSColor(srgbRed: 0.02, green: 0.02, blue: 0.025, alpha: 1)
        boreMat.metalness.contents = 0.0
        boreMat.roughness.contents = 0.90

        let spoolProfile: [(r: Float, y: Float)] = [
            (0.455, 0.00),
            (0.440, 0.04),
            (0.432, 0.38),
            (0.422, 0.42),
            (0.388, 0.44),
            (0.328, 0.44),
            (0.312, 0.41),
            (0.312, 0.12),
            (0.000, 0.12),
        ]
        let spoolGeo = buildLatheGeometry(profile: spoolProfile, segments: 96)
        spoolGeo.materials = [absMat]
        let spoolNode = SCNNode(geometry: spoolGeo)
        spoolNode.position = SCNVector3(0, 1.72, 0)
        spoolNode.castsShadow = true
        canNode.addChildNode(spoolNode)

        // 24 actual 3D axial knurling ribs around protruding spool
        let ribGeo = SCNBox(width: 0.028, height: 0.34, length: 0.044, chamferRadius: 0.007)
        ribGeo.materials = [absMat]
        for k in 0..<24 {
            let a = Float(k) / 24.0 * Float.pi * 2.0
            let rib = SCNNode(geometry: ribGeo)
            rib.position = SCNVector3(cos(a) * 0.435, 1.93, sin(a) * 0.435)
            rib.eulerAngles.y = CGFloat(-a + Float.pi * 0.5)
            canNode.addChildNode(rib)
        }

        // Dark recessed bore floor + 3D rewind fork crossbar key inside cavity
        let boreDisc = SCNNode(geometry: SCNCylinder(radius: 0.305, height: 0.04))
        boreDisc.geometry?.materials = [boreMat]
        boreDisc.position = SCNVector3(0, 1.86, 0)
        canNode.addChildNode(boreDisc)
        let forkBar = SCNNode(geometry: SCNBox(width: 0.58, height: 0.16, length: 0.068, chamferRadius: 0.014))
        forkBar.geometry?.materials = [absMat]
        forkBar.position = SCNVector3(0, 1.99, 0)
        forkBar.eulerAngles.y = 0.42
        canNode.addChildNode(forkBar)

        // Bottom drive spool stub peeking gently underneath bottom cap
        let botSpool = SCNNode(geometry: SCNCylinder(radius: 0.33, height: 0.16))
        botSpool.geometry?.materials = [absMat]
        botSpool.position = SCNVector3(0, -1.78, 0)
        botSpool.castsShadow = true
        canNode.addChildNode(botSpool)

        // 4. Tangential Light-Trap Mouth Flange + Matte Black Velvet Plush Light Seal
        // Extends from cylinder edge out so exact opening lands at x_world = lipSign * 1.283 (seamU = 0.145 / 0.855)!
        let lipLen: Float = 0.54
        let lipCenterLocalX = lipSign * (0.98 + 0.17) // front lip tip reaches ~1.42 locally = ~1.28 world!
        let shellMat = SCNMaterial()
        shellMat.lightingModel = .physicallyBased
        shellMat.diffuse.contents = NSColor(srgbRed: 0.06, green: 0.062, blue: 0.068, alpha: 1)
        shellMat.metalness.contents = 0.80
        shellMat.roughness.contents = 0.20
        shellMat.clearCoat.contents = 0.90
        shellMat.clearCoatRoughness.contents = 0.08

        let velvetMat = SCNMaterial()
        velvetMat.lightingModel = .physicallyBased
        velvetMat.diffuse.contents = NSColor(srgbRed: 0.018, green: 0.016, blue: 0.018, alpha: 1)
        velvetMat.metalness.contents = 0.0
        velvetMat.roughness.contents = 0.97
        velvetMat.normal.contents = getVelvetNormalMap()
        velvetMat.normal.intensity = 0.85

        // Upper and lower steel lip cheek plates sandwiching the velvet plush mouth
        let cheekGeo = SCNBox(width: CGFloat(lipLen), height: 3.12, length: 0.075, chamferRadius: 0.025)
        cheekGeo.materials = [shellMat]
        for zOff: Float in [0.115, -0.115] {
            let cheek = SCNNode(geometry: cheekGeo)
            cheek.position = SCNVector3(lipCenterLocalX, 0, zOff)
            cheek.castsShadow = true
            canNode.addChildNode(cheek)
        }
        // Top & bottom metal lip cap tabs
        let tabGeo = SCNBox(width: CGFloat(lipLen + 0.04), height: 0.14, length: 0.31, chamferRadius: 0.03)
        tabGeo.materials = [capMat]
        for yOff: Float in [1.56, -1.56] {
            let tab = SCNNode(geometry: tabGeo)
            tab.position = SCNVector3(lipCenterLocalX, yOff, 0)
            canNode.addChildNode(tab)
        }
        // Deep matte velvet plush interior strip between the two steel lips
        let velvetGeo = SCNBox(width: CGFloat(lipLen - 0.04), height: 3.04, length: 0.16, chamferRadius: 0.01)
        velvetGeo.materials = [velvetMat]
        let velvetNode = SCNNode(geometry: velvetGeo)
        velvetNode.position = SCNVector3(lipCenterLocalX + lipSign * 0.025, 0, 0)
        canNode.addChildNode(velvetNode)

        // Forward soft studio shadow-catcher plane behind canister (pure white diffuse = strictly alpha 0 where unshadowed!)
        let shadowPlane = SCNPlane(width: 10.0, height: 10.0)
        let spMat = SCNMaterial()
        spMat.lightingModel = .shadowOnly
        spMat.diffuse.contents = NSColor.white
        shadowPlane.materials = [spMat]
        let spNode = SCNNode(geometry: shadowPlane)
        spNode.position = SCNVector3(0, -0.05, -1.08)
        spNode.castsShadow = false
        spNode.opacity = 0.36
        scene.rootNode.addChildNode(spNode)

        // Key + rim studio directional lights (strictly SCNShadowMode.forward for clear background alpha!)
        let keyNode = SCNNode()
        let keyLight = SCNLight()
        keyLight.type = .directional
        keyLight.intensity = 720
        keyLight.temperature = 5800
        keyLight.castsShadow = true
        keyLight.shadowMode = .forward
        keyLight.shadowRadius = 11
        keyLight.shadowSampleCount = 16
        keyLight.shadowMapSize = CGSize(width: 1024, height: 1024)
        keyLight.orthographicScale = 4.2
        keyLight.shadowBias = 0.04
        keyLight.zNear = 0.5
        keyLight.zFar = 20.0
        keyLight.shadowColor = NSColor(srgbRed: 0.08, green: 0.06, blue: 0.04, alpha: 0.85)
        keyNode.light = keyLight
        keyNode.position = SCNVector3(-3.0, 3.6, 7.2)
        keyNode.look(at: SCNVector3(0, 0, 0))
        scene.rootNode.addChildNode(keyNode)

        let fillNode = SCNNode()
        let fillLight = SCNLight()
        fillLight.type = .directional
        fillLight.intensity = 220
        fillLight.temperature = 7200
        fillNode.light = fillLight
        fillNode.position = SCNVector3(4.5, 1.5, 6.0)
        fillNode.look(at: SCNVector3(0, 0, 0))
        scene.rootNode.addChildNode(fillNode)

        // Telephoto macro studio camera (~9.8° top-down showing crimped steel top deck & knurled spool!)
        let camNode = SCNNode()
        camNode.name = "mainCam"
        let cam = SCNCamera()
        cam.fieldOfView = 14.0
        cam.zNear = 2.0
        cam.zFar = 50.0
        camNode.camera = cam
        camNode.position = SCNVector3(0, 3.85, 22.0)
        camNode.look(at: SCNVector3(0, 0.04, 0))
        scene.rootNode.addChildNode(camNode)

        return scene
    }

    // MARK: - 3D PBR Photo Wall Fasteners (7 physical hardware models)

    private static func makeCorkTextures(size: Int = 512) -> (albedo: CGImage, normal: CGImage) {
        var rng = ProceduralMaterials.RNG(seed: 0xC09C2026)
        let cs = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let aCtx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: size * 4, space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let hCtx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: size * 4, space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        aCtx.setFillColor(ProceduralMaterials.cgColor("#B1814C"))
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
                fillA = ProceduralMaterials.cgColor("#5A371B", alpha: rng.range(0.5, 0.88))
                fillH = CGColor(srgbRed: 0.14, green: 0.14, blue: 0.14, alpha: 0.8)
            } else if mode < 0.65 {
                fillA = ProceduralMaterials.cgColor("#D8B181", alpha: rng.range(0.35, 0.72))
                fillH = CGColor(srgbRed: 0.88, green: 0.88, blue: 0.88, alpha: 0.6)
            } else {
                fillA = ProceduralMaterials.cgColor("#9E7043", alpha: rng.range(0.3, 0.65))
                fillH = CGColor(srgbRed: 0.44, green: 0.44, blue: 0.44, alpha: 0.5)
            }
            aCtx.saveGState()
            aCtx.translateBy(x: x, y: y); aCtx.rotate(by: CGFloat(rng.range(0, .pi)))
            aCtx.setFillColor(fillA); aCtx.fillEllipse(in: CGRect(x: -rw / 2, y: -rh / 2, width: rw, height: rh))
            aCtx.restoreGState()
            hCtx.saveGState()
            hCtx.translateBy(x: x, y: y); hCtx.rotate(by: CGFloat(rng.range(0, .pi)))
            hCtx.setFillColor(fillH); hCtx.fillEllipse(in: CGRect(x: -rw / 2, y: -rh / 2, width: rw, height: rh))
            hCtx.restoreGState()
        }
        return (aCtx.makeImage()!, heightToNormal(hCtx.makeImage()!, strength: 2.2))
    }

    private static func makeWoodTextures(size: Int = 512, baseHex: String = "#C59763", grainHex: String = "#744924") -> (albedo: CGImage, normal: CGImage) {
        let cs = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let aCtx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: size * 4, space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let hCtx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: size * 4, space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        aCtx.setFillColor(ProceduralMaterials.cgColor(baseHex))
        aCtx.fill(CGRect(x: 0, y: 0, width: size, height: size))
        hCtx.setFillColor(CGColor(srgbRed: 0.55, green: 0.55, blue: 0.55, alpha: 1))
        hCtx.fill(CGRect(x: 0, y: 0, width: size, height: size))
        var rng = ProceduralMaterials.RNG(seed: 0x300D2026)
        for i in 0..<72 {
            let x = CGFloat(i) / 72.0 * CGFloat(size) + CGFloat(rng.range(-4, 4))
            let lw = CGFloat(rng.range(1.2, 4.2))
            let a = rng.range(0.10, 0.34)
            let p = CGMutablePath()
            p.move(to: CGPoint(x: x, y: 0))
            p.addCurve(
                to: CGPoint(x: x + CGFloat(rng.range(-8, 8)), y: CGFloat(size)),
                control1: CGPoint(x: x + CGFloat(rng.range(-18, 18)), y: CGFloat(size) * 0.33),
                control2: CGPoint(x: x + CGFloat(rng.range(-18, 18)), y: CGFloat(size) * 0.66)
            )
            aCtx.setStrokeColor(ProceduralMaterials.cgColor(i % 4 == 0 ? "#F6DFB8" : grainHex, alpha: a))
            aCtx.setLineWidth(lw); aCtx.addPath(p); aCtx.strokePath()
            hCtx.setStrokeColor(CGColor(srgbRed: i % 4 == 0 ? 0.72 : 0.36, green: i % 4 == 0 ? 0.72 : 0.36, blue: i % 4 == 0 ? 0.72 : 0.36, alpha: a))
            hCtx.setLineWidth(lw); hCtx.addPath(p); hCtx.strokePath()
        }
        return (aCtx.makeImage()!, heightToNormal(hCtx.makeImage()!, strength: 1.5))
    }

    private static func heightToNormal(_ heightImg: CGImage, strength: Float) -> CGImage {
        let w = heightImg.width, h = heightImg.height
        let cs = CGColorSpaceCreateDeviceRGB()
        let srcCtx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        srcCtx.draw(heightImg, in: CGRect(x: 0, y: 0, width: w, height: h))
        let dstCtx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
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

    private static func buildFastenerScene(type: String, lightAngleDeg: Double, colorHex: String, variant: Int = 0) -> SCNScene {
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
        wireBrassMat.diffuse.contents = NSColor(srgbRed: 0.76, green: 0.53, blue: 0.16, alpha: 1)
        wireBrassMat.metalness.contents = 0.98
        wireBrassMat.roughness.contents = 0.14
        wireBrassMat.clearCoat.contents = 0.65
        wireBrassMat.clearCoatRoughness.contents = 0.06
        wireBrassMat.normal.contents = getBrushedWireNormalMap()
        wireBrassMat.normal.intensity = 0.16

        let nailSteelMat = SCNMaterial()
        nailSteelMat.lightingModel = .physicallyBased
        nailSteelMat.diffuse.contents = NSColor(srgbRed: 0.48, green: 0.50, blue: 0.54, alpha: 1)
        nailSteelMat.metalness.contents = 0.78
        nailSteelMat.roughness.contents = 0.44
        nailSteelMat.clearCoat.contents = 0.0
        nailSteelMat.normal.contents = getCapNormalMap()
        nailSteelMat.normal.intensity = 0.48

        // Organic deterministic 3D insertion lean variants anchored at paper-pierce pivot (0,0,0)
        let pinTilts: [(Float, Float)] = [
            (-0.22,  0.20),
            (-0.26, -0.24),
            (-0.10,  0.08),
            ( 0.16, -0.28),
        ]
        let tilt = pinTilts[((variant % 4) + 4) % 4]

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
            let head = SCNNode(geometry: buildLatheGeometry(profile: prof, segments: 96))
            head.geometry?.materials = [brassMat]
            head.eulerAngles.x = .pi * 0.5
            head.position = SCNVector3(0, 0, 0.24)
            head.castsShadow = true
            holder.addChildNode(head)
            holder.eulerAngles = SCNVector3(tilt.0, tilt.1, 0)

        case "corkPin":
            let cork = makeCorkTextures()
            let corkMat = SCNMaterial()
            corkMat.lightingModel = .physicallyBased
            corkMat.diffuse.contents = cork.albedo
            corkMat.normal.contents = cork.normal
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
            let wood = makeWoodTextures()
            let woodMat = SCNMaterial()
            woodMat.lightingModel = .physicallyBased
            woodMat.diffuse.contents = wood.albedo
            woodMat.normal.contents = wood.normal
            woodMat.normal.intensity = 0.72
            woodMat.roughness.contents = 0.50
            woodMat.clearCoat.contents = 0.22
            woodMat.clearCoatRoughness.contents = 0.30
            let prof: [(r: Float, y: Float)] = [
                (0.00, 0.00), (0.68, 0.00), (0.74, 0.08), (0.58, 0.16),
                (0.30, 0.30), (0.26, 0.48), (0.40, 0.62), (0.54, 0.72),
                (0.50, 0.82), (0.25, 0.86), (0.00, 0.86),
            ]
            let pin = SCNNode(geometry: buildLatheGeometry(profile: prof, segments: 96))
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
            let tint = (colorHex == "#E8C6C0" || colorHex.isEmpty) ? "#EEE8DC" : colorHex
            let rgb = ProceduralMaterials.parseHex(tint)
            let pearlMat = SCNMaterial()
            pearlMat.lightingModel = .physicallyBased
            pearlMat.diffuse.contents = NSColor(srgbRed: rgb.r, green: rgb.g, blue: rgb.b, alpha: 1)
            pearlMat.metalness.contents = 0.04
            pearlMat.roughness.contents = 0.22
            pearlMat.clearCoat.contents = 0.52
            pearlMat.clearCoatRoughness.contents = 0.14
            let needle = SCNNode(geometry: SCNCylinder(radius: 0.05, height: 0.72))
            needle.geometry?.materials = [steelMat]
            needle.eulerAngles.x = .pi * 0.5
            needle.position = SCNVector3(0, 0, 0.36)
            needle.castsShadow = true
            holder.addChildNode(needle)
            let collar = SCNNode(geometry: SCNTorus(ringRadius: 0.16, pipeRadius: 0.045))
            collar.geometry?.materials = [brassMat]
            collar.eulerAngles.x = .pi * 0.5
            collar.position = SCNVector3(0, 0, 0.44)
            collar.castsShadow = true
            holder.addChildNode(collar)
            let head = SCNNode(geometry: SCNSphere(radius: 0.52))
            (head.geometry as? SCNSphere)?.segmentCount = 96
            head.geometry?.materials = [pearlMat]
            head.position = SCNVector3(0, 0, 0.76)
            head.castsShadow = true
            holder.addChildNode(head)
            holder.eulerAngles = SCNVector3(tilt.0 * 1.15, tilt.1 * 1.15, 0)

        case "fineNail":
            keyIntensity = 420
            let needle = SCNNode(geometry: SCNCylinder(radius: 0.062, height: 0.62))
            needle.geometry?.materials = [nailSteelMat]
            needle.eulerAngles.x = .pi * 0.5
            needle.position = SCNVector3(0, 0, 0.30)
            needle.castsShadow = true
            holder.addChildNode(needle)
            let prof: [(r: Float, y: Float)] = [
                (0.00, 0.00), (0.46, 0.00), (0.49, 0.04), (0.46, 0.10), (0.36, 0.16), (0.20, 0.20), (0.00, 0.21)
            ]
            let head = SCNNode(geometry: buildLatheGeometry(profile: prof, segments: 96))
            head.geometry?.materials = [nailSteelMat]
            head.eulerAngles.x = .pi * 0.5
            head.position = SCNVector3(0, 0, 0.58)
            head.castsShadow = true
            holder.addChildNode(head)
            holder.eulerAngles = SCNVector3(tilt.0 * 1.25, tilt.1 * 1.25, 0)

        case "woodenPeg":
            camFOV = 22
            camPos = SCNVector3(0.25, -0.85, 10.6)
            camTarget = SCNVector3(0, 0, 0.22)
            let wood = makeWoodTextures(baseHex: "#CAA06D", grainHex: "#7A4C24")
            let woodMat = SCNMaterial()
            woodMat.lightingModel = .physicallyBased
            woodMat.diffuse.contents = wood.albedo
            woodMat.normal.contents = wood.normal
            woodMat.normal.intensity = 0.78
            woodMat.roughness.contents = 0.68
            for xSide: Float in [-0.26, 0.26] {
                let jaw = SCNBox(width: 0.42, height: 2.38, length: 0.44, chamferRadius: 0.055)
                jaw.materials = [woodMat]
                let jn = SCNNode(geometry: jaw)
                jn.position = SCNVector3(xSide, 0, 0.26)
                jn.castsShadow = true
                holder.addChildNode(jn)
            }
            let pinBar = SCNNode(geometry: SCNCylinder(radius: 0.10, height: 1.04))
            pinBar.geometry?.materials = [steelMat]
            pinBar.eulerAngles.z = .pi * 0.5
            pinBar.position = SCNVector3(0, 0, 0.30)
            holder.addChildNode(pinBar)
            var helixPts: [SCNVector3] = []
            for i in 0...84 {
                let t = Float(i) / 84.0
                let ang = t * Float.pi * 6.0
                let x = -0.52 + t * 1.04
                let y = cos(ang) * 0.25
                let z = 0.26 + sin(ang) * 0.315
                helixPts.append(SCNVector3(x, y, z))
            }
            let springNode = SCNNode(geometry: buildTubeGeometry(points: helixPts, radius: 0.050, radialSegments: 16))
            springNode.geometry?.materials = [steelMat]
            springNode.castsShadow = true
            holder.addChildNode(springNode)
            let liftRoll: Float = [0.0, 0.07, -0.07, 0.04][variant % 4]
            holder.eulerAngles = SCNVector3(0.05, liftRoll, 0)

        default: // clip (3D brushed-brass wire paperclip with unmistakable depth, overlap & angled perspective!)
            scene.lightingEnvironment.contents = getStudioHDRI()
            scene.lightingEnvironment.intensity = 0.88
            camFOV = 22
            camPos = SCNVector3(1.10, -2.60, 8.0)
            camTarget = SCNVector3(0, 0.04, 0.20)
            keyZ = 3.6
            keyIntensity = 580
            fillIntensity = 55
            shadowRadius = 2.6
            shadowOpacity = 0.54
            let rawPts: [(Float, Float, Float)] = [
                (-0.46,  0.38, 0.08),
                (-0.46, -0.58, 0.08),
                (-0.34, -0.88, 0.11),
                (-0.02, -0.96, 0.15),
                ( 0.30, -0.88, 0.20),
                ( 0.44, -0.58, 0.26),
                ( 0.44,  0.66, 0.38),
                ( 0.34,  0.94, 0.44),
                ( 0.08,  1.02, 0.44),
                (-0.16,  0.94, 0.38),
                (-0.24,  0.68, 0.28),
                (-0.24, -0.34, 0.16),
                (-0.16, -0.56, 0.14),
                ( 0.02, -0.60, 0.12),
                ( 0.18, -0.54, 0.16),
                ( 0.22, -0.32, 0.23),
                ( 0.22,  0.46, 0.34),
            ]
            var smooth: [SCNVector3] = []
            func interp(_ a: (Float, Float, Float), _ b: (Float, Float, Float), _ c: (Float, Float, Float), _ d: (Float, Float, Float), _ t: Float) -> SCNVector3 {
                let t2 = t * t, t3 = t2 * t
                func cat(_ p0: Float, _ p1: Float, _ p2: Float, _ p3: Float) -> Float {
                    0.5 * ((2 * p1) + (-p0 + p2) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t2 + (-p0 + 3 * p1 - 3 * p2 + p3) * t3)
                }
                return SCNVector3(cat(a.0, b.0, c.0, d.0), cat(a.1, b.1, c.1, d.1), cat(a.2, b.2, c.2, d.2))
            }
            for i in 0..<(rawPts.count - 1) {
                let p0 = rawPts[max(0, i - 1)]
                let p1 = rawPts[i]
                let p2 = rawPts[i + 1]
                let p3 = rawPts[min(rawPts.count - 1, i + 2)]
                for s in 0..<8 {
                    smooth.append(interp(p0, p1, p2, p3, Float(s) / 8.0))
                }
            }
            if let last = rawPts.last { smooth.append(SCNVector3(last.0, last.1, last.2)) }
            let wireNode = SCNNode(geometry: buildTubeGeometry(points: smooth, radius: 0.095, radialSegments: 24))
            wireNode.geometry?.materials = [wireBrassMat]
            wireNode.castsShadow = true
            holder.addChildNode(wireNode)
            let liftRoll: Float = [0.0, 0.08, -0.07, -0.04][variant % 4]
            holder.eulerAngles = SCNVector3(0.06, liftRoll, 0)
        }

        // Shadow catcher plane right at paper surface (pure white diffuse = strictly alpha 0 where unshadowed!)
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

        // Key light rotated cleanly to match doc.photowall.lightAngle!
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

        // Subtle cool grazing rim fill for separation on darker metals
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

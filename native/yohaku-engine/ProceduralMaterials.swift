import Foundation
import CoreGraphics
import CoreImage
import CoreText
import AppKit

enum ProceduralMaterials {

    // MARK: - Deterministic PRNG (matches TypeScript mulberry32)

    struct RNG {
        var state: UInt32
        init(seed: UInt32) { self.state = seed }
        mutating func next() -> Double {
            state &+= 0x6D2B79F5
            var t = state
            t = (t ^ (t >> 15)) &* (1 | t)
            t = (t ^ ((t &+ (t ^ (t >> 7)) &* (61 | t))))
            t = t ^ (t >> 14)
            return Double(t) / 4294967296.0
        }
        mutating func range(_ lo: Double, _ hi: Double) -> Double {
            lo + next() * (hi - lo)
        }
    }

    // MARK: - Color Helpers

    static func parseHex(_ hex: String, alpha: CGFloat = 1.0) -> (r: CGFloat, g: CGFloat, b: CGFloat, a: CGFloat) {
        var s = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("#") { s.removeFirst() }
        if s.count == 3 {
            s = s.map { "\($0)\($0)" }.joined()
        }
        guard s.count == 6, let val = UInt32(s, radix: 16) else {
            return (0.94, 0.92, 0.88, alpha)
        }
        return (
            CGFloat((val >> 16) & 0xFF) / 255.0,
            CGFloat((val >> 8) & 0xFF) / 255.0,
            CGFloat(val & 0xFF) / 255.0,
            alpha
        )
    }

    static func cgColor(_ hex: String, alpha: CGFloat = 1.0) -> CGColor {
        let c = parseHex(hex, alpha: alpha)
        let cs = CGColorSpace(name: CGColorSpace.displayP3) ?? CGColorSpaceCreateDeviceRGB()
        return CGColor(colorSpace: cs, components: [c.r, c.g, c.b, c.a])!
    }

    static func makeTopDownContext(width: Int, height: Int) -> CGContext? {
        let cs = CGColorSpace(name: CGColorSpace.displayP3) ?? CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: max(1, width),
            height: max(1, height),
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        ctx.interpolationQuality = .high
        ctx.setShouldAntialias(true)
        ctx.setAllowsAntialiasing(true)
        // Flip to top-left origin Y-down to match Canvas 2D 1:1
        ctx.translateBy(x: 0, y: CGFloat(height))
        ctx.scaleBy(x: 1, y: -1)
        return ctx
    }

    static func makeTopDownBitmapBytes(width: Int, height: Int) -> (CGContext, UnsafeMutablePointer<UInt8>)? {
        let w = max(1, width)
        let h = max(1, height)
        let cs = CGColorSpace(name: CGColorSpace.displayP3) ?? CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: w,
            height: h,
            bitsPerComponent: 8,
            bytesPerRow: w * 4,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ), let data = ctx.data?.assumingMemoryBound(to: UInt8.self) else {
            return nil
        }
        return (ctx, data)
    }

    // MARK: - Frame Padding (exact match to shared/layoutEngine.ts)

    static func framePaddingRatios(frame: String, borderScale: Double) -> (top: Double, right: Double, bottom: Double, left: Double) {
        let s = max(0.3, min(2.2, borderScale))
        switch frame {
        case "borderless": return (0, 0, 0, 0)
        case "galleryMat": return (0.065 * s, 0.065 * s, 0.075 * s, 0.065 * s)
        case "polaroid":   return (0.055 * s, 0.055 * s, 0.215 * s, 0.055 * s)
        case "wood":       return (0.055 * s, 0.055 * s, 0.055 * s, 0.055 * s)
        case "deckle":     return (0.048 * s, 0.048 * s, 0.048 * s, 0.048 * s)
        case "postcard":
            let a = 0.062 * max(0.72, s)
            return (a,a,a,a)
        case "stamp":      return (0.072 * s, 0.072 * s, 0.072 * s, 0.072 * s)
        case "metal":      return (0.030 * s, 0.030 * s, 0.030 * s, 0.030 * s)
        default:           return (0, 0, 0, 0)
        }
    }

    static func computeInnerPhotoRect(outerW: Double, outerH: Double, frame: String, borderScale: Double) -> CGRect {
        let pad = framePaddingRatios(frame: frame, borderScale: borderScale)
        // Solve outerW = innerW + s*(L+R), outerH = innerH + s*(T+B) where s = min(innerW, innerH)
        let lr = pad.left + pad.right
        let tb = pad.top + pad.bottom
        if lr == 0 && tb == 0 {
            return CGRect(x: 0, y: 0, width: outerW, height: outerH)
        }
        // Estimate s assuming shorter side drives padding
        let shortEst: Double
        if outerW / (1 + lr) <= outerH / (1 + tb) {
            shortEst = outerW / (1 + lr)
        } else {
            shortEst = outerH / (1 + tb)
        }
        let pl = shortEst * pad.left
        let pr = shortEst * pad.right
        let pt = shortEst * pad.top
        let pb = shortEst * pad.bottom
        return CGRect(
            x: pl,
            y: pt,
            width: max(4, outerW - pl - pr),
            height: max(4, outerH - pt - pb)
        )
    }

    // MARK: - World-Space Seamless Surface Texture Generator (zero tile seams!)

    static func renderSurfaceTile(
        surface: String,
        tintHex: String,
        strength: Double,
        vignette: Double,
        tileRect: RenderCanvasRect,
        fullWidth: Double,
        fullHeight: Double,
        exportScale: Double
    ) -> CGImage? {
        let tw = max(1, Int(round(tileRect.width)))
        let th = max(1, Int(round(tileRect.height)))
        guard let ctx = makeTopDownContext(width: tw, height: th) else { return nil }

        let base = parseHex(tintHex)
        ctx.setFillColor(cgColor(tintHex))
        ctx.fill(CGRect(x: 0, y: 0, width: tw, height: th))

        // Generate a seamless 512x512 procedural grain tile matching client textures.ts
        let patSize = 512
        if strength > 0.01, let (pCtx, _) = makeTopDownBitmapBytes(width: patSize, height: patSize) {
            // Each tile runs in a different process. Swift hashValue is randomized per
            // process, so use layoutEngine.hashString's UTF-16 seed for every tile.
            let surfaceSeed = surface.utf16.reduce(UInt32(2166136261)) { ($0 ^ UInt32($1)) &* 16777619 }
            var rng = RNG(seed: 0x594F4841 ^ surfaceSeed)
            pCtx.clear(CGRect(x: 0, y: 0, width: patSize, height: patSize))
            let str = CGFloat(max(0, min(1, strength)))

            switch surface {
            case "warmFelt", "sageFelt":
                // Subtle mottled wool felt cloud + thousands of soft fine fibers
                for _ in 0..<2400 {
                    let x = CGFloat(rng.next() * Double(patSize))
                    let y = CGFloat(rng.next() * Double(patSize))
                    let len = CGFloat(rng.range(4, 15))
                    let ang = CGFloat(rng.range(0, .pi * 2))
                    let bright = rng.next() > 0.48
                    let alpha = CGFloat(rng.range(0.03, 0.095)) * str
                    let strokeColor = bright
                        ? CGColor(colorSpace: CGColorSpaceCreateDeviceRGB(), components: [1, 0.99, 0.96, alpha])!
                        : CGColor(colorSpace: CGColorSpaceCreateDeviceRGB(), components: [max(0, base.r - 0.24), max(0, base.g - 0.24), max(0, base.b - 0.23), alpha])!
                    pCtx.setStrokeColor(strokeColor)
                    pCtx.setLineWidth(CGFloat(rng.range(0.55, 1.35)))
                    pCtx.setLineCap(.round)
                    for ox in [-patSize, 0, patSize] {
                        for oy in [-patSize, 0, patSize] {
                            let sx = x + CGFloat(ox), sy = y + CGFloat(oy)
                            if sx > -20 && sx < CGFloat(patSize + 20) && sy > -20 && sy < CGFloat(patSize + 20) {
                                pCtx.beginPath()
                                pCtx.move(to: CGPoint(x: sx, y: sy))
                                pCtx.addQuadCurve(
                                    to: CGPoint(x: sx + cos(ang) * len, y: sy + sin(ang) * len),
                                    control: CGPoint(x: sx + cos(ang + 0.5) * len * 0.5, y: sy + sin(ang + 0.5) * len * 0.5)
                                )
                                pCtx.strokePath()
                            }
                        }
                    }
                }
                // Micro specks
                for _ in 0..<1800 {
                    let x = CGFloat(rng.next() * Double(patSize))
                    let y = CGFloat(rng.next() * Double(patSize))
                    let r = CGFloat(rng.range(0.5, 1.4))
                    let dark = rng.next() > 0.45
                    let a = CGFloat(rng.range(0.025, 0.075)) * str
                    pCtx.setFillColor(dark
                        ? CGColor(colorSpace: CGColorSpaceCreateDeviceRGB(), components: [0.18, 0.16, 0.14, a])!
                        : CGColor(colorSpace: CGColorSpaceCreateDeviceRGB(), components: [1, 1, 0.98, a])!)
                    pCtx.fillEllipse(in: CGRect(x: x, y: y, width: r, height: r))
                }

            case "cork":
                // Warm layered organic cork cells
                for _ in 0..<1400 {
                    let x = CGFloat(rng.next() * Double(patSize))
                    let y = CGFloat(rng.next() * Double(patSize))
                    let rw = CGFloat(rng.range(2.5, 11.0))
                    let rh = CGFloat(rng.range(2.0, 8.5))
                    let ang = CGFloat(rng.range(0, .pi))
                    let mode = rng.next()
                    let c: CGColor
                    if mode < 0.36 {
                        c = CGColor(colorSpace: CGColorSpaceCreateDeviceRGB(), components: [0.46, 0.31, 0.17, CGFloat(rng.range(0.07, 0.22)) * str])!
                    } else if mode < 0.72 {
                        c = CGColor(colorSpace: CGColorSpaceCreateDeviceRGB(), components: [0.95, 0.85, 0.69, CGFloat(rng.range(0.07, 0.20)) * str])!
                    } else {
                        c = CGColor(colorSpace: CGColorSpaceCreateDeviceRGB(), components: [0.30, 0.18, 0.09, CGFloat(rng.range(0.06, 0.18)) * str])!
                    }
                    pCtx.saveGState()
                    pCtx.translateBy(x: x, y: y)
                    pCtx.rotate(by: ang)
                    pCtx.setFillColor(c)
                    pCtx.fillEllipse(in: CGRect(x: -rw * 0.5, y: -rh * 0.5, width: rw, height: rh))
                    pCtx.restoreGState()
                }

            case "kraft":
                // Natural kraft paper fibers + faint warm mottling
                for _ in 0..<3200 {
                    let x = CGFloat(rng.next() * Double(patSize))
                    let y = CGFloat(rng.next() * Double(patSize))
                    let len = CGFloat(rng.range(2.0, 12.0))
                    let ang = CGFloat(rng.range(-0.35, 0.35) + (rng.next() > 0.7 ? .pi * 0.5 : 0))
                    let dark = rng.next() > 0.38
                    let a = CGFloat(rng.range(0.025, 0.10)) * str
                    pCtx.setStrokeColor(dark
                        ? CGColor(colorSpace: CGColorSpaceCreateDeviceRGB(), components: [0.36, 0.25, 0.15, a])!
                        : CGColor(colorSpace: CGColorSpaceCreateDeviceRGB(), components: [0.98, 0.94, 0.86, a * 0.8])!)
                    pCtx.setLineWidth(CGFloat(rng.range(0.4, 1.0)))
                    pCtx.beginPath()
                    pCtx.move(to: CGPoint(x: x, y: y))
                    pCtx.addLine(to: CGPoint(x: x + cos(ang) * len, y: y + sin(ang) * len))
                    pCtx.strokePath()
                }
                for _ in 0..<420 {
                    let x = CGFloat(rng.next() * Double(patSize))
                    let y = CGFloat(rng.next() * Double(patSize))
                    let r = CGFloat(rng.range(0.6, 2.0))
                    pCtx.setFillColor(CGColor(colorSpace: CGColorSpaceCreateDeviceRGB(), components: [0.28, 0.19, 0.12, CGFloat(rng.range(0.05, 0.16)) * str])!)
                    pCtx.fillEllipse(in: CGRect(x: x, y: y, width: r, height: r))
                }

            case "washi":
                // Luminous mulberry long fibers suspended in cream paper
                for _ in 0..<1100 {
                    let x = CGFloat(rng.next() * Double(patSize))
                    let y = CGFloat(rng.next() * Double(patSize))
                    let len = CGFloat(rng.range(10, 44))
                    let ang = CGFloat(rng.range(0, .pi * 2))
                    let a = CGFloat(rng.range(0.03, 0.085)) * str
                    let light = rng.next() > 0.35
                    pCtx.setStrokeColor(light
                        ? CGColor(colorSpace: CGColorSpaceCreateDeviceRGB(), components: [1.0, 0.99, 0.96, a * 1.4])!
                        : CGColor(colorSpace: CGColorSpaceCreateDeviceRGB(), components: [0.68, 0.62, 0.54, a * 0.7])!)
                    pCtx.setLineWidth(CGFloat(rng.range(0.45, 1.15)))
                    pCtx.beginPath()
                    pCtx.move(to: CGPoint(x: x, y: y))
                    pCtx.addQuadCurve(
                        to: CGPoint(x: x + cos(ang) * len, y: y + sin(ang) * len),
                        control: CGPoint(x: x + cos(ang + 0.6) * len * 0.48, y: y + sin(ang + 0.6) * len * 0.48)
                    )
                    pCtx.strokePath()
                }
                for _ in 0..<1200 {
                    let x = CGFloat(rng.next() * Double(patSize))
                    let y = CGFloat(rng.next() * Double(patSize))
                    let r = CGFloat(rng.range(0.6, 1.6))
                    pCtx.setFillColor(CGColor(colorSpace: CGColorSpaceCreateDeviceRGB(), components: [0.45, 0.41, 0.36, CGFloat(rng.range(0.015, 0.045)) * str])!)
                    pCtx.fillEllipse(in: CGRect(x: x, y: y, width: r, height: r))
                }

            case "linen":
                // Crisp Japanese woven warp & weft threads
                let step = 4
                for y in stride(from: 0, to: patSize, by: step) {
                    let jitter = CGFloat(rng.range(-0.02, 0.025))
                    let a = max(0.01, (0.055 + jitter)) * str
                    pCtx.setFillColor(rng.next() > 0.5
                        ? CGColor(colorSpace: CGColorSpaceCreateDeviceRGB(), components: [0.22, 0.19, 0.15, a])!
                        : CGColor(colorSpace: CGColorSpaceCreateDeviceRGB(), components: [1.0, 0.99, 0.97, a * 1.15])!)
                    pCtx.fill(CGRect(x: 0, y: CGFloat(y), width: CGFloat(patSize), height: 1.5))
                }
                for x in stride(from: 0, to: patSize, by: step) {
                    let jitter = CGFloat(rng.range(-0.02, 0.025))
                    let a = max(0.01, (0.055 + jitter)) * str
                    pCtx.setFillColor(rng.next() > 0.5
                        ? CGColor(colorSpace: CGColorSpaceCreateDeviceRGB(), components: [0.22, 0.19, 0.15, a])!
                        : CGColor(colorSpace: CGColorSpaceCreateDeviceRGB(), components: [1.0, 0.99, 0.97, a * 1.15])!)
                    pCtx.fill(CGRect(x: CGFloat(x), y: 0, width: 1.5, height: CGFloat(patSize)))
                }

            default: // "plaster"
                for _ in 0..<2800 {
                    let x = CGFloat(rng.next() * Double(patSize))
                    let y = CGFloat(rng.next() * Double(patSize))
                    let r = CGFloat(rng.range(0.6, 2.2))
                    let a = CGFloat(rng.range(0.015, 0.05)) * str
                    pCtx.setFillColor(rng.next() > 0.45
                        ? CGColor(colorSpace: CGColorSpaceCreateDeviceRGB(), components: [0.25, 0.23, 0.21, a])!
                        : CGColor(colorSpace: CGColorSpaceCreateDeviceRGB(), components: [1.0, 1.0, 0.98, a])!)
                    pCtx.fillEllipse(in: CGRect(x: x, y: y, width: r, height: r))
                }
            }

            if let patImg = pCtx.makeImage() {
                // World-space locked tiling — ZERO seams across arbitrary tiles!
                let tileWorldSize = 320.0 * exportScale
                let startCol = Int(floor(tileRect.x / tileWorldSize))
                let endCol = Int(ceil((tileRect.x + tileRect.width) / tileWorldSize))
                let startRow = Int(floor(tileRect.y / tileWorldSize))
                let endRow = Int(ceil((tileRect.y + tileRect.height) / tileWorldSize))
                for r in startRow...endRow {
                    for c in startCol...endCol {
                        let dx = Double(c) * tileWorldSize - tileRect.x
                        let dy = Double(r) * tileWorldSize - tileRect.y
                        ctx.draw(patImg, in: CGRect(x: dx, y: dy, width: tileWorldSize, height: tileWorldSize))
                    }
                }
            }
        }

        // Gallery skylight vignette (in world coordinates!)
        if vignette > 0.01 {
            let cx = fullWidth * 0.5 - tileRect.x
            let cy = fullHeight * 0.45 - tileRect.y
            let outerR = hypot(fullWidth, fullHeight) * 0.62
            let innerR = min(fullWidth, fullHeight) * 0.22
            let cs = CGColorSpace(name: CGColorSpace.displayP3) ?? CGColorSpaceCreateDeviceRGB()
            let colors = [
                CGColor(colorSpace: cs, components: [1, 0.98, 0.94, CGFloat(vignette * 0.08)])!,
                CGColor(colorSpace: cs, components: [0.16, 0.13, 0.10, 0.0])!,
                CGColor(colorSpace: cs, components: [0.14, 0.11, 0.08, CGFloat(vignette * 0.34)])!,
            ] as CFArray
            let locs: [CGFloat] = [0, 0.48, 1.0]
            if let grad = CGGradient(colorsSpace: cs, colors: colors, locations: locs) {
                ctx.drawRadialGradient(
                    grad,
                    startCenter: CGPoint(x: cx, y: cy),
                    startRadius: CGFloat(innerR),
                    endCenter: CGPoint(x: fullWidth * 0.5 - tileRect.x, y: fullHeight * 0.5 - tileRect.y),
                    endRadius: CGFloat(outerR),
                    options: [.drawsAfterEndLocation, .drawsBeforeStartLocation]
                )
            }
        }

        return ctx.makeImage()
    }

    // MARK: - Torn Deckle Paper Path (deterministic per photo seed!)

    // Clockwise local edge coordinates, matching wallMaterials.ts at any export scale.
    static func paperPath(_ rect: CGRect, frame: String, seed: UInt32) -> CGPath {
        let w = rect.width, h = rect.height, short = min(w,h)
        guard frame == "deckle" || frame == "stamp" else {
            let r = frame == "galleryMat" || frame == "polaroid" ? short * 0.006 : 0
            return CGPath(roundedRect: rect, cornerWidth: r, cornerHeight: r, transform: nil)
        }
        var rng = RNG(seed: seed ^ 0xDECA1E)
        let path = CGMutablePath()
        path.move(to: rect.origin)
        for side in 0..<4 {
            let len = side % 2 == 0 ? w : h
            func point(_ u: CGFloat, _ v: CGFloat) -> CGPoint {
                switch side {
                case 0: return CGPoint(x: rect.minX + u, y: rect.minY + v)
                case 1: return CGPoint(x: rect.maxX - v, y: rect.minY + u)
                case 2: return CGPoint(x: rect.maxX - u, y: rect.maxY - v)
                default: return CGPoint(x: rect.minX + v, y: rect.maxY - u)
                }
            }
            if frame == "stamp" {
                let count = max(4, Int(round(len / (short * 0.049))))
                let step = len / CGFloat(count), r = step * 0.298
                for i in 0..<count {
                    let x = (CGFloat(i) + 0.5) * step
                    path.addLine(to: point(x - r, 0))
                    path.addCurve(to: point(x + r, 0), control1: point(x - r, 1.29 * r), control2: point(x + r, 1.29 * r))
                }
            } else {
                let n = min(420, Int(ceil(len / short * 135)))
                var drift = 0.0
                for i in 1..<n {
                    drift = drift * 0.83 + rng.range(-0.003, 0.003)
                    let u = (CGFloat(i) + CGFloat(rng.next()) * 0.58) * len / CGFloat(n)
                    path.addLine(to: point(u, CGFloat(drift + rng.range(-0.003, 0.003)) * short))
                }
            }
            path.addLine(to: point(len, 0))
        }
        path.closeSubpath()
        return path
    }

    private static func ramp(_ ctx: CGContext, _ start: CGPoint, _ end: CGPoint, _ hex: [String]) {
        let colors = hex.map { col -> CGColor in
            let a = col.count == 9 ? CGFloat(Int(col.suffix(2), radix: 16) ?? 255) / 255 : 1
            return cgColor(String(col.prefix(7)), alpha: a)
        }
        guard let g = CGGradient(colorsSpace: ctx.colorSpace, colors: colors as CFArray, locations: nil) else { return }
        ctx.drawLinearGradient(g, start: start, end: end, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }

    static func drawMoulding(_ ctx: CGContext, rect: CGRect, breadth b: CGFloat, metal: Bool, seed: UInt32, angle: Double) {
        var rng = RNG(seed: seed ^ 0x700D)
        ctx.saveGState()
        ctx.translateBy(x: rect.minX, y: rect.minY)
        for i in 0..<4 {
            let len = i % 2 == 0 ? rect.width : rect.height
            let incidence = CGFloat(sin(angle - Double(i) * .pi / 2))
            ctx.saveGState()
            ctx.beginPath()
            ctx.addLines(between: [.zero, CGPoint(x:len,y:0), CGPoint(x:len-b,y:b), CGPoint(x:b,y:b)])
            ctx.closePath()
            ctx.clip()
            ramp(ctx, .zero, CGPoint(x:0,y:b), metal
                 ? ["#76634d","#fff7df","#caba99","#ae9a79","#e1d2b6","#fffbe9","#877659","#544737"]
                 : ["#8b6140","#f4d4a6","#d0a373","#c49360","#c3986a","#b48659","#e1b782","#755030"])
            if metal {
                ramp(ctx, .zero, CGPoint(x:len,y:b), ["#39251045","#fff9de44","#fffbea08","#fffdea99","#fffdea11","#32211347","#fff7db55"])
            }
            for j in 0..<19 {
                let y = CGFloat(rng.next()) * b
                let bend = metal ? 0 : CGFloat(rng.range(-0.24,0.24)) * b
                ctx.setStrokeColor(j % 3 == 0 ? cgColor("#ffefd6",alpha:0.28) : cgColor("#5c3518",alpha:0.16))
                ctx.setLineWidth(b * CGFloat(rng.range(0.011,0.046)))
                ctx.move(to: CGPoint(x:0,y:y))
                ctx.addCurve(to: CGPoint(x:len,y:y+bend), control1: CGPoint(x:len*0.36,y:y+bend), control2: CGPoint(x:len*0.64,y:y-bend))
                ctx.strokePath()
            }
            ctx.setFillColor(incidence > 0 ? cgColor("#fff4d7",alpha:0.13*incidence) : cgColor("#3d2816",alpha: -0.23*incidence))
            ctx.fill(CGRect(x:0,y:0,width:len,height:b))
            ctx.restoreGState()
            ctx.setStrokeColor(cgColor("#503622",alpha:0.51))
            ctx.setLineWidth(b * 0.047)
            ctx.move(to: .zero)
            ctx.addLine(to: CGPoint(x:b,y:b))
            ctx.strokePath()
            ctx.translateBy(x:len,y:0)
            ctx.rotate(by: .pi / 2)
        }
        ctx.restoreGState()
    }

    // MARK: - Draw Frame Background (Shadow + Paper/Wood/Metal Backing)

    static func drawFrameBacking(
        ctx: CGContext,
        outerRect: CGRect,
        innerRect: CGRect,
        frame: String,
        frameColorHex: String,
        lift: String? = nil,
        shadowElevation: Double,
        shadowStrength: Double,
        shadowSoftness: Double,
        shadowWarmth: Double,
        lightAngleDeg: Double,
        decorSeed: UInt32,
        scale: CGFloat,
        asset: RenderPhotoAsset?,
        showPolaroidCaption: Bool,
        showDateInCaption: Bool,
        captionOverride: String?,
        showCameraInCaption: Bool
    ) {
        let ang = lightAngleDeg * .pi / 180.0
        let dx = CGFloat(cos(ang))
        let dy = CGFloat(sin(ang))
        let rigid = frame == "wood" || frame == "metal"
        let relief: CGFloat = rigid ? 1 : ((frame == "galleryMat" || frame == "polaroid") ? 0.74 : 0.48)
        let extent = min(outerRect.width,outerRect.height)
        let mount = rigid ? "natural" : lift=="mix" ? ["flat","curl","natural"][Int(decorSeed%3)] : lift
        let elev = (mount=="flat" ? 0.14 : 1)*CGFloat(max(0, shadowElevation))*relief*min(1.4,max(0.63,extent/(156*scale)))
        let soft = CGFloat(max(0.25, shadowSoftness))
        let warmth = CGFloat(max(0, min(1, shadowWarmth)))

        let sr = 0.14 + 0.08 * warmth
        let sg = 0.13 + 0.04 * warmth
        let sb = 0.12 - 0.02 * warmth
        let cs = CGColorSpace(name: CGColorSpace.displayP3) ?? CGColorSpaceCreateDeviceRGB()

        if mount=="curl" && elev>0.02 {
            ctx.saveGState()
            ctx.translateBy(x:outerRect.minX,y:outerRect.minY)
            let w=outerRect.width,h=outerRect.height
            ctx.setShadow(offset:CGSize(width:0,height: -extent*0.057*min(1,elev)),blur:extent*0.044*soft,color:CGColor(colorSpace:cs,components:[0.19,0.13,0.09,0.42*CGFloat(shadowStrength)]))
            ctx.setFillColor(cgColor("#635548"))
            ctx.move(to:CGPoint(x:w*0.025,y:h*0.98))
            ctx.addQuadCurve(to:CGPoint(x:w*0.975,y:h*0.98),control:CGPoint(x:w*0.5,y:h*0.81))
            ctx.addLine(to:CGPoint(x:w*0.96,y:h*0.8))
            ctx.addLine(to:CGPoint(x:w*0.04,y:h*0.8))
            ctx.fillPath()
            ctx.restoreGState()
        }
        let path = paperPath(outerRect, frame: frame, seed: decorSeed)
        let drawShadowShape: (CGContext) -> Void = { c in
            c.addPath(path)
            c.fillPath()
        }

        // Dual-layer physically inspired shadow (contact AO + soft directional key shadow)
        if elev > 0.02 {
            // 1. Directional soft key shadow
            ctx.saveGState()
            let keyColor = CGColor(colorSpace: cs, components: [sr, sg, sb, min(0.32, 0.17 * elev + 0.04) * CGFloat(shadowStrength)])!
            ctx.setShadow(
                offset: CGSize(width: dx * 9.0 * scale * elev, height: -dy * 11.0 * scale * elev),
                blur: 22.0 * scale * elev * soft,
                color: keyColor
            )
            ctx.setFillColor(cgColor(frameColorHex))
            drawShadowShape(ctx)
            ctx.restoreGState()

            // 2. Crisp contact ambient occlusion shadow
            ctx.saveGState()
            let aoColor = CGColor(colorSpace: cs, components: [sr, sg, sb, min(0.35, 0.20 * elev) * CGFloat(shadowStrength)])!
            ctx.setShadow(
                offset: CGSize(width: dx * 1.5 * scale * elev, height: -dy * 2.2 * scale * elev),
                blur: 4.0 * scale * max(0.6, soft * 0.6),
                color: aoColor
            )
            ctx.setFillColor(cgColor(frameColorHex))
            drawShadowShape(ctx)
            ctx.restoreGState()
            let edge = extent * (rigid ? 0.011 : 0.0038)
            ctx.saveGState()
            ctx.translateBy(x:dx*edge,y:dy*edge)
            ctx.setFillColor(cgColor(rigid ? "#624931" : "#a59987"))
            drawShadowShape(ctx)
            ctx.restoreGState()
        }

        if frame != "borderless" {
            let short = min(outerRect.width, outerRect.height)
            let inset = innerRect.minX - outerRect.minX
            ctx.saveGState()
            ctx.setFillColor(cgColor(frameColorHex))
            ctx.addPath(path)
            ctx.fillPath()
            ctx.addPath(path)
            ctx.clip()
            ramp(ctx, outerRect.origin, CGPoint(x: outerRect.minX + outerRect.width * 0.65, y: outerRect.maxY),
                 ["#fffefa52","#fffcf300","#94795716"])
            ctx.setLineWidth(short * 0.004)
            ctx.setStrokeColor(cgColor("#71563b", alpha: 0.23))
            ctx.addPath(path)
            ctx.strokePath()
            if frame == "wood" || frame == "metal" {
                drawMoulding(ctx, rect: outerRect, breadth: inset * (frame == "wood" ? 0.66 : 0.97),
                             metal: frame == "metal", seed: decorSeed, angle: ang)
            } else if frame == "stamp" {
                ctx.setStrokeColor(cgColor("#927656", alpha: 0.42))
                ctx.setLineWidth(short * 0.002)
                ctx.stroke(outerRect.insetBy(dx: inset * 0.7, dy: inset * 0.7))
            } else if frame == "deckle" {
                ctx.setLineWidth(short * 0.008)
                ctx.setStrokeColor(cgColor("#ffffff", alpha: 0.53))
                ctx.addPath(path)
                ctx.strokePath()
            }
            var fibre = RNG(seed: decorSeed ^ 0x117b)
            ctx.saveGState()
            ctx.addRect(outerRect)
            ctx.addRect(innerRect)
            ctx.clip(using:.evenOdd)
            for i in 0..<112 {
                let x = outerRect.minX + CGFloat(fibre.next())*outerRect.width
                let top = i%2 == 1
                let y = CGFloat(fibre.next()) * (top ? innerRect.minY-outerRect.minY : outerRect.maxY-innerRect.maxY) + (top ? outerRect.minY : innerRect.maxY)
                ctx.setStrokeColor(i%3 == 0 ? cgColor("#fffdfa",alpha:0.77) : cgColor("#684f32",alpha:0.13))
                ctx.setLineWidth(short*CGFloat(fibre.range(0.00055,0.0014)))
                ctx.move(to:CGPoint(x:x,y:y))
                let endX=x+short*CGFloat(fibre.range(0,0.023))
                ctx.addLine(to:CGPoint(x:endX,y:y+short*CGFloat(fibre.range(-0.006,0.006))))
                ctx.strokePath()
            }
            ctx.restoreGState()
            let lip = min(inset * 0.18, short * (frame == "galleryMat" ? 0.009 : 0.004))
            ctx.setLineWidth(lip)
            ctx.addRect(innerRect.insetBy(dx: -lip / 2, dy: -lip / 2))
            ctx.replacePathWithStrokedPath()
            ctx.clip()
            ramp(ctx, outerRect.origin, CGPoint(x: outerRect.maxX,y: outerRect.maxY), ["#422d1e65","#8d77543a","#ffffffdf"])
            ctx.restoreGState()
        }

        // Polaroid chin caption (subtle date + camera)
        if frame == "polaroid" {
            // Subtle recessed instant-film window shadow & bottom-right bevel highlight
            ctx.saveGState()
            let polShort = min(outerRect.width, outerRect.height)
            let winBorder = max(0.8, polShort * 0.006)
            ctx.setLineWidth(winBorder)
            ctx.setStrokeColor(cgColor("#3A2E22", alpha: 0.20))
            ctx.move(to: CGPoint(x: innerRect.minX, y: innerRect.maxY))
            ctx.addLine(to: CGPoint(x: innerRect.minX, y: innerRect.minY))
            ctx.addLine(to: CGPoint(x: innerRect.maxX, y: innerRect.minY))
            ctx.strokePath()
            ctx.setStrokeColor(cgColor("#FFFFFF", alpha: 0.72))
            ctx.move(to: CGPoint(x: innerRect.maxX, y: innerRect.minY))
            ctx.addLine(to: CGPoint(x: innerRect.maxX, y: innerRect.maxY))
            ctx.addLine(to: CGPoint(x: innerRect.minX, y: innerRect.maxY))
            ctx.strokePath()
            ctx.restoreGState()

            var line = showPolaroidCaption ? (captionOverride ?? "") : ""
            if line.isEmpty, let a = asset {
                var parts: [String] = []
                if showDateInCaption, let dt = a.dateTaken, dt.count >= 10 {
                    let clean = String(dt.prefix(10)).replacingOccurrences(of: ":", with: ".")
                    parts.append(clean)
                }
                if showCameraInCaption, let cam = a.cameraModel, !cam.isEmpty {
                    let shortCam = cam
                        .replacingOccurrences(of: " by Leica", with: " · Leica")
                        .replacingOccurrences(of: "FC8482", with: "DJI Mini")
                    parts.append(shortCam)
                }
                line = parts.joined(separator: "   ")
            }
            if !line.isEmpty {
                let chinTop = innerRect.maxY
                let chinH = outerRect.maxY - chinTop
                let fontSize = min(chinH * 0.24, outerRect.width * 0.036, innerRect.width / max(1, CGFloat(line.count) * 0.72))
                if fontSize >= 3 {
                    drawTopDownText(
                        ctx: ctx,
                        text: line,
                        center: CGPoint(x: outerRect.midX, y: chinTop + chinH * 0.48),
                        fontName: "HiraginoSans-W3",
                        fontSize: fontSize,
                        color: cgColor("#6B635A", alpha: 0.78),
                        tracking: fontSize * 0.08,
                        align: .center
                    )
                }
            }
        }
    }

    // MARK: - Draw Fasteners (OVER photo & frame, casting crisp micro-shadows!)

    static func drawFastener(
        ctx: CGContext,
        outerRect: CGRect,
        innerRect: CGRect,
        fastener: String,
        colorHex: String,
        tapeVariant: Int,
        lightAngleDeg: Double,
        decorSeed: UInt32,
        scale: CGFloat,
        usePbr3D: Bool = false
    ) {
        if fastener == "none" { return }
        var rng = RNG(seed: decorSeed ^ 0xFA57E4)
        let ang = lightAngleDeg * .pi / 180.0
        let dx = CGFloat(cos(ang))
        let dy = CGFloat(sin(ang))
        let shortSide = min(outerRect.width, outerRect.height)
        let cs = CGColorSpace(name: CGColorSpace.displayP3) ?? CGColorSpaceCreateDeviceRGB()

        switch fastener {
        case "washiTape":
            let tapeW = shortSide * CGFloat(rng.range(0.30, 0.40))
            let tapeH = max(5 * scale, shortSide * 0.082)
            if tapeVariant % 3 == 0 {
                // Single top-center strip slightly tilted
                drawTapeStrip(
                    ctx: ctx,
                    center: CGPoint(x: outerRect.midX + CGFloat(rng.range(-0.04, 0.04)) * outerRect.width, y: outerRect.minY + tapeH * 0.12),
                    width: tapeW * 1.18,
                    height: tapeH,
                    angleDeg: CGFloat(rng.range(-7, 7)),
                    colorHex: colorHex,
                    frosted: false,
                    seed: decorSeed
                )
            } else if tapeVariant % 3 == 1 {
                // Twin diagonal corner tapes (classic Japanese scrapbook!)
                drawTapeStrip(
                    ctx: ctx,
                    center: CGPoint(x: outerRect.minX + shortSide * 0.06, y: outerRect.minY + shortSide * 0.05),
                    width: tapeW * 0.92,
                    height: tapeH * 0.88,
                    angleDeg: CGFloat(-42 + rng.range(-6, 6)),
                    colorHex: colorHex,
                    frosted: false,
                    seed: decorSeed &+ 11
                )
                drawTapeStrip(
                    ctx: ctx,
                    center: CGPoint(x: outerRect.maxX - shortSide * 0.06, y: outerRect.minY + shortSide * 0.05),
                    width: tapeW * 0.88,
                    height: tapeH * 0.88,
                    angleDeg: CGFloat(41 + rng.range(-6, 6)),
                    colorHex: colorHex,
                    frosted: false,
                    seed: decorSeed &+ 23
                )
            } else {
                // Diagonal top-left + bottom-right
                drawTapeStrip(
                    ctx: ctx,
                    center: CGPoint(x: outerRect.minX + shortSide * 0.06, y: outerRect.minY + shortSide * 0.05),
                    width: tapeW * 0.9,
                    height: tapeH * 0.85,
                    angleDeg: CGFloat(-43 + rng.range(-5, 5)),
                    colorHex: colorHex,
                    frosted: false,
                    seed: decorSeed &+ 37
                )
                drawTapeStrip(
                    ctx: ctx,
                    center: CGPoint(x: outerRect.maxX - shortSide * 0.06, y: outerRect.maxY - shortSide * 0.05),
                    width: tapeW * 0.9,
                    height: tapeH * 0.85,
                    angleDeg: CGFloat(-43 + rng.range(-5, 5)),
                    colorHex: colorHex,
                    frosted: false,
                    seed: decorSeed &+ 53
                )
            }

        case "scotchTape":
            let tapeW = shortSide * CGFloat(rng.range(0.32, 0.42))
            let tapeH = max(5 * scale, shortSide * 0.075)
            drawTapeStrip(
                ctx: ctx,
                center: CGPoint(x: outerRect.midX + CGFloat(rng.range(-0.04, 0.04)) * outerRect.width, y: outerRect.minY + tapeH * 0.08),
                width: tapeW,
                height: tapeH,
                angleDeg: CGFloat(rng.range(-9, 9)),
                colorHex: "#F4F2EC",
                frosted: true,
                seed: decorSeed
            )

        case "brassPin", "corkPin", "woodPushPin", "mapPin", "fineNail":
            let radius: CGFloat
            switch fastener {
            case "brassPin": radius = max(3.5*scale,shortSide*0.042)
            case "corkPin": radius = max(3.6*scale,shortSide*0.044)
            case "woodPushPin": radius = max(4*scale,shortSide*0.048)
            case "mapPin": radius = max(2.8*scale,shortSide*0.032)
            default: radius = max(2.2*scale,shortSide*0.024)
            }
            let px = outerRect.midX + CGFloat(rng.range(-0.06,0.06)) * outerRect.width
            let py = outerRect.minY + radius * 1.15
            let variant = Int(decorSeed % 4)
            if usePbr3D, let pbr = PBRStudioRenderer.cachedFastenerCGImage(type: fastener, lightAngle: lightAngleDeg, colorHex: colorHex, size: 384, variant: variant) {
                let s = radius * 3.45
                drawTopDownImage(ctx: ctx, image: pbr, in: CGRect(x: px - s * 0.5, y: py - s * 0.5, width: s, height: s))
                break
            }
            ctx.saveGState()
            ctx.translateBy(x:px,y:py)
            ctx.scaleBy(x:radius,y:radius)
            func disc(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) -> CGRect {
                CGRect(x:x-r,y:y-r,width:r*2,height:r*2)
            }
            func sphere(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ hex: [String]) {
                let colors = hex.map { cgColor($0) }
                guard let g = CGGradient(colorsSpace:cs,colors:colors as CFArray,locations:nil) else { return }
                ctx.drawRadialGradient(g,startCenter:CGPoint(x:x-dx*r*0.43,y:y-dy*r*0.43),startRadius:0,
                                       endCenter:CGPoint(x:x,y:y),endRadius:r,options:[])
            }
            let shaft = fastener == "fineNail" || fastener == "mapPin"
            let depth: CGFloat = shaft ? 1.7 : 0.73
            let shade = CGPoint(x:dx*depth,y:dy*depth)
            let shades = [cgColor("#291a10",alpha:0.58),cgColor("#2d1c12",alpha:0.27),cgColor("#2d1c12",alpha:0)]
            if let g = CGGradient(colorsSpace:cs,colors:shades as CFArray,locations:[0,0.47,1]) {
                ctx.drawRadialGradient(g,startCenter:shade,startRadius:0,endCenter:shade,endRadius:1.55,options:[])
            }
            if shaft {
                ctx.setLineCap(.round)
                ctx.setLineWidth(0.27)
                ctx.setStrokeColor(cgColor("#2c231c",alpha:0.52))
                ctx.move(to:.zero)
                ctx.addLine(to:shade)
                ctx.strokePath()
            }
            switch fastener {
            case "corkPin":
                sphere(0,0,1.05,["#ffefc0","#dac095","#755438"])
                sphere(0,0,0.92,["#e2be8d","#c99c66","#aa7f50"])
                ctx.addEllipse(in:disc(0,0,0.92))
                ctx.clip()
                for i in 0..<72 {
                    ctx.saveGState()
                    ctx.translateBy(x:CGFloat(rng.range(-1,1)),y:CGFloat(rng.range(-1,1)))
                    let rx = CGFloat(rng.range(0.03,0.125)), ry = CGFloat(rng.range(0.025,0.075))
                    ctx.rotate(by:CGFloat(rng.next()) * .pi)
                    ctx.setFillColor(i % 3 == 0 ? cgColor("#ffe9bb",alpha:0.6) : cgColor("#653914",alpha:0.4))
                    ctx.fillEllipse(in:CGRect(x: -rx,y: -ry,width:rx*2,height:ry*2))
                    ctx.restoreGState()
                }
            case "woodPushPin":
                sphere(0,0,1,["#ffe5b4","#d5a776","#734926"])
                ctx.setFillColor(cgColor("#694123",alpha:0.65))
                ctx.fillEllipse(in:disc(dx*0.12,dy*0.12,0.73))
                sphere(-dx*0.22,-dy*0.22,0.69,["#fff0c6","#e7b87d","#c38c50","#855831"])
            case "fineNail":
                sphere(0,0,1,["#dadde0","#a7adb3","#6c7279","#3c3f45"])
                ctx.addEllipse(in:disc(0,0,0.72))
                ctx.clip()
                ramp(ctx,CGPoint(x: -dx,y: -dy),CGPoint(x:dx,y:dy),["#70747a","#d8dcdf","#70757c","#a9afb5"])
            default:
                if fastener == "brassPin" {
                    sphere(0,0,1,["#f2df9e","#d7aa52","#926328","#cfa04a","#5e3e16"])
                    sphere(-dx*0.10,-dy*0.10,0.76,["#f5e3a4","#dab15c","#9c6c28","#644118"])
                } else {
                    sphere(0,0,1,["#f9f6ee","#ede6d8",colorHex == "#E8C6C0" ? "#e5ddd0" : colorHex,"#82766a"])
                }
                if fastener == "brassPin" {
                    ctx.setLineWidth(0.013)
                    for k in 0..<11 {
                        ctx.setStrokeColor(k%2 == 0 ? cgColor("#f7e8b2",alpha:0.25) : cgColor("#522e14",alpha:0.25))
                        ctx.strokeEllipse(in:disc(-dx*0.10,-dy*0.10,0.24+CGFloat(k)*0.046))
                    }
                }
                ctx.rotate(by:atan2(dy,dx))
                ctx.setFillColor(cgColor("#fffaf0",alpha:0.53))
                ctx.fillEllipse(in:CGRect(x: -0.532,y: -0.135,width:0.144,height:0.270))
                ctx.setFillColor(cgColor("#ffffff",alpha:0.54))
                ctx.fillEllipse(in:disc(-0.36,0.195,0.034))
                ctx.setStrokeColor(cgColor("#f7e4a8",alpha:0.40))
                ctx.setLineWidth(0.055)
                ctx.addArc(center:.zero,radius:0.837,startAngle: -0.46,endAngle:0.69,clockwise:false)
                ctx.strokePath()
            }
            ctx.restoreGState()

        case "clip", "woodenPeg":
            let peg = fastener == "woodenPeg"
            let unit = max((peg ? 6.5 : 8) * scale, shortSide * (peg ? 0.076 : 0.092))
            let cx = outerRect.midX + CGFloat(rng.range(-0.065,0.065)) * outerRect.width
            let cy = outerRect.minY + unit * 0.20
            let rotDeg = CGFloat(rng.range(-14.0,14.0))
            let variant = Int(decorSeed % 4)
            if usePbr3D, let pbr = PBRStudioRenderer.cachedFastenerCGImage(type: fastener, lightAngle: lightAngleDeg, colorHex: colorHex, size: 384, variant: variant) {
                let s = unit * 3.7
                ctx.saveGState()
                ctx.translateBy(x: cx, y: cy)
                ctx.rotate(by: rotDeg * .pi / 180)
                drawTopDownImage(ctx: ctx, image: pbr, in: CGRect(x: -s * 0.5, y: -s * 0.5, width: s, height: s))
                ctx.restoreGState()
                break
            }
            ctx.saveGState()
            ctx.translateBy(x:cx, y:cy)
            ctx.rotate(by:rotDeg * .pi / 180)
            ctx.scaleBy(x:unit,y:unit)
            ctx.setShadow(offset:CGSize(width:dx*unit*0.19,height: -dy*unit*0.24),blur:unit*0.23,color:cgColor("#301f13",alpha:0.4))
            if peg {
                let body = CGPath(roundedRect: CGRect(x:-0.43,y:-1.58,width:0.86,height:3.16), cornerWidth:0.085,cornerHeight:0.085,transform:nil)
                ctx.setFillColor(cgColor("#875833"))
                ctx.addPath(body)
                ctx.fillPath()
                ctx.setShadow(offset:.zero,blur:0,color:nil)
                ctx.saveGState()
                ctx.addPath(body)
                ctx.clip()
                ramp(ctx, CGPoint(x:-0.43,y:0), CGPoint(x:0.43,y:0), ["#9c683e","#f2ce9b","#ebc28d","#deb27b","#e4b880","#d5a269","#ab7446","#805033"])
                for i in 0..<16 {
                    let x = CGFloat(rng.range(-0.38,0.38))
                    ctx.setStrokeColor(i % 2 == 0 ? cgColor("#fff1cd",alpha:0.36) : cgColor("#63320c",alpha:0.20))
                    ctx.setLineWidth(CGFloat(rng.range(0.008,0.025)))
                    ctx.move(to:CGPoint(x:x,y:-1.58))
                    ctx.addCurve(to:CGPoint(x:x,y:1.58),control1:CGPoint(x:x+0.08,y:-0.5),control2:CGPoint(x:x-0.055,y:0.7))
                    ctx.strokePath()
                }
                ramp(ctx,CGPoint(x:0,y:-1.58),CGPoint(x:0,y:1.58),["#fff5d871","#fff2ce09","#77431b38","#45230580","#f8d8a738","#78401c44"])
                ctx.setFillColor(cgColor("#6e4227",alpha:0.57))
                ctx.fill(CGRect(x:-0.43,y:1.44,width:0.86,height:0.04))
                ctx.setFillColor(cgColor("#fff2cf",alpha:0.67))
                ctx.fill(CGRect(x:-0.38,y:-1.55,width:0.66,height:0.04))
                ctx.restoreGState()
                ctx.setFillColor(cgColor("#3a231a",alpha:0.46))
                ctx.fill(CGRect(x: -0.42,y: -0.18,width:0.84,height:0.39))
                for j in -1...1 {
                    let y = CGFloat(j) * 0.115 - 0.1
                    ctx.saveGState()
                    ctx.addPath(CGPath(roundedRect:CGRect(x:-0.5,y:y,width:1,height:0.115),cornerWidth:0.047,cornerHeight:0.047,transform:nil))
                    ctx.clip()
                    ramp(ctx,CGPoint(x:0,y:y),CGPoint(x:0,y:y+0.115),["#554337","#e2d6c0","#fffcf5","#8c8983","#453e36"])
                    ctx.restoreGState()
                }
                ctx.setFillColor(cgColor("#514538"))
                ctx.fillEllipse(in:CGRect(x:0.42,y:-0.163,width:0.1,height:0.246))
            } else {
                let wire = CGMutablePath()
                wire.move(to:CGPoint(x:-0.36,y:0.34))
                wire.addLine(to:CGPoint(x:-0.36,y:-0.61))
                wire.addCurve(to:CGPoint(x:0.36,y:-0.61),control1:CGPoint(x:-0.36,y:-1.12),control2:CGPoint(x:0.36,y:-1.12))
                wire.addLine(to:CGPoint(x:0.36,y:0.72))
                wire.addCurve(to:CGPoint(x:-0.18,y:0.72),control1:CGPoint(x:0.36,y:1.12),control2:CGPoint(x:-0.18,y:1.12))
                wire.addLine(to:CGPoint(x:-0.18,y:-0.39))
                wire.addCurve(to:CGPoint(x:0.16,y:-0.39),control1:CGPoint(x:-0.18,y:-0.65),control2:CGPoint(x:0.16,y:-0.65))
                wire.addLine(to:CGPoint(x:0.16,y:0.48))
                ctx.setLineCap(.round)
                ctx.setLineWidth(0.145)
                ctx.setStrokeColor(cgColor("#5c3d1e"))
                ctx.addPath(wire)
                ctx.strokePath()
                ctx.setShadow(offset:.zero,blur:0,color:nil)
                ctx.saveGState()
                ctx.setLineWidth(0.105)
                ctx.addPath(wire)
                ctx.replacePathWithStrokedPath()
                ctx.clip()
                ramp(ctx,CGPoint(x:0,y:-1),CGPoint(x:0,y:1),["#ecd58c","#9e6d32","#e4c171","#8a5b28","#cca054","#ebd896","#9b6c34"])
                ctx.restoreGState()
                ctx.translateBy(x:-0.022,y:-0.022)
                ctx.setLineWidth(0.026)
                ctx.setStrokeColor(cgColor("#fff5cf",alpha:0.61))
                ctx.addPath(wire)
                ctx.strokePath()
            }
            ctx.restoreGState()

        case "photoCorners":
            // Classic archival triangular corner mounts on all 4 corners of innerRect!
            let s = max(6 * scale, min(innerRect.width, innerRect.height) * 0.115)
            let cornerCol = cgColor(colorHex == "#E8C6C0" ? "#D5C6AE" : colorHex, alpha: 0.92)
            let corners: [(CGPoint, CGPoint, CGPoint)] = [
                (CGPoint(x: innerRect.minX - 1 * scale, y: innerRect.minY - 1 * scale), CGPoint(x: innerRect.minX + s, y: innerRect.minY - 1 * scale), CGPoint(x: innerRect.minX - 1 * scale, y: innerRect.minY + s)),
                (CGPoint(x: innerRect.maxX + 1 * scale, y: innerRect.minY - 1 * scale), CGPoint(x: innerRect.maxX - s, y: innerRect.minY - 1 * scale), CGPoint(x: innerRect.maxX + 1 * scale, y: innerRect.minY + s)),
                (CGPoint(x: innerRect.maxX + 1 * scale, y: innerRect.maxY + 1 * scale), CGPoint(x: innerRect.maxX - s, y: innerRect.maxY + 1 * scale), CGPoint(x: innerRect.maxX + 1 * scale, y: innerRect.maxY - s)),
                (CGPoint(x: innerRect.minX - 1 * scale, y: innerRect.maxY + 1 * scale), CGPoint(x: innerRect.minX + s, y: innerRect.maxY + 1 * scale), CGPoint(x: innerRect.minX - 1 * scale, y: innerRect.maxY - s)),
            ]
            ctx.saveGState()
            ctx.setShadow(offset: CGSize(width: dx * 0.8 * scale, height: -dy * 1.2 * scale), blur: 2.0 * scale, color: CGColor(colorSpace: cs, components: [0.1, 0.08, 0.06, 0.25])!)
            for (a, b, c) in corners {
                ctx.beginPath()
                ctx.move(to: a); ctx.addLine(to: b); ctx.addLine(to: c); ctx.closePath()
                ctx.setFillColor(cornerCol)
                ctx.fillPath()
                ctx.saveGState()
                ctx.setShadow(offset:.zero,blur:0,color:nil)
                ctx.addLines(between:[a,b,c])
                ctx.closePath()
                ctx.clip()
                let fold = CGPoint(x:(b.x+c.x)*0.5,y:(b.y+c.y)*0.5)
                ramp(ctx,a,fold,["#61452e3b","#fff8eb15","#fff8eb38","#60473052","#fffcedae"])
                ctx.restoreGState()
                ctx.beginPath()
                ctx.move(to: b); ctx.addLine(to: c)
                ctx.setStrokeColor(CGColor(colorSpace: cs, components: [0.18, 0.14, 0.10, 0.25])!)
                ctx.setLineWidth(max(0.5, 0.7 * scale))
                ctx.strokePath()
            }
            ctx.restoreGState()

        default:
            break
        }
    }

    private static func drawTapeStrip(
        ctx: CGContext,
        center: CGPoint,
        width: CGFloat,
        height: CGFloat,
        angleDeg: CGFloat,
        colorHex: String,
        frosted: Bool,
        seed: UInt32
    ) {
        var rng = RNG(seed: seed ^ 0x7A9E)
        let cs = CGColorSpace(name: CGColorSpace.displayP3) ?? CGColorSpaceCreateDeviceRGB()
        ctx.saveGState()
        ctx.translateBy(x: center.x, y: center.y)
        ctx.rotate(by: angleDeg * .pi / 180.0)

        // Jagged torn left & right edges
        let path = CGMutablePath()
        let hw = width * 0.5
        let hh = height * 0.5
        let teeth = 15
        path.move(to: CGPoint(x: -hw, y: -hh))
        path.addLine(to: CGPoint(x: hw, y: -hh))
        for i in 1...teeth {
            let t = CGFloat(i) / CGFloat(teeth)
            let jx = CGFloat(rng.range(-1, 1)) * height * (frosted ? 0.05 : 0.10)
            path.addLine(to: CGPoint(x: hw + jx, y: -hh + t * height))
        }
        path.addLine(to: CGPoint(x: -hw, y: hh))
        for i in 1..<teeth {
            let t = CGFloat(i) / CGFloat(teeth)
            let jx = CGFloat(rng.range(-1, 1)) * height * (frosted ? 0.05 : 0.10)
            path.addLine(to: CGPoint(x: -hw + jx, y: hh - t * height))
        }
        path.closeSubpath()

        // Delicate contact shadow beneath tape
        ctx.saveGState()
        ctx.setShadow(
            offset: CGSize(width: 0, height: -height * 0.06),
            blur: height * 0.16,
            color: CGColor(colorSpace: cs, components: [0.16, 0.13, 0.10, 0.16])!
        )
        let alpha: CGFloat = frosted ? 0.50 : 0.80
        ctx.addPath(path)
        ctx.setFillColor(cgColor(colorHex, alpha: alpha))
        ctx.fillPath()
        ctx.restoreGState()

        ctx.addPath(path)
        ctx.setStrokeColor(cgColor("#684932",alpha:0.16))
        ctx.setLineWidth(height * 0.024)
        ctx.strokePath()
        ctx.addPath(path)
        ctx.clip()
        ramp(ctx, CGPoint(x:-hw,y:-hh),CGPoint(x:hw,y:hh),frosted
             ? ["#ffffff03","#ffffff44","#ffffff0e","#ffffff88","#ffffff12","#ffffff06"]
             : ["#fef9ed45","#fff6e703","#fffcf420","#794d2214"])
        if !frosted && seed % 3 != 2 {
            let tilt: CGFloat = seed % 3 == 0 ? 0 : 0.68
            ctx.setStrokeColor(cgColor("#fffdf4",alpha:0.27))
            ctx.setLineWidth(height * (tilt > 0 ? 0.12 : 0.066))
            for x in stride(from: -hw-height,to:hw+height,by:height * (tilt > 0 ? 0.44 : 0.32)) {
                ctx.move(to:CGPoint(x:x,y:-hh))
                ctx.addLine(to:CGPoint(x:x+height*tilt,y:hh))
                ctx.strokePath()
            }
        }
        for i in 0..<(frosted ? 18 : 78) {
            let x = CGFloat(rng.range(-0.5,0.5))*width, y = CGFloat(rng.range(-0.5,0.5))*height
            ctx.setStrokeColor(i % 3 == 0 ? cgColor("#705639",alpha:0.16) : cgColor("#fffef6",alpha:0.23))
            ctx.setLineWidth(height*0.012)
            ctx.move(to:CGPoint(x:x,y:y))
            let endX = x+height*CGFloat(rng.range(0,0.4))
            ctx.addLine(to:CGPoint(x:endX,y:y+height*CGFloat(rng.range(-0.05,0.05))))
            ctx.strokePath()
        }
        ctx.setFillColor(cgColor("#fffdf3",alpha:0.47))
        ctx.fill(CGRect(x:-hw,y:-hh,width:width,height:height*0.03))
        ctx.setFillColor(cgColor("#674629",alpha:0.14))
        ctx.fill(CGRect(x:-hw,y:hh-height*0.04,width:width,height:height*0.04))
        ctx.restoreGState()
    }

    // MARK: - Film Strip / Editorial Zine / Komorebi / Title Stamps

    static func drawPrint(_ ctx: CGContext, _ art: [PrintMark]) {
        let cs = CGColorSpace(name: CGColorSpace.displayP3)!
        ctx.saveGState()
        for m in art {
            ctx.setAlpha(m.alpha)
            let box = CGRect(x:m.x, y:m.y, width:m.w, height:m.h)
            let a = CGPoint(x:m.x,y:m.y)
            let r = m.r ?? 0
            let color = cgColor(m.ink)
            switch m.kind {
            case "poster":
                ctx.saveGState()
                ctx.beginPath()
                for loop in m.contours ?? [] where loop.count >= 6 && loop.count % 6 == 0 {
                    ctx.move(to:CGPoint(x:loop[0],y:loop[1]))
                    for j in stride(from:0,to:loop.count,by:6) {
                        ctx.addLine(to:CGPoint(x:loop[j],y:loop[j+1]))
                        ctx.addQuadCurve(to:CGPoint(x:loop[j+4],y:loop[j+5]),
                                         control:CGPoint(x:loop[j+2],y:loop[j+3]))
                    }
                    ctx.closePath()
                }
                ctx.clip(using:.evenOdd)
                if let end=m.end, let grad=CGGradient(colorsSpace:cs, colors:[color,cgColor(end)] as CFArray, locations:[0,1]) {
                    ctx.drawLinearGradient(grad,start:a,end:CGPoint(x:m.x,y:m.y+m.h),options:[])
                } else {
                    ctx.setFillColor(color)
                    ctx.fill(box)
                }
                ctx.restoreGState()
            case "polygon", "path":
                guard let pts = m.points, pts.count >= 4 else { continue }
                ctx.saveGState()
                ctx.clip(to:box)
                ctx.beginPath()
                ctx.move(to:CGPoint(x:pts[0],y:pts[1]))
                for i in stride(from:2,to:pts.count-1,by:2) {
                    ctx.addLine(to:CGPoint(x:pts[i],y:pts[i+1]))
                }
                if m.kind == "polygon" {
                    ctx.setFillColor(color)
                    ctx.fillPath()
                } else {
                    ctx.setLineJoin(.round)
                    ctx.setLineWidth(r)
                    ctx.setStrokeColor(color)
                    ctx.strokePath()
                }
                ctx.restoreGState()
            case "line":
                ctx.setLineWidth(r)
                ctx.setStrokeColor(color)
                ctx.beginPath()
                ctx.move(to:a)
                ctx.addLine(to:CGPoint(x:m.x+m.w,y:m.y+m.h))
                ctx.strokePath()
            case "stripe":
                ctx.setFillColor(color)
                ctx.beginPath()
                ctx.move(to:a)
                ctx.addLine(to:CGPoint(x:box.maxX,y:box.minY))
                ctx.addLine(to:CGPoint(x:box.maxX+m.h,y:box.maxY))
                ctx.addLine(to:CGPoint(x:box.minX+m.h,y:box.maxY))
                ctx.fillPath()
            case "box":
                let path = CGPath(roundedRect:box, cornerWidth:r, cornerHeight:r, transform:nil)
                if let end=m.end, let grad=CGGradient(colorsSpace:cs, colors:[color,cgColor(end)] as CFArray, locations:[0,1]) {
                    ctx.saveGState()
                    ctx.addPath(path)
                    ctx.clip()
                    ctx.drawLinearGradient(grad,start:a,end:CGPoint(x:m.x,y:m.y+m.h),options:[])
                    ctx.restoreGState()
                } else {
                    ctx.setFillColor(color)
                    ctx.addPath(path)
                    ctx.fillPath()
                }
            case "pool":
                ctx.saveGState()
                ctx.translateBy(x:m.x,y:m.y)
                ctx.scaleBy(x:m.w,y:m.h)
                if let grad=CGGradient(colorsSpace:cs,colors:[color,cgColor(m.ink,alpha:0.4),cgColor(m.ink,alpha:0)] as CFArray,locations:[0,0.48,1]){
                    ctx.drawRadialGradient(grad,startCenter:.zero,startRadius:0,endCenter:.zero,endRadius:1,options:[])
                }
                ctx.restoreGState()
            case "type":
                let face: String
                switch m.font {
                case "mono": face = "Menlo-Regular"
                case "serif": face = "HiraMinProN-W3"
                case "boldMincho": face = "HiraMinProN-W6"
                case "maru": face = "HiraMaruProN-W4"
                case "kaku": face = "HiraginoSans-W2"
                default: face = m.font?.hasPrefix("ps:") == true ? String(m.font!.dropFirst(3)) : "HelveticaNeue"
                }
                ctx.saveGState()
                ctx.translateBy(x:m.x,y:m.y)
                // Typeset at a fixed em even for tiny contact sheets.
                ctx.scaleBy(x:m.h/48,y:m.h/48)
                ctx.clip(to:CGRect(x:-24*m.w/m.h,y:-32,width:48*m.w/m.h,height:64))
                drawTopDownText(ctx:ctx,text:m.text ?? "",center:.zero,fontName:face,fontSize:48,color:color)
                ctx.restoreGState()
            default: break
            }
        }
        ctx.restoreGState()
    }

    static func drawDecorations(
        ctx: CGContext,
        decorations: [RenderDecoration],
        styleId: String,
        filmCfg: RenderFilmConfig,
        zineCfg: RenderZineConfig,
        tileRect: RenderCanvasRect,
        exportScale: Double,
        usePbr3D: Bool = false
    ) {
        let s = CGFloat(exportScale)
        let cs = CGColorSpace(name: CGColorSpace.displayP3) ?? CGColorSpaceCreateDeviceRGB()

        let stockColors: (base: String, edge: String, hole: String) = {
            switch filmCfg.stockColor {
            case "warmSepia": return ("#2F2620", "#E8C07D", "#F2EDE4")
            case "softSlate": return ("#273033", "#B7D4C9", "#ECECE7")
            case "ivoryLight": return ("#F5F2EB", "#6F6457", "#DDD6CA")
            default: return ("#1E1D1B", "#D9AE68", "#EFECE6")
            }
        }()

        for d in decorations {
            let rx = CGFloat(d.x * exportScale - tileRect.x)
            let ry = CGFloat(d.y * exportScale - tileRect.y)
            let rw = CGFloat(d.width * exportScale)
            let rh = CGFloat(d.height * exportScale)
            let rect = CGRect(x: rx, y: ry, width: rw, height: rh)
            let cullPad = (d.kind == "filmStrip" || d.kind == "contactFrame" || d.kind == "atlas" || d.kind == "sticker") ? max(160 * s, min(rw, rh) * 0.45) : 40 * s
            if (d.rotation ?? 0) == 0 && d.kind != "spotlight" && !rect.insetBy(dx: -cullPad, dy: -cullPad).intersects(CGRect(x: 0, y: 0, width: tileRect.width, height: tileRect.height)) {
                continue
            }

            if let art = d.art {
                ctx.saveGState()
                let isFilm = d.kind == "filmStrip" || d.kind == "contactFrame"
                let isVertical = d.orientation == "vertical"
                let stripLen = isVertical ? d.height : d.width
                let bodyStart = isFilm ? CGFloat(d.leadWidth ?? 0) * s : 0
                let bodyEnd = isFilm ? max(bodyStart + s, CGFloat(stripLen - (d.tailWidth ?? 0)) * s) : (isVertical ? rh : rw)

                if isFilm {
                    let bodyRect = isVertical
                        ? CGRect(x: rx, y: ry + bodyStart, width: rw, height: max(s, bodyEnd - bodyStart))
                        : CGRect(x: rx + bodyStart, y: ry, width: max(s, bodyEnd - bodyStart), height: rh)
                    if filmCfg.lightboxGlow ?? true {
                        ctx.saveGState()
                        ctx.setShadow(offset: .zero, blur: max(8, 26 * s), color: cgColor("#FFF8DA", alpha: 0.88))
                        ctx.setFillColor(cgColor(stockColors.base))
                        ctx.fill(bodyRect.insetBy(dx: s * 0.5, dy: s * 0.5))
                        ctx.restoreGState()
                        ctx.setShadow(offset: CGSize(width: 0, height: -2 * s), blur: 5 * s, color: cgColor("#231e19", alpha: 0.15))
                    } else {
                        ctx.setShadow(offset: CGSize(width: 0, height: -4 * s), blur: 10 * s, color: cgColor("#231e19", alpha: 0.26))
                    }
                    ctx.setFillColor(cgColor(stockColors.base))
                    ctx.fill(bodyRect.insetBy(dx: s * 0.5, dy: s * 0.5))
                    ctx.setShadow(offset: .zero, blur: 0, color: nil)
                }

                ctx.translateBy(x: rx, y: ry)
                if let angle = d.rotation {
                    ctx.translateBy(x: rw / 2, y: rh / 2)
                    ctx.rotate(by: CGFloat(angle) * .pi / 180)
                    ctx.translateBy(x: -rw / 2, y: -rh / 2)
                }
                if isVertical {
                    ctx.translateBy(x: rw, y: 0)
                    ctx.rotate(by: .pi / 2)
                }

                if d.kind == "atlas" {
                    let short = min(rw, rh)
                    ctx.saveGState()
                    ctx.setShadow(offset: CGSize(width: short * 0.0085, height: -short * 0.015), blur: short * 0.048, color: cgColor("#291E12", alpha: 0.16))
                    ctx.setFillColor(cgColor("#FCF9F2"))
                    ctx.fill(CGRect(x: 0, y: 0, width: rw, height: rh))
                    ctx.restoreGState()
                    ctx.saveGState()
                    ctx.setShadow(offset: CGSize(width: short * 0.002, height: -short * 0.0035), blur: short * 0.010, color: cgColor("#22180E", alpha: 0.19))
                    ctx.setFillColor(cgColor("#FCF9F2"))
                    ctx.fill(CGRect(x: 0, y: 0, width: rw, height: rh))
                    ctx.restoreGState()
                    ctx.setFillColor(cgColor("#A69A8A", alpha: 0.45))
                    ctx.fill(CGRect(x: max(0.8, short * 0.002), y: max(0.8, short * 0.002), width: rw, height: rh))
                } else if d.kind == "sticker" && d.label != "stamp" && !(d.label == "text" && (d.sublabel == "plain" || d.sublabel == "vertical")) {
                    let short = min(rw, rh)
                    let isVellum = d.sublabel == "vellum"
                    ctx.saveGState()
                    ctx.setShadow(
                        offset: CGSize(width: short * 0.012, height: -short * (isVellum ? 0.014 : 0.022)),
                        blur: short * (isVellum ? 0.04 : 0.06),
                        color: cgColor("#241B12", alpha: isVellum ? 0.11 : 0.24)
                    )
                    ctx.setFillColor(cgColor("#FCF9F2", alpha: isVellum ? 0.72 : 0.96))
                    if let first = art.first, first.kind == "polygon", let pts = first.points, pts.count >= 6 {
                        let p = CGMutablePath()
                        p.move(to: CGPoint(x: CGFloat(pts[0]) * s, y: CGFloat(pts[1]) * s))
                        var pi = 2
                        while pi + 1 < pts.count {
                            p.addLine(to: CGPoint(x: CGFloat(pts[pi]) * s, y: CGFloat(pts[pi + 1]) * s))
                            pi += 2
                        }
                        p.closeSubpath()
                        ctx.addPath(p)
                    } else {
                        let sr = short * 0.03
                        ctx.addPath(CGPath(roundedRect: CGRect(x: 0, y: 0, width: rw, height: rh), cornerWidth: sr, cornerHeight: sr, transform: nil))
                    }
                    ctx.fillPath()
                    ctx.restoreGState()
                }

                ctx.scaleBy(x: s, y: s)
                drawPrint(ctx, art)
                if isFilm && (filmCfg.lightboxGlow ?? true) && d.sprocketSide == "both",
                   let fpos = d.framePositions, let fp0 = fpos.first {
                    let wLog = CGFloat(isVertical ? d.height : d.width)
                    let hLog = CGFloat(isVertical ? d.width : d.height)
                    let rim = (hLog - CGFloat(isVertical ? fp0.w : fp0.h)) * 0.5
                    let ph = rim * 0.39 * CGFloat(filmCfg.perforationScale ?? 1.0)
                    let pw = ph * 0.78
                    let bStart = CGFloat(d.leadWidth ?? 0)
                    let bEnd = wLog - CGFloat(d.tailWidth ?? 0)
                    let bW = max(1, bEnd - bStart)
                    let count = max(1, Int((bW / (rim * 0.82)).rounded()))
                    ctx.saveGState()
                    ctx.setShadow(offset: .zero, blur: max(3, rim * 0.32 * s), color: cgColor("#FFF6D2", alpha: 0.92))
                    ctx.setFillColor(cgColor("#FFFDF7"))
                    for sign in [0, 1] {
                        let py = (sign == 1 ? hLog - rim * 0.32 : rim * 0.32) - ph * 0.5
                        for i in 0..<count {
                            let px = bStart + (CGFloat(i) + 0.5) * bW / CGFloat(count) - pw * 0.5
                            ctx.addPath(CGPath(roundedRect: CGRect(x: px, y: py, width: pw, height: ph), cornerWidth: ph * 0.2, cornerHeight: ph * 0.2, transform: nil))
                            ctx.fillPath()
                        }
                    }
                    ctx.restoreGState()
                }
                if isFilm && ((d.leadWidth ?? 0) > 0 || (d.tailWidth ?? 0) > 0) {
                    drawFilmHardware(ctx: ctx, d: d, filmCfg: filmCfg, exportScale: s, usePbr3D: usePbr3D)
                }
                ctx.restoreGState()
            } else if d.kind == "filmStrip" || d.kind == "contactFrame" {
                let fStyle = d.filmStyle ?? filmCfg.style ?? "kodak35"
                ctx.saveGState()
                ctx.setShadow(
                    offset: CGSize(width: 0, height: 5 * s),
                    blur: 14 * s,
                    color: CGColor(colorSpace: cs, components: [0.10, 0.09, 0.08, 0.24])!
                )
                ctx.setFillColor(cgColor(stockColors.base))
                let cr = max(1.5 * s, 3 * s)
                ctx.addPath(CGPath(roundedRect: rect, cornerWidth: cr, cornerHeight: cr, transform: nil))
                ctx.fillPath()
                ctx.restoreGState()

                // Subtle acetate sheen line along strip edge
                ctx.saveGState()
                ctx.setStrokeColor(CGColor(colorSpace: cs, components: [1, 1, 0.96, 0.07])!)
                ctx.setLineWidth(max(0.6, 1.0 * s))
                ctx.stroke(rect.insetBy(dx: 0.5 * s, dy: 0.5 * s))
                ctx.restoreGState()

                // KS-1870 Sprocket holes (only kodak35 & cinema35 — 120 has NO sprockets!)
                if (fStyle == "kodak35" || fStyle == "cinema35") && d.sprocketSide == "both" {
                    ctx.saveGState()
                    if d.orientation == "vertical" {
                        let hw = min(rw * 0.052, 16 * s)
                        let hh = hw * 0.72
                        let step = hh * 2.05
                        let marginX = max(3 * s, hw * 0.42)
                        var cy = ry + step * 0.55
                        while cy + hh < ry + rh - step * 0.3 {
                            for px in [rx + marginX, rx + rw - marginX - hw] {
                                let hr = CGRect(x: px, y: cy, width: hw, height: hh)
                                ctx.setFillColor(cgColor(stockColors.hole))
                                ctx.addPath(CGPath(roundedRect: hr, cornerWidth: hw * 0.24, cornerHeight: hw * 0.24, transform: nil))
                                ctx.fillPath()
                                ctx.setStrokeColor(CGColor(colorSpace: cs, components: [0.05, 0.04, 0.03, 0.22])!)
                                ctx.setLineWidth(max(0.4, 0.6 * s))
                                ctx.addPath(CGPath(roundedRect: hr, cornerWidth: hw * 0.24, cornerHeight: hw * 0.24, transform: nil))
                                ctx.strokePath()
                            }
                            cy += step
                        }
                    } else {
                        let hh = min(rh * 0.068, 16 * s)
                        let hw = hh * 0.72
                        let step = hw * 2.05
                        let marginY = max(3 * s, hh * 0.40)
                        var cx = rx + step * 0.55
                        while cx + hw < rx + rw - step * 0.3 {
                            for py in [ry + marginY, ry + rh - marginY - hh] {
                                let hr = CGRect(x: cx, y: py, width: hw, height: hh)
                                ctx.setFillColor(cgColor(stockColors.hole))
                                ctx.addPath(CGPath(roundedRect: hr, cornerWidth: hw * 0.24, cornerHeight: hw * 0.24, transform: nil))
                                ctx.fillPath()
                                ctx.setStrokeColor(CGColor(colorSpace: cs, components: [0.05, 0.04, 0.03, 0.22])!)
                                ctx.setLineWidth(max(0.4, 0.6 * s))
                                ctx.addPath(CGPath(roundedRect: hr, cornerWidth: hw * 0.24, cornerHeight: hw * 0.24, transform: nil))
                                ctx.strokePath()
                            }
                            cx += step
                        }
                    }
                    ctx.restoreGState()
                }

                let edgeColor = fStyle == "fuji120" ? "#A6D4C2" : fStyle == "cinema35" ? "#E07B63" : stockColors.edge
                let band = d.orientation == "vertical" ? rw : rh
                let fs = max(5.5, min(14 * s, band * 0.030))

                // Per-frame rebate markings (1A, 2A, ▲, DX optical barcode ticks!)
                if let positions = d.framePositions, !positions.isEmpty, d.orientation != "vertical" {
                    for fp in positions {
                        let fx = CGFloat(fp.x * exportScale - tileRect.x)
                        let fy = CGFloat(fp.y * exportScale - tileRect.y)
                        let fw = CGFloat(fp.w * exportScale)
                        let fh = CGFloat(fp.h * exportScale)
                        if filmCfg.showFrameNumbers ?? true {
                            let numStr = fStyle == "fuji120" ? "\(fp.num)" : "\(fp.num)A  ▲"
                            drawTopDownText(ctx: ctx, text: numStr, center: CGPoint(x: fx + fw * 0.5, y: fy + fh + (ry + rh - (fy + fh)) * 0.42), fontName: "Menlo-Bold", fontSize: fs * 0.92, color: cgColor(edgeColor, alpha: 0.86), tracking: fs * 0.06, align: .center)
                        }
                        if filmCfg.showEdgeCodes && fp.num % 3 == 1 {
                            drawTopDownText(ctx: ctx, text: d.label ?? "YOHAKU 400", center: CGPoint(x: fx + 4 * s, y: ry + (fy - ry) * 0.56), fontName: "Menlo-Regular", fontSize: fs * 0.86, color: cgColor(edgeColor, alpha: 0.78), tracking: fs * 0.14, align: .left)
                        }
                        if (filmCfg.showDxBarcode ?? true) && fStyle == "kodak35" {
                            ctx.saveGState()
                            ctx.setFillColor(cgColor(edgeColor, alpha: 0.42))
                            let by = ry + (fy - ry) * 0.78
                            for b in 0..<5 {
                                let bw = (b % 2 == 0 ? 1.8 : 3.2) * s
                                ctx.fill(CGRect(x: fx + fw * 0.65 + CGFloat(b) * 5.2 * s, y: by, width: bw, height: max(1.5, fs * 0.35)))
                            }
                            ctx.restoreGState()
                        }
                    }
                } else if filmCfg.showEdgeCodes && d.orientation != "vertical" {
                    let label = "\(d.label ?? "YOHAKU 400")  •  \(d.sublabel ?? "ROLL 01")"
                    drawTopDownText(ctx: ctx, text: label, center: CGPoint(x: rx + rw * 0.05, y: ry + rh * 0.08), fontName: "Menlo-Regular", fontSize: fs, color: cgColor(edgeColor, alpha: 0.82), tracking: fs * 0.14, align: .left)
                }
            } else if d.kind == "masthead" {
                let ink = cgColor("#2E2A26")
                let sub = cgColor(d.color ?? zineCfg.accentColor, alpha: 0.85)
                let titleFS = max(14, rh * 0.44)
                let subFS = max(8, rh * 0.13)
                drawTopDownText(
                    ctx: ctx,
                    text: d.label ?? "2026 · 旅の記録",
                    center: CGPoint(x: rx + rw * 0.5, y: ry + rh * 0.38),
                    fontName: "HiraginoSans-W3",
                    fontSize: titleFS,
                    color: ink,
                    tracking: titleFS * 0.22,
                    align: .center
                )
                drawTopDownText(
                    ctx: ctx,
                    text: d.sublabel ?? "A YEAR OF LIGHT",
                    center: CGPoint(x: rx + rw * 0.5, y: ry + rh * 0.74),
                    fontName: "HelveticaNeue",
                    fontSize: subFS,
                    color: sub,
                    tracking: subFS * 0.32,
                    align: .center
                )
                ctx.setStrokeColor(cgColor("#2E2A26", alpha: 0.18))
                ctx.setLineWidth(max(1.0, 1.5 * s))
                ctx.beginPath()
                ctx.move(to: CGPoint(x: rx, y: ry + rh - 2 * s))
                ctx.addLine(to: CGPoint(x: rx + rw, y: ry + rh - 2 * s))
                ctx.strokePath()
            } else if d.kind == "chapter" {
                let fs = max(10, rh * 0.34)
                drawTopDownText(
                    ctx: ctx,
                    text: d.label ?? "",
                    center: CGPoint(x: rx, y: ry + rh * 0.52),
                    fontName: "HiraginoSans-W4",
                    fontSize: fs,
                    color: cgColor("#332E29"),
                    tracking: fs * 0.14,
                    align: .left
                )
                if let sl = d.sublabel {
                    drawTopDownText(
                        ctx: ctx,
                        text: sl,
                        center: CGPoint(x: rx + rw, y: ry + rh * 0.52),
                        fontName: "HelveticaNeue",
                        fontSize: fs * 0.72,
                        color: cgColor(d.color ?? "#7A736A", alpha: 0.8),
                        tracking: fs * 0.18,
                        align: .right
                    )
                }
                ctx.setStrokeColor(cgColor("#332E29", alpha: 0.14))
                ctx.setLineWidth(max(0.8, 1.2 * s))
                ctx.beginPath()
                ctx.move(to: CGPoint(x: rx, y: ry + rh * 0.82))
                ctx.addLine(to: CGPoint(x: rx + rw, y: ry + rh * 0.82))
                ctx.strokePath()
            } else if d.kind == "seasonLabel" {
                let col = d.color ?? "#7A736A"
                let fs = max(18, min(rw, rh) * 0.11)
                drawTopDownText(
                    ctx: ctx,
                    text: d.label ?? "",
                    center: CGPoint(x: rx + rw * 0.5, y: ry + rh * 0.44),
                    fontName: "HiraMinProN-W3",
                    fontSize: fs,
                    color: cgColor(col, alpha: 0.20),
                    tracking: fs * 0.22,
                    align: .center
                )
                if let sl = d.sublabel {
                    drawTopDownText(
                        ctx: ctx,
                        text: sl,
                        center: CGPoint(x: rx + rw * 0.5, y: ry + rh * 0.44 + fs * 0.72),
                        fontName: "HelveticaNeue",
                        fontSize: max(8, fs * 0.16),
                        color: cgColor(col, alpha: 0.28),
                        tracking: fs * 0.04,
                        align: .center
                    )
                }
            } else if d.kind == "twine" {
                let sag = CGFloat((d.sag ?? 60) * exportScale)
                ctx.saveGState()
                ctx.setLineCap(.round)
                func strand(_ offset: CGFloat, _ width: CGFloat, _ color: String, _ alpha: CGFloat) {
                    let y = ry + offset * s
                    ctx.setStrokeColor(cgColor(color, alpha:alpha))
                    ctx.setLineWidth(width * s)
                    ctx.move(to: CGPoint(x:rx,y:y))
                    ctx.addQuadCurve(to:CGPoint(x:rx+rw,y:y),control:CGPoint(x:rx+rw*0.5,y:y+sag*2))
                    ctx.strokePath()
                }
                ctx.setShadow(offset:CGSize(width:0,height: -3*s),blur:5*s,color:cgColor("#2a2014",alpha:0.3))
                strand(0,5,"#6f5033",0.95)
                ctx.setShadow(offset:.zero,blur:0,color:nil)
                strand(-0.45,3.7,"#b28f62",1)
                strand(-1.2,1.1,"#f4d7a3",0.86)
                ctx.setLineCap(.butt)
                ctx.setLineDash(phase:0,lengths:[1.6*s,4.1*s])
                strand(0,4.2,"#50351d",0.42)
                ctx.setLineDash(phase: -1.6*s,lengths:[1.2*s,4.5*s])
                strand(-0.4,3.5,"#fff0c8",0.46)
                ctx.restoreGState()
            } else if d.kind == "wainscot" {
                ctx.saveGState()
                ctx.setFillColor(cgColor(d.color ?? "#DCD6CB"))
                ctx.fill(rect)
                ctx.setFillColor(cgColor("#C5BDB0"))
                ctx.fill(CGRect(x: rx, y: ry, width: rw, height: max(2, 10 * s)))
                ctx.setFillColor(CGColor(colorSpace: cs, components: [1, 1, 0.98, 0.42])!)
                ctx.fill(CGRect(x: rx, y: ry + max(2, 10 * s), width: rw, height: max(1, 3 * s)))
                ctx.restoreGState()
            } else if d.kind == "spotlight" {
                ctx.saveGState()
                ctx.setBlendMode(.screen)
                let colors = [
                    CGColor(colorSpace: cs, components: [1, 0.96, 0.86, 0.34])!,
                    CGColor(colorSpace: cs, components: [1, 0.95, 0.84, 0.10])!,
                    CGColor(colorSpace: cs, components: [1, 0.95, 0.84, 0.0])!,
                ] as CFArray
                if let g = CGGradient(colorsSpace: cs, colors: colors, locations: [0, 0.45, 1]) {
                    ctx.drawRadialGradient(
                        g,
                        startCenter: CGPoint(x: rx, y: ry + rh * 0.08),
                        startRadius: 0,
                        endCenter: CGPoint(x: rx, y: ry + rh * 0.48),
                        endRadius: max(rw, rh) * 0.65,
                        options: []
                    )
                }
                ctx.restoreGState()
            }
        }
        _ = styleId
    }

    /// Postcard backing + airmail diagonal stripes + stamp corner + circular ink postmark!
    static func drawPostcardBacking(
        ctx: CGContext,
        outerRect: CGRect,
        borderStyle: String,
        paperHex: String,
        showStamp: Bool,
        showPostmark: Bool,
        postmarkText: String,
        shadowElevation: Double,
        decorSeed: UInt32,
        scale: CGFloat
    ) {
        let cs = CGColorSpace(name: CGColorSpace.displayP3) ?? CGColorSpaceCreateDeviceRGB()
        if shadowElevation > 0.02 {
            ctx.saveGState()
            ctx.setShadow(offset: CGSize(width: 4 * scale * CGFloat(shadowElevation), height: -8 * scale * CGFloat(shadowElevation)), blur: 18 * scale * CGFloat(shadowElevation), color: CGColor(colorSpace: cs, components: [0.16, 0.12, 0.08, 0.22])!)
            ctx.setFillColor(cgColor(paperHex))
            ctx.fill(outerRect)
            ctx.restoreGState()
        }
        ctx.setFillColor(cgColor(paperHex))
        ctx.fill(outerRect)
        ctx.setStrokeColor(cgColor("#8C7F6E", alpha: 0.22))
        ctx.setLineWidth(max(0.6, 1.0 * scale))
        ctx.stroke(outerRect)

        if borderStyle == "airmail" {
            let stripeW = max(6 * scale, min(outerRect.width, outerRect.height) * 0.05)
            let thick = max(2.0 * scale, min(outerRect.width, outerRect.height) * 0.014)
            var toggle = false
            var x = outerRect.minX
            while x < outerRect.maxX {
                let sw = min(stripeW, outerRect.maxX - x)
                ctx.setFillColor(toggle ? cgColor("#4A6274", alpha: 0.62) : cgColor("#B86B4B", alpha: 0.62))
                ctx.fill(CGRect(x: x, y: outerRect.minY, width: sw, height: thick))
                ctx.fill(CGRect(x: x, y: outerRect.maxY - thick, width: sw, height: thick))
                x += stripeW * 1.4
                toggle.toggle()
            }
        } else if borderStyle == "classicDouble" {
            ctx.setStrokeColor(cgColor("#7D7061", alpha: 0.35))
            ctx.setLineWidth(max(0.6, 1.0 * scale))
            let ins = min(outerRect.width, outerRect.height) * 0.025
            ctx.stroke(outerRect.insetBy(dx: ins, dy: ins))
        }
        _ = showStamp; _ = showPostmark; _ = postmarkText; _ = decorSeed
    }

    static func drawPostcardOverlay(
        ctx: CGContext,
        outerRect: CGRect,
        showStamp: Bool,
        showPostmark: Bool,
        postmarkText: String,
        decorSeed: UInt32,
        scale: CGFloat
    ) {
        let shortS = min(outerRect.width, outerRect.height)
        if showStamp && shortS > 36 {
            let stW = shortS * 0.14
            let stH = stW * 1.24
            let sx = outerRect.maxX - stW - shortS * 0.055
            let sy = outerRect.minY + shortS * 0.055
            ctx.saveGState()
            ctx.setFillColor(cgColor("#F5EFE2", alpha: 0.90))
            ctx.fill(CGRect(x: sx, y: sy, width: stW, height: stH))
            ctx.setStrokeColor(cgColor("#B86B4B", alpha: 0.55))
            ctx.setLineWidth(max(0.6, 1.0 * scale))
            ctx.setLineDash(phase: 0, lengths: [2 * scale, 1.8 * scale])
            ctx.stroke(CGRect(x: sx, y: sy, width: stW, height: stH))
            ctx.setLineDash(phase: 0, lengths: [])
            ctx.setFillColor(cgColor("#B86B4B", alpha: 0.25))
            ctx.fill(CGRect(x: sx + stW * 0.14, y: sy + stH * 0.14, width: stW * 0.72, height: stH * 0.72))
            ctx.restoreGState()
        }
        if showPostmark && shortS > 36 {
            var rng = RNG(seed: decorSeed ^ 0x9057)
            let cr = shortS * 0.095
            let cx = outerRect.maxX - shortS * (0.20 + CGFloat(rng.range(-0.02, 0.03)))
            let cy = outerRect.minY + shortS * (0.14 + CGFloat(rng.range(-0.02, 0.03)))
            ctx.saveGState()
            ctx.setStrokeColor(cgColor("#4A4038", alpha: 0.36))
            ctx.setLineWidth(max(0.8, 1.2 * scale))
            ctx.strokeEllipse(in: CGRect(x: cx - cr, y: cy - cr, width: cr * 2, height: cr * 2))
            ctx.setLineWidth(max(0.5, 0.7 * scale))
            ctx.strokeEllipse(in: CGRect(x: cx - cr * 0.76, y: cy - cr * 0.76, width: cr * 1.52, height: cr * 1.52))
            drawTopDownText(ctx: ctx, text: postmarkText, center: CGPoint(x: cx, y: cy), fontName: "HiraginoSans-W4", fontSize: max(4, cr * 0.30), color: cgColor("#4A4038", alpha: 0.42), tracking: cr * 0.03, align: .center)
            ctx.restoreGState()
        }
    }

    static func drawGalleryFrameBacking(
        ctx: CGContext,
        outerRect: CGRect,
        innerRect: CGRect,
        material: String,
        placardText: String?,
        showPlacard: Bool,
        scale: CGFloat
    ) {
        let cs = CGColorSpace(name: CGColorSpace.displayP3) ?? CGColorSpaceCreateDeviceRGB()
        let palette: (outer: String, inner: String) = {
            switch material {
            case "walnut": return ("#5D4432", "#3D2B1F")
            case "maple": return ("#D8C09B", "#B89C73")
            case "champagne": return ("#C6B496", "#8E7D60")
            case "matteBlack": return ("#2E2C2A", "#1A1918")
            default: return ("#B8976F", "#8C6B46")
            }
        }()
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 2 * scale, height: 9 * scale), blur: 20 * scale, color: CGColor(colorSpace: cs, components: [0.10, 0.08, 0.06, 0.28])!)
        ctx.setFillColor(cgColor(palette.outer))
        ctx.fill(outerRect)
        ctx.restoreGState()

        if let g = CGGradient(colorsSpace: cs, colors: [cgColor(palette.outer), cgColor(palette.inner)] as CFArray, locations: [0, 1]) {
            ctx.saveGState()
            ctx.addRect(outerRect)
            ctx.clip()
            ctx.drawLinearGradient(g, start: CGPoint(x: outerRect.minX, y: outerRect.minY), end: CGPoint(x: outerRect.maxX, y: outerRect.maxY), options: [])
            ctx.restoreGState()
        }
        let bezel = max(3 * scale, min(outerRect.width, outerRect.height) * 0.042)
        let matRect = outerRect.insetBy(dx: bezel, dy: bezel)
        ctx.setFillColor(cgColor("#FAF7F1"))
        ctx.fill(matRect)
        ctx.setStrokeColor(CGColor(colorSpace: cs, components: [0.15, 0.12, 0.09, 0.22])!)
        ctx.setLineWidth(max(0.6, 1.0 * scale))
        ctx.stroke(innerRect.insetBy(dx: -0.5 * scale, dy: -0.5 * scale))

        if showPlacard, let text = placardText, !text.isEmpty {
            let pw = min(outerRect.width * 0.62, max(48 * scale, outerRect.width * 0.45))
            let ph = max(10 * scale, min(outerRect.width, outerRect.height) * 0.055)
            let pr = CGRect(x: outerRect.midX - pw * 0.5, y: outerRect.maxY + 8 * scale, width: pw, height: ph)
            ctx.setFillColor(cgColor("#FCFBF8", alpha: 0.94))
            ctx.fill(pr)
            ctx.setStrokeColor(cgColor("#3A3530", alpha: 0.14))
            ctx.setLineWidth(max(0.5, 0.8 * scale))
            ctx.stroke(pr)
            drawTopDownText(ctx: ctx, text: text, center: CGPoint(x: pr.midX, y: pr.midY), fontName: "HelveticaNeue", fontSize: max(4, ph * 0.42), color: cgColor("#4E473F", alpha: 0.82), tracking: ph * 0.02, align: .center)
        }
    }

    /// Top-tier optical atmosphere masks (768px world-space gobo images meant to be Gaussian-blurred by CoreImage!)
    static func makeAtmosphereMasks(
        mode: String,
        intensity: Double,
        angleDeg: Double,
        softness: Double,
        warmth: Double,
        fullWidth: Double,
        fullHeight: Double
    ) -> (shadow: CGImage?, light: CGImage?) {
        guard mode != "none" && intensity > 0.01 else { return (nil, nil) }
        let maskW = 768
        let aspect = max(0.25, min(4.0, fullHeight / max(1, fullWidth)))
        let maskH = max(192, min(1024, Int(round(Double(maskW) * aspect))))
        guard let shCtx = makeTopDownContext(width: maskW, height: maskH),
              let liCtx = makeTopDownContext(width: maskW, height: maskH) else { return (nil, nil) }
        shCtx.clear(CGRect(x: 0, y: 0, width: maskW, height: maskH))
        liCtx.clear(CGRect(x: 0, y: 0, width: maskW, height: maskH))

        let cs = CGColorSpace(name: CGColorSpace.displayP3) ?? CGColorSpaceCreateDeviceRGB()
        let w = CGFloat(maskW)
        let h = CGFloat(maskH)
        let diag = hypot(w, h)
        let inten = CGFloat(max(0, min(1, intensity)))
        let wr = CGFloat(max(0, min(1, warmth)))

        let theta = CGFloat((angleDeg - 132) * .pi / 180)
        func project(_ u: CGFloat, _ v: CGFloat) -> CGPoint {
            let x = (u - 0.5) * cos(theta) - (v - 0.5) * sin(theta)
            let y = (v - 0.5) * cos(theta) + (u - 0.5) * sin(theta)
            return CGPoint(x: w * (0.5 + x), y: h * (0.5 + y))
        }
        func sunlight(_ alpha: CGFloat) -> CGColor {
            CGColor(colorSpace: cs,components:[1,(251-22*wr)/255,(244-69*wr)/255,alpha])!
        }

        func drawLeaf(_ c: CGContext, len: CGFloat, wid: CGFloat) {
            c.beginPath()
            c.move(to: CGPoint(x: 0, y: 0))
            c.addQuadCurve(to: CGPoint(x: len, y: 0), control: CGPoint(x: len * 0.42, y: -wid))
            c.addQuadCurve(to: CGPoint(x: 0, y: 0), control: CGPoint(x: len * 0.42, y: wid))
            c.closePath()
            c.fillPath()
        }

        let coolR: CGFloat = max(0.11, 0.155 - 0.03 * wr)
        let coolG: CGFloat = max(0.15, 0.185 - 0.015 * wr)
        let coolB: CGFloat = min(0.32, 0.255 + 0.045 * wr)

        switch mode {
        case "shoji":
            if let glow=CGGradient(colorsSpace:cs,colors:[sunlight(0.19*inten),sunlight(0)] as CFArray,locations:nil){
                liCtx.drawRadialGradient(glow,startCenter:project(0.12,0.25),startRadius:0,endCenter:project(0.12,0.25),endRadius:diag*0.61,options:[])
            }
            for i in -2...6 {
                let t=CGFloat(i)
                let a=inten*0.18*max(0.1,1-abs(t)*0.16)
                shCtx.setStrokeColor(CGColor(colorSpace:cs,components:[coolR,coolG,coolB,a])!)
                shCtx.setLineWidth(diag*(i%3==0 ? 0.018 : 0.007))
                shCtx.move(to:project(0.14+t*0.19,-0.3))
                shCtx.addLine(to:project(0.38+t*0.24,1.3))
                shCtx.strokePath()
            }
        case "windowSun":
            // Architectural perspective casement window beam + cool room ambient shadow outside
            shCtx.setFillColor(CGColor(colorSpace: cs, components: [coolR, coolG, coolB, 0.40 * inten])!)
            shCtx.fill(CGRect(x: 0, y: 0, width: w, height: h))
            // Perspective sunlit quad
            let pTL = project(0.14,0.08)
            let pTR = project(0.72,0.14)
            let pBR = project(0.90,0.92)
            let pBL = project(0.26,0.84)
            let winPath = CGMutablePath()
            winPath.addLines(between: [pTL, pTR, pBR, pBL])
            winPath.closeSubpath()
            shCtx.saveGState()
            shCtx.setBlendMode(.clear)
            shCtx.addPath(winPath)
            shCtx.fillPath()
            shCtx.restoreGState()
            // Casement mullions (2x2 cross bars)
            shCtx.setStrokeColor(CGColor(colorSpace: cs, components: [coolR, coolG, coolB, 0.40 * inten])!)
            shCtx.setLineWidth(diag * 0.022)
            shCtx.beginPath()
            shCtx.move(to: CGPoint(x: (pTL.x + pTR.x) * 0.5, y: (pTL.y + pTR.y) * 0.5))
            shCtx.addLine(to: CGPoint(x: (pBL.x + pBR.x) * 0.5, y: (pBL.y + pBR.y) * 0.5))
            shCtx.move(to: CGPoint(x: (pTL.x + pBL.x) * 0.5, y: (pTL.y + pBL.y) * 0.5))
            shCtx.addLine(to: CGPoint(x: (pTR.x + pBR.x) * 0.5, y: (pTR.y + pBR.y) * 0.5))
            shCtx.strokePath()
            // Honey-gold sunbeam inside window
            liCtx.saveGState()
            liCtx.addPath(winPath)
            liCtx.clip()
            let lg = CGGradient(colorsSpace: cs, colors: [
                sunlight(0.26 * inten),
                CGColor(colorSpace: cs, components: [1.0, 0.90, 0.72, 0.08 * inten])!,
            ] as CFArray, locations: [0, 1])
            if let gr = lg {
                liCtx.drawLinearGradient(gr, start: pTL, end: pBR, options: [])
            }
            liCtx.restoreGState()

        case "venetianSoft":
            // Angled fine louvers with smooth room-width falloff!
            shCtx.saveGState()
            shCtx.translateBy(x: w * 0.5, y: h * 0.5)
            shCtx.rotate(by: CGFloat((angleDeg - 90) * .pi / 180.0))
            let span = diag * 1.1
            let slats = 14
            let pitch = span / CGFloat(slats)
            for i in 0..<slats {
                let y = -span * 0.5 + CGFloat(i) * pitch
                let falloff = max(0.08, 1.0 - CGFloat(i) / CGFloat(slats) * 0.88)
                shCtx.setFillColor(CGColor(colorSpace: cs, components: [coolR, coolG, coolB, 0.34 * inten * falloff])!)
                shCtx.fill(CGRect(x: -span * 0.6, y: y, width: span * 1.2, height: pitch * 0.44))
            }
            shCtx.restoreGState()
            liCtx.saveGState()
            let lg = CGGradient(colorsSpace: cs, colors: [
                sunlight(0.22 * inten),
                CGColor(colorSpace: cs, components: [1.0, 0.92, 0.76, 0.0])!,
            ] as CFArray, locations: [0, 1])
            if let gr = lg {
                liCtx.drawLinearGradient(gr, start: CGPoint(x: 0, y: 0), end: CGPoint(x: w * 0.85, y: h * 0.85), options: [])
            }
            liCtx.restoreGState()

        case "prismWarm":
            // Diagonal warm sunbeam + ultra-delicate pastel spectral caustic shimmer in corner
            let beam = CGGradient(colorsSpace: cs, colors: [
                sunlight(0.22 * inten),
                CGColor(colorSpace: cs, components: [1.0, 0.90, 0.74, 0.06 * inten])!,
                CGColor(colorSpace: cs, components: [1.0, 0.90, 0.74, 0.0])!,
            ] as CFArray, locations: [0, 0.45, 1])
            if let gr = beam {
                liCtx.drawRadialGradient(gr, startCenter: project(0.12,0.10), startRadius: 0, endCenter: project(0.12,0.10), endRadius: diag * 0.62, options: [])
            }
            let rainbow: [(CGFloat, CGFloat, CGFloat, CGFloat, CGFloat)] = [
                (0.98, 0.68, 0.68, 0.20, 0.16),
                (0.99, 0.88, 0.62, 0.24, 0.18),
                (0.72, 0.92, 0.78, 0.27, 0.20),
                (0.68, 0.82, 0.98, 0.30, 0.22),
            ]
            for (cr, cg, cb, cx, cy) in rainbow {
                let rg = CGGradient(colorsSpace: cs, colors: [
                    CGColor(colorSpace: cs, components: [cr, cg, cb, 0.16 * inten])!,
                    CGColor(colorSpace: cs, components: [cr, cg, cb, 0.0])!,
                ] as CFArray, locations: [0, 1])
                if let g = rg {
                    liCtx.drawRadialGradient(g, startCenter: project(cx,cy), startRadius: 0, endCenter: project(cx,cy), endRadius: diag * 0.12, options: [])
                }
            }
            // Subtle cool shadow on opposite corner for depth
            let shg = CGGradient(colorsSpace: cs, colors: [
                CGColor(colorSpace: cs, components: [0.16, 0.19, 0.25, 0.0])!,
                CGColor(colorSpace: cs, components: [0.16, 0.19, 0.25, 0.18 * inten])!,
            ] as CFArray, locations: [0.35, 1])
            if let g = shg {
                shCtx.drawRadialGradient(g, startCenter: project(0.12,0.10), startRadius: diag * 0.2, endCenter: project(0.85,0.85), endRadius: diag * 0.8, options: [.drawsAfterEndLocation])
            }

        case "goldenRim":
            // Directional golden-hour key light wash + cool twilight shadow depth
            let warmG = CGGradient(colorsSpace: cs, colors: [
                CGColor(colorSpace: cs, components: [1.0, 0.78 + 0.12 * (1 - wr), 0.48 + 0.28 * (1 - wr), 0.32 * inten])!,
                CGColor(colorSpace: cs, components: [1.0, 0.82, 0.56, 0.10 * inten])!,
                CGColor(colorSpace: cs, components: [1.0, 0.86, 0.68, 0.0])!,
            ] as CFArray, locations: [0, 0.42, 1])
            if let g = warmG {
                liCtx.drawLinearGradient(g, start: project(0,0), end: project(1,0.88), options: [.drawsBeforeStartLocation,.drawsAfterEndLocation])
            }
            let coolG = CGGradient(colorsSpace: cs, colors: [
                CGColor(colorSpace: cs, components: [coolR, coolG, min(0.34, coolB + 0.02), 0.0])!,
                CGColor(colorSpace: cs, components: [coolR, coolG, min(0.34, coolB + 0.02), 0.28 * inten])!,
            ] as CFArray, locations: [0.38, 1])
            if let g = coolG {
                shCtx.drawLinearGradient(g, start: project(0.1,0.1), end: project(1,1), options: [.drawsBeforeStartLocation,.drawsAfterEndLocation])
            }

        default: // "komorebi" — botanical curved boughs + clustered pointed lanceolate leaves!
            shCtx.translateBy(x:w/2,y:h/2)
            shCtx.scaleBy(x:w,y:h)
            shCtx.rotate(by:theta)
            shCtx.scaleBy(x:1/w,y:1/h)
            shCtx.translateBy(x: -w/2,y: -h/2)
            var rng = RNG(seed: 0x2026B07A)
            let branches: [(CGPoint, CGPoint, CGPoint, Int)] = [
                (CGPoint(x: -w * 0.05, y: h * 0.06), CGPoint(x: w * 0.18, y: h * 0.20), CGPoint(x: w * 0.36, y: h * 0.08), 16),
                (CGPoint(x: -w * 0.04, y: h * 0.44), CGPoint(x: w * 0.14, y: h * 0.52), CGPoint(x: w * 0.29, y: h * 0.38), 12),
                (CGPoint(x: w * 1.05, y: h * 0.18), CGPoint(x: w * 0.84, y: h * 0.28), CGPoint(x: w * 0.72, y: h * 0.14), 13),
                (CGPoint(x: w * 0.88, y: h * 1.04), CGPoint(x: w * 0.76, y: h * 0.84), CGPoint(x: w * 0.92, y: h * 0.70), 11),
            ]
            shCtx.setStrokeColor(CGColor(colorSpace: cs, components: [0.15, 0.19, 0.17, 0.32 * inten])!)
            shCtx.setFillColor(CGColor(colorSpace: cs, components: [0.15, 0.19, 0.17, 0.28 * inten])!)
            for (p0, cp, p2, leaves) in branches {
                shCtx.setLineWidth(max(3, diag * 0.009))
                shCtx.setLineCap(.round)
                shCtx.beginPath()
                shCtx.move(to: p0)
                shCtx.addQuadCurve(to: p2, control: cp)
                shCtx.strokePath()
                for i in 0..<leaves {
                    let t = CGFloat(rng.range(0.08, 0.98))
                    let omt = 1 - t
                    let bx = omt * omt * p0.x + 2 * omt * t * cp.x + t * t * p2.x
                    let by = omt * omt * p0.y + 2 * omt * t * cp.y + t * t * p2.y
                    let side: CGFloat = i % 2 == 0 ? 1 : -1
                    let tangent = atan2(omt*(cp.y-p0.y)+t*(p2.y-cp.y), omt*(cp.x-p0.x)+t*(p2.x-cp.x))
                    let ang = tangent + side * CGFloat(rng.range(0.42,1.47))
                    let lLen = diag * CGFloat(rng.range(0.055, 0.105))
                    let lWid = lLen * CGFloat(rng.range(0.24, 0.36))
                    shCtx.saveGState()
                    shCtx.translateBy(x: bx,y: by)
                    shCtx.rotate(by: ang)
                    drawLeaf(shCtx, len: lLen, wid: lWid)
                    shCtx.restoreGState()
                }
            }
            // Dappled sunlit bokeh openings across center & edges
            for _ in 0..<14 {
                let pos = project(CGFloat(rng.range(0.08,0.92)),CGFloat(rng.range(0.08,0.90)))
                let px = pos.x, py = pos.y
                let r = diag * CGFloat(rng.range(0.06, 0.16)) * CGFloat(max(0.65, softness))
                let g = CGGradient(colorsSpace: cs, colors: [
                    CGColor(colorSpace: cs, components: [1.0, 0.94 + 0.04 * (1 - wr), 0.78 + 0.16 * (1 - wr), 0.16 * inten])!,
                    CGColor(colorSpace: cs, components: [1.0, 0.93, 0.76, 0.0])!,
                ] as CFArray, locations: [0, 1])
                if let gr = g {
                    liCtx.drawRadialGradient(gr, startCenter: CGPoint(x: px, y: py), startRadius: 0, endCenter: CGPoint(x: px, y: py), endRadius: r, options: [])
                }
            }
        }
        return (shCtx.makeImage(), liCtx.makeImage())
    }

    /// Master Canvas Outer Framing Border (works identically across ALL 6 templates!)
    static func drawCanvasOuterFrame(
        ctx: CGContext,
        frame: RenderCanvasFrameConfig,
        tileRect: RenderCanvasRect,
        fullWidth: Double,
        fullHeight: Double,
        exportScale: Double
    ) {
        guard frame.style != "none" else { return }
        let fw = CGFloat(fullWidth)
        let fh = CGFloat(fullHeight)
        let inset = CGFloat(min(fullWidth, fullHeight) * max(0.015, min(0.11, frame.widthRatio)))
        let ox = -CGFloat(tileRect.x)
        let oy = -CGFloat(tileRect.y)
        let outer = CGRect(x: ox, y: oy, width: fw, height: fh)
        let inner = outer.insetBy(dx: inset, dy: inset)
        let cs = CGColorSpace(name: CGColorSpace.displayP3) ?? CGColorSpaceCreateDeviceRGB()

        // Create hollow frame ring clip using even-odd rule so inner photo area is untouched
        ctx.saveGState()
        let ring = CGMutablePath()
        ring.addRect(outer)
        ring.addRect(inner)
        ctx.addPath(ring)
        ctx.clip(using: .evenOdd)

        let outerBand = inset * (frame.style == "galleryMat" || frame.style == "paperBorder" || frame.style == "filmMask" ? 0.0 : 0.42)
        switch frame.style {
        case "paperBorder":
            ctx.setFillColor(cgColor("#FCF9F2"))
            ctx.fill(outer)
        case "filmMask":
            ctx.setFillColor(cgColor("#1D1C1A"))
            ctx.fill(outer)
        case "galleryMat":
            ctx.setFillColor(cgColor(frame.matColor))
            ctx.fill(outer)
        default: // oakFrame, walnutFrame, champagneFrame, matteBlack (outer molding + inner mat!)
            ctx.setFillColor(cgColor(frame.matColor))
            ctx.fill(outer)
            let cols: (c1: CGColor, c2: CGColor) = {
                switch frame.style {
                case "walnutFrame": return (cgColor("#6B4E39"), cgColor("#463122"))
                case "champagneFrame": return (cgColor("#D9CAAE"), cgColor("#A59374"))
                case "matteBlack": return (cgColor("#353330"), cgColor("#1E1D1B"))
                default: return (cgColor("#C8A77E"), cgColor("#9A7850")) // oakFrame
                }
            }()
            // 4 mitered trapezoidal molding bars (top, bottom, left, right)
            let bars: [([CGPoint], CGPoint, CGPoint)] = [
                ([CGPoint(x: ox, y: oy), CGPoint(x: ox + fw, y: oy), CGPoint(x: ox + fw - outerBand, y: oy + outerBand), CGPoint(x: ox + outerBand, y: oy + outerBand)], CGPoint(x: ox, y: oy), CGPoint(x: ox, y: oy + outerBand)),
                ([CGPoint(x: ox, y: oy + fh), CGPoint(x: ox + fw, y: oy + fh), CGPoint(x: ox + fw - outerBand, y: oy + fh - outerBand), CGPoint(x: ox + outerBand, y: oy + fh - outerBand)], CGPoint(x: ox, y: oy + fh - outerBand), CGPoint(x: ox, y: oy + fh)),
                ([CGPoint(x: ox, y: oy), CGPoint(x: ox + outerBand, y: oy + outerBand), CGPoint(x: ox + outerBand, y: oy + fh - outerBand), CGPoint(x: ox, y: oy + fh)], CGPoint(x: ox, y: oy), CGPoint(x: ox + outerBand, y: oy)),
                ([CGPoint(x: ox + fw, y: oy), CGPoint(x: ox + fw - outerBand, y: oy + outerBand), CGPoint(x: ox + fw - outerBand, y: oy + fh - outerBand), CGPoint(x: ox + fw, y: oy + fh)], CGPoint(x: ox + fw - outerBand, y: oy), CGPoint(x: ox + fw, y: oy)),
            ]
            for (pts, s0, s1) in bars {
                ctx.saveGState()
                let bp = CGMutablePath()
                bp.addLines(between: pts); bp.closeSubpath()
                ctx.addPath(bp); ctx.clip()
                if let gr = CGGradient(colorsSpace: cs, colors: [cols.c1, cols.c2] as CFArray, locations: [0, 1]) {
                    ctx.drawLinearGradient(gr, start: s0, end: s1, options: [])
                }
                ctx.restoreGState()
            }
            // Miter corner hairlines
            ctx.setStrokeColor(CGColor(colorSpace: cs, components: [0.08, 0.06, 0.04, 0.25])!)
            ctx.setLineWidth(max(1.0, 1.4 * CGFloat(exportScale)))
            ctx.beginPath()
            ctx.move(to: CGPoint(x: ox, y: oy)); ctx.addLine(to: CGPoint(x: ox + outerBand, y: oy + outerBand))
            ctx.move(to: CGPoint(x: ox + fw, y: oy)); ctx.addLine(to: CGPoint(x: ox + fw - outerBand, y: oy + outerBand))
            ctx.move(to: CGPoint(x: ox, y: oy + fh)); ctx.addLine(to: CGPoint(x: ox + outerBand, y: oy + fh - outerBand))
            ctx.move(to: CGPoint(x: ox + fw, y: oy + fh)); ctx.addLine(to: CGPoint(x: ox + fw - outerBand, y: oy + fh - outerBand))
            ctx.strokePath()
        }
        ctx.restoreGState()

        // Inner mat recessed shadow & hairline bevel
        ctx.saveGState()
        ctx.setStrokeColor(CGColor(colorSpace: cs, components: [0.14, 0.11, 0.08, frame.style == "filmMask" ? 0.35 : 0.20])!)
        ctx.setLineWidth(max(1.2, 2.2 * CGFloat(exportScale)))
        ctx.stroke(inner)
        if frame.innerLine {
            let lineOff = max(4, inset * 0.16)
            ctx.setStrokeColor(CGColor(colorSpace: cs, components: [frame.style == "filmMask" ? 1 : 0.24, frame.style == "filmMask" ? 1 : 0.21, frame.style == "filmMask" ? 1 : 0.18, 0.22])!)
            ctx.setLineWidth(max(0.8, 1.0 * CGFloat(exportScale)))
            ctx.stroke(inner.insetBy(dx: -lineOff, dy: -lineOff))
        }
        ctx.restoreGState()

        // Optional museum engraved bottom mat caption
        if frame.showCaption && !frame.captionText.isEmpty {
            let matH = inset - outerBand
            let fs = max(8, min(matH * 0.32, 26 * CGFloat(exportScale)))
            let cy = oy + fh - outerBand - matH * 0.5
            let ink = frame.style == "filmMask" ? cgColor("#E8E2D6", alpha: 0.78) : cgColor("#4A443D", alpha: 0.78)
            drawTopDownText(ctx: ctx, text: frame.captionText, center: CGPoint(x: ox + fw * 0.5, y: cy), fontName: "HiraMinProN-W3", fontSize: fs, color: ink, tracking: fs * 0.24, align: .center)
        }
    }

    static func drawYearEndStamp(
        ctx: CGContext,
        stamp: RenderStampConfig,
        totalPhotos: Int,
        totalHDR: Int,
        totalLive: Int,
        tileRect: RenderCanvasRect,
        fullWidth: Double,
        fullHeight: Double,
        exportScale: Double
    ) {
        guard stamp.enabled else { return }
        let s = CGFloat(exportScale * stamp.scale)
        let baseSize = max(24 * s, min(CGFloat(fullWidth), CGFloat(fullHeight)) * 0.032 * CGFloat(stamp.scale))

        let cx: CGFloat
        let cy: CGFloat
        let align: TextAlign
        let margin = min(CGFloat(fullWidth), CGFloat(fullHeight)) * 0.055

        switch stamp.position {
        case "top-center":
            cx = CGFloat(fullWidth) * 0.5; cy = margin + baseSize; align = .center
        case "center-overlay":
            cx = CGFloat(fullWidth) * 0.5; cy = CGFloat(fullHeight) * 0.5; align = .center
        case "top-left":
            cx = margin; cy = margin + baseSize; align = .left
        case "bottom-center":
            cx = CGFloat(fullWidth) * 0.5; cy = CGFloat(fullHeight) - margin - baseSize * 0.9; align = .center
        default: // bottom-right
            cx = CGFloat(fullWidth) - margin; cy = CGFloat(fullHeight) - margin - baseSize * 0.9; align = .right
        }

        let lx = cx - CGFloat(tileRect.x)
        let ly = cy - CGFloat(tileRect.y)
        let cardW = baseSize * 13.8
        let cardH = baseSize * 3.9
        let cardX = align == .center ? lx - cardW * 0.5 : align == .right ? lx - cardW : lx
        let cardRect = CGRect(x: cardX, y: ly - cardH * 0.5, width: cardW, height: cardH)
        if !cardRect.intersects(CGRect(x: 0, y: 0, width: tileRect.width, height: tileRect.height)) {
            return
        }

        if stamp.style == "framedCard" {
            let cs = CGColorSpace(name: CGColorSpace.displayP3) ?? CGColorSpaceCreateDeviceRGB()
            ctx.saveGState()
            ctx.setShadow(offset: CGSize(width: 0, height: 6 * s), blur: 18 * s, color: CGColor(colorSpace: cs, components: [0.1, 0.08, 0.06, 0.22])!)
            ctx.setFillColor(cgColor("#FCF9F2", alpha: 0.94))
            ctx.fill(cardRect)
            ctx.restoreGState()
            ctx.setStrokeColor(cgColor(stamp.inkColor, alpha: 0.22))
            ctx.setLineWidth(max(1.0, 1.4 * s))
            ctx.stroke(cardRect.insetBy(dx: 8 * s, dy: 8 * s))
        }

        let textX = stamp.style == "framedCard" ? cardRect.midX : lx
        let textAlign: TextAlign = stamp.style == "framedCard" ? .center : align

        drawTopDownText(
            ctx: ctx,
            text: stamp.title,
            center: CGPoint(x: textX, y: ly - baseSize * 0.36),
            fontName: "HiraginoSans-W4",
            fontSize: baseSize,
            color: cgColor(stamp.inkColor, alpha: 0.94),
            tracking: baseSize * 0.14,
            align: textAlign
        )
        var sub = stamp.subtitle
        if stamp.showStats {
            let stats = "\(totalPhotos) PHOTOS · \(totalHDR) HDR · \(totalLive) LIVE"
            sub = sub.isEmpty ? stats : "\(sub)  ·  \(stats)"
        }
        if !sub.isEmpty {
            drawTopDownText(
                ctx: ctx,
                text: sub,
                center: CGPoint(x: textX, y: ly + baseSize * 0.66),
                fontName: "HelveticaNeue",
                fontSize: baseSize * 0.26,
                color: cgColor(stamp.inkColor, alpha: 0.66),
                tracking: baseSize * 0.07,
                align: textAlign
            )
        }
    }

    enum TextAlign { case left, center, right }

    static func drawTopDownText(
        ctx: CGContext,
        text: String,
        center: CGPoint,
        fontName: String,
        fontSize: CGFloat,
        color: CGColor,
        tracking: CGFloat = 0,
        align: TextAlign = .center
    ) {
        guard !text.isEmpty, fontSize >= 3 else { return }
        let font = CTFontCreateWithName(fontName as CFString, fontSize, nil)
        let attrs: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): color,
            NSAttributedString.Key(kCTKernAttributeName as String): tracking,
        ]
        let attrStr = NSAttributedString(string: text, attributes: attrs)
        let line = CTLineCreateWithAttributedString(attrStr)
        var ascent: CGFloat = 0, descent: CGFloat = 0, leading: CGFloat = 0
        let width = CGFloat(CTLineGetTypographicBounds(line, &ascent, &descent, &leading))

        let drawX: CGFloat
        switch align {
        case .left: drawX = center.x
        case .center: drawX = center.x - width * 0.5
        case .right: drawX = center.x - width
        }

        // CoreText expects Y-up, so flip locally back to Y-up around center.y!
        ctx.saveGState()
        ctx.translateBy(x: drawX, y: center.y + (ascent - descent) * 0.5)
        ctx.scaleBy(x: 1, y: -1)
        ctx.textPosition = .zero
        CTLineDraw(line, ctx)
        ctx.restoreGState()
    }

    // MARK: - Photorealistic 3D 35mm Film Hardware (Leader Tongue & Metallic Canister)

    private static func drawTopDownImage(ctx: CGContext, image: CGImage, in rect: CGRect) {
        ctx.saveGState()
        ctx.translateBy(x: rect.minX, y: rect.minY + rect.height)
        ctx.scaleBy(x: 1, y: -1)
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: rect.width, height: rect.height))
        ctx.restoreGState()
    }

    static func drawFilmHardware(
        ctx: CGContext,
        d: RenderDecoration,
        filmCfg: RenderFilmConfig,
        exportScale: CGFloat,
        usePbr3D: Bool = false
    ) {
        let lead = CGFloat(d.leadWidth ?? 0)
        let tail = CGFloat(d.tailWidth ?? 0)
        if lead <= 0 && tail <= 0 { return }

        let v = d.orientation == "vertical"
        let w = CGFloat(v ? d.height : d.width)
        let h = CGFloat(v ? d.width : d.height)

        let stockBase: String
        let defaultEdge: String
        let sprocketCut: String
        switch filmCfg.stockColor {
        case "warmSepia": (stockBase, defaultEdge, sprocketCut) = ("#2F2620", "#E8C07D", "#F2EDE4")
        case "softSlate": (stockBase, defaultEdge, sprocketCut) = ("#273033", "#B7D4C9", "#ECECE7")
        case "ivoryLight": (stockBase, defaultEdge, sprocketCut) = ("#F5F2EB", "#6F6457", "#DDD6CA")
        default: (stockBase, defaultEdge, sprocketCut) = ("#1E1D1B", "#D9AE68", "#EFECE6")
        }
        let edgeInk: String = {
            if let custom = filmCfg.edgeInk, !custom.isEmpty { return custom }
            if filmCfg.stockColor == "ivoryLight" { return defaultEdge }
            if filmCfg.style == "cinema35" { return "#ef9270" }
            if filmCfg.style == "fuji120" { return "#a9d8bf" }
            return defaultEdge
        }()

        let canKind = (filmCfg.cartridge != nil && filmCfg.cartridge != "none") ? PBRStudioRenderer.normalizeStock(filmCfg.cartridge) : nil
        let showSprockets = (filmCfg.style == "kodak35" || filmCfg.style == "cinema35") && filmCfg.showSprockets
        let perfScale = CGFloat(filmCfg.perforationScale ?? 1.0)
        let lightbox = filmCfg.lightboxGlow ?? true
        let startCap = d.rollCapStart ?? (lead > 0 ? (canKind != nil && (filmCfg.leader ?? false) ? "both" : canKind != nil ? "canister" : "leader") : "none")
        let endCap = d.rollCapEnd ?? "none"

        if lead > 0 && startCap != "none" {
            if startCap == "both", let ck = canKind {
                let canDepth = min(lead * 0.58, h * 0.94)
                let tongueLen = max(8, lead - canDepth)
                ctx.saveGState()
                ctx.translateBy(x: canDepth, y: 0)
                drawLeaderTongue(ctx: ctx, len: tongueLen, h: h, baseHex: stockBase, edgeInk: edgeInk, lightbox: lightbox, sprocketCut: sprocketCut, showSprockets: showSprockets, perfScale: perfScale, side: "start", totalW: tongueLen, scale: exportScale)
                ctx.restoreGState()
                drawFilmCanister3D(ctx: ctx, slotX: 0, slotW: canDepth, stripH: h, kind: ck, filmLabel: filmCfg.filmLabel, side: "start", scale: exportScale, usePbr3D: usePbr3D)
            } else if startCap == "leader" {
                drawLeaderTongue(ctx: ctx, len: lead, h: h, baseHex: stockBase, edgeInk: edgeInk, lightbox: lightbox, sprocketCut: sprocketCut, showSprockets: showSprockets, perfScale: perfScale, side: "start", totalW: w, scale: exportScale)
            } else if startCap == "canister", let ck = canKind {
                drawFilmCanister3D(ctx: ctx, slotX: 0, slotW: lead, stripH: h, kind: ck, filmLabel: filmCfg.filmLabel, side: "start", scale: exportScale, usePbr3D: usePbr3D)
            }
        }

        if tail > 0 && endCap != "none" {
            if endCap == "leader" {
                drawLeaderTongue(ctx: ctx, len: tail, h: h, baseHex: stockBase, edgeInk: edgeInk, lightbox: lightbox, sprocketCut: sprocketCut, showSprockets: showSprockets, perfScale: perfScale, side: "end", totalW: w, scale: exportScale)
            } else if endCap == "canister", let ck = canKind {
                drawFilmCanister3D(ctx: ctx, slotX: w - tail, slotW: tail, stripH: h, kind: ck, filmLabel: filmCfg.filmLabel, side: "end", scale: exportScale, usePbr3D: usePbr3D)
            }
        }
    }

    private static func drawLeaderTongue(
        ctx: CGContext, len: CGFloat, h: CGFloat, baseHex: String, edgeInk: String,
        lightbox: Bool, sprocketCut: String, showSprockets: Bool, perfScale: CGFloat,
        side: String, totalW: CGFloat, scale: CGFloat
    ) {
        if len <= 4 || h <= 4 { return }
        let cs = CGColorSpace(name: CGColorSpace.displayP3) ?? CGColorSpaceCreateDeviceRGB()
        ctx.saveGState()
        if side == "end" {
            ctx.translateBy(x: totalW, y: 0)
            ctx.scaleBy(x: -1, y: 1)
        }

        let rNose = min(h * 0.085, len * 0.14)
        let tipH = h * 0.50
        let sStart = len * 0.24
        let sEnd = len * 0.72

        let path = CGMutablePath()
        path.move(to: CGPoint(x: len + 1.5, y: 0))
        path.addLine(to: CGPoint(x: rNose, y: 0))
        path.addQuadCurve(to: CGPoint(x: 0, y: rNose), control: CGPoint(x: 0, y: 0))
        path.addLine(to: CGPoint(x: 0, y: tipH - rNose))
        path.addQuadCurve(to: CGPoint(x: rNose, y: tipH), control: CGPoint(x: 0, y: tipH))
        path.addLine(to: CGPoint(x: sStart, y: tipH))
        path.addCurve(
            to: CGPoint(x: sEnd, y: h),
            control1: CGPoint(x: sStart + (sEnd - sStart) * 0.52, y: tipH),
            control2: CGPoint(x: sStart + (sEnd - sStart) * 0.42, y: h)
        )
        path.addLine(to: CGPoint(x: len + 1.5, y: h))
        path.closeSubpath()

        // Backlit bleed glow beneath tongue when lightboxGlow is active
        ctx.saveGState()
        if lightbox {
            ctx.setShadow(offset: .zero, blur: max(4, h * 0.068 * scale), color: cgColor("#FFF8DC", alpha: 0.82))
            ctx.addPath(path)
            ctx.setFillColor(cgColor(baseHex))
            ctx.fillPath()
        }
        ctx.setShadow(offset: CGSize(width: h * 0.008 * scale, height: -h * (lightbox ? 0.012 : 0.024) * scale), blur: max(2, h * (lightbox ? 0.025 : 0.045) * scale), color: cgColor("#1C140C", alpha: lightbox ? 0.18 : 0.32))
        ctx.addPath(path)
        ctx.setFillColor(cgColor(baseHex))
        ctx.fillPath()
        ctx.restoreGState()

        ctx.saveGState()
        ctx.addPath(path)
        ctx.clip()
        if let grad = CGGradient(colorsSpace: cs, colors: [
            cgColor("#FFF8E8", alpha: 0.13), cgColor("#FFFFFF", alpha: 0.03),
            cgColor("#0A0704", alpha: 0.06), cgColor("#0A0704", alpha: 0.26)
        ] as CFArray, locations: [0, 0.24, 0.76, 1]) {
            ctx.drawLinearGradient(grad, start: .zero, end: CGPoint(x: 0, y: h), options: [])
        }
        ctx.setStrokeColor(cgColor("#FFEDDB", alpha: 0.24))
        ctx.setLineWidth(max(0.6, h * 0.006))
        ctx.move(to: CGPoint(x: 0, y: h * 0.01))
        ctx.addLine(to: CGPoint(x: len + 1, y: h * 0.01))
        ctx.strokePath()
        ctx.restoreGState()

        if showSprockets {
            let rim = h * 0.15
            let ph = rim * 0.44 * perfScale
            let pw = ph * 0.78
            let step = rim * 0.82
            let holeCol = cgColor(lightbox ? "#FAF7F0" : sprocketCut)

            func punch(_ cx: CGFloat, _ cy: CGFloat) {
                let px = cx - pw * 0.5, py = cy - ph * 0.5
                if lightbox {
                    ctx.saveGState()
                    ctx.setShadow(offset: .zero, blur: max(3, rim * 0.30 * scale), color: cgColor("#FFF6D6", alpha: 0.92))
                    ctx.setFillColor(cgColor("#FFF9E2", alpha: 0.52))
                    ctx.addPath(CGPath(roundedRect: CGRect(x: px - rim * 0.05, y: py - rim * 0.05, width: pw + rim * 0.10, height: ph + rim * 0.10), cornerWidth: ph * 0.32, cornerHeight: ph * 0.32, transform: nil))
                    ctx.fillPath()
                    ctx.restoreGState()
                }
                ctx.setFillColor(cgColor("#080604", alpha: 0.68))
                ctx.addPath(CGPath(roundedRect: CGRect(x: px - rim * 0.04, y: py - rim * 0.045, width: pw + rim * 0.08, height: ph + rim * 0.09), cornerWidth: ph * 0.24, cornerHeight: ph * 0.24, transform: nil))
                ctx.fillPath()
                ctx.setFillColor(holeCol)
                let inner = CGPath(roundedRect: CGRect(x: px, y: py, width: pw, height: ph), cornerWidth: ph * 0.20, cornerHeight: ph * 0.20, transform: nil)
                ctx.addPath(inner)
                ctx.fillPath()
                ctx.setStrokeColor(cgColor(lightbox ? "#FFF4D2" : "#BFAF8E", alpha: lightbox ? 0.68 : 0.38))
                ctx.setLineWidth(max(0.4, rim * 0.025))
                ctx.addPath(inner)
                ctx.strokePath()
            }

            let topCount = max(2, Int((len - rim * 0.3) / step))
            for i in 0..<topCount {
                let cx = len - (CGFloat(i) + 0.5) * step
                if cx - pw * 0.5 < rNose * 0.55 { break }
                punch(cx, rim * 0.35)
            }
            let bottomCount = max(1, Int((len - sEnd - rim * 0.1) / step))
            for i in 0..<bottomCount {
                let cx = len - (CGFloat(i) + 0.5) * step
                if cx - pw * 0.5 < sEnd + rim * 0.12 { break }
                punch(cx, h - rim * 0.35)
            }
        }

        ctx.saveGState()
        let tx = len * 0.54, ty = h * 0.31
        if side == "end" {
            ctx.translateBy(x: tx, y: ty)
            ctx.scaleBy(x: -1, y: 1)
            ctx.translateBy(x: -tx, y: -ty)
        }
        let fs = max(5, min(h * 0.068, len * 0.105))
        drawTopDownText(ctx: ctx, text: side == "start" ? "START ▶" : "◀ END", center: CGPoint(x: tx, y: ty), fontName: "Menlo-Bold", fontSize: fs, color: cgColor(edgeInk, alpha: 0.78))
        ctx.restoreGState()
        ctx.restoreGState()
    }

    private static func drawFilmCanister3D(
        ctx: CGContext, slotX: CGFloat, slotW: CGFloat, stripH: CGFloat,
        kind: String, filmLabel: String, side: String, scale: CGFloat,
        usePbr3D: Bool = false
    ) {
        if slotW <= 8 || stripH <= 8 { return }
        let normKind = PBRStudioRenderer.normalizeStock(kind)
        let lipSide = side == "start" ? "right" : "left"
        let stripSpanV = PBRStudioRenderer.stripBotV - PBRStudioRenderer.stripTopV
        let spriteH = stripH / stripSpanV
        let spriteW = spriteH * PBRStudioRenderer.canisterAspect
        let pixelH = spriteH * scale
        let renderW = pixelH > 1100 ? 1280 : pixelH > 680 ? 960 : 640
        let renderH = Int(CGFloat(renderW) / PBRStudioRenderer.canisterAspect)

        if usePbr3D, let pbr = PBRStudioRenderer.cachedCanisterCGImage(stock: normKind, lipSide: lipSide, width: renderW, height: renderH) {
            let seamX = side == "start" ? (slotX + slotW) : slotX
            let seamU = side == "start" ? PBRStudioRenderer.seamURight : PBRStudioRenderer.seamULeft
            let spriteX = seamX - seamU * spriteW
            let spriteY = -PBRStudioRenderer.stripTopV * spriteH
            let cs = CGColorSpace(name: CGColorSpace.displayP3) ?? CGColorSpaceCreateDeviceRGB()

            // Soft Ambient Occlusion shadow cast onto the adjacent 35mm strip tucking into the velvet mouth
            let aoW = stripH * 0.24
            if let ao = CGGradient(colorsSpace: cs, colors: [
                cgColor("#060504", alpha: 0.64), cgColor("#0C0906", alpha: 0.20), cgColor("#0C0906", alpha: 0.0)
            ] as CFArray, locations: [0, 0.42, 1]) {
                ctx.saveGState()
                let aoRect = side == "start"
                    ? CGRect(x: seamX - 1, y: 0, width: aoW + 1, height: stripH)
                    : CGRect(x: seamX - aoW, y: 0, width: aoW + 1, height: stripH)
                ctx.clip(to: aoRect)
                let p0 = CGPoint(x: seamX, y: 0)
                let p1 = CGPoint(x: side == "start" ? seamX + aoW : seamX - aoW, y: 0)
                ctx.drawLinearGradient(ao, start: p0, end: p1, options: [])
                ctx.restoreGState()
            }

            drawTopDownImage(ctx: ctx, image: pbr, in: CGRect(x: spriteX, y: spriteY, width: spriteW, height: spriteH))
            return
        }

        // Upgraded Classic 2D — authentic 6 real film stocks, upright un-mirrored typography for BOTH start & end!
        struct Stock2DPal {
            let body: String, secondaryBand: String?, headerBand: String, ink: String, accent: String
            let brand: String, brandColor: String?, series: String?, seriesColor: String?
            let iso: String, isoColor: String?, sub: String, exp: String, dxBg: String, seedOffset: Int
        }
        let pal: Stock2DPal = {
            switch normKind {
            case "kodakPortra400":
                return Stock2DPal(body: "#D1AD64", secondaryBand: nil, headerBand: "#2A221B", ink: "#2A1E14", accent: "#C92A1E", brand: "Kodak", brandColor: "#F7D469", series: "PORTRA", seriesColor: "#2A1E14", iso: "400", isoColor: "#C92A1E", sub: "PROFESSIONAL COLOR NEGATIVE", exp: "36 exp.", dxBg: "#191614", seedOffset: 1)
            case "kodakUltramax400":
                return Stock2DPal(body: "#F4B618", secondaryBand: "#16469A", headerBand: "#141416", ink: "#11100E", accent: "#CA231A", brand: "Kodak", brandColor: nil, series: "ULTRAMAX", seriesColor: "#FFFFFF", iso: "400", isoColor: nil, sub: "35mm color print film · GC", exp: "36 exp.", dxBg: "#141416", seedOffset: 2)
            case "fujiSuperia400":
                return Stock2DPal(body: "#0D6A47", secondaryBand: "#083B28", headerBand: "#093E2A", ink: "#F7F6F0", accent: "#DF2826", brand: "FUJIFILM", brandColor: nil, series: "SUPERIA X-TRA", seriesColor: "#E7F3E6", iso: "400", isoColor: nil, sub: "CH 135-36 · PROCESS C-41", exp: "36 exp.", dxBg: "#0B1611", seedOffset: 3)
            case "ilfordHp5":
                return Stock2DPal(body: "#DFDDD6", secondaryBand: "#151517", headerBand: "#151517", ink: "#151517", accent: "#A5A9AF", brand: "ILFORD", brandColor: "#F7F7F5", series: "HP5 PLUS", seriesColor: "#4B4D52", iso: "400", isoColor: nil, sub: "BLACK & WHITE · 36 EXP", exp: "36 exp.", dxBg: "#141416", seedOffset: 4)
            case "cinestill800t":
                return Stock2DPal(body: "#E5DDD0", secondaryBand: "#B62A22", headerBand: "#1D1A18", ink: "#1D1A18", accent: "#B62A22", brand: "CineStill", brandColor: "#F7F3EA", series: "TUNGSTEN", seriesColor: "#1D1A18", iso: "800T", isoColor: "#B62A22", sub: "MOTION PICTURE · C-41", exp: "36 exp.", dxBg: "#171514", seedOffset: 5)
            default:
                return Stock2DPal(body: "#F4B41A", secondaryBand: nil, headerBand: "#161412", ink: "#151311", accent: "#C9241B", brand: "Kodak", brandColor: nil, series: "GOLD", seriesColor: "#C9241B", iso: "200", isoColor: nil, sub: "GB 135-36 · color print film", exp: "36 exp.", dxBg: "#161412", seedOffset: 0)
            }
        }()

        let lipRight = side == "start"
        let cs = CGColorSpace(name: CGColorSpace.displayP3) ?? CGColorSpaceCreateDeviceRGB()
        ctx.saveGState()
        ctx.translateBy(x: slotX, y: 0)

        let lipW = min(slotW * 0.14, stripH * 0.105)
        let cylW = min(slotW - lipW * 0.85, stripH * 0.72)
        let cylX = lipRight ? slotW - lipW * 0.78 - cylW : lipW * 0.78
        let lipX = lipRight ? slotW - lipW - 3 : -1
        let canH = stripH * 1.18
        let canTop = (stripH - canH) * 0.5
        let canBot = canTop + canH
        let capH = canH * 0.082
        let arc = cylW * 0.048
        let spoolW = cylW * 0.37
        let spoolH = canH * 0.135
        let spoolX = cylX + (cylW - spoolW) * 0.5
        let spoolTop = canTop - spoolH + arc * 0.35

        // 1. Ambient Occlusion shadow onto the emerging film strip
        let seamX = lipRight ? slotW : 0
        let aoDir: CGFloat = lipRight ? 1 : -1
        if let ao = CGGradient(colorsSpace: cs, colors: [
            cgColor("#080604", alpha: 0.62), cgColor("#0C0906", alpha: 0.22), cgColor("#0C0906", alpha: 0.0)
        ] as CFArray, locations: [0, 0.42, 1]) {
            ctx.saveGState()
            let aoRect = lipRight ? CGRect(x: slotW - 2, y: 0, width: cylW * 0.28 + 2, height: stripH) : CGRect(x: -cylW * 0.28, y: 0, width: cylW * 0.28 + 2, height: stripH)
            ctx.clip(to: aoRect)
            ctx.drawLinearGradient(ao, start: CGPoint(x: seamX, y: 0), end: CGPoint(x: seamX + aoDir * cylW * 0.28, y: 0), options: [])
            ctx.restoreGState()
        }

        // 2. Dual-layer soft Gaussian cast shadow
        func addSilhouette() {
            ctx.beginPath()
            ctx.addPath(CGPath(roundedRect: CGRect(x: cylX, y: canTop, width: cylW, height: canH), cornerWidth: arc * 1.2, cornerHeight: arc * 1.2, transform: nil))
            ctx.addPath(CGPath(roundedRect: CGRect(x: spoolX, y: spoolTop, width: spoolW, height: spoolH + 4), cornerWidth: spoolW * 0.12, cornerHeight: spoolW * 0.12, transform: nil))
            ctx.addPath(CGPath(roundedRect: CGRect(x: lipX, y: 0, width: lipW + 4, height: stripH), cornerWidth: 2, cornerHeight: 2, transform: nil))
        }
        for (blurMul, dxMul, dyMul, al) in [(0.072, 0.022, 0.044, 0.32), (0.018, 0.005, 0.010, 0.26)] {
            ctx.saveGState()
            ctx.setShadow(offset: CGSize(width: stripH * dxMul * scale, height: -stripH * dyMul * scale), blur: max(2, stripH * blurMul * scale), color: cgColor("#16100A", alpha: al))
            addSilhouette()
            ctx.setFillColor(cgColor("#181512"))
            ctx.fillPath()
            ctx.restoreGState()
        }

        // 3. Light-trap velvet lip flange
        let flangeRect = CGRect(x: lipX, y: canTop + capH * 0.55, width: lipW + 4, height: canH - capH * 1.1)
        let flangePath = CGPath(roundedRect: flangeRect, cornerWidth: lipW * 0.25, cornerHeight: lipW * 0.25, transform: nil)
        ctx.saveGState()
        ctx.addPath(flangePath); ctx.clip()
        let fgCols = lipRight
            ? [cgColor("#080706"), cgColor("#1D1B19"), cgColor("#544F4A"), cgColor("#282522"), cgColor("#0C0B0A")]
            : [cgColor("#0C0B0A"), cgColor("#282522"), cgColor("#544F4A"), cgColor("#1D1B19"), cgColor("#080706")]
        if let fg = CGGradient(colorsSpace: cs, colors: fgCols as CFArray, locations: [0, 0.28, 0.52, 0.75, 1]) {
            ctx.drawLinearGradient(fg, start: CGPoint(x: lipX, y: 0), end: CGPoint(x: lipX + lipW + 4, y: 0), options: [])
        }
        ctx.restoreGState()
        ctx.setFillColor(cgColor("#090808"))
        ctx.fill(CGRect(x: lipRight ? lipX + lipW * 0.56 + 3 : lipX + 1.5, y: canTop + capH * 0.9, width: lipW * 0.44, height: canH - capH * 1.8))

        // 4. Protruding top spool core with knurling
        let spoolRect = CGRect(x: spoolX, y: spoolTop + arc * 0.6, width: spoolW, height: canTop + 3 - (spoolTop + arc * 0.6))
        ctx.saveGState()
        ctx.addRect(spoolRect); ctx.clip()
        if let sg = CGGradient(colorsSpace: cs, colors: [
            cgColor("#0B0B0C"), cgColor("#323438"), cgColor("#5F6166"), cgColor("#25262A"), cgColor("#0F1012"), cgColor("#2D2E32")
        ] as CFArray, locations: [0, 0.20, 0.32, 0.45, 0.82, 1]) {
            ctx.drawLinearGradient(sg, start: CGPoint(x: spoolX, y: 0), end: CGPoint(x: spoolX + spoolW, y: 0), options: [])
        }
        for i in 1..<7 {
            let fx = spoolX + spoolW * CGFloat(i) / 7
            ctx.setStrokeColor(i <= 2 ? cgColor("#FFFCF4", alpha: 0.20) : cgColor("#000000", alpha: 0.45))
            ctx.setLineWidth(max(0.5, spoolW * 0.025))
            ctx.move(to: CGPoint(x: fx, y: spoolTop + arc * 0.95))
            ctx.addLine(to: CGPoint(x: fx, y: canTop - 1))
            ctx.strokePath()
        }
        ctx.restoreGState()
        let topFace = CGRect(x: spoolX, y: spoolTop, width: spoolW, height: arc * 1.24)
        ctx.setFillColor(cgColor("#1E1F22")); ctx.fillEllipse(in: topFace)
        ctx.setStrokeColor(cgColor("#FFFFFF", alpha: 0.22)); ctx.setLineWidth(max(0.5, cylW * 0.01)); ctx.strokeEllipse(in: topFace)

        let bSpoolW = spoolW * 0.72
        ctx.setFillColor(cgColor("#1A1A1D"))
        ctx.fillEllipse(in: CGRect(x: cylX + (cylW - bSpoolW) * 0.5, y: canBot, width: bSpoolW, height: arc))

        // 5. Painted metal cylindrical barrel & authentic 6-stock industrial label
        let bodyTop = canTop + capH * 0.85
        let bodyH = canH - capH * 1.7
        let barrel = CGMutablePath()
        barrel.move(to: CGPoint(x: cylX, y: bodyTop))
        barrel.addQuadCurve(to: CGPoint(x: cylX + cylW, y: bodyTop), control: CGPoint(x: cylX + cylW * 0.5, y: bodyTop - arc * 0.6))
        barrel.addLine(to: CGPoint(x: cylX + cylW, y: bodyTop + bodyH))
        barrel.addQuadCurve(to: CGPoint(x: cylX, y: bodyTop + bodyH), control: CGPoint(x: cylX + cylW * 0.5, y: bodyTop + bodyH + arc * 0.65))
        barrel.closeSubpath()

        ctx.saveGState()
        ctx.addPath(barrel); ctx.clip()
        ctx.setFillColor(cgColor(pal.body))
        ctx.fill(CGRect(x: cylX, y: bodyTop - arc, width: cylW, height: bodyH + arc * 2))
        ctx.setFillColor(cgColor(pal.headerBand))
        ctx.fill(CGRect(x: cylX, y: bodyTop - arc, width: cylW, height: bodyH * 0.075 + arc))
        ctx.fill(CGRect(x: cylX, y: bodyTop + bodyH * 0.925, width: cylW, height: bodyH * 0.085 + arc))

        let dxW = cylW * 0.19
        let dxX = lipRight ? cylX + cylW - dxW - cylW * 0.025 : cylX + cylW * 0.025
        let labelLeft = lipRight ? cylX : dxX + dxW
        let labelW = cylW - dxW - cylW * 0.025

        if normKind == "kodakUltramax400", let sec = pal.secondaryBand {
            let blueW = labelW * 0.22
            let blueX = lipRight ? labelLeft + labelW - blueW : labelLeft
            ctx.setFillColor(cgColor(sec))
            ctx.fill(CGRect(x: blueX, y: bodyTop + bodyH * 0.075, width: blueW, height: bodyH * 0.85))
            ctx.setFillColor(cgColor(pal.accent))
            ctx.fill(CGRect(x: lipRight ? blueX - cylW * 0.018 : blueX + blueW, y: bodyTop + bodyH * 0.075, width: cylW * 0.018, height: bodyH * 0.85))
        } else if (normKind == "ilfordHp5" || normKind == "cinestill800t"), let sec = pal.secondaryBand {
            let sw = labelW * 0.26
            let sx = lipRight ? labelLeft : labelLeft + labelW - sw
            ctx.setFillColor(cgColor(sec))
            ctx.fill(CGRect(x: sx, y: bodyTop + bodyH * 0.075, width: sw, height: bodyH * 0.85))
        } else if normKind == "kodakPortra400" {
            let bw = labelW * 0.24
            let bx = lipRight ? labelLeft + labelW * 0.02 : labelLeft + labelW - bw - labelW * 0.02
            ctx.setFillColor(cgColor(pal.accent))
            ctx.fill(CGRect(x: bx, y: bodyTop + bodyH * 0.30, width: bw, height: bodyH * 0.40))
        } else if normKind == "fujiSuperia400", let sec = pal.secondaryBand {
            ctx.setFillColor(cgColor(sec))
            ctx.fill(CGRect(x: labelLeft + labelW * 0.56, y: bodyTop + bodyH * 0.075, width: labelW * 0.16, height: bodyH * 0.85))
            ctx.setFillColor(cgColor(pal.accent))
            ctx.fill(CGRect(x: labelLeft + labelW * 0.62, y: bodyTop + bodyH * 0.11, width: labelW * 0.08, height: bodyH * 0.16))
        } else {
            let sx = lipRight ? labelLeft : labelLeft + labelW - labelW * 0.12
            ctx.setFillColor(cgColor(pal.headerBand))
            ctx.fill(CGRect(x: sx, y: bodyTop + bodyH * 0.075, width: labelW * 0.085, height: bodyH * 0.85))
            ctx.setFillColor(cgColor(pal.accent))
            ctx.fill(CGRect(x: lipRight ? sx + labelW * 0.085 : sx - labelW * 0.032, y: bodyTop + bodyH * 0.075, width: labelW * 0.032, height: bodyH * 0.85))
        }

        // 2x6 Metallic DX Matrix
        ctx.setFillColor(cgColor(pal.dxBg))
        ctx.fill(CGRect(x: dxX, y: bodyTop + bodyH * 0.075, width: dxW, height: bodyH * 0.85))
        let padY = bodyTop + bodyH * 0.12
        let cellH = (bodyH * 0.38) / 6
        let cellW = dxW * 0.36
        for r in 0..<6 {
            for c in 0..<2 {
                let cond = r == 0 || ((r * 3 + c * 5 + pal.seedOffset) % 3) != 0
                let gx = dxX + dxW * 0.10 + CGFloat(c) * (cellW + dxW * 0.08)
                let gy = padY + CGFloat(r) * cellH
                ctx.setFillColor(cgColor(cond ? "#D8DBDF" : "#1E1D1B"))
                ctx.fill(CGRect(x: gx, y: gy + 1, width: cellW, height: max(1, cellH - 2)))
            }
        }
        ctx.saveGState()
        ctx.translateBy(x: dxX + dxW * 0.5, y: bodyTop + bodyH * 0.74)
        ctx.rotate(by: 0.5 * .pi)
        drawTopDownText(ctx: ctx, text: "\(pal.iso)  \(pal.exp)", center: .zero, fontName: "Menlo-Bold", fontSize: max(4, dxW * 0.34), color: cgColor("#F2EDE2"))
        ctx.restoreGState()

        ctx.setFillColor(cgColor(pal.accent))
        ctx.fill(CGRect(x: lipRight ? dxX - max(1.2, cylW * 0.022) : dxX + dxW, y: bodyTop + bodyH * 0.075, width: max(1.2, cylW * 0.022), height: bodyH * 0.85))

        // Upright vertical typography (zero mirroring!)
        let textCenterX = labelLeft + labelW * (normKind == "kodakGold200" ? 0.56 : normKind == "kodakUltramax400" ? (lipRight ? 0.40 : 0.60) : 0.50)
        ctx.saveGState()
        ctx.translateBy(x: textCenterX, y: bodyTop + bodyH * 0.50)
        ctx.rotate(by: 0.5 * .pi)
        let isSideBrand = normKind == "ilfordHp5" || normKind == "cinestill800t" || normKind == "kodakPortra400"
        let brandOffY: CGFloat = isSideBrand
            ? (lipRight ? labelW * 0.365 : -labelW * 0.365)
            : -labelW * 0.24
        let brandFs: CGFloat = isSideBrand
            ? max(5.0, min(bodyH * 0.12, labelW * 0.175))
            : max(5.5, min(bodyH * 0.135, labelW * 0.215))
        drawTopDownText(ctx: ctx, text: pal.brand, center: CGPoint(x: 0, y: brandOffY), fontName: "HelveticaNeue-Bold", fontSize: brandFs, color: cgColor(pal.brandColor ?? pal.ink))
        if let ser = pal.series {
            let serOffY: CGFloat = normKind == "kodakUltramax400" ? (lipRight ? -labelW * 0.49 : labelW * 0.49) : -labelW * 0.075
            drawTopDownText(ctx: ctx, text: ser, center: CGPoint(x: 0, y: serOffY), fontName: "HelveticaNeue-Bold", fontSize: max(4.5, min(bodyH * 0.072, labelW * 0.11)), color: cgColor(pal.seriesColor ?? pal.accent))
        }
        let isoOffY: CGFloat = normKind == "kodakPortra400" ? labelW * 0.08 : normKind == "kodakUltramax400" ? 0.01 * labelW : labelW * 0.09
        drawTopDownText(ctx: ctx, text: pal.iso, center: CGPoint(x: 0, y: isoOffY), fontName: "HelveticaNeue-Bold", fontSize: max(7.5, min(bodyH * 0.22, labelW * 0.32)), color: cgColor(pal.isoColor ?? pal.ink))
        let subOffY: CGFloat = normKind == "kodakUltramax400" ? (lipRight ? labelW * 0.21 : labelW * 0.23) : labelW * 0.29
        drawTopDownText(ctx: ctx, text: pal.sub, center: CGPoint(x: 0, y: subOffY), fontName: "Menlo-Regular", fontSize: max(4, min(bodyH * 0.044, labelW * 0.072)), color: cgColor(pal.ink, alpha: 0.78))
        ctx.restoreGState()

        // 3D Cylindrical lighting & controlled specular wrap OVER label
        if let cylG = CGGradient(colorsSpace: cs, colors: [
            cgColor("#080604", alpha: 0.62), cgColor("#080604", alpha: 0.28),
            cgColor("#FFFAEB", alpha: 0.05), cgColor("#FFFDF4", alpha: 0.20),
            cgColor("#FFFCF0", alpha: 0.08), cgColor("#000000", alpha: 0.02),
            cgColor("#080604", alpha: 0.24), cgColor("#080604", alpha: 0.52),
            cgColor("#FFF4DA", alpha: 0.14)
        ] as CFArray, locations: [0, 0.11, 0.24, 0.32, 0.40, 0.60, 0.79, 0.93, 1]) {
            ctx.drawLinearGradient(cylG, start: CGPoint(x: cylX, y: 0), end: CGPoint(x: cylX + cylW, y: 0), options: [])
        }
        if let topAO = CGGradient(colorsSpace: cs, colors: [cgColor("#000000", alpha: 0.36), cgColor("#000000", alpha: 0)] as CFArray, locations: [0, 1]) {
            ctx.drawLinearGradient(topAO, start: CGPoint(x: 0, y: bodyTop), end: CGPoint(x: 0, y: bodyTop + bodyH * 0.06), options: [])
        }
        ctx.restoreGState()

        // 6. Glossy black lacquered steel crimped end-caps
        for isTop in [true, false] {
            let y0 = isTop ? canTop : canBot - capH
            let y1 = isTop ? canTop + capH : canBot
            let cap = CGMutablePath()
            cap.move(to: CGPoint(x: cylX - 1.5, y: y0))
            cap.addQuadCurve(to: CGPoint(x: cylX + cylW + 1.5, y: y0), control: CGPoint(x: cylX + cylW * 0.5, y: y0 + (isTop ? -arc * 0.85 : -arc * 0.35)))
            cap.addLine(to: CGPoint(x: cylX + cylW + 1.5, y: y1))
            cap.addQuadCurve(to: CGPoint(x: cylX - 1.5, y: y1), control: CGPoint(x: cylX + cylW * 0.5, y: y1 + (isTop ? -arc * 0.5 : arc * 0.85)))
            cap.closeSubpath()

            ctx.saveGState()
            ctx.addPath(cap); ctx.clip()
            if let cg = CGGradient(colorsSpace: cs, colors: [
                cgColor("#070708"), cgColor("#2C2C30"), cgColor("#83858C"),
                cgColor("#262629"), cgColor("#0A0A0C"), cgColor("#34353A"), cgColor("#101012")
            ] as CFArray, locations: [0, 0.18, 0.28, 0.36, 0.76, 0.92, 1]) {
                ctx.drawLinearGradient(cg, start: CGPoint(x: cylX - 1.5, y: 0), end: CGPoint(x: cylX + cylW + 1.5, y: 0), options: [])
            }
            ctx.restoreGState()

            let beadY = isTop ? y1 - capH * 0.22 : y0 + capH * 0.22
            ctx.setStrokeColor(cgColor("#FFFCF5", alpha: 0.38))
            ctx.setLineWidth(max(0.7, capH * 0.12))
            ctx.move(to: CGPoint(x: cylX, y: beadY))
            ctx.addQuadCurve(to: CGPoint(x: cylX + cylW, y: beadY), control: CGPoint(x: cylX + cylW * 0.5, y: beadY + (isTop ? -arc * 0.45 : arc * 0.45)))
            ctx.strokePath()

            if isTop {
                let cy = canTop + capH * 0.17
                let rimRect = CGRect(x: cylX - cylW * 0.006, y: cy - arc * 0.78, width: cylW * 1.012, height: arc * 1.56)
                ctx.setFillColor(cgColor("#18181A")); ctx.fillEllipse(in: rimRect)
                ctx.setStrokeColor(cgColor("#FFFCF6", alpha: 0.26)); ctx.setLineWidth(max(0.5, capH * 0.08)); ctx.strokeEllipse(in: rimRect)
            }
        }

        ctx.restoreGState()
    }
}

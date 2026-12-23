import Foundation
import CoreGraphics
import CoreImage
import ImageIO

/// Renders high-DPI native swatch thumbnails using the exact same `ProceduralMaterials`,
/// `PBRStudioRenderer`, and `HDRCompositor` code paths as production export.
enum SwatchRenderer {
    static func renderSurfaceSwatch(surface: String, tintHex: String, width: Int, height: Int) -> CGImage? {
        let w = max(32, width)
        let h = max(24, height)
        return ProceduralMaterials.renderSurfaceTile(
            surface: surface,
            tintHex: tintHex,
            strength: 0.9,
            vignette: 0.12,
            tileRect: RenderCanvasRect(x: 0, y: 0, width: Double(w), height: Double(h)),
            fullWidth: Double(w),
            fullHeight: Double(h),
            exportScale: 1.0
        )
    }

    static func renderFrameSwatch(
        frame: String,
        paperHex: String,
        borderWidth: Double,
        samplePhotoPath: String?,
        width: Int,
        height: Int
    ) -> CGImage? {
        let w = max(60, width)
        let h = max(40, height)
        guard let ctx = ProceduralMaterials.makeTopDownContext(width: w, height: h) else { return nil }
        let sx = CGFloat(w) / 100.0
        let sy = CGFloat(h) / 60.0
        ctx.setFillColor(ProceduralMaterials.cgColor("#E4DFD5"))
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))

        let scale = min(sx, sy)
        let cardW = Double(w) * 0.66
        let cardH = Double(h) * 0.78
        let outerRect = CGRect(x: 0, y: 0, width: cardW, height: cardH)
        let innerRect = ProceduralMaterials.computeInnerPhotoRect(outerW: cardW, outerH: cardH, frame: frame, borderScale: borderWidth)

        ctx.saveGState()
        ctx.translateBy(x: CGFloat(w) * 0.5, y: CGFloat(h) * 0.52)
        ctx.rotate(by: frame == "polaroid" ? 0.0 : -0.065)
        ctx.translateBy(x: -CGFloat(cardW) * 0.5, y: -CGFloat(cardH) * 0.5)

        if frame == "postcard" {
            let cornerR = min(cardW, cardH) * 0.02
            ctx.setShadow(offset: CGSize(width: 2 * scale, height: -4 * scale), blur: 8 * scale, color: ProceduralMaterials.cgColor("#271b10", alpha: 0.22))
            ctx.setFillColor(ProceduralMaterials.cgColor(paperHex))
            ctx.addPath(CGPath(roundedRect: outerRect, cornerWidth: cornerR, cornerHeight: cornerR, transform: nil))
            ctx.fillPath()
            ctx.setShadow(offset: .zero, blur: 0, color: nil)
            ProceduralMaterials.drawPostcardBacking(
                ctx: ctx,
                outerRect: outerRect,
                borderStyle: "airmail",
                paperHex: paperHex,
                showStamp: true,
                showPostmark: true,
                postmarkText: "2026",
                shadowElevation: 0.45,
                decorSeed: 993,
                scale: scale * 0.6
            )
        } else {
            ProceduralMaterials.drawFrameBacking(
                ctx: ctx,
                outerRect: outerRect,
                innerRect: innerRect,
                frame: frame,
                frameColorHex: paperHex,
                lift: "natural",
                shadowElevation: 0.55,
                shadowStrength: 0.9,
                shadowSoftness: 0.85,
                shadowWarmth: 0.65,
                lightAngleDeg: 132,
                decorSeed: 993,
                scale: scale * 0.6,
                asset: nil,
                showPolaroidCaption: false,
                showDateInCaption: false,
                captionOverride: nil,
                showCameraInCaption: false
            )
        }

        // Photo aperture
        ctx.setFillColor(ProceduralMaterials.cgColor("#96A7AA"))
        ctx.fill(innerRect)
        if let path = samplePhotoPath, !path.isEmpty,
           let src = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil),
           let img = CGImageSourceCreateThumbnailAtIndex(src, 0, [
               kCGImageSourceCreateThumbnailFromImageAlways: true,
               kCGImageSourceThumbnailMaxPixelSize: 320,
               kCGImageSourceCreateThumbnailWithTransform: true,
           ] as CFDictionary) {
            ctx.saveGState()
            ctx.clip(to: innerRect)
            let ia = CGFloat(img.width) / max(1, CGFloat(img.height))
            let ra = innerRect.width / max(1, innerRect.height)
            let drawRect: CGRect
            if ia > ra {
                let dw = innerRect.height * ia
                drawRect = CGRect(x: innerRect.midX - dw * 0.5, y: innerRect.minY, width: dw, height: innerRect.height)
            } else {
                let dh = innerRect.width / max(0.01, ia)
                drawRect = CGRect(x: innerRect.minX, y: innerRect.midY - dh * 0.5, width: innerRect.width, height: dh)
            }
            // Account for top-down flipped context when drawing CGImage
            ctx.translateBy(x: 0, y: drawRect.minY + drawRect.maxY)
            ctx.scaleBy(x: 1, y: -1)
            ctx.draw(img, in: drawRect)
            ctx.restoreGState()
        }
        ctx.restoreGState()
        return ctx.makeImage()
    }

    static func renderFastenerSwatch(fastener: String, tintHex: String, usePbr3D: Bool, width: Int, height: Int) -> CGImage? {
        let w = max(60, width)
        let h = max(40, height)
        guard let ctx = ProceduralMaterials.makeTopDownContext(width: w, height: h) else { return nil }
        let s = CGFloat(min(w, h)) / 60.0
        ctx.setFillColor(ProceduralMaterials.cgColor("#E4DFD5"))
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))

        let isTape = fastener == "washiTape" || fastener == "scotchTape"
        let isClamp = fastener == "clip" || fastener == "woodenPeg"
        let isCorner = fastener == "photoCorners"
        let cardW: CGFloat = isCorner ? CGFloat(w) * 0.62 : (isTape ? CGFloat(w) * 0.72 : CGFloat(w) * 0.74)
        let cardH: CGFloat = CGFloat(h) * 1.15
        let cardX: CGFloat = isCorner ? CGFloat(w) * 0.2 : (CGFloat(w) - cardW) * 0.5
        let cardY: CGFloat = isCorner ? CGFloat(h) * 0.14 : (isClamp || isTape ? CGFloat(h) * 0.44 : CGFloat(h) * 0.30)
        let outerRect = CGRect(x: cardX, y: cardY, width: cardW, height: cardH)
        let innerRect = CGRect(x: cardX + 8 * s, y: cardY + 12 * s, width: max(8, cardW - 16 * s), height: max(8, cardH - 24 * s))

        ctx.saveGState()
        ctx.translateBy(x: CGFloat(w) * 0.5, y: CGFloat(h) * 0.5)
        ctx.rotate(by: -0.05)
        ctx.translateBy(x: -CGFloat(w) * 0.5, y: -CGFloat(h) * 0.5)

        ctx.setShadow(offset: CGSize(width: 0, height: -2.5 * s), blur: 6 * s, color: ProceduralMaterials.cgColor("#4A3A28", alpha: 0.20))
        ctx.setFillColor(ProceduralMaterials.cgColor("#FCFAF4"))
        ctx.fill(outerRect)
        ctx.setShadow(offset: .zero, blur: 0, color: nil)
        ctx.setFillColor(ProceduralMaterials.cgColor("#92A5A8"))
        ctx.fill(innerRect)

        ProceduralMaterials.drawFastener(
            ctx: ctx,
            outerRect: outerRect,
            innerRect: innerRect,
            fastener: fastener,
            colorHex: isTape ? tintHex : "#E8C6C0",
            tapeVariant: 0,
            lightAngleDeg: 132,
            decorSeed: 234,
            scale: s * 0.85,
            usePbr3D: usePbr3D
        )
        ctx.restoreGState()
        return ctx.makeImage()
    }

    static func renderAtmosphereSwatch(mode: String, width: Int, height: Int) -> CGImage? {
        let w = max(60, width)
        let h = max(40, height)
        guard let ctx = ProceduralMaterials.makeTopDownContext(width: w, height: h) else { return nil }
        ctx.setFillColor(ProceduralMaterials.cgColor("#DDD8CE"))
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        ctx.setFillColor(ProceduralMaterials.cgColor("#FAF7F1"))
        ctx.fill(CGRect(x: CGFloat(w) * 0.29, y: CGFloat(h) * 0.14, width: CGFloat(w) * 0.42, height: CGFloat(h) * 0.82))
        ctx.setFillColor(ProceduralMaterials.cgColor("#C1B6A5"))
        ctx.fill(CGRect(x: CGFloat(w) * 0.34, y: CGFloat(h) * 0.20, width: CGFloat(w) * 0.32, height: CGFloat(h) * 0.56))
        guard let baseCG = ctx.makeImage() else { return nil }
        var ci = CIImage(cgImage: baseCG)

        if mode != "none" {
            let masks = ProceduralMaterials.makeAtmosphereMasks(
                mode: mode, intensity: 1.0, angleDeg: 132, softness: 0.45, warmth: 0.72,
                fullWidth: Double(w), fullHeight: Double(h)
            )
            let rect = CGRect(x: 0, y: 0, width: w, height: h)
            if let sh = masks.shadow {
                let sCI = CIImage(cgImage: sh).transformed(by: CGAffineTransform(scaleX: CGFloat(w) / CGFloat(sh.width), y: CGFloat(h) / CGFloat(sh.height)))
                    .applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: 2.8]).cropped(to: rect)
                    .composited(over: CIImage(color: .white).cropped(to: rect))
                ci = sCI.applyingFilter("CIMultiplyBlendMode", parameters: [kCIInputBackgroundImageKey: ci]).cropped(to: rect)
            }
            if let li = masks.light {
                let lCI = CIImage(cgImage: li).transformed(by: CGAffineTransform(scaleX: CGFloat(w) / CGFloat(li.width), y: CGFloat(h) / CGFloat(li.height)))
                    .applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: 3.5]).cropped(to: rect)
                ci = lCI.applyingFilter("CIScreenBlendMode", parameters: [kCIInputBackgroundImageKey: ci]).cropped(to: rect)
            }
        }
        return HDRCompositor.sharedContext.createCGImage(ci, from: CGRect(x: 0, y: 0, width: w, height: h), format: .RGBA8, colorSpace: HDRCompositor.displayP3)
    }

    static func renderCanisterSwatch(stock: String, lipSide: String, usePbr3D: Bool, width: Int, height: Int) -> CGImage? {
        let w = max(48, width)
        let h = max(64, height)
        if usePbr3D {
            let pbrW = max(160, min(320, w * 2))
            let pbrH = Int(Double(pbrW) / Double(PBRStudioRenderer.canisterAspect))
            return PBRStudioRenderer.cachedCanisterCGImage(stock: stock, lipSide: lipSide, width: pbrW, height: pbrH)
        }
        guard let ctx = ProceduralMaterials.makeTopDownContext(width: w, height: h) else { return nil }
        let stripH = Double(h) * 0.62
        let slotW = Double(w) * 0.72
        let dec = RenderDecoration(
            art: nil, kind: "filmStrip", x: 0, y: 0,
            width: slotW * 1.4, height: stripH,
            label: nil, sublabel: nil, color: nil, rotation: nil,
            orientation: "horizontal", sprocketSide: "both",
            stripIndex: 0, frameCount: 1, sag: nil,
            filmStyle: "kodak35", framePositions: nil,
            leadWidth: lipSide == "right" ? slotW : 0,
            tailWidth: lipSide == "left" ? slotW : 0,
            rollCapStart: lipSide == "right" ? "canister" : "none",
            rollCapEnd: lipSide == "left" ? "canister" : "none"
        )
        let filmCfg = RenderFilmConfig(
            style: "kodak35", subMode: "strip35", orientation: "horizontal", stockColor: "obsidian",
            stripGap: 16, frameGap: 8, showSprockets: true, showEdgeCodes: true, showFrameNumbers: true,
            showDxBarcode: true, showExifStamp: false, showDateImprint: false, lightboxGlow: false,
            filmLabel: stock, rowsPerSheet: 1, heroGreasePencil: false, cartridge: stock,
            leader: false, singleRoll: false, canisterPlacement: lipSide == "right" ? "start" : "end",
            edgeInk: nil, perforationScale: 1.0
        )
        let wF = CGFloat(w)
        let hF = CGFloat(h)
        let slotWF = CGFloat(slotW)
        let stripHF = CGFloat(stripH)
        let tx: CGFloat = lipSide == "right"
            ? (wF - slotWF) * 0.5
            : wF * 0.5 - slotWF * 0.85
        let ty: CGFloat = (hF - stripHF) * 0.5
        ctx.saveGState()
        ctx.translateBy(x: tx, y: ty)
        ProceduralMaterials.drawFilmHardware(ctx: ctx, d: dec, filmCfg: filmCfg, exportScale: 1.0, usePbr3D: false)
        ctx.restoreGState()
        return ctx.makeImage()
    }

    static func renderTonePresetSwatch(samplePhotoPath: String, toneJSON: Data, width: Int, height: Int) -> CGImage? {
        guard let tone = try? JSONDecoder().decode(RenderToneConfig.self, from: toneJSON),
              let src = CGImageSourceCreateWithURL(URL(fileURLWithPath: samplePhotoPath) as CFURL, nil),
              let thumb = CGImageSourceCreateThumbnailAtIndex(src, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceThumbnailMaxPixelSize: max(width, height) * 2,
                  kCGImageSourceCreateThumbnailWithTransform: true,
              ] as CFDictionary) else { return nil }
        let ci = CIImage(cgImage: thumb)
        let fitted = HDRCompositor.fitCover(source: ci, targetWidth: CGFloat(width), targetHeight: CGFloat(height), cropX: 0, cropY: 0, cropZoom: 1)
        let graded = HDRCompositor.applyToneFilter(to: fitted, tone: tone, isHDR: false)
        return HDRCompositor.sharedContext.createCGImage(graded, from: fitted.extent, format: .RGBA8, colorSpace: HDRCompositor.displayP3)
    }

    static func renderAtlasProof(marksJSON: Data, logicalWidth: Double, logicalHeight: Double, outputWidth: Int) -> CGImage? {
        guard let marks = try? JSONDecoder().decode([PrintMark].self, from: marksJSON),
              logicalWidth > 1, logicalHeight > 1 else { return nil }
        let ow = max(120, min(1400, outputWidth))
        let scale = Double(ow) / logicalWidth
        let oh = max(80, Int(round(logicalHeight * scale)))
        guard let ctx = ProceduralMaterials.makeTopDownContext(width: ow, height: oh) else { return nil }
        ctx.scaleBy(x: CGFloat(scale), y: CGFloat(scale))
        ProceduralMaterials.drawPrint(ctx, marks)
        return ctx.makeImage()
    }
}

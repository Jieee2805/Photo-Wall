import Foundation
import AppKit
import CoreGraphics
import Observation
import YohakuCoreBridge
import YohakuEngine

@Observable
final class NativeSwatchCache {
    static let shared = NativeSwatchCache()

    private var images: [String: NSImage] = [:]
    private var inFlight: Set<String> = []
    private var atlasProofImage: NSImage?
    private var atlasProofKey: String = ""

    private init() {}

    func clearAll() {
        images.removeAll()
        inFlight.removeAll()
        atlasProofImage = nil
        atlasProofKey = ""
    }

    func invalidateToneSwatches() {
        images = images.filter { !$0.key.hasPrefix("tone|") }
    }

    private func fetchOrEnqueue(key: String, work: @escaping @Sendable () -> CGImage?) -> NSImage? {
        if let hit = images[key] { return hit }
        if inFlight.contains(key) { return nil }
        inFlight.insert(key)
        Task { [weak self] in
            let cg = await Self.runOffMain(work)
            await MainActor.run {
                guard let self else { return }
                self.inFlight.remove(key)
                if let cg {
                    self.images[key] = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
                }
            }
        }
        return nil
    }

    @concurrent
    private static func runOffMain(_ work: @escaping @Sendable () -> CGImage?) async -> CGImage? {
        autoreleasepool { work() }
    }

    func surfaceImage(surface: String, tintHex: String) -> NSImage? {
        let key = "surf|\(surface)|\(tintHex)"
        return fetchOrEnqueue(key: key) {
            YohakuEngineAPI.renderSurfaceSwatch(surface: surface, tintHex: tintHex, width: 180, height: 108)
        }
    }

    func frameImage(frame: String, paperHex: String, borderWidth: Double, samplePhotoPath: String?) -> NSImage? {
        let bw = String(format: "%.2f", borderWidth)
        let sample = samplePhotoPath ?? ""
        let key = "frame|\(frame)|\(paperHex)|\(bw)|\(sample)"
        return fetchOrEnqueue(key: key) {
            YohakuEngineAPI.renderFrameSwatch(
                frame: frame,
                paperHex: paperHex,
                borderWidth: borderWidth,
                samplePhotoPath: sample.isEmpty ? nil : sample,
                width: 240,
                height: 144
            )
        }
    }

    func fastenerImage(fastener: String, tintHex: String, usePbr3D: Bool) -> NSImage? {
        let key = "fas|\(fastener)|\(tintHex)|\(usePbr3D ? 1 : 0)"
        return fetchOrEnqueue(key: key) {
            YohakuEngineAPI.renderFastenerSwatch(
                fastener: fastener,
                tintHex: tintHex,
                usePbr3D: usePbr3D,
                width: 240,
                height: 144
            )
        }
    }

    func atmosphereImage(mode: String) -> NSImage? {
        let key = "atm|\(mode)"
        return fetchOrEnqueue(key: key) {
            YohakuEngineAPI.renderAtmosphereSwatch(mode: mode, width: 240, height: 144)
        }
    }

    func canisterImage(stock: String, lipSide: String, usePbr3D: Bool) -> NSImage? {
        let key = "can|\(stock)|\(lipSide)|\(usePbr3D ? 1 : 0)"
        return fetchOrEnqueue(key: key) {
            YohakuEngineAPI.renderCanisterSwatch(
                stock: stock,
                lipSide: lipSide,
                usePbr3D: usePbr3D,
                width: 160,
                height: 180
            )
        }
    }

    func tonePresetImage(presetId: String, samplePhotoPath: String, toneJSON: Data) -> NSImage? {
        let key = "tone|\(presetId)|\(samplePhotoPath)|\(toneJSON.hashValue)"
        return fetchOrEnqueue(key: key) {
            YohakuEngineAPI.renderTonePresetSwatch(
                samplePhotoPath: samplePhotoPath,
                toneJSON: toneJSON,
                width: 240,
                height: 128
            )
        }
    }

    func cachedAtlasProof(key: String) -> NSImage? {
        atlasProofKey == key ? atlasProofImage : nil
    }

    func loadAtlasProof(key: String, marksJSON: Data, logicalWidth: Double, logicalHeight: Double, outputWidth: Int = 720) {
        if atlasProofKey == key && atlasProofImage != nil { return }
        if inFlight.contains("atlas|\(key)") { return }
        inFlight.insert("atlas|\(key)")
        Task { [weak self] in
            let cg = await Self.runOffMain {
                YohakuEngineAPI.renderAtlasProof(
                    marksJSON: marksJSON,
                    logicalWidth: logicalWidth,
                    logicalHeight: logicalHeight,
                    outputWidth: outputWidth
                )
            }
            await MainActor.run {
                guard let self else { return }
                self.inFlight.remove("atlas|\(key)")
                if let cg {
                    self.atlasProofKey = key
                    self.atlasProofImage = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
                }
            }
        }
    }
}

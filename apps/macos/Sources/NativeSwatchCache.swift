import Foundation
import AppKit
import CoreGraphics
import SwiftUI
import YohakuDesignSystem
import YohakuEngine

/// Non-observable thread-safe RAM cache for native engine swatches.
/// Each `NativeSwatchImageView` manages its own local `@State` so loading one swatch
/// never invalidates or re-renders the entire Inspector panel.
enum NativeSwatchCache {
    nonisolated(unsafe) private static let cache: NSCache<NSString, NSImage> = {
        let c = NSCache<NSString, NSImage>()
        c.countLimit = 400
        return c
    }()

    static func clearAll() {
        cache.removeAllObjects()
    }

    static func cached(key: String) -> NSImage? {
        cache.object(forKey: key as NSString)
    }

    @concurrent
    static func renderOffMain(key: String, work: @escaping @Sendable () -> CGImage?) async -> NSImage? {
        let nsKey = key as NSString
        if let hit = cache.object(forKey: nsKey) { return hit }
        let cg = autoreleasepool { work() }
        guard let cg else { return nil }
        let img = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
        cache.setObject(img, forKey: nsKey)
        return img
    }
}

struct NativeSwatchImageView: View {
    let cacheKey: String
    let fallbackHex: String
    let height: CGFloat
    let render: @Sendable () -> CGImage?

    @State private var image: NSImage?

    var body: some View {
        Group {
            if let img = NativeSwatchCache.cached(key: cacheKey) ?? image {
                Image(nsImage: img)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else {
                Color(hexString: fallbackHex)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .clipped()
        .task(id: cacheKey) {
            if let hit = NativeSwatchCache.cached(key: cacheKey) {
                image = hit
                return
            }
            if let rendered = await NativeSwatchCache.renderOffMain(key: cacheKey, work: render) {
                image = rendered
            }
        }
    }
}

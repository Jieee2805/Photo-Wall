import Foundation
import AppKit
import SwiftUI
import YohakuDesignSystem

/// Non-observable, thread-safe RAM cache for library thumbnails so scrolling or loading
/// thumbnails never triggers synchronous disk I/O or invalidates parent SwiftUI views.
enum AsyncThumbCache {
    nonisolated(unsafe) private static let cache: NSCache<NSString, NSImage> = {
        let c = NSCache<NSString, NSImage>()
        c.countLimit = 600
        return c
    }()

    static func cached(for path: String) -> NSImage? {
        cache.object(forKey: path as NSString)
    }

    static func clearAll() {
        cache.removeAllObjects()
    }

    @concurrent
    static func load(path: String) async -> NSImage? {
        let key = path as NSString
        if let hit = cache.object(forKey: key) { return hit }
        guard FileManager.default.fileExists(atPath: path),
              let img = NSImage(contentsOfFile: path) else {
            return nil
        }
        cache.setObject(img, forKey: key)
        return img
    }
}

struct AsyncThumbImage: View {
    let url: URL?
    let fallbackHex: String

    @State private var image: NSImage?

    var body: some View {
        Group {
            if let img = url.flatMap({ AsyncThumbCache.cached(for: $0.path) }) ?? image {
                Image(nsImage: img)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else {
                Color(hexString: fallbackHex)
            }
        }
        .task(id: url?.path ?? "") {
            guard let path = url?.path, !path.isEmpty else {
                image = nil
                return
            }
            if let hit = AsyncThumbCache.cached(for: path) {
                image = hit
                return
            }
            if let loaded = await AsyncThumbCache.load(path: path) {
                image = loaded
            }
        }
    }
}

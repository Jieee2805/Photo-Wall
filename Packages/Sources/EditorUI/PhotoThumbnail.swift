import Media
import SwiftUI

struct ThumbnailRequest: Hashable, Sendable {
  let url: URL
  let key: String?
  fileprivate var cacheKey: NSString {
    (key.map { "preview:" + $0 } ?? "url:" + url.absoluteString) as NSString
  }
}

/// NSCache synchronizes its own reads and writes. Its configuration is immutable
/// after init, and the only values shared across threads are immutable pixels.
private final class ThumbnailMemory: @unchecked Sendable {
  private let cache = NSCache<NSString, CGImage>()
  init() { cache.totalCostLimit = 64 * 1024 * 1024 }
  func image(for request: ThumbnailRequest) -> CGImage? { cache.object(forKey: request.cacheKey) }
  func insert(_ image: CGImage, for request: ThumbnailRequest) {
    cache.setObject(image, forKey: request.cacheKey, cost: image.height * image.bytesPerRow)
  }
}

actor ThumbnailBank {
  static let shared = ThumbnailBank()
  private let memory = ThumbnailMemory()
  nonisolated func cached(_ request: ThumbnailRequest) -> CGImage? {
    memory.image(for: request)
  }
  func image(_ request: ThumbnailRequest) -> CGImage? {
    if let hit = cached(request) { return hit }
    guard !Task.isCancelled,
      let item = request.key.flatMap({ PreviewStore.shared.cached($0)?.sample })
        ?? Library.thumbnail(request.url, 144), !Task.isCancelled
    else { return nil }
    memory.insert(item, for: request)
    return item
  }
}

struct Thumb: View {
  let url: URL?
  var key: String? = nil
  @State private var thumbnail: (ThumbnailRequest, CGImage)?
  var body: some View {
    let request = url.map { ThumbnailRequest(url: $0, key: key) }
    Group {
      if let (source, image) = thumbnail, source == request {
        Image(decorative: image, scale: 1).resizable().scaledToFill()
      } else {
        Rectangle().fill(.quaternary)
      }
    }
    .task(id: request) {
      guard let request, thumbnail?.0 != request else { return }
      guard let result = await ThumbnailBank.shared.image(request), !Task.isCancelled else {
        return
      }
      thumbnail = (request, result)
    }
  }
}

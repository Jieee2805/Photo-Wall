import Foundation
import Media
import Metal

/// All studios use the system default Apple GPU. NSCache synchronizes access and
/// a frame holds its own strong references until the Metal fence signals.
final class TextureBudget: @unchecked Sendable {
  static let shared = TextureBudget()
  let details = NSCache<NSString, Texture>()
  let previews = NSCache<NSString, Texture>()
  private var observer: NSObjectProtocol?
  private init() {
    update()
    observer = NotificationCenter.default.addObserver(
      forName: ResourceBudget.changed, object: nil, queue: nil
    ) { [weak self] _ in
      self?.update()
    }
  }
  // Reserve space for the whole overview before spending the remaining budget on detail.
  static func edge(count: Int, bytes: Int) -> Int {
    let perImage = bytes / max(1, count)
    return [256, 192, 128, 96, 64].first { $0 * $0 * 8 <= perImage } ?? 64
  }
  func update() {
    guard let device = MTLCreateSystemDefaultDevice() else { return }
    let limit = ResourceBudget.textures(device.recommendedMaxWorkingSetSize)
    details.totalCostLimit = max(1, limit * 2 / 3)
    previews.totalCostLimit = max(1, limit / 3)
    if ResourceBudget.constrained { details.removeAllObjects() }
  }
}

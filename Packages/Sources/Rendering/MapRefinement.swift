import Core
import Foundation
import Synchronization

/// Each renderer retains one ticket. The worker sees only immutable inputs
/// and its own backdrop. The draw owner alone can publish a matching result.
final class MapRefinement: Sendable {
  private static let queue = DispatchQueue(label: "com.yohaku.map.detail", qos: .userInitiated)
  let key: Project
  let level: Int
  private let notify: @Sendable () -> Void
  private let started = Atomic(false)
  private let output = Mutex<Result<PlatePixels, Error>?>(nil)

  init(key: Project, level: Int, notify: @escaping @Sendable () -> Void) {
    self.key = key
    self.level = level
    self.notify = notify
  }

  var result: Result<PlatePixels, Error>? { output.withLock { $0 } }

  func start() {
    guard !started.exchange(true, ordering: .relaxed) else { return }
    Self.queue.async { [weak self] in
      guard let key = self?.key, let level = self?.level else { return }
      let pixels = Result { try MetalStudio.mapPixels(key, level, cache: AtlasBackdrop()) }
      guard let self else { return }
      output.withLock { $0 = pixels }
      notify()
    }
  }
}

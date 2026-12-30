import Composition
import Core
import Foundation
import Media
import Rendering
import Synchronization

/// Asynchronous warming never blocks a display tick. The wall stays on its
/// static photo until the whole clip can loop on the same clock as its peers.
actor WallPlayback {
  // Count only playing windows. Share the decoded-loop budget even when
  // another document starts or stops while this window is already running.
  private static let players = Mutex(0)
  private static let cpuCache = Mutex<Int?>(nil)
  private static let budgetObserver: Void = {
    _ = NotificationCenter.default.addObserver(
      forName: ResourceBudget.changed, object: nil, queue: nil
    ) { _ in
      WallPlayback.cpuCache.withLock { $0 = nil }
    }
  }()
  private static func currentCPUBudget() -> Int {
    _ = budgetObserver
    return cpuCache.withLock { cached in
      if let cached { return cached }
      let fresh = ResourceBudget.cpu
      cached = fresh
      return fresh
    }
  }
  private struct Key: Equatable {
    let generation: Int, solo: UUID?, duration: Double, budget: Int, ids: Set<UUID>
  }
  private var key: Key?
  private var task: Task<Void, Never>?
  private var strips = [UUID: [PlaybackFrame]]()
  deinit {
    task?.cancel()
    if key != nil { Self.players.withLock { $0 -= 1 } }
  }
  func stop() {
    guard key != nil else { return }
    Self.players.withLock { $0 -= 1 }
    task?.cancel()
    task = nil
    strips.removeAll()
    key = nil
  }

  func sample(
    _ scene: Spread, sources: [UUID: Source], generation: Int, solo: UUID?,
    time: Double, duration: Double, mode: Int, rect: CGRect
  ) -> [UUID: PlaybackFrame] {
    let active = scene.cards.filter {
      (solo == nil || solo == $0.id) && sources[$0.id]?.hasMovie == true
    }
    let started = key == nil
    let windows = Self.players.withLock { count in
      if started { count += 1 }
      return count
    }
    let allowance = min(384 << 20, Self.currentCPUBudget() / 3)
    let budget = allowance / max(1, windows)
    let next = Key(
      generation: generation, solo: solo, duration: duration, budget: budget,
      ids: Set(active.map(\.id)))
    if key != next {
      task?.cancel()
      strips.removeAll()
      key = next
      let ids = active.sorted { a, b in a.intersects(rect) && !b.intersects(rect) }.map(\.id)
      let count = min(90, max(8, Int(24 * duration)))
      let edge = max(4, min(768, Int(sqrt(Double(budget) / Double(max(1, ids.count) * count * 4)))))
      task = Task.detached(priority: .userInitiated) { [weak self] in
        await withTaskGroup(of: (UUID, [PlaybackFrame]).self) { group in
          var iterator = ids.makeIterator()
          func enqueue() {
            guard let id = iterator.next(), !Task.isCancelled else { return }
            group.addTask {
              do {
                guard let url = try sources[id]?.movieURL() else { return (id, []) }
                let images = try await LoopDecoder.read(url, edge: edge, count: count)
                return (id, try images.map { try PlaybackFrame($0) })
              } catch { return (id, []) }
            }
          }
          for _ in 0..<min(ResourceBudget.workers, 4) { enqueue() }
          for await (id, strip) in group {
            guard !Task.isCancelled else {
              group.cancelAll()
              return
            }
            if !strip.isEmpty { await self?.store(id, strip, next) }
            enqueue()
          }
        }
      }
    }
    var result = [UUID: PlaybackFrame]()
    for card in active where card.intersects(rect) {
      guard let strip = strips[card.id] else { continue }
      let phase = time / duration + card.phase(mode, in: scene.size)
      result[card.id] =
        strip[min(strip.count - 1, Int((phase - floor(phase)) * Double(strip.count)))]
    }
    return result
  }
  private func store(_ id: UUID, _ strip: [PlaybackFrame], _ expected: Key) {
    if expected == key && !Task.isCancelled { strips[id] = strip }
  }
}

import Core
import Foundation
import os

package enum ImportCoordinator {
  private static let trace = OSSignposter(subsystem: "com.yohaku.workspace", category: "Import")
  package struct Progress: Sendable {
    package let entries: [Entry], completed: Int, total: Int
  }

  // Completion order never determines the document order. Replenish on each completion
  // instead of waiting for the slowest member of a fixed-size batch.
  @concurrent package static func load(
    _ urls: [URL], into folder: URL, store: PreviewStore,
    update: @MainActor @Sendable (Progress) -> Void
  ) async throws -> [Entry] {
    let interval = trace.beginInterval("Import", id: trace.makeSignpostID())
    defer { trace.endInterval("Import", interval) }
    let files = Library.find(urls)
    try Task.checkCancellation()
    guard !files.isEmpty else { throw StudioError("没有找到可读取的图片") }
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let persistent = await store.disk.configure().limit > 0
    trace.emitEvent("Scanned")
    let result = await withTaskGroup(of: (Int, Entry?).self) { group in
      var slots = [Entry?](repeating: nil, count: files.count)
      var next = 0
      var active = 0
      var completed = 0
      var batch = [Entry]()
      var sent = ContinuousClock.now
      while !Task.isCancelled {
        let workers = ResourceBudget.workers
        while next < files.count && active < workers {
          let index = next
          group.addTask {
            guard !Task.isCancelled else { return (index, nil) }
            let entry = try? await loadOne(files[index], folder, store, persistent)
            return (index, entry)
          }
          next += 1
          active += 1
        }
        guard let (index, entry) = await group.next() else { break }
        active -= 1
        completed += 1
        if let entry {
          slots[index] = entry
          batch.append(entry)
        }
        if completed == 1 || completed == files.count
          || ContinuousClock.now - sent > .milliseconds(90)
        {
          if completed == 1 { trace.emitEvent("FirstPreview") }
          await update(Progress(entries: batch, completed: completed, total: files.count))
          batch.removeAll(keepingCapacity: true)
          sent = .now
        }
      }
      return slots.compactMap { $0 }
    }
    try Task.checkCancellation()
    guard !result.isEmpty else { throw StudioError("没有可用的照片") }
    return result
  }
  private static func loadOne(_ file: URL, _ folder: URL, _ store: PreviewStore, _ persistent: Bool)
    async throws -> Entry
  {
    let stamp = try FileStamp(file)
    let cached = await store.lookup(stamp.key)
    try Task.checkCancellation()
    let (entry, preview) = try autoreleasepool {
      try Library.prepare(file, cache: folder, stamp: stamp, cached: cached)
    }
    if cached !== preview { store.retain(preview, key: stamp.key) }
    if persistent && cached !== preview, let data = try? PropertyListEncoder().encode(preview) {
      await store.disk.write(data, key: stamp.key)
    }
    return entry
  }

  @concurrent package static func verify(_ entries: [Entry]) async -> Int {
    let interval = trace.beginInterval("Verify", id: trace.makeSignpostID())
    defer { trace.endInterval("Verify", interval) }
    return await withTaskGroup(of: Int.self) { group in
      let lanes = min(ResourceBudget.workers, 3)
      for i in 0..<lanes {
        group.addTask(priority: .utility) {
          var failed = 0
          for j in stride(from: i, to: entries.count, by: lanes) {
            if Task.isCancelled { break }
            if (try? entries[j].source.verifiedDigest()) == nil { failed += 1 }
          }
          return failed
        }
      }
      var failures = 0
      for await n in group { failures += n }
      return failures
    }
  }
}

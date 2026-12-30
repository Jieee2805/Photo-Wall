import Composition
import Core
import Documents
import Export
import Media
import SwiftUI
import Synchronization
import UniformTypeIdentifiers

extension Session {
  func choose(_ directory: Bool = false, types: [UTType] = [.image], many: Bool = false) -> [URL] {
    let panel = NSOpenPanel()
    panel.prompt = directory ? "选择文件夹" : "选择"
    panel.allowsMultipleSelection = many
    panel.canChooseDirectories = directory
    panel.canChooseFiles = !directory
    if !directory { panel.allowedContentTypes = types }
    return panel.runModal() == .OK ? panel.urls : []
  }
  enum ImportTarget {
    case photos, folder, background, poster
    var title: String {
      switch self {
      case .photos: "选择照片"
      case .folder: "选择文件夹"
      case .background: "选择背景图片"
      case .poster: "选择海报图片"
      }
    }

    @MainActor func panel() -> NSOpenPanel {
      let panel = NSOpenPanel()
      panel.canChooseDirectories = self == .folder
      panel.canChooseFiles = self != .folder
      panel.allowsMultipleSelection = self == .photos
      if self != .folder { panel.allowedContentTypes = [.image] }
      panel.prompt = title
      panel.title = title
      return panel
    }
  }

  func presentImport(_ target: ImportTarget) {
    guard !busy, let window = NSApp.keyWindow, window.attachedSheet == nil else { return }
    // Let the menu dismiss before opening its sheet. Never attach to a different
    // window if focus has moved while waiting for the next main loop turn.
    Task { @MainActor [weak self, weak window] in
      guard let self, let window, window.isKeyWindow, window.attachedSheet == nil, !busy else {
        return
      }
      let panel = target.panel()
      guard await panel.beginSheetModal(for: window) == .OK else { return }
      importPhotos(panel.urls, background: target == .background, poster: target == .poster)
    }
  }
  func confirmReplace() -> Bool {
    end()
    guard dirty else { return true }
    let alert = NSAlert()
    alert.messageText = "放弃当前作品的未保存修改？"
    alert.addButton(withTitle: "取消")
    alert.addButton(withTitle: "放弃修改")
    return alert.runModal() == .alertSecondButtonReturn
  }
  func open(_ requested: URL? = nil) {
    guard !busy, let url = requested ?? choose(types: [.yohaku]).first, confirmReplace() else {
      return
    }
    run("打开作品") {
      try await self.loadDocument(url)
      NSDocumentController.shared.noteNewRecentDocumentURL(url)
    }
  }
  func loadDocument(_ url: URL) async throws {
    let previous = scopes.count
    scoped(url)
    var switched = false
    defer {
      if !switched {
        while self.scopes.count > previous {
          self.scopes.removeLast().stopAccessingSecurityScopedResource()
        }
      }
    }
    let updates = AsyncStream<(Int, Int)>.makeStream(bufferingPolicy: .bufferingNewest(1))
    let progressTask = Task {
      for await (count, total) in updates.stream {
        guard !Task.isCancelled else { return }
        progress = Double(count) / Double(total)
        status = count == total ? "正在排版" : "校验原片  \(count) / \(total)"
      }
    }
    defer { progressTask.cancel() }
    let task = Task.detached(priority: .userInitiated) {
      defer { updates.continuation.finish() }
      var last = ContinuousClock.now
      let doc = try PackageStore.open(url) { count, total in
        if count == total || ContinuousClock.now - last >= .milliseconds(70) {
          last = .now
          updates.continuation.yield((count, total))
        }
      }
      return (doc, Spread(doc.project))
    }
    let (doc, layout) = try await withTaskCancellationHandler {
      try await task.value
    } onCancel: {
      task.cancel()
    }
    if Task.isCancelled {
      if !doc.portable {
        for ref in doc.sources.values {
          ref.original?.stopAccessingSecurityScopedResource()
          if ref.clip == nil { ref.movie?.stopAccessingSecurityScopedResource() }
        }
      }
      throw CancellationError()
    }
    switched = true
    self.releaseDocument(keeping: max(0, self.scopes.count - previous))
    self.savedRevision = doc.revision
    if !doc.portable {
      for ref in doc.sources.values {
        self.scopes.append(contentsOf: [ref.original, ref.movie].compactMap { $0 })
      }
    }
    self.install(doc.project, sources: doc.sources, layout: layout)
    self.portable = doc.portable
    self.projectURL = url
    self.history = []
    self.future = []
    self.selection = []
    self.editMode = false
    self.dirty = false
    self.snapshots = doc.snapshots
    self.sticker = nil
    self.fit()
  }
  func save(as copy: Bool = false, pack: Bool = false, automatically: Bool = false,
    onSaved: (@MainActor () -> Void)? = nil) {
    guard !busy else { return }
    if automatically {
      guard projectURL != nil, !copy, !pack, !isAdjusting, dirty, backgroundSave == nil else { return }
    }
    end()
    var destination = projectURL
    if destination == nil || copy || pack {
      let panel = NSSavePanel()
      panel.allowedContentTypes = [.yohaku]
      panel.canCreateDirectories = true
      panel.nameFieldStringValue = p.name + (pack ? "  便携" : "") + ".yohakuwork"
      guard panel.runModal() == .OK else { return }
      destination = panel.url
    }
    guard let url = destination else { return }
    if pack && url == projectURL {
      notice = "请另选便携副本位置"
      return
    }
    let state = p
    let refs = sources
    let embed = pack || portable
    let versions = snapshots
    let write: @MainActor () async throws -> Void = { [self] in
      // A manual save may be queued behind a background commit. Use its
      // resulting revision, while keeping the user's original snapshot.
      try Task.checkCancellation()
      let expected = url == projectURL ? savedRevision : nil
      let task = Task.detached(priority: automatically ? .utility : .userInitiated) {
        try PackageStore.save(
          state, sources: refs, at: url, portable: embed, snapshots: versions, expected: expected)
      }
      let revision = try await withTaskCancellationHandler {
        try await task.value
      } onCancel: {
        task.cancel()
      }
      if !pack {
        self.savedRevision = revision
        if url != self.projectURL { self.projectURL = url }
        self.dirty = self.p != state || self.snapshots != versions
        onSaved?()
      }
      if !automatically { NSDocumentController.shared.noteNewRecentDocumentURL(url) }
    }
    if automatically {
      backgroundSave = Task {
        defer { backgroundSave = nil }
        do { try await write() } catch is CancellationError {} catch {
          notice = "自动保存失败，修改仍保留在窗口中。\n" + error.localizedDescription
        }
      }
    } else {
      run(pack ? "收集原片与实况" : "保存作品", write)
    }
  }
  func relink() {
    guard !busy, let folder = choose(true).first else { return }
    let previous = scopes.count
    scoped(folder)
    let state = p
    let refs = sources
    run("校验原片") {
      var finished = false
      defer {
        if !finished {
          while self.scopes.count > previous {
            self.scopes.removeLast().stopAccessingSecurityScopedResource()
          }
        }
      }
      let task = Task.detached { try PackageStore.relink(state, sources: refs, folder: folder) }
      self.sources = try await withTaskCancellationHandler {
        try await task.value
      } onCancel: {
        task.cancel()
      }
      finished = true
      self.refresh()
      self.notice = "剩余 \(self.offline) 张离线。同名但内容不同的文件不会自动替换。"
    }
  }
  func export(_ options: Options) {
    guard !busy else { return }
    end()
    guard let folder = choose(true).first else { return }
    showExport = false
    let state = p
    let refs = sources
    run("正在导出") { [self] in
      let work = Task.detached(priority: .userInitiated) { [weak self] in
        let gate = Mutex(ContinuousClock.now - .seconds(1))
        let report: @Sendable (Double, String) -> Void = { [weak self] value, label in
          // GPU blocks and individual movie decoders can report thousands of
          // completions. Coalesce before scheduling work on the main actor.
          guard
            gate.withLock({ last in
              let now = ContinuousClock.now
              guard value == 1 || now - last >= .milliseconds(45) else { return false }
              last = now
              return true
            })
          else { return }
          Task { @MainActor in
            guard let self, self.busy, value >= self.progress else { return }
            self.progress = value
            self.status = label + " " + value.formatted(.percent.precision(.fractionLength(0)))
          }
        }
        let writer = try Writer(state, refs, options) { report(0.06 * $0, "校验原片") }
        return try await writer.write(folder) { report(0.06 + 0.94 * $0, "正在导出") }
      }
      self.result = try await withTaskCancellationHandler {
        try await work.value
      } onCancel: {
        work.cancel()
      }
    }
  }
}

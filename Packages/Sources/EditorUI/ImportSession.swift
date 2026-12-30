import Core
import Foundation
import Media

extension Session {
  func importPhotos(_ urls: [URL], background: Bool = false, poster: Bool = false) {
    guard !busy, !urls.isEmpty else { return }
    let access = scopes.count
    urls.forEach { scoped($0) }
    let folder = cache.appending(path: UUID().uuidString)
    run("读取照片") { [self] in
      var committed = false
      defer {
        staged.removeAll()
        if !committed {
          while scopes.count > access { scopes.removeLast().stopAccessingSecurityScopedResource() }
          Task.detached { try? FileManager.default.removeItem(at: folder) }
        }
      }
      var total = 0
      let entries = try await ImportCoordinator.load(urls, into: folder, store: previewStore) {
        batch in
        guard !Task.isCancelled else { return }
        total = batch.total
        self.staged.append(contentsOf: batch.entries)
        self.progress = Double(batch.completed) / Double(batch.total)
        self.status = "正在导入   \(batch.completed) / \(batch.total)"
      }
      try Task.checkCancellation()
      if poster {
        guard p.usesDigitBands, p.finish.digitFill == .photo, entries.count == 1 else { return }
      }
      end()
      remember(p)
      var refs = sources
      for item in entries { refs[item.asset.id] = item.source }
      sources = refs
      if poster, var image = entries.first?.asset {
        image.posterOnly = true
        p.assets.removeAll { $0.posterOnly == true }
        p.assets.append(image)
        p.finish.posterPhoto = PosterPhoto(image.id)
      } else if background, let bg = entries.last?.asset {
        if let oldBg = p.decor.background, oldBg != bg.id {
          p.assets.removeAll { $0.id == oldBg }
        }
        p.assets.append(bg)
        p.decor.background = bg.id
      } else {
        p.assets.append(contentsOf: entries.map(\.asset))
      }
      committed = true
      refresh()
      if total != entries.count {
        notice = "成功导入 \(entries.count) 张，无法读取 \(total-entries.count) 张。"
      }
      let token = UUID()
      checks[token] = Task(priority: .utility) { [weak self] in
        let failures = await ImportCoordinator.verify(entries)
        guard !Task.isCancelled, let self else { return }
        checks[token] = nil
        if failures > 0 { notice = "\(failures) 张原片无法通过校验，请检查原片后再保存或导出。" }
      }
    }
  }
}

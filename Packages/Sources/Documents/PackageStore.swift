import Core
import Foundation
import Media
import Synchronization

package struct Opened: Sendable {
  package var revision: UUID?
  package var project: Project
  package var sources: [UUID: Source]
  package var snapshots: [Project]
  package var portable: Bool
}
private struct Index: Codable {
  var revision: UUID?
  var project: Project
  var snapshots: [Project]?
  var embedded: Bool
}
package enum PackageStore {
  private static let writing = Mutex(Set<URL>())
  static func file(_ root: URL, _ id: UUID, _ kind: String) -> URL {
    root.appendingPathComponent(id.uuidString + "." + kind)
  }
  private static func local(_ fingerprint: String) -> URL {
    FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
      .appendingPathComponent("YOHAKU/Links").appendingPathComponent(fingerprint)
  }
  private static func remember(_ url: URL, id: UUID, movie: Bool = false) throws {
    let location = local(id.uuidString + (movie ? ".mov" : ""))
    try FileManager.default.createDirectory(
      at: location.deletingLastPathComponent(), withIntermediateDirectories: true)
    // Ad hoc builds on a Mac without a signing team can be denied app-scoped bookmarks.
    // A standard bookmark can still locate the file, but cannot grant access outside the sandbox.
    let scoped = try? url.bookmarkData(
      options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess],
      includingResourceValuesForKeys: nil, relativeTo: nil)
    let data =
      try scoped
      ?? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
    try data.write(to: location, options: .atomic)
  }
  private static func recall(_ a: Asset, movie: Bool = false) -> URL? {
    guard let data = try? Data(contentsOf: local(a.id.uuidString + (movie ? ".mov" : ""))) else {
      return nil
    }
    var stale = false
    let scopedURL = try? URL(
      resolvingBookmarkData: data, options: [.withSecurityScope, .withoutUI, .withoutMounting],
      relativeTo: nil, bookmarkDataIsStale: &stale)
    guard
      let u = scopedURL
        ?? (try? URL(
          resolvingBookmarkData: data, options: [.withoutUI, .withoutMounting], relativeTo: nil,
          bookmarkDataIsStale: &stale))
    else { return nil }
    let scoped = u.startAccessingSecurityScopedResource()
    guard
      movie
        ? (u.lastPathComponent == a.movie && FileManager.default.isReadableFile(atPath: u.path))
        : ((try? Library.fingerprint(u)) == a.fingerprint)
    else {
      if scoped { u.stopAccessingSecurityScopedResource() }
      return nil
    }
    if stale { try? remember(u, id: a.id, movie: movie) }
    return u
  }
  @discardableResult package static func save(
    _ p: Project, sources: [UUID: Source], at destination: URL, portable: Bool,
    snapshots: [Project] = [], expected: UUID? = nil
  ) throws -> UUID {
    let target = destination.standardizedFileURL
    guard writing.withLock({ $0.insert(target).inserted }) else {
      throw StudioError("其他窗口正在保存这个作品")
    }
    defer { _ = writing.withLock { $0.remove(target) } }
    let revision = UUID()
    let fm = FileManager.default
    func verified(_ project: Project) throws -> Project {
      var copy = try project.checked()
      for i in copy.assets.indices where copy.assets[i].fingerprint.isEmpty {
        try Task.checkCancellation()
        guard let source = sources[copy.assets[i].id] else { throw StudioError("缺少原片") }
        copy.assets[i].fingerprint = try source.verifiedDigest()
      }
      return copy
    }
    let index = Index(
      revision: revision, project: try verified(p),
      snapshots: try snapshots.map(verified), embedded: portable)
    let bytes = try JSONEncoder().encode(index)
    guard bytes.count <= 64 * 1024 * 1024 else { throw StudioError("快照过多，请精简后再保存") }
    let manifest = destination.appendingPathComponent("manifest.json")
    let assets = try inventory(index, validated: true)
    if fm.fileExists(atPath: destination.path) {
      let old = try read(destination)
      guard expected == nil || old.revision == expected else {
        throw StudioError("另一窗口已保存新版本。请另存为新作品。")
      }
      guard old.project.version == 1 else { throw StudioError("不能覆盖其他版本") }
      // Always validate existing document & snapshot versions before overwriting, even across mode changes.
      let oldAssets = try inventory(old)
      if old.embedded == portable, Self.fileSignature(oldAssets) == Self.fileSignature(assets),
        assets.allSatisfy({
          safe(file(destination, $0.id, "jpg"))
            && (portable
              ? (safe(file(destination, $0.id, "original"))
                && ($0.movie == nil || safe(file(destination, $0.id, "mov"))))
              : ($0.embeddedMovie != true || safe(file(destination, $0.id, "mov"))))
        })
      {
        try Task.checkCancellation()
        try bytes.write(to: manifest, options: .atomic)
        return revision
      }
    }
    let stage = try fm.url(
      for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: destination, create: true
    )
    defer { try? fm.removeItem(at: stage) }
    let tmp = stage.appendingPathComponent("Document", isDirectory: true)
    try fm.createDirectory(at: tmp, withIntermediateDirectories: false)
    for a in assets {
      try Task.checkCancellation()
      guard let src = sources[a.id], let preview = src.preview else {
        throw StudioError("缺少预览 " + a.name)
      }
      try fm.copyItem(at: preview, to: file(tmp, a.id, "jpg"))
      if portable {
        guard let u = src.original, fm.isReadableFile(atPath: u.path) else {
          throw StudioError("请重新关联 " + a.name)
        }
        let output = file(tmp, a.id, "original")
        try fm.copyItem(at: u, to: output)
        guard try Library.fingerprint(output) == a.fingerprint else {
          throw StudioError("原片已改变 " + a.name)
        }
        if a.movie != nil {
          guard let movie = try src.movieURL() else { throw StudioError("缺少实况视频 " + a.name) }
          try fm.copyItem(at: movie, to: file(tmp, a.id, "mov"))
        }
      } else if let u = src.original {
        try remember(u, id: a.id)
        if let movie = src.movie, a.embeddedMovie != true {
          try remember(movie, id: a.id, movie: true)
        }
      }
      if !portable, a.embeddedMovie == true {
        guard let movie = try src.movieURL() else { throw StudioError("缺少实况视频 " + a.name) }
        try fm.copyItem(at: movie, to: file(tmp, a.id, "mov"))
      }
    }
    try bytes.write(to: tmp.appendingPathComponent("manifest.json"))
    try Task.checkCancellation()
    if fm.fileExists(atPath: destination.path) {
      guard fm.fileExists(atPath: destination.appendingPathComponent("manifest.json").path) else {
        throw StudioError("目标位置已有其他文件")
      }
      _ = try fm.replaceItemAt(destination, withItemAt: tmp)
    } else {
      try fm.moveItem(at: tmp, to: destination)
    }
    return revision
  }
  private static func safe(_ url: URL) -> Bool {
    guard let r = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey]) else {
      return false
    }
    return r.isRegularFile == true && r.isSymbolicLink != true
  }
  private static func read(_ url: URL) throws -> Index {
    let path = url.appendingPathComponent("manifest.json")
    guard (try url.resourceValues(forKeys: [.isSymbolicLinkKey])).isSymbolicLink != true,
      safe(path), let size = try path.resourceValues(forKeys: [.fileSizeKey]).fileSize,
      size <= 64 * 1024 * 1024
    else { throw StudioError("无效作品，原文件保持不变") }
    return try JSONDecoder().decode(Index.self, from: Data(contentsOf: path))
  }
  private struct FileSignature: Equatable {
    let fingerprint: String
    let hasMovie: Bool
    let embeddedMovie: Bool
  }
  private static func fileSignature(_ assets: [Asset]) -> [UUID: FileSignature] {
    Dictionary(
      uniqueKeysWithValues: assets.map {
        ($0.id, FileSignature(
          fingerprint: $0.fingerprint, hasMovie: $0.movie != nil,
          embeddedMovie: $0.embeddedMovie == true))
      })
  }
  private static func inventory(_ index: Index, validated: Bool = false) throws -> [Asset] {
    var all = [Asset]()
    var keys = [UUID: String]()
    for p in [index.project] + (index.snapshots ?? []) {
      let checked = validated ? p : try p.checked()
      for a in checked.assets {
        if let old = keys[a.id] {
          guard old == a.fingerprint else { throw StudioError("快照中的素材标识冲突") }
          continue
        }
        all.append(a)
        keys[a.id] = a.fingerprint
      }
    }
    return all
  }
  private static func resolve(_ asset: Asset, in url: URL, portable: Bool) -> Source {
    var source = Source(preview: file(url, asset.id, "jpg"))
    if portable {
      let original = file(url, asset.id, "original")
      if safe(original), (try? Library.fingerprint(original)) == asset.fingerprint {
        source.original = original
      }
    } else {
      source.original = recall(asset)
    }
    if portable ? asset.movie != nil : asset.embeddedMovie == true {
      let movie = file(url, asset.id, "mov")
      if safe(movie) { source.movie = movie }
    } else if !portable, asset.movie != nil {
      source.movie = recall(asset, movie: true)
    }
    // Reuse imported previews only after confirming the original's fingerprint.
    if let original = source.original { source.previewKey = try? FileStamp(original).key }
    return source
  }

  package static func open(
    _ url: URL, progress: ((Int, Int) -> Void)? = nil
  ) throws -> Opened {
    let index = try read(url)
    var project = try index.project.checked()
    let snapshots = try (index.snapshots ?? []).map { try $0.checked() }
    let validatedIndex = Index(
      revision: index.revision, project: project, snapshots: snapshots, embedded: index.embedded)
    var refs: [UUID: Source] = [:]
    var done = false
    defer {
      if !done && !index.embedded {
        for source in refs.values {
          source.original?.stopAccessingSecurityScopedResource()
          if source.movie?.deletingLastPathComponent() != url { source.movie?.stopAccessingSecurityScopedResource() }
        }
      }
    }
    // Resolve independent originals in bounded batches. Finish collecting
    // each batch before cancellation so no security scope is lost.
    let assets = try inventory(validatedIndex, validated: true)
    let lanes = min(4, ResourceBudget.workers)
    for start in stride(from: 0, to: assets.count, by: lanes) {
      try Task.checkCancellation()
      let batch = assets[start..<min(start + lanes, assets.count)]
      guard batch.allSatisfy({ safe(file(url, $0.id, "jpg")) }) else {
        throw StudioError("预览文件不完整")
      }
      let resolved = Mutex([UUID: Source]())
      DispatchQueue.concurrentPerform(iterations: batch.count) { offset in
        let asset = batch[start + offset]
        let source = autoreleasepool { resolve(asset, in: url, portable: index.embedded) }
        resolved.withLock { $0[asset.id] = source }
      }
      refs.merge(resolved.withLock { $0 }) { _, new in new }
      progress?(start + batch.count, assets.count)
    }
    try Task.checkCancellation()
    // Older documents can have no EXIF date. Never use the creation time of
    // a regenerated preview, or overwrite an already assigned calendar month.
    for i in project.assets.indices where project.assets[i].month == 0 {
      let asset = project.assets[i]
      let original = refs[asset.id]?.original
      if let time = asset.date ?? (try? original?.resourceValues(forKeys: [.creationDateKey]).creationDate) {
        project.assets[i].date = time
        project.assets[i].month = Calendar(identifier: .gregorian).component(.month, from: time)
      }
    }
    done = true
    return Opened(
      revision: index.revision, project: project, sources: refs, snapshots: index.snapshots ?? [],
      portable: index.embedded)
  }
  package static func relink(_ project: Project, sources: [UUID: Source], folder: URL) throws
    -> [UUID: Source]
  {
    var links = sources
    let wanted = Set(project.assets.map(\.fingerprint))
    var found: [String: [URL]] = [:]
    for url in Library.find([folder]) {
      try Task.checkCancellation()
      if let key = try? Library.fingerprint(url), wanted.contains(key) {
        found[key, default: []].append(url)
      }
    }
    for a in project.assets {
      guard let items = found[a.fingerprint], items.count == 1, let url = items.first else {
        continue
      }
      links[a.id]?.original = url
      try remember(url, id: a.id)
      if a.embeddedMovie != true, let movie = a.movie,
        movie == (movie as NSString).lastPathComponent
      {
        let u = url.deletingLastPathComponent().appendingPathComponent(movie)
        links[a.id]?.movie = safe(u) ? u : nil
        if safe(u) { try remember(u, id: a.id, movie: true) }
      }
    }
    return links
  }
}

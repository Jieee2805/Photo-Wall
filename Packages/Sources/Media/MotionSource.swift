import Core
import Foundation
import Synchronization

/// No movie bytes are copied until playback or packaging. Readers sharing a source
/// serialize the first extraction and only see a fully written temporary file.
package final class EmbeddedClip: Sendable {
  let size: UInt64
  let destination: URL
  private let ready = Mutex(false)
  init(size: UInt64, destination: URL) {
    self.size = size
    self.destination = destination
  }
  func materialize(_ original: URL) throws -> URL {
    try ready.withLock { done in
      if done && FileManager.default.fileExists(atPath: destination.path) { return destination }
      let input = try FileHandle(forReadingFrom: original)
      defer { try? input.close() }
      let end = try input.seekToEnd()
      guard size < end else { throw StudioError("实况数据已改变") }
      try input.seek(toOffset: end - size)
      let temporary = destination.deletingLastPathComponent().appending(path: UUID().uuidString)
      let fm = FileManager.default
      guard fm.createFile(atPath: temporary.path, contents: nil) else {
        throw StudioError("无法暂存实况")
      }
      defer { try? fm.removeItem(at: temporary) }
      let output = try FileHandle(forWritingTo: temporary)
      defer { try? output.close() }
      var left = Int(size)
      while left > 0 {
        try Task.checkCancellation()
        guard let chunk = try input.read(upToCount: min(left, 1 << 20)), !chunk.isEmpty else {
          throw StudioError("实况数据不完整")
        }
        try output.write(contentsOf: chunk)
        left -= chunk.count
      }
      try output.close()
      try fm.moveItem(at: temporary, to: destination)
      done = true
      return destination
    }
  }
}

package final class Verification: Sendable {
  let stamp: FileStamp
  private let value = Mutex<String?>(nil)
  init(_ stamp: FileStamp) { self.stamp = stamp }
  func verified(_ url: URL) throws -> String {
    try value.withLock { hash in
      guard try FileStamp(url) == stamp else { throw StudioError("导入后原片已改变，请重新导入") }
      if let hash { return hash }
      let digest = try Library.fingerprint(url)
      guard try FileStamp(url) == stamp else { throw StudioError("校验过程中原片已改变") }
      hash = digest
      return digest
    }
  }
}
extension Source {
  package var hasMovie: Bool { movie != nil || clip != nil }
  package func movieURL() throws -> URL? {
    if let movie { return movie }
    guard let clip, let original else { return nil }
    return try clip.materialize(original)
  }
  package func verifiedDigest() throws -> String {
    guard let verification, let original else { throw StudioError("缺少原片校验信息") }
    return try verification.verified(original)
  }
}

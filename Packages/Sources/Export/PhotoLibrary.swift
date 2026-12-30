import Core
import Foundation
import Photos
import UniformTypeIdentifiers
import zlib

extension LiveArchive {
  // Read only the two uncompressed files produced by this app, never arbitrary ZIP paths.
  package static func components(_ url: URL) throws -> (String, Data, Data) {
    let bytes = try Data(contentsOf: url, options: .mappedIfSafe)
    var cursor = 0
    var result = [String: Data]()
    let invalid = StudioError("实况包内容缺失或已损坏")
    func word(_ i: Int, _ count: Int) -> Int {
      (0..<count).reduce(0) { $0 | Int(bytes[cursor + i + $1]) << ($1 * 8) }
    }
    for _ in 0..<2 {
      guard bytes.count - cursor >= 30, word(0, 4) == 0x0403_4b50, word(6, 2) == 0, word(8, 2) == 0
      else { throw invalid }
      let size = word(18, 4)
      let nameEnd = cursor + 30 + word(26, 2)
      let start = nameEnd + word(28, 2)
      let end = start + size
      guard size > 0, end <= bytes.count,
        let name = String(data: bytes[cursor + 30..<nameEnd], encoding: .utf8),
        ["YOHAKU.mov", "YOHAKU.heic", "YOHAKU.jpg"].contains(name)
      else { throw invalid }
      let data = bytes.subdata(in: start..<end)
      let crc = data.withUnsafeBytes {
        Int(crc32_z(0, $0.bindMemory(to: UInt8.self).baseAddress, $0.count))
      }
      guard word(14, 4) == crc else { throw invalid }
      result[name] = data
      cursor = end
    }
    let still = result["YOHAKU.heic"] == nil ? "YOHAKU.jpg" : "YOHAKU.heic"
    guard let image = result[still], let movie = result["YOHAKU.mov"] else { throw invalid }
    return (still, image, movie)
  }
  /// Keep both file URLs alive until PhotoKit finishes its asynchronous transaction.
  package static func withPhotoFiles(
    _ url: URL, perform: @Sendable (URL, URL) async throws -> Void
  ) async throws {
    let fm = FileManager.default
    if url.pathExtension.lowercased() != "livp" {
      let movie = url.deletingPathExtension().appendingPathExtension("mov")
      guard fm.isReadableFile(atPath: url.path), fm.isReadableFile(atPath: movie.path) else {
        throw StudioError("缺少实况封面或同名 MOV，请检查导出文件夹。")
      }
      try await perform(url, movie)
      return
    }

    let directory = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try fm.createDirectory(at: directory, withIntermediateDirectories: false)
    defer { try? fm.removeItem(at: directory) }
    let base = directory.appendingPathComponent(url.deletingPathExtension().lastPathComponent)
    let still = try unpack(url, to: base)
    try Task.checkCancellation()
    try await perform(still, base.appendingPathExtension("mov"))
  }

  private static func unpack(_ url: URL, to base: URL) throws -> URL {
    let (name, image, movie) = try components(url)
    let still = base.appendingPathExtension(name == "YOHAKU.heic" ? "heic" : "jpg")
    try image.write(to: still)
    try movie.write(to: base.appendingPathExtension("mov"))
    return still
  }

  package static func addToPhotos(_ url: URL) async throws {
    let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
    guard status == .authorized || status == .limited else {
      throw StudioError("没有添加照片的权限，导出文件已保留")
    }
    guard PHAssetCreationRequest.supportsAssetResourceTypes([
      NSNumber(value: PHAssetResourceType.photo.rawValue),
      NSNumber(value: PHAssetResourceType.pairedVideo.rawValue)
    ]) else {
      throw StudioError("系统不支持添加实况照片，导出文件已保留。")
    }
    do {
      try await withPhotoFiles(url) { still, movie in
        try await PHPhotoLibrary.shared().performChanges {
          let request = PHAssetCreationRequest.forAsset()
          let cover = PHAssetResourceCreationOptions()
          cover.contentType = still.pathExtension.lowercased() == "heic" ? .heic : .jpeg
          let video = PHAssetResourceCreationOptions()
          video.contentType = .quickTimeMovie
          request.addResource(with: .photo, fileURL: still, options: cover)
          request.addResource(with: .pairedVideo, fileURL: movie, options: video)
        }
      }
    } catch let error as NSError where error.domain == PHPhotosErrorDomain
      && error.code == PHPhotosError.Code.changeNotSupported.rawValue {
      throw StudioError("系统照片拒绝添加这组实况资源（3300）。文件已保留。可将同名静图和 MOV 一起导入“照片”。")
    }
  }
}

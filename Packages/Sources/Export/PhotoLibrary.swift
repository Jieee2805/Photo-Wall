import Core
import Foundation
import Photos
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
  package static func addToPhotos(_ url: URL) async throws {
    let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
    guard status == .authorized || status == .limited else {
      throw StudioError("没有添加照片的权限，导出文件已保留")
    }
    if url.pathExtension != "livp" {
      let movieURL = url.deletingPathExtension().appendingPathExtension("mov")
      try await PHPhotoLibrary.shared().performChanges {
        let request = PHAssetCreationRequest.forAsset()
        request.addResource(with: .photo, fileURL: url, options: nil)
        request.addResource(with: .pairedVideo, fileURL: movieURL, options: nil)
      }
      return
    }
    let (name, image, movie) = try components(url)
    try await PHPhotoLibrary.shared().performChanges {
      let request = PHAssetCreationRequest.forAsset()
      let stillOptions = PHAssetResourceCreationOptions()
      stillOptions.originalFilename = name
      let videoOptions = PHAssetResourceCreationOptions()
      videoOptions.originalFilename = "YOHAKU.mov"
      request.addResource(with: .photo, data: image, options: stillOptions)
      request.addResource(with: .pairedVideo, data: movie, options: videoOptions)
    }
  }
}

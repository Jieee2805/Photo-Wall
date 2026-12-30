import Core
import Foundation
import zlib

package enum LiveArchive {
  static func save(_ still: URL, _ video: URL, to url: URL) throws {
    var output = Data()
    var central = Data()
    for file in [still, video] {
      let name = Data(("YOHAKU." + file.pathExtension).utf8)
      let data = try Data(contentsOf: file, options: .mappedIfSafe)
      guard data.count < Int(UInt32.max) - output.count - 4096 else {
        throw StudioError("实况包超过 4 GB")
      }
      let checksum = data.withUnsafeBytes {
        UInt32(crc32_z(0, $0.bindMemory(to: UInt8.self).baseAddress, $0.count))
      }
      var common = Data()
      for n: UInt16 in [20, 0, 0, 0, 33] { common.appendLE(n) }
      common.appendLE(checksum)
      common.appendLE(UInt32(data.count))
      common.appendLE(UInt32(data.count))
      common.appendLE(UInt16(name.count))
      common.appendLE(UInt16(0))
      central.appendLE(UInt32(0x0201_4b50))
      central.appendLE(UInt16(20))
      central.append(common)
      central.append(Data(count: 10))
      central.appendLE(UInt32(output.count))
      central.append(name)
      output.appendLE(UInt32(0x0403_4b50))
      output.append(common)
      output.append(name)
      output.append(data)
    }
    let begin = UInt32(output.count)
    output.append(central)
    output.appendLE(UInt32(0x0605_4b50))
    for n: UInt16 in [0, 0, 2, 2] { output.appendLE(n) }
    output.appendLE(UInt32(central.count))
    output.appendLE(begin)
    output.appendLE(UInt16(0))
    try output.write(to: url, options: .atomic)
  }
  static func motionJPEG(_ cover: URL, _ movie: URL, to url: URL) throws {
    var image = try Data(contentsOf: cover)
    let index = try GainMapIndex(image)
    let video = try Data(contentsOf: movie, options: .mappedIfSafe)
    let hdr = index == nil ? "" :
      #"xmlns:hdrgm="http://ns.adobe.com/hdr-gain-map/1.0/" hdrgm:Version="1.0""#
    let gainItem = index.map {
      #"<rdf:li rdf:parseType="Resource"><Container:Item Item:Mime="image/jpeg" Item:Semantic="GainMap" Item:Length="\#($0.auxiliary)" Item:Padding="0"/></rdf:li>"#
    } ?? ""
    let xmp = """
      <x:xmpmeta xmlns:x="adobe:ns:meta/">
        <rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#">
          <rdf:Description rdf:about=""
            xmlns:GCamera="http://ns.google.com/photos/1.0/camera/"
            xmlns:Container="http://ns.google.com/photos/1.0/container/"
            xmlns:Item="http://ns.google.com/photos/1.0/container/item/"
            \(hdr)
            GCamera:MotionPhoto="1"
            GCamera:MotionPhotoVersion="1"
            GCamera:MotionPhotoPresentationTimestampUs="0">
            <Container:Directory><rdf:Seq>
              <rdf:li rdf:parseType="Resource"><Container:Item Item:Mime="image/jpeg" Item:Semantic="Primary"/></rdf:li>
              \(gainItem)
              <rdf:li rdf:parseType="Resource"><Container:Item Item:Mime="video/mp4" Item:Semantic="MotionPhoto" Item:Length="\(video.count)" Item:Padding="0"/></rdf:li>
            </rdf:Seq></Container:Directory>
          </rdf:Description>
        </rdf:RDF>
      </x:xmpmeta>
      """
    let payload = Data(("http://ns.adobe.com/xap/1.0/\0" + xmp).utf8)
    let n = payload.count + 2
    // Keep JFIF immediately after SOI. Both MPF and its auxiliary move together.
    let insertion = image.starts(with: [255, 216, 255, 224]) && image.count >= 6
      ? 4 + Int(image[4]) * 256 + Int(image[5]) : 2
    guard insertion <= image.count else { throw StudioError("动态封面头部不完整") }
    try index?.extendPrimary(&image, by: n + 2)
    var result = Data()
    result.reserveCapacity(image.count + n + 2 + video.count)
    result.append(image.prefix(insertion))
    result.append(contentsOf: [255, 225, UInt8(n >> 8), UInt8(n & 255)])
    result.append(payload)
    result.append(image.dropFirst(insertion))
    result.append(video)
    try result.write(to: url, options: .atomic)
  }
}

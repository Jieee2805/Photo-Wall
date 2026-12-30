import Core
import CoreImage
import Foundation
import ImageIO

extension Data {
  mutating func appendLE<T: FixedWidthInteger>(_ value: T) {
    var little = value.littleEndian
    Swift.withUnsafeBytes(of: &little) { append(contentsOf: $0) }
  }
}
extension Writer {
  func pyramid(_ box: CGRect, _ url: URL) throws {
    let stem = url.deletingPathExtension()
    let dir = stem.deletingLastPathComponent().appending(path: stem.lastPathComponent + "_files")
    let dzi = stem.appendingPathExtension("dzi")
    let top = Int(ceil(log2(max(box.width, box.height))))
    let fm = FileManager.default
    guard !fm.fileExists(atPath: dzi.path) else { throw StudioError("描述文件已存在") }
    try fm.createDirectory(at: dir, withIntermediateDirectories: false)
    var finished = false
    defer { if !finished { try? fm.removeItem(at: dir) } }
    for level in 0...top {
      let step = pow(2.0, Double(top - level))
      let folder = dir.appendingPathComponent(String(level))
      try fm.createDirectory(at: folder, withIntermediateDirectories: false)
      for j in 0..<Int(ceil(box.height / step / 512)) {
        for i in 0..<Int(ceil(box.width / step / 512)) {
          try Task.checkCancellation()
          let r = CGRect(
            x: box.minX + Double(i) * 512 * step, y: box.minY + Double(j) * 512 * step,
            width: 512 * step, height: 512 * step
          ).insetBy(dx: -step, dy: -step).intersection(box)
          let rounded = CGRect(
            origin: r.origin,
            size: CGSize(width: ceil(r.width / step) * step, height: ceil(r.height / step) * step))
          try autoreleasepool {
            let img = try raster(rounded, scale: 1 / step)
            try encode(img, .jpeg, folder.appendingPathComponent("\(i)_\(j).jpg"))
          }
        }
      }
    }
    let html = """
      <!doctype html><meta charset="UTF-8"><title>余白  Deep Zoom</title>
      <style>body{margin:0;background:#262827}canvas{display:block;cursor:grab;touch-action:none}</style><canvas></canvas>
      <script>let c=document.querySelector("canvas"),g=c.getContext("2d"),w=\(Int(box.width)),h=\(Int(box.height)),z=Math.min(innerWidth/w,innerHeight/h),x=(innerWidth-w*z)/2,y=(innerHeight-h*z)/2,t=0;
      function show(){c.width=innerWidth;c.height=innerHeight;let id=++t,n=\(top),l=Math.min(n,Math.max(0,n+Math.ceil(Math.log2(z)))),d=2**(n-l)*z,s=512*d;
      for(let i=Math.max(0,Math.floor(-x/s));i<Math.min(w*z/s,(c.width-x)/s);i++)for(let j=Math.max(0,Math.floor(-y/s));j<Math.min(h*z/s,(c.height-y)/s);j++){let a=new Image();a.onload=()=>{if(t==id)g.drawImage(a,x+i*s-(i?d:0),y+j*s-(j?d:0),a.width*d,a.height*d)};a.src="\(dir.lastPathComponent)/"+l+"/"+i+"_"+j+".jpg"}}
      onwheel=e=>{let k=e.deltaY>0?0.8:1.25;if(z*k>16||z*k<0.0001)return;x=e.clientX-(e.clientX-x)*k;y=e.clientY-(e.clientY-y)*k;z*=k;show()};onpointermove=e=>{if(e.buttons){x+=e.movementX;y+=e.movementY;show()}};onresize=show;show()</script>
      """
    let xml = """
      <Image xmlns="http://schemas.microsoft.com/deepzoom/2008" Format="jpg" Overlap="1" TileSize="512">
        <Size Width="\(Int(box.width))" Height="\(Int(box.height))"/>
      </Image>
      """
    try Data(xml.utf8).write(to: dzi, options: .withoutOverwriting)
    do { try Data(html.utf8).write(to: url, options: .withoutOverwriting) } catch {
      try? fm.removeItem(at: dzi)
      throw error
    }
    finished = true
  }
  // BigTIFF little endian, strips of interleaved 8-bit sRGB, uncompressed.
  func bigTiff(_ box: CGRect, _ url: URL) throws {
    let w = Int(box.width)
    let h = Int(box.height)
    let rows = 128
    let count = (h + rows - 1) / rows
    let tags = 10
    let base = 16 + 8 + tags * 20 + 8
    let headerSize = base + count * 16
    var data = Data([73, 73, 43, 0, 8, 0, 0, 0])
    data.appendLE(UInt64(16))
    data.appendLE(UInt64(tags))
    func field(_ tag: UInt16, _ type: UInt16, _ value: UInt64, _ number: Int = 1) {
      data.appendLE(tag)
      data.appendLE(type)
      data.appendLE(UInt64(number))
      data.appendLE(value)
    }
    field(256, 4, UInt64(w))
    field(257, 4, UInt64(h))
    field(258, 3, 0x0008_0008_0008, 3)
    field(259, 3, 1)
    field(262, 3, 2)
    field(273, 16, UInt64(count == 1 ? headerSize : base), count)
    field(277, 3, 3)
    field(278, 4, UInt64(rows))
    field(279, 16, UInt64(count == 1 ? w * h * 3 : base + 8 * count), count)
    field(284, 3, 1)
    data.appendLE(UInt64(0))
    for i in 0..<count { data.appendLE(UInt64(headerSize + i * rows * w * 3)) }
    for i in 0..<count { data.appendLE(UInt64(min(rows, h - i * rows) * w * 3)) }
    try data.write(to: url, options: .withoutOverwriting)
    let file = try FileHandle(forWritingTo: url)
    defer { try? file.close() }
    try file.seekToEnd()
    // Render 2048px vertical bands at once so each 2048x2048 master GPU block is drawn once
    // instead of 16x per 128-row strip; uncompressed strips stay contiguous in the BigTIFF file.
    for yBand in stride(from: 0, to: h, by: 2048) {
      let bandH = min(2048, h - yBand)
      var band = Data(count: w * bandH * 3)
      for x in stride(from: 0, to: w, by: 2048) {
        try autoreleasepool {
          let width = min(2048, w - x)
          let r = CGRect(
            x: box.minX + Double(x), y: box.minY + Double(yBand), width: Double(width),
            height: Double(bandH))
          let image = try raster(r)
          var pixels = [UInt8](repeating: 0, count: width * bandH * 4)
          ctx.render(
            image, toBitmap: &pixels, rowBytes: width * 4, bounds: image.extent, format: .RGBA8,
            colorSpace: srgb)
          band.withUnsafeMutableBytes { dst in
            let d = dst.bindMemory(to: UInt8.self)
            for j in 0..<bandH {
              for i in 0..<width {
                let offset = 3 * (j * w + x + i)
                let src = 4 * (j * width + i)
                d[offset] = pixels[src]
                d[offset + 1] = pixels[src + 1]
                d[offset + 2] = pixels[src + 2]
              }
            }
          }
        }
      }
      try file.write(contentsOf: band)
    }
  }
}

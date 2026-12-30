import Core
import CoreGraphics
import Foundation

extension Spread {
  /// Partition the area of ink, not the bounding box of the entire title. Every
  /// picture owns a nonempty section of the mask, including narrow curved strokes.
  mutating func poster(_ photos: [Asset], _ p: Project, _ area: CGRect) -> Bool {
    guard p.digitMinimum > 0, photos.count >= p.digitMinimum,
      let path = Numerals.outline(p, area)
    else { return false }
    let box = path.boundingBoxOfPath
    guard box.width > 0, box.height > 0 else { return false }
    let scale = max(256, sqrt(Double(photos.count) * 110)) / max(box.width, box.height)
    let w = max(1, Int(ceil(box.width * scale)))
    let h = max(1, Int(ceil(box.height * scale)))
    guard
      let context = CGContext(
        data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
        space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0), let pixels = context.data
    else { return false }
    context.translateBy(x: 0, y: CGFloat(h))
    context.scaleBy(x: scale, y: -scale)
    context.translateBy(x: -box.minX, y: -box.minY)
    context.setFillColor(gray: 1, alpha: 1)
    context.addPath(path)
    context.fillPath()
    let stride = w + 1
    var sums = [Int](repeating: 0, count: stride * (h + 1))
    let bytes = pixels.assumingMemoryBound(to: UInt8.self)
    for y in 0..<h {
      var row = 0
      for x in 0..<w {
        row += Int(bytes[y * w + x])
        sums[(y + 1) * stride + x + 1] = sums[y * stride + x + 1] + row
      }
    }
    func mass(_ x: Int, _ y: Int, _ r: Int, _ b: Int) -> Int {
      sums[b * stride + r] - sums[y * stride + r] - sums[b * stride + x] + sums[y * stride + x]
    }
    var slots = [CGRect]()
    func divide(_ x0: Int, _ y0: Int, _ x1: Int, _ y1: Int, _ n: Int) {
      if Task.isCancelled { return }
      var x = x0
      var y = y0
      var r = x1
      var b = y1
      let total = mass(x, y, r, b)
      guard total > 0 else { return }
      // Trim blank margins before each split to avoid placing a focal point in a counter.
      while x + 1 < r && mass(x, y, x + 1, b) == 0 { x += 1 }
      while y + 1 < b && mass(x, y, r, y + 1) == 0 { y += 1 }
      while x + 1 < r && mass(r - 1, y, r, b) == 0 { r -= 1 }
      while y + 1 < b && mass(x, b - 1, r, b) == 0 { b -= 1 }
      if n == 1 {
        let gap = min(p.gap * size.width * 0.35, Double(min(r - x, b - y)) / scale * 0.12)
        var cell = CGRect(
          x: box.minX + Double(x) / scale, y: box.minY + Double(y) / scale,
          width: Double(r - x) / scale, height: Double(b - y) / scale
        ).insetBy(dx: gap, dy: gap)
        let center = CGPoint(x: cell.midX, y: cell.midY)
        if !path.contains(center) {
          // A curved or disjoint stroke can still surround the cell centre.
          // Find the largest inscribed crop with an editable centre inside the ink.
          var best = 0.0
          let original = cell
          for v in y..<b {
            for u in x..<r where bytes[v * w + u] > 127 {
              let point = CGPoint(
                x: box.minX + (Double(u) + 0.5) / scale, y: box.minY + (Double(v) + 0.5) / scale)
              let dx = abs(center.x - point.x)
              let dy = abs(center.y - point.y)
              guard dx < original.width / 2, dy < original.height / 2 else { continue }
              let area = (original.width - 2 * dx) * (original.height - 2 * dy)
              if area > best && path.contains(point) {
                best = area
                cell = original.insetBy(dx: dx, dy: dy).offsetBy(
                  dx: point.x - center.x, dy: point.y - center.y)
              }
            }
          }
        }
        slots.append(cell)
        return
      }
      let left = n / 2
      let target = Double(total) * Double(left) / Double(n)
      let horizontal = r - x >= b - y
      let lo = horizontal ? x : y
      let hi = horizontal ? r : b
      guard hi - lo > 1 else { return }
      func prefixMass(_ i: Int) -> Int {
        horizontal ? mass(x, y, i, b) : mass(x, y, r, i)
      }
      // Prefix mass is monotonic across lo + 1..<hi; binary search for the first split >= target.
      var low = lo + 1
      var high = hi - 1
      while low < high {
        let mid = low + (high - low) / 2
        if Double(prefixMass(mid)) < target {
          low = mid + 1
        } else {
          high = mid
        }
      }
      var cut = low
      if low > lo + 1 {
        let dCur = abs(Double(prefixMass(low)) - target)
        let dPrev = abs(Double(prefixMass(low - 1)) - target)
        if dPrev <= dCur { cut = low - 1 }
      }
      if horizontal {
        divide(x, y, cut, b, left)
        divide(cut, y, r, b, n - left)
      } else {
        divide(x, y, r, cut, left)
        divide(x, cut, r, b, n - left)
      }
    }
    divide(0, 0, w, h, photos.count)
    guard slots.count == photos.count else { return false }
    let order = Layout.slotOrder(
      slots.map { CGPoint(x: $0.midX, y: $0.midY) }, p, area,
      sqrt(box.width * box.height / Double(photos.count)))
    for (a, i) in zip(photos, order) {
      let edit = p.edits[a.id] ?? Adjustment()
      let cell = slots[i]
      let rect = cell.insetBy(
        dx: cell.width * (1 - edit.scale) / 2, dy: cell.height * (1 - edit.scale) / 2
      )
      .offsetBy(dx: edit.x * size.width, dy: edit.y * size.height)
      cards.append(
        Card(
          asset: a, edit: edit, box: rect, rotation: edit.angle * .pi / 180, frame: .plain,
          pin: .none))
    }
    return true
  }
}

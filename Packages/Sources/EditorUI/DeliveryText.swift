import Foundation

enum DeliveryText {
  static func dimensions(_ sizes: [CGSize]) -> String {
    guard let first = sizes.first else { return "未选择切片" }
    func extent(_ axis: KeyPath<CGSize, CGFloat>) -> String {
      let pixels = sizes.map { Int($0[keyPath: axis]) }
      let low = pixels.min() ?? Int(first[keyPath: axis])
      let high = pixels.max() ?? low
      return low == high ? "\(low)" : "\(low)–\(high)"
    }
    return "\(extent(\.width)) × \(extent(\.height)) px"
  }
  static func mb(_ n: Double) -> String {
    if n >= 1000 { return String(format: "%.2f GB", n / 1000) }
    return n < 0.1 ? String(format: "%.0f KB", n * 1000) : String(format: "%.1f MB", n)
  }
  static func range(_ values: [Double]) -> String {
    guard let smallest = values.min(), let largest = values.max() else { return "—" }
    let low = mb(smallest)
    let high = mb(largest)
    if low == high { return low }
    let lower = low.split(separator: " ")
    if let unit = lower.last, high.hasSuffix(unit) { return "\(lower[0])–\(high)" }
    return "\(low)–\(high)"
  }
}

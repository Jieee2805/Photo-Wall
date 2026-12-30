import Foundation

extension Slices {
  package enum Preset: String, Choice {
    case none = "不拆分"
    case nine = "九宫格"
    case four = "四宫格"
    case six = "六宫格"
    case horizontal = "横三联"
    case vertical = "竖三联"
    package var grid: (rows: Int, columns: Int) {
      switch self {
      case .none: (1, 1)
      case .nine: (3, 3)
      case .four: (2, 2)
      case .six: (2, 3)
      case .horizontal: (1, 3)
      case .vertical: (3, 1)
      }
    }
  }
  package var rowCount: Int { rows.count + 1 }
  package var columnCount: Int { cols.count + 1 }
  package var count: Int { rowCount * columnCount }
  package var centerIndex: Int { rowCount / 2 * columnCount + columnCount / 2 }

  package mutating func apply(_ preset: Preset) {
    rows = Self.cuts(preset.grid.rows)
    cols = Self.cuts(preset.grid.columns)
    if preset == .none { overlap = 0 }
  }
  package mutating func equalize() {
    rows = Self.cuts(rowCount)
    cols = Self.cuts(columnCount)
  }

  package struct Divider: Equatable, Sendable {
    package let vertical: Bool
    package let index: Int
    package init(vertical: Bool, index: Int) {
      self.vertical = vertical
      self.index = index
    }
  }

  /// Hit distance is measured in canvas pixels, scaled from screen points by the view.
  package func hit(_ point: CGPoint, size: CGSize, tolerance: CGFloat) -> Divider? {
    guard CGRect(origin: .zero, size: size).contains(point) else { return nil }
    var closest: Divider?
    var distance = tolerance
    for vertical in [true, false] {
      for (i, position) in (vertical ? cols : rows).enumerated() {
        let delta = abs(
          vertical ? point.x - position * size.width : point.y - position * size.height)
        if delta <= distance {
          distance = delta
          closest = Divider(vertical: vertical, index: i)
        }
      }
    }
    return closest
  }

  package mutating func move(_ line: Divider, to value: Double) {
    var positions = line.vertical ? cols : rows
    let i = line.index
    guard positions.indices.contains(i), value.isFinite else { return }
    let previous = i == 0 ? 0 : positions[i - 1]
    let next = i + 1 == positions.count ? 1 : positions[i + 1]
    let gap = min(0.02, (next - previous) / 3)
    positions[i] = min(next - gap, max(previous + gap, value))
    if line.vertical { cols = positions } else { rows = positions }
  }
}

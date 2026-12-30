import SwiftUI

/// Only for bounded inspector choices. Keep controls mounted while the panel
/// scrolls so neither thumbnail tasks nor the row layout depend on visibility.
struct InspectorGrid: Layout {
  let columns: Int
  var spacing: CGFloat = 6
  var rowSpacing: CGFloat?
  struct Cache {
    var width: CGFloat = -1
    var columns = 0
    var spacing: CGFloat = -1
    var heights = [CGFloat]()
    var cellWidth: CGFloat {
      max(0, (width - CGFloat(columns - 1) * spacing) / CGFloat(columns))
    }
  }
  func makeCache(subviews: Subviews) -> Cache { Cache() }
  func updateCache(_ cache: inout Cache, subviews: Subviews) { cache = Cache() }

  private func measure(_ width: CGFloat, _ views: Subviews, _ cache: inout Cache) {
    guard cache.width != width || cache.columns != columns || cache.spacing != spacing else {
      return
    }
    cache = Cache(width: width, columns: columns, spacing: spacing)
    let proposal = ProposedViewSize(width: cache.cellWidth, height: nil)
    for (i, cell) in views.enumerated() {
      if i % columns == 0 { cache.heights.append(0) }
      cache.heights[i / columns] = max(
        cache.heights[i / columns], cell.sizeThatFits(proposal).height)
    }
  }
  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) -> CGSize {
    let width = proposal.width.flatMap { $0.isFinite ? $0 : nil } ?? 300
    measure(width, subviews, &cache)
    let gaps = CGFloat(max(0, cache.heights.count - 1)) * (rowSpacing ?? spacing)
    return CGSize(width: width, height: cache.heights.reduce(0, +) + gaps)
  }
  func placeSubviews(
    in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache
  ) {
    measure(bounds.width, subviews, &cache)
    var y = bounds.minY
    for (i, cell) in subviews.enumerated() {
      let height = cache.heights[i / columns]
      let x = bounds.minX + CGFloat(i % columns) * (cache.cellWidth + spacing)
      cell.place(
        at: CGPoint(x: x + cache.cellWidth / 2, y: y + height / 2), anchor: .center,
        proposal: ProposedViewSize(width: cache.cellWidth, height: height))
      if i % columns == columns - 1 { y += height + (rowSpacing ?? spacing) }
    }
  }
}

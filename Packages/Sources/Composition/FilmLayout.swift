import Core
import Foundation

/// The molded mount, its printed window and the image use the same inset.
package enum SlideGeometry {
  private static let side = 0.11
  private static let end = 0.13

  package static func aperture(_ box: CGRect) -> CGRect {
    box.insetBy(dx: box.width * side, dy: box.height * end)
  }

  static func outerRatio(_ photo: Double) -> Double {
    photo * (1 - 2 * end) / (1 - 2 * side)
  }
}

extension Spread {
  /// Based on Demo's `layoutFilm` (`shared/layoutEngine.ts:1095-1390`):
  /// justified continuous 35mm / 120 / Hasselblad / Cinema strips with leader tongue & canister caps,
  /// OR backlit Kodachrome/Fujichrome slide mount grid (`decor.film == 2`).
  mutating func layoutFilmTemplate(_ photos: [Asset], _ p: Project, _ area: CGRect) {
    let n = photos.count
    guard n > 0 else { return }
    let d = p.decor
    let f = p.finish

    let innerW = area.width
    let innerH = area.height
    let startX = area.minX
    let startY = area.minY

    // Slide Mounts (decor.film == 2): crisp balanced grid on light table
    if d.film == 2 {
      let targetGap = min(
        max(0, p.gap) * size.width * 0.68, sqrt(innerW * innerH / Double(n)) * 0.30)
      if p.aspect == 0 {
        let ratios = photos.map { SlideGeometry.outerRatio(RowPacking.nativeAspect($0)) }
        packJustifiedRows(photos, ratios, in: area, gap: targetGap, p: p)
        return
      }
      let idealCols = max(1, Int(sqrt(Double(n) * innerW / max(1, innerH)).rounded()))
      var bestCols = idealCols
      var bestScore = Double.infinity
      for cand in max(1, idealCols - 2)...(idealCols + 2) {
        let rCand = max(1, (n + cand - 1) / cand)
        let empty = rCand * cand - n
        let score = Double(empty) + abs(Double(cand - idealCols)) * 2.5
        if score < bestScore {
          bestScore = score
          bestCols = cand
        }
      }
      let cols = p.columns > 0 ? min(n, p.columns) : bestCols
      let rows = max(1, (n + cols - 1) / cols)
      let gap = min(targetGap, innerW * 0.4 / Double(cols), innerH * 0.4 / Double(rows))
      let cellW = (innerW - gap * Double(max(0, cols - 1))) / Double(cols)
      let cellH = (innerH - gap * Double(max(0, rows - 1))) / Double(rows)
      var slots = (0..<n).map { i in
        CGPoint(
          x: startX + Double(i % cols) * (cellW + gap) + cellW * 0.5,
          y: startY + Double(i / cols) * (cellH + gap) + cellH * 0.5)
      }
      let slotIdx = Layout.slotOrder(slots, p, area, max(cellW, cellH))
      slots = slotIdx.map { slots[$0] }
      for (i, a) in photos.enumerated() {
        let e = p.edits[a.id] ?? Adjustment()
        let cw = cellW * e.scale
        let ch = cellH * e.scale
        let cx = slots[i].x + e.x * size.width
        let cy = slots[i].y + e.y * size.height
        cards.append(
          Card(
            asset: a, edit: e,
            box: CGRect(x: cx - cw * 0.5, y: cy - ch * 0.5, width: cw, height: ch),
            rotation: e.angle * .pi / 180, frame: .plain, pin: .none))
      }
      return
    }

    let isVertical = d.vertical
    let hasCan = d.can
    let hasLeader = f.leader
    let singleRoll = f.singleRoll
    let canAtStart = !f.canAtEnd
    let rebateBase: Double =
      switch d.film {
      case 1: 0.088  // fuji120
      case 3: 0.11  // hasselblad 6x6
      case 4: 0.14  // cinema35
      default: 0.19  // kodak35 ISO 1007
      }
    let rebateRatio = rebateBase * max(0.7, min(1.6, f.rebateScale ?? 1.0))
    let showSprockets = (d.film == 0 || d.film == 4) && d.perforated

    func computeCaps(stripIndex s: Int, total R: Int, stripLength: Double, stripThickness: Double)
      -> (lead: Double, tail: Double, startCap: Int, endCap: Int)
    {
      let canCap = hasCan
      let leadCap = hasLeader
      if !canCap && !leadCap { return (0, 0, 0, 0) }
      var startCap = 0
      var endCap = 0
      if singleRoll {
        if s == 0 {
          startCap = canAtStart ? (canCap ? 2 : 0) : (leadCap ? 1 : 0)
        }
        if s == R - 1 {
          endCap = canAtStart ? (leadCap ? 1 : 0) : (canCap ? 2 : 0)
        }
      } else {
        if canAtStart {
          startCap = canCap && leadCap ? 3 : canCap ? 2 : leadCap ? 1 : 0
        } else {
          startCap = leadCap ? 1 : 0
          endCap = canCap ? 2 : 0
        }
      }
      let canLen = stripThickness * 0.94
      let tongueLen = stripThickness * 0.76
      let lead: Double =
        switch startCap {
        case 1: tongueLen
        case 2: canLen
        case 3: canLen + tongueLen * 0.72
        default: 0
        }
      let tail: Double =
        switch endCap {
        case 1: tongueLen
        case 2: canLen
        default: 0
        }
      // Omit hardware if the strip is too short to display frames cleanly alongside caps
      if lead + tail > stripLength * 0.44 {
        return (0, 0, 0, 0)
      }
      return (lead, tail, startCap, endCap)
    }

    // Use one strip solver for both axes. Account for rebates, hardware and gutters
    // before choosing a row count, rather than stretching the photos afterwards.
    let length = isVertical ? innerH : innerW
    let depth = isVertical ? innerW : innerH
    let preserveOpening = p.aspect == 0 || d.film == 3
    let weights = photos.map { a -> Double in
      let ratio = d.film == 3 ? 1 : RowPacking.aspect(a, p.aspect)
      return isVertical ? 1 / ratio : ratio
    }
    let pad = length * 0.008
    let stripGap = min(0.06, max(0, p.gap)) * size.width
    let frameGap = (f.filmFrameGap ?? 0.0025) * size.width * 0.78
    let clear = hasCan && !singleRoll ? 0.52 : 0
    // Visible spindle and base outside the strip, excluding transparent sprite padding.
    let top = d.depth ? 0.305 : 0.25
    let bottom = d.depth ? 0.21 : 0.125
    let ideal = sqrt(weights.reduce(0, +) * depth / (length * (1 + rebateRatio * 2) * (1 + clear)))
    let count = min(n, max(1, p.columns > 0 ? p.columns : Int(ideal.rounded())))
    let options = p.columns > 0 ? count...count : max(1, count - 2)...min(n, count + 2)
    var best = Double.infinity
    var bands = [FilmStripBand]()
    for total in options {
      let rows = RowPacking.partition(weights, count: total)
      let gap = min(stripGap, depth * 0.28 / Double(max(1, total - 1)))
      let available = depth - Double(total - 1) * gap
      var thickness = Array(repeating: available / Double(total), count: total)
      var clearance = Array(repeating: 0.0, count: total + 1)
      let sums = rows.map { weights[$0].reduce(0, +) }
      let gaps = rows.map { min(frameGap, length * 0.20 / Double($0.count)) }
      var omitted = Set<Int>()
      func caps(_ i: Int) -> (lead: Double, tail: Double, startCap: Int, endCap: Int) {
        guard !omitted.contains(i) else { return (0, 0, 0, 0) }
        return computeCaps(stripIndex: i, total: total, stripLength: length, stripThickness: thickness[i])
      }
      // Caps and apertures are linear in thickness. Refit only if a cap no longer fits.
      for _ in 0...total {
        // Once a cap no longer fits, do not toggle it back during this candidate fit.
        for i in rows.indices where caps(i).lead + caps(i).tail == 0 {
          omitted.insert(i)
        }
        var raw = rows.indices.map { i in
          let c = caps(i)
          let capRatio = (c.lead + c.tail) / thickness[i]
          let usable = length - 2 * pad - gaps[i] * Double(rows[i].count - 1)
          return usable / (sums[i] / (1 + 2 * rebateRatio) + capRatio)
        }
        clearance = Array(repeating: 0, count: total + 1)
        for i in rows.indices {
          let cap = caps(i)
          guard cap.startCap >= 2 || cap.endCap >= 2 else { continue }
          clearance[i] += raw[i] * (isVertical ? bottom : top)
          clearance[i + 1] += raw[i] * (isVertical ? top : bottom)
        }
        // A gutter already provides clearance. Only fit the excess on each boundary.
        let base = raw.reduce(0, +) + clearance[0] + clearance[total]
        var k = available / base
        for _ in 0..<total {
          var used = base
          var room = available
          for i in 1..<total where clearance[i] * k > gap {
            used += clearance[i]
            room += gap
          }
          let next = room / used
          if next >= k { break }
          k = next
        }
        // Native strips may shrink to fit the page, but never stretch one axis.
        if preserveOpening { k = min(1, k) }
        for i in raw.indices { raw[i] *= k }
        for i in clearance.indices { clearance[i] *= k }
        thickness = raw
        if !rows.indices.contains(where: { i in
          !omitted.contains(i) && caps(i).lead + caps(i).tail == 0
        }) { break }
      }
      let usedDepth = thickness.reduce(0, +) + clearance[0] + clearance[total]
        + (1..<total).reduce(0.0) { $0 + max(gap, clearance[$1]) }
      var offset = clearance[0] + max(0, depth - usedDepth) / 2
      var score = Double(n) * pow(log(depth / usedDepth), 2)
      var candidate = [FilmStripBand]()
      var num = d.first
      func rect(_ x: Double, _ y: Double, _ w: Double, _ h: Double) -> CGRect {
        isVertical
          ? CGRect(x: startX + y, y: startY + x, width: h, height: w)
          : CGRect(x: startX + x, y: startY + y, width: w, height: h)
      }
      for (i, row) in rows.enumerated() {
        let h = thickness[i]
        let opening = h / (1 + 2 * rebateRatio)
        let c = caps(i)
        let ends = 2 * pad + c.lead + c.tail + gaps[i] * Double(row.count - 1)
        let fullAdvance = (length - ends) / sums[i]
        score += Double(row.count) * pow(log(fullAdvance / opening), 2)
        let advance = preserveOpening ? opening : fullAdvance
        let span = ends + sums[i] * advance
        let start = (length - span) / 2
        var x = start + pad + c.lead
        var slots = [FilmFrameSlot]()
        for index in row {
          let w = weights[index] * advance
          slots.append(
            FilmFrameSlot(rect: rect(x, offset + opening * rebateRatio, w, opening), num: num))
          x += w + gaps[i]
          num += 1
        }
        candidate.append(
          FilmStripBand(
            rect: rect(start, offset, span, h), vertical: isVertical, leadWidth: c.lead,
            tailWidth: c.tail,
            startCap: c.startCap, endCap: c.endCap, frames: slots,
            showSprockets: showSprockets))
        offset += h + max(gap, clearance[i + 1])
      }
      if score < best {
        best = score
        bands = candidate
      }
    }
    filmStrips.append(contentsOf: bands)
    for (a, slot) in zip(photos, bands.flatMap(\.frames)) {
      let e = p.edits[a.id] ?? Adjustment()
      let box = slot.rect.insetBy(
        dx: slot.rect.width * (1 - e.scale) / 2, dy: slot.rect.height * (1 - e.scale) / 2
      )
      .offsetBy(dx: e.x * size.width, dy: e.y * size.height)
      cards.append(
        Card(asset: a, edit: e, box: box, rotation: e.angle * .pi / 180, frame: .plain, pin: .none))
    }
  }

}

import Core
import CoreGraphics
import Foundation

package struct FilmFrameSlot: Sendable, Equatable {
  package var rect: CGRect
  package var num: Int
}

package struct FilmStripBand: Sendable, Equatable {
  package var rect: CGRect
  package var vertical: Bool
  package var leadWidth: Double
  package var tailWidth: Double
  /// 0 = none, 1 = leader, 2 = canister, 3 = both
  package var startCap: Int
  package var endCap: Int
  package var frames: [FilmFrameSlot]
  package var showSprockets: Bool
}

package struct ZineSpreadBox: Sendable, Equatable {
  package var rect: CGRect
  /// 0: coverIndex, 1: panoramaNote, 2: cascadeOverlay, 3: splitEditorial,
  /// 4: triptychHorizon, 5: filmHeader, 6: darkNocturne
  package var variant: Int
  package var pageStart: Int
  package var darkPage: Bool
  package var label: String
  package var sublabel: String
  package var palette: [Int]
  package var seed: UInt32
}

package struct ZineHeroBox: Sendable, Equatable {
  package var rect: CGRect
  package var isWatermark: Bool
  package var text: String
  package var subtext: String
  package var rightAligned: Bool
  package var classicMasthead: Bool = false
}

package struct ZineChapterBox: Sendable, Equatable {
  package var rect: CGRect
  package var label: String
  package var sublabel: String
  package var palette: [Int]
}

package struct CalendarCellBox: Sendable, Equatable {
  package var rect: CGRect
  package var month: Int
  package var label: String
  package var sublabel: String
  package var count: Int
  package var headerHeight: Double
}

extension Spread {
  // MARK: - 1:1 Demo Gallery Exhibition Wall (`layoutGallery`)

  mutating func layoutGalleryTemplate(
    _ photos: [Asset], _ p: Project, _ area: CGRect, ranks: [UUID: Int]?
  ) {
    let n = photos.count
    guard n > 0 else { return }
    let insetPx = min(size.width, size.height) * p.craft.inset
    let full = bounds.insetBy(dx: insetPx, dy: insetPx)
    let innerW = area.width
    let unit = min(full.width, full.height)
    let gap = unit * min(0.28, max(0, p.gap)) / sqrt(Double(n))

    // Reserve optional offline Atlas in header beside masthead
    let showMap = p.atlas.shown
    let mapSpan = min(full.height * max(0.18, min(0.36, p.atlas.size)), innerW * 0.42)
    let mapRatio = max(0.67, min(3.0, p.stock.ratio > 0.1 ? p.stock.ratio : 2.38))
    let headerH = showMap ? mapSpan : (p.finish.showTitle ? unit * 0.088 : 0)
    let headerY = full.minY + (area.minY - full.minY) * 0.65

    var headRect = CGRect(x: area.minX, y: headerY, width: innerW, height: headerH)
    if showMap {
      let angle = p.atlas.angle * .pi / 180
      let x = abs(cos(angle)), y = abs(sin(angle))
      let mh = min(headerH * 0.89 / (mapRatio * y + x), innerW * 0.56 / (mapRatio * x + y))
      let mw = mh * mapRatio
      let span = mw * x + mh * y
      let left = p.atlas.x < 0.5
      let centerX = left ? area.minX + span / 2 : area.maxX - span / 2
      headRect.size.width = innerW - span - innerW * 0.036
      if left { headRect.origin.x = area.maxX - headRect.width }
      mapBox = CGRect(x: centerX - mw / 2, y: headerY + (headerH - mh) / 2, width: mw, height: mh)
    }
    galleryHeader = p.finish.showTitle ? headRect : nil

    let wainscotReserve = p.finish.wainscot ? full.height * 0.13 : max(18.0, area.minY - full.minY)
    if p.finish.wainscot {
      let wh = wainscotReserve * 0.85
      galleryWainscot = CGRect(x: full.minX, y: full.maxY - wh, width: full.width, height: wh)
    }

    let workTop = headerY + headerH + max(12.0, gap * 0.45)
    let placardPad = p.finish.labels ? min(gap * 0.55, unit * 0.022) : 0.0
    let workH = max(1.0, full.maxY - workTop - wainscotReserve - placardPad)
    let workArea = CGRect(x: area.minX, y: workTop, width: innerW, height: workH)

    let geometry = GalleryGeometry(p)
    let aspects = photos.map { asset in
      geometry.outerRatio(RowPacking.aspect(asset, p.aspect))
    }

    let rowGap = gap + (p.finish.labels ? unit * 0.04 / sqrt(Double(n)) : 0)
    packJustifiedRows(photos, aspects, in: workArea, gap: rowGap, p: p, ranks: ranks)
  }

  // MARK: - 1:1 Demo Japanese Editorial Travel Zine & Art-Book Open Spreads (`layoutZine` + `layoutZineSpreadBook`)

  private static func samplePalette(_ items: [Asset], fallbackAccent: Int) -> [Int] {
    var out: [Int] = []
    let strideStep = max(1, items.count / 4)
    var i = 0
    while i < items.count && out.count < 4 {
      let a = items[i]
      // Convert asset hue & light into a calm editorial RGB swatch
      let h = a.hue - floor(a.hue)
      let s = min(0.56, max(0.18, 0.34 + 0.14 * sin(Double(i) * 1.7)))
      let l = min(0.76, max(0.24, a.light * 0.88 + 0.06))
      let c = (1.0 - abs(2.0 * l - 1.0)) * s
      let x = c * (1.0 - abs((h * 6.0).truncatingRemainder(dividingBy: 2.0) - 1.0))
      let m = l - c * 0.5
      let (r1, g1, b1): (Double, Double, Double) =
        switch Int(h * 6.0) % 6 {
        case 0: (c, x, 0)
        case 1: (x, c, 0)
        case 2: (0, c, x)
        case 3: (0, x, c)
        case 4: (x, 0, c)
        default: (c, 0, x)
        }
      let hex =
        (Int(((r1 + m) * 255).rounded()) << 16)
        | (Int(((g1 + m) * 255).rounded()) << 8)
        | Int(((b1 + m) * 255).rounded())
      if !out.contains(hex) { out.append(hex) }
      i += strideStep
    }
    let defaults = [fallbackAccent, 0x8ca4b8, 0xc6b39a, 0x435568]
    for d in defaults where out.count < 4 { out.append(d) }
    return out
  }

  private static func formatMonthChapter(_ a: Asset) -> String {
    guard a.month > 0, a.month <= 12 else { return "MOMENTS" }
    let en = ["JAN", "FEB", "MAR", "APR", "MAY", "JUN", "JUL", "AUG", "SEP", "OCT", "NOV", "DEC"][
      a.month - 1]
    if let date = a.date {
      let cal = Calendar(identifier: .gregorian)
      let yr = cal.component(.year, from: date)
      return "\(yr) · \(en)"
    }
    return String(format: "%02d · %@", a.month, en)
  }

  mutating func layoutBookTemplate(
    _ photos: [Asset], _ p: Project, _ area: CGRect, ranks: [UUID: Int]?
  ) {
    let n = photos.count
    guard n > 0 else { return }
    let d = p.decor
    let f = p.finish

    if d.spread == 4 {
      layoutBookSpreadGrid(photos, p, area, ranks: ranks)
      return
    }

    let isPoetic = d.spread == 6
    let isEditorialMix = d.spread == 5
    let insetPx = min(size.width, size.height) * p.craft.inset
    let px = size.width / 4000
    let marginBoost = isPoetic ? area.width * 0.015 : 0.0
    let innerArea = area.insetBy(dx: marginBoost, dy: marginBoost)
    let innerW = max(160.0, innerArea.width)
    let baseGap = min(
      max(0, p.gap) * size.width * (isPoetic ? 1.25 : 1),
      max(6 * px, sqrt(size.width * size.height / Double(n)) * 0.18))
    let accentHex =
      f.zineAccent
      ?? [0x6e7d71, 0x9e4b39, 0x7c6d5d, 0x6c92b5, 0xc46d45, 0xb5503a, 0x5b7466][
        min(6, max(0, d.edition))]

    var cursorY = innerArea.minY
    if f.showTitle {
      let mh = max(
        116 * px, (size.height - insetPx * 2) * (isPoetic || isEditorialMix ? 0.10 : 0.086))
      zineHeroes.append(
        ZineHeroBox(
          rect: CGRect(x: innerArea.minX, y: cursorY, width: innerW, height: mh),
          isWatermark: false,
          text: p.headline.isEmpty ? "岁末拾光" : p.headline,
          subtext: p.subtitle.isEmpty ? "ANNUAL ZINE" : p.subtitle,
          rightAligned: false,
          classicMasthead: !(isPoetic || isEditorialMix)))
      cursorY += mh + baseGap * 1.15
    }

    let availH = max(160.0, innerArea.maxY - cursorY)
    var groups: [(label: String, items: [Asset])] = []
    if f.chapterHeaders && n >= 12 {
      var orderKeys: [String] = []
      var map: [String: [Asset]] = [:]
      for a in photos {
        let ch = Self.formatMonthChapter(a)
        if map[ch] == nil { orderKeys.append(ch) }
        map[ch, default: []].append(a)
      }
      if orderKeys.count >= 2 && orderKeys.count <= 16 {
        groups = orderKeys.map { ($0, map[$0] ?? []) }
      }
    }
    if groups.isEmpty {
      groups = [("COLLECTION", photos)]
    }

    let unitLabel = f.chapter.trimmingCharacters(in: .whitespaces).isEmpty ? "FRAMES" : f.chapter
    let heroFreq = f.heroEvery > 0 ? max(0.3, min(1.8, 3.0 / Double(f.heroEvery))) : 0.0

    func layoutGroupRange(_ start: Int, _ end: Int, _ rect: CGRect) {
      if end - start > 1 {
        func weight(_ i: Int) -> Double { pow(Double(max(4, groups[i].items.count)), 0.85) }
        let sum = (start..<end).reduce(0.0) { $0 + weight($1) }
        var cut = start + 1
        var part = weight(start)
        while cut < end - 1 && abs(part + weight(cut) - sum * 0.5) < abs(part - sum * 0.5) {
          part += weight(cut)
          cut += 1
        }
        let horizontal = rect.width > rect.height
        let gutter = min(baseGap * (isPoetic ? 1.65 : 1.35), min(rect.width, rect.height) * 0.11)
        let span = (horizontal ? rect.width : rect.height) - gutter
        let first = span * max(0.19, min(0.81, part / max(1, sum)))
        if horizontal {
          layoutGroupRange(
            start, cut, CGRect(x: rect.minX, y: rect.minY, width: first, height: rect.height))
          layoutGroupRange(
            cut, end,
            CGRect(
              x: rect.minX + first + gutter, y: rect.minY, width: span - first, height: rect.height)
          )
        } else {
          layoutGroupRange(
            start, cut, CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: first))
          layoutGroupRange(
            cut, end,
            CGRect(
              x: rect.minX, y: rect.minY + first + gutter, width: rect.width, height: span - first))
        }
        return
      }

      let g = groups[start]
      let headerH =
        groups.count > 1 ? min(58 * px, min(rect.height * 0.165, rect.width * 0.10)) : 0.0
      if headerH > 0 {
        zineChapters.append(
          ZineChapterBox(
            rect: CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: headerH),
            label: g.label,
            sublabel: "\(String(format: "%02d", g.items.count)) \(unitLabel)",
            palette: f.colorDots ? Self.samplePalette(g.items, fallbackAccent: accentHex) : []))
      }
      let work = CGRect(
        x: rect.minX, y: rect.minY + headerH, width: rect.width,
        height: max(20, rect.height - headerH))
      let gGap = min(baseGap, sqrt(work.width * work.height / Double(max(1, g.items.count))) * 0.13)
      let aspects = g.items.map { RowPacking.aspect($0, p.aspect) }

      func pushBookCard(_ a: Asset, _ box: CGRect, insetFrame: Bool = false, zBoost: Int = 0) {
        var e = p.edits[a.id] ?? Adjustment()
        if zBoost != 0 && e.z == 0 { e.z = zBoost }
        let cw = box.width * e.scale
        let ch = box.height * e.scale
        let cx = box.midX + e.x * size.width
        let cy = box.midY + e.y * size.height
        cards.append(
          Card(
            asset: a, edit: e,
            box: CGRect(x: cx - cw * 0.5, y: cy - ch * 0.5, width: cw, height: ch),
            rotation: e.angle * .pi / 180, frame: .plain, pin: .none,
            tapeVariant: insetFrame ? 1 : 0))
      }

      if isEditorialMix && g.items.count >= 4 && work.height > 120 && work.width > 120 {
        let heroIdx = g.items.firstIndex { p.edits[$0.id]?.hero == true } ?? 0
        let heroPhoto = g.items[heroIdx]
        var others = g.items
        var otherAspects = aspects
        others.remove(at: heroIdx)
        otherAspects.remove(at: heroIdx)
        let insetPhoto = others[0]
        let insetAsp = max(0.65, otherAspects[0])
        let restPhotos = Array(others.dropFirst())
        let restAsp = Array(otherAspects.dropFirst())
        let heroAsp = max(0.68, min(1.65, aspects[heroIdx]))
        let heroOnLeft = start % 2 == 0

        if work.width / max(1, work.height) < 0.92 {
          let hw = work.width * 0.78
          let hh = min(work.height * 0.44, hw / heroAsp)
          let hx = heroOnLeft ? work.minX : work.maxX - hw
          pushBookCard(heroPhoto, CGRect(x: hx, y: work.minY, width: hw, height: hh))
          let iw = min(work.width * 0.36, hw * 0.48)
          let ih = min(hh * 0.68, iw / insetAsp)
          let ix = heroOnLeft ? work.maxX - iw : work.minX
          pushBookCard(
            insetPhoto, CGRect(x: ix, y: work.minY + hh - ih * 0.76, width: iw, height: ih),
            insetFrame: true, zBoost: 20)
          packJustifiedRows(
            restPhotos, restAsp,
            in: CGRect(
              x: work.minX, y: work.minY + hh + gGap * 1.15, width: work.width,
              height: max(20, work.height - hh - gGap * 1.15)), gap: gGap, p: p, ranks: ranks)
        } else {
          let hw = min((work.width - gGap) * 0.52, work.height * 0.86 * heroAsp)
          let hh = min(work.height * 0.88, hw / heroAsp)
          let rw = work.width - gGap - hw
          let hx = heroOnLeft ? work.minX : work.minX + rw + gGap
          let rx = heroOnLeft ? work.minX + hw + gGap : work.minX
          let hy = work.minY + (heroOnLeft ? 0 : work.height - hh)
          pushBookCard(heroPhoto, CGRect(x: hx, y: hy, width: hw, height: hh))
          let iw = min(hw * 0.44, rw * 0.66)
          let ih = min(work.height * 0.40, iw / insetAsp)
          let ix = heroOnLeft ? hx + hw - iw * 0.58 : hx - iw * 0.42
          let iy = heroOnLeft ? work.maxY - ih : work.minY
          pushBookCard(
            insetPhoto, CGRect(x: ix, y: iy, width: iw, height: ih), insetFrame: true, zBoost: 20)
          packJustifiedRows(
            restPhotos, restAsp, in: CGRect(x: rx, y: work.minY, width: rw, height: work.height),
            gap: gGap, p: p, ranks: ranks)
        }
      } else if isPoetic && g.items.count >= 3 && work.height > 120 && work.width > 120 {
        let padIn = min(work.width, work.height) * 0.036
        let pw = max(40, work.width - padIn * 2)
        let ph = max(40, work.height - padIn * 2)
        let px = work.minX + padIn
        let py = work.minY + padIn
        let heroIdx = g.items.firstIndex { p.edits[$0.id]?.hero == true } ?? 0
        let heroPhoto = g.items[heroIdx]
        var rest = g.items
        var restAsp = aspects
        rest.remove(at: heroIdx)
        restAsp.remove(at: heroIdx)
        let heroAsp = max(0.72, min(1.75, aspects[heroIdx]))
        let heroTop = start % 2 == 0
        let maxH = ph * 0.48
        let hw = min(pw * 0.78, maxH * heroAsp)
        let hh = min(maxH, hw / heroAsp)
        let hy = heroTop ? py : py + ph - hh
        let ry = heroTop ? py + hh + gGap * 1.25 : py
        let rh = max(20, ph - hh - gGap * 1.25)
        let hx = px + (start % 2 == 0 ? 0 : pw - hw)
        pushBookCard(heroPhoto, CGRect(x: hx, y: hy, width: hw, height: hh))
        packJustifiedRows(
          rest, restAsp, in: CGRect(x: px, y: ry, width: pw, height: rh), gap: gGap * 1.15, p: p, ranks: ranks)
      } else if d.spread == 3 {  // columns
        let cols = min(g.items.count, p.columns > 0 ? p.columns : 3)
        let cw = (work.width + gGap) / Double(cols) - gGap
        for c in 0..<cols {
          let colItems = g.items.enumerated().compactMap {
            $0.offset % cols == c ? $0.element : nil
          }
          let heights = colItems.map { 1.0 / RowPacking.aspect($0, p.aspect) }
          let gutter = min(gGap, work.height / Double(max(1, colItems.count)) * 0.19)
          let unitH =
            (work.height - gutter * Double(max(0, colItems.count - 1)))
            / max(0.1, heights.reduce(0, +))
          var cy = work.minY
          for (j, a) in colItems.enumerated() {
            let ch = unitH * heights[j]
            pushBookCard(
              a, CGRect(x: work.minX + (cw + gGap) * Double(c), y: cy, width: cw, height: ch))
            cy += ch + gutter
          }
        }
      } else if d.spread == 2 && g.items.count > 2 {  // panorama
        let heroIdx = g.items.firstIndex { p.edits[$0.id]?.hero == true } ?? 0
        let hh = work.height * min(0.68, 0.25 + heroFreq * 0.23)
        var rest = g.items
        var restAsp = aspects
        let heroPhoto = rest.remove(at: heroIdx)
        restAsp.remove(at: heroIdx)
        pushBookCard(heroPhoto, CGRect(x: work.minX, y: work.minY, width: work.width, height: hh))
        packJustifiedRows(
          rest, restAsp,
          in: CGRect(
            x: work.minX, y: work.minY + hh + gGap, width: work.width,
            height: max(20, work.height - hh - gGap)), gap: gGap, p: p, ranks: ranks)
      } else if d.spread != 1 && g.items.count >= 5 && heroFreq > 0.25 && work.height > 120
        && work.width / work.height > 0.54 && work.width / work.height < 3.2
      {
        // classic hero sidebar
        let heroIdx = g.items.firstIndex { p.edits[$0.id]?.hero == true } ?? 0
        let heroPhoto = g.items[heroIdx]
        var rest = g.items
        var restAsp = aspects
        rest.remove(at: heroIdx)
        restAsp.remove(at: heroIdx)
        let heroOnLeft = d.edition == 1 || (d.edition != 2 && start % 2 == 0)
        let span = d.edition == 1 ? 0.48 : d.edition == 2 ? 0.28 : 0.37
        let heroRatio = min(
          span * (0.8 + 0.2 * heroFreq), work.height * min(2.0, aspects[heroIdx] * 1.3) / work.width
        )
        let hw = (work.width - gGap) * heroRatio
        let rw = work.width - gGap - hw
        let hx = heroOnLeft ? work.minX : work.minX + rw + gGap
        let rx = heroOnLeft ? work.minX + hw + gGap : work.minX
        pushBookCard(heroPhoto, CGRect(x: hx, y: work.minY, width: hw, height: work.height))
        packJustifiedRows(
          rest, restAsp, in: CGRect(x: rx, y: work.minY, width: rw, height: work.height), gap: gGap,
          p: p, ranks: ranks)
      } else {
        // index / fallback justified rows
        packJustifiedRows(g.items, aspects, in: work, gap: gGap, p: p, ranks: ranks)
      }
    }

    layoutGroupRange(
      0, groups.count, CGRect(x: innerArea.minX, y: cursorY, width: innerW, height: availH))
  }

  /// 1:1 port of Demo's `layoutZineSpreadBook` (`decor.spread == 4` — 跨页画册):
  /// Renders an exhibition showcase of open 2-page art-book spreads with giant atmospheric watermarks,
  /// integrated hero title block, vertical CJK captions, and sampled color dots!
  private mutating func layoutBookSpreadGrid(
    _ photos: [Asset], _ p: Project, _ area: CGRect, ranks: [UUID: Int]?
  ) {
    let n = photos.count
    let d = p.decor
    let f = p.finish
    let innerW = max(200.0, area.width)
    let innerH = max(200.0, area.height)
    let ratio = innerW / max(1.0, innerH)
    let px = size.width / 4000
    let accentHex =
      f.zineAccent
      ?? [0x6e7d71, 0x9e4b39, 0x7c6d5d, 0x6c92b5, 0xc46d45, 0xb5503a, 0x5b7466][
        min(6, max(0, d.edition))]

    let autoCols = n <= 4 ? min(n, 2) : n <= 14 ? 3 : ratio > 1.55 ? 4 : ratio < 0.72 ? 3 : 4
    let cols: Int
    if let req = f.zineSpreadCols, req >= 2 && req <= 5 {
      cols = min(req, max(2, n))
    } else {
      cols = autoCols
    }

    let spreadCount: Int
    if n <= 4 {
      spreadCount = n
    } else if n <= 12 {
      spreadCount = min(n, max(4, Int(ceil(Double(n) / 2.2))))
    } else if n <= 48 {
      spreadCount = min(n, max(7, Int(ceil(Double(n) / 4.2))))
    } else {
      spreadCount = min(n, cols == 4 ? 14 : cols == 3 ? 13 : 10)
    }

    let useIntegratedHero = f.showTitle && spreadCount >= 3 && cols >= 3
    let heroSpan = useIntegratedHero ? (cols >= 4 ? 2 : 1) : 0
    let heroOnLeft = d.edition == 4 || d.edition == 1 || d.edition == 5

    var gridTop = area.minY
    var gridH = innerH
    let baseGap = max(0, p.gap) * size.width
    if f.showTitle && !useIntegratedHero {
      let mh = max(110 * px, innerH * 0.13)
      zineHeroes.append(
        ZineHeroBox(
          rect: CGRect(x: area.minX, y: area.minY, width: innerW, height: mh),
          isWatermark: false,
          text: p.headline.isEmpty ? "岁末拾光" : p.headline,
          subtext: p.subtitle.isEmpty ? "ANNUAL ZINE" : p.subtitle,
          rightAligned: false))
      gridTop += mh + baseGap
      gridH = max(160.0, innerH - mh - baseGap)
    }

    // Giant translucent background display watermarks (e.g. 世界尽头 / 冷酷仙境 for snowbound)
    let defaultTopWm = ["", "", "", "世界尽头", "TRAVEL ARCHIVE", PrintDefaults.journal, PrintDefaults.celadon][
      min(6, max(0, d.edition))]
    let defaultBotWm = ["", "", "", "冷酷仙境", "NOIR EDITION", "DAILY JOURNAL", "STILLNESS"][
      min(6, max(0, d.edition))]
    let wmTop = (f.watermark.isEmpty ? defaultTopWm : f.watermark).trimmingCharacters(
      in: .whitespaces)
    let wmBot =
      ((f.zineBottomWatermark ?? "").isEmpty ? defaultBotWm : (f.zineBottomWatermark ?? ""))
      .trimmingCharacters(in: .whitespaces)

    if !wmTop.isEmpty {
      let wh = min(gridH * 0.14, size.width * 0.085)
      zineHeroes.append(
        ZineHeroBox(
          rect: CGRect(
            x: area.minX * 0.35, y: gridTop - min(area.minY * 0.45, gridH * 0.03),
            width: innerW * 0.56, height: wh),
          isWatermark: true, text: wmTop, subtext: "", rightAligned: false))
    }
    if !wmBot.isEmpty {
      let wh = min(gridH * 0.14, size.width * 0.085)
      zineHeroes.append(
        ZineHeroBox(
          rect: CGRect(
            x: size.width - area.minX * 0.35 - innerW * 0.58,
            y: size.height - area.minY * 1.15 - min(gridH * 0.11, size.width * 0.075),
            width: innerW * 0.58, height: wh),
          isWatermark: true, text: wmBot, subtext: "", rightAligned: true))
    }

    let totalCells = spreadCount + heroSpan
    let rows = max(1, (totalCells + cols - 1) / cols)
    let cellGapX = max(18 * px, min(baseGap * 1.65, innerW * 0.042))
    let cellGapY = max(20 * px, min(baseGap * 1.85, min(cellGapX * 1.35, gridH * 0.042)))
    let cellW = (innerW - cellGapX * Double(max(0, cols - 1))) / Double(cols)
    let rawCellH = (gridH - cellGapY * Double(max(0, rows - 1))) / Double(rows)
    let spreadAspect = max(1.16, min(1.46, cellW / max(1.0, rawCellH * 0.94)))
    let spreadH = min(rawCellH, cellW / spreadAspect)
    let spreadW = min(cellW, spreadH * spreadAspect)
    let totalBlockH = Double(rows) * spreadH + Double(max(0, rows - 1)) * cellGapY
    let blockStartY = gridTop + max(0.0, (gridH - totalBlockH) * 0.5)

    var spreadCells: [CGRect] = []
    if useIntegratedHero {
      let hColStart = heroOnLeft ? 0 : cols - heroSpan
      let hx = area.minX + Double(hColStart) * (cellW + cellGapX)
      let hw = Double(heroSpan) * cellW + Double(max(0, heroSpan - 1)) * cellGapX
      zineHeroes.append(
        ZineHeroBox(
          rect: CGRect(x: hx, y: blockStartY, width: hw, height: spreadH),
          isWatermark: false,
          text: p.headline.isEmpty ? "岁末拾光" : p.headline,
          subtext: p.subtitle.isEmpty ? "ANNUAL ZINE" : p.subtitle,
          rightAligned: false))
      for r in 0..<rows {
        for c in 0..<cols {
          if r == 0 && c >= hColStart && c < hColStart + heroSpan { continue }
          if spreadCells.count >= spreadCount { break }
          spreadCells.append(
            CGRect(
              x: area.minX + Double(c) * (cellW + cellGapX) + (cellW - spreadW) * 0.5,
              y: blockStartY + Double(r) * (spreadH + cellGapY),
              width: spreadW, height: spreadH))
        }
      }
    } else {
      for i in 0..<spreadCount {
        let r = i / cols
        let c = i % cols
        spreadCells.append(
          CGRect(
            x: area.minX + Double(c) * (cellW + cellGapX) + (cellW - spreadW) * 0.5,
            y: blockStartY + Double(r) * (spreadH + cellGapY),
            width: spreadW, height: spreadH))
      }
    }

    var chunks: [[Asset]] = []
    var cursor = 0
    for i in 0..<spreadCount {
      let take = max(1, Int((Double(n - cursor) / Double(spreadCount - i)).rounded()))
      let end = min(n, cursor + take)
      chunks.append(Array(photos[cursor..<end]))
      cursor = end
    }

    func pushSpreadPhoto(_ a: Asset, _ box: CGRect, insetFrame: Bool = false, zBoost: Int = 0) {
      var e = p.edits[a.id] ?? Adjustment()
      if zBoost != 0 && e.z == 0 { e.z = zBoost }
      let cw = max(4, box.width) * e.scale
      let ch = max(4, box.height) * e.scale
      let cx = box.midX + e.x * size.width
      let cy = box.midY + e.y * size.height
      cards.append(
        Card(
          asset: a, edit: e,
          box: CGRect(x: cx - cw * 0.5, y: cy - ch * 0.5, width: cw, height: ch),
          rotation: e.angle * .pi / 180, frame: .plain, pin: .none,
          tapeVariant: insetFrame ? 1 : 0))
    }

    let unitLabel = f.chapter.trimmingCharacters(in: .whitespaces).isEmpty ? "FRAMES" : f.chapter
    for si in 0..<spreadCount {
      guard si < spreadCells.count, !chunks[si].isEmpty else { continue }
      let cell = spreadCells[si]
      let chunk = chunks[si]
      let sx = cell.minX
      let sy = cell.minY
      let sw = cell.width
      let sh = cell.height
      let midX = sx + sw * 0.5
      let s = min(sw, sh)
      let pm = s * 0.056
      let innerGap = max(3.0, s * 0.020)

      let variant = si == 0 ? 0 : 1 + ((si - 1) % 6)
      let darkPage = variant == 6 || (d.edition == 4 && si % 3 == 2)
      let palette = Self.samplePalette(chunk, fallbackAccent: accentHex)
      let chLabel = Self.formatMonthChapter(chunk[0])
      let spreadLabel = chLabel == "MOMENTS" ? String(format: "CHAPTER %02d", si + 1) : chLabel
      let spreadSub = String(format: "%02d %@", chunk.count, unitLabel)

      zineSpreads.append(
        ZineSpreadBox(
          rect: cell,
          variant: variant,
          pageStart: si * 2 + 1,
          darkPage: darkPage,
          label: spreadLabel,
          sublabel: spreadSub,
          palette: palette,
          seed: UInt32(truncatingIfNeeded: p.seed &+ UInt64(si * 97))))

      let heroIdx = chunk.firstIndex { p.edits[$0.id]?.hero == true } ?? 0
      let hero = chunk[heroIdx]
      var rest = chunk
      rest.remove(at: heroIdx)
      let restAsp = rest.map { RowPacking.aspect($0, p.aspect) }

      switch variant {
      case 0:  // coverIndex
        if rest.isEmpty {
          pushSpreadPhoto(
            hero,
            CGRect(
              x: midX + pm * 0.6, y: sy + sh * 0.34, width: sw * 0.5 - pm * 1.4, height: sh * 0.48))
        } else {
          pushSpreadPhoto(hero, CGRect(x: sx, y: sy, width: sw * 0.5, height: sh * 0.84))
          packJustifiedRows(
            rest, restAsp,
            in: CGRect(
              x: midX + pm * 0.65, y: sy + sh * 0.42, width: max(12, sw * 0.5 - pm * 1.5),
              height: max(12, sh * 0.48)), gap: innerGap, p: p, ranks: ranks)
        }
      case 1:  // panoramaNote
        let panW = sw * 0.72
        if rest.isEmpty {
          pushSpreadPhoto(hero, CGRect(x: sx, y: sy, width: panW, height: sh))
        } else {
          let heroH = rest.count <= 3 ? sh * 0.62 : sh * 0.48
          pushSpreadPhoto(hero, CGRect(x: sx, y: sy, width: panW, height: heroH))
          packJustifiedRows(
            rest, restAsp,
            in: CGRect(
              x: sx + pm * 0.45, y: sy + heroH + innerGap, width: max(12, panW - pm * 0.9),
              height: max(12, sh - heroH - innerGap - pm * 0.55)), gap: innerGap, p: p, ranks: ranks)
        }
      case 2:  // cascadeOverlay
        if rest.isEmpty {
          pushSpreadPhoto(hero, CGRect(x: sx, y: sy, width: sw, height: sh * 0.76))
        } else if rest.count <= 3 {
          pushSpreadPhoto(hero, CGRect(x: sx, y: sy, width: sw, height: sh * 0.56))
          let cnt = rest.count
          for k in 0..<cnt {
            let iw = sw * (cnt == 1 ? 0.46 : cnt == 2 ? 0.34 : 0.27)
            let ih = sh * (cnt == 1 ? 0.46 : 0.42)
            let t = cnt == 1 ? 0.55 : Double(k) / Double(cnt - 1)
            let ix = sx + pm * 1.1 + t * (sw - pm * 2.2 - iw)
            let iy = sy + sh * (0.28 + t * 0.22)
            pushSpreadPhoto(
              rest[k], CGRect(x: ix, y: iy, width: iw, height: min(ih, sy + sh - pm * 0.8 - iy)),
              insetFrame: true, zBoost: 10 + k)
          }
        } else {
          let heroH = sh * 0.42
          pushSpreadPhoto(hero, CGRect(x: sx, y: sy, width: sw, height: heroH))
          let feat = rest[0]
          pushSpreadPhoto(
            feat,
            CGRect(x: sx + sw * 0.64, y: sy + heroH * 0.48, width: sw * 0.28, height: sh * 0.30),
            insetFrame: true, zBoost: 15)
          packJustifiedRows(
            Array(rest.dropFirst()), Array(restAsp.dropFirst()),
            in: CGRect(
              x: sx + pm * 0.6, y: sy + heroH + innerGap * 1.2, width: max(12, sw - pm * 1.2),
              height: max(12, sh - heroH - innerGap * 1.2 - pm * 1.5)), gap: innerGap, p: p, ranks: ranks)
        }
      case 3:  // splitEditorial
        pushSpreadPhoto(hero, CGRect(x: midX, y: sy, width: sw * 0.5, height: sh))
        if !rest.isEmpty {
          packJustifiedRows(
            rest, restAsp,
            in: CGRect(
              x: sx + pm * 1.1, y: sy + sh * 0.50, width: max(12, sw * 0.5 - pm * 2.0),
              height: max(12, sh * 0.42)), gap: innerGap, p: p, ranks: ranks)
        }
      case 4:  // triptychHorizon
        if rest.isEmpty {
          pushSpreadPhoto(
            hero, CGRect(x: sx + pm, y: sy + pm, width: sw - pm * 2, height: sh - pm * 2.4),
            insetFrame: true)
        } else {
          let topH = rest.count <= 3 ? sh * 0.34 : sh * 0.44
          let topY = sy + pm * 0.9
          let topW = sw - pm * 1.8
          if rest.count <= 3 {
            let fg = max(4.0, pm * 0.6)
            let fw = (topW - fg * Double(max(0, rest.count - 1))) / Double(rest.count)
            for k in 0..<rest.count {
              pushSpreadPhoto(
                rest[k],
                CGRect(x: sx + pm * 0.9 + Double(k) * (fw + fg), y: topY, width: fw, height: topH),
                insetFrame: true, zBoost: 4 + k)
            }
          } else {
            packJustifiedRows(
              rest, restAsp, in: CGRect(x: sx + pm * 0.9, y: topY, width: topW, height: topH),
              gap: innerGap, p: p, ranks: ranks)
          }
          let baseY = topY + topH + pm * 0.65
          pushSpreadPhoto(
            hero, CGRect(x: sx, y: baseY, width: sw, height: max(12, sy + sh - baseY)))
        }
      case 5:  // filmHeader
        let stripH = sh * 0.235
        let filmPadY = stripH * 0.21
        let filmFrameH = max(6.0, stripH - filmPadY * 2)
        if rest.isEmpty {
          pushSpreadPhoto(hero, CGRect(x: sx, y: sy + stripH, width: sw, height: sh - stripH))
        } else {
          let stripCnt = min(rest.count, 4)
          let fg = max(2.5, sw * 0.012)
          let fw = (sw - fg * Double(stripCnt + 1)) / Double(stripCnt)
          for k in 0..<stripCnt {
            pushSpreadPhoto(
              rest[k],
              CGRect(
                x: sx + fg + Double(k) * (fw + fg), y: sy + filmPadY, width: fw, height: filmFrameH),
              zBoost: 3 + k)
          }
          let tail = Array(rest.dropFirst(stripCnt))
          if tail.isEmpty {
            pushSpreadPhoto(hero, CGRect(x: sx, y: sy + stripH, width: sw, height: sh - stripH))
          } else {
            let heroW = sw * 0.54
            pushSpreadPhoto(hero, CGRect(x: sx, y: sy + stripH, width: heroW, height: sh - stripH))
            packJustifiedRows(
              tail, Array(restAsp.dropFirst(stripCnt)),
              in: CGRect(
                x: sx + heroW + innerGap, y: sy + stripH + innerGap,
                width: max(12, sw - heroW - innerGap - pm * 0.6),
                height: max(12, sh - stripH - innerGap * 2)), gap: innerGap, p: p, ranks: ranks)
          }
        }
      default:  // 6: darkNocturne
        let rw = sw * 0.42
        let rh = sh * 0.78
        pushSpreadPhoto(
          hero, CGRect(x: sx + sw - pm * 1.1 - rw, y: sy + (sh - rh) * 0.5, width: rw, height: rh),
          insetFrame: true, zBoost: 6)
        if !rest.isEmpty {
          packJustifiedRows(
            rest, restAsp,
            in: CGRect(
              x: sx + pm * 1.05, y: sy + pm * 1.1, width: max(12, sw * 0.43 - pm * 1.1),
              height: max(12, sh - pm * 2.6)), gap: innerGap, p: p, ranks: ranks)
        }
      }
    }
  }

  // MARK: - 1:1 Demo Japanese 12-Month Chronicle Calendar (`layoutCalendar`)

  mutating func layoutCalendarTemplate(
    _ photos: [Asset], _ p: Project, _ area: CGRect, ranks: [UUID: Int]?
  ) {
    let d = p.decor
    let f = p.finish
    let innerW = max(180.0, area.width)
    let px = size.width / 4000
    let cellGap = max(8 * px, min(size.width * p.gap, area.width * 0.04, area.height * 0.04))
    let photoGap = 8 * px
    var cursorY = area.minY

    if f.showTitle {
      let headerH = max(
        108 * px, (size.height - 2 * min(size.width, size.height) * p.craft.inset) * 0.082)
      galleryHeader = CGRect(x: area.minX, y: cursorY, width: innerW, height: headerH)
      cursorY += headerH + max(18 * px, cellGap * 0.9)
    }

    let availH = max(180.0, area.maxY - cursorY)
    let grouped = Dictionary(grouping: photos, by: { $0.month })
    let months =
      (1...12).filter { d.empty || !(grouped[$0]?.isEmpty ?? true) }
      + ((grouped[0]?.isEmpty ?? true) ? [] : [0])
    let totalCells = months.count
    guard totalCells > 0 else { return }

    let wideRatio = innerW / max(1.0, availH)
    let cols: Int
    let rows: Int
    if totalCells == 12 {
      if wideRatio >= 1.95 {
        cols = 6
        rows = 2
      } else if wideRatio <= 0.85 {
        cols = 3
        rows = 4
      } else {
        cols = 4
        rows = 3
      }
    } else {
      cols = max(1, min(totalCells, Int(sqrt(Double(totalCells) * wideRatio).rounded())))
      rows = max(1, (totalCells + cols - 1) / cols)
    }

    let cellW = (innerW - cellGap * Double(max(0, cols - 1))) / Double(cols)
    let cellH = (availH - cellGap * Double(max(0, rows - 1))) / Double(rows)
    let headH = min(cellH * 0.35, max(46 * px, cellH * 0.115), 86 * px)
    let cellPad = min(
      min(cellW, cellH) * 0.14, max(8 * px, min(20 * px, min(cellW, cellH) * 0.042)))

    let enNames = [
      "JAN", "FEB", "MAR", "APR", "MAY", "JUN", "JUL", "AUG", "SEP", "OCT", "NOV", "DEC",
    ]
    let cnNames = ["一月", "二月", "三月", "四月", "五月", "六月", "七月", "八月", "九月", "十月", "十一月", "十二月"]
    let traditionalNames = ["孟春", "仲春", "季春", "孟夏", "仲夏", "季夏", "孟秋", "仲秋", "季秋", "孟冬", "仲冬", "季冬"]

    for (slotIdx, m) in months.enumerated() {
      let items = grouped[m] ?? []
      let r = slotIdx / cols
      let c = slotIdx % cols
      let cx = area.minX + Double(c) * (cellW + cellGap)
      let cy = cursorY + Double(r) * (cellH + cellGap)
      let cellRect = CGRect(x: cx, y: cy, width: cellW, height: cellH)

      let label = m == 0 ? "··" : String(format: "%02d", m)
      let sublabel: String
      if m == 0 {
        sublabel = "UNDATED · 未标日期"
      } else {
        sublabel = "\(enNames[m - 1]) · \(d.japanese ? traditionalNames[m - 1] : cnNames[m - 1])"
      }

      calendarCells.append(
        CalendarCellBox(
          rect: cellRect,
          month: m,
          label: label,
          sublabel: sublabel,
          count: items.count,
          headerHeight: headH))

      if !items.isEmpty {
        let aspects = items.map { RowPacking.aspect($0, p.aspect) }
        let photoBox = CGRect(
          x: cx + cellPad,
          y: cy + headH + cellPad * 0.45,
          width: max(1.0, cellW - cellPad * 2),
          height: max(1.0, cellH - headH - cellPad * 1.45))
        var subProject = p
        subProject.columns = 0
        packJustifiedRows(items, aspects, in: photoBox, gap: photoGap, p: subProject, ranks: ranks)
      }
    }
  }
}

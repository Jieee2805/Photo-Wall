import AppKit
import Composition
import Core

/// The ghost offset is in view points. No drag state enters the document.
struct SlotDrag {
  let source: Card
  let revision: Int
  var offset: CGSize?
}

struct SelectionBox {
  enum Target {
    case photo(Card)
    case sticker(Sticker)
    case map(Atlas)
  }
  let allowsHandles: Bool
  let target: Target, center: CGPoint, size: CGSize, angle: Double
  @MainActor init?(_ s: Session, _ spread: Spread) {
    let p = s.presentedProject
    if let item = p.stickers.first(where: { $0.id == s.sticker }) {
      allowsHandles = true
      target = .sticker(item)
      angle = item.angle * .pi / 180
      center = CGPoint(x: item.x * spread.size.width, y: item.y * spread.size.height)
      size = CGSize(
        width: item.width * spread.size.width, height: item.relativeHeight * spread.size.width)
    } else if s.selection.count == 1,
      let card = spread.cards.first(where: { s.selection.contains($0.id) }), !card.edit.locked
    {
      allowsHandles = p.style == .wall
      target = .photo(card)
      center = card.center
      size = card.box.size
      angle = card.rotation
    } else if s.tab == 4, let box = spread.mapRect(p) {
      allowsHandles = true
      target = .map(p.atlas)
      center = CGPoint(x: box.midX, y: box.midY)
      size = box.size
      angle = p.atlas.angle * .pi / 180
    } else {
      return nil
    }
  }
  func points(_ unit: Double) -> [CGPoint] {
    let w = size.width / 2
    let h = size.height / 2
    return [(-w, -h), (w, -h), (w, h), (-w, h), (0, -h - 24 * unit)].map { x, y in
      CGPoint(
        x: center.x + x * cos(angle) - y * sin(angle), y: center.y + y * cos(angle) + x * sin(angle)
      )
    }
  }
}
struct HandleDrag {
  let box: SelectionBox, start: CGPoint, rotate: Bool
  init?(_ box: SelectionBox, _ point: CGPoint, _ unit: Double) {
    guard box.allowsHandles,
      let i = box.points(unit).firstIndex(where: {
        hypot($0.x - point.x, $0.y - point.y) < 9 * unit
      })
    else { return nil }
    self.box = box
    start = point
    rotate = i == 4
  }
  @MainActor func move(_ point: CGPoint, _ s: Session, _ snap: Bool) {
    let a = box.center
    let scale = hypot(point.x - a.x, point.y - a.y) / max(0.01, hypot(start.x - a.x, start.y - a.y))
    let da =
      (atan2(point.y - a.y, point.x - a.x) - atan2(start.y - a.y, start.x - a.x)) * 180 / Double.pi
    func turned(_ angle: Double) -> Double {
      let raw = (angle + da).remainder(dividingBy: 360)
      return snap ? (raw / 15).rounded() * 15 : raw
    }
    switch box.target {
    case .photo(let c):
      s.adjust([c.id]) { e in
        if rotate {
          e.angle = turned(c.edit.angle)
        } else {
          e.scale = max(0.1, min(4, c.edit.scale * scale))
        }
      }
    case .sticker(let item):
      s.change { p in
        guard let i = p.stickers.firstIndex(where: { $0.id == item.id }) else { return }
        if rotate {
          p.stickers[i].angle = turned(item.angle)
        } else {
          let k = max(
            0.001 / min(item.width, item.relativeHeight),
            min(4 / max(item.width, item.relativeHeight), scale))
          p.stickers[i].width = item.width * k
          if item.design != nil { p.stickers[i].lettering.height = item.relativeHeight * k }
        }
      }
    case .map(let map):
      s.change { p in
        if rotate {
          p.atlas.angle = turned(map.angle)
        } else {
          p.atlas.size = min(0.85, max(0.1, map.size * scale))
        }
      }
    }
  }
}
extension Board {
  var adjustingCuts: Bool {
    !session.clean && session.tab == 5 && session.guides
      && session.presentedProject.slices.count > 1
  }

  func updateGuides(_ spread: Spread) {
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    defer { CATransaction.commit() }
    let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    let scale = window?.backingScaleFactor ?? 2
    guide.frame = bounds
    guide.contentsScale = scale
    guide.lineWidth = adjustingCuts ? 2.5 : 1
    guide.fillColor = NSColor.clear.cgColor
    handleFill.frame = bounds
    handleFill.contentsScale = scale
    handleFill.lineWidth = 1.6
    handleFill.fillColor = NSColor(srgbRed: 0.99, green: 0.985, blue: 0.968, alpha: 1).cgColor

    let isSticker = session.sticker != nil
    let accentColor =
      isSticker
      ? NSColor(
        srgbRed: dark ? 0.94 : 0.76, green: dark ? 0.54 : 0.33, blue: dark ? 0.39 : 0.20, alpha: 1)
      : NSColor(
        srgbRed: dark ? 0.659 : 0.259, green: dark ? 0.788 : 0.408, blue: dark ? 0.753 : 0.384,
        alpha: 1)
    guide.strokeColor = accentColor.cgColor
    guide.lineDashPattern = isSticker ? [5, 3] : nil
    handleFill.strokeColor = accentColor.cgColor

    guard !session.clean else {
      guide.path = nil
      handleFill.path = nil
      return
    }
    let path = CGMutablePath()
    let dots = CGMutablePath()
    let view = rect
    let unit = view.width / bounds.width
    func project(_ p: CGPoint) -> CGPoint {
      CGPoint(x: (p.x - view.minX) / unit, y: (p.y - view.minY) / unit)
    }
    if adjustingCuts {
      guide.strokeColor = NSColor(srgbRed: 0.17, green: 0.41, blue: 0.38, alpha: 1).cgColor
      guide.lineDashPattern = nil
      handleFill.fillColor = NSColor.clear.cgColor
      handleFill.strokeColor = NSColor.white.withAlphaComponent(0.87).cgColor
      handleFill.lineWidth = 4.5
      let cuts = session.presentedProject.slices
      for u in cuts.cols {
        let x = u * spread.size.width
        path.move(to: project(CGPoint(x: x, y: 0)))
        path.addLine(to: project(CGPoint(x: x, y: spread.size.height)))
      }
      for v in cuts.rows {
        let y = v * spread.size.height
        path.move(to: project(CGPoint(x: 0, y: y)))
        path.addLine(to: project(CGPoint(x: spread.size.width, y: y)))
      }
    } else if session.editMode, let drag = slotDrag, let delta = drag.offset {
      // Draw only lightweight, viewport-local outlines during a swap.
      func outline(_ card: Card, offset: CGSize, into path: CGMutablePath) {
        let center = project(card.center)
        let w = card.box.width / unit, h = card.box.height / unit
        let transform = CGAffineTransform(translationX: center.x + offset.width,
          y: center.y + offset.height).rotated(by: card.rotation)
        path.addRect(CGRect(x: -w / 2, y: -h / 2, width: w, height: h), transform: transform)
      }
      handleFill.fillColor = accentColor.withAlphaComponent(0.14).cgColor
      outline(drag.source, offset: delta, into: dots)
      if let swapTarget, let target = spread.cards.last(where: { $0.id == swapTarget }) {
        guide.lineWidth = 2.5
        guide.lineDashPattern = [7, 4]
        guide.fillColor = accentColor.withAlphaComponent(0.2).cgColor
        outline(target, offset: .zero, into: path)
      }
    } else if session.editMode, let box = SelectionBox(session, spread) {
      let nodes = box.points(unit).map(project)
      path.addLines(between: Array(nodes.prefix(4)))
      path.closeSubpath()
      if box.allowsHandles {
        path.move(to: CGPoint(x: (nodes[0].x + nodes[1].x) / 2, y: (nodes[0].y + nodes[1].y) / 2))
        path.addLine(to: nodes[4])
        for (i, p) in nodes.enumerated() {
          let r: CGFloat = i == 4 ? 5 : 4.5
          dots.addEllipse(in: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2))
        }
      }
    }
    if slotDrag == nil, let swapTarget, let target = spread.cards.first(where: { $0.id == swapTarget }) {
      let c = project(target.center)
      path.addEllipse(in: CGRect(x: c.x - 14, y: c.y - 14, width: 28, height: 28))
    }
    guide.path = path
    handleFill.path = adjustingCuts ? path : dots
  }
}

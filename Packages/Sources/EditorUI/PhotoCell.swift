import AppKit
import Core
import Media
import SwiftUI

/// Fixed geometry avoids rebuilding text and constraints when the pointer
/// crosses rows. All actions resolve the current asset, including after reuse.
final class PhotoCell: NSTableCellView {
  static let reuseID = NSUserInterfaceItemIdentifier("LibraryPhoto")
  private weak var session: Session?
  private(set) var assetID: UUID?
  private let preview = NSView()
  private let name = NSTextField(labelWithString: "")
  private let hdr = NSTextField(labelWithString: "HDR")
  private let live = NSTextField(labelWithString: "实况")
  private let inspect = NSButton()
  private let hero = NSButton()
  private let visibility = NSButton()
  private var task: Task<Void, Never>?
  private var request: ThumbnailRequest?
  private var isHero = false
  private var suppressed = false
  private var hovered = false {
    didSet {
      guard hovered != oldValue else { return }
      inspect.isHidden = !hovered
      needsDisplay = true
    }
  }

  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    identifier = Self.reuseID
    preview.wantsLayer = true
    preview.layer?.contentsGravity = .resizeAspectFill
    preview.layer?.cornerRadius = 6
    preview.layer?.masksToBounds = true
    name.font = .systemFont(ofSize: 12, weight: .medium)
    name.lineBreakMode = .byTruncatingMiddle
    for label in [hdr, live] {
      label.font = .systemFont(ofSize: 8.5, weight: .semibold)
      label.alignment = .center
      label.wantsLayer = true
      label.layer?.cornerRadius = 6
    }
    for view in [preview, name, hdr, live] { addSubview(view) }
    for (button, title, action) in [
      (inspect, "查看原图", #selector(show)), (hero, "切换主角", #selector(toggleHero)),
      (visibility, "隐藏或恢复", #selector(toggleHidden)),
    ] {
      button.isBordered = false
      button.imagePosition = .imageOnly
      button.toolTip = title
      button.setAccessibilityLabel(title)
      button.target = self
      button.action = action
      button.controlSize = .small
      addSubview(button)
    }
    inspect.image = NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: "查看原图")
    inspect.isHidden = true
    addTrackingArea(
      NSTrackingArea(
        rect: .zero, options: [.inVisibleRect, .activeInKeyWindow, .mouseEnteredAndExited],
        owner: self))
    updateActions()
  }
  required init?(coder: NSCoder) { nil }

  override func layout() {
    super.layout()
    let y = bounds.midY.rounded()
    preview.frame = CGRect(x: 15, y: y - 20, width: 40, height: 40)
    let right = bounds.width - 34
    let available = max(1, right - 105)
    let hasBadges = !hdr.isHidden || !live.isHidden
    let titleY = hasBadges ? (isFlipped ? y - 17 : y + 1) : y - 8
    let badgeY = isFlipped ? y + 2 : y - 16
    name.frame = CGRect(x: 63, y: titleY, width: available, height: 16)
    hdr.frame = CGRect(x: 64, y: badgeY, width: 27, height: 13)
    live.frame = CGRect(x: hdr.isHidden ? 64 : 95, y: badgeY, width: 24, height: 13)
    visibility.frame = CGRect(x: right, y: y - 10, width: 20, height: 20)
    hero.frame = visibility.frame.offsetBy(dx: -21, dy: 0)
    inspect.frame = CGRect(x: right - 42, y: name.frame.midY - 9, width: 20, height: 18)
  }

  override var backgroundStyle: NSView.BackgroundStyle { didSet { updateColors() } }
  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    updateColors()
  }
  private func updateColors() {
    let scheme: ColorScheme =
      effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? .dark : .light
    let gold = NSColor(StudioTheme.hdrGold(scheme))
    let orange = NSColor(StudioTheme.livePersimmon(scheme))
    let secondary = NSColor.secondaryLabelColor
    name.textColor = .labelColor
    hdr.textColor = gold
    live.textColor = orange
    hdr.layer?.backgroundColor = gold.withAlphaComponent(0.14).cgColor
    live.layer?.backgroundColor = orange.withAlphaComponent(0.14).cgColor
    hero.contentTintColor = isHero ? gold : secondary
    visibility.contentTintColor = suppressed ? orange : secondary
    inspect.contentTintColor = secondary
  }

  func configure(_ asset: Asset, edit: Adjustment?, source: Source?, session: Session) {
    self.session = session
    let changed = assetID != asset.id
    assetID = asset.id
    if changed { hovered = false }
    if changed || name.stringValue != asset.name { name.stringValue = asset.name }
    if hdr.isHidden == asset.hdr || live.isHidden != (asset.movie == nil) {
      hdr.isHidden = !asset.hdr
      live.isHidden = asset.movie == nil
      needsLayout = true
    }
    if isHero != (edit?.hero == true) || suppressed != (edit?.hidden == true) {
      isHero = edit?.hero == true
      suppressed = edit?.hidden == true
      updateActions()
    }
    let next = source?.preview.map { ThumbnailRequest(url: $0, key: source?.previewKey) }
    guard next != request else { return }
    cancelThumbnail()
    request = next
    guard let next else { return }
    if let image = ThumbnailBank.shared.cached(next) {
      preview.layer?.contents = image
      return
    }
    task = Task { [weak self] in
      guard let image = await ThumbnailBank.shared.image(next),
        !Task.isCancelled, let self, self.request == next
      else { return }
      self.preview.layer?.contents = image
    }
  }
  // A fresh image-only NSButton can contain a non-nil 1×1 placeholder.
  // Install the symbols once on creation and only replace them on state changes.
  private func updateActions() {
    hero.image = NSImage(systemSymbolName: isHero ? "star.fill" : "star", accessibilityDescription: nil)
    visibility.image = NSImage(systemSymbolName: suppressed ? "eye.slash" : "eye", accessibilityDescription: nil)
    hero.setAccessibilityValue(isHero)
    visibility.setAccessibilityValue(!suppressed)
    alphaValue = suppressed ? 0.54 : 1
    updateColors()
  }
  override func prepareForReuse() {
    super.prepareForReuse()
    hovered = false
    cancelThumbnail()
  }
  func cancelThumbnail() {
    task?.cancel()
    task = nil
    request = nil
    preview.layer?.contents = nil
  }
  override func mouseEntered(with event: NSEvent) { hovered = true }
  override func mouseExited(with event: NSEvent) { hovered = false }
  override func draw(_ dirtyRect: NSRect) {
    super.draw(dirtyRect)
    if hovered && backgroundStyle != .emphasized {
      NSColor.labelColor.withAlphaComponent(0.045).setFill()
      NSBezierPath(roundedRect: bounds.insetBy(dx: 9, dy: 1.5), xRadius: 8, yRadius: 8).fill()
    }
  }
  func canOpen(at point: NSPoint) -> Bool {
    bounds.contains(point)
      && ![inspect, hero, visibility].contains { !$0.isHidden && $0.frame.contains(point) }
  }
  @objc private func show() { session?.lightbox = assetID }
  @objc private func focus() { if let assetID { session?.groupFocus(assetID) } }
  @objc private func toggleHero() {
    if let assetID { session?.adjust([assetID]) { $0.hero.toggle() } }
  }
  @objc private func toggleHidden() {
    if let assetID { session?.adjust([assetID]) { $0.hidden.toggle() } }
  }
  @objc private func toggleGroup() {
    guard let session, let assetID else { return }
    session.adjust(session.selection.contains(assetID) ? session.selection : [assetID]) {
      $0.hidden.toggle()
    }
  }
  override func menu(for event: NSEvent) -> NSMenu? { contextMenu() }
  func contextMenu() -> NSMenu {
    let menu = NSMenu()
    for (title, action) in [
      ("定位", #selector(focus)), ("查看原图", #selector(show)), ("隐藏或恢复", #selector(toggleGroup)),
    ] {
      menu.addItem(withTitle: title, action: action, keyEquivalent: "").target = self
    }
    return menu
  }
}

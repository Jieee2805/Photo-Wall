import AppKit
import Core
import Media
import SwiftUI

/// SwiftUI provides the filtered list and the window's selection. AppKit owns
/// the scroll position, range anchor, responder chain and reusable row views.
struct PhotoRows: NSViewRepresentable {
  let session: Session
  let items: [Asset]

  func makeCoordinator() -> Coordinator { Coordinator(session) }

  func makeNSView(context: Context) -> NSScrollView {
    let scroll = NSScrollView()
    scroll.hasVerticalScroller = true
    scroll.autohidesScrollers = true
    scroll.drawsBackground = false
    scroll.borderType = .noBorder
    let table = LibraryTable()
    table.headerView = nil
    table.backgroundColor = .clear
    table.style = .plain
    table.rowHeight = 55
    table.intercellSpacing = .zero
    table.usesAutomaticRowHeights = false
    table.allowsColumnReordering = false
    table.allowsMultipleSelection = true
    table.allowsEmptySelection = true
    table.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
    let column = NSTableColumn(identifier: .init("photos"))
    column.resizingMask = .autoresizingMask
    table.addTableColumn(column)
    table.autoresizingMask = [.width]
    table.setAccessibilityLabel("照片库")
    table.delegate = context.coordinator
    table.dataSource = context.coordinator
    scroll.documentView = table
    return scroll
  }

  func updateNSView(_ view: NSScrollView, context: Context) {
    guard let table = view.documentView as? LibraryTable else { return }
    context.coordinator.apply(
      items, session.library.edits, session.sources, session.sourceGeneration, session.selection,
      to: table)
  }

  static func dismantleNSView(_ view: NSScrollView, coordinator: Coordinator) {
    guard let table = view.documentView as? LibraryTable else { return }
    table.delegate = nil
    table.dataSource = nil
    table.enumerateAvailableRowViews { row, _ in
      (row.view(atColumn: 0) as? PhotoCell)?.cancelThumbnail()
    }
  }

  @MainActor final class Coordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate {
    let session: Session
    private var items = [Asset]()
    private var index = [UUID: Int]()
    private var edits = [UUID: Adjustment]()
    private var sources = [UUID: Source]()
    private var sourceGeneration = -1
    private var synchronizing = false

    init(_ session: Session) { self.session = session }

    func apply(
      _ next: [Asset], _ edits: [UUID: Adjustment], _ sources: [UUID: Source],
      _ sourceGeneration: Int, _ selected: Set<UUID>, to table: NSTableView
    ) {
      synchronizing = true
      defer { synchronizing = false }
      let changed = items != next
      let dataChanged = self.edits != edits || self.sourceGeneration != sourceGeneration
      self.edits = edits
      self.sources = sources
      self.sourceGeneration = sourceGeneration
      if changed {
        items = next
        index = Dictionary(uniqueKeysWithValues: items.enumerated().map { ($1.id, $0) })
        table.reloadData()
      } else if dataChanged {
        table.enumerateAvailableRowViews { row, i in
          guard self.items.indices.contains(i), let cell = row.view(atColumn: 0) as? PhotoCell
          else { return }
          self.configure(cell, i)
        }
      }
      let rows = IndexSet(selected.compactMap { index[$0] })
      if table.selectedRowIndexes != rows {
        table.selectRowIndexes(rows, byExtendingSelection: false)
      }
    }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
      let id = NSUserInterfaceItemIdentifier("LibrarySelection")
      if let row = tableView.makeView(withIdentifier: id, owner: nil) as? LibraryRow {
        return row
      }
      let view = LibraryRow()
      view.identifier = id
      return view
    }
    func numberOfRows(in tableView: NSTableView) -> Int { items.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int)
      -> NSView?
    {
      let cell =
        tableView.makeView(withIdentifier: PhotoCell.reuseID, owner: nil) as? PhotoCell
        ?? PhotoCell()
      configure(cell, row)
      return cell
    }

    private func configure(_ cell: PhotoCell, _ i: Int) {
      let a = items[i]
      cell.configure(a, edit: edits[a.id], source: sources[a.id], session: session)
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
      guard !synchronizing, let table = notification.object as? NSTableView else { return }
      let selected = table.selectedRowIndexes
      let modifiers = NSApp.currentEvent?.modifierFlags ?? []
      if selected.count == 1, let row = selected.first, items.indices.contains(row),
        modifiers.intersection([.command, .shift]).isEmpty
      {
        session.groupFocus(items[row].id)
      } else {
        var ids = Set(selected.compactMap { items.indices.contains($0) ? items[$0].id : nil })
        if modifiers.contains(.command) {
          ids.formUnion(session.selection.filter { index[$0] == nil })
        }
        session.sticker = nil
        session.selection = ids
      }
    }

    func reveal(_ row: Int) {
      if items.indices.contains(row) { session.lightbox = items[row].id }
    }
  }
}

private final class LibraryTable: NSTableView {
  private var coordinator: PhotoRows.Coordinator? { delegate as? PhotoRows.Coordinator }

  override func mouseDown(with event: NSEvent) {
    let point = convert(event.locationInWindow, from: nil)
    let index = row(at: point)
    if index >= 0, PhotoPreviewPreference.opensPhoto(clickCount: event.clickCount),
      let cell = view(atColumn: 0, row: index, makeIfNecessary: false) as? PhotoCell,
      cell.canOpen(at: cell.convert(point, from: self))
    {
      coordinator?.reveal(index)
      return
    }
    super.mouseDown(with: event)
  }

  override func keyDown(with event: NSEvent) {
    if event.keyCode == 36 || event.keyCode == 76 {
      coordinator?.reveal(selectedRow)
    } else {
      super.keyDown(with: event)
    }
  }
  override func menu(for event: NSEvent) -> NSMenu? {
    let i = row(at: convert(event.locationInWindow, from: nil))
    guard i >= 0 else { return nil }
    return (view(atColumn: 0, row: i, makeIfNecessary: false) as? PhotoCell)?.contextMenu()
  }
}

/// Keep AppKit's keyboard, range selection and recycling, replacing just the selection paint.
private final class LibraryRow: NSTableRowView {
  override func drawSelection(in dirtyRect: NSRect) {
    let scheme: ColorScheme =
      effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? .dark : .light
    let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 7, dy: 2), xRadius: 8, yRadius: 8)
    NSColor(StudioTheme.accentSoft(scheme)).setFill()
    path.fill()
    NSColor(StudioTheme.accent(scheme)).setStroke()
    path.lineWidth = StudioTheme.selectionWidth
    path.stroke()
  }
}

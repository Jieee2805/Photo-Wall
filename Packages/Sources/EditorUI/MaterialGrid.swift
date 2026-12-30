import Core
import Media
import Rendering
import SwiftUI

struct MaterialGrid<Item: Choice>: View {
  @Environment(\.colorScheme) private var scheme
  let selected: (Item) -> Bool
  let choose: (Item) -> Void
  let sample: (Item) -> SampleDesign
  var columns = 3
  var items = Item.allCases
  var badge: ((Item) -> String?)? = nil
  @Environment(Session.self) private var session: Session?
  private var needsPhoto: Bool {
    guard let first = items.first else { return false }
    switch sample(first) {
    case .surface, .map, .border: return false
    case .paper, .pin, .light, .film: return true
    }
  }
  private var example: Asset? {
    guard let s = session else { return nil }
    guard
      let asset = s.library.assets.first(where: {
        $0.id != s.p.decor.background && s.library.edits[$0.id]?.hidden != true
          && s.sources[$0.id]?.preview != nil
      })
    else { return nil }
    return asset
  }
  var body: some View {
    InspectorGrid(columns: columns, spacing: 8, rowSpacing: 10) {
      let exampleID = needsPhoto ? example?.id : nil
      let source = exampleID.flatMap { session?.sources[$0] }
      let thumbnail = source?.preview.map { ThumbnailRequest(url: $0, key: source?.previewKey) }
      let bank = session?.materialSamples ?? .shared
      ForEach(items) { item in
        let active = selected(item)
        let tag = badge?(item)
        Button {
          choose(item)
        } label: {
          VStack(spacing: 4.5) {
            StockPreview(
              design: sample(item), id: exampleID, thumbnail: thumbnail, bank: bank
            )
            .aspectRatio(1.34, contentMode: .fit)
            .clipShape(.rect(cornerRadius: StudioTheme.controlRadius))
            .overlay {
              if active {
                RoundedRectangle(cornerRadius: StudioTheme.controlRadius)
                  .strokeBorder(scheme == .dark ? Color.black.opacity(0.62) : Color.white.opacity(0.86), lineWidth: 3.25)
              }
            }
            .choiceBorder(active)
            .overlay(alignment: .bottomLeading) {
              if let tag, !tag.isEmpty {
                Text(tag)
                  .font(.system(size: 8.5, weight: .semibold))
                  .foregroundStyle(scheme == .dark ? Color.black : Color.white)
                  .padding(.horizontal, 4.5)
                  .padding(.vertical, 1.5)
                  .background(StudioTheme.accent(scheme).opacity(0.88), in: .capsule)
                  .padding(4)
              }
            }
            Text(item.rawValue)
              .font(.callout.weight(active ? .medium : .regular))
              .lineLimit(1)
              .minimumScaleFactor(0.80)
              .foregroundStyle(active ? StudioTheme.accent(scheme) : .primary)
          }
          .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help(item.rawValue)
        .accessibilityAddTraits(active ? .isSelected : [])
      }
    }
    .padding(.vertical, 2)
  }
}

private struct StockPreview: View {
  let design: SampleDesign
  let id: UUID?
  let thumbnail: ThumbnailRequest?
  let bank: MaterialSamples
  private struct Request: Hashable {
    let design: SampleDesign
    let id: UUID?
    let thumbnail: ThumbnailRequest?
  }
  @State private var image: CGImage?
  var body: some View {
    Rectangle().fill(.quaternary).overlay {
      if let image { Image(decorative: image, scale: 2).resizable().scaledToFill() }
    }.clipped().task(id: Request(design: design, id: id, thumbnail: thumbnail)) {
      do {
        image = nil
        var photo: CGImage?
        if let thumbnail {
          photo = await ThumbnailBank.shared.image(thumbnail)
        }
        try Task.checkCancellation()
        let preview = try await bank.preview(design, photo: photo, id: photo == nil ? nil : id)
        try Task.checkCancellation()
        image = preview
      } catch { if !Task.isCancelled { image = nil } }
    }
  }
}

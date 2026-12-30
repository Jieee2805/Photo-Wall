import Core
import SwiftUI

struct PosterPhotoControl: View {
  let s: Session

  private func coordinate(_ path: WritableKeyPath<PosterPhoto, Double>) -> Binding<Double> {
    Binding(
      get: { s.p.finish.posterPhoto?[keyPath: path] ?? 0 },
      set: { value in s.change { $0.finish.posterPhoto?[keyPath: path] = value } })
  }

  private var usePicked: some View {
    Button("使用当前选中照片") {
      if let picked = s.picked { s.change { $0.finish.posterPhoto = PosterPhoto(picked.id) } }
    }.disabled(s.picked == nil).controlSize(.small)
  }

  var body: some View {
    let photo = s.p.finish.posterPhoto
    let asset = s.p.assets.first {
      $0.id == photo?.id && s.p.edits[$0.id]?.hidden != true && $0.id != s.p.decor.background
    }
    if s.p.usesDigitBands {
      Button("选择自定义图片…") { s.presentImport(.poster) }
    } else {
      Toggle(
        "照片填充数字外部",
        isOn: Binding(
          get: { asset != nil },
          set: { enabled in
            let next = enabled ? (s.picked ?? s.p.visible.first).map { PosterPhoto($0.id) } : nil
            s.change { $0.finish.posterPhoto = next }
          })
      ).toggleStyle(.switch).controlSize(.small).disabled(s.scene.cards.isEmpty)
    }
    if asset == nil, s.p.usesDigitBands {
      Text("选择一张图片填满全部数字").font(.caption).foregroundStyle(.secondary)
      usePicked
    }
    if let asset {
      HStack {
        Thumb(url: s.sources[asset.id]?.preview, key: s.sources[asset.id]?.previewKey)
          .frame(width: 54, height: 40).clipShape(RoundedRectangle(cornerRadius: 4))
        VStack(alignment: .leading) {
          Text(asset.name).font(.caption).lineLimit(1).truncationMode(.middle)
          usePicked
        }
      }
      StudioSlider(label: "照片缩放", value: coordinate(\.zoom), range: 1...4, reset: 1)
      StudioSlider(label: "水平取景", value: coordinate(\.x), range: -1...1, reset: 0)
      StudioSlider(label: "垂直取景", value: coordinate(\.y), range: -1...1, reset: 0)
    }
  }
}

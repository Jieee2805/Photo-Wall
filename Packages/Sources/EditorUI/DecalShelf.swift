import Core
import Rendering
import SwiftUI

struct DecalShelf: View {
  @Environment(\.colorScheme) private var scheme
  let s: Session
  @State private var category = LabelKind.ticket
  @State private var designs: [Decal] = []

  private let curatedPalettes: [(name: String, paper: Int, ink: Int, accent: Int)] = [
    ("松雾青", 0xf8f5ec, 0x2c4743, 0x426862),
    ("赤陶邮", 0xfaf2e4, 0x473329, 0xb8523a),
    ("海盐蓝", 0xf4f7f9, 0x263b4c, 0x467396),
    ("秋叶赭", 0xf7efe1, 0x4b3826, 0xb68142),
    ("墨韵黑", 0x252422, 0xf4eee2, 0xd8b478),
    ("樱落粉", 0xfbf4f2, 0x523938, 0xc77d79),
  ]

  var body: some View {
    VStack(spacing: 12) {
      StudioCard {
        let matches = designs.filter { $0.category == category }
        StudioSectionHeader("贴纸库", badge: "\(matches.count) 款")
        StudioChoices(label: "贴纸类别", selection: $category,
          items: LabelKind.allCases.map { ($0, $0 == .ticket ? "票券" : $0.rawValue) },
          showsTitle: false)
        InspectorGrid(columns: 2, spacing: 8, rowSpacing: 9) {
          ForEach(matches) { d in
            Button {
              s.apply(d.make())
            } label: {
              DecalButton(d: d)
            }.buttonStyle(.plain)
          }
        }
      }

      if !s.p.stickers.isEmpty {
        StudioCard {
          StudioSectionHeader("画布上的贴纸", badge: "\(s.p.stickers.count)")
          VStack(spacing: 6) {
            ForEach(s.p.stickers.reversed()) { item in
              let active = s.sticker == item.id
              Button {
                s.sticker = active ? nil : item.id
                s.selection = []
              } label: {
                HStack(spacing: 8) {
                  Image(systemName: active ? "chevron.down" : "chevron.right")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                  Text(item.title.isEmpty ? item.kind.rawValue : item.title)
                    .font(.caption.weight(active ? .semibold : .medium))
                    .foregroundStyle(active ? StudioTheme.accent(scheme) : .primary)
                    .lineLimit(1)
                  Spacer()
                  Text("\(Int(item.width * 100))%")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 7)
                .background(
                  active ? StudioTheme.accentSoft(scheme) : StudioTheme.cardSubtle(scheme),
                  in: .rect(cornerRadius: 8))
                .choiceBorder(active)
              }.buttonStyle(.plain)

              if active {
                DecalEditor(s: s, item: item, designs: designs, palettes: curatedPalettes)
              }
            }
          }
        }
      }
    }
    .padding(12)
    .task { designs = await MaterialSamples.shared.designs() }
  }
}

private struct DecalButton: View {
  @Environment(\.colorScheme) private var scheme
  let d: Decal
  @State private var preview: CGImage?
  var body: some View {
    VStack(spacing: 5) {
      ZStack {
        RoundedRectangle(cornerRadius: 8)
          .fill(StudioTheme.cardSubtle(scheme))
          .overlay(
            RoundedRectangle(cornerRadius: 8)
              .strokeBorder(StudioTheme.hairline(scheme), lineWidth: 0.8))
        if let preview {
          Image(decorative: preview, scale: 2).resizable().scaledToFit().padding(6)
        }
      }.frame(height: 86)
      Text(d.label).font(.caption).lineLimit(1).foregroundStyle(.primary)
    }.task(id: d.id) { preview = await MaterialSamples.shared.sample(d, edge: 332) }
  }
}

private struct DecalEditor: View {
  @Environment(\.colorScheme) private var scheme
  let s: Session
  let item: Sticker
  let designs: [Decal]
  let palettes: [(name: String, paper: Int, ink: Int, accent: Int)]

  func binding<T>(_ path: WritableKeyPath<Sticker, T>) -> Binding<T> {
    Binding(
      get: { (s.p.stickers.first { $0.id == item.id } ?? item)[keyPath: path] },
      set: { value in
        s.change(path) { p in
          if let i = p.stickers.firstIndex(where: { $0.id == item.id }) {
            p.stickers[i][keyPath: path] = value
          }
        }
      })
  }
  func fieldBinding(_ key: String, font: Bool = false) -> Binding<String> {
    let values = binding(font ? \.lettering.fonts : \.lettering.words)
    return Binding(
      get: { values.wrappedValue[key] ?? (font ? "" : key) },
      set: { new in values.wrappedValue[key] = font && new.isEmpty ? nil : new })
  }
  func layer(_ front: Bool) {
    s.change { p in
      p.stickers.removeAll { $0.id == item.id }
      p.stickers.insert(item, at: front ? p.stickers.count : 0)
    }
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 9) {
      // Curated 3-swatch quick palettes
      Text("推荐配色方案").font(.caption2).foregroundStyle(.secondary)
      InspectorGrid(columns: 3) {
        ForEach(palettes, id: \.name) { pal in
          Button {
            s.change { p in
              guard let i = p.stickers.firstIndex(where: { $0.id == item.id }) else { return }
              p.stickers[i].paper = pal.paper
              p.stickers[i].ink = pal.ink
              p.stickers[i].lettering.accent = pal.accent
            }
          } label: {
            VStack(spacing: 3) {
              StudioSwatch(colors: [pal.paper, pal.ink, pal.accent],
                selected: item.paper == pal.paper && item.ink == pal.ink && item.lettering.accent == pal.accent)
              Text(pal.name).font(.caption2).foregroundStyle(.primary)
            }
            .frame(maxWidth: .infinity)
          }.buttonStyle(.plain)
        }
      }

      if let d = designs.first(where: { $0.id == item.design?.variant }) {
        Menu("更换同类款式") {
          ForEach(designs.filter { $0.category == item.kind }) { other in
            Button(other.label) {
              var replacement = other.make()
              replacement.id = item.id
              replacement.x = item.x
              replacement.y = item.y
              replacement.angle = item.angle
              replacement.opacity = item.opacity
              s.change { p in
                if let i = p.stickers.firstIndex(where: { $0.id == item.id }) {
                  p.stickers[i] = replacement
                }
              }
            }
          }
        }.controlSize(.small)

        ForEach(d.fields, id: \.self) { field in
          TextField(field, text: fieldBinding(field))
            .textFieldStyle(.roundedBorder)
            .controlSize(.small)
        }
        if !d.fields.isEmpty {
          DemoTextStyleControl(
            title: "贴纸文字样式与字体",
            font: binding(\.font),
            tracking: binding(\.lettering.tracking),
            scale: binding(\.lettering.scale),
            collapsible: true)
        }
        if d.paperColor != "transparent" { swatch("纸色", binding(\.paper)) }
        swatch("强调色", binding(\.lettering.accent))
      } else {
        TextField("文字", text: binding(\.title)).textFieldStyle(.roundedBorder).controlSize(.small)
        TextField("副题", text: binding(\.subtitle)).textFieldStyle(.roundedBorder).controlSize(.small)
        DemoTextStyleControl(title: "文字样式与字体", font: binding(\.font), collapsible: true)
        if item.lineArt == nil { swatch("纸色", binding(\.paper)) }
      }

      swatch("墨色", binding(\.ink))
      StudioSlider(label: "宽度", value: binding(\.width), range: 0.01...1, reset: Sticker().width)
      StudioSlider(
        label: "旋转", value: binding(\.angle), range: -180...180, reset: Sticker().angle,
        format: { String(format: "%.0f°", $0) })
      StudioSlider(label: "透明度", value: binding(\.opacity), range: 0...1, reset: Sticker().opacity)

      HStack(spacing: 6) {
        Button("置顶") { layer(true) }
        Button("置底") { layer(false) }
        Button("复制") {
          var t = item
          t.id = UUID()
          s.apply(t)
        }
        Spacer()
        Button("删除", role: .destructive) { s.erase() }
      }.controlSize(.small)
    }
    .padding(9)
    .background(StudioTheme.cardSubtle(scheme), in: .rect(cornerRadius: 8))
  }
}

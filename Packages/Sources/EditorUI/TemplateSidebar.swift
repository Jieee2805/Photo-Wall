import Core
import SwiftUI

struct TemplateSidebar: View {
  @Environment(\.colorScheme) private var scheme
  let s: Session

  var body: some View {
    ScrollView {
      VStack(spacing: 7) {
        ForEach(Style.allCases) { style in
          let active = s.library.style == style
          let meta: (title: String, sub: String) =
            switch style {
            case .wall: ("照片墙", "MEMORY WALL")
            case .minimal: ("标准极简拼图", "MINIMAL GRID")
            case .film: ("复古胶卷印样", "CONTACT SHEET")
            case .gallery: ("美术馆展厅", "GALLERY HALL")
            case .book: ("画册杂志排印", "MONOGRAPH")
            case .calendar: ("十二月编年历", "YEARLY CALENDAR")
            }
          Button {
            s.pickStyle(style)
          } label: {
            HStack(spacing: 10) {
              StyleIcon(style: style)
                .frame(width: 62, height: 44)
                .clipShape(.rect(cornerRadius: 6))
                .overlay(
                  RoundedRectangle(cornerRadius: 6)
                    .strokeBorder(StudioTheme.hairline(scheme), lineWidth: 0.7))
              VStack(alignment: .leading, spacing: 2) {
                Text(meta.title)
                  .font(.callout.weight(active ? .semibold : .medium))
                  .foregroundStyle(active ? StudioTheme.accent(scheme) : .primary)
                  .lineLimit(1)
                Text(meta.sub)
                  .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                  .foregroundStyle(.secondary)
                  .lineLimit(1)
              }
              Spacer(minLength: 2)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 8)
            .background(
              active ? StudioTheme.accentSoft(scheme) : StudioTheme.cardFill(scheme),
              in: .rect(cornerRadius: 10)
            )
            .choiceBorder(active, radius: 10)
          }
          .buttonStyle(.plain)
        }

      }
      .padding(.horizontal, 10)
      .padding(.vertical, 4)
    }
  }
}

struct StyleIcon: View {
  let style: Style
  var body: some View {
    Canvas { ctx, size in
      let w = size.width
      let h = size.height
      let palette = [0x617e79, 0xb4c4c3, 0xd0a590, 0x9f7368, 0x8397ae, 0xb7a88b]
      let film = style == .film
      ctx.fill(
        Path(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: 5),
        with: .color(Color(hex: film ? 0x252a2d : 0xe6e5df)))
      let cols = style == .calendar ? 4 : style == .book ? 2 : 3
      let rows = style == .calendar ? 3 : style == .gallery || style == .wall ? 1 : 2
      for i in 0..<cols * rows {
        let x = (CGFloat(i % cols) + 0.5) * w / CGFloat(cols)
        let y = (CGFloat(i / cols) + 0.5) * h / CGFloat(rows)
        let dw = w / CGFloat(cols) * 0.84
        let dh = h / CGFloat(rows) * (rows == 1 ? 0.56 : 0.78)
        var layer = ctx
        layer.translateBy(x: x, y: y)
        if style == .wall { layer.rotate(by: .degrees([-9, 6, -4][i])) }
        let box = CGRect(x: -dw / 2, y: -dh / 2, width: dw, height: dh)
        layer.fill(Path(box), with: .color(Color(hex: palette[i % palette.count])))
        if style == .wall || style == .gallery {
          layer.stroke(Path(box), with: .color(.white), lineWidth: 2)
        }
        if film {
          for j in 0..<5 {
            layer.fill(
              Path(
                CGRect(x: -dw / 2 + dw * CGFloat(j) / 5, y: -dh / 2 - 2, width: 1.7, height: 1.4)),
              with: .color(.white))
          }
        }
      }
    }
  }
}

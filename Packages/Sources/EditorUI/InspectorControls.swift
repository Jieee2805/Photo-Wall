import Core
import SwiftUI

@MainActor func slider(
  _ name: String, _ binding: Binding<Double>, _ range: ClosedRange<Double>, reset: Double
)
  -> some View
{
  ContinuousSlider(name: name, value: binding, range: range, initial: reset)
}
private struct ContinuousSlider: View {
  @Environment(Session.self) private var session: Session?
  let name: String
  @Binding var value: Double
  let range: ClosedRange<Double>
  let initial: Double
  @State private var tracking: Double?
  var body: some View {
    HStack(spacing: 6) {
      Slider(
        value: Binding(
          get: { tracking ?? value },
          set: { v in
            if tracking != nil { tracking = v }
            value = v
          }), in: range,
        onEditingChanged: { editing in
          if editing {
            tracking = value
            session?.begin()
          } else {
            session?.end()
            tracking = nil
          }
        }
      ) { Text(name) }
      Text((tracking ?? value).formatted(.number.precision(.fractionLength(2)))).monospacedDigit()
        .font(.caption).foregroundStyle(.secondary).frame(minWidth: 36, alignment: .trailing)
      Button {
        value = min(range.upperBound, max(range.lowerBound, initial))
      } label: {
        Image(systemName: "arrow.counterclockwise")
      }
      .buttonStyle(.borderless).help("还原" + name).accessibilityLabel("还原" + name)
    }
    .help((tracking ?? value).formatted(.number.precision(.fractionLength(2))))
    .onDisappear {
      if tracking != nil {
        session?.end()
        tracking = nil
      }
    }
  }
}
@MainActor func swatch(_ name: String, _ b: Binding<Int>) -> some View {
  VStack(alignment: .leading, spacing: 6) {
    StudioColorPicker(
      name,
      selection: Binding(
        get: { Color(hex: b.wrappedValue) },
        set: { c in b.wrappedValue = c.hex }), supportsOpacity: false)
    PaletteRow(value: b)
  }
}
struct PaletteRow: View {
  @Binding var value: Int
  private let colors = [
    0xfcf9f2, 0xe8decd, 0xd9bd99, 0xb28167, 0xad5447, 0xd7a9a4, 0xb4c3b5, 0x708981, 0x8a9eae,
    0x455767, 0x302f2d,
  ]
  var body: some View {
    HStack(spacing: 4) {
      ForEach(colors, id: \.self) { color in
        Button {
          value = color
        } label: {
          StudioSwatch(hex: color, selected: value == color)
          .frame(maxWidth: 22).aspectRatio(1, contentMode: .fit)
        }.buttonStyle(.plain).accessibilityLabel(String(format: "#%06X", color))
          .accessibilityAddTraits(value == color ? .isSelected : [])
      }
    }
  }
}

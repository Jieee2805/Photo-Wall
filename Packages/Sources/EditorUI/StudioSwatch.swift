import SwiftUI

struct StudioSwatch: View {
  let colors: [Int]
  init(hex: Int, selected: Bool) {
    self.init(colors: [hex], selected: selected)
  }
  init(colors: [Int], selected: Bool) {
    self.colors = colors
    self.selected = selected
  }
  let selected: Bool
  @Environment(\.colorScheme) private var scheme
  var body: some View {
    HStack(spacing: 0) {
      ForEach(colors.indices, id: \.self) { i in Color(hex: colors[i]) }
    }
    .clipShape(.circle)
    .overlay(Circle().strokeBorder(StudioTheme.hairline(scheme), lineWidth: 0.7))
    .padding(4)
    .overlay {
      if selected {
        Circle().strokeBorder(StudioTheme.accent(scheme), lineWidth: StudioTheme.selectionWidth)
      }
    }
    .aspectRatio(1, contentMode: .fit)
    .frame(maxWidth: 27, maxHeight: 27)
    .contentShape(.circle)
    .accessibilityLabel(colors.map { String(format: "#%06X", $0) }.joined(separator: " "))
    .accessibilityAddTraits(selected ? .isSelected : [])
  }
}

/// Keep the native colour panel, keyboard interaction and label semantics.
struct StudioColorPicker: View {
  let title: String
  @Binding var selection: Color
  let supportsOpacity: Bool
  init(_ title: String, selection: Binding<Color>, supportsOpacity: Bool) {
    self.title = title
    _selection = selection
    self.supportsOpacity = supportsOpacity
  }
  var body: some View {
    HStack {
      if !title.isEmpty { Text(title) }
      ColorPicker(
        title.isEmpty ? "自定义颜色" : title, selection: $selection,
        supportsOpacity: supportsOpacity
      )
      .labelsHidden()
      .frame(width: 26, height: 26)
      .clipShape(.circle)
      .overlay {
        Circle().fill(selection).overlay(Circle().strokeBorder(.primary.opacity(0.2)))
          .padding(3)
          .background(.background, in: .circle)
          .overlay(
            Circle().strokeBorder(
              AngularGradient(
                colors: [.red, .yellow, .green, .cyan, .blue, .purple, .red], center: .center),
              lineWidth: 1.5)
          )
          .allowsHitTesting(false)
      }
    }
  }
}

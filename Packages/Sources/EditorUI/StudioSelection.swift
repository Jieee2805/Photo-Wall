import AppKit
import SwiftUI

struct StudioTabs<Value: Hashable>: View {
  let label: String
  @Binding var selection: Value
  let items: [(Value, String)]
  var navigation = false

  var body: some View {
    if navigation {
      SidebarTabs(label: label, selection: $selection, items: items)
        .controlSize(.extraLarge)
        .frame(maxWidth: .infinity)
    } else {
      Picker(label, selection: $selection) {
        ForEach(items, id: \.0) { item in
          Text(item.1).tag(item.0)
        }
      }
      .labelsHidden()
      .controlSize(.large)
      .frame(maxWidth: .infinity)
      .accessibilityLabel(label)
      .pickerStyle(.segmented)
    }
  }
}

/// Let AppKit fit the segments to the actual column. A SwiftUI picker with
/// six extra-large tabs otherwise insists on its full intrinsic width.
private struct SidebarTabs<Value: Hashable>: NSViewRepresentable {
  let label: String
  @Binding var selection: Value
  let items: [(Value, String)]

  @MainActor final class Coordinator: NSObject {
    var owner: SidebarTabs
    init(_ owner: SidebarTabs) { self.owner = owner }
    @objc func select(_ control: NSSegmentedControl) {
      guard owner.items.indices.contains(control.selectedSegment) else { return }
      owner.selection = owner.items[control.selectedSegment].0
    }
  }

  func makeCoordinator() -> Coordinator { Coordinator(self) }

  func makeNSView(context: Context) -> NSSegmentedControl {
    let control = NSSegmentedControl()
    control.trackingMode = .selectOne
    control.segmentDistribution = .fill
    control.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    control.setContentHuggingPriority(.defaultLow, for: .horizontal)
    control.target = context.coordinator
    control.action = #selector(Coordinator.select(_:))
    #if compiler(>=6.4)
    if #available(macOS 27, *) { control.role = .tabs }
    #endif
    return control
  }

  func updateNSView(_ control: NSSegmentedControl, context: Context) {
    context.coordinator.owner = self
    control.setAccessibilityLabel(label)
    control.isEnabled = context.environment.isEnabled
    if control.segmentCount != items.count { control.segmentCount = items.count }
    for (index, item) in items.enumerated() where control.label(forSegment: index) != item.1 {
      control.setLabel(item.1, forSegment: index)
    }
    let index = items.firstIndex { $0.0 == selection } ?? -1
    if control.selectedSegment != index { control.selectedSegment = index }
  }

  func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSSegmentedControl, context: Context) -> CGSize? {
    let size = nsView.intrinsicContentSize
    let width = proposal.width ?? size.width
    return CGSize(width: width.isFinite ? width : size.width, height: size.height)
  }
}

/// Fixed geometry keeps labels and thumbnail content still on selection.
private struct ChoiceBorder: ViewModifier {
  @Environment(\.colorScheme) private var scheme
  let selected: Bool
  let radius: CGFloat
  func body(content: Content) -> some View {
    content.overlay {
      RoundedRectangle(cornerRadius: radius)
        .strokeBorder(
          selected ? StudioTheme.accent(scheme) : StudioTheme.hairline(scheme),
          lineWidth: selected ? StudioTheme.selectionWidth : 0.8
        )
        .allowsHitTesting(false)
    }
    .contentShape(.rect(cornerRadius: radius))
    .accessibilityAddTraits(selected ? .isSelected : [])
  }
}

extension View {
  func choiceBorder(_ selected: Bool, radius: CGFloat = StudioTheme.controlRadius) -> some View {
    modifier(ChoiceBorder(selected: selected, radius: radius))
  }
}

struct OptionGrid: View {
  @Environment(\.colorScheme) private var scheme
  let labels: [String]
  var columns = 3
  var notes: [String] = []
  let selected: (Int) -> Bool
  let choose: (Int) -> Void
  var body: some View {
    InspectorGrid(columns: columns) {
      ForEach(labels.indices, id: \.self) { i in
        let active = selected(i)
        Button {
          choose(i)
        } label: {
          VStack(spacing: 2) {
            Text(labels[i])
              .font(.callout.weight(active ? .semibold : .regular))
              .foregroundStyle(active ? StudioTheme.accent(scheme) : .primary)
              .lineLimit(1)
              .minimumScaleFactor(0.76)
            if notes.indices.contains(i) {
              Text(notes[i])
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            }
          }
          .padding(.horizontal, 3)
          .frame(maxWidth: .infinity, minHeight: notes.isEmpty ? 30 : 44)
          .background(
            active ? StudioTheme.accentSoft(scheme) : StudioTheme.cardFill(scheme),
            in: .rect(cornerRadius: StudioTheme.controlRadius)
          )
          .choiceBorder(active)
          .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(active ? .isSelected : [])
      }
    }
    .padding(.vertical, 2)
  }
}

@MainActor func options(
  _ title: String, _ value: Binding<Int>, _ labels: [String], columns: Int = 3
) -> some View {
  VStack(alignment: .leading, spacing: 6) {
    Text(title).font(.caption.weight(.medium)).foregroundStyle(.secondary)
    OptionGrid(
      labels: labels, columns: columns, selected: { value.wrappedValue == $0 },
      choose: { value.wrappedValue = $0 })
  }
}

/// Data choices always use the outlined treatment. Keep the real value
/// (including booleans or custom durations) separate from its grid index.
struct StudioChoices<Value: Equatable>: View {
  let label: String
  @Binding var selection: Value
  let items: [(Value, String)]
  var showsTitle = true
  var body: some View {
    VStack(alignment: .leading, spacing: 5) {
      if showsTitle {
        Text(label).font(.callout.weight(.medium)).foregroundStyle(.secondary)
      }
      OptionGrid(
        labels: items.map(\.1), columns: max(1, items.count),
        selected: { selection == items[$0].0 },
        choose: { selection = items[$0].0 })
    }
    .accessibilityElement(children: .contain)
    .accessibilityLabel(label)
  }
}

/// Preserve the native switch (including its keyboard action) and align it
/// to a single trailing column regardless of label length.
struct StudioSwitch: ToggleStyle {
  func makeBody(configuration: Configuration) -> some View {
    Toggle(isOn: configuration.$isOn) {
      configuration.label.font(.callout).frame(maxWidth: .infinity, alignment: .leading)
    }
    .toggleStyle(.switch).controlSize(.small)
  }
}

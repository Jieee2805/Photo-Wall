import Core
import Export
import SwiftUI

struct SliceControls: View {
  @Bindable var s: Session
  @Environment(\.colorScheme) private var scheme
  @AppStorage("exportQuality") private var quality = 0.92
  private var grid: Slices { s.p.slices }

  var body: some View {
    VStack(spacing: 12) {
      StudioCard {
        StudioSectionHeader("快捷拆分")
        InspectorGrid(columns: 3, spacing: 6) {
          ForEach(Slices.Preset.allCases) { preset in
            let (rows, cols) = preset.grid
            let active = grid.rowCount == rows && grid.columnCount == cols
            Button {
              s.change { $0.slices.apply(preset) }
              s.guides = true
            } label: {
              VStack(spacing: 5) {
                Canvas { context, size in
                  let w = size.width / CGFloat(cols)
                  let h = size.height / CGFloat(rows)
                  for j in 0..<rows {
                    for i in 0..<cols {
                      let tile = CGRect(x: CGFloat(i) * w, y: CGFloat(j) * h, width: w, height: h)
                      context.fill(
                        Path(roundedRect: tile.insetBy(dx: 0.8, dy: 0.8), cornerRadius: 1.4),
                        with: .color(active ? StudioTheme.accent(scheme) : .secondary))
                    }
                  }
                }.frame(width: 32, height: 24)
                Text(preset.rawValue).font(.caption.weight(.medium))
                Text("\(rows) × \(cols)").font(.caption2.monospacedDigit()).foregroundStyle(
                  .secondary)
              }
              .frame(maxWidth: .infinity).padding(.vertical, 7)
              .background(
                active ? StudioTheme.accentSoft(scheme) : StudioTheme.cardSubtle(scheme),
                in: .rect(cornerRadius: StudioTheme.controlRadius)
              )
              .choiceBorder(active)
            }.buttonStyle(.plain).accessibilityAddTraits(active ? .isSelected : [])
          }
        }
      }
      StudioCard {
        StudioSectionHeader("自定义拆分") {
          Button("均分重置") { s.change { $0.slices.equalize() } }.controlSize(.small)
            .disabled(grid.count == 1)
        }
        dimension("横向拆分", \.rows, unit: "行")
        dimension("纵向拆分", \.cols, unit: "列")
        if grid.count > 1 {
          Toggle("在画布显示裁切辅助线", isOn: $s.guides).controlSize(.small)
          if s.guides {
            Text("拖动画布上的青色分隔线微调切缝，按住空格可平移画布。")
              .font(.caption).foregroundStyle(.secondary)
          }
          Stepper("边缘重叠 \(grid.overlap) px", value: s.binding(\.slices.overlap), in: 0...1024)
            .controlSize(.small)
          if grid.overlap > 0 {
            Button("取消重叠") { s.change { $0.slices.overlap = 0 } }.controlSize(.small)
          }
        }
      }
      StudioCard {
        let tiles = grid.tiles(s.scene.size)
        let sizes = estimate
        StudioSectionHeader(
          grid.count == 1 ? "整张画布" : "共 \(grid.count) 张切片",
          badge: grid.count > 1 ? String(format: "01 → %02d", grid.count) : nil)
        Text(DeliveryText.dimensions(tiles.map(\.size))).monospacedDigit()
        Text("HDR JPG  每张约 \(DeliveryText.range(tiles.map { sizes.megabytes(.gain, $0) }))")
          .font(.caption).foregroundStyle(.secondary)
        if grid.count > 1 {
          Button {
            s.openDelivery(preview: true)
          } label: {
            Label("朋友圈实景预览", systemImage: "iphone").frame(maxWidth: .infinity)
          }.buttonStyle(.borderedProminent).controlSize(.large)
        }
        Button {
          s.openDelivery()
        } label: {
          Label("导出…", systemImage: "square.and.arrow.down").frame(maxWidth: .infinity)
        }.controlSize(.large)
      }.disabled(!s.canOpenDelivery)
    }.padding(12).task(id: s.presentedGeneration) {
      await s.sliceCache.warm(
        s.presentedProject, sources: s.presentedSources, generation: s.presentedGeneration)
    }
  }
  private var estimate: DeliveryEstimate {
    var opts = Options()
    opts.quality = quality
    return DeliveryEstimate(opts, seconds: s.p.duration)
  }
  private func dimension(_ title: String, _ path: WritableKeyPath<Slices, [Double]>, unit: String)
    -> some View
  {
    let value = Binding<Double>(
      get: { Double(grid[keyPath: path].count + 1) },
      set: { n in
        let count = Int(n.rounded())
        guard count != grid[keyPath: path].count + 1 else { return }
        s.change { $0.slices[keyPath: path] = Slices.cuts(count) }
      })
    return StudioSlider(
      label: title, value: value, range: 1...9, reset: 1,
      format: { "\(Int($0.rounded())) \(unit)" })
  }
}

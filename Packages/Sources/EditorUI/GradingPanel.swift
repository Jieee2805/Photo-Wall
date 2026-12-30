import Core
import SwiftUI

struct GradingPanel: View {
  @Bindable var s: Session

  var body: some View {
    VStack(spacing: 12) {
      StudioCard {
        StudioSectionHeader("胶片模拟", badge: "全局") {
          Toggle("对比原片", isOn: $s.bypass).toggleStyle(.switch).controlSize(.mini)
        }
        MaterialGrid<FilmLook>(
          selected: { $0.index == s.p.finish.preset },
          choose: { look in
            s.change {
              $0.finish.preset = look.index
              if look != .original && $0.finish.strength == 0 { $0.finish.strength = 1 }
            }
          },
          sample: { .film($0) }, columns: 4)
        StudioSlider(label: "胶片强度", value: s.binding(\.finish.strength), range: 0...1, reset: 1)
          .disabled(s.p.finish.preset == 0)
        if s.bypass || s.comparing {
          Text("正在对比原片，退出对比后显示调色效果。").font(.caption).foregroundStyle(.secondary)
        }
      }
      StudioCard {
        StudioSectionHeader("HDR 调节", badge: "全局") {
          if !s.hdr { Button("开启 HDR 预览") { s.hdr = true }.controlSize(.small) }
        }
        StudioSlider(label: "HDR 平衡", value: s.binding(\.hdrBalance), range: 0...1, reset: 0)
        Toggle(
          "SDR 扩展跟随 HDR 平衡",
          isOn: Binding(
            get: { s.p.followHDR == true },
            set: { enabled in
              s.change { $0.followHDR = enabled }
            })
        ).controlSize(.small)
        if s.p.followHDR == true {
          let measured = s.scene.cards.contains {
            $0.asset.hdr && ($0.asset.meter?.peak ?? 0) > 1.001
          }
          note(measured ? "自动匹配平衡后的 HDR 高光中位值，保留 SDR 中间调。" : "未检测到 HDR 高光数据，使用参考高光。")
        } else {
          StudioSlider(label: "SDR 扩展", value: s.binding(\.expand), range: 0...3, reset: 0)
        }
        note(
          s.hdr
            ? "均衡 HDR 照片的高光。SDR 扩展仅模拟高光，不恢复已裁切的细节。"
            : "当前为 SDR 预览。这两项仅在 HDR 预览和 HDR 输出中可见。")
      }
      StudioCard {
        StudioSectionHeader("色调平衡", badge: "全局")
        StudioSlider(label: "亮度平衡", value: s.binding(\.sdrBalance), range: 0...1, reset: 0)
        StudioSlider(label: "色调亮度平衡", value: s.binding(\.toneBalance), range: 0...1, reset: 0)
        StudioSlider(
          label: "暗部提亮",
          value: Binding(
            get: { s.p.shadowBoost ?? 0 },
            set: { amount in
              s.change { $0.shadowBoost = amount }
            }), range: 0...1, reset: 0)
        note("亮度平衡只调整 SDR 照片。色调亮度平衡按明暗匹配相邻照片的色调，柔化冷暖和饱和度的变化。")
      }
      ManualGradePanel(s: s)
    }.padding(12)
  }

  private func note(_ text: String) -> some View {
    Text(text).font(.caption).foregroundStyle(.secondary).fixedSize(
      horizontal: false, vertical: true)
  }
}

private struct ManualGradePanel: View {
  let s: Session
  private struct Parameter: Identifiable {
    let id: String
    let path: WritableKeyPath<Grade, Double>
    let range: ClosedRange<Double>
    init(
      _ label: String, _ key: WritableKeyPath<Grade, Double>, _ bounds: ClosedRange<Double> = -1...1
    ) {
      id = label
      path = key
      range = bounds
    }
  }

  private static let parameters = [
    Parameter("曝光", \.ev, -3...3), Parameter("对比", \.contrast, 0...2),
    Parameter("饱和", \.saturation, 0...2), Parameter("色温", \.warmth),
    Parameter("阴影", \.shadows), Parameter("高光", \.highlights), Parameter("色调", \.tint),
    Parameter("褪色", \.fade, 0...1), Parameter("颗粒", \.grain, 0...1),
  ]
  var body: some View {
    StudioCard {
      StudioSectionHeader("手动调色", badge: s.selection.isEmpty ? "全局" : "已选 \(s.selection.count) 张")
      HStack {
        Button("复位手动项") { update { $0 = Grade() } }
        Button("银盐") {
          update {
            $0 = Grade()
            $0.saturation = 0
            $0.grain = 0.25
            $0.contrast = 1.1
          }
        }
        Button("暖调") {
          update {
            $0 = Grade()
            $0.warmth = 0.5
            $0.fade = 0.15
          }
        }
      }.controlSize(.small)
      ForEach(Self.parameters) { item in
        StudioSlider(
          label: item.id, value: binding(item.path), range: item.range,
          reset: Grade()[keyPath: item.path],
          format: { String(format: item.path == \Grade.ev ? "%+.2f EV" : "%.2f", $0) })
      }
    }
  }

  private func binding(_ key: WritableKeyPath<Grade, Double>) -> Binding<Double> {
    Binding(
      get: {
        let grade =
          s.selection.isEmpty
          ? s.p.grade : (s.picked.flatMap { s.p.edits[$0.id]?.grade } ?? Grade())
        return grade[keyPath: key]
      }, set: { value in update { $0[keyPath: key] = value } })
  }

  private func update(_ change: (inout Grade) -> Void) {
    if s.selection.isEmpty {
      s.change { change(&$0.grade) }
    } else {
      s.adjust { change(&$0.grade) }
    }
  }
}

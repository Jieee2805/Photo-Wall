import Core
import SwiftUI

/// 1:1 Demo-parity Mount inspector for Minimal Grid (`Style.minimal` — 标准极简拼图):
/// Tile shape (`矩形 / 圆角` vs `圆形色票`), gap, padding, uniform vs adaptive ratio,
/// edge blur, edge feather, corner radius, per-tile border width + 4 swatches,
/// all 12 Demo `JAPANESE_BG_PALETTES` swatches + custom paper picker,
/// `2026` negative-space poster gradient controls, and `UniversalCanvasDecorations`.
struct MinimalMountPanel: View {
  @Environment(\.colorScheme) private var scheme
  @Bindable var s: Session

  /// 1:1 Demo `JAPANESE_BG_PALETTES`
  private let bgPalettes: [(name: String, hex: Int)] = [
    ("越前和纸", 0xf6f2ea), ("纯白", 0xffffff), ("米杏", 0xede6da), ("青瓷", 0xdfe6e3),
    ("雾蓝", 0xdce4eb), ("樱灰", 0xeee4e2), ("暖沙", 0xe5d8c5), ("浅苔", 0xd9dfd2),
    ("烟灰", 0xd8d8d6), ("深青石", 0x2f3b3c), ("松炭黑", 0x1e1f20), ("深夜蓝", 0x1a2230),
  ]

  private let borderSwatches: [Int] = [0xffffff, 0xfcf9f2, 0xe8e1d4, 0x3a3530]

  var body: some View {
    VStack(spacing: 12) {
      // 1. Tile Shape & Grid Parameters
      StudioCard {
        StudioSectionHeader("画幅与间距")
        StudioChoices(
          label: "画幅形状",
          selection: Binding(
            get: { s.p.decor.shape == 2 ? 2 : 0 },
            set: { value in
              s.change { p in
                p.decor.shape = value == 0 && p.decor.radius > 0.005 ? 1 : value
              }
            }),
          items: [(0, "矩形 / 圆角"), (2, "圆形色票")], showsTitle: false)

        StudioSlider(
          label: "照片间距",
          value: s.binding(\.gap),
          range: 0...0.06,
          reset: 0.004,
          format: { String(format: "%.2f%%", $0 * 100) })

        CanvasMargin(s: s)

        Toggle(
          "等宽矩阵",
          isOn: Binding(
            get: { !s.p.finish.adaptive || s.p.decor.shape == 2 },
            set: { uniform in s.change { $0.finish.adaptive = !uniform } })
        )
        .font(.caption).controlSize(.small)
        .disabled(s.p.decor.shape == 2 || !s.p.decor.digits.isEmpty)
        Text(s.p.decor.shape == 2 ? "圆形色票使用等宽网格" : !s.p.decor.digits.isEmpty
          ? (s.p.usesDigitBands ? "照片自动避开数字笔画" : "旧版数字拼图") : s.p.finish.adaptive ? "按原图比例自动分行，行尾对齐" : "所有照片使用相同尺寸")
          .font(.caption).foregroundStyle(.secondary)

        StudioSlider(
          label: "边缘柔焦",
          value: s.binding(\.finish.blur),
          range: 0...1,
          reset: 0,
          format: { "\(Int(($0 * 100).rounded()))%" })

        StudioSlider(
          label: "边缘羽化",
          value: s.binding(\.finish.feather),
          range: 0...0.32,
          reset: 0,
          format: { "\(Int(($0 * 100).rounded()))%" })

        if s.p.decor.shape != 2 {
          StudioSlider(
            label: "圆角大小",
            value: Binding(
              get: { s.p.decor.radius },
              set: { v in
                s.change {
                  $0.decor.radius = v
                  $0.decor.shape = v > 0.005 ? 1 : 0
                }
              }),
            range: 0...0.45,
            reset: 0,
            format: { "\(Int(($0 * 100).rounded()))%" })
        }

        StudioSlider(
          label: "单图边框粗细",
          value: s.binding(\.finish.outline),
          range: 0...0.12,
          reset: 0,
          format: { String(format: "%.1f%%", $0 * 100) })

        if s.p.finish.outline > 0.001 {
          HStack(spacing: 7) {
            Text("边框色").font(.caption).foregroundStyle(.secondary)
            ForEach(borderSwatches, id: \.self) { hex in
              let active = s.p.finish.outlineColor == hex
              Button {
                s.change { $0.finish.outlineColor = hex }
              } label: {
                StudioSwatch(hex: hex, selected: active)
              }
              .buttonStyle(.plain)
            }
            Spacer()
            StudioColorPicker(
              "",
              selection: Binding(
                get: { Color(hex: s.p.finish.outlineColor) },
                set: { c in s.change { $0.finish.outlineColor = c.hex } }),
              supportsOpacity: false
            ).labelsHidden()
          }
        }
      }

      // 2. Japanese Background Palettes + 2026 Poster Gradient
      StudioCard {
        StudioSectionHeader("背景底色")
        InspectorGrid(columns: 6) {
          ForEach(bgPalettes, id: \.hex) { swatch in
            let active = s.p.decor.paper == swatch.hex
            Button {
              s.change { $0.decor.paper = swatch.hex }
            } label: {
              StudioSwatch(hex: swatch.hex, selected: active)
            }
            .buttonStyle(.plain)
            .help(swatch.name)
          }
        }

        HStack {
          Text("自定义底色").font(.caption).foregroundStyle(.secondary)
          Spacer()
          Text(String(format: "#%06X", s.p.decor.paper))
            .font(.caption.monospaced()).foregroundStyle(.secondary)
          StudioColorPicker(
            "",
            selection: Binding(
              get: { Color(hex: s.p.decor.paper) },
              set: { c in s.change { $0.decor.paper = c.hex } }),
            supportsOpacity: false
          ).labelsHidden()
        }
        .padding(.top, 2)

        if !s.p.usesDigitBands && !s.p.decor.digits.isEmpty && s.p.finish.posterPhoto == nil {
          Divider().overlay(StudioTheme.divider(scheme))
          Toggle(
            "数字海报双色渐变底（如 2026 岁末海报）",
            isOn: Binding(
              get: { s.p.finish.posterGradient == true },
              set: { on in s.change { $0.finish.posterGradient = on } })
          )
          .font(.caption).controlSize(.small)

          if s.p.finish.posterGradient == true {
            HStack {
              Text("顶部色").font(.caption).foregroundStyle(.secondary)
              StudioColorPicker(
                "",
                selection: Binding(
                  get: { Color(hex: s.p.finish.posterTop ?? 0xff779d) },
                  set: { c in s.change { $0.finish.posterTop = c.hex } }),
                supportsOpacity: false
              ).labelsHidden()
              Spacer()
              Text("底部色").font(.caption).foregroundStyle(.secondary)
              StudioColorPicker(
                "",
                selection: Binding(
                  get: { Color(hex: s.p.finish.posterBottom ?? 0xffe25b) },
                  set: { c in s.change { $0.finish.posterBottom = c.hex } }),
                supportsOpacity: false
              ).labelsHidden()
            }
          }
        }
      }

      UniversalCanvasDecorations(s: s)
    }
    .padding(.horizontal, 12)
    .padding(.vertical, 10)
  }
}

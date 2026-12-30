import Core
import Rendering
import SwiftUI

/// 1:1 Demo-parity Mount inspector for Retro Film Contact Sheet (`Style.film`):
/// All 10 real-world 35mm film canisters (with 3D PBR / Classic 2D mode toggle),
/// 5 film styles (`kodak35`, `fuji120`, `slideMount`, `hasselblad`, `cinema35`),
/// 4 film stocks (`obsidian`, `warmSepia`, `softSlate`, `ivoryLight`),
/// single-roll, canister placement, leader tongue, sprockets, DX optical barcode, lightbox glow,
/// amber LED date imprint, Hasselblad grease pencil, `DemoTextStyleControl`, outer frame, atmosphere & stamp.
struct FilmMountPanel: View {
  @Environment(\.colorScheme) private var scheme
  @Bindable var s: Session

  private let filmStyles: [(index: Int, title: String, desc: String)] = [
    (0, "35mm 柯达经典卷", "经典 KS-1870 齿孔  帧号  DX 条码"),
    (1, "120 富士中画幅", "无齿孔宽幅负片  青绿片边编印"),
    (2, "反转片幻灯片框", "模压灯箱幻灯卡框  定位红点"),
    (3, "哈苏 6×6 印样", "正方形中画幅  左侧双 V 缺口  红铅笔圈选"),
    (4, "电影 35mm 胶卷", "宽幅电影负片  暖橘片边印记"),
  ]

  private let filmStocks: [(index: Int, label: String, hex: Int)] = [
    (0, "炭黑胶片", 0x1e1d1b),
    (1, "暖棕负片", 0x2f2620),
    (2, "青灰暗房", 0x273033),
    (3, "象牙明箱", 0xf5f2eb),
  ]

  private var isSlide: Bool { s.p.decor.film == 2 }
  private var stockIndex: Int { s.p.finish.filmStock ?? (isSlide ? 3 : 0) }

  var body: some View {
    VStack(spacing: 12) {
      if !isSlide {
        StudioCard {
          StudioSectionHeader(
            "胶卷暗盒",
            badge: s.p.decor.can ? FilmCanisterStudio.spec(s.p.decor.roll).name : "隐藏"
          ) {
            Button(s.p.decor.can ? "无暗盒" : "显示暗盒") {
              s.change { $0.decor.can.toggle() }
            }
            .buttonStyle(.plain)
            .font(.caption)
            .foregroundStyle(StudioTheme.accent(scheme))
          }

          InspectorGrid(columns: 2) {
            ForEach(FilmCanisterStudio.specs, id: \.index) { spec in
              let active = s.p.decor.can && s.p.decor.roll == spec.index
              Button {
                s.change { p in
                  p.decor.can = true
                  p.decor.roll = spec.index
                  let oldName = p.finish.rollName.trimmingCharacters(in: .whitespaces)
                  let isDefault = oldName.isEmpty || oldName == "YH"
                    || FilmCanisterStudio.specs.contains { $0.edgeLabel == oldName }
                  if isDefault { p.finish.rollName = spec.edgeLabel }
                }
              } label: {
                HStack(spacing: 7) {
                  VStack(spacing: 0) {
                    Color(hex: spec.swatches.2).frame(height: 5)
                    HStack(spacing: 0) {
                      Color(hex: spec.swatches.0)
                      Color(hex: spec.swatches.1).frame(width: 8)
                    }
                    Color(hex: spec.swatches.2).frame(height: 5)
                  }
                  .frame(width: 24, height: 34)
                  .clipShape(.rect(cornerRadius: 4))
                  .overlay(
                    RoundedRectangle(cornerRadius: 4)
                      .strokeBorder(Color.black.opacity(0.18), lineWidth: 0.6))

                  VStack(alignment: .leading, spacing: 1.5) {
                    Text(spec.brand)
                      .font(.system(size: 10.5, weight: .semibold))
                      .foregroundStyle(active ? StudioTheme.accent(scheme) : .primary)
                      .lineLimit(1)
                    Text(spec.name)
                      .font(.system(size: 9.5, weight: .medium))
                      .foregroundStyle(.secondary)
                      .lineLimit(1)
                    Text("ISO \(spec.iso)")
                      .font(.system(size: 8.5, design: .monospaced))
                      .foregroundStyle(.tertiary)
                  }
                  Spacer(minLength: 0)
                }
                .padding(.horizontal, 7)
                .padding(.vertical, 6)
                .background(
                  active ? StudioTheme.accentSoft(scheme) : StudioTheme.cardFill(scheme),
                  in: .rect(cornerRadius: 8))
                .choiceBorder(active, radius: 8)
              }
              .buttonStyle(.plain)
              .help(spec.desc)
            }
          }

          Toggle("3D 金属暗盒", isOn: s.binding(\.decor.depth))
            .font(.caption)
            .controlSize(.small)

          Divider().overlay(StudioTheme.divider(scheme))

          Toggle("整幅使用单卷胶片", isOn: s.binding(\.finish.singleRoll))
            .font(.caption)
            .controlSize(.small)

          if s.p.decor.can {
            StudioChoices(label: "暗盒位置", selection: s.binding(\.finish.canAtEnd),
              items: [(false, "左上角起卷"), (true, "右下角收卷")])
          }

          Toggle("保留 35mm 弧形片头", isOn: s.binding(\.finish.leader))
            .font(.caption)
            .controlSize(.small)
        }
      }

      StudioCard {
        StudioSectionHeader("胶卷款式与方向")
        VStack(spacing: 6) {
          ForEach(filmStyles, id: \.index) { st in
            StudioOptionCard(
              title: st.title,
              subtitle: st.desc,
              active: s.p.decor.film == st.index
            ) {
              Image(systemName: st.index == 2 ? "photo.artframe" : "film")
                .font(.system(size: 13))
                .foregroundStyle(s.p.decor.film == st.index ? StudioTheme.accent(scheme) : .secondary)
                .frame(width: 22)
            } action: {
              s.change { p in
                p.decor.film = st.index
                if st.index == 2 { p.finish.filmStock = 3 }
                else if st.index == 4 { p.finish.filmStock = 0 }
              }
            }
          }
        }

        if !isSlide {
          StudioChoices(label: "卷轴方向", selection: s.binding(\.decor.vertical),
            items: [(false, "横向"), (true, "纵向")])
        }
      }

      StudioCard {
        StudioSectionHeader("片基色调与灯箱")
        InspectorGrid(columns: 2) {
          ForEach(filmStocks, id: \.index) { st in
            let active = stockIndex == st.index
            Button {
              s.change { $0.finish.filmStock = st.index }
            } label: {
              HStack(spacing: 7) {
                StudioSwatch(hex: st.hex, selected: active)
                Text(st.label)
                  .font(.caption.weight(active ? .semibold : .medium))
                  .foregroundStyle(active ? StudioTheme.accent(scheme) : .primary)
                Spacer(minLength: 0)
              }
              .contentShape(.rect)
            }.buttonStyle(.plain)
          }
        }

        if !isSlide {
          StudioSlider(
            label: "片边宽度",
            value: Binding(
              get: { s.p.finish.rebateScale ?? 1.0 },
              set: { v in s.change { $0.finish.rebateScale = v } }),
            range: 0.8...1.55, reset: 1.0, format: { String(format: "%.0f%%", $0 * 100) })
          StudioSlider(
            label: "胶卷条间距", value: s.binding(\.gap), range: 0...0.06, reset: 0.007,
            format: { String(format: "%.2f%%", $0 * 100) })
          StudioSlider(
            label: "帧间距", value: Binding(get: { s.p.finish.filmFrameGap ?? 0.0025 },
              set: { value in s.change { $0.finish.filmFrameGap = value } }),
            range: 0...0.025, reset: 0.0025, format: { String(format: "%.2f%%", $0 * 100) })
          if s.p.decor.film == 0 || s.p.decor.film == 4 {
            Toggle("显示 KS-1870 齿孔", isOn: s.binding(\.decor.perforated))
              .font(.caption).controlSize(.small)
            if s.p.decor.perforated {
              StudioSlider(
                label: "齿孔尺寸",
                value: Binding(
                  get: { s.p.finish.perfScale ?? 1.0 },
                  set: { v in s.change { $0.finish.perfScale = v } }),
                range: 0.65...1.2, reset: 1.0, format: { String(format: "%.0f%%", $0 * 100) })
            }
          }
          Toggle("灯箱背光透射", isOn: s.binding(\.finish.filmGlow))
            .font(.caption).controlSize(.small)
          Toggle("逐格帧号（1A ▲）", isOn: s.binding(\.decor.numbers))
            .font(.caption).controlSize(.small)
          if s.p.decor.numbers {
            Stepper("起始帧号：\(s.p.decor.first)", value: s.binding(\.decor.first), in: 0...999)
              .font(.caption).controlSize(.small)
          }
          Toggle("DX 光学条码", isOn: s.binding(\.finish.dx))
            .font(.caption).controlSize(.small)
          Toggle("片边品牌编码", isOn: s.binding(\.decor.code))
            .font(.caption).controlSize(.small)
        } else {
          Toggle("片框刻字", isOn: s.binding(\.decor.code)).font(.caption).controlSize(.small)
          Toggle("编号与定位红点", isOn: s.binding(\.decor.numbers)).font(.caption).controlSize(.small)
        }

        Toggle("琥珀 LED 日期印记（'26 02 03）", isOn: s.binding(\.finish.date))
          .font(.caption).controlSize(.small)
        Toggle("附印相机型号", isOn: s.binding(\.finish.camera))
          .font(.caption).controlSize(.small)
        if s.p.decor.film == 3 {
          Toggle(
            "主角红铅笔圈选",
            isOn: Binding(
              get: { s.p.finish.heroGreasePencil ?? true },
              set: { v in s.change { $0.finish.heroGreasePencil = v } })
          ).font(.caption).controlSize(.small)
        }

        TextField("片边印记文字（如 KODAK GOLD 200）", text: s.binding(\.finish.rollName))
          .textFieldStyle(.roundedBorder).controlSize(.small)

        DemoTextStyleControl(title: "片边字体与样式", font: s.binding(\.font), collapsible: true)
      }

      UniversalCanvasDecorations(s: s)
    }
    .padding(12)
  }
}

struct UniversalCanvasDecorations: View {
  let s: Session
  var body: some View {
    CanvasFrameControls(s: s)
    AnnualSignatureControls(s: s)
  }
}

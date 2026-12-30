import Core
import Rendering
import SwiftUI

/// 1:1 Demo-parity Mount inspector for Tokyo Museum Gallery Exhibition Wall (`Style.gallery`):
/// Exhibition Masthead (venue/title/subtitle + `DemoTextStyleControl`), Museum Placards (`WallInfo`),
/// Wall style (`经典平墙` / `拱门展龛`), 6 Demo wall color swatches, all 7 Museum Frame Materials
/// (`oak`, `walnut`, `maple`, `champagne`, `matteBlack`, `walnutBrass`, `linenFloat`),
/// matboard color, rail width, mat width, overhead track spotlights, wainscot, and `UniversalCanvasDecorations`.
struct GalleryMountPanel: View {
  @Environment(\.colorScheme) private var scheme
  @Bindable var s: Session

  private var activeMaterial: Int { GalleryStudio.materialIndex(s.p) }

  var body: some View {
    VStack(spacing: 12) {
      StudioCard {
        StudioSlider(
          label: "画作间距",
          value: s.binding(\.gap),
          range: 0...0.28,
          reset: Project.galleryGap,
          format: { String(format: "%.1f%%", $0 * 100) })
      }

      StudioCard {
        StudioSectionHeader("展览题头与馆名") {
          Toggle("显示标题", isOn: s.binding(\.finish.showTitle))
            .labelsHidden()
            .toggleStyle(.switch)
            .controlSize(.mini)
        }
        if s.p.finish.showTitle {
          TextField("美术馆 / 展厅名称（如 TOKYO GALLERY）", text: s.binding(\.finish.venue))
            .textFieldStyle(.roundedBorder)
            .controlSize(.small)
          TextField("展览主标题（默认：光影展览）", text: s.binding(\.headline))
            .textFieldStyle(.roundedBorder)
            .controlSize(.small)
          TextField("副标题（留空则自动显示展品数量）", text: s.binding(\.subtitle))
            .textFieldStyle(.roundedBorder)
            .controlSize(.small)
          DemoTextStyleControl(
            title: "标题字体",
            font: s.binding(\.font),
            bold: s.binding(\.craft.bold),
            italic: s.binding(\.craft.italic),
            tracking: s.binding(\.craft.tracking),
            scale: s.binding(\.craft.letterScale),
            colorHex: s.binding(\.ink))
          Toggle("顶部挂画导轨", isOn: s.binding(\.decor.rail))
            .font(.caption)
            .controlSize(.small)
        }
      }

      // 2. Exhibition Placards (Demo `PhotoInfoControl` — reuses `WallInfo`!)
      StudioCard {
        StudioSectionHeader("展品铭牌") {
          Toggle("显示展品铭牌", isOn: s.binding(\.finish.labels))
            .labelsHidden()
            .toggleStyle(.switch)
            .controlSize(.mini)
        }
        Text("在照片下方显示选定的信息。")
          .font(.caption2)
          .foregroundStyle(.secondary)
      }
      if s.p.finish.labels {
        WallInfo(s: s)
      }

      // 3. Exhibition Wall & Architectural Lighting
      StudioCard {
        StudioSectionHeader("展厅墙面与建筑灯光")
        StudioChoices(
          label: "展墙造型", selection: s.binding(\.decor.niche),
          items: [(false, "经典平墙"), (true, "拱门展龛")], showsTitle: false)

        // 6 Demo gallery wall color swatches + custom picker
        HStack(spacing: 7) {
          ForEach(GalleryStudio.wallSwatches, id: \.self) { hex in
            let active = s.p.decor.paper == hex
            Button {
              s.change { p in
                p.decor.paper = hex
                if GalleryStudio.isDarkWall(hex) && p.ink == 0x2b2825 {
                  p.ink = 0xfaf4e9
                } else if !GalleryStudio.isDarkWall(hex) && p.ink == 0xfaf4e9 {
                  p.ink = 0x2b2825
                }
              }
            } label: {
              StudioSwatch(hex: hex, selected: active)
            }
            .buttonStyle(.plain)
          }
          Spacer()
          StudioColorPicker(
            "",
            selection: Binding(
              get: { Color(hex: s.p.decor.paper) },
              set: { c in s.change { $0.decor.paper = c.hex } }),
            supportsOpacity: false
          )
          .labelsHidden()
        }
        .padding(.vertical, 2)

        StudioSlider(
          label: "展厅顶部射灯数量",
          value: Binding(
            get: { Double(s.p.finish.lamps == 0 ? 4 : s.p.finish.lamps) },
            set: { v in s.change { $0.finish.lamps = Int(v.rounded()) } }),
          range: 1...8,
          reset: 4,
          format: { "\(Int($0.rounded())) 盏" })

        StudioSlider(
          label: "顶部射灯强度",
          value: s.binding(\.decor.lights),
          range: 0...1.0,
          reset: 0.45,
          format: { "\(Int(($0 * 100).rounded()))%" })

        Toggle("显示底部 45° 护墙板", isOn: s.binding(\.finish.wainscot))
          .font(.caption)
          .controlSize(.small)
      }

      // 4. Museum Frame Material (All 7 Demo `GALLERY_FRAME_MATERIALS`)
      StudioCard {
        StudioSectionHeader("博物馆画框材质", badge: GalleryStudio.materials[activeMaterial].label)
        InspectorGrid(columns: 2) {
          ForEach(GalleryStudio.materials, id: \.index) { spec in
            let active = activeMaterial == spec.index
            Button {
              s.change { $0.finish.galleryMaterial = spec.index }
            } label: {
              HStack(spacing: 8) {
                RoundedRectangle(cornerRadius: 4)
                  .fill(
                    LinearGradient(
                      colors: [Color(hex: spec.bevelHex), Color(hex: spec.outerHex), Color(hex: spec.innerHex)],
                      startPoint: .topLeading, endPoint: .bottomTrailing))
                  .frame(width: 22, height: 22)
                  .overlay(
                    RoundedRectangle(cornerRadius: 4)
                      .strokeBorder(Color(hex: spec.innerHex), lineWidth: 1.2))
                  .overlay(
                    RoundedRectangle(cornerRadius: 2)
                      .fill(Color(hex: spec.index == 6 ? 0xeae3d5 : 0xfaf7f1))
                      .padding(5))
                Text(spec.label)
                  .font(.caption.weight(active ? .semibold : .regular))
                  .foregroundStyle(active ? StudioTheme.accent(scheme) : .primary)
                  .lineLimit(1)
                Spacer(minLength: 0)
              }
              .padding(.horizontal, 8)
              .padding(.vertical, 6)
              .background(
                active ? StudioTheme.accentSoft(scheme) : StudioTheme.cardFill(scheme),
                in: RoundedRectangle(cornerRadius: 8))
              .choiceBorder(active, radius: 8)
            }
            .buttonStyle(.plain)
          }
        }

        HStack {
          Text("卡纸底色")
            .font(.caption)
            .foregroundStyle(.secondary)
          Spacer()
          HStack(spacing: 5) {
            ForEach([0xfaf7f1, 0xf2ece1, 0xeae3d5, 0x262422], id: \.self) { hex in
              let cur = s.p.finish.matColor ?? 0xfaf7f1
              Button {
                s.change { $0.finish.matColor = hex }
              } label: {
                StudioSwatch(hex: hex, selected: cur == hex)
              }
              .buttonStyle(.plain)
            }
            StudioColorPicker(
              "",
              selection: Binding(
                get: { Color(hex: s.p.finish.matColor ?? 0xfaf7f1) },
                set: { c in s.change { $0.finish.matColor = c.hex } }),
              supportsOpacity: false
            )
            .labelsHidden()
          }
        }
        .padding(.top, 2)

        StudioSlider(
          label: "框条宽度",
          value: Binding(
            get: { s.p.finish.railWidth ?? 1.0 },
            set: { v in s.change { $0.finish.railWidth = v } }),
          range: 0.4...1.4,
          reset: 1.0,
          format: { String(format: "%.2f×", $0) })

        StudioSlider(
          label: "卡纸留白宽度",
          value: s.binding(\.decor.frameSize),
          range: 0.4...2.0,
          reset: 1.0,
          format: { String(format: "%.2f×", $0) })


      }

      UniversalCanvasDecorations(s: s)
    }
    .padding(.horizontal, 12)
    .padding(.vertical, 10)
  }
}

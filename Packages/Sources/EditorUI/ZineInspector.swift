import Core
import Rendering
import SwiftUI

/// 1:1 Demo-parity Mount inspector for Japanese Editorial Travel Zine & Art-Book Spreads (`Style.book`):
/// All 7 spread modes (`侧栏`, `索引`, `横幅`, `分栏`, `跨页画册`, `灵动刊`, `诗意志`),
/// open-book spread overview controls (columns, top/bottom giant watermarks, quote,
/// vertical CJK titles, photo-sampled color dots), all 7 `ZINE_EDITION_PRESETS`,
/// masthead/chapter text & `DemoTextStyleControl`, paper & accent colors, and `UniversalCanvasDecorations`.
struct ZineMountPanel: View {
  @Environment(\.colorScheme) private var scheme
  @Bindable var s: Session

  private let classicSpreads: [(Int, String)] = [
    (0, "侧栏"), (1, "索引"), (2, "横幅"), (3, "分栏"),
  ]
  private let artbookSpreads: [(Int, String, String)] = [
    (4, "跨页画册", "书籍摊开矩阵"),
    (5, "灵动刊", "错落叠图画报"),
    (6, "诗意志", "非对称留白流"),
  ]

  private var currentEdition: ZineStudio.EditionSpec {
    ZineStudio.edition(s.p.decor.edition)
  }

  var body: some View {
    VStack(spacing: 12) {
      // 1. Spread Composition (Classic + Art-Book)
      StudioCard {
        StudioSectionHeader("跨页构图", badge: classicSpreads.first { $0.0 == s.p.decor.spread }?.1 ?? artbookSpreads.first { $0.0 == s.p.decor.spread }?.1)
        StudioChoices(
          label: "经典构图", selection: s.binding(\.decor.spread), items: classicSpreads,
          showsTitle: false)

        HStack(spacing: 6) {
          ForEach(artbookSpreads, id: \.0) { item in
            let active = s.p.decor.spread == item.0
            Button {
              s.change { p in
                p.decor.spread = item.0
                if item.0 == 4 {
                  p.finish.colorDots = true
                  p.finish.verticalTitle = true
                }
              }
            } label: {
              VStack(alignment: .leading, spacing: 2) {
                Text(item.1)
                  .font(.caption.weight(active ? .semibold : .medium))
                  .foregroundStyle(active ? StudioTheme.accent(scheme) : .primary)
                Text(item.2)
                  .font(.system(size: 9.5))
                  .foregroundStyle(.secondary)
                  .lineLimit(1)
              }
              .frame(maxWidth: .infinity, alignment: .leading)
              .padding(.horizontal, 7)
              .padding(.vertical, 6)
              .background(
                active ? StudioTheme.accentSoft(scheme) : StudioTheme.cardFill(scheme),
                in: RoundedRectangle(cornerRadius: 8))
              .choiceBorder(active, radius: 8)
            }
            .buttonStyle(.plain)
          }
        }

        if s.p.decor.spread == 3 {
          StudioSlider(
            label: "每章栏数",
            value: Binding(
              get: { Double(s.p.columns == 0 ? 3 : s.p.columns) },
              set: { v in s.change { $0.columns = Int(v.rounded()) } }),
            range: 1...8,
            reset: 3,
            format: { "\(Int($0.rounded())) 栏" })
        }

        CanvasMargin(s: s)

        StudioSlider(
          label: "图间距",
          value: s.binding(\.gap),
          range: 0...0.06,
          reset: 0.006,
          format: { String(format: "%.2f%%", $0 * 100) })
      }

      // 2. Open-Book Spread Showcase Controls (`decor.spread == 4`)
      if s.p.decor.spread == 4 {
        StudioCard {
          StudioSectionHeader("画册摊页总览设置")
          StudioSlider(
            label: "每行跨页数",
            value: Binding(
              get: { Double(s.p.finish.zineSpreadCols ?? 0) },
              set: { v in
                let iv = Int(v.rounded())
                s.change { $0.finish.zineSpreadCols = iv == 0 ? nil : iv }
              }),
            range: 0...5,
            reset: 0,
            format: { Int($0.rounded()) == 0 ? "自动" : "\(Int($0.rounded())) 册" })

          TextField("左上巨型背景字（如 世界尽头 / XIN JIANG）", text: s.binding(\.finish.watermark))
            .textFieldStyle(.roundedBorder)
            .controlSize(.small)

          TextField(
            "右下巨型背景字（如 冷酷仙境）",
            text: Binding(
              get: { s.p.finish.zineBottomWatermark ?? "" },
              set: { v in s.change(\Project.finish.zineBottomWatermark) { $0.finish.zineBottomWatermark = v } })
          )
          .textFieldStyle(.roundedBorder)
          .controlSize(.small)

          TextField("画册引言短句（留空用当前刊系默认）", text: s.binding(\.finish.quote))
            .textFieldStyle(.roundedBorder)
            .controlSize(.small)

          Toggle("竖排中文题字点缀", isOn: s.binding(\.finish.verticalTitle))
            .font(.caption).controlSize(.small)
          Toggle("画册色卡圆点装饰", isOn: s.binding(\.finish.colorDots))
            .font(.caption).controlSize(.small)
        }
      }

      // 3. All 7 Zine Edition Presets
      StudioCard {
        StudioSectionHeader("杂志刊系与主题色", badge: currentEdition.label)
        InspectorGrid(columns: 2) {
          ForEach(ZineStudio.editions, id: \.index) { ed in
            let active = s.p.decor.edition == ed.index
            Button {
              s.change { p in
                p.decor.edition = ed.index
                p.decor.paper = ed.bgHex
                p.ink = ed.inkHex
                p.finish.zineAccent = ed.accentHex
                if ed.index >= 3 {
                  p.finish.watermark = ed.defaultWatermark
                  p.finish.zineBottomWatermark = ed.defaultBottomWatermark
                  p.finish.quote = ed.defaultQuote
                }
              }
            } label: {
              HStack(spacing: 7) {
                StudioSwatch(colors: [ed.bgHex, ed.accentHex], selected: active)
                VStack(alignment: .leading, spacing: 1) {
                  Text(ed.label)
                    .font(.caption.weight(active ? .semibold : .medium))
                    .foregroundStyle(active ? StudioTheme.accent(scheme) : .primary)
                    .lineLimit(1)
                  Text(ed.jpLabel)
                    .font(.system(size: 9))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                }
                Spacer(minLength: 0)
              }
              .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .help(ed.desc)
          }
        }

        HStack {
          Text("纸张底色")
            .font(.caption).foregroundStyle(.secondary)
          Spacer()
          StudioColorPicker(
            "",
            selection: Binding(
              get: { Color(hex: s.p.decor.paper) },
              set: { c in s.change { $0.decor.paper = c.hex } }),
            supportsOpacity: false
          ).labelsHidden()

          Text("刊头印色")
            .font(.caption).foregroundStyle(.secondary).padding(.leading, 8)
          StudioColorPicker(
            "",
            selection: Binding(
              get: { Color(hex: s.p.finish.zineAccent ?? currentEdition.accentHex) },
              set: { c in s.change { $0.finish.zineAccent = c.hex } }),
            supportsOpacity: false
          ).labelsHidden()
        }
        .padding(.top, 2)
      }

      // 4. Masthead & Chapter Typography
      StudioCard {
        StudioSectionHeader("刊头与章节") {
          Toggle("显示标题", isOn: s.binding(\.finish.showTitle))
            .labelsHidden().toggleStyle(.switch).controlSize(.mini)
        }
        TextField(
          "顶栏刊名（留空用默认刊系与期号）",
          text: Binding(
            get: { s.p.finish.zineKicker ?? "" },
            set: { v in s.change(\Project.finish.zineKicker) { $0.finish.zineKicker = v } })
        ).textFieldStyle(.roundedBorder).controlSize(.small)

        HStack(spacing: 6) {
          TextField("期号 VOL. 01", text: s.binding(\.finish.issue))
            .textFieldStyle(.roundedBorder).controlSize(.small)
          TextField("章节单位 FRAMES", text: s.binding(\.finish.chapter))
            .textFieldStyle(.roundedBorder).controlSize(.small)
        }
        TextField("主标题", text: s.binding(\.headline))
          .textFieldStyle(.roundedBorder).controlSize(.small)
        TextField("英文副标题", text: s.binding(\.subtitle))
          .textFieldStyle(.roundedBorder).controlSize(.small)

        DemoTextStyleControl(
          title: "刊头字体",
          font: s.binding(\.font),
          bold: s.binding(\.craft.bold),
          italic: s.binding(\.craft.italic),
          tracking: s.binding(\.craft.tracking),
          scale: s.binding(\.craft.letterScale),
          colorHex: s.binding(\.ink))

        Toggle("按月份自动分章", isOn: s.binding(\.finish.chapterHeaders))
          .font(.caption).controlSize(.small)
      }

      UniversalCanvasDecorations(s: s)
    }
    .padding(.horizontal, 12)
    .padding(.vertical, 10)
  }
}

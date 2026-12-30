import Core
import Rendering
import SwiftUI

/// 1:1 Demo-parity Mount inspector for Japanese 12-Month Chronicle Calendar (`Style.calendar`):
/// Year kicker/title/subtitle + empty-month text + `DemoTextStyleControl`,
/// 4 curated color themes (`棉白`, `青灰`, `冬夜`, `陶土`), 3 editorial styles (`经典编年`, `画册月签`, `海报历`),
/// 3 card border modes (`无边框`, `极细眉线`, `和纸卡片`), toggles (year header, empty months,
/// traditional Chinese season names, photo counts), custom colors & spacing,
/// plus `UniversalCanvasDecorations`.
struct CalendarMountPanel: View {
  @Environment(\.colorScheme) private var scheme
  @Bindable var s: Session

  private let styleModes: [(Int, String)] = [(0, "经典编年"), (1, "画册月签"), (2, "海报历")]
  private let borderModes: [(Int, String)] = [(0, "无边框"), (1, "极细眉线"), (2, "和纸卡片")]

  private var activeTheme: CalendarStudio.ThemeSpec { CalendarStudio.theme(s.p.decor.theme) }

  var body: some View {
    VStack(spacing: 12) {
      // 1. Year Header & Typography
      StudioCard {
        StudioSectionHeader("年历题头") {
          Toggle("显示标题", isOn: s.binding(\.finish.showTitle))
            .labelsHidden().toggleStyle(.switch).controlSize(.mini)
        }
        TextField(
          "顶栏标语（默认：YOHAKU / ANNUAL CHRONICLE）",
          text: Binding(
            get: { s.p.finish.zineKicker ?? "" },
            set: { v in s.change(\Project.finish.zineKicker) { $0.finish.zineKicker = v } })
        ).textFieldStyle(.roundedBorder).controlSize(.small)

        TextField("年历主标题（默认：\(PrintDefaults.calendar)）", text: s.binding(\.headline))
          .textFieldStyle(.roundedBorder).controlSize(.small)
        TextField("英文副标题（默认：ANNUAL CHRONICLE）", text: s.binding(\.subtitle))
          .textFieldStyle(.roundedBorder).controlSize(.small)
        TextField("无照片月份占位文案（默认：余白  留白）", text: s.binding(\.finish.emptyMonth))
          .textFieldStyle(.roundedBorder).controlSize(.small)

        DemoTextStyleControl(
          title: "年历字体",
          font: s.binding(\.font),
          bold: s.binding(\.craft.bold),
          italic: s.binding(\.craft.italic),
          tracking: s.binding(\.craft.tracking),
          scale: s.binding(\.craft.letterScale),
          colorHex: s.binding(\.ink))
      }

      // 2. Style, Borders & Palette
      StudioCard {
        StudioSectionHeader("年历版式与主题配色", badge: activeTheme.label)

        StudioChoices(
          label: "年历版式风格",
          selection: Binding(
            get: { s.p.finish.calendarStyle ?? 0 },
            set: { value in s.change { $0.finish.calendarStyle = value } }),
          items: styleModes)
        StudioChoices(
          label: "月份格边框", selection: s.binding(\.finish.calendarFrame), items: borderModes)

        // 4 curated themes
        HStack(spacing: 6) {
          ForEach(CalendarStudio.themes, id: \.index) { th in
            let active = s.p.decor.theme == th.index
            Button {
              s.change { p in
                p.decor.theme = th.index
                p.decor.paper = th.bgHex
                p.ink = th.inkHex
                p.finish.calendarAccent = th.accentHex
              }
            } label: {
              VStack(spacing: 4) {
                StudioSwatch(colors: [th.bgHex, th.accentHex], selected: active)
                Text(th.label)
                  .font(.caption.weight(active ? .semibold : .regular))
                  .foregroundStyle(active ? StudioTheme.accent(scheme) : .primary)
              }
              .frame(maxWidth: .infinity)
              .contentShape(.rect)
            }
            .buttonStyle(.plain)
          }
        }
        .padding(.top, 2)

        HStack {
          Text("纸张底色").font(.caption).foregroundStyle(.secondary)
          Spacer()
          StudioColorPicker(
            "",
            selection: Binding(
              get: { Color(hex: s.p.decor.paper) },
              set: { c in
                s.change {
                  $0.decor.theme = 0
                  $0.decor.paper = c.hex
                }
              }),
            supportsOpacity: false
          ).labelsHidden()

          Text("主题印色").font(.caption).foregroundStyle(.secondary).padding(.leading, 8)
          StudioColorPicker(
            "",
            selection: Binding(
              get: { Color(hex: s.p.finish.calendarAccent ?? activeTheme.accentHex) },
              set: { c in s.change { $0.finish.calendarAccent = c.hex } }),
            supportsOpacity: false
          ).labelsHidden()
        }
        .padding(.top, 2)
      }

      // 3. Display Toggles & Spacing
      StudioCard {
        StudioSectionHeader("月份显示与留白")
        Toggle("保留空白月份", isOn: s.binding(\.decor.empty))
          .font(.caption).controlSize(.small)
        Toggle("使用传统月名", isOn: s.binding(\.decor.japanese))
          .font(.caption).controlSize(.small)
        Toggle("显示当月照片张数", isOn: s.binding(\.decor.counts))
          .font(.caption).controlSize(.small)

        StudioSlider(
          label: "月份格间距",
          value: s.binding(\.gap),
          range: 0...0.06,
          reset: 0.0065,
          format: { String(format: "%.2f%%", $0 * 100) })

        CanvasMargin(s: s)
      }

      UniversalCanvasDecorations(s: s)
    }
    .padding(.horizontal, 12)
    .padding(.vertical, 10)
  }
}

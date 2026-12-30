import Core
import SwiftUI

enum LightChoice: String, Choice {
  case none = "无"
  case foliage = "树影"
  case shoji = "纸窗"
  case window = "窗光"
  case blinds = "百叶"
  case prism = "棱镜"
  case evening = "金边"
}
enum WallPanel: String, CaseIterable, Identifiable {
  case wall = "展墙"
  case paper = "相纸"
  case fastener = "固定物"
  case lighting = "光与影"
  case map = "地图"
  case stickers = "贴纸"
  var id: Self { self }
}

extension WallPanel {
  var tab: Int {
    switch self {
    case .stickers: 3
    case .map: 4
    default: 1
    }
  }
}

struct InspectorNavigation: View {
  @Bindable var s: Session
  private static let sections = [(0, "排版"), (1, "装裱"), (2, "调色"), (5, "拆分")]
  private var primary: Binding<Int> {
    Binding(
      get: { [3, 4].contains(s.tab) ? 1 : s.tab },
      set: { s.tab = $0 == 1 ? s.wallPanel.tab : $0 })
  }
  private var panel: Binding<WallPanel> {
    Binding(
      get: { s.p.printedWall || s.tab != 1 || s.wallPanel == .lighting ? s.wallPanel : .paper },
      set: {
        s.wallPanel = $0
        s.tab = $0.tab
      })
  }
  var body: some View {
    VStack(spacing: 8) {
      StudioTabs(label: "检查器", selection: primary, items: Self.sections, navigation: true)
      if primary.wrappedValue == 1 {
        StudioTabs(
          label: "装裱分组", selection: panel,
          items: s.p.printedWall
            ? WallPanel.allCases.map { ($0, $0.rawValue) }
            : [(.paper, "材质"), (.lighting, "光与影"), (.map, "地图"), (.stickers, "贴纸")],
          navigation: true)
      }
      if s.tab == 3 && s.sticker != nil {
        HStack {
          Text("正在编辑贴纸").font(.caption).foregroundStyle(.secondary)
          Spacer()
          Button("取消选择") { s.sticker = nil }.controlSize(.small)
        }
      }
    }
    .padding(.horizontal, 12)
    .padding(.top, 10)
    .padding(.bottom, 6)
  }
}

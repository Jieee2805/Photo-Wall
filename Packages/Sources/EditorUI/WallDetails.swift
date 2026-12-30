import Core
import Rendering
import SwiftUI

struct CanvasFrameControls: View {
  let s: Session
  var body: some View {
    StudioAccordion(
      "画布外框",
      symbol: "rectangle.inset.filled",
      summary: s.p.craft.surround == .none ? "无" : s.p.craft.surround.rawValue,
      expanded: s.p.craft.surround != .none
    ) {
      MaterialGrid<Surround>(
        selected: { s.p.craft.surround == $0 },
        choose: { item in s.change { $0.craft.surround = item } }, sample: { .border($0) })
      if s.p.craft.surround != .none {
        StudioSlider(
          label: "外框宽度", value: s.binding(\.craft.rim), range: 0.015...0.14,
          reset: Project().craft.rim, format: { String(format: "%.1f%%", $0 * 100) })
        Toggle("法式经典双内线", isOn: s.binding(\.craft.keyline))
          .font(.caption)
          .controlSize(.small)
        TextField("底部展览铭文", text: s.binding(\.craft.footer))
          .textFieldStyle(.roundedBorder)
          .controlSize(.small)
      }
    }
  }
}

/// Wall outer frame, Polaroid/Postcard details, PhotoInfoControl (matching Screenshot 3!),
/// Corner Seal, and Annual Signature accordions.
struct WallDetails: View {
  let s: Session
  var body: some View {
    if s.wallPanel == .wall {
      CanvasFrameControls(s: s)
    } else {
      // Conditional Polaroid format & Postcard controls on `.paper` panel!
      let resolvedFrame = s.picked.flatMap { asset in
        s.scene.cards.first { $0.id == asset.id }?.frame
      }
      let hasInstant: Bool = {
        if !s.selection.isEmpty, let f = resolvedFrame { return f == .instant }
        return s.p.decor.frames.isEmpty
          ? s.p.decor.frame == .instant : s.p.decor.frames.contains(.instant)
      }()
      let hasPostcard: Bool = {
        if !s.selection.isEmpty, let f = resolvedFrame { return f == .post }
        return s.p.decor.frames.isEmpty
          ? s.p.decor.frame == .post : s.p.decor.frames.contains(.post)
      }()

      if hasInstant && s.p.aspect == 0 {
        StudioCard {
          StudioSectionHeader("拍立得画幅规格")
          StudioChoices(label: "拍立得规格", selection: s.binding(\.craft.instant),
            items: (s.p.wallLayoutVersion == 4 ? [(WallCraft.nativeInstant, "原生")] : [])
              + [(0, "迷你"), (1, "方形"), (2, "宽幅")], showsTitle: false)
        }
      }

      if hasPostcard {
        StudioAccordion(
          "旅途明信片邮戳与边饰",
          symbol: "envelope",
          summary: ["航空红蓝", "亚麻奶油", "复古双线"][max(0, min(2, s.p.craft.postcard))],
          expanded: true
        ) {
          options("边饰款式", s.binding(\.craft.postcard), ["航空红蓝", "亚麻奶油", "复古双线"])
          swatch("明信片卡纸", s.binding(\.craft.postPaper))
          Divider()
          Toggle("富士山木版邮票", isOn: s.binding(\.craft.showStamp))
            .font(.caption).controlSize(.small)
          if s.p.craft.showStamp {
            HStack(spacing: 8) {
              TextField("票面文字", text: s.binding(\.craft.stamp))
                .textFieldStyle(.roundedBorder).controlSize(.small)
              TextField("面值", text: s.binding(\.craft.postage))
                .textFieldStyle(.roundedBorder).controlSize(.small).frame(width: 68)
            }
          }
          Toggle("复古双环销印", isOn: s.binding(\.craft.showCancel))
            .font(.caption).controlSize(.small)
          if s.p.craft.showCancel {
            HStack(spacing: 6) {
              TextField("上印", text: s.binding(\.craft.top))
              TextField("中印", text: s.binding(\.craft.cancel))
              TextField("下印", text: s.binding(\.craft.bottom))
            }.textFieldStyle(.roundedBorder).controlSize(.small)
          }
          swatch("邮戳墨色", s.binding(\.craft.postInk))
          TypeChoices(value: s.binding(\.craft.stampFont))
        }
      }
    }
  }
}

/// Annual Signature accordion (moved to `展墙` panel where it belongs!).
struct AnnualSignatureControls: View {
  let s: Session
  private let styles = ["关闭", "素字", "底卡", "印章"]
  var body: some View {
    StudioAccordion(
      "年度落款与题签",
      symbol: "signature",
      summary: s.p.craft.signature == 0 ? "关闭" : "\(styles[min(3, s.p.craft.signature)])  \(s.p.craft.year)",
      expanded: s.p.craft.signature > 0
    ) {
      OptionGrid(
        labels: styles, columns: 4, selected: { s.p.craft.signature == $0 }
      ) { i in s.change { $0.craft.signature = i } }

      if s.p.craft.signature > 0 {
        OptionGrid(
          labels: ["上中", "中心", "右下", "下中", "左上"], columns: 5,
          selected: { s.p.craft.position == $0 }
        ) { i in s.change { $0.craft.position = i } }

        HStack(spacing: 8) {
          TextField("年度标题", text: s.binding(\.craft.year))
          TextField("副题", text: s.binding(\.craft.subhead))
        }.textFieldStyle(.roundedBorder).controlSize(.small)

        Toggle("显示作品统计（张数  月份）", isOn: s.binding(\.craft.statistics))
          .font(.caption).controlSize(.small)
        if s.p.craft.statistics {
          TextField("自定义统计文案（留空自动统计）", text: s.binding(\.craft.customStats))
            .textFieldStyle(.roundedBorder).controlSize(.small)
        }
        StudioSlider(
          label: "落款大小", value: s.binding(\.craft.signatureScale), range: 0.5...2.4,
          reset: Project().craft.signatureScale, format: { String(format: "%.0f%%", $0 * 100) })
        DemoTextStyleControl(
          title: "年度落款字体与样式",
          font: s.binding(\.craft.signatureFont),
          colorHex: s.binding(\.craft.signatureInk),
          collapsible: false)
      }
    }
  }
}

struct TypeChoices: View {
  @Binding var value: String
  var body: some View {
    DemoTextStyleControl(font: $value, collapsible: false)
  }
}

struct CornerSealControls: View {
  let s: Session
  var body: some View {
    StudioAccordion(
      "角落复古邮戳",
      symbol: "seal",
      summary: s.p.stock.seal ? "已开启" : "关闭",
      expanded: s.p.stock.seal
    ) {
      Toggle("在画布角落加盖复古旅行邮戳", isOn: s.binding(\.stock.seal))
        .font(.caption).controlSize(.small)
      if s.p.stock.seal {
        let corners = [0, 1, 2, 3, 4]
        OptionGrid(
          labels: ["右下", "左下", "右上", "左上", "对角"], columns: 5,
          selected: { corners[$0] == s.p.craft.sealCorner }
        ) { i in s.change { $0.craft.sealCorner = corners[i] } }
        StudioSlider(
          label: "距侧边", value: s.binding(\.craft.sealX), range: 0...0.48, reset: 0.015,
          format: { String(format: "%.1f%%", $0 * 100) })
        StudioSlider(
          label: "距上下边", value: s.binding(\.craft.sealY), range: 0...0.48, reset: 0.02,
          format: { String(format: "%.1f%%", $0 * 100) })
        StudioSlider(
          label: "印章尺寸", value: s.binding(\.craft.sealScale), range: 0.5...2, reset: 1,
          format: { String(format: "%.0f%%", $0 * 100) })
        HStack(spacing: 6) {
          TextField("顶栏", text: s.binding(\.craft.sealTitle))
          TextField("中心", text: s.binding(\.craft.sealMiddle), prompt: Text("拾光"))
          TextField("底栏", text: s.binding(\.craft.sealBottom), prompt: Text("YOHAKU"))
        }.textFieldStyle(.roundedBorder).controlSize(.small)
        swatch("邮戳印色", s.binding(\.craft.sealInk))
        TypeChoices(value: s.binding(\.craft.sealFont))
      }
    }
  }
}

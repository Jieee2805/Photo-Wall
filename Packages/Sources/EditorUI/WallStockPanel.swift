import Core
import SwiftUI

/// 1:1 port of Demo's `PhotoInfoControl` (User Screenshot 3!):
/// Rounded card with `显示信息项（可多选，不强制日期）` + `全部取消`, wrapping tag chips,
/// 5 full-width wireframe layout schematic cards, and collapsible `T 照片信息字体与样式 | 默认 ▸` footer!
struct WallInfo: View {
  @Environment(\.colorScheme) private var scheme
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  let s: Session
  @State private var showTypography = false

  private let chipOrder: [(ImprintField, String)] = [
    (.city, "地点"), (.author, "短句"), (.date, "日期"), (.time, "时刻"),
    (.camera, "相机"), (.lens, "镜头"), (.exposure, "参数"), (.gps, "坐标"),
    (.name, "文件名"), (.venue, "场馆"),
  ]

  // Exact index mapping matching PrintLayers.swift & Demo `PHOTO_INFO_LAYOUTS`:
  // 0: editorialSplit, 1: museumCard, 2: handwrittenNote, 3: filmSpec, 4: minimalStack
  private let layouts: [(index: Int, title: String, desc: String)] = [
    (0, "报刊双栏", "左叙事右坐标，上下双层舒展排布"),
    (1, "展馆铭牌", "经典美术馆多层题签，主副清晰"),
    (2, "手账落款", "温润诗意居中，日期参数轻落底角"),
    (3, "暗房参数栏", "细线分格排列，像徕卡/胶片档案条"),
    (4, "极简叠排", "轻盈居中双行，留白呼吸感充足"),
  ]

  private var typographySummary: String {
    let v = s.p.craft
    var tags: [String] = []
    if !v.titleFont.isEmpty && v.titleFont != "Georgia" {
      tags.append(DemoTextPreset.match(v.titleFont)?.label ?? LocalFontLibrary.displayLabel(for: v.titleFont))
    }
    if v.bold { tags.append("粗体") }
    if v.italic { tags.append("斜体") }
    if abs(v.letterScale - 1) > 0.04 { tags.append("\(Int((v.letterScale * 100).rounded()))%") }
    return tags.isEmpty ? "默认" : tags.joined(separator: "  ")
  }

  var body: some View {
    StudioCard {
      StudioSectionHeader("照片信息", badge: "可多选") {
        if !s.p.stock.fields.isEmpty {
          Button("全部取消") {
            s.change { $0.stock.fields = [] }
          }
          .buttonStyle(.plain)
          .font(.caption)
          .foregroundStyle(.secondary)
        }
      }

      // Multi-select wrapping chips
      FlowLayout(spacing: 6, rowSpacing: 6) {
        ForEach(chipOrder, id: \.0) { item in
          let active = s.p.stock.fields.contains(item.0)
          StudioChip(title: item.1, active: active) {
            s.change { p in
              if p.stock.fields.contains(item.0) {
                p.stock.fields.removeAll { $0 == item.0 }
              } else {
                p.stock.fields.append(item.0)
              }
            }
          }
        }
      }

      if s.p.stock.fields.contains(.author) {
        TextField("自定义短句 / 署名", text: s.binding(\.craft.author))
          .textFieldStyle(.roundedBorder)
          .controlSize(.small)
      }
      if s.p.stock.fields.contains(.venue) {
        TextField("展览场馆 / 地点", text: s.binding(\.craft.venue))
          .textFieldStyle(.roundedBorder)
          .controlSize(.small)
      }

      Text("信息排版样式（自动分层排布，不挤成一行）")
        .font(.caption2)
        .foregroundStyle(.secondary)
        .padding(.top, 2)

      VStack(spacing: 6) {
        ForEach(layouts, id: \.index) { item in
          StudioOptionCard(
            title: item.title,
            subtitle: item.desc,
            active: s.p.craft.imprint == item.index
          ) {
            ImprintWireframeGlyph(style: item.index, active: s.p.craft.imprint == item.index)
          } action: {
            s.change { $0.craft.imprint = item.index }
          }
        }
      }

      Divider().overlay(StudioTheme.divider(scheme)).padding(.top, 2)

      // Footer disclosure matching Screenshot 3: `T 照片信息字体与样式 | 默认 ▸`
      Button {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.16)) { showTypography.toggle() }
      } label: {
        HStack(spacing: 7) {
          Text("T")
            .font(.system(size: 13, weight: .semibold, design: .serif))
            .foregroundStyle(StudioTheme.accent(scheme))
            .frame(width: 16)
          Text("照片信息字体与样式")
            .font(.caption.weight(.medium))
            .foregroundStyle(.primary)
          Spacer()
          Text(typographySummary)
            .font(.caption2)
            .foregroundStyle(.secondary)
          Image(systemName: "chevron.right")
            .font(.system(size: 9.5, weight: .semibold))
            .foregroundStyle(.tertiary)
            .rotationEffect(.degrees(showTypography ? 90 : 0))
        }
        .padding(.vertical, 2)
        .contentShape(.rect)
      }
      .buttonStyle(.plain)

      if showTypography {
        VStack(alignment: .leading, spacing: 9) {
          DemoTextStyleControl(
            title: "主标题字体与样式",
            font: s.binding(\.craft.titleFont),
            bold: s.binding(\.craft.bold),
            italic: s.binding(\.craft.italic),
            tracking: s.binding(\.craft.tracking),
            scale: s.binding(\.craft.letterScale),
            colorHex: s.binding(\.ink),
            collapsible: false)
          Divider().overlay(StudioTheme.divider(scheme))
          Text("日期与器材字体").font(.caption2).foregroundStyle(.secondary)
          LocalFontPicker(value: s.binding(\.craft.infoFont), placeholder: "默认跟随主字体 / Menlo")
          FontWeightControl(name:s.binding(\.craft.infoFont))
        }
        .padding(.top, 4)
      }
    }
  }
}

/// Crisp wireframe schematic icons for the 5 PhotoInfo layout styles (matching Screenshot 3!).
private struct ImprintWireframeGlyph: View {
  @Environment(\.colorScheme) private var scheme
  let style: Int
  let active: Bool

  var body: some View {
    let primary = active ? StudioTheme.accent(scheme) : Color.primary.opacity(0.68)
    let muted = active ? StudioTheme.accent(scheme).opacity(0.42) : Color.primary.opacity(0.24)
    Canvas { ctx, size in
      let w = size.width
      let h = size.height
      func bar(_ x: CGFloat, _ y: CGFloat, _ bw: CGFloat, _ bh: CGFloat, _ col: Color) {
        ctx.fill(Path(roundedRect: CGRect(x: x, y: y, width: bw, height: bh), cornerRadius: bh * 0.5), with: .color(col))
      }
      switch style {
      case 0:  // 报刊双栏 (editorialSplit)
        bar(2, 5, w * 0.44, 2.2, primary)
        bar(w - 2 - w * 0.28, 5.4, w * 0.28, 1.6, muted)
        bar(2, 11, w * 0.34, 1.5, muted)
        bar(w - 2 - w * 0.34, 11, w * 0.34, 1.5, muted)
      case 1:  // 展馆铭牌 (museumCard)
        bar(3, 3.5, 1.8, h - 7, primary)
        bar(7.5, 4.5, w * 0.46, 2.2, primary)
        bar(7.5, 9.5, w * 0.58, 1.5, muted)
        bar(7.5, 13, w * 0.38, 1.4, muted)
      case 2:  // 手账落款 (handwrittenNote)
        bar(w * 0.22, 4.5, w * 0.56, 2.2, primary)
        bar(w * 0.41, 9.4, w * 0.18, 1.0, muted)
        bar(w * 0.26, 12.6, w * 0.48, 1.5, muted)
      case 3:  // 暗房参数栏 (filmSpec)
        bar(2, 3.5, w - 4, 1.0, muted)
        let colW = (w - 4) / 3
        for i in 0..<3 {
          let cx = 2 + CGFloat(i) * colW
          if i > 0 { bar(cx, 6.2, 0.8, 8.5, muted) }
          bar(cx + 2, 7.2, colW - 4.5, 1.2, muted)
          bar(cx + 2, 10.8, colW - 3.5, 2.0, primary)
        }
      default:  // 4: 极简叠排 (minimalStack)
        bar(w * 0.24, 5.5, w * 0.52, 2.2, primary)
        bar(w * 0.18, 11.2, w * 0.64, 1.5, muted)
      }
    }
    .frame(width: 28, height: 18)
  }
}

/// Washi tape palette & selected-photo override panel.
struct WallStockPanel: View {
  @Environment(\.colorScheme) private var scheme
  let s: Session
  private var placement: Binding<TapePlacement> {
    if s.selection.isEmpty { return s.binding(\.stock.placement) }
    return Binding(
      get: { s.picked.flatMap { s.p.edits[$0.id]?.placement } ?? s.p.stock.placement },
      set: { v in s.adjust { $0.placement = v } })
  }
  private var usesWashi: Bool {
    if !s.selection.isEmpty {
      if let id = s.picked?.id, let card = s.scene.cards.first(where: { $0.id == id }) {
        return card.pin == .washi
      }
      return true
    }
    return s.p.decor.pins.isEmpty ? s.p.decor.pin == .washi : s.p.decor.pins.contains(.washi)
  }

  var body: some View {
    if !s.selection.isEmpty {
      StudioCard {
        StudioSectionHeader("所选照片")
        if let a = s.picked {
          let e = s.p.edits[a.id]
          HStack(spacing: 8) {
            Text("相纸：\(e?.frame?.rawValue ?? "跟随整墙")").font(.caption).foregroundStyle(.secondary)
            Text("固定物：\(e?.pin?.rawValue ?? "跟随整墙")").font(.caption).foregroundStyle(.secondary)
          }
          if e?.paperSize != nil {
            Button("恢复自动纸张尺寸") { s.adjust { $0.paperSize = nil } }.controlSize(.small)
          }
        }
        Button("恢复整墙装裱与题字") {
          s.adjust {
            $0.frame = nil
            $0.pin = nil
            $0.caption = nil
            $0.tapeColor = nil
            $0.placement = nil
          }
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
      }
    }

    if s.wallPanel == .fastener && usesWashi {
      StudioCard {
        StudioSectionHeader(
          "和纸胶带配色",
          badge: s.selection.isEmpty ? "已选 \(s.p.stock.colors.count)/\(WallSettings.palette.count)" : nil
        ) {
          if s.selection.isEmpty && s.p.stock.colors.count < WallSettings.palette.count {
            Button("全选") {
              s.change { $0.stock.colors = WallSettings.palette }
            }
            .buttonStyle(.plain)
            .font(.caption)
            .foregroundStyle(StudioTheme.accent(scheme))
          }
        }

        // Rectangular washi strip swatches matching real Japanese masking tape!
        InspectorGrid(columns: 4) {
          ForEach(WallSettings.palette, id: \.self) { hex in
            let selected =
              s.selection.isEmpty
              ? s.p.stock.colors.contains(hex)
              : s.picked.flatMap { s.p.edits[$0.id]?.tapeColor } == hex
            Button {
              if !s.selection.isEmpty {
                s.adjust {
                  $0.tapeColor = hex
                  $0.pin = .washi
                }
              } else {
                s.change { p in
                  if selected {
                    p.stock.colors.removeAll { $0 == hex }
                  } else {
                    p.stock.colors.append(hex)
                  }
                }
              }
            } label: {
              StudioSwatch(hex: hex, selected: selected)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("和纸色 " + String(format: "#%06X", hex))
            .accessibilityValue(selected ? "已选" : "未选")
          }
        }

        if s.selection.isEmpty && s.p.stock.colors.isEmpty {
          swatch("自定和纸色", s.binding(\.decor.tint))
        }

        StudioChoices(label: "和纸贴法", selection: placement,
          items: TapePlacement.allCases.map { ($0, $0.rawValue) })
      }
    }
  }
}

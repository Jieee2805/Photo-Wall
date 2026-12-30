import Composition
import Core
import Export
import SwiftUI

/// Photo Wall Layout tab rebuilt 1:1 to Demo's ArrangementPicker (Screenshot 1)
/// and Resolution Calculation + Live Summary Card (Screenshot 2), adapted to Apple HIG.
struct CanvasControls: View {
  @Environment(\.colorScheme) private var scheme
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  let s: Session
  @State private var customEdgeOpen = false

  private let ratios = [
    (4, 3, "横版"), (3, 4, "竖版"), (1, 1, "正方"), (3, 2, "相机"), (2, 3, "海报"), (16, 9, "宽屏"),
    (9, 16, "手机"), (21, 9, "电影"), (1, 2, "长图"),
  ]
  private let pxPresets = [
    (4096, "4K (4096)"), (6144, "6K (6144)"), (8192, "8K (8192)"),
    (12000, "12K (12000)"), (16000, "16K (16000)"), (24000, "24K (24000)"),
  ]
  private let shortPresets = [
    (720, "720p"), (1080, "1080p"), (1440, "1440p"), (1800, "1800p"), (2160, "4K"),
  ]

  private var byPhoto: Binding<Bool> {
    Binding(
      get: { s.p.stock.targetShort != nil },
      set: { on in
        let current = Int(s.scene.longEdge.rounded())
        s.change { p in
          if !on { p.edge = max(1200, min(100000, current)) }
          p.stock.targetShort = on ? 1080 : nil
        }
      })
  }

  private func selectOrder(_ order: Order) {
    s.change {
      $0.order = order
      $0.stock.slots = []
      $0.photoSlots = [:]
    }
  }

  var body: some View {
    VStack(spacing: 12) {
      StudioCard {
        StudioSectionHeader("排列与叙事") {
          Button {
            s.reshuffle()
          } label: {
            Label("换一版", systemImage: "shuffle")
              .font(.caption.weight(.medium))
          }
          .buttonStyle(.bordered)
          .controlSize(.small)
        }

        if s.p.canResetCardTransforms {
          Button("还原本模板照片位置", systemImage: "arrow.uturn.backward") {
            s.change { $0.resetCardTransforms() }
          }
          .controlSize(.small)
          .help("还原未锁定照片的位置、大小、旋转和层级，保留取景与调色。可撤销。")
        }

        // Group 1: 秩序与随机 (2-column grid)
        Text("秩序与随机").font(.caption).foregroundStyle(.secondary)
        InspectorGrid(columns: 2) {
          StudioOptionCard(
            title: "时间顺序", active: s.p.order == .time, compact: true
          ) {
            ArrangementGlyph(order: .time)
          } action: { selectOrder(.time) }

          StudioOptionCard(
            title: "随机散排", active: s.p.order == .random, compact: true
          ) {
            ArrangementGlyph(order: .random)
          } action: { selectOrder(.random) }
        }

        // Group 2: 色彩流向 (2-column grid with flow/gradient pictograms)
        Text("色彩流向").font(.caption).foregroundStyle(.secondary).padding(.top, 2)
        let flowItems: [(Order, String)] = [
          (.clock, "四区色相顺时针"), (.horizontal, "横幅色彩渐层"),
          (.vertical, "纵向色阶 ↓"), (.down, "对角色阶 ↘"),
          (.up, "对角色阶 ↗"), (.orbit, "同心色环 ◎"),
          (.diagonal, "斜向晨昏光阶"), (.radial, "中心高光漫射"),
        ]
        InspectorGrid(columns: 2) {
          ForEach(flowItems, id: \.0) { item in
            StudioOptionCard(
              title: item.1, active: s.p.order == item.0, compact: true
            ) {
              ArrangementGlyph(order: item.0)
            } action: { selectOrder(item.0) }
          }
        }

        // Group 3: 四季叙事 (2 full-width cards with 2×2 seasonal glyph + subtitle)
        Text("四季叙事").font(.caption).foregroundStyle(.secondary).padding(.top, 2)
        VStack(spacing: 6) {
          StudioOptionCard(
            title: "四季色彩",
            subtitle: "冬春夏秋顺时针，同季按色相和明度衔接",
            active: s.p.order == .mix
          ) {
            ArrangementGlyph(order: .mix)
          } action: { selectOrder(.mix) }

          StudioOptionCard(
            title: "四季日期",
            subtitle: "从 12 月顺时针排到 11 月，同月按时间排序",
            active: s.p.order == .season
          ) {
            ArrangementGlyph(order: .season)
          } action: { selectOrder(.season) }
        }

        if s.p.order != .random {
          Divider().overlay(StudioTheme.divider(scheme))
          Toggle("反转排列与渐变方向", isOn: s.binding(\.reverse))
            .font(.caption)
            .controlSize(.small)
        }
      }

      if s.p.printedWall { WallDensityControls(s: s) }
      if s.p.style == .minimal { DigitControls(s: s) }

      StudioCard {
        StudioSectionHeader("画布与画幅")
        TextField("作品名称", text: s.binding(\.name))
          .textFieldStyle(.roundedBorder)
          .controlSize(.small)

        Text("画布比例").font(.caption).foregroundStyle(.secondary)
        OptionGrid(
          labels: ratios.map { "\($0.0):\($0.1) \($0.2)" },
          selected: { i in
            let r = ratios[i]
            return s.p.width * Double(r.1) == s.p.height * Double(r.0)
          }
        ) { i in
          let r = ratios[i]
          s.change {
            $0.width = Double(r.0)
            $0.height = Double(r.1)
          }
          s.fit()
        }.accessibilityLabel("画布比例")

        CanvasMargin(s: s)
        if !s.p.printedWall {
          if s.p.style != .calendar && s.p.style != .book && s.p.digitMinimum == 0 {
            HStack {
              Text(s.p.style == .film && s.p.decor.film != 2 ? "卷数" : "分栏")
                .font(.caption)
                .foregroundStyle(.secondary)
              Spacer()
              Stepper(
                s.p.columns == 0 ? "自动" : "\(s.p.columns)",
                value: s.binding(\.columns), in: 0...24
              )
              .controlSize(.small)
              .font(.caption.monospacedDigit())
            }
          }
        }

        let separateInstant = s.p.printedWall && s.p.aspect == 0
          && s.p.wallLayoutVersion == 4 && s.p.craft.instant != WallCraft.nativeInstant
        Text("单张照片画幅").font(.caption).foregroundStyle(.secondary)
        OptionGrid(
          labels: ["原生比例", "智能 3:4 / 4:3", "正方 1:1", "智能 2:3 / 3:2"], columns: 2,
          notes: [separateInstant ? "拍立得单独设定" : "保持原图画幅", "竖 3:4  横 4:3", "统一方形裁切", "经典胶片比例"],
          selected: { s.p.aspect == $0 }
        ) { i in
          s.change { project in
            project.aspect = i
            if i == 0 && project.style == .wall && project.wallLayoutVersion == 4 {
              if project.craft.instant != WallCraft.nativeInstant {
                project.craft.instant = WallCraft.nativeInstant
              }
            }
          }
        }
      }

      // === 3. Resolution Calculation + Live Summary Card (matches User Screenshot 2!) ===
      StudioCard {
        StudioSectionHeader("分辨率计算方式")
        StudioChoices(label: "分辨率计算方式", selection: byPhoto,
          items: [(true, "按单张清晰度"), (false, "按画布尺寸反推")], showsTitle: false)

        if let short = s.p.stock.targetShort {
          OptionGrid(
            labels: shortPresets.map(\.1), columns: 5,
            selected: { short == shortPresets[$0].0 }
          ) { i in
            s.change { $0.stock.targetShort = shortPresets[i].0 }
          }
          Text("以单张照片短边中位数 \(short) px 反推整画布，长边范围 2,400 – 100,000 px。")
            .font(.caption2)
            .foregroundStyle(.secondary)
        } else {
          OptionGrid(
            labels: pxPresets.map(\.1), columns: 2,
            selected: { s.p.edge == pxPresets[$0].0 }
          ) { i in
            customEdgeOpen = false
            s.change { $0.edge = pxPresets[i].0 }
          }
          let isCustom = !pxPresets.contains { $0.0 == s.p.edge }
          Button {
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.15)) {
              customEdgeOpen.toggle()
            }
          } label: {
            HStack {
              Text("自定义长边像素")
                .font(.caption.weight(isCustom ? .semibold : .medium))
                .foregroundStyle(isCustom ? StudioTheme.accent(scheme) : .primary)
              if isCustom {
                Text("\(s.p.edge) px")
                  .font(.caption2.monospacedDigit())
                  .foregroundStyle(StudioTheme.accent(scheme))
              }
            }
            .frame(maxWidth: .infinity, minHeight: 30)
            .background(
              isCustom ? StudioTheme.accentSoft(scheme) : StudioTheme.cardFill(scheme),
              in: .rect(cornerRadius: StudioTheme.controlRadius))
            .choiceBorder(isCustom)
          }
          .buttonStyle(.plain)

          if customEdgeOpen || isCustom {
            HStack(spacing: 8) {
              Text("长边像素").font(.caption).foregroundStyle(.secondary)
              TextField(
                "px",
                value: Binding(
                  get: { s.p.edge },
                  set: { v in s.change(\Project.edge) { $0.edge = max(1200, min(100000, v)) } }),
                format: .number.grouping(.never)
              )
              .textFieldStyle(.roundedBorder)
              .controlSize(.small)
              .frame(width: 96)
              Text("px").font(.caption).foregroundStyle(.secondary)
              Spacer()
            }
          }
        }

        ResolutionSummaryCard(s: s)
      }

    }
    .padding(12)
  }
}

private struct ResolutionSummaryCard: View {
  @Environment(\.colorScheme) private var scheme
  @AppStorage("exportQuality") private var quality = 0.92
  let s: Session

  private var settings: Options {
    var options = Options()
    options.quality = quality
    return options
  }

  var body: some View {
    let w = Int(s.scene.size.width.rounded())
    let h = Int(s.scene.size.height.rounded())
    let cards = s.scene.cards
    let sortedW = cards.map(\.box.width).sorted()
    let sortedH = cards.map(\.box.height).sorted()
    let medW = sortedW.isEmpty ? 0 : Int(sortedW[sortedW.count / 2].rounded())
    let medH = sortedH.isEmpty ? 0 : Int(sortedH[sortedH.count / 2].rounded())
    let shortMed = min(medW, medH)

    let tier: (label: String, tint: Color) = {
      if shortMed >= 1800 { return ("典藏 4K (≈\(shortMed)p)", StudioTheme.matchaOk(scheme)) }
      if shortMed >= 1350 { return ("大幅印刷 (≈\(shortMed)p)", StudioTheme.matchaOk(scheme)) }
      if shortMed >= 960 { return ("高清细节 (≈\(shortMed)p)", StudioTheme.accent(scheme)) }
      if shortMed >= 640 { return ("日常清晰 (≈\(shortMed)p)", StudioTheme.accent(scheme)) }
      return ("紧凑分享 (≈\(shortMed)p)", StudioTheme.accent(scheme))
    }()

    let estimate = DeliveryEstimate(settings,seconds:s.p.duration)
    let tiles = s.p.slices.tiles(s.scene.size)

    VStack(spacing: 8) {
      HStack {
        Text("预计输出尺寸").font(.caption).foregroundStyle(.secondary)
        Spacer()
        Text("\(w.formatted()) × \(h.formatted()) px")
          .font(.callout.monospacedDigit().weight(.semibold))
      }

      if shortMed > 0 {
        HStack {
          Text("单张等效清晰度").font(.caption).foregroundStyle(.secondary)
          Spacer()
          Text("\(medW) × \(medH) px")
            .font(.callout.monospacedDigit().weight(.medium))
            .foregroundStyle(StudioTheme.accent(scheme))
        }

        Text(tier.label)
          .font(.caption.monospacedDigit().weight(.medium))
          .foregroundStyle(tier.tint)
          .frame(maxWidth: .infinity)
          .padding(.vertical, 5.5)
          .background(tier.tint.opacity(0.11), in: .rect(cornerRadius: StudioTheme.controlRadius))
      }

      Divider().overlay(StudioTheme.divider(scheme))

      ForEach(Format.stillChoices) { format in
        let total = tiles.reduce(0) { $0 + estimate.megabytes(format,$1) }
        estimateCell(format.deliveryTitle, "约 " + DeliveryText.mb(total))
      }
      if tiles.contains(where: { !settings.fits(.gain,$0) }) {
        Text("单片超出导出预算，请增加拆分数量或降低画布分辨率。")
          .font(.caption2).foregroundStyle(StudioTheme.livePersimmon(scheme))
      }
    }
    .padding(10)
    .background(StudioTheme.cardSubtle(scheme), in: .rect(cornerRadius: 10))
    .overlay(
      RoundedRectangle(cornerRadius: 10)
        .strokeBorder(StudioTheme.hairline(scheme), lineWidth: 0.9))
  }

  private func estimateCell(_ label: String, _ value: String) -> some View {
    HStack(spacing: 4) {
      Text(label).font(.caption2).foregroundStyle(.secondary)
      Spacer(minLength: 2)
      Text(value).font(.caption2.monospacedDigit().weight(.semibold)).foregroundStyle(.primary)
    }
  }
}

/// Bespoke SwiftUI Canvas visual flow pictograms matching Demo's `ArrangementPicker` (Screenshot 1)!
private struct ArrangementGlyph: View {
  let order: Order

  var body: some View {
    let isSeason = order == .mix || order == .season
    Canvas { ctx, size in
      let w = size.width
      let h = size.height
      let rect = CGRect(origin: .zero, size: size)
      let rounded = Path(roundedRect: rect, cornerRadius: 5)

      switch order {
      case .mix, .season:
        // 2×2 four-season warm watercolor tiles (winter blue, spring rose, summer sage, autumn ochre)
        let gap: CGFloat = 1.5
        let cw = (w - gap) / 2
        let ch = (h - gap) / 2
        let cols: [(CGRect, Int)] = [
          (CGRect(x: 0, y: 0, width: cw, height: ch), 0xaec2ce),
          (CGRect(x: cw + gap, y: 0, width: cw, height: ch), 0xd8b2ac),
          (CGRect(x: 0, y: ch + gap, width: cw, height: ch), 0xd9b386),
          (CGRect(x: cw + gap, y: ch + gap, width: cw, height: ch), 0xb1c3a8),
        ]
        for (r, hex) in cols {
          ctx.fill(Path(roundedRect: r, cornerRadius: 2.2), with: .color(Color(hex: hex)))
        }
        // Subtle clockwise flow indicator dots
        var arrow = Path()
        arrow.move(to: CGPoint(x: w * 0.38, y: h * 0.25))
        arrow.addLine(to: CGPoint(x: w * 0.62, y: h * 0.25))
        arrow.move(to: CGPoint(x: w * 0.62, y: h * 0.75))
        arrow.addLine(to: CGPoint(x: w * 0.38, y: h * 0.75))
        ctx.stroke(arrow, with: .color(.black.opacity(0.45)), lineWidth: 1.0)

      case .clock:
        let grad = Gradient(colors: [
          Color(hex: 0xd8a8a0), Color(hex: 0xe6c89c), Color(hex: 0xb2c9b4), Color(hex: 0xa4bccb),
        ])
        ctx.fill(rounded, with: .linearGradient(grad, startPoint: .zero, endPoint: CGPoint(x: w, y: h)))
        var arc = Path()
        arc.addArc(
          center: CGPoint(x: w * 0.5, y: h * 0.5), radius: min(w, h) * 0.30,
          startAngle: .degrees(-60), endAngle: .degrees(220), clockwise: false)
        ctx.stroke(arc, with: .color(.black.opacity(0.55)), lineWidth: 1.2)

      case .horizontal:
        let grad = Gradient(colors: [Color(hex: 0xa4bccb), Color(hex: 0xd8b2ac), Color(hex: 0xe6c89c)])
        ctx.fill(rounded, with: .linearGradient(grad, startPoint: CGPoint(x: 0, y: h * 0.5), endPoint: CGPoint(x: w, y: h * 0.5)))
        drawArrow(&ctx, from: CGPoint(x: w * 0.22, y: h * 0.5), to: CGPoint(x: w * 0.78, y: h * 0.5))

      case .vertical:
        let grad = Gradient(colors: [Color(hex: 0xa4bccb), Color(hex: 0xd8b2ac), Color(hex: 0xe6c89c)])
        ctx.fill(rounded, with: .linearGradient(grad, startPoint: CGPoint(x: w * 0.5, y: 0), endPoint: CGPoint(x: w * 0.5, y: h)))
        drawArrow(&ctx, from: CGPoint(x: w * 0.5, y: h * 0.20), to: CGPoint(x: w * 0.5, y: h * 0.80))

      case .down:
        let grad = Gradient(colors: [Color(hex: 0x9ab0bd), Color(hex: 0xd9a888)])
        ctx.fill(rounded, with: .linearGradient(grad, startPoint: .zero, endPoint: CGPoint(x: w, y: h)))
        drawArrow(&ctx, from: CGPoint(x: w * 0.22, y: h * 0.22), to: CGPoint(x: w * 0.78, y: h * 0.78))

      case .up:
        let grad = Gradient(colors: [Color(hex: 0x9ab0bd), Color(hex: 0xe2c496)])
        ctx.fill(rounded, with: .linearGradient(grad, startPoint: CGPoint(x: 0, y: h), endPoint: CGPoint(x: w, y: 0)))
        drawArrow(&ctx, from: CGPoint(x: w * 0.22, y: h * 0.78), to: CGPoint(x: w * 0.78, y: h * 0.22))

      case .orbit:
        let grad = Gradient(colors: [Color(hex: 0xe4b8ac), Color(hex: 0xb0c8b8), Color(hex: 0x9cb4c4)])
        ctx.fill(
          rounded,
          with: .radialGradient(grad, center: CGPoint(x: w * 0.5, y: h * 0.5), startRadius: 1, endRadius: w * 0.6))
        ctx.stroke(
          Path(ellipseIn: CGRect(x: w * 0.34, y: h * 0.24, width: w * 0.32, height: h * 0.52)),
          with: .color(.black.opacity(0.45)), lineWidth: 1.0)

      case .diagonal:
        let grad = Gradient(colors: [Color(hex: 0x6f8294), Color(hex: 0xc29880), Color(hex: 0xe8c49a)])
        ctx.fill(rounded, with: .linearGradient(grad, startPoint: .zero, endPoint: CGPoint(x: w, y: h)))
        drawArrow(&ctx, from: CGPoint(x: w * 0.24, y: h * 0.24), to: CGPoint(x: w * 0.76, y: h * 0.76))

      case .radial:
        let grad = Gradient(colors: [Color(hex: 0xfffcf4), Color(hex: 0xaabcc6), Color(hex: 0x5c7080)])
        ctx.fill(
          rounded,
          with: .radialGradient(grad, center: CGPoint(x: w * 0.5, y: h * 0.5), startRadius: 1, endRadius: w * 0.62))
        ctx.stroke(
          Path(ellipseIn: CGRect(x: w * 0.36, y: h * 0.26, width: w * 0.28, height: h * 0.48)),
          with: .color(.black.opacity(0.45)), lineWidth: 1.0)

      case .time:
        ctx.fill(rounded, with: .color(Color(hex: 0xece7dd)))
        for row in 0..<3 {
          let y = h * (0.28 + CGFloat(row) * 0.22)
          let len = w * (row == 2 ? 0.54 : 0.72)
          var line = Path()
          line.move(to: CGPoint(x: w * 0.14, y: y))
          line.addLine(to: CGPoint(x: w * 0.14 + len, y: y))
          ctx.stroke(line, with: .color(Color(hex: 0x556870)), lineWidth: 1.8)
        }

      case .random:
        ctx.fill(rounded, with: .color(Color(hex: 0xefeae0)))
        let dots: [(CGFloat, CGFloat, Int)] = [
          (0.24, 0.34, 0x3b5868), (0.42, 0.62, 0xc26c4a), (0.60, 0.30, 0xd8a852),
          (0.76, 0.56, 0x547864), (0.55, 0.74, 0x847696),
        ]
        for (px, py, hex) in dots {
          let r: CGFloat = 2.0
          ctx.fill(
            Path(ellipseIn: CGRect(x: w * px - r, y: h * py - r, width: r * 2, height: r * 2)),
            with: .color(Color(hex: hex)))
        }
      }
    }
    .frame(width: isSeason ? 30 : 28, height: isSeason ? 24 : 18)
  }

  private func drawArrow(_ ctx: inout GraphicsContext, from a: CGPoint, to b: CGPoint) {
    let ang = atan2(b.y - a.y, b.x - a.x)
    let head: CGFloat = 3.5
    var p = Path()
    p.move(to: a)
    p.addLine(to: b)
    p.move(to: CGPoint(x: b.x - cos(ang - 0.6) * head, y: b.y - sin(ang - 0.6) * head))
    p.addLine(to: b)
    p.addLine(to: CGPoint(x: b.x - cos(ang + 0.6) * head, y: b.y - sin(ang + 0.6) * head))
    ctx.stroke(p, with: .color(.black.opacity(0.58)), lineWidth: 1.15)
  }
}

/// Percentages use the wall's original 3.2% inset as the common unit.
struct CanvasMargin: View {
  let s: Session
  var body: some View {
    StudioSlider(
      label: "画布外边距",
      value: Binding(
        get: { s.p.margin / Project.marginUnit },
        set: { value in s.change { $0.margin = value * Project.marginUnit } }),
      range: 0...max(3, s.p.margin / Project.marginUnit),
      reset: Project.defaultMargin / Project.marginUnit,
      format: { String(format: "%.0f%%", $0 * 100) })
  }
}

private struct WallDensityControls: View {
  let s: Session

  var body: some View {
    StudioCard {
      StudioSectionHeader("疏密与自然随机度")
      StudioSlider(
        label: s.p.gap < 0 ? "相片微重叠" : "相片留白间距",
        value: s.binding(\.gap),
        range: -0.3...0.65,
        reset: Project().gap,
        format: {
          $0 < 0 ? String(format: "重叠 %.0f%%", -$0 * 100) : String(format: "留白 %.0f%%", $0 * 100)
        }
      )
      StudioSlider(
        label: "倾斜旋转抖动", value: s.binding(\.jitter), range: 0...28, reset: Project().jitter,
        format: { String(format: "±%.1f°", $0) })
      StudioSlider(
        label: "纸张大小错落", value: s.binding(\.variance), range: 0...0.42, reset: Project().variance)
    }
  }
}

import Composition
import Core
import Rendering
import SwiftUI

struct Mount: View {
  @Environment(\.colorScheme) private var scheme
  @Bindable var s: Session

  private var papers: [Frame] { Frame.wallChoices }
  private var paperStocks: [Frame] { papers.filter { $0 != .wood && $0 != .metal } }
  private var rigidFrames: [Frame] { papers.filter { $0 == .wood || $0 == .metal } }

  private func surfaceSwatches(_ surface: Surface) -> [Int] {
    // 1:1 Demo SURFACE_PRESETS swatches
    switch surface {
    case .warm: [0xede6da, 0xe3dace, 0xd8d4cc, 0xf2ece2]
    case .sage: [0xcbd3c8, 0xc6d1d8, 0xc9c4ba, 0x545e5a]
    case .cork: [0xcfaf86, 0xc39f74, 0xd9be9a, 0xb59066]
    case .kraft: [0xd8c2a2, 0xceb38e, 0xe0ceb4, 0xc0a27e]
    case .washi: [0xf6f2ea, 0xfaf7f1, 0xefe8dc, 0xeceae3]
    case .linen: [0xe6e0d3, 0xdcd5c8, 0xd8dfe0, 0xe5dcd6]
    case .gallery: [0xf0ede7, 0xe7e4de, 0xdcdad5, 0x3a3835]
    case .cotton: [0xf6f5f0, 0xf0f2f4, 0xf4efe6, 0xeae7e0]
    }
  }

  private let paperTints = [0xfcf9f2, 0xffffff, 0xf4eee1, 0xebe3d3, 0xe3dcd0, 0x2a2927, 0x1d1d1c]

  private func pool<T: Choice>(
    _ list: WritableKeyPath<Decor, [T]>, _ single: WritableKeyPath<Decor, T>, _ items: [T]
  ) -> some View {
    let selected = s.p.decor[keyPath: list]
    return StudioChoices(
      label: "选择方式",
      selection: Binding(
        get: { selected.isEmpty ? 0 : Set(selected) == Set(items) ? 2 : 1 },
        set: { mode in
          s.change { p in
            let first = selected.first(where: items.contains) ?? p.decor[keyPath: single]
            p.decor[keyPath: single] = items.contains(first) ? first : items[0]
            p.decor[keyPath: list] = mode == 0 ? [] : mode == 1 ? [p.decor[keyPath: single]] : items
          }
        }),
      items: [(0, "单选"), (1, "多选"), (2, "随机")], showsTitle: false
    )
    .help("多选从选中的款式中分配，随机从全部款式中分配")
  }

  private var resolved: Card? {
    guard let id = s.picked?.id else { return nil }
    return s.scene.cards.first { $0.id == id }
  }
  private var wall: Bool { s.p.printedWall }
  private var minimal: Bool { s.p.finish.minimal && !s.p.decor.depth }

  private var activeFrameCount: Int {
    s.p.decor.frames.isEmpty ? 1 : s.p.decor.frames.count
  }
  private var activePinCount: Int {
    s.p.decor.pins.isEmpty ? 1 : s.p.decor.pins.count
  }

  private var hasImprintFrame: Bool {
    let candidates: Set<Frame> = [.instant, .art, .memo]
    if !s.selection.isEmpty, let f = resolved?.frame { return candidates.contains(f) }
    if s.p.decor.frames.isEmpty { return candidates.contains(s.p.decor.frame) }
    return s.p.decor.frames.contains { candidates.contains($0) }
  }

  var body: some View {
    if wall {
      VStack(spacing: 12) {
        if s.wallPanel == .wall { wallPanelBody }
        if s.wallPanel == .paper { paperPanelBody }
        if s.wallPanel == .fastener { fastenerPanelBody }
        if s.wallPanel == .lighting { lightingPanelBody }
      }
      .padding(12)
    } else if s.wallPanel == .lighting {
      atmospherePanel.padding(12)
    } else {
      switch s.p.style {
      case .film: FilmMountPanel(s: s)
      case .gallery: GalleryMountPanel(s: s)
      case .book: ZineMountPanel(s: s)
      case .calendar: CalendarMountPanel(s: s)
      case .minimal: MinimalMountPanel(s: s)
      case .wall: legacyBody
      }
    }
  }

  // MARK: - 1. 展墙 (Wall Panel)

  @ViewBuilder private var wallPanelBody: some View {
    StudioCard {
      StudioSectionHeader("陈列方式")
      StudioChoices(
        label: "陈列方式", selection: s.binding(\.decor.mount),
        items: [(0, "普通墙"), (1, "麻绳"), (2, "编辑板")], showsTitle: false)

      if s.p.decor.mount == 2 {
        Divider().overlay(StudioTheme.divider(scheme))
        VStack(alignment: .leading, spacing: 8) {
          Text("手账编辑板点缀").font(.caption.weight(.semibold)).foregroundStyle(
            StudioTheme.accent(scheme))
          HStack(spacing: 6) {
            StudioChip(title: "撕边语录卡", active: s.p.craft.scrap, compact: true) {
              s.change { $0.craft.scrap.toggle() }
            }
            StudioChip(title: "压花干花标本", active: s.p.finish.botanical, compact: true) {
              s.change { $0.finish.botanical.toggle() }
            }
            Spacer()
          }
          if s.p.craft.scrap {
            TextField("撕边语录文案（可换行）", text: s.binding(\.finish.quote))
              .textFieldStyle(.roundedBorder)
              .controlSize(.small)
          }
          TextField("手写标签（如 #moments）", text: s.binding(\.craft.tag))
            .textFieldStyle(.roundedBorder)
            .controlSize(.small)
        }
      }
    }

    StudioCard {
      StudioSectionHeader("墙面材质与底色")
      StudioChoices(
        label: "墙纸来源",
        selection: Binding(
          get: { s.p.decor.background == nil ? 0 : 1 },
          set: { mode in
            if mode == 1 {
              s.presentImport(.background)
            } else {
              s.clearWallpaper()
            }
          }), items: [(0, "拟物墙纸"), (1, "背景照片")], showsTitle: false)

      if s.p.decor.background == nil {
        MaterialGrid<Surface>(
          selected: { s.p.decor.surface == $0 },
          choose: { item in s.change { $0.decor.surface = item } }, sample: { .surface($0) },
          columns: 2)

        let surface = s.p.decor.surface
        let tintBinding =
          surface == .linen
          ? s.binding(\.stock.linen)
          : Binding(
            get: { s.p.craft.tint[surface] ?? surface.color },
            set: { v in s.change { $0.craft.tint[surface] = v } })

        VStack(alignment: .leading, spacing: 6) {
          HStack {
            Text(surface == .linen ? "亚麻底色" : "墙面染色").font(.caption).foregroundStyle(.secondary)
            Spacer()
            StudioColorPicker(
              "",
              selection: Binding(
                get: { Color(hex: tintBinding.wrappedValue) },
                set: { c in tintBinding.wrappedValue = c.hex }), supportsOpacity: false
            ).labelsHidden()
          }
          HStack(spacing: 6) {
            ForEach(surfaceSwatches(surface), id: \.self) { hex in
              let active = tintBinding.wrappedValue == hex
              Button {
                tintBinding.wrappedValue = hex
              } label: {
                StudioSwatch(hex: hex, selected: active)
              }.buttonStyle(.plain)
            }
          }
        }

        StudioSlider(
          label: "墙面肌理强度", value: s.binding(\.decor.texture), range: 0...1, reset: 0.85)
        StudioSlider(
          label: "四周微暗角", value: s.binding(\.stock.vignette), range: 0...1,
          reset: Project().stock.vignette)
      } else {
        if let bgId = s.p.decor.background, let bgAsset = s.p.assets.first(where: { $0.id == bgId })
        {
          HStack(spacing: 8) {
            Thumb(url: s.sources[bgId]?.preview, key: s.sources[bgId]?.previewKey)
              .frame(width: 44, height: 34)
              .clipShape(.rect(cornerRadius: 6))
            Text(bgAsset.name).font(.caption).lineLimit(1).truncationMode(.middle)
            Spacer()
            Button("更换") { s.presentImport(.background) }.controlSize(.small)
            Button("移除") { s.clearWallpaper() }.controlSize(.small)
          }
        }
        StudioSlider(
          label: "背景图混合度", value: s.binding(\.decor.mix), range: 0...1, reset: Project().decor.mix)
      }
    }

    WallDetails(s: s)
    CornerSealControls(s: s)
    AnnualSignatureControls(s: s)
  }

  // MARK: - 2. 相纸 (Paper Panel)

  @ViewBuilder private var paperPanelBody: some View {
    if !s.selection.isEmpty { WallStockPanel(s: s) }

    StudioCard {
      StudioSectionHeader(
        s.selection.isEmpty ? "相纸与画框" : "所选照片的相纸",
        badge: s.selection.isEmpty && activeFrameCount > 1 ? "已选 \(activeFrameCount) 款" : nil
      ) {
        if s.selection.isEmpty && !s.p.decor.frames.isEmpty {
          Button("重新分配") { s.reshuffle() }
            .buttonStyle(.plain)
            .font(.caption)
            .foregroundStyle(StudioTheme.accent(scheme))
        }
      }

      if s.selection.isEmpty { pool(\.frames, \.frame, papers) }

      MaterialGrid<Frame>(
        selected: { f in
          if !s.selection.isEmpty { return resolved?.frame == f }
          return s.p.decor.frames.isEmpty ? s.p.decor.frame == f : s.p.decor.frames.contains(f)
        },
        choose: s.chooseFrame,
        sample: { .paper($0, minimal, s.p.decor.depth) },
        items: paperStocks,
        badge: { [Frame.instant, .art, .memo].contains($0) ? "印字" : nil }
      )

      Divider().overlay(StudioTheme.divider(scheme))
      Text("实体画框").font(.caption.weight(.medium)).foregroundStyle(.secondary)
      MaterialGrid<Frame>(
        selected: { f in
          if !s.selection.isEmpty { return resolved?.frame == f }
          return s.p.decor.frames.isEmpty ? s.p.decor.frame == f : s.p.decor.frames.contains(f)
        },
        choose: s.chooseFrame,
        sample: { .paper($0, minimal, s.p.decor.depth) },
        columns: 2,
        items: rigidFrames
      )

      Divider().overlay(StudioTheme.divider(scheme))

      StudioSlider(
        label: "相纸边宽", value: s.binding(\.decor.frameSize), range: 0.15...1.8,
        reset: Project().decor.frameSize, format: { String(format: "%.0f%%", $0 * 100) })

      // Curated 7-dot paper tint palette + custom picker
      VStack(alignment: .leading, spacing: 6) {
        HStack {
          Text("相纸底色").font(.caption).foregroundStyle(.secondary)
          Spacer()
          StudioColorPicker(
            "",
            selection: Binding(
              get: { Color(hex: s.p.stock.border) },
              set: { c in s.change { $0.stock.border = c.hex } }), supportsOpacity: false
          ).labelsHidden()
        }
        HStack(spacing: 6) {
          ForEach(paperTints, id: \.self) { hex in
            let active = s.p.stock.border == hex
            Button {
              s.change { $0.stock.border = hex }
            } label: {
              StudioSwatch(hex: hex, selected: active)
            }.buttonStyle(.plain)
          }
        }
      }

    }

    // Conditional Polaroid format & Postcard controls
    WallDetails(s: s)

    // PhotoInfoControl (Screenshot 3!) — shown prominently when imprint-capable paper is active,
    // or tucked cleanly in a collapsible accordion otherwise so it never clutters non-imprint walls.
    if hasImprintFrame {
      WallInfo(s: s)
    } else {
      StudioAccordion("相纸底部信息排印", symbol: "text.alignleft", summary: "限支持印字的相纸") {
        WallInfo(s: s)
      }
    }
  }

  // MARK: - 3. 固定物 (Fastener Panel)

  @ViewBuilder private var fastenerPanelBody: some View {
    StudioCard {
      StudioSectionHeader(
        s.selection.isEmpty ? "固定物" : "所选照片的固定物",
        badge: s.selection.isEmpty && activePinCount > 1 ? "已选 \(activePinCount) 款" : nil
      ) {
        if s.selection.isEmpty && activePinCount > 1 {
          Button("重新分配") { s.reshuffle() }
            .buttonStyle(.plain).font(.callout).foregroundStyle(StudioTheme.accent(scheme))
        }
      }
      if s.selection.isEmpty { pool(\.pins, \.pin, Pin.allCases) }
      MaterialGrid<Pin>(
        selected: { pin in
          if !s.selection.isEmpty { return resolved?.pin == pin }
          return s.p.decor.pins.isEmpty ? s.p.decor.pin == pin : s.p.decor.pins.contains(pin)
        }, choose: s.choosePin, sample: { .pin($0, minimal, s.p.decor.depth) })
    }

    if s.p.decor.mount != 1 {
      StudioCard {
        StudioSectionHeader("固定位置")
        StudioChoices(
          label: "固定位置", selection: s.binding(\.finish.fastening),
          items: [(0, "居中"), (1, "左侧"), (2, "右侧"), (3, "成对"), (4, "错落")],
          showsTitle: false)
      }
    }
    WallStockPanel(s: s)
  }

  // MARK: - 4. 光与影 (Lighting Panel)

  @ViewBuilder private var lightingPanelBody: some View {
    StudioCard {
      StudioSectionHeader("纸张阴影与立体感") {
        Button("还原") {
          let def = Project()
          s.change {
            $0.decor.light = def.decor.light
            $0.decor.shadow = def.decor.shadow
            $0.decor.softness = def.decor.softness
            $0.decor.lift = def.decor.lift
            $0.stock.warmth = def.stock.warmth
          }
        }
        .buttonStyle(.plain)
        .font(.caption)
        .foregroundStyle(.secondary)
      }

      StudioSlider(
        label: "主光方向", value: s.binding(\.decor.light), range: 0...360,
        reset: Project().decor.light, format: { String(format: "%.0f°", $0) })
      StudioSlider(
        label: "阴影深度", value: s.binding(\.decor.shadow), range: 0...1,
        reset: Project().decor.shadow)
      StudioSlider(
        label: "阴影柔化", value: s.binding(\.decor.softness), range: 0...1,
        reset: Project().decor.softness)
      StudioSlider(
        label: "纸张悬空高度", value: s.binding(\.decor.lift), range: 0...1,
        reset: Project().decor.lift)
      StudioSlider(
        label: "阴影暖度", value: s.binding(\.stock.warmth), range: 0...1,
        reset: Project().stock.warmth)
    }

    atmospherePanel
  }

  private var atmospherePanel: some View {
    StudioCard {
      StudioSectionHeader(
        "自然光影滤镜",
        badge: s.p.decor.atmosphere == 0
          ? "关闭" : LightChoice.allCases[min(6, s.p.decor.atmosphere)].rawValue
      )
      MaterialGrid<LightChoice>(
        selected: { s.p.decor.atmosphere == $0.index },
        choose: { item in s.change { $0.decor.atmosphere = item.index } },
        sample: { .light($0.index) })

      if s.p.decor.atmosphere > 0 {
        Divider().overlay(StudioTheme.divider(scheme))
        StudioSlider(
          label: "光影强度", value: s.binding(\.decor.strength), range: 0...1,
          reset: Project().decor.strength)
        StudioSlider(
          label: "投射角度", value: s.binding(\.craft.direction), range: 0...360,
          reset: Project().craft.direction, format: { String(format: "%.0f°", $0) })
        StudioSlider(
          label: "光学柔焦", value: s.binding(\.craft.diffusion), range: 0...1,
          reset: Project().craft.diffusion)
        StudioSlider(
          label: "阳光色温", value: s.binding(\.craft.warmth), range: 0...1,
          reset: Project().craft.warmth)
        StudioSlider(
          label: "光影胶片颗粒", value: s.binding(\.craft.grain), range: 0...1,
          reset: Project().craft.grain)
      }
    }
  }

  // MARK: - Legacy Non-Photo-Wall Body (Preserved Untouched)

  @ViewBuilder private var legacyBody: some View {
    Section("背景") {
      swatch("底色", s.binding(\.decor.paper))
      Button("选择背景图片…") { s.presentImport(.background) }
      if s.p.decor.background != nil {
        slider("混合", s.binding(\.decor.mix), 0...1, reset: Project().decor.mix)
        Button("移除背景") { s.clearWallpaper() }
      } else {
        slider("纹理", s.binding(\.decor.texture), 0...1, reset: 0.85)
      }
      slider("外边线", s.binding(\.decor.border), 0...0.08, reset: Project().decor.border)
    }
    Section(s.selection.isEmpty ? "画框与相纸" : "所选照片的相纸") {
      MaterialGrid<Frame>(
        selected: { f in
          if !s.selection.isEmpty { return resolved?.frame == f }
          return s.p.decor.frames.isEmpty ? s.p.decor.frame == f : s.p.decor.frames.contains(f)
        }, choose: s.chooseFrame, sample: { .paper($0, minimal, s.p.decor.depth) },
        items: Frame.allCases)
      slider("相纸边宽", s.binding(\.decor.frameSize), 0.15...1.8, reset: Project().decor.frameSize)
    }
    Section(s.selection.isEmpty ? "固定物" : "所选照片的固定物") {
      MaterialGrid<Pin>(
        selected: { pin in
          if !s.selection.isEmpty { return resolved?.pin == pin }
          return s.p.decor.pins.isEmpty ? s.p.decor.pin == pin : s.p.decor.pins.contains(pin)
        }, choose: s.choosePin, sample: { .pin($0, minimal, s.p.decor.depth) })
      swatch("固定物颜色", s.binding(\.decor.tint))
    }
    Section("光与影") {
      slider("方向", s.binding(\.decor.light), 0...360, reset: Project().decor.light)
      slider("阴影", s.binding(\.decor.shadow), 0...1, reset: Project().decor.shadow)
      slider("柔化", s.binding(\.decor.softness), 0...1, reset: Project().decor.softness)
      slider("高度", s.binding(\.decor.lift), 0...1, reset: Project().decor.lift)
      MaterialGrid<LightChoice>(
        selected: { s.p.decor.atmosphere == $0.index },
        choose: { item in s.change { $0.decor.atmosphere = item.index } },
        sample: { .light($0.index) })
      if s.p.decor.atmosphere > 0 {
        slider("强度", s.binding(\.decor.strength), 0...1, reset: Project().decor.strength)
      }
    }
  }
}

extension Session {
  func clearWallpaper() {
    change { p in
      if let id = p.decor.background { p.assets.removeAll { $0.id == id } }
      p.decor.background = nil
    }
  }
}

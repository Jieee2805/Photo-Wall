import Core
import Rendering
import SwiftUI

/// Rebuilt Photo Wall Travel Atlas Inspector organized into 5 clean cards/accordions
/// with 2-tone Water/Land theme swatches, compact toggle pills, and quick aspect/pan resets.
struct WallAtlasPanel: View {
  @Environment(\.colorScheme) private var scheme
  let s: Session
  private var map: Cartography { s.p.atlas.cartography }

  private let themes: [(name: String, sea: Int, land: Int)] = [
    ("青玉", 0xbdd5d1, 0xe6e7d6),
    ("墨色", 0xced6db, 0xf3f2ed),
    ("砂纸", 0xdbccb1, 0xf5ebd4),
    ("夜色", 0x203848, 0x475f68),
  ]

  var body: some View {
    VStack(spacing: 12) {
      StudioCard {
        HStack {
          Label("旅行足迹", systemImage: "map")
            .font(.subheadline.weight(.medium))
          Spacer()
          Toggle(
            "显示旅行足迹",
            isOn: Binding(
              get: { s.p.atlas.shown },
              set: { shown in
                s.pickingPlace = false
                s.change { $0.atlas.shown = shown }
              })
          )
          .labelsHidden()
          .toggleStyle(.switch)
          .controlSize(.small)
        }
        if !s.p.atlas.shown {
          Text("使用照片中的 GPS 信息离线绘制地图。")
            .font(.caption2)
            .foregroundStyle(.secondary)
        }
      }

      if s.p.atlas.shown {
        // 1. Style, Theme & Basemap
        StudioCard {
          StudioSectionHeader("地图样式")
          MaterialGrid<MapLook>(
            selected: { s.p.atlas.cartography.look == $0 },
            choose: { look in s.change { $0.atlas.cartography.look = look } },
            sample: { .map($0) },
            columns: 2)

          // Two-tone Water / Land theme chips
          Text("地图配色").font(.caption).foregroundStyle(.secondary)
          InspectorGrid(columns: 4) {
            ForEach(themes.indices, id: \.self) { i in
              let item = themes[i]
              let active = s.p.atlas.theme == i
              Button {
                s.change { $0.atlas.theme = i }
              } label: {
                VStack(spacing: 4) {
                  StudioSwatch(colors: [item.sea, item.land], selected: active)
                  Text(item.name)
                    .font(.caption2.weight(active ? .semibold : .regular))
                    .foregroundStyle(active ? StudioTheme.accent(scheme) : .primary)
                }
                .frame(maxWidth: .infinity)
              }.buttonStyle(.plain)
            }
          }

          AtlasModeRow(
            title: "底图图层", value: s.binding(\.atlas.base), titles: ["行政区", "街区", "极简", "地形", "线描"])
          AtlasModeRow(
            title: "足迹样式", value: s.binding(\.atlas.mode), titles: ["轨迹线", "打点", "热力图", "城市", "棉线"])
        }

        // 2. Route, Pins & Clustering
        StudioAccordion(
          "足迹与 3D 图钉",
          symbol: "mappin.and.ellipse",
          summary: map.pins ? ["黄铜钉", "朱漆钉", "雾银钉", "白瓷", "榉木", "琉璃"][min(5, map.marker)] : "平面圆点",
          expanded: true
        ) {
          StudioChoices(label: "足迹归组", selection: s.binding(\.atlas.cartography.group),
            items: [(true, "按城市"), (false, "按照片")])

          swatch("足迹与连线色", s.binding(\.atlas.cartography.thread))
          if [0, 4].contains(s.p.atlas.mode) {
            StudioSlider(
              label: s.p.atlas.mode == 4 ? "棉线粗细" : "路线线宽",
              value: s.binding(\.atlas.cartography.threadWidth), range: 0.25...4, reset: 1,
              format: { String(format: "%.1f×", $0) })
          }
          StudioSlider(
            label: s.p.atlas.mode == 2 ? "热区半径" : "标记大小",
            value: Binding(
              get: { map.pointScale ?? 1 },
              set: { v in s.change { $0.atlas.cartography.pointScale = v } }),
            range: 0.4...2, reset: 1, format: { String(format: "%.0f%%", $0 * 100) })

          if s.p.atlas.mode != 2 {
            Toggle("立体实体图钉", isOn: s.binding(\.atlas.cartography.pins))
              .font(.caption).controlSize(.small)
            if map.pins {
              options(
                "图钉材质", s.binding(\.atlas.cartography.marker),
                ["黄铜钉", "朱漆钉", "雾银钉", "白瓷", "榉木", "琉璃"])
              if map.marker == 0 { swatch("金属色", s.binding(\.atlas.cartography.metal)) }
            }
          }
        }

        // 3. Elements, Frame & Labels
        StudioAccordion(
          "地图元素与地名排版",
          symbol: "textformat.abc",
          summary: s.p.atlas.labels
            ? (map.english ? "英文" : (map.bilingual ?? true) ? "双语" : "本地") : "隐藏地名"
        ) {
          TextField("地图标题（留空默认「\(PrintDefaults.journey)」）", text: s.binding(\.atlas.title))
            .textFieldStyle(.roundedBorder)
            .controlSize(.small)

          options(
            "地图边框",
            Binding(
              get: { map.frame ? map.borderStyle ?? 1 : 0 },
              set: { v in
                s.change {
                  $0.atlas.cartography.frame = v != 0
                  $0.atlas.cartography.borderStyle = v
                }
              }), ["无", "细线", "双线", "橡木"], columns: 4)

          FlowLayout(spacing: 6, rowSpacing: 6) {
            StudioChip(title: "标题栏", active: map.showTitle, compact: true) {
              s.change { $0.atlas.cartography.showTitle.toggle() }
            }
            StudioChip(title: "经纬网", active: map.grid, compact: true) {
              s.change { $0.atlas.cartography.grid.toggle() }
            }
            StudioChip(title: "指北针", active: map.compass, compact: true) {
              s.change { $0.atlas.cartography.compass.toggle() }
            }
            StudioChip(title: "比例尺", active: map.scale, compact: true) {
              s.change { $0.atlas.cartography.scale.toggle() }
            }
            StudioChip(title: "地点标签", active: s.p.atlas.labels, compact: true) {
              s.change { $0.atlas.labels.toggle() }
            }
            if s.p.atlas.base == 1 {
              StudioChip(title: "城市路网", active: map.roads ?? true, compact: true) {
                s.change { $0.atlas.cartography.roads = !(map.roads ?? true) }
              }
              StudioChip(title: "街区地名", active: map.localNames, compact: true) {
                s.change { $0.atlas.cartography.localNames.toggle() }
              }
            }
          }

          if s.p.atlas.labels {
            Divider().overlay(StudioTheme.divider(scheme))
            options(
              "地名语言",
              Binding(
                get: { map.english ? 2 : (map.bilingual ?? true) ? 1 : 0 },
                set: { v in
                  s.change {
                    $0.atlas.cartography.english = v == 2
                    $0.atlas.cartography.bilingual = v == 1
                  }
                }), ["本地", "双语", "英文"])
            Toggle("尽量标全到访地", isOn: s.binding(\.atlas.cartography.allLabels))
              .font(.caption).controlSize(.small)
            if !map.allLabels {
              Stepper(
                "最多标注 \(map.labelLimit) 个地名", value: s.binding(\.atlas.cartography.labelLimit),
                in: 1...500
              ).font(.caption).controlSize(.small)
            }
            StudioSlider(
              label: "地名字号", value: s.binding(\.atlas.cartography.labelSize), range: 0.3...2,
              reset: 1, format: { String(format: "%.0f%%", $0 * 100) })
            TypeChoices(value: s.binding(\.atlas.cartography.font))
          }
        }

        // 4. Position, Aspect & Zoom
        StudioAccordion(
          "位置、比例与取景",
          symbol: "viewfinder",
          summary: String(format: "%.0f%% 宽  %.1f×", s.p.atlas.size * 100, s.p.atlas.zoom)
        ) {
          let aspectPresets: [(String, Double)] = [
            ("4:3", 4.0 / 3.0), ("16:10", 1.6), ("16:9", 1.78), ("1:1", 1.0),
          ]
          OptionGrid(
            labels: aspectPresets.map(\.0), columns: 4,
            selected: { abs(s.p.stock.ratio - aspectPresets[$0].1) < 0.04 }
          ) { i in s.change { $0.stock.ratio = aspectPresets[i].1 } }

          StudioSlider(
            label: "地图宽度", value: s.binding(\.atlas.size), range: 0.1...0.85, reset: 0.35)
          StudioSlider(
            label: "取景缩放", value: s.binding(\.atlas.zoom), range: 0.25...12, reset: 1,
            format: { String(format: "%.1f×", $0) })
          StudioSlider(
            label: "四边压入相片", value: s.binding(\.stock.overlap), range: 0...0.12,
            reset: s.p.style == .wall ? Project().stock.overlap : 0, format: { String(format: "%.1f%%", $0 * 100) })
          StudioSlider(
            label: "地图旋转", value: s.binding(\.atlas.angle), range: -180...180, reset: 0,
            format: { String(format: "%.0f°", $0) })

          HStack(spacing: 8) {
            Button("回到右上角") {
              s.change {
                $0.stock.anchored = false
                $0.atlas.x = Atlas().x
                $0.atlas.y = Atlas().y
                $0.atlas.angle = 0
              }
            }.controlSize(.small)
            Button("全景复位") {
              s.change {
                $0.atlas.zoom = 1
                $0.atlas.panX = 0
                $0.atlas.panY = 0
                $0.atlas.cartography.focus = nil
              }
            }.controlSize(.small)
          }
          Text("在画布直接拖动移位，⇧ 旋转，⌥ 拖动平移底图取景。")
            .font(.caption2).foregroundStyle(.secondary)
        }

        // 5. Places & City Directory
        StudioAccordion("到访地点与手动标点", symbol: "location.magnifyingglass") {
          PlacesPanel(s: s)
        }
      }
    }
    .padding(12)
  }
}

struct PlacesPanel: View {
  let s: Session
  var map: Cartography { s.p.atlas.cartography }
  var body: some View {
    CityDirectory(s: s)
    HStack(spacing: 8) {
      Button("添加自定义地点") { s.change { $0.atlas.cartography.places.append(Place()) } }
        .controlSize(.small)
      Button(s.pickingPlace ? "取消取点" : "在地图上取点") { s.pickingPlace.toggle() }
        .controlSize(.small)
        .disabled(s.scene.mapRect(s.p) == nil)
    }
    if s.pickingPlace {
      Text("请在画布地图内点按位置（按 Esc 取消）。").font(.caption2).foregroundStyle(.secondary)
    }
    ForEach(map.places) { place in
      PlaceEditor(s: s, place: place)
    }
    if !s.selection.isEmpty && !map.places.isEmpty {
      Menu("将选中照片归入地点…") {
        ForEach(map.places) { place in
          Button(place.name) {
            s.change { p in
              for id in s.selection {
                p.atlas.cartography.assignments[id] = place.id
                p.atlas.excluded.remove(id)
              }
            }
          }
        }
        Button("恢复自动归组") {
          s.change { p in for id in s.selection { p.atlas.cartography.assignments[id] = nil } }
        }
      }.controlSize(.small)
    }
    if let a = s.picked {
      Divider()
      Text("选中照片坐标覆写（\(a.name)）").font(.caption2).foregroundStyle(.secondary)
      HStack(spacing: 6) {
        TextField(
          "纬度",
          value: Binding(
            get: { a.lat },
            set: { v in
              if let v, v.isFinite, let i = s.p.assets.firstIndex(where: { $0.id == a.id }) {
                s.change(\Project.assets) { $0.assets[i].lat = min(90, max(-90, v)) }
              }
            }), format: .number)
        TextField(
          "经度",
          value: Binding(
            get: { a.lon },
            set: { v in
              if let v, v.isFinite, let i = s.p.assets.firstIndex(where: { $0.id == a.id }) {
                s.change(\Project.assets) { $0.assets[i].lon = min(180, max(-180, v)) }
              }
            }), format: .number)
      }.textFieldStyle(.roundedBorder).controlSize(.small)
      HStack(spacing: 6) {
        TextField(
          "地点别名",
          text: Binding(
            get: { s.p.atlas.names[a.id] ?? "" },
            set: { v in s.change(\Project.atlas.names) { $0.atlas.names[a.id] = v } })
        ).textFieldStyle(.roundedBorder).controlSize(.small)
        Button(s.p.atlas.excluded.contains(a.id) ? "恢复" : "排除") {
          s.change { p in
            if !p.atlas.excluded.insert(a.id).inserted { p.atlas.excluded.remove(a.id) }
          }
        }.controlSize(.small)
      }
    }
  }
}

private struct PlaceEditor: View {
  let s: Session
  let place: Place
  func bind<T>(_ key: WritableKeyPath<Place, T>) -> Binding<T> {
    Binding(
      get: { place[keyPath: key] },
      set: { v in
        s.change(key) { p in
          if let i = p.atlas.cartography.places.firstIndex(where: { $0.id == place.id }) {
            p.atlas.cartography.places[i][keyPath: key] = v
            var target = p.atlas.cartography.places[i]
            target.lat = min(90, max(-90, target.lat))
            target.lon = min(180, max(-180, target.lon))
            target.radius = min(20000, max(0, target.radius))
            p.atlas.cartography.places[i] = target
          }
        }
      })
  }
  var body: some View {
    DisclosureGroup(place.name) {
      VStack(alignment: .leading, spacing: 6) {
        TextField("名称", text: bind(\.name))
        HStack(spacing: 6) {
          TextField("经度", value: bind(\.lon), format: .number)
          TextField("纬度", value: bind(\.lat), format: .number)
          TextField("半径 km", value: bind(\.radius), format: .number)
        }
        HStack {
          Button(s.p.atlas.excluded.contains(place.id) ? "恢复地点" : "排除地点") {
            s.change {
              if !$0.atlas.excluded.insert(place.id).inserted { $0.atlas.excluded.remove(place.id) }
            }
          }
          Spacer()
          Button("删除", role: .destructive) {
            s.change { p in
              p.atlas.cartography.places.removeAll { $0.id == place.id }
              p.atlas.cartography.assignments = p.atlas.cartography.assignments.filter {
                $0.value != place.id
              }
              p.atlas.excluded.remove(place.id)
            }
          }
        }
      }.textFieldStyle(.roundedBorder).controlSize(.small)
    }.font(.caption)
  }
}

extension Session {
  func pickPlace(_ point: CGPoint, _ box: CGRect) {
    pickingPlace = false
    placeTask?.cancel()
    let project = p
    let revision = documentRevision
    placeTask = Task {
      let work = Task.detached {
        MapProjection(project, box.size).pick(point, box, project.atlas.angle)
      }
      let place = await withTaskCancellationHandler {
        await work.value
      } onCancel: {
        work.cancel()
      }
      guard !Task.isCancelled, revision == documentRevision else { return }
      if let place {
        change { $0.atlas.cartography.places.append(place) }
      } else {
        notice = "请在地图范围内取点"
      }
    }
  }
}

struct CityDirectory: View {
  let s: Session
  @State private var visits = [MapVisit]()
  @State private var expanded: Bool
  init(s: Session, expanded: Bool = false) {
    self.s = s
    _expanded = State(initialValue: expanded)
  }
  @State private var filter = ""
  @State private var page = 0
  var body: some View {
    DisclosureGroup("到访城市目录  \(visits.count)", isExpanded: $expanded) {
      VStack(spacing: 6) {
        TextField("搜索城市", text: $filter).textFieldStyle(.roundedBorder).controlSize(.small)
        let d = s.p.atlas.cartography
        let matches = visits.filter {
          filter.isEmpty || $0.name.localizedCaseInsensitiveContains(filter)
            || d.cityNames?[$0.key]?.localizedCaseInsensitiveContains(filter) == true
        }
        let last = max(0, (matches.count - 1) / 12)
        let current = min(last, page)
        if last > 0 {
          HStack {
            Button("上一页") { page = current - 1 }.disabled(current == 0)
            Spacer()
            Text("\(current + 1) / \(last + 1)").monospacedDigit()
            Spacer()
            Button("下一页") { page = current + 1 }.disabled(current == last)
          }.controlSize(.small)
        }
        ForEach(matches.dropFirst(current * 12).prefix(12), id: \.key) { visit in
          let key = visit.key
          let hidden = d.hiddenCities?.contains(key) == true
          HStack(spacing: 6) {
            TextField(
              visit.name,
              text: Binding(
                get: { d.cityNames?[key] ?? visit.name },
                set: { name in
                  s.change(\Project.atlas.cartography.cityNames) { p in
                    var table = p.atlas.cartography.cityNames ?? [:]
                    table[key] = name.isEmpty ? nil : name
                    p.atlas.cartography.cityNames = table
                  }
                })
            ).textFieldStyle(.roundedBorder).controlSize(.small)
            Text("\(visit.count)").font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
            Button {
              s.change { p in
                p.atlas.cartography.focus = d.focus == key ? nil : key
                p.atlas.zoom = 1
                p.atlas.panX = 0
                p.atlas.panY = 0
              }
            } label: {
              Image(systemName: d.focus == key ? "globe.asia.australia" : "scope")
            }.buttonStyle(.borderless).disabled(hidden)
              .help(d.focus == key ? "显示全部地点" : "聚焦此地")
              .accessibilityLabel(d.focus == key ? "显示全部地点" : "聚焦此地")
            Button {
              s.change { p in
                var set = d.hiddenCities ?? []
                if hidden { set.remove(key) } else { set.insert(key) }
                if d.focus == key { p.atlas.cartography.focus = nil }
                p.atlas.cartography.hiddenCities = set
              }
            } label: {
              Image(systemName: hidden ? "eye.slash" : "eye")
            }.buttonStyle(.borderless)
              .help(hidden ? "恢复此地" : "排除此地")
              .accessibilityLabel(hidden ? "恢复此地" : "排除此地")
          }
        }
      }
    }
    .font(.caption)
    .onChange(of: filter) { page = 0 }
    .task(id: MapDirectoryInput(s.p)) {
      let p = s.p
      do { try await Task.sleep(for: .milliseconds(150)) } catch { return }
      let work = Task.detached(priority: .utility) { MapVisit.directory(p) }
      let list = await withTaskCancellationHandler {
        await work.value
      } onCancel: {
        work.cancel()
      }
      if !Task.isCancelled { visits = list }
    }
  }
}

private struct AtlasModeRow: View {
  let title: String
  @Binding var value: Int
  let titles: [String]
  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      Text(title).font(.caption).foregroundStyle(.secondary)
      OptionGrid(labels: titles, columns: titles.count, selected: { value == $0 },
        choose: { value = $0 })
    }
  }
}

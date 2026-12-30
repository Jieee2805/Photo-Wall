import Core
import Export
import SwiftUI

struct ExportSheet: View {
  @Bindable var s: Session
  @Environment(\.dismiss) private var dismiss
  @State private var opts: Options
  @State private var preview: Bool
  private let plan: DeliveryPlan

  init(s: Session) {
    self.s = s
    plan = DeliveryPlan(grid: s.p.slices, scene: s.scene, sources: s.sources)
    let defaults = UserDefaults.standard
    var initial = Options()
    initial.formats = [Format.preferred(defaults.string(forKey: "defaultFormat"))]
    if initial.hasVideo && plan.liveCount == 0 { initial.formats = [.jpeg] }
    initial.quality = defaults.object(forKey: "exportQuality") as? Double ?? 0.92
    initial.motionSDR = true
    initial.liveHDR = true

    _opts = State(initialValue: initial)
    _preview = State(initialValue: s.previewBeforeExport)
  }

  private var selected: Set<Int> { opts.indices ?? Set(plan.tiles.indices) }
  private var chosenTiles: [CGRect] {
    selected.sorted().compactMap { plan.tiles.indices.contains($0) ? plan.tiles[$0] : nil }
  }
  private var estimate: DeliveryEstimate { DeliveryEstimate(opts, seconds: s.p.duration) }
  private func summary(_ sizes: DeliveryEstimate) -> String {
    var mb = 0.0
    var files = 0
    for i in selected where plan.tiles.indices.contains(i) {
      for format in opts.formats where !format.video || plan.motionTiles.contains(i) {
        mb += sizes.megabytes(format, plan.tiles[i])
        files += format == .live && !opts.archiveLivePhoto ? 2 : 1
      }
    }
    return "\(files) 个文件  约 \(DeliveryText.mb(mb))"
  }
  var body: some View {
    Group {
      if preview {
        Moments(
          s: s,
          back: {
            s.inspector = true
            s.tab = 5
            dismiss()
          }, proceed: { preview = false })
      } else {
        panel
      }
    }
  }

  private var panel: some View {
    let warning = plan.invalidReason(opts)
    let calc = estimate
    return VStack(alignment: .leading, spacing: 14) {
      HStack(alignment: .firstTextBaseline) {
        Text("导出作品").font(.title2.bold())
        Text(s.p.name).lineLimit(1).foregroundStyle(.secondary)
        Spacer()
        Text(
          DeliveryText.dimensions([s.scene.size])
            + "  \(s.scene.cards.count) 张照片  \(plan.liveCount) 张实况"
        )
        .font(.callout.monospacedDigit())
      }
      HStack(spacing: 8) {
        Text("快捷方案").font(.callout.weight(.medium))
        preset("高清 HDR 静图", [.gain])
        preset("兼容分享", [.jpeg, .png])
        preset("双平台实况", [.motion, .live])
        preset("4K HDR 视频", [.hdrMovie])
      }
      HStack(alignment: .top, spacing: 14) {
        ScrollView {
          VStack(spacing: 12) {
            formatGroup("静态照片", Format.stillChoices, columns: 3, calculator: calc)
            formatGroup("动态照片与视频", Format.movingChoices, columns: 2, calculator: calc)
            if opts.hasVideo {
              VideoOptions(
                opts: $opts, s: s,
                tiles: selected.intersection(plan.motionTiles).sorted().map { plan.tiles[$0] })
            }
          }.padding(.trailing, 4)
        }.frame(width: 432)
        Divider()
        ScrollView {
          VStack(alignment: .leading, spacing: 12) {
            if plan.tiles.count > 1 {
              TileSelection(
                grid: s.p.slices, plan: plan,
                selection: Binding(get: { selected }, set: { opts.indices = $0 }),
                preview: { preview = true })
            }
            StudioCard {
              StudioSectionHeader("输出信息")
              Text(DeliveryText.dimensions(chosenTiles.map(\.size))).font(
                .headline.monospacedDigit())
              Text("画布内单张照片平均 \(DeliveryText.dimensions([plan.averagePhoto]))")
                .font(.caption).foregroundStyle(.secondary)
              if !opts.formats.isDisjoint(with: [.jpeg, .gain, .motion, .live]) {
                StudioSlider(label: "有损压缩品质", value: $opts.quality, range: 0.4...1, reset: 0.92)
              }
              Text("大小按所选切片估算，实际取决于画面细节。")
                .font(.caption).foregroundStyle(.secondary)
            }
          }.padding(.trailing, 4)
        }.frame(width: 280)
      }
      Divider()
      HStack {
        VStack(alignment: .leading, spacing: 3) {
          Text(summary(calc)).font(.headline.monospacedDigit())
          if let warning {
            Text(warning).foregroundStyle(.orange).font(.caption)
          } else if opts.hasVideo && !selected.isSubset(of: plan.motionTiles) {
            Text("没有实况的 \(selected.subtracting(plan.motionTiles).count) 片仅导出已选静图。").font(.caption)
          }
        }
        Spacer()
        Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
        Button("选择文件夹并导出…") {
          var request = opts
          request.videoIndices = plan.motionTiles
          s.export(request)
        }
        .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
        .disabled(s.busy || warning != nil)
      }.controlSize(.large)
    }.padding(20).frame(width: 788, height: 580)
  }

  private func preset(_ title: String, _ formats: Set<Format>) -> some View {
    Button(title) {
      opts.formats = formats
      opts.videoEdge = formats.contains(.hdrMovie) ? 3840 : 1920
      opts.motionSDR = true
      opts.liveHDR = true
      opts.hlg = false
      opts.videoEV = 0

    }.controlSize(.small)
      .disabled(plan.liveCount == 0 && formats.contains(where: \.video))
  }

  private func formatGroup(
    _ title: String, _ formats: [Format], columns: Int, calculator: DeliveryEstimate
  ) -> some View {
    StudioCard {
      StudioSectionHeader(
        title, badge: formats.first?.video == true && plan.liveCount == 0 ? "无实况源图" : "可多选")
      InspectorGrid(columns: columns, spacing: 7) {
        ForEach(formats) { f in
          let sizes = selected.compactMap { i -> Double? in
            guard plan.tiles.indices.contains(i), !f.video || plan.motionTiles.contains(i) else {
              return nil
            }
            return calculator.megabytes(f, plan.tiles[i])
          }
          FormatCard(
            format: f, opts: $opts,
            amount: sizes.isEmpty
              ? "—" : (sizes.count > 1 ? "每片约 " : "约 ") + DeliveryText.range(sizes)
          )
          .disabled(f.video && plan.liveCount == 0 && !opts.formats.contains(f))
        }
      }
    }
  }
}

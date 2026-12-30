import Core
import Export
import SwiftUI

struct FormatCard: View {
  let format: Format
  @Binding var opts: Options
  let amount: String
  @Environment(\.colorScheme) private var scheme
  private var selected: Bool { opts.formats.contains(format) }
  private var detail: String {
    switch format {
    case .jpeg: "标准兼容"
    case .gain: "ISO 增益图"
    case .png: "无损静图"
    case .motion: "HDR JPG + 内嵌 MP4"
    case .live: opts.archiveLivePhoto ? "单文件 .livp" : (opts.coverJPEG ? "JPG + MOV" : "HEIC + MOV")
    default: opts.videoDescription(format)
    }
  }
  var body: some View {
    Button {
      if selected { opts.formats.remove(format) } else { opts.formats.insert(format) }
    } label: {
      VStack(alignment: .leading, spacing: 5) {
        HStack(spacing: 3) {
          Text(format.deliveryTitle).font(.callout.weight(.medium)).lineLimit(1).minimumScaleFactor(
            0.85)
          Spacer(minLength: 0)
        }
        Text(detail).foregroundStyle(.secondary)
        Text(amount).lineLimit(1).minimumScaleFactor(0.76).foregroundStyle(
          StudioTheme.accent(scheme)
        ).monospacedDigit()
      }.font(.caption).padding(9).frame(maxWidth: .infinity, minHeight: 74, alignment: .leading)
        .background(
          selected ? StudioTheme.accentSoft(scheme) : StudioTheme.cardSubtle(scheme),
          in: .rect(cornerRadius: StudioTheme.controlRadius)
        )
        .choiceBorder(selected)
    }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
  }
}

struct TileSelection: View {
  let grid: Slices
  let plan: DeliveryPlan
  @Binding var selection: Set<Int>
  let preview: () -> Void
  @Environment(\.colorScheme) private var scheme
  var body: some View {
    StudioCard {
      StudioSectionHeader("选择切片", badge: "\(selection.count) / \(grid.count)") {
        Button("实景预览", action: preview).controlSize(.small)
      }
      HStack {
        Button("全选") { selection = Set(plan.tiles.indices) }
        Button("仅中心") { selection = [grid.centerIndex] }
        Button("反选") { selection = Set(plan.tiles.indices).subtracting(selection) }
      }.controlSize(.small)
      InspectorGrid(columns: grid.columnCount, spacing: grid.columnCount > 5 ? 3 : 5) {
        ForEach(plan.tiles.indices, id: \.self) { i in
          let active = selection.contains(i)
          let size = plan.tiles[i].size
          let label = String(format: "%02d", i + 1)
          Button {
            if !selection.insert(i).inserted { selection.remove(i) }
          } label: {
            VStack(spacing: 2) {
              Text(label).font(.caption.monospacedDigit().weight(.medium))
              if grid.columnCount < 4 {
                Text(String(format: "%d×%d", Int(size.width), Int(size.height))).font(
                  .caption2.monospacedDigit()
                )
                .lineLimit(1).minimumScaleFactor(0.7)
              }
            }.frame(maxWidth: .infinity, minHeight: grid.columnCount < 4 ? 40 : 25)
              .foregroundStyle(active ? StudioTheme.accent(scheme) : .primary)
              .background(
                active ? StudioTheme.accentSoft(scheme) : StudioTheme.cardSubtle(scheme),
                in: .rect(cornerRadius: StudioTheme.controlRadius)
              )
              .choiceBorder(active)
          }.buttonStyle(.plain)
            .help(
              "第 \(label) 片  \(DeliveryText.dimensions([size]))  "
                + (plan.motionTiles.contains(i) ? "含实况" : "仅静图")
            )
            .accessibilityAddTraits(active ? .isSelected : [])
        }
      }
    }
  }
}

struct VideoOptions: View {
  @Binding var opts: Options
  let s: Session
  let tiles: [CGRect]

  var body: some View {
    StudioCard {
      StudioSectionHeader("动态设置", badge: "30 fps")
      if opts.formats.contains(.movie) || opts.formats.contains(.hdrMovie) {
        StudioChoices(
          label: "MP4 长边", selection: $opts.videoEdge,
          items: [1280, 1920, 2560, 3840].map { ($0, "\($0) px") })
        Text("MP4 尺寸 " + DeliveryText.dimensions(tiles.map { opts.videoSize($0) }))
          .font(.caption).foregroundStyle(.secondary)
      }
      StudioChoices(
        label: "时长", selection: s.binding(\.duration),
        items: Set([2.0, 3, 4.5, 6, s.p.duration]).sorted().map { ($0, $0.formatted() + " 秒") })
      StudioChoices(
        label: "编排", selection: s.binding(\.liveMode),
        items: [(0, "同步"), (1, "浪涌"), (2, "星光")])
      if opts.paired {
        Text("封面与画布或切片同尺寸").font(.caption).foregroundStyle(.secondary)
        ForEach([Format.motion, .live].filter { opts.formats.contains($0) }, id: \.self) { format in
          Text((format == .motion ? "安卓视频 " : "Apple 视频 ")
            + DeliveryText.dimensions(tiles.map { opts.videoSize($0, format: format) }))
            .font(.caption).foregroundStyle(.secondary)
        }
      }
      if opts.formats.contains(.motion) {
        Divider()
        Toggle("安卓兼容播放", isOn: $opts.motionSDR).toggleStyle(StudioSwitch())
        Text(
          opts.motionSDR
            ? "保留 HDR 封面，内嵌 H.264 SDR 视频，减少长按播放时画面变暗的情况。"
            : "保留 HDR 封面，内嵌 HDR 视频。若手机长按后画面变暗，请开启兼容播放。"
        )
        .font(.caption).foregroundStyle(.secondary)
      }
      if opts.formats.contains(.live) {
        Divider()
        StudioChoices(
          label: "实况文件", selection: $opts.archiveLivePhoto,
          items: [(false, "照片与视频"), (true, "打包 LIVP")])
        Text(opts.archiveLivePhoto ? "归档包，部分系统无法直接打开。可在结果页添加到照片。"
             : "保留同名照片和 MOV，导出后点「添加到照片」合为一张实况。")
          .font(.caption).foregroundStyle(.secondary)
        StudioChoices(
          label: "Apple 封面", selection: $opts.coverJPEG, items: [(false, "HEIF"), (true, "JPG")])
        StudioChoices(
          label: "实况视频", selection: $opts.liveHDR,
          items: [(true, "HDR HLG"), (false, "SDR Rec.709")])
      }
      if opts.adjustableCurve {
        StudioChoices(label: "MP4 曲线", selection: $opts.hlg, items: [(false, "PQ"), (true, "HLG")])
      }
      Divider()
      StudioSlider(
        label: "播放曝光  仅视频",
        value: Binding(
          get: { opts.playbackEV },
          set: { opts.videoEV = ($0 * 10).rounded() / 10 }), range: -1...1, reset: 0,
        format: { String(format: "%+.1f EV", ($0 * 10).rounded() / 10) })
    }
  }
}

import Core
import SwiftUI

struct DigitControls: View {
  let s: Session
  private func ink(_ key: WritableKeyPath<Finishing, Int?>, _ initial: Int) -> Binding<Color> {
    Binding(
      get: { Color(hex: s.p.finish[keyPath: key] ?? initial) },
      set: { color in
        s.change { $0.finish[keyPath: key] = color.hex }
      })
  }

  private var fill: Binding<DigitFill> {
    Binding(
      get: { s.p.finish.digitFill ?? .paper },
      set: { mode in
        let photo = mode == .photo ? (s.picked ?? s.p.visible.first) : nil
        s.change { p in
          if !p.usesDigitBands { p.prepareDigits() }
          p.finish.digitFill = mode
          if mode == .paper { return }
          p.decor.numberSize = min(1, p.decor.numberSize)
          if let photo, p.finish.posterPhoto == nil { p.finish.posterPhoto = PosterPhoto(photo.id) }
        }
      })
  }

  var body: some View {
    StudioCard {
      StudioSectionHeader("数字镂空") {
        if !s.p.usesDigitBands && !s.p.decor.digits.isEmpty {
          Button("改用新版排版") { s.change { $0.prepareDigits() } }
        } else {
          Toggle(
            "数字海报",
            isOn: Binding(
              get: { s.p.filledDigits },
              set: { enabled in
                fill.wrappedValue = enabled ? .gradient : .paper
              })
          ).toggleStyle(.switch).controlSize(.small)
        }
      }
      if s.p.filledDigits {
        StudioChoices(
          label: "填充", selection: fill,
          items: [(.gradient, "渐变"), (.solid, "纯色"), (.photo, "自定义图片")], showsTitle: false)
        switch s.p.finish.digitFill {
        case .gradient:
          HStack {
            StudioColorPicker("上端", selection: ink(\.posterTop, 0xff779d), supportsOpacity: false)
            Spacer()
            StudioColorPicker(
              "下端", selection: ink(\.posterBottom, 0xffe25b), supportsOpacity: false)
          }
        case .solid:
          StudioColorPicker("填充颜色", selection: ink(\.posterSolid, 0xf6efe0), supportsOpacity: false)
        case .photo: PosterPhotoControl(s: s)
        default: EmptyView()
        }
        StudioSlider(
          label: "数字海报圆角",
          value: Binding(
            get: { s.p.finish.posterRadius ?? 0 },
            set: { r in s.change { $0.finish.posterRadius = r } }), range: 0...160, reset: 0,
          format: { String(format: "%.0f px", $0) })
        Divider()
      }
      HStack {
        TextField(
          "输入数字，最多 6 位",
          text: Binding(
            get: { s.p.decor.digits },
            set: { value in
              let digits = value.compactMap(\.wholeNumberValue).filter { (0...9).contains($0) }
                .prefix(6).map(String.init).joined()
              s.change(\Project.decor.digits) { p in
                if !p.usesDigitBands && p.decor.digits.isEmpty { p.prepareDigits() }
                p.decor.digits = digits
              }
            })
        ).textFieldStyle(.roundedBorder)
        Button(s.p.decor.digits.isEmpty ? "试试 2026" : "清除") {
          s.change { p in
            if !p.usesDigitBands { p.prepareDigits() }
            p.decor.digits = p.decor.digits.isEmpty ? "2026" : ""
          }
        }
      }
      if s.p.usesDigitBands {
        StudioChoices(
          label: "数字字形", selection: s.binding(\.finish.squareNumbers),
          items: [(true, "方体"), (false, "圆体")], showsTitle: false)
        StudioSlider(
          label: "笔画粗细", value: s.binding(\.decor.numberWeight), range: 0.38...1.28, reset: 0.87,
          format: { String(format: "%.2f", $0) })
        StudioSlider(
          label: "数字大小", value: s.binding(\.decor.numberSize),
          range: 0.55...(s.p.filledDigits ? 1 : 1.12), reset: 0.85,
          format: { String(format: "%.2f", $0) })
      }
      Text(
        s.p.visible.count < s.p.digitMinimum
          ? "至少需要 \(s.p.digitMinimum) 张照片，当前保留普通排版" : "照片自动避开笔画，清除数字可恢复普通排版。"
      )
      .font(.caption).foregroundStyle(.secondary)
    }
  }
}

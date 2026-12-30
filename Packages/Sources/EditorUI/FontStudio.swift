import AppKit
import Core
import SwiftUI

/// 1:1 port of Demo `shared/textStyles.ts` (`TEXT_STYLE_PRESETS`) + `shared/fontCatalog.ts`
/// + `client/src/components/inspector/TextStyleControl.tsx`, tailored to native macOS AppKit/SwiftUI.
struct DemoTextPreset: Identifiable, Sendable {
  let id: String
  let label: String
  let sample: String
  let desc: String
  let postScriptName: String
  let bold: Bool
  let italic: Bool
  let tracking: Double

  static let all: [Self] = [
    Self(
      id: "mincho", label: "和风明朝", sample: "拾光", desc: "经典明朝衬线  宽字距出版感",
      postScriptName: "HiraMinProN-W3", bold: false, italic: false, tracking: 0.14),
    Self(
      id: "gallerySerif", label: "展厅衬线", sample: "Aa", desc: "典雅人文衬线  画廊策展气质",
      postScriptName: "Baskerville", bold: false, italic: false, tracking: 0.10),
    Self(
      id: "brutusBold", label: "杂志粗黑", sample: "画报", desc: "力量感杂志标题  利落醒目",
      postScriptName: "HelveticaNeue-Bold", bold: true, italic: false, tracking: 0.04),
    Self(
      id: "swissSans", label: "极简无衬线", sample: "现代", desc: "干净几何无衬线  克制耐看",
      postScriptName: "AvenirNext-Regular", bold: false, italic: false, tracking: 0.08),
    Self(
      id: "handwritten", label: "手账手写", sample: "随笔", desc: "温暖手写墨迹  旅途拍立得感",
      postScriptName: "STKaiti", bold: false, italic: false, tracking: 0.05),
    Self(
      id: "darkroomMono", label: "暗房等宽", sample: "0400", desc: "等宽工业数字  胶片与票根档案",
      postScriptName: "Menlo-Regular", bold: false, italic: false, tracking: 0.12),
    Self(
      id: "softMaru", label: "柔和圆体", sample: "日和", desc: "温润圆角笔触  轻盈生活气息",
      postScriptName: "HiraMaruProN-W4", bold: false, italic: false, tracking: 0.08),
    Self(
      id: "cinemaCondensed", label: "胶片窄体", sample: "FILM", desc: "高挑紧凑工业体  海报与登机牌",
      postScriptName: "DINCondensed-Bold", bold: true, italic: false, tracking: 0.08),
  ]

  static func match(_ fontName: String) -> Self? {
    all.first {
      $0.postScriptName.caseInsensitiveCompare(fontName) == .orderedSame
        || (fontName == "Menlo" && $0.id == "darkroomMono")
        || (fontName == "HiraginoMinchoProN-W3" && $0.id == "mincho")
    }
  }
}

enum FontCategory: String, CaseIterable, Identifiable, Sendable {
  case all = "全部"
  case cjk = "中文"
  case serif = "衬线"
  case sans = "无衬线"
  case handwriting = "手写"
  case mono = "等宽"
  var id: Self { self }
}

struct LocalFontEntry: Identifiable, Hashable, Sendable {
  let id: String  // CoreText PostScript name
  let family: String
  let label: String
  let category: FontCategory
  let searchText: String
  init(id: String, family: String, label: String, category: FontCategory) {
    self.id = id
    self.family = family
    self.label = label
    self.category = category
    self.searchText = (label + " " + family + " " + id).lowercased()
  }
}

@MainActor enum LocalFontLibrary {
  /// Curated Chinese/Japanese/Latin display names matching Demo's `useSystemFonts` & `fontCatalog`.
  private static let displayLabels: [String: String] = [
    "PingFangSC-Regular": "苹方  简体",
    "PingFangTC-Regular": "苹方  繁体",
    "STSongti-SC-Regular": "华文宋体",
    "STSong": "华文经典宋体",
    "STKaiti": "华文楷体",
    "STHeitiSC-Light": "华文黑体",
    "HiraMinProN-W3": "冬青明朝体",
    "HiraMinProN-W6": "冬青粗明朝",
    "HiraMaruProN-W4": "冬青圆体",
    "HiraginoSans-W3": "冬青黑体",
    "HiraginoSansGB-W3": "冬青黑体简体",
    "Baskerville": "Baskerville 衬线",
    "Georgia": "Georgia 出版衬线",
    "Didot": "Didot 时尚衬线",
    "Palatino-Roman": "Palatino 古典衬线",
    "HoeflerText-Regular": "Hoefler 书籍衬线",
    "Charter-Roman": "Charter 杂志衬线",
    "AvenirNext-Regular": "Avenir Next 几何无衬线",
    "HelveticaNeue": "Helvetica Neue 瑞士黑体",
    "HelveticaNeue-Bold": "Helvetica Neue 粗黑",
    "Futura-Medium": "Futura 包豪斯几何",
    "Optima-Regular": "Optima 人文无衬线",
    "DINCondensed-Bold": "DIN 工业窄体",
    "DINAlternate-Bold": "DIN 工业等宽",
    "SnellRoundhand": "Snell 花体手写",
    "SavoyeLetPlain": "Savoye 优雅手写",
    "Apple-Chancery": "Chancery 书法体",
    "BradleyHandITCTT-Bold": "Bradley 钢笔手写",
    "Noteworthy-Light": "Noteworthy 笔记体",
    "Menlo-Regular": "Menlo 暗房等宽",
    "CourierNewPSMT": "Courier 打字机等宽",
    "PTMono-Regular": "PT Mono 档案等宽",
    "AmericanTypewriter": "美式打字机",
  ]

  static let entries: [LocalFontEntry] = {
    let fm = NSFontManager.shared
    let families = fm.availableFontFamilies.sorted()
    var seen = Set<String>()
    var list: [LocalFontEntry] = []

    // Seed high-priority curated Studio fonts first so they always sit at the top
    let priority: [(ps: String, family: String, cat: FontCategory)] = [
      ("HiraMinProN-W3", "Hiragino Mincho ProN", .cjk),
      ("HiraMinProN-W6", "Hiragino Mincho ProN", .cjk),
      ("STSongti-SC-Regular", "Songti SC", .cjk),
      ("STKaiti", "Kaiti SC", .handwriting),
      ("PingFangSC-Regular", "PingFang SC", .cjk),
      ("HiraMaruProN-W4", "Hiragino Maru Gothic ProN", .cjk),
      ("HiraginoSans-W3", "Hiragino Sans", .cjk),
      ("Baskerville", "Baskerville", .serif),
      ("Didot", "Didot", .serif),
      ("Georgia", "Georgia", .serif),
      ("Palatino-Roman", "Palatino", .serif),
      ("AvenirNext-Regular", "Avenir Next", .sans),
      ("HelveticaNeue", "Helvetica Neue", .sans),
      ("HelveticaNeue-Bold", "Helvetica Neue", .sans),
      ("Futura-Medium", "Futura", .sans),
      ("Optima-Regular", "Optima", .sans),
      ("DINCondensed-Bold", "DIN Condensed", .sans),
      ("SnellRoundhand", "Snell Roundhand", .handwriting),
      ("SavoyeLetPlain", "Savoye LET", .handwriting),
      ("BradleyHandITCTT-Bold", "Bradley Hand", .handwriting),
      ("Menlo-Regular", "Menlo", .mono),
      ("CourierNewPSMT", "Courier New", .mono),
      ("AmericanTypewriter", "American Typewriter", .mono),
    ]
    for item in priority {
      guard NSFont(name: item.ps, size: 12) != nil, seen.insert(item.ps).inserted else { continue }
      list.append(
        LocalFontEntry(
          id: item.ps, family: item.family, label: displayLabels[item.ps] ?? item.family,
          category: item.cat))
    }

    for family in families {
      if family.hasPrefix(".") { continue }
      guard let members = fm.availableMembers(ofFontFamily: family), let first = members.first,
        let ps = first.first as? String, seen.insert(ps).inserted
      else { continue }
      let low = (family + " " + ps).lowercased()
      let cat: FontCategory
      if low.contains("pingfang") || low.contains("song") || low.contains("heiti")
        || low.contains("hira") || low.contains("kaiti") || low.contains("yuanti")
        || low.contains("noto") || low.contains("sc") || low.contains("tc")
      {
        cat = low.contains("kaiti") ? .handwriting : .cjk
      } else if low.contains("mono") || low.contains("courier") || low.contains("menlo")
        || low.contains("monaco") || low.contains("typewriter") || low.contains("code")
      {
        cat = .mono
      } else if low.contains("script") || low.contains("hand") || low.contains("snell")
        || low.contains("savoye") || low.contains("chancery") || low.contains("zapfino")
        || low.contains("noteworthy") || low.contains("brush") || low.contains("chalk")
      {
        cat = .handwriting
      } else if low.contains("serif") || low.contains("baskerville") || low.contains("didot")
        || low.contains("georgia") || low.contains("palatino") || low.contains("caslon")
        || low.contains("bodoni") || low.contains("times") || low.contains("garamond")
        || low.contains("charter") || low.contains("hoefler") || low.contains("cochin")
      {
        cat = .serif
      } else {
        cat = .sans
      }
      list.append(
        LocalFontEntry(id: ps, family: family, label: displayLabels[ps] ?? family, category: cat))
    }
    return list
  }()

  static func displayLabel(for postScriptName: String) -> String {
    if postScriptName.isEmpty { return "默认策展字体" }
    if let label = displayLabels[postScriptName] { return label }
    if let preset = DemoTextPreset.match(postScriptName) {
      return preset.label
    }
    return NSFont(name: postScriptName, size: 12)?.familyName ?? postScriptName
  }
}

/// 1:1 port of Demo's `LocalFontPicker`: categorized & searchable native macOS font picker
/// rendering every candidate in its own live typeface.
struct LocalFontPicker: View {
  @Environment(\.colorScheme) private var scheme
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Binding var value: String
  var placeholder = "默认策展字体"
  @State private var open = false
  @State private var query = ""
  @State private var category: FontCategory = .all

  private var filtered: [LocalFontEntry] {
    let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    return LocalFontLibrary.entries.filter { entry in
      if category != .all && entry.category != category { return false }
      if q.isEmpty { return true }
      return entry.searchText.contains(q)
    }
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack(spacing: 5) {
        Button {
          withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.16)) { open.toggle() }
        } label: {
          HStack(spacing: 6) {
            Text(value.isEmpty ? placeholder : LocalFontLibrary.displayLabel(for: value))
              .font(value.isEmpty ? .caption : .custom(value, size: 12))
              .foregroundStyle(value.isEmpty ? .secondary : .primary)
              .lineLimit(1)
            Spacer(minLength: 4)
            Image(systemName: "chevron.down")
              .font(.system(size: 9.5, weight: .semibold))
              .foregroundStyle(.secondary)
              .rotationEffect(.degrees(open ? 180 : 0))
          }
          .padding(.horizontal, 9)
          .frame(height: 28)
          .background(
            StudioTheme.cardFill(scheme), in: .rect(cornerRadius: StudioTheme.controlRadius)
          )
          .overlay(
            RoundedRectangle(cornerRadius: StudioTheme.controlRadius)
              .strokeBorder(StudioTheme.hairline(scheme), lineWidth: 0.9))
        }
        .buttonStyle(.plain)

        if !value.isEmpty {
          Button {
            value = ""
          } label: {
            Image(systemName: "xmark")
              .font(.system(size: 9.5, weight: .semibold))
              .foregroundStyle(.secondary)
              .frame(width: 26, height: 26)
              .background(StudioTheme.cardSubtle(scheme), in: .rect(cornerRadius: 6))
          }
          .buttonStyle(.plain)
          .help("恢复默认字体")
          .accessibilityLabel("恢复默认字体")
        }
      }

      if open {
        VStack(alignment: .leading, spacing: 6) {
          HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
              .font(.system(size: 10))
              .foregroundStyle(.secondary)
            TextField("搜索本机 \(LocalFontLibrary.entries.count) 款字体…", text: $query)
              .textFieldStyle(.plain)
              .font(.caption)
            if !query.isEmpty {
              Button {
                query = ""
              } label: {
                Image(systemName: "xmark.circle.fill")
                  .font(.system(size: 10))
                  .foregroundStyle(.tertiary)
              }.buttonStyle(.plain).accessibilityLabel("清除搜索")
            }
          }
          .padding(.horizontal, 8)
          .frame(height: 26)
          .background(StudioTheme.cardSubtle(scheme), in: .rect(cornerRadius: 6))
          .overlay(
            RoundedRectangle(cornerRadius: 6)
              .strokeBorder(StudioTheme.hairline(scheme), lineWidth: 0.8))

          FlowLayout(spacing: 4, rowSpacing: 4) {
            ForEach(FontCategory.allCases) { cat in
              StudioChip(
                title: cat.rawValue, active: category == cat, compact: true
              ) {
                category = cat
              }
            }
          }

          FontResults(entries: Array(filtered.prefix(90)), value: value) { selected in
            value = selected
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.14)) { open = false }
          }
          .frame(maxHeight: 168)
        }
        .padding(8)
        .background(
          StudioTheme.cardFill(scheme), in: .rect(cornerRadius: StudioTheme.controlRadius)
        )
        .overlay(
          RoundedRectangle(cornerRadius: StudioTheme.controlRadius)
            .strokeBorder(StudioTheme.hairline(scheme), lineWidth: 1.0))
      }
    }
  }
}

/// 1:1 port of Demo's `TextStyleControl`: 8 real-typeface quick presets (`和风明朝`, `展厅衬线`,
/// `杂志粗黑`, `极简无衬线`, `手账手写`, `暗房等宽`, `柔和圆体`, `胶片窄体`) + searchable
/// categorized `LocalFontPicker` + optional bold/italic/tracking/scale/color controls.
struct DemoTextStyleControl: View {
  @Environment(\.colorScheme) private var scheme
  var title = "文字样式"
  @Binding var font: String
  var bold: Binding<Bool>? = nil
  var italic: Binding<Bool>? = nil
  var tracking: Binding<Double>? = nil
  var scale: Binding<Double>? = nil
  var colorHex: Binding<Int>? = nil
  var collapsible = true

  private var summary: String {
    if let preset = DemoTextPreset.match(font) { return preset.label }
    return LocalFontLibrary.displayLabel(for: font)
  }

  var body: some View {
    if collapsible {
      StudioAccordion(title, summary: summary) {
        controlsBody
      }
    } else {
      VStack(alignment: .leading, spacing: 8) {
        controlsBody
      }
    }
  }

  @ViewBuilder private var controlsBody: some View {
    Text("字体预设").font(.caption2).foregroundStyle(.secondary)
    InspectorGrid(columns: 4, spacing: 5) {
      ForEach(DemoTextPreset.all) { preset in
        let active = font == preset.postScriptName
        Button {
          font = preset.postScriptName
          bold?.wrappedValue = preset.bold
          italic?.wrappedValue = preset.italic
          tracking?.wrappedValue = preset.tracking
        } label: {
          VStack(spacing: 2) {
            Text(preset.sample)
              .font(.custom(preset.postScriptName, size: 13))
              .foregroundStyle(active ? StudioTheme.accent(scheme) : .primary)
              .lineLimit(1)
            Text(preset.label)
              .font(.system(size: 9))
              .foregroundStyle(active ? StudioTheme.accent(scheme) : .secondary)
              .lineLimit(1)
              .minimumScaleFactor(0.75)
          }
          .frame(maxWidth: .infinity)
          .padding(.vertical, 5)
          .padding(.horizontal, 2)
          .background(
            active ? StudioTheme.accentSoft(scheme) : StudioTheme.cardFill(scheme),
            in: .rect(cornerRadius: StudioTheme.controlRadius)
          )
          .choiceBorder(active)
        }
        .buttonStyle(.plain)
        .help(preset.desc)
      }
    }

    Text("本机字体库").font(.caption2).foregroundStyle(.secondary).padding(.top, 2)
    LocalFontPicker(value: $font)

    if bold == nil { FontWeightControl(name: $font) }
    if let bold, let italic {
      HStack(spacing: 6) {
        StudioChip(title: "粗体 B", active: bold.wrappedValue, compact: true) {
          bold.wrappedValue.toggle()
        }
        StudioChip(title: "斜体 I", active: italic.wrappedValue, compact: true) {
          italic.wrappedValue.toggle()
        }
        Spacer()
      }
    }

    if let colorHex {
      swatch("文字颜色", colorHex)
    }

    if let tracking {
      StudioSlider(
        label: "字间距", value: tracking, range: -0.04...0.35, reset: 0.06,
        format: { String(format: "%.0f%%", $0 * 100) })
    }

    if let scale {
      StudioSlider(
        label: "字号缩放", value: scale, range: 0.6...1.7, reset: 1.0,
        format: { String(format: "%.0f%%", $0 * 100) })
    }
  }
}

/// Store the actual face name in fields which have no separate weight attribute.
struct FontWeightControl: View {
  @Binding var name: String
  var body: some View {
    let manager = NSFontManager.shared
    let face = NSFont(name: name, size: 13) ?? NSFont.systemFont(ofSize: 13)
    let heavy = manager.traits(of: face).contains(.boldFontMask)
    let other =
      heavy
      ? manager.convert(face, toNotHaveTrait: .boldFontMask)
      : manager.convert(face, toHaveTrait: .boldFontMask)
    StudioChip(title: "粗体", active: heavy, compact: true) {
      name = other.fontName
    }
    .disabled(other.fontName == face.fontName)
    .help(other.fontName == face.fontName ? "此字体没有对应的字重" : other.displayName ?? other.fontName)
  }
}

/// Bounded results keep font resolution and row layout out of scroll callbacks.
struct FontResults: View {
  @Environment(\.colorScheme) private var scheme
  let entries: [LocalFontEntry]
  let value: String
  let select: (String) -> Void
  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 2) {
        ForEach(entries) { entry in
          let active = value == entry.id
          Button {
            select(entry.id)
          } label: {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
              Text(entry.label)
                .font(.custom(entry.id, size: 12.5))
                .foregroundStyle(active ? StudioTheme.accent(scheme) : .primary)
                .lineLimit(1)
              Spacer(minLength: 4)
              if entry.label != entry.family {
                Text(entry.family)
                  .font(.system(size: 9.5))
                  .foregroundStyle(.secondary)
                  .lineLimit(1)
              }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(
              active ? StudioTheme.accentSoft(scheme) : Color.clear,
              in: .rect(cornerRadius: 6)
            )
            .choiceBorder(active, radius: 6)
          }
          .buttonStyle(.plain)
        }
        if entries.isEmpty {
          Text("未找到匹配的本机字体")
            .font(.caption2)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
        }
      }
    }
  }
}

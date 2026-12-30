/// The order is the preset index in v1 documents. Append only.
package enum FilmLook: String, Choice {
  case original = "原色"
  case daylight = "日光"
  case tungsten = "钨丝灯"
  case slide = "反转片 50"
  case rose = "玫瑰"
  case chrome = "铬彩"
  case paper = "相纸"
  case air = "空气感"
  case negative = "经典负片"
  case positive = "经典正片"
  case green = "Pro 400H"
  case portrait = "Portra 400"
  case cream = "暖奶油"
  case mist = "柔雾"
  case nordic = "北欧蓝"
  case silver = "黑白银盐"
}

extension Finishing {
  package var filmLook: FilmLook {
    guard strength > 0, FilmLook.allCases.indices.contains(preset) else { return .original }
    return FilmLook.allCases[preset]
  }
}

extension Project {
  /// In v1 shadow lift was an independent automatic exposure control. Fold it
  /// into the displayed SDR value so a reset truly disables all auto exposure.
  package var sdrBalance: Double {
    get { max(autoLight, craft.liftShadows) }
    set {
      autoLight = newValue
      if craft.liftShadows != 0 { craft.liftShadows = 0 }
    }
  }
  package var toneBalance: Double {
    get { craft.autoColor }
    set { craft.autoColor = newValue }
  }
  package var needsMeter: Bool {
    sdrBalance > 0 || toneBalance > 0 || hdrBalance > 0 || followHDR == true
  }
  package var hasGrading: Bool {
    needsMeter || (shadowBoost ?? 0) > 0 || expand > 0
      || finish.filmLook != .original || grade != Grade()
      || edits.values.contains { $0.grade != Grade() }
  }
}

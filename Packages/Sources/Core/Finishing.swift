import Foundation

package struct PosterPhoto: Codable, Equatable, Sendable {
  package var id: UUID
  package var zoom = 1.0, x = 0.0, y = 0.0
  package init(_ id: UUID) { self.id = id }
}

package struct Finishing: Codable, Equatable, Sendable {
  package var signature = "", venue = "", issue = "VOL. 01", quote = "", chapter = "CHAPTER",
    watermark = "", emptyMonth = "留白"
  package var showTitle = true, verticalTitle = false, colorDots = false, chapterHeaders = false,
    heroEvery = 0
  package var adaptive = false, feather = 0.0, blur = 0.0, outline = 0.0, outlineColor = 0xffffff
  package var lamps = 0, wainscot = true, labels = true, calendarFrame = 0
  package var singleRoll = false, canAtEnd = false, leader = false, dx = true, date = false,
    camera = false, rollName = "YH", filmGlow = false
  package var fastening = 0, minimal = false, season = false, botanical = false,
    stamp = false
  package var stampText = "旅途", stampInk = 0xa05345, squareNumbers = false
  // Optional template-specific Demo parity properties (preserved backwards-compatible with old JSON)
  package var filmFrameGap: Double?
  package var filmStock: Int?, rebateScale: Double?, perfScale: Double?, edgeInk: Int?,
    heroGreasePencil: Bool?
  package var galleryMaterial: Int?, matColor: Int?, railWidth: Double?
  package var zineAccent: Int?, zineSpreadCols: Int?, zineBottomWatermark: String?,
    zineKicker: String?
  package var calendarStyle: Int?, calendarAccent: Int?
  package var digitFill: DigitFill?
  package var posterRadius: Double?
  package var posterSolid: Int?
  package var posterPhoto: PosterPhoto?
  package var posterGradient: Bool?, posterTop: Int?, posterBottom: Int?
  package var hasOrnaments: Bool {
    !signature.isEmpty || !quote.isEmpty || botanical || stamp || season
  }
  package var preset = 0, strength = 1.0
  package init() {}
}
extension Project {
  package var finish: Finishing {
    get { printOptions ?? Finishing() }
    set { printOptions = newValue }
  }
  // Missing mode preserves the layout of saved type collages.
  package var usesDigitBands: Bool { style == .minimal && finish.digitFill != nil }
  package var filledDigits: Bool { usesDigitBands && finish.digitFill != .paper }
  package var hasTitle: Bool {
    finish.showTitle
      && (!headline.isEmpty || !subtitle.isEmpty || [.gallery, .calendar, .book].contains(style))
  }
}

package enum DigitFill: String, Codable, Sendable { case paper, gradient, solid, photo }

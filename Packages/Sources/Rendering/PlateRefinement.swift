import Composition
import Core
import CoreGraphics
import Foundation
import Synchronization

/// Serial background rasterizer for oversized (>2048px) underlay and overlay plates.
/// Workers read only immutable inputs and never touch renderer caches or Metal state.
final class PlateRefinement: Sendable {
  enum Kind: Sendable {
    case underlay
    case overlay
  }
  private static let queue = DispatchQueue(label: "com.yohaku.plate.detail", qos: .userInitiated)
  let kind: Kind
  let key: String
  let matchProject: Project
  let drawProject: Project
  let spread: Spread
  let area: CGRect
  let factor: Double
  let width: Int
  let height: Int
  private let notify: @Sendable () -> Void
  private let started = Atomic(false)
  private let output = Mutex<Result<PlatePixels, Error>?>(nil)

  init(
    kind: Kind, key: String, matchProject: Project, drawProject: Project, spread: Spread,
    area: CGRect, factor: Double, width: Int, height: Int,
    notify: @escaping @Sendable () -> Void
  ) {
    self.kind = kind
    self.key = key
    self.matchProject = matchProject
    self.drawProject = drawProject
    self.spread = spread
    self.area = area
    self.factor = factor
    self.width = width
    self.height = height
    self.notify = notify
  }

  var result: Result<PlatePixels, Error>? { output.withLock { $0 } }

  func start() {
    guard !started.exchange(true, ordering: .relaxed) else { return }
    Self.queue.async { [weak self] in
      guard let self else { return }
      let pixels = Result {
        try MetalStudio.paintPlatePixels(
          kind: kind, project: drawProject, spread: spread,
          area: area, factor: factor, width: width, height: height)
      }
      output.withLock { $0 = pixels }
      notify()
    }
  }
}

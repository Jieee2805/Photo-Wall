import Foundation
import CoreGraphics
import Observation

/// Isolated viewport transform state so 120Hz trackpad pan/zoom never invalidates
/// sidebars, toolbars, or inspector panels that only depend on document/layout state.
@Observable
final class CanvasViewportState {
    var zoom: CGFloat = 1.0
    var panOffset: CGSize = .zero
    var drawableSize: CGSize = CGSize(width: 1920, height: 1200)
    var fitTrigger: Int = 0
}

import Foundation
import CoreGraphics
import Observation

/// Isolated viewport transform & rendering-activity state so 120Hz trackpad pan/zoom
/// and background layer bakes never invalidate sidebars, toolbars, or inspector panels.
@Observable
final class CanvasViewportState {
    var zoom: CGFloat = 1.0
    var panOffset: CGSize = .zero
    var drawableSize: CGSize = CGSize(width: 1920, height: 1200)
    var fitTrigger: Int = 0
    var sceneRevision: Int = 0
    var isRenderingActivity: Bool = false
}

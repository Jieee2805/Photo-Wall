import Core
import SwiftUI

struct Inspector: View {
  @Environment(\.colorScheme) private var scheme
  @Bindable var s: Session
  var body: some View {
    VStack(spacing: 0) {
      InspectorNavigation(s: s)
      ScrollView {
        VStack(spacing: 0) {
          switch s.tab {
          case 0: CanvasControls(s: s)
          case 1: Mount(s: s)
          case 2:
            GradingPanel(s: s)
          case 3: DecalShelf(s: s)
          case 4: WallAtlasPanel(s: s)
          case 5: SliceControls(s: s)
          default: EmptyView()
          }
        }
      }
      .background(Color(nsColor: .windowBackgroundColor))
      .id("\(s.tab)-\(s.wallPanel.rawValue)")
    }
    .background(Color(nsColor: .windowBackgroundColor))
    .tint(StudioTheme.accent(scheme))
    .toggleStyle(StudioSwitch())
    .controlSize(.small)
    .environment(s)
  }
}

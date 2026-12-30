import EditorUI
import SwiftUI

@main struct YohakuApp: App {
  @AppStorage("appearance") private var appearance = 0
  private func applyAppearance() {
    let name: NSAppearance.Name? = appearance == 1 ? .aqua : appearance == 2 ? .darkAqua : nil
    NSApp.appearance = name.flatMap { NSAppearance(named: $0) }
  }
  var body: some Scene {
    WindowGroup("余白", id: "workspace") {
      Workspace().onChange(of: appearance, initial: true) { applyAppearance() }
    }
    .defaultSize(width: 1360, height: 880)
    .commands { StudioCommands() }
    Settings { StudioSettings().onChange(of: appearance, initial: true) { applyAppearance() } }
  }
}

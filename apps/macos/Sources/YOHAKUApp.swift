import SwiftUI
import YohakuDesignSystem

@main
struct YOHAKUApp: App {
    @State private var vm = StudioViewModel()

    var body: some Scene {
        WindowGroup("余白 · YOHAKU") {
            StudioWorkspaceView(vm: vm)
                .frame(minWidth: 1024, minHeight: 660)
                .background(YohakuTheme.washiCanvas)
                .onOpenURL { url in
                    vm.handleIncomingURL(url)
                }
        }
        .windowStyle(.titleBar)
        .windowToolbarStyle(.unifiedCompact(showsTitle: false))
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("打开照片文件夹…") { vm.pickAndLoadFolder() }
                    .keyboardShortcut("o", modifiers: [.command])
                Button("打开工程文件…") { vm.openProjectFilePanel() }
                    .keyboardShortcut("o", modifiers: [.command, .shift])
                Divider()
                Button("保存工程") { vm.saveCurrentProject() }
                    .keyboardShortcut("s", modifiers: [.command])
                Button("导出作品…") { vm.showExportSheet = true }
                    .keyboardShortcut("e", modifiers: [.command])
                    .disabled(vm.photos.isEmpty)
            }
            CommandGroup(replacing: .undoRedo) {
                Button("撤销") { vm.undo() }
                    .keyboardShortcut("z", modifiers: [.command])
                    .disabled(vm.pastDocs.isEmpty)
                Button("重做") { vm.redo() }
                    .keyboardShortcut("z", modifiers: [.command, .shift])
                    .disabled(vm.futureDocs.isEmpty)
            }
            CommandMenu("视图") {
                Button("适配画布") { vm.requestFitCanvas() }
                    .keyboardShortcut("0", modifiers: [.command])
                Button("100% 缩放") {
                    vm.zoom = 1.0
                    vm.panOffset = .zero
                }
                .keyboardShortcut("1", modifiers: [.command])
                Divider()
                Button(vm.cleanPreview ? "退出净览模式" : "净览模式") {
                    vm.toggleCleanPreview()
                }
                .keyboardShortcut("p", modifiers: [])
            }
        }

        Settings {
            SettingsView(vm: vm)
        }
    }
}

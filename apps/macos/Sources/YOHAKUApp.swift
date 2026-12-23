import SwiftUI
import YohakuDesignSystem

@main
struct YOHAKUApp: App {
    @State private var vm = StudioViewModel()

    var body: some Scene {
        WindowGroup("余白 · YOHAKU") {
            StudioWorkspaceView(vm: vm)
                .frame(minWidth: 1080, minHeight: 680)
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
                Button("导出大图…") { vm.showExportSheet = true }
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
                Button("浏览平移模式") { vm.interactionMode = .pan }
                    .keyboardShortcut("h", modifiers: [])
                Button("选择编辑模式") { vm.interactionMode = .edit }
                    .keyboardShortcut("v", modifiers: [])
                Divider()
                Button("对比原片（切换）") {
                    vm.hdrPassthrough.toggle()
                    if vm.hdrPassthrough { vm.ensureSplitBuffersForTone() }
                }
                .keyboardShortcut("\\", modifiers: [])
                Button("实况预览开关") { vm.toggleLivePreviewAll() }
                Button("适配画布") { vm.requestFitCanvas() }
                    .keyboardShortcut("0", modifiers: [.command])
                Button("100% 原寸") {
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
            CommandMenu("对象") {
                Button("删除选中贴纸 / 隐藏照片") {
                    if let stk = vm.selectedStickerId {
                        vm.deleteSticker(id: stk)
                    } else if let pid = vm.selectedPhotoId {
                        vm.toggleHidden(photoId: pid)
                        vm.selectedPhotoId = nil
                    }
                }
                .keyboardShortcut(.delete, modifiers: [])
                .disabled(vm.selectedPhotoId == nil && vm.selectedStickerId == nil)
            }
        }

        Settings {
            SettingsView(vm: vm)
        }
    }
}

import SwiftUI
import YohakuDesignSystem

struct StudioWorkspaceView: View {
    @Bindable var vm: StudioViewModel

    var body: some View {
        ZStack {
            HStack(spacing: 0) {
                if vm.leftOpen && !vm.cleanPreview {
                    LeftSidebarView(vm: vm)
                }

                ZStack {
                    CanvasStageView(vm: vm)

                    // Floating selection action bar
                    if let selId = vm.selectedPhotoId, !vm.cleanPreview {
                        let isHero = ((vm.documentDict["heroIds"] as? [String]) ?? []).contains(selId)
                        let isHidden = ((vm.documentDict["hiddenIds"] as? [String]) ?? []).contains(selId)
                        VStack {
                            HStack(spacing: 8) {
                                Text(vm.photos.first(where: { $0.id == selId })?.fileName ?? selId)
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(YohakuTheme.inkPrimary)
                                    .lineLimit(1)
                                Divider().frame(height: 14)
                                Button(isHero ? "取消主图" : "设为主图") { vm.toggleHero(photoId: selId) }
                                    .controlSize(.small)
                                Button(isHidden ? "恢复显示" : "隐藏") { vm.toggleHidden(photoId: selId) }
                                    .controlSize(.small)
                                Button {
                                    vm.selectedPhotoId = nil
                                } label: {
                                    Image(systemName: "xmark")
                                        .font(.system(size: 10, weight: .semibold))
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(YohakuTheme.paperSurface.opacity(0.95))
                            .clipShape(Capsule())
                            .overlay(Capsule().stroke(YohakuTheme.hairlineStrong, lineWidth: 1))
                            .shadow(color: YohakuTheme.inkPrimary.opacity(0.10), radius: 10, y: 3)
                            .padding(.top, 12)
                            Spacer()
                        }
                    }

                    // Toast feedback pill
                    if let toast = vm.toastMessage {
                        VStack {
                            Spacer()
                            Text(toast)
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(Color(hex: 0xFAF8F3))
                                .padding(.horizontal, 14)
                                .padding(.vertical, 7)
                                .background(YohakuTheme.inkPrimary.opacity(0.90))
                                .clipShape(Capsule())
                                .shadow(color: .black.opacity(0.18), radius: 10, y: 4)
                                .padding(.bottom, 58)
                        }
                        .allowsHitTesting(false)
                    }
                }

                if vm.rightOpen && !vm.cleanPreview {
                    RightInspectorView(vm: vm)
                }
            }

            if vm.photos.isEmpty {
                WelcomeOverlayView(vm: vm)
            }
        }
        .background(YohakuTheme.washiCanvas)
        .toolbar {
            ToolbarItemGroup(placement: .navigation) {
                Button {
                    vm.leftOpen.toggle()
                } label: {
                    Image(systemName: "sidebar.left")
                }
                .help("切换左侧栏")

                Text("余白 · YOHAKU")
                    .font(.custom("Hiragino Mincho ProN", size: 14))
                    .foregroundStyle(YohakuTheme.inkPrimary)
                    .padding(.leading, 4)

                if vm.coreHotReloadActive {
                    WashiPillBadge("JSC HOT", tint: YohakuTheme.accentMatcha)
                }
            }

            ToolbarItemGroup(placement: .primaryAction) {
                Button { vm.pickAndLoadFolder() } label: {
                    Label("打开图库", systemImage: "folder")
                }
                Button { vm.saveCurrentProject() } label: {
                    Label("保存", systemImage: "square.and.arrow.down")
                }
                .help("保存工程 (⌘S)")

                Button { vm.undo() } label: {
                    Image(systemName: "arrow.uturn.backward")
                }
                .disabled(vm.pastDocs.isEmpty)
                .help("撤销 (⌘Z)")

                Button { vm.redo() } label: {
                    Image(systemName: "arrow.uturn.forward")
                }
                .disabled(vm.futureDocs.isEmpty)
                .help("重做 (⇧⌘Z)")

                Picker("画质", selection: $vm.previewQuality) {
                    ForEach(StudioPreviewQuality.allCases) { q in
                        Text(q.label).tag(q)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 132)
                .onChange(of: vm.previewQuality) { _, _ in
                    vm.recomputeLayoutAndRender()
                }

                Button { vm.showExportSheet = true } label: {
                    Label("导出", systemImage: "square.and.arrow.up")
                }
                .buttonStyle(.borderedProminent)
                .tint(YohakuTheme.accentIndigo)
                .disabled(vm.photos.isEmpty)

                Button {
                    vm.rightOpen.toggle()
                } label: {
                    Image(systemName: "sidebar.right")
                }
                .help("切换右侧检查器")
            }
        }
        .sheet(isPresented: $vm.showExportSheet) {
            ExportSheetView(vm: vm)
        }
        .onDrop(of: [.fileURL], isTargeted: nil) { providers in
            guard let first = providers.first else { return false }
            _ = first.loadObject(ofClass: URL.self) { url, _ in
                guard let url else { return }
                Task { @MainActor in
                    vm.handleIncomingURL(url)
                }
            }
            return true
        }
    }
}

struct WelcomeOverlayView: View {
    @Bindable var vm: StudioViewModel

    var body: some View {
        ZStack {
            YohakuTheme.washiCanvas.opacity(0.94)
            VStack(spacing: 18) {
                Text("余白")
                    .font(.custom("Hiragino Mincho ProN", size: 44))
                    .foregroundStyle(YohakuTheme.inkPrimary)
                Text("YOHAKU · Apple Silicon 原生 Metal XDR 拼图工作台")
                    .font(.system(size: 12.5))
                    .foregroundStyle(YohakuTheme.inkMuted)

                if let err = vm.engineBootError {
                    Text(err)
                        .font(.system(size: 11))
                        .foregroundStyle(.red)
                        .padding(10)
                        .background(YohakuTheme.paperSurface)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                }

                if vm.isScanning {
                    VStack(spacing: 8) {
                        ProgressView(value: Double(vm.scanDone), total: Double(max(1, vm.scanTotal)))
                            .frame(width: 280)
                            .tint(YohakuTheme.accentIndigo)
                        Text(vm.scanProgressText)
                            .font(.system(size: 11.5))
                            .foregroundStyle(YohakuTheme.inkSecondary)
                    }
                    .padding(.top, 8)
                } else {
                    HStack(spacing: 12) {
                        Button {
                            vm.pickAndLoadFolder()
                        } label: {
                            Label("选择照片文件夹", systemImage: "folder.badge.plus")
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(YohakuTheme.accentIndigo)

                        if FileManager.default.fileExists(atPath: "/Users/jie/Pictures/2026") {
                            Button {
                                vm.loadDefaultSampleFolderIfAvailable()
                            } label: {
                                Label("载入 2026 示例图库", systemImage: "photo.on.rectangle.angled")
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                            }
                            .buttonStyle(.bordered)
                        }
                    }

                    Text("也可直接将照片文件夹或 .yohaku.json 工程拖入窗口")
                        .font(.system(size: 10.5))
                        .foregroundStyle(YohakuTheme.inkMuted)
                }
            }
            .padding(36)
        }
    }
}

#Preview("Workspace") {
    StudioWorkspaceView(vm: PreviewFixtures.makePreviewViewModel())
        .frame(width: 1220, height: 760)
}

#Preview("Welcome") {
    WelcomeOverlayView(vm: PreviewFixtures.makePreviewViewModel(withPhotos: false))
        .frame(width: 900, height: 600)
}

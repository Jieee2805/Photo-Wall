import SwiftUI
import YohakuDesignSystem

struct StudioWorkspaceView: View {
    @Bindable var vm: StudioViewModel
    @State private var showProjectsPopover = false
    @State private var showPreviewSettingsPopover = false

    var body: some View {
        ZStack {
            HStack(spacing: 0) {
                if vm.leftOpen && !vm.cleanPreview {
                    LeftSidebarView(vm: vm)
                }

                ZStack {
                    CanvasStageView(vm: vm)

                    if vm.selectedPhotoId != nil && !vm.cleanPreview {
                        VStack {
                            PhotoSelectionBarView(vm: vm)
                                .padding(.top, 12)
                            Spacer()
                        }
                    }

                    if let toast = vm.toastMessage {
                        VStack {
                            Spacer()
                            Text(toast)
                                .font(.system(size: 11.5, weight: .medium))
                                .padding(.horizontal, 14)
                                .padding(.vertical, 7)
                                .yohakuGlass(in: Capsule())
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

            if let lbId = vm.lightboxPhotoId {
                PhotoLightboxView(vm: vm, photoId: lbId)
            }
        }
        .background(YohakuTheme.windowBackground)
        .toolbar {
            ToolbarItemGroup(placement: .navigation) {
                Button { vm.leftOpen.toggle() } label: {
                    Image(systemName: "sidebar.left")
                }
                .help("切换左侧栏")

                Text("余白 · YOHAKU")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(.primary)
                    .padding(.leading, 2)

                Button { vm.pickAndLoadFolder() } label: {
                    Label("切换文件夹", systemImage: "folder")
                        .font(.system(size: 11))
                }

                if !vm.photos.isEmpty {
                    Text("\(vm.folderDisplayName) · \(vm.stats.total) · HDR \(vm.stats.hdrCount) · Live \(vm.stats.liveCount)")
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2.5)
                        .background(YohakuTheme.subtleSurface, in: Capsule())
                }

                if vm.coreHotReloadActive {
                    StudioPillBadge("HOT", tint: YohakuTheme.successAccent)
                }
            }

            ToolbarItemGroup(placement: .primaryAction) {
                Picker("", selection: $vm.interactionMode) {
                    Image(systemName: "hand.draw").tag(StudioInteractionMode.pan)
                    Image(systemName: "cursorarrow.click").tag(StudioInteractionMode.edit)
                }
                .pickerStyle(.segmented)
                .frame(width: 66)
                .help("浏览 (H) / 编辑 (V)")

                Button { vm.undo() } label: { Image(systemName: "arrow.uturn.backward") }
                    .disabled(vm.pastDocs.isEmpty).help("撤销 (⌘Z)")
                Button { vm.redo() } label: { Image(systemName: "arrow.uturn.forward") }
                    .disabled(vm.futureDocs.isEmpty).help("重做 (⇧⌘Z)")

                Button { vm.shuffleSeed() } label: {
                    Label("换一版", systemImage: "shuffle")
                }
                .help("随机重排当前种子")

                Button { vm.toggleLivePreviewAll() } label: {
                    Label("实况", systemImage: vm.livePreviewAll ? "livephoto.play" : "livephoto")
                }
                .tint(vm.livePreviewAll ? YohakuTheme.liveAccent : nil)
                .help("开启/关闭画布实况视频预览（最多16路）")

                Button {
                    let next = !vm.hdrEnabled
                    vm.setNestedValue("tone", "hdrEnabled", next)
                    vm.trueHdrPreview = next
                } label: {
                    Text(vm.hdrEnabled ? "真 HDR 开" : "HDR 关")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(vm.hdrEnabled ? YohakuTheme.hdrAccent : .secondary)
                }
                .help("切换 Metal XDR 真 HDR 渲染开关")

                // Projects popover
                Button { showProjectsPopover.toggle() } label: {
                    Label("工程", systemImage: "tray.full")
                }
                .popover(isPresented: $showProjectsPopover, arrowEdge: .bottom) {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("工程快照").font(.system(size: 12, weight: .semibold))
                            Spacer()
                            Button("保存") { vm.saveCurrentProject() }.controlSize(.small)
                            Button("导入…") { vm.openProjectFilePanel() }.controlSize(.small)
                        }
                        Divider()
                        if vm.savedProjects.isEmpty {
                            Text("暂无已保存工程").font(.caption).foregroundStyle(.secondary).padding(.vertical, 8)
                        } else {
                            ForEach(vm.savedProjects) { proj in
                                HStack {
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(proj.name).font(.system(size: 11.5, weight: .medium)).lineLimit(1)
                                        Text(proj.styleId).font(.system(size: 9.5)).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Button("载入") {
                                        vm.loadProject(from: proj.fileURL)
                                        showProjectsPopover = false
                                    }.controlSize(.mini)
                                    Button {
                                        vm.deleteSavedProject(proj)
                                    } label: {
                                        Image(systemName: "trash").font(.system(size: 10.5)).foregroundStyle(.red)
                                    }.buttonStyle(.plain)
                                }
                            }
                        }
                    }
                    .padding(12)
                    .frame(width: 280)
                }

                // Preview settings popover
                Button { showPreviewSettingsPopover.toggle() } label: {
                    Image(systemName: "gearshape")
                }
                .help("预览与渲染设置")
                .popover(isPresented: $showPreviewSettingsPopover, arrowEdge: .bottom) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("预览设置").font(.system(size: 12, weight: .semibold))
                        StudioSegmentedControl(
                            options: StudioPreviewQuality.allCases.map { .init(id: $0, label: $0.label) },
                            selection: $vm.previewQuality
                        )
                        .onChange(of: vm.previewQuality) { _, _ in
                            vm.recomputeLayoutAndRender()
                        }
                        StudioSwitchRow("移动时保持高清背景", note: "缩放平移时保留 Retina 清晰度", isOn: $vm.crispMotion)
                        StudioSwitchRow(
                            "3D 实体材质 Beta",
                            note: "胶卷盒与固定物使用 SceneKit PBR 渲染",
                            isOn: Binding(
                                get: { vm.usePbr3D },
                                set: { enabled in vm.mutateDocument { $0["materialRenderMode"] = enabled ? "pbr3d" : "classic2d" } }
                            )
                        )
                    }
                    .padding(12)
                    .frame(width: 260)
                }

                Button { vm.showExportSheet = true } label: {
                    Label("导出大图", systemImage: "square.and.arrow.up")
                }
                .buttonStyle(.borderedProminent)
                .disabled(vm.photos.isEmpty)

                Button { vm.rightOpen.toggle() } label: {
                    Image(systemName: "sidebar.right")
                }
                .help("切换右侧检查器")
            }
        }
        .sheet(isPresented: $vm.showExportSheet) {
            ExportSheetView(vm: vm)
        }
        .sheet(isPresented: $vm.momentsPreviewOpen) {
            MomentsPreviewSheetView(vm: vm)
        }
        .onDrop(of: [.fileURL], isTargeted: nil) { providers in
            guard let first = providers.first else { return false }
            _ = first.loadObject(ofClass: URL.self) { url, _ in
                guard let url else { return }
                Task { @MainActor in vm.handleIncomingURL(url) }
            }
            return true
        }
    }
}

struct WelcomeOverlayView: View {
    @Bindable var vm: StudioViewModel

    var body: some View {
        ZStack {
            YohakuTheme.windowBackground.opacity(0.95)
            VStack(spacing: 18) {
                Text("余白")
                    .font(.system(size: 46, weight: .semibold, design: .serif))
                    .foregroundStyle(.primary)
                Text("YOHAKU · Apple Silicon 原生 Metal XDR 拼图工作台")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)

                if let err = vm.engineBootError {
                    Text(err)
                        .font(.system(size: 11))
                        .foregroundStyle(.red)
                        .padding(10)
                        .yohakuCardSurface()
                }

                if vm.isScanning {
                    VStack(spacing: 8) {
                        ProgressView(value: Double(vm.scanDone), total: Double(max(1, vm.scanTotal)))
                            .frame(width: 280)
                        Text(vm.scanProgressText)
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                    }
                } else {
                    HStack(spacing: 12) {
                        Button {
                            vm.pickAndLoadFolder()
                        } label: {
                            Label("选择照片文件夹", systemImage: "folder.badge.plus")
                                .padding(.horizontal, 10).padding(.vertical, 4)
                        }
                        .buttonStyle(.borderedProminent)

                        if FileManager.default.fileExists(atPath: "/Users/jie/Pictures/2026") {
                            Button {
                                vm.loadDefaultSampleFolderIfAvailable()
                            } label: {
                                Label("载入 2026 示例图库", systemImage: "photo.on.rectangle.angled")
                                    .padding(.horizontal, 10).padding(.vertical, 4)
                            }
                            .buttonStyle(.bordered)
                        }
                    }

                    Text("也可直接将照片文件夹或 .yohaku.json 工程拖入窗口")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(36)
        }
    }
}

#Preview("Workspace") {
    StudioWorkspaceView(vm: PreviewFixtures.makePreviewViewModel())
        .frame(width: 1240, height: 760)
}

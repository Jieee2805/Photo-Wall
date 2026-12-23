import SwiftUI
import YohakuDesignSystem

struct StudioWorkspaceView: View {
    @Bindable var vm: StudioViewModel
    @State private var showProjectsPopover = false
    @State private var showPreviewSettingsPopover = false

    private var splitVisibility: Binding<NavigationSplitViewVisibility> {
        Binding(
            get: { (vm.leftOpen && !vm.cleanPreview) ? .all : .detailOnly },
            set: { next in
                let shouldOpen = (next != .detailOnly)
                if vm.leftOpen != shouldOpen { vm.leftOpen = shouldOpen }
            }
        )
    }

    private var inspectorVisibility: Binding<Bool> {
        Binding(
            get: { vm.rightOpen && !vm.cleanPreview },
            set: { next in vm.rightOpen = next }
        )
    }

    var body: some View {
        ZStack {
            NavigationSplitView(columnVisibility: splitVisibility) {
                LeftSidebarView(vm: vm)
                    .navigationSplitViewColumnWidth(min: 248, ideal: 268, max: 320)
            } detail: {
                ZStack {
                    CanvasStageView(vm: vm)

                    if vm.selectedPhotoId != nil && !vm.cleanPreview {
                        VStack {
                            PhotoSelectionBarView(vm: vm)
                                .padding(.top, 14)
                            Spacer()
                        }
                    }

                    if let toast = vm.toastMessage {
                        VStack {
                            Spacer()
                            Text(toast)
                                .font(.system(size: 12, weight: .medium))
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                                .yohakuGlass(in: Capsule())
                                .padding(.bottom, 62)
                        }
                        .allowsHitTesting(false)
                    }

                    if vm.photos.isEmpty {
                        WelcomeOverlayView(vm: vm)
                    }
                }
                .inspector(isPresented: inspectorVisibility) {
                    RightInspectorView(vm: vm)
                        .inspectorColumnWidth(min: 306, ideal: 324, max: 380)
                }
            }
            .navigationTitle("")
            .toolbarRole(.editor)
            .toolbar {
                // Leading navigation group: Folder & library menu + stats
                ToolbarItemGroup(placement: .navigation) {
                    Menu {
                        Button {
                            vm.pickAndLoadFolder()
                        } label: {
                            Label("切换照片文件夹…", systemImage: "folder.badge.plus")
                        }
                        Button {
                            vm.openProjectFilePanel()
                        } label: {
                            Label("打开工程文件…", systemImage: "doc")
                        }
                        Divider()
                        Button {
                            vm.saveCurrentProject()
                        } label: {
                            Label("保存当前工程", systemImage: "square.and.arrow.down")
                        }
                        if !vm.photos.isEmpty {
                            Divider()
                            Text("共 \(vm.stats.total) 张 · HDR \(vm.stats.hdrCount) · 实况 \(vm.stats.liveCount)")
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "folder")
                            Text(vm.photos.isEmpty ? "打开图库" : vm.folderDisplayName)
                                .lineLimit(1)
                        }
                    }
                    .help(vm.photos.isEmpty ? "选择照片文件夹或打开工程" : "图库：\(vm.stats.total) 张 · HDR \(vm.stats.hdrCount) · Live \(vm.stats.liveCount)")

                    if vm.coreHotReloadActive {
                        StudioPillBadge("HOT", tint: YohakuTheme.successAccent)
                    }
                }

                // Centered principal group: Interaction mode + Undo/Redo + Shuffle
                ToolbarItemGroup(placement: .principal) {
                    Picker("模式", selection: $vm.interactionMode) {
                        Image(systemName: "hand.draw")
                            .help("浏览平移 (H)")
                            .tag(StudioInteractionMode.pan)
                        Image(systemName: "cursorarrow.click")
                            .help("选择编辑 (V)")
                            .tag(StudioInteractionMode.edit)
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 78)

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

                    Button { vm.shuffleSeed() } label: {
                        Label("换一版", systemImage: "shuffle")
                    }
                    .help("随机重排当前布局")
                }

                // Trailing primary actions: Live / HDR / Spacer / Projects / Settings / Export / Inspector
                ToolbarItemGroup(placement: .primaryAction) {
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
                        Label(vm.hdrEnabled ? "HDR" : "SDR", systemImage: vm.hdrEnabled ? "sun.max.fill" : "sun.max")
                    }
                    .tint(vm.hdrEnabled ? YohakuTheme.hdrAccent : .secondary)
                    .help("切换 Metal XDR 真 HDR 渲染开关")
                }

                if #available(macOS 26.0, *) {
                    ToolbarSpacer(.fixed, placement: .primaryAction)
                }

                ToolbarItemGroup(placement: .primaryAction) {
                    Button { showProjectsPopover.toggle() } label: {
                        Image(systemName: "tray.full")
                    }
                    .help("工程快照")
                    .popover(isPresented: $showProjectsPopover, arrowEdge: .bottom) {
                        projectsPopoverContent
                    }

                    Button { showPreviewSettingsPopover.toggle() } label: {
                        Image(systemName: "gearshape")
                    }
                    .help("预览与渲染设置")
                    .popover(isPresented: $showPreviewSettingsPopover, arrowEdge: .bottom) {
                        previewSettingsPopoverContent
                    }

                    Button { vm.showExportSheet = true } label: {
                        Label("导出", systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(vm.photos.isEmpty)
                    .help("导出大图与实况 (⌘E)")

                    Button { vm.rightOpen.toggle() } label: {
                        Image(systemName: "sidebar.right")
                    }
                    .help("显示/隐藏右侧检查器")
                }
            }

            if let lbId = vm.lightboxPhotoId {
                PhotoLightboxView(vm: vm, photoId: lbId)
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

    private var projectsPopoverContent: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("工程快照").font(.system(size: 12.5, weight: .semibold))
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
                        }.controlSize(.small)
                        Button {
                            vm.deleteSavedProject(proj)
                        } label: {
                            Image(systemName: "trash").font(.system(size: 11)).foregroundStyle(.red)
                                .frame(width: 24, height: 24)
                                .contentShape(Rectangle())
                        }.buttonStyle(StudioPressButtonStyle(cornerRadius: 6))
                    }
                }
            }
        }
        .padding(14)
        .frame(width: 300)
    }

    private var previewSettingsPopoverContent: some View {
        VStack(alignment: .leading, spacing: 11) {
            Text("预览设置").font(.system(size: 12.5, weight: .semibold))
            StudioSegmentedControl(
                options: StudioPreviewQuality.allCases.map { .init(id: $0, label: $0.label) },
                selection: $vm.previewQuality
            )
            .onChange(of: vm.previewQuality) { _, _ in
                vm.scheduleLayoutAndRender(isInteractiveDrag: false)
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
        .padding(14)
        .frame(width: 270)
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
                        .controlSize(.large)

                        if FileManager.default.fileExists(atPath: "/Users/jie/Pictures/2026") {
                            Button {
                                vm.loadDefaultSampleFolderIfAvailable()
                            } label: {
                                Label("载入 2026 示例图库", systemImage: "photo.on.rectangle.angled")
                                    .padding(.horizontal, 10).padding(.vertical, 4)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.large)
                        }
                    }

                    Text("也可直接将照片文件夹或 .yohaku.json 工程拖入窗口")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(36)
        }
    }
}

#Preview("Workspace") {
    StudioWorkspaceView(vm: PreviewFixtures.makePreviewViewModel())
        .frame(width: 1280, height: 780)
}

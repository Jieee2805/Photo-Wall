import AppKit
import Core
import Export
import Media
import SwiftUI
import UniformTypeIdentifiers

struct ActiveEditor: FocusedValueKey { typealias Value = Session }
extension FocusedValues {
  var studio: Session? {
    get { self[ActiveEditor.self] }
    set { self[ActiveEditor.self] = newValue }
  }
}
public struct StudioCommands: Commands {
  @FocusedValue(\.studio) private var studio
  public init() {}
  private var modalOpen: Bool {
    studio?.showExport == true || studio?.showHistory == true || studio?.lightbox != nil
      || studio?.result != nil
  }
  private var canCommand: Bool { studio != nil && !modalOpen }
  private var hasPhotos: Bool { studio?.library.assets.isEmpty == false }
  public var body: some Commands {
    SidebarCommands()
    CommandGroup(after: .newItem) {
      Button("打开作品…") { studio?.open() }.keyboardShortcut("o")
        .disabled(!canCommand || studio?.busy == true)
      Button("导入照片…") {
        if let studio { studio.presentImport(.photos) }
      }.keyboardShortcut("i").disabled(!canCommand || studio?.busy == true)
      Button("导入文件夹…") { if let studio { studio.presentImport(.folder) } }
        .keyboardShortcut("i", modifiers: [.command, .shift])
        .disabled(!canCommand || studio?.busy == true)
    }
    CommandGroup(replacing: .saveItem) {
      Button("保存作品") { studio?.save() }.keyboardShortcut("s")
        .disabled(!canCommand || studio?.busy == true)
      Button("另存为…") { studio?.save(as: true) }.keyboardShortcut(
        "s", modifiers: [.command, .shift]
      ).disabled(!canCommand || studio?.busy == true)
      Button("打包便携副本…") { studio?.save(pack: true) }
        .disabled(!canCommand || studio?.busy == true)
      Button("导出…") { studio?.openDelivery() }.keyboardShortcut("e").disabled(
        modalOpen || studio?.deliveryAvailable != true)
    }
    CommandGroup(replacing: .undoRedo) {
      Button("撤销") {
        if NSApp.keyWindow?.firstResponder is NSTextView {
          NSApp.sendAction(Selector(("undo:")), to: nil, from: nil)
        } else if !modalOpen {
          studio?.undo()
        }
      }.keyboardShortcut("z").disabled(studio == nil)
      Button("重做") {
        if NSApp.keyWindow?.firstResponder is NSTextView {
          NSApp.sendAction(Selector(("redo:")), to: nil, from: nil)
        } else if !modalOpen {
          studio?.redo()
        }
      }.keyboardShortcut("z", modifiers: [.command, .shift]).disabled(studio == nil)
    }
    CommandMenu("画布") {
      Button("实际像素") { studio?.pixelRequest += 1 }.keyboardShortcut("1")
        .disabled(!canCommand || !hasPhotos)
      Button("适合窗口") { studio?.fit() }.keyboardShortcut("0")
        .disabled(!canCommand || !hasPhotos)
      Button("放大") { if let studio { studio.zoom = studio.zoom * 1.25 } }
        .keyboardShortcut("=").disabled(!canCommand || !hasPhotos)
      Button("缩小") { if let studio { studio.zoom = max(0.16, studio.zoom / 1.25) } }
        .keyboardShortcut("-").disabled(!canCommand || !hasPhotos)
      Button("净览") { studio?.toggleClean() }.keyboardShortcut("p", modifiers: [.command, .shift])
        .disabled(!canCommand || (!hasPhotos && studio?.clean != true))
      Button("切换检查器") { studio?.inspector.toggle() }.keyboardShortcut(
        "i", modifiers: [.command, .option]
      ).disabled(!canCommand)
      Button("原片对比") { studio?.bypass.toggle() }.disabled(!canCommand || !hasPhotos)
      Button("重新排版") { studio?.reshuffle() }.disabled(!canCommand || !hasPhotos)
      Button("重新关联原片…") { studio?.relink() }
        .disabled(!canCommand || !hasPhotos || studio?.busy == true)
    }
  }
}

public struct Workspace: View {
  @State private var state: Session
  public init() { _state = State(initialValue: Session()) }
  init(session: Session) { _state = State(initialValue: session) }
  public var body: some View {
    WorkspaceContent(state: state)

  }
}

private struct WorkspaceContent: View {
  @Environment(\.dismissWindow) private var dismissWindow
  @Environment(\.colorScheme) private var scheme
  @Bindable var state: Session

  var body: some View {
    let s = state
    NavigationSplitView(columnVisibility: $state.visibility) {
      LibrarySidebar(s: s).navigationSplitViewColumnWidth(min: 224, ideal: 252, max: 365)
    } detail: {
      VStack(spacing: 0) {
        if s.library.offline > 0 {
          HStack(spacing: 8) {
            Label(
              "\(s.library.offline) 张原片离线，正在使用预览",
              systemImage: "externaldrive.badge.exclamationmark"
            ).font(.callout)
            Spacer()
            Button("重新关联") { s.relink() }.controlSize(.small)
          }.padding(.horizontal, 12).padding(.vertical, 8).background(.bar)
        }
        if s.library.assets.isEmpty {
          Welcome(s: s)
        } else {
          CanvasView(session: s)
            .overlay { OpeningPreviewOverlay(s: s) }
            .overlay(alignment: .topLeading) { CanvasStatusOverlay(s: s) }
            .overlay(alignment: .top) { CanvasSelectionOverlay(s: s) }
            .overlay(alignment: .bottomTrailing) { CleanExitOverlay(s: s) }
        }
      }
      .overlay(alignment: .bottom) {
        CanvasFooter(s: s).padding(16)
      }
      .studioMotion(s.busy)
      .studioMotion(s.library.assets.isEmpty)
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .dropDestination(for: URL.self) { items, _ in
        if let first = items.first, first.pathExtension.lowercased() == "yohakuwork" {
          s.open(first)
        } else {
          s.importPhotos(items)
        }
        return true
      }
      .inspector(isPresented: $state.inspector) {
        Inspector(s: s).inspectorColumnWidth(min: 324, ideal: 356, max: 458)
      }
    }
    .navigationTitle(s.library.title + (s.dirty ? "（已编辑）" : ""))
    .navigationSubtitle(
      s.library.assets.isEmpty
        ? "余白   YOHAKU"
        : "\(s.library.visibleCount) 张    \(s.library.style == .wall ? "照片墙" : s.library.style.rawValue)"
    )
    .toolbar { if !s.clean { StudioToolbar(s: s) } }
    .frame(minWidth: 960, minHeight: 640)
    .tint(StudioTheme.accent(scheme))
    .focusedSceneValue(\.studio, s)
    .sheet(isPresented: $state.showExport) { ExportSheet(s: s) }
    .sheet(isPresented: $state.showHistory) { History(s: s) }
    .sheet(
      isPresented: Binding(get: { s.lightbox != nil }, set: { if !$0 { s.lightbox = nil } })
    ) {
      Lightbox(s: s)
    }
    .alert(
      "余白", isPresented: Binding(get: { s.notice != nil }, set: { if !$0 { s.notice = nil } })
    ) {
      Button("好") { s.notice = nil }
    } message: {
      Text(s.notice ?? "")
    }
    .sheet(
      isPresented: Binding(get: { s.result != nil }, set: { if !$0 { s.result = nil } })
    ) {
      Results(s: s)
    }
    .onOpenURL { s.open($0) }
    .onDisappear { s.close() }
    .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification))
    { _ in
      s.end()
      s.comparing = false
      s.space = false
    }
    .dismissalConfirmationDialog("作品尚未保存", shouldPresent: s.dirty) {
      Button("保存…") { s.save { dismissWindow() } }
      Button("放弃修改", role: .destructive) {
        s.dirty = false
        dismissWindow()
      }
      Button("取消", role: .cancel) {}
    }
  }
}

private struct OpeningPreviewOverlay: View {
  let s: Session
  var body: some View {
    if let phase = s.openingPreview {
      HStack(spacing: 8) {
        if phase == .waiting {
          ProgressView().controlSize(.small)
          Text("正在显示作品")
        } else {
          Button("重新载入预览", systemImage: "arrow.clockwise") { s.retryPreview() }
            .buttonStyle(.plain)
        }
      }
      .padding(.horizontal, 16).frame(height: 38).glassEffect()
    }
  }
}

private struct CanvasStatusOverlay: View {
  let s: Session
  var body: some View {
    if !s.clean && s.selection.isEmpty {
      CanvasStatusPill(s: s)
        .padding(.leading, 14)
        .padding(.top, 12)
    }
  }
}

private struct CanvasSelectionOverlay: View {
  let s: Session
  var body: some View {
    if !s.clean && !s.selection.isEmpty {
      PhotoSelectionBar(s: s)
        .padding(.top, 12)
    }
  }
}

private struct CleanExitOverlay: View {
  let s: Session
  var body: some View {
    if s.clean {
      Button {
        s.toggleClean()
      } label: {
        Label("退出净览", systemImage: "viewfinder")
          .font(.caption.weight(.medium))
          .padding(.horizontal, 12)
          .padding(.vertical, 7)
      }
      .buttonStyle(.plain)
      .glassEffect()
      .padding(16)
    }
  }
}

private struct CanvasStatusPill: View {
  @Environment(\.colorScheme) private var scheme
  @Bindable var s: Session
  var body: some View {
    let showHDR = s.hdr
    let showLive = s.playing
    let showCompare = s.p.hasGrading || s.bypass || s.comparing
    if showHDR || showLive || showCompare {
      HStack(spacing: 8) {
        if showHDR {
          HStack(spacing: 4) {
            Circle().fill(StudioTheme.hdrGold(scheme)).frame(width: 6, height: 6)
            Text("HDR").font(.caption2.weight(.semibold)).foregroundStyle(
              StudioTheme.hdrGold(scheme))
          }
        }
        if showLive {
          HStack(spacing: 4) {
            Image(systemName: "livephoto").font(.caption2)
            Text("实况中").font(.caption2.weight(.medium))
          }.foregroundStyle(StudioTheme.livePersimmon(scheme))
        }
        if showCompare {
          if showHDR || showLive { Divider().frame(height: 11) }
          Button {
            s.bypass.toggle()
          } label: {
            Text(s.bypass || s.comparing ? "原片对比中" : "对比原片")
              .font(.caption2.weight(.medium))
              .foregroundStyle(
                s.bypass || s.comparing ? StudioTheme.accent(scheme) : .secondary)
          }
          .buttonStyle(.plain)
          .help("按住 \\ 键临时对比未调色原片")
        }
      }
      .padding(.horizontal, 10)
      .padding(.vertical, 5.5)
      .glassEffect()
    }
  }
}

struct StudioToolbar: ToolbarContent {
  @Environment(\.openWindow) private var openWindow
  @Bindable var s: Session
  var body: some ToolbarContent {
    ToolbarItemGroup(placement: .navigation) {
      Menu {
        Button("选择照片…") { s.presentImport(.photos) }
        Button("选择文件夹…") { s.presentImport(.folder) }
        Divider()
        Button("新建作品") { openWindow(id: "workspace") }
      } label: {
        Label("添加照片", systemImage: "photo.badge.plus")
      }
    }
    ToolbarItemGroup(placement: .principal) {
      Picker("工具", selection: $s.editMode) {
        Image(systemName: "hand.draw").tag(false).help("浏览 H").accessibilityLabel("浏览")
        Image(systemName: "cursorarrow").tag(true)
          .help(s.p.style == .wall ? "编辑 V，拖动照片自由移动" : "编辑 V，拖到另一张照片上换位，按住 Option 拖动取景")
          .accessibilityLabel("编辑")
      }.pickerStyle(.segmented).frame(width: 84)
      Button("撤销", systemImage: "arrow.uturn.backward") { s.undo() }.disabled(s.history.isEmpty)
      Button("重做", systemImage: "arrow.uturn.forward") { s.redo() }.disabled(s.future.isEmpty)
      Button("换一版", systemImage: "shuffle") { s.reshuffle() }.disabled(
        s.library.assets.isEmpty)
    }
    ToolbarItemGroup(placement: .primaryAction) {
      Picker(
        "全局材质",
        selection: Binding(
          get: { s.p.decor.depth ? 2 : (s.p.finish.minimal && s.p.printedWall ? 1 : 0) },
          set: { tier in
            s.change { p in
              p.decor.depth = tier == 2
              p.finish.minimal = tier == 1
            }
          })
      ) {
        Text("经典").tag(0)
        if s.p.printedWall { Text("极简").tag(1) }
        Text("3D").tag(2)
      }.pickerStyle(.segmented).labelsHidden().frame(width: s.p.printedWall ? 132 : 96)
        .help("切换经典拟物、极简与真实 3D PBR 材质")
      Toggle("实况", systemImage: "livephoto", isOn: $s.playing).disabled(
        !s.library.hasMovies)
      Toggle("HDR", isOn: $s.hdr)
      Menu {
        Button("打开作品…") { s.open() }
        Button("保存作品") { s.save() }
        Button("打包便携副本…") { s.save(pack: true) }
        Button("快照与最近作品") { s.showHistory = true }
      } label: {
        Label("作品", systemImage: "folder")
      }
    }
    ToolbarSpacer(.fixed, placement: .primaryAction)
    ToolbarItem(placement: .primaryAction) {
      Button {
        s.openDelivery()
      } label: {
        Label {
          Text("导出")
        } icon: {
          Image(systemName: "square.and.arrow.down").font(.system(size: 17, weight: .medium))
        }
        .labelStyle(.titleAndIcon)
        .fixedSize()
      }
      .help("导出照片、实况或视频 (⌘E)")
      .controlSize(.large)
      .buttonStyle(.glass)
      .disabled(!s.deliveryAvailable)
    }
    .sharedBackgroundVisibility(.hidden)
    ToolbarSpacer(.fixed, placement: .primaryAction)
    ToolbarItem(placement: .primaryAction) {
      Button("检查器", systemImage: "sidebar.right") { s.inspector.toggle() }
    }
  }
}

/// The tool bar always uses the canvas centre. Only progress moves up when space runs out.
private struct CanvasFooterLayout: Layout {
  let showsTools: Bool

  private func lift(_ views: Subviews, width: CGFloat) -> CGFloat {
    guard views.count == 2 else { return 0 }
    let tools = views[0].sizeThatFits(.unspecified)
    let progress = views[1].sizeThatFits(.unspecified)
    return (width - tools.width) / 2 < progress.width + 12 ? tools.height + 8 : 0
  }

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
    let width = proposal.width ?? sizes.map(\.width).max() ?? 0
    let height = max(sizes.first?.height ?? 0, (sizes.last?.height ?? 0) + lift(subviews, width: width))
    return CGSize(width: width, height: height)
  }

  func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
    if showsTools {
      subviews.first?.place(at: CGPoint(x: bounds.midX, y: bounds.maxY),
        anchor: .bottom, proposal: .unspecified)
    }
    if subviews.count > (showsTools ? 1 : 0) {
      subviews.last?.place(at: CGPoint(x: bounds.minX, y: bounds.maxY - lift(subviews, width: bounds.width)),
        anchor: .bottomLeading, proposal: ProposedViewSize(width: bounds.width, height: nil))
    }
  }
}

struct CanvasFooter: View {
  @Environment(\.colorScheme) private var scheme
  let s: Session
  var body: some View {
    let showTools = !s.clean && !s.library.assets.isEmpty
    CanvasFooterLayout(showsTools: showTools) {
      if showTools { ViewBar(s: s).fixedSize() }
      if s.busy { progress }
    }
  }
  private var progress: some View {
    HStack(spacing: 8) {
      if s.progress > 0 {
        ProgressView(value: s.progress).frame(width: 76)
      } else { ProgressView().controlSize(.small) }
      Text(s.status).font(.caption.monospacedDigit()).lineLimit(1)
        .foregroundStyle(scheme == .dark ? Color.white : .black)
      Button("取消") { s.job?.cancel() }.controlSize(.small).buttonStyle(.plain)
        .foregroundStyle(StudioTheme.accent(scheme))
    }.padding(.horizontal, 12).frame(height: 36).glassEffect()
  }
}

struct ViewBar: View {
  @Environment(\.colorScheme) private var scheme
  @Bindable var s: Session
  var body: some View {
    HStack(spacing: 11) {
      Button {
        s.zoom = max(0.16, s.zoom / 1.25)
      } label: {
        Image(systemName: "minus").frame(width: 18, height: 18)
      }.help("缩小 (⌘-)").accessibilityLabel("缩小")
      Button(s.zoom.formatted(.percent.precision(.fractionLength(0)))) { s.fit() }
        .font(.caption.monospacedDigit().weight(.medium))
        .frame(minWidth: 42)
        .help("点击适合窗口")
      Button {
        s.zoom = s.zoom * 1.25
      } label: {
        Image(systemName: "plus").frame(width: 18, height: 18)
      }.help("放大 (⌘=)").accessibilityLabel("放大")
      Divider().frame(height: 14)
      Button("适合") { s.fit() }
        .font(.caption.weight(abs(s.zoom - 1) < 0.02 ? .semibold : .regular))
        .foregroundStyle(abs(s.zoom - 1) < 0.02 ? StudioTheme.accent(scheme) : .primary)
      Button("1∶1") { s.pixelRequest += 1 }
        .font(.caption)
        .help("一个图像像素对应一个屏幕像素")
      Divider().frame(height: 14)
      Picker("精度", selection: $s.quality) {
        Text("自动").tag(0)
        Text("快速").tag(1)
        Text("原图").tag(2)
      }.labelsHidden().controlSize(.small).fixedSize().help("预览清晰度")
      Button {
        s.toggleClean()
      } label: {
        Image(systemName: "viewfinder")
      }.help("净览 (⇧⌘P)").accessibilityLabel("净览")
    }
    .buttonStyle(.plain)
    .foregroundStyle(scheme == .dark ? Color.white : .black)
    .padding(.horizontal, 14)
    .frame(height: 36)
    .glassEffect()
  }
}

extension Color {
  init(hex: Int) {
    self.init(
      red: Double((hex >> 16) & 255) / 255, green: Double((hex >> 8) & 255) / 255,
      blue: Double(hex & 255) / 255)
  }
}

public struct StudioSettings: View {
  @AppStorage(PhotoPreviewPreference.key) private var doubleClickPreview = PhotoPreviewPreference.defaultValue
  @AppStorage("autosave") var autosave = true
  @AppStorage("appearance") var appearance = 0
  @AppStorage("defaultFormat") var format = "JPEG"
  @AppStorage("exportQuality") var qualityOut = 0.92
  @AppStorage("defaultStyle") var style = Style.wall.rawValue
  public init() {}
  public var body: some View {
    TabView {
      Form {
        Picker("新作品样式", selection: $style) {
          ForEach(Style.allCases) { t in Text(t.rawValue).tag(t.rawValue) }
        }
        Picker("外观", selection: $appearance) {
          Text("跟随系统").tag(0)
          Text("浅色").tag(1)
          Text("深色").tag(2)
        }
        Toggle("双击预览照片", isOn: $doubleClickPreview)
          .toggleStyle(.switch)
          .help("在画布或照片库中双击照片查看原图。关闭后仍可使用原图按钮或照片库回车键。")
        Toggle("停止编辑 5 秒后自动保存已有作品", isOn: $autosave).toggleStyle(.switch)
      }.tabItem { Label("通用", systemImage: "gear") }
      PerformanceSettings().tabItem { Label("性能与缓存", systemImage: "memorychip") }
      Form {
        Picker(
          "默认格式",
          selection: Binding(get: { Format.preferred(format).rawValue }, set: { format = $0 })
        ) {
          ForEach(Format.deliveryChoices) { f in Text(f.deliveryTitle).tag(f.rawValue) }
        }
        slider("JPEG 品质", $qualityOut, 0.4...1, reset: 0.92)
      }
      .tabItem { Label("导出", systemImage: "square.and.arrow.down") }
    }

    .frame(width: 510, height: 428)
    .padding(20)
    .formStyle(.grouped)
  }
}

private struct StudioMotion<Value: Equatable>: ViewModifier {
  let value: Value
  @Environment(\.accessibilityReduceMotion) var reduced
  func body(content: Content) -> some View {
    content.animation(reduced ? nil : .easeInOut(duration: 0.18), value: value)
  }
}
extension View {
  func studioMotion(_ value: some Equatable) -> some View { modifier(StudioMotion(value: value)) }
}

import Core
import Media
import SwiftUI

struct LibrarySidebar: View {
  @Environment(\.colorScheme) private var scheme
  @Bindable var s: Session
  @State private var photos = false
  @State private var filter = 0
  @State private var sort = 0
  @State private var month = 0
  @State private var camera = ""
  @State private var list = [Asset]()
  @State private var cameras = [String]()
  @State private var months = [Int]()
  private struct Query: Equatable, Sendable {
    let assets: [Asset], edits: [UUID: Adjustment], filter: Int, sort: Int, month: Int,
      camera: String
    @concurrent func results() async -> ([Asset], [String], [Int]) {
      (
        items,
        Set(assets.map(\.camera)).filter { !$0.isEmpty }.sorted(),
        Set(assets.map(\.month)).filter { (1...12).contains($0) }.sorted()
      )
    }
    var items: [Asset] {
      let source = assets.filter { a in
        if month != 0 && a.month != month { return false }
        if !camera.isEmpty && a.camera != camera { return false }
        let edit = edits[a.id]
        switch filter {
        case 1: return a.hdr
        case 2: return a.movie != nil
        case 3: return edit?.hero == true
        case 4: return a.width > a.height
        case 5: return a.width < a.height
        case 6: return edit?.hidden == true
        default: return true
        }
      }
      if sort == 1 { return source.sorted { $0.hue < $1.hue } }
      if sort == 2 {
        return source.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
      }
      return source.sorted { ($0.date ?? .distantPast) < ($1.date ?? .distantPast) }
    }
  }
  var body: some View {
    VStack(spacing: 8) {
      StudioTabs(
        label: "侧栏", selection: $photos,
        items: [(false, "样式模板"), (true, "照片库  \(s.library.assets.count + s.staged.count)")],
        navigation: true
      )
      .padding(.horizontal, 12).padding(.top, 10)
      if !photos {
        TemplateSidebar(s: s)
      } else if !s.staged.isEmpty {
        List(s.staged, id: \.asset.id) { item in
          HStack {
            Thumb(url: item.source.preview, key: item.source.previewKey).frame(
              width: 46, height: 42
            ).clipShape(.rect(cornerRadius: 4))
            Text(item.asset.name).lineLimit(1).truncationMode(.middle)
          }
        }.listStyle(.sidebar)
      } else {
        FlowLayout(spacing: 5, rowSpacing: 5) {
          ForEach(Array(["全部", "HDR", "实况", "主角", "横图", "竖图", "已隐藏"].enumerated()), id: \.offset) {
            i, title in
            StudioChip(title: title, active: filter == i, compact: true) {
              filter = i
            }
          }
        }.padding(.horizontal, 12)
        HStack(spacing: 6) {
          Picker("排序", selection: $sort) {
            Text("时间").tag(0)
            Text("色相").tag(1)
            Text("文件名").tag(2)
          }
          Picker("月份", selection: $month) {
            Text("全月").tag(0)
            ForEach(months.isEmpty ? Array(1...12) : months, id: \.self) { i in
              Text("\(i)月").tag(i)
            }
          }
          if !cameras.isEmpty {
            Picker("相机", selection: $camera) {
              Text("全部机身").tag("")
              ForEach(cameras, id: \.self) { Text($0).tag($0) }
            }
          }
        }.labelsHidden().controlSize(.small).padding(.horizontal, 10)
        HStack {
          Text("显示 \(list.count) / \(s.library.assets.count) 张")
            .font(.caption2.monospacedDigit())
            .foregroundStyle(.secondary)
          Spacer()
          if filter != 0 || month != 0 || !camera.isEmpty {
            Button("重置筛选") {
              filter = 0
              month = 0
              camera = ""
            }.buttonStyle(.plain).font(.caption2).foregroundStyle(StudioTheme.accent(scheme))
          }
        }.padding(.horizontal, 12)
        let query = Query(
          assets: s.library.assets, edits: filter == 3 || filter == 6 ? s.library.edits : [:],
          filter: filter, sort: sort, month: month, camera: camera)
        PhotoRows(session: s, items: list)
          .transaction { $0.animation = nil }
          .task(id: query) {
            let result = await query.results()
            guard !Task.isCancelled else { return }
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) {
              if cameras != result.1 { cameras = result.1 }
              if months != result.2 { months = result.2 }
              if list != result.0 { list = result.0 }
            }
          }.overlay {
            if list.isEmpty {
              ContentUnavailableView(
                "无匹配照片", systemImage: "photo", description: Text("请更改筛选条件或导入照片"))
            }
          }
        LibrarySelectionFooter(s: s, list: list)
      }
      Divider()
      Button {
        s.presentImport(.folder)
      } label: {
        Label("导入文件夹", systemImage: "folder.badge.plus").frame(maxWidth: .infinity)
      }.controlSize(.large).padding(.horizontal, 12).padding(.bottom, 10)
    }
    .onChange(of: s.staged.isEmpty) { _, empty in if !empty { photos = true } }
    .onChange(of: s.library.assets.isEmpty) { _, empty in if !empty { photos = true } }
  }
}

private struct LibrarySelectionFooter: View {
  let s: Session
  let list: [Asset]
  var body: some View {
    HStack(spacing: 6) {
      Button("全选") { s.selection = Set(list.map(\.id)) }.controlSize(.small)
      Button("清空") { s.selection = [] }.controlSize(.small)
      Spacer()
      Menu("批量") {
        Button("设为主角") { s.adjust { $0.hero = true } }
        Button("取消主角") { s.adjust { $0.hero = false } }
        Button("隐藏") { s.adjust { $0.hidden = true } }
        Button("恢复") { s.adjust { $0.hidden = false } }
      }.controlSize(.small).disabled(s.selection.isEmpty)
    }.padding(.horizontal, 10)
  }
}

import Composition
import Core
import Export
import Media
import Rendering
import SwiftUI
import UniformTypeIdentifiers

struct Results: View {
  @State private var candidate: URL?
  @State private var message = ""
  @State private var adding = false
  let s: Session
  @Environment(\.dismiss) var dismiss
  var body: some View {
    VStack(alignment: .leading) {
      Text("完成 \(s.result?.files.count ?? 0) 项").font(.title2)
      List {
        ForEach(s.result?.files ?? [], id: \.self) { url in
          let movie = s.result?.pairedMovies[url]
          HStack {
            VStack(alignment: .leading) {
              Text(url.lastPathComponent).lineLimit(1).truncationMode(.middle)
              if let movie {
                Button("播放 MOV") { NSWorkspace.shared.open(movie) }.buttonStyle(.link)
              }
              if let info = s.result?.details[url] {
                Text(
                  [
                    DeliveryText.dimensions([info.size]),
                    info.bytes.map { DeliveryText.mb(Double($0) / 1e6) }, info.video,
                  ]
                  .compactMap { $0 }.joined(separator: "  ")
                ).font(.caption).foregroundStyle(.secondary)
              }
              if let skipped = s.result?.skipped[url] {
                DisclosureGroup("有 \(skipped.count) 路未完整播放，缺失帧保留静态照片") {
                  ForEach(skipped.indices, id: \.self) { i in Text(skipped[i]).font(.caption) }
                }.foregroundStyle(.orange)
              }
            }
            if let n = s.result?.liveCounts[url] {
              Text("动态 \(n) / \(n + (s.result?.skipped[url]?.count ?? 0))").foregroundStyle(
                .secondary)
            }
            Spacer()
            if movie != nil || url.pathExtension == "livp" { Button("添加到照片…") { candidate = url }.disabled(adding) }
            Button("在 Finder 中显示") { NSWorkspace.shared.activateFileViewerSelecting([url] + (movie.map { [$0] } ?? [])) }
          }
        }
        ForEach(s.result?.errors ?? [], id: \.self) { Text($0).foregroundStyle(.red) }
      }
      if !message.isEmpty { Text(message).foregroundStyle(.secondary) }
      HStack {
        if let file = s.result?.files.first {
          Button("打开导出文件夹") { NSWorkspace.shared.open(file.deletingLastPathComponent()) }
        }
        Spacer()
        Button("完成") { dismiss() }.keyboardShortcut(.defaultAction).disabled(adding)
      }
    }.padding(20).frame(width: 670, height: 420)
      .confirmationDialog(
        "将这一个实况作品添加到系统照片图库？",
        isPresented: Binding(get: { candidate != nil }, set: { if !$0 { candidate = nil } }),
        titleVisibility: .visible, presenting: candidate
      ) { url in
        Button("添加到照片") {
          adding = true
          message = "正在添加…"
          Task {
            defer { adding = false }
            do {
              try await LiveArchive.addToPhotos(url)
              message = "已添加实况作品"
            } catch { message = error.localizedDescription }
          }
        }
        Button("取消", role: .cancel) {}
      }
  }
}
struct History: View {
  @Bindable var s: Session
  @Environment(\.dismiss) var dismiss
  var body: some View {
    VStack {
      List {
        Section("作品快照  随作品保存") {
          ForEach(s.snapshots.indices, id: \.self) { i in
            HStack {
              Text("\(i+1)  " + s.snapshots[i].name)
              Spacer()
              Button("恢复") {
                guard s.snapshots.indices.contains(i) else { return }
                let item = s.snapshots[i]
                s.selection = []
                s.sticker = nil
                s.pickingPlace = false
                s.playing = false
                s.change { $0 = item }
                dismiss()
              }
              Button("移除") {
                guard s.snapshots.indices.contains(i) else { return }
                s.snapshots.remove(at: i)
                s.dirty = true
              }
            }
          }
        }
        Section("最近打开") {
          ForEach(NSDocumentController.shared.recentDocumentURLs, id: \.self) { u in
            HStack {
              Button(u.lastPathComponent) {
                dismiss()
                s.open(u)
              }
              Spacer()
              Button("在 Finder 显示") { NSWorkspace.shared.activateFileViewerSelecting([u]) }
            }
          }
        }
      }
      HStack {
        Button("新建快照") {
          s.snapshots.append(s.p)
          s.dirty = true
        }
        Spacer()
        Button("完成") { dismiss() }.keyboardShortcut(.defaultAction)
      }
    }.padding().frame(width: 440, height: 370)
  }
}

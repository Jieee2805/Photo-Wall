import Composition
import Core
import Media
import Rendering
import SwiftUI

/// Use one full-scene render. Cutting the reduced raster keeps the same order,
/// overlap and global composition as Writer, including unequal divisions.
enum SliceProof {
  @concurrent static func render(_ project: Project, sources: [UUID: Source]) async throws
    -> [CGImage]
  {
    let image = try await compose(project, sources: sources)
    return try split(image, project.slices, size: Spread(project).size)
  }
  @concurrent static func compose(_ project: Project, sources: [UUID: Source]) async throws
    -> CGImage
  {
    try Task.checkCancellation()
    let scene = Spread(project)
    let gpu = try MetalStudio()
    let scale = min(1, 1080 / scene.longEdge)
    let w = max(1, Int((scene.size.width * scale).rounded()))
    let h = max(1, Int((scene.size.height * scale).rounded()))
    await gpu.prepare(project.visible, sources: sources, hdr: false)
    try Task.checkCancellation()
    let texture = try gpu.draw(
      project, spread: scene, sources: sources,
      view: Viewport(scene.bounds, hdr: false, quality: 256),
      width: w, height: h)
    try Task.checkCancellation()
    let raster = gpu.read(texture)
    guard let image = CIContext().createCGImage(raster, from: raster.extent) else {
      throw StudioError("无法生成画布预览")
    }
    return image
  }
  static func split(_ image: CGImage, _ slices: Slices, size: CGSize) throws -> [CGImage] {
    let w = image.width
    let h = image.height
    let transform = CGAffineTransform(
      scaleX: CGFloat(w) / size.width, y: CGFloat(h) / size.height)
    return try slices.tiles(size).map { tile in
      try Task.checkCancellation()
      // Round both sides of a shared boundary identically. Expanding every
      // fractional rectangle outward would duplicate pixels at a seam.
      guard !tile.isEmpty else { throw StudioError("切片尺寸无效，请重新调整分隔线") }
      let r = tile.applying(transform)
      let x = min(CGFloat(w - 1), r.minX.rounded())
      let y = min(CGFloat(h - 1), r.minY.rounded())
      let box = CGRect(
        x: x, y: y, width: max(1, r.maxX.rounded() - x), height: max(1, r.maxY.rounded() - y))
      guard let crop = image.cropping(to: box) else {
        throw StudioError("切片过小，请重新调整分隔线")
      }
      return crop
    }
  }
}

struct Moments: View {
  let s: Session
  let back: () -> Void
  let proceed: () -> Void
  @State private var images = [CGImage]()
  @State private var error = ""
  @State private var focus: Int?
  @State private var square = true

  var body: some View {
    let grid = s.p.slices
    let tiles = grid.tiles(s.scene.size)
    VStack(spacing: 14) {
      HStack {
        VStack(alignment: .leading, spacing: 4) {
          Text("朋友圈实景预览").font(.title2.bold())
          Text("\(grid.rowCount) 行 × \(grid.columnCount) 列  点击任意切片检查切缝").font(.callout)
            .foregroundStyle(.secondary)
        }
        Spacer()
        if focus == nil {
          StudioTabs(label: "缩略方式", selection: $square,
            items: [(true, "朋友圈"), (false, "原比例")]).frame(width: 148)
        }
      }
      if let focus, images.indices.contains(focus) {
        Image(decorative: images[focus], scale: 1).resizable().scaledToFit()
          .frame(maxWidth: .infinity, maxHeight: .infinity)
          .onTapGesture { self.focus = nil }
        HStack {
          Button("上一片", systemImage: "chevron.left") {
            self.focus = (focus + images.count - 1) % images.count
          }.keyboardShortcut(.leftArrow, modifiers: [])
          Spacer()
          Text(
            String(format: "%02d / %02d", focus + 1, images.count) + "  "
              + DeliveryText.dimensions([tiles[focus].size])
          )
          .monospacedDigit()
          Spacer()
          Button("下一片", systemImage: "chevron.right") { self.focus = (focus + 1) % images.count }
            .keyboardShortcut(.rightArrow, modifiers: [])
        }
      } else if !images.isEmpty {
        ScrollView {
          HStack(alignment: .top, spacing: 12) {
            Text("余").font(.title3).foregroundStyle(.white).frame(width: 38, height: 38)
              .background(Color(red: 0.24, green: 0.4, blue: 0.38), in: .rect(cornerRadius: 8))
            VStack(alignment: .leading, spacing: 9) {
              Text("余白  YOHAKU").fontWeight(.semibold).foregroundStyle(
                Color(red: 0.29, green: 0.37, blue: 0.52))
              Text(s.p.name).font(.body).foregroundStyle(.black).lineLimit(2)
              MomentsGrid(images: images, columns: grid.columnCount, square: square) { focus = $0 }
              Text("刚刚").font(.caption).foregroundStyle(Color(white: 0.43))
            }
          }.frame(width: 386).padding(20).frame(maxWidth: .infinity)
        }.background(.white, in: .rect(cornerRadius: 12))
      } else if !error.isEmpty {
        ContentUnavailableView(
          "预览失败", systemImage: "exclamationmark.triangle", description: Text(error))
      } else {
        ProgressView("正在合成预览…").frame(maxWidth: .infinity, maxHeight: .infinity)
      }
      HStack {
        Button(focus == nil ? "返回微调" : "返回全图") {
          if focus == nil { back() } else { self.focus = nil }
        }.keyboardShortcut(.cancelAction)
        Spacer()
        Text("SDR 缩略预览").font(.caption).foregroundStyle(.secondary)
        Spacer()
        Button("前往导出", action: proceed).buttonStyle(.borderedProminent).keyboardShortcut(
          .defaultAction)
      }
    }.padding(20).frame(width: 580, height: 580)
      .task {
        do {
          images = try await s.sliceCache.tiles(
            s.p, sources: s.sources, generation: s.presentedGeneration, size: s.scene.size)
        } catch {
          if !Task.isCancelled { self.error = error.localizedDescription }
        }
      }
  }
}

private struct MomentsGrid: View {
  let images: [CGImage]
  let columns: Int
  let square: Bool
  let inspect: (Int) -> Void
  @State private var hovered: Int?

  var body: some View {
    let rows = images.count / columns
    let total = images.prefix(columns).reduce(0) { $0 + $1.width }
    let width = 336 - 4 * CGFloat(columns - 1)
    VStack(spacing: 4) {
      ForEach(0..<rows, id: \.self) { row in
        HStack(spacing: 4) {
          ForEach(0..<columns, id: \.self) { col in
            let i = row * columns + col
            let image = images[i]
            let w =
              square ? width / CGFloat(columns) : width * CGFloat(image.width) / CGFloat(total)
            let h = square ? w : w * CGFloat(image.height) / CGFloat(image.width)
            Button {
              inspect(i)
            } label: {
              Image(decorative: image, scale: 1).resizable().scaledToFill()
                .frame(width: w, height: h).clipped().contentShape(Rectangle())
                .overlay(alignment: .bottomTrailing) {
                  if hovered == i {
                    Text(String(format: "%02d", i + 1)).font(.caption2.monospacedDigit())
                      .foregroundStyle(.white).padding(3).background(
                        .black.opacity(0.55), in: .rect(cornerRadius: 3)
                      ).padding(3)
                  }
                }
            }.buttonStyle(.plain)
              .onHover { if $0 { hovered = i } else if hovered == i { hovered = nil } }
              .accessibilityLabel("第 \(i+1) 片")
          }
        }
      }
    }
  }
}

/// A session shares one low resolution composite between all cuts and previews.
actor SliceCache {
  private var nextToken = 0
  private var request: (token: Int, project: Project, generation: Int, task: Task<CGImage, Error>)?
  private func prepare(_ p: Project, sources: [UUID: Source], generation: Int) -> (
    Int, Task<CGImage, Error>
  ) {
    var base = p
    base.slices = Slices()
    if let existing = request, existing.project == base && existing.generation == generation {
      return (existing.token, existing.task)
    }
    request?.task.cancel()
    nextToken &+= 1
    let token = nextToken
    let project = base
    let task = Task.detached(priority: .userInitiated) {
      try await SliceProof.compose(project, sources: sources)
    }
    request = (token, project, generation, task)
    return (token, task)
  }
  func warm(_ p: Project, sources: [UUID: Source], generation: Int) {
    guard !Task.isCancelled, !p.assets.isEmpty else { return }
    _ = prepare(p, sources: sources, generation: generation)
  }
  func clear() {
    request?.task.cancel()
    request = nil
  }
  func tiles(_ p: Project, sources: [UUID: Source], generation: Int, size: CGSize) async throws
    -> [CGImage]
  {
    let (token, task) = prepare(p, sources: sources, generation: generation)
    let image: CGImage
    do {
      image = try await task.value
    } catch {
      if request?.token == token { request = nil }
      throw error
    }
    try Task.checkCancellation()
    return try SliceProof.split(image, p.slices, size: size)
  }
  deinit { request?.task.cancel() }
}

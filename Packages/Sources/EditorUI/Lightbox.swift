import AVFoundation
import Core
import Media
import SwiftUI

struct Lightbox: View {
  @Bindable var s: Session
  @State private var image: CGImage?
  @State private var player: AVPlayer?
  @State private var video = false
  @State private var proof = 0

  private func cycle(_ delta: Int) {
    guard let i = s.library.assets.firstIndex(where: { $0.id == s.lightbox }) else { return }
    let n = s.library.assets.count
    s.lightbox = s.library.assets[(i + delta + n) % n].id
  }
  var body: some View {
    VStack(spacing: 0) {
      HStack {
        Button("上一张", systemImage: "chevron.left") { cycle(-1) }.keyboardShortcut(
          .leftArrow, modifiers: [])
        Button("下一张", systemImage: "chevron.right") { cycle(1) }.keyboardShortcut(
          .rightArrow, modifiers: [])
        Text(s.library.assets.first { $0.id == s.lightbox }?.name ?? "").lineLimit(1)
          .truncationMode(.middle).frame(maxWidth: .infinity)
        StudioTabs(label: "显示范围", selection: $proof,
          items: [(0, "快速 HDR"), (1, "原图 HDR"), (2, "SDR 基准")])
          .frame(width: 252).disabled(video)
        if let id = s.lightbox, s.sources[id]?.original == nil {
          Text("仅预览副本").foregroundStyle(.secondary)
        }
        if let player {
          Button(video ? "返回静图" : "播放实况") {
            video.toggle()
            if video {
              player.seek(to: .zero)
              player.play()
            } else {
              player.pause()
            }
          }
        }
        Button("关闭") { s.lightbox = nil }.keyboardShortcut(.cancelAction)
      }.padding()
      ZStack {
        ProofDisplay(image: image, hdr: proof != 2, player: video ? player : nil)
        if image == nil { ProgressView() }
      }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }.frame(minWidth: 800, minHeight: 560)
      .task(id: (s.lightbox?.uuidString ?? "") + String(proof)) {
        player?.pause()
        player = nil
        video = false
        image = nil
        guard let id = s.lightbox, let src = s.sources[id], let u = src.original ?? src.preview
        else { return }
        let mode = proof
        let work = Task.detached(priority: .userInitiated) {
          mode == 2
            ? Library.thumbnail(u, 16384) : GainMapDecode.proof(u, edge: mode == 0 ? 1280 : 16384)
        }
        let result = await withTaskCancellationHandler {
          await work.value
        } onCancel: {
          work.cancel()
        }
        guard !Task.isCancelled else { return }
        guard let result else {
          s.lightbox = nil
          s.notice = "原图不可用"
          return
        }
        image = result
        guard src.hasMovie else { return }
        let movieWork = Task.detached(priority: .userInitiated) { try? src.movieURL() }
        let clip = await withTaskCancellationHandler {
          await movieWork.value
        } onCancel: {
          movieWork.cancel()
        }
        guard !Task.isCancelled, let clip else { return }
        player = AVPlayer(url: clip)
      }.onReceive(NotificationCenter.default.publisher(for: .AVPlayerItemDidPlayToEndTime)) {
        event in
        if let item = event.object as? AVPlayerItem, item === player?.currentItem { video = false }
      }.onDisappear {
        player?.pause()
        player = nil
      }
  }
}

private struct ProofDisplay: NSViewRepresentable {
  let image: CGImage?
  let hdr: Bool
  let player: AVPlayer?
  func makeNSView(context: Context) -> ProofViewport { ProofViewport() }
  func updateNSView(_ view: ProofViewport, context: Context) {
    view.display(image, hdr: hdr, player: player)
  }
  static func dismantleNSView(_ view: ProofViewport, coordinator: ()) {
    view.display(nil, hdr: false, player: nil)
  }
}

/// Keep a single layer tree when switching from a still to its paired movie.
final class ProofViewport: NSView {
  private let still = CALayer()
  private let movie = AVPlayerLayer()
  private var current: CGImage?
  private var scale = 1.0
  private var offset = CGPoint.zero
  override init(frame: NSRect) {
    super.init(frame: frame)
    wantsLayer = true
    layer?.masksToBounds = true
    still.contentsGravity = .resizeAspect
    movie.videoGravity = .resizeAspect
    layer?.addSublayer(still)
    layer?.addSublayer(movie)
  }
  required init?(coder: NSCoder) { nil }
  func display(_ image: CGImage?, hdr: Bool, player: AVPlayer?) {
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    defer { CATransaction.commit() }
    still.contentsFormat = hdr ? .RGBA16Float : .RGBA8Uint
    if current !== image {
      current = image
      still.contents = image
      scale = 1
      offset = .zero
    }
    still.preferredDynamicRange = hdr ? .high : .standard
    movie.player = player
    movie.isHidden = player == nil
    needsLayout = true
  }
  override func layout() {
    super.layout()
    let dx = bounds.width * (scale - 1) / 2
    let dy = bounds.height * (scale - 1) / 2
    offset.x = min(dx, max(-dx, offset.x))
    offset.y = min(dy, max(-dy, offset.y))
    let box = bounds.insetBy(dx: -dx, dy: -dy).offsetBy(dx: offset.x, dy: offset.y)
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    still.frame = box
    movie.frame = box
    CATransaction.commit()
  }
  private func zoom(_ by: Double, _ event: NSEvent) {
    let point = convert(event.locationInWindow, from: nil)
    let next = min(Session.maximumZoom, max(1, scale * by))
    offset.x += (point.x - bounds.midX - offset.x) * (1 - next / scale)
    offset.y += (point.y - bounds.midY - offset.y) * (1 - next / scale)
    scale = next
    needsLayout = true
  }
  override func magnify(with event: NSEvent) { zoom(1 + event.magnification, event) }
  override func scrollWheel(with event: NSEvent) {
    if event.hasPreciseScrollingDeltas && !event.modifierFlags.contains(.command) {
      offset.x += event.scrollingDeltaX
      offset.y -= event.scrollingDeltaY
      needsLayout = true
    } else {
      zoom(exp(event.scrollingDeltaY * 0.08), event)
    }
  }
  override func mouseDragged(with event: NSEvent) {
    offset.x += event.deltaX
    offset.y -= event.deltaY
    needsLayout = true
  }
  override func mouseDown(with event: NSEvent) {
    if event.clickCount == 2 { zoom(scale == 1 ? 2 : 1 / scale, event) }
  }
}

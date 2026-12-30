import Core
import SwiftUI

/// Only the frequent commands stay in the canvas. The menu retains the full
/// filename and less common actions even when the inspector narrows the view.
struct PhotoSelectionBar: View {
  @Environment(\.colorScheme) private var scheme
  let s: Session

  var body: some View {
    let photo = s.selection.count == 1 ? s.picked : nil
    ViewThatFits(in: .horizontal) {
      controls(photo, compact: false)
      controls(photo, compact: true)
    }
    .font(.system(size: 14, weight: .medium))
    .buttonStyle(.borderless)
    .foregroundStyle(.primary)
    .glassEffect(.regular, in: .capsule)
    .padding(.horizontal, 8)
  }

  private func controls(_ photo: Asset?, compact: Bool) -> some View {
    HStack(spacing: 2) {
      if let photo {
        Button { s.lightbox = photo.id } label: {
          Label("原图", systemImage: "magnifyingglass")
            .font(.callout.weight(.medium))
            .padding(.horizontal, 6).frame(height: 30)
            .contentShape(.rect)
        }
        .help("查看原图  " + photo.name)
        .accessibilityLabel("查看原图 " + photo.name)
        if s.sources[photo.id]?.hasMovie == true {
          let playing = s.solo == photo.id
          action(playing ? "暂停实况" : "播放实况", playing ? "pause.fill" : "livephoto",
            tint: playing ? StudioTheme.livePersimmon(scheme) : .primary) { s.playOnly(photo.id) }
        }
      } else {
        Text("已选 \(s.selection.count) 张").font(.callout.weight(.medium)).monospacedDigit()
          .padding(.horizontal, 6)
      }
      separator
      let marked = photo.flatMap { s.p.edits[$0.id] }?.hero == true
      action(marked ? "取消主角" : "设为主角", marked ? "star.fill" : "star",
        tint: marked ? StudioTheme.hdrGold(scheme) : .primary) { s.adjust { $0.hero.toggle() } }
      if !compact {
        action("向左旋转 3°", "rotate.left") { rotate(-3) }
        action("向右旋转 3°", "rotate.right") { rotate(3) }
        separator
        action("上一层", "square.2.layers.3d.top.filled") { s.stepLayer(forward: true) }
        action("下一层", "square.2.layers.3d.bottom.filled") { s.stepLayer(forward: false) }
      }
      Menu {
        if let photo {
          Text(photo.name)
          Divider()
        }
        if compact {
          Button("向左旋转 3°") { rotate(-3) }
          Button("向右旋转 3°") { rotate(3) }
          Divider()
          Button("上一层") { s.stepLayer(forward: true) }
          Button("下一层") { s.stepLayer(forward: false) }
        }
        Button("置于顶层") { s.layer(front: true) }
        Button("置于底层") { s.layer(front: false) }
        Divider()
        Button("还原位置、大小和旋转") {
          let ids = s.selection
          s.change { project in
            project.restorePhotoSlots(ids)
            project.adjust(ids) {
              $0.x = 0
              $0.y = 0
              $0.scale = 1
              $0.angle = 0
            }
          }
        }
        Button("隐藏所选照片", systemImage: "eye.slash") {
          s.adjust { $0.hidden = true }
          s.selection = []
        }
      } label: {
        Image(systemName: "ellipsis").frame(width: 30, height: 30).contentShape(.rect)
      }
      .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
      .accessibilityLabel("更多照片操作").help("更多照片操作")
      separator
      action("取消选择 (Esc)", "xmark") { s.selection = [] }
    }
    .padding(.horizontal, 8).padding(.vertical, 4)
    .fixedSize()
  }

  private var separator: some View {
    Divider().frame(height: 16).padding(.horizontal, 4)
  }

  private func rotate(_ degrees: Double) {
    s.adjust { $0.angle += degrees }
  }

  private func action(
    _ title: String, _ symbol: String, tint: Color = .primary, perform: @escaping () -> Void
  ) -> some View {
    Button(action: perform) {
      Image(systemName: symbol).foregroundStyle(tint)
        .frame(width: 30, height: 30).contentShape(.rect)
    }
    .help(title).accessibilityLabel(title)
  }
}

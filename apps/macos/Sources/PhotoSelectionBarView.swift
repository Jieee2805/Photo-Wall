import SwiftUI
import YohakuCoreBridge
import YohakuDesignSystem

struct PhotoSelectionBarView: View {
    @Bindable var vm: StudioViewModel

    var body: some View {
        if let selId = vm.selectedPhotoId,
           let asset = vm.photos.first(where: { $0.id == selId }),
           let item = vm.placed.first(where: { $0.photoId == selId }) {
            let isHero = vm.heroIds.contains(selId)
            let isPlaying = vm.playingLiveIds.contains(selId)
            let freeform = vm.styleId == "photowall"
            let curFrame = item.frameOverride ?? vm.stringValue("photowall", "frame", default: "galleryMat")
            let curFastener = item.fastenerOverride ?? vm.stringValue("photowall", "fastener", default: "washiTape")

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    HStack(spacing: 6) {
                        AsyncThumbImage(url: vm.thumbnail320URL(for: selId), fallbackHex: asset.dominantHex)
                            .frame(width: 26, height: 26)
                            .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                        VStack(alignment: .leading, spacing: 0.5) {
                            Text(asset.fileName)
                                .font(.system(size: 11, weight: .medium))
                                .lineLimit(1)
                                .frame(maxWidth: 100, alignment: .leading)
                            Text("\(asset.width)×\(asset.height)\(asset.isHDR ? String(format: " · HDR %.1f×", asset.headroom) : "")")
                                .font(.system(size: 9.5, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.trailing, 4)

                    Divider().frame(height: 18)

                    barButton("原图/HDR", icon: "arrow.up.left.and.arrow.down.right") {
                        vm.lightboxPhotoId = selId
                    }
                    barButton("裁切/调色", icon: "slider.horizontal.3") {
                        vm.rightTab = .tone
                        vm.rightOpen = true
                    }
                    barIcon(isHero ? "star.fill" : "star", help: "设为视觉主角照片", tint: isHero ? YohakuTheme.hdrAccent : .primary) {
                        vm.toggleHero(photoId: selId)
                    }

                    if asset.isLive {
                        barButton(isPlaying ? "停止" : "实况", icon: isPlaying ? "stop.fill" : "play.fill", tint: isPlaying ? YohakuTheme.liveAccent : .primary) {
                            vm.togglePlayLive(photoId: selId)
                        }
                    }

                    if freeform {
                        Divider().frame(height: 16)
                        barIcon("rotate.left", help: "逆时针旋转 3°") {
                            vm.commitPhotoTransform(id: selId, changes: ["rotation": ((item.rotation - 3) * 10).rounded() / 10])
                        }
                        barIcon("rotate.right", help: "顺时针旋转 3°") {
                            vm.commitPhotoTransform(id: selId, changes: ["rotation": ((item.rotation + 3) * 10).rounded() / 10])
                        }
                        barIcon("square.3.layers.3d.top.filled", help: "置于顶层") { vm.bringToFront(id: selId) }
                        barIcon("square.3.layers.3d.bottom.filled", help: "置于底层") { vm.sendToBack(id: selId) }

                        Menu {
                            ForEach(vm.catalog.frames) { f in
                                Button(f.label) { vm.updatePhotoOverride(id: selId, changes: ["frameOverride": f.id]) }
                            }
                        } label: {
                            Text(vm.catalog.frames.first(where: { $0.id == curFrame })?.label ?? "相框")
                                .font(.system(size: 11))
                                .padding(.horizontal, 6)
                                .frame(minHeight: 26)
                        }
                        .menuStyle(.borderlessButton)
                        .fixedSize()

                        Menu {
                            ForEach(vm.catalog.fasteners) { f in
                                Button(f.label) { vm.updatePhotoOverride(id: selId, changes: ["fastenerOverride": f.id]) }
                            }
                        } label: {
                            Text(vm.catalog.fasteners.first(where: { $0.id == curFastener })?.label ?? "固定物")
                                .font(.system(size: 11))
                                .padding(.horizontal, 6)
                                .frame(minHeight: 26)
                        }
                        .menuStyle(.borderlessButton)
                        .fixedSize()
                    }

                    Divider().frame(height: 16)
                    barIcon("arrow.counterclockwise", help: "重置此照片手动调整") { vm.resetPhotoOverride(id: selId) }
                    barIcon("eye.slash", help: "隐藏此照片") {
                        vm.toggleHidden(photoId: selId)
                        vm.selectedPhotoId = nil
                    }
                    barIcon("xmark", help: "取消选中") { vm.selectedPhotoId = nil }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
            }
            .fixedSize(horizontal: true, vertical: false)
            .yohakuGlass(in: RoundedRectangle(cornerRadius: 12, style: .continuous), interactive: true)
        }
    }

    private func barButton(_ title: String, icon: String, tint: Color = .primary, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.system(size: 11))
                .foregroundStyle(tint)
                .padding(.horizontal, 7)
                .frame(minHeight: 26)
                .contentShape(RoundedRectangle(cornerRadius: 6))
        }
        .buttonStyle(StudioPressButtonStyle(cornerRadius: 6))
    }

    private func barIcon(_ icon: String, help: String, tint: Color = .primary, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(tint)
                .frame(width: 26, height: 26)
                .contentShape(RoundedRectangle(cornerRadius: 6))
        }
        .buttonStyle(StudioPressButtonStyle(cornerRadius: 6))
        .help(help)
    }
}

#Preview("Selection Bar") {
    let vm = PreviewFixtures.makePreviewViewModel()
    vm.selectedPhotoId = vm.photos.first?.id
    vm.placed = vm.photos.prefix(1).map {
        PlacedPhotoModel(photoId: $0.id, x: 400, y: 300, width: 300, height: 225)
    }
    return PhotoSelectionBarView(vm: vm)
        .padding()
        .background(YohakuTheme.canvasDesk)
}

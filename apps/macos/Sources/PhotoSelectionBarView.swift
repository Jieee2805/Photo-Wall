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
                HStack(spacing: 6) {
                    // Thumbnail + filename/dims
                    HStack(spacing: 6) {
                        if let url = vm.thumbnail320URL(for: selId),
                           let img = NSImage(contentsOf: url) {
                            Image(nsImage: img)
                                .resizable()
                                .aspectRatio(contentMode: .fill)
                                .frame(width: 24, height: 24)
                                .clipShape(RoundedRectangle(cornerRadius: 4.5, style: .continuous))
                        } else {
                            RoundedRectangle(cornerRadius: 4.5)
                                .fill(Color(hexString: asset.dominantHex))
                                .frame(width: 24, height: 24)
                        }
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

                    Button {
                        vm.lightboxPhotoId = selId
                    } label: {
                        Label("原图/HDR", systemImage: "arrow.up.left.and.arrow.down.right")
                            .font(.system(size: 11))
                    }
                    .buttonStyle(.borderless)

                    Button {
                        vm.rightTab = .tone
                        vm.rightOpen = true
                    } label: {
                        Label("裁切/调色", systemImage: "slider.horizontal.3")
                            .font(.system(size: 11))
                    }
                    .buttonStyle(.borderless)

                    Button {
                        vm.toggleHero(photoId: selId)
                    } label: {
                        Image(systemName: isHero ? "star.fill" : "star")
                            .foregroundStyle(isHero ? YohakuTheme.hdrAccent : .primary)
                    }
                    .buttonStyle(.borderless)
                    .help("设为视觉主角照片")

                    if asset.isLive {
                        Button {
                            vm.togglePlayLive(photoId: selId)
                        } label: {
                            Label(isPlaying ? "停止" : "实况", systemImage: isPlaying ? "stop.fill" : "play.fill")
                                .font(.system(size: 11))
                                .foregroundStyle(isPlaying ? YohakuTheme.liveAccent : .primary)
                        }
                        .buttonStyle(.borderless)
                    }

                    if freeform {
                        Divider().frame(height: 16)
                        Button {
                            vm.updatePhotoOverride(id: selId, changes: ["rotation": ((item.rotation - 3) * 10).rounded() / 10])
                        } label: { Image(systemName: "rotate.left") }
                            .buttonStyle(.borderless).help("逆时针旋转 3°")
                        Button {
                            vm.updatePhotoOverride(id: selId, changes: ["rotation": ((item.rotation + 3) * 10).rounded() / 10])
                        } label: { Image(systemName: "rotate.right") }
                            .buttonStyle(.borderless).help("顺时针旋转 3°")
                        Button { vm.bringToFront(id: selId) } label: { Image(systemName: "square.3.layers.3d.top.filled") }
                            .buttonStyle(.borderless).help("置于顶层")
                        Button { vm.sendToBack(id: selId) } label: { Image(systemName: "square.3.layers.3d.bottom.filled") }
                            .buttonStyle(.borderless).help("置于底层")

                        Menu {
                            ForEach(vm.catalog.frames) { f in
                                Button(f.label) {
                                    vm.updatePhotoOverride(id: selId, changes: ["frameOverride": f.id])
                                }
                            }
                        } label: {
                            Text(vm.catalog.frames.first(where: { $0.id == curFrame })?.label ?? "相框")
                                .font(.system(size: 10.5))
                        }
                        .menuStyle(.borderlessButton)
                        .fixedSize()

                        Menu {
                            ForEach(vm.catalog.fasteners) { f in
                                Button(f.label) {
                                    vm.updatePhotoOverride(id: selId, changes: ["fastenerOverride": f.id])
                                }
                            }
                        } label: {
                            Text(vm.catalog.fasteners.first(where: { $0.id == curFastener })?.label ?? "固定物")
                                .font(.system(size: 10.5))
                        }
                        .menuStyle(.borderlessButton)
                        .fixedSize()
                    }

                    Divider().frame(height: 16)

                    Button { vm.resetPhotoOverride(id: selId) } label: { Image(systemName: "arrow.counterclockwise") }
                        .buttonStyle(.borderless).help("重置此照片手动调整")
                    Button {
                        vm.toggleHidden(photoId: selId)
                        vm.selectedPhotoId = nil
                    } label: { Image(systemName: "eye.slash") }
                        .buttonStyle(.borderless).help("隐藏此照片")
                    Button { vm.selectedPhotoId = nil } label: { Image(systemName: "xmark") }
                        .buttonStyle(.borderless).help("取消选中")
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
            }
            .fixedSize(horizontal: true, vertical: false)
            .yohakuGlass(in: RoundedRectangle(cornerRadius: 12, style: .continuous), interactive: true)
        }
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

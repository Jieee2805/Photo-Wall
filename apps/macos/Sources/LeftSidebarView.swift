import SwiftUI
import AppKit
import YohakuCoreBridge
import YohakuDesignSystem

struct LeftSidebarView: View {
    @Bindable var vm: StudioViewModel

    var body: some View {
        VStack(spacing: 0) {
            // Segmented tab switcher
            WashiSegmentedControl(
                options: StudioLeftTab.allCases.map { .init(id: $0, label: $0.label) },
                selection: $vm.leftTab
            )
            .padding(10)

            Divider().overlay(YohakuTheme.hairline)

            ScrollView {
                switch vm.leftTab {
                case .styles:
                    stylesTab
                case .library:
                    libraryTab
                }
            }
        }
        .frame(width: 248)
        .background(YohakuTheme.washiCanvas)
        .overlay(alignment: .trailing) {
            Rectangle().fill(YohakuTheme.hairline).frame(width: 1)
        }
    }

    private var stylesTab: some View {
        VStack(spacing: 10) {
            WashiSectionCard("模板样式", subtitle: "Templates") {
                VStack(spacing: 6) {
                    ForEach(vm.catalog.styles) { style in
                        let isActive = vm.styleId == style.id
                        Button {
                            vm.setStyle(style.id)
                        } label: {
                            HStack(alignment: .top, spacing: 8) {
                                RoundedRectangle(cornerRadius: 4, style: .continuous)
                                    .fill(isActive ? YohakuTheme.accentIndigo : YohakuTheme.stoneSurface)
                                    .frame(width: 4, height: 34)
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 6) {
                                        Text(style.name)
                                            .font(.system(size: 12, weight: isActive ? .semibold : .medium))
                                            .foregroundStyle(YohakuTheme.inkPrimary)
                                        if let badge = style.badge {
                                            WashiPillBadge(badge, tint: YohakuTheme.accentPersimmon)
                                        }
                                    }
                                    if let tagline = style.tagline {
                                        Text(tagline)
                                            .font(.system(size: 10))
                                            .foregroundStyle(YohakuTheme.inkMuted)
                                            .lineLimit(2)
                                    }
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(8)
                            .background(isActive ? YohakuTheme.accentIndigo.opacity(0.08) : YohakuTheme.washiCanvas.opacity(0.6))
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .stroke(isActive ? YohakuTheme.accentIndigo.opacity(0.45) : YohakuTheme.hairline, lineWidth: 1)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            if !vm.catalog.moodboards.isEmpty {
                WashiSectionCard("策展氛围预设", subtitle: "Moodboards") {
                    VStack(spacing: 6) {
                        ForEach(vm.catalog.moodboards) { board in
                            HStack(spacing: 8) {
                                HStack(spacing: 2) {
                                    ForEach(Array((board.swatchColors ?? []).enumerated()), id: \.offset) { _, hex in
                                        Circle()
                                            .fill(Color(hexString: hex))
                                            .frame(width: 10, height: 10)
                                    }
                                }
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(board.name)
                                        .font(.system(size: 11.5, weight: .medium))
                                        .foregroundStyle(YohakuTheme.inkPrimary)
                                    if let tagline = board.tagline {
                                        Text(tagline)
                                            .font(.system(size: 9.5))
                                            .foregroundStyle(YohakuTheme.inkMuted)
                                            .lineLimit(1)
                                    }
                                }
                                Spacer()
                            }
                            .padding(7)
                            .background(YohakuTheme.stoneSurface.opacity(0.45))
                            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                        }
                    }
                }
            }

            WashiSectionCard("3D 材质引擎", subtitle: "Beta") {
                Toggle(isOn: Binding(
                    get: { vm.materialRenderMode == "pbr3d" },
                    set: { enabled in
                        vm.mutateDocument { $0["materialRenderMode"] = enabled ? "pbr3d" : "classic2d" }
                    }
                )) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("SceneKit Metal 3D PBR")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(YohakuTheme.inkPrimary)
                        Text("金属暗盒、图钉与木夹真实物理光照")
                            .font(.system(size: 9.5))
                            .foregroundStyle(YohakuTheme.inkMuted)
                    }
                }
                .toggleStyle(.switch)
                .controlSize(.small)
                .tint(YohakuTheme.accentIndigo)
            }
        }
        .padding(10)
    }

    private var libraryTab: some View {
        VStack(spacing: 10) {
            WashiSectionCard("图库统计", subtitle: "\(vm.stats.total) 张") {
                HStack(spacing: 6) {
                    WashiPillBadge("HDR \(vm.stats.hdrCount)", tint: YohakuTheme.accentGold)
                    WashiPillBadge("LIVE \(vm.stats.liveCount)", tint: YohakuTheme.accentPersimmon)
                    Spacer()
                }
                WashiSegmentedControl(
                    options: [
                        .init(id: "all", label: "全部"),
                        .init(id: "hdr", label: "HDR"),
                        .init(id: "live", label: "实况"),
                    ],
                    selection: $vm.libraryFilter
                )
            }

            let items = vm.filteredPhotos
            if items.isEmpty {
                Text("暂无匹配照片")
                    .font(.system(size: 11.5))
                    .foregroundStyle(YohakuTheme.inkMuted)
                    .padding(.top, 24)
            } else {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                    ForEach(items) { photo in
                        let isSelected = vm.selectedPhotoId == photo.id
                        Button {
                            vm.selectedPhotoId = photo.id
                        } label: {
                            ZStack(alignment: .topTrailing) {
                                if let thumbURL = vm.thumbnail320URL(for: photo.id),
                                   let nsImg = NSImage(contentsOf: thumbURL) {
                                    Image(nsImage: nsImg)
                                        .resizable()
                                        .aspectRatio(contentMode: .fill)
                                        .frame(height: 82)
                                        .clipped()
                                } else {
                                    Rectangle()
                                        .fill(Color(hexString: photo.dominantHex))
                                        .frame(height: 82)
                                        .overlay {
                                            Text(photo.fileName.prefix(8))
                                                .font(.system(size: 9))
                                                .foregroundStyle(.white.opacity(0.8))
                                        }
                                }
                                HStack(spacing: 2) {
                                    if photo.isHDR {
                                        Circle().fill(YohakuTheme.accentGold).frame(width: 6, height: 6)
                                    }
                                    if photo.isLive {
                                        Circle().fill(YohakuTheme.accentPersimmon).frame(width: 6, height: 6)
                                    }
                                }
                                .padding(4)
                            }
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .stroke(isSelected ? YohakuTheme.accentIndigo : YohakuTheme.hairline, lineWidth: isSelected ? 2 : 1)
                            )
                        }
                        .buttonStyle(.plain)
                        .help(photo.fileName)
                    }
                }
            }
        }
        .padding(10)
    }
}

#Preview("Left Sidebar - Styles") {
    LeftSidebarView(vm: PreviewFixtures.makePreviewViewModel())
        .frame(height: 620)
}

#Preview("Left Sidebar - Library") {
    let vm = PreviewFixtures.makePreviewViewModel()
    vm.leftTab = .library
    return LeftSidebarView(vm: vm)
        .frame(height: 620)
}

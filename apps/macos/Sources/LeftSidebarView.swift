import SwiftUI
import AppKit
import YohakuCoreBridge
import YohakuDesignSystem

private struct LibraryFilterOption: Identifiable, Sendable {
    let id: String
    let label: String
}

private let libraryFilterOptions: [LibraryFilterOption] = [
    .init(id: "all", label: "全部"),
    .init(id: "hdr", label: "HDR"),
    .init(id: "live", label: "实况"),
    .init(id: "hero", label: "主角"),
    .init(id: "landscape", label: "横图"),
    .init(id: "portrait", label: "竖图"),
]

struct LeftSidebarView: View {
    @Bindable var vm: StudioViewModel

    private var visibleStyles: [StyleMetaModel] {
        vm.catalog.styles.filter { $0.id != "postcard" }
    }

    private var sampleThumbURLs: [URL] {
        vm.photos.prefix(6).compactMap { vm.thumbnail320URL(for: $0.id) }
    }

    var body: some View {
        VStack(spacing: 0) {
            StudioSegmentedControl(
                options: StudioLeftTab.allCases.map { .init(id: $0, label: $0.label) },
                selection: $vm.leftTab
            )
            .padding(10)

            Divider()

            if vm.leftTab == .styles {
                ScrollView {
                    VStack(spacing: 9) {
                        let urls = sampleThumbURLs
                        ForEach(visibleStyles) { style in
                            StyleContactSheetCard(
                                style: style,
                                isSelected: vm.styleId == style.id,
                                thumbURLs: urls
                            ) {
                                vm.setStyle(style.id)
                            }
                        }
                    }
                    .padding(10)
                }
            } else {
                libraryTabContent
            }
        }
    }

    private var libraryTabContent: some View {
        let filtered = vm.filteredPhotos
        let totalPages = max(1, Int(ceil(Double(filtered.count) / Double(vm.libraryPageSize))))
        let safePage = min(vm.libraryPage, totalPages - 1)
        let startIdx = safePage * vm.libraryPageSize
        let pageSlice = Array(filtered[startIdx..<min(filtered.count, startIdx + vm.libraryPageSize)])
        let heroes = Set(vm.heroIds)
        let hidden = Set(vm.hiddenIds)

        return VStack(spacing: 0) {
            VStack(spacing: 7) {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 4), GridItem(.flexible(), spacing: 4), GridItem(.flexible(), spacing: 4)], spacing: 4) {
                    ForEach(libraryFilterOptions) { opt in
                        StudioChipButton(opt.label, isSelected: vm.libraryFilter == opt.id) {
                            vm.libraryFilter = opt.id
                            vm.libraryPage = 0
                        }
                    }
                }

                HStack(spacing: 6) {
                    Picker("排序", selection: $vm.librarySort) {
                        Text("时间").tag("time")
                        Text("色相").tag("hue")
                        Text("文件名").tag("name")
                    }
                    .labelsHidden()
                    .controlSize(.small)

                    Picker("月份", selection: $vm.monthFilter) {
                        Text("全月份").tag("all")
                        ForEach(vm.availableMonths, id: \.self) { m in
                            Text(m).tag(m)
                        }
                    }
                    .labelsHidden()
                    .controlSize(.small)
                }

                HStack(spacing: 6) {
                    Picker("机型", selection: $vm.cameraFilter) {
                        Text("全部机型").tag("all")
                        ForEach(vm.stats.cameras.keys.sorted(), id: \.self) { cam in
                            Text("\(cam) (\(vm.stats.cameras[cam] ?? 0))").tag(cam)
                        }
                    }
                    .labelsHidden()
                    .controlSize(.small)

                    Toggle("批量", isOn: $vm.batchMode)
                        .toggleStyle(.button)
                        .controlSize(.small)
                        .font(.system(size: 11))
                }

                if vm.batchMode {
                    VStack(spacing: 5) {
                        HStack {
                            Text("已选 \(vm.batchSelectedIds.count) 张")
                                .font(.system(size: 10.5))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button("全选") { vm.batchSelectAllVisible() }
                                .font(.system(size: 10.5))
                                .buttonStyle(StudioPressButtonStyle(cornerRadius: 4))
                            Button("清空") { vm.batchSelectedIds.removeAll() }
                                .font(.system(size: 10.5))
                                .buttonStyle(StudioPressButtonStyle(cornerRadius: 4))
                        }
                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 4) {
                            Button("设为主角") { vm.batchSetHero(true) }.controlSize(.small)
                            Button("取消主角") { vm.batchSetHero(false) }.controlSize(.small)
                            Button("批量隐藏") { vm.batchSetHidden(true) }.controlSize(.small)
                            Button("批量恢复") { vm.batchSetHidden(false) }.controlSize(.small)
                        }
                    }
                    .padding(7)
                    .background(YohakuTheme.subtleSurface, in: RoundedRectangle(cornerRadius: 7))
                }
            }
            .padding(10)

            Divider()

            ScrollView {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                    ForEach(pageSlice) { asset in
                        let isSel = vm.batchMode ? vm.batchSelectedIds.contains(asset.id) : (vm.selectedPhotoId == asset.id)
                        let isHero = heroes.contains(asset.id)
                        let isHidden = hidden.contains(asset.id)
                        ZStack {
                            AsyncThumbImage(url: vm.thumbnail320URL(for: asset.id), fallbackHex: asset.dominantHex)
                                .frame(height: 68)
                                .clipped()
                                .opacity(isHidden ? 0.35 : 1.0)
                                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .stroke(isSel ? Color.accentColor : Color.clear, lineWidth: 2)
                                )

                            VStack {
                                HStack(spacing: 2) {
                                    if asset.isHDR {
                                        Text("HDR").font(.system(size: 7.5, weight: .bold))
                                            .padding(.horizontal, 3).padding(.vertical, 1)
                                            .background(YohakuTheme.hdrAccent.opacity(0.9), in: Capsule())
                                            .foregroundStyle(.white)
                                    }
                                    if asset.isLive {
                                        Text("L").font(.system(size: 7.5, weight: .bold))
                                            .padding(.horizontal, 3).padding(.vertical, 1)
                                            .background(YohakuTheme.liveAccent.opacity(0.9), in: Capsule())
                                            .foregroundStyle(.white)
                                    }
                                    Spacer()
                                    if isHero {
                                        Image(systemName: "star.fill").font(.system(size: 9)).foregroundStyle(YohakuTheme.hdrAccent)
                                    }
                                }
                                .padding(2.5)
                                Spacer()
                                HStack(spacing: 2) {
                                    Button { vm.lightboxPhotoId = asset.id } label: {
                                        Image(systemName: "arrow.up.left.and.arrow.down.right")
                                            .font(.system(size: 8.5))
                                            .foregroundStyle(.white)
                                            .frame(width: 20, height: 18)
                                            .contentShape(Rectangle())
                                    }
                                    .buttonStyle(StudioPressButtonStyle(cornerRadius: 3, hoverHighlight: false))
                                    Spacer()
                                    Button { vm.toggleHero(photoId: asset.id) } label: {
                                        Image(systemName: isHero ? "star.fill" : "star")
                                            .font(.system(size: 8.5))
                                            .foregroundStyle(isHero ? YohakuTheme.hdrAccent : .white)
                                            .frame(width: 20, height: 18)
                                            .contentShape(Rectangle())
                                    }
                                    .buttonStyle(StudioPressButtonStyle(cornerRadius: 3, hoverHighlight: false))
                                    Button { vm.toggleHidden(photoId: asset.id) } label: {
                                        Image(systemName: isHidden ? "eye.slash" : "eye")
                                            .font(.system(size: 8.5))
                                            .foregroundStyle(.white)
                                            .frame(width: 20, height: 18)
                                            .contentShape(Rectangle())
                                    }
                                    .buttonStyle(StudioPressButtonStyle(cornerRadius: 3, hoverHighlight: false))
                                }
                                .background(Color.black.opacity(0.45))
                            }
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        }
                        .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .onTapGesture {
                            if vm.batchMode {
                                vm.toggleBatchSelection(photoId: asset.id, extendShift: NSEvent.modifierFlags.contains(.shift))
                            } else {
                                vm.selectedPhotoId = asset.id
                                vm.selectedStickerId = nil
                            }
                        }
                        .onTapGesture(count: 2) {
                            vm.lightboxPhotoId = asset.id
                        }
                        .help(asset.fileName)
                    }
                }
                .padding(8)
            }

            if totalPages > 1 {
                Divider()
                HStack {
                    Button { vm.libraryPage = max(0, safePage - 1) } label: {
                        Image(systemName: "chevron.left").frame(width: 24, height: 24).contentShape(Rectangle())
                    }
                    .disabled(safePage == 0)
                    .buttonStyle(StudioPressButtonStyle(cornerRadius: 5))
                    Spacer()
                    Text("\(safePage + 1) / \(totalPages) 页 · \(filtered.count) 张")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button { vm.libraryPage = min(totalPages - 1, safePage + 1) } label: {
                        Image(systemName: "chevron.right").frame(width: 24, height: 24).contentShape(Rectangle())
                    }
                    .disabled(safePage >= totalPages - 1)
                    .buttonStyle(StudioPressButtonStyle(cornerRadius: 5))
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
            }
        }
    }
}

private struct StyleContactSheetCard: View {
    let style: StyleMetaModel
    let isSelected: Bool
    let thumbURLs: [URL]
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                contactSheetPreview
                    .frame(height: 64)
                    .frame(maxWidth: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .stroke(isSelected ? Color.accentColor.opacity(0.6) : YohakuTheme.hairline, lineWidth: 0.7)
                    )

                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text(style.name)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(isSelected ? Color.accentColor : .primary)
                    if let badge = style.badge {
                        StudioPillBadge(badge, tint: badge == "新" ? YohakuTheme.successAccent : YohakuTheme.hdrAccent)
                    }
                    Spacer()
                    if isSelected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(Color.accentColor)
                    }
                }
                if let tag = style.tagline {
                    Text(tag)
                        .font(.system(size: 9.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
            }
            .padding(8)
            .background(
                isSelected ? Color.accentColor.opacity(0.10) : YohakuTheme.cardSurface,
                in: RoundedRectangle(cornerRadius: 11, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .stroke(isSelected ? Color.accentColor : YohakuTheme.hairline, lineWidth: isSelected ? 1.5 : 0.7)
            )
            .contentShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        }
        .buttonStyle(StudioPressButtonStyle(cornerRadius: 11, hoverHighlight: !isSelected))
    }

    @ViewBuilder
    private var contactSheetPreview: some View {
        switch style.id {
        case "photowall":
            ZStack {
                Color(hex: 0xECEAE4)
                miniPhoto(0).frame(width: 44, height: 34).padding(3).background(.white).shadow(radius: 2).rotationEffect(.degrees(-8)).offset(x: -54, y: -4)
                miniPhoto(1).frame(width: 46, height: 36).padding(3).padding(.bottom, 6).background(.white).shadow(radius: 3).rotationEffect(.degrees(5)).offset(x: -6, y: 2)
                miniPhoto(2).frame(width: 42, height: 32).padding(3).background(Color(hex: 0xFCF8F0)).shadow(radius: 2).rotationEffect(.degrees(-3)).offset(x: 48, y: -5)
            }
        case "standard":
            HStack(spacing: 3) {
                ForEach(0..<4, id: \.self) { i in
                    miniPhoto(i).frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .padding(4)
            .background(Color(hex: 0xF3F3F5))
        case "film":
            VStack(spacing: 2) {
                HStack(spacing: 5) {
                    ForEach(0..<10, id: \.self) { _ in
                        RoundedRectangle(cornerRadius: 1).fill(Color.white.opacity(0.7)).frame(width: 8, height: 4)
                    }
                }
                HStack(spacing: 4) {
                    ForEach(0..<4, id: \.self) { i in
                        miniPhoto(i).frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
                .padding(.horizontal, 6)
                HStack(spacing: 5) {
                    ForEach(0..<10, id: \.self) { _ in
                        RoundedRectangle(cornerRadius: 1).fill(Color.white.opacity(0.7)).frame(width: 8, height: 4)
                    }
                }
            }
            .padding(.vertical, 4)
            .background(Color(hex: 0x1E1D1B))
        case "gallery":
            ZStack {
                Color(hex: 0xF1EFE9)
                HStack(spacing: 12) {
                    ForEach(0..<3, id: \.self) { i in
                        miniPhoto(i)
                            .frame(width: 38, height: 28)
                            .padding(5)
                            .background(.white)
                            .overlay(Rectangle().stroke(Color(hex: 0xB8976F), lineWidth: 2.5))
                    }
                }
            }
        case "zine":
            HStack(spacing: 6) {
                miniPhoto(0).frame(width: 72, height: 50)
                VStack(alignment: .leading, spacing: 4) {
                    Text("YOHAKU").font(.system(size: 8, weight: .bold, design: .serif)).foregroundStyle(.black.opacity(0.8))
                    HStack(spacing: 3) {
                        miniPhoto(1).frame(width: 28, height: 22)
                        miniPhoto(2).frame(width: 28, height: 22)
                    }
                    Capsule().fill(Color.black.opacity(0.2)).frame(height: 3)
                }
            }
            .padding(6)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(hex: 0xF9F8F5))
        default:
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 3), count: 4), spacing: 3) {
                ForEach(0..<8, id: \.self) { i in
                    VStack(spacing: 1) {
                        miniPhoto(i).frame(height: 18).clipped()
                        Text("\(i + 1)月").font(.system(size: 6, weight: .semibold)).foregroundStyle(.black.opacity(0.55))
                    }
                    .background(.white)
                }
            }
            .padding(5)
            .background(Color(hex: 0xF4F3EE))
        }
    }

    @ViewBuilder
    private func miniPhoto(_ index: Int) -> some View {
        let colors = ["#8AA2A9", "#D6B79B", "#99A88F", "#C8A69A", "#7E8FA6", "#BAA892"]
        let hex = colors[index % colors.count]
        if !thumbURLs.isEmpty {
            AsyncThumbImage(url: thumbURLs[index % thumbURLs.count], fallbackHex: hex)
        } else {
            Color(hexString: hex)
        }
    }
}

#Preview("Left Sidebar") {
    LeftSidebarView(vm: PreviewFixtures.makePreviewViewModel())
        .frame(width: 268, height: 640)
}

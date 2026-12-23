import SwiftUI
import YohakuDesignSystem

struct RightInspectorView: View {
    @Bindable var vm: StudioViewModel

    var body: some View {
        VStack(spacing: 0) {
            // Live canvas pixel dimensions banner
            if let dims = vm.exportDims {
                HStack(spacing: 6) {
                    Image(systemName: "viewfinder")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    Text("\(dims.canvasWidthPx.formatted()) × \(dims.canvasHeightPx.formatted()) px")
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    Text("· \(Int(dims.megapixels)) MP")
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                    Spacer()
                    StudioPillBadge(dims.qualityTierLabel, tint: dims.exceedsJpegLimit ? YohakuTheme.hdrAccent : .accentColor)
                }
                .padding(.horizontal, 11)
                .padding(.vertical, 7)
                .background(YohakuTheme.subtleSurface.opacity(0.6))
                Divider()
            }

            // 4-tab inspector navigation
            StudioSegmentedControl(
                options: StudioRightTab.allCases.map { .init(id: $0, label: $0.label) },
                selection: $vm.rightTab
            )
            .padding(10)
            .onChange(of: vm.rightTab) { _, next in
                if next == .tone {
                    vm.ensureSplitBuffersForTone()
                }
            }

            Divider()

            ScrollView {
                VStack(spacing: 10) {
                    switch vm.rightTab {
                    case .layout:
                        LayoutInspectorView(vm: vm)
                    case .material:
                        MaterialInspectorView(vm: vm)
                    case .tone:
                        ToneInspectorView(vm: vm)
                    case .slice:
                        SliceInspectorView(vm: vm)
                    }
                }
                .padding(10)
            }
        }
        .frame(width: 318)
        .background(.regularMaterial)
        .overlay(alignment: .leading) {
            Rectangle().fill(YohakuTheme.hairline).frame(width: 0.8)
        }
    }
}

#Preview("Right Inspector") {
    RightInspectorView(vm: PreviewFixtures.makePreviewViewModel())
        .frame(height: 700)
}

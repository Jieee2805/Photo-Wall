import SwiftUI
import YohakuCoreBridge
import YohakuDesignSystem

struct SliceInspectorView: View {
    @Bindable var vm: StudioViewModel

    private var rows: Int { vm.intValue("slice", "rows", default: 1) }
    private var cols: Int { vm.intValue("slice", "cols", default: 1) }
    private var enabled: Bool { vm.boolValue("slice", "enabled") }

    var body: some View {
        VStack(spacing: 10) {
            StudioSectionCard("快捷切分方案") {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 5), GridItem(.flexible(), spacing: 5), GridItem(.flexible(), spacing: 5)], spacing: 5) {
                    ForEach([(1, 1, "单张完整"), (1, 3, "横向三联"), (3, 1, "纵向三联"), (2, 2, "四宫格"), (3, 3, "九宫格"), (3, 4, "十二宫格")], id: \.2) { r, c, label in
                        StudioChipButton(label, isSelected: (rows == r && cols == c) || (!enabled && r == 1 && c == 1)) {
                            vm.setSliceGrid(rows: r, cols: c)
                        }
                    }
                }
                Button("均分重置") {
                    vm.setSliceGrid(rows: max(1, rows), cols: max(1, cols))
                }
                .controlSize(.small)
                .frame(maxWidth: .infinity)
            }

            StudioSectionCard("自定义行列网格") {
                Stepper("行数：\(rows)", value: Binding(get: { rows }, set: { vm.setSliceGrid(rows: $0, cols: cols) }), in: 1...9)
                    .font(.system(size: 11.5))
                Stepper("列数：\(cols)", value: Binding(get: { cols }, set: { vm.setSliceGrid(rows: rows, cols: $0) }), in: 1...9)
                    .font(.system(size: 11.5))
                StudioSwitchRow("画布显示参考线与编号", isOn: Binding(
                    get: { vm.boolValue("slice", "showGuides", default: true) },
                    set: { vm.setNestedValue("slice", "showGuides", $0) }
                ))
            }

            let slices = vm.currentSlices()
            StudioSectionCard("切分预览与总结", subtitle: "\(slices.count) 片") {
                if let first = slices.first {
                    Text("单张尺寸约：\(first.width.formatted()) × \(first.height.formatted()) px")
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
                Text("切换到「编辑」模式后，可直接拖拽画布上的粉色虚线调整每刀位置。")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                Button {
                    vm.momentsPreviewOpen = true
                } label: {
                    Label("朋友圈九宫格实景预览", systemImage: "iphone")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
            }
        }
    }
}

#Preview("Slice Inspector") {
    SliceInspectorView(vm: PreviewFixtures.makePreviewViewModel())
        .padding(10)
        .frame(width: 318)
        .background(YohakuTheme.canvasDesk)
}

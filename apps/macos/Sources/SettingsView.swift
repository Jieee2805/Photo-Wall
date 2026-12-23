import SwiftUI
import YohakuDesignSystem

struct SettingsView: View {
    @Bindable var vm: StudioViewModel

    var body: some View {
        Form {
            Section("导出与存储") {
                LabeledContent("默认导出目录") {
                    HStack {
                        Text(vm.exportRootURL.path)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(YohakuTheme.inkSecondary)
                            .lineLimit(1)
                        Button("选择…") { vm.pickExportDirectory() }
                    }
                }
                LabeledContent("本地缓存占用") {
                    HStack {
                        Text(String(format: "%.1f MB", Double(vm.cacheSizeBytes) / 1_000_000.0))
                            .font(YohakuTheme.monoFont)
                        Button("清理缓存") { vm.clearCache() }
                    }
                }
            }

            Section("预览与开发热重载") {
                Toggle("默认启用 Metal XDR 真 HDR 预览", isOn: $vm.trueHdrPreview)
                Picker("预览画质档位", selection: $vm.previewQuality) {
                    ForEach(StudioPreviewQuality.allCases) { q in
                        Text(q.label).tag(q)
                    }
                }
                LabeledContent("共享算法热重载") {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(vm.coreHotReloadActive ? YohakuTheme.accentMatcha : YohakuTheme.inkMuted)
                            .frame(width: 8, height: 8)
                        Text(vm.coreHotReloadActive ? "监听中 (dist/shared/yohaku-core-logic.js)" : "Release 内置静态包")
                            .font(.system(size: 11))
                            .foregroundStyle(YohakuTheme.inkSecondary)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 480, height: 270)
        .onAppear { vm.refreshCacheSize() }
    }
}

#Preview("Settings") {
    SettingsView(vm: PreviewFixtures.makePreviewViewModel())
}

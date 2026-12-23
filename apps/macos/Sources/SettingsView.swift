import SwiftUI
import YohakuDesignSystem

struct SettingsView: View {
    @Bindable var vm: StudioViewModel

    var body: some View {
        Form {
            Section("预览与渲染") {
                Picker("默认预览画质", selection: Binding(
                    get: { vm.previewQuality },
                    set: { vm.setPreviewQuality($0) }
                )) {
                    ForEach(StudioPreviewQuality.allCases) { q in
                        Text(q.label).tag(q)
                    }
                }
                Toggle("移动时保持高清背景", isOn: $vm.crispMotion)
                Toggle("真 HDR 显示与导出", isOn: Binding(
                    get: { vm.hdrEnabled },
                    set: { vm.setHDREnabled($0) }
                ))
                Toggle(
                    "3D 实体材质 Beta（SceneKit PBR）",
                    isOn: Binding(
                        get: { vm.usePbr3D },
                        set: { enabled in vm.mutateDocument { $0["materialRenderMode"] = enabled ? "pbr3d" : "classic2d" } }
                    )
                )
            }

            Section("导出与缓存") {
                LabeledContent("默认导出目录") {
                    HStack {
                        Text(vm.exportRootURL.path)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Button("更改…") { vm.pickExportDirectory() }
                    }
                }
                LabeledContent("本地缩略图与校样缓存") {
                    HStack {
                        Text(String(format: "%.1f MB", Double(vm.cacheSizeBytes) / 1_048_576.0))
                            .font(.system(size: 11.5, design: .monospaced))
                        Button("清理缓存") { vm.clearCache() }
                    }
                }
            }

            Section("共享核心状态") {
                LabeledContent("JavaScriptCore 热重载") {
                    StudioPillBadge(
                        vm.coreHotReloadActive ? "已启用" : "内嵌发行包",
                        tint: vm.coreHotReloadActive ? YohakuTheme.successAccent : .secondary
                    )
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 480, height: 340)
    }
}

#Preview("Settings") {
    SettingsView(vm: PreviewFixtures.makePreviewViewModel())
}

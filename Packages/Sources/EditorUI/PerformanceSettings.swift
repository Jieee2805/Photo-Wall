import Media
import Metal
import SwiftUI

struct PerformanceSettings: View {
  private static let recommendedWorkingSet =
    MTLCreateSystemDefaultDevice()?.recommendedMaxWorkingSetSize ?? 0
  private struct DiskUsage: Equatable {
    var used = 0
    var limit = 0
  }
  @AppStorage("adaptiveMotionPreview") private var adaptiveMotionPreview = true
  @AppStorage("quality") private var quality = 0
  @AppStorage("diskGiB") private var disk = -1
  @AppStorage("previewMemoryMiB") private var cpu = 0
  @AppStorage("textureMemoryMiB") private var gpu = 0
  @State private var usage = DiskUsage()
  @State private var clearing = false
  private func formatted(_ bytes: Int) -> String {
    ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .binary)
  }
  var body: some View {
    Form {
      Section {
        Picker("默认预览", selection: $quality) {
          Text("自动").tag(0)
          Text("快速").tag(1)
          Text("原图").tag(2)
        }
        Toggle("缩放和移动时临时降低照片精度", isOn: $adaptiveMotionPreview)
          .help("关闭后照片按当前预览精度加载。装裱细节在手势结束后更新，导出不受影响。")
        Picker("磁盘缓存", selection: $disk) {
          Text("自动").tag(-1)
          ForEach([1, 2, 5, 10, 20, 50, 100, 200], id: \.self) { Text("\($0) GB").tag($0) }
          Text("关闭").tag(0)
        }
        LabeledContent("已使用") {
          Text("\(formatted(usage.used)) / \(formatted(usage.limit))").monospacedDigit()
          Button("清理缓存") {
            clearing = true
            Task {
              let store = PreviewStore.shared
              await store.disk.clear()
              store.clearMemory()
              let stats = await store.disk.configure()
              usage = DiskUsage(used: stats.used, limit: stats.limit)
              clearing = false
            }
          }.disabled(clearing)
        }
      } footer: {
        Text("仅清理可重新生成的预览。当前打开的作品、原片和实况视频不会被删除。")
      }
      Section {
        memoryPicker("预览内存", $cpu, [128, 256, 512, 1024, 2048, 4096])
        memoryPicker("纹理缓存", $gpu, [256, 512, 1024, 2048, 4096, 8192])
        LabeledContent("当前预算") {
          Text(
            "预览 \(formatted(ResourceBudget.cpu))  纹理 \(formatted(ResourceBudget.textures(Self.recommendedWorkingSet)))"
          )
        }
        Button("恢复自动管理") {
          disk = -1
          cpu = 0
          gpu = 0
        }.disabled(disk == -1 && cpu == 0 && gpu == 0)
      } footer: {
        Text("所有窗口共享预算。可用空间不足或内存压力升高时，系统会自动收紧限额。")
      }
    }
    .onChange(of: [disk, cpu, gpu]) { _, _ in
      NotificationCenter.default.post(name: ResourceBudget.changed, object: nil)
    }
    .task(id: [disk, cpu, gpu]) {
      while !Task.isCancelled {
        let stats = await PreviewStore.shared.disk.configure()
        let next = DiskUsage(used: stats.used, limit: stats.limit)
        if usage != next { usage = next }
        do { try await Task.sleep(for: .seconds(3)) } catch { return }
      }
    }
  }
  private func memoryPicker(_ label: String, _ value: Binding<Int>, _ options: [Int]) -> some View {
    Picker(label, selection: value) {
      Text("自动").tag(0)
      ForEach(options, id: \.self) { Text("\($0) MB").tag($0) }
    }
  }
}

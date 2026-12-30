import Foundation
import Synchronization

package enum ResourceBudget {
  package static let mib = 1 << 20
  static let gib = mib * 1024
  static let physical = Int(ProcessInfo.processInfo.physicalMemory)
  private static let pressure = Mutex(false)
  private static let monitor: DispatchSourceMemoryPressure = {
    let source = DispatchSource.makeMemoryPressureSource(
      eventMask: [.warning, .critical, .normal], queue: .global(qos: .utility))
    source.setEventHandler {
      let high = !source.data.contains(.normal)
      pressure.withLock { $0 = high }
      NotificationCenter.default.post(name: changed, object: nil)
    }
    source.resume()
    return source
  }()
  package static var constrained: Bool {
    _ = monitor
    return pressure.withLock { $0 }
      || ProcessInfo.processInfo.thermalState.rawValue >= ProcessInfo.ThermalState.serious.rawValue
  }
  package static let changed = Notification.Name("YohakuResourceBudgetChanged")
  package static var workers: Int {
    let maximum = min(16, ProcessInfo.processInfo.activeProcessorCount, max(2, physical / gib))
    return constrained ? 2 : max(2, maximum)
  }
  package static var cpu: Int {
    let requested = UserDefaults.standard.integer(forKey: "previewMemoryMiB")
    let automatic = max(256 * mib, min(2048 * mib, physical / 16))
    let limit = requested > 0 ? min(physical / 8, min(4096, requested) * mib) : automatic
    return constrained ? min(128 * mib, limit) : limit
  }
  package static func textures(_ recommended: UInt64) -> Int {
    let requested = UserDefaults.standard.integer(forKey: "textureMemoryMiB")
    let safe = min(Int(recommended / 5), physical / 4 - cpu)
    let limit = requested > 0 ? min(safe, min(8192, requested) * mib) : safe
    return constrained ? min(256 * mib, limit) : limit
  }
  package static func storage(total: Int, available: Int, customGiB: Int) -> Int {
    guard available > 0, total > 0 else { return 0 }
    if customGiB >= 0 { return min(min(customGiB, 200) * gib, available / 2) }
    return min(total / 100, available / 10, 20 * gib)
  }
}

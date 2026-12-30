import Metal
import QuartzCore
import os

/// One serial draw owner per studio. Callbacks can arrive before signalDrawable
/// returns. The group orders that handoff without waiting on the main thread.
final class DisplaySubmission: Sendable {
  // Only the draw actor encodes into this drawable. After the group and GPU
  // have both completed, only the main actor can present it, exactly once.
  private struct Pending: @unchecked Sendable {
    let drawable: CAMetalDrawable
  }

  @MainActor private var lastPresented: UInt64 = 0
  @MainActor private var retried = false

  func submit(
    _ command: MTL4CommandBuffer, on queue: MTL4CommandQueue, to drawable: CAMetalDrawable,
    serial: UInt64, current: @escaping @Sendable () -> Bool, redraw: (@Sendable () -> Void)?
  ) {
    let pending = Pending(drawable: drawable)
    let scheduled = DispatchGroup()
    scheduled.enter()
    let options = MTL4CommitOptions()
    options.addFeedbackHandler { [self] feedback in
      let failure = feedback.error.map { ($0 as NSError).code }
      scheduled.notify(queue: .main) { [self] in
        MainActor.assumeIsolated {
          finish(pending, serial, current, failure, redraw)
        }
      }
    }
    queue.waitForDrawable(drawable)
    queue.commit([command], options: options)
    queue.signalDrawable(drawable)
    scheduled.leave()
  }

  @MainActor private func finish(
    _ pending: Pending, _ serial: UInt64, _ current: () -> Bool, _ failure: Int?,
    _ redraw: (@Sendable () -> Void)?
  ) {
    guard serial > lastPresented, current() else { return }
    if let failure {
      Logger(subsystem: "com.yohaku.workspace", category: "Display")
        .error("Metal preview rejected frame \(serial) with error \(failure)")
      if !retried {
        retried = true
        redraw?()
      }
      return
    }
    retried = false
    lastPresented = serial
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    pending.drawable.present()
    CATransaction.commit()
  }
}

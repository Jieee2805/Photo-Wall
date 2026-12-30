import Composition
import Core
import CoreImage
import Foundation
import Media
import Metal
import QuartzCore

typealias F4 = SIMD4<Float>
struct Quad {
  var center = F4.zero, axes = F4.zero, style = F4.zero, crop = F4.zero, grade = F4.zero,
    tone = F4.zero, finish = F4(0, 0, 0, 1), optics = F4.zero, accent = F4.zero, paper = F4.zero
  var effects = F4.zero, stock = F4.zero, stroke = F4.zero
  var aperture = F4.zero
  var negative = F4.zero, printCurve = F4.zero, dye = F4.zero, balance = F4.zero
  var dynamicRange = F4.zero
  var image: MTLResourceID
  var pad: UInt64 = 0
  init(_ box: CGRect, _ view: CGRect, _ angle: Double, _ texture: MTLTexture) {
    let w = box.width
    let h = box.height
    let x = 2 / view.width
    let y = -2 / view.height
    center = F4(
      Float((box.midX - view.minX) * x - 1), Float((box.midY - view.minY) * y + 1),
      Float(w * x * cos(angle)), Float(h * y * cos(angle)))
    axes = F4(
      Float(-h * x * sin(angle)), Float(w * y * sin(angle)),
      Float(texture.width) / Float(texture.height), Float(w / h))
    image = texture.gpuResourceID
    stock.w = texture.pixelFormat == .rgba8Unorm ? 1 : 0
    paper = F4(0, 4, Float(w), Float(h))
  }
}
func rgb(_ value: Int, _ a: Float = 1) -> F4 {
  func channel(_ n: Int) -> Float { pow(Float(n & 255) / 255, 2.2) }
  return F4(channel(value >> 16), channel(value >> 8), channel(value), a)
}
package struct Viewport: Sendable {
  package var revision: Int?
  package var interacting = false
  package var adaptiveMotion = true
  package var adjustingLayout = false
  package var editingMap = false
  package var hdrAmount = 1.0
  package var desk: (Double, Double, Double) = (0.12, 0.12, 0.12)
  package var rect: CGRect, selection: Set<UUID>, hdr: Bool, bypass: Bool, quality: Int
  package init(
    _ r: CGRect, selection: Set<UUID> = [], hdr: Bool = true, bypass: Bool = false,
    quality: Int = 4096, desk: (Double, Double, Double) = (0.12, 0.12, 0.12)
  ) {
    rect = r
    self.selection = selection
    self.hdr = hdr
    self.bypass = bypass
    self.quality = quality
    self.desk = desk
  }
}
package final class MetalStudio {
  package let device: MTLDevice
  let queue: MTL4CommandQueue, pipeline: MTLRenderPipelineState
  private let displayPipeline: MTLRenderPipelineState
  let context: CIContext
  let working = CGColorSpace(name: CGColorSpace.extendedLinearDisplayP3)!
  let pool: PhotoPool
  package var outstanding: Int { pool.outstanding }
  package var invalidate: (@Sendable () -> Void)?
  let blank: MTLTexture
  // Only the serial draw owner writes these. A successful fence is required for reuse.
  var playback = [UUID: MTLTexture]()
  var screenBatch: ViewportBatch?
  var overviewBatch: ViewportBatch?
  var labelBatch: MapLabelBatch?
  final class FrameSlot {
    let allocator: MTL4CommandAllocator
    let command: MTL4CommandBuffer
    let argumentTable: MTL4ArgumentTable
    let displayTable: MTL4ArgumentTable
    let residency: MTLResidencySet
    var vertexBuffer: MTLBuffer?
    private var canvas: MTLTexture?

    // Never blend hundreds of overlapping primitives directly into a scan-out
    // surface. Reuse a private target only after this slot's completion fence.
    func renderTarget(for output: MTLTexture) throws -> MTLTexture {
      if let canvas, canvas.width == output.width, canvas.height == output.height {
        return canvas
      }
      let d = MTLTextureDescriptor.texture2DDescriptor(
        pixelFormat: output.pixelFormat, width: output.width, height: output.height, mipmapped: false)
      d.storageMode = .private
      d.usage = [.renderTarget, .shaderRead]
      canvas = nil
      guard let target = output.device.makeTexture(descriptor: d) else {
        throw StudioError("无法分配预览缓冲区")
      }
      canvas = target
      return target
    }

    var retained: [(Quad, MTLTexture)] = []
    var signalValue: UInt64 = 0
    var resident = false
    init(_ gpu: MTLDevice) throws {
      guard let alloc = gpu.makeCommandAllocator(), let cmd = gpu.makeCommandBuffer() else {
        throw StudioError("GPU 资源不足")
      }
      let info = MTL4ArgumentTableDescriptor()
      info.maxBufferBindCount = 1
      argumentTable = try gpu.makeArgumentTable(descriptor: info)
      let display = MTL4ArgumentTableDescriptor()
      display.maxTextureBindCount = 1
      displayTable = try gpu.makeArgumentTable(descriptor: display)
      let resDesc = MTLResidencySetDescriptor()
      resDesc.initialCapacity = 256
      residency = try gpu.makeResidencySet(descriptor: resDesc)
      allocator = alloc
      command = cmd
    }
  }
  private let slots: [FrameSlot]
  private var slotIndex = 0
  private let frameFence: MTLSharedEvent
  private let display = DisplaySubmission()
  private var nextSignal: UInt64 = 0
  let printCache = PrintCache()
  struct Overlay {
    let project: Project
    let geometry: UInt64
    let area: CGRect
    let scale: Double
    let texture: MTLTexture
  }
  var lastOverlay: Overlay?
  var motionOverlay: Overlay?
  var motionUnderlay: Overlay?
  @discardableResult func drainGPU() -> Bool {
    var highest: UInt64 = 0
    for slot in slots where slot.signalValue > highest { highest = slot.signalValue }
    if highest > 0 && !frameFence.wait(untilSignaledValue: highest, timeoutMS: 10000) { return false }
    for slot in slots {
      slot.signalValue = 0
      slot.retained.removeAll(keepingCapacity: true)
    }
    return true
  }
  deinit {
    drainGPU()
    for slot in slots where slot.resident { slot.residency.endResidency() }
  }
  package func prepare(
    _ assets: [Asset], sources: [UUID: Source], store: PreviewStore = .shared, hdr: Bool = true,
    isolation: isolated (any Actor)? = #isolation
  ) async {
    // A source-generation change can leave the same IDs pointing at new pixels.
    drainGPU()
    pool.jobs.cancelAllOperations()
    labelBatch = nil
    screenBatch = nil
    overviewBatch = nil
    motionOverlay = nil
    motionUnderlay = nil
    lastOverlay = nil
    printCache.underlayDetail = nil
    printCache.overlayDetail = nil
    await pool.prepare(assets, sources, store, hdr: hdr)
  }
  package init() throws {
    guard let gpu = MTLCreateSystemDefaultDevice(), let q = gpu.makeMTL4CommandQueue(),
      let fence = gpu.makeSharedEvent(),
      let url = Bundle.module.url(forResource: "Studio", withExtension: "msl"),
      let grading = Bundle.module.url(forResource: "Grading", withExtension: "msl")
    else { throw StudioError("找不到 Metal 4 渲染设备或着色器") }
    slots = try (0..<3).map { _ in try FrameSlot(gpu) }
    frameFence = fence
    device = gpu
    queue = q
    let source = try String(contentsOf: url, encoding: .utf8).replacingOccurrences(
      of: "#include \"Grading.msl\"", with: String(contentsOf: grading, encoding: .utf8))
    // The fragment shader relies on isfinite even in optimized builds.
    let options = MTLCompileOptions()
    options.mathMode = .relaxed
    let lib = try gpu.makeLibrary(source: source, options: options)
    let descriptor = MTLRenderPipelineDescriptor()
    descriptor.vertexFunction = lib.makeFunction(name: "place")
    descriptor.fragmentFunction = lib.makeFunction(name: "expose")
    let target = descriptor.colorAttachments[0]!
    target.pixelFormat = .rgba16Float
    target.isBlendingEnabled = true
    target.sourceRGBBlendFactor = .one
    target.destinationRGBBlendFactor = .oneMinusSourceAlpha
    target.sourceAlphaBlendFactor = .one
    target.destinationAlphaBlendFactor = .oneMinusSourceAlpha
    pipeline = try gpu.makeRenderPipelineState(descriptor: descriptor)
    let display = MTLRenderPipelineDescriptor()
    display.vertexFunction = lib.makeFunction(name: "canvasVertex")
    display.fragmentFunction = lib.makeFunction(name: "canvasPixel")
    display.colorAttachments[0].pixelFormat = .rgba16Float
    displayPipeline = try gpu.makeRenderPipelineState(descriptor: display)
    context = CIContext(mtlDevice: gpu, options: [.cacheIntermediates: false])
    guard let tex = gpu.makeTexture(descriptor: Self.descriptor(1, 1)) else {
      throw StudioError("显存不足")
    }
    blank = tex
    pool = PhotoPool(gpu, context, tex)
    var pixel = SIMD4<Float16>(0.65, 0.69, 0.68, 1)
    tex.replace(
      region: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0, withBytes: &pixel, bytesPerRow: 8)
  }
  static func descriptor(_ w: Int, _ h: Int) -> MTLTextureDescriptor {
    let d = MTLTextureDescriptor.texture2DDescriptor(
      pixelFormat: .rgba16Float, width: w, height: h, mipmapped: false)
    d.storageMode = .shared
    d.usage = [.shaderRead, .shaderWrite, .renderTarget]
    return d
  }
  package func draw(
    _ p: Project, spread: Spread, sources: [UUID: Source], view: Viewport, width: Int, height: Int,
    export: Bool = false, frames: [UUID: CIImage] = [:], drawable: CAMetalDrawable? = nil,
    prepared: ScreenBatch? = nil, shouldPresent: @escaping @Sendable () -> Bool = { true }
  ) throws -> MTLTexture {
    guard width > 0, height > 0, width <= 16384, height <= 16384 else {
      throw StudioError("单次绘制尺寸超限，请使用分块输出")
    }
    guard
      let output = drawable?.texture
        ?? device.makeTexture(descriptor: Self.descriptor(width, height))
    else { throw StudioError("GPU 资源不足") }
    let work: [(Quad, MTLTexture)]
    if let prepared, !export {
      work = prepared.items
    } else {
      pool.beginFrame()
      work = try quads(spread.renderingProject(p), spread, sources, view, width, export, frames)
    }
    let slot = slots[slotIndex]
    slotIndex = (slotIndex + 1) % slots.count
    if slot.signalValue > 0 {
      guard frameFence.wait(untilSignaledValue: slot.signalValue, timeoutMS: 10000) else {
        throw StudioError("GPU 超时")
      }
      slot.signalValue = 0
    }
    slot.retained.removeAll(keepingCapacity: true)
    slot.allocator.reset()
    let count = work.count
    let length = MemoryLayout<Quad>.stride * count
    if (slot.vertexBuffer?.length ?? 0) < max(4096, length) {
      slot.vertexBuffer = device.makeBuffer(
        length: max(4096, length * 5 / 4), options: .storageModeShared)
    }
    guard let buffer = slot.vertexBuffer else { throw StudioError("画布空间不足") }
    if count > 0 {
      let vertices = buffer.contents().bindMemory(to: Quad.self, capacity: count)
      for i in work.indices { vertices[i] = work[i].0 }
    }
    slot.residency.removeAllAllocations()
    slot.residency.addAllocation(buffer)
    let target = drawable == nil ? output : try slot.renderTarget(for: output)
    slot.residency.addAllocation(target)
    var seen = Set<ObjectIdentifier>()
    seen.reserveCapacity(work.count)
    for (_, t) in work where seen.insert(ObjectIdentifier(t)).inserted {
      slot.residency.addAllocation(t)
    }
    slot.residency.commit()
    if !slot.resident {
      slot.residency.requestResidency()
      slot.resident = true
    }
    let table = slot.argumentTable
    table.setAddress(buffer.gpuAddress, index: 0)
    let command = slot.command
    command.beginCommandBuffer(allocator: slot.allocator)
    command.useResidencySet(slot.residency)
    if let drawable { command.useResidencySet(drawable.layer.residencySet) }
    let pass = MTL4RenderPassDescriptor()
    pass.renderTargetWidth = width
    pass.renderTargetHeight = height
    pass.colorAttachments[0].texture = target
    pass.colorAttachments[0].loadAction = .clear
    pass.colorAttachments[0].storeAction = .store
    pass.colorAttachments[0].clearColor = MTLClearColorMake(
      view.desk.0, view.desk.1, view.desk.2, 1)
    guard let enc = command.makeRenderCommandEncoder(descriptor: pass) else {
      command.endCommandBuffer()
      throw StudioError("无法创建绘制命令")
    }
    enc.setRenderPipelineState(pipeline)
    enc.setArgumentTable(table, stages: [.vertex, .fragment])
    enc.setViewport(
      MTLViewport(
        originX: 0, originY: 0, width: Double(width), height: Double(height), znear: 0, zfar: 1))
    let x = max(0, Int((-view.rect.minX / view.rect.width * Double(width)).rounded()))
    let y = max(0, Int((-view.rect.minY / view.rect.height * Double(height)).rounded()))
    let right = min(
      width, Int(((spread.size.width - view.rect.minX) / view.rect.width * Double(width)).rounded())
    )
    let bottom = min(
      height,
      Int(((spread.size.height - view.rect.minY) / view.rect.height * Double(height)).rounded()))
    if right > x && bottom > y && count > 0 {
      enc.setScissorRect(MTLScissorRect(x: x, y: y, width: right - x, height: bottom - y))
      enc.drawPrimitives(
        primitiveType: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: count)
    }
    enc.endEncoding()
    if drawable != nil {
      try encodeDisplay(command, table: slot.displayTable, canvas: target, output: output)
    }
    command.endCommandBuffer()
    // The slot fence or encoding may have outlasted the requested content.
    // Nothing is in flight until commit, so an obsolete frame can be dropped.
    if drawable != nil && !shouldPresent() { return output }
    nextSignal &+= 1
    let token = nextSignal
    if let drawable {
      display.submit(command, on: queue, to: drawable, serial: token,
        current: shouldPresent, redraw: invalidate)
    } else {
      queue.commit([command])
    }
    queue.signalEvent(frameFence, value: token)
    slot.signalValue = token
    slot.retained = work
    if drawable == nil {
      // Offscreen exports and thumbnails must complete before returning for CPU readback.
      let done = withExtendedLifetime((work, output)) {
        frameFence.wait(untilSignaledValue: token, timeoutMS: 10000)
      }
      guard done else { throw StudioError("GPU 超时") }
      slot.retained.removeAll(keepingCapacity: true)
      slot.signalValue = 0
    }
    return output
  }
  // The screen is a single opaque full-frame render target. Only the final
  // pass can access it. The scene pass stays on a slot-owned private texture.
  func encodeDisplay(
    _ command: MTL4CommandBuffer, table: MTL4ArgumentTable, canvas: MTLTexture, output: MTLTexture
  ) throws {
    let pass = MTL4RenderPassDescriptor()
    pass.renderTargetWidth = output.width
    pass.renderTargetHeight = output.height
    pass.colorAttachments[0].texture = output
    pass.colorAttachments[0].loadAction = .dontCare
    pass.colorAttachments[0].storeAction = .store
    table.setTexture(canvas.gpuResourceID, index: 0)
    guard let encoder = command.makeRenderCommandEncoder(descriptor: pass) else {
      command.endCommandBuffer()
      throw StudioError("无法提交预览帧")
    }
    encoder.barrier(afterQueueStages: .fragment, beforeStages: .fragment, visibilityOptions: .device)
    encoder.setRenderPipelineState(displayPipeline)
    encoder.setArgumentTable(table, stages: .fragment)
    encoder.drawPrimitives(primitiveType: .triangle, vertexStart: 0, vertexCount: 3)
    encoder.endEncoding()
  }

  // draw has already waited for its GPU fence. The CIImage keeps the texture
  // alive through the encoder render; avoid a CPU readback of every movie frame.
  package func movieImage(_ texture: MTLTexture) -> CIImage {
    guard let image = CIImage(mtlTexture: texture, options: [.colorSpace: working]) else {
      return read(texture)
    }
    // Metal texture rows and the bitmap initializer have opposite vertical origins.
    return image.transformed(
      by: CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: CGFloat(texture.height)))
  }
  package func read(_ texture: MTLTexture) -> CIImage {
    let n = texture.width * 8
    var bytes = Data(count: n * texture.height)
    bytes.withUnsafeMutableBytes {
      texture.getBytes(
        $0.baseAddress!, bytesPerRow: n, from: MTLRegionMake2D(0, 0, texture.width, texture.height),
        mipmapLevel: 0)
    }
    return CIImage(
      bitmapData: bytes, bytesPerRow: n, size: CGSize(width: texture.width, height: texture.height),
      format: .RGBAh, colorSpace: working)
  }
}
final class Texture: NSObject {
  let item: MTLTexture
  init(_ item: MTLTexture) { self.item = item }
}

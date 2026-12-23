import SwiftUI
import AppKit
import CoreImage
import YohakuCoreBridge
import YohakuDesignSystem
import YohakuEngine

struct MomentsPreviewSheetView: View {
    @Bindable var vm: StudioViewModel
    @State private var sliceImages: [NSImage] = []
    @State private var sliceRects: [SliceRectModel] = []
    @State private var inspectIndex: Int?

    private var rows: Int { vm.boolValue("slice", "enabled") ? max(1, vm.intValue("slice", "rows", default: 3)) : 3 }
    private var cols: Int { vm.boolValue("slice", "enabled") ? max(1, vm.intValue("slice", "cols", default: 3)) : 3 }

    var body: some View {
        ZStack {
            VStack(spacing: 0) {
                HStack {
                    Image(systemName: "iphone")
                        .foregroundStyle(Color.accentColor)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("朋友圈九宫格实景模拟")
                            .font(.system(size: 13.5, weight: .semibold))
                        Text("\(rows) × \(cols) 切片 · 点击任意格放大检查切缝")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button { vm.momentsPreviewOpen = false } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 16))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)

                Divider()

                ScrollView {
                    HStack(alignment: .top, spacing: 12) {
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(Color.accentColor)
                            .frame(width: 40, height: 40)
                            .overlay(
                                Text("余")
                                    .font(.system(size: 18, weight: .medium, design: .serif))
                                    .foregroundStyle(.white)
                            )

                        VStack(alignment: .leading, spacing: 8) {
                            Text("余白 · YOHAKU")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(Color(hex: 0x576B95))
                            Text("\(vm.stringValue("stamp", "title").isEmpty ? vm.docName : vm.stringValue("stamp", "title"))，把这一年的光影拼成一张大画幅。")
                                .font(.system(size: 13))
                                .foregroundStyle(.black.opacity(0.9))

                            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: cols), spacing: 4) {
                                ForEach(Array(sliceImages.enumerated()), id: \.offset) { idx, img in
                                    Button {
                                        inspectIndex = idx
                                    } label: {
                                        ZStack(alignment: .bottomTrailing) {
                                            Image(nsImage: img)
                                                .resizable()
                                                .aspectRatio(1, contentMode: .fill)
                                                .clipped()
                                            Text(String(format: "%02d", idx + 1))
                                                .font(.system(size: 9, weight: .bold, design: .monospaced))
                                                .foregroundStyle(.white)
                                                .padding(.horizontal, 4)
                                                .padding(.vertical, 1)
                                                .background(Color.black.opacity(0.5), in: RoundedRectangle(cornerRadius: 3))
                                                .padding(3)
                                        }
                                    }
                                    .buttonStyle(.plain)
                                }
                            }

                            HStack {
                                Text("刚刚 · 实况 HDR")
                                Spacer()
                                Text("••")
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 2)
                                    .background(Color(white: 0.95), in: RoundedRectangle(cornerRadius: 4))
                                    .foregroundStyle(Color(hex: 0x576B95))
                            }
                            .font(.system(size: 11))
                            .foregroundStyle(.gray)
                            .padding(.top, 2)
                        }
                    }
                    .padding(20)
                    .background(Color.white)
                }

                Divider()

                HStack {
                    Text("模拟白底灰缝预览（缩略合成）")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("返回微调") { vm.momentsPreviewOpen = false }
                    Button("前往导出") {
                        vm.momentsPreviewOpen = false
                        vm.showExportSheet = true
                    }
                    .buttonStyle(.borderedProminent)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
            }
            .frame(width: 460, height: 600)

            // Single slice zoom overlay
            if let idx = inspectIndex, idx < sliceImages.count {
                ZStack {
                    Color.black.opacity(0.84)
                        .onTapGesture { inspectIndex = nil }
                    VStack(spacing: 12) {
                        HStack {
                            Spacer()
                            if idx < sliceRects.count {
                                Text("切片 \(String(format: "%02d", idx + 1)) / \(sliceImages.count)（\(sliceRects[idx].width)×\(sliceRects[idx].height) px）")
                                    .font(.system(size: 12, design: .monospaced))
                                    .foregroundStyle(.white)
                            }
                            Spacer()
                            Button { inspectIndex = nil } label: {
                                Image(systemName: "xmark.circle.fill").foregroundStyle(.white.opacity(0.8))
                            }.buttonStyle(.plain)
                        }
                        Image(nsImage: sliceImages[idx])
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                            .shadow(radius: 20)
                        HStack(spacing: 24) {
                            Button {
                                inspectIndex = (idx - 1 + sliceImages.count) % sliceImages.count
                            } label: { Label("上一片", systemImage: "chevron.left") }
                            Button {
                                inspectIndex = (idx + 1) % sliceImages.count
                            } label: { Label("下一片", systemImage: "chevron.right") }
                        }
                        .foregroundStyle(.white)
                        .buttonStyle(.plain)
                    }
                    .padding(24)
                }
            }
        }
        .task { buildTiles() }
    }

    private func buildTiles() {
        let baseCI = vm.previewSDRImage ?? vm.previewHDRImage
        guard let ci = baseCI, ci.extent.width > 0, ci.extent.height > 0,
              let cgFull = YohakuEngineAPI.sharedCIContext.createCGImage(ci, from: ci.extent, format: .RGBA8, colorSpace: YohakuEngineAPI.displayP3) else {
            return
        }
        let rCuts = vm.boolValue("slice", "enabled") ? [0.0] + vm.doubleArray("slice", "rowCuts") + [1.0] : (0...3).map { Double($0) / 3.0 }
        let cCuts = vm.boolValue("slice", "enabled") ? [0.0] + vm.doubleArray("slice", "colCuts") + [1.0] : (0...3).map { Double($0) / 3.0 }
        let w = Double(cgFull.width)
        let h = Double(cgFull.height)
        var imgs: [NSImage] = []
        var rects: [SliceRectModel] = []
        let dimW = Double(vm.exportDims?.canvasWidthPx ?? Int(w))
        let dimH = Double(vm.exportDims?.canvasHeightPx ?? Int(h))
        var idx = 0
        for r in 0..<(rCuts.count - 1) {
            for c in 0..<(cCuts.count - 1) {
                let rx = Int(floor(cCuts[c] * w))
                let ry = Int(floor(rCuts[r] * h))
                let rw = max(1, Int(ceil((cCuts[c + 1] - cCuts[c]) * w)))
                let rh = max(1, Int(ceil((rCuts[r + 1] - rCuts[r]) * h)))
                if let crop = cgFull.cropping(to: CGRect(x: rx, y: ry, width: rw, height: rh)) {
                    imgs.append(NSImage(cgImage: crop, size: NSSize(width: rw, height: rh)))
                    if let s = try? JSONDecoder().decode(SliceRectModel.self, from: Data("""
                        {"index":\(idx),"row":\(r),"col":\(c),"x":\(Int(cCuts[c] * dimW)),"y":\(Int(rCuts[r] * dimH)),"width":\(Int((cCuts[c + 1] - cCuts[c]) * dimW)),"height":\(Int((rCuts[r + 1] - rCuts[r]) * dimH)),"label":"\(String(format: "%02d", idx + 1))"}
                        """.utf8)) {
                        rects.append(s)
                    }
                    idx += 1
                }
            }
        }
        sliceImages = imgs
        sliceRects = rects
    }
}

#Preview("Moments Preview") {
    MomentsPreviewSheetView(vm: PreviewFixtures.makePreviewViewModel())
}

import Foundation
import CoreGraphics
import CoreImage
import YohakuCoreBridge

/// Lightweight mock state used solely by SwiftUI `#Preview` canvases in Xcode.
enum PreviewFixtures {
    static let sampleCatalog = CatalogMetadata(
        styles: [
            .init(id: "photowall", name: "拟物照片墙", jpName: "MEMORY WALL", tagline: "明信片混搭 · 地图贴纸 · 麻绳木夹串", freeform: true, featured: true),
            .init(id: "standard", name: "标准极简拼图", jpName: "GRID", tagline: "矩形/圆角/圆形色票 · 无缝色阶流光", freeform: false),
            .init(id: "film", name: "复古胶卷印样", jpName: "CONTACT SHEET", tagline: "35mm 金卷 · 120 · 幻灯框 · 哈苏印样", freeform: false, badge: "重做"),
            .init(id: "gallery", name: "美术馆展厅", jpName: "GALLERY", tagline: "离线足迹地图 · 展厅射灯 · 实木画框", freeform: false),
            .init(id: "postcard", name: "旅途明信片簿", jpName: "POSTCARD", tagline: "航空条纹边 · 邮票邮戳印记", freeform: false),
            .init(id: "zine", name: "画册杂志排印", jpName: "EDITORIAL", tagline: "月份章节编排与大片留白", freeform: false),
            .init(id: "calendar", name: "十二月编年历", jpName: "TWELVE MONTHS", tagline: "按十二个月份网格排布全年回忆", freeform: false, badge: "新"),
        ],
        arrangements: [
            .init(id: "seasonColorHybrid", label: "四季 · 季内按色彩", desc: "冬春夏秋顺时针"),
            .init(id: "seasonsClockwise", label: "四季 · 季内按日期", desc: "12月顺时针到11月"),
            .init(id: "colorClockwise", label: "四区色相顺时针", desc: "冷蓝→樱粉→翠绿→暖金"),
            .init(id: "chronological", label: "时间顺序铺排", desc: "按拍摄时间流转"),
        ],
        surfaces: [
            .init(id: "warmFelt", label: "暖白毛毡", jpLabel: "フェルト", defaultTint: "#EDE6DA", swatches: ["#EDE6DA", "#E3DACE"]),
            .init(id: "washi", label: "和纸棉纸", jpLabel: "和紙", defaultTint: "#F6F2EA", swatches: ["#F6F2EA", "#EFE8DC"]),
            .init(id: "cork", label: "原木软木板", jpLabel: "コルク", defaultTint: "#CFAF86", swatches: ["#CFAF86", "#C39F74"]),
            .init(id: "linen", label: "天然素麻", jpLabel: "リネン", defaultTint: "#E7DFD2", swatches: ["#E7DFD2", "#DDD3C4"]),
        ],
        frames: [
            .init(id: "galleryMat", label: "宽留白画框", jpLabel: "マット"),
            .init(id: "polaroid", label: "经典拍立得", jpLabel: "ポラロイド"),
            .init(id: "wood", label: "原木细框", jpLabel: "木枠"),
            .init(id: "deckle", label: "撕边手账纸", jpLabel: "耳付き和紙"),
        ],
        fasteners: [
            .init(id: "washiTape", label: "和纸胶带", jpLabel: "マステ"),
            .init(id: "brassPin", label: "黄铜工字钉", jpLabel: "真鍮鋲"),
            .init(id: "woodenPeg", label: "迷你原木夹", jpLabel: "木クリップ"),
            .init(id: "clip", label: "复古黄铜夹", jpLabel: "クリップ"),
        ],
        japaneseBgPalettes: [
            .init(id: "washi", label: "和紙白", hex: "#F6F2EA"),
            .init(id: "linen", label: "素麻灰", hex: "#E9E3D7"),
            .init(id: "matcha", label: "抹茶雾", hex: "#DCE2D7"),
            .init(id: "mistBlue", label: "雾蓝灰", hex: "#DAE2E8"),
        ],
        washiTapeColors: [
            .init(id: "creamDot", label: "奶白和纸", hex: "#F0E8D8"),
            .init(id: "sakura", label: "樱粉雾", hex: "#E8C6C0"),
            .init(id: "matcha", label: "抹茶青", hex: "#B9C7B0"),
            .init(id: "mistBlue", label: "雾蓝条", hex: "#AEC0CE"),
        ],
        atmospheres: [
            .init(id: "none", label: "纯净自然光", jpLabel: "なし"),
            .init(id: "komorebi", label: "树影婆娑", jpLabel: "木漏れ日"),
            .init(id: "shoji", label: "障子晨光", jpLabel: "朝凪"),
            .init(id: "windowSun", label: "午后斜窗", jpLabel: "窓影"),
        ],
        filmStyles: [
            .init(id: "kodak35", label: "35mm 柯达金卷", jpLabel: "35mm"),
            .init(id: "fuji120", label: "120 中画幅", jpLabel: "120判"),
            .init(id: "slideMount", label: "反转片幻灯框", jpLabel: "スライド"),
        ],
        filmCartridges: [
            .init(id: "kodakGold200", brand: "Kodak", name: "Gold 200", iso: "200", swatch: ["#F4B41A", "#C9241B", "#171512"]),
            .init(id: "fujiSuperia400", brand: "FUJIFILM", name: "Superia 400", iso: "400", swatch: ["#0E6B47", "#0A3E2A", "#E8E6DF"]),
        ],
        canvasFrames: [
            .init(id: "none", label: "无外框", swatch: "transparent"),
            .init(id: "galleryMat", label: "美术馆卡纸", swatch: "#FAF7F0"),
            .init(id: "oakFrame", label: "白橡木画框", swatch: "#BA9971"),
            .init(id: "paperBorder", label: "手账留白边", swatch: "#FCF9F2"),
        ],
        tonePresets: [
            .init(id: "original", label: "忠实原色", jpLabel: "原色"),
            .init(id: "airy", label: "日系清透", jpLabel: "透明感"),
            .init(id: "classicNeg", label: "富士 C-Neg", jpLabel: "ネガ"),
            .init(id: "portra400", label: "Portra 400", jpLabel: "柔暖"),
        ],
        canvasRatios: [
            .init(id: "4:3", label: "4:3 横版", w: 4, h: 3),
            .init(id: "3:4", label: "3:4 竖版", w: 3, h: 4),
            .init(id: "1:1", label: "1:1 正方", w: 1, h: 1),
            .init(id: "16:9", label: "16:9 宽屏", w: 16, h: 9),
        ],
        canvasTargets: [
            .init(id: "4k", label: "4K (4096)", px: 4096),
            .init(id: "8k", label: "8K (8192)", px: 8192),
            .init(id: "12k", label: "12K (12000)", px: 12000),
        ],
        moodboards: [
            .init(id: "seasonsWashi", name: "四季和纸墙", jpName: "四季の壁", tagline: "暖白毛毡混搭相框与木夹", swatchColors: ["#EDE6DA", "#E8C6C0", "#4A6274"]),
        ]
    )

    static func makePreviewViewModel(withPhotos: Bool = true) -> StudioViewModel {
        let vm = StudioViewModel(previewMode: true)
        vm.catalog = sampleCatalog
        if withPhotos {
            let mockPhotos: [PhotoAssetModel] = (0..<12).map { i in
                let ts = Double(1_700_000_000_000 + i * 86_400_000)
                let hdr = i % 3 != 0
                let live = i % 4 == 0
                let cam = i % 2 == 0 ? "Xiaomi 17 Ultra" : "NIKON Z fc"
                let hex = i % 2 == 0 ? "#8AA2A9" : "#D6B79B"
                let hue = Double(i * 30)
                return PhotoAssetModel(
                    id: "mock_\(i)",
                    filePath: "",
                    fileName: "DSC_\(1000 + i).JPG",
                    width: 4000,
                    height: 3000,
                    aspect: 4.0 / 3.0,
                    fileSize: 4_200_000,
                    mtimeMs: ts,
                    dateTaken: "2026:05:12 10:24:00",
                    timestampMs: ts,
                    cameraModel: cam,
                    lensModel: "35mm f/1.8",
                    focalLength: "35mm",
                    aperture: "f/2.0",
                    shutterSpeed: "1/250s",
                    iso: 100,
                    gps: nil,
                    isHDR: hdr,
                    headroom: hdr ? 3.8 : 1.0,
                    isLive: live,
                    mp4Offset: nil,
                    mp4Length: nil,
                    presentationTimestampUs: nil,
                    videoDuration: nil,
                    oklch: OklchColorModel(l: 0.65, c: 0.08, h: hue),
                    dominantHex: hex,
                    meter: nil
                )
            }
            vm.photos = mockPhotos
            vm.stats = LibraryStatsModel.compute(from: mockPhotos)
            vm.previewLogicalSize = CGSize(width: 2400, height: 1800)
            let warmBg = CIImage(color: CIColor(red: 0.93, green: 0.90, blue: 0.85, alpha: 1.0))
                .cropped(to: CGRect(x: 0, y: 0, width: 1200, height: 900))
            vm.previewSDRImage = warmBg
            vm.previewHDRImage = warmBg
        }
        return vm
    }
}

# 余白 · YOHAKU — Codex 项目交接文档

> **给 Codex 的开场提示**：本仓库不是 Git 仓库，且你是从零上下文接手本项目。请先通读本文档，再按需求修改代码。任何涉及视觉元素的改动（相框、固定物、胶卷边码、光影氛围、大画布装裱框、调色 LUT 等）都必须兼顾 **浏览器预览端** 与 **macOS 原生 Swift 导出端** 的一致性，并遵守下文第 6 节的 **真 HDR 预览与 CoreImage/Metal 避坑规范**。

---

## 最新交接 · 2026-12-23

本节优先于后面的历史版本记录。原有章节保留工程说明与排错经验，文件行数只作定位参考。涉及渲染的改动先阅读第 6 节。

### 启动与保护范围

工作目录为 `/Users/jie/Project/Photo Wall`。运行 `npm run dev`，前端使用 5179，后端使用 3721。检查 `curl -fsS http://127.0.0.1:5179/api/health`。服务重启后 loadedCount 可能归零，可在欢迎页重新载入。不要更改 5173 或向 `/Users/jie/Pictures/2026` 写入。样张保存在项目 exports 内，缓存保存在 .yohaku-cache 内。照片与地点均在本机处理。经纬度题签默认关闭，一旦开启会成为成片像素。

### 编辑入口和数据约定

| 入口 | 当前行为 | 主要实现 |
|---|---|---|
| 照片墙 → 展墙 | 移除重复陈列预设、四季水印和跳转按钮。支持墙色、当前入选照片铺墙及浓度。麻绳使用连续尺寸曲线，保留夹口与绳线接触点 | RightInspector、layoutEngine、renderCollage、HDRCompositor |
| 相框与固定物 | 自然、紧贴、翘边、混合。翘边由弧形投影表现，照片像素保持平面。木框和金属框保持刚性。普通展墙可选偏左、居中、偏右、双侧、错落或原位，麻绳和护角保留自身定位 | wallMaterials、WallTrim、ProceduralMaterials、HDRCompositor |
| 拍立得与展品铭牌 | 共享地点识别与 EXIF。拍立得可叠加日期、机型、城市、坐标、拍摄参数、签名。单张自定义 captionOverride 优先。展品铭牌可选城市、场馆、坐标或器材信息 | shared/layoutEngine.ts、shared/printArt.ts |
| 光影 | 新文档默认纯净自然光。障子晨光用归一化投影、渐弱木棂和径向暖光，旧文档保持原配置 | renderCollage、ProceduralMaterials |
| 胶卷 | 蜂蜜黄、松绿、炭黑暗盒及可独立开关的片头。按胶条方向预留 leadWidth，照片框与边码位置同时移动，短于 1.6 倍带宽的片段及幻灯片不加暗盒 | layoutEngine、filmArt |
| 杂志手帐 | 侧栏、索引、横幅、分栏，与三种刊系搭配。支持栏数、刊头字体、期号、纸色、分章、间距与主图 | layoutZine、decorationArt |
| 顶栏齿轮 | 预览质量与移动高清背景。高清移动偏好使用 localStorage 的 yo-crisp，默认关闭以优先流畅。导出分辨率独立 | TopBar、useStudioStore、CanvasViewport |

### 地图与字体

- 照片墙使用 photowall.atlas。展厅、极简、胶片、手帐及历史明信片工程共用 gallery.atlas 和 gallery.showRoute。照片墙贴纸与展厅可压边，极简与胶片按地图轮廓预留区域，数字海报和地图使用各自的遮罩。手帐和历史明信片在页侧或页首尾留出专栏，拖动可换边。新建明信片从照片墙相框进入。
- 行政区图使用 shared/regions.json 的现有离线多边形，随缩放调整边界对比度。仅覆盖已有地区，未覆盖区域保留水陆轮廓。没有实时行政区校正，名称和历史边界仅供旅行记录。资料来源与精度见 [ATLAS.md](scripts/ATLAS.md)。
- 行程连线、地点标记、热力三类。棉线、图钉、地点文字独立选择。旧 route/thread 和 cities/dots 数据兼容。新增木纹、白瓷和琉璃，与原有金属和漆面并存。比例尺、指北针和边框独立设置。
- shared/fontCatalog.ts 记录开发机 170 个字体族及 PostScript 名，供地图、展厅与手帐复用。未复制或分发字体文件。Canvas 使用族名，Core Text 解析 ps: 前缀。字库缺字和跨机器回退可能导致排版差异。印前检查中文、日文与英文。

### 照片调色与校样故障

1. 编辑模式选中一张照片，在调色页顶部调整 cropZoom、cropX、cropY。缩放范围 1–5，取景偏移为 ±0.5。tone.locals 按照片 ID 保存六项相对值，planGrades 在全组调整和自动测光后叠加。导出清单使用 photoTone 和 highlightGain。裁切、调色可分别复位。
2. 原生校样和静图使用 Display P3 的 33³ 立方体。先缓存三个轴的响应，再计算每个体素的亮度与色度。曝光增加时使用连续肩部曲线。保留 HDR 超白部分与逐片物化。新预设为程序生成的原创风格，非厂商标定 LUT。旧暖阳奶杏、京都微阴、北海道雪蓝、银盐黑白仅保留读取兼容。修改曲线须同步 shared/colorGrading.ts 和 HDRCompositor.swift，并更新 server/photoLibrary.ts 的 proof 缓存版本。
3. SDR 高光扩展默认关闭，使用线性光三次曲线生成额外亮度，仅应用于 SDR 来源的 HDR 校样和静态合成。无法找回原图已裁掉的细节。铺墙图片按装饰层处理，不随单张调色。浏览器 SDR 和实况播放预览使用近似路径，不能据此判断实际 HDR 峰值。
4. 预览滑块停止约 360 ms 后请求校样。server/photoLibrary.ts 合并同键请求，最多并发两个原生批次，480 / 1280 / 大图单批上限分别为 6 / 3 / 1，未生成文件的项目再单独尝试一次。旧校样在下一份解码前保留。DOM HDR 模式下单改色调不重建整张背景。可见照片超过 420 张会进入 Canvas 回退。
5. 本轮在受限运行环境中 12 张校样均报 Failed encoding HDR thumbnail。换到获准访问 macOS 图像服务的本机进程后均成功。nativeReady 只证明引擎存在。遇到相同提示先查服务权限、原片可读性、接口 HTTP 状态及实际 JPEG 增益图，再检查编码。禁止通过取消增益图来掩盖失败。

### 本轮验收记录

- `npx tsc --noEmit`、`npm run build:native`、`npm run build:client`、`node --import tsx --test scripts/print-regression.test.ts` 通过，31 项测试。原生编译仍有弃用等警告，Vite 提示地图相关资源块较大。
- Chrome 独立会话测试设置、行政区底图、地点标记、琉璃、宋体。324 张素材中 293 张 HDR 校样成功解码。单张放大 1.4 倍、曝光 −0.2 时只有一张照片触发对应变更。浏览器验证覆盖交互，未对 XDR 屏幕做物理亮度测量。
- [六模板 42 张实导](exports/YOHAKU_Atlas_1798004666686/) 和 [324 张 4K 照片墙](exports/YOHAKU_Atlas_1798004675296/photowall/photowall_HDR.jpg) 均读取到 ISO 增益图。另有 [展厅和分栏手帐字体样张](exports/YOHAKU_Atlas_1798004785018/)。样张包含个人照片与足迹，仅供本机核验。
- 未复测手机实况播放、视频编码、超 12K 拼接、所有字体的跨机显示及长时间帧率。下一轮建议先跑第 8 节完整回归，重点观察大规模原片预览和快速切换调色预设。

---

## 1. 项目概述与核心愿景

**「余白 · YOHAKU」** 是一款面向年终旅行回顾与朋友圈/大画幅展陈的本地 Web + macOS 原生 GPU/Metal 拼图工作台，核心目标包括：

- **千图级超大画布**：架构设计支持 1,000+ 张照片拼接，支持每张照片以 `720p` / `1080p` / `1440p` / `2k` / `4k` 或画布目标分辨率（`4k`–`24k`、自定义）输出，并支持超 12K 像素分块拼接（gigapixel tiled export）。
- **真 HDR 与实况照片（Live / Motion Photo）全链路支持**：
  - 静态图支持 ISO 21496-1 Gain Map（Ultra HDR JPEG、HDR HEIC、16-bit HDR PNG）。
  - 实况图兼容小米 17 Ultra / 15 Ultra 尾部追加 HEVC/H.264 MP4 的 Motion Photo 与 Apple Live Photo（成对 HEIC/JPG + MOV），并可导出动态拼接视频（HDR PQ/HLG MP4、SDR MP4）。
- **多模板与高审美自由定制**：标准拼图、拟物照片墙（含拍立得与麻绳挂拍模式）、重新设计的精细胶卷、画廊展墙、明信片、杂志手账共 6 种工程样式（左栏 5 个入口，明信片收在照片墙材质中）；支持全画布智能排列、自定义拖拽（规整模板自动吸附交换，照片墙自由摆放）、多选随机混搭相框/固定物/胶带配色。
- **自由切分导出**：支持任意横竖切刀（如发朋友圈 `3×3` 九宫格），可预览参考线、单独勾选导出切片并设置重叠像素。

### 美学方向（非常重要）

用户明确偏好 **明亮、稍低反差、克制留白的日系编辑/画廊审美**：
- 和纸（Washi）、素麻（Linen）、原木（Oak/Walnut）、柔和漫反射阴影、细 hairline 边框与克制的衬线/无衬线排印。
- 避免暗黑重对比、粗暴纯黑边块、廉价霓虹或过度拥挤的控制面板；重视触感细节、微交互反馈与高自定义下的界面秩序感。

---

## 2. 运行环境、常用命令与关键约束

| 项目 | 说明 |
| --- | --- |
| 工作区根目录 | `/Users/jie/Project/Photo Wall`（非 Git 仓库） |
| 操作系统/硬件 | macOS（Apple Silicon，依赖 Metal / CoreImage / CoreGraphics / CoreText / ImageIO / AVFoundation） |
| 前端技术栈 | React 19.3、Vite 8.4、Tailwind CSS v4.3、Zustand 5.1、TypeScript 7.1、`lucide-react` |
| 后端技术栈 | Express 5.3、`tsx`、`sharp` 0.35、`cors` |
| 原生渲染引擎 | Swift CLI `native/bin/yohaku-engine`（通过 `scripts/build-native.sh` 调用 `swiftc -O -whole-module-optimization` 编译） |
| 前端端口 | `http://127.0.0.1:5179`（`strictPort: true`，代理 `/api` → `http://127.0.0.1:3721`） |
| 后端端口 | `http://127.0.0.1:3721` |
| **禁用端口** | **切勿占用或操作端口 `5173`**（用户有其他无关进程占用） |

### 常用命令（在仓库根目录执行）

```bash
# 同时启动 Express 后端（tsx watch，3721）和 Vite 前端（5179）
npm run dev

# 编译 macOS 原生 Swift 引擎 → native/bin/yohaku-engine
npm run build:native

# TypeScript 类型检查 + 前端生产构建
npx tsc --noEmit && npm run build:client

# 全量构建（原生引擎 + 前端）
npm run build
```

> **重要提醒**：
> 1. 每次修改 `native/yohaku-engine/*.swift` 后，**必须**重新执行 `npm run build:native`，否则后端调用的仍是旧二进制文件。
> 2. `npm run dev:server` 使用 `tsx watch`，编辑 `server/*` 或 `shared/*` 会重启 Express 并清空内存中的 `currentLibrary`（需要在页面重新加载图库或请求 `/api/library/scan-stream`）。
> 3. 编写时本机后台可能已运行 `npm run dev`（`5179` 与 `3721`），如需确认直接访问服务即可，不要杀死无关进程。

### 真实测试图库与运行时目录

- **真实测试图库（只读，绝对不要修改或写入！）**：`/Users/jie/Pictures/2026`
  - 共 **324 张 JPG**（约 `8.9 GB`）：其中 **293 张**为 Ultra HDR Gain Map（最高 `5.0×` headroom），**171 张**为实况/动态照片（尾部附加 HEVC/H.264 MP4）。
  - 设备分布：Xiaomi 17 Ultra by Leica（127）、NIKON Z fc（109）、Xiaomi 15 Ultra（85）、DJI FC8482（3）。
  - **特殊坑点**：该图库中有 **110 张照片的 EXIF `Orientation = 0`**（必须按 `1` 正常方向处理），另有 2 张为 `Orientation = 8`。
- **本地缓存目录**：`.yohaku-cache/`（含 `index.json`、`thumbs320/`、`thumbs480hdr/`、`thumbs1280/`、`thumbs1280hdr/`、`video-compat/`）。
- **导出输出目录**：`exports/`（注意：保留用户已有的历史导出目录，例如 `exports/2026_年度旅行拾光_2026-12-20T18-17-13`）。
- **工程快照目录**：`projects/`（保存/读取 JSON 文档时自动使用）。

---

## 3. 目录结构与模块职责地图

当前共 **34 个源码文件，约 16,724 行代码**：

### 3.1 `shared/`（前后端唯一真相源）

| 文件 | 行数 | 职责 |
| --- | ---: | --- |
| `shared/types.ts` | 536 | `CollageDocument`（v3）、6 套模板/8 种排列/7 种相框/11 种固定物/6 种氛围/8 种大画布外框/5 种胶卷预设/10 种色调等全部类型与导出接口定义 |
| `shared/palettes.ts` | 512 | 和纸/毛毡/木纹/胶带/相框材质（如 `GALLERY_FRAME_MATERIALS`）等预设色板与元数据 |
| `shared/layoutEngine.ts` | 1393 | 全部模板排布算法、8 种全画布智能排列、胶卷条与装饰线 `DecorativeLine` 生成、`computeCanvasLogicalSize`、`computeExportDimensions` |
| `shared/colorGrading.ts` | 244 | 调色参数、单片计划、浏览器曲线及原生校样参数序列化 |
| `shared/slicing.ts` | 117 | 九宫格/任意行列切刀归一化（`normalizeCuts`）与切片矩形计算 |

### 3.2 `client/src/`（React 19 编辑器与四层混合预览）

| 文件 | 行数 | 职责 |
| --- | ---: | --- |
| `client/src/main.tsx` | 10 | 应用入口 |
| `client/src/App.tsx` | 93 | 顶层工作台布局（`TopBar` / `LeftSidebar` / `CanvasViewport` / `RightInspector` / 弹窗） |
| `client/src/styles/index.css` | 400 | 日系和纸设计 Token（CSS 变量）、字体栈、动效曲线、自定义滚动条与 `.y-btn-*` 按钮/滑块样式 |
| `client/src/store/useStudioStore.ts` | 698 | Zustand 状态管理：文档状态、图库扫描 SSE、Undo/Redo、预览画质切换、交互模式（平移/编辑）、照片多选与局部覆盖 `overrides` |
| `client/src/canvas/CanvasViewport.tsx` | 1203 | 四层混合真 XDR HDR 预览画布（`HdrPhotoCard`、`LiveVideoPlayer`）、鼠标焦点缩放、拖拽/吸附、`100%` 缩放与清晰度升级 |
| `client/src/canvas/renderCollage.ts` | 999 | Canvas 2D 底图/背景纹理/胶卷/麻绳/装饰物（`renderUnderlayCanvas`）、单张固定物（`drawWallFastener`）、光学柔焦光影/大画布外框/印章（`renderForegroundChromeCanvas`）、交互层（`renderInteractiveOverlay`）及 `getPhotoInnerRect` |
| `client/src/canvas/wallMaterials.ts` | 286 | 照片墙相框、纸边、夹子和图钉的材质绘制。浏览器画布与检查器小样复用，Swift 对应 `ProceduralMaterials.swift` |
| `client/src/canvas/textures.ts` | 199 | 程序化背景材质生成（毛毡、软木、牛皮纸、和纸、素麻、石膏等） |
| `client/src/canvas/imagePyramid.ts` | 145 | 缩略图与多级清晰度内存缓存管理 |
| `client/src/canvas/shadows.ts` | 55 | 柔和漫反射阴影辅助计算 |
| `client/src/canvas/spatialIndex.ts` | 49 | 旋转矩形命中检测（`hitTestPhoto`） |
| `client/src/components/RightInspector.tsx` | 1594 | 右侧属性检查器（画布/模板/排列/相框/固定物多选池/光影/外框/调色/印章/切分） |
| `client/src/components/ExportModal.tsx` | 467 | 导出弹窗（静态格式含显式 `sdr-jpeg` 与 `uhdr-jpeg` / `hdr-heic` / `hdr-png16` / `bigtiff` / `deepzoom`、实况格式、切片勾选、预计尺寸与大小、SSE 进度） |
| `client/src/components/TopBar.tsx` | 362 | 顶部栏（工程名、保存/加载、撤销/重做、打开目录、导出按钮） |
| `client/src/components/LeftSidebar.tsx` | 224 | 左侧照片池、筛选（HDR/Live/设备）、排序与快速定位 |
| `client/src/components/PhotoLightboxModal.tsx` | 242 | 单图灯箱精览（`1280 HDR` / `原图 HDR` / `SDR 基准` 切换，`Esc` / `←` / `→`） |
| `client/src/components/PhotoSelectionBar.tsx` | 171 | 选中照片浮动工具条（主图/隐藏/单图相框与固定物覆盖/锁定/重置） |
| `client/src/components/WelcomeOverlay.tsx` | 137 | 初次打开时的欢迎/导入文件夹引导层 |

### 3.3 `server/`（Express 后端与导出调度）

| 文件 | 行数 | 职责 |
| --- | ---: | --- |
| `server/index.ts` | 301 | Express API 服务、静态代理、生产 `dist/client` 托管、自动检查并编译 `yohaku-engine` |
| `server/photoLibrary.ts` | 395 | 目录扫描与缓存索引、缩略图生成、HDR 缩略图批量预热、Xiaomi MP4 H.264 `+faststart` 预览代理转码 |
| `server/exportPipeline.ts` | 706 | 导出任务队列、SSE 进度广播、常规 `≤12K` 单次渲染、`>12K` 分块渲染与 PQ16 Gain Map 缝合、实况封装与 DeepZoom/BigTIFF |
| `server/projectStore.ts` | 72 | 工程 JSON 读写、macOS 原生文件夹选择器、Finder 打开目录 |

### 3.4 `native/yohaku-engine/` 与脚本

| 文件 | 行数 | 职责 |
| --- | ---: | --- |
| `native/yohaku-engine/main.swift` | 120 | CLI 子命令入口（见下方列表） |
| `native/yohaku-engine/Models.swift` | 408 | 跨进程 JSON 请求/清单模型（必须与 `shared/types.ts`、`server/exportPipeline.ts` 对齐） |
| `native/yohaku-engine/MotionPhotoParser.swift` | 643 | 小米 Motion Photo 内嵌 MP4 解析提取、打包 `package-motion`、打包 Apple Live `package-apple-live` |
| `native/yohaku-engine/ProceduralMaterials.swift` | 1965 | 原生 CoreGraphics 纹理/纸张/10 种固定物/7 种相框/胶卷条/8 种大画布装裱框/印章与 CoreText 排版 |
| `native/yohaku-engine/HDRCompositor.swift` | 1548 | 原生 Metal/CoreImage HDR 合成引擎、批量扫描、Gain Map 缩略图生成、3D LUT 调色、光学柔焦氛围、分块 Gain Map 缝合（`stitchGainMap`） |
| `native/yohaku-engine/LiveVideoRenderer.swift` | 484 | 动态拼接视频渲染（`sync` / `wave` / `twinkle` 编舞，HDR PQ/HLG 与 SDR MP4） |
| `scripts/build-native.sh` | 34 | 编译 Swift 引擎脚本 |

### 3.5 Express HTTP API 列表（`server/index.ts`）

- `GET /api/health` — 健康检查、原生引擎就绪状态、默认测试目录与当前已加载数量
- `POST /api/library/scan` / `GET /api/library/scan-stream`（SSE）— 扫描文件夹
- `GET /api/library/current` — 获取当前内存图库快照
- `GET /api/photos/:id/thumb?size=320|480|1280&hdr=1` — 获取缩略图（带 `hdr=1` 返回真 ISO 21496-1 Gain Map HDR 缩略图）
- `GET /api/photos/:id/original` — 流式返回原始照片（供 `100%+` 缩放与原图 HDR 查看）
- `POST /api/photos/prewarm-hdr` — 并行预热 480px 真 HDR 缩略图
- `POST /api/photos/prewarm-live` — 后台预热最多 16 个 H.264 实况预览代理
- `GET /api/photos/:id/video`（支持 `?raw=1` byte-range）— 返回旋转修正后的 H.264 `+faststart` 实况预览视频
- `POST /api/export` / `GET /api/export/:jobId` / `GET /api/export/:jobId/events`（SSE）— 发起/查询/订阅导出任务
- `POST /api/system/pick-folder` / `POST /api/system/reveal` — macOS 原生选文件夹与 Finder 定位
- `GET /api/projects` / `POST /api/projects/save` / `GET /api/projects/:fileName` — 工程快照管理

### 3.6 `yohaku-engine` CLI 子命令（`native/yohaku-engine/main.swift`）

`scan` · `thumb` · `thumb-hdr` · `batch-thumb-hdr` · `extract-mp4` · `render-scene` · `render-live` · `package-motion` · `package-apple-live` · `stitch-gainmap`

---

## 4. 核心架构与渲染管线

### 4.1 布局单源真相

- 所有几何布局均由 `shared/layoutEngine.ts` 根据 `CollageDocument`（`shared/types.ts`, `version: 3`）统一计算，输出 `placed: PlacedPhoto[]` 与 `decorations: DecorativeLine[]`。
- 浏览器预览与 Swift 原生导出消费**完全同一套坐标**。

### 4.2 浏览器四层混合「真 XDR HDR」预览（`CanvasViewport.tsx` + `renderCollage.ts`）

1. **Layer 1（底图 Canvas）**：背景材质、纸张/毛毡纹理、麻绳、胶卷底层等。SDR 模式下按层序逐张绘制相框、照片与固定物。低缩放时复用离屏缓存（`CACHE_MAX_EDGE = 3000`），当 `zoom` 超过 `HI_RES_ZOOM_THRESHOLD = 0.45` 时切换为全 DPR Retina 视口实时重绘。
2. **Layer 2（原生 DOM `<img>` 卡片，`HdrPhotoCard`）**：
   - 按视口裁剪后最多挂载 420 张可见卡片。超限时用 SDR Canvas 显示总览，放大至可见数回到上限内自动恢复 HDR。
   - 每张 `<img>` 设置 `dynamicRangeLimit: 'no-limit'` 以触发 Apple Silicon / XDR 屏幕硬件级真 HDR 高光。
   - 根据 `previewQuality`（`fast` / `hd` / `original`）与屏幕物理像素自动升级加载：`480&hdr=1`（或 SDR `320`）→ `1280&hdr=1` → `/original`。
   - 照片墙的 `WallTrim` 在每张照片上方单独绘制相框和固定物，用 `clearRect` 留出透明窗口。照片和实况视频在窗口下方，使用同一个 `coverStyle` 对齐原生 `fitCover`。SDR 实况只补绘伸入窗口的固定物。
   - 修改材质时同步检查 `WallTrim.paintKey` 的重绘依赖与 Swift 的随机种子，避免更新后沿用旧小样或分块时纹理错位。
3. **Layer 3（前景装饰 Canvas）**：胶卷齿孔/边码、高斯柔焦光影氛围、大画布装裱外框、印章标题。
4. **Layer 4（交互覆盖层 Canvas）**：选中框、吸附参考线、拖拽反馈、九宫格切分参考线。 按 P 切换净览，隐藏标识和辅助线。

### 4.3 原生导出管线（`server/exportPipeline.ts` + `native/yohaku-engine/`）

- **静态格式**：`uhdr-jpeg`、`hdr-heic`、`hdr-png16`、`sdr-jpeg`、`sdr-png`、`bigtiff`、`deepzoom`
- **实况格式**：`motion-jpg`、`apple-live`、`video-hdr-mp4`、`video-sdr-mp4`
- **常规尺寸（单切片 ≤12K）**：直接调用 `yohaku-engine render-scene` 单次 GPU/Metal 合成并编码。
- **超大像素分块（>12K gigapixel HDR）**：逐块渲染 `raw-tile`（SDR）+ **1/4 分辨率 16-bit `ITU-R BT.2100 PQ` PNG** Gain Map 瓦片，再由 Swift CoreImage（`stitch-gainmap`）在 `extendedLinearDisplayP3` 空间直接无缝拼接并写回 ISO 21496-1 Gain Map。

---

## 5. 已完成功能与视觉体系现状（v3.0）

- **5 个工作台入口，保留 6 种工程样式**
  1. `photowall`（拟物照片墙：已合并拍立得风格，支持 `wall` 墙面贴附与 `twine` 麻绳挂拍两种模式）
  2. `standard`（标准拼图：矩形与圆角共用滑杆，兼容旧 `rounded`，另有圆形、等宽矩阵、边缘柔焦与羽化）
  3. `film`（精细胶卷：5 种样式 `kodak35` / `fuji120` / `slideMount` / `hasselblad` / `cinema35`，已消除两边多余黑区）
  4. `gallery`（画廊展墙：护墙板、射灯、装裱材质 `oak`/`walnut`/`maple`/`champagne`/`matteBlack`、展签）
  5. `postcard`（明信片：在拟物照片墙的材质面板切换，保留原工程 ID，支持航空斜纹、麻纸、双线、山景邮票与日戳）
  6. `zine`（杂志手账：`premium` / `brutus` / `kinfolk` 版本、刊头与章节标题）
- **8 种全画布智能排列**：默认 `seasonColorHybrid`（从左上角顺时针冬→春→夏→秋时间与色彩平滑过渡），另有 `seasonsClockwise`、`colorClockwise`、`colorGradientH`、`colorGradientDiag`、`colorRadial`、`chronological`、`scatter`。
- **6 种光学高斯柔焦光影氛围**：`komorebi`、`windowSun`、`venetianSoft`、`prismWarm`、`goldenRim`、`none`。
- **8 种大画布装裱外框**：`none`、`galleryMat`、`oakFrame`、`walnutFrame`、`champagneFrame`、`matteBlack`、`paperBorder`、`filmMask`（含 45° 斜接拼角、内描边 hairline 与底部铭文）。
- **10 种精细固定物（+ `none`）**：`washiTape`、`scotchTape`、`corkPin`、`fineNail`、`woodPushPin`、`brassPin`、`mapPin`、`woodenPeg`、`clip`、`photoCorners`；支持**相框多选池、固定物多选池、和纸胶带配色多选池**。
- **12 个调色入口，含原片**：`original`、`airy`、`classicNeg`、`classicChrome`、`pro400h`、`portra400`、`daylight`、`tungsten`、`slide50`、`rose`、`chrome`、`print`（支持曝光/反差/高光/阴影/色温/色调/饱和/褪色/颗粒/暗部提亮等精细滑块）。
- **UI 设计 Token（`client/src/styles/index.css`）**：
  - 底色系：`--washi-canvas: #F3F0E8`、`--washi-desk: #EAE5DA`、`--paper-surface: #FCFBF8`、`--stone-surface: #ECE7DC`
  - 墨色系：`--ink-primary: #2B2825`、`--ink-secondary: #5E5750`、`--ink-muted: #847B71`
  - 强调色：`--accent-indigo: #4A6274`、`--accent-persimmon: #B86B4B`、`--accent-matcha: #5E7559`、`--accent-gold: #A98647`
  - 字体：`--font-ui`（PingFang SC / Hiragino Sans）、`--font-display`（Hiragino Mincho ProN / Songti SC）
  - 动效：`--ease-out: cubic-bezier(0.23, 1, 0.32, 1)`、`--ease-in-out: cubic-bezier(0.77, 0, 0.175, 1)`
- **近期已修复并验证的导出 Bug**：
  1. 修复开启调色后大图/九宫格导出出现**全黑照片或横向半截截断**（Metal 3D-LUT 纹理绑定溢出 → 单图物化补丁解决）。
  2. 修复预览关闭 HDR（`doc.tone.hdrEnabled=false`）时导出 `uhdr-jpeg` / `hdr-heic` / `hdr-png16` **丢失 ISO Gain Map**（已在 `server/exportPipeline.ts` 强制为显式 HDR 格式启用 HDR 管线，并在 `ExportModal.tsx` 增加显式 `sdr-jpeg` 选项）。
  3. 修复 **`>12K` 分块导出丢失 HDR Gain Map**（改用 1/4 分辨率 16-bit `ITU-R BT.2100 PQ` PNG 瓦片由 Swift CoreImage 直接拼接）。

---

## 6. 关键架构不变量与避坑指南（必读）

### 6.1 双端渲染视觉一致性

- `shared/printArt.ts` 以逻辑坐标生成胶卷片边、幻灯片框、明信片、展厅和杂志的绘制指令。预览用 `client/src/canvas/drawPrint.ts`，`server/exportPipeline.ts` 将同一批 `art` / `imprint` 写入清单，由 Swift 的 `ProceduralMaterials.drawPrint` 以实际分辨率绘制。修改清单时一起更新 `Models.swift` 和原生二进制。
- `shared/colorGrading.ts` 中 `planGrades` 用入选照片的 OKLCH 亮度中位数估算暗片补偿。智能补光与色彩分离默认关闭，使用整组可见素材计算，分块和实况复用各自的 `photoTone`。预览的 SVG 只作用于照片与视频，SDR 仅在单次 `drawImage` 时使用滤镜。照片颗粒、柔焦与羽化由 `PhotoFinish.tsx`、`HDRCompositor.swift` 及 `LiveVideoRenderer.swift` 处理。请勿在整张画布上重新挂调色滤镜。
- 画廊足迹图须在面板手动开启。按时间连接有 GPS 的入选照片，投影为相对位置，不依赖在线地图。导出的图像会显示这条路线。手填场馆名和日期展签可单独使用。
- 胶卷按实际片边高度在内侧布置编号、文字及条码，外侧保留齿孔。自定义条数会根据画布比例和素材数量保护画幅，面板显示实际条数。杂志按月沿长边分割版面，重新排版与旧版可能不同。
任何对相框、固定物、胶卷边码/齿孔、明信片邮票、画廊展签、光影氛围、大画布装裱外框、印章或调色 LUT 的视觉修改，**必须同步核对以下两套实现**：
- 浏览器端：`client/src/canvas/renderCollage.ts` + `client/src/canvas/CanvasViewport.tsx`（`HdrPhotoCard`） + `client/src/canvas/wallMaterials.ts`
- 原生导出端：`native/yohaku-engine/ProceduralMaterials.swift` + `native/yohaku-engine/HDRCompositor.swift`（改完必须跑 `npm run build:native`）

### 6.2 浏览器真 XDR HDR 预览铁律
- **禁止**在 Layer 2 容器或 HDR `<img>` 上（当 `gradeLUT.isIdentity || hdrPassthrough` 时）叠加 CSS `filter`、`opacity < 1` 或 `backdrop-filter`，否则 Chromium / Safari 会将硬件 XDR HDR 降级压扁回 SDR。
- `<img>` 必须保留 `dynamicRangeLimit: 'no-limit'` 并在直通模式下保持 `filter: 'none'`。

### 6.3 CoreImage / Metal HDR 合成铁律（踩过的深坑）
1. **禁用截断 `[0, 1]` 的混合模式**：`CISubtractBlendMode`、`CIMultiplyBlendMode`、`CIScreenBlendMode`、`CISoftLightBlendMode` 会把 HDR 高光截断到 `[0, 1]`。阴影/颗粒请使用 `CIMultiplyCompositing`；叠加光线/HDR 溢出请使用 `CIAdditionCompositing` + `CIColorMatrix(R/G/B=2, A=0.5)`。
2. **禁止调用 `CIImage.settingAlphaOne(in:)`**：在 macOS CoreImage + GainMap 编码路径下会触发 Bug，把 `origExtent` 以外区域清零（`GainMapMin = -16.6`）。
3. **单图 3D-LUT 后必须物化**：在 `HDRCompositor.swift` 中，每张照片经过 `CIColorCubeWithColorSpace` 后、旋转合成到大画布前，**必须**在 `matLock` 下通过 `createCGImage` 物化为紧凑的 `fitSDR`（`.RGBA8` Display P3）与 `fitHDR`（`.RGBAh` Linear P3）补丁；否则 `>=4K` 多图合成会触发 Apple Silicon Metal 3D-LUT 纹理绑定溢出，导致随机照片全黑或横向截断。`renderScene` 中 `flatSDR` / `flatHDR` 亦须无条件物化。
4. **最终 HDR 输出限幅**：在调用 `jpegRepresentation` 写 Gain Map 前，必须用 `CIColorClamp` 将 `outHDR` 限制在 `[0, hdrHeadroom]`，避免元数据 `AlternateHeadroom` 异常膨胀。
5. **显式 HDR 格式不可静默降级**：`server/exportPipeline.ts` 对 `uhdr-jpeg`、`hdr-heic`、`hdr-png16` 必须强制走 Swift HDR 管线，无论预览开关 `doc.tone.hdrEnabled` 是否开启。
6. **超大像素（`>12K`）Gain Map 拼接**：绝对不要把无 HDR 元数据的普通 8-bit PNG 交给 `applyingGainMap(headroom:)`（CoreImage 会忽略它并输出纯 SDR）。必须走 1/4 分辨率 16-bit `ITU-R BT.2100 PQ` PNG 瓦片并在 Swift CoreImage 缝合。
7. **Gain Map `extent.origin` 归一化**：缩放 Gain Map 前必须将其 `extent.origin` 归零到 `(0, 0)`，并保留 `.expandToHDR` 兜底。

### 6.4 几何坐标与服务端注意事项
- **画布逻辑尺寸**：始终通过 `computeCanvasLogicalSize(aspectWidth, aspectHeight)` 推导 `logicalWidth` / `logicalHeight`，不要盲信可能陈旧的 `doc.canvas.logicalWidth`（曾导致 `2400×1800` 外框缩至 60%）。
- **Y 轴方向**：Canvas 2D 与 CoreGraphics `makeTopDownContext` 为 **Y 向下**，CoreImage 为 **Y 向上**，新增装饰物/光影/裁切时注意翻转。
- **EXIF Orientation**：扫描/解码时将 `Orientation = 0` 当作 `1` 处理。
- **Express 静态点目录**：从 `.yohaku-cache/` 返回文件必须传 `{ dotfiles: 'allow' }`（已存在于 `server/index.ts`）。

---

## 7. 建议 Codex 接力打磨的细节设计方向

以下方向均基于对当前源码的实际观察，按性价比与视觉收益排序：

1. **预览端 ↔ 导出端 1:1 材质细节对齐**
   - 照片墙的撕纸、齿孔、木框与金属框已有双端绘制。后续可用同一份布局对照斜接处和阴影边界，重点核对高倍率、不同屏幕像素密度与 XDR 真机亮度。
   - 进一步对齐 `gallery` 相框的 45° 斜接倒角高光、明信片邮戳与邮票角标细节，以及浏览器 vs CoreText 字体字重/字距（**注意不要给 Layer 2 HDR `<img>` 祖先加 `filter`/`opacity < 1`**，优先使用独立装饰层或 CSS mask/clip 并在真 HDR 环境下复测）。
2. **模板美学与排印微调**
   - `zine`：打磨刊头留白比例、章节序号与图文网格节奏（`premium` / `brutus` / `kinfolk` 差异化气质）。
   - `gallery`：优化护墙板线条、展厅射灯锥形衰减、展签排版层次。
   - `postcard`：精细化航空条纹纹理、邮戳弧形文字与邮票齿孔。
   - `film`：完善 `kodak35` / `fuji120` / `slideMount` / `hasselblad` / `cinema35` 边码微排版与胶片齿孔质感。
   - `photowall` 已按旋转后的夹点计算麻绳挂位。可继续优化手账纸片 `ephemera` 的质感。
3. **千图级（1,000+ 张）真 HDR 预览虚拟化**
   - 已按视口裁剪。可继续评估同屏超过 420 张时的显存占用与预览策略。
4. **右侧检查器与工作台 UI/UX 精修**
   - 模板、相框、固定物和光影已有小样。可继续拆分 `RightInspector.tsx`，补充外框与调色预设的缩略预览。
   - 细化撤销/重做快捷键提示、HDR/Live 状态标签、导出进度反馈与历史工程管理（重命名/删除/缩略图预览）。
5. **单图精修体验**
   - 增强 `PhotoSelectionBar.tsx` 与 `PhotoLightboxModal.tsx`：例如选中后直接拖拽画幅内裁切位置（`cropX`/`cropY`/`cropZoom`）、微调旋转角度、行内编辑拍立得配文、快捷图层上下移与交换位置。

---

## 8. 推荐验收与回归检查清单

每次完成一轮重要修改后，建议按以下顺序验证：

1. **静态检查与构建**
   ```bash
   npx tsc --noEmit && npm run build:client && npm run build:native
   node --import tsx --test scripts/print-regression.test.ts
   ```
2. **浏览器实时检查（`http://127.0.0.1:5179`，桌面视口 `1440×900`）**
   - 控制台 0 error、网络 0 4xx/5xx。
   - 324 张真实图库正常加载；Layer 2 HDR `<img>` 保持 `filter: none`。
   - 切换 `流畅 / 高清 / 原图` 与点击 `100%` 缩放时正确升级到 `1280&hdr=1` 或 `/original`。
   - 验证平移模式（`pan`）与编辑模式（`edit`）切换、鼠标指针位置为中心缩放、模板/外框/光影/固定物多选池渲染正常。
3. **原生导出 HDR 与无黑图回归测试**
   - 用真实图库导出至少：
     - 1 组 `3×3` 九宫格带日系调色预设（例如 `airy`）且预览 `doc.tone.hdrEnabled = false` 时的 `uhdr-jpeg`；
     -（若改了分块或 `HDRCompositor.swift`）1 组 `>12K`（如 `13000×9750`）`uhdr-jpeg` 分块导出。
   - 通过 Swift CoreImage / ImageIO 检查输出文件：
     - 含 ISO 21496-1 Gain Map（`hasISO = true`）；
     - headroom 正常（例如 `≈ 3.0`）；
     - HDR 高光像素（`> 1.05`）占比正常；
     - **0 异常黑块**（`SDR_black ≈ 0.00%`）；
     - 肉眼查看切片图片与 `>12K` 瓦片接缝处（例如 `(4096, 4096)` 附近）无接缝、无裁切错位。

## 本轮增补 · 离线地图、留白排版和逐片 HDR 均衡

- 展厅从「材质 → 足迹地图」开启，照片墙从「材质 → 地图」开启。默认关闭，照片墙独立保存，其余模板共用展厅地图配置。浏览模式仅平移画布，编辑模式可拖动地图。展厅默认放在题头，拖入展墙后可压边。选预设位置恢复固定锚点。照片覆盖的纸边优先选中照片。
- 单城识别先查离线边界，未命中时参考附近城市。仅用可见照片的有效 GPS 或用户指定的地点。校样图点击取经纬度，用户可改名、定半径、单独指定照片，也可添加零张照片的点。每城一点按首次到访连接，按照片落点会合并过于接近的标记。无定位且无手动地点时不占空间。
- 街区、极简、地形、线描与行政区五种底图共用经纬度投影。浏览器按需向本地服务获取街区和高程数据，原生导出由 Node 端同步查表，禁止在渲染时发起外部地图请求。server/cities.bin 和 server/terrain.bin 必须各自与 shared 里的索引匹配。详见 [地图来源、精度与重建说明](scripts/ATLAS.md)。
- 题头开关、地图宽高比、字体、压边随地图配置保存。压边默认关闭，支持至地图短边的 12%，题头和署名区域预留。五种快捷字形和本机字体选择器基于 macOS 字体，Canvas 使用字体族，Swift 用 PostScript 名称。明朝体须使用 HiraMinProN-W3 和 HiraMinProN-W6，否则 Core Text 可能静默回退。
- shared/atlas.ts 生成裁切后的矢量指令，shared/press.ts 定义印刷原语，Canvas 的 drawPrint 与 Swift 的 ProceduralMaterials.drawPrint 分别按同一逻辑坐标栅格化。保留默认选片范围的统一计算，切片不可按瓦片重算地图或调色。
- 明信片是 photowall 相框池成员，旧 postcard 工程保持原布局。印刷纸底在照片下层，邮票邮戳在照片上层，固定物最后绘制。排版里的数字镂空和地图贴纸使用 shared/negativeSpace.ts 分区布局，按原数量重新分配可用区域。地图与镂空为避让区，可保留麻绳、散落、大小错落与手动变换，自动布局避开地图外接矩形，手动位置允许压住地图，仅越入数字笔画时临时回落到自动位置。镂空支持 1 至 6 位，门槛为位数 × 9 + 8，可切圆体、方体和调节笔画。照片墙疏密负值表示重叠，正值表示留白。相纸投影在「材质 → 光与影」调整。角落邮戳由共享印刷指令生成，在相片和氛围层上方、总外框下方合成。
- 扫描在本地缓存 48 × 48 的 SDR 缩略图统计值。shared/colorGrading.ts 按可见照片分别计算阴影、曝光、高光、色偏、饱和度和 HDR 高光倍率。HDR 均衡默认关闭。参考高光余量的对数中位值和导出峰值，倍率限制在 0.4 至 1.6，单独使用时仅作用于超过参考白的部分。它是启发式照片均衡，不是显示器亮度测量。
- 开启 HDR 预览及真 XDR，且调色或高光均衡有实际变化时，静态 HDR 照片经 thumb-hdr 的可选 gain 与 proof 参数使用与导出相同的 Core Image 调色和增益计算，直接显示 ISO 增益 JPEG，不叠加 SVG。拖动停止约 360 ms 后更新。预览缓存按资产、尺寸、增益和调色参数隔离。直通对比绕过两者。SDR 照片和 Live 动画仍走原有路径。首次生成逐张加载，切换校样时保留上次成功加载的照片。显式 HDR 导出与预览开关独立。禁止给 HDR 父级加 filter。
- 回归命令为 `node --import tsx --test scripts/print-regression.test.ts`、`npx tsc --noEmit`、`npm run build:client` 和 `npm run build:native`。真实验收仍按上节执行，包含超过 12K 的大图及 3 × 3 切片。

## 贴纸变换和数字海报

- 编辑模式点击地图，顶部圆柄旋转，Shift 按 15° 吸附，右下角等比缩放。Option 拖动内部取景。地图外部变换保存在装饰项 rotation 与模板 atlas 中，Canvas 与 Swift 均围绕贴纸中心旋转。命中检测使用逆变换，切片需考虑旋转后的四角。
- 地图内部取景用 range 的倒数表示缩放倍率，panX、panY 按初始纸面归一化。校样点击取点和渲染共用投影。尽量标全模式向外搜索空位，地图外的城市不参与标注。手动压在地图上的照片可能遮挡文字。
- 极简拼图与胶片的「排版 → 数字海报」按笔画分区排版。posterBands 负责布局，shared/poster.ts 合并笔画边界并生成带圆角的复合轮廓。预览和原生导出共用奇偶裁切规则，一次填充渐变、纯色或整组数字共用的照片，避免逐段抗锯齿产生黑线。照片按整图坐标缩放和定位后再切片。极简默认联动照片圆角，可解除联动。胶片单独设置数字圆角。极简沿用画幅、间距、圆角与描边。胶片按方向重新分卷并生成齿孔与边码。两种模板的数字和颜色独立保存。四位数至少需要 44 张照片。检查 HDR 时同时核对画面内容，只有纸张或 SDR 内容的切片可能没有独立增益图。

- 自动识别地点的移除记录保存在各模板 atlas.excludedCities，以城市键过滤 sites。用户指定的地点优先。全移除且无其他定位时不再预留地图区域，列表仍可恢复。

## 实况播放验收

- LiveVideoRenderer 逐个解码切片相交的实况，按总像素预算缩放帧缓存。不要重新加 64 张数量限制。原生报告 animated 与 candidates，未能解码两帧的格子使用静态底图。导出结果栏展示每片计数。
- 安卓动态照片默认沿用 HDR 设置。motionSDR 仅切换安卓内嵌视频为 Rec.709 H.264，封面保持原来的增益图。按 HDR 状态分别复用 MP4。playbackEV 在转码前调整视频线性曝光，默认 0。检查长按变暗需在目标手机相册比较 PQ、HLG 和兼容模式，桌面解码无法代替手机验证。
- 原生实况使用 HDRCompositor.Playback 记录静图同序的纸面、相框、照片窗口、固定物与顶层光影。仅替换成功解码的窗口，每 16 张分批物化。禁止在合并后的整幅静图上追加视频。轨道矩阵转入 Core Image 前要翻转两个非对角项。SDR 预览视频置于透明画布下，视频就绪后按照片顺序开窗，HDR 预览仍在独立卡片中播放。

## 导出大小

- shared/exportSizes.ts 使用十进制 MB、非线性品质曲线、各切片像素尺寸、视频时长和编码格式。安卓同时选择 Ultra HDR 静图时复用其封面，单独导出动态照片的封面最长边限制为 4096。
- 未切片且长边不超过 12000 的画布可选「试编码 JPEG」。/api/estimate-jpeg 用当前原生管线在私有临时目录完整编码并计量 HDR、SDR JPEG，结束后清理本次临时目录。尺寸、画质或画面内容变化后测量结果失效。视频仍为估算，切勿用低分辨率样本线性放大推算增益图。

- 地图压边在照片墙和展厅同时作用于横纵两个方向。测试时将地图移至画面中央，保证四周都有照片。地图标题、比例尺与署名随压边内收，贴画布外沿的一侧不会额外生成照片。

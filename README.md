# 余白

一款面向 Apple 芯片 Mac 的原生照片排版与拼图应用。专为**千图级大规模拼接**、**HDR 与实况（Live）照片拼接导出**以及**高画质切割输出**打造，所有处理均在本地完成，不改动、不上传原片。

## 下载与安装

- **系统要求**：Apple 芯片（Apple Silicon）Mac，macOS 26 及以上
- **获取安装包**：前往 [Releases](https://github.com/Jieee2805/Photo-Wall/releases) 下载 `YOHAKU-v0.1-macOS-arm64.dmg`，打开后将「余白」拖入「应用程序（Applications）」即可。

> **首次打开提示**  
> 当前 v0.1 使用本地临时签名，暂未进行 Apple 公证。如果系统提示“无法验证开发者”或“文件已损坏”，在终端运行下面这行命令解除隔离标记后再打开即可：
> ```bash
> xattr -dr com.apple.quarantine "/Applications/余白.app"
> ```

## 核心特点

- **千图流畅拼接**  
  基于原生 Metal 4 渲染与分级预览机制，可轻松导入并实时排版上千张照片，缩放、平移、调整布局依然顺滑流畅。
- **HDR / 实况照片拼接与导出**  
  原生工作在广色域 HDR 管线（扩展线性 Display P3）下，支持直接拼接 HDR 照片、Apple 实况照片与安卓动态照片；可导出含增益图的 HDR JPG、Apple 实况照片（HEIC + MOV 或 `.livp`，支持一键添加到系统「照片」）、安卓动态照片，以及 SDR / HDR MP4 视频。
- **高画质原生输出**  
  导出与屏幕预览共用同一套高精渲染场景，输出阶段直接调用原片渲染，单片静图最高支持上亿像素，提供无损 PNG、高画质 SDR / HDR JPG 等格式，充分保留画面细节、光影质感与色彩层次。
- **灵活切割导出**  
  内置九宫格、四宫格、六宫格、横/竖三联以及自定义 1–9 行列切图，支持直接拖动切缝微调、按片勾选导出，并提供朋友圈实景预览，长图大图拆分发图一步到位。
- **六种排版样式与离线地图**  
  提供拟物照片墙、极简拼图、复古胶卷、美术馆展厅、画册杂志、十二月编年历六种模板，搭配多种相纸边框、胶带图钉、贴纸与调色预设；内置全球离线足迹地图，自动读取照片地点生成路线与标注。
- **只读原片与便携工程**  
  默认保存为 `.yohakuwork` 引用工程，原片始终只读；跨设备迁移时可一键打包成便携副本。

## 从源码构建

需要 Apple 芯片 Mac、macOS 26+，以及支持 macOS 26 SDK 和 Swift 6.2 的完整 Xcode。

用 Xcode 打开 `Yohaku.xcodeproj`，选择 `Yohaku` 方案直接运行，或在仓库根目录执行：

```bash
xcodebuild -project Yohaku.xcodeproj -scheme Yohaku -configuration Release -destination 'platform=macOS,arch=arm64' -derivedDataPath build build
```

构建完成后，应用位于 `build/Build/Products/Release/余白.app`。工程完全基于本地 Swift Package，无需启动任何外部服务。

<details>
<summary>离线地图数据来源与署名</summary>

- 世界概览与行政区补充边界采用 [Natural Earth](https://www.naturalearthdata.com/about/terms-of-use/)（含 [1:10m Admin 1](https://www.naturalearthdata.com/downloads/10m-cultural-vectors/10m-admin-1-states-provinces/)）公共领域数据。
- 全球城镇地名补充自 [GeoNames cities15000](https://download.geonames.org/export/dump/)，采用 [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/) 许可（余白对字段进行了筛选与坐标取舍）。
- 细分区划边界来自 [geoBoundaries](https://www.geoboundaries.org/)（gbOpen ADM2，2017 年边界，引用 Runfola 等人，2020，[doi:10.1371/journal.pone.0231866](https://doi.org/10.1371/journal.pone.0231866)），原始来源包括国家测绘地理信息局 / Revolutionary GIS（PDDL 1.0）、OpenStreetMap / Wambacher（CC BY-SA 2.0）、Natural Earth 10m admin_0_map_units 与 [modood/Administrative-divisions-of-China](https://github.com/modood/Administrative-divisions-of-China) 名称辅助表。
- 详细街道、水系、绿地与街区名来自 [OpenFreeMap](https://openfreemap.org/) 20261214_190122_pt 快照，采用 [© OpenMapTiles](https://openmaptiles.org/) 图层，数据 [© OpenStreetMap contributors](https://www.openstreetmap.org/copyright)，依据 [ODbL 1.0](https://opendatacommons.org/licenses/odbl/1-0/) 提供。
- 等高线来自 [Mapzen Terrain Tiles](https://registry.opendata.aws/terrain-tiles/)（详见 [Mapzen 数据提供者和署名](https://github.com/tilezen/joerd/blob/master/docs/attribution.md)）：
  - ArcticDEM terrain data DEM(s) were created from DigitalGlobe, Inc., imagery and funded under National Science Foundation awards 1043681, 1559691, and 1542736;
  - Australia terrain data © Commonwealth of Australia (Geoscience Australia) 2017;
  - Austria terrain data © offene Daten Österreichs – Digitales Geländemodell (DGM) Österreich;
  - Canada terrain data contains information licensed under the Open Government Licence – Canada;
  - Europe terrain data produced using Copernicus data and information funded by the European Union - EU-DEM layers;
  - Global ETOPO1 terrain data U.S. National Oceanic and Atmospheric Administration;
  - Mexico terrain data source: INEGI, Continental relief, 2016;
  - New Zealand terrain data Copyright 2011 Crown copyright (c) Land Information New Zealand and the New Zealand Government (All rights reserved);
  - Norway terrain data © Kartverket;
  - United Kingdom terrain data © Environment Agency copyright and/or database right 2015. All rights reserved;
  - United States 3DEP (formerly NED) and global GMTED2010 and SRTM terrain data courtesy of the U.S. Geological Survey.

</details>

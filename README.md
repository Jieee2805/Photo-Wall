# 余白 v0.1

一款面向 Apple 芯片 Mac 的本地照片排版应用，支持照片墙、极简拼图、复古胶卷、美术馆、画册和十二月历。可添加地图与贴纸、调色、拆分，并导出静态图片、实况照片和视频。

## 构建

需要 Apple 芯片 Mac、macOS 26 或更高版本，以及支持 macOS 26 SDK 和 Swift 6.2 的完整 Xcode。

打开 `Yohaku.xcodeproj`，选择 `Yohaku` 方案与 My Mac，运行即可。也可在仓库根目录执行以下命令。

```sh
xcodebuild -project Yohaku.xcodeproj -scheme Yohaku -configuration Release -destination 'platform=macOS,arch=arm64' -derivedDataPath build build
```

本地构建产物位于 `build/Build/Products/Release/余白.app`。工程使用本地 Swift 包和临时签名，保留应用沙盒。无需启动外部服务。

## 作品与照片

引用作品依赖原片位置。跨设备迁移前请保存便携副本。作品可能包含定位信息，请谨慎分享。离线地图仅供排版使用。

## 地图数据与署名

- 世界概览采用 [Natural Earth](https://www.naturalearthdata.com/about/terms-of-use/) 的公共领域数据。
- 行政区来自 [geoBoundaries](https://www.geoboundaries.org/) 的 gbOpen CHN ADM2、JPN ADM2，使用 2017 年边界，按原来源声明保留署名。引用 Runfola 等人，2020， [geoBoundaries: A global database of political administrative boundaries](https://doi.org/10.1371/journal.pone.0231866)。中国数据来源为国家测绘地理信息局、Revolutionary GIS，PDDL 1.0。日本数据来源为 OpenStreetMap / Wambacher，CC BY-SA 2.0。港澳单独取 Natural Earth 10m admin_0_map_units。中文名称辅助表来自 [modood 行政区划](https://github.com/modood/Administrative-divisions-of-China) 的 dist/pcas-code.json。
- 详细街道、水系、绿地和街区名来自 [OpenFreeMap](https://openfreemap.org/) 20261214_190122_pt 快照，采用 [© OpenMapTiles](https://openmaptiles.org/) 图层，数据 [© OpenStreetMap contributors](https://www.openstreetmap.org/copyright)，依据 [ODbL 1.0](https://opendatacommons.org/licenses/odbl/1-0/) 提供。
- 等高线使用 [Mapzen Terrain Tiles](https://registry.opendata.aws/terrain-tiles/)，于 2026-12-22 访问。数据包括 U.S. Geological Survey 的 GMTED2010、SRTM，NOAA 的 ETOPO1 等。完整来源参见 [Mapzen 数据提供者和署名](https://github.com/tilezen/joerd/blob/master/docs/attribution.md) 及下文。

## 地形数据署名

* ArcticDEM terrain data DEM(s) were created from DigitalGlobe, Inc., imagery and
  funded under National Science Foundation awards 1043681, 1559691, and 1542736;
* Australia terrain data © Commonwealth of Australia (Geoscience Australia) 2017;
* Austria terrain data © offene Daten Österreichs – Digitales Geländemodell (DGM)
  Österreich;
* Canada terrain data contains information licensed under the Open Government
  Licence – Canada;
* Europe terrain data produced using Copernicus data and information funded by the
  European Union - EU-DEM layers;
* Global ETOPO1 terrain data U.S. National Oceanic and Atmospheric Administration
* Mexico terrain data source: INEGI, Continental relief, 2016;
* New Zealand terrain data Copyright 2011 Crown copyright (c) Land Information New
  Zealand and the New Zealand Government (All rights reserved);
* Norway terrain data © Kartverket;
* United Kingdom terrain data © Environment Agency copyright and/or database right
  2015. All rights reserved;
* United States 3DEP (formerly NED) and global GMTED2010 and SRTM terrain data
  courtesy of the U.S. Geological Survey.

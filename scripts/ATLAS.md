# 余白的离线地图

渲染时只访问本机的 `/api/atlas/:key`，服务端严格按静态索引取数。构建时按公开区域准备数据，构建脚本无需访问图库。图库经纬度、地点别名、手动归组留在本机。地图仅用于作品排版。

## 来源与更新

- 世界概览采用 [Natural Earth](https://www.naturalearthdata.com/about/terms-of-use/) 的公共领域数据。下载 [10m GeoJSON](https://github.com/nvkelso/natural-earth-vector/tree/master/geojson) 中的 land、lakes、rivers_lake_centerlines、urban_areas、roads 和 populated_places，文件名去掉 ne_10m_ 前缀并换成 .json。运行 `node scripts/build-atlas.mjs <数据目录>`。
- 行政区来自 [geoBoundaries](https://www.geoboundaries.org/) 的 gbOpen CHN ADM2、JPN ADM2，使用 2017 年边界，按原来源声明保留署名。引用 Runfola 等人，2020， [geoBoundaries: A global database of political administrative boundaries](https://doi.org/10.1371/journal.pone.0231866)。中国数据来源为国家测绘地理信息局、Revolutionary GIS，PDDL 1.0。日本数据来源为 OpenStreetMap / Wambacher，CC BY-SA 2.0。港澳单独取 Natural Earth 10m admin_0_map_units。中文名称辅助表来自 [modood 行政区划](https://github.com/modood/Administrative-divisions-of-China) 的 dist/pcas-code.json。
- 将上述两个 ADM2 GeoJSON、map_units、区划表依次保存为 counties.json、japan.json、units.json、codes.json。在该目录安装 pinyin-pro 3.29.5，项目根目录执行 `node scripts/build-places.mjs <数据目录>`。结果为 shared/regions.json 的简化环和城市名称。边界不完整时，最多在 26 公里内找附近城市，港澳不参与半径兜底。沿海填海区、同名县、区划变动仍可能识别错误。手动指定照片优先于自定义范围，范围优先于自动判断，修改显示名字不会改变归组。
- 详细街道、水系、绿地和街区名来自 [OpenFreeMap](https://openfreemap.org/) 20261214_190122_pt 快照，采用 [© OpenMapTiles](https://openmaptiles.org/) 图层，数据 [© OpenStreetMap contributors](https://www.openstreetmap.org/copyright)，依据 [ODbL 1.0](https://opendatacommons.org/licenses/odbl/1-0/) 提供。简化后的数据集和索引为 server/cities.bin 和 shared/cityIndex.json。详细街区层目前有 345 个 z11 瓦片，中日部分城市有覆盖。放大时局部缺失会回落到概览。
- 需要重制街区层时，按 shared/cityIndex.json 的键 x-y 从相同版本的 OpenFreeMap Planet 本地副本取 z11 的 PBF，解压后保存为 `tiles/x-y.pbf`。在数据目录中安装 @mapbox/vector-tile 3.0.0 和 pbf 5.2.1，项目根目录执行 `node scripts/build-city-tiles.mjs <数据目录>`。网络下载需遵守提供方的使用限制。
- 等高线使用 [Mapzen Terrain Tiles](https://registry.opendata.aws/terrain-tiles/)，于 2026-12-22 访问。数据包括 U.S. Geological Survey 的 GMTED2010、SRTM，NOAA 的 ETOPO1 等。完整来源参见 [Mapzen 数据提供者和署名](https://github.com/tilezen/joerd/blob/master/docs/attribution.md) 及下文。运行 `node scripts/build-relief.mjs <已创建的缓存目录>`，脚本读取本地文件，缺少时从公开 S3 补齐。全球 z2，亚洲部分区域 z5，街区覆盖区增加 z7 和 z10，共 243 块。高程取非负整米，按视口重采样和平滑，再用 marching squares 提取分级等高线。低海拔地区可能只有少数线条，概览精度不适合导航或测量。

城市包和地形包均按索引中的字节偏移、长度读取 gzip JSON。更换时须成对更新 bin 与索引，并重启服务。运行时仅在选择地形图或局部街区图时请求相应数据。浏览器异步加载后重新绘制校样和画布，原生导出同步读取同一数据。两端使用同一份矢量指令，分片只改变裁切范围。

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

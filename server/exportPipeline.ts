import './cityDetail';
import {videoDimensions} from '../shared/exportSizes';
import { decorationArt, galleryArt, imprint, postcardFrame, mountArt } from '../shared/printArt';
import { stickerArt } from '../shared/stickerArt';
import { planGrades } from '../shared/colorGrading';
import fs from 'node:fs';
import fsp from 'node:fs/promises';
import path from 'node:path';
import { randomUUID } from 'node:crypto';
import sharp from 'sharp';
import { computeCanvasLogicalSize, computeExportDimensions } from '../shared/layoutEngine';
import { computeSlices } from '../shared/slicing';
import type {
  ExportedFileInfo,
  ExportJobRequest,
  ExportProgressEvent,
  StaticExportFormat,
} from '../shared/types';
import { CACHE_DIR, NATIVE_BIN, WORKSPACE_ROOT, runOneShot, getPhotoAssetById } from './photoLibrary';

export const EXPORTS_ROOT = path.join(WORKSPACE_ROOT, 'exports');

const jobs = new Map<string, ExportProgressEvent>();
const listeners = new Map<string, Set<(ev: ExportProgressEvent) => void>>();

function emit(ev: ExportProgressEvent) {
  jobs.set(ev.jobId, ev);
  const subs = listeners.get(ev.jobId);
  if (subs) {
    for (const fn of subs) fn(ev);
  }
}

export function getJob(jobId: string): ExportProgressEvent | undefined {
  return jobs.get(jobId);
}

export function subscribeJob(jobId: string, fn: (ev: ExportProgressEvent) => void): () => void {
  let set = listeners.get(jobId);
  if (!set) {
    set = new Set();
    listeners.set(jobId, set);
  }
  set.add(fn);
  const cur = jobs.get(jobId);
  if (cur) fn(cur);
  return () => {
    set?.delete(fn);
  };
}

export function startExportJob(req: ExportJobRequest): string {
  const jobId = randomUUID().slice(0, 8);
  const initial: ExportProgressEvent = {
    jobId,
    status: 'queued',
    stage: '准备导出任务',
    percent: 0,
    currentSlice: 0,
    totalSlices: 1,
    message: '正在初始化渲染引擎...',
    outputFiles: [],
  };
  emit(initial);

  // Run async in background
  runExportJob(jobId, req).catch((err) => {
    const cur = jobs.get(jobId) ?? initial;
    emit({
      ...cur,
      status: 'error',
      stage: '导出失败',
      message: err?.message || String(err),
      error: err?.message || String(err),
    });
  });

  return jobId;
}

function buildSceneManifest(
  req: ExportJobRequest,
  exportScale: number,
  tileRect: { x: number; y: number; width: number; height: number },
  outputPath: string,
  format: string,
  useHDR: boolean,
  gainMapOutputPath?: string,
  multiOutputs?: Array<{ format: string; outputPath: string }>
) {
  const { document: doc, photos, placed, decorations } = req;
  const dates = new Map(photos.map(p => [p.id,p.dateTaken]));
  const visibleIds = new Set(placed.filter(p => !p.hidden).map(p => p.photoId));
  const visiblePhotos = photos.filter(photo => visibleIds.has(photo.id));
  const {table,gains} = planGrades(doc.tone, visiblePhotos);
  const hdrCount = photos.filter((p) => p.isHDR).length;
  const liveCount = photos.filter((p) => p.isLive).length;
  const { logicalWidth, logicalHeight } = computeCanvasLogicalSize(doc.canvas.aspectWidth, doc.canvas.aspectHeight);
  return {
    styleId: doc.styleId,
    materialRenderMode: doc.materialRenderMode ?? 'classic2d',
    arrangement: doc.arrangement,
    seed: doc.seed,
    logicalWidth,
    logicalHeight,
    exportScale,
    tileRect,
    outputPath,
    multiOutputs: multiOutputs ?? null,
    gainMapOutputPath: gainMapOutputPath ?? null,
    sdrOutputPath: null,
    format,
    quality: req.jpegQuality || 0.92,
    useHDR,
    photoAspectMode: doc.canvas.photoAspectMode,
    canvasFrame: doc.canvasFrame,
    standard: doc.standard,
    photowall: {...doc.photowall,polaroidCaption:true,...(doc.styleId==='gallery'?{backgroundId:doc.gallery.backgroundId??null,backgroundMix:doc.gallery.backgroundMix}:{})},
    atmosphere: doc.atmosphere,
    film: doc.film,
    zine: doc.zine,
    polaroid: null,
    chromatic: null,
    postcard: doc.postcard,
    gallery: doc.gallery,
    calendar: doc.calendar,
    tone: { ...doc.tone, hdrEnabled: useHDR },
    stamp: doc.stamp,
    totalPhotosCount: photos.length,
    totalHDRCount: hdrCount,
    totalLiveCount: liveCount,
    assets: photos.map((p) => ({
      id: p.id,
      filePath: p.filePath,
      width: p.width,
      height: p.height,
      aspect: p.aspect,
      dateTaken: p.dateTaken ?? null,
      cameraModel: p.cameraModel ?? null,
      isHDR: p.isHDR,
      headroom: p.headroom,
      isLive: p.isLive,
      mp4Offset: p.mp4Offset ?? null,
      mp4Length: p.mp4Length ?? null,
      presentationTimestampUs: p.presentationTimestampUs ?? 0,
      videoDuration: p.videoDuration ?? 2.0,
    })),
    placed: placed.map((item) => ({
      photoId: item.photoId,
      photoTone: table.get(item.photoId),
      highlightGain:gains.get(item.photoId),
      imprint: doc.styleId==='film'||doc.styleId==='postcard'||postcardFrame(doc,item) ? imprint(doc,item,dates.get(item.photoId)) : undefined,
      art: doc.styleId === 'gallery' ? galleryArt(doc.gallery,item) : mountArt(doc,item,dates.get(item.photoId)),
      x: item.x,
      y: item.y,
      width: item.width,
      height: item.height,
      rotation: item.rotation,
      zIndex: item.zIndex,
      cropX: item.cropX,
      cropY: item.cropY,
      cropZoom: item.cropZoom,
      isHero: item.isHero,
      hidden: item.hidden,
      frameOverride: item.frameOverride ?? null,
      fastenerOverride: item.fastenerOverride ?? null,
      fastenerColorOverride: item.fastenerColorOverride ?? null,
      tapeVariant: item.tapeVariant ?? 0,
      captionOverride: item.captionOverride ?? null,
      decorSeed: ((item.decorSeed ?? 12345) >>> 0),
      chapterLabel: item.chapterLabel ?? null,
      placardText: item.placardText ?? null,
    })),
    decorations: [
      ...decorations.map((d) => ({
        kind: d.kind,
        art: decorationArt(doc,d,visiblePhotos),
        x: d.x,
        y: d.y,
        width: d.width,
        height: d.height,
        label: d.label ?? null,
        sublabel: d.sublabel ?? null,
        color: d.color ?? null,
        rotation:d.rotation,
        orientation: d.orientation ?? null,
        sprocketSide: d.sprocketSide ?? null,
        stripIndex: d.stripIndex ?? null,
        frameCount: d.frameCount ?? null,
        sag: d.sag ?? null,
        filmStyle: d.filmStyle ?? null,
        framePositions: d.framePositions ?? null,
        leadWidth: d.leadWidth ?? null,
        tailWidth: d.tailWidth ?? null,
        rollCapStart: d.rollCapStart ?? null,
        rollCapEnd: d.rollCapEnd ?? null,
      })),
      ...(doc.stickers ?? [])
        .slice()
        .sort((a, b) => a.zIndex - b.zIndex)
        .map((st) => ({
          kind: 'sticker',
          art: stickerArt(st),
          x: st.x - st.width / 2,
          y: st.y - st.height / 2,
          width: st.width,
          height: st.height,
          label: st.kind,
          sublabel: st.variant,
          color: st.paperColor || null,
          rotation: st.rotation,
          orientation: null,
          sprocketSide: null,
          stripIndex: null,
          frameCount: null,
          sag: null,
          filmStyle: null,
          framePositions: null,
          leadWidth: null,
          tailWidth: null,
          rollCapStart: null,
          rollCapEnd: null,
        })),
    ],
  };
}

async function runNativeRenderScene(manifest: unknown, tempDir: string, tag: string): Promise<void> {
  const mPath = path.join(tempDir, `manifest_${tag}.json`);
  await fsp.writeFile(mPath, JSON.stringify(manifest), 'utf-8');
  await runOneShot(NATIVE_BIN, ['render-scene', mPath]);
  try { await fsp.unlink(mPath); } catch {}
}

// Full-resolution ImageIO pass on demand. Small crops change gain-map
// compression and cannot reliably predict a full-resolution Ultra HDR file.
let probing = false;
export async function measureJpeg(req: ExportJobRequest) {
  if(probing) throw new Error('正在试编码另一张画布，请稍后再试');
  const dims=computeExportDimensions(req.document,req.placed);
  const {canvasWidthPx:width,canvasHeightPx:height}=dims;
  if(req.document.slice.enabled||!Number.isFinite(width+height)||Math.min(width,height)<1||Math.max(width,height)>12000)
    throw new Error('试编码支持长边不超过 12K 的未切片画布');
  const photos=req.photos.map(({id})=>{
    const photo=getPhotoAssetById(id);
    if(!photo)throw new Error('请先重新加载图库');
    return photo;
  });
  const dir=path.join(CACHE_DIR,'probe_'+randomUUID());
  probing=true;
  try {
    await fsp.mkdir(dir,{recursive:true});
    const hdr=path.join(dir,'hdr.jpg'),sdr=path.join(dir,'sdr.jpg');
    const scene=buildSceneManifest({...req,photos},dims.exportScale,{x:0,y:0,width,height},hdr,'uhdr-jpeg',true,undefined,
      [{format:'uhdr-jpeg',outputPath:hdr},{format:'sdr-jpeg',outputPath:sdr}]);
    await runNativeRenderScene(scene,dir,'measure');
    return {hdr:(await fsp.stat(hdr)).size/1e6,sdr:(await fsp.stat(sdr)).size/1e6};
  } finally {
    probing=false;
    await fsp.rm(dir,{recursive:true,force:true});
  }
}

async function fileSizeOf(p: string): Promise<number> {
  try {
    return (await fsp.stat(p)).size;
  } catch {
    return 0;
  }
}

async function renderGigapixelTiled(
  jobId: string,
  req: ExportJobRequest,
  exportScale: number,
  sliceRect: { x: number; y: number; width: number; height: number; label: string; index: number },
  targetFormat: StaticExportFormat,
  outputPath: string,
  tempDir: string,
  onSubProgress: (ratio: number, msg: string) => void
): Promise<void> {
  const TILE_SIZE = 4096;
  const cols = Math.ceil(sliceRect.width / TILE_SIZE);
  const rows = Math.ceil(sliceRect.height / TILE_SIZE);
  const totalTiles = rows * cols;
  const needGainMap = targetFormat === 'uhdr-jpeg' || targetFormat === 'hdr-heic';

  const sdrTiles: Array<{ input: string; left: number; top: number }> = [];
  const gmTiles: Array<{ path: string; left: number; top: number; width: number; height: number }> = [];
  let done = 0;

  const tileJobs: Array<{ r: number; c: number; tx: number; ty: number; tw: number; th: number; tileOut: string; gmOut?: string }> = [];
  for (let r = 0; r < rows; r++) {
    for (let c = 0; c < cols; c++) {
      const tx = c * TILE_SIZE;
      const ty = r * TILE_SIZE;
      const tw = Math.min(TILE_SIZE, sliceRect.width - tx);
      const th = Math.min(TILE_SIZE, sliceRect.height - ty);
      tileJobs.push({
        r, c, tx, ty, tw, th,
        tileOut: path.join(tempDir, `tile_${sliceRect.label}_${r}_${c}.png`),
        gmOut: needGainMap ? path.join(tempDir, `gm_${sliceRect.label}_${r}_${c}.png`) : undefined,
      });
    }
  }

  // Parallel tile worker pool (concurrency = 3 -> ~3x faster gigapixel export!)
  let cursor = 0;
  const concurrency = Math.min(3, tileJobs.length);
  const worker = async () => {
    while (cursor < tileJobs.length) {
      const tj = tileJobs[cursor++];
      const manifest = buildSceneManifest(
        req,
        exportScale,
        { x: sliceRect.x + tj.tx, y: sliceRect.y + tj.ty, width: tj.tw, height: tj.th },
        tj.tileOut,
        'raw-tile',
        needGainMap,
        tj.gmOut
      );
      await runNativeRenderScene(manifest, tempDir, `t_${sliceRect.label}_${tj.r}_${tj.c}`);
      sdrTiles.push({ input: tj.tileOut, left: tj.tx, top: tj.ty });
      if (tj.gmOut && fs.existsSync(tj.gmOut)) {
        gmTiles.push({ path: tj.gmOut, left: tj.tx, top: tj.ty, width: tj.tw, height: tj.th });
      }
      done++;
      onSubProgress((done / Math.max(1, totalTiles)) * 0.85, `并行分块渲染图块 (${done}/${totalTiles})...`);
    }
  };
  await Promise.all(Array.from({ length: concurrency }, () => worker()));

  onSubProgress(0.88, `正在无损拼合 ${sliceRect.width}×${sliceRect.height} 超大图像...`);

  const baseSharp = sharp({
    create: {
      width: sliceRect.width,
      height: sliceRect.height,
      channels: 4,
      background: { r: 246, g: 242, b: 234, alpha: 1 },
    },
    limitInputPixels: false,
  }).composite(sdrTiles);

  if (targetFormat === 'bigtiff') {
    await baseSharp
      .tiff({
        bigtiff: true,
        tile: true,
        tileWidth: 512,
        tileHeight: 512,
        compression: 'lzw',
        quality: 92,
      })
      .toFile(outputPath);
  } else if (targetFormat === 'sdr-png' || targetFormat === 'hdr-png16') {
    await baseSharp.png({ compressionLevel: 6 }).toFile(outputPath);
  } else if (targetFormat === 'deepzoom') {
    const dzPrefix = outputPath.replace(/\.dzi$/i, '');
    await baseSharp.tile({ layout: 'dz', size: 512, overlap: 1 }).toFile(dzPrefix);
    // Write a serene Japanese standalone HTML viewer right beside the .dzi!
    const htmlPath = path.join(path.dirname(outputPath), `${path.basename(dzPrefix)}_viewer.html`);
    await writeDeepZoomViewerHtml(htmlPath, path.basename(dzPrefix), sliceRect.width, sliceRect.height, req.document.name);
  } else if (targetFormat === 'uhdr-jpeg' || targetFormat === 'sdr-jpeg' || targetFormat === 'hdr-heic') {
    if (sliceRect.width > 65000 || sliceRect.height > 65000) {
      throw new Error(`单张尺寸 ${sliceRect.width}×${sliceRect.height} 超过 JPEG 65,500px 上限，请选择 BigTIFF、Deep Zoom 或启用九宫格切分导出。`);
    }
    const stitchedSDR = path.join(tempDir, `stitched_sdr_${sliceRect.label}.jpg`);
    await baseSharp
      .jpeg({ quality: Math.round((req.jpegQuality || 0.92) * 100), mozjpeg: false })
      .toFile(needGainMap ? stitchedSDR : outputPath);

    if (needGainMap && gmTiles.length > 0) {
      const reqPath = path.join(tempDir, `stitch_gm_${sliceRect.label}_${targetFormat}.json`);
      await fsp.writeFile(
        reqPath,
        JSON.stringify({
          sdrImagePath: stitchedSDR,
          hdrTiles: gmTiles,
          fullWidth: sliceRect.width,
          fullHeight: sliceRect.height,
          outputPath,
          quality: req.jpegQuality || 0.92,
          headroom: req.document.tone.hdrHeadroom || 3.0,
          format: targetFormat,
        })
      );
      await runOneShot(NATIVE_BIN, ['stitch-gainmap', reqPath]);
    } else if (needGainMap) {
      if (targetFormat === 'hdr-heic') {
        await baseSharp
          .heif({ quality: Math.round((req.jpegQuality || 0.92) * 100), compression: 'hevc' })
          .toFile(outputPath);
      } else {
        await fsp.copyFile(stitchedSDR, outputPath);
      }
    }
  }
  void jobId;
}

async function writeDeepZoomViewerHtml(
  htmlPath: string,
  dzBaseName: string,
  width: number,
  height: number,
  title: string
) {
  const html = `<!doctype html>
<html lang="zh-CN">
<head>
<meta charset="utf-8" />
<meta name="viewport" content="width=device-width,initial-scale=1" />
<title>${title} — 余白超大像素查看器</title>
<style>
  html,body{margin:0;height:100%;overflow:hidden;background:#F6F2EA;font-family:-apple-system,"Hiragino Sans",sans-serif;color:#2B2825}
  header{position:fixed;top:16px;left:16px;z-index:10;background:rgba(252,251,248,.88);backdrop-filter:blur(10px);padding:8px 14px;border-radius:10px;border:1px solid rgba(43,40,37,.1);font-size:13px;letter-spacing:.04em}
  #stage{width:100%;height:100%;cursor:grab;position:relative;overflow:hidden;background:#EDE8DE}
  #stage:active{cursor:grabbing}
  .tile{position:absolute;image-rendering:auto;pointer-events:none}
  .hint{position:fixed;bottom:16px;right:16px;background:rgba(252,251,248,.85);padding:6px 12px;border-radius:8px;font-size:12px;border:1px solid rgba(43,40,37,.08)}
</style>
</head>
<body>
<header><strong>${title}</strong> &nbsp;·&nbsp; ${width.toLocaleString()} × ${height.toLocaleString()} px (${((width * height) / 1e6).toFixed(1)} MP)</header>
<div id="stage"></div>
<div class="hint">滚轮缩放 · 拖拽平移 · 双击放大</div>
<script>
const W=${width}, H=${height}, TILE=512, BASE='${dzBaseName}_files';
const maxLevel=Math.ceil(Math.log2(Math.max(W,H)));
const stage=document.getElementById('stage');
let zoom=Math.min(innerWidth/W, innerHeight/H)*0.92;
let panX=(innerWidth-W*zoom)/2, panY=(innerHeight-H*zoom)/2;
let dragging=false, lx=0, ly=0;
function render(){
  const level=Math.max(8, Math.min(maxLevel, Math.ceil(maxLevel+Math.log2(Math.max(zoom,1e-4)))));
  const scale=Math.pow(2, level-maxLevel);
  const lw=Math.ceil(W*scale), lh=Math.ceil(H*scale);
  const cols=Math.ceil(lw/TILE), rows=Math.ceil(lh/TILE);
  const tileDisplay=TILE*(zoom/scale);
  const frag=document.createDocumentFragment();
  const c0=Math.max(0,Math.floor((-panX)/tileDisplay));
  const c1=Math.min(cols-1,Math.ceil((innerWidth-panX)/tileDisplay));
  const r0=Math.max(0,Math.floor((-panY)/tileDisplay));
  const r1=Math.min(rows-1,Math.ceil((innerHeight-panY)/tileDisplay));
  for(let r=r0;r<=r1;r++){
    for(let c=c0;c<=c1;c++){
      const img=new Image();
      img.className='tile';
      img.src=BASE+'/'+level+'/'+c+'_'+r+'.jpeg';
      img.style.left=(panX+c*tileDisplay)+'px';
      img.style.top=(panY+r*tileDisplay)+'px';
      img.style.width=(Math.min(TILE, lw-c*TILE)*(zoom/scale)+0.5)+'px';
      img.style.height=(Math.min(TILE, lh-r*TILE)*(zoom/scale)+0.5)+'px';
      frag.appendChild(img);
    }
  }
  stage.innerHTML=''; stage.appendChild(frag);
}
stage.onwheel=e=>{e.preventDefault();const f=Math.exp(-e.deltaY*0.0018);const nz=Math.max(0.01,Math.min(4,zoom*f));panX=e.clientX-(e.clientX-panX)*(nz/zoom);panY=e.clientY-(e.clientY-panY)*(nz/zoom);zoom=nz;render();};
stage.onpointerdown=e=>{dragging=true;lx=e.clientX;ly=e.clientY;stage.setPointerCapture(e.pointerId);};
stage.onpointermove=e=>{if(!dragging)return;panX+=e.clientX-lx;panY+=e.clientY-ly;lx=e.clientX;ly=e.clientY;render();};
stage.onpointerup=()=>{dragging=false;};
stage.ondblclick=e=>{const nz=Math.min(2,zoom*2.2);panX=e.clientX-(e.clientX-panX)*(nz/zoom);panY=e.clientY-(e.clientY-panY)*(nz/zoom);zoom=nz;render();};
window.onresize=render; render();
</script>
</body>
</html>`;
  await fsp.writeFile(htmlPath, html, 'utf-8');
}

async function runExportJob(jobId: string, req: ExportJobRequest): Promise<void> {
  const { document: doc, placed } = req;
  const dims = computeExportDimensions(doc, placed);
  const allSlices = computeSlices(dims.canvasWidthPx, dims.canvasHeightPx, doc.slice);
  const selectedSet = req.selectedSliceIndices && req.selectedSliceIndices.length > 0
    ? new Set(req.selectedSliceIndices)
    : null;
  const slices = selectedSet ? allSlices.filter((s) => selectedSet.has(s.index)) : allSlices;

  const stampName = new Date().toISOString().replace(/[:.]/g, '-').slice(0, 19);
  const safeBase = (doc.name || 'yohaku').replace(/[^\w\u4e00-\u9fa5-]+/g, '_').slice(0, 48);
  const outDir = path.join(EXPORTS_ROOT, req.outputSubdir || `${safeBase}_${stampName}`);
  const tempDir = path.join(CACHE_DIR, `export_${jobId}`);
  await fsp.mkdir(outDir, { recursive: true });
  await fsp.mkdir(tempDir, { recursive: true });

  const staticFormats = req.staticFormats ?? [];
  const liveFormats = req.liveFormats ?? [];
  const totalWorkUnits = Math.max(1, slices.length * (staticFormats.length + liveFormats.length));
  let completedUnits = 0;
  const outputFiles: ExportedFileInfo[] = [];

  const update = (sliceIdx: number, stage: string, message: string, subRatio = 0) => {
    const pct = Math.min(99, Math.round(((completedUnits + subRatio) / totalWorkUnits) * 100));
    emit({
      jobId,
      status: 'running',
      stage,
      percent: pct,
      currentSlice: sliceIdx,
      totalSlices: slices.length,
      message,
      outputDir: outDir,
      outputFiles: [...outputFiles],
    });
  };

  try {
    for (const slice of slices) {
      const suffix = doc.slice.enabled && allSlices.length > 1 ? `_${slice.label}` : '';
      const isExplicitHdrFormat = (fmt: StaticExportFormat) =>
        fmt === 'uhdr-jpeg' || fmt === 'hdr-heic' || fmt === 'hdr-png16';
      const useHDR = doc.tone.hdrEnabled;
      const isLarge = Math.max(slice.width, slice.height) > 12000;

      // Track a rendered HDR JPEG / HEIC per slice so Live packagers reuse it directly!
      let reusableUhdrJpeg: string | null = null;
      let reusableHdrHeic: string | null = null;
      const clips = new Map<boolean,string>();
      const reports = new Map<boolean,{animated:number;candidates:number;hdr:boolean}>();

      // 1. Static Formats (group single-pass formats into ONE Metal pass via multiOutputs -> 2x faster!)
      const singlePassBatch: Array<{ fmt: StaticExportFormat; fileName: string; outPath: string }> = [];
      const tiledQueue: Array<{ fmt: StaticExportFormat; fileName: string; outPath: string }> = [];

      for (const fmt of staticFormats) {
        const ext =
          fmt === 'hdr-heic' ? '.heic'
          : fmt === 'hdr-png16' || fmt === 'sdr-png' ? '.png'
          : fmt === 'bigtiff' ? '.tif'
          : fmt === 'deepzoom' ? '.dzi'
          : '.jpg';
        const tag = fmt === 'uhdr-jpeg' ? '_HDR' : fmt === 'hdr-png16' ? '_HDR16' : fmt === 'bigtiff' ? '_GIGA' : '';
        const fileName = `${safeBase}${suffix}${tag}${ext}`;
        const outPath = path.join(outDir, fileName);

        if (fmt === 'hdr-png16' && Math.max(slice.width, slice.height) > 16000) {
          throw new Error(
            `当前切片尺寸 ${slice.width.toLocaleString()}×${slice.height.toLocaleString()} px 超过 16-bit HDR PNG 单通道 Metal 纹理上限（16,000 px）。请开启九宫格切分，或改选 Ultra HDR JPEG / HDR HEIC / BigTIFF。`
          );
        }

        if (fmt === 'bigtiff' || fmt === 'deepzoom' || (isLarge && fmt !== 'hdr-png16')) {
          tiledQueue.push({ fmt, fileName, outPath });
        } else {
          singlePassBatch.push({ fmt, fileName, outPath });
        }
      }

      if (singlePassBatch.length > 0) {
        const names = singlePassBatch.map((b) => b.fmt.toUpperCase()).join(' + ');
        update(slice.index, `切片 ${slice.label}/${allSlices.length}`, `单通道并行渲染 ${names} (${slice.width}×${slice.height})...`);
        const first = singlePassBatch[0];
        const batchUseHDR = useHDR || singlePassBatch.some((b) => isExplicitHdrFormat(b.fmt));
        const manifest = buildSceneManifest(
          req,
          dims.exportScale,
          slice,
          first.outPath,
          first.fmt,
          batchUseHDR,
          undefined,
          singlePassBatch.map((b) => ({ format: b.fmt, outputPath: b.outPath }))
        );
        await runNativeRenderScene(manifest, tempDir, `multi_${slice.label}`);
        for (const b of singlePassBatch) {
          if (b.fmt === 'uhdr-jpeg') reusableUhdrJpeg = b.outPath;
          if (b.fmt === 'hdr-heic') reusableHdrHeic = b.outPath;
          outputFiles.push({
            path: b.outPath,
            fileName: b.fileName,
            format: b.fmt,
            sliceIndex: slice.index,
            width: slice.width,
            height: slice.height,
            fileSizeBytes: await fileSizeOf(b.outPath),
            isHDR: isExplicitHdrFormat(b.fmt),
            isLive: false,
          });
          completedUnits++;
        }
      }

      for (const item of tiledQueue) {
        update(slice.index, `切片 ${slice.label}/${allSlices.length}`, `正在渲染 ${item.fmt.toUpperCase()} (${slice.width}×${slice.height})...`);
        await renderGigapixelTiled(
          jobId,
          req,
          dims.exportScale,
          slice,
          item.fmt,
          item.outPath,
          tempDir,
          (sub, msg) => update(slice.index, `切片 ${slice.label}`, msg, sub)
        );
        if (item.fmt === 'uhdr-jpeg') reusableUhdrJpeg = item.outPath;
        if (item.fmt === 'hdr-heic') reusableHdrHeic = item.outPath;
        outputFiles.push({
          path: item.outPath,
          fileName: item.fileName,
          format: item.fmt,
          sliceIndex: slice.index,
          width: slice.width,
          height: slice.height,
          fileSizeBytes: await fileSizeOf(item.outPath),
          isHDR: isExplicitHdrFormat(item.fmt),
          isLive: false,
        });
        if (item.fmt === 'deepzoom') {
          const viewerPath = path.join(outDir, `${safeBase}${suffix}_viewer.html`);
          if (fs.existsSync(viewerPath)) {
            outputFiles.push({
              path: viewerPath,
              fileName: path.basename(viewerPath),
              format: 'deepzoom-viewer',
              sliceIndex: slice.index,
              width: slice.width,
              height: slice.height,
              fileSizeBytes: await fileSizeOf(viewerPath),
              isHDR: false,
              isLive: false,
              isViewer: true,
            });
          }
        }
        completedUnits++;
      }

      // 2. Live Formats
      if (liveFormats.length > 0) {
        const {vidW,vidH}=videoDimensions(slice,req.videoMaxEdgePx);

        const ensureLiveVideo = async (
          hdrVideo: boolean,
          ext: 'mp4' | 'mov',
          targetPath: string,
          transferOverride?: 'pq' | 'hlg'
        ) => {
          const sceneForLive = buildSceneManifest(req, dims.exportScale, slice, targetPath, 'sdr-png', hdrVideo);
          const liveManifest = {
            scene: sceneForLive,
            playbackEV: req.playbackEV ?? 0,
            reportPath: path.join(tempDir, 'live-counts.json'),
            videoWidth: vidW,
            videoHeight: vidH,
            fps: 30,
            durationSec: Math.max(1.5, Math.min(8.0, req.videoDurationSec || 3.0)),
            choreography: req.videoChoreography || 'wave',
            transfer: transferOverride || req.videoTransfer || 'pq',
            useHDR: hdrVideo,
            tempDir: path.join(tempDir, 'clips'),
            outputPath: targetPath,
          };
          const lmPath = path.join(tempDir, `live_${slice.label}_${hdrVideo ? 'hdr' : 'sdr'}.${ext}.json`);
          await fsp.writeFile(lmPath, JSON.stringify(liveManifest), 'utf-8');
          await runOneShot(NATIVE_BIN, ['render-live', lmPath]);
          reports.set(hdrVideo,{...JSON.parse(await fsp.readFile(liveManifest.reportPath,'utf8')),hdr:hdrVideo});
          if(ext==='mp4') clips.set(hdrVideo,targetPath);
        };

        const resolveLiveCoverRect = () => {
          const maxEdge = req.liveCoverMaxEdge && req.liveCoverMaxEdge > 0 ? req.liveCoverMaxEdge : null;
          const longEdge = Math.max(slice.width, slice.height);
          if (!maxEdge || longEdge <= maxEdge) {
            return {
              coverW: slice.width,
              coverH: slice.height,
              coverScale: dims.exportScale,
              coverSlice: { x: slice.x, y: slice.y, width: slice.width, height: slice.height, index: slice.index, label: slice.label },
              isFullRes: true,
            };
          }
          const ratio = maxEdge / longEdge;
          const coverScale = dims.exportScale * ratio;
          const coverW = Math.max(1, Math.round(slice.width * ratio));
          const coverH = Math.max(1, Math.round(slice.height * ratio));
          return {
            coverW,
            coverH,
            coverScale,
            coverSlice: {
              x: Math.round(slice.x * ratio),
              y: Math.round(slice.y * ratio),
              width: coverW,
              height: coverH,
              index: slice.index,
              label: `${slice.label}_cap`,
            },
            isFullRes: false,
          };
        };

        const renderLiveCover = async (
          fmt: 'uhdr-jpeg' | 'sdr-jpeg' | 'hdr-heic',
          targetPath: string,
          tag: string
        ) => {
          const { coverW, coverH, coverScale, coverSlice } = resolveLiveCoverRect();
          const useCoverHDR = fmt !== 'sdr-jpeg' && useHDR;
          if (Math.max(coverW, coverH) > 12000) {
            await renderGigapixelTiled(
              jobId,
              req,
              coverScale,
              { ...slice, ...coverSlice },
              fmt,
              targetPath,
              tempDir,
              (sub, msg) => update(slice.index, `实况封面 ${slice.label}`, msg, sub)
            );
          } else {
            const m = buildSceneManifest(req, coverScale, coverSlice, targetPath, fmt, useCoverHDR);
            await runNativeRenderScene(m, tempDir, tag);
          }
          return { coverW, coverH };
        };

        for (const lfmt of liveFormats) {
          update(slice.index, `实况合成 ${slice.label}/${allSlices.length}`, `正在合成 ${lfmt} (${vidW}×${vidH})...`);

          if (lfmt === 'video-hdr-mp4') {
            const fileName = `${safeBase}${suffix}_LIVE_HDR.mp4`;
            const outPath = path.join(outDir, fileName);
            await ensureLiveVideo(true, 'mp4', outPath);

            outputFiles.push({
              path: outPath, fileName, format: lfmt, sliceIndex: slice.index,
              width: vidW, height: vidH, fileSizeBytes: await fileSizeOf(outPath),
              isHDR: true, isLive: true, playback: reports.get(true),
            });
          } else if (lfmt === 'video-sdr-mp4') {
            const fileName = `${safeBase}${suffix}_LIVE.mp4`;
            const outPath = path.join(outDir, fileName);
            await ensureLiveVideo(false, 'mp4', outPath);

            outputFiles.push({
              path: outPath, fileName, format: lfmt, sliceIndex: slice.index,
              width: vidW, height: vidH, fileSizeBytes: await fileSizeOf(outPath),
              isHDR: false, isLive: true, playback: reports.get(false),
            });
          } else if (lfmt === 'motion-jpg') {
            const covInfo = resolveLiveCoverRect();
            let coverJpg = covInfo.isFullRes && useHDR ? reusableUhdrJpeg : null;
            if (!coverJpg || !fs.existsSync(coverJpg)) {
              coverJpg = path.join(tempDir, `cover_${slice.label}.jpg`);
              await renderLiveCover(useHDR ? 'uhdr-jpeg' : 'sdr-jpeg', coverJpg, `cover_${slice.label}`);
            }
            const motionHDR = useHDR && !req.motionSDR;
            let mp4Path = clips.get(motionHDR);
            if (!mp4Path || !fs.existsSync(mp4Path)) {
              mp4Path = path.join(tempDir, `motion_clip_${slice.label}.mp4`);
              await ensureLiveVideo(motionHDR, 'mp4', mp4Path);
            }
            const fileName = `${safeBase}${suffix}_MOTION${useHDR ? '_HDR' : ''}.jpg`;
            const outPath = path.join(outDir, fileName);
            const pkgPath = path.join(tempDir, `pkg_motion_${slice.label}.json`);
            await fsp.writeFile(
              pkgPath,
              JSON.stringify({ jpegPath: coverJpg, mp4Path, outputPath: outPath, presentationTimestampUs: 0 })
            );
            await runOneShot(NATIVE_BIN, ['package-motion', pkgPath]);
            outputFiles.push({
              path: outPath, fileName, format: lfmt, sliceIndex: slice.index,
              width: covInfo.coverW, height: covInfo.coverH, fileSizeBytes: await fileSizeOf(outPath),
              isHDR: useHDR, isLive: true, playback: reports.get(motionHDR),
            });
          } else if (lfmt === 'apple-live') {
            const stillFmt: 'heic' | 'jpeg' = req.appleLiveCoverFormat === 'jpeg' ? 'jpeg' : 'heic';
            const covInfo = resolveLiveCoverRect();
            let coverStill: string | null = null;
            if (covInfo.isFullRes && stillFmt === 'heic' && reusableHdrHeic && fs.existsSync(reusableHdrHeic)) {
              coverStill = reusableHdrHeic;
            } else if (covInfo.isFullRes && stillFmt === 'jpeg' && useHDR && reusableUhdrJpeg && fs.existsSync(reusableUhdrJpeg)) {
              coverStill = reusableUhdrJpeg;
            }
            if (!coverStill) {
              coverStill = path.join(tempDir, `apple_cover_${slice.label}.${stillFmt === 'jpeg' ? 'jpg' : 'heic'}`);
              const renderFmt = stillFmt === 'jpeg' ? (useHDR ? 'uhdr-jpeg' : 'sdr-jpeg') : 'hdr-heic';
              await renderLiveCover(renderFmt, coverStill, `apple_${stillFmt}_${slice.label}`);
            }
            const rawMov = path.join(tempDir, `apple_raw_${slice.label}.mov`);
            // Apple Photos native HDR Live Photo uses HLG 10-bit HEVC when HDR is enabled
            await ensureLiveVideo(useHDR, 'mov', rawMov, useHDR ? 'hlg' : undefined);

            const livpName = `${safeBase}${suffix}_LIVE${useHDR ? '_HDR' : ''}.livp`;
            const outLivp = path.join(outDir, livpName);
            const pkgPath = path.join(tempDir, `pkg_apple_${slice.label}.json`);
            await fsp.writeFile(
              pkgPath,
              JSON.stringify({
                stillPath: coverStill,
                stillFormat: stillFmt,
                movPath: rawMov,
                outputLivpPath: outLivp,
                quality: req.jpegQuality || 0.94,
              })
            );
            await runOneShot(NATIVE_BIN, ['package-apple-live', pkgPath]);
            outputFiles.push({
              path: outLivp,
              fileName: livpName,
              format: 'apple-live',
              sliceIndex: slice.index,
              width: covInfo.coverW,
              height: covInfo.coverH,
              fileSizeBytes: await fileSizeOf(outLivp),
              isHDR: useHDR,
              isLive: true,
              playback: reports.get(useHDR),
            });
          }

          completedUnits++;
        }
      }
    }

    emit({
      jobId,
      status: 'completed',
      stage: '导出完成',
      percent: 100,
      currentSlice: slices.length,
      totalSlices: slices.length,
      message: `已成功生成 ${outputFiles.length} 个文件`,
      outputDir: outDir,
      outputFiles,
    });
  } finally {
    // Cleanup temporary tiles/clips
    try {
      await fsp.rm(tempDir, { recursive: true, force: true });
    } catch {}
  }
}

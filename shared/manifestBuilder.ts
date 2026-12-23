import { decorationArt, galleryArt, imprint, mountArt, postcardFrame } from './printArt';
import { stickerArt } from './stickerArt';
import { planGrades } from './colorGrading';
import { computeCanvasLogicalSize } from './layoutEngine';
import type { ExportJobRequest, LiveChoreography } from './types';

export interface SceneTileRect {
  x: number;
  y: number;
  width: number;
  height: number;
}

export interface SceneOutputTarget {
  format: string;
  outputPath: string;
}

export interface BuildSceneManifestOptions {
  request: ExportJobRequest;
  exportScale: number;
  tileRect: SceneTileRect;
  outputPath: string;
  format: string;
  useHDR: boolean;
  gainMapOutputPath?: string;
  multiOutputs?: SceneOutputTarget[];
  /** Optional map of photoId -> cached thumbnail path for fast interactive Metal preview */
  assetPathOverrides?: Record<string, string>;
}

export interface BuildLiveManifestOptions {
  request: ExportJobRequest;
  exportScale: number;
  tileRect: SceneTileRect;
  videoWidth: number;
  videoHeight: number;
  fps?: number;
  durationSec?: number;
  choreography?: LiveChoreography;
  transfer?: 'pq' | 'hlg';
  useHDR: boolean;
  playbackEV?: number;
  reportPath: string;
  tempDir: string;
  outputPath: string;
  assetPathOverrides?: Record<string, string>;
}

export function buildSceneManifest(opts: BuildSceneManifestOptions) {
  const {
    request: req,
    exportScale,
    tileRect,
    outputPath,
    format,
    useHDR,
    gainMapOutputPath,
    multiOutputs,
    assetPathOverrides,
  } = opts;
  const { document: doc, photos, placed, decorations } = req;
  const dates = new Map(photos.map((p) => [p.id, p.dateTaken]));
  const visibleIds = new Set(placed.filter((p) => !p.hidden).map((p) => p.photoId));
  const visiblePhotos = photos.filter((photo) => visibleIds.has(photo.id));
  const { table, gains } = planGrades(doc.tone, visiblePhotos);
  const hdrCount = photos.filter((p) => p.isHDR).length;
  const liveCount = photos.filter((p) => p.isLive).length;
  const { logicalWidth, logicalHeight } = computeCanvasLogicalSize(
    doc.canvas.aspectWidth,
    doc.canvas.aspectHeight
  );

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
    photowall: {
      ...doc.photowall,
      polaroidCaption: true,
      ...(doc.styleId === 'gallery'
        ? { backgroundId: doc.gallery.backgroundId ?? null, backgroundMix: doc.gallery.backgroundMix }
        : {}),
    },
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
      filePath: assetPathOverrides?.[p.id] ?? p.filePath,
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
      highlightGain: gains.get(item.photoId),
      imprint:
        doc.styleId === 'film' || doc.styleId === 'postcard' || postcardFrame(doc, item)
          ? imprint(doc, item, dates.get(item.photoId))
          : undefined,
      art:
        doc.styleId === 'gallery'
          ? galleryArt(doc.gallery, item)
          : mountArt(doc, item, dates.get(item.photoId)),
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
      decorSeed: (item.decorSeed ?? 12345) >>> 0,
      chapterLabel: item.chapterLabel ?? null,
      placardText: item.placardText ?? null,
    })),
    decorations: [
      ...decorations.map((d) => ({
        kind: d.kind,
        art: decorationArt(doc, d, visiblePhotos),
        x: d.x,
        y: d.y,
        width: d.width,
        height: d.height,
        label: d.label ?? null,
        sublabel: d.sublabel ?? null,
        color: d.color ?? null,
        rotation: d.rotation,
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

export function buildLiveManifest(opts: BuildLiveManifestOptions) {
  const {
    request: req,
    exportScale,
    tileRect,
    videoWidth,
    videoHeight,
    fps = 30,
    durationSec,
    choreography,
    transfer,
    useHDR,
    playbackEV,
    reportPath,
    tempDir,
    outputPath,
    assetPathOverrides,
  } = opts;

  const scene = buildSceneManifest({
    request: req,
    exportScale,
    tileRect,
    outputPath,
    format: 'sdr-png',
    useHDR,
    assetPathOverrides,
  });

  return {
    scene,
    playbackEV: playbackEV ?? req.playbackEV ?? 0,
    reportPath,
    videoWidth,
    videoHeight,
    fps,
    durationSec: Math.max(1.5, Math.min(8.0, durationSec ?? req.videoDurationSec ?? 3.0)),
    choreography: choreography ?? req.videoChoreography ?? 'wave',
    transfer: transfer ?? req.videoTransfer ?? 'pq',
    useHDR,
    tempDir,
    outputPath,
  };
}

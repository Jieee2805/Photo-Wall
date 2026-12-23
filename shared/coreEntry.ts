import {
  ARRANGEMENT_PRESETS,
  ATMOSPHERE_PRESETS,
  CANVAS_FRAME_PRESETS,
  CANVAS_RATIO_PRESETS,
  CANVAS_TARGET_PRESETS,
  CURATED_MOODBOARDS,
  FASTENER_PRESETS,
  FILM_CARTRIDGE_PRESETS,
  FILM_STOCKS,
  FILM_STYLE_PRESETS,
  FRAME_PRESETS,
  GALLERY_FRAME_MATERIALS,
  JAPANESE_BG_PALETTES,
  STYLE_LIST,
  SURFACE_PRESETS,
  TONE_PRESETS,
  WASHI_TAPE_COLORS,
  createDefaultDocument,
  normalizeFilmCartridge,
} from './palettes';
import {
  computeCanvasLogicalSize,
  computeExportDimensions,
  generateLayout,
} from './layoutEngine';
import { computeSlices, makeEqualCuts } from './slicing';
import {
  buildLiveManifest,
  buildSceneManifest,
  type BuildLiveManifestOptions,
  type BuildSceneManifestOptions,
} from './manifestBuilder';
import { planGrades } from './colorGrading';
import { exportSizes, videoDimensions } from './exportSizes';
import { installTile, setTileProvider } from './cityDetail';
import { atlasArt, mapPick } from './atlas';
import { cityName, placeNames } from './places';
import { located } from './geo';
import { minPhotos } from './negativeSpace';
import { STICKER_TEMPLATES } from './stickerArt';
import type { AtlasConfig, CollageDocument, PhotoAsset, PlacedPhoto, SliceConfig, ToneConfig } from './types';

function retainCrops(doc: CollageDocument): CollageDocument['overrides'] {
  const kept: CollageDocument['overrides'] = {};
  for (const [id, { cropX, cropY, cropZoom }] of Object.entries(doc.overrides ?? {})) {
    if (cropX || cropY || (cropZoom ?? 1) > 1) kept[id] = { cropX, cropY, cropZoom };
  }
  return kept;
}

export function getCatalogMetadata() {
  return {
    styles: STYLE_LIST,
    arrangements: ARRANGEMENT_PRESETS,
    surfaces: SURFACE_PRESETS,
    frames: FRAME_PRESETS,
    fasteners: FASTENER_PRESETS,
    japaneseBgPalettes: JAPANESE_BG_PALETTES,
    washiTapeColors: WASHI_TAPE_COLORS,
    atmospheres: ATMOSPHERE_PRESETS,
    filmStyles: FILM_STYLE_PRESETS,
    filmCartridges: FILM_CARTRIDGE_PRESETS,
    filmStocks: FILM_STOCKS,
    canvasFrames: CANVAS_FRAME_PRESETS,
    tonePresets: TONE_PRESETS,
    canvasRatios: CANVAS_RATIO_PRESETS,
    canvasTargets: CANVAS_TARGET_PRESETS,
    galleryFrameMaterials: GALLERY_FRAME_MATERIALS,
    moodboards: CURATED_MOODBOARDS,
    stickers: STICKER_TEMPLATES,
  };
}

export function createDefaultDocumentJSON(folderPath = ''): string {
  return JSON.stringify(createDefaultDocument(folderPath));
}

export function getCatalogMetadataJSON(): string {
  return JSON.stringify(getCatalogMetadata());
}

export function computeCanvasLogicalSizeJSON(aspectW: number, aspectH: number): string {
  return JSON.stringify(computeCanvasLogicalSize(aspectW, aspectH));
}

export function generateLayoutJSON(photosJson: string, docJson: string): string {
  const photos = JSON.parse(photosJson) as PhotoAsset[];
  const doc = JSON.parse(docJson) as CollageDocument;
  return JSON.stringify(generateLayout(photos, doc));
}

export function computeExportDimensionsJSON(docJson: string, placedJson: string): string {
  const doc = JSON.parse(docJson) as CollageDocument;
  const placed = JSON.parse(placedJson) as PlacedPhoto[];
  return JSON.stringify(computeExportDimensions(doc, placed));
}

export function computeSlicesJSON(width: number, height: number, sliceJson: string): string {
  const slice = JSON.parse(sliceJson) as SliceConfig;
  return JSON.stringify(computeSlices(width, height, slice));
}

export function buildSceneManifestJSON(paramsJson: string): string {
  const opts = JSON.parse(paramsJson) as BuildSceneManifestOptions;
  return JSON.stringify(buildSceneManifest(opts));
}

export function buildLiveManifestJSON(paramsJson: string): string {
  const opts = JSON.parse(paramsJson) as BuildLiveManifestOptions;
  return JSON.stringify(buildLiveManifest(opts));
}

export function videoDimensionsJSON(width: number, height: number, maxEdge: number): string {
  return JSON.stringify(videoDimensions({ width, height }, maxEdge));
}

export function applyMoodboardPresetJSON(presetId: string, docJson: string): string {
  const preset = CURATED_MOODBOARDS.find((m) => m.id === presetId);
  if (!preset) return docJson;
  const prev = JSON.parse(docJson) as CollageDocument;
  const patch = preset.apply(prev);
  const nextCanvas = { ...prev.canvas, ...(patch.canvas ?? {}) };
  const { logicalWidth, logicalHeight } = computeCanvasLogicalSize(nextCanvas.aspectWidth, nextCanvas.aspectHeight);
  const next: CollageDocument = {
    ...prev,
    ...patch,
    canvas: { ...nextCanvas, logicalWidth, logicalHeight },
    canvasFrame: { ...prev.canvasFrame, ...(patch.canvasFrame ?? {}) },
    standard: { ...prev.standard, ...(patch.standard ?? {}) },
    photowall: { ...prev.photowall, ...(patch.photowall ?? {}) },
    atmosphere: { ...prev.atmosphere, ...(patch.atmosphere ?? {}) },
    film: { ...prev.film, ...(patch.film ?? {}) },
    zine: { ...prev.zine, ...(patch.zine ?? {}) },
    gallery: { ...prev.gallery, ...(patch.gallery ?? {}) },
    calendar: { ...prev.calendar, ...(patch.calendar ?? {}) },
    tone: { ...prev.tone, ...(patch.tone ?? {}) },
    slice: patch.slice
      ? { ...prev.slice, ...patch.slice }
      : { ...prev.slice, enabled: false, rows: 1, cols: 1, rowCuts: [], colCuts: [] },
    reservedOrder: undefined,
    overrides: retainCrops(prev),
  };
  return JSON.stringify(next);
}

export function retainCropsJSON(docJson: string): string {
  const doc = JSON.parse(docJson) as CollageDocument;
  return JSON.stringify(retainCrops(doc));
}

export function planGradesJSON(toneJson: string, photosJson: string): string {
  const tone = JSON.parse(toneJson) as ToneConfig;
  const photos = JSON.parse(photosJson) as PhotoAsset[];
  const res = planGrades(tone, photos);
  const gainsVals = Array.from(res.gains.values());
  return JSON.stringify({
    lifted: res.lifted,
    recovered: res.recovered,
    hdrCount: res.hdrCount,
    target: res.target,
    gainsDown: gainsVals.filter((v) => v < 1).length,
    gainsUp: gainsVals.filter((v) => v > 1).length,
    gradedIds: Array.from(res.table.keys()),
  });
}

export function atlasArtJSON(atlasJson: string, w: number, h: number, photosJson: string, wall: boolean): string {
  const atlas = JSON.parse(atlasJson) as AtlasConfig;
  const photos = JSON.parse(photosJson) as PhotoAsset[];
  return JSON.stringify(atlasArt(atlas, w, h, photos, wall));
}

export function atlasMapPickJSON(photosJson: string, atlasJson: string, w: number, h: number, x: number, y: number): string {
  const photos = JSON.parse(photosJson) as PhotoAsset[];
  const atlas = JSON.parse(atlasJson) as AtlasConfig;
  const picked = mapPick(photos, atlas, w, h, x, y);
  return JSON.stringify(picked ?? null);
}

export function atlasPlaceNamesJSON(photosJson: string, atlasJson: string): string {
  const photos = JSON.parse(photosJson) as PhotoAsset[];
  const atlas = JSON.parse(atlasJson) as AtlasConfig;
  const mapEntry = ([city, count]: [readonly [number, number, string, string], number]) => ({
    id: city[3],
    zh: city[2],
    en: city[3],
    displayName: cityName(city as [number, number, string, string], atlas),
    count,
  });
  const names = placeNames(photos, atlas).map(mapEntry);
  const recognized = placeNames(photos, { ...atlas, excludedCities: [] })
    .filter(([c]) => !(atlas.places ?? []).some((p) => p.id === c[3]))
    .map(mapEntry);
  return JSON.stringify({
    names,
    recognized,
    locatedCount: photos.filter(located).length,
  });
}

export function exportSizesJSON(slicesJson: string, settingsJson: string): string {
  const slices = JSON.parse(slicesJson) as Array<{ width: number; height: number }>;
  const settings = JSON.parse(settingsJson) as Parameters<typeof exportSizes>[1];
  return JSON.stringify(exportSizes(slices, settings));
}

export function minPhotosForDigits(digits: string): number {
  return minPhotos(digits);
}

export function installAtlasTileJSON(key: string, tileJson: string): void {
  installTile(key, JSON.parse(tileJson));
}

export function enableNativeAtlasTileBridge(): void {
  setTileProvider((key: string) => {
    const reader = (
      globalThis as { __yohakuReadAtlasTile?: (tileKey: string) => string | null | undefined }
    ).__yohakuReadAtlasTile;
    if (typeof reader !== 'function') return undefined;
    const raw = reader(key);
    return raw ? JSON.parse(raw) : undefined;
  });
}

export const YohakuCore = {
  createDefaultDocument,
  computeCanvasLogicalSize,
  generateLayout,
  computeExportDimensions,
  computeSlices,
  makeEqualCuts,
  buildSceneManifest,
  buildLiveManifest,
  planGrades,
  exportSizes,
  videoDimensions,
  installTile,
  setTileProvider,
  normalizeFilmCartridge,
  getCatalogMetadata,
  createDefaultDocumentJSON,
  getCatalogMetadataJSON,
  computeCanvasLogicalSizeJSON,
  generateLayoutJSON,
  computeExportDimensionsJSON,
  computeSlicesJSON,
  buildSceneManifestJSON,
  buildLiveManifestJSON,
  videoDimensionsJSON,
  applyMoodboardPresetJSON,
  retainCropsJSON,
  planGradesJSON,
  atlasArtJSON,
  atlasMapPickJSON,
  atlasPlaceNamesJSON,
  exportSizesJSON,
  minPhotosForDigits,
  installAtlasTileJSON,
  enableNativeAtlasTileBridge,
};

(globalThis as Record<string, unknown>).YohakuCore = YohakuCore;

export {
  createDefaultDocument,
  computeCanvasLogicalSize,
  generateLayout,
  computeExportDimensions,
  computeSlices,
  makeEqualCuts,
  buildSceneManifest,
  buildLiveManifest,
  planGrades,
  exportSizes,
  videoDimensions,
  installTile,
  setTileProvider,
  normalizeFilmCartridge,
};

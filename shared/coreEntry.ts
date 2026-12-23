import {
  ARRANGEMENT_PRESETS,
  ATMOSPHERE_PRESETS,
  CANVAS_FRAME_PRESETS,
  CANVAS_RATIO_PRESETS,
  CANVAS_TARGET_PRESETS,
  CURATED_MOODBOARDS,
  FASTENER_PRESETS,
  FILM_CARTRIDGE_PRESETS,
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
import { videoDimensions } from './exportSizes';
import { installTile, setTileProvider } from './cityDetail';
import { STICKER_TEMPLATES } from './stickerArt';
import type { CollageDocument, PhotoAsset, PlacedPhoto, SliceConfig } from './types';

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
  videoDimensions,
  installTile,
  setTileProvider,
  normalizeFilmCartridge,
};

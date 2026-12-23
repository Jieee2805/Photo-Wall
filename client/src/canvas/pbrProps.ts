import { normalizeFilmCartridge } from '@shared/palettes';
import type { CollageDocument } from '@shared/types';

// Shared exact anchor constants matching native/yohaku-engine/PBRStudioRenderer.swift verbatim!
export const CANISTER_ANCHOR = {
  aspect: 1280 / 1920,
  seamULeft: 0.145,
  seamURight: 0.855,
  stripTopV: 0.215,
  stripBotV: 0.785,
} as const;

export const PBR_FASTENER_TYPES = new Set([
  'brassPin',
  'corkPin',
  'woodPushPin',
  'mapPin',
  'fineNail',
  'woodenPeg',
  'clip',
]);

// Sprite scale multipliers matching ProceduralMaterials.swift verbatim!
export const FASTENER_PIN_SPRITE_SCALE = 3.45;
export const FASTENER_CLAMP_SPRITE_SCALE = 3.7;

type ErrorEntry = { status: 'error'; retryAt: number; attempts: number };
type CacheEntry = HTMLImageElement | 'loading' | ErrorEntry;

const MAX_RETRIES = 3;
const RETRY_DELAY_MS = 1500;

const imageCache = new Map<string, CacheEntry>();
const listeners = new Set<() => void>();
let version = 0;

function notifyReady() {
  version++;
  for (const fn of listeners) fn();
}

export function subscribePbrReady(fn: () => void): () => void {
  listeners.add(fn);
  return () => {
    listeners.delete(fn);
  };
}

export function getPbrVersion(): number {
  return version;
}

function requestImage(url: string): HTMLImageElement | null {
  const entry = imageCache.get(url);
  if (entry instanceof HTMLImageElement) return entry;
  if (entry === 'loading') return null;

  let attempts = 0;
  if (entry && entry.status === 'error') {
    if (entry.attempts >= MAX_RETRIES || Date.now() < entry.retryAt) return null;
    attempts = entry.attempts;
  }

  imageCache.set(url, 'loading');
  const img = new Image();
  img.crossOrigin = 'anonymous';
  img.onload = () => {
    imageCache.set(url, img);
    notifyReady();
  };
  img.onerror = () => {
    const nextAttempts = attempts + 1;
    imageCache.set(url, {
      status: 'error',
      attempts: nextAttempts,
      retryAt: Date.now() + RETRY_DELAY_MS * nextAttempts,
    });
    if (nextAttempts < MAX_RETRIES) {
      setTimeout(() => notifyReady(), RETRY_DELAY_MS * nextAttempts + 50);
    }
  };
  img.src = url;
  return null;
}

export function getCanisterSpriteUrl(stock: string, lipSide: 'left' | 'right', width: number): string {
  const norm = normalizeFilmCartridge(stock);
  const w = width <= 320 ? 320 : width <= 640 ? 640 : width <= 960 ? 960 : 1280;
  return `/api/pbr/canister?stock=${encodeURIComponent(norm)}&lipSide=${lipSide}&w=${w}`;
}

export function getCanisterPBRImage(
  stock: string,
  lipSide: 'left' | 'right',
  pixelWidth: number
): HTMLImageElement | null {
  const norm = normalizeFilmCartridge(stock);
  if (norm === 'none') return null;
  const targetW = pixelWidth <= 360 ? 640 : pixelWidth <= 820 ? 960 : 1280;
  const url = getCanisterSpriteUrl(norm, lipSide, targetW);
  const img = requestImage(url);
  if (img) return img;
  for (const fallbackW of [1280, 960, 640, 320]) {
    if (fallbackW === targetW) continue;
    const hit = imageCache.get(getCanisterSpriteUrl(norm, lipSide, fallbackW));
    if (hit instanceof HTMLImageElement) return hit;
  }
  return null;
}

export function getFastenerSpriteUrl(
  type: string,
  lightAngleDeg: number,
  colorHex: string,
  size: number,
  variant: number
): string {
  const qAngle = ((Math.round((lightAngleDeg || 132) / 15) * 15) % 360 + 360) % 360;
  const cleanHex = type === 'mapPin' ? colorHex.replace('#', '').toUpperCase() || 'E8C6C0' : 'DEF';
  const normVar = ((Math.abs(Math.round(variant)) % 4) + 4) % 4;
  return `/api/pbr/fastener?type=${encodeURIComponent(type)}&angle=${qAngle}&color=${encodeURIComponent(cleanHex)}&size=${size}&variant=${normVar}`;
}

export function getFastenerPBRImage(
  type: string,
  lightAngleDeg: number,
  colorHex: string,
  pixelSize: number,
  variant = 0
): HTMLImageElement | null {
  if (!PBR_FASTENER_TYPES.has(type)) return null;
  const size = pixelSize <= 220 ? 256 : pixelSize <= 360 ? 384 : 512;
  const url = getFastenerSpriteUrl(type, lightAngleDeg, colorHex, size, variant);
  const img = requestImage(url);
  if (img) return img;
  for (const fallback of [512, 384, 256]) {
    if (fallback === size) continue;
    const hit = imageCache.get(getFastenerSpriteUrl(type, lightAngleDeg, colorHex, fallback, variant));
    if (hit instanceof HTMLImageElement) return hit;
  }
  return null;
}

/** Pre-fetches active 3D PBR sprites immediately when the user turns on 3D Beta mode. */
export function prewarmPbrSprites(doc: CollageDocument): void {
  if (doc.materialRenderMode !== 'pbr3d') return;
  if (doc.styleId === 'film') {
    const stock = normalizeFilmCartridge(doc.film.cartridge);
    if (stock !== 'none') {
      const lipSide: 'left' | 'right' = (doc.film.canisterPlacement ?? (doc.film.singleRoll ? 'end' : 'start')) === 'start' ? 'right' : 'left';
      requestImage(getCanisterSpriteUrl(stock, lipSide, 960));
    }
  }
  if (doc.styleId === 'photowall') {
    const pool = doc.photowall.fastenerMix && doc.photowall.selectedFasteners.length > 0
      ? doc.photowall.selectedFasteners
      : [doc.photowall.fastener];
    const angle = doc.photowall.lightAngle || 132;
    const color = doc.photowall.fastenerColor || 'E8C6C0';
    for (const f of pool) {
      if (!PBR_FASTENER_TYPES.has(f)) continue;
      for (let v = 0; v < 4; v++) {
        requestImage(getFastenerSpriteUrl(f, angle, color, 256, v));
      }
    }
  }
}

import { normalizeFilmCartridge } from '@shared/palettes';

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

const imageCache = new Map<string, HTMLImageElement | 'loading' | 'error'>();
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
  if (entry === 'loading' || entry === 'error') return null;

  imageCache.set(url, 'loading');
  const img = new Image();
  img.crossOrigin = 'anonymous';
  img.onload = () => {
    imageCache.set(url, img);
    notifyReady();
  };
  img.onerror = () => {
    imageCache.set(url, 'error');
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
  // Also gracefully reuse a higher/lower cached resolution while targetW fetches!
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

export function getFastenerPBRImage(
  type: string,
  lightAngleDeg: number,
  colorHex: string,
  pixelSize: number
): HTMLImageElement | null {
  if (!PBR_FASTENER_TYPES.has(type)) return null;
  const qAngle = ((Math.round((lightAngleDeg || 132) / 15) * 15) % 360 + 360) % 360;
  const cleanHex = type === 'mapPin' ? colorHex.replace('#', '').toUpperCase() || 'E8C6C0' : 'DEF';
  const size = pixelSize <= 220 ? 256 : pixelSize <= 360 ? 384 : 512;
  const url = `/api/pbr/fastener?type=${encodeURIComponent(type)}&angle=${qAngle}&color=${encodeURIComponent(cleanHex)}&size=${size}`;
  const img = requestImage(url);
  if (img) return img;
  for (const fallback of [512, 384, 256]) {
    if (fallback === size) continue;
    const fu = `/api/pbr/fastener?type=${encodeURIComponent(type)}&angle=${qAngle}&color=${encodeURIComponent(cleanHex)}&size=${fallback}`;
    const hit = imageCache.get(fu);
    if (hit instanceof HTMLImageElement) return hit;
  }
  return null;
}

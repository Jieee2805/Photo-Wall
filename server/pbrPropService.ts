import fs from 'node:fs';
import fsp from 'node:fs/promises';
import path from 'node:path';
import { normalizeFilmCartridge } from '../shared/palettes';
import { CACHE_DIR, NATIVE_BIN, runOneShot } from './photoLibrary';

const PBR_CACHE_DIR = path.join(CACHE_DIR, 'pbr-props', 'v2');
const ALLOWED_FASTENERS = new Set([
  'brassPin',
  'corkPin',
  'woodPushPin',
  'mapPin',
  'fineNail',
  'woodenPeg',
  'clip',
]);
const ALLOWED_CANISTER_WIDTHS = [320, 640, 960, 1280];
const ALLOWED_FASTENER_SIZES = [256, 384, 512];

const inflight = new Map<string, Promise<string>>();

function pickAllowed(value: number, allowed: number[], fallback: number): number {
  if (!Number.isFinite(value)) return fallback;
  for (const cand of allowed) {
    if (value <= cand) return cand;
  }
  return allowed[allowed.length - 1];
}

function sanitizeHex(raw?: string): string {
  const clean = String(raw || 'E8C6C0').replace(/[^0-9a-fA-F]/g, '').toUpperCase();
  if (clean.length === 3) return clean.split('').map((c) => c + c).join('');
  return clean.length === 6 ? clean : 'E8C6C0';
}

async function ensureRendered(cacheKey: string, outPath: string, payload: Record<string, unknown>): Promise<string> {
  if (fs.existsSync(outPath)) return outPath;
  const existing = inflight.get(cacheKey);
  if (existing) return existing;

  const task = (async () => {
    await fsp.mkdir(PBR_CACHE_DIR, { recursive: true });
    if (fs.existsSync(outPath)) return outPath;
    const tmpPath = `${outPath}.${process.pid}.${Date.now()}.tmp.png`;
    try {
      const req = JSON.stringify({ ...payload, outputPath: tmpPath });
      await runOneShot(NATIVE_BIN, ['render-prop', req]);
      await fsp.rename(tmpPath, outPath);
      return outPath;
    } catch (err) {
      await fsp.rm(tmpPath, { force: true }).catch(() => {});
      throw err;
    } finally {
      inflight.delete(cacheKey);
    }
  })();

  inflight.set(cacheKey, task);
  return task;
}

export async function getCanisterPropPath(
  rawStock: string,
  rawLipSide: string,
  rawWidth: number
): Promise<string | null> {
  const stock = normalizeFilmCartridge(rawStock);
  if (stock === 'none') return null;
  const lipSide = rawLipSide === 'right' ? 'right' : 'left';
  const width = pickAllowed(rawWidth, ALLOWED_CANISTER_WIDTHS, 960);
  const height = Math.round(width * 1.5);
  const key = `can_${stock}_${lipSide}_${width}`;
  const outPath = path.join(PBR_CACHE_DIR, `${key}.png`);
  return ensureRendered(key, outPath, {
    kind: 'canister',
    stock,
    lipSide,
    width,
    height,
  });
}

export async function getFastenerPropPath(
  rawType: string,
  rawAngle: number,
  rawColorHex: string,
  rawSize: number,
  rawVariant = 0
): Promise<string | null> {
  if (!ALLOWED_FASTENERS.has(rawType)) return null;
  const angle = ((Math.round((Number.isFinite(rawAngle) ? rawAngle : 132) / 15) * 15) % 360 + 360) % 360;
  const color = rawType === 'mapPin' ? sanitizeHex(rawColorHex) : 'DEF';
  const size = pickAllowed(rawSize, ALLOWED_FASTENER_SIZES, 384);
  const variant = ((Math.abs(Math.round(Number.isFinite(rawVariant) ? rawVariant : 0)) % 4) + 4) % 4;
  const key = `fas_${rawType}_${angle}_${color}_${size}_v${variant}`;
  const outPath = path.join(PBR_CACHE_DIR, `${key}.png`);
  return ensureRendered(key, outPath, {
    kind: 'fastener',
    fastenerType: rawType,
    lightAngle: angle,
    colorHex: `#${color === 'DEF' ? 'E8C6C0' : color}`,
    variant,
    width: size,
    height: size,
  });
}

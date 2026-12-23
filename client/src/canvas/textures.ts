import { mulberry32, hashString } from '@shared/layoutEngine';
import type { SurfaceId } from '@shared/types';

const patternCache = new Map<string, HTMLCanvasElement>();

function parseHexRgb(hex: string): [number, number, number] {
  let s = hex.trim().replace('#', '');
  if (s.length === 3) s = s.split('').map((c) => c + c).join('');
  const n = parseInt(s, 16);
  if (Number.isNaN(n)) return [237, 230, 218];
  return [(n >> 16) & 255, (n >> 8) & 255, n & 255];
}

/**
 * Generates seamless 512x512 procedural surface grain tiles matching Swift `ProceduralMaterials.swift` 1:1.
 * Cached by surface + tint + strength bucket so 60fps pans never regenerate textures.
 */
export function getSurfaceTileCanvas(
  surface: SurfaceId,
  tintHex: string,
  strength: number
): HTMLCanvasElement {
  const sBucket = Math.round(strength * 100) / 100;
  const key = `${surface}|${tintHex}|${sBucket}`;
  const hit = patternCache.get(key);
  if (hit) return hit;

  const size = 512;
  const c = document.createElement('canvas');
  c.width = size;
  c.height = size;
  const ctx = c.getContext('2d')!;
  const [br, bg, bb] = parseHexRgb(tintHex);

  ctx.fillStyle = tintHex;
  ctx.fillRect(0, 0, size, size);

  if (strength > 0.01) {
    const rng = mulberry32(hashString(surface) ^ 0x594f4841);
    const str = Math.max(0, Math.min(1, strength));

    switch (surface) {
      case 'warmFelt':
      case 'sageFelt': {
        // Fine intertwined wool fibers
        ctx.lineCap = 'round';
        for (let i = 0; i < 2400; i++) {
          const x = rng() * size;
          const y = rng() * size;
          const len = 4 + rng() * 11;
          const ang = rng() * Math.PI * 2;
          const light = rng() > 0.48;
          ctx.strokeStyle = light
            ? `rgba(255,253,246,${(0.03 + rng() * 0.065) * str})`
            : `rgba(${Math.max(0, br - 62)},${Math.max(0, bg - 60)},${Math.max(0, bb - 58)},${(0.03 + rng() * 0.065) * str})`;
          ctx.lineWidth = 0.55 + rng() * 0.8;
          const mx = x + Math.cos(ang + 0.5) * len * 0.5;
          const my = y + Math.sin(ang + 0.5) * len * 0.5;
          const ex = x + Math.cos(ang) * len;
          const ey = y + Math.sin(ang) * len;
          const ox = x < 20 ? size : x > size-20 ? -size : 0;
          const oy = y < 20 ? size : y > size-20 ? -size : 0;
          for (const u of ox ? [0,ox] : [0]) for (const v of oy ? [0,oy] : [0]) {
            ctx.beginPath();
            ctx.moveTo(x+u, y+v);
            ctx.quadraticCurveTo(mx+u, my+v, ex+u, ey+v);
            ctx.stroke();
          }
        }
        for (let i = 0; i < 1800; i++) {
          const x = rng() * size;
          const y = rng() * size;
          const r = 0.5 + rng() * 0.9;
          ctx.fillStyle = rng() > 0.45
            ? `rgba(46,40,35,${(0.025 + rng() * 0.05) * str})`
            : `rgba(255,254,249,${(0.025 + rng() * 0.05) * str})`;
          ctx.beginPath();
          ctx.arc(x+r*0.5, y+r*0.5, r*0.5, 0, Math.PI * 2);
          ctx.fill();
        }
        break;
      }

      case 'cork': {
        for (let i = 0; i < 1400; i++) {
          const x = rng() * size;
          const y = rng() * size;
          const rw = 2.5 + rng() * 8.5;
          const rh = 2.0 + rng() * 6.5;
          const ang = rng() * Math.PI;
          const m = rng();
          if (m < 0.36) ctx.fillStyle = `rgba(117,79,43,${(0.07 + rng() * 0.15) * str})`;
          else if (m < 0.72) ctx.fillStyle = `rgba(242,216,176,${(0.07 + rng() * 0.13) * str})`;
          else ctx.fillStyle = `rgba(76,46,23,${(0.06 + rng() * 0.12) * str})`;
          ctx.save();
          ctx.translate(x, y);
          ctx.rotate(ang);
          ctx.beginPath();
          ctx.ellipse(0, 0, rw * 0.5, rh * 0.5, 0, 0, Math.PI * 2);
          ctx.fill();
          ctx.restore();
        }
        break;
      }

      case 'kraft': {
        for (let i = 0; i < 3200; i++) {
          const x = rng() * size;
          const y = rng() * size;
          const len = 2 + rng() * 10;
          const ang = (rng() - 0.5) * 0.7 + (rng() > 0.7 ? Math.PI * 0.5 : 0);
          ctx.strokeStyle = rng() > 0.38
            ? `rgba(92,64,38,${(0.025 + rng() * 0.075) * str})`
            : `rgba(250,240,219,${(0.02 + rng() * 0.06) * str})`;
          ctx.lineWidth = 0.4 + rng() * 0.6;
          ctx.beginPath();
          ctx.moveTo(x, y);
          ctx.lineTo(x + Math.cos(ang) * len, y + Math.sin(ang) * len);
          ctx.stroke();
        }
        for (let i = 0; i < 420; i++) {
          const x = rng() * size;
          const y = rng() * size;
          const r = 0.6 + rng() * 1.4;
          ctx.fillStyle = `rgba(71,48,30,${(0.05 + rng() * 0.11) * str})`;
          ctx.beginPath();
          ctx.arc(x+r*0.5, y+r*0.5, r*0.5, 0, Math.PI * 2);
          ctx.fill();
        }
        break;
      }

      case 'washi': {
        for (let i = 0; i < 1100; i++) {
          const x = rng() * size;
          const y = rng() * size;
          const len = 10 + rng() * 34;
          const ang = rng() * Math.PI * 2;
          const alpha = (0.03 + rng()*0.055)*str;
          ctx.strokeStyle = rng() > 0.35
            ? `rgba(255,252,244,${alpha * 1.4})`
            : `rgba(173,158,137,${alpha * 0.7})`;
          ctx.lineWidth = 0.45 + rng() * 0.7;
          ctx.beginPath();
          ctx.moveTo(x, y);
          ctx.quadraticCurveTo(
            x + Math.cos(ang + 0.6) * len * 0.48,
            y + Math.sin(ang + 0.6) * len * 0.48,
            x + Math.cos(ang) * len,
            y + Math.sin(ang) * len
          );
          ctx.stroke();
        }
        for (let i = 0; i < 1200; i++) {
          const x = rng()*size, y = rng()*size, r = 0.6 + rng();
          ctx.fillStyle = `rgba(115,104,92,${(0.015 + rng() * 0.03) * str})`;
          ctx.beginPath(); ctx.arc(x+r/2,y+r/2,r/2,0,2*Math.PI); ctx.fill();
        }
        break;
      }

      case 'linen': {
        const step = 4;
        for (let y = 0; y < size; y += step) {
          const a = (0.035 + rng() * 0.045) * str;
          ctx.fillStyle = rng() > 0.5
            ? `rgba(56,48,38,${a})`
            : `rgba(255,252,247,${a * 1.15})`;
          ctx.fillRect(0, y, size, 1.5);
        }
        for (let x = 0; x < size; x += step) {
          const a = (0.035 + rng() * 0.045) * str;
          ctx.fillStyle = rng() > 0.5
            ? `rgba(56,48,38,${a})`
            : `rgba(255,252,247,${a * 1.15})`;
          ctx.fillRect(x, 0, 1.5, size);
        }
        break;
      }

      default: {
        // plaster
        for (let i = 0; i < 2800; i++) {
          const x = rng()*size, y = rng()*size, r = 0.6 + rng()*1.6;
          const a = (0.015 + rng()*0.035)*str;
          ctx.fillStyle = rng() > 0.45 ? `rgba(64,59,54,${a})` : `rgba(255,255,250,${a})`;
          ctx.beginPath(); ctx.arc(x+r/2,y+r/2,r/2,0,2*Math.PI); ctx.fill();
        }
      }
    }
  }

  if (patternCache.size > 24) {
    const first = patternCache.keys().next().value;
    if (first) patternCache.delete(first);
  }
  patternCache.set(key, c);
  return c;
}

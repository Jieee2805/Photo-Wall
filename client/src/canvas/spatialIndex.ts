import type { PlacedPhoto } from '@shared/types';

export function hitTestPhoto(
  placed: PlacedPhoto[],
  worldX: number,
  worldY: number
): PlacedPhoto | null {
  // Walk top-most zIndex first
  for (let i = placed.length - 1; i >= 0; i--) {
    const p = placed[i];
    if (p.hidden) continue;
    const dx = worldX - p.x;
    const dy = worldY - p.y;
    const rad = (-p.rotation * Math.PI) / 180;
    const cos = Math.cos(rad);
    const sin = Math.sin(rad);
    const lx = dx * cos - dy * sin;
    const ly = dx * sin + dy * cos;
    if (Math.abs(lx) <= p.width * 0.5 && Math.abs(ly) <= p.height * 0.5) {
      return p;
    }
  }
  return null;
}

export function getVisiblePhotos(
  placed: PlacedPhoto[],
  viewMinX: number,
  viewMinY: number,
  viewMaxX: number,
  viewMaxY: number,
  margin = 180
): PlacedPhoto[] {
  const out: PlacedPhoto[] = [];
  for (let i = 0; i < placed.length; i++) {
    const p = placed[i];
    if (p.hidden) continue;
    const r = Math.hypot(p.width, p.height) * 0.55 + margin;
    if (
      p.x + r >= viewMinX &&
      p.x - r <= viewMaxX &&
      p.y + r >= viewMinY &&
      p.y - r <= viewMaxY
    ) {
      out.push(p);
    }
  }
  return out;
}

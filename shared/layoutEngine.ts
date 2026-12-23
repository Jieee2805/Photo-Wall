import {stillSizes,exportSizes} from './exportSizes';
import {sites,cityName} from './places';
import {reservePaper,avoids,bounds,gallerySlots} from './negativeSpace';
import type {
  ArrangementMode,
  CanvasFrameConfig,
  CollageDocument,
  ComputedExportDimensions,
  DecorativeLine,
  FastenerId,
  FilmFramePos,
  FrameId,
  PhotoAspectMode,
  PhotoAsset,
  PlacedPhoto,
} from './types';

export interface LayoutResult {
  placed: PlacedPhoto[];
  decorations: DecorativeLine[];
  canvasWidth: number;
  canvasHeight: number;
}

export function mulberry32(seed: number): () => number {
  let a = seed >>> 0;
  return () => {
    a |= 0;
    a = (a + 0x6d2b79f5) | 0;
    let t = Math.imul(a ^ (a >>> 15), 1 | a);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

export function hashString(str: string): number {
  let h = 2166136261 >>> 0;
  for (let i = 0; i < str.length; i++) {
    h ^= str.charCodeAt(i);
    h = Math.imul(h, 16777619);
  }
  return h >>> 0;
}

export function getEffectiveAspect(photo: PhotoAsset, mode: PhotoAspectMode): number {
  const native = Math.max(0.35, Math.min(3.2, photo.aspect || (photo.width / Math.max(1, photo.height)) || 1));
  switch (mode) {
    case 'native': return native;
    case 'smart34': return native < 0.99 ? 3 / 4 : native > 1.01 ? 4 / 3 : 1;
    case 'smart32': return native < 0.99 ? 2 / 3 : native > 1.01 ? 3 / 2 : 1;
    case 'square': return 1;
  }
}

export function getFramePaddingRatios(
  frame: FrameId,
  borderScale = 1.0
): { top: number; right: number; bottom: number; left: number } {
  const s = Math.max(0.3, Math.min(2.2, borderScale));
  switch (frame) {
    case 'borderless': return { top: 0, right: 0, bottom: 0, left: 0 };
    case 'galleryMat': return { top: 0.065 * s, right: 0.065 * s, bottom: 0.075 * s, left: 0.065 * s };
    case 'polaroid': return { top: 0.055 * s, right: 0.055 * s, bottom: 0.215 * s, left: 0.055 * s };
    case 'postcard': {
      const a=.062*Math.max(.72,s);
      return {top:a,right:a,bottom:a,left:a};
    }
    case 'wood': return { top: 0.055 * s, right: 0.055 * s, bottom: 0.055 * s, left: 0.055 * s };
    case 'deckle': return { top: 0.048 * s, right: 0.048 * s, bottom: 0.048 * s, left: 0.048 * s };
    case 'stamp': return { top: 0.072 * s, right: 0.072 * s, bottom: 0.072 * s, left: 0.072 * s };
    case 'metal': return { top: 0.03 * s, right: 0.03 * s, bottom: 0.03 * s, left: 0.03 * s };
  }
}

export function computeFrameSize(
  innerW: number,
  innerH: number,
  frame: FrameId,
  borderScale = 1.0
): { width: number; height: number } {
  const pad = getFramePaddingRatios(frame, borderScale);
  const shortSide = Math.min(innerW, innerH);
  return {
    width: innerW + shortSide * (pad.left + pad.right),
    height: innerH + shortSide * (pad.top + pad.bottom),
  };
}

export function computeCanvasLogicalSize(aspectW: number, aspectH: number): {
  logicalWidth: number;
  logicalHeight: number;
} {
  const w = Math.max(0.2, aspectW || 4);
  const h = Math.max(0.2, aspectH || 3);
  const logicalWidth = 4000;
  const logicalHeight = Math.round(logicalWidth * (h / w));
  return { logicalWidth, logicalHeight };
}

/** Reserved outer margin inside canvas coordinates when a Master Canvas Frame is active */
export function getCanvasFrameInset(W: number, H: number, frame?: CanvasFrameConfig): number {
  if (!frame || frame.style === 'none') return 0;
  return Math.round(Math.min(W, H) * Math.max(0.015, Math.min(0.11, frame.widthRatio || 0.045)));
}

function getPhotoMonth(p: PhotoAsset): number {
  if (!p.dateTaken) return 1;
  const m = p.dateTaken.match(/^\d{4}[:\-/](\d{2})/);
  return m ? parseInt(m[1], 10) : 1;
}

/** Winter-first continuous year index: Dec=0, Jan=1, Feb=2, Mar=3 ... Nov=11 */
function getWinterFirstMonth(p: PhotoAsset): number {
  const m = getPhotoMonth(p);
  return m === 12 ? 0 : m;
}

/** 0=Winter(Dec-Feb), 1=Spring(Mar-May), 2=Summer(Jun-Aug), 3=Autumn(Sep-Nov) */
function getWinterFirstSeason(p: PhotoAsset): 0 | 1 | 2 | 3 {
  const m = getPhotoMonth(p);
  if (m === 12 || m <= 2) return 0; // Winter
  if (m <= 5) return 1;             // Spring
  if (m <= 8) return 2;             // Summer
  return 3;                         // Autumn
}

/** Hue shifted to start at winter blue (215°), sweeping toward sakura/pink -> green -> gold */
function winterFirstHue(h: number): number {
  return (h - 215 + 360) % 360;
}

/** Orders photos according to the GLOBAL ArrangementMode (used across ALL templates!) */
export function orderPhotosByArrangement(
  photos: PhotoAsset[],
  doc: CollageDocument,
  rng: () => number,
  respectManualOrder = false
): PhotoAsset[] {
  const hiddenSet = new Set(doc.hiddenIds);
  const visible = photos.filter((p) => !hiddenSet.has(p.id) && !doc.overrides[p.id]?.hidden);
  if (visible.length === 0) return [];

  if (respectManualOrder && doc.photoOrder.length > 0) {
    const byId = new Map(visible.map((p) => [p.id, p]));
    const base: PhotoAsset[] = [];
    const used = new Set<string>();
    for (const id of doc.photoOrder) {
      const p = byId.get(id);
      if (p) { base.push(p); used.add(id); }
    }
    for (const p of visible) if (!used.has(p.id)) base.push(p);
    return base;
  }

  const mode = doc.arrangement || 'seasonColorHybrid';
  const base = [...visible];

  if (mode === 'seasonsClockwise') {
    base.sort((a, b) => {
      const sa = getWinterFirstSeason(a);
      const sb = getWinterFirstSeason(b);
      if (sa !== sb) return sa - sb;
      const ma = getWinterFirstMonth(a);
      const mb = getWinterFirstMonth(b);
      if (ma !== mb) return ma - mb;
      return (a.timestampMs ?? 0) - (b.timestampMs ?? 0);
    });
  } else if (mode === 'seasonColorHybrid') {
    // Winter(TL)->Spring(TR)->Summer(BR)->Autumn(BL), inside each season sorted smoothly by hue/lightness
    // so colors flow seamlessly across quadrant boundaries!
    const targetHuePerSeason = [
      (p: PhotoAsset) => ((p.oklch.h - 190 + 360) % 360) * 0.65 - p.oklch.l * 140, // Winter: icy white/blue -> dusk
      (p: PhotoAsset) => ((p.oklch.h - 320 + 360) % 360) * 0.75 + p.oklch.l * 40,  // Spring: blush/pink -> fresh green
      (p: PhotoAsset) => ((p.oklch.h - 95 + 360) % 360) * 0.8 + (1 - p.oklch.l) * 35, // Summer: green/aqua -> warm sunset
      (p: PhotoAsset) => ((p.oklch.h - 35 + 360) % 360) * 0.7 + (1 - p.oklch.l) * 45, // Autumn: amber/gold -> deep frost
    ];
    base.sort((a, b) => {
      const sa = getWinterFirstSeason(a);
      const sb = getWinterFirstSeason(b);
      if (sa !== sb) return sa - sb;
      return targetHuePerSeason[sa](a) - targetHuePerSeason[sb](b);
    });
  } else if (['colorClockwise','colorGradientH','colorGradientV','colorUp','colorDown','colorOrbit'].includes(mode)) {
    base.sort((a, b) => {
      const aN = a.oklch.c < 0.032;
      const bN = b.oklch.c < 0.032;
      if (aN !== bN) return aN ? -1 : 1; // Cool neutrals/snow at start (Winter TL!)
      if (aN && bN) return b.oklch.l - a.oklch.l;
      return winterFirstHue(a.oklch.h) - winterFirstHue(b.oklch.h) || b.oklch.l - a.oklch.l;
    });
  } else if (mode === 'colorGradientDiag' || mode === 'colorRadial') {
    base.sort((a, b) => b.oklch.l - a.oklch.l || winterFirstHue(a.oklch.h) - winterFirstHue(b.oklch.h));
  } else if (mode === 'chronological') {
    base.sort((a, b) => (a.timestampMs ?? 0) - (b.timestampMs ?? 0) || a.fileName.localeCompare(b.fileName));
  } else if (mode === 'scatter') {
    for (let i = base.length - 1; i > 0; i--) {
      const j = Math.floor(rng() * (i + 1));
      [base[i], base[j]] = [base[j], base[i]];
    }
  }
  if(doc.reverseColor&&mode.startsWith('color'))base.reverse();
  return base;
}

/**
 * Spatial slot assignment filling 100% of the canvas smoothly!
 * For clockwise modes: atan2 centered at (0.5, 0.5) maps:
 *   Top-Left  (alpha 0.00..0.25) -> Winter (Dec-Feb / cool blues & snow)
 *   Top-Right (alpha 0.25..0.50) -> Spring (Mar-May / sakura & fresh green)
 *   Bot-Right (alpha 0.50..0.75) -> Summer (Jun-Aug / emerald & azure)
 *   Bot-Left  (alpha 0.75..1.00) -> Autumn (Sep-Nov / amber & crimson)
 * Adds organic deterministic feather ±0.028 so edges dissolve gracefully!
 */
function assignPhotosToSlots<T extends { x: number; y: number }>(
  orderedPhotos: PhotoAsset[],
  slots: T[],
  workX: number,
  workY: number,
  workW: number,
  workH: number,
  arrangement: ArrangementMode,
  seed: number
): Array<{ photo: PhotoAsset; slot: T }> {
  const n = Math.min(orderedPhotos.length, slots.length);
  if (n === 0) return [];

  if (arrangement === 'scatter' || arrangement === 'chronological') {
    return orderedPhotos.slice(0, n).map((photo, i) => ({ photo, slot: slots[i] }));
  }

  const scoredSlots = slots.slice(0, n).map((slot, idx) => {
    const u = Math.max(0, Math.min(1, (slot.x - workX) / Math.max(1, workW)));
    const v = Math.max(0, Math.min(1, (slot.y - workY) / Math.max(1, workH)));
    const rng = mulberry32((seed ^ Math.imul(idx + 1, 0x9e3779b1)) >>> 0);
    const feather = (rng() - 0.5) * 0.056; // ±0.028 organic boundary blending!

    let key = 0;
    if (arrangement === 'seasonsClockwise' || arrangement === 'seasonColorHybrid' || arrangement === 'colorClockwise') {
      // Clockwise starting at Top-Left (-PI = left edge, -3PI/4 = TL corner, -PI/2 = top center)
      // Shift so angle 0 = (-1, 0) / top-left boundary -> TL[0..0.25], TR[0.25..0.5], BR[0.5..0.75], BL[0.75..1.0]
      let theta = Math.atan2(v - 0.5, u - 0.5); // -PI..PI (-PI left, -PI/2 top, 0 right, PI/2 bottom)
      let alpha = (theta + Math.PI) / (2 * Math.PI); // 0 = left -> 0.25 = top -> 0.5 = right -> 0.75 = bottom -> 1.0 = left
      // Slightly soften radius near center so center blends all 4 harmoniously
      const r = Math.hypot(u - 0.5, v - 0.5);
      const centerFeather = r < 0.14 ? feather * 1.9 : feather;
      key = (alpha + centerFeather + 1) % 1;
    } else if (arrangement === 'colorGradientH') {
      key = u + feather * 0.7 + (v - 0.5) * 0.06;
    } else if (arrangement === 'colorGradientV') {
      key = v + feather*.5 + u*.035;
    } else if (arrangement === 'colorDown' || arrangement === 'colorUp') {
      key = (u + (arrangement==='colorUp' ? 1-v : v))*.5 + feather*.4;
    } else if (arrangement === 'colorOrbit') {
      key = Math.hypot(u-.5,v-.5) + feather*.38;
    } else if (arrangement === 'colorGradientDiag') {
      key = (u + v) * 0.5 + feather * 0.6;
    } else if (arrangement === 'colorRadial') {
      key = Math.hypot(u - 0.5, v - 0.5) + feather * 0.4;
    }
    return { slot, key };
  });

  scoredSlots.sort((a, b) => a.key - b.key);
  return orderedPhotos.slice(0, n).map((photo, i) => ({ photo, slot: scoredSlots[i].slot }));
}

function applyOverrides(
  placed: PlacedPhoto[],
  doc: CollageDocument,
  allowFreeTransform: boolean
): PlacedPhoto[] {
  const heroSet = new Set(doc.heroIds);
  return placed.map((item) => {
    const ov = doc.overrides[item.photoId];
    const isHero = ov?.isHero ?? heroSet.has(item.photoId) ?? item.isHero;
    if (!ov) return { ...item, isHero };
    return {
      ...item,
      x: allowFreeTransform && ov.x !== undefined ? ov.x : item.x,
      y: allowFreeTransform && ov.y !== undefined ? ov.y : item.y,
      width: allowFreeTransform && ov.width !== undefined ? ov.width : item.width,
      height: allowFreeTransform && ov.height !== undefined ? ov.height : item.height,
      rotation: allowFreeTransform && ov.rotation !== undefined ? ov.rotation : item.rotation,
      zIndex: ov.zIndex !== undefined ? ov.zIndex : item.zIndex,
      cropX: ov.cropX !== undefined ? ov.cropX : item.cropX,
      cropY: ov.cropY !== undefined ? ov.cropY : item.cropY,
      cropZoom: ov.cropZoom !== undefined ? ov.cropZoom : item.cropZoom,
      isHero,
      frameOverride: ov.frameOverride ?? item.frameOverride,
      fastenerOverride: ov.fastenerOverride ?? item.fastenerOverride,
      fastenerColorOverride: ov.fastenerColorOverride ?? item.fastenerColorOverride,
      captionOverride: ov.captionOverride ?? item.captionOverride,
      locked: ov.locked ?? item.locked,
    };
  });
}

function formatMonthChapter(p: PhotoAsset): string {
  if (!p.dateTaken) return 'MOMENTS';
  const m = p.dateTaken.match(/^(\d{4})[:\-/](\d{2})/);
  if (!m) return 'MOMENTS';
  const year = m[1];
  const monthNum = parseInt(m[2], 10);
  const seasonNames = [
    '', 'JAN · 冬', 'FEB · 早春', 'MAR · 桜', 'APR · 春', 'MAY · 新緑', 'JUN · 梅雨',
    'JUL · 夏', 'AUG · 盛夏', 'SEP · 初秋', 'OCT · 秋', 'NOV · 紅葉', 'DEC · 歳末',
  ];
  return `${year}.${m[2]} ${seasonNames[monthNum] ?? ''}`.trim();
}

/** Balanced justified row packer filling (startX, startY, boxW, boxH) cleanly, with optional spatial slot assignment */
function packJustifiedRows(
  photos: PhotoAsset[],
  aspects: number[],
  startX: number,
  startY: number,
  boxW: number,
  boxH: number,
  gap: number,
  slotOffset: number,
  zBase = 1,
  arrangement?: ArrangementMode,
  seed = 1,
  aspectMode: PhotoAspectMode = 'native'
): PlacedPhoto[] {
  const n = photos.length;
  if (n === 0) return [];

  const sumAspect = aspects.reduce((a, b) => a + b, 0);
  const roughTargetRowAspect = Math.sqrt((boxW * sumAspect) / Math.max(1, boxH));
  const estRows = Math.max(1, Math.min(n, Math.round(sumAspect / Math.max(0.5, roughTargetRowAspect))));

  const rows: number[][] = [];
  let targetPerRow = sumAspect / estRows;
  let idx = 0;

  for (let r = 0; r < estRows && idx < n; r++) {
    const row: number[] = [];
    const remainingRows = estRows - r;
    const remainingItems = n - idx;
    if (remainingRows === 1) {
      while (idx < n) row.push(idx++);
      rows.push(row);
      break;
    }
    let acc = 0;
    const minRemaining = remainingRows - 1;
    while (idx < n && n - idx > minRemaining) {
      const a = aspects[idx];
      if (row.length > 0 && acc + a * 0.52 > targetPerRow && remainingItems > remainingRows) break;
      row.push(idx);
      acc += a;
      idx++;
    }
    rows.push(row);
    let remSum = 0;
    for (let k = idx; k < n; k++) remSum += aspects[k];
    if (remainingRows - 1 > 0) targetPerRow = remSum / (remainingRows - 1);
  }

  // Reserve the physical gutters before scaling, including small chapter boxes.
  const longest = Math.max(...rows.map(r=>r.length));
  gap=Math.min(gap, boxW*.45/longest, boxH*.45/rows.length);
  const rawHeights = rows.map((row) => {
    const aspectSum = row.reduce((s, i) => s + aspects[i], 0);
    const availW = Math.max(20, boxW - gap * Math.max(0, row.length - 1));
    return availW / Math.max(0.2, aspectSum);
  });

  const totalRawH = rawHeights.reduce((a, b) => a + b, 0);
  const scaleY = (boxH-gap*(rows.length-1)) / Math.max(1, totalRawH);

  // Build initial slot geometry
  const rawSlots: Array<{ x: number; y: number; w: number; h: number; rowIdx: number; colIdx: number; photoIdx: number }> = [];
  let curY = startY;
  for (let r = 0; r < rows.length; r++) {
    const row = rows[r];
    const rowH = Math.max(10, rawHeights[r] * scaleY);
    const availW = Math.max(20, boxW - gap * Math.max(0, row.length - 1));
    const aspectSum = row.reduce((s, i) => s + aspects[i], 0);
    let curX = startX;
    for (let c = 0; c < row.length; c++) {
      const i = row[c];
      const itemW = c === row.length - 1 ? startX + boxW - curX : (availW * aspects[i]) / Math.max(0.1, aspectSum);
      rawSlots.push({ x: curX + itemW / 2, y: curY + rowH / 2, w: Math.max(8, itemW), h: Math.max(8, rowH), rowIdx: r, colIdx: c, photoIdx: i });
      curX += itemW + gap;
    }
    curY += rowH + gap;
  }

  const useSpatial = arrangement && arrangement!=='chronological' && arrangement!=='scatter';

  if (!useSpatial) {
    return rawSlots.map((sl) => {
      const photo = photos[sl.photoIdx];
      return {
        photoId: photo.id,
        x: sl.x,
        y: sl.y,
        width: sl.w,
        height: sl.h,
        rotation: 0,
        zIndex: zBase + sl.photoIdx,
        cropX: 0,
        cropY: 0,
        cropZoom: 1,
        isHero: false,
        hidden: false,
        slotIndex: slotOffset + sl.photoIdx,
        decorSeed: hashString(photo.id),
      };
    });
  }

  // Assign photos spatially into the 2D full-canvas rows, then refit each row's widths to preserve native aspect ratios!
  const assigned = assignPhotosToSlots(photos, rawSlots, startX, startY, boxW, boxH, arrangement, seed);
  const byRow = new Map<number, Array<{ photo: PhotoAsset; colIdx: number }>>();
  for (const { photo, slot } of assigned) {
    let arr = byRow.get(slot.rowIdx);
    if (!arr) { arr = []; byRow.set(slot.rowIdx, arr); }
    arr.push({ photo, colIdx: slot.colIdx });
  }

  const rowArrays: PhotoAsset[][] = [];
  for (let r = 0; r < rows.length; r++) {
    const arr = (byRow.get(r) ?? []).sort((a, b) => a.colIdx - b.colIdx).map((x) => x.photo);
    if (arr.length > 0) rowArrays.push(arr);
  }

  const refitH = rowArrays.map((row) => {
    const aSum = row.reduce((s, p) => s + getEffectiveAspect(p, aspectMode), 0);
    const availW = Math.max(20, boxW - gap * Math.max(0, row.length - 1));
    return availW / Math.max(0.2, aSum);
  });
  const totalRefitH = refitH.reduce((a, b) => a + b, 0);
  const sy = (boxH-gap*(rowArrays.length-1)) / Math.max(1, totalRefitH);

  const out: PlacedPhoto[] = [];
  let ry = startY;
  let sIdx = 0;
  for (let r = 0; r < rowArrays.length; r++) {
    const row = rowArrays[r];
    const rowH = Math.max(10, refitH[r] * sy);
    const availW = Math.max(20, boxW - gap * Math.max(0, row.length - 1));
    const aSum = row.reduce((s, p) => s + getEffectiveAspect(p, aspectMode), 0);
    let rx = startX;
    for (let c = 0; c < row.length; c++) {
      const p = row[c];
      const asp = getEffectiveAspect(p, aspectMode);
      const iw = c === row.length - 1 ? startX + boxW - rx : (availW * asp) / Math.max(0.1, aSum);
      out.push({
        photoId: p.id,
        x: rx + iw / 2,
        y: ry + rowH / 2,
        width: Math.max(8, iw),
        height: Math.max(8, rowH),
        rotation: 0,
        zIndex: zBase + sIdx,
        cropX: 0,
        cropY: 0,
        cropZoom: 1,
        isHero: false,
        hidden: false,
        slotIndex: slotOffset + sIdx,
        decorSeed: hashString(p.id),
      });
      rx += iw + gap;
      sIdx++;
    }
    ry += rowH + gap;
  }
  return out;
}

/** 1. Standard Minimalist Grid (merged with Chromatic Color Wall!) */
function layoutStandard(
  photos: PhotoAsset[],
  doc: CollageDocument,
  W: number,
  H: number,
  inset: number,
  rng: () => number
): LayoutResult {
  const ordered = orderPhotosByArrangement(photos, doc, rng, doc.photoOrder.length > 0 && doc.arrangement === 'chronological');
  const n = ordered.length;
  if (n === 0) return { placed: [], decorations: [], canvasWidth: W, canvasHeight: H };

  const pad = doc.standard.padding * doc.canvas.marginScale;
  const gap = Math.min(doc.standard.gap,Math.sqrt((W-2*(inset+pad))*(H-2*(inset+pad))/n)*.56);
  const startX = inset + pad;
  const startY = inset + pad;
  const innerW = Math.max(100, W - startX * 2);
  const innerH = Math.max(100, H - startY * 2);

  if (doc.standard.uniform || doc.standard.tileShape === 'circle' || doc.arrangement === 'colorRadial') {
    const cols = Math.max(1, Math.round(Math.sqrt(n * (innerW / innerH))));
    const rows = Math.max(1, Math.ceil(n / cols));
    const cellW = (innerW - gap * Math.max(0, cols - 1)) / cols;
    const cellH = (innerH - gap * Math.max(0, rows - 1)) / rows;
    const size = doc.standard.tileShape === 'circle' ? Math.min(cellW, cellH) : 0;
    const slots = Array.from({ length: n }, (_, i) => {
      const r = Math.floor(i / cols);
      const c = i % cols;
      return { x: startX + c * (cellW + gap) + cellW / 2, y: startY + r * (cellH + gap) + cellH / 2, r, c };
    });
    const assigned = assignPhotosToSlots(ordered, slots, startX, startY, innerW, innerH, doc.arrangement, doc.seed);
    return {
      placed: assigned.map(({ photo, slot }, idx) => ({
        photoId: photo.id,
        x: slot.x,
        y: slot.y,
        width: doc.standard.tileShape === 'circle' ? size : cellW,
        height: doc.standard.tileShape === 'circle' ? size : cellH,
        rotation: 0,
        zIndex: 10 + idx,
        cropX: 0,
        cropY: 0,
        cropZoom: 1,
        isHero: false,
        hidden: false,
        slotIndex: slot.r * cols + slot.c,
        decorSeed: hashString(photo.id),
      })),
      decorations: [],
      canvasWidth: W,
      canvasHeight: H,
    };
  }

  const aspects = ordered.map((p) => getEffectiveAspect(p, doc.canvas.photoAspectMode));
  return {
    placed: packJustifiedRows(ordered, aspects, startX, startY, innerW, innerH, gap, 0, 1, doc.arrangement, doc.seed, doc.canvas.photoAspectMode),
    decorations: [],
    canvasWidth: W,
    canvasHeight: H,
  };
}

/** Fast spatial-hash collision relaxation clamped strictly inside the inner work box */
function relaxItems(
  items: Array<{ x: number; y: number; w: number; h: number }>,
  minAllowedOverlapRatio: number,
  workX: number,
  workY: number,
  workW: number,
  workH: number,
  avgDiag: number,
  iterations: number
) {
  const n = items.length;
  const hashSize = Math.max(60, avgDiag * 1.45);
  for (let it = 0; it < iterations; it++) {
    const grid = new Map<string, number[]>();
    for (let i = 0; i < n; i++) {
      const gx = Math.floor(items[i].x / hashSize);
      const gy = Math.floor(items[i].y / hashSize);
      const key = `${gx},${gy}`;
      let b = grid.get(key);
      if (!b) { b = []; grid.set(key, b); }
      b.push(i);
    }

    const stepStrength = 0.28 * (1 - it / (iterations + 4));
    for (let i = 0; i < n; i++) {
      const a = items[i];
      const gx = Math.floor(a.x / hashSize);
      const gy = Math.floor(a.y / hashSize);
      let fx = 0, fy = 0;

      for (let dy = -1; dy <= 1; dy++) {
        for (let dx = -1; dx <= 1; dx++) {
          const bucket = grid.get(`${gx + dx},${gy + dy}`);
          if (!bucket) continue;
          for (const j of bucket) {
            if (j <= i) continue;
            const b = items[j];
            const rx = (a.w + b.w) * 0.5 * (1 + minAllowedOverlapRatio * 0.55);
            const ry = (a.h + b.h) * 0.5 * (1 + minAllowedOverlapRatio * 0.55);
            const distX = b.x - a.x;
            const distY = b.y - a.y;
            const ox = rx - Math.abs(distX);
            const oy = ry - Math.abs(distY);
            if (ox > 0 && oy > 0) {
              const pushX = ox < oy ? (distX >= 0 ? -ox : ox) * stepStrength : (distX >= 0 ? -ox : ox) * stepStrength * 0.28;
              const pushY = oy <= ox ? (distY >= 0 ? -oy : oy) * stepStrength : (distY >= 0 ? -oy : oy) * stepStrength * 0.28;
              fx += pushX * 0.5;
              fy += pushY * 0.5;
              items[j].x -= pushX * 0.5;
              items[j].y -= pushY * 0.5;
            }
          }
        }
      }
      a.x += fx;
      a.y += fy;
    }

    for (let i = 0; i < n; i++) {
      const a = items[i];
      const padX = a.w * 0.44;
      const padY = a.h * 0.44;
      a.x = Math.max(workX + padX, Math.min(workX + workW - padX, a.x));
      a.y = Math.max(workY + padY, Math.min(workY + workH - padY, a.y));
    }
  }
}

/** 2. Skeuomorphic Photo Wall (MERGED Polaroid + Twine Garland + 10 Fasteners + Full-Canvas Arrangements!) */
function layoutPhotoWall(
  photos: PhotoAsset[],
  doc: CollageDocument,
  W: number,
  H: number,
  inset: number,
  rng: () => number
): LayoutResult {
  const cfg = doc.photowall;
  const ordered = orderPhotosByArrangement(photos, doc, rng, false);
  const n = ordered.length;
  if (n === 0) return { placed: [], decorations: [], canvasWidth: W, canvasHeight: H };

  const heroSet = new Set(doc.heroIds);
  const pad = Math.max(48, Math.min(W - inset * 2, H - inset * 2) * 0.032) * doc.canvas.marginScale;
  const workX = inset + pad;
  const workY = inset + pad;
  const workW = Math.max(200, W - workX * 2);
  const workH = Math.max(200, H - workY * 2);

  // Resolve custom multi-select pools
  const framePool: FrameId[] =
    cfg.selectedFrames && cfg.selectedFrames.length > 0
      ? cfg.selectedFrames
      : cfg.frameMix
      ? ['galleryMat', 'polaroid', 'deckle', 'wood', 'stamp']
      : [cfg.frame];

  const fastenerPool: FastenerId[] =
    cfg.selectedFasteners && cfg.selectedFasteners.length > 0
      ? cfg.selectedFasteners
      : cfg.fastenerMix
      ? ['washiTape', 'scotchTape', 'corkPin', 'fineNail', 'brassPin', 'woodenPeg']
      : [cfg.fastener];

  const washiPool: string[] =
    cfg.selectedWashiColors && cfg.selectedWashiColors.length > 0
      ? cfg.selectedWashiColors
      : cfg.washiPalette && cfg.washiPalette.length > 0
      ? cfg.washiPalette
      : [cfg.fastenerColor];

  const decorations: DecorativeLine[] = [];

  const wallAspect = (photo: PhotoAsset, frame: FrameId) => {
    if (frame !== 'polaroid' || doc.canvas.photoAspectMode !== 'native') {
      return getEffectiveAspect(photo, doc.canvas.photoAspectMode);
    }
    return cfg.polaroidFormat === 'square' ? 1 : cfg.polaroidFormat === 'wide' ? 3/2 : 3/4;
  };

  // Twine Garland Mode (merged from Polaroid!)
  if (cfg.mountMode === 'twine') {
    const rows = Math.max(1, Math.min(n, Math.round(Math.sqrt((n * workH * 1.15) / Math.max(1, workW)))));
    const rowH = workH / rows;
    const sag = Math.min(rowH * 0.155, 88);

    const slots: Array<{ x: number; y: number; r: number; stepX: number; slotW: number }> = [];
    let si = 0;
    for (let r = 0; r < rows && si < n; r++) {
      const lineY = workY + (r + 0.14) * rowH;
      decorations.push({ kind: 'twine', x: inset, y: lineY, width: W - inset * 2, height: sag + 6, sag, color: '#8E785D' });
      const count = Math.ceil((n - si) / (rows - r));
      const stepX = workW / Math.max(1, count);
      const slotW = Math.min(stepX * 0.94, rowH * 0.72);
      for (let c = 0; c < count; c++) {
        const t = (c + 0.5) / count;
        const curveY = lineY + 4 * sag * t * (1 - t);
        slots.push({ x: workX + (c + 0.5) * stepX, y: curveY + rowH * 0.34, r, stepX, slotW });
        si++;
      }
    }

    const assigned = assignPhotosToSlots(ordered, slots, workX, workY, workW, workH, doc.arrangement, doc.seed);
    const placed: PlacedPhoto[] = assigned.map(({ photo, slot }, idx) => {
      const dSeed = (hashString(photo.id) ^ Math.imul(doc.seed, 2654435761)) >>> 0;
      const prng = mulberry32(dSeed);
      const frame: FrameId = doc.overrides[photo.id]?.frameOverride ?? framePool[Math.floor(prng() * framePool.length)];
      const asp = wallAspect(photo, frame);
      let innerW = slot.slotW;
      let innerH = innerW / Math.max(0.5, asp);
      const maxIH = rowH * 0.62;
      if (innerH > maxIH) { innerH = maxIH; innerW = innerH * asp; }
      const framed = computeFrameSize(innerW, innerH, frame, cfg.frameBorderWidth);
      const fit = Math.min(1, slot.stepX * 0.90 / framed.width, rowH * 0.72 / framed.height);
      const change=Math.exp(cfg.scaleVariance*1.25*(mulberry32(dSeed^7341)()*2-1));
      // A continuous scale avoids flattening the variance at the dense end.
      const widthScale=slot.stepX/framed.width;
      const desired=(1-cfg.density)*change*Math.sqrt(widthScale*fit);
      const ceiling=Math.min(slot.stepX*1.5/framed.width,rowH*.94/framed.height);
      const factor=ceiling*Math.tanh(desired*1.42/ceiling);
      framed.width *= factor;
      framed.height *= factor;
      const rot = (prng() * 2 - 1) * Math.min(10, cfg.rotationJitter * 0.72);
      const pinPref = doc.overrides[photo.id]?.fastenerOverride ?? fastenerPool[Math.floor(prng() * fastenerPool.length)];
      const x = slot.x + (prng() - 0.5) * slot.stepX * 0.08;
      // Evaluate the actual contact point after rotation and horizontal jitter.
      const clamp = pinPref === 'woodenPeg' || pinPref === 'clip';
      const clampX = clamp ? (mulberry32(dSeed ^ 0xfa57e4)() - 0.5) * 0.13 * framed.width : 0;
      const rad = rot * Math.PI / 180;
      const localY = -framed.height / 2;
      const pinX = x + clampX * Math.cos(rad) - localY * Math.sin(rad);
      const t = (pinX - inset) / (W - 2 * inset);
      const ropeY = workY + (slot.r + 0.14) * rowH + 4 * sag * t * (1 - t);
      const y = ropeY - clampX * Math.sin(rad) - localY * Math.cos(rad);
      return {
        photoId: photo.id,
        x, y,
        width: framed.width,
        height: framed.height,
        rotation: rot,
        zIndex: 10 + idx,
        cropX: 0,
        cropY: 0,
        cropZoom: 1,
        isHero: heroSet.has(photo.id),
        hidden: false,
        frameOverride: frame,
        fastenerOverride: pinPref,
        fastenerColorOverride: washiPool[Math.floor(prng() * washiPool.length)],
        decorSeed: dSeed,
      };
    });
    return { placed, decorations, canvasWidth: W, canvasHeight: H };
  }

  // Full-canvas seamless jittered grid slots (ZERO empty corners or artificial shapes!)
  const workAspect = workW / Math.max(1, workH);
  const cols = Math.max(1, Math.round(Math.sqrt(n * workAspect)));
  const rows = Math.max(1, Math.ceil(n / cols));
  const cellW = workW / cols;
  const cellH = workH / rows;

  const gridSlots: Array<{ x: number; y: number; r: number; c: number }> = [];
  for (let i = 0; i < n; i++) {
    const r = Math.floor(i / cols);
    const c = i % cols;
    const isLastRow = r === rows - 1;
    const itemsInRow = isLastRow ? n - r * cols : cols;
    const rowStep = workW / Math.max(1, itemsInRow);
    const jr = mulberry32((doc.seed ^ Math.imul(i + 17, 0x85ebca6b)) >>> 0);
    gridSlots.push({
      x: workX + (c + 0.5) * rowStep + (jr() - 0.5) * rowStep * 0.24,
      y: workY + (r + 0.5) * cellH + (jr() - 0.5) * cellH * 0.22,
      r,
      c,
    });
  }

  // Subtle corner seasonal labels for clockwise modes (drawn cleanly on top margin or faint under corners)
  const assigned = assignPhotosToSlots(ordered, gridSlots, workX, workY, workW, workH, doc.arrangement, doc.seed);

  const densityFactor = 1.0 - cfg.density * 0.92;
  const targetAreaBase = cellW * cellH * Math.max(0.32, Math.min(1.62, 0.88 * densityFactor * densityFactor));
  const items: Array<{
    photo: PhotoAsset;
    frame: FrameId;
    fastener: FastenerId;
    fastenerColor: string;
    isHero: boolean;
    decorSeed: number;
    tapeVariant: number;
    x: number;
    y: number;
    w: number;
    h: number;
    rotation: number;
    zIndex: number;
  }> = [];

  for (let i = 0; i < assigned.length; i++) {
    const { photo, slot } = assigned[i];
    const ov = doc.overrides[photo.id];
    const dSeed = (hashString(photo.id) ^ Math.imul(doc.seed, 2654435761)) >>> 0;
    const prng = mulberry32(dSeed);
    const isHero = ov?.isHero ?? heroSet.has(photo.id);

    const frame: FrameId = ov?.frameOverride ?? framePool[Math.floor(prng() * framePool.length)];
    const fastener: FastenerId = ov?.fastenerOverride ?? fastenerPool[Math.floor(prng() * fastenerPool.length)];
    const fastenerColor = ov?.fastenerColorOverride ?? washiPool[Math.floor(prng() * washiPool.length)];

    const aspect = wallAspect(photo, frame);
    const randScale = 1 + (prng() * 2 - 1) * cfg.scaleVariance;
    const heroBoost = isHero ? 1.34 : 1.0;
    const area = targetAreaBase * Math.max(0.3, randScale ** 2 * heroBoost) * (isHero ? 1.12 : 1.0);

    let innerH = Math.sqrt(area / Math.max(0.35, aspect));
    let innerW = innerH * aspect;
    const maxW = workW * (n <= 6 ? 0.52 : n <= 20 ? 0.34 : 0.22);
    const maxH = workH * (n <= 6 ? 0.58 : n <= 20 ? 0.38 : 0.24);
    // Cap the nominal size first so a small selection still responds to both sliders.
    const factor=densityFactor*randScale;
    const fit=Math.min(1,maxW*factor/innerW,maxH*factor/innerH,workW*.86/innerW,workH*.86/innerH);
    innerW*=fit;innerH*=fit;

    const framed = computeFrameSize(innerW, innerH, frame, cfg.frameBorderWidth);
    const rotation = (prng() * 2 - 1) * cfg.rotationJitter;
    items.push({
      photo,
      frame,
      fastener,
      fastenerColor,
      isHero,
      decorSeed: dSeed,
      tapeVariant: Math.floor(prng() * 6),
      x: slot.x,
      y: slot.y,
      w: framed.width,
      h: framed.height,
      rotation,
      zIndex: (isHero ? 500 : 10) + Math.floor(prng() * 200) + Math.floor(i * 0.25),
    });
  }

  const avgDiag = items.reduce((s, it) => s + Math.hypot(it.w, it.h), 0) / Math.max(1, items.length);
  relaxItems(items, cfg.density, workX, workY, workW, workH, avgDiag, n > 500 ? 10 : 18);

  const placed: PlacedPhoto[] = items.map((it, idx) => ({
    photoId: it.photo.id,
    x: it.x,
    y: it.y,
    width: it.w,
    height: it.h,
    rotation: it.rotation,
    zIndex: it.zIndex,
    cropX: 0,
    cropY: 0,
    cropZoom: 1,
    isHero: it.isHero,
    hidden: false,
    slotIndex: idx,
    frameOverride: it.frame,
    fastenerOverride: it.fastener,
    fastenerColorOverride: it.fastenerColor,
    tapeVariant: it.tapeVariant,
    decorSeed: it.decorSeed,
  }));

  return { placed, decorations, canvasWidth: W, canvasHeight: H };
}

/** 3. Redesigned Authentic Film Strips (ZERO wasted black side bars, 5 distinct styles!) */
// Compose each uninterrupted run beside the digits. Never justify across a stroke.
function fitPaperRows(doc:CollageDocument,items:{photo:PhotoAsset;slot:{x:number;y:number;width:number;height:number;region:object}}[],
                      aspect:(p:PhotoAsset)=>number,art:DecorativeLine[]){
  const film=doc.styleId==='film',cfg=doc.film,vertical=film&&cfg.orientation==='vertical';
  const regions=new Map<object,Map<number,typeof items>>();
  for(const item of items){
    const {region,x,y}=item.slot,key=vertical?x:y;
    if(!regions.has(region))regions.set(region,new Map());
    const rows=regions.get(region)!;
    if(!rows.has(key)) rows.set(key,[]);
    rows.get(key)!.push(item);
  }
  let strip=0,num=cfg.firstFrame??1;
  for(const rows of regions.values())for(const row of rows.values()){
    row.sort((a,b)=>vertical?a.slot.y-b.slot.y:a.slot.x-b.slot.x);
    const first=row[0].slot;
    const span=(vertical?first.height:first.width)*row.length;
    const cross=vertical?first.width:first.height;
    const start=(vertical?first.y:first.x)-span/row.length/2;
    const center=vertical?first.x:first.y;
    const depth=cross-(film?Math.min(cross*.34,cfg.stripGap*.72):0);
    const mounted=cfg.style==='slideMount';
    const rim=!film||mounted?0:(cfg.rebateScale??1)*(cfg.style==='fuji120'?.088:cfg.style==='hasselblad'?.11:cfg.style==='cinema35'?.14:.18);
    const gap=film?Math.min(span/row.length*.32,cfg.frameGap):0;
    const weights=row.map(({photo})=>vertical?1/aspect(photo):aspect(photo));
    const total=weights.reduce((a,b)=>a+b,0);
    let cursor=start+gap/2;
    const framePositions=row.map(({slot},i)=>{
      const length=(span-gap*row.length)*weights[i]/total;
      const breadth=depth/(1+2*rim);
      slot.width=vertical?breadth:length;
      slot.height=vertical?length:breadth;
      slot.x=vertical?center:cursor+length/2;
      slot.y=vertical?cursor+length/2:center;
      cursor+=length+gap;
      return {x:slot.x-slot.width/2,y:slot.y-slot.height/2,w:slot.width,h:slot.height,num:num++};
    });
    if(film&&!mounted)art.push({
      kind:cfg.style==='hasselblad'?'contactFrame':'filmStrip',orientation:cfg.orientation,
      x:vertical?center-depth/2:start,y:vertical?start:center-depth/2,
      width:vertical?depth:span,height:vertical?span:depth,
      filmStyle:cfg.style,stripIndex:strip++,frameCount:row.length,framePositions,
      sprocketSide:cfg.showSprockets&&['kodak35','cinema35'].includes(cfg.style)?'both':'none',
      label:cfg.filmLabel||'YOHAKU 400'
    });
  }
}

function layoutFilm(
  photos: PhotoAsset[],
  doc: CollageDocument,
  W: number,
  H: number,
  inset: number,
  rng: () => number
): LayoutResult {
  const cfg = doc.film;
  const fStyle = cfg.style || 'kodak35';
  const ordered = orderPhotosByArrangement(photos, doc, rng, doc.photoOrder.length > 0 && doc.arrangement === 'chronological');
  const n = ordered.length;
  if (n === 0) return { placed: [], decorations: [], canvasWidth: W, canvasHeight: H };

  const pad = Math.max(26, Math.min(W - inset * 2, H - inset * 2) * 0.022) * doc.canvas.marginScale;
  const startX = inset + pad;
  const startY = inset + pad;
  const innerW = Math.max(160, W - startX * 2);
  const innerH = Math.max(160, H - startY * 2);
  const placed: PlacedPhoto[] = [];
  const decorations: DecorativeLine[] = [];

  // Special style: Slide Mounts on backlit light table
  if (fStyle === 'slideMount') {
    const gap = Math.max(8, cfg.stripGap * .68);
    const idealCols = Math.max(1, Math.round(Math.sqrt(n * (innerW / innerH))));
    let bestCols = idealCols;
    let bestScore = Infinity;
    for (let cand = Math.max(1, idealCols - 2); cand <= idealCols + 2; cand++) {
      const rCand = Math.max(1, Math.ceil(n / cand));
      const empty = rCand * cand - n;
      const score = empty + Math.abs(cand - idealCols) * 2.5;
      if (score < bestScore) {
        bestScore = score;
        bestCols = cand;
      }
    }
    const cols = bestCols;
    const rows = Math.max(1, Math.ceil(n / cols));
    const cellW = (innerW - gap * Math.max(0, cols - 1)) / cols;
    const cellH = (innerH - gap * Math.max(0, rows - 1)) / rows;
    const slots = Array.from({ length: n }, (_, i) => {
      const r = Math.floor(i / cols);
      const c = i % cols;
      return { x: startX + c * (cellW + gap) + cellW / 2, y: startY + r * (cellH + gap) + cellH / 2 };
    });
    const assigned = assignPhotosToSlots(ordered, slots, startX, startY, innerW, innerH, doc.arrangement, doc.seed);
    assigned.forEach(({ photo, slot }, idx) => {
      placed.push({
        photoId: photo.id,
        x: slot.x,
        y: slot.y,
        width: cellW,
        height: cellH,
        rotation: 0,
        zIndex: 10 + idx,
        cropX: 0,
        cropY: 0,
        cropZoom: 1,
        isHero: doc.heroIds.includes(photo.id),
        hidden: false,
        slotIndex: idx,
        decorSeed: hashString(photo.id),
      });
    });
    return { placed, decorations, canvasWidth: W, canvasHeight: H };
  }

  const isVertical = cfg.orientation === 'vertical';
  let stripGap = Math.max(10, cfg.stripGap * 0.72);
  let frameGap = Math.max(5, cfg.frameGap * 0.78);
  const rebateRatio = (cfg.rebateScale ?? 1) * (
    fStyle === 'fuji120' ? 0.088
    : fStyle === 'hasselblad' ? 0.11
    : fStyle === 'cinema35' ? 0.14
    : 0.18); // kodak35 tight authentic KS-1870 sprocket strip!

  const aspectMode = fStyle === 'hasselblad' ? 'square' : doc.canvas.photoAspectMode;
  const aspects = ordered.map((p) => getEffectiveAspect(p, aspectMode));

  // The number of frames per strip changes both dimensions at once. Avoid
  // collapsing a 300-photo collection into unreadable slivers on a single roll.
  const stripCount = (ideal:number) => {
    if (!cfg.rowsPerSheet) return Math.min(n,Math.max(1,Math.round(ideal)));
    const min = Math.max(1,Math.round(ideal*.72));
    const max = Math.max(min,Math.round(ideal*1.32));
    return Math.min(n,Math.max(min,Math.min(cfg.rowsPerSheet,max)));
  };
  if (!isVertical) {
    // Partition photos into balanced justified rows so EVERY strip fills 95%+ of innerW!
    const sumA = aspects.reduce((a, b) => a + b, 0);
    const targetRowA = Math.sqrt((innerW * sumA) / Math.max(1, innerH));
    const estRows = stripCount(sumA / Math.max(.5,targetRowA));

    stripGap = Math.min(stripGap,innerH*.45/estRows);
    const rowsIdx: number[][] = [];
    let tPerRow = sumA / estRows;
    let idx = 0;
    for (let r = 0; r < estRows && idx < n; r++) {
      const row: number[] = [];
      const remRows = estRows - r;
      if (remRows === 1) {
        while (idx < n) row.push(idx++);
        rowsIdx.push(row);
        break;
      }
      let acc = 0;
      while (idx < n && n - idx > remRows - 1) {
        const a = aspects[idx];
        if (row.length > 0 && acc + a * 0.52 > tPerRow) break;
        row.push(idx);
        acc += a;
        idx++;
      }
      rowsIdx.push(row);
      let remSum = 0;
      for (let k = idx; k < n; k++) remSum += aspects[k];
      if (remRows - 1 > 0) tPerRow = remSum / (remRows - 1);
    }

    const edgePad = Math.max(12, innerW * 0.006);
    frameGap = Math.min(frameGap,innerW*.35/Math.max(...rowsIdx.map(r=>r.length)));
    const rawFrameHeights = rowsIdx.map((row) => {
      const aSum = row.reduce((s, i) => s + aspects[i], 0);
      const availW = Math.max(20, innerW - edgePad * 2 - frameGap * Math.max(0, row.length - 1));
      return availW / Math.max(0.2, aSum);
    });
    const rawTotalH = rawFrameHeights.reduce((a, fh) => a + fh * (1 + rebateRatio * 2), 0);
    const scaleY = (innerH-stripGap*(rowsIdx.length-1)) / Math.max(1, rawTotalH);

    let sy = startY;
    let frameNum = cfg.firstFrame ?? 1;
    for (let s = 0; s < rowsIdx.length; s++) {
      const row = rowsIdx[s];
      const actualFrameH = Math.max(12, rawFrameHeights[s] * scaleY);
      const rebate = actualFrameH * rebateRatio;
      const stripH = actualFrameH + rebate * 2;
      const availW = Math.max(20, innerW - edgePad * 2 - frameGap * Math.max(0, row.length - 1));
      const aSum = row.reduce((acc, i) => acc + aspects[i], 0);
      const framePositions: FilmFramePos[] = [];
      let cx = startX + edgePad;

      for (let c = 0; c < row.length; c++) {
        const pi = row[c];
        const photo = ordered[pi];
        const fw = c === row.length - 1
          ? (startX + innerW - edgePad) - cx
          : (availW * aspects[pi]) / Math.max(0.1, aSum);
        const fx = cx;
        const fy = sy + rebate;
        placed.push({
          photoId: photo.id,
          x: fx + fw / 2,
          y: fy + actualFrameH / 2,
          width: Math.max(8, fw),
          height: actualFrameH,
          rotation: 0,
          zIndex: 10 + pi,
          cropX: 0,
          cropY: 0,
          cropZoom: 1,
          isHero: doc.heroIds.includes(photo.id),
          hidden: false,
          slotIndex: pi,
          decorSeed: hashString(photo.id),
        });
        framePositions.push({ x: fx, y: fy, w: Math.max(8, fw), h: actualFrameH, num: frameNum++ });
        cx += fw + frameGap;
      }

      decorations.push({
        kind: fStyle === 'hasselblad' ? 'contactFrame' : 'filmStrip',
        x: startX,
        y: sy,
        width: innerW,
        height: stripH,
        orientation: 'horizontal',
        sprocketSide: (fStyle === 'kodak35' || fStyle === 'cinema35') && cfg.showSprockets ? 'both' : 'none',
        stripIndex: s,
        frameCount: row.length,
        label: cfg.filmLabel || (fStyle === 'fuji120' ? 'PRO 400H' : fStyle === 'cinema35' ? 'VISION3 500T' : 'YOHAKU 400'),
        sublabel: `ROLL ${String(s + 1).padStart(2, '0')}`,
        filmStyle: fStyle,
        framePositions,
      });

      sy += stripH + stripGap;
    }
  } else {
    // Vertical tight film columns
    const autoCols = Math.max(1, Math.min(n, Math.round(Math.sqrt((n * innerW) / Math.max(1, innerH)))));
    const numStrips = stripCount(autoCols);
    
    const edgePad = Math.max(12, innerH * 0.008);
    stripGap = Math.min(stripGap,innerW*.45/numStrips);
    frameGap = Math.min(frameGap,innerH*.35/Math.ceil(n/numStrips));
    const stripW = (innerW - stripGap * (numStrips - 1)) / numStrips;
    const rebate = stripW * rebateRatio / (1 + rebateRatio * 2);
    const frameW = Math.max(12, stripW - rebate * 2);

    let idx = 0;
    let frameNum = cfg.firstFrame ?? 1;
    for (let s = 0; s < numStrips && idx < n; s++) {
      const sx = startX + s * (stripW + stripGap);
      const count = Math.ceil((n - idx) / (numStrips - s));
      const invA = [];
      for (let c = 0; c < count; c++) invA.push(1 / aspects[idx + c]);
      const sumInv = invA.reduce((a, b) => a + b, 0);
      const availH = Math.max(20, innerH - edgePad * 2 - frameGap * Math.max(0, count - 1));
      const framePositions: FilmFramePos[] = [];
      let cy = startY + edgePad;

      for (let c = 0; c < count; c++) {
        const photo = ordered[idx];
        const fh = c === count - 1
          ? (startY + innerH - edgePad) - cy
          : (availH * invA[c]) / Math.max(0.1, sumInv);
        const fx = sx + rebate;
        placed.push({
          photoId: photo.id,
          x: fx + frameW / 2,
          y: cy + fh / 2,
          width: frameW,
          height: Math.max(8, fh),
          rotation: 0,
          zIndex: 10 + idx,
          cropX: 0,
          cropY: 0,
          cropZoom: 1,
          isHero: doc.heroIds.includes(photo.id),
          hidden: false,
          slotIndex: idx,
          decorSeed: hashString(photo.id),
        });
        framePositions.push({ x: fx, y: cy, w: frameW, h: Math.max(8, fh), num: frameNum++ });
        cy += fh + frameGap;
        idx++;
      }

      decorations.push({
        kind: fStyle === 'hasselblad' ? 'contactFrame' : 'filmStrip',
        x: sx,
        y: startY,
        width: stripW,
        height: innerH,
        orientation: 'vertical',
        sprocketSide: (fStyle === 'kodak35' || fStyle === 'cinema35') && cfg.showSprockets ? 'both' : 'none',
        stripIndex: s,
        frameCount: count,
        label: cfg.filmLabel || (fStyle === 'fuji120' ? 'PRO 400H' : 'YOHAKU 400'),
        sublabel: `ROLL ${String(s + 1).padStart(2, '0')}`,
        filmStyle: fStyle,
        framePositions,
      });
    }
  }

  return { placed, decorations, canvasWidth: W, canvasHeight: H };
}

/** 4. Japanese Editorial Travel Zine */
function layoutZine(
  photos: PhotoAsset[],
  doc: CollageDocument,
  W: number,
  H: number,
  inset: number,
  rng: () => number
): LayoutResult {
  const cfg = doc.zine;
  const ordered = orderPhotosByArrangement(photos, doc, rng, doc.photoOrder.length > 0 && doc.arrangement === 'chronological');
  const n = ordered.length;
  if (n === 0) return { placed: [], decorations: [], canvasWidth: W, canvasHeight: H };

  const margin = inset + cfg.margin * doc.canvas.marginScale;
  const gap = Math.min(cfg.gap, Math.max(6, Math.sqrt(W*H/n)*.18));
  const innerW = W - margin * 2;
  const decorations: DecorativeLine[] = [];
  const placed: PlacedPhoto[] = [];

  let cursorY = margin;
  if (cfg.showMasthead) {
    const mastheadH = Math.max(116, (H - inset * 2) * 0.086);
    decorations.push({
      kind: 'masthead',
      x: margin,
      y: cursorY,
      width: innerW,
      height: mastheadH,
      label: cfg.mastheadTitle,
      sublabel: cfg.mastheadSubtitle,
      color: cfg.accentColor,
    });
    cursorY += mastheadH + gap * 1.1;
  }

  const availH = Math.max(200, H - cursorY - margin);
  const groups: Array<{ label: string; items: PhotoAsset[] }> = [];
  if (cfg.showChapterHeaders && n >= 12) {
    const map = new Map<string, PhotoAsset[]>();
    for (const p of ordered) {
      const ch = formatMonthChapter(p);
      let list = map.get(ch);
      if (!list) { list = []; map.set(ch, list); }
      list.push(p);
    }
    if (map.size >= 2 && map.size <= 16) {
      for (const [label, items] of map.entries()) groups.push({ label, items });
    }
  }
  if (groups.length === 0) groups.push({ label: 'COLLECTION', items: ordered });

  // Split at month boundaries on the longest axis. Sparse months get an
  // individual panel instead of a full-page row only a few pixels tall.
  const heroSet = new Set(doc.heroIds);
  let slotOffset = 0;
  function spread(start:number, end:number, left:number, top:number, width:number, height:number) {
    if (end-start>1) {
      const weight=(i:number)=>Math.max(4,groups[i].items.length)**.85;
      let sum=0;
      for(let i=start;i<end;i++)sum+=weight(i);
      let cut=start+1, part=weight(start);
      while(cut<end-1 && Math.abs(part+weight(cut)-sum/2)<Math.abs(part-sum/2))part+=weight(cut++);
      const horizontal=width>height;
      const gutter=Math.min(cfg.gap*1.35,Math.min(width,height)*.1);
      const span=(horizontal?width:height)-gutter;
      const size=span*Math.max(.19,Math.min(.81,part/sum));
      spread(start,cut,left,top,horizontal?size:width,horizontal?height:size);
      spread(cut,end,horizontal?left+size+gutter:left,horizontal?top:top+size+gutter,
        horizontal?span-size:width,horizontal?height:span-size);
      return;
    }
    const g=groups[start], gi=start;
    const headerH=groups.length>1 ? Math.min(58,height*.165,width*.1):0;
    const gh=height-headerH, cursorY=top+headerH, margin=left, innerW=width;
    const gap=Math.min(cfg.gap,Math.sqrt(gh*innerW/g.items.length)*.13);
    if(headerH)decorations.push({kind:'chapter',x:margin,y:top,width,height:headerH,label:g.label,
      sublabel:String(g.items.length).padStart(2,'0')+' FRAMES',color:cfg.accentColor});
    const aspects = g.items.map((p) => getEffectiveAspect(p, doc.canvas.photoAspectMode));
    if(cfg.spread==='columns'){
      const columns=Math.min(g.items.length,cfg.columns??3);
      for(let i=0;i<columns;i++){
        const row=g.items.filter((_,j)=>j%columns===i);
        const cw=(innerW+gap)/columns-gap;
        const heights=row.map(p=>1/getEffectiveAspect(p,doc.canvas.photoAspectMode));
        const gutter=Math.min(gap,gh/row.length*.19);
        const unit=(gh-gutter*(row.length-1))/heights.reduce((a,b)=>a+b,0);
        let y=cursorY;
        row.forEach((p,j)=>{
          const h=unit*heights[j];
          placed.push({photoId:p.id,x:margin+(cw+gap)*i+cw/2,y:y+h/2,width:cw,height:h,rotation:0,zIndex:10+placed.length,cropX:0,cropY:0,cropZoom:1,isHero:false,hidden:false,slotIndex:placed.length});
          y+=h+gutter;
        });
      }
    }else if(cfg.spread==='panorama'&&g.items.length>2){
      const hero=Math.max(0,g.items.findIndex(p=>heroSet.has(p.id)));
      const height=gh*Math.min(.68,.25+cfg.heroFrequency*.23);
      const rest=g.items.filter((_,i)=>i!==hero);
      placed.push({photoId:g.items[hero].id,x:margin+innerW/2,y:cursorY+height/2,width:innerW,height,rotation:0,zIndex:10+slotOffset,cropX:0,cropY:0,cropZoom:1,isHero:true,hidden:false,slotIndex:slotOffset});
      placed.push(...packJustifiedRows(rest,aspects.filter((_,i)=>i!==hero),margin,cursorY+height+gap,innerW,gh-height-gap,gap,slotOffset+1,12+slotOffset));
    }else if (cfg.spread!=='index' && g.items.length >= 5 && cfg.heroFrequency > 0.25 && gh > 150 && innerW/gh>.54 && innerW/gh<3.2) {
      let heroIdx = g.items.findIndex((p) => heroSet.has(p.id));
      if (heroIdx < 0) heroIdx = aspects.reduce((best,a,i)=>
        Math.abs(Math.log(a*gh/(innerW*.4))) < Math.abs(Math.log(aspects[best]*gh/(innerW*.4))) ? i : best,0);
      const heroPhoto = g.items[heroIdx];
      const restPhotos = g.items.filter((_, idx) => idx !== heroIdx);
      const restAspects = aspects.filter((_, idx) => idx !== heroIdx);
      const heroOnLeft = cfg.edition === 'brutus' || (cfg.edition !== 'kinfolk' && gi % 2 === 0);
      const span = cfg.edition === 'brutus' ? .48 : cfg.edition === 'kinfolk' ? .28 : .37;
      const heroRatio = Math.min(span * (.8+.2*cfg.heroFrequency), gh * Math.min(2,heroPhoto.aspect*1.3)/innerW);
      const heroW = (innerW - gap) * heroRatio;
      const restW = innerW - gap - heroW;
      const heroX = heroOnLeft ? margin : margin + restW + gap;
      const restX = heroOnLeft ? margin + heroW + gap : margin;

      placed.push({ photoId: heroPhoto.id, x: heroX + heroW / 2, y: cursorY + gh / 2, width: heroW, height: gh, rotation: 0, zIndex: 10 + slotOffset, cropX: 0, cropY: 0, cropZoom: 1, isHero: true, hidden: false, slotIndex: slotOffset, decorSeed: hashString(heroPhoto.id) });
      placed.push(...packJustifiedRows(restPhotos, restAspects, restX, cursorY, restW, gh, gap, slotOffset + 1, 12 + slotOffset));
    } else {
      placed.push(...packJustifiedRows(g.items, aspects, margin, cursorY, innerW, gh, gap, slotOffset, 10 + slotOffset));
    }
    slotOffset += g.items.length;
  }
  spread(0,groups.length,margin,cursorY,innerW,availH);

  return { placed, decorations, canvasWidth: W, canvasHeight: H };
}

/** 5. Travel Postcard Album */
function layoutPostcard(
  photos: PhotoAsset[],
  doc: CollageDocument,
  W: number,
  H: number,
  inset: number,
  rng: () => number
): LayoutResult {
  const cfg = doc.postcard;
  const ordered = orderPhotosByArrangement(photos, doc, rng, false);
  if (ordered.length === 0) return { placed: [], decorations: [], canvasWidth: W, canvasHeight: H };

  const margin = inset + Math.max(46, Math.min(W - inset * 2, H - inset * 2) * 0.032) * doc.canvas.marginScale;
  const innerW = W - margin * 2;
  const innerH = H - margin * 2;
  const aspects = ordered.map((p) => getEffectiveAspect(p, doc.canvas.photoAspectMode));
  const raw = packJustifiedRows(ordered, aspects, margin, margin, innerW, innerH, cfg.gap, 0, 1, doc.arrangement, doc.seed, doc.canvas.photoAspectMode);

  const placed = raw.map((item) => ({
    ...item,
    rotation: (rng() * 2 - 1) * cfg.rotationJitter,
    decorSeed: hashString(item.photoId) ^ doc.seed,
  }));
  return { placed, decorations: [], canvasWidth: W, canvasHeight: H };
}

/** 6. Tokyo Museum Gallery Exhibition Wall */
function layoutGallery(
  photos: PhotoAsset[],
  doc: CollageDocument,
  W: number,
  H: number,
  inset: number,
  rng: () => number
): LayoutResult {
  const cfg = doc.gallery;
  const ordered = orderPhotosByArrangement(photos, doc, rng, false);
  const n = ordered.length;
  if (n === 0) return { placed: [], decorations: [], canvasWidth: W, canvasHeight: H };

  const margin = inset + cfg.margin * doc.canvas.marginScale;
  const gap = cfg.gap;
  const innerW = W - margin * 2;
  const innerFullH = H - inset * 2;
  const map = cfg.showRoute && (sites(ordered,cfg.atlas).length>0);
  const a=cfg.atlas;
  const mapSize=Math.min(innerFullH*(a?.size??.31),innerW*.42);
  const ratio=Math.max(.67,Math.min(3,a?.ratio??2.38));
  const rotation=a?.rotation??0;
  const floating=map&&(a?.anchor??(rotation?{x:a?.position==='left'?.24:.76,y:.32}:undefined));
  const headerH = map&&!floating ? mapSize : Math.max(105, innerFullH*.092);
  const bottomWainscot = cfg.showWainscot ? innerFullH * 0.13 : cfg.margin * doc.canvas.marginScale;
  const workTop = inset + cfg.margin * doc.canvas.marginScale * 0.72 + headerH;
  const workH = Math.max(200, (H - inset) - workTop - bottomWainscot);

  const decorations: DecorativeLine[] = [
    { kind: 'masthead', x: margin, y: inset + cfg.margin * doc.canvas.marginScale * 0.65, width: innerW, height: headerH, label: cfg.galleryTitle, sublabel: `${n} EXHIBITED WORKS · CURATED WITH YOHAKU`, color: '#6E665C' },
  ];
  if(floating){
    const unit=bounds({width:ratio,height:1,rotation});
    const height=Math.min(mapSize*.89,workH*.8/unit.h,innerW*.78/unit.w),width=height*ratio;
    const bw=unit.w*height,bh=unit.h*height;
    const x=Math.min(margin+innerW-bw/2,Math.max(margin+bw/2,floating.x*W));
    const y=Math.min(workTop+workH-bh/2,Math.max(workTop+bh/2,floating.y*H));
    decorations.push({kind:'atlas',x:x-width/2,y:y-height/2,width,height,rotation});
  }else if(map){
    const head=decorations[0];
    const height=Math.min(headerH*.89,innerW*.62/ratio),width=height*ratio,left=a?.position==='left';
    head.width=innerW-width-innerW*.036;
    if(left)head.x+=innerW-head.width;
    head.height*=.96;
    head.besideMap=true;
    head.sublabel=n+'   /   WORKS';
    decorations.push({kind:'atlas',x:left?margin:margin+innerW-width,y:head.y+(headerH*.89-height)/2,width,height});
  }
  if (cfg.showWainscot) {
    decorations.push({ kind: 'wainscot', x: inset, y: H - inset - bottomWainscot * 0.85, width: W - inset * 2, height: bottomWainscot * 0.85, color: '#DCD6CB' });
  }

  const aspects = ordered.map((p) => getEffectiveAspect(p, doc.canvas.photoAspectMode));
  const raw = floating ? assignPhotosToSlots(ordered,gallerySlots({x:margin,y:workTop,w:innerW,h:workH},decorations[1],n,gap,a?.overlap),
    margin,workTop,innerW,workH,doc.arrangement,doc.seed).map(({photo,slot},i)=>({
      photoId:photo.id,x:slot.x,y:slot.y,width:slot.width,height:slot.height,rotation:0,zIndex:i,
      cropX:0,cropY:0,cropZoom:1,hidden:false,isHero:false,decorSeed:hashString(photo.id),slotIndex:i,
    })) : packJustifiedRows(ordered, aspects, margin, workTop, innerW, workH, gap, 0, 1, doc.arrangement, doc.seed, doc.canvas.photoAspectMode);
  const byId = new Map(ordered.map((p) => [p.id, p]));
  const locations=new Map(cfg.captionMode==='city'?sites(ordered,cfg.atlas).map(p=>[p.id,p.city]):[]);
  const placed = raw.map((it) => {
    const asset = byId.get(it.photoId);
    const city=locations.get(it.photoId);
    const dateStr = asset?.dateTaken ? asset.dateTaken.slice(0, 10).replace(/:/g, '.') : '';
    const camStr = asset?.cameraModel ? asset.cameraModel.replace(' by Leica', ' · Leica').replace('FC8482', 'DJI') : '';
    return {
      ...it,
      isHero: doc.heroIds.includes(it.photoId),
      placardText: [dateStr, cfg.captionMode === 'date' ? '' : cfg.captionMode === 'place' ? cfg.venue :
        cfg.captionMode==='city'?(city?cityName(city,cfg.atlas??{}):''):
        cfg.captionMode==='settings'?[asset?.focalLength,asset?.aperture,asset?.shutterSpeed,asset?.iso&&'ISO '+asset.iso].filter(Boolean).join(' '):
        cfg.captionMode==='gps'?(asset?.gps?[asset.gps.lat,asset.gps.lng].map(n=>n.toFixed(4)+'°').join(' '):''):camStr].filter(Boolean).join('  '),
    };
  });

  if (cfg.spotlightIntensity > 0.05) {
    const lights = cfg.lightCount ?? Math.min(5, Math.max(2, Math.round(innerW / 900)));
    for (let i = 0; i < lights; i++) {
      decorations.push({ kind: 'spotlight', x: margin + ((i + 0.5) / lights) * innerW, y: inset, width: (innerW / lights) * 1.15, height: innerFullH * 0.88, color: '#FFF8E8' });
    }
  }
  // Keep dark map stock readable over the light pools.
  if(map)decorations.push(...decorations.splice(1,1));
  return { placed, decorations, canvasWidth: W, canvasHeight: H };
}

const JP_MONTH_NAMES = [
  '睦月', '如月', '弥生', '卯月', '皐月', '水無月',
  '文月', '葉月', '長月', '神無月', '霜月', '師走',
];
const EN_MONTH_NAMES = [
  'JAN', 'FEB', 'MAR', 'APR', 'MAY', 'JUN',
  'JUL', 'AUG', 'SEP', 'OCT', 'NOV', 'DEC',
];

/** 6. Japanese 12-Month Chronicle Calendar Grid */
function layoutCalendar(
  photos: PhotoAsset[],
  doc: CollageDocument,
  W: number,
  H: number,
  inset: number,
  rng: () => number
): LayoutResult {
  const cfg = doc.calendar;
  const hiddenSet = new Set(doc.hiddenIds);
  const visible = photos.filter((p) => !hiddenSet.has(p.id) && !doc.overrides[p.id]?.hidden);
  const ordered = orderPhotosByArrangement(visible, doc, rng, false);
  const decorations: DecorativeLine[] = [];
  const placed: PlacedPhoto[] = [];

  const margin = inset + cfg.margin * doc.canvas.marginScale;
  const innerW = Math.max(200, W - margin * 2);
  let cursorY = margin;

  if (cfg.showYearHeader) {
    const headerH = Math.max(108, (H - inset * 2) * 0.082);
    decorations.push({
      kind: 'masthead',
      x: margin,
      y: cursorY,
      width: innerW,
      height: headerH,
      label: cfg.yearTitle || '2026 · 十二ヶ月暦',
      sublabel: cfg.subtitle || 'ANNUAL CHRONICLE',
      color: cfg.accentColor,
    });
    cursorY += headerH + Math.max(18, cfg.cellGap * 0.9);
  }

  const availH = Math.max(200, H - cursorY - margin);
  const buckets: PhotoAsset[][] = Array.from({ length: 12 }, () => []);
  for (const p of ordered) {
    const m = Math.max(1, Math.min(12, getPhotoMonth(p)));
    buckets[m - 1].push(p);
  }

  const activeIndices = buckets
    .map((items, idx) => ({ idx, count: items.length }))
    .filter((b) => cfg.showEmptyMonths || b.count > 0);
  const totalCells = activeIndices.length;
  if (totalCells === 0) return { placed, decorations, canvasWidth: W, canvasHeight: H };

  const wideRatio = innerW / Math.max(1, availH);
  let cols = 4;
  let rows = 3;
  if (totalCells === 12) {
    if (wideRatio >= 1.95) { cols = 6; rows = 2; }
    else if (wideRatio <= 0.85) { cols = 3; rows = 4; }
    else { cols = 4; rows = 3; }
  } else {
    cols = Math.max(1, Math.min(totalCells, Math.round(Math.sqrt(totalCells * wideRatio))));
    rows = Math.max(1, Math.ceil(totalCells / cols));
  }

  const cellGap = Math.max(8, Math.min(cfg.cellGap, innerW * 0.04, availH * 0.04));
  const cellW = (innerW - cellGap * (cols - 1)) / cols;
  const cellH = (availH - cellGap * (rows - 1)) / rows;
  const headH = Math.min(Math.max(46, cellH * 0.115), 86);
  const cellPad = Math.max(8, Math.min(20, Math.min(cellW, cellH) * 0.042));

  let slotIdx = 0;
  for (let i = 0; i < totalCells; i++) {
    const mIdx = activeIndices[i].idx;
    const items = buckets[mIdx];
    const r = Math.floor(slotIdx / cols);
    const c = slotIdx % cols;
    const cx = margin + c * (cellW + cellGap);
    const cy = cursorY + r * (cellH + cellGap);

    const monthNum = String(mIdx + 1).padStart(2, '0');
    const cnMonths = ['一月','二月','三月','四月','五月','六月','七月','八月','九月','十月','十一月','十二月'];
    const jp = cfg.showJapaneseMonths ? ` · ${JP_MONTH_NAMES[mIdx]}` : ` · ${cnMonths[mIdx]}`;

    decorations.push({
      kind: 'calendarCell',
      x: cx,
      y: cy,
      width: cellW,
      height: cellH,
      label: monthNum,
      sublabel: `${EN_MONTH_NAMES[mIdx]}${jp}`,
      color: cfg.accentColor,
      stripIndex: mIdx,
      frameCount: items.length,
    });

    if (items.length > 0) {
      const aspects = items.map((p) => getEffectiveAspect(p, doc.canvas.photoAspectMode));
      const boxX = cx + cellPad;
      const boxY = cy + headH + cellPad * 0.45;
      const boxW = Math.max(20, cellW - cellPad * 2);
      const boxH = Math.max(20, cellH - headH - cellPad * 1.45);
      const chunk = packJustifiedRows(
        items,
        aspects,
        boxX,
        boxY,
        boxW,
        boxH,
        cfg.gap,
        placed.length,
        10,
        doc.arrangement,
        doc.seed + mIdx * 31,
        doc.canvas.photoAspectMode
      );
      placed.push(...chunk);
    }
    slotIdx++;
  }

  return { placed, decorations, canvasWidth: W, canvasHeight: H };
}

export function generateLayout(photos: PhotoAsset[], doc: CollageDocument): LayoutResult {
  const { logicalWidth, logicalHeight } = computeCanvasLogicalSize(doc.canvas.aspectWidth, doc.canvas.aspectHeight);
  const inset = getCanvasFrameInset(logicalWidth, logicalHeight, doc.canvasFrame);
  const rng = mulberry32(doc.seed);

  let result!: LayoutResult;
  const wall=doc.styleId==='photowall';
  let reserved=false;
  let blocks:NonNullable<ReturnType<typeof reservePaper>>['blocked']=[];
  const extraMap=!wall&&doc.styleId!=='gallery'&&doc.gallery.showRoute&&sites(photos,doc.gallery.atlas).length>0;
  const reservedMap=extraMap&&(doc.styleId==='standard'||doc.styleId==='film');
  if(reservedMap||(wall&&(doc.photowall.digits||doc.photowall.showRoute))||(doc.styleId==='standard'&&doc.standard.digits)||(doc.styleId==='film'&&doc.film.poster&&doc.film.digits)){
    const cfg=doc.photowall;
    const ordered=orderPhotosByArrangement(photos,doc,mulberry32(doc.seed),false);
    const film=doc.styleId==='film';
    const matrix=!film&&(doc.standard.uniform||doc.standard.tileShape==='circle'||doc.arrangement==='colorRadial');
    const aspect=(p:PhotoAsset)=>matrix?1:getEffectiveAspect(p,film&&doc.film.style==='hasselblad'?'square':doc.canvas.photoAspectMode);
    const ideal=wall?1:ordered.reduce((s,p)=>s+aspect(p),0)/Math.max(1,ordered.length);
    const pad=inset+(film?Math.max(26,Math.min(logicalWidth,logicalHeight)*.022):wall?Math.max(48,(Math.min(logicalWidth,logicalHeight)-2*inset)*.032):doc.standard.padding)*doc.canvas.marginScale;
    const w=logicalWidth-2*pad,h=logicalHeight-2*pad;
    const paper=ordered.length && reservePaper(doc,ordered.length,pad,pad,w,h,!!reservedMap||wall&&!!cfg.showRoute&&!!(sites(ordered,cfg.atlas).length>0),rng,ideal);
    if(paper){
      reserved=true;blocks=paper.blocked;
      const assigned=assignPhotosToSlots(ordered,paper.slots,pad,pad,w,h,doc.arrangement,doc.seed);
      const manual=doc.reservedOrder;
      if(manual?.length===assigned.length){
        const byId=new Map(ordered.map(p=>[p.id,p]));
        if(new Set(manual).size===ordered.length&&manual.every(id=>byId.has(id)))
          assigned.forEach((a,i)=>a.photo=byId.get(manual[i])!);
      }
      if(!wall) fitPaperRows(doc,assigned,aspect,paper.decorations);
      const placed=assigned.map(({photo,slot},i)=>{
        const decorSeed=hashString(photo.id)^doc.seed,random=mulberry32(decorSeed);
        const pick=<T>(items:T[],fallback:T)=>items?.length?items[Math.floor(random()*items.length)]:fallback;
        const short=Math.min(slot.width,slot.height);
        const gap=film?0:Math.min(short*.35,doc.standard.gap);
        const circle=!film&&!wall&&doc.standard.tileShape==='circle';
        const base={photoId:photo.id,x:slot.x,y:slot.y,width:(circle?short:slot.width)-gap,height:(circle?short:slot.height)-gap,
          rotation:0,zIndex:i,cropX:0,cropY:0,cropZoom:1,isHero:false,hidden:false,slotIndex:i,decorSeed:decorSeed>>>0};
        if(!wall)return base;
        const frame=doc.overrides[photo.id]?.frameOverride??pick(cfg.selectedFrames,cfg.frame);
        const twine=cfg.mountMode==='twine';
        const rotation=(random()*2-1)*cfg.rotationJitter*(twine?.66:1);
        const hero=doc.heroIds.includes(photo.id);
        const aspect=frame==='polaroid'&&doc.canvas.photoAspectMode==='native'
          ? cfg.polaroidFormat==='square'?1:cfg.polaroidFormat==='wide'?1.5:.75 : getEffectiveAspect(photo,doc.canvas.photoAspectMode);
        const outer=computeFrameSize(aspect,1,frame,cfg.frameBorderWidth);
        const ratio=Math.max(.5,Math.min(2,outer.width/outer.height));
        const size=Math.sqrt(slot.width*slot.height)*(twine?.81:1.06)*
          (1-.96*cfg.density)*(1+(random()*2-1)*cfg.scaleVariance)*(hero?1.17:1);
        const w0=Math.min(slot.width*1.51,size*Math.sqrt(ratio)),h0=Math.min(slot.height*(twine?.8:1.51),size/Math.sqrt(ratio));
        const box=bounds({width:w0,height:h0,rotation});
        const reg=slot.region;
        const fit=Math.min(1,reg.w/box.w,(twine?.8*slot.height:reg.h)/box.h);
        const dx=box.w*fit*.5,dy=box.h*fit*.5;
        const x=Math.max(reg.x+dx,Math.min(reg.x+reg.w-dx,slot.x+short*(random()-.5)*.12));
        const y=twine?slot.y-slot.height*.34+h0*fit*.5*Math.cos(rotation*Math.PI/180):
            Math.max(reg.y+dy,Math.min(reg.y+reg.h-dy,slot.y+short*(random()-.5)*.12));
        return {...base,x,y,width:w0*fit,height:h0*fit,rotation,isHero:hero,frameOverride:frame,
          fastenerOverride:pick(cfg.selectedFasteners,cfg.fastener),fastenerColorOverride:pick(cfg.selectedWashiColors,cfg.fastenerColor),
          tapeVariant:Math.floor(random()*6)};
      });
      result={placed,decorations:paper.decorations,canvasWidth:logicalWidth,canvasHeight:logicalHeight};
    }
  }
  if(extraMap&&!reservedMap){
    // Keep the editorial column intact. Move its facing map between margins.
    const a=doc.gallery.atlas??{},ratio=a.ratio??2.38,rotation=a.rotation??0;
    const u=bounds({width:ratio,height:1,rotation});
    const wide=logicalWidth>logicalHeight;
    const W=logicalWidth-2*inset,H=logicalHeight-2*inset;
    const h=Math.min(H*(a.size??.31),W*(wide?.45:.9)/u.w,H*(wide?.9:.45)/u.h);
    const gutter=Math.min(W,H)*.024, dw=wide?h*u.w+2*gutter:0,dh=wide?0:h*u.h+2*gutter;
    const first=a.anchor?(wide?a.anchor.x:a.anchor.y)<.5:a.position==='left';
    result=(doc.styleId==='zine'?layoutZine:doc.styleId==='calendar'?layoutCalendar:layoutPostcard)(photos,doc,logicalWidth-dw,logicalHeight-dh,inset,rng);
    if(first)for(const p of [...result.placed,...result.decorations]){p.x+=dw;p.y+=dh}
    const center=(size:number,span:number,pos=.5)=>inset+Math.max(span/2,Math.min(size-span/2,size*pos));
    const x=wide?(first?inset+dw/2:logicalWidth-inset-dw/2):center(W,u.w*h,a.anchor?.x);
    const y=wide?center(H,u.h*h,a.anchor?.y):(first?inset+dh/2:logicalHeight-inset-dh/2);
    result.decorations.push({kind:'atlas',width:h*ratio,height:h,x:x-h*ratio/2,y:y-h/2,rotation});
    result.canvasWidth=logicalWidth;result.canvasHeight=logicalHeight;
    reserved=true;
  }
  if(!reserved) switch (doc.styleId) {
    case 'standard': result = layoutStandard(photos, doc, logicalWidth, logicalHeight, inset, rng); break;
    case 'photowall': result = layoutPhotoWall(photos, doc, logicalWidth, logicalHeight, inset, rng); break;
    case 'film': result = layoutFilm(photos, doc, logicalWidth, logicalHeight, inset, rng); break;
    case 'zine': result = layoutZine(photos, doc, logicalWidth, logicalHeight, inset, rng); break;
    case 'postcard': result = layoutPostcard(photos, doc, logicalWidth, logicalHeight, inset, rng); break;
    case 'gallery': result = layoutGallery(photos, doc, logicalWidth, logicalHeight, inset, rng); break;
    case 'calendar': result = layoutCalendar(photos, doc, logicalWidth, logicalHeight, inset, rng); break;
    default: result = layoutPhotoWall(photos, doc, logicalWidth, logicalHeight, inset, rng); break;
  }

  if(wall&&doc.photowall.ephemera&&photos.length){
    const cfg=doc.photowall,side=Math.min(logicalWidth,logicalHeight)-2*inset;
    const width=side*.068*(cfg.sealScale??1);
    const corners=cfg.sealCorner??'pair';
    const x=inset+(logicalWidth-2*inset-width)*(cfg.sealX??.015);
    const y=inset+(logicalHeight-2*inset-width)*(cfg.sealY??.02);
    for(const corner of corners==='pair'?['tl','br']:[corners]){
      const top=corner[0]==='t';
      result.decorations.push({kind:'ephemera',width,height:width,
        x:corner[1]==='l'?x:logicalWidth-x-width,y:top?y:logicalHeight-y-width,
        label:top?'旅の記憶':'JOURNEY',sublabel:top?'YOHAKU':photos.length+' FRAMES'});
    }
  }

  if(doc.styleId==='film'&&doc.film.style!=='slideMount'&&(doc.film.leader||doc.film.cartridge&&doc.film.cartridge!=='none')){
    const hasCan=!!(doc.film.cartridge&&doc.film.cartridge!=='none');
    const hasLeader=!!doc.film.leader;
    const singleRoll=!!doc.film.singleRoll;
    const canAtStart=singleRoll ? doc.film.canisterPlacement==='start' : doc.film.canisterPlacement!=='end';
    const strips=result.decorations.filter(s=>s.framePositions?.length);
    const frames=new Map(result.placed.map(p=>[Math.round(p.x*10)+':'+Math.round(p.y*10),p]));

    strips.forEach((strip,sIdx)=>{
      const v=strip.orientation==='vertical',length=v?strip.height:strip.width,depth=v?strip.width:strip.height;
      if(length<depth*1.6)return;

      let lead=0,tail=0;
      let capStart:DecorativeLine['rollCapStart']='none';
      let capEnd:DecorativeLine['rollCapEnd']='none';
      const canLen=depth*.94;
      const ldrLen=depth*.78;

      if(singleRoll){
        const isFirst=sIdx===0;
        const isLast=sIdx===strips.length-1;
        if(strips.length===1){
          if(canAtStart){
            if(hasCan){lead=canLen;capStart='canister';}
            if(hasLeader){tail=ldrLen;capEnd='leader';}
          }else{
            if(hasLeader){lead=ldrLen;capStart='leader';}
            if(hasCan){tail=canLen;capEnd='canister';}
          }
        }else if(isFirst){
          if(canAtStart&&hasCan){lead=canLen;capStart='canister';}
          else if(!canAtStart&&hasLeader){lead=ldrLen;capStart='leader';}
        }else if(isLast){
          if(canAtStart&&hasLeader){tail=ldrLen;capEnd='leader';}
          else if(!canAtStart&&hasCan){tail=canLen;capEnd='canister';}
        }
      }else if(canAtStart){
        lead=depth*((hasLeader?.68:0)+(hasCan?.94:0));
        capStart=hasCan&&hasLeader?'both':hasCan?'canister':'leader';
      }else{
        if(hasLeader){lead=ldrLen;capStart='leader';}
        if(hasCan){tail=canLen;capEnd='canister';}
      }

      const totalCap=lead+tail;
      if(totalCap>length*.40){
        const ratio=(length*.40)/totalCap;
        lead*=ratio;tail*=ratio;
      }

      if(lead<=0&&tail<=0)return;
      if(lead>0)strip.leadWidth=lead;
      if(tail>0)strip.tailWidth=tail;
      strip.rollCapStart=capStart;
      strip.rollCapEnd=capEnd;

      const scale=(length-lead-tail)/length;
      for(const f of strip.framePositions!){
        const p=frames.get(Math.round((f.x+f.w/2)*10)+':'+Math.round((f.y+f.h/2)*10));
        if(!p)continue;
        if(v){f.y=strip.y+lead+(f.y-strip.y)*scale;f.h*=scale;p.y=f.y+f.h/2;p.height=f.h}
        else{f.x=strip.x+lead+(f.x-strip.x)*scale;f.w*=scale;p.x=f.x+f.w/2;p.width=f.w}
      }
    });
  }
  const original=result.placed;
  result.placed=applyOverrides(original,doc,wall).map((p,i)=>{
    if(!wall||!reserved||!doc.overrides[p.photoId]||avoids(p,blocks))return p;
    const {x,y,width,height,rotation}=original[i];
    return {...p,x,y,width,height,rotation};
  });
  if(wall){
    const cfg=doc.photowall;
    const byId=new Map(photos.map(p=>[p.id,p]));
    const cities=new Map(cfg.printCity?sites(photos,cfg.atlas).map(p=>[p.id,p.city]):[]);
    for(const item of result.placed){
      if((item.frameOverride??cfg.frame)!=='polaroid'||item.captionOverride)continue;
      const p=byId.get(item.photoId),city=cities.get(item.photoId);
      if(!p)continue;
      const parts=[
        cfg.showDateStamp&&p.dateTaken?.slice(0,10).replace(/:/g,'.'),
        cfg.showCameraStamp&&p.cameraModel?.replace(' by Leica',' · Leica').replace('FC8482','DJI Mini'),
        city&&cityName(city,cfg.atlas??{}),
        cfg.printGPS&&p.gps&&[p.gps.lat,p.gps.lng].map(n=>n.toFixed(4)+'°').join(' '),
        cfg.printSettings&&[p.focalLength,p.aperture,p.shutterSpeed,p.iso&&'ISO '+p.iso].filter(Boolean).join('  '),
        cfg.signature?.trim()
      ].filter(Boolean);
      if(parts.length)item.captionOverride=parts.join('   ·   ');
    }
  }
  result.placed.sort((a, b) => a.zIndex - b.zIndex);
  return result;
}

const CANVAS_PRESET_PX: Record<string, number> = {
  '4k': 4096, '6k': 6144, '8k': 8192, '12k': 12000, '16k': 16000, '24k': 24000,
};

function computeClarityLabel(avgShortEdge: number): string {
  if (avgShortEdge >= 2000) return `典藏 4K (≈${Math.round(avgShortEdge)}p)`;
  if (avgShortEdge >= 1500) return `超清 2K (≈${Math.round(avgShortEdge)}p)`;
  if (avgShortEdge >= 1000) return `全高清 1080p (≈${Math.round(avgShortEdge)}p)`;
  if (avgShortEdge >= 680) return `高清 720p (≈${Math.round(avgShortEdge)}p)`;
  return `紧凑分享 (≈${Math.round(avgShortEdge)}p)`;
}

export function computeExportDimensions(doc: CollageDocument, placed: PlacedPhoto[]): ComputedExportDimensions {
  const { logicalWidth, logicalHeight } = computeCanvasLogicalSize(doc.canvas.aspectWidth, doc.canvas.aspectHeight);
  const longLogical = Math.max(logicalWidth, logicalHeight);
  let medianShort = 280;
  if (placed.length > 0) {
    const shorts = placed.map((p) => Math.min(p.width, p.height)).sort((a, b) => a - b);
    medianShort = Math.max(12, shorts[Math.floor(shorts.length / 2)]);
  }

  let scale: number;
  if (doc.canvas.resolutionMode === 'canvasTarget' || doc.canvas.resolutionTarget === 'custom') {
    const targetPx = doc.canvas.canvasTargetPreset === 'custom' || doc.canvas.resolutionTarget === 'custom'
      ? doc.canvas.customLongEdgePx || 16000
      : CANVAS_PRESET_PX[doc.canvas.canvasTargetPreset] || 12000;
    scale = Math.max(1200, Math.min(100000, Math.round(targetPx))) / longLogical;
  } else {
    const targetShortEdge =
      doc.canvas.resolutionTarget === '720p' ? 720
      : doc.canvas.resolutionTarget === '1080p' ? 1080
      : doc.canvas.resolutionTarget === '1440p' ? 1440
      : doc.canvas.resolutionTarget === '2k' ? 1800
      : 2160;
    scale = Math.max(2400 / longLogical, Math.min(100000 / longLogical, targetShortEdge / medianShort));
  }

  const cw = Math.round(logicalWidth * scale);
  const ch = Math.round(logicalHeight * scale);
  const avgW = placed.length > 0 ? placed.reduce((s, p) => s + p.width, 0) / placed.length : logicalWidth * 0.1;
  const avgH = placed.length > 0 ? placed.reduce((s, p) => s + p.height, 0) / placed.length : logicalHeight * 0.1;
  const avgPW = Math.round(avgW * scale);
  const avgPH = Math.round(avgH * scale);
  const sliceRows = doc.slice.enabled ? Math.max(1, doc.slice.rows) : 1;
  const sliceCols = doc.slice.enabled ? Math.max(1, doc.slice.cols) : 1;
  const sliceW = Math.round(cw / sliceCols);
  const sliceH = Math.round(ch / sliceRows);
  const mp = (cw * ch) / 1_000_000;

  const {hdr:uhdrJpegMB,heic:hdrHeicMB}=stillSizes(mp,.92);
  const sdrPngMB = Math.max(1.2, mp * 1.45);
  const png16MB = Math.max(2.5, mp * 3.1);
  const bigtiffMB = Math.max(2.0, mp * 1.68);
  const [{pq:videoHdrMB,motion:motionJpgEachMB}]=exportSizes([{width:sliceW,height:sliceH}],{
    quality:.92,edge:1920,seconds:doc.liveDurationSec,hdr:doc.tone.hdrEnabled,motionSDR:false,formats:['uhdr-jpeg']
  });

  return {
    canvasWidthPx: cw,
    canvasHeightPx: ch,
    exportScale: scale,
    megapixels: mp,
    avgPhotoWidthPx: avgPW,
    avgPhotoHeightPx: avgPH,
    perSliceWidthPx: sliceW,
    perSliceHeightPx: sliceH,
    qualityTierLabel: computeClarityLabel(Math.min(avgPW, avgPH)),
    exceedsJpegLimit: sliceW > 65000 || sliceH > 65000,
    recommendedGigapixel: Math.max(sliceW, sliceH) > 12000,
    estimatedSizes: { uhdrJpegMB, hdrHeicMB, sdrPngMB, png16MB, bigtiffMB, videoHdrMB, motionJpgEachMB },
  };
}

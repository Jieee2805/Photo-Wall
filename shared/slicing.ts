import type { SliceConfig } from './types';

export interface SliceRect {
  index: number;     // 1-based WeChat Moments order (left->right, top->bottom)
  row: number;       // 0-based
  col: number;       // 0-based
  x: number;         // px
  y: number;         // px
  width: number;     // px
  height: number;    // px
  normX: number;     // 0..1
  normY: number;     // 0..1
  normW: number;     // 0..1
  normH: number;     // 0..1
  label: string;     // "01", "02", ...
}

export function makeEqualCuts(count: number): number[] {
  if (count <= 1) return [];
  const cuts: number[] = [];
  for (let i = 1; i < count; i++) {
    cuts.push(i / count);
  }
  return cuts;
}

export function normalizeCuts(cuts: number[] | undefined, count: number): number[] {
  if (count <= 1) return [];
  if (!cuts || cuts.length !== count - 1) return makeEqualCuts(count);
  const sorted = [...cuts].sort((a, b) => a - b);
  const minGap = Math.min(0.04, 0.4 / count);
  const out: number[] = [];
  let prev = 0;
  for (let i = 0; i < sorted.length; i++) {
    const remaining = sorted.length - i;
    const maxVal = 1 - remaining * minGap;
    const v = Math.max(prev + minGap, Math.min(maxVal, sorted[i]));
    out.push(v);
    prev = v;
  }
  return out;
}

export function computeSlices(
  totalWidth: number,
  totalHeight: number,
  slice: SliceConfig
): SliceRect[] {
  if (!slice.enabled || (slice.rows <= 1 && slice.cols <= 1)) {
    return [
      {
        index: 1,
        row: 0,
        col: 0,
        x: 0,
        y: 0,
        width: Math.round(totalWidth),
        height: Math.round(totalHeight),
        normX: 0,
        normY: 0,
        normW: 1,
        normH: 1,
        label: '01',
      },
    ];
  }

  const rows = Math.max(1, Math.min(12, Math.round(slice.rows)));
  const cols = Math.max(1, Math.min(12, Math.round(slice.cols)));
  const rowCuts = normalizeCuts(slice.rowCuts, rows);
  const colCuts = normalizeCuts(slice.colCuts, cols);
  const overlap = Math.max(0, Math.round(slice.overlapPx || 0));

  const yStops = [0, ...rowCuts, 1];
  const xStops = [0, ...colCuts, 1];

  const totalCount = rows * cols;
  const padWidth = totalCount >= 100 ? 3 : 2;
  const rects: SliceRect[] = [];
  let index = 1;

  for (let r = 0; r < rows; r++) {
    for (let c = 0; c < cols; c++) {
      const ny0 = yStops[r];
      const ny1 = yStops[r + 1];
      const nx0 = xStops[c];
      const nx1 = xStops[c + 1];

      const rawX0 = Math.round(nx0 * totalWidth);
      const rawX1 = Math.round(nx1 * totalWidth);
      const rawY0 = Math.round(ny0 * totalHeight);
      const rawY1 = Math.round(ny1 * totalHeight);

      const x0 = Math.max(0, rawX0 - (c > 0 ? overlap : 0));
      const x1 = Math.min(Math.round(totalWidth), rawX1 + (c < cols - 1 ? overlap : 0));
      const y0 = Math.max(0, rawY0 - (r > 0 ? overlap : 0));
      const y1 = Math.min(Math.round(totalHeight), rawY1 + (r < rows - 1 ? overlap : 0));

      rects.push({
        index,
        row: r,
        col: c,
        x: x0,
        y: y0,
        width: Math.max(1, x1 - x0),
        height: Math.max(1, y1 - y0),
        normX: x0 / totalWidth,
        normY: y0 / totalHeight,
        normW: (x1 - x0) / totalWidth,
        normH: (y1 - y0) / totalHeight,
        label: String(index).padStart(padWidth, '0'),
      });
      index++;
    }
  }
  return rects;
}

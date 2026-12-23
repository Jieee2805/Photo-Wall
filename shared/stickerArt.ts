import { fontCatalog } from '@shared/fontCatalog';
import { press, type Mark } from './press';
import { mulberry32 } from './layoutEngine';
import type { CanvasSticker } from './types';

function faceOf(name?: string) {
  return name && fontCatalog[name] ? (`ps:${fontCatalog[name]}` as const) : undefined;
}

export interface StickerTemplateSpec {
  id: string;
  label: string;
  kind: CanvasSticker['kind'];
  variant: string;
  widthRatio: number;
  heightRatio: number;
  title: string;
  subtitle?: string;
  body?: string;
  paperColor: string;
  inkColor: string;
  accentColor: string;
}

export const STICKER_TEMPLATES: StickerTemplateSpec[] = [
  {
    id: 'verticalPoem',
    label: '竖排题字',
    kind: 'text',
    variant: 'vertical',
    widthRatio: 0.08,
    heightRatio: 0.24,
    title: '岁末拾光',
    subtitle: '2026',
    paperColor: 'transparent',
    inkColor: '#2B2825',
    accentColor: '#A94A38',
  },
  {
    id: 'washiTitle',
    label: '和纸标题卡',
    kind: 'text',
    variant: 'washiCard',
    widthRatio: 0.22,
    heightRatio: 0.095,
    title: '岁末拾光 · 2026',
    subtitle: 'LIGHT, WIND & STILLNESS',
    paperColor: '#FCF9F2',
    inkColor: '#2B2825',
    accentColor: '#4A6274',
  },
  {
    id: 'flightPass',
    label: '登机牌票根',
    kind: 'ticket',
    variant: 'flight',
    widthRatio: 0.23,
    heightRatio: 0.096,
    title: 'SHA  ✈  HKG',
    subtitle: 'BOARDING PASS · FLT 2026',
    body: 'GATE 18 · SEAT 14A · 2026.02',
    paperColor: '#FAF7F0',
    inkColor: '#2B2825',
    accentColor: '#4A6274',
  },
  {
    id: 'filmLabLabel',
    label: '胶卷档案签',
    kind: 'ticket',
    variant: 'filmLabel',
    widthRatio: 0.20,
    heightRatio: 0.105,
    title: 'ROLL 012 · 35MM',
    subtitle: 'PROCESS C-41 · ISO 400',
    body: '2026 ARCHIVE · 36 EXP',
    paperColor: '#F6F1E6',
    inkColor: '#292520',
    accentColor: '#9C5C36',
  },
  {
    id: 'museumTicket',
    label: '展厅入场券',
    kind: 'ticket',
    variant: 'museum',
    widthRatio: 0.21,
    heightRatio: 0.088,
    title: 'YOHAKU GALLERY',
    subtitle: 'ANNUAL EXHIBITION 2026',
    body: 'NO. 0324',
    paperColor: '#FCFBF6',
    inkColor: '#2B2825',
    accentColor: '#8B6B4A',
  },
  {
    id: 'sealMark',
    label: '朱红印章',
    kind: 'stamp',
    variant: 'hanko',
    widthRatio: 0.068,
    heightRatio: 0.068,
    title: '余白',
    subtitle: '印',
    paperColor: 'transparent',
    inkColor: '#B23E2E',
    accentColor: '#B23E2E',
  },
  {
    id: 'postmarkStamp',
    label: '纪念邮戳',
    kind: 'stamp',
    variant: 'airmail',
    widthRatio: 0.125,
    heightRatio: 0.088,
    title: '2026 · 拾光',
    subtitle: 'POSTMARK',
    paperColor: 'transparent',
    inkColor: '#4A5B6B',
    accentColor: '#4A5B6B',
  },
  {
    id: 'gridNote',
    label: '点阵便签',
    kind: 'note',
    variant: 'grid',
    widthRatio: 0.17,
    heightRatio: 0.155,
    title: '旅途随笔',
    body: '这一年走过的山海与晨昏，\n都折进了这一页纸里。',
    subtitle: '2026.12',
    paperColor: '#FCF8EC',
    inkColor: '#332E28',
    accentColor: '#A99678',
  },
];

export function stickerNeedsShadow(st: CanvasSticker): boolean {
  if (st.kind === 'stamp') return false;
  if (st.kind === 'text' && (st.variant === 'plain' || st.variant === 'vertical')) return false;
  return true;
}

/** Builds a clean polygon silhouette with true semicircular top/bottom tear notches at notchX. */
function notchedCardPolygon(w: number, h: number, notchX: number, notchR: number, cornerR: number): number[] {
  const pts: number[] = [];
  const pushArc = (cx: number, cy: number, r: number, a0: number, a1: number, steps: number) => {
    for (let i = 0; i <= steps; i++) {
      const a = a0 + ((a1 - a0) * i) / steps;
      pts.push(cx + r * Math.cos(a), cy + r * Math.sin(a));
    }
  };
  const r = Math.max(0, Math.min(cornerR, w * 0.15, h * 0.25));
  const nr = Math.max(2, Math.min(notchR, h * 0.16, (w - notchX) * 0.35, notchX * 0.35));
  // Top-left corner
  pushArc(r, r, r, Math.PI, Math.PI * 1.5, 4);
  // Top edge into semicircular downward notch
  pushArc(notchX, 0, nr, Math.PI, 0, 12);
  // Top-right corner
  pushArc(w - r, r, r, -Math.PI * 0.5, 0, 4);
  // Bottom-right corner
  pushArc(w - r, h - r, r, 0, Math.PI * 0.5, 4);
  // Bottom edge into semicircular upward notch
  pushArc(notchX, h, nr, 0, -Math.PI, 12);
  // Bottom-left corner
  pushArc(r, h - r, r, Math.PI * 0.5, Math.PI, 4);
  return pts;
}

function drawCrosshair(
  line: (x0: number, y0: number, x1: number, y1: number, ink: string, lw: number, alpha?: number) => void,
  cx: number,
  cy: number,
  arm: number,
  ink: string,
  lw: number,
  alpha: number
) {
  line(cx - arm, cy, cx + arm, cy, ink, lw, alpha);
  line(cx, cy - arm, cx, cy + arm, ink, lw, alpha);
}

function drawTapeAccent(
  box: (x: number, y: number, w: number, h: number, ink: string, alpha?: number, r?: number, stroke?: string) => void,
  line: (x0: number, y0: number, x1: number, y1: number, ink: string, lw: number, alpha?: number) => void,
  x: number,
  y: number,
  w: number,
  h: number,
  accent: string,
  alpha: number
) {
  box(x, y, w, h, accent, 0.52 * alpha, 1);
  // Subtle translucent fiber highlight sheen
  for (let i = 1; i <= 5; i++) {
    const sx = x + (w * i) / 6;
    line(sx, y + h * 0.08, sx - h * 0.25, y + h * 0.92, '#FFFFFF', Math.max(0.5, h * 0.08), 0.22 * alpha);
  }
  line(x, y, x + w, y, '#FFFFFF', Math.max(0.5, h * 0.06), 0.36 * alpha);
  line(x, y + h, x + w, y + h, '#4A3A28', Math.max(0.5, h * 0.05), 0.16 * alpha);
}

/**
 * Pure shared vector IR generator for freeform canvas stickers, tickets, stamps & editorial cards.
 * Identical output on Browser Canvas 2D and native Swift CoreGraphics (30K print sharpness).
 */
export function stickerArt(st: CanvasSticker): Mark[] {
  const { art, box, line, type } = press();
  const w = st.width;
  const h = st.height;
  const s = Math.min(w, h);
  const paper = st.paperColor || '#FCF9F2';
  const ink = st.inkColor || '#2B2825';
  const accent = st.accentColor || '#4A6274';
  const face = faceOf(st.fontFamily) ?? 'serif';
  const alpha = st.opacity ?? 1;

  const polygon = (points: number[], fill: string, polyAlpha = 1) => {
    art.push({ kind: 'polygon', x: 0, y: 0, w, h, ink: fill, alpha: polyAlpha, points });
  };

  if (st.kind === 'text') {
    if (st.variant === 'washiCard' || st.variant === 'vellum') {
      const isVellum = st.variant === 'vellum';
      box(0, 0, w, h, paper, (isVellum ? 0.68 : 0.97) * alpha, s * 0.025);
      // Crisp recessed inner hairline frame with corner crosshairs
      const ins = s * 0.085;
      const lw = Math.max(0.55, s * 0.011);
      line(ins, ins, w - ins, ins, accent, lw, (isVellum ? 0.38 : 0.42) * alpha);
      line(ins, h - ins, w - ins, h - ins, accent, lw, (isVellum ? 0.38 : 0.42) * alpha);
      line(ins, ins, ins, h - ins, accent, lw, 0.18 * alpha);
      line(w - ins, ins, w - ins, h - ins, accent, lw, 0.18 * alpha);
      const arm = s * 0.042;
      drawCrosshair(line, ins, ins, arm, accent, lw, 0.52 * alpha);
      drawCrosshair(line, w - ins, ins, arm, accent, lw, 0.52 * alpha);
      drawCrosshair(line, ins, h - ins, arm, accent, lw, 0.52 * alpha);
      drawCrosshair(line, w - ins, h - ins, arm, accent, lw, 0.52 * alpha);
      if (isVellum) {
        drawTapeAccent(box, line, w * 0.38, -h * 0.055, w * 0.24, h * 0.12, '#E8E0D0', alpha);
      }
      type(st.title || '岁末拾光 · 2026', w * 0.5, st.subtitle ? h * 0.42 : h * 0.5, w * 0.80, s * 0.27, ink, face, alpha);
      if (st.subtitle) {
        type(st.subtitle, w * 0.5, h * 0.72, w * 0.78, s * 0.11, accent, 'mono', 0.84 * alpha);
      }
    } else if (st.variant === 'vertical') {
      const chars = Array.from(st.title || '余白');
      const count = Math.max(1, chars.length);
      const fs = Math.min(w * 0.52, (h * 0.68) / count);
      const startY = h * 0.44 - ((count - 1) * fs * 1.18) * 0.5;
      // Delicate vertical hairline margin rule
      line(w * 0.26, h * 0.12, w * 0.26, h * 0.78, accent, Math.max(0.6, w * 0.012), 0.34 * alpha);
      chars.forEach((ch, idx) => {
        type(ch, w * 0.56, startY + idx * fs * 1.18, w * 0.74, fs, ink, face, alpha);
      });
      if (st.subtitle) {
        const sf = Math.max(7, fs * 0.26);
        type(st.subtitle, w * 0.18, h * 0.89, w * 0.34, sf, accent, 'mono', 0.84 * alpha);
      }
      const sealY = Math.min(h - w * 0.22, startY + (count - 0.25) * fs * 1.18);
      box(w * 0.49, sealY, w * 0.14, w * 0.14, accent, 0.90 * alpha, w * 0.02);
    } else {
      type(st.title || '岁末拾光', w * 0.5, st.subtitle ? h * 0.4 : h * 0.5, w * 0.94, Math.min(h * 0.44, w * 0.17), ink, face, alpha);
      if (st.subtitle) {
        line(w * 0.32, h * 0.62, w * 0.68, h * 0.62, accent, Math.max(0.6, s * 0.012), 0.36 * alpha);
        type(st.subtitle, w * 0.5, h * 0.78, w * 0.88, Math.min(h * 0.19, w * 0.075), accent, 'mono', 0.84 * alpha);
      }
    }
    return art;
  }

  if (st.kind === 'ticket') {
    const tearX = w * 0.735;
    const lw = Math.max(0.55, s * 0.011);

    if (st.variant === 'filmLabel' || st.variant === 'shinkansen') {
      // Archival 35mm darkroom sleeve label (replaces legacy Shinkansen ticket cleanly)
      box(0, 0, w, h, paper, 0.98 * alpha, s * 0.025);
      const ins = s * 0.06;
      // Technical outer hairline border + top warm header bar
      line(ins, ins, w - ins, ins, ink, lw, 0.42 * alpha);
      line(ins, h - ins, w - ins, h - ins, ink, lw, 0.42 * alpha);
      line(ins, ins, ins, h - ins, ink, lw, 0.42 * alpha);
      line(w - ins, ins, w - ins, h - ins, ink, lw, 0.42 * alpha);
      // Thin technical registration crosshairs at inner corners
      const arm = s * 0.036;
      drawCrosshair(line, ins, ins, arm, ink, lw * 0.9, 0.52 * alpha);
      drawCrosshair(line, w - ins, ins, arm, ink, lw * 0.9, 0.52 * alpha);
      drawCrosshair(line, ins, h - ins, arm, ink, lw * 0.9, 0.52 * alpha);
      drawCrosshair(line, w - ins, h - ins, arm, ink, lw * 0.9, 0.52 * alpha);
      // Left index color swatch strip + header divider
      box(ins + s * 0.035, ins + s * 0.035, s * 0.055, h - (ins + s * 0.035) * 2, accent, 0.92 * alpha, 1);
      const contentX = ins + s * 0.13;
      const contentW = w - contentX - ins - s * 0.04;
      const midX = contentX + contentW * 0.5;
      line(contentX, h * 0.29, w - ins - s * 0.04, h * 0.29, ink, lw * 0.85, 0.26 * alpha);
      line(contentX, h * 0.69, w - ins - s * 0.04, h * 0.69, ink, lw * 0.85, 0.26 * alpha);
      // Three clean horizontal archival metadata lanes
      type(st.subtitle || 'PROCESS C-41 · ISO 400', midX, h * 0.19, contentW * 0.96, h * 0.088, accent, 'mono', 0.92 * alpha);
      type(st.title || 'ROLL 012 · 35MM', midX, h * 0.495, contentW * 0.96, h * 0.21, ink, 'sans', alpha);
      // Bottom divided spec row
      const col1 = contentX + contentW * 0.62;
      line(col1, h * 0.72, col1, h - ins - s * 0.04, ink, lw * 0.75, 0.22 * alpha);
      type(st.body || '2026 ARCHIVE · 36 EXP', contentX + (col1 - contentX) * 0.5, h * 0.815, (col1 - contentX) * 0.92, h * 0.082, ink, 'mono', 0.76 * alpha);
      type('ARCHIVE', col1 + (w - ins - s * 0.04 - col1) * 0.5, h * 0.815, (w - ins - s * 0.04 - col1) * 0.92, h * 0.078, accent, 'mono', 0.88 * alpha);
    } else if (st.variant === 'museum') {
      const notchR = h * 0.115;
      const pts = notchedCardPolygon(w, h, tearX, notchR, s * 0.025);
      polygon(pts, paper, 0.99 * alpha);
      // Double gallery hairline frame (broken cleanly around semicircular notches)
      const ins = s * 0.068;
      line(ins, ins, tearX - notchR - s * 0.04, ins, ink, lw, 0.34 * alpha);
      line(tearX + notchR + s * 0.04, ins, w - ins, ins, ink, lw, 0.34 * alpha);
      line(ins, h - ins, tearX - notchR - s * 0.04, h - ins, ink, lw, 0.34 * alpha);
      line(tearX + notchR + s * 0.04, h - ins, w - ins, h - ins, ink, lw, 0.34 * alpha);
      line(ins, ins, ins, h - ins, ink, lw, 0.34 * alpha);
      line(w - ins, ins, w - ins, h - ins, ink, lw, 0.34 * alpha);
      // Inner subtle gold accent rule inside left body
      const ins2 = ins + s * 0.032;
      line(ins2, ins2, tearX - notchR - s * 0.07, ins2, accent, lw * 0.75, 0.32 * alpha);
      line(ins2, h - ins2, tearX - notchR - s * 0.07, h - ins2, accent, lw * 0.75, 0.32 * alpha);
      // Dotted micro-perforation strictly between semicircular notches
      for (let y = notchR + h * 0.045; y < h - notchR - h * 0.04; y += h * 0.078) {
        line(tearX, y, tearX, Math.min(h - notchR - h * 0.03, y + h * 0.036), accent, lw, 0.45 * alpha);
      }
      // Left exhibition body
      type(st.title || 'YOHAKU GALLERY', tearX * 0.50, h * 0.40, tearX * 0.80, h * 0.175, ink, face, alpha);
      line(tearX * 0.24, h * 0.555, tearX * 0.76, h * 0.555, accent, lw * 0.8, 0.36 * alpha);
      type(st.subtitle || 'ANNUAL EXHIBITION 2026', tearX * 0.50, h * 0.68, tearX * 0.80, h * 0.08, accent, 'mono', 0.84 * alpha);
      // Right stub
      const stubCx = (tearX + w) * 0.50;
      type('ADMIT', stubCx, h * 0.31, (w - tearX) * 0.76, h * 0.092, accent, 'mono', 0.9 * alpha);
      type('ONE', stubCx, h * 0.50, (w - tearX) * 0.76, h * 0.155, ink, 'boldMincho', alpha);
      type(st.body || 'NO. 0324', stubCx, h * 0.72, (w - tearX) * 0.68, h * 0.072, ink, 'mono', 0.72 * alpha);
    } else {
      // Boarding pass ('flight') with true semicircular notches & crisp multi-field editorial layout
      const notchR = h * 0.115;
      const pts = notchedCardPolygon(w, h, tearX, notchR, s * 0.048);
      polygon(pts, paper, 0.99 * alpha);
      // Crisp top slate header band clipped visually inside top edge away from notch
      const headerH = h * 0.255;
      box(0, 0, tearX - notchR * 0.92, headerH, accent, 0.94 * alpha, s * 0.02);
      box(tearX + notchR * 0.92, 0, w - (tearX + notchR * 0.92), headerH, accent, 0.94 * alpha, s * 0.02);
      type(st.subtitle || 'BOARDING PASS', (tearX - notchR) * 0.50, headerH * 0.52, (tearX - notchR) * 0.84, h * 0.09, '#FAF8F3', 'mono', alpha);
      type('CLASS · J', (tearX + notchR + w) * 0.50, headerH * 0.52, (w - tearX - notchR) * 0.76, h * 0.08, '#FAF8F3', 'mono', 0.88 * alpha);
      // Fine bottom rule & outer hairline definition
      line(s * 0.06, h - s * 0.055, tearX - notchR - s * 0.05, h - s * 0.055, accent, lw * 0.8, 0.25 * alpha);
      // Perforated tear line between semicircular notches
      for (let y = notchR + h * 0.045; y < h - notchR - h * 0.04; y += h * 0.078) {
        line(tearX, y, tearX, Math.min(h - notchR - h * 0.03, y + h * 0.036), ink, lw, 0.30 * alpha);
      }
      // Route headline + subtle metadata row
      type(st.title || 'SHA  ✈  HKG', tearX * 0.50, h * 0.51, tearX * 0.84, h * 0.23, ink, 'sans', alpha);
      line(s * 0.12, h * 0.675, tearX - s * 0.12, h * 0.675, ink, lw * 0.7, 0.16 * alpha);
      if (st.body) type(st.body, tearX * 0.50, h * 0.79, tearX * 0.82, h * 0.082, accent, 'mono', 0.86 * alpha);
      // Precision variable-width barcode on right stub
      const bw = w - tearX - s * 0.20;
      const bx0 = tearX + s * 0.10;
      const rng = mulberry32(8191);
      const barCount = 19;
      for (let i = 0; i < barCount; i++) {
        const x = bx0 + (i / barCount) * bw;
        const barW = (bw / barCount) * (i === 0 || i === barCount - 1 ? 0.65 : 0.34 + rng() * 0.42);
        if (i === 0 || i === barCount - 1 || rng() > 0.22) {
          box(x, h * 0.37, barW, h * 0.42, ink, 0.84 * alpha);
        }
      }
      type('026 · 0324', (tearX + w) * 0.50, h * 0.85, (w - tearX) * 0.78, h * 0.068, ink, 'mono', 0.66 * alpha);
    }
    return art;
  }

  if (st.kind === 'stamp') {
    if (st.variant === 'hanko') {
      const side = Math.min(w, h);
      const x0 = (w - side) * 0.5;
      const y0 = (h - side) * 0.5;
      const bw = Math.max(1.4, side * 0.058);
      // Clean continuous hand-carved vermilion seal border (transparent interior — works on dark or light surfaces!)
      const hbw = bw * 0.5;
      line(x0, y0 + hbw, x0 + side, y0 + hbw, ink, bw, 0.92 * alpha);
      line(x0, y0 + side - hbw, x0 + side, y0 + side - hbw, ink, bw, 0.88 * alpha);
      line(x0 + hbw, y0, x0 + hbw, y0 + side, ink, bw, 0.90 * alpha);
      line(x0 + side - hbw, y0, x0 + side - hbw, y0 + side, ink, bw, 0.89 * alpha);
      // Subtle recessed inner hairline framing the seal characters
      const ih = bw * 1.45;
      const ilw = Math.max(0.5, side * 0.01);
      line(x0 + ih, y0 + ih, x0 + side - ih, y0 + ih, ink, ilw, 0.34 * alpha);
      line(x0 + ih, y0 + side - ih, x0 + side - ih, y0 + side - ih, ink, ilw, 0.34 * alpha);
      line(x0 + ih, y0 + ih, x0 + ih, y0 + side - ih, ink, ilw, 0.34 * alpha);
      line(x0 + side - ih, y0 + ih, x0 + side - ih, y0 + side - ih, ink, ilw, 0.34 * alpha);
      const chars = Array.from(st.title || '余白').slice(0, 4);
      if (chars.length <= 2) {
        chars.forEach((ch, idx) => {
          type(ch, w * 0.5, y0 + side * (chars.length === 1 ? 0.52 : idx === 0 ? 0.32 : 0.70), side * 0.72, side * 0.36, ink, 'boldMincho', 0.92 * alpha);
        });
      } else {
        chars.forEach((ch, idx) => {
          const cx = x0 + side * (idx < 2 ? 0.69 : 0.31);
          const cy = y0 + side * (idx % 2 === 0 ? 0.31 : 0.69);
          type(ch, cx, cy, side * 0.36, side * 0.32, ink, 'boldMincho', 0.92 * alpha);
        });
      }
    } else if (st.variant === 'filmDate') {
      box(0, 0, w, h, '#1A1715', 0.90 * alpha, s * 0.04);
      type(st.title || "'26 12 23", w * 0.5, h * 0.5, w * 0.88, h * 0.42, '#FF9642', 'mono', 0.96 * alpha);
    } else {
      // Double concentric broken-ink postmark + authentic sinusoidal cancel waves!
      const cx = w * 0.62;
      const cy = h * 0.50;
      const r = Math.min(w * 0.31, h * 0.43);
      const rng = mulberry32(4059);
      for (const [rad, lwMul] of [[r, 0.048], [r * 0.81, 0.022]] as const) {
        for (let i = 0; i < 64; i++) {
          const a = (i * Math.PI) / 32;
          const b = a + 0.102;
          line(
            cx + rad * Math.cos(a), cy + rad * Math.sin(a),
            cx + rad * Math.cos(b), cy + rad * Math.sin(b),
            ink, Math.max(0.65, r * lwMul), (0.45 + rng() * 0.42) * alpha
          );
        }
      }
      // Radial subtle tick marks between outer and inner ring
      for (let i = 0; i < 24; i++) {
        const a = (i * Math.PI) / 12;
        if (Math.abs(Math.sin(a)) < 0.36) continue;
        line(cx + r * 0.83 * Math.cos(a), cy + r * 0.83 * Math.sin(a), cx + r * 0.94 * Math.cos(a), cy + r * 0.94 * Math.sin(a), ink, Math.max(0.45, r * 0.015), 0.42 * alpha);
      }
      for (const k of [-1, 1]) {
        line(cx - r * 0.72, cy + k * r * 0.25, cx + r * 0.72, cy + k * r * 0.25, ink, Math.max(0.6, r * 0.03), 0.72 * alpha);
      }
      type(st.subtitle || 'POSTMARK', cx, cy - r * 0.48, r * 1.12, r * 0.19, ink, 'mono', 0.84 * alpha);
      type(st.title || '2026 · 拾光', cx, cy + r * 0.01, r * 1.46, r * 0.27, ink, 'sans', 0.90 * alpha);
      type('ARCHIVE', cx, cy + r * 0.49, r * 0.95, r * 0.15, ink, 'mono', 0.72 * alpha);
      // Smooth sinusoidal postal cancellation wave lines on left
      const waveStart = w * 0.04;
      const waveEnd = cx - r * 1.08;
      const waveSpan = Math.max(4, waveEnd - waveStart);
      const waveAmp = r * 0.085;
      const waveSteps = 22;
      for (const row of [-1, 0, 1]) {
        const baseY = cy + row * r * 0.28;
        for (let i = 0; i < waveSteps; i++) {
          const t0 = i / waveSteps;
          const t1 = (i + 1) / waveSteps;
          const x0 = waveStart + waveSpan * t0;
          const x1 = waveStart + waveSpan * t1;
          const y0 = baseY + Math.sin(t0 * Math.PI * 5 + row * 0.4) * waveAmp;
          const y1 = baseY + Math.sin(t1 * Math.PI * 5 + row * 0.4) * waveAmp;
          line(x0, y0, x1, y1, ink, Math.max(0.65, r * 0.036), 0.56 * alpha);
        }
      }
    }
    return art;
  }

  if (st.kind === 'note') {
    box(0, 0, w, h, paper, 0.98 * alpha, s * 0.02);
    // Subtle inner cotton highlight edge
    const lw = Math.max(0.5, s * 0.008);
    line(0, lw, w, lw, '#FFFFFF', lw * 1.4, 0.70 * alpha);
    line(0, h - lw, w, h - lw, '#CFC2AC', lw * 1.4, 0.45 * alpha);

    if (st.variant === 'grid') {
      // Architectural micro dot-grid paper (refined low-alpha dots instead of heavy coarse bars)
      const step = Math.max(8, s * 0.11);
      const dotR = Math.max(0.9, s * 0.011);
      for (let y = step; y < h - step * 0.4; y += step) {
        for (let x = step; x < w - step * 0.4; x += step) {
          box(x - dotR * 0.5, y - dotR * 0.5, dotR, dotR, accent, 0.30 * alpha, dotR * 0.5);
        }
      }
      // Header hairline rule & delicate semi-translucent washi strip holding top
      line(w * 0.10, h * 0.28, w * 0.90, h * 0.28, accent, lw, 0.32 * alpha);
      drawTapeAccent(box, line, w * 0.33, -h * 0.048, w * 0.34, h * 0.105, accent, alpha);
    } else if (st.variant === 'lined') {
      const startY = h * 0.33;
      const gap = Math.max(8, h * 0.135);
      line(w * 0.09, h * 0.27, w * 0.91, h * 0.27, accent, lw * 1.1, 0.38 * alpha);
      for (let y = startY; y < h - gap * 0.65; y += gap) {
        line(w * 0.09, y, w * 0.91, y, accent, lw, 0.26 * alpha);
      }
      drawTapeAccent(box, line, w * 0.36, -h * 0.042, w * 0.28, h * 0.095, '#E4D8C4', alpha);
    } else {
      const ins = s * 0.07;
      line(ins, ins, w - ins, ins, accent, lw, 0.22 * alpha);
      line(ins, h - ins, w - ins, h - ins, accent, lw, 0.22 * alpha);
    }
    type(st.title || '旅途随笔', w * 0.5, h * 0.195, w * 0.80, s * 0.102, ink, face, alpha);
    const lines = (st.body || '').split('\n').filter(Boolean);
    lines.forEach((ln, i) => {
      type(ln, w * 0.5, h * (0.43 + i * 0.165), w * 0.82, s * 0.072, ink, face, 0.84 * alpha);
    });
    if (st.subtitle) {
      type(st.subtitle, w * 0.80, h * 0.885, w * 0.32, s * 0.056, accent, 'mono', 0.80 * alpha);
    }
    return art;
  }

  // 'tag'
  box(0, 0, w, h, paper, 0.96 * alpha, st.variant === 'pill' ? h * 0.5 : s * 0.10);
  if (st.variant !== 'pill') {
    const ins = s * 0.08;
    line(ins, ins, w - ins, ins, accent, Math.max(0.5, s * 0.015), 0.35 * alpha);
    line(ins, h - ins, w - ins, h - ins, accent, Math.max(0.5, s * 0.015), 0.35 * alpha);
  }
  type(st.title || '2026', w * 0.5, h * 0.5, w * 0.82, h * 0.40, ink, 'mono', alpha);
  return art;
}

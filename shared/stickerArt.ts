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
    title: '旅の記憶 · 2026',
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
    widthRatio: 0.22,
    heightRatio: 0.095,
    title: 'PVG  ✈  CTS',
    subtitle: 'BOARDING PASS · NH972',
    body: 'SEAT 14A · 2026.02',
    paperColor: '#FAF7F0',
    inkColor: '#2B2825',
    accentColor: '#4A6274',
  },
  {
    id: 'shinkansen',
    label: '新干线车票',
    kind: 'ticket',
    variant: 'shinkansen',
    widthRatio: 0.19,
    heightRatio: 0.10,
    title: '京都 ▸ 東京',
    subtitle: 'NOZOMI · 自由席',
    body: '2026.04.12  ¥13,320',
    paperColor: '#E9F2EC',
    inkColor: '#22362C',
    accentColor: '#3E6F57',
  },
  {
    id: 'museumTicket',
    label: '展厅入场券',
    kind: 'ticket',
    variant: 'museum',
    widthRatio: 0.20,
    heightRatio: 0.088,
    title: 'YOHAKU GALLERY',
    subtitle: 'ADMIT ONE · NO. 0324',
    body: 'ANNUAL EXHIBITION 2026',
    paperColor: '#FCFBF6',
    inkColor: '#2B2825',
    accentColor: '#8B6B4A',
  },
  {
    id: 'hankoSeal',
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
    id: 'airmailStamp',
    label: '航空邮戳',
    kind: 'stamp',
    variant: 'airmail',
    widthRatio: 0.11,
    heightRatio: 0.09,
    title: '2026 · 旅',
    subtitle: 'AIR MAIL',
    paperColor: 'transparent',
    inkColor: '#4A5B6B',
    accentColor: '#4A5B6B',
  },
  {
    id: 'gridNote',
    label: '方格便签',
    kind: 'note',
    variant: 'grid',
    widthRatio: 0.16,
    heightRatio: 0.15,
    title: '旅途随笔',
    body: '这一年走过的山海与晨昏，\n都折进了这一页纸里。',
    subtitle: '2026.12',
    paperColor: '#FCF8EC',
    inkColor: '#332E28',
    accentColor: '#C5B494',
  },
];

export function stickerNeedsShadow(st: CanvasSticker): boolean {
  if (st.kind === 'stamp') return false;
  if (st.kind === 'text' && (st.variant === 'plain' || st.variant === 'vertical')) return false;
  return true;
}

/**
 * Pure shared vector IR generator for freeform canvas stickers, tickets, stamps & text blocks.
 * Identical output on Browser Canvas 2D and native Swift CoreGraphics (30K print sharpness!).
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

  const pushAll = (items: Mark[]) => items;

  if (st.kind === 'text') {
    if (st.variant === 'washiCard' || st.variant === 'vellum') {
      const isVellum = st.variant === 'vellum';
      box(0, 0, w, h, paper, isVellum ? 0.72 * alpha : 0.96 * alpha, s * 0.03);
      line(s * 0.08, s * 0.08, w - s * 0.08, s * 0.08, accent, Math.max(0.8, s * 0.015), 0.35 * alpha);
      line(s * 0.08, h - s * 0.08, w - s * 0.08, h - s * 0.08, accent, Math.max(0.8, s * 0.015), 0.35 * alpha);
      type(st.title || '旅の記憶', w * 0.5, st.subtitle ? h * 0.42 : h * 0.5, w * 0.86, s * 0.29, ink, face, alpha);
      if (st.subtitle) {
        type(st.subtitle, w * 0.5, h * 0.72, w * 0.82, s * 0.125, accent, 'mono', 0.85 * alpha);
      }
    } else if (st.variant === 'vertical') {
      // Authentic vertical Japanese Kanji/Hanzi column layout
      const chars = Array.from(st.title || '余白');
      const count = Math.max(1, chars.length);
      const fs = Math.min(w * 0.56, (h * 0.68) / count);
      const startY = h * 0.44 - ((count - 1) * fs * 1.18) * 0.5;
      chars.forEach((ch, idx) => {
        type(ch, w * 0.54, startY + idx * fs * 1.18, w * 0.78, fs, ink, face, alpha);
      });
      if (st.subtitle) {
        const sf = Math.max(8, fs * 0.28);
        type(st.subtitle, w * 0.14, h * 0.90, w * 0.34, sf, accent, 'mono', 0.85 * alpha);
      }
      // Subtle vertical cinnabar accent dot / seal bar
      const sealY = Math.min(h - w * 0.22, startY + (count - 0.32) * fs * 1.18);
      box(w * 0.46, sealY, w * 0.16, w * 0.16, accent, 0.92 * alpha, w * 0.03);
    } else {
      type(st.title || '岁末拾光', w * 0.5, st.subtitle ? h * 0.4 : h * 0.5, w * 0.94, Math.min(h * 0.46, w * 0.18), ink, face, alpha);
      if (st.subtitle) {
        type(st.subtitle, w * 0.5, h * 0.76, w * 0.9, Math.min(h * 0.20, w * 0.08), accent, 'mono', 0.82 * alpha);
      }
    }
    return pushAll(art);
  }

  if (st.kind === 'ticket') {
    const tearX = w * 0.74;
    if (st.variant === 'shinkansen') {
      box(0, 0, w, h, paper, 0.98 * alpha, s * 0.04);
      // Security hairline border & top Shinkansen stripe
      for (const d of [s * 0.045, h - s * 0.045]) line(s * 0.045, d, w - s * 0.045, d, accent, Math.max(0.8, s * 0.015), 0.48 * alpha);
      for (const x of [s * 0.045, w - s * 0.045]) line(x, s * 0.045, x, h - s * 0.045, accent, Math.max(0.8, s * 0.015), 0.48 * alpha);
      box(s * 0.045, s * 0.045, w - s * 0.09, h * 0.18, accent, 0.88 * alpha, s * 0.02);
      type(st.subtitle || 'NOZOMI · SHINKANSEN', w * 0.5, h * 0.135, w * 0.82, h * 0.085, '#FAF8F3', 'mono', alpha);
      type(st.title || '京都 ▸ 東京', w * 0.5, h * 0.50, w * 0.84, h * 0.23, ink, face, alpha);
      if (st.body) type(st.body, w * 0.5, h * 0.79, w * 0.82, h * 0.095, accent, 'mono', 0.84 * alpha);
    } else if (st.variant === 'museum') {
      box(0, 0, w, h, paper, 0.98 * alpha, s * 0.02);
      // Minimalist gallery double hairline frame + stub perforation
      const ins = s * 0.06;
      for (const y of [ins, h - ins]) line(ins, y, w - ins, y, ink, Math.max(0.7, s * 0.01), 0.35 * alpha);
      for (const x of [ins, w - ins]) line(x, ins, x, h - ins, ink, Math.max(0.7, s * 0.01), 0.35 * alpha);
      for (let y = ins * 1.4; y < h - ins * 1.4; y += h * 0.095) {
        line(tearX, y, tearX, Math.min(h - ins * 1.4, y + h * 0.048), accent, Math.max(0.7, s * 0.01), 0.45 * alpha);
      }
      type(st.title || 'YOHAKU GALLERY', tearX * 0.52, h * 0.40, tearX * 0.84, h * 0.18, ink, face, alpha);
      type(st.body || 'ANNUAL EXHIBITION', tearX * 0.52, h * 0.67, tearX * 0.82, h * 0.085, accent, 'mono', 0.78 * alpha);
      type('ADMIT', (tearX + w) * 0.5, h * 0.38, (w - tearX) * 0.78, h * 0.11, accent, 'mono', alpha);
      type('ONE', (tearX + w) * 0.5, h * 0.58, (w - tearX) * 0.78, h * 0.14, ink, 'boldMincho', alpha);
    } else {
      // Boarding pass ('flight')
      box(0, 0, w, h, paper, 0.98 * alpha, s * 0.06);
      box(0, 0, w, h * 0.25, accent, 0.94 * alpha, s * 0.04);
      type(st.subtitle || 'BOARDING PASS', w * 0.38, h * 0.125, w * 0.66, h * 0.095, '#FAF8F3', 'mono', alpha);
      // Perforated tear line
      for (let y = h * 0.30; y < h * 0.92; y += h * 0.085) {
        line(tearX, y, tearX, Math.min(h * 0.92, y + h * 0.045), ink, Math.max(0.7, s * 0.012), 0.28 * alpha);
      }
      // Route headline
      type(st.title || 'PVG  ✈  CTS', tearX * 0.51, h * 0.52, tearX * 0.88, h * 0.23, ink, 'sans', alpha);
      if (st.body) type(st.body, tearX * 0.51, h * 0.79, tearX * 0.86, h * 0.09, accent, 'mono', 0.82 * alpha);
      // Barcode stub on the right
      const bw = w - tearX - s * 0.16;
      const bx0 = tearX + s * 0.08;
      const rng = mulberry32(8191);
      for (let i = 0; i < 16; i++) {
        const x = bx0 + (i / 16) * bw;
        const barW = (bw / 16) * (0.38 + rng() * 0.38);
        if (rng() > 0.22) box(x, h * 0.35, barW, h * 0.44, ink, 0.82 * alpha);
      }
    }
    return pushAll(art);
  }

  if (st.kind === 'stamp') {
    if (st.variant === 'hanko') {
      const side = Math.min(w, h);
      const x0 = (w - side) * 0.5;
      const y0 = (h - side) * 0.5;
      const bw = Math.max(1.5, side * 0.068);
      // Broken vermilion border imitating hand-carved stone seal
      for (const y of [y0 + bw * 0.5, y0 + side - bw * 0.5]) line(x0, y, x0 + side, y, ink, bw, 0.9 * alpha);
      for (const x of [x0 + bw * 0.5, x0 + side - bw * 0.5]) line(x, y0, x, y0 + side, ink, bw, 0.9 * alpha);
      const chars = Array.from(st.title || '余白').slice(0, 4);
      if (chars.length <= 2) {
        chars.forEach((ch, idx) => {
          type(ch, w * 0.5, y0 + side * (chars.length === 1 ? 0.52 : idx === 0 ? 0.32 : 0.70), side * 0.74, side * 0.36, ink, 'boldMincho', 0.92 * alpha);
        });
      } else {
        // Classic 2x2 Hanko grid read right-to-left
        chars.forEach((ch, idx) => {
          const cx = x0 + side * (idx < 2 ? 0.69 : 0.31);
          const cy = y0 + side * (idx % 2 === 0 ? 0.31 : 0.69);
          type(ch, cx, cy, side * 0.36, side * 0.32, ink, 'boldMincho', 0.92 * alpha);
        });
      }
    } else if (st.variant === 'filmDate') {
      box(0, 0, w, h, '#1C1917', 0.88 * alpha, s * 0.04);
      type(st.title || "'26 12 23", w * 0.5, h * 0.5, w * 0.88, h * 0.42, '#FF9947', 'mono', 0.96 * alpha);
    } else {
      // Broken-ink circular airmail postmark + wavy cancel lines
      const cx = w * 0.58;
      const cy = h * 0.5;
      const r = Math.min(w * 0.34, h * 0.44);
      const rng = mulberry32(4059);
      for (const rad of [r, r * 0.82]) {
        for (let i = 0; i < 48; i++) {
          const a = (i * Math.PI) / 24;
          const b = a + 0.135;
          line(cx + rad * Math.cos(a), cy + rad * Math.sin(a), cx + rad * Math.cos(b), cy + rad * Math.sin(b), ink, Math.max(0.8, r * 0.05), (0.42 + rng() * 0.40) * alpha);
        }
      }
      for (const k of [-1, 1]) line(cx - r * 0.72, cy + k * r * 0.28, cx + r * 0.72, cy + k * r * 0.28, ink, Math.max(0.6, r * 0.032), 0.7 * alpha);
      type(st.subtitle || 'AIR MAIL', cx, cy - r * 0.48, r * 1.1, r * 0.20, ink, 'mono', 0.85 * alpha);
      type(st.title || '2026 · 旅', cx, cy, r * 1.5, r * 0.30, ink, 'sans', 0.88 * alpha);
      // Cancel wave bars on left
      for (let i = -1; i <= 1; i++) {
        line(w * 0.06, cy + i * r * 0.28, cx - r * 1.06, cy + i * r * 0.28, ink, Math.max(0.7, r * 0.045), 0.58 * alpha);
      }
    }
    return pushAll(art);
  }

  if (st.kind === 'note') {
    box(0, 0, w, h, paper, 0.98 * alpha, s * 0.02);
    if (st.variant === 'grid') {
      const step = Math.max(6, s * 0.11);
      for (let x = step; x < w; x += step) line(x, 0, x, h, accent, 0.6, 0.26 * alpha);
      for (let y = step; y < h; y += step) line(0, y, w, y, accent, 0.6, 0.26 * alpha);
      // Tiny translucent washi strip holding top of note
      box(w * 0.34, -h * 0.045, w * 0.32, h * 0.10, accent, 0.62 * alpha, 1);
    } else if (st.variant === 'lined') {
      const startY = h * 0.30;
      const gap = Math.max(8, h * 0.14);
      for (let y = startY; y < h - gap * 0.5; y += gap) line(w * 0.09, y, w * 0.91, y, accent, 0.75, 0.36 * alpha);
      box(w * 0.5 - s * 0.032, s * 0.04, s * 0.064, s * 0.064, '#B8894B', 0.95 * alpha, s * 0.032);
    } else {
      line(0, 0, w, 0, '#FFFFFF', Math.max(1.2, s * 0.025), 0.6 * alpha);
      line(0, h, w, h, '#D8CEBC', Math.max(1.2, s * 0.02), 0.5 * alpha);
    }
    type(st.title || '旅途随笔', w * 0.5, h * 0.20, w * 0.84, s * 0.11, ink, face, alpha);
    const lines = (st.body || '').split('\n').filter(Boolean);
    lines.forEach((ln, i) => {
      type(ln, w * 0.5, h * (0.42 + i * 0.17), w * 0.84, s * 0.075, ink, face, 0.86 * alpha);
    });
    if (st.subtitle) {
      type(st.subtitle, w * 0.80, h * 0.88, w * 0.34, s * 0.062, accent, 'mono', 0.82 * alpha);
    }
    return pushAll(art);
  }

  // 'tag'
  box(0, 0, w, h, paper, 0.95 * alpha, st.variant === 'pill' ? h * 0.5 : s * 0.12);
  type(st.title || '2026', w * 0.5, h * 0.5, w * 0.84, h * 0.42, ink, 'mono', alpha);
  return pushAll(art);
}

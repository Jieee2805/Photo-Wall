import { edgeFocus, finishPhoto } from './PhotoFinish';
import { drawPin, drawClamp, drawWallFrame, ramp } from './wallMaterials';
import { getCanvasFrameInset, getFramePaddingRatios, mulberry32 } from '@shared/layoutEngine';
import { computeSlices } from '@shared/slicing';
import { decorationArt, galleryArt, imprint, postcardFrame, mountArt } from '@shared/printArt';
import { stickerArt, stickerNeedsShadow } from '@shared/stickerArt';
import { drawFilmHardware } from './filmHardware';
import { FASTENER_CLAMP_SPRITE_SCALE, FASTENER_PIN_SPRITE_SCALE, getFastenerPBRImage } from './pbrProps';
import { drawPrint } from './drawPrint';
import type {
  CollageDocument,
  DecorativeLine,
  FastenerId,
  FrameId,
  PhotoAsset,
  PlacedPhoto,
} from '@shared/types';
import { imagePyramid, previewTierLimit } from './imagePyramid';
import { getSurfaceTileCanvas } from './textures';
import { drawFastShadow } from './shadows';

function parseHexRgb(hex: string): [number, number, number] {
  let s = hex.trim().replace('#', '');
  if (s.length === 3) s = s.split('').map((c) => c + c).join('');
  const n = parseInt(s, 16);
  if (Number.isNaN(n)) return [246, 242, 234];
  return [(n >> 16) & 255, (n >> 8) & 255, n & 255];
}

function hexToRgba(hex: string, alpha: number): string {
  const [r, g, b] = parseHexRgb(hex);
  return `rgba(${r},${g},${b},${alpha})`;
}

export function getPhotoInnerRect(
  doc: CollageDocument,
  item: PlacedPhoto
): { x: number; y: number; w: number; h: number; frameId: FrameId; borderScale: number } {
  const isPostcard = doc.styleId === 'postcard';
  const isGallery = doc.styleId === 'gallery';
  const isSlideMount = doc.styleId === 'film' && doc.film.style === 'slideMount';

  if (isPostcard) {
    const ins = Math.min(item.width, item.height) * 0.055;
    return { x: ins, y: ins, w: Math.max(4, item.width - ins * 2), h: Math.max(4, item.height - ins * 2), frameId: 'borderless', borderScale: 1 };
  }
  if (isSlideMount) {
    const ix = item.width * 0.11;
    const iy = item.height * 0.13;
    return { x: ix, y: iy, w: Math.max(4, item.width - ix * 2), h: Math.max(4, item.height - iy * 2), frameId: 'borderless', borderScale: 1 };
  }

  const frameId: FrameId =
    doc.styleId === 'photowall' ? (item.frameOverride ?? doc.photowall.frame)
    : isGallery ? 'galleryMat'
    : 'borderless';
  const borderScale =
    doc.styleId === 'photowall' ? doc.photowall.frameBorderWidth
    : isGallery ? doc.gallery.matWidth
    : 1.0;

  const r = computeInnerRect(item.width, item.height, frameId, borderScale);
  return { ...r, frameId, borderScale };
}

export function computeInnerRect(outerW: number, outerH: number, frame: FrameId, borderScale: number) {
  const pad = getFramePaddingRatios(frame, borderScale);
  const lr = pad.left + pad.right;
  const tb = pad.top + pad.bottom;
  if (lr === 0 && tb === 0) return { x: 0, y: 0, w: outerW, h: outerH };
  const shortEst = outerW / (1 + lr) <= outerH / (1 + tb) ? outerW / (1 + lr) : outerH / (1 + tb);
  const pl = shortEst * pad.left;
  const pr = shortEst * pad.right;
  const pt = shortEst * pad.top;
  const pb = shortEst * pad.bottom;
  return { x: pl, y: pt, w: Math.max(4, outerW - pl - pr), h: Math.max(4, outerH - pt - pb) };
}

function roundedRect(ctx: CanvasRenderingContext2D, x: number, y: number, w: number, h: number, r: number) {
  const rr = Math.min(r, w * 0.5, h * 0.5);
  ctx.beginPath();
  if (rr <= 0.5) ctx.rect(x, y, w, h);
  else ctx.roundRect(x, y, w, h, rr);
}

function drawTapeStrip(
  ctx: CanvasRenderingContext2D,
  cx: number, cy: number, width: number, height: number,
  angleDeg: number, colorHex: string, frosted: boolean, seed: number
) {
  const rng = mulberry32(seed ^ 0x7a9e);
  ctx.save();
  ctx.translate(cx, cy);
  ctx.rotate((angleDeg * Math.PI) / 180);
  const hw = width * 0.5;
  const hh = height * 0.5;
  const teeth = 15;
  ctx.beginPath();
  ctx.moveTo(-hw, -hh);
  ctx.lineTo(hw, -hh);
  for (let i = 1; i <= teeth; i++) {
    ctx.lineTo(hw + (rng() * 2 - 1) * height * (frosted ? 0.05 : 0.10), -hh + (i / teeth) * height);
  }
  ctx.lineTo(-hw, hh);
  for (let i = 1; i < teeth; i++) {
    ctx.lineTo(-hw + (rng() * 2 - 1) * height * (frosted ? 0.05 : 0.10), hh - (i / teeth) * height);
  }
  ctx.closePath();

  ctx.save();
  const tr = ctx.getTransform();
  const px = height * Math.hypot(tr.a, tr.b);
  ctx.shadowOffsetY = px * 0.06;
  ctx.shadowBlur = px * 0.16;
  ctx.shadowColor = '#29211a29';
  if (!frosted) {
    ctx.globalCompositeOperation = 'multiply';
    ctx.fillStyle = hexToRgba(colorHex, 0.84);
    ctx.fill();
    ctx.globalCompositeOperation = 'source-over';
  } else {
    ctx.fillStyle = hexToRgba(colorHex, 0.50);
    ctx.fill();
  }
  ctx.restore();
  ctx.strokeStyle = '#68493229'; ctx.lineWidth = height * 0.024; ctx.stroke();
  ctx.save();
  ctx.clip();
  ctx.fillStyle = ramp(ctx, -hw,-hh,hw,hh, frosted
    ? ['#ffffff03','#ffffff44','#ffffff0e','#ffffff88','#ffffff12','#ffffff06']
    : ['#fef9ed45','#fff6e703','#fffcf420','#794d2214']);
  ctx.fillRect(-hw-height,-hh,width+height*2,height);
  if (!frosted && seed % 3 !== 2) {
    const tilt = seed % 3 === 0 ? 0 : 0.68;
    ctx.strokeStyle = '#fffdf444'; ctx.lineWidth = height * (tilt ? 0.12 : 0.066);
    for (let x = -hw-height; x < hw+height; x += height * (tilt ? 0.44 : 0.32)) {
      ctx.beginPath(); ctx.moveTo(x,-hh); ctx.lineTo(x+height*tilt,hh); ctx.stroke();
    }
  }
  for (let i=0; i < (frosted ? 18 : 78); i++) {
    const x = (rng()-0.5)*width, y = (rng()-0.5)*height;
    ctx.strokeStyle = i%3 ? '#fffef63b' : '#70563928'; ctx.lineWidth = height * 0.012;
    ctx.beginPath(); ctx.moveTo(x,y); ctx.lineTo(x + height*rng()*0.4,y+(rng()-0.5)*height*0.1); ctx.stroke();
  }
  ctx.fillStyle = '#fffdf378'; ctx.fillRect(-hw,-hh,width,height*0.03);
  ctx.fillStyle = '#67462924'; ctx.fillRect(-hw,hh-height*0.04,width,height*0.04);
  ctx.restore();
  ctx.restore();
}

/** 10 Handcrafted Macro-Detailed Fasteners (Canvas 2D parity with Swift!) */
export function drawFastener(
  ctx: CanvasRenderingContext2D,
  ox: number, oy: number, ow: number, oh: number,
  ix: number, iy: number, iw: number, ih: number,
  fastener: FastenerId, colorHex: string, tapeVariant: number,
  lightAngleDeg: number, decorSeed: number,
  usePbr3D = false
) {
  if (fastener === 'none') return;
  const rng = mulberry32(decorSeed ^ 0xfa57e4);
  const shortSide = Math.min(ow, oh);
  const ang = (lightAngleDeg * Math.PI) / 180;
  const dx = Math.cos(ang);
  const dy = Math.sin(ang);

  switch (fastener) {
    case 'washiTape': {
      const tw = shortSide * (0.30 + rng() * 0.10);
      const th = Math.max(5, shortSide * 0.082);
      if (tapeVariant % 3 === 0) {
        drawTapeStrip(ctx, ox + ow * 0.5 + (rng() - 0.5) * ow * 0.08, oy + th * 0.12, tw * 1.18, th, (rng() * 2 - 1) * 7, colorHex, false, decorSeed);
      } else if (tapeVariant % 3 === 1) {
        drawTapeStrip(ctx, ox + shortSide * 0.06, oy + shortSide * 0.05, tw * 0.92, th * 0.88, -42 + (rng() * 2 - 1) * 6, colorHex, false, decorSeed + 11);
        drawTapeStrip(ctx, ox + ow - shortSide * 0.06, oy + shortSide * 0.05, tw * 0.88, th * 0.88, 41 + (rng() * 2 - 1) * 6, colorHex, false, decorSeed + 23);
      } else {
        drawTapeStrip(ctx, ox + shortSide * 0.06, oy + shortSide * 0.05, tw * 0.9, th * 0.85, -43 + (rng() * 2 - 1) * 5, colorHex, false, decorSeed + 37);
        drawTapeStrip(ctx, ox + ow - shortSide * 0.06, oy + oh - shortSide * 0.05, tw * 0.9, th * 0.85, -43 + (rng() * 2 - 1) * 5, colorHex, false, decorSeed + 53);
      }
      break;
    }
    case 'scotchTape': {
      const tw = shortSide * (0.32 + rng() * 0.10);
      const th = Math.max(5, shortSide * 0.075);
      drawTapeStrip(ctx, ox + ow * 0.5 + (rng() - 0.5) * ow * 0.08, oy + th * 0.08, tw, th, (rng() * 2 - 1) * 9, '#F4F2EC', true, decorSeed);
      break;
    }
    case 'corkPin':
    case 'brassPin':
    case 'mapPin':
    case 'woodPushPin':
    case 'fineNail': {
      const r = {
        brassPin: Math.max(3.5,shortSide*0.042),
        corkPin: Math.max(3.6,shortSide*0.044),
        woodPushPin: Math.max(4,shortSide*0.048),
        mapPin: Math.max(2.8,shortSide*0.032),
        fineNail: Math.max(2.2,shortSide*0.024),
      }[fastener];
      const px = ox+ow*(0.5+(rng()-0.5)*0.12);
      const py = oy+1.15*r;
      const tr = ctx.getTransform();
      const s = r * FASTENER_PIN_SPRITE_SCALE;
      const variant = Math.abs(decorSeed) % 4;
      const pbr = usePbr3D ? getFastenerPBRImage(fastener, lightAngleDeg, colorHex, s * Math.hypot(tr.a, tr.b), variant) : null;
      if (pbr) {
        ctx.drawImage(pbr, px - s * 0.5, py - s * 0.5, s, s);
      } else {
        drawPin(ctx,fastener,px,py,r,dx,dy,colorHex,rng);
      }
      break;
    }
    case 'woodenPeg':
    case 'clip': {
      const peg = fastener === 'woodenPeg';
      const unit = Math.max(peg ? 6.5 : 8, shortSide * (peg ? 0.076 : 0.092));
      const cx = ox + ow * (0.5 + (rng() - 0.5) * 0.13);
      const cy = oy + unit * 0.20;
      const rot = (rng() - 0.5) * 28;
      const tr = ctx.getTransform();
      const s = unit * FASTENER_CLAMP_SPRITE_SCALE;
      const variant = Math.abs(decorSeed) % 4;
      const pbr = usePbr3D ? getFastenerPBRImage(fastener, lightAngleDeg, colorHex, s * Math.hypot(tr.a, tr.b), variant) : null;
      if (pbr) {
        ctx.save();
        ctx.translate(cx, cy);
        ctx.rotate((rot * Math.PI) / 180);
        ctx.drawImage(pbr, -s * 0.5, -s * 0.5, s, s);
        ctx.restore();
      } else {
        drawClamp(ctx, peg, cx, cy, unit, rot, dx, dy, rng);
      }
      break;
    }
    case 'photoCorners': {
      const s = Math.max(6, Math.min(iw, ih) * 0.115);
      const col = hexToRgba(colorHex === '#E8C6C0' ? '#D5C6AE' : colorHex, 0.92);
      const tris: Array<[[number, number], [number, number], [number, number]]> = [
        [[ix - 1, iy - 1], [ix + s, iy - 1], [ix - 1, iy + s]],
        [[ix + iw + 1, iy - 1], [ix + iw - s, iy - 1], [ix + iw + 1, iy + s]],
        [[ix + iw + 1, iy + ih + 1], [ix + iw - s, iy + ih + 1], [ix + iw + 1, iy + ih - s]],
        [[ix - 1, iy + ih + 1], [ix + s, iy + ih + 1], [ix - 1, iy + ih - s]],
      ];
      for (const [a, b, c] of tris) {
        ctx.save();
        const transform = ctx.getTransform();
        const scale = Math.hypot(transform.a,transform.b);
        ctx.shadowColor = '#19140f40'; ctx.shadowBlur = 2*scale;
        ctx.shadowOffsetX = dx*0.8*scale; ctx.shadowOffsetY = dy*1.2*scale;
        ctx.fillStyle = col;
        ctx.beginPath(); ctx.moveTo(a[0], a[1]); ctx.lineTo(b[0], b[1]); ctx.lineTo(c[0], c[1]); ctx.closePath(); ctx.fill();
        ctx.shadowColor = 'transparent';
        ctx.fillStyle = ramp(ctx,...a,(b[0]+c[0])/2,(b[1]+c[1])/2,['#61452e3b','#fff8eb15','#fff8eb38','#60473052','#fffcedae']);
        ctx.fill(); ctx.restore();
        ctx.strokeStyle = 'rgba(46,36,26,0.24)'; ctx.lineWidth = 0.7;
        ctx.beginPath(); ctx.moveTo(b[0], b[1]); ctx.lineTo(c[0], c[1]); ctx.stroke();
      }
      break;
    }
  }
}

// --- Cached 768px Optical Gaussian-Blurred Atmosphere Masks ---
let atmCacheKey = '';
let atmShadowCanvas: HTMLCanvasElement | null = null;
let atmLightCanvas: HTMLCanvasElement | null = null;

function getAtmosphereMasks(doc: CollageDocument, W: number, H: number) {
  const atm = doc.atmosphere;
  if (!atm || atm.mode === 'none' || atm.intensity <= 0.01) return null;
  const key = `${atm.mode}|${atm.intensity.toFixed(2)}|${Math.round(atm.angle)}|${atm.softness.toFixed(2)}|${atm.warmth.toFixed(2)}|${W}x${H}`;
  if (key === atmCacheKey && atmShadowCanvas && atmLightCanvas) {
    return { shadow: atmShadowCanvas, light: atmLightCanvas };
  }

  const mw = 768;
  const mh = Math.max(192, Math.min(1024, Math.round(mw * (H / Math.max(1, W)))));
  const rawS = document.createElement('canvas'); rawS.width = mw; rawS.height = mh;
  const rawL = document.createElement('canvas'); rawL.width = mw; rawL.height = mh;
  const sCtx = rawS.getContext('2d')!;
  const lCtx = rawL.getContext('2d')!;
  const diag = Math.hypot(mw, mh);
  const inten = Math.max(0, Math.min(1, atm.intensity));
  const wr = Math.max(0, Math.min(1, atm.warmth));

  const drawLeaf = (c: CanvasRenderingContext2D, len: number, wid: number) => {
    c.beginPath();
    c.moveTo(0, 0);
    c.quadraticCurveTo(len * 0.42, -wid, len, 0);
    c.quadraticCurveTo(len * 0.42, wid, 0, 0);
    c.closePath();
    c.fill();
  };

  const theta = (atm.angle - 132) * Math.PI / 180;
  // Rotate in normalized canvas coordinates, keeping the light inside portrait boards.
  const project = (u: number, v: number): [number, number] => [
    mw * (0.5 + (u-0.5)*Math.cos(theta) - (v-0.5)*Math.sin(theta)),
    mh * (0.5 + (v-0.5)*Math.cos(theta) + (u-0.5)*Math.sin(theta)),
  ];
  const sunlight = (alpha: number) => `rgba(255,${Math.round(251-22*wr)},${Math.round(244-69*wr)},${alpha})`;
  // Warm amber sunlight pairs with cool Japanese indigo-slate sky shadows for airy depth
  const coolShadow = (alpha: number) =>
    `rgba(${Math.round(39 - 8 * wr)},${Math.round(47 - 4 * wr)},${Math.round(65 + 11 * wr)},${alpha})`;
  if(atm.mode==='shoji'){
    const glow=lCtx.createRadialGradient(...project(.12,.25),0,...project(.12,.25),diag*.61);
    glow.addColorStop(0,sunlight(.19*inten));glow.addColorStop(1,sunlight(0));
    lCtx.fillStyle=glow;lCtx.fillRect(0,0,mw,mh);
    for(let i=-2;i<=6;i++){
      sCtx.strokeStyle=coolShadow(inten*.18*Math.max(.1,1-Math.abs(i)*.16));
      sCtx.lineWidth=diag*(i%3===0?.018:.007);
      sCtx.beginPath();sCtx.moveTo(...project(.14+i*.19,-.3));sCtx.lineTo(...project(.38+i*.24,1.3));sCtx.stroke();
    }
  }else if (atm.mode === 'windowSun') {
    sCtx.fillStyle = coolShadow(0.40 * inten);
    sCtx.fillRect(0, 0, mw, mh);
    const pts: Array<[number, number]> = [project(0.14,0.08),project(0.72,0.14),project(0.90,0.92),project(0.26,0.84)];
    sCtx.save();
    sCtx.globalCompositeOperation = 'destination-out';
    sCtx.fillStyle = '#000';
    sCtx.beginPath(); sCtx.moveTo(pts[0][0], pts[0][1]);
    for (let i = 1; i < 4; i++) sCtx.lineTo(pts[i][0], pts[i][1]);
    sCtx.closePath(); sCtx.fill();
    sCtx.restore();
    sCtx.strokeStyle = coolShadow(0.40 * inten);
    sCtx.lineWidth = diag * 0.022;
    sCtx.beginPath();
    sCtx.moveTo((pts[0][0] + pts[1][0]) * 0.5, (pts[0][1] + pts[1][1]) * 0.5);
    sCtx.lineTo((pts[3][0] + pts[2][0]) * 0.5, (pts[3][1] + pts[2][1]) * 0.5);
    sCtx.moveTo((pts[0][0] + pts[3][0]) * 0.5, (pts[0][1] + pts[3][1]) * 0.5);
    sCtx.lineTo((pts[1][0] + pts[2][0]) * 0.5, (pts[1][1] + pts[2][1]) * 0.5);
    sCtx.stroke();

    lCtx.save();
    lCtx.beginPath(); lCtx.moveTo(pts[0][0], pts[0][1]);
    for (let i = 1; i < 4; i++) lCtx.lineTo(pts[i][0], pts[i][1]);
    lCtx.closePath(); lCtx.clip();
    const lg = lCtx.createLinearGradient(pts[0][0], pts[0][1], pts[2][0], pts[2][1]);
    lg.addColorStop(0, sunlight(0.26 * inten));
    lg.addColorStop(1, `rgba(255,230,184,${0.08 * inten})`);
    lCtx.fillStyle = lg; lCtx.fillRect(0, 0, mw, mh);
    lCtx.restore();
  } else if (atm.mode === 'venetianSoft') {
    sCtx.save();
    sCtx.translate(mw * 0.5, mh * 0.5);
    sCtx.rotate(((atm.angle - 90) * Math.PI) / 180);
    const span = diag * 1.1;
    const slats = 14;
    const pitch = span / slats;
    for (let i = 0; i < slats; i++) {
      const y = -span * 0.5 + i * pitch;
      const falloff = Math.max(0.08, 1.0 - (i / slats) * 0.88);
      sCtx.fillStyle = coolShadow(0.34 * inten * falloff);
      sCtx.fillRect(-span * 0.6, y, span * 1.2, pitch * 0.44);
    }
    sCtx.restore();
    const lg = lCtx.createLinearGradient(0, 0, mw * 0.85, mh * 0.85);
    lg.addColorStop(0, sunlight(0.22 * inten));
    lg.addColorStop(1, 'rgba(255,234,194,0)');
    lCtx.fillStyle = lg; lCtx.fillRect(0, 0, mw, mh);
  } else if (atm.mode === 'prismWarm') {
    const beam = lCtx.createRadialGradient(...project(0.12,0.10), 0, ...project(0.12,0.10), diag * 0.62);
    beam.addColorStop(0, sunlight(0.22 * inten));
    beam.addColorStop(0.45, `rgba(255,230,189,${0.06 * inten})`);
    beam.addColorStop(1, 'rgba(255,230,189,0)');
    lCtx.fillStyle = beam; lCtx.fillRect(0, 0, mw, mh);
    const specs: Array<[string, number, number]> = [
      ['250,173,173', 0.20, 0.16], ['252,224,158', 0.24, 0.18], ['184,235,199', 0.27, 0.20], ['173,209,250', 0.30, 0.22],
    ];
    for (const [rgb, cx, cy] of specs) {
      const g = lCtx.createRadialGradient(...project(cx,cy), 0, ...project(cx,cy), diag * 0.12);
      g.addColorStop(0, `rgba(${rgb},${0.16 * inten})`); g.addColorStop(1, `rgba(${rgb},0)`);
      lCtx.fillStyle = g; lCtx.fillRect(0, 0, mw, mh);
    }
    const shg = sCtx.createRadialGradient(...project(0.12,0.10), diag * 0.2, ...project(0.85,0.85), diag * 0.8);
    shg.addColorStop(0.35, 'rgba(41,48,64,0)'); shg.addColorStop(1, `rgba(41,48,64,${0.18 * inten})`);
    sCtx.fillStyle = shg; sCtx.fillRect(0, 0, mw, mh);
  } else if (atm.mode === 'goldenRim') {
    const wg = lCtx.createLinearGradient(...project(0,0),...project(1,0.88));
    wg.addColorStop(0, `rgba(255,${Math.round(199 + 30 * (1 - wr))},${Math.round(122 + 72 * (1 - wr))},${0.32 * inten})`);
    wg.addColorStop(0.42, `rgba(255,209,143,${0.10 * inten})`);
    wg.addColorStop(1, 'rgba(255,219,173,0)');
    lCtx.fillStyle = wg; lCtx.fillRect(0, 0, mw, mh);
    const cg = sCtx.createLinearGradient(...project(0.1,0.1),...project(1,1));
    cg.addColorStop(0.38, coolShadow(0)); cg.addColorStop(1, coolShadow(0.28 * inten));
    sCtx.fillStyle = cg; sCtx.fillRect(0, 0, mw, mh);
  } else {
    // komorebi — real branching botanical boughs + pointed lanceolate leaves!
    const rng = mulberry32(0x2026b07a);
    const branches: Array<[number, number, number, number, number, number, number]> = [
      [-mw * 0.05, mh * 0.06, mw * 0.18, mh * 0.20, mw * 0.36, mh * 0.08, 16],
      [-mw * 0.04, mh * 0.44, mw * 0.14, mh * 0.52, mw * 0.29, mh * 0.38, 12],
      [mw * 1.05, mh * 0.18, mw * 0.84, mh * 0.28, mw * 0.72, mh * 0.14, 13],
      [mw * 0.88, mh * 1.04, mw * 0.76, mh * 0.84, mw * 0.92, mh * 0.70, 11],
    ];
    sCtx.translate(mw/2, mh/2);
    sCtx.scale(mw,mh); sCtx.rotate(theta); sCtx.scale(1/mw,1/mh);
    sCtx.translate(-mw/2,-mh/2);
    sCtx.strokeStyle = `rgba(38,48,43,${0.32 * inten})`;
    sCtx.fillStyle = `rgba(38,48,43,${0.28 * inten})`;
    sCtx.lineCap = 'round';
    for (const [x0, y0, cx, cy, x2, y2, leaves] of branches) {
      sCtx.lineWidth = Math.max(3, diag * 0.009);
      sCtx.beginPath(); sCtx.moveTo(x0, y0); sCtx.quadraticCurveTo(cx, cy, x2, y2); sCtx.stroke();
      for (let i = 0; i < leaves; i++) {
        const t = 0.08 + rng() * 0.90;
        const omt = 1 - t;
        const bx = omt * omt * x0 + 2 * omt * t * cx + t * t * x2;
        const by = omt * omt * y0 + 2 * omt * t * cy + t * t * y2;
        const side = i % 2 === 0 ? 1 : -1;
        const tangent = Math.atan2(omt*(cy-y0)+t*(y2-cy), omt*(cx-x0)+t*(x2-cx));
        const ang = tangent + side * (0.42 + rng() * 1.05);
        const lLen = diag * (0.055 + rng() * 0.05);
        const lWid = lLen * (0.24 + rng() * 0.12);
        sCtx.save();
        sCtx.translate(bx, by);
        sCtx.rotate(ang);
        drawLeaf(sCtx, lLen, lWid);
        sCtx.restore();
      }
    }
    for (let i = 0; i < 14; i++) {
      const [px, py] = project(0.08 + rng() * 0.84, 0.08 + rng() * 0.82);
      const r = diag * (0.06 + rng() * 0.10) * Math.max(0.65, atm.softness);
      const g = lCtx.createRadialGradient(px, py, 0, px, py, r);
      g.addColorStop(0, `rgba(255,${Math.round(240 + 10 * (1 - wr))},${Math.round(199 + 40 * (1 - wr))},${0.16 * inten})`);
      g.addColorStop(1, 'rgba(255,237,194,0)');
      lCtx.fillStyle = g; lCtx.beginPath(); lCtx.arc(px, py, r, 0, Math.PI * 2); lCtx.fill();
    }
  }

  // Real optical Gaussian penumbra blur onto cached destination canvases!
  const blurPx = Math.max(2, (atm.mode === 'komorebi' ? 9 : atm.mode === 'venetianSoft' ? 10 : 16) * atm.softness);
  const outS = document.createElement('canvas'); outS.width = mw; outS.height = mh;
  const outL = document.createElement('canvas'); outL.width = mw; outL.height = mh;
  const os = outS.getContext('2d')!;
  const ol = outL.getContext('2d')!;
  os.filter = `blur(${blurPx.toFixed(1)}px)`; os.drawImage(rawS, 0, 0);
  ol.filter = `blur(${blurPx.toFixed(1)}px)`; ol.drawImage(rawL, 0, 0);

  atmCacheKey = key;
  atmShadowCanvas = outS;
  atmLightCanvas = outL;
  return { shadow: outS, light: outL };
}

export function drawAtmosphereCanvas(ctx: CanvasRenderingContext2D, doc: CollageDocument, W: number, H: number) {
  const masks = getAtmosphereMasks(doc, W, H);
  if (!masks) return;
  ctx.save();
  ctx.globalCompositeOperation = 'multiply';
  ctx.drawImage(masks.shadow, 0, 0, W, H);
  ctx.restore();
  ctx.save();
  ctx.globalCompositeOperation = 'screen';
  ctx.drawImage(masks.light, 0, 0, W, H);
  ctx.restore();
}

/** Master Canvas Outer Framing Border (works across ALL 6 templates!) */
export function drawCanvasOuterFrame(ctx: CanvasRenderingContext2D, doc: CollageDocument, W: number, H: number) {
  const cf = doc.canvasFrame;
  if (!cf || cf.style === 'none') return;
  const inset = getCanvasFrameInset(W, H, cf);
  if (inset <= 0) return;
  const outerBand = inset * (cf.style === 'galleryMat' || cf.style === 'paperBorder' || cf.style === 'filmMask' ? 0 : 0.42);

  ctx.save();
  ctx.beginPath();
  ctx.rect(0, 0, W, H);
  ctx.rect(inset, inset, W - inset * 2, H - inset * 2);
  ctx.clip('evenodd');

  if (cf.style === 'paperBorder') {
    ctx.fillStyle = '#FCF9F2'; ctx.fillRect(0, 0, W, H);
  } else if (cf.style === 'filmMask') {
    ctx.fillStyle = '#1D1C1A'; ctx.fillRect(0, 0, W, H);
  } else if (cf.style === 'galleryMat') {
    ctx.fillStyle = cf.matColor; ctx.fillRect(0, 0, W, H);
  } else {
    ctx.fillStyle = cf.matColor; ctx.fillRect(0, 0, W, H);
    const [c1, c2] =
      cf.style === 'walnutFrame' ? ['#6B4E39', '#463122']
      : cf.style === 'champagneFrame' ? ['#D9CAAE', '#A59374']
      : cf.style === 'matteBlack' ? ['#353330', '#1E1D1B']
      : ['#C8A77E', '#9A7850'];
    const bars: Array<{ pts: Array<[number, number]>; s: [number, number, number, number] }> = [
      { pts: [[0, 0], [W, 0], [W - outerBand, outerBand], [outerBand, outerBand]], s: [0, 0, 0, outerBand] },
      { pts: [[0, H], [W, H], [W - outerBand, H - outerBand], [outerBand, H - outerBand]], s: [0, H - outerBand, 0, H] },
      { pts: [[0, 0], [outerBand, outerBand], [outerBand, H - outerBand], [0, H]], s: [0, 0, outerBand, 0] },
      { pts: [[W, 0], [W - outerBand, outerBand], [W - outerBand, H - outerBand], [W, H]], s: [W - outerBand, 0, W, 0] },
    ];
    for (const bar of bars) {
      ctx.save();
      ctx.beginPath(); ctx.moveTo(bar.pts[0][0], bar.pts[0][1]);
      for (let i = 1; i < 4; i++) ctx.lineTo(bar.pts[i][0], bar.pts[i][1]);
      ctx.closePath(); ctx.clip();
      const g = ctx.createLinearGradient(bar.s[0], bar.s[1], bar.s[2], bar.s[3]);
      g.addColorStop(0, c1); g.addColorStop(1, c2);
      ctx.fillStyle = g; ctx.fillRect(0, 0, W, H);
      ctx.restore();
    }
    ctx.strokeStyle = 'rgba(20,15,10,0.28)'; ctx.lineWidth = 2;
    ctx.beginPath();
    ctx.moveTo(0, 0); ctx.lineTo(outerBand, outerBand);
    ctx.moveTo(W, 0); ctx.lineTo(W - outerBand, outerBand);
    ctx.moveTo(0, H); ctx.lineTo(outerBand, H - outerBand);
    ctx.moveTo(W, H); ctx.lineTo(W - outerBand, H - outerBand);
    ctx.stroke();
  }
  ctx.restore();

  ctx.strokeStyle = cf.style === 'filmMask' ? 'rgba(0,0,0,0.4)' : 'rgba(36,28,20,0.20)';
  ctx.lineWidth = 2.2;
  ctx.strokeRect(inset, inset, W - inset * 2, H - inset * 2);
  if (cf.innerLine) {
    const off = Math.max(4, inset * 0.16);
    ctx.strokeStyle = cf.style === 'filmMask' ? 'rgba(255,255,255,0.22)' : 'rgba(61,53,46,0.22)';
    ctx.lineWidth = 1.2;
    ctx.strokeRect(inset - off, inset - off, W - (inset - off) * 2, H - (inset - off) * 2);
  }
  if (cf.showCaption && cf.captionText) {
    const matH = inset - outerBand;
    const fs = Math.max(18, Math.min(matH * 0.34, 42));
    ctx.save();
    ctx.fillStyle = cf.style === 'filmMask' ? 'rgba(232,226,214,0.80)' : 'rgba(74,68,61,0.80)';
    ctx.font = `300 ${fs}px "Hiragino Mincho ProN", "Songti SC", Georgia, serif`;
    ctx.textAlign = 'center'; ctx.textBaseline = 'middle';
    ctx.fillText(cf.captionText, W * 0.5, H - outerBand - matH * 0.5);
    ctx.restore();
  }
}

export interface RenderPassOpts {
  drawPhotos: boolean;
  liveWindows?: ReadonlySet<string>;
  filterFor?: (id:string) => string;
  grain?: number;
  wantHiRes?: boolean;
  forceOriginal?: boolean;
  viewportRect?: { x: number; y: number; w: number; h: number };
}

/** Layer 1: Background surface, underlay decorations (film strips/twine/gallery), frame backings, and optional photo pixels */
export function drawMount(ctx:CanvasRenderingContext2D,doc:CollageDocument,item:PlacedPhoto,asset:PhotoAsset){
  const art=mountArt(doc,item,asset.dateTaken);
  if(!art)return;
  ctx.save();
  const t=ctx.getTransform(), scale=Math.hypot(t.a,t.b);
  const slide=doc.styleId==='film', elev=slide ? .55 : doc.styleId==='photowall'?doc.photowall.shadowElevation:doc.postcard.shadowElevation;
  const wall=doc.styleId==='photowall'?doc.photowall:null;
  ctx.shadowColor=hexToRgba('#271b10',.23*(wall?.shadowStrength??1));ctx.shadowBlur=16*elev*scale*(wall?.shadowSoftness??1);
  ctx.shadowOffsetX=3*elev*scale;ctx.shadowOffsetY=8*elev*scale;
  ctx.fillStyle=art[0].ink;
  roundedRect(ctx,0,0,item.width,item.height,art[0].r??0);ctx.fill();
  ctx.restore();
  drawPrint(ctx,art);
}

export function renderUnderlayCanvas(
  ctx: CanvasRenderingContext2D,
  doc: CollageDocument,
  placed: PlacedPhoto[],
  decorations: DecorativeLine[],
  photoById: Record<string, PhotoAsset>,
  scale: number,
  opts: RenderPassOpts
): { missingCount: number } {
  const W = doc.canvas.logicalWidth;
  const H = doc.canvas.logicalHeight;
  const vp = opts.viewportRect;
  const padVP = 240;
  let missingCount = 0;

  ctx.save();
  if (vp) {
    ctx.setTransform(scale, 0, 0, scale, -vp.x * scale, -vp.y * scale);
    ctx.clearRect(vp.x - 4, vp.y - 4, vp.w + 8, vp.h + 8);
    ctx.beginPath();
    ctx.rect(0, 0, W, H);
    ctx.clip();
  } else {
    ctx.setTransform(scale, 0, 0, scale, 0, 0);
    ctx.clearRect(0, 0, W, H);
  }

  // 1. Background Surface
  const fillSurface = (sf: CollageDocument['photowall']['surface'], tint: string, strength: number) => {
    const tile = getSurfaceTileCanvas(sf, tint, strength);
    const pat = ctx.createPattern(tile, 'repeat');
    if (pat) {
      pat.setTransform(new DOMMatrix().scale(320/512, 320/512));
      ctx.fillStyle = pat;
    } else ctx.fillStyle = tint;
    ctx.fillRect(0, 0, W, H);
  };

  if (doc.styleId === 'photowall') {
    fillSurface(doc.photowall.surface, doc.photowall.surfaceTint, doc.photowall.surfaceTextureStrength);
    if (doc.photowall.vignetteStrength > 0.01) {
      const grad = ctx.createRadialGradient(W * 0.5, H * 0.45, Math.min(W, H) * 0.22, W * 0.5, H * 0.5, Math.hypot(W, H) * 0.62);
      grad.addColorStop(0, `rgba(255,250,240,${doc.photowall.vignetteStrength * 0.08})`);
      grad.addColorStop(0.48, 'rgba(40,32,24,0)');
      grad.addColorStop(1, `rgba(36,28,20,${doc.photowall.vignetteStrength * 0.34})`);
      ctx.fillStyle = grad; ctx.fillRect(0, 0, W, H);
    }
  } else if (doc.styleId === 'postcard') {
    fillSurface(doc.postcard.surface, doc.postcard.surfaceTint, doc.postcard.surfaceTextureStrength);
  } else if (doc.styleId === 'gallery') {
    fillSurface('plaster', doc.gallery.wallColor, 0.28);
  } else if (doc.styleId === 'film') {
    const isLight = doc.film.stockColor === 'ivoryLight' || doc.film.style === 'slideMount';
    if (doc.film.lightboxGlow && !isLight) {
      // Luminous backlit analog glass light-table surface
      const lg = ctx.createRadialGradient(W * 0.5, H * 0.48, Math.min(W, H) * 0.12, W * 0.5, H * 0.5, Math.hypot(W, H) * 0.62);
      lg.addColorStop(0, '#FFFDF9');
      lg.addColorStop(0.45, '#FCF7EA');
      lg.addColorStop(0.82, '#F1EADB');
      lg.addColorStop(1, '#E4DBCA');
      ctx.fillStyle = lg;
      ctx.fillRect(0, 0, W, H);
    } else {
      fillSurface('washi', isLight ? '#F6F3EC' : '#E5E0D7', 0.34);
    }
  } else if (doc.styleId === 'zine') {
    fillSurface('washi', doc.zine.bgColor, 0.28);
  } else if (doc.styleId === 'calendar') {
    fillSurface('washi', doc.calendar.bgColor, 0.24);
  } else {
    ctx.fillStyle = doc.standard.bgColor; ctx.fillRect(0, 0, W, H);
  }

  // 2. Underlay Decorations (Refined Film Strips, Twine, Masthead, Chapters, Wainscot, Ephemera)
  const wallPaper=doc.styleId==='photowall'?doc.photowall:doc.styleId==='gallery'?doc.gallery:null;
  if(wallPaper?.backgroundId&&placed.some(p=>p.photoId===wallPaper.backgroundId&&!p.hidden)){
    const img=imagePyramid.getBestImage(wallPaper.backgroundId,Math.max(W,H)*scale,true);
    if(img){
      const factor=Math.max(W/img.naturalWidth,H/img.naturalHeight);
      const w=img.naturalWidth*factor,h=img.naturalHeight*factor;
      ctx.save();ctx.globalAlpha=wallPaper.backgroundMix??.45;
      ctx.drawImage(img,(W-w)/2,(H-h)/2,w,h);ctx.restore();
    }
  }
  const subjects = decorations.some(d=>d.kind==='atlas'||d.kind==='poster')
    ? placed.flatMap(p => !p.hidden && photoById[p.photoId] ? [photoById[p.photoId]] : []) : [];
  for (const d of decorations) {
    const cullPad = d.kind === 'filmStrip' || d.kind === 'contactFrame' ? Math.max(padVP, Math.max(d.width, d.height) * 0.25) : padVP;
    if (vp && !d.rotation && d.kind !== 'spotlight' && (d.x + d.width < vp.x - cullPad || d.x > vp.x + vp.w + cullPad || d.y + d.height < vp.y - cullPad || d.y > vp.y + vp.h + cullPad)) continue;

    if(d.kind==='ephemera')continue;
    const art = decorationArt(doc,d,subjects);
    if (art) {
      ctx.save();
      if(d.kind==='filmStrip'||d.kind==='contactFrame'){
        const lead=d.leadWidth??0,tail=d.tailWidth??0;
        const v=d.orientation==='vertical';
        const sx=v?d.x:d.x+lead,sy=v?d.y+lead:d.y;
        const sw=v?d.width:Math.max(0,d.width-lead-tail);
        const sh=v?Math.max(0,d.height-lead-tail):d.height;
        if(sw>0&&sh>0){
          if(doc.film.lightboxGlow){
            // Luminous warm backlit bleed glowing outward around the dark acetate film strip perimeter
            ctx.save();
            ctx.fillStyle='#1E1D1B';
            ctx.shadowColor='rgba(255,248,218,0.88)';
            ctx.shadowBlur=Math.max(8,26*scale);
            ctx.shadowOffsetX=0;
            ctx.shadowOffsetY=0;
            ctx.fillRect(sx,sy,sw,sh);
            ctx.restore();
            drawFastShadow(ctx,sx,sy,sw,sh,0,2,5,.15);
          }else{
            drawFastShadow(ctx,sx,sy,sw,sh,0,4,9,.26);
          }
        }
      }
      ctx.translate(d.x,d.y);
      if(d.rotation){
        ctx.translate(d.width/2,d.height/2);ctx.rotate(d.rotation*Math.PI/180);ctx.translate(-d.width/2,-d.height/2);
      }
      if(d.orientation==='vertical'){ctx.translate(d.width,0);ctx.rotate(Math.PI/2);}
      if(d.kind==='atlas'){
        // Dual-layer smooth Gaussian cast shadow (replaces old 7-step banded shadow loop)
        ctx.save();
        ctx.fillStyle='#FCF9F2';
        ctx.shadowColor='rgba(28,22,16,0.22)';
        ctx.shadowBlur=Math.max(4,24*scale);
        ctx.shadowOffsetX=3*scale;
        ctx.shadowOffsetY=9*scale;
        ctx.fillRect(0,0,d.width,d.height);
        ctx.shadowColor='rgba(28,22,16,0.16)';
        ctx.shadowBlur=Math.max(2,6*scale);
        ctx.shadowOffsetX=1*scale;
        ctx.shadowOffsetY=2.5*scale;
        ctx.fillRect(0,0,d.width,d.height);
        ctx.restore();
      }
      const id=d.kind==='poster'?art[0]?.photoId:undefined;
      const photo=id&&opts.drawPhotos&&photoById[id]?imagePyramid.getBestImage(id,Math.max(d.width,d.height)*scale,opts.forceOriginal):null;
      drawPrint(ctx,art,photo);
      if((d.kind==='filmStrip'||d.kind==='contactFrame')&&doc.film.lightboxGlow&&d.sprocketSide==='both'&&d.framePositions?.length){
        // Real GPU-blurred warm halation bloom radiating around every KS-1870 sprocket opening
        const v=d.orientation==='vertical',w=v?d.height:d.width,h=v?d.width:d.height;
        const fp0=d.framePositions[0];
        const rim=(h-(v?fp0.w:fp0.h))*0.5;
        const ph=rim*0.39*(doc.film.perforationScale??1),pw=ph*0.78;
        const bStart=d.leadWidth??0,bEnd=w-(d.tailWidth??0),bW=Math.max(1,bEnd-bStart);
        const count=Math.max(1,Math.round(bW/(rim*0.82)));
        ctx.save();
        ctx.shadowColor='rgba(255,246,210,0.92)';
        ctx.shadowBlur=Math.max(3,rim*0.32*scale);
        ctx.fillStyle='#FFFDF7';
        for(const sign of [0,1]){
          const py=(sign?h-rim*0.32:rim*0.32)-ph*0.5;
          for(let i=0;i<count;i++){
            const px=bStart+(i+0.5)*bW/count-pw*0.5;
            ctx.beginPath();
            ctx.roundRect(px,py,pw,ph,ph*0.2);
            ctx.fill();
          }
        }
        ctx.restore();
      }
      if((d.kind==='filmStrip'||d.kind==='contactFrame')&&(d.leadWidth||d.tailWidth)){
        drawFilmHardware(ctx,d,doc.film,scale,doc.materialRenderMode==='pbr3d');
      }
      ctx.restore();
    } else if (d.kind === 'seasonLabel') {
      const fs = Math.max(54, Math.min(d.width, d.height) * 0.14);
      ctx.save();
      ctx.textAlign = 'center'; ctx.textBaseline = 'middle';
      ctx.fillStyle = hexToRgba(d.color ?? '#7A736A', 0.16);
      ctx.font = `300 ${fs}px "Hiragino Mincho ProN", "Songti SC", serif`;
      ctx.fillText(d.label ?? '', d.x + d.width * 0.5, d.y + d.height * 0.44);
      ctx.restore();
    } else if (d.kind === 'twine') {
      const sag = d.sag ?? 60;
      ctx.save();
      const strand = (offset: number, width: number, color: string) => {
        const y = d.y + offset;
        ctx.lineWidth = width; ctx.strokeStyle = color;
        ctx.beginPath(); ctx.moveTo(d.x,y);
        ctx.quadraticCurveTo(d.x+d.width/2, y+sag*2, d.x+d.width, y); ctx.stroke();
      };
      ctx.lineCap = 'round';
      ctx.shadowColor = '#2a20144d'; ctx.shadowBlur = scale * 5; ctx.shadowOffsetY = scale * 3;
      strand(0,5,'#6f5033f2');
      ctx.shadowColor = 'transparent';
      strand(-0.45,3.7,'#b28f62'); strand(-1.2,1.1,'#f4d7a3db');
      ctx.lineCap = 'butt'; ctx.setLineDash([1.6,4.1]); strand(0,4.2,'#50351d6b');
      ctx.setLineDash([1.2,4.5]); ctx.lineDashOffset = -1.6; strand(-0.4,3.5,'#fff0c875');
      ctx.restore();
    }
  }

  // 3. Photo Backing Frames (+ Photo Pixels when drawPhotos === true)
  const isFreeform = doc.styleId === 'photowall';
  const isPostcard = doc.styleId === 'postcard';
  const isGallery = doc.styleId === 'gallery';
  const isSlideMount = doc.styleId === 'film' && doc.film.style === 'slideMount';

  const cards = vp ? placed.filter(item => {
    const pad = Math.hypot(item.width, item.height) * 0.65;
    return item.x + pad >= vp.x && item.x - pad <= vp.x + vp.w &&
      item.y + pad >= vp.y && item.y - pad <= vp.y + vp.h;
  }) : placed;
  // Never request a whole overview at a tier smaller than its working set.
  // A zoomed viewport gets a separate budget based on its visible cards.
  const tierLimit = previewTierLimit(cards.length);
  for (const item of cards) {
    if (item.hidden) continue;
    const asset = photoById[item.photoId];
    if (!asset) continue;
    const inner = getPhotoInnerRect(doc, item);
    const ox = -item.width * 0.5;
    const oy = -item.height * 0.5;
    const ix = ox + inner.x;
    const iy = oy + inner.y;

    ctx.save();
    ctx.translate(item.x, item.y);
    ctx.rotate((item.rotation * Math.PI) / 180);

    if(isGallery){
      ctx.save();
      ctx.translate(ox,oy);
      const depth = Math.min(item.width,item.height)*.035;
      ctx.save();
      ctx.shadowColor='#22180f52';ctx.shadowBlur=depth*2.4*scale;
      ctx.shadowOffsetX=depth*.5*scale;ctx.shadowOffsetY=depth*1.5*scale;
      ctx.fillStyle='#654832';ctx.fillRect(0,0,item.width,item.height);
      ctx.restore();
      drawPrint(ctx,galleryArt(doc.gallery,item));
      ctx.lineWidth = depth*.22;
      ctx.strokeStyle='#402a164d';
      ctx.strokeRect(inner.x,inner.y,inner.w,inner.h);
      ctx.restore();
    }
    // Use the same material renderer in SDR, HDR card siblings and the inspector.
    if (opts.drawPhotos) {
      if (isFreeform && !postcardFrame(doc,item)) {
        ctx.save(); ctx.translate(ox, oy);
        drawWallFrame(ctx, doc.photowall, item.width, item.height, inner, item.decorSeed ?? 12345, asset, item.captionOverride);
        ctx.restore();
      } else if(isPostcard || isSlideMount || postcardFrame(doc,item)){
        ctx.save();ctx.translate(ox,oy);drawMount(ctx,doc,item,asset);ctx.restore();
      } else if (doc.styleId === 'standard' && doc.standard.borderWidth > 0.2) {
        ctx.fillStyle = doc.standard.borderColor;
        roundedRect(ctx, ox, oy, item.width, item.height, doc.standard.tileShape === 'circle' ? Math.min(item.width,item.height)*.5 :
          doc.standard.tileShape === 'rounded' ? Math.min(item.width,item.height)*.14 : doc.standard.cornerRadius);
        ctx.fill();
      }

      // Draw photo bitmap
      const bw = doc.styleId === 'standard' ? doc.standard.borderWidth : 0;
      const px0 = ix + bw; const py0 = iy + bw;
      const pw = Math.max(2, inner.w - bw * 2);
      const ph = Math.max(2, inner.h - bw * 2);
      const cr = doc.styleId === 'standard'
        ? (doc.standard.tileShape === 'circle' ? Math.min(pw, ph) * 0.5 : doc.standard.tileShape === 'rounded' ? Math.min(pw, ph) * 0.14 : Math.max(0, doc.standard.cornerRadius - bw))
        : 0;
      const screenLong = Math.max(pw, ph) * scale;
      const requested = opts.wantHiRes ? Math.max(screenLong, 500) : screenLong;
      const img = imagePyramid.getBestImage(asset.id, Math.min(requested, tierLimit), opts.forceOriginal && tierLimit === Infinity);
      ctx.save();
      roundedRect(ctx, px0, py0, pw, ph, cr);
      ctx.clip();
      if (opts.liveWindows?.has(item.photoId)) {
        // Clear before hardware and subsequent cards. Their alpha, shadows and
        // paper edges then occlude the video exactly as they occlude the still.
        ctx.clearRect(px0-1,py0-1,pw+2,ph+2);
      } else if (img && img.naturalWidth > 0) {
        const iw = img.naturalWidth; const ih = img.naturalHeight;
        const z = Math.max(1, item.cropZoom || 1);
        const sc = Math.max(pw / iw, ph / ih) * z;
        const sw = iw * sc; const sh = ih * sc;
        const ex = Math.max(0, sw - pw); const ey = Math.max(0, sh - ph);
        ctx.filter = opts.filterFor?.(asset.id) ?? 'none';
        ctx.drawImage(img, px0 - (sw - pw) * 0.5 - (item.cropX || 0) * ex, py0 - (sh - ph) * 0.5 - (item.cropY || 0) * ey, sw, sh);
        ctx.filter = 'none';
        ctx.translate(px0,py0);
        if(doc.styleId==='standard' && doc.standard.edgeBlur){
          edgeFocus(ctx,pw,ph,cr,img,{item,blur:doc.standard.edgeBlur,filter:opts.filterFor?.(asset.id)??'none'});
        }
        finishPhoto(ctx,pw,ph,{grain:opts.grain ?? 0, radius:cr,
          feather:doc.styleId === 'standard' ? doc.standard.feather ?? 0 : 0,
          paper:bw > 0 ? doc.standard.borderColor : doc.standard.bgColor});
      } else {
        missingCount++;
        ctx.fillStyle = asset.dominantHex || '#DDD7CE'; ctx.fillRect(px0, py0, pw, ph);
      }
      ctx.restore();
      if(postcardFrame(doc,item)){
        ctx.save();ctx.translate(ox,oy);drawPrint(ctx,imprint(doc,item,asset.dateTaken));ctx.restore();
      }
      if (isFreeform) drawWallFastener(ctx, doc, item, ox, oy);
    }
    ctx.restore();
  }

  ctx.restore();
  return { missingCount };
}

export function drawWallFastener(ctx: CanvasRenderingContext2D, doc: CollageDocument, item: PlacedPhoto, x: number, y: number) {
  const inner = getPhotoInnerRect(doc, item);
  const wall = doc.photowall;
  const fix=wall.mountMode==='twine'?undefined:wall.fixing;
  const dx=fix==='left'?-.31:fix==='right'?.31:fix==='varied'?((item.decorSeed??0)%7-3)*.095:0;
  const fastener=item.fastenerOverride??wall.fastener;
  const offsets=fastener==='photoCorners'?[0]:fix==='pair'?[-.31,.31]:[dx];
  for(const offset of offsets){
    ctx.save();ctx.translate(offset*item.width,0);
    drawFastener(ctx, x, y, item.width, item.height, x + inner.x, y + inner.y, inner.w, inner.h,
    item.fastenerOverride ?? wall.fastener, item.fastenerColorOverride ?? wall.fastenerColor,
    fix?0:item.tapeVariant ?? 0, wall.lightAngle, item.decorSeed ?? 12345, doc.materialRenderMode === 'pbr3d');
    ctx.restore();
  }
}

/** Layer 3: Foreground chrome drawn cleanly ABOVE photos (Postmarks, Film dates/V-notches, Atmosphere, Outer Frame, Stamp) */
export function renderForegroundChromeCanvas(
  ctx: CanvasRenderingContext2D,
  doc: CollageDocument,
  placed: PlacedPhoto[],
  decorations: DecorativeLine[],
  photoById: Record<string, PhotoAsset>,
  scale: number,
  opts?: { viewportRect?: { x: number; y: number; w: number; h: number } }
) {
  const W = doc.canvas.logicalWidth;
  const H = doc.canvas.logicalHeight;
  const vp = opts?.viewportRect;

  ctx.save();
  if (vp) {
    ctx.setTransform(scale, 0, 0, scale, -vp.x * scale, -vp.y * scale);
    ctx.clearRect(vp.x - 4, vp.y - 4, vp.w + 8, vp.h + 8);
    ctx.beginPath();
    ctx.rect(0, 0, W, H);
    ctx.clip();
  } else {
    ctx.setTransform(scale, 0, 0, scale, 0, 0);
    ctx.clearRect(0, 0, W, H);
  }

  const isPostcard = doc.styleId === 'postcard';
  const isGallery = doc.styleId === 'gallery';
  const isHasselblad = doc.styleId === 'film' && doc.film.style === 'hasselblad';

  for (let i = 0; i < placed.length; i++) {
    const item = placed[i];
    if (item.hidden) continue;
    const asset = photoById[item.photoId];
    if (!asset) continue;
    if (vp) {
      const diag = Math.hypot(item.width, item.height) * 0.65;
      if (item.x + diag < vp.x || item.x - diag > vp.x + vp.w || item.y + diag < vp.y || item.y - diag > vp.y + vp.h) continue;
    }

    const inner = getPhotoInnerRect(doc, item);
    const ox = -item.width * 0.5;
    const oy = -item.height * 0.5;
    const ix = ox + inner.x;
    const iy = oy + inner.y;

    ctx.save();
    ctx.translate(item.x, item.y);
    ctx.rotate((item.rotation * Math.PI) / 180);

    if (isPostcard || doc.styleId==='film') {
      ctx.save();ctx.translate(ox,oy);
      drawPrint(ctx,imprint(doc,item,asset.dateTaken));
      ctx.restore();
    }

    // Hasselblad iconic twin left-edge V-notches + grease pencil
    if (isHasselblad) {
      const ns = Math.max(3, Math.min(item.width, item.height) * 0.024);
      ctx.fillStyle = doc.film.stockColor === 'ivoryLight' ? '#F5F2EB' : '#1E1D1B';
      for (const f of [0.14, 0.24]) {
        const ny = iy + inner.h * f;
        ctx.beginPath(); ctx.moveTo(ix - 1, ny - ns * 0.7); ctx.lineTo(ix + ns * 1.1, ny); ctx.lineTo(ix - 1, ny + ns * 0.7); ctx.closePath(); ctx.fill();
      }
      if (doc.film.heroGreasePencil && item.isHero) {
        ctx.strokeStyle = 'rgba(209,102,82,0.85)'; ctx.lineWidth = Math.max(2.5, Math.min(item.width, item.height) * 0.024);
        ctx.beginPath(); ctx.ellipse(0, 0, inner.w * 0.54, inner.h * 0.54, 0, 0, Math.PI * 2); ctx.stroke();
      }
    }

    ctx.restore();
  }

  // Optical Gaussian-blurred Atmosphere Masks
  drawAtmosphereCanvas(ctx, doc, W, H);

  for(const d of decorations)if(d.kind==='ephemera'){
    ctx.save();ctx.translate(d.x,d.y);
    drawPrint(ctx,decorationArt(doc,d,[])!);
    ctx.restore();
  }

  // Freeform Stickers, Tickets, Stamps & Multi-Line Text Blocks (universal across ALL templates!)
  if (doc.stickers && doc.stickers.length > 0) {
    const sortedStickers = [...doc.stickers].sort((a, b) => a.zIndex - b.zIndex);
    for (const st of sortedStickers) {
      if (vp) {
        const diag = Math.hypot(st.width, st.height) * 0.65;
        if (st.x + diag < vp.x || st.x - diag > vp.x + vp.w || st.y + diag < vp.y || st.y - diag > vp.y + vp.h) continue;
      }
      ctx.save();
      ctx.translate(st.x, st.y);
      ctx.rotate((st.rotation * Math.PI) / 180);
      ctx.translate(-st.width * 0.5, -st.height * 0.5);
      const marks = stickerArt(st);
      if (stickerNeedsShadow(st)) {
        const isVellum = st.variant === 'vellum';
        ctx.save();
        ctx.shadowColor = isVellum ? 'rgba(32,24,16,0.11)' : 'rgba(32,24,16,0.22)';
        ctx.shadowBlur = Math.max(3, (isVellum ? 8 : 12) * scale);
        ctx.shadowOffsetX = 1.5 * scale;
        ctx.shadowOffsetY = (isVellum ? 2.5 : 4.5) * scale;
        ctx.fillStyle = st.paperColor && st.paperColor !== 'transparent' ? st.paperColor : '#FCF9F2';
        ctx.beginPath();
        const first = marks[0];
        if (first?.kind === 'polygon' && first.points && first.points.length >= 6) {
          ctx.moveTo(first.points[0], first.points[1]);
          for (let pi = 2; pi < first.points.length; pi += 2) {
            ctx.lineTo(first.points[pi], first.points[pi + 1]);
          }
          ctx.closePath();
        } else {
          ctx.roundRect(0, 0, st.width, st.height, Math.min(st.width, st.height) * 0.03);
        }
        ctx.fill();
        ctx.restore();
      }
      drawPrint(ctx, marks);
      ctx.restore();
    }
  }

  // Master Canvas Outer Framing Border
  drawCanvasOuterFrame(ctx, doc, W, H);

  // Year-End Stamp Card
  if (doc.stamp.enabled) {
    const baseSize = Math.max(48, Math.min(W, H) * 0.032 * doc.stamp.scale);
    const margin = Math.min(W, H) * 0.055;
    let cx = W - margin; let cy = H - margin - baseSize * 0.9; let align: CanvasTextAlign = 'right';
    if (doc.stamp.position === 'top-center') { cx = W * 0.5; cy = margin + baseSize; align = 'center'; }
    else if (doc.stamp.position === 'center-overlay') { cx = W * 0.5; cy = H * 0.5; align = 'center'; }
    else if (doc.stamp.position === 'top-left') { cx = margin; cy = margin + baseSize; align = 'left'; }
    else if (doc.stamp.position === 'bottom-center') { cx = W * 0.5; cy = H - margin - baseSize * 0.9; align = 'center'; }

    if (doc.stamp.style === 'framedCard') {
      const cw = baseSize * 13.8; const ch = baseSize * 3.9;
      const rx = align === 'center' ? cx - cw * 0.5 : align === 'right' ? cx - cw : cx;
      drawFastShadow(ctx, rx, cy - ch * 0.5, cw, ch, 0, 8, 22, 0.34);
      ctx.fillStyle = 'rgba(252,249,242,0.95)'; ctx.fillRect(rx, cy - ch * 0.5, cw, ch);
      ctx.strokeStyle = hexToRgba(doc.stamp.inkColor, 0.22); ctx.lineWidth = 1.8;
      ctx.strokeRect(rx + 8, cy - ch * 0.5 + 8, cw - 16, ch - 16);
      cx = rx + cw * 0.5; align = 'center';
    }
    ctx.textAlign = align; ctx.textBaseline = 'middle';
    ctx.fillStyle = hexToRgba(doc.stamp.inkColor, 0.94);
    ctx.font = `400 ${baseSize}px "Hiragino Mincho ProN", "Songti SC", Georgia, serif`;
    ctx.fillText(doc.stamp.title, cx, cy - baseSize * 0.36);

    let sub = doc.stamp.subtitle;
    if (doc.stamp.showStats) {
      const total = placed.length;
      const hdr = Object.values(photoById).filter((p) => p.isHDR).length;
      const live = Object.values(photoById).filter((p) => p.isLive).length;
      const st = `${total} PHOTOS · ${hdr} HDR · ${live} LIVE`;
      sub = sub ? `${sub}  ·  ${st}` : st;
    }
    if (sub) {
      ctx.font = `400 ${baseSize * 0.26}px -apple-system, sans-serif`;
      ctx.fillStyle = hexToRgba(doc.stamp.inkColor, 0.66);
      ctx.fillText(sub, cx, cy + baseSize * 0.66);
    }
  }

  ctx.restore();
}

/** Combined single-canvas fallback helper */
export function renderBoardToCanvas(
  ctx: CanvasRenderingContext2D,
  doc: CollageDocument,
  placed: PlacedPhoto[],
  decorations: DecorativeLine[],
  photoById: Record<string, PhotoAsset>,
  boardScale: number,
  wantHiRes = false
) {
  const res = renderUnderlayCanvas(ctx, doc, placed, decorations, photoById, boardScale, { drawPhotos: true, wantHiRes });
  renderForegroundChromeCanvas(ctx, doc, placed, decorations, photoById, boardScale);
  return res;
}

/** Ultra-fast 120fps overlay pass (selection boxes, handles, lifted drag item, slice lines, Live badges) */
export function renderInteractiveOverlay(
  ctx: CanvasRenderingContext2D,
  opts: {
    doc: CollageDocument;
    placed: PlacedPhoto[];
    photoById: Record<string, PhotoAsset>;
    zoom: number;
    panX: number;
    panY: number;
    selectedPhotoId: string | null;
    draggingPhotoId: string | null;
    swapTargetPhotoId: string | null;
    dragOffsetX: number;
    dragOffsetY: number;
    playingLiveSet: Set<string>;
    freeform: boolean;
  }
) {
  const {
    doc, placed, photoById, zoom, panX, panY,
    selectedPhotoId, draggingPhotoId, swapTargetPhotoId,
    dragOffsetX, dragOffsetY, playingLiveSet, freeform,
  } = opts;
  const W = doc.canvas.logicalWidth;
  const H = doc.canvas.logicalHeight;

  ctx.save();
  ctx.translate(panX, panY);
  ctx.scale(zoom, zoom);

  if (doc.showLiveBadges) {
    for (let i = 0; i < placed.length; i++) {
      const p = placed[i];
      if (p.hidden || playingLiveSet.has(p.photoId)) continue;
      const asset = photoById[p.photoId];
      if (!asset?.isLive || p.width * zoom < 34) continue;
      const bx = p.x - p.width * 0.36;
      const by = p.y - p.height * 0.36;
      const r = Math.max(4.5, Math.min(9.5, 6.5 / Math.max(0.25, zoom)));
      ctx.fillStyle = 'rgba(255,252,245,0.88)';
      ctx.beginPath(); ctx.arc(bx, by, r, 0, Math.PI * 2); ctx.fill();
      ctx.strokeStyle = '#B86B4B'; ctx.lineWidth = r * 0.2;
      ctx.beginPath(); ctx.arc(bx, by, r * 0.56, 0, Math.PI * 2); ctx.stroke();
      ctx.fillStyle = '#B86B4B';
      ctx.beginPath(); ctx.arc(bx, by, r * 0.24, 0, Math.PI * 2); ctx.fill();
    }
  }

  if (draggingPhotoId) {
    const item = placed.find((p) => p.photoId === draggingPhotoId);
    if (item) {
      ctx.save();
      ctx.translate(item.x + dragOffsetX, item.y + dragOffsetY);
      ctx.rotate((item.rotation * Math.PI) / 180);
      ctx.strokeStyle = '#4A6274'; ctx.lineWidth = 2.5 / zoom; ctx.fillStyle = 'rgba(74,98,116,0.14)';
      ctx.fillRect(-item.width * 0.5, -item.height * 0.5, item.width, item.height);
      ctx.strokeRect(-item.width * 0.5, -item.height * 0.5, item.width, item.height);
      ctx.restore();
    }
  }

  if (swapTargetPhotoId && swapTargetPhotoId !== draggingPhotoId) {
    const target = placed.find((p) => p.photoId === swapTargetPhotoId);
    if (target) {
      ctx.save();
      ctx.translate(target.x, target.y);
      ctx.rotate((target.rotation * Math.PI) / 180);
      ctx.strokeStyle = '#4A6274'; ctx.lineWidth = 3 / zoom;
      ctx.setLineDash([8 / zoom, 5 / zoom]); ctx.fillStyle = 'rgba(74,98,116,0.16)';
      ctx.fillRect(-target.width * 0.5, -target.height * 0.5, target.width, target.height);
      ctx.strokeRect(-target.width * 0.5, -target.height * 0.5, target.width, target.height);
      ctx.restore();
    }
  }

  if (selectedPhotoId && !draggingPhotoId) {
    const sel = placed.find((p) => p.photoId === selectedPhotoId);
    if (sel) {
      ctx.save();
      ctx.translate(sel.x, sel.y);
      ctx.rotate((sel.rotation * Math.PI) / 180);
      ctx.strokeStyle = '#4A6274'; ctx.lineWidth = 2.0 / zoom;
      ctx.strokeRect(-sel.width * 0.5, -sel.height * 0.5, sel.width, sel.height);
      if (freeform) {
        const hs = 6 / zoom;
        ctx.fillStyle = '#FCFBF8'; ctx.strokeStyle = '#4A6274'; ctx.lineWidth = 1.6 / zoom;
        for (const [cx, cy] of [[-sel.width * 0.5, -sel.height * 0.5], [sel.width * 0.5, -sel.height * 0.5], [sel.width * 0.5, sel.height * 0.5], [-sel.width * 0.5, sel.height * 0.5]]) {
          ctx.beginPath(); ctx.arc(cx, cy, hs, 0, Math.PI * 2); ctx.fill(); ctx.stroke();
        }
        const rotDist = 26 / zoom;
        ctx.beginPath(); ctx.moveTo(0, -sel.height * 0.5); ctx.lineTo(0, -sel.height * 0.5 - rotDist); ctx.stroke();
        ctx.beginPath(); ctx.arc(0, -sel.height * 0.5 - rotDist, hs * 1.1, 0, Math.PI * 2); ctx.fill(); ctx.stroke();
      }
      ctx.restore();
    }
  }

  if (doc.slice.enabled && doc.slice.showGuides && (doc.slice.rows > 1 || doc.slice.cols > 1)) {
    const slices = computeSlices(W, H, doc.slice);
    ctx.strokeStyle = 'rgba(255,253,248,0.92)'; ctx.lineWidth = 4.2 / zoom;
    ctx.beginPath();
    for (const rc of doc.slice.rowCuts) { const y = rc * H; ctx.moveTo(0, y); ctx.lineTo(W, y); }
    for (const cc of doc.slice.colCuts) { const x = cc * W; ctx.moveTo(x, 0); ctx.lineTo(x, H); }
    ctx.stroke();

    ctx.strokeStyle = '#2E475B'; ctx.lineWidth = 2.6 / zoom; ctx.setLineDash([12 / zoom, 7 / zoom]);
    ctx.beginPath();
    for (const rc of doc.slice.rowCuts) { const y = rc * H; ctx.moveTo(0, y); ctx.lineTo(W, y); }
    for (const cc of doc.slice.colCuts) { const x = cc * W; ctx.moveTo(x, 0); ctx.lineTo(x, H); }
    ctx.stroke(); ctx.setLineDash([]);

    const pillSize = Math.max(22, 26 / zoom);
    ctx.font = `600 ${Math.max(11, 13 / zoom)}px -apple-system, sans-serif`;
    ctx.textAlign = 'center'; ctx.textBaseline = 'middle';
    for (const sl of slices) {
      const bx = sl.x + 14 / zoom + pillSize * 0.5;
      const by = sl.y + 14 / zoom + pillSize * 0.5;
      ctx.fillStyle = 'rgba(43,40,37,0.78)';
      ctx.beginPath(); ctx.arc(bx, by, pillSize * 0.5, 0, Math.PI * 2); ctx.fill();
      ctx.fillStyle = '#FCFBF8';
      ctx.fillText(sl.label, bx, by + 0.5 / zoom);
    }
  }

  ctx.strokeStyle = 'rgba(43,40,37,0.12)'; ctx.lineWidth = 1 / zoom;
  ctx.strokeRect(0, 0, W, H);
  ctx.restore();
}

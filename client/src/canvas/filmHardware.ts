import type { CollageDocument, DecorativeLine } from '@shared/types';
import { FILM_STOCKS, normalizeFilmCartridge } from '@shared/palettes';
import { CANISTER_ANCHOR, getCanisterPBRImage } from './pbrProps';

type Ctx = CanvasRenderingContext2D;

function roundRectPath(ctx: Ctx, x: number, y: number, w: number, h: number, r: number) {
  const rr = Math.min(r, w * 0.5, h * 0.5);
  ctx.beginPath();
  ctx.roundRect(x, y, w, h, Math.max(0, rr));
}

/**
 * Draws the contoured 35mm S-curve film leader tongue.
 * Drawn inside local horizontal strip coordinates where strip occupies [0, totalW] x [0, h].
 * When side === 'start', tongue points left from x = len to x = 0.
 * When side === 'end', tongue is mirrored pointing right from x = totalW - len to x = totalW.
 */
function drawLeaderTongue(
  ctx: Ctx,
  len: number,
  h: number,
  baseColor: string,
  edgeInk: string,
  lightboxGlow: boolean,
  sprocketCut: string,
  showSprockets: boolean,
  perfScale: number,
  side: 'start' | 'end',
  totalW: number,
  scale: number
) {
  if (len <= 4 || h <= 4) return;
  ctx.save();
  if (side === 'end') {
    ctx.translate(totalW, 0);
    ctx.scale(-1, 1);
  }

  const rNose = Math.min(h * 0.085, len * 0.14);
  const tipH = h * 0.50;
  const sStart = len * 0.24;
  const sEnd = len * 0.72;

  const p = new Path2D();
  p.moveTo(len + 1.5, 0);
  p.lineTo(rNose, 0);
  p.quadraticCurveTo(0, 0, 0, rNose);
  p.lineTo(0, tipH - rNose);
  p.quadraticCurveTo(0, tipH, rNose, tipH);
  p.lineTo(sStart, tipH);
  p.bezierCurveTo(
    sStart + (sEnd - sStart) * 0.52, tipH,
    sStart + (sEnd - sStart) * 0.42, h,
    sEnd, h
  );
  p.lineTo(len + 1.5, h);
  p.closePath();

  // Backlit warm light-bleed halo beneath tongue on light-table mode, otherwise crisp contact shadow
  ctx.save();
  if (lightboxGlow) {
    ctx.shadowColor = 'rgba(255,248,220,0.82)';
    ctx.shadowBlur = Math.max(4, h * 0.068 * scale);
    ctx.shadowOffsetX = 0;
    ctx.shadowOffsetY = 0;
    ctx.fillStyle = baseColor;
    ctx.fill(p);
  }
  ctx.shadowColor = lightboxGlow ? 'rgba(42,32,20,0.18)' : 'rgba(28,20,12,0.32)';
  ctx.shadowBlur = Math.max(2, h * (lightboxGlow ? 0.025 : 0.045) * scale);
  ctx.shadowOffsetX = h * 0.008 * scale;
  ctx.shadowOffsetY = h * (lightboxGlow ? 0.012 : 0.024) * scale;
  ctx.fillStyle = baseColor;
  ctx.fill(p);
  ctx.restore();

  // Acetate surface shading & glossy film sheen
  ctx.save();
  ctx.clip(p);
  const bodyGrad = ctx.createLinearGradient(0, 0, 0, h);
  bodyGrad.addColorStop(0, 'rgba(255,248,232,0.13)');
  bodyGrad.addColorStop(0.24, 'rgba(255,255,255,0.03)');
  bodyGrad.addColorStop(0.76, 'rgba(10,7,4,0.06)');
  bodyGrad.addColorStop(1, 'rgba(10,7,4,0.26)');
  ctx.fillStyle = bodyGrad;
  ctx.fillRect(0, 0, len + 2, h);

  const sheen = ctx.createLinearGradient(0, h * 0.1, len * 0.9, h * 0.85);
  sheen.addColorStop(0, 'rgba(255,245,220,0)');
  sheen.addColorStop(0.42, 'rgba(255,248,232,0.08)');
  sheen.addColorStop(0.55, 'rgba(255,248,232,0)');
  ctx.fillStyle = sheen;
  ctx.fillRect(0, 0, len + 2, h);

  ctx.strokeStyle = 'rgba(255,237,219,0.24)';
  ctx.lineWidth = Math.max(0.6, h * 0.006);
  ctx.beginPath(); ctx.moveTo(0, h * 0.01); ctx.lineTo(len + 1, h * 0.01); ctx.stroke();
  ctx.restore();

  if (showSprockets) {
    const rim = h * 0.15;
    const ph = rim * 0.44 * perfScale;
    const pw = ph * 0.78;
    const step = rim * 0.82;
    const topCount = Math.max(2, Math.floor((len - rim * 0.3) / step));
    const holeColor = lightboxGlow ? '#FFFDF9' : sprocketCut;

    const punch = (cx: number, cy: number) => {
      const px = cx - pw * 0.5;
      const py = cy - ph * 0.5;
      if (lightboxGlow) {
        ctx.save();
        ctx.shadowColor = 'rgba(255,246,214,0.92)';
        ctx.shadowBlur = Math.max(3, rim * 0.30 * scale);
        ctx.fillStyle = 'rgba(255,249,226,0.52)';
        roundRectPath(ctx, px - rim * 0.05, py - rim * 0.05, pw + rim * 0.10, ph + rim * 0.10, ph * 0.32);
        ctx.fill();
        ctx.restore();
      }
      ctx.fillStyle = 'rgba(8,6,4,0.68)';
      roundRectPath(ctx, px - rim * 0.04, py - rim * 0.045, pw + rim * 0.08, ph + rim * 0.09, ph * 0.24);
      ctx.fill();
      ctx.fillStyle = holeColor;
      roundRectPath(ctx, px, py, pw, ph, ph * 0.20);
      ctx.fill();
      ctx.strokeStyle = lightboxGlow ? 'rgba(255,244,210,0.68)' : 'rgba(191,175,142,0.38)';
      ctx.lineWidth = Math.max(0.4, rim * 0.025);
      ctx.stroke();
    };

    for (let i = 0; i < topCount; i++) {
      const cx = len - (i + 0.5) * step;
      if (cx - pw * 0.5 < rNose * 0.55) break;
      punch(cx, rim * 0.35);
    }
    const bottomCount = Math.max(1, Math.floor((len - sEnd - rim * 0.1) / step));
    for (let i = 0; i < bottomCount; i++) {
      const cx = len - (i + 0.5) * step;
      if (cx - pw * 0.5 < sEnd + rim * 0.12) break;
      punch(cx, h - rim * 0.35);
    }
  }

  // Crisp edge marking text along the inner tongue lane (un-mirrored when placed at end!)
  ctx.save();
  const tx = len * 0.54;
  const ty = h * 0.31;
  if (side === 'end') {
    ctx.translate(tx, ty);
    ctx.scale(-1, 1);
    ctx.translate(-tx, -ty);
  }
  const fs = Math.max(5, Math.min(h * 0.068, len * 0.105));
  ctx.font = `600 ${fs}px Menlo, monospace`;
  ctx.fillStyle = edgeInk;
  ctx.globalAlpha = 0.78;
  ctx.textAlign = 'center';
  ctx.textBaseline = 'middle';
  ctx.fillText(side === 'start' ? 'START ▶' : '◀ END', tx, ty);
  ctx.restore();

  ctx.restore();
}

interface Stock2DPalette {
  body: string;
  secondaryBand?: string;
  headerBand: string;
  ink: string;
  accent: string;
  brand: string;
  brandColor?: string;
  series?: string;
  seriesColor?: string;
  iso: string;
  isoColor?: string;
  sub: string;
  exp: string;
  dxBg: string;
  seedOffset: number;
}

const CANISTER_PALETTES_2D: Record<string, Stock2DPalette> = {
  kodakGold200: {
    body: '#F4B41A',
    headerBand: '#161412',
    ink: '#151311',
    accent: '#C9241B',
    brand: 'Kodak',
    series: 'GOLD',
    seriesColor: '#C9241B',
    iso: '200',
    sub: 'GB 135-36 · color print film',
    exp: '36 exp.',
    dxBg: '#161412',
    seedOffset: 0,
  },
  kodakPortra400: {
    body: '#D1AD64',
    headerBand: '#2A221B',
    ink: '#2A1E14',
    accent: '#C92A1E',
    brand: 'Kodak',
    brandColor: '#F7D469',
    series: 'PORTRA',
    seriesColor: '#2A1E14',
    iso: '400',
    isoColor: '#C92A1E',
    sub: 'PROFESSIONAL COLOR NEGATIVE',
    exp: '36 exp.',
    dxBg: '#191614',
    seedOffset: 1,
  },
  kodakUltramax400: {
    body: '#F4B618',
    secondaryBand: '#16469A',
    headerBand: '#141416',
    ink: '#11100E',
    accent: '#CA231A',
    brand: 'Kodak',
    series: 'ULTRAMAX',
    seriesColor: '#FFFFFF',
    iso: '400',
    sub: '35mm color print film · GC',
    exp: '36 exp.',
    dxBg: '#141416',
    seedOffset: 2,
  },
  fujiSuperia400: {
    body: '#0D6A47',
    secondaryBand: '#083B28',
    headerBand: '#093E2A',
    ink: '#F7F6F0',
    accent: '#DF2826',
    brand: 'FUJIFILM',
    series: 'SUPERIA X-TRA',
    seriesColor: '#E7F3E6',
    iso: '400',
    sub: 'CH 135-36 · PROCESS C-41',
    exp: '36 exp.',
    dxBg: '#0B1611',
    seedOffset: 3,
  },
  ilfordHp5: {
    body: '#DFDDD6',
    secondaryBand: '#151517',
    headerBand: '#151517',
    ink: '#151517',
    accent: '#A5A9AF',
    brand: 'ILFORD',
    brandColor: '#F7F7F5',
    series: 'HP5 PLUS',
    seriesColor: '#4B4D52',
    iso: '400',
    sub: 'BLACK & WHITE · 36 EXP',
    exp: '36 exp.',
    dxBg: '#141416',
    seedOffset: 4,
  },
  cinestill800t: {
    body: '#E5DDD0',
    secondaryBand: '#B62A22',
    headerBand: '#1D1A18',
    ink: '#1D1A18',
    accent: '#B62A22',
    brand: 'CineStill',
    brandColor: '#F7F3EA',
    series: 'TUNGSTEN',
    seriesColor: '#1D1A18',
    iso: '800T',
    isoColor: '#B62A22',
    sub: 'MOTION PICTURE · C-41',
    exp: '36 exp.',
    dxBg: '#171514',
    seedOffset: 5,
  },
};

/**
 * Draws an authentic 35mm film canister in either 3D PBR Beta mode (`usePbr3D === true`)
 * or upgraded Classic 2D handcrafted mode (ALL 6 real film stocks, upright un-mirrored text in both start & end!).
 */
function drawFilmCanister3D(
  ctx: Ctx,
  slotX: number,
  slotW: number,
  stripH: number,
  kind: string,
  _filmLabel: string,
  side: 'start' | 'end',
  scale: number,
  usePbr3D: boolean
) {
  if (slotW <= 8 || stripH <= 8) return;
  const normKind = normalizeFilmCartridge(kind);
  const lipSide: 'left' | 'right' = side === 'start' ? 'right' : 'left';

  if (usePbr3D && normKind !== 'none') {
    const stripSpanV = CANISTER_ANCHOR.stripBotV - CANISTER_ANCHOR.stripTopV;
    const spriteH = stripH / stripSpanV;
    const spriteW = spriteH * CANISTER_ANCHOR.aspect;
    const pbr = getCanisterPBRImage(normKind, lipSide, spriteW * scale);
    if (pbr) {
      const seamX = side === 'start' ? slotX + slotW : slotX;
      const seamU = side === 'start' ? CANISTER_ANCHOR.seamURight : CANISTER_ANCHOR.seamULeft;
      const spriteX = seamX - seamU * spriteW;
      const spriteY = -CANISTER_ANCHOR.stripTopV * spriteH;

      const aoW = stripH * 0.24;
      ctx.save();
      const ao = ctx.createLinearGradient(seamX, 0, side === 'start' ? seamX + aoW : seamX - aoW, 0);
      ao.addColorStop(0, 'rgba(6,5,4,0.64)');
      ao.addColorStop(0.42, 'rgba(12,9,6,0.20)');
      ao.addColorStop(1, 'rgba(12,9,6,0)');
      ctx.fillStyle = ao;
      ctx.fillRect(side === 'start' ? seamX - 1 : seamX - aoW, 0, aoW + 1, stripH);
      ctx.restore();

      ctx.drawImage(pbr, spriteX, spriteY, spriteW, spriteH);
      return;
    }
  }

  // Upgraded Classic 2D — zero mirroring! Lip sits cleanly on right edge for 'start' and left edge for 'end'.
  const pal = CANISTER_PALETTES_2D[normKind] ?? CANISTER_PALETTES_2D.kodakGold200;
  const lipRight = side === 'start';
  ctx.save();
  ctx.translate(slotX, 0);

  const lipW = Math.min(slotW * 0.14, stripH * 0.105);
  const cylW = Math.min(slotW - lipW * 0.85, stripH * 0.72);
  const cylX = lipRight ? slotW - lipW * 0.78 - cylW : lipW * 0.78;
  const lipX = lipRight ? slotW - lipW - 3 : -1;
  const canH = stripH * 1.18;
  const canTop = (stripH - canH) * 0.5;
  const canBot = canTop + canH;
  const capH = canH * 0.082;
  const arc = cylW * 0.048;
  const spoolW = cylW * 0.37;
  const spoolH = canH * 0.135;
  const spoolX = cylX + (cylW - spoolW) * 0.5;
  const spoolTop = canTop - spoolH + arc * 0.35;

  // 1. Soft Ambient Occlusion shadow onto the emerging film strip at the velvet mouth
  const seamX = lipRight ? slotW : 0;
  const aoDir = lipRight ? 1 : -1;
  const mouthAO = ctx.createLinearGradient(seamX, 0, seamX + aoDir * cylW * 0.28, 0);
  mouthAO.addColorStop(0, 'rgba(8,6,4,0.62)');
  mouthAO.addColorStop(0.42, 'rgba(12,9,6,0.22)');
  mouthAO.addColorStop(1, 'rgba(12,9,6,0)');
  ctx.fillStyle = mouthAO;
  ctx.fillRect(lipRight ? slotW - 2 : -cylW * 0.28, 0, cylW * 0.28 + 2, stripH);

  // 2. Dual-layer soft Gaussian cast shadow beneath the canister silhouette
  const drawCanisterSilhouette = () => {
    ctx.beginPath();
    ctx.roundRect(cylX, canTop, cylW, canH, arc * 1.2);
    ctx.roundRect(spoolX, spoolTop, spoolW, spoolH + 4, spoolW * 0.12);
    ctx.roundRect(lipX, 0, lipW + 4, stripH, 2);
  };
  ctx.save();
  ctx.shadowColor = 'rgba(22,16,10,0.32)';
  ctx.shadowBlur = Math.max(4, stripH * 0.072 * scale);
  ctx.shadowOffsetX = stripH * 0.022 * scale;
  ctx.shadowOffsetY = stripH * 0.044 * scale;
  ctx.fillStyle = '#181512';
  drawCanisterSilhouette();
  ctx.fill();
  ctx.restore();

  ctx.save();
  ctx.shadowColor = 'rgba(18,12,8,0.26)';
  ctx.shadowBlur = Math.max(2, stripH * 0.018 * scale);
  ctx.shadowOffsetX = stripH * 0.005 * scale;
  ctx.shadowOffsetY = stripH * 0.010 * scale;
  ctx.fillStyle = '#181512';
  drawCanisterSilhouette();
  ctx.fill();
  ctx.restore();

  // 3. Light-trap velvet lip flange
  const flangeGrad = ctx.createLinearGradient(lipX, 0, lipX + lipW + 4, 0);
  if (lipRight) {
    flangeGrad.addColorStop(0, '#080706');
    flangeGrad.addColorStop(0.25, '#1D1B19');
    flangeGrad.addColorStop(0.45, '#544F4A');
    flangeGrad.addColorStop(0.72, '#282522');
    flangeGrad.addColorStop(1, '#0C0B0A');
  } else {
    flangeGrad.addColorStop(0, '#0C0B0A');
    flangeGrad.addColorStop(0.28, '#282522');
    flangeGrad.addColorStop(0.55, '#544F4A');
    flangeGrad.addColorStop(0.75, '#1D1B19');
    flangeGrad.addColorStop(1, '#080706');
  }
  ctx.fillStyle = flangeGrad;
  roundRectPath(ctx, lipX, canTop + capH * 0.55, lipW + 4, canH - capH * 1.1, lipW * 0.25);
  ctx.fill();
  ctx.fillStyle = '#090808';
  ctx.fillRect(lipRight ? lipX + lipW * 0.56 + 3 : lipX + 1.5, canTop + capH * 0.9, lipW * 0.44, canH - capH * 1.8);

  // 4. Protruding top knurled spool core
  const spGrad = ctx.createLinearGradient(spoolX, 0, spoolX + spoolW, 0);
  spGrad.addColorStop(0, '#0B0B0C');
  spGrad.addColorStop(0.20, '#323438');
  spGrad.addColorStop(0.32, '#5F6166');
  spGrad.addColorStop(0.45, '#25262A');
  spGrad.addColorStop(0.82, '#0F1012');
  spGrad.addColorStop(1, '#2D2E32');
  ctx.fillStyle = spGrad;
  ctx.beginPath();
  ctx.moveTo(spoolX, canTop + 3);
  ctx.lineTo(spoolX, spoolTop + arc * 0.6);
  ctx.ellipse(spoolX + spoolW * 0.5, spoolTop + arc * 0.6, spoolW * 0.5, arc * 0.62, 0, Math.PI, 0, false);
  ctx.lineTo(spoolX + spoolW, canTop + 3);
  ctx.closePath();
  ctx.fill();
  for (let i = 1; i < 7; i++) {
    const fx = spoolX + (spoolW * i) / 7;
    ctx.strokeStyle = i <= 2 ? 'rgba(255,252,244,0.20)' : 'rgba(0,0,0,0.45)';
    ctx.lineWidth = Math.max(0.5, spoolW * 0.025);
    ctx.beginPath(); ctx.moveTo(fx, spoolTop + arc * 0.95); ctx.lineTo(fx, canTop - 1); ctx.stroke();
  }
  ctx.fillStyle = '#1E1F22';
  ctx.beginPath();
  ctx.ellipse(spoolX + spoolW * 0.5, spoolTop + arc * 0.6, spoolW * 0.5, arc * 0.62, 0, 0, Math.PI * 2);
  ctx.fill();
  ctx.strokeStyle = 'rgba(255,255,255,0.22)';
  ctx.lineWidth = Math.max(0.5, cylW * 0.01);
  ctx.stroke();

  const bSpoolW = spoolW * 0.72;
  ctx.fillStyle = '#1A1A1D';
  ctx.beginPath();
  ctx.ellipse(cylX + cylW * 0.5, canBot + arc * 0.55, bSpoolW * 0.5, arc * 0.5, 0, 0, Math.PI);
  ctx.fill();

  // 5. Painted metal barrel with authentic 6-stock graphics (strictly upright & un-mirrored!)
  const bodyTop = canTop + capH * 0.85;
  const bodyH = canH - capH * 1.7;
  const barrel = new Path2D();
  barrel.moveTo(cylX, bodyTop);
  barrel.quadraticCurveTo(cylX + cylW * 0.5, bodyTop - arc * 0.6, cylX + cylW, bodyTop);
  barrel.lineTo(cylX + cylW, bodyTop + bodyH);
  barrel.quadraticCurveTo(cylX + cylW * 0.5, bodyTop + bodyH + arc * 0.65, cylX, bodyTop + bodyH);
  barrel.closePath();

  ctx.save();
  ctx.clip(barrel);

  // Base color
  ctx.fillStyle = pal.body;
  ctx.fillRect(cylX, bodyTop - arc, cylW, bodyH + arc * 2);

  // Top & bottom crimp collar borders
  ctx.fillStyle = pal.headerBand;
  ctx.fillRect(cylX, bodyTop - arc, cylW, bodyH * 0.075 + arc);
  ctx.fillRect(cylX, bodyTop + bodyH * 0.925, cylW, bodyH * 0.085 + arc);

  // DX strip sits on the lip side
  const dxW = cylW * 0.19;
  const dxX = lipRight ? cylX + cylW - dxW - cylW * 0.025 : cylX + cylW * 0.025;
  const labelLeft = lipRight ? cylX : dxX + dxW;
  const labelW = cylW - dxW - cylW * 0.025;

  // Per-stock authentic color blocking
  if (normKind === 'kodakUltramax400') {
    const blueW = labelW * 0.22;
    const blueX = lipRight ? labelLeft + labelW - blueW : labelLeft;
    ctx.fillStyle = pal.secondaryBand!;
    ctx.fillRect(blueX, bodyTop + bodyH * 0.075, blueW, bodyH * 0.85);
    ctx.fillStyle = pal.accent;
    ctx.fillRect(lipRight ? blueX - cylW * 0.018 : blueX + blueW, bodyTop + bodyH * 0.075, cylW * 0.018, bodyH * 0.85);
  } else if (normKind === 'ilfordHp5') {
    const blkW = labelW * 0.26;
    const blkX = lipRight ? labelLeft : labelLeft + labelW - blkW;
    ctx.fillStyle = pal.secondaryBand!;
    ctx.fillRect(blkX, bodyTop + bodyH * 0.075, blkW, bodyH * 0.85);
  } else if (normKind === 'cinestill800t') {
    const redW = labelW * 0.26;
    const redX = lipRight ? labelLeft : labelLeft + labelW - redW;
    ctx.fillStyle = pal.secondaryBand!;
    ctx.fillRect(redX, bodyTop + bodyH * 0.075, redW, bodyH * 0.85);
  } else if (normKind === 'kodakPortra400') {
    const badgeW = labelW * 0.24;
    const badgeX = lipRight ? labelLeft + labelW * 0.02 : labelLeft + labelW - badgeW - labelW * 0.02;
    ctx.fillStyle = pal.accent;
    ctx.fillRect(badgeX, bodyTop + bodyH * 0.30, badgeW, bodyH * 0.40);
  } else if (normKind === 'fujiSuperia400') {
    ctx.fillStyle = pal.secondaryBand!;
    ctx.fillRect(labelLeft + labelW * 0.56, bodyTop + bodyH * 0.075, labelW * 0.16, bodyH * 0.85);
    ctx.fillStyle = pal.accent;
    ctx.fillRect(labelLeft + labelW * 0.62, bodyTop + bodyH * 0.11, labelW * 0.08, bodyH * 0.16);
  } else {
    // Kodak Gold 200 crimson & dark accent edge strips
    const stripeX = lipRight ? labelLeft : labelLeft + labelW - labelW * 0.12;
    ctx.fillStyle = pal.headerBand;
    ctx.fillRect(stripeX, bodyTop + bodyH * 0.075, labelW * 0.085, bodyH * 0.85);
    ctx.fillStyle = pal.accent;
    ctx.fillRect(lipRight ? stripeX + labelW * 0.085 : stripeX - labelW * 0.032, bodyTop + bodyH * 0.075, labelW * 0.032, bodyH * 0.85);
  }

  // DX conductive matrix strip
  ctx.fillStyle = pal.dxBg;
  ctx.fillRect(dxX, bodyTop + bodyH * 0.075, dxW, bodyH * 0.85);
  const padY = bodyTop + bodyH * 0.12;
  const cellH = (bodyH * 0.38) / 6;
  const cellW = dxW * 0.36;
  for (let r = 0; r < 6; r++) {
    for (let c = 0; c < 2; c++) {
      const conductive = r === 0 || ((r * 3 + c * 5 + pal.seedOffset) % 3) !== 0;
      const gx = dxX + dxW * 0.10 + c * (cellW + dxW * 0.08);
      const gy = padY + r * cellH;
      if (conductive) {
        const sg = ctx.createLinearGradient(gx, gy, gx + cellW, gy + cellH);
        sg.addColorStop(0, '#E4E6EA');
        sg.addColorStop(0.5, '#A2A6AE');
        sg.addColorStop(1, '#ECEDF0');
        ctx.fillStyle = sg;
      } else {
        ctx.fillStyle = '#1E1D1B';
      }
      ctx.fillRect(gx, gy + 1, cellW, Math.max(1, cellH - 2));
    }
  }
  ctx.save();
  ctx.translate(dxX + dxW * 0.5, bodyTop + bodyH * 0.74);
  ctx.rotate(Math.PI * 0.5);
  ctx.fillStyle = '#F2EDE2';
  ctx.font = `600 ${Math.max(4, dxW * 0.34)}px Menlo, monospace`;
  ctx.textAlign = 'center';
  ctx.textBaseline = 'middle';
  ctx.fillText(`${pal.iso}  ${pal.exp}`, 0, 0);
  ctx.restore();

  // Accent divider beside DX strip
  ctx.fillStyle = pal.accent;
  ctx.fillRect(lipRight ? dxX - Math.max(1.2, cylW * 0.022) : dxX + dxW, bodyTop + bodyH * 0.075, Math.max(1.2, cylW * 0.022), bodyH * 0.85);

  // Main printed typography rotated +90° (always upright, never mirrored!)
  const textCenterX = labelLeft + labelW * (normKind === 'kodakGold200' ? 0.56 : normKind === 'kodakUltramax400' ? (lipRight ? 0.40 : 0.60) : 0.50);
  ctx.save();
  ctx.translate(textCenterX, bodyTop + bodyH * 0.50);
  ctx.rotate(Math.PI * 0.5);

  const isSideBrand = normKind === 'ilfordHp5' || normKind === 'cinestill800t' || normKind === 'kodakPortra400';
  const brandFs = isSideBrand
    ? Math.max(5.0, Math.min(bodyH * 0.12, labelW * 0.175))
    : Math.max(5.5, Math.min(bodyH * 0.135, labelW * 0.215));
  ctx.textAlign = 'center';
  ctx.textBaseline = 'middle';
  ctx.fillStyle = pal.brandColor ?? pal.ink;
  ctx.font = `700 ${brandFs}px "Helvetica Neue", "Avenir Next", sans-serif`;
  const brandOffY = isSideBrand
    ? (lipRight ? labelW * 0.365 : -labelW * 0.365)
    : -labelW * 0.24;
  ctx.fillText(pal.brand, 0, brandOffY, bodyH * 0.72);

  if (pal.series) {
    const serFs = Math.max(4.5, Math.min(bodyH * 0.072, labelW * 0.11));
    ctx.fillStyle = pal.seriesColor ?? pal.accent;
    ctx.font = `700 ${serFs}px "Helvetica Neue", "Avenir Next", sans-serif`;
    const serOffY =
      normKind === 'kodakUltramax400'
        ? (lipRight ? -labelW * 0.49 : labelW * 0.49)
        : -labelW * 0.075;
    ctx.fillText(pal.series, 0, serOffY, bodyH * 0.74);
  }

  const isoFs = Math.max(7.5, Math.min(bodyH * 0.22, labelW * 0.32));
  ctx.fillStyle = pal.isoColor ?? pal.ink;
  ctx.font = `700 ${isoFs}px "Helvetica Neue", "DIN Alternate", sans-serif`;
  ctx.fillText(pal.iso, 0, normKind === 'kodakPortra400' ? labelW * 0.08 : normKind === 'kodakUltramax400' ? (lipRight ? 0.02 * labelW : 0.01 * labelW) : labelW * 0.09, bodyH * 0.66);

  const subFs = Math.max(4, Math.min(bodyH * 0.044, labelW * 0.072));
  ctx.fillStyle = pal.ink;
  ctx.globalAlpha = 0.78;
  ctx.font = `500 ${subFs}px Menlo, monospace`;
  ctx.fillText(pal.sub, 0, normKind === 'kodakUltramax400' ? (lipRight ? labelW * 0.21 : labelW * 0.23) : labelW * 0.29, bodyH * 0.70);
  ctx.restore();

  // Horizontal brushed-metal micro texture
  ctx.fillStyle = 'rgba(255,255,255,0.032)';
  for (let y = bodyTop; y < bodyTop + bodyH; y += Math.max(2.5, bodyH * 0.018)) {
    ctx.fillRect(cylX, y, cylW, 0.7);
  }

  // 3D cylindrical lighting wrap (controlled specular so brand typography stays crisp!)
  const cylLight = ctx.createLinearGradient(cylX, 0, cylX + cylW, 0);
  cylLight.addColorStop(0.00, 'rgba(8,6,4,0.62)');
  cylLight.addColorStop(0.11, 'rgba(8,6,4,0.28)');
  cylLight.addColorStop(0.24, 'rgba(255,250,235,0.07)');
  cylLight.addColorStop(0.32, 'rgba(255,253,244,0.20)');
  cylLight.addColorStop(0.40, 'rgba(255,252,240,0.08)');
  cylLight.addColorStop(0.60, 'rgba(0,0,0,0.02)');
  cylLight.addColorStop(0.79, 'rgba(8,6,4,0.24)');
  cylLight.addColorStop(0.93, 'rgba(8,6,4,0.52)');
  cylLight.addColorStop(1.00, 'rgba(255,244,218,0.14)');
  ctx.fillStyle = cylLight;
  ctx.fillRect(cylX, bodyTop - arc, cylW, bodyH + arc * 2);

  const topAO = ctx.createLinearGradient(0, bodyTop, 0, bodyTop + bodyH * 0.06);
  topAO.addColorStop(0, 'rgba(0,0,0,0.36)');
  topAO.addColorStop(1, 'rgba(0,0,0,0)');
  ctx.fillStyle = topAO;
  ctx.fillRect(cylX, bodyTop - arc, cylW, bodyH * 0.08 + arc);
  ctx.restore();

  // 6. Glossy lacquered black steel crimped end-caps
  const drawCap = (isTop: boolean) => {
    const cy = isTop ? canTop + capH * 0.45 : canBot - capH * 0.45;
    const capPath = new Path2D();
    const y0 = isTop ? canTop : canBot - capH;
    const y1 = isTop ? canTop + capH : canBot;
    capPath.moveTo(cylX - 1.5, y0);
    capPath.quadraticCurveTo(cylX + cylW * 0.5, y0 + (isTop ? -arc * 0.85 : -arc * 0.35), cylX + cylW + 1.5, y0);
    capPath.lineTo(cylX + cylW + 1.5, y1);
    capPath.quadraticCurveTo(cylX + cylW * 0.5, y1 + (isTop ? -arc * 0.5 : arc * 0.85), cylX - 1.5, y1);
    capPath.closePath();

    const cg = ctx.createLinearGradient(cylX - 1.5, 0, cylX + cylW + 1.5, 0);
    cg.addColorStop(0.00, '#070708');
    cg.addColorStop(0.18, '#2C2C30');
    cg.addColorStop(0.28, '#83858C');
    cg.addColorStop(0.36, '#262629');
    cg.addColorStop(0.76, '#0A0A0C');
    cg.addColorStop(0.92, '#34353A');
    cg.addColorStop(1.00, '#101012');
    ctx.fillStyle = cg;
    ctx.fill(capPath);

    ctx.strokeStyle = 'rgba(255,252,245,0.38)';
    ctx.lineWidth = Math.max(0.7, capH * 0.12);
    ctx.beginPath();
    const beadY = isTop ? y1 - capH * 0.22 : y0 + capH * 0.22;
    ctx.moveTo(cylX, beadY);
    ctx.quadraticCurveTo(cylX + cylW * 0.5, beadY + (isTop ? -arc * 0.45 : arc * 0.45), cylX + cylW, beadY);
    ctx.stroke();

    if (isTop) {
      ctx.fillStyle = '#18181A';
      ctx.beginPath();
      ctx.ellipse(cylX + cylW * 0.5, cy - capH * 0.28, cylW * 0.506, arc * 0.78, 0, 0, Math.PI * 2);
      ctx.fill();
      ctx.strokeStyle = 'rgba(255,252,246,0.26)';
      ctx.lineWidth = Math.max(0.5, capH * 0.08);
      ctx.stroke();
    }
  };

  drawCap(true);
  drawCap(false);
  ctx.restore();
}

/**
 * Renders contoured 35mm leader tongue and/or authentic 35mm film canister
 * attached to a film strip decoration in its local horizontal frame [0, w] x [0, h].
 */
export function drawFilmHardware(
  ctx: Ctx,
  d: DecorativeLine,
  cfg: CollageDocument['film'],
  scale: number,
  usePbr3D = false
) {
  const lead = d.leadWidth ?? 0;
  const tail = d.tailWidth ?? 0;
  if (lead <= 0 && tail <= 0) return;

  const v = d.orientation === 'vertical';
  const w = v ? d.height : d.width;
  const h = v ? d.width : d.height;
  const stock = FILM_STOCKS[cfg.stockColor] ?? FILM_STOCKS.obsidian;
  const edgeInk = cfg.edgeInk || (cfg.stockColor === 'ivoryLight'
    ? stock.edgeText
    : cfg.style === 'cinema35'
    ? '#ef9270'
    : cfg.style === 'fuji120'
    ? '#a9d8bf'
    : stock.edgeText);
  const canKind = cfg.cartridge && cfg.cartridge !== 'none' ? normalizeFilmCartridge(cfg.cartridge) : 'none';
  const hasCan = canKind !== 'none';
  const showSprockets = (cfg.style === 'kodak35' || cfg.style === 'cinema35') && cfg.showSprockets;
  const perfScale = cfg.perforationScale ?? 1;

  const startCap = d.rollCapStart ?? (lead > 0 ? (hasCan && cfg.leader ? 'both' : hasCan ? 'canister' : 'leader') : 'none');
  const endCap = d.rollCapEnd ?? 'none';

  if (lead > 0 && startCap !== 'none') {
    if (startCap === 'both' && hasCan) {
      const canDepth = Math.min(lead * 0.58, h * 0.94);
      const tongueLen = Math.max(8, lead - canDepth);
      ctx.save();
      ctx.translate(canDepth, 0);
      drawLeaderTongue(ctx, tongueLen, h, stock.base, edgeInk, cfg.lightboxGlow, stock.sprocketCut, showSprockets, perfScale, 'start', tongueLen, scale);
      ctx.restore();
      drawFilmCanister3D(ctx, 0, canDepth, h, canKind, cfg.filmLabel, 'start', scale, usePbr3D);
    } else if (startCap === 'leader') {
      drawLeaderTongue(ctx, lead, h, stock.base, edgeInk, cfg.lightboxGlow, stock.sprocketCut, showSprockets, perfScale, 'start', w, scale);
    } else if (startCap === 'canister' && hasCan) {
      drawFilmCanister3D(ctx, 0, lead, h, canKind, cfg.filmLabel, 'start', scale, usePbr3D);
    }
  }

  if (tail > 0 && endCap !== 'none') {
    if (endCap === 'leader') {
      drawLeaderTongue(ctx, tail, h, stock.base, edgeInk, cfg.lightboxGlow, stock.sprocketCut, showSprockets, perfScale, 'end', w, scale);
    } else if (endCap === 'canister' && hasCan) {
      drawFilmCanister3D(ctx, w - tail, tail, h, canKind, cfg.filmLabel, 'end', scale, usePbr3D);
    }
  }
}

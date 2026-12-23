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

  // Contoured 35mm leader silhouette:
  // Straight top edge from seam (x=len) to rounded nose (x=0), half-height tip down to y=0.52h,
  // rounded lower nose, sweeping S-curve Bezier down to y=h around x=0.72*len.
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

  // Real Gaussian drop shadow cast ONLY beneath the contoured tongue silhouette
  ctx.save();
  ctx.shadowColor = 'rgba(28,20,12,0.28)';
  ctx.shadowBlur = Math.max(2, h * 0.042 * scale);
  ctx.shadowOffsetX = h * 0.008 * scale;
  ctx.shadowOffsetY = h * 0.022 * scale;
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

  // Subtle diagonal film emulsion sheen
  const sheen = ctx.createLinearGradient(0, h * 0.1, len * 0.9, h * 0.85);
  sheen.addColorStop(0, 'rgba(255,245,220,0)');
  sheen.addColorStop(0.42, 'rgba(255,248,232,0.08)');
  sheen.addColorStop(0.55, 'rgba(255,248,232,0)');
  ctx.fillStyle = sheen;
  ctx.fillRect(0, 0, len + 2, h);

  // Subtle top highlight rail + bottom shadow rail
  ctx.strokeStyle = 'rgba(255,237,219,0.24)';
  ctx.lineWidth = Math.max(0.6, h * 0.006);
  ctx.beginPath(); ctx.moveTo(0, h * 0.01); ctx.lineTo(len + 1, h * 0.01); ctx.stroke();

  ctx.restore();

  // Sprocket holes along top tongue edge + heel holes along bottom edge after S-curve
  if (showSprockets) {
    const rim = h * 0.15;
    const ph = rim * 0.44 * perfScale;
    const pw = ph * 0.78;
    const step = rim * 0.82;
    const topCount = Math.max(2, Math.floor((len - rim * 0.3) / step));
    const holeColor = lightboxGlow ? '#FAF7F0' : sprocketCut;

    const punch = (cx: number, cy: number) => {
      const px = cx - pw * 0.5;
      const py = cy - ph * 0.5;
      // Dark punched bezel
      ctx.fillStyle = 'rgba(8,6,4,0.68)';
      roundRectPath(ctx, px - rim * 0.04, py - rim * 0.045, pw + rim * 0.08, ph + rim * 0.09, ph * 0.24);
      ctx.fill();
      // Cutout revealing light table / paper beneath
      ctx.fillStyle = holeColor;
      roundRectPath(ctx, px, py, pw, ph, ph * 0.20);
      ctx.fill();
      // Subtle top inner rim lip
      ctx.strokeStyle = 'rgba(191,175,142,0.38)';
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

const CANISTER_PALETTES = {
  honey: {
    body: '#F4B41A',
    band: '#181512',
    ink: '#171411',
    accent: '#C94426',
    iso: '400',
    sub: '35mm color print film',
    exp: '36 exp.',
    dxBg: '#191714',
  },
  fern: {
    body: '#2C7B56',
    band: '#152A21',
    ink: '#FAF6E9',
    accent: '#E04B36',
    iso: '400',
    sub: 'SUPERIA X-TRA 400',
    exp: '36 exp.',
    dxBg: '#111C17',
  },
  carbon: {
    body: '#25262B',
    band: '#111214',
    ink: '#E4E2DA',
    accent: '#B89B63',
    iso: '400',
    sub: 'BLACK & WHITE NEGATIVE',
    exp: '36 exp.',
    dxBg: '#0D0E10',
  },
  cinestill: {
    body: '#F2EDE2',
    band: '#A62D22',
    ink: '#1E1B18',
    accent: '#B83326',
    iso: '800T',
    sub: 'TUNGSTEN MOTION FILM',
    exp: '36 exp.',
    dxBg: '#1C1917',
  },
} as const;

/**
 * Draws a museum-grade photorealistic 3D metallic 35mm film canister!
 * The canister extends vertically past the film strip (canH = h * 1.18) with
 * perspective elliptical crimped steel end-caps, protruding knurled spool core,
 * black velvet light-trap mouth casting real occlusion shadow onto the emerging strip,
 * 2x6 conductive DX matrix, and cylindrical multi-stop specular lighting over the label.
 */
function drawFilmCanister3D(
  ctx: Ctx,
  slotX: number,
  slotW: number,
  stripH: number,
  kind: string,
  filmLabel: string,
  side: 'start' | 'end',
  scale: number
) {
  if (slotW <= 8 || stripH <= 8) return;
  const normKind = normalizeFilmCartridge(kind);
  const lipSide: 'left' | 'right' = side === 'start' ? 'right' : 'left';
  const stripSpanV = CANISTER_ANCHOR.stripBotV - CANISTER_ANCHOR.stripTopV;
  const spriteH = stripH / stripSpanV;
  const spriteW = spriteH * CANISTER_ANCHOR.aspect;
  const pbr = normKind !== 'none' ? getCanisterPBRImage(normKind, lipSide, spriteW * scale) : null;
  if (pbr) {
    const seamX = side === 'start' ? slotX + slotW : slotX;
    const seamU = side === 'start' ? CANISTER_ANCHOR.seamURight : CANISTER_ANCHOR.seamULeft;
    const spriteX = seamX - seamU * spriteW;
    const spriteY = -CANISTER_ANCHOR.stripTopV * spriteH;

    // Soft Ambient Occlusion shadow cast onto the adjacent 35mm strip tucking under the velvet lip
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

  const fallbackKey: keyof typeof CANISTER_PALETTES =
    normKind === 'fujiSuperia400' ? 'fern'
    : normKind === 'ilfordHp5' ? 'carbon'
    : normKind === 'cinestill800t' ? 'cinestill'
    : 'honey';
  const pal = CANISTER_PALETTES[fallbackKey];
  ctx.save();

  // Mirror coordinate frame when canister sits at the left ('start') edge so lip faces the emerging strip on the right!
  if (side === 'start') {
    ctx.translate(slotX + slotW, 0);
    ctx.scale(-1, 1);
  } else {
    ctx.translate(slotX, 0);
  }

  // Geometry inside local frame: emerging strip enters from x <= 0!
  const lipW = Math.min(slotW * 0.14, stripH * 0.105);
  const cylW = Math.min(slotW - lipW * 0.85, stripH * 0.72);
  const cylX = lipW * 0.78;
  const canH = stripH * 1.18;
  const canTop = (stripH - canH) * 0.5;
  const canBot = canTop + canH;
  const capH = canH * 0.082;
  const arc = cylW * 0.048;
  const spoolW = cylW * 0.37;
  const spoolH = canH * 0.135;
  const spoolX = cylX + (cylW - spoolW) * 0.5;
  const spoolTop = canTop - spoolH + arc * 0.35;

  // 1. Soft Ambient Occlusion shadow falling LEFT onto the emerging film strip right at the velvet mouth!
  const mouthAO = ctx.createLinearGradient(0, 0, -cylW * 0.28, 0);
  mouthAO.addColorStop(0, 'rgba(8,6,4,0.62)');
  mouthAO.addColorStop(0.42, 'rgba(12,9,6,0.22)');
  mouthAO.addColorStop(1, 'rgba(12,9,6,0)');
  ctx.fillStyle = mouthAO;
  ctx.fillRect(-cylW * 0.28, 0, cylW * 0.28 + 2, stripH);

  // 2. Dual-layer soft Gaussian cast shadow beneath the entire 3D canister silhouette
  const drawCanisterSilhouette = () => {
    ctx.beginPath();
    ctx.roundRect(cylX, canTop, cylW, canH, arc * 1.2);
    ctx.roundRect(spoolX, spoolTop, spoolW, spoolH + 4, spoolW * 0.12);
    ctx.roundRect(0, 0, lipW + 4, stripH, 2);
  };
  ctx.save();
  ctx.shadowColor = 'rgba(22,16,10,0.34)';
  ctx.shadowBlur = Math.max(4, stripH * 0.075 * scale);
  ctx.shadowOffsetX = stripH * 0.024 * scale;
  ctx.shadowOffsetY = stripH * 0.048 * scale;
  ctx.fillStyle = '#181512';
  drawCanisterSilhouette();
  ctx.fill();
  ctx.restore();

  ctx.save();
  ctx.shadowColor = 'rgba(18,12,8,0.28)';
  ctx.shadowBlur = Math.max(2, stripH * 0.018 * scale);
  ctx.shadowOffsetX = stripH * 0.006 * scale;
  ctx.shadowOffsetY = stripH * 0.012 * scale;
  ctx.fillStyle = '#181512';
  drawCanisterSilhouette();
  ctx.fill();
  ctx.restore();

  // 3. Light-trap velvet lip flange (where film emerges into the dark felt slot!)
  const flangeGrad = ctx.createLinearGradient(0, 0, lipW + 4, 0);
  flangeGrad.addColorStop(0, '#0C0B0A');
  flangeGrad.addColorStop(0.28, '#2D2A27');
  flangeGrad.addColorStop(0.55, '#59534D');
  flangeGrad.addColorStop(0.75, '#1D1B19');
  flangeGrad.addColorStop(1, '#080706');
  ctx.fillStyle = flangeGrad;
  roundRectPath(ctx, -1, canTop + capH * 0.55, lipW + 5, canH - capH * 1.1, lipW * 0.25);
  ctx.fill();

  // Matte black velvet felt strip right inside the lip mouth
  ctx.fillStyle = '#090808';
  ctx.fillRect(0.5, canTop + capH * 0.9, lipW * 0.44, canH - capH * 1.8);
  ctx.fillStyle = 'rgba(255,245,230,0.16)';
  ctx.fillRect(lipW * 0.46, canTop + capH * 0.9, Math.max(0.6, lipW * 0.08), canH - capH * 1.8);

  // 4. Protruding top spool core (knurled dark polymer spindle with perspective elliptical top!)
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

  // Fine vertical knurled grip ridges on the protruding spindle
  const flutes = 7;
  for (let i = 1; i < flutes; i++) {
    const fx = spoolX + (spoolW * i) / flutes;
    ctx.strokeStyle = i <= 2 ? 'rgba(255,252,244,0.22)' : 'rgba(0,0,0,0.45)';
    ctx.lineWidth = Math.max(0.5, spoolW * 0.025);
    ctx.beginPath(); ctx.moveTo(fx, spoolTop + arc * 0.95); ctx.lineTo(fx, canTop - 1); ctx.stroke();
  }
  // Top elliptical face of spool core
  ctx.fillStyle = '#1E1F22';
  ctx.beginPath();
  ctx.ellipse(spoolX + spoolW * 0.5, spoolTop + arc * 0.6, spoolW * 0.5, arc * 0.62, 0, 0, Math.PI * 2);
  ctx.fill();
  ctx.strokeStyle = 'rgba(255,255,255,0.24)';
  ctx.lineWidth = Math.max(0.5, cylW * 0.01);
  ctx.stroke();

  // Subtle bottom spool boss peeking beneath bottom cap
  const bSpoolW = spoolW * 0.72;
  ctx.fillStyle = '#1A1A1D';
  ctx.beginPath();
  ctx.ellipse(cylX + cylW * 0.5, canBot + arc * 0.55, bSpoolW * 0.5, arc * 0.5, 0, 0, Math.PI);
  ctx.fill();

  // 5. Cylindrical painted metal barrel + printed industrial label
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

  // Base label color
  ctx.fillStyle = pal.body;
  ctx.fillRect(cylX, bodyTop - arc, cylW, bodyH + arc * 2);

  // Header & footer accent strips
  ctx.fillStyle = pal.band;
  ctx.fillRect(cylX, bodyTop - arc, cylW, bodyH * 0.09 + arc);
  ctx.fillRect(cylX, bodyTop + bodyH * 0.91, cylW, bodyH * 0.1 + arc);

  // Vertical DX conductive foil strip on the lip-side margin (matching real 35mm cassettes!)
  const dxW = cylW * 0.19;
  const dxX = cylX + cylW * 0.025;
  ctx.fillStyle = pal.dxBg;
  ctx.fillRect(dxX, bodyTop + bodyH * 0.09, dxW, bodyH * 0.82);

  // Real 2x6 conductive metallic silver DX grid
  const padY = bodyTop + bodyH * 0.13;
  const cellH = (bodyH * 0.38) / 6;
  const cellW = dxW * 0.36;
  for (let r = 0; r < 6; r++) {
    for (let c = 0; c < 2; c++) {
      const conductive = ((r * 3 + c * 5 + (kind === 'cinestill' ? 1 : 0)) % 3) !== 0;
      const gx = dxX + dxW * 0.10 + c * (cellW + dxW * 0.08);
      const gy = padY + r * cellH;
      if (conductive) {
        const sg = ctx.createLinearGradient(gx, gy, gx + cellW, gy + cellH);
        sg.addColorStop(0, '#E8E9EC');
        sg.addColorStop(0.5, '#A7ABB2');
        sg.addColorStop(1, '#F2F3F5');
        ctx.fillStyle = sg;
      } else {
        ctx.fillStyle = '#1E1D1B';
      }
      ctx.fillRect(gx, gy + 1, cellW, cellH - 2);
    }
  }

  // DX barcode vertical lines + mini ISO/exp text inside black strip
  ctx.save();
  ctx.translate(dxX + dxW * 0.5, bodyTop + bodyH * 0.74);
  ctx.rotate(Math.PI * 0.5);
  if (side === 'start') ctx.rotate(Math.PI);
  ctx.fillStyle = '#F2EDE2';
  ctx.font = `600 ${Math.max(4, dxW * 0.36)}px Menlo, monospace`;
  ctx.textAlign = 'center';
  ctx.textBaseline = 'middle';
  ctx.fillText(`${pal.iso}  ${pal.exp}`, 0, 0);
  ctx.restore();

  // Accent stripe between DX column and main label
  ctx.fillStyle = pal.accent;
  ctx.fillRect(dxX + dxW + cylW * 0.015, bodyTop + bodyH * 0.09, Math.max(1.2, cylW * 0.022), bodyH * 0.82);

  // Main printed typography rotated 90° vertically along cylinder (authentic Kodak 400 layout!)
  const brand = (filmLabel || 'YOHAKU').replace(/\s*(400|200|800|100|500T|35mm)\s*$/i, '').trim() || 'YOHAKU';
  ctx.save();
  ctx.translate(cylX + cylW * 0.62, bodyTop + bodyH * 0.50);
  ctx.rotate(Math.PI * 0.5);
  if (side === 'start') ctx.rotate(Math.PI);

  // Big bold brand wordmark (upper label side)
  const brandFs = Math.max(6, Math.min(bodyH * 0.145, cylW * 0.21));
  ctx.fillStyle = kind === 'honey' ? pal.ink : pal.ink;
  ctx.font = `700 ${brandFs}px "Helvetica Neue", "Avenir Next", sans-serif`;
  ctx.textAlign = 'center';
  ctx.textBaseline = 'middle';
  ctx.fillText(brand.toUpperCase().slice(0, 10), 0, -cylW * 0.195, bodyH * 0.72);

  // Bold iconic ISO numeral right down the middle of the cylinder!
  const isoFs = Math.max(8, Math.min(bodyH * 0.25, cylW * 0.34));
  ctx.fillStyle = pal.ink;
  ctx.font = `700 ${isoFs}px "Helvetica Neue", "DIN Alternate", sans-serif`;
  ctx.fillText(pal.iso, 0, cylW * 0.04, bodyH * 0.65);

  // Micro film descriptor caption underneath
  const subFs = Math.max(4, Math.min(bodyH * 0.055, cylW * 0.088));
  ctx.font = `500 ${subFs}px Menlo, monospace`;
  ctx.globalAlpha = 0.82;
  ctx.fillText(pal.sub, 0, cylW * 0.23, bodyH * 0.74);
  ctx.restore();

  // Horizontal micro brushed-metal surface texture lines
  ctx.fillStyle = 'rgba(255,255,255,0.035)';
  for (let y = bodyTop; y < bodyTop + bodyH; y += Math.max(2.5, bodyH * 0.018)) {
    ctx.fillRect(cylX, y, cylW, 0.7);
  }

  // 3D Cylindrical Lighting & Specular Wrap OVER the entire label + typography!
  const cylLight = ctx.createLinearGradient(cylX, 0, cylX + cylW, 0);
  cylLight.addColorStop(0.00, 'rgba(8,6,4,0.68)');
  cylLight.addColorStop(0.10, 'rgba(8,6,4,0.34)');
  cylLight.addColorStop(0.22, 'rgba(255,250,235,0.08)');
  cylLight.addColorStop(0.30, 'rgba(255,253,244,0.44)');
  cylLight.addColorStop(0.38, 'rgba(255,252,240,0.10)');
  cylLight.addColorStop(0.58, 'rgba(0,0,0,0.02)');
  cylLight.addColorStop(0.78, 'rgba(8,6,4,0.28)');
  cylLight.addColorStop(0.92, 'rgba(8,6,4,0.58)');
  cylLight.addColorStop(1.00, 'rgba(255,244,218,0.16)');
  ctx.fillStyle = cylLight;
  ctx.fillRect(cylX, bodyTop - arc, cylW, bodyH + arc * 2);

  // Subtle top & bottom cap rim shadow onto label edges
  const topAO = ctx.createLinearGradient(0, bodyTop, 0, bodyTop + bodyH * 0.06);
  topAO.addColorStop(0, 'rgba(0,0,0,0.38)');
  topAO.addColorStop(1, 'rgba(0,0,0,0)');
  ctx.fillStyle = topAO;
  ctx.fillRect(cylX, bodyTop - arc, cylW, bodyH * 0.08 + arc);

  ctx.restore();

  // 6. Glossy lacquered black steel crimped end-caps (top & bottom perspective ellipses)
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
    cg.addColorStop(0.28, '#8E9096');
    cg.addColorStop(0.36, '#262629');
    cg.addColorStop(0.76, '#0A0A0C');
    cg.addColorStop(0.92, '#34353A');
    cg.addColorStop(1.00, '#101012');
    ctx.fillStyle = cg;
    ctx.fill(capPath);

    // Inner crimped rolled-bead silver highlight line
    ctx.strokeStyle = 'rgba(255,252,245,0.44)';
    ctx.lineWidth = Math.max(0.7, capH * 0.12);
    ctx.beginPath();
    const beadY = isTop ? y1 - capH * 0.22 : y0 + capH * 0.22;
    ctx.moveTo(cylX, beadY);
    ctx.quadraticCurveTo(cylX + cylW * 0.5, beadY + (isTop ? -arc * 0.45 : arc * 0.45), cylX + cylW, beadY);
    ctx.stroke();

    if (isTop) {
      // Glossy top elliptical rim disc
      ctx.fillStyle = '#18181A';
      ctx.beginPath();
      ctx.ellipse(cylX + cylW * 0.5, cy - capH * 0.28, cylW * 0.506, arc * 0.78, 0, 0, Math.PI * 2);
      ctx.fill();
      ctx.strokeStyle = 'rgba(255,252,246,0.28)';
      ctx.lineWidth = Math.max(0.5, capH * 0.08);
      ctx.stroke();
    }
  };

  drawCap(true);
  drawCap(false);

  ctx.restore();
}

/**
 * Renders photorealistic contoured 35mm leader tongue and/or 3D metallic film canister
 * attached to a film strip decoration in its local horizontal frame [0, w] x [0, h].
 */
export function drawFilmHardware(
  ctx: Ctx,
  d: DecorativeLine,
  cfg: CollageDocument['film'],
  scale: number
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

  // Left cap ('start')
  if (lead > 0 && startCap !== 'none') {
    if (startCap === 'both' && hasCan) {
      const canDepth = Math.min(lead * 0.58, h * 0.94);
      const tongueLen = Math.max(8, lead - canDepth);
      ctx.save();
      ctx.translate(canDepth, 0);
      drawLeaderTongue(ctx, tongueLen, h, stock.base, edgeInk, cfg.lightboxGlow, stock.sprocketCut, showSprockets, perfScale, 'start', tongueLen, scale);
      ctx.restore();
      drawFilmCanister3D(ctx, 0, canDepth, h, canKind, cfg.filmLabel, 'start', scale);
    } else if (startCap === 'leader') {
      drawLeaderTongue(ctx, lead, h, stock.base, edgeInk, cfg.lightboxGlow, stock.sprocketCut, showSprockets, perfScale, 'start', w, scale);
    } else if (startCap === 'canister' && hasCan) {
      drawFilmCanister3D(ctx, 0, lead, h, canKind, cfg.filmLabel, 'start', scale);
    }
  }

  // Right cap ('end')
  if (tail > 0 && endCap !== 'none') {
    if (endCap === 'leader') {
      drawLeaderTongue(ctx, tail, h, stock.base, edgeInk, cfg.lightboxGlow, stock.sprocketCut, showSprockets, perfScale, 'end', w, scale);
    } else if (endCap === 'canister' && hasCan) {
      drawFilmCanister3D(ctx, w - tail, tail, h, canKind, cfg.filmLabel, 'end', scale);
    }
  }
}

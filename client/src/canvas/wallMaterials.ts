import { mulberry32 } from '@shared/layoutEngine';
import type { CollageDocument, FrameId, PhotoAsset } from '@shared/types';

type Ctx = CanvasRenderingContext2D;
type Wall = CollageDocument['photowall'];
type Aperture = { x: number; y: number; w: number; h: number; frameId: FrameId };

export function ramp(ctx: Ctx, x: number, y: number, ex: number, ey: number, stops: string[]) {
  const g = ctx.createLinearGradient(x, y, ex, ey);
  stops.forEach((color, i) => g.addColorStop(i / (stops.length - 1), color));
  return g;
}

// The same clockwise edge coordinates and RNG sequence are used in ProceduralMaterials.swift.
// Perforations follow one continuous perimeter. Even-odd circles on a rectangle leave
// little floating semicircles on the outside and cast the wrong shadow.
function paperPath(w: number, h: number, frame: FrameId, seed: number) {
  const p = new Path2D();
  const short = Math.min(w, h);
  if (frame !== 'stamp' && frame !== 'deckle') {
    p.roundRect(0, 0, w, h, frame === 'polaroid' || frame === 'galleryMat' ? short * 0.006 : 0);
    return p;
  }
  const rng = mulberry32(seed ^ 0xdeca1e);
  p.moveTo(0, 0);
  for (let side = 0; side < 4; side++) {
    const len = side % 2 ? h : w;
    const point = (u: number, v: number): [number, number] =>
      side === 0 ? [u, v] : side === 1 ? [w - v, u] : side === 2 ? [w - u, h - v] : [v, h - u];
    if (frame === 'stamp') {
      const count = Math.max(4, Math.round(len / (short * 0.049)));
      const step = len / count;
      const r = step * 0.298;
      for (let i = 0; i < count; i++) {
        const x = (i + 0.5) * step;
        p.lineTo(...point(x - r, 0));
        p.bezierCurveTo(...point(x - r, 1.29 * r), ...point(x + r, 1.29 * r), ...point(x + r, 0));
      }
    } else {
      const n = Math.min(420, Math.ceil(len / short * 135));
      let drift = 0;
      for (let i = 1; i < n; i++) {
        drift = drift * 0.83 + (rng() - 0.5) * 0.006;
        p.lineTo(...point((i + rng() * 0.58) * len / n, (drift + (rng() - 0.5) * 0.006) * short));
      }
    }
    p.lineTo(...point(len, 0));
  }
  p.closePath();
  return p;
}

function moulding(ctx: Ctx, w: number, h: number, b: number, metal: boolean, seed: number, angle: number) {
  const rng = mulberry32(seed ^ 0x700d);
  ctx.save();
  for (let i = 0; i < 4; i++) {
    const len = i % 2 ? h : w;
    const incidence = Math.sin(angle - i * Math.PI / 2);
    ctx.save();
    ctx.beginPath();
    ctx.moveTo(0, 0); ctx.lineTo(len, 0); ctx.lineTo(len - b, b); ctx.lineTo(b, b); ctx.closePath();
    ctx.clip();
    ctx.fillStyle = ramp(ctx, 0, 0, 0, b, metal
      ? ['#76634d','#fff7df','#caba99','#ae9a79','#e1d2b6','#fffbe9','#877659','#544737']
      : ['#8b6140','#f4d4a6','#d0a373','#c49360','#c3986a','#b48659','#e1b782','#755030']);
    ctx.fillRect(0, 0, len, b);
    if (metal) {
      ctx.fillStyle = ramp(ctx, 0, 0, len, b, ['#39251045','#fff9de44','#fffbea08','#fffdea99','#fffdea11','#32211347','#fff7db55']);
      ctx.fillRect(0, 0, len, b);
    }
    for (let j = 0; j < 19; j++) {
      const y = rng() * b;
      const bend = metal ? 0 : (rng() - 0.5) * b * 0.48;
      ctx.strokeStyle = j % 3 ? '#5c351829' : '#ffefd647';
      ctx.lineWidth = b * (0.011 + rng() * 0.035);
      ctx.beginPath(); ctx.moveTo(0, y);
      ctx.bezierCurveTo(len * 0.36, y + bend, len * 0.64, y - bend, len, y + bend);
      ctx.stroke();
    }
    ctx.fillStyle = incidence > 0 ? `rgba(255,244,215,${0.13 * incidence})` : `rgba(61,40,22,${-0.23 * incidence})`;
    ctx.fillRect(0, 0, len, b);
    ctx.restore();
    ctx.strokeStyle = '#50362283'; ctx.lineWidth = b * 0.047;
    ctx.beginPath(); ctx.moveTo(0, 0); ctx.lineTo(b, b); ctx.stroke();
    ctx.translate(len, 0); ctx.rotate(Math.PI / 2);
  }
  ctx.restore();
}

export function drawWallFrame(ctx: Ctx, wall: Wall, w: number, h: number, inner: Aperture,
  seed: number, asset?: PhotoAsset, caption?: string) {
  const { x, y, w: iw, h: ih, frameId: frame } = inner;
  const short = Math.min(w, h);
  const path = paperPath(w, h, frame, seed);
  const ang = wall.lightAngle * Math.PI / 180;
  const soft = Math.max(0.25, wall.shadowSoftness);
  const warm = wall.shadowWarmth;
  const rigid = frame === 'wood' || frame === 'metal';
  const relief = rigid ? 1 : frame === 'galleryMat' || frame === 'polaroid' ? .74 : .48;
  const mount=rigid?'natural':wall.lift==='mix'?(['flat','curl','natural'] as const)[seed%3]:wall.lift;
  const elev = (mount==='flat'?.14:1)*wall.shadowElevation * relief * Math.min(1.4,Math.max(.63,short/156));
  const t = ctx.getTransform();
  const scale = Math.hypot(t.a, t.b);
  ctx.save();
  ctx.fillStyle = wall.frameColor;
  if (elev > 0.02) {
    if(mount==='curl'){
      ctx.save();
      ctx.shadowColor=`rgba(49,34,22,${.42*(wall.shadowStrength??1)})`;
      ctx.shadowBlur=short*.044*scale*soft;
      ctx.shadowOffsetY=short*.057*scale*Math.min(1,elev);
      ctx.fillStyle='#635548';ctx.beginPath();ctx.moveTo(.025*w,.98*h);
      ctx.quadraticCurveTo(.5*w,.81*h,.975*w,.98*h);ctx.lineTo(.96*w,.8*h);ctx.lineTo(.04*w,.8*h);ctx.fill();ctx.restore();
    }
    // Shadow offsets are device pixels in Canvas 2D, including when the card is scaled.
    const cast = (dx: number, dy: number, blur: number, alpha: number) => {
      ctx.shadowColor = `rgba(${36+20*warm},${33+10*warm},${31-5*warm},${alpha*(wall.shadowStrength??1)})`;
      ctx.shadowOffsetX = Math.cos(ang) * dx * elev * scale;
      ctx.shadowOffsetY = Math.sin(ang) * dy * elev * scale;
      ctx.shadowBlur = blur * scale;
      ctx.fill(path);
    };
    cast(9, 11, 22 * elev * soft, Math.min(0.32, 0.17 * elev + 0.04));
    cast(1.5, 2.2, 4 * Math.max(0.6, soft * 0.6), Math.min(0.35, 0.2 * elev));
    ctx.shadowColor = 'transparent';
    // Edge thickness is visible on the side away from the light.
    const edge = short * (rigid ? .011 : .0038);
    ctx.save();ctx.translate(Math.cos(ang)*edge, Math.sin(ang)*edge);
    ctx.fillStyle = rigid ? '#624931' : '#a59987';ctx.fill(path);ctx.restore();
    ctx.fillStyle = wall.frameColor;
  }
  if (frame === 'borderless') { ctx.restore(); return; }
  ctx.fill(path);
  ctx.clip(path);
  ctx.fillStyle = ramp(ctx, 0, 0, w * 0.65, h, ['#fffefa52','#fffcf300','#94795716']);
  ctx.fillRect(0, 0, w, h);
  ctx.lineWidth = short * 0.004;
  ctx.strokeStyle = '#71563b3a'; ctx.stroke(path);
  if (frame === 'wood' || frame === 'metal') {
    moulding(ctx, w, h, x * (frame === 'wood' ? 0.66 : 0.97), frame === 'metal', seed, ang);
  }
  if (frame === 'stamp') {
    ctx.strokeStyle = '#9276566b'; ctx.lineWidth = short * 0.002;
    ctx.strokeRect(x * 0.7, y * 0.7, w - x * 1.4, h - y * 1.4);
  }
  if (frame === 'deckle') {
    ctx.lineWidth = short * 0.008; ctx.strokeStyle = '#ffffff88'; ctx.stroke(path);
  }
  // Paper fibres stay inside the sheet and never touch the photograph.
  const fibre = mulberry32(seed ^ 0x117b);
  ctx.save();
  ctx.beginPath(); ctx.rect(0,0,w,h); ctx.rect(x,y,iw,ih);ctx.clip('evenodd');
  for(let i=0;i<112;i++){
    const fx=fibre()*w, fy=fibre()*(i%2 ? y : h-ih-y)+(i%2 ? 0 : y+ih);
    ctx.strokeStyle=i%3?'#684f3221':'#fffdfac4';ctx.lineWidth=short*(.00055+fibre()*.00085);
    ctx.beginPath();ctx.moveTo(fx,fy);
    ctx.lineTo(fx+short*fibre()*.023,fy+short*(fibre()-.5)*.012);ctx.stroke();
  }
  ctx.restore();
  const lip = Math.min(x * 0.18, short * (frame === 'galleryMat' ? 0.009 : 0.004));
  ctx.lineWidth = lip;
  ctx.strokeStyle = ramp(ctx, 0, 0, w, h, ['#422d1e65','#8d77543a','#ffffffdf']);
  ctx.strokeRect(x - lip / 2, y - lip / 2, iw + lip, ih + lip);
  if (frame === 'polaroid') {
    // Recessed instant-film emulsion window bevel
    ctx.save();
    ctx.lineWidth = Math.max(0.8, short * 0.006);
    ctx.strokeStyle = 'rgba(58,46,34,0.20)';
    ctx.beginPath(); ctx.moveTo(x, y + ih); ctx.lineTo(x, y); ctx.lineTo(x + iw, y); ctx.stroke();
    ctx.strokeStyle = 'rgba(255,255,255,0.74)';
    ctx.beginPath(); ctx.moveTo(x + iw, y); ctx.lineTo(x + iw, y + ih); ctx.lineTo(x, y + ih); ctx.stroke();
    ctx.restore();

    const parts = [];
    if (wall.showDateStamp && asset?.dateTaken && asset.dateTaken.length >= 10) parts.push(asset.dateTaken.slice(0,10).replace(/:/g, '.'));
    if (wall.showCameraStamp && asset?.cameraModel) parts.push(asset.cameraModel.replace(' by Leica',' · Leica').replace('FC8482','DJI Mini'));
    const text = caption || parts.join('   ');
    const chin = h - y - ih;
    const fs = Math.min(chin * 0.24, w * 0.036, iw / Math.max(1, Array.from(text).length * 0.72));
    if (text) {
      ctx.fillStyle = '#6b635ac7'; ctx.font = `300 ${fs}px "Hiragino Sans", "PingFang SC", sans-serif`;
      ctx.letterSpacing = `${fs * 0.08}px`; ctx.textAlign = 'center'; ctx.textBaseline = 'middle';
      ctx.fillText(text, w / 2, h - chin * 0.52, iw);
    }
  }
  ctx.restore();
}

// Local units are the width of the peg. Keep the jaws, spring and grain on one axis.
export function drawClamp(ctx: Ctx, peg: boolean, cx: number, cy: number, unit: number,
  rotation: number, dx: number, dy: number, rng: () => number) {
  ctx.save();
  ctx.translate(cx, cy);
  ctx.rotate(rotation * Math.PI / 180);
  ctx.scale(unit, unit);
  const t = ctx.getTransform();
  const px = Math.hypot(t.a, t.b);
  ctx.shadowColor = '#301f1366';
  ctx.shadowOffsetX = dx * px * 0.19; ctx.shadowOffsetY = dy * px * 0.24; ctx.shadowBlur = px * 0.23;
  if (peg) {
    const body = new Path2D();
    body.roundRect(-0.43,-1.58,0.86,3.16,0.085);
    ctx.fillStyle = '#875833'; ctx.fill(body);
    ctx.shadowColor = 'transparent';
    ctx.save(); ctx.clip(body);
    ctx.fillStyle = ramp(ctx,-0.43,0,0.43,0,['#9c683e','#f2ce9b','#ebc28d','#deb27b','#e4b880','#d5a269','#ab7446','#805033']);
    ctx.fillRect(-0.43,-1.58,0.86,3.16);
    for (let i = 0; i < 16; i++) {
      const x = rng() * 0.76 - 0.38;
      ctx.strokeStyle = i % 2 ? '#63320c33' : '#fff1cd5c';
      ctx.lineWidth = 0.008 + rng() * 0.017;
      ctx.beginPath(); ctx.moveTo(x,-1.58); ctx.bezierCurveTo(x+0.08,-0.5,x-0.055,0.7,x,1.58); ctx.stroke();
    }
    ctx.fillStyle = ramp(ctx,0,-1.58,0,1.58,['#fff5d871','#fff2ce09','#77431b38','#45230580','#f8d8a738','#78401c44']);
    ctx.fillRect(-0.43,-1.58,0.86,3.16);
    ctx.fillStyle = '#6e422791'; ctx.fillRect(-0.43,1.44,0.86,0.04);
    ctx.fillStyle = '#fff2cfaa'; ctx.fillRect(-0.38,-1.55,0.66,0.04);
    ctx.restore();
    ctx.fillStyle='#3a231a75';ctx.fillRect(-.42,-.18,.84,.39);
    for (let j = -1; j <= 1; j++) {
      const y = j * 0.115 - 0.1;
      ctx.fillStyle = ramp(ctx,0,y,0,y+0.115,['#554337','#e2d6c0','#fffcf5','#8c8983','#453e36']);
      ctx.beginPath(); ctx.roundRect(-0.5,y,1,0.115,0.047); ctx.fill();
    }
    ctx.fillStyle = '#514538'; ctx.beginPath(); ctx.ellipse(0.47,-0.04,0.05,0.123,0,0,2*Math.PI); ctx.fill();
  } else {
    const wire = new Path2D();
    wire.moveTo(-0.36,0.34); wire.lineTo(-0.36,-0.61);
    wire.bezierCurveTo(-0.36,-1.12,0.36,-1.12,0.36,-0.61);
    wire.lineTo(0.36,0.72); wire.bezierCurveTo(0.36,1.12,-0.18,1.12,-0.18,0.72);
    wire.lineTo(-0.18,-0.39); wire.bezierCurveTo(-0.18,-0.65,0.16,-0.65,0.16,-0.39);
    wire.lineTo(0.16,0.48);
    ctx.lineCap = 'round';
    ctx.lineWidth = 0.145; ctx.strokeStyle = '#5c3d1e'; ctx.stroke(wire);
    ctx.shadowColor = 'transparent';
    ctx.lineWidth = 0.105; ctx.strokeStyle = ramp(ctx,0,-1,0,1,['#ecd58c','#9e6d32','#e4c171','#8a5b28','#cca054','#ebd896','#9b6c34']); ctx.stroke(wire);
    ctx.translate(-0.022,-0.022); ctx.lineWidth = 0.026; ctx.strokeStyle = '#fff5cf9c'; ctx.stroke(wire);
  }
  ctx.restore();
}

type Pin = 'corkPin' | 'fineNail' | 'woodPushPin' | 'brassPin' | 'mapPin';

export function drawPin(ctx: Ctx, type: Pin, x: number, y: number, r: number,
  dx: number, dy: number, tint: string, rng: () => number) {
  ctx.save();
  ctx.translate(x, y); ctx.scale(r, r);
  const disc = (cx: number, cy: number, radius: number, fill: string | CanvasGradient) => {
    ctx.beginPath(); ctx.arc(cx,cy,radius,0,2*Math.PI); ctx.fillStyle = fill; ctx.fill();
  };
  const sphere = (cx: number, cy: number, radius: number, colors: string[]) => {
    const g = ctx.createRadialGradient(cx-dx*radius*0.43,cy-dy*radius*0.43,0,cx,cy,radius);
    colors.forEach((c,i) => g.addColorStop(i/(colors.length-1),c));
    disc(cx,cy,radius,g);
  };
  const shaft = type === 'fineNail' || type === 'mapPin';
  const depth = shaft ? 1.7 : 0.73;
  const shade = ctx.createRadialGradient(dx*depth,dy*depth,0,dx*depth,dy*depth,1.55);
  shade.addColorStop(0,'#291a1094'); shade.addColorStop(0.47,'#2d1c1244'); shade.addColorStop(1,'#2d1c1200');
  disc(dx*depth,dy*depth,1.55,shade);
  if (shaft) {
    ctx.lineCap = 'round'; ctx.lineWidth = 0.27; ctx.strokeStyle = '#2c231c85';
    ctx.beginPath(); ctx.moveTo(0,0); ctx.lineTo(dx*depth,dy*depth); ctx.stroke();
  }
  if (type === 'corkPin') {
    sphere(0,0,1.05,['#ffefc0','#dac095','#755438']);
    sphere(0,0,0.92,['#e2be8d','#c99c66','#aa7f50']);
    ctx.clip();
    for (let i = 0; i < 72; i++) {
      const sx = rng()*2-1, sy = rng()*2-1;
      ctx.beginPath(); ctx.ellipse(sx,sy,0.03+rng()*0.095,0.025+rng()*0.05,rng()*Math.PI,0,Math.PI*2);
      ctx.fillStyle = i%3 ? '#65391466' : '#ffe9bb99'; ctx.fill();
    }
  } else if (type === 'woodPushPin') {
    sphere(0,0,1,['#ffe5b4','#d5a776','#734926']);
    disc(dx*0.12,dy*0.12,0.73,'#694123a6');
    sphere(-dx*0.22,-dy*0.22,0.69,['#fff0c6','#e7b87d','#c38c50','#855831']);
  } else if (type === 'fineNail') {
    sphere(0,0,1,['#dadde0','#a7adb3','#6c7279','#3c3f45']);
    disc(0,0,0.72,ramp(ctx,-dx,-dy,dx,dy,['#70747a','#d8dcdf','#70757c','#a9afb5']));
  } else {
    if (type === 'brassPin') {
      sphere(0,0,1,['#f2df9e','#d7aa52','#926328','#cfa04a','#5e3e16']);
      sphere(-dx*0.10,-dy*0.10,0.76,['#f5e3a4','#dab15c','#9c6c28','#644118']);
    } else {
      sphere(0,0,1,['#f9f6ee','#ede6d8',tint === '#E8C6C0' ? '#e5ddd0' : tint,'#82766a']);
    }
    // Lathe marks, restrained softbox reflection, and warm bounce from the paper.
    if(type==='brassPin'){
      ctx.lineWidth=.013;
      for(let k=0;k<11;k++){
        ctx.strokeStyle=k%2?'#522e1440':'#f7e8b240';
        ctx.beginPath();ctx.arc(-dx*.10,-dy*.10,.24+k*.046,0,2*Math.PI);ctx.stroke();
      }
    }
    ctx.rotate(Math.atan2(dy,dx));
    ctx.fillStyle='#fffaf088';
    ctx.beginPath();ctx.ellipse(-.46,0,.072,.135,0,0,Math.PI*2);ctx.fill();
    disc(-.36,.195,.034,'#ffffff8a');
    ctx.lineWidth=.055;ctx.strokeStyle='#f7e4a866';
    ctx.beginPath();ctx.arc(0,0,.837,-.46,.69);ctx.stroke();
  }
  ctx.restore();
}

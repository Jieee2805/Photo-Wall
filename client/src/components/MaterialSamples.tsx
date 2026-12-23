import {imprint,mountArt} from '@shared/printArt';
import {drawPrint} from '../canvas/drawPrint';
import type {PlacedPhoto} from '@shared/types';
import React, { useEffect, useRef, useState } from 'react';
import type { AtmosphereMode, FastenerId, FrameId, SurfaceId } from '@shared/types';
import { computeInnerRect, drawAtmosphereCanvas, drawFastener } from '../canvas/renderCollage';
import { subscribePbrReady } from '../canvas/pbrProps';
import { drawWallFrame } from '../canvas/wallMaterials';
import { getSurfaceTileCanvas } from '../canvas/textures';
import { createDefaultDocument } from '@shared/palettes';

const sampleDoc = createDefaultDocument();
type Sample = { frame: FrameId; paper: string; border: number; src?: string }
  | { fastener: FastenerId; tint: string; usePbr3D?: boolean }
  | { light: AtmosphereMode }
  | { surface: SurfaceId; tint: string };

// Swatches use the same drawing routines as the board. No exported artwork or
// user photos are stored here. Only a local 320px library preview is sampled.
export const MaterialSample = React.memo(function MaterialSample(props: Sample) {
  const ref = useRef<HTMLCanvasElement>(null);
  const [pbrVer, setPbrVer] = useState(0);
  useEffect(() => ('fastener' in props ? subscribePbrReady(() => setPbrVer((v) => v + 1)) : undefined), ['fastener' in props]);
  useEffect(() => {
    const ctx = ref.current?.getContext('2d');
    if (!ctx) return;
    ctx.setTransform(3,0,0,3,0,0);
    ctx.fillStyle = '#eae4d8';
    ctx.fillRect(0,0,100,60);
    if ('surface' in props) {
      ctx.drawImage(getSurfaceTileCanvas(props.surface,props.tint,1),0,0,144,86,0,0,100,60);
    } else if ('frame' in props) {
      const { frame, paper, border, src } = props;
      // Show the actual joint, grain and perforations at a readable scale.
      const w = 230, h = 178;
      const aperture = computeInnerRect(w, h, frame, border);
      const wall = { ...sampleDoc.photowall, frameColor: paper, shadowElevation: 0.4 };
      const left = 12, top = frame === 'polaroid' ? 51 - h : 9;
      const { x, y, w: iw, h: ih } = aperture;
      const paint = (image?: HTMLImageElement) => {
        ctx.save();
        ctx.fillStyle = '#dcd6ca';
        ctx.fillRect(0, 0, 100, 60);
        ctx.translate(left, top);
        ctx.rotate(frame === 'polaroid' ? 0 : -0.07);
        const card={width:w,height:h,frameOverride:frame} as PlacedPhoto;
        const doc={...sampleDoc,styleId:'photowall' as const};
        if(frame==='postcard'){
          ctx.translate(-81,1);ctx.scale(.75,.75);
          drawPrint(ctx,mountArt(doc,card)!);
        }else drawWallFrame(ctx, wall, w, h, { ...aperture, frameId: frame }, 993);
        ctx.fillStyle = '#95a5a7';
        ctx.fillRect(x, y, iw, ih);
        if (image) {
          const scale = Math.max(iw/image.width, ih/image.height);
          const sw = iw/scale, sh = ih/scale;
          ctx.drawImage(image, (image.width-sw)/2, (image.height-sh)/2, sw, sh, x, y, iw, ih);
        }
        if(frame==='postcard')drawPrint(ctx,imprint(doc,card));
        ctx.restore();
      };
      paint();
      if (!src) return;
      const img = new Image();
      img.onload = () => paint(img);
      img.src = src;
      return () => { img.onload = null; };
    } else if ('fastener' in props) {
      const f = props.fastener;
      const tape = f === 'washiTape' || f === 'scotchTape';
      const corner = f === 'photoCorners';
      const clamp = f === 'clip' || f === 'woodenPeg';
      const w = tape ? 180 : clamp ? 190 : f === 'fineNail' ? 350 : 254;
      const x = corner ? 22 : 50-w/2;
      const y = corner ? 6 : clamp || tape ? 27 : 16;
      ctx.save();
      ctx.translate(50,30); ctx.rotate(-0.065); ctx.translate(-50,-30);
      ctx.shadowColor = '#62432635'; ctx.shadowBlur = 12; ctx.shadowOffsetY = 4;
      ctx.fillStyle = '#fcfaf4'; ctx.fillRect(x,y,w,w);
      ctx.shadowColor = 'transparent';
      ctx.fillStyle = '#91a4a7'; ctx.fillRect(x+11,y+24,w-22,w-48);
      drawFastener(ctx,x,y,w,w,x+11,y+24,w-22,w-48,f,tape ? props.tint : '#E8C6C0',0,132,234,!!props.usePbr3D);
      ctx.restore();
    } else {
      ctx.fillStyle = '#d9d4c9'; ctx.fillRect(0,0,100,60);
      ctx.fillStyle = '#f9f6ef'; ctx.fillRect(30,8,40,52);
      ctx.fillStyle = '#c2b6a3'; ctx.fillRect(34,12,32,35);
      drawAtmosphereCanvas(ctx,{...sampleDoc,atmosphere:{...sampleDoc.atmosphere, mode:props.light,
        intensity:1,softness:0.38}},100,60);
    }
  }, [props, pbrVer]);
  return <canvas ref={ref} width={300} height={180} aria-hidden="true" />;
});

import React, {useLayoutEffect, useRef} from 'react';
import {mulberry32} from '@shared/layoutEngine';

let silver: HTMLCanvasElement | undefined;
function grainTile() {
  if (silver) return silver;
  const tile = document.createElement('canvas');
  tile.width = tile.height = 128;
  const ctx = tile.getContext('2d')!;
  const data = ctx.createImageData(128,128), random = mulberry32(0x1513);
  for (let i=0; i<data.data.length; i+=4) {
    const v = (random()+random()+random())*85;
    data.data.set([v,v,v,255],i);
  }
  ctx.putImageData(data,0,0);
  return silver = tile;
}

type Source = HTMLImageElement | HTMLVideoElement;
interface Edge {
  blur:number;
  item:import('@shared/types').PlacedPhoto;
  filter:string;
}

// Keep a small, reusable copy for the diffuse periphery only. A transparent
// centre lets the original HDR image retain its native highlight headroom.
let scratch:HTMLCanvasElement|undefined;
export function edgeFocus(ctx:CanvasRenderingContext2D, w:number,h:number,radius:number,
  src:Source,{blur,item,filter}:Edge) {
  if (!blur) return;
  const iw='naturalWidth' in src ? src.naturalWidth : src.videoWidth;
  const ih='naturalHeight' in src ? src.naturalHeight : src.videoHeight;
  if (!iw || !ih) return;
  const c = scratch ??= document.createElement('canvas');
  const transform=ctx.getTransform();
  const scale=Math.min(320/Math.max(w,h),Math.hypot(transform.a,transform.b));
  const cw=Math.max(2,Math.round(w*scale)),ch=Math.max(2,Math.round(h*scale));
  if(c.width!==cw)c.width=cw;
  if(c.height!==ch)c.height=ch;
  const g=c.getContext('2d')!;
  g.clearRect(0,0,cw,ch);
  const fit=Math.max(cw/iw,ch/ih)*Math.max(1,item.cropZoom||1);
  const sigma=Math.min(cw,ch)*blur*.036;
  g.filter=(filter==='none'?'':filter+' ')+'blur('+sigma+'px)';
  g.drawImage(src,(cw-iw*fit)*(.5+item.cropX),(ch-ih*fit)*(.5+item.cropY),iw*fit,ih*fit);
  g.filter='none';
  g.save();g.globalCompositeOperation='destination-out';
  let prev=1;
  for(let i=0;i<24;i++){
    const f=(i+1)/24,d=f*.26*Math.min(cw,ch);
    const next=1-f*f*(3-2*f);
    g.globalAlpha=1-next/prev;
    g.beginPath();
    g.roundRect(d,d,cw-d*2,ch-d*2,Math.max(0,radius*scale-d));
    g.fill();
    prev=next;
  }
  g.restore();
  ctx.drawImage(c,0,0,w,h);
}

export interface Finish {
  grain: number;
  feather: number;
  paper: string;
  radius: number;
}

// The photo already has an aperture clip. Concentric washes leave the centre clear.
// Their cumulative transmittance follows the same smoothstep as the Swift mask.
export function finishPhoto(ctx: CanvasRenderingContext2D, w:number, h:number, finish:Finish) {
  const {grain,feather,paper,radius} = finish;
  if (!grain && !feather) return;
  ctx.save();
  if (grain > .015) {
    const pattern = ctx.createPattern(grainTile(),'repeat')!;
    const t = ctx.getTransform();
    pattern.setTransform(new DOMMatrix().scale(1/Math.hypot(t.a,t.b)));
    ctx.globalAlpha = grain*.135;
    ctx.fillStyle = pattern;
    ctx.fillRect(0,0,w,h);
  }
  if (feather > 0) {
    ctx.fillStyle = paper;
    const short = Math.min(w,h);
    let prev = 1;
    for(let i=48;i>0;i--) {
      const t = i/48, d = short*feather*t;
      const f = (i-1)/48, next = f*f*(3-2*f);
      ctx.globalAlpha = 1-next/prev;
      ctx.beginPath();
      ctx.rect(0,0,w,h);
      ctx.roundRect(d,d,w-d*2,h-d*2,Math.max(0,Math.min(short/2,radius)-d));
      ctx.fill('evenodd');
      prev=next;
    }
  }
  ctx.restore();
}

export function PhotoFinish({w,h,grain,feather,paper,radius,blur,item,filter,live}:Finish & Edge & {w:number;h:number;live:boolean}) {
  const ref = useRef<HTMLCanvasElement>(null);
  useLayoutEffect(()=>{
    const c = ref.current;
    if(!c) return;
    const scale = Math.min(2,devicePixelRatio,2048/Math.max(w,h));
    c.width = Math.ceil(w*scale);
    c.height = Math.ceil(h*scale);
    const ctx = c.getContext('2d')!;
    ctx.scale(c.width/w,c.height/h);
    const img = c.parentElement?.querySelector('img');
    const video = live ? c.parentElement?.querySelector('video') : null;
    const paint = () => {
      ctx.clearRect(0,0,w,h);
      const src = video && video.readyState>=2 ? video : img;
      if (blur && src) edgeFocus(ctx,w,h,radius,src,{blur,item,filter});
      finishPhoto(ctx,w,h,{grain,feather,paper,radius});
    };
    paint();
    if(!blur)return;
    img?.addEventListener('load',paint);
    let callback=0;
    if(video?.requestVideoFrameCallback){
      const update=()=>{paint();callback=video.requestVideoFrameCallback(update);};
      callback=video.requestVideoFrameCallback(update);
    }
    return ()=>{
      if(callback)video?.cancelVideoFrameCallback(callback);
      img?.removeEventListener('load',paint);
    };
  },[w,h,grain,feather,paper,radius,blur,item,filter,live]);
  return <canvas aria-hidden ref={ref} style={{position:'absolute',inset:0,width:'100%',height:'100%',pointerEvents:'none'}}/>;
}

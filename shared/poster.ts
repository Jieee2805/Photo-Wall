import type { CollageDocument, DecorativeLine } from './types';

export interface PosterStyle {
  posterFill?: 'gradient'|'solid'|'photo';
  posterSolid?: string;
  posterPhotoId?: string;
  posterZoom?: number;
  posterX?: number;
  posterY?: number;
  posterLink?: boolean;
  posterRadius?: number;
}

// Each corner is [entry x,y, control x,y, exit x,y]. Remove internal edges
// before rounding so touching bands never antialias against one another.
export function outlines(bands:NonNullable<DecorativeLine['posterBands']>,radius:number){
  const snap=(v:number)=>Math.round(v*1e4)/1e4;
  const axis=(a:number[])=>[...new Set(a.map(snap))].sort((a,b)=>a-b);
  const xs=axis(bands.flatMap(b=>[b.x,b.x+b.w])),ys=axis(bands.flatMap(b=>[b.y,b.y+b.h]));
  const stride=xs.length;
  const edges=new Map<number,Set<number>>();
  function add(a:number,b:number){
    if(edges.get(b)?.delete(a)){
      if(!edges.get(b)!.size)edges.delete(b);
      return;
    }
    if(!edges.has(a))edges.set(a,new Set());
    edges.get(a)!.add(b);
  }
  for(const b of bands){
    const l=xs.indexOf(snap(b.x)),r=xs.indexOf(snap(b.x+b.w));
    const t=ys.indexOf(snap(b.y))*stride,d=ys.indexOf(snap(b.y+b.h))*stride;
    for(let i=l;i<r;i++){add(t+i,t+i+1);add(d+i+1,d+i)}
    for(let i=t;i<d;i+=stride){add(i+r,i+r+stride);add(i+l+stride,i+l)}
  }
  const loops:number[][]=[];
  while(edges.size){
    const start=edges.keys().next().value!;
    const ring:number[]=[];
    let at=start;
    do{
      ring.push(at);
      const next=edges.get(at)!;
      const to=next.values().next().value!;
      next.delete(to);
      if(!next.size)edges.delete(at);
      at=to;
    }while(at!==start);
    const corners=ring.filter((v,i)=>2*v!==ring[(i+1)%ring.length]+ring[(i+ring.length-1)%ring.length])
      .map(v=>[xs[v%stride],ys[Math.floor(v/stride)]]);
    loops.push(corners.flatMap(([x,y],i)=>{
      const a=corners[(i+corners.length-1)%corners.length],b=corners[(i+1)%corners.length];
      const r=Math.max(0,Math.min(radius,Math.hypot(a[0]-x,a[1]-y)/2,Math.hypot(b[0]-x,b[1]-y)/2));
      const toward=([u,v]:number[])=>[x+r*Math.sign(u-x),y+r*Math.sign(v-y)];
      return [...toward(a),x,y,...toward(b)];
    }));
  }
  return loops;
}

export function posterMark(doc:CollageDocument,d:DecorativeLine){
  const cfg=doc.styleId==='film'?doc.film:doc.standard;
  const bands=d.posterBands??[{x:0,y:0,w:d.width,h:d.height}];
  const linked=doc.styleId==='standard'&&cfg.posterLink!==false;
  const shape=doc.standard.tileShape;
  const radius=linked?(shape==='circle'?d.height:shape==='rounded'?d.height*.04:doc.standard.cornerRadius):cfg.posterRadius??0;
  const solid=cfg.posterFill==='solid';
  return {kind:'poster' as const,x:0,y:0,w:d.width,h:d.height,alpha:1,
    contours:outlines(bands,radius+(cfg.digitShape==='round'?d.height*.108:0)),
    ink:solid?cfg.posterSolid??'#f6efe0':cfg.posterTop??'#ff779d',
    end:solid?undefined:cfg.posterBottom??'#ffe25b',
    photoId:cfg.posterFill==='photo'?cfg.posterPhotoId:undefined,
    zoom:Math.min(4,Math.max(1,cfg.posterZoom??1)),cropX:cfg.posterX??0,cropY:cfg.posterY??0};
}

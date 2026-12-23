// Design in logical points, then rasterize at the actual display / tile resolution.
// Local coordinates keep cropped exports and vertical strips on the same baseline.
export interface Mark {
  contours?:number[][];
  photoId?:string; zoom?:number; cropX?:number; cropY?:number;
  points?:number[];
  kind: 'poster'|'polygon'|'path'|'box'|'line'|'type'|'pool'|'stripe';
  x:number; y:number; w:number; h:number;
  ink:string; alpha:number;
  r?:number; end?:string; text?:string; font?:`ps:${string}`|'serif'|'mono'|'sans'|'maru'|'kaku'|'boldMincho';
}
export function press() {
  const art: Mark[] = [];
  const box=(x:number,y:number,w:number,h:number,ink:string,alpha=1,r=0,end?:string)=>{
    art.push({kind:'box',x,y,w,h,ink,alpha,r,end});
  };
  const line=(x:number,y:number,x2:number,y2:number,ink:string,r:number,alpha=1)=>{
    art.push({kind:'line',x,y,w:x2-x,h:y2-y,ink,r,alpha});
  };
  const type=(text:string,x:number,y:number,w:number,size:number,ink:string,font:Mark['font']='mono',alpha=1)=>{
    if(!text || w<=0) return;
    const units = Array.from(text).reduce((a,ch)=>a+(ch.charCodeAt(0)>255 ? 1.05 : font==='mono'?.63:.68),0);
    art.push({kind:'type',text,x,y,w,h:Math.min(size,w/units),ink,font,alpha});
  };
  return {art,box,line,type};
}


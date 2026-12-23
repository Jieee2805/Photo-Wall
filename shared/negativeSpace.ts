import type {CollageDocument,DecorativeLine,PlacedPhoto} from './types';

export function minPhotos(text:string){return text.length?text.length*9+8:0}
type Box={x:number;y:number;w:number;h:number};
type Slot={x:number;y:number;width:number;height:number;region:Box};
type Shape={poster?:boolean;digitWeight?:number;digitScale?:number;digitShape?:'round'|'square'};
const clamp=(n:number,a:number,b:number)=>Math.min(b,Math.max(a,n));

// A compact monoline alphabet. The inside of each stroke stays visible paper.
const contours=[
  ['012587630'],['147','01','678'],['012543678'],['01258','345','678'],['0345','258'],
  ['210345876'],['2103678543'],['01258'],['012587630','345'],['8765210345']
];
function digitBands(text:string,area:Box,style:Shape,count:number){
  const {x,y,w,h}=area;
  // Filled posters use smooth vector bends after the union. Only empty
  // cutouts need stepped rows of photos to describe a curved stroke.
  const round=!style.poster&&style.digitShape==='round',weight=clamp(style.digitWeight??.87,.38,1.28);
  const unit=Math.min(w/(text.length*4+(style.poster?-.1:1.25)),h/(style.poster?6.05:6.65))*clamp(style.digitScale??1,.55,style.poster?1:1.12);
  const radius=unit*weight*.5, top=y+(h-4*unit)*.5;
  const start=x+w*.5-(text.length*2-1)*unit;
  const obstacles:Box[]=[];
  for(let i=0;i<text.length;i++){
    const left=start+4*i*unit;
    const stroke=(x0:number,y0:number,x1:number,y1:number)=>{
      obstacles.push({x:left+unit*Math.min(x0,x1)-radius,y:top+unit*Math.min(y0,y1)-radius,
        w:unit*Math.abs(x1-x0)+2*radius,h:unit*Math.abs(y1-y0)+2*radius});
    };
    for(const path of contours[+text[i]]){
      const pts=Array.from(path,n=>[Number(n)%3,Math.floor(+n/3)*2]);
      if(!round){
        for(let j=1;j<pts.length;j++)stroke(pts[j-1][0],pts[j-1][1],pts[j][0],pts[j][1]);
        continue;
      }
      const loop=path.at(0)===path.at(-1);
      if(loop)pts.pop();
      const smooth:number[][]=[];
      for(let j=0;j<pts.length;j++){
        const curr=pts[j],prev=pts[(j+pts.length-1)%pts.length],next=pts[(j+1)%pts.length];
        const toward=(p:number[])=>curr.map((n,k)=>n+Math.sign(p[k]-n)*Math.min(.76,Math.abs(p[k]-n)*.73));
        if(!loop&&(!j||j===pts.length-1)){smooth.push(curr);continue}
        const a=toward(prev),b=toward(next);
        for(let k=0;k<=8;k++){
          const f=k/8;
          smooth.push(curr.map((n,m)=>a[m]*(1-f)**2+2*f*(1-f)*n+f*f*b[m]));
        }
      }
      if(loop)smooth.push(smooth[0]);
      // Sample circular brush sweeps into horizontal spans; no masks over photo pixels.
      const rows=clamp(Math.round(Math.sqrt(count)/2),6,22);
      const dy=(unit*4+radius*2)/rows;
      const bands=Array.from({length:rows},()=>[] as [number,number][]);
      for(let j=1;j<smooth.length;j++){
        const [a,b]=smooth[j-1],[c,d]=smooth[j];
        const steps=Math.ceil(Math.hypot(c-a,d-b)*20)+1;
        for(let q=0;q<=steps;q++){
          const px=left+unit*(a+(c-a)*q/steps),py=top+unit*(b+(d-b)*q/steps);
          bands.forEach((band,k)=>{
            const dist=Math.abs(top-radius+(k+.5)*dy-py);
            if(dist<=radius){
              const dx=Math.sqrt(radius**2-dist**2);
              band.push([px-dx,px+dx]);
            }
          });
        }
      }
      bands.forEach((band,k)=>{
        let prev:Box|undefined;
        for(const [l,r] of band.sort((a,b)=>a[0]-b[0])){
          if(prev&&l<=prev.x+prev.w+unit*.07)prev.w=Math.max(prev.w,r-prev.x);
          else {prev={x:l,y:top-radius+k*dy,w:r-l,h:dy};obstacles.push(prev)}
        }
      });
    }
  }
  return obstacles;
}

function regions(area:Box,blocked:Box[]){
  const {x,y,w,h}=area, result:Box[]=[];
  const cuts=[...new Set([y,y+h,...blocked.flatMap(a=>[a.y,a.y+a.h]).filter(v=>v>y&&v<y+h)])].sort((a,b)=>a-b);
  for(let j=1;j<cuts.length;j++){
    const t=cuts[j-1],b=cuts[j],mid=(b+t)/2;
    if(b-t<.001)continue;
    let cursor=x;
    const add=(end:number)=>{
      if(end-cursor<.01)return;
      const zone=result.find(z=>Math.abs(z.y+z.h-t)<.002&&Math.abs(z.x-cursor)<.01&&Math.abs(z.x+z.w-end)<.01);
      if(zone)zone.h=b-zone.y;
      else result.push({x:cursor,y:t,w:end-cursor,h:b-t});
    };
    for(const a of blocked.filter(a=>a.y<mid&&a.y+a.h>mid).sort((a,b)=>a.x-b.x)){
      add(Math.min(a.x,x+w));cursor=Math.max(cursor,a.x+a.w);
    }
    add(x+w);
  }
  return result;
}

function tile(area:Box,blocked:Box[],n:number,random:()=>number,loose:boolean,exact=false,aspect=1,vertical=false){
  const all=regions(area,blocked);
  const minSide=Math.sqrt(all.reduce((v,a)=>v+a.w*a.h,0)/n)*.24;
  const valid=exact?all:all.filter(a=>Math.min(a.w,a.h)>minSide);
  const zones=(valid.length?valid:all).sort((a,b)=>b.w*b.h-a.w*a.h).slice(0,n).map(a=>({...a,count:1}));
  for(let i=zones.length;i<n;i++){
    const zone=zones.reduce((a,b)=>a.w*a.h/a.count>b.w*b.h/b.count?a:b);
    zone.count++;
  }
  const slots:Slot[]=[];
  for(const zone of zones){
    const split=(x:number,y:number,w:number,h:number,count:number)=>{
      if(count===1){slots.push({x:x+w*.5,y:y+h*.5,width:w,height:h,region:zone});return}
      const first=clamp(Math.round(count*(.35+.3*random())),1,count-1);
      const f=(first+(random()-.5)*.35)/count;
      if(w>h*(.84+.32*random())){
        split(x,y,w*f,h,first);split(x+w*f,y,w*(1-f),h,count-first);
      }else{
        split(x,y,w,h*f,first);split(x,y+h*f,w,h*(1-f),count-first);
      }
    };
    if(loose){split(zone.x,zone.y,zone.w,zone.h,zone.count);continue}
    const across=vertical?zone.h:zone.w,down=vertical?zone.w:zone.h;
    const rows=clamp(Math.round(Math.sqrt(zone.count*down*(vertical?1/aspect:aspect)/across)),1,zone.count);
    for(let j=0;j<rows;j++){
      const cols=Math.floor((j+1)*zone.count/rows)-Math.floor(j*zone.count/rows);
      const width=zone.w/(vertical?rows:cols),height=zone.h/(vertical?cols:rows);
      for(let i=0;i<cols;i++)slots.push({x:zone.x+((vertical?j:i)+.5)*width,y:zone.y+((vertical?i:j)+.5)*height,width,height,region:zone});
    }
  }
  return slots.sort((a,b)=>a.y-b.y||a.x-b.x);
}

export function gallerySlots(area:Box,rect:DecorativeLine,n:number,gap:number,overlap=0){
  if(rect.rotation){
    const {w,h}=bounds({...rect,rotation:rect.rotation});
    rect={...rect,x:rect.x+(rect.width-w)/2,y:rect.y+(rect.height-h)/2,width:w,height:h};
  }
  const edge=overlap>0?-Math.min(rect.width,rect.height)*overlap-gap*.5:gap;
  const vertical=edge;
  const slots=tile(area,[{x:rect.x-edge,y:rect.y-vertical,w:rect.width+edge*2,h:rect.height+vertical*2}],n,()=>.5,false);
  return slots.map(p=>{
    const width=p.width-Math.min(gap,p.width*.25),height=p.height-Math.min(gap,p.height*.25);
    let {x,y}=p;
    if(overlap>0){
      const bleed=Math.min(rect.width,rect.height)*overlap;
      if(p.region.y+p.region.h<=rect.y-vertical+.001)y=Math.min(y,rect.y+bleed-height*.5);
      else if(p.region.y>=rect.y+rect.height+vertical-.001)y=Math.max(y,rect.y+rect.height-bleed+height*.5);
      else x=p.x<rect.x+rect.width*.5?Math.min(x,rect.x+bleed-width*.5):Math.max(x,rect.x+rect.width-bleed+width*.5);
    }
    return {...p,x,y,width,height};
  });
}

export function reservePaper(doc:CollageDocument,n:number,x:number,y:number,w:number,h:number,map:boolean,random:()=>number,aspect=1){
  const wall=doc.styleId==='photowall', cfg=wall?doc.photowall:doc.styleId==='film'?doc.film:doc.standard;
  const text=(cfg.digits??'').replace(/\D/g,'').slice(0,6);
  const digits=n>=minPhotos(text)?text:'';
  const poster=!wall&&'poster' in cfg&&cfg.poster&&!!digits;
  if(!map&&!digits)return;
  const area={x,y,w,h},decorations:DecorativeLine[]=[],blocked:Box[]=[];
  let lettering=area;
  if(map){
    const a=wall?doc.photowall.atlas:{ratio:2.38,size:.31,...doc.gallery.atlas};
    const ratio=clamp(a?.ratio??1.7,.67,3);
    const rotation=a?.rotation??0;
    const unit=bounds({width:ratio,height:1,rotation});
    const height=Math.min(w*(a?.size??.43)/ratio,w*.9/unit.w,h*(digits?.44:.86)/unit.h);
    const width=height*ratio,short=Math.min(width,height);
    const gap=short*.048;
    const mw=unit.w*height+2*gap,mh=unit.h*height+2*gap;
    const offset=a?.anchor?clamp(a.anchor.x*doc.canvas.logicalWidth-x-mw/2,0,w-mw):
      (w-mw)*(a?.position==='left'?0:a?.position==='center'?.5:1);
    const dy=a?.anchor?clamp(a.anchor.y*doc.canvas.logicalHeight-y-mh/2,0,h-mh):0;
    const overlap=clamp(a?.overlap??0,0,.12)*short;
    const edge=overlap?gap+overlap:0;
    decorations.push({kind:'atlas',x:x+offset+(mw-width)/2,y:y+dy+(mh-height)/2,width,height,rotation});
    // A bleed at an outside edge must not create a row of miniature prints.
    const minimum=Math.min(w*.085,h*.085,Math.sqrt(w*h/n)*.58);
    const left=offset<minimum?0:offset+edge, right=w-offset-mw<minimum?w:offset+mw-edge;
    const upper=dy<minimum?0:dy+edge, lower=h-dy-mh<minimum?h:dy+mh-edge;
    blocked.push({x:x+left,y:y+upper,w:right-left,h:lower-upper});
    const above=dy>h-dy-mh;
    lettering={x,y:above?y:y+dy+mh,w,h:above?dy:h-dy-mh};
  }
  const manualBlocks=blocked.length;
  if(digits)blocked.push(...digitBands(digits,lettering,cfg,n));
  if(poster){
    const strokes=blocked.slice(manualBlocks);
    if(!strokes.length)return;
    const top=Math.min(...strokes.map(b=>b.y)),bottom=Math.max(...strokes.map(b=>b.y+b.h));
    // Union overlapping strokes. The gutters between prints keep the paper colour.
    const posterBands=regions(area,regions(area,strokes)).map(b=>({...b,x:b.x-x,y:b.y-top}));
    decorations.push({kind:'poster',x,y:top,width:w,height:bottom-top,posterBands});
  }
  const twine=wall&&doc.photowall.mountMode==='twine';
  const slots=tile(area,blocked,n,random,wall&&!twine,!!poster,aspect,doc.styleId==='film'&&doc.film.orientation==='vertical');
  if(twine){
    const seen=new Set<string>();
    for(const p of slots){
      const key=p.region.x+'-'+p.y;
      if(seen.has(key))continue;
      seen.add(key);
      decorations.push({kind:'twine',x:p.region.x,y:p.y-p.height*.34,width:p.region.w,height:0,sag:Math.min(22,p.region.w*.015),color:'#8E785D'});
    }
  }
  return {slots,decorations,blocked:blocked.slice(manualBlocks),area,poster};
}

export function hasReservedLayout(doc:CollageDocument,count:number,decorations:DecorativeLine[]){
  if(doc.styleId==='film')return decorations.some(d=>d.kind==='poster'||d.kind==='atlas');
  if(doc.styleId!=='photowall'&&doc.styleId!=='standard')return false;
  const digits=doc[doc.styleId].digits;
  return !!(digits&&count>=minPhotos(digits))||decorations.some(d=>d.kind==='atlas');
}

export function bounds(p:Pick<PlacedPhoto,'width'|'height'|'rotation'>){
  const angle=p.rotation*Math.PI/180,c=Math.abs(Math.cos(angle)),s=Math.abs(Math.sin(angle));
  return {w:p.width*c+p.height*s,h:p.height*c+p.width*s};
}
export function avoids(p:PlacedPhoto,blocked:Box[]){
  const {w,h}=bounds(p);
  return !blocked.some(b=>p.x+w/2>b.x+.001&&p.x-w/2<b.x+b.w-.001&&p.y+h/2>b.y+.001&&p.y-h/2<b.y+b.h-.001);
}

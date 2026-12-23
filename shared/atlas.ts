import boundaries from './regions.json';
import {fontCatalog} from './fontCatalog';
import earth from './earth.json';
import type {AtlasConfig, PhotoAsset} from './types';
import {contours} from './relief';
import {press} from './press';

export const palettes = {
  jade:['#fcfaf3','#bdd5d1','#e6e7d6','#284845','#bc4d33'],
  sand:['#fcf3e0','#dbccb1','#f5ebd4','#644735','#a43b26'],
  ink:['#faf9f6','#ced6db','#f3f2ed','#263540','#315979'],
  night:['#192c39','#203848','#475f68','#fff5d8','#ffb76a']
};
import {cityName,sites,wrap,cos,unpack,type City} from './places';
import {cityDetail,revision} from './cityDetail';
export {placeNames} from './places';

// Clip rings before serializing to the native scene. Never ship world geometry per tile.
type XY=[number,number];
function clip(ring:XY[],axis:0|1,k:number,sign:number){
  const out:XY[]=[];
  let a=ring.at(-1)!;
  for(const b of ring){
    const ai=sign*(a[axis]-k)>=0,bi=sign*(b[axis]-k)>=0;
    if(ai!==bi){
      const t=(k-a[axis])/(b[axis]-a[axis]);
      out.push([a[0]+(b[0]-a[0])*t,a[1]+(b[1]-a[1])*t]);
    }
    if(bi)out.push(b);
    a=b;
  }
  return out;
}

const cache=new Map<string,number[]>();
// Underlay repaint, pan, inspector proof and tiled exports reuse the same instructions.
const prints=new WeakMap<PhotoAsset,{key:string;photos:PhotoAsset[];art:ReturnType<typeof press>['art']}>();
export function atlasArt(cfg:AtlasConfig={},w:number,h:number,photos:PhotoAsset[],wall=false){
  if(!photos.length)return [];
  const key=JSON.stringify([cfg,w,h,wall,revision]),first=photos[0];
  const prev=prints.get(first);
  if(prev?.key===key&&prev.photos.length===photos.length&&photos.every((p,i)=>p===prev.photos[i]))return prev.art;
  const art=composeAtlas(cfg,w,h,photos,wall);
  prints.set(first,{key,photos:[...photos],art});
  return art;
}

function metrics(cfg:AtlasConfig,w:number,h:number){
  const s=Math.min(w/1.32,h),pad=s*.034;
  const bleed=Math.min(w,h)*(cfg.overlap??0);
  const top=cfg.showTitle===false?pad:bleed+s*.132;
  const mapW=w-2*pad,mapH=h-top-pad;
  return {s,pad,top,mapW,mapH,cy:top+mapH/2};
}

function projection(list:ReturnType<typeof sites>,cfg:AtlasConfig,w:number,h:number){
  const {mapW,mapH,cy}=metrics(cfg,w,h);
  // Unwrap at the largest empty sector so Pacific routes don't cross Eurasia.
  const lon=list.map(p=>p.lng).sort((a,b)=>a-b);
  let start=lon[0],gap=lon[0]+360-lon.at(-1)!;
  lon.forEach((l,i)=>{if(i&&l-lon[i-1]>gap){gap=l-lon[i-1];start=l}});
  const origin=start+(360-gap)/2;
  const lat=list.map(p=>p.lat);
  const north=Math.max(...lat),south=Math.min(...lat),latitude=(north+south)/2;
  const k=Math.max(.15,cos(latitude)),range=Math.min(4,Math.max(1/12,cfg.range??1));
  const safeW=mapW-Math.min(w,h)*(cfg.overlap??0)*1.75;
  const scale=Math.min(safeW*.74/Math.max(.055,(360-gap)*k),(mapH-Math.min(w,h)*(cfg.overlap??0))*.65/Math.max(.055,north-south))/range;
  const mid=origin+(cfg.panX??0)*w/(scale*k*range);
  const center=latitude-(cfg.panY??0)*h/(scale*range);
  const X=(lng:number)=>w/2+(lng-mid)*scale*k, Y=(lat:number)=>cy+(center-lat)*scale;
  return {mid,scale,X,Y,k,center,from:(x:number,y:number)=>({
    lng:wrap(mid+(x-w/2)/scale/k),lat:Math.min(90,Math.max(-90,center+(cy-y)/scale))})};
}
export function mapPick(photos:PhotoAsset[],cfg:AtlasConfig,w:number,h:number,x:number,y:number){
  const all=sites(photos,cfg),region=all.filter(p=>p.city?.[3]===cfg.focus);
  if(!all.length)return;
  return projection(cfg.focus&&region.length?region:all,cfg,w,h).from(x,y);
}

function composeAtlas(cfg:AtlasConfig,w:number,h:number,photos:PhotoAsset[],wall:boolean){
  const {art,box,type,line}=press();
  const all=sites(photos,cfg);
  const region=cfg.focus?all.filter(p=>p.city?.[3]===cfg.focus):[];
  const list=region.length?region:all;
  if(!list.length)return art;
  const mode=cfg.mode??'route', [paper,sea,land,ink,primary]=palettes[cfg.theme??'jade'],accent=cfg.accent||primary;
  const baseStyle=cfg.base??'street',minimal=baseStyle==='minimal',outline=baseStyle==='outline';
  const face=cfg.fontFamily&&fontCatalog[cfg.fontFamily] ? `ps:${fontCatalog[cfg.fontFamily]}` as const : cfg.face??(cfg.lettering==='simple'?'sans':'serif');
  const {s,pad,top,mapW,mapH}=metrics(cfg,w,h);
  const inset=Math.min(w,h)*(cfg.overlap??0);
  const safeX=Math.max(pad,inset+s*.017);
  const safeY=Math.max(top,safeX),bottom=h-pad-inset;
  const titleY=inset+(top-inset)*.52;
  const rect={x:pad,y:top,w:mapW,h:mapH};
  const dot=(x:number,y:number,r:number,c:string,a=1)=>{if(r>0)box(x-r,y-r,r*2,r*2,c,a,r)};
  for(let i=7;i>0;i--)box(-s*i*.0025,s*.005,w+s*i*.005,h+i*s*.003,'#291e10',.038);
  box(0,0,w,h,paper);
  if(cfg.showTitle!==false){
    type(cfg.title?.trim()||(region.length?cityName(region[0].city!,cfg):'')||'旅の足跡',safeX+(w-2*safeX)*.19,titleY,(w-2*safeX)*.36,s*.066,ink,face);
    line(w*.415,titleY,w*.58,titleY,accent,s*.003);
    type(({thread:'VOYAGE',route:'ROUTE',dots:'POINTS',heat:'DENSITY',cities:'PLACES'})[mode]+'   /   '+String(list.filter(p=>!p.manual).length).padStart(3,'0'),
      safeX+(w-2*safeX)*.81,titleY,(w-2*safeX)*.36,s*.044,ink);
  }
  box(pad,top,mapW,mapH,outline?paper:sea);
  const {mid,scale,X,Y,k,center,from}=projection(list,cfg,w,h);
  const path=(points:number[],color:string,alpha:number,r=0)=>{
    art.push({...rect,kind:r?'path':'polygon',ink:color,alpha,r,points:points.map(v=>Math.round(v*100)/100)});
  };
  for(const [kind,l,t,r,b,data] of earth.layers as [number,number,number,number,number,string][]){
    if(baseStyle==='admin'&&kind>=2)continue;
    if(kind>=3&&(minimal||baseStyle==='terrain'||(outline&&kind===3)||cfg.local===false||mapH/scale>4))continue;
    if(Y(b)>h-pad||Y(t)<top||Math.max((r-l)*k,b-t)*scale<s*.0018)continue;
    for(const shift of [-360,0,360,720]){
      if(X(r+shift)<pad||X(l+shift)>w-pad)continue;
      let raw=cache.get(data);
      if(!raw){raw=unpack(data);cache.set(data,raw)}
      let q:XY[]=[];
      for(let i=0;i<raw.length;i+=2){
        const x=X(raw[i]/1000+shift),y=Y(raw[i+1]/1000),last=q.at(-1);
        if(!last||Math.abs(last[0]-x)+Math.abs(last[1]-y)>s*.0016)q.push([x,y]);
      }
      if(kind===2||kind===4){
        if(q.length>1){
          if(kind===4)path(q.flat(),ink,.26,s*.0021);
          else path(q.flat(),sea,.94,mapH/scale<1?s*.006:s*.0026);
        }
      }else{
        q=clip(clip(clip(clip(q,0,pad,1),0,w-pad,-1),1,top,1),1,h-pad,-1);
        if(q.length>=3){
          if(kind===3){
            path(q.flat(),ink,.086);
            path([...q,...q.slice(0,1)].flat(),ink,.13,s*.0015);
            continue;
          }
          path(q.flat(),outline?paper:kind?sea:land,1);
          if(!minimal)path([...q,...q.slice(0,1)].flat(),ink,outline?.55:.14,s*.0016);
        }
      }
    }
  }
  if(baseStyle==='admin'){
    const seen=new Set<string>();
    const detail=Math.min(1,3*scale/mapH);
    for(const [l,b,r,t,name,en,unit,data] of boundaries as [number,number,number,number,string,string,number,string][]){
      const shift=360*Math.round((mid-(l+r)/2)/360);
      if(X(r+shift)<pad||X(l+shift)>w-pad||Y(b)<top||Y(t)>h-pad)continue;
      if(Math.max((r-l)*k,t-b)*scale<s*.008)continue;
      let raw=cache.get(data);
      if(!raw){raw=unpack(data);cache.set(data,raw)}
      let q:XY[]=[];
      for(let i=0;i<raw.length;i+=2){
        const x=X(raw[i]/unit+shift),y=Y(raw[i+1]/unit),last=q.at(-1);
        if(!last||Math.hypot(x-last[0],y-last[1])>s*.002)q.push([x,y]);
      }
      q=clip(clip(clip(clip(q,0,pad,1),0,w-pad,-1),1,top,1),1,h-pad,-1);
      if(q.length<3)continue;
      path(q.flat(),[accent,ink,land,sea][name.charCodeAt(0)%4],.115);
      path([...q,q[0]].flat(),ink,.085+.36*detail,s*(.00065+.0011*detail));
      if(!seen.has(en)&&scale*(r-l)*k>s*.21&&scale*(t-b)>s*.13&&!list.some(p=>p.city?.[3]===en)){
        const x=X((l+r)/2+shift),y=Y((t+b)/2);
        if(x>safeX+s*.1&&x<w-safeX-s*.1&&y>safeY+s*.03&&y<bottom-s*.03)
          type(cfg.english?en:name,x,y,s*.19,s*.023,ink,face,.46);
        seen.add(en);
      }
    }
  }
  const local=baseStyle!=='admin'&&cfg.local!==false&&mapH/scale<.66
    ? cityDetail(art,X,Y,rect,s,[paper,sea,outline?paper:land,ink],cfg.english,baseStyle) : undefined;
  const interval=baseStyle==='terrain'?contours(art,rect,s,from,mapH/scale,ink):0;
  if(cfg.grid??(baseStyle==='street')){
    const step=(v:number)=>[.01,.025,.05,.1,.25,.5,1,2,5,10,15,30,60,90].find(t=>t*v>s*.18)??90;
    for(let dx=step(scale*k),l=Math.ceil((mid-mapW/2/scale/k)/dx)*dx;X(l)<w-pad;l+=dx)
      line(X(l),top,X(l),h-pad,ink,s*.001,.105);
    for(let dy=step(scale),a=Math.ceil((center-mapH/2/scale)/dy)*dy;Y(a)>top;a+=dy)
      line(pad,Y(a),w-pad,Y(a),ink,s*.001,.105);
  }
  const thread=mode==='thread',usePins=mode!=='heat'&&(cfg.pins??thread);
  const grouped=list.some(p=>p.city)&&(cfg.group?cfg.group==='city':!region.length&&(thread||mode==='cities'));
  const radius=s*(usePins?.012:.0072)*Math.min(2,Math.max(.4,cfg.point??1));
  type Point={x:number;y:number;n:number;city?:City;time?:number;manual?:boolean};
  const names=new Map<string,Point>();

  const points=list.map(p=>{
    const x=X(mid+wrap(p.lng-mid)),y=Y(p.lat);
    const pt={x,y,n:p.manual?0:1,city:p.city,time:p.time,manual:p.manual};
    if(p.city){
      const key=p.city[3],b=names.get(key);
      if(!b)names.set(key,{...pt});
      else{
        b.n++;
        b.x+=(x-b.x)/b.n;b.y+=(y-b.y)/b.n;
      }
    }
    return pt;
  });
  for(const c of cfg.places??[]){
    const pin=names.get(c.id);
    if(!pin)continue;
    const x=X(mid+wrap(c.lng-mid)),y=Y(c.lat);
    if(x>pad+radius*2&&x<w-pad-radius*2&&y>top+radius*2&&y<h-pad-radius*2){pin.x=x;pin.y=y}
  }
  const visible=({x,y}:Point)=>x>pad+radius*2&&x<w-pad-radius*2&&y>top+radius*2&&y<h-pad-radius*2;
  const pins=(grouped?[...names.values()]:points).filter(visible);
  const bins=new Map<string,Point>();
  for(const p of pins){
    const size=mode==='heat'?s*.044:usePins?radius*1.85:radius*.94;
    const key=grouped?p.city![3]:Math.round(p.x/size)+','+Math.round(p.y/size);
    const bin=bins.get(key);
    if(!bin)bins.set(key,{...p});
    else {bin.n++;bin.x+=(p.x-bin.x)/bin.n;bin.y+=(p.y-bin.y)/bin.n}
  }
  // Fine waxed cord: a shallow gravitational sag, displaced shadow, edge, filament and reflected light.
  const cord=s*.00235*(cfg.threadWidth??1);
  const fibers:number[][]=[];
  const link=(a:Point,b:Point)=>{
    const dx=b.x-a.x,dy=b.y-a.y,len=Math.hypot(dx,dy);
    if(len<radius*1.4)return;
    const bend=thread?Math.min(s*.033,len*.045):Math.min(s*.092,len*.135);
    const q:number[]=[];
    for(let i=0;i<=36;i++){
      const t=i/36;
      q.push(a.x+dx*t,a.y+dy*t+(thread?1:-1)*4*bend*t*(1-t));
    }
    fibers.push(q);
    const shift=(x:number,y:number)=>q.map((n,i)=>n+(i%2?y:x));
    if(thread){
      // The lifted middle of the strand casts a wider penumbra than its ends.
      const shadow=q.map((v,i)=>v+cord*(i%2?1.24:.62)*(1+Math.sin(Math.floor(i/2)*Math.PI/36)));
      path(shadow,'#311e11',.055,cord*3.3);
      path(shadow,'#281606',.16,cord*1.62);
      path(shift(0,cord*.34),'#391d16',.72,cord*1.24);
      path(q,accent,1,cord);
      path(shift(-cord*.14,-cord*.21),'#fff2d9',.45,cord*.24);
      // Twisted cotton plies follow the local tangent, independent of print DPI.
      const twists=Math.max(2,Math.min(140,Math.round(len/(cord*3.6))));
      for(const phase of [0,Math.PI]){
        const strand:number[]=[];
        for(let i=0;i<=twists*5;i++){
          const t=i/(twists*5),offset=Math.sin(i*Math.PI*.4+phase)*cord*.37;
          strand.push(a.x+dx*t-dy/len*offset,a.y+dy*t+4*bend*t*(1-t)+dx/len*offset);
        }
        path(strand,phase?'#481b0e':'#fff3cf',phase?.36:.46,cord*.145);
      }
    }else{
      path(q,paper,.82,cord*1.7);
      path(q,accent,.84,cord*.82);
    }
  };
  if(mode==='route'||thread){
    const seen=new Set<string>();
    let last:Point|undefined;
    for(const p of pins){
      if(!thread&&!Number.isFinite(p.time))continue;
      if(last){
        const key=[last,p].map(o=>Math.round(o.x/radius)+','+Math.round(o.y/radius)).sort().join('/');
        if(!seen.has(key)){link(last,p);seen.add(key)}
      }
      last=p;
    }
  }
  const metal=({wood:['#4a301e','#92613c','#d39a5b','#f0cc96'],porcelain:['#5c574f','#aaa499','#eee9df','#fffefa'],glass:['#22373a','#408986','#a6dad2','#ecffff'],brass:['#4a2c14','#9e6932','#f4c772','#ffe5aa'],silver:['#293238','#7d8589','#e0e4e7','#fffefe'],red:['#531c15','#983226','#d15442','#f59468']})[cfg.pinMetal??'brass'];
  const tack=(x:number,y:number,r:number)=>{
    art.push({kind:'pool',x:x+r*.46,y:y+r*.78,w:r*1.55,h:r*1.25,ink:'#150b06',alpha:.46});
    dot(x+r*.42,y+r*.66,r*.84,'#210f05',.17);
    dot(x,y,r*.48,metal[0]);
    if(thread)for(let i=0;i<2;i++){
      const t=r*(.71+i*.21);
      dot(x,y,t,accent);dot(x,y,t-Math.min(cord*.97,r*.32),metal[0]);
    }
    line(x,y,x-r*.24,y-r*.57,metal[1],r*.5);
    x-=r*.25;y-=r*.52;
    if(cfg.pinMetal==='wood'){
      dot(x,y+r*.16,r,metal[0]);dot(x,y,r,metal[3]);dot(x,y,r*.94,metal[2]);
      for(let i=-5;i<=5;i++){
        const v=i*.156,dx=Math.sqrt(.81-v*v);
        path(Array.from({length:15},(_,j)=>[x+dx*r*(j/7-1),y+r*(v+.044*Math.sin(i+j*.58))]).flat(),metal[1],.47,r*(i%3?.035:.074));
      }
      return;
    }
    if(cfg.pinMetal==='glass'||cfg.pinMetal==='porcelain'){
      const glass=cfg.pinMetal==='glass';
      dot(x,y,r,metal[0],.87);dot(x,y,r*.94,metal[1],.95);
      for(let i=0;i<12;i++)dot(x-r*i*.026,y-r*i*.03,r*(.91-.052*i),metal[2],glass?.12:.32);
      dot(x-r*.34,y-r*.42,r*.19,metal[3],.95);
      if(glass)dot(x+r*.28,y+r*.44,r*.21,metal[3],.68);
      return;
    }
    dot(x,y+r*.14,r,metal[0]);
    box(x-r,y-r,r*2,r*2,metal[3],1,r,metal[0]);
    box(x-r*.87,y-r*.86,r*1.74,r*1.74,metal[1],1,r*.87,metal[2]);
    // Off-centre dome, warm reflected underside and brushed metal glints.
    for(let j=0;j<12;j++){
      const t=j/12,rr=r*(.8-t*.62);
      dot(x-r*(.04+t*.24),y-r*(.08+t*.22),rr,j<5?metal[2]:metal[3],j<5?.29:.125);
    }
    for(let j=0;j<19;j++){
      const t=-.57+j*.061,half=r*Math.sqrt(.43-t*t)*.93;
      line(x-half,y+t*r,x+half,y+t*r-r*.06,j%3?metal[3]:metal[0],r*.012,.12);
    }
    // A narrow reflected rim and short crescent of window light over the dome.
    for(const [start,end,rr,tone] of [[.22,1.28,.79,metal[3]],[3.52,4.86,.86,'#fffcec']] as const){
      const arc:number[]=[];
      for(let i=0;i<=12;i++){
        const theta=start+(end-start)*i/12;
        arc.push(x+Math.cos(theta)*rr*r,y+Math.sin(theta)*rr*r);
      }
      path(arc,tone,.75,r*.055);
    }
    art.push({kind:'pool',x:x-r*.33,y:y-r*.39,w:r*.63,h:r*.58,ink:'#ffffeb',alpha:.83});
    dot(x-r*.38,y-r*.42,r*.14,'#fffdeb',.95);
  };
  const max=Math.max(1,...[...bins.values()].map(b=>b.n));
  for(const {x,y,n} of bins.values()){
    const weight=Math.log1p(n)/Math.log1p(max);
    const r=radius*(.82+weight*.43);
    if(usePins){
      let clearance=Infinity;
      if(bins.size<450)for(const other of bins.values()){
        if(other.x===x&&other.y===y)continue;
        clearance=Math.min(clearance,Math.hypot(other.x-x,other.y-y));
      }
      tack(x,y,Math.max(r*.53,Math.min(r,clearance*.445)));
    }
    else if(mode==='heat'){
      const size=Math.min(radius*(8+weight*11),x-pad,w-pad-x,y-top,h-pad-y);
      for(const [ink,mul,alpha] of [[accent,1,.45+.54*weight],['#ffa33d',.6,.22+.72*weight],['#fff3a6',.3,weight**2]] as const)
        art.push({kind:'pool',x,y,w:size*mul,h:size*mul,ink,alpha});
    }else{
      dot(x,y,r*2.15,accent,.135);dot(x,y,r*1.39,paper,.97);dot(x,y,r,accent);
      if(mode!=='dots')dot(x,y,r*.39,paper);
    }
  }
  const occupied=[...bins.values()].map(({x,y})=>({x,y,hw:radius*2.1,hh:radius*2.1}));
  if(cfg.compass!==false)occupied.push({x:w-safeX-s*.055,y:safeY+s*.078,hw:s*.06,hh:s*.09});
  if(cfg.showScale!==false)occupied.push({x:safeX+mapW*.09,y:bottom-s*.06,hw:mapW*.09,hh:s*.06});
  const vacant=(u:number,v:number,hw:number,hh:number)=>u-hw>safeX&&u+hw<w-safeX&&v-hh>safeY&&v+hh<bottom&&
    !occupied.some(b=>Math.abs(b.x-u)<hw+b.hw&&Math.abs(b.y-v)<hh+b.hh);
  const clearThread=(u:number,v:number,hw:number,hh:number)=>!fibers.some(q=>{
    for(let i=2;i<q.length;i+=2){
      if(Math.min(q[i-2],q[i])<u+hw&&Math.max(q[i-2],q[i])>u-hw&&
        Math.min(q[i-1],q[i+1])<v+hh&&Math.max(q[i-1],q[i+1])>v-hh)return true;
    }
    return false;
  });
  const scaleText=cfg.labelSize??1;
  // A light paper halo follows the type. Lettering remains vector-based at poster size.
  const caption=(str:string,u:number,v:number,width:number,f:number)=>{
    for(const [dx,dy] of [[-1,0],[1,0],[0,1],[0,-1]])type(str,u+dx*f*.054,v+dy*f*.054,width,f,paper,face,.85);
    type(str,u,v,width,f,ink,face);
  };
  let count=0;
  if(mode==='cities'||(cfg.labels??mode!=='heat')){
    for(const {x,y,n,city} of [...names.values()].filter(visible).sort((a,b)=>b.n-a.n)){
      if(!city||cfg.allLabels===false&&count>=(cfg.labelLimit??18))break;
      const name=cityName(city,cfg);
      const latin=cfg.lettering==='bilingual'&&!cfg.english&&!city[3].startsWith('place-')&&name!==city[3]?city[3].toUpperCase():'';
      const text=name+(mode==='cities'&&n?'  '+n:'');
      const fs=s*(mode==='cities'?.034:.029)*scaleText;
      const width=Math.max(Array.from(text).reduce((sum,c)=>sum+(c.charCodeAt(0)>255?1.09:.67),0),latin.length*.34);
      const hw=Math.min(mapW*.2,fs*(.3+width*.5)),hh=fs*(latin?1.02:.7);
      const candidates=[[1,0],[-1,0],[0,-1],[0,1],[1,-1],[-1,1],[-1,-1],[1,1],[0,-2],[0,2],[1,2],[-1,2],[-1,-2],[1,-2],[2,0],[-2,0]];
      if(cfg.allLabels!==false){
        // Search outward into unused paper around crowded hubs.
        for(let ring=1;ring<=14;ring++)for(let j=0;j<24;j++){
          const t=(j+ring*.37)*Math.PI/12,dist=s*(.046+ring*.021);
          candidates.push([Math.cos(t)*dist/(hw+radius*2.6),Math.sin(t)*dist/(hh+radius*2.6)]);
        }
      }
      for(const [dx,dy] of candidates){
        const u=x+dx*(hw+radius*2.6),v=y+dy*(hh+radius*2.6);
        if(!vacant(u,v,hw,hh)||!clearThread(u,v,hw,hh))continue;
        if(dx*dy||Math.abs(dy)+Math.abs(dx)>1||Math.hypot(x-u,y-v)>s*.066){
          const f=radius*1.8/Math.hypot(u-x,v-y);
          const k=Math.min(hw/Math.max(.001,Math.abs(u-x)),hh/Math.max(.001,Math.abs(v-y)));
          line(x+(u-x)*f,y+(v-y)*f,u-(u-x)*k,v-(v-y)*k,ink,s*.00115,.57);
        }
        caption(text,u,v-(latin?fs*.26:0),hw*2,fs);
        if(latin)type(latin,u,v+fs*.55,hw*2,fs*.47,ink,'mono',.86);
        occupied.push({x:u,y:v,hw:hw+fs*.21,hh:hh+fs*.26});count++;break;
      }
    }
  }
  if(local&&(cfg.localNames??!minimal)){
    const seen=new Set<string>();
    for(const label of local.labels){
      const {x,y,text}=label,fs=s*.018*scaleText;
      const hw=fs*(text.length*.53+.22),hh=fs*.82;
      if(seen.has(text)||seen.size>=(cfg.allLabels===false?22:64)||!vacant(x,y,hw,hh)||!clearThread(x,y,hw,hh))continue;
      type(text,x,y,hw*2,fs,ink,face,.66);
      occupied.push({x,y,hw:hw+fs*1.1,hh:fs*1.5});
      seen.add(text);
    }
  }

  if(cfg.showScale!==false){
  const unit=111.2/scale, km=mapW*.14*unit,base=10**Math.floor(Math.log10(km));
  const distance=base*(km/base>=5?5:km/base>=2?2:1),len=distance/unit;
  const x=safeX+s*.037,y=bottom-s*.047;
  line(x,y,x+len,y,ink,s*.005);
  for(const a of [x,x+len])line(a,y,a,y-s*.013,ink,s*.004);
  type(distance>=1?Math.round(distance)+' km':Math.round(distance*1000)+' m',x+len*.5,y-s*.038,len,s*.033,ink);
  }
  if(cfg.compass!==false){
  const u=w-safeX-s*.055,v=safeY+s*.107;
  type('N',u,v-s*.057,s*.06,s*.04,ink);
  path([u,v-s*.03,u+s*.023,v+s*.035,u,v+s*.022,u-s*.023,v+s*.035],ink,.89);
  }
  const border=cfg.border;
  if(border&&border!=='plain'){
    for(const d of border==='double'?[s*.008,s*.016]:[s*.011]){
      const oak=border==='oak';
      art.push({kind:'path',x:0,y:0,w,h,points:[d,d,w-d,d,w-d,h-d,d,h-d,d,d],ink:oak?'#997453':ink,r:s*(oak?.019:.002),alpha:.86});
      if(oak)line(d,d,w-d,d,'#e8c8a2',s*.004,.86);
    }
  }
  const source=[baseStyle==='admin'?'geoBoundaries · OSM / Wambacher · Natural Earth':'',baseStyle==='terrain'?'Mapzen Terrain'+(interval?'  /  '+interval+' m':''):'',
    local?.covered?'OpenFreeMap  ·  © OpenMapTiles  ·  © OpenStreetMap contributors':''].filter(Boolean).join('   ·   ');
  if(source)type(source,w*.5,bottom+pad*.48,w-2*safeX,s*.016,ink,'mono',.86);
  if(wall){
    for(let k=0;k<28;k++){
      const d=Math.sin(k*18.17)*s*.003;
      box(w*.38+d,-s*.027+k*s*.0028,w*.24-d*2,s*.003,'#c9b58b',.31);
    }
    box(w*.38,-s*.027,w*.24,s*.08,'#c1ad84',.68,0,'#f3e6c4');
    for(let i=0;i<52;i++)box(w*.38+i*w*.0046,-s*.027,w*.0014,s*.08,paper,.15);
  }
  return art;
}

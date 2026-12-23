import index from './cityIndex.json';
import type {AtlasConfig} from './types';
import type {Mark} from './press';

export type Tile={paths:[number,number[]][];labels:[number,number,string,string,number][]};
export type Label={x:number;y:number;text:string;rank:number};
type Layer=Tile|number[];
const tiles=new Map<string,Layer>();
let resolveTile:(key:string)=>Layer|undefined=()=>undefined;
export let revision=0;
export function setTileProvider(get:typeof resolveTile){resolveTile=get}
export function installTile(key:string,tile:Layer){tiles.set(key,tile);revision++}
export function readTile(key:string){
  const data=tiles.get(key)??resolveTile(key);
  if(data)tiles.set(key,data);
  return data;
}

// Tiles use Web Mercator. Project each sample into the exact same local plane as the GPS data.
const long=(x:number)=>x/2048*360-180;
const lat=(y:number)=>Math.atan(Math.sinh(Math.PI*(1-2*y/2048)))*180/Math.PI;
const ids=Object.keys(index).map(key=>{const [i,j]=key.split('-').map(Number);return {key,i,j}});
export function cityDetail(art:Mark[],X:(n:number)=>number,Y:(n:number)=>number,
  rect:{x:number;y:number;w:number;h:number},s:number,colors:string[],english=false,base:AtlasConfig['base']='street'){
  const {x,y,w,h}=rect,[paper,sea,land,ink]=colors;
  const labels:Label[]=[];
  let covered=0;
  for(const {key,i,j} of ids){
    const left=X(long(i)),right=X(long(i+1)),top=Y(lat(j)),bottom=Y(lat(j+1));
    const l=Math.max(left,x),r=Math.min(right,x+w),t=Math.max(y,top),b=Math.min(y+h,bottom);
    if(l>=r||t>=b)continue;
    const tile=readTile(key);
    if(!tile||Array.isArray(tile))continue;
    covered++;
    const bounds={x:l,y:t,w:r-l,h:b-t};
    art.push({kind:'box',...bounds,ink:land,alpha:1});
    const u=(n:number)=>left+n/4096*(right-left),v=(n:number)=>Y(lat(j+n/4096));
    const styles:[string,number,number][]=[
      [ink,.058,0],[paper==='#192c39'?'#699482':'#8aaa82',.31,0],[sea,1,0],[sea,.93,.003],
      [ink,.21,.00165],[ink,.42,.0025],[ink,.42,.00125]
    ];
    for(const [kind,raw] of tile.paths){
      if(base==='minimal'&&kind!==2&&kind!==3)continue;
      if(base==='terrain'&&![2,3,5].includes(kind))continue;
      if(base==='outline'&&kind<2)continue;
      const [color,alpha,width]=styles[kind];
      const points:number[]=[];
      let minX=Infinity,minY=Infinity,maxX=-Infinity,maxY=-Infinity;
      for(let k=0;k<raw.length;k+=2){
        const px=u(raw[k]),py=v(raw[k+1]);
        if(k&&k+2<raw.length&&Math.abs(px-points.at(-2)!)+Math.abs(py-points.at(-1)!)<s*.0012)continue;
        minX=Math.min(px,minX);maxX=Math.max(px,maxX);minY=Math.min(py,minY);maxY=Math.max(py,maxY);
        points.push(Math.round(px*100)/100,Math.round(py*100)/100);
      }
      if(maxX<l||maxY<t||minX>r||minY>b||Math.max(maxX-minX,maxY-minY)<s*.002)continue;
      if(kind===5&&base==='street')art.push({kind:'path',...bounds,ink:paper,r:s*.005,alpha:.85,points});
      art.push({kind:width?'path':'polygon',...bounds,r:s*width*(base==='outline'?1.22:1),ink:color,alpha:kind>=4&&base==='terrain'?.18:alpha,points});
    }
    for(const [px,py,name,en,rank] of tile.labels){
      const tx=u(px),ty=v(py);
      if(tx>l&&tx<r&&ty>t&&ty<b)labels.push({x:tx,y:ty,text:english&&en?en:name,rank});
    }
  }
  return {covered,labels:labels.sort((a,b)=>a.rank-b.rank)};
}

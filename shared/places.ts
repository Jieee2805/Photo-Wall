import earth from './earth.json';
import boundaries from './regions.json';
import {located,type Located} from './geo';
import type {AtlasConfig,CustomPlace,PhotoAsset} from './types';

export type City=[number,number,string,string];
export type Site={lat:number;lng:number;id:string;city?:City;time?:number;manual?:boolean};
export const wrap=(a:number)=>((a+540)%360)-180;
export const cos=(a:number)=>Math.cos(a*Math.PI/180);
export function unpack(data:string){
  const coords:number[]=[];
  let n=0,shift=0;
  for(let i=0;i<data.length;i++){
    const part=data.charCodeAt(i)-63;
    n|=(part&31)<<shift;
    if(part>=32){shift+=5;continue}
    coords.push((coords.at(-2)??0)+((n>>>1)^-(n&1)));
    shift=n=0;
  }
  return coords;
}
const rings=new Map<string,number[]>();
type Region=[number,number,number,number,string,string,number,string];
function within(data:string,x:number,y:number){
  let points=rings.get(data);
  if(!points){points=unpack(data);rings.set(data,points)}
  let inside=false;
  for(let i=0,j=points.length-2;i<points.length;j=i,i+=2){
    const a=points[i],b=points[i+1],c=points[j],d=points[j+1];
    if((b>y)!==(d>y)&&x<(c-a)*(y-b)/(d-b)+a)inside=!inside;
  }
  return inside;
}
// Coastal islands and reclaimed land missing from the historical county polygons.
const coast:City[]=[[113.37,22.13,'珠海','Zhuhai'],[113.56,22.27,'珠海','Zhuhai'],
  [113.53,22.11,'珠海','Zhuhai'],[109.12,21.04,'北海','Beihai']];
const nearest=new WeakMap<Located,City|null>();
function distance(lat:number,lng:number,x:number,y:number){
  return Math.hypot(y-lat,wrap(x-lng)*cos(lat))*111.2;
}
function lookup(lat:number,lng:number):City|null{
  for(const [l,b,r,t,name,key,scale,data] of boundaries as Region[]){
    if(lng>=l&&lat>=b&&lng<=r&&lat<=t&&within(data,lng*scale,lat*scale))return [lng,lat,name,key];
  }
  // Never cross the HK/Macau boundary by radial proximity.
  let best=26,found:City|null=null;
  for(const c of cities){
    if(Math.abs(lat-c[1])>.24||/^(Macao|Macau|Hong Kong)$/i.test(c[3]))continue;
    const d=distance(lat,lng,c[0],c[1]);
    if(d<best){best=d;found=c}
  }
  return found;
}
const cities=[...coast,...earth.cities as City[]];
export function cityAt(p:Located){
  if(!nearest.has(p))nearest.set(p,lookup(p.gps.lat,p.gps.lng));
  return nearest.get(p)??undefined;
}
export const cityName=(c:City,a:AtlasConfig)=>a.aliases?.[c[3]]||c[a.english&&!c[3].startsWith('place-')?3:2];
const customCity=(p:CustomPlace):City=>[p.lng,p.lat,p.name,p.id];
export const validPlace=(p:CustomPlace)=>Number.isFinite(p.lat)&&Number.isFinite(p.lng)&&Math.abs(p.lat)<=90&&Math.abs(p.lng)<=180&&p.name?.trim();
export function sites(photos:PhotoAsset[],a:AtlasConfig={}){
  const places=a.places?.filter(validPlace)??[];
  const result:Site[]=[];
  for(const p of photos){
    const assigned=places.find(c=>c.id===a.assignments?.[p.id]);
    if(!located(p)&&!assigned)continue;
    const {lat,lng}=assigned??p.gps!;
    let match=assigned,best=Infinity;
    if(!assigned)for(const c of places){
      const d=distance(lat,lng,c.lng,c.lat);
      if(c.radius>0&&d<=c.radius&&d<best){match=c;best=d}
    }
    const city=match?customCity(match):located(p)?cityAt(p):undefined;
    if(!match&&city&&a.excludedCities?.includes(city[3]))continue;
    result.push({id:p.id,time:p.timestampMs,lat,lng,city});
  }
  for(const c of places){
    if(!result.some(p=>p.city?.[3]===c.id))
      result.push({lat:c.lat,lng:c.lng,id:c.id,city:customCity(c),manual:true});
  }
  return result.sort((a,b)=>(a.time??Infinity)-(b.time??Infinity)||a.id.localeCompare(b.id));
}
export function placeNames(photos:PhotoAsset[],a:AtlasConfig={}){
  const counts=new Map<string,[City,number]>();
  for(const {city,manual} of sites(photos,a)){
    if(!city)continue;
    const cell=counts.get(city[3])??[city,0];
    if(!manual)cell[1]++;
    counts.set(city[3],cell);
  }
  return [...counts.values()].sort((a,b)=>b[1]-a[1]);
}

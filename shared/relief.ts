import index from './terrainIndex.json';
import type {Mark} from './press';
import {readTile} from './cityDetail';

type Rect={x:number;y:number;w:number;h:number};
type Sample=(x:number,y:number)=>{lat:number;lng:number};

// Choose the finest available offline source for each sample, including the
// antimeridian. Bilinear resampling + a short smoothing kernel suppress DEM steps.
function heights(from:Sample,box:Rect,nx:number,ny:number,span:number){
  const grids=new Map<string,number[]|undefined>();
  const levels=span<1?[10,7,5,2]:span<6?[7,5,2]:span<62?[5,2]:[2];
  const sample=(lng:number,lat:number)=>{
    const x=(lng+180)/360,y=(1-Math.asinh(Math.tan(Math.max(-85,Math.min(lat,85))*Math.PI/180))/Math.PI)/2;
    for(const z of levels){
      const X=x*2**z,Y=y*2**z,i=Math.floor(X),j=Math.floor(Y);
      const id=z+'-'+i+'-'+j;
      if(!Object.hasOwn(index,id))continue;
      if(!grids.has(id)){
        const data=readTile('dem-'+id);
        grids.set(id,Array.isArray(data)?data:undefined);
      }
      const a=grids.get(id);
      if(!a)return 0;
      const u=Math.min(254.999,Math.max(0,(X-i)*256-.5)),v=Math.min(254.999,Math.max(0,(Y-j)*256-.5));
      const k=Math.floor(u)+Math.floor(v)*256;
      const f=u%1,g=v%1;
      return (a[k]*(1-f)+a[k+1]*f)*(1-g)+(a[k+256]*(1-f)+a[k+257]*f)*g;
    }
    return 0;
  };
  const raw=new Float32Array(nx*ny);
  for(let j=0;j<ny;j++)for(let i=0;i<nx;i++){
    const {lat,lng}=from(box.x+i*box.w/(nx-1),box.y+j*box.h/(ny-1));
    raw[j*nx+i]=sample(lng,lat);
  }
  const tmp=raw.slice();
  for(let pass=0;pass<2;pass++){
    for(let k=1;k<raw.length-1;k++)if(k%nx&&k%nx!==nx-1)tmp[k]=(raw[k-1]+2*raw[k]+raw[k+1])*.25;
    for(let k=nx;k<raw.length-nx;k++)raw[k]=(tmp[k-nx]+2*tmp[k]+tmp[k+nx])*.25;
  }
  return raw;
}

// Marching squares. Each crossing has one edge ID shared by both cells.
// Join the segments before sending them to Canvas / Core Graphics.
export function contours(art:Mark[],box:Rect,s:number,from:Sample,span:number,ink:string){
  const {x,y,w,h}=box,step=Math.max(w,h)/216;
  const nx=Math.ceil(w/step)+1,ny=Math.ceil(h/step)+1;
  const a=heights(from,box,nx,ny,span);
  let peak=0;
  for(const v of a)peak=Math.max(peak,v);
  const interval=[10,20,25,50,100,150,200,250,500,1000].find(n=>n*16>=peak)??1000;
  for(let z=interval;z<peak;z+=interval){
    const edges=new Map<number,number[]>();
    function join(a:number,b:number){
      if(!edges.has(a))edges.set(a,[]);
      if(!edges.has(b))edges.set(b,[]);
      edges.get(a)!.push(b);edges.get(b)!.push(a);
    }
    for(let j=0;j<ny-1;j++)for(let i=0;i<nx-1;i++){
      const k=j*nx+i,b=a[k]>=z,c=a[k+1]>=z,d=a[k+nx+1]>=z,e=a[k+nx]>=z;
      if(b===c&&c===d&&d===e)continue;
      const l=[];
      if(b!==c)l.push(k*2);
      if(c!==d)l.push((k+1)*2+1);
      if(d!==e)l.push((k+nx)*2);
      if(e!==b)l.push(k*2+1);
      if(l.length===4){
        if(b)l.push(l.shift()!);
        join(l[2],l[3]);
      }
      join(l[0],l[1]);
    }
    const major=z%(4*interval)===0;
    for(const degree of [1,2])for(const [start,next] of edges){
      if(next.length!==degree)continue;
      const points:number[]=[];
      let key:number|undefined=start;
      while(key!==undefined){
        const k=key>>1,vertical=key%2===1;
        const f=(z-a[k])/(a[k+(vertical?nx:1)]-a[k]);
        const px=x+(k%nx+(vertical?0:f))*w/(nx-1),py=y+(Math.floor(k/nx)+(vertical?f:0))*h/(ny-1);
        points.push(Math.round(px*100)/100,Math.round(py*100)/100);
        const around:number[]=edges.get(key)??[];
        edges.delete(key);
        const other=around.find(id=>edges.has(id));
        if(other===undefined&&around.includes(start)&&points.length>4)points.push(points[0],points[1]);
        key=other;
      }
      if(points.length<8)continue;
      art.push({...box,kind:'path',points,ink,alpha:major?.54:.32,r:s*(major?.00175:.001)});
    }
  }
  return peak>=interval?interval:0;
}

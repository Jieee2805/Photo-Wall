// Offline cartography for YOHAKU. Pass a folder with the ne_10m GeoJSON layers (strip the ne_10m_ prefix)
// from https://github.com/nvkelso/natural-earth-vector/tree/master/geojson
// Natural Earth, public domain https://www.naturalearthdata.com/about/terms-of-use/
import fs from 'node:fs';
const load = layer => JSON.parse(fs.readFileSync(process.argv[2]+'/'+layer+'.json')).features;
function simplify(p, eps) {
  const keep=new Set([0,p.length-1]), stack=[[0,p.length-1]];
  while(stack.length){
    const [a,b]=stack.pop(), [x,y]=p[a], dx=p[b][0]-x,dy=p[b][1]-y;
    let best=eps*eps, k=-1;
    for(let i=a+1;i<b;i++){
      const u=p[i][0]-x,v=p[i][1]-y;
      const t=Math.min(1,Math.max(0,(u*dx+v*dy)/(dx*dx+dy*dy||1)));
      const d=(u-t*dx)**2+(v-t*dy)**2;
      if(d>best){best=d;k=i}
    }
    if(k!==-1){keep.add(k); stack.push([a,k],[k,b])}
  }
  return p.filter((_,i)=>keep.has(i));
}
// Delta-coded polylines at 0.001 degree precision for compact offline storage.
function pack(q){
  let lastX=0,lastY=0,data='';
  function write(v){
    let n=v<0?-2*v-1:2*v;
    while(n>=32){data+=String.fromCharCode(63+32+n%32);n>>=5}
    data+=String.fromCharCode(63+n);
  }
  for(const pair of q){
    const x=Math.round(pair[0]*1000),y=Math.round(pair[1]*1000);
    write(x-lastX);write(y-lastY);lastX=x;lastY=y;
  }
  return data;
}
const layers=[];
for(const [kind,name,tolerance] of [[0,'land',.022],[3,'urban_areas',.006],[1,'lakes',.018],[2,'rivers_lake_centerlines',.008],[4,'roads',.01]]){
  for(const {geometry:g,properties:f} of load(name)){
    if(kind===2 && f.scalerank>8) continue;
    if(kind===3 && f.area_sqkm<70)continue;
    if(kind===4 && (f.scalerank>5||f.type==='Ferry Route'))continue;
    const line=kind===2||kind===4;
    for(const shape of g.type.startsWith('Multi')?g.coordinates:[g.coordinates]){
      const p=line?shape:shape[0];
      const q=simplify(p,tolerance);
      if(q.length<(line?2:4))continue;
      let l=180,t=90,r=-180,b=-90;
      for(const [x,y] of q){
        l=Math.min(l,x);t=Math.min(t,y);r=Math.max(r,x);b=Math.max(b,y);
      }
      layers.push([kind,...[l,t,r,b].map(x=>+x.toFixed(3)),pack(q)])
    }
  }
}
const cities=load('populated_places').map(({geometry:g,properties:f})=>
 [...g.coordinates.map(x=>+x.toFixed(3)),f.NAME_ZH||f.NAME,f.NAME]);
fs.writeFileSync('shared/earth.json',JSON.stringify({layers,cities}));

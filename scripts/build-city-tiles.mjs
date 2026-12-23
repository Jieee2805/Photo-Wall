// Input: local OpenFreeMap z11 PBFs. Attribution and reproducibility in ATLAS.md.
import fs from 'node:fs';
import path from 'node:path';
import {createRequire} from 'node:module';
import {gzipSync} from 'node:zlib';
const dir=path.resolve(process.argv[2]),load=createRequire(dir+'/package.json');
const {VectorTile}=load('@mapbox/vector-tile'),{PbfReader}=load('pbf');
const index={},buffers=[];
let cursor=0;
for(const f of fs.readdirSync(dir+'/tiles').filter(f=>f.endsWith('.pbf')).sort()){
  const {layers}=new VectorTile(new PbfReader(fs.readFileSync(dir+'/tiles/'+f)));
  const paths=[],labels=[];
  for(const layer of ['landcover','park','landuse','water','waterway','transportation','place']){
    const l=layers[layer];if(!l)continue;
    for(let i=0;i<l.length;i++){
      const geom=l.feature(i),p=geom.properties,c=p.class;
      if(layer==='place'){
        if(!['town','suburb','village','island'].includes(c))continue;
        const pt=geom.loadGeometry()[0][0];
        if(pt.x>=0&&pt.y>=0&&pt.x<l.extent&&pt.y<l.extent&&p.name)
          labels.push([pt.x/l.extent*4096,pt.y/l.extent*4096,p['name:zh']||p.name,p['name:en']||'',p.rank||25]);
        continue;
      }
      let kind=layer==='water'?2:layer==='waterway'?3:layer==='transportation'?
        (c==='rail'?6:['motorway','trunk'].includes(c)?5:['primary','secondary','tertiary'].includes(c)?4:-1):
        layer==='park'||['grass','wood','park','forest'].includes(c)?1:c==='residential'?0:-1;
      if(kind<0||geom.type===1)continue;
      for(const line of geom.loadGeometry()){
        const flat=[];
        for(let j=0;j<line.length;j++){
          const x=Math.round(line[j].x/l.extent*4096),y=Math.round(line[j].y/l.extent*4096);
          if(j&&j+1<line.length&&Math.abs(x-flat.at(-2))+Math.abs(y-flat.at(-1))<6)continue;
          flat.push(x,y);
        }
        if(flat.length>=(kind<=2?8:4))paths.push([kind,flat]);
      }
    }
  }
  const buf=gzipSync(JSON.stringify({paths:paths.sort((a,b)=>a[0]-b[0]),labels}));
  index[f.slice(0,-4)]=[cursor,buf.length];buffers.push(buf);cursor+=buf.length;
}
fs.writeFileSync('server/cities.bin',Buffer.concat(buffers));
fs.writeFileSync('shared/cityIndex.json',JSON.stringify(index));

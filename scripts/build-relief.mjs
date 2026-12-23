// Fixed, public coverage only. Never send a photo or its location to a map service.
import fs from 'node:fs';
import {execFile} from 'node:child_process';
import {promisify} from 'node:util';
import sharp from 'sharp';
import {gzipSync} from 'node:zlib';

const root=process.argv[2];
if(!root)throw Error('Specify a local terrain cache directory');
const ids=new Set();
for(let x=0;x<4;x++)for(let y=0;y<4;y++)ids.add('2-'+x+'-'+y);
for(let x=22;x<=29;x++)for(let y=10;y<=15;y++)ids.add('5-'+x+'-'+y);
for(const key of Object.keys(JSON.parse(fs.readFileSync('shared/cityIndex.json','utf8')))){
  const [x,y]=key.split('-').map(Number);
  for(const z of [7,10])ids.add([z,x>>(11-z),y>>(11-z)].join('-'));
}
const run=promisify(execFile),jobs=[...ids],data=new Map();
await Promise.all(Array.from({length:4},async()=>{
  while(jobs.length){
    const key=jobs.shift();
    const file=root+'/'+key+'.png';
    if(!fs.existsSync(file))await run('curl',['-fsSL','--retry','3','--max-time','40','https://s3.amazonaws.com/elevation-tiles-prod/terrarium/'+key.replaceAll('-','/')+'.png','-o',file]);
    const rgb=await sharp(file).removeAlpha().raw().toBuffer();
    const values=[];
    for(let i=0;i<rgb.length;i+=3)values.push(Math.max(0,rgb[i]*256+rgb[i+1]-32768));
    data.set(key,gzipSync(JSON.stringify(values)));
    if(jobs.length%40===0)console.log(jobs.length,'remaining');
  }
}));
let offset=0;
const index={};
const buffers=[...ids].map(key=>{
  const buf=data.get(key);index[key]=[offset,buf.length];offset+=buf.length;return buf;
});
fs.writeFileSync('server/terrain.bin',Buffer.concat(buffers));
fs.writeFileSync('shared/terrainIndex.json',JSON.stringify(index));

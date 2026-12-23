import fs from 'node:fs';
import path from 'node:path';
import {gunzipSync} from 'node:zlib';
import terrain from '../shared/terrainIndex.json';
import cities from '../shared/cityIndex.json';
import {setTileProvider} from '../shared/cityDetail';

export function cityTile(key:string) {
  const dem=key.startsWith('dem-'),index:Record<string,number[]>=dem?terrain:cities;
  if(dem)key=key.slice(4);
  if(!Object.hasOwn(index,key))return;
  const [offset,length]=index[key as keyof typeof index];
  const buf=Buffer.alloc(length);
  const fd=fs.openSync(path.resolve(__dirname,dem?'terrain.bin':'cities.bin'),'r');
  try{
    if(fs.readSync(fd,buf,0,length,offset)!==length)throw Error('Incomplete city tile');
    return buf;
  }finally{fs.closeSync(fd)}
}
setTileProvider(key=>{
  const data=cityTile(key);
  return data&&JSON.parse(gunzipSync(data).toString('utf8'));
});

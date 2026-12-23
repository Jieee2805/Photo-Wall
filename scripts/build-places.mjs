// Build offline boundary index. See scripts/ATLAS.md for data and licensing.
import {readFileSync,writeFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import path from 'node:path';
const root=path.resolve(process.argv[2]),read=name=>JSON.parse(readFileSync(root+'/'+name+'.json'));
const {pinyin}=createRequire(root+'/package.json')('pinyin-pro');
const names=new Map();
const roman=name=>pinyin(name,{toneType:'none',type:'array'}).join('');
function add(name,city){
  if(!name||!city||/直辖县|辖区/.test(city))return;
  const label=city.replace(/市$/,'');
  const code=roman(name);
  if(names.has(code)&&names.get(code)!==label)names.set(code,null);
  else names.set(code,label);
}
for(const p of read('codes')){
  add(p.name,p.name);
  for(const c of p.children||[]){
    const city=c.name==='市辖区'?p.name:c.name;
    add(c.name,city);
    for(const d of c.children||[])add(d.name,city);
  }
}
const renamed={Doumenxian:'珠海',Zhuhaishi:'珠海',Huadushi:'广州',Panyushi:'广州',Chenggongxian:'昆明',Shundeshi:'佛山',Zhongdianxian:'香格里拉',Deqinxian:'德钦',Lijiangnaxizuzizhixian:'丽江',Wongyuanxian:'韶关',Zhanjianghsi:'湛江',Yangxixian:'阳江',Suichuanxian:'吉安',Dalishi:'大理',Chongqingshi:'重庆',Shanghaishi:'上海',Beijingshi:'北京',Tianjinshi:'天津'};
const japanese={Tokyo:'东京',Osaka:'大阪',Kyoto:'京都',Yokohama:'横滨',Kobe:'神户',Narita:'成田',Chiba:'千叶',Sapporo:'札幌',Otaru:'小樽',Hakodate:'函馆',Tomakomai:'苫小牧',Noboribetsu:'登别',Toyako:'洞爷湖',Mori:'森町',Nakafurano:'中富良野',Furano:'富良野',Yakumo:'八云町',Asahikawa:'旭川',Nagoya:'名古屋',Fukuoka:'福冈',Kawasaki:'川崎',Chitose:'千岁',Nara:'奈良',Naha:'那霸',Biei:'美瑛',Kamakura:'镰仓',Sendai:'仙台'};
const wards='Adachi Arakawa Bunkyo Chiyoda Chuo Edogawa Itabashi Katsushika Kita Koto Meguro Minato Nakano Nerima Ota Setagaya Shibuya Shinagawa Shinjuku Suginami Sumida Taito Toshima'.split(' ');
const out=[];
function store(label,key,g,precision){
  for(const poly of g.type==='Polygon'?[g.coordinates]:g.coordinates){
    const ring=poly[0], xs=ring.map(p=>p[0]),ys=ring.map(p=>p[1]);
    if(xs.length<4)continue;
    const quant=v=>Math.round(v*precision);
    const [l,b,r,t]=[Math.min(...xs),Math.min(...ys),Math.max(...xs),Math.max(...ys)].map(v=>quant(v)/precision);
    let s='',a=0,c=0;
    function pack(v){
      let n=v<0?-v*2-1:v*2;
      while(n>=32){s+=String.fromCharCode(95+n%32);n>>=5}
      s+=String.fromCharCode(63+n);
    }
    for(const [x,y] of ring){
      const u=quant(x),v=quant(y);
      if(a===u&&c===v)continue;
      pack(u-a);pack(v-c);a=u;c=v;
    }
    out.push([l,b,r,t,label,key,precision,s]);
  }
}
for(const {properties:p,geometry:g} of read('units').features){
  if(p.ADMIN.startsWith('Macao'))store('澳门','Macau',g,100000);
  if(p.ADMIN.startsWith('Hong Kong'))store('香港','Hong Kong',g,100000);
}
for(const {properties:p,geometry:g} of read('counties').features){
  const n=p.shapeName,label=renamed[n]||names.get(n?.toLowerCase());
  if(!label)continue;
  let key=roman(label);
  store(label,key[0].toUpperCase()+key.slice(1),g,1000);
}
for(const {properties:p,geometry:g} of read('japan').features){
  let n=p.shapeName;
  if(!n)continue;
  const [x,y]=g.type==='Polygon'?g.coordinates[0][0]:g.coordinates[0][0][0];
  if(x>139.5&&x<140&&y>35.45&&y<35.9&&wards.includes(n))n='Tokyo';
  store(japanese[n]||n,n,g,1000);
}
writeFileSync('shared/regions.json',JSON.stringify(out));
console.log(out.length,'rings');

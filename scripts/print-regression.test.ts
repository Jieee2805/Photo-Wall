// Run with node --import tsx --test scripts/print-regression.test.ts
import '../server/cityDetail';
import {atlasArt,mapPick} from '../shared/atlas';
import {placeNames,sites} from '../shared/places';
import {avoids,bounds} from '../shared/negativeSpace';
import {test} from 'node:test';
import assert from 'node:assert/strict';
import {generateLayout} from '../shared/layoutEngine';
import {createDefaultDocument,FILM_CARTRIDGE_PRESETS,normalizeFilmCartridge} from '../shared/palettes';
import {execFileSync} from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';
import sharp from 'sharp';
import {decorationArt,filmArt,imprint,mountArt} from '../shared/printArt';
import {stickerArt,STICKER_TEMPLATES} from '../shared/stickerArt';
import {planGrades,gradeFilters} from '../shared/colorGrading';
import type {PhotoAsset} from '../shared/types';

const photos:PhotoAsset[] = Array.from({length:324},(_,i)=>({
  id:String(i),filePath:'',fileName:String(i),width:1200,height:900,fileSize:0,mtimeMs:0,
  aspect:[1.5,1,.75,1.33][i%4],isHDR:true,isLive:false,headroom:3,
  oklch:{l:[.22,.54,.58,.85][i%4],c:.06,h:(i*25)%360},dominantHex:'#556677',
  dateTaken:'2026:'+String(i<125?1:2+i%11).padStart(2,'0')+':12',timestampMs:i,
  gps:{lat:20+i%4,lng:i%2?179:-179},
}));

test('Smart exposure affects dark photos, keeps blacks anchored and leaves source settings intact',()=>{
  const {tone}=createDefaultDocument();
  assert.equal(planGrades(tone,photos).table.size,0);
  const settings={...tone,autoLift:.7};
  const plan=planGrades(settings,photos);
  assert.equal(plan.lifted,81);
  assert.ok(plan.table.get('0')!.shadows>0);
  assert.equal(plan.table.has('3'),false);
  const filters=gradeFilters(settings,photos);
  assert.equal(filters.filter('3'),'none');
  assert.notEqual(filters.filter('0'),'none');
  assert.equal(filters.defs.size,1);
  assert.equal([...filters.defs.values()][0].rTable[0],0);
  assert.equal(settings.shadows,0);
  assert.equal(planGrades({...tone,autoColor:.8},photos).lifted,0);
});

test('Both orientations reserve a separate lane for text and optical codes',()=>{
  const doc=createDefaultDocument();
  doc.styleId='film';
  for(const orientation of ['horizontal','vertical'] as const){
    Object.assign(doc.film,{orientation,rowsPerSheet:1,firstFrame:98,perforationScale:1.2,filmLabel:'長いフィルム名称 400'});
    const {placed,decorations}=generateLayout(photos,doc);
    assert.ok(decorations.length>1);
    assert.equal(placed.length,324);
    assert.equal(decorations[0].framePositions![0].num,98);
    for(const d of decorations){
      const vertical=orientation==='vertical';
      const height=vertical?d.width:d.height;
      const fp=d.framePositions![0];
      const rim=(height-(vertical?fp.w:fp.h))/2;
      const marks=filmArt(d,doc.film);
      for(const m of marks){
        if(m.kind==='type'){
          assert.ok(m.y-m.h/2>=.56*rim && m.y+m.h/2<=height-.56*rim);
          assert.ok(m.x>=m.w/2 && m.x+m.w/2<=(vertical?d.height:d.width));
        }
        if(m.kind==='box' && m.ink==='#D9AE68') assert.ok(m.y>.56*rim && m.y+m.h<rim);
      }
    }
  }
});

test('GPS print is opt-in, uses only the exhibition selection and handles no locations',()=>{
  const doc=createDefaultDocument();
  doc.styleId='gallery';
  const head=generateLayout(photos,doc).decorations.find(d=>d.kind==='masthead')!;
  const hidden=decorationArt(doc,head,photos);
  assert.deepEqual(hidden,decorationArt(doc,head,[]));
  doc.gallery.showRoute=true;
  assert.deepEqual(hidden,decorationArt(doc,head,[]));
  const map=generateLayout(photos,doc).decorations.find(d=>d.kind==='atlas')!;
  assert.deepEqual(decorationArt(doc,map,[]),[]);
  const route=decorationArt(doc,map,photos)!;
  assert.ok(route.some(m=>m.kind==='path'));
  assert.ok(route.every(m=>[m.x,m.y,m.w,m.h,...(m.points??[])].every(Number.isFinite)));
  doc.hiddenIds=photos.map(p=>p.id).slice(1);
  assert.ok(!generateLayout([{...photos[0],gps:undefined},...photos.slice(1)],doc).decorations.some(d=>d.kind==='atlas'));
});

test('Slide mounts and postcards retain distinct lettering and deterministic print marks',()=>{
  const doc=createDefaultDocument();
  doc.styleId='film';doc.film.style='slideMount';
  const item=generateLayout(photos.slice(0,6),doc).placed[0];
  const date=photos[0].dateTaken;
  const art=mountArt(doc,item,date)!;
  assert.ok(art.some(m=>m.text==='001'));
  assert.ok(art.some(m=>m.text==='2026.01'));
  doc.styleId='postcard';
  assert.deepEqual(imprint(doc,item,date),imprint(doc,item,date));
  assert.ok(mountArt(doc,item,date)!.some(m=>m.kind==='stripe'));
  doc.postcard.showPostmark=false;doc.postcard.showStampCorner=false;
  assert.deepEqual(imprint(doc,item,date),[]);
});

test('Structured templates fit landscape, portrait and square paper without dropping frames',()=>{
  for(const styleId of ['zine','gallery','film','standard'] as const)
    for(const [aspectWidth,aspectHeight] of [[1,2],[16,9],[4,3],[1,1]])
      for(const count of [1,7,25,324]){
        const doc=createDefaultDocument();
        doc.styleId=styleId;
        Object.assign(doc.canvas,{aspectWidth,aspectHeight});
        const {placed,canvasWidth:w,canvasHeight:h}=generateLayout(photos.slice(0,count),doc);
        assert.equal(new Set(placed.map(p=>p.photoId)).size,count);
        for(const p of placed){
          assert.ok(p.width>0 && p.height>0);
          assert.ok(p.x-p.width/2>=0 && p.y-p.height/2>=0);
          assert.ok(p.x+p.width/2<=w && p.y+p.height/2<=h, styleId+' '+count);
        }
      }
});

test('Balanced HDR brings both extremes toward the selected median, never grades SDR or overrides bypass',()=>{
  const {tone}=createDefaultDocument();
  const list=[1.5,3,5,1].map((headroom,i)=>({...photos[i],headroom,isHDR:i!==3}));
  const {gains,table}=planGrades({...tone,hdrBalance:1},list);
  assert.equal(table.size,0);
  assert.ok(gains.get('0')!>1 && gains.get('2')!<1);
  assert.ok(!gains.has('1')&&!gains.has('3'));
  assert.equal(planGrades(tone,list).gains.size,0);
  assert.equal(planGrades({...tone,hdrBalance:1},list.slice(0,1)).gains.size,0);
});

test('Meter distinguishes cast, bright highlights and shadows even at the same dominant color',()=>{
  const {tone}=createDefaultDocument();
  const meter={low:.1,mid:.46,high:.85,warm:0,green:0,chroma:.18};
  const set=[{...meter,mid:.18},{...meter,mid:.75,high:.99},{...meter,warm:.07,green:-.04}]
    .map((meter,i)=>({...photos[0],id:String(i),meter}));
  const {table}=planGrades({...tone,autoLift:1,autoBalance:1,autoColor:1},set);
  assert.ok(table.get('0')!.shadows>0);
  assert.ok(table.get('1')!.highlights<0);
  assert.ok(table.get('2')!.temperature<0&&table.get('2')!.tint<0);
});

test('City labels, route, density and dots use real geography and stay deterministic',()=>{
  const doc=createDefaultDocument();
  doc.styleId='gallery';doc.gallery.showRoute=true;
  const list=[{...photos[1],gps:{lat:35.68,lng:139.7}},{...photos[2],gps:{lat:34.69,lng:135.5}}];
  const map=generateLayout(list,doc).decorations.find(d=>d.kind==='atlas')!;
  for(const mode of ['cities','heat','dots','route'] as const){
    doc.gallery.atlas={mode};
    const marks=decorationArt(doc,map,list)!;
    assert.deepEqual(marks,decorationArt(doc,map,[...list].reverse()));
    assert.ok(marks.some(m=>m.kind==='polygon'&&(m.points?.length??0)>10));
    assert.equal(marks.some(m=>m.kind==='pool'),mode==='heat');
    if(mode==='cities')assert.ok(marks.some(m=>m.kind==='type'&&m.text?.includes('  1')));
  }
});

test('Digit apertures and map reserve real space without duplicating or losing photos',()=>{
  for(const styleId of ['photowall','standard'] as const){
    const doc=createDefaultDocument();doc.styleId=styleId;
    doc.photowall.showRoute=true;
    doc.photowall.atlas={position:'center'};
    for(const digits of ['2026','081','4','444444','']){
      doc[styleId].digits=digits;
      for(const n of [1,2,3,18,44,64,324]){
        const {placed,decorations}=generateLayout(photos.slice(0,n),doc);
        assert.equal(placed.length,n);
        assert.equal(new Set(placed.map(p=>p.photoId)).size,n);
        const map=decorations.find(d=>d.kind==='atlas');
        for(const p of placed){
          assert.ok(p.width>0&&p.height>0);
          if(map)assert.ok(p.x+p.width/2<=map.x||p.x-p.width/2>=map.x+map.width||p.y-p.height/2>=map.y+map.height);
        }
      }
    }
  }
});

test('Mixed wall only imprints postcard frames and supports every color direction',()=>{
  const doc=createDefaultDocument();
  doc.photowall.selectedFrames=['postcard','wood'];
  const sequences=new Set<string>();
  for(const mode of ['colorGradientH','colorGradientV','colorUp','colorDown','colorOrbit','colorClockwise'] as const){
    doc.arrangement=mode;
    const {placed}=generateLayout(photos.slice(0,60),doc);
    sequences.add(placed.map(p=>p.x.toFixed(1)).join(','));
    for(const p of placed){
      assert.equal(!!mountArt(doc,p),p.frameOverride==='postcard');
      assert.equal(!!imprint(doc,p).length,p.frameOverride==='postcard');
    }
  }
  assert.equal(sequences.size,6);
});

test('City focus and aliases use the local place list, only valid GPS enters the printed count',()=>{
  const doc=createDefaultDocument();
  doc.styleId='gallery';doc.gallery.showRoute=true;
  const list=[{...photos[1],gps:{lat:35.68,lng:139.7}},{...photos[2],gps:{lat:34.69,lng:135.5}},
    {...photos[3],gps:{lat:91,lng:0}}];
  const map=generateLayout(list,doc).decorations.find(d=>d.kind==='atlas')!;
  doc.gallery.atlas={mode:'dots',focus:'Tokyo',aliases:{Tokyo:'東京散歩'}};
  const marks=decorationArt(doc,map,list)!;
  assert.ok(marks.some(m=>m.text?.endsWith('001')));
  assert.ok(marks.some(m=>m.text==='東京散歩'));
  doc.gallery.atlas={mode:'heat',focus:'Other'};
  assert.ok(decorationArt(doc,map,list)!.some(m=>m.text?.endsWith('002')));
});

test('Reserved slots preserve manual swaps and a cleared aperture restores free positioning',()=>{
  const doc=createDefaultDocument();
  doc.photowall.digits='2026';
  const base=generateLayout(photos,doc).placed;
  doc.reservedOrder=base.map(p=>p.photoId);
  const [first,second]=doc.reservedOrder;
  doc.overrides[first]={x:doc.canvas.logicalWidth*.5,y:doc.canvas.logicalHeight*.5};
  doc.reservedOrder.splice(0,2,second,first);
  const swapped=generateLayout(photos,doc).placed;
  assert.equal(swapped[0].photoId,second);
  assert.equal(swapped[1].photoId,first);
  doc.overrides[first]={x:123,y:321};
  const manuallyPlaced=generateLayout(photos,doc).placed.find(p=>p.photoId===first)!;
  assert.equal(manuallyPlaced.x,123);
  assert.equal(manuallyPlaced.y,321);
  doc.photowall.digits='';
  const restored=generateLayout(photos,doc).placed.find(p=>p.photoId===first)!;
  assert.equal(restored.x,123);
  assert.equal(restored.y,321);
});

test('Coastal boundaries distinguish Zhuhai and Macau. Custom markers can relocate a photo without GPS',()=>{
  const shots=[{...photos[0],gps:{lat:22.189,lng:113.544}},{...photos[1],gps:{lat:22.05,lng:113.4}},
    {...photos[2],gps:undefined}];
  assert.deepEqual(placeNames(shots).map(([c])=>c[2]),['澳门','珠海']);
  const c={id:'place-1',name:'海风',lat:22.051,lng:113.4,radius:1};
  const a={places:[c],assignments:{'2':c.id}};
  assert.equal(placeNames(shots,a)[0][1],2);
  assert.equal(sites(shots,a).find(p=>p.id==='2')?.lat,c.lat);
  assert.equal(shots[2].gps,undefined);
  assert.ok(sites(shots,{places:[{...c,radius:0}]}).some(p=>p.manual));
  const pos=mapPick(shots,{...a,focus:c.id,showTitle:false},800,520,400,260)!;
  assert.ok(Math.abs(pos.lng-c.lng)<1e-6&&Math.abs(pos.lat-22.0505)<1e-6);
});

test('Street, minimal, outline and terrain use different print geometry, with independent grouping and heading',()=>{
  const list=[{...photos[0],gps:{lat:32.06,lng:118.8}},{...photos[1],gps:{lat:32.08,lng:118.85}}];
  const cfg={focus:'Nanjing',mode:'thread',title:'山の旅',face:'maru'} as const;
  const art=atlasArt({...cfg,base:'street',group:'photo'},1200,750,list);
  assert.ok(art.some(m=>m.text==='山の旅'&&m.font==='maru'));
  assert.ok(art.some(m=>m.text?.includes('OpenStreetMap')));
  assert.equal(art.filter(m=>m.kind==='pool').length,4);
  const minimal=atlasArt({...cfg,base:'minimal',group:'city',showTitle:false},1200,750,list);
  assert.equal(minimal.filter(m=>m.kind==='pool').length,2);
  assert.ok(minimal.length<art.length);
  assert.ok(!minimal.some(m=>m.text==='山の旅'||m.text?.includes('VOYAGE')));
  const drawing=atlasArt({...cfg,base:'outline'},1200,750,list);
  assert.notDeepEqual(drawing,art);
  const terrain=atlasArt({...cfg,base:'terrain'},1200,750,list);
  assert.ok(terrain.some(m=>m.text?.includes('Mapzen Terrain  /  ')));
  assert.ok(terrain.some(m=>m.kind==='path'&&m.alpha===.32));
  assert.ok(terrain.every(m=>m.points?.every(Number.isFinite)??true));
});

test('Density and scale control mounted size with and without reserved space, on twine and on the wall',()=>{
  for(const mountMode of ['twine','wall'] as const)for(const digits of ['','2026']){
    const doc=createDefaultDocument(),cfg=doc.photowall;
    Object.assign(cfg,{mountMode,digits,showRoute:!!digits});
    const sizes=(density:number,scaleVariance:number)=>{
      Object.assign(cfg,{density,scaleVariance});
      return generateLayout(photos,doc).placed.map(p=>Math.sqrt(p.width*p.height));
    };
    const dense=sizes(-.25,0),loose=sizes(.35,0),varied=sizes(.35,.42);
    const mean=(a:number[])=>a.reduce((acc,n)=>acc+n,0)/a.length;
    assert.ok(mean(dense)>mean(loose)*1.2);
    assert.ok(loose.some((s,i)=>varied[i]>s*1.15)&&loose.some((s,i)=>varied[i]<s*.85));
  }
});

test('Both templates honor dragged aspect ratios, protect the inner map and let photos cross all four edges',()=>{
  for(const styleId of ['photowall','gallery'] as const)for(const ratio of [.75,1,2.38,3]){
    const doc=createDefaultDocument();doc.styleId=styleId;
    doc[styleId].showRoute=true;
    const a={anchor:{x:.5,y:.5},ratio,overlap:0};
    doc[styleId].atlas=a;
    for(const overlap of [0,.12]){
      a.overlap=overlap;
      const {decorations,placed}=generateLayout(photos,doc);
      const {x,y,width:w,height:h}=decorations.find(d=>d.kind==='atlas')!;
      assert.ok(Math.abs(w/h-ratio)<.0001);
      const inset=Math.min(w,h)*overlap;
      assert.ok(placed.every(p=>avoids(p,[{x:x+inset,y:y+inset,w:w-2*inset,h:h-2*inset}])));
      if(overlap){
        for(const side of [x,x+w])assert.ok(placed.some(p=>p.y>y&&p.y<y+h&&Math.abs(p.x-side)<bounds(p).w/2));
        for(const side of [y,y+h])assert.ok(placed.some(p=>p.x>x&&p.x<x+w&&Math.abs(p.y-side)<bounds(p).h/2));
      }
    }
  }
});

test('Seals stay printable with digital cutouts and a floating map',()=>{
  const doc=createDefaultDocument();Object.assign(doc.photowall,{digits:'2026',showRoute:true,ephemera:true,sealCorner:'bl'});
  const base=generateLayout(photos,doc);
  const stamp=base.decorations.filter(d=>d.kind==='ephemera');
  assert.equal(stamp.length,1);
  assert.ok(stamp[0].x<200&&stamp[0].y>2000);
  assert.ok(decorationArt(doc,stamp[0],photos)?.some(m=>m.text==='JOURNEY'));
  Object.assign(doc.photowall,{digitShape:'round',digitWeight:1.25,sealX:.3});
  const change=generateLayout(photos,doc);
  assert.ok(change.decorations.find(d=>d.kind==='ephemera')!.x>1000);
  assert.notEqual(base.placed[0].width,change.placed[0].width);
});

test('Overlap on an outer corner never allocates small photos in the paper margin',()=>{
  const doc=createDefaultDocument();
  Object.assign(doc.photowall,{showRoute:true,atlas:{position:'right',overlap:.09,size:.39}});
  const {placed,decorations}=generateLayout(photos,doc);
  const map=decorations.find(d=>d.kind==='atlas')!;
  assert.ok(placed.every(p=>p.y>map.y+map.height||p.x<=map.x+map.height*.09));
});

test('A rotated atlas keeps its own size while manual positions can overlap the paper',()=>{
  const d=createDefaultDocument();
  const a={rotation:-23,size:.15,anchor:{x:.5,y:.5},range:.4,panX:.2};
  Object.assign(d.photowall,{showRoute:true,atlas:a});
  const layout=generateLayout(photos,d),m=layout.decorations.find(d=>d.kind==='atlas')!;
  assert.equal(m.rotation,-23);
  assert.ok(m.width<d.canvas.logicalWidth*.16);
  const id=layout.placed[0].photoId;
  d.overrides[id]={x:m.x+m.width/2,y:m.y+m.height/2};
  const manual=generateLayout(photos,d).placed.find(p=>p.photoId===id)!;
  assert.equal(manual.x,d.overrides[id].x);
  assert.equal(manual.y,d.overrides[id].y);
  a.range=2;a.panX=-.1;
  assert.deepEqual(generateLayout(photos,d).decorations.find(v=>v.kind==='atlas'),m);
});

test('Pan and zoom change the inverse map projection without moving the paper',()=>{
  const list=[{...photos[0],gps:{lat:32,lng:118}}];
  const pick=(x:number,range:number,panX=0)=>mapPick(list,{showTitle:false,range,panX},800,500,x,250)!.lng;
  assert.ok(pick(400,1,.2)>pick(400,1));
  assert.ok(Math.abs(pick(500,.25)-118)<Math.abs(pick(500,1)-118));
});

test('Gradient year posters preserve every asset and align all digits in a single print in both templates',()=>{
  for(const styleId of ['standard','film'] as const){
    const d=createDefaultDocument();d.styleId=styleId;
    Object.assign(d[styleId],{digits:'2026',poster:true,posterTop:'#ff779d',posterBottom:'#ffe25b'});
    const {placed,decorations}=generateLayout(photos,d);
    assert.equal(new Set(placed.map(p=>p.photoId)).size,photos.length);
    const banner=decorations.find(d=>d.kind==='poster')!;
    assert.ok(banner.height>0);
    const art=decorationArt(d,banner,photos)!;
    assert.equal(art.length,1);
    assert.equal(art[0].contours?.length,6); // 2026 plus counters of 0 and 6
    assert.ok(art.some(m=>m.ink==='#ff779d'));
    assert.ok(art.some(m=>m.end==='#ffe25b'));
    if(styleId==='film')assert.ok(decorations.some(v=>v.kind==='filmStrip'));
    for(const p of placed)for(const b of banner.posterBands!){
      assert.ok(Math.abs(p.x-banner.x-b.x-b.w/2)>=(p.width+b.w)/2-.01||
        Math.abs(p.y-banner.y-b.y-b.h/2)>=(p.height+b.h)/2-.01);
    }
    assert.ok(placed.every(p=>p.width>0&&p.height>0));
  }
});

test('Dense labelling searches past the original 18 city limit',()=>{
  const places=Array.from({length:29},(_,i)=>({id:'place-'+i,name:'城'+i,lat:32+i%5,lng:115+Math.floor(i/5),radius:0}));
  const art=atlasArt({places,mode:'thread',allLabels:true},1700,1000,[{...photos[0],gps:undefined}]);
  assert.ok(places.every(p=>art.some(m=>m.text===p.name)));
});

test('Excluded automatic cities leave photos intact, restore cleanly and yield to custom places',()=>{
  const shots=[{...photos[0],gps:{lat:22.189,lng:113.544}}];
  const id=placeNames(shots)[0][0][3];
  const atlas={excludedCities:[id]};
  assert.equal(sites(shots,atlas).length,0);
  assert.equal(placeNames(shots,{...atlas,excludedCities:[]})[0][0][3],id);
  assert.equal(sites(shots,{...atlas,places:[{id:'place-x',name:'港口',lat:22.189,lng:113.544,radius:1}]})[0].city?.[2],'港口');
  for(const style of ['gallery','photowall'] as const){
    const d=createDefaultDocument();d.styleId=style;d[style].atlas=atlas;d[style].showRoute=true;
    const layout=generateLayout(shots,d);
    assert.equal(layout.placed.length,1);
    assert.ok(!layout.decorations.some(v=>v.kind==='atlas'));
  }
});

test('Poster gutters, proportions, circles and vertical film remain editable',()=>{
  const d=createDefaultDocument();d.styleId='standard';
  Object.assign(d.standard,{poster:true,digits:'2026',gap:0});
  d.canvas.photoAspectMode='native';
  const a=generateLayout(photos,d).placed;
  d.standard.gap=12;
  const b=generateLayout(photos,d).placed;
  assert.ok(b.every((p,i)=>p.width<a[i].width&&p.height<a[i].height));
  d.canvas.photoAspectMode='square';
  const c=generateLayout(photos,d).placed;
  assert.ok(c.some((p,i)=>p.width!==b[i].width));
  d.standard.tileShape='circle';
  assert.ok(generateLayout(photos,d).placed.every(p=>p.width===p.height));
  d.styleId='film';Object.assign(d.film,{poster:true,digits:'2026',orientation:'vertical'});
  const film=generateLayout(photos,d);
  assert.equal(film.decorations.flatMap(v=>v.framePositions??[]).length,photos.length);
  for(const p of film.placed)for(const q of film.placed)if(p!==q){
    assert.ok(Math.abs(p.x-q.x)>=(p.width+q.width)/2-.01||Math.abs(p.y-q.y)>=(p.height+q.height)/2-.01);
  }
});

import {exportSizes,videoDimensions} from '../shared/exportSizes';

test('JPEG maximum quality, measured covers and live video are priced independently',()=>{
  const square={width:8192,height:8192};
  const opts={quality:1,edge:1920,seconds:3,hdr:true,motionSDR:true,formats:['uhdr-jpeg' as const]};
  const [max]=exportSizes([square],opts);
  const [normal]=exportSizes([square],{...opts,quality:.92});
  assert.ok(max.hdr>normal.hdr*2);
  assert.equal(max.cover,max.hdr);
  const [trial]=exportSizes([square],{...opts,measured:{hdr:100.149,sdr:77.56}});
  assert.ok(Math.abs(trial.motion-106.7)<1);
  assert.equal(trial.cover,100.149);
  const [fullDefault]=exportSizes([square],{...opts,formats:[]});
  assert.equal(fullDefault.cover,max.hdr);
  const [limited]=exportSizes([square],{...opts,formats:[],liveCoverMaxEdge:4096});
  assert.equal(limited.cover,max.hdr/4);
  const [long]=exportSizes([square],{...opts,seconds:6});
  assert.equal(long.motionVideo,max.motionVideo*2);
  assert.equal(long.cover,max.cover);
  const [pq]=exportSizes([square],{...opts,motionSDR:false});
  assert.equal(pq.motionVideo,pq.pq);
  assert.deepEqual(videoDimensions({width:3001,height:4000},1920),{vidW:1440,vidH:1920});
  const [small,big]=exportSizes([{width:1024,height:2048},square],{...opts,measured:{hdr:99,sdr:88}});
  assert.ok(small.motion<big.motion&&!big.measuredCover);
});

test('Poster corner linkage, independent rounding, solid and missing image fallback',()=>{
  const d=createDefaultDocument();d.styleId='standard';
  Object.assign(d.standard,{poster:true,digits:'2026',cornerRadius:24});
  const banner=generateLayout(photos,d).decorations.find(v=>v.kind==='poster')!;
  const mark=()=>decorationArt(d,banner,photos)![0];
  const linked=mark().contours!;
  assert.ok(linked[0].some((x,i)=>i%6===0&&Math.abs(x-linked[0][i+2])===24));
  d.standard.posterLink=false;d.standard.posterRadius=0;
  assert.notDeepEqual(mark().contours,linked);
  Object.assign(d.standard,{posterFill:'solid',posterSolid:'#abc123'});
  assert.equal(mark().ink,'#abc123');assert.equal(mark().end,undefined);
  Object.assign(d.standard,{posterFill:'photo',posterPhotoId:photos[1].id,posterZoom:2,posterY:.21});
  assert.equal(mark().photoId,photos[1].id);
  assert.equal(mark().cropY,.21);
  assert.equal(decorationArt(d,banner,[])![0].photoId,undefined);
});

test('Every digit produces closed contours without internal band edges',()=>{
  const d=createDefaultDocument();d.styleId='film';
  for(const digitShape of ['round','square'])for(const digits of ['123456','7890','8888','1']){
    Object.assign(d.film,{poster:true,digits,digitShape,posterRadius:12});
    const banner=generateLayout(photos,d).decorations.find(v=>v.kind==='poster')!;
    const mark=decorationArt(d,banner,photos)![0];
    assert.ok(mark.contours!.length>=digits.length);
    for(const path of mark.contours!)assert.ok(path.length>=24&&path.length%6===0&&path.every(Number.isFinite));
  }
});

test('Native proofs and layout keep edits isolated to a single source',()=>{
  const doc=createDefaultDocument();
  doc.tone.locals={'2':{exposure:.45,temperature:.06}};
  doc.overrides['2']={cropZoom:2.2,cropY:-.3,cropX:.25};
  const {table}=planGrades(doc.tone,photos);
  assert.equal(table.size,1);
  assert.equal(table.get('2')?.exposure,.45);
  assert.equal(table.get('2')?.locals,undefined);
  const layout=generateLayout(photos,doc);
  assert.equal(layout.placed.find(p=>p.photoId==='2')?.cropZoom,2.2);
  assert.equal(layout.placed.filter(p=>p.cropX!==0).length,1);
  assert.equal(doc.atmosphere.mode,'none');
});

test('Each template reserves an atlas and keeps each source exactly once',()=>{
  for(const styleId of ['film','zine','standard','photowall','gallery','postcard','calendar'] as const){
    const doc=createDefaultDocument();
    doc.styleId=styleId;
    const cfg=styleId==='photowall'?doc.photowall:doc.gallery;
    cfg.showRoute=true;
    cfg.atlas={mode:'dots',pins:true,base:'admin',showScale:false,compass:false,border:'double',pinMetal:'glass',fontFamily:'Songti SC'};
    const list=photos.slice(0,50);
    const {placed,decorations}=generateLayout(list,doc);
    assert.equal(new Set(placed.map(p=>p.photoId)).size,50);
    const map=decorations.find(d=>d.kind==='atlas');
    assert.ok(map);
    const marks=decorationArt(doc,map,list)!;
    assert.ok(marks.some(m=>m.font==='ps:STSongti-SC-Regular'));
    assert.ok(!marks.some(m=>m.text==='N'||m.text?.endsWith(' km')));
    assert.ok(marks.some(m=>m.ink==='#408986'));
  }
});

test('Roll leaders reserve actual space in horizontal and vertical strips',()=>{
  for(const orientation of ['horizontal','vertical'] as const){
    const doc=createDefaultDocument();
    doc.styleId='film';
    Object.assign(doc.film,{orientation,cartridge:'fern',leader:true});
    const {placed,decorations}=generateLayout(photos.slice(0,55),doc);
    const strips=decorations.filter(d=>d.leadWidth);
    assert.ok(strips.length);
    for(const strip of strips){
      assert.ok(filmArt(strip,doc.film).some(m=>m.text==='START  ▶'));
      for(const f of strip.framePositions!){
        assert.ok((orientation==='vertical'?f.y-strip.y:f.x-strip.x)>=strip.leadWidth!-.01);
        assert.ok(placed.some(p=>Math.abs(p.x-f.x-f.w/2)<.01&&Math.abs(p.y-f.y-f.h/2)<.01));
      }
    }
  }
});

test('Journal spreads retain sparse chapters, and opt-in captions leave missing data blank',()=>{
  const doc=createDefaultDocument();
  doc.styleId='zine';
  for(const spread of ['classic','index','columns','panorama'] as const){
    doc.zine.spread=spread;
    const {placed}=generateLayout(photos,doc);
    assert.equal(placed.length,photos.length);
    assert.ok(placed.every(p=>p.width>0&&p.height>0));
  }
  doc.styleId='photowall';
  Object.assign(doc.photowall,{frame:'polaroid',selectedFrames:['polaroid'],printGPS:true,signature:'記憶'});
  assert.ok(generateLayout(photos.slice(0,5),doc).placed.every(p=>p.captionOverride?.includes('°')&&p.captionOverride.endsWith('記憶')));
});

test('Atlas art emits zero banded shadow rects beneath the sheet',()=>{
  const list=[{...photos[0],gps:{lat:35.68,lng:139.7}},{...photos[1],gps:{lat:34.69,lng:135.5}}];
  const marks=atlasArt({mode:'route',theme:'jade',base:'street'},1200,750,list);
  const banded=marks.filter(m=>m.kind==='box'&&m.ink==='#2a2016'&&m.alpha===0.038);
  assert.equal(banded.length,0);
});

test('Single-roll 35mm film reserves leader on first strip and canister on last strip in H and V',()=>{
  for(const orientation of ['horizontal','vertical'] as const){
    for(const placement of ['end','start'] as const){
      const doc=createDefaultDocument();
      doc.styleId='film';
      Object.assign(doc.film,{orientation,cartridge:'honey',leader:true,singleRoll:true,canisterPlacement:placement});
      const {placed,decorations}=generateLayout(photos.slice(0,24),doc);
      const strips=decorations.filter(d=>d.framePositions?.length);
      assert.ok(strips.length>=2);
      const first=strips[0],last=strips[strips.length-1];
      assert.equal(first.rollCapStart,placement==='end'?'leader':'canister');
      assert.ok((first.leadWidth??0)>0);
      assert.equal(last.rollCapEnd,placement==='end'?'canister':'leader');
      assert.ok((last.tailWidth??0)>0);
      for(const mid of strips.slice(1,-1)){
        assert.equal(mid.leadWidth,undefined);
        assert.equal(mid.tailWidth,undefined);
      }
      assert.equal(placed.length,24);
      for(const s of strips){
        for(const f of s.framePositions!){
          const startOff=orientation==='vertical'?f.y-s.y:f.x-s.x;
          const endOff=orientation==='vertical'?(s.y+s.height)-(f.y+f.h):(s.x+s.width)-(f.x+f.w);
          assert.ok(startOff>=(s.leadWidth??0)-0.05);
          assert.ok(endOff>=(s.tailWidth??0)-0.05);
        }
      }
    }
  }
});

test('Calendar chronicle packs all 324 photos with showEmptyMonths true and false',()=>{
  const doc=createDefaultDocument();
  doc.styleId='calendar';
  doc.calendar.showEmptyMonths=true;
  const full=generateLayout(photos,doc);
  assert.equal(full.placed.length,324);
  assert.equal(new Set(full.placed.map(p=>p.photoId)).size,324);
  assert.equal(full.decorations.filter(d=>d.kind==='calendarCell').length,12);
  for(const p of full.placed){
    assert.ok(p.width>0&&p.height>0);
    assert.ok(p.x-p.width/2>=0&&p.y-p.height/2>=0);
    assert.ok(p.x+p.width/2<=full.canvasWidth&&p.y+p.height/2<=full.canvasHeight);
  }
  const sparsePhotos=photos.filter(p=>p.dateTaken?.includes(':01:')||p.dateTaken?.includes(':06:'));
  doc.calendar.showEmptyMonths=false;
  const compact=generateLayout(sparsePhotos,doc);
  assert.equal(compact.placed.length,sparsePhotos.length);
  assert.equal(compact.decorations.filter(d=>d.kind==='calendarCell').length,2);
});

test('stickerArt generates finite marks across all 5 sticker kinds and templates',()=>{
  const kinds=['text','ticket','stamp','note','tag'] as const;
  for(const kind of kinds){
    const marks=stickerArt({
      id:'t_'+kind,kind,variant:kind==='ticket'?'flight':kind==='stamp'?'hanko':kind==='note'?'grid':kind==='text'?'vertical':'pill',
      x:2000,y:1500,width:600,height:300,rotation:0,zIndex:10,
      title:'2026',subtitle:'SUB',body:'LINE 1\nLINE 2',
      paperColor:'#FCF9F2',inkColor:'#2B2825',accentColor:'#4A6274',
    });
    assert.ok(marks.length>0);
    for(const m of marks){
      assert.ok([m.x,m.y,m.w,m.h].every(Number.isFinite));
    }
  }
  for(const tpl of STICKER_TEMPLATES){
    const marks=stickerArt({
      id:tpl.id,kind:tpl.kind,variant:tpl.variant,
      x:2000,y:1500,width:640,height:360,rotation:0,zIndex:10,
      title:tpl.title,subtitle:tpl.subtitle,body:tpl.body,
      paperColor:tpl.paperColor,inkColor:tpl.inkColor,accentColor:tpl.accentColor,
    });
    assert.ok(marks.length>0);
  }
});

test('Legacy film cartridge aliases normalize cleanly and all 6 stocks support start/end placement',()=>{
  assert.equal(normalizeFilmCartridge('honey'),'kodakGold200');
  assert.equal(normalizeFilmCartridge('fern'),'fujiSuperia400');
  assert.equal(normalizeFilmCartridge('carbon'),'ilfordHp5');
  assert.equal(normalizeFilmCartridge('cinestill'),'cinestill800t');
  assert.equal(normalizeFilmCartridge('none'),'none');
  assert.equal(FILM_CARTRIDGE_PRESETS.length,6);

  for(const spec of FILM_CARTRIDGE_PRESETS){
    for(const singleRoll of [true,false]){
      for(const placement of ['start','end'] as const){
        const doc=createDefaultDocument();
        doc.styleId='film';
        Object.assign(doc.film,{cartridge:spec.id,leader:true,singleRoll,canisterPlacement:placement});
        const {decorations}=generateLayout(photos.slice(0,24),doc);
        const strips=decorations.filter(d=>d.framePositions?.length);
        assert.ok(strips.length>=2);
        if(singleRoll){
          assert.equal(strips[0].rollCapStart,placement==='start'?'canister':'leader');
          assert.equal(strips[strips.length-1].rollCapEnd,placement==='start'?'leader':'canister');
        }else if(placement==='start'){
          assert.equal(strips[0].rollCapStart,'both');
        }else{
          assert.equal(strips[0].rollCapStart,'leader');
          assert.equal(strips[0].rollCapEnd,'canister');
        }
      }
    }
  }
});

test('Native SceneKit Metal render-prop renders transparent RGBA canister and fastener PNGs',async()=>{
  const tmpDir=path.join(process.cwd(),'.yohaku-cache','test_pbr_'+process.pid);
  fs.mkdirSync(tmpDir,{recursive:true});
  try{
    const canOut=path.join(tmpDir,'can.png');
    execFileSync('./native/bin/yohaku-engine',['render-prop',JSON.stringify({
      kind:'canister',stock:'kodakUltramax400',lipSide:'left',width:320,height:480,outputPath:canOut,
    })]);
    const canRaw=await sharp(canOut).ensureAlpha().raw().toBuffer({resolveWithObject:true});
    assert.equal(canRaw.info.width,320);
    assert.equal(canRaw.info.height,480);
    assert.equal(canRaw.data[3],0);
    const midIdx=(Math.floor(480/2)*320+Math.floor(320/2))*4;
    assert.equal(canRaw.data[midIdx+3],255);

    const fasOut=path.join(tmpDir,'fas.png');
    execFileSync('./native/bin/yohaku-engine',['render-prop',JSON.stringify({
      kind:'fastener',fastenerType:'brassPin',lightAngle:132,colorHex:'#E8C6C0',width:256,height:256,outputPath:fasOut,
    })]);
    const fasRaw=await sharp(fasOut).ensureAlpha().raw().toBuffer({resolveWithObject:true});
    assert.equal(fasRaw.info.width,256);
    assert.equal(fasRaw.data[3],0);
    const fMid=(128*256+128)*4;
    assert.equal(fasRaw.data[fMid+3],255);
  }finally{
    fs.rmSync(tmpDir,{recursive:true,force:true});
  }
});

test('v6 defaults keep 3D PBR Beta off, disable traditional JP month names, and remove literal Japan clichés from stickers',()=>{
  const doc=createDefaultDocument();
  assert.equal(doc.materialRenderMode,'classic2d');
  assert.equal(doc.calendar.showJapaneseMonths,false);
  assert.ok(!doc.zine.mastheadTitle.includes('旅の記録'));
  assert.ok(!doc.calendar.yearTitle.includes('十二ヶ月暦'));

  const banned=['新干线','NOZOMI','京都','旅の記憶','旅の手帳'];
  for(const tpl of STICKER_TEMPLATES){
    const blob=JSON.stringify(tpl);
    for(const term of banned){
      assert.ok(!blob.includes(term),`Sticker ${tpl.id} should not contain ${term}`);
    }
    const marks=stickerArt({
      id:tpl.id,kind:tpl.kind,variant:tpl.variant,
      x:1000,y:1000,width:600,height:260,rotation:0,zIndex:1,
      title:tpl.title,subtitle:tpl.subtitle,body:tpl.body,
      paperColor:tpl.paperColor,inkColor:tpl.inkColor,accentColor:tpl.accentColor,
    });
    assert.ok(marks.length>0);
    if(tpl.variant==='flight'||tpl.variant==='museum'){
      assert.equal(marks[0].kind,'polygon');
      assert.ok((marks[0].points?.length??0)>=40);
    }
  }
  assert.ok(STICKER_TEMPLATES.some(t=>t.variant==='filmLabel'));
  assert.ok(!STICKER_TEMPLATES.some(t=>t.variant==='shinkansen'));
});

test('Apple Live Photo (.livp) preserves full-res ISO HDR Gain Map for BOTH HEIC and JPEG with matching Live metadata',async()=>{
  const libDir='/Users/jie/Pictures/2026';
  if(!fs.existsSync(libDir))return;
  const sampleJpg=fs.readdirSync(libDir).find(f=>/\.jpe?g$/i.test(f));
  if(!sampleJpg)return;
  const srcPath=path.join(libDir,sampleJpg);

  const tmpDir=path.join(process.cwd(),'.yohaku-cache','test_livp_'+process.pid);
  fs.mkdirSync(tmpDir,{recursive:true});
  try{
    // Scan the sample real HDR photo to get exact metadata & mp4Offset if live
    const scanOut=execFileSync('./native/bin/yohaku-engine',['scan'],{
      input:JSON.stringify({paths:[srcPath],cacheDir:tmpDir,thumbSize:320}),
      encoding:'utf8',
    });
    const asset=JSON.parse(scanOut)[0];
    assert.ok(asset?.isHDR,'Sample photo should be HDR');

    const baseManifest=(outPath:string,fmt:string)=>({
      styleId:'standard',
      materialRenderMode:'classic2d',
      arrangement:'chronological',
      seed:1,
      logicalWidth:1200,
      logicalHeight:900,
      exportScale:1.0,
      tileRect:{x:0,y:0,width:1200,height:900},
      outputPath:outPath,
      format:fmt,
      quality:0.92,
      useHDR:true,
      standard:{gap:0,padding:0,cornerRadius:0,bgColor:'#111111',borderWidth:0,borderColor:'#FFFFFF',tileShape:'rect'},
      photowall:{mountMode:'wall',surface:'warmFelt',surfaceTint:'#EDE6DA',surfaceTextureStrength:0.5,vignetteStrength:0,density:0,scaleVariance:0,rotationJitter:0,frame:'borderless',frameMix:false,frameBorderWidth:1,frameColor:'#FFFFFF',polaroidCaption:false,fastener:'none',fastenerMix:false,fastenerColor:'#FFFFFF',washiPalette:[],shadowElevation:0,shadowSoftness:0.5,shadowWarmth:0.5,lightAngle:132,komorebi:false,komorebiStrength:0},
      film:{style:'kodak35',subMode:'strip35',orientation:'horizontal',stockColor:'obsidian',stripGap:10,frameGap:6,showSprockets:false,showEdgeCodes:false,showExifStamp:false,filmLabel:'TEST',rowsPerSheet:1,heroGreasePencil:false},
      zine:{bgColor:'#F7F4ED',accentColor:'#6E7D71',gap:10,margin:10,showMasthead:false,showChapterHeaders:false,mastheadTitle:'',mastheadSubtitle:'',heroFrequency:1},
      tone:{preset:'original',strength:0.5,exposure:0,liftShadows:0,softContrast:0,warmth:0,hdrEnabled:true,hdrHeadroom:3.0},
      stamp:{enabled:false,title:'',subtitle:'',position:'bottom-right',showStats:false,style:'minimal',scale:1,inkColor:'#000000'},
      totalPhotosCount:1,totalHDRCount:1,totalLiveCount:asset.isLive?1:0,
      assets:[asset],
      placed:[{photoId:asset.id,x:600,y:450,width:1200,height:900,rotation:0,zIndex:1,cropX:0,cropY:0,cropZoom:1,isHero:false,hidden:false,decorSeed:1}],
      decorations:[],
    });

    const heicCover=path.join(tmpDir,'cover.heic');
    const jpgCover=path.join(tmpDir,'cover.jpg');
    const heicMan=path.join(tmpDir,'m_heic.json');
    const jpgMan=path.join(tmpDir,'m_jpg.json');
    fs.writeFileSync(heicMan,JSON.stringify(baseManifest(heicCover,'hdr-heic')));
    fs.writeFileSync(jpgMan,JSON.stringify(baseManifest(jpgCover,'uhdr-jpeg')));
    execFileSync('./native/bin/yohaku-engine',['render-scene',heicMan]);
    execFileSync('./native/bin/yohaku-engine',['render-scene',jpgMan]);

    const rawMov=path.join(tmpDir,'clip.mov');
    const liveMan=path.join(tmpDir,'m_live.json');
    fs.writeFileSync(liveMan,JSON.stringify({
      scene:baseManifest(rawMov,'sdr-png'),
      videoWidth:640,videoHeight:480,fps:15,durationSec:1.5,
      choreography:'sync',transfer:'hlg',useHDR:true,
      tempDir:path.join(tmpDir,'clips'),outputPath:rawMov,
    }));
    execFileSync('./native/bin/yohaku-engine',['render-live',liveMan]);

    for(const [fmt,cover,ext] of [['heic',heicCover,'heic'],['jpeg',jpgCover,'jpg']] as const){
      const livpPath=path.join(tmpDir,`out_${fmt}.livp`);
      const pkgMan=path.join(tmpDir,`pkg_${fmt}.json`);
      const assetId=fmt==='heic'?'11111111-2222-3333-4444-555555555555':'AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE';
      fs.writeFileSync(pkgMan,JSON.stringify({
        stillPath:cover,stillFormat:fmt,movPath:rawMov,outputLivpPath:livpPath,quality:0.92,assetIdentifier:assetId,
      }));
      execFileSync('./native/bin/yohaku-engine',['package-apple-live',pkgMan]);
      assert.ok(fs.existsSync(livpPath));

      const entries=execFileSync('/usr/bin/unzip',['-Z1',livpPath],{encoding:'utf8'}).trim().split('\n').filter(Boolean);
      assert.equal(entries.length,2,`Expected 2 entries in .livp for ${fmt}`);
      assert.ok(entries.includes(`out_${fmt}.${ext}`),`Missing still ${ext} in ${entries}`);
      assert.ok(entries.includes(`out_${fmt}.mov`),`Missing mov in ${entries}`);

      const exDir=path.join(tmpDir,`ex_${fmt}`);
      fs.mkdirSync(exDir,{recursive:true});
      execFileSync('/usr/bin/unzip',['-q','-o',livpPath,'-d',exDir]);
      const probeScript=`
import Foundation
import ImageIO
import AVFoundation
import CoreMedia
let stillURL = URL(fileURLWithPath: "${path.join(exDir,`out_${fmt}.${ext}`)}")
let movURL = URL(fileURLWithPath: "${path.join(exDir,`out_${fmt}.mov`)}")
let src = CGImageSourceCreateWithURL(stillURL as CFURL, nil)!
let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as! [String: Any]
let apple = props[kCGImagePropertyMakerAppleDictionary as String] as? [String: Any]
let m17 = apple?["17"] as? String ?? ""
let gm = CGImageSourceCopyAuxiliaryDataInfoAtIndex(src, 0, kCGImageAuxiliaryDataTypeISOGainMap) != nil
  || CGImageSourceCopyAuxiliaryDataInfoAtIndex(src, 0, kCGImageAuxiliaryDataTypeHDRGainMap) != nil
let headroom = props[kCGImagePropertyExifAuxDictionary as String]
let a = AVURLAsset(url: movURL)
let sem = DispatchSemaphore(value: 0)
var cid = ""
var hasStillMeta = false
var isHLG = false
Task {
  let meta = (try? await a.load(.metadata)) ?? []
  for item in meta {
    if item.identifier == .quickTimeMetadataContentIdentifier {
      cid = (try? await item.load(.stringValue)) ?? ""
    }
  }
  let mTracks = (try? await a.loadTracks(withMediaType: .metadata)) ?? []
  for t in mTracks {
    let fds = (try? await t.load(.formatDescriptions)) ?? []
    for fd in fds {
      let s = String(describing: CMMetadataFormatDescriptionGetIdentifiers(fd))
      if s.contains("still-image-time") { hasStillMeta = true }
    }
  }
  let vTracks = (try? await a.loadTracks(withMediaType: .video)) ?? []
  if let vt = vTracks.first, let fd = (try? await vt.load(.formatDescriptions))?.first {
    if let exts = CMFormatDescriptionGetExtensions(fd) as? [String: Any] {
      let tf = String(describing: exts["CVImageBufferTransferFunction"] ?? "")
      if tf.contains("HLG") { isHLG = true }
    }
  }
  print("\\(gm)|\\(m17)|\\(cid)|\\(hasStillMeta)|\\(isHLG)")
  _ = headroom
  sem.signal()
}
sem.wait()
`;
      const probePath=path.join(tmpDir,`probe_${fmt}.swift`);
      fs.writeFileSync(probePath,probeScript);
      const res=execFileSync('swift',[probePath],{encoding:'utf8'}).trim();
      const [gmStr,m17,cid,hasStill,isHLG]=res.split('|');
      assert.equal(gmStr,'true',`${fmt} cover must retain ISO/HDR Gain Map (${res})`);
      assert.equal(m17,assetId,`${fmt} MakerApple[17] mismatch (${res})`);
      assert.equal(cid,assetId,`${fmt} MOV content.identifier mismatch (${res})`);
      assert.equal(hasStill,'true',`${fmt} MOV must contain still-image-time track (${res})`);
      assert.equal(isHLG,'true',`${fmt} MOV must be HLG HDR (${res})`);
    }
  }finally{
    fs.rmSync(tmpDir,{recursive:true,force:true});
  }
});

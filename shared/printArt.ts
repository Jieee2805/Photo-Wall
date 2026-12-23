import {fontCatalog} from './fontCatalog';
function faceOf(name?:string){
  return name&&fontCatalog[name]?`ps:${fontCatalog[name]}` as const:undefined;
}
import {posterMark} from './poster';
import {FILM_STOCKS, GALLERY_FRAME_MATERIALS} from './palettes';
import {atlasArt} from './atlas';
import {mulberry32} from './layoutEngine';
import type {CollageDocument, DecorativeLine, PhotoAsset, PlacedPhoto} from './types';

import {press} from './press';
export type {Mark} from './press';

export function filmArt(d:DecorativeLine, cfg:CollageDocument['film']) {
  const {art,box,line,type}=press();
  const v=d.orientation==='vertical', w=v?d.height:d.width, h=v?d.width:d.height;
  const stock=FILM_STOCKS[cfg.stockColor], f=d.framePositions ?? [];
  if (!f.length) return art;
  const rim=(h-(v?f[0].w:f[0].h))*.5;
  const holes=d.sprocketSide==='both';
  const ink=cfg.edgeInk || (cfg.stockColor==='ivoryLight'?stock.edgeText:
    cfg.style==='cinema35'?'#ef9270':cfg.style==='fuji120'?'#a9d8bf':stock.edgeText);
  const bodyStart = d.leadWidth ?? 0;
  const bodyEnd = w - (d.tailWidth ?? 0);
  const bodyW = Math.max(1, bodyEnd - bodyStart);
  box(bodyStart,0,bodyW,h,stock.base,1,2);
  box(bodyStart,0,bodyW,h*.35,'#ffffff',.063,1,stock.base);
  box(bodyStart,h*.76,bodyW,h*.24,stock.base,.19,1,'#120e0a');
  // Subtle glossy triacetate sheen strip along upper and lower film rails
  line(bodyStart,h*.009,bodyEnd,h*.009,'#fff6e6',Math.max(.6,rim*.026),.30);
  line(bodyStart,h*.991,bodyEnd,h*.991,'#090705',Math.max(.6,rim*.030),.48);
  for(const sign of [0,1]){
    const y=(depth:number)=>sign ? h-rim*depth : rim*depth;
    line(bodyStart,y(.035),bodyEnd,y(.035),'#ffeddb',rim*.024,.26);
    line(bodyStart,y(.078),bodyEnd,y(.078),'#100b07',rim*.024,.43);
    if(!holes) continue;
    const ph=rim*.39*(cfg.perforationScale ?? 1), pw=ph*.78;
    const count=Math.max(1,Math.round(bodyW/(rim*.82)));
    for(let i=0;i<count;i++){
      const px=bodyStart+(i+.5)*bodyW/count-pw/2, py=y(.32)-ph/2;
      if(cfg.lightboxGlow){
        // Warm luminous backlit halation bleeding around punched KS-1870 sprocket openings
        box(px-.18*rim,py-.18*rim,pw+.36*rim,ph+.36*rim,'#fff4cf',.14,ph*.55);
        box(px-.09*rim,py-.09*rim,pw+.18*rim,ph+.18*rim,'#fff9e4',.28,ph*.38);
      }
      // Beveled KS-1870 punched rim shadow + bright acetate cut lip
      box(px-.042*rim,py-.054*rim,pw+.084*rim,ph+.108*rim,'#050403',.78,ph*.25,'#ccbca0');
      box(px-.012*rim,py+.018*rim,pw+.024*rim,ph+.018*rim,'#fff8eb',cfg.lightboxGlow?.48:.26,ph*.21);
      box(px,py,pw,ph,cfg.lightboxGlow?'#fffef9':stock.sprocketCut,1,ph*.2,cfg.lightboxGlow?'#fff7db':stock.sprocketCut);
    }
  }
  // All ink lives in the inner lane, perforations occupy only the outer 56%.
  const center=rim*(holes?.785:.52), fs=rim*(holes?.265:.43);
  for(const fp of f){
    const x=v?fp.y-d.y:fp.x-d.x, span=v?fp.h:fp.w;
    box(x-rim*.053,rim*.947,span+rim*.106,h-rim*1.894,stock.frameBg,.9,rim*.04);
    if(cfg.lightboxGlow){
      // Luminous backlit rebate hairline inside each frame aperture
      box(x-rim*.02,rim*.975,span+rim*.04,h-rim*1.95,'#fff9e8',.22,rim*.03,'#fff6d6');
    }
    if(cfg.showEdgeCodes) type(d.label ?? '',x+span*.322,center,span*.59,fs,ink,'mono',.95);
    if(cfg.showFrameNumbers){
      type(String(fp.num).padStart(2,'0')+(holes?'A':''),x+span*.5,h-center,span*.49,fs*1.08,ink);
      const tx=x+span*.84;
      line(tx-fs*.27,h-center+fs*.24,tx,h-center-fs*.27,ink,fs*.15);
      line(tx,h-center-fs*.27,tx+fs*.27,h-center+fs*.24,ink,fs*.15);
    }
    if(cfg.showDxBarcode){
      const dx=span*.27/34;
      for(let j=0;j<34;j++){
        const bit=j<2||j>31||((fp.num*391+503)>>(j%12))&1;
        if(bit)box(x+span*.685+j*dx,center-fs*.41,dx*.84,fs*.82,ink,.84);
        if(j%2===0)box(x+span*.685+j*dx,center+fs*.43,dx*.86,fs*.12,ink,.74);
      }
    }
  }
  // Photorealistic 3D canister & contoured S-curve leader tongue are rendered by filmHardware.ts / ProceduralMaterials.swift.
  // Keep only a lightweight marker for regression assertions when leader is reserved.
  if (d.leadWidth && (d.rollCapStart === 'leader' || d.rollCapStart === 'both' || (!d.rollCapStart && cfg.leader))) {
    const can = cfg.cartridge && cfg.cartridge !== 'none' ? cfg.cartridge : null;
    const depth = d.rollCapStart === 'leader' ? 0 : can ? Math.min(d.leadWidth * 0.56, h * 0.72) : 0;
    const width = Math.max(1, d.leadWidth - depth);
    type('START  ▶', depth + width * 0.54, h * 0.31, width * 0.87, h * 0.068, '#ffeac1', 'mono', 0.01);
  }
  return art;
}

// Fit dated GPS points to a local equirectangular grid, unwrapping the date line.
// Map geometry and type are resolved locally before either renderer draws a tile.
export function decorationArt(doc:CollageDocument,d:DecorativeLine,photos:PhotoAsset[]){
  if(d.kind==='poster'){
    const mark=posterMark(doc,d);
    if(mark.photoId&&!photos.some(p=>p.id===mark.photoId))mark.photoId=undefined;
    return [mark];
  }
  if(d.kind==='ephemera'){
    const {art,box,line,type}=press(),w=d.width,c=w/2,ink='#923e2e';
    const rand=mulberry32(4051);
    // Pressed edge, ivory stock and uneven transfer from a circular rubber die.
    box(.018*w,.03*w,.97*w,.97*w,'#321806',.19,c);
    box(0,0,w,w,'#fdfbee',.93,c,'#f3e6d2');
    for(const [radius,thick] of [[.454,.018],[.414,.006],[.329,.009]]){
      for(let j=0;j<144;j++){
        const theta=j*Math.PI/72, r=w*(radius+.002*rand());
        line(c+r*Math.cos(theta),c+r*Math.sin(theta),c+r*Math.cos(theta+.046),c+r*Math.sin(theta+.046),ink,w*thick,.44+.51*rand());
      }
    }
    for(let i=0;i<48;i++){
      const a=i*Math.PI/24,dx=Math.cos(a),dy=Math.sin(a),r=i%6?.39:.402;
      line(c+dx*w*.355,c+dy*w*.355,c+dx*w*r,c+dy*w*r,ink,w*(i%6?.005:.012),.73);
    }
    for(const y of [.397,.595])line(.233*w,y*w,.767*w,y*w,ink,w*.01,.85);
    type('记　念',c,.315*w,w*.35,w*.083,ink,'serif',.89);
    type(d.label??'拾光',c,c,w*.54,w*.128,ink,'boldMincho',.94);
    type(d.sublabel??'YOHAKU',c,.676*w,w*.42,w*.064,ink,'mono',.92);
    return art;
  }
  if(d.kind==='atlas'){
    const wall=doc.styleId==='photowall';
    return atlasArt(wall?doc.photowall.atlas:doc.gallery.atlas,d.width,d.height,photos,wall);
  }
  if(d.kind==='filmStrip'||d.kind==='contactFrame')return filmArt(d,doc.film);
  if(d.kind==='calendarCell'){
    const {art,box,line,type}=press();
    const cal=doc.calendar, w=d.width, h=d.height;
    const face=faceOf(cal.fontFamily)??'serif';
    const ink='#2B2825', accent=cal.accentColor||'#4A6274';
    const headerH=Math.min(Math.max(46,h*.115),86);
    if(cal.cardBorder==='card'){
      box(0,0,w,h,'#FCFBF7',.96,Math.min(12,Math.min(w,h)*.018));
      line(0,0,w,0,'#E2DCD0',1.4,.9);line(0,h,w,h,'#D7D0C3',1.6,.95);
      line(0,0,0,h,'#E2DCD0',1.4,.9);line(w,0,w,h,'#E2DCD0',1.4,.9);
    }else if(cal.cardBorder==='hairline'){
      line(0,headerH*.94,w,headerH*.94,accent,Math.max(1,headerH*.022),.28);
    }
    const padX=cal.cardBorder==='card'?Math.min(26,w*.04):0;
    const fsNum=Math.min(headerH*.58,w*.12,48);
    const numW=fsNum*1.45;
    type(d.label??'01',padX+numW*.46,headerH*.48,numW,fsNum,ink,face,.95);
    line(padX+numW*.96,headerH*.28,padX+numW*.96,headerH*.68,accent,Math.max(1.2,headerH*.026),.52);
    if(d.sublabel){
      type(d.sublabel,padX+numW*1.12+(w-padX*2-numW*1.5)*.32,headerH*.48,Math.max(30,w-padX*2-numW*1.8),fsNum*.46,ink,face,.82);
    }
    if(cal.showMonthCounts){
      const cnt=String(d.frameCount??0).padStart(2,'0');
      type(cnt,w-padX-fsNum*.46,headerH*.48,fsNum,fsNum*.40,accent,'mono',.82);
    }
    if((d.frameCount??0)===0){
      type('余白 · 留白',w*.5,headerH+(h-headerH)*.5,w*.8,Math.min(28,Math.min(w,h)*.06),ink,face,.22);
    }
    return art;
  }
  const {art,box,type,line}=press(),w=d.width,h=d.height;
  const gallery=doc.styleId==='gallery', z=doc.zine, g=doc.gallery;
  const dark=gallery && g.wallColor==='#353330';
  const ink=dark?'#faf4e9':'#3c3831',accent=gallery?(dark?'#dac6a3':'#806546'):z.accentColor;
  if(d.kind==='spotlight'){
    art.push({kind:'pool',x:0,y:h*.23,w:w*.72,h:h*.82,ink:'#fff1c7',alpha:.78*g.spotlightIntensity});
  }else if(d.kind==='wainscot'){
    box(0,0,w,h,'#c2b9ab',.64,0,'#efeae3');
    box(0,0,w,h*.046,'#f8f3e9',1,0,'#ad9f8e');
    box(0,h*.05,w,h*.12,'#8c7c66',.43,0,'#e6dfd4');
    const panels=Math.max(2,Math.round(w/(h*1.5)));
    for(let i=0;i<panels;i++){
      const l=i*w/panels+h*.072,r=(i+1)*w/panels-h*.072;
      for(const [off,col] of [[0,'#ac9f8c'],[.008,'#f9f6f0']] as const){
        const t=h*(.18+off),b=h*(.86+off);
        line(l,t,r,t,col,h*.009,.65);line(l,b,r,b,col,h*.009,.65);
        for(const x of [l,r])line(x+off*h,t,x+off*h,b,col,h*.009,.65);
      }
    }
    box(0,h*.945,w,h*.055,'#fdfaf4',.78,0,'#b0a38f');
  }else if(d.kind==='masthead'){
    const tw=w*.94,face=faceOf(gallery?g.fontFamily:z.fontFamily);
    if(gallery&&d.besideMap){
      const title=d.label?.trim()||'光と記憶の回廊';
      const [english,subtitle]=title.split(/\s+·\s+(.+)/);
      const lead=subtitle||title;
      const f=Math.min(w,h);
      const mid=w*.5;
      type(g.venue||'YOHAKU    /    GALLERY',mid,h*.135,tw,f*.067,accent);
      line(w*.43,h*.248,w*.57,h*.248,accent,f*.006);
      type(lead,mid,h*.43,tw,f*.17,ink,face??'serif');
      if(subtitle)type(english,mid,h*.62,tw,f*.064,ink,'mono',.82);
      type(d.sublabel??'',mid,h*.836,tw,f*.055,accent,'mono');
      line(w*.14,h*.836,w*.31,h*.836,accent,f*.002,.68);
      line(w*.69,h*.836,w*.86,h*.836,accent,f*.002,.68);
      return art;
    }
    const bold=!gallery&&z.edition==='brutus';
    box(0,h*.086,h*.027,h*.68,accent);
    const left=Math.min(h*.15,w*.04),center=left+tw*.5;
    const isCal=doc.styleId==='calendar';
    type(gallery?(g.venue||'YOHAKU   /   PHOTOGRAPHIC ARCHIVE'):isCal?'YOHAKU     /     ANNUAL CHRONICLE':'YOHAKU     /     '+z.edition.toUpperCase()+'      ·      '+(z.issue||'VOL. 01'),center,h*.14,tw,h*.095,accent);
    type(d.label??'',center,h*.448,tw,h*(bold?.45:.359),ink,face??(bold?'sans':'serif'));
    type(d.sublabel??'',center,h*.757,tw,h*.103,accent,'mono');
    line(0,h*.938,w,h*.938,accent,h*.006,.55);

  }else if(d.kind==='chapter'){
    box(0,.2*h,.055*h,.56*h,accent);
    type(d.label??'',w*.206,h*.48,w*.36,h*.32,ink,'serif');
    line(w*.403,h*.48,w*.68,h*.48,accent,h*.016,.45);
    type(d.sublabel??'',w*.845,h*.48,w*.286,h*.225,accent);
  }else return undefined;
  return art;
}

export function galleryArt(cfg:CollageDocument['gallery'],p:PlacedPhoto){
  const {art,box,line,type}=press(),w=p.width,h=p.height,s=Math.min(w,h);
  const mat=GALLERY_FRAME_MATERIALS[cfg.frameMaterial], rng=mulberry32(p.decorSeed??1);
  const b=Math.min(.06,.042*(cfg.railWidth??1),.055*cfg.matWidth)*s;
  box(0,0,w,h,mat.outer,1,0,mat.inner);
  for(let i=0;i<4;i++){
    const len=i%2?h:w;
    const pt=(u:number,v:number)=>i===0?[u,v]:i===1?[w-v,u]:i===2?[w-u,h-v]:[v,h-u];
    const strip=(t:number,weight:number,ink:string,alpha:number)=>{
      const [x,y]=pt(t*b,t*b),[xx,yy]=pt(len-t*b,t*b);
      line(x,y,xx,yy,ink,b*weight,alpha);
    };
    strip(.5,1,i===0||i===3?mat.outer:mat.inner,.93);
    strip(.17,.25,mat.bevel,.9);
    strip(.075,.05,'#fff9ea',.78);
    strip(.88,.18,mat.inner,.94);
    strip(.942,.065,'#241c12',.56);
    for(let j=0;j<12;j++)strip(.2+rng()*.63,.015+rng()*.035,j%3?'#311c0c':'#fffbea',cfg.frameMaterial==='matteBlack'?.04:.16);
    const [x,y]=pt(0,0),[xx,yy]=pt(b,b);
    line(x,y,xx,yy,'#302216',b*.05,.6);
  }
  box(b,b,w-2*b,h-2*b,cfg.matColor||'#faf7f1');
  box(b,b,w-2*b,b*.56,'#504536',.2,0,cfg.matColor||'#faf7f1');
  box(b,b,b*.15,h-b*2,'#493724',.1);
  if(cfg.showPlacards && p.placardText){
    const ph=Math.min(cfg.gap*.52,s*.103,24),pw=Math.min(w*.87,ph*13);
    const x=(w-pw)/2,y=h+ph*.34;
    box(x+.5,y+ph*.115,pw,ph,'#443424',.19);
    box(x,y,pw,ph,'#fffcf5',1,0,'#ebe6da');
    box(x+ph*.16,y+ph*.18,ph*.06,ph*.64,mat.inner);
    type(p.placardText,w*.5+ph*.1,y+ph*.5,pw-ph*.84,ph*.47,'#50483c',faceOf(cfg.fontFamily)??'sans');
  }
  return art;
}

// Gummed stamp, ink cancellation and date print. Render in the photo's own
// coordinate system so even a rotated card uses the same artwork in a tile.
export function postcardFrame(doc:CollageDocument,p:PlacedPhoto){
  return doc.styleId==='photowall' && (p.frameOverride??doc.photowall.frame)==='postcard';
}
export function imprint(doc:CollageDocument, p:PlacedPhoto, date?:string) {
  const {art,type,box,line}=press(), w=p.width,h=p.height,s=Math.min(w,h);
  if(doc.styleId==='film' && doc.film.showDateImprint && date && date.length>=10){
    const text="'"+date.slice(2,4)+' '+date.slice(5,7)+' '+date.slice(8,10);
    const mount=doc.film.style==='slideMount', x=w*(mount?.89:1)-s*.19, y=h*(mount?.87:1)-s*.058;
    type(text,x+s*.003,y+s*.005,s*.34,s*.055,'#49240b','mono',.55);
    type(text,x,y,s*.34,s*.055,'#ff9745','mono',.96);
  }
  if(doc.styleId!=='postcard'&&!postcardFrame(doc,p))return art;
  const cfg=doc.postcard;
  const u=s*.151,x=w-s*.052-u,y=s*.052;
  if(cfg.showStampCorner){
    const indigo='#637f89',paper='#fbf2da';
    box(x,y,u,1.22*u,paper);
    for(let i=0;i<10;i++){
      for(const dy of [0,1.22])box(x+u*(i*.1+.008),y+u*(dy-.042),u*.084,u*.084,paper,1,u*.042);
    }
    for(let i=0;i<12;i++){
      for(const dx of [0,1])box(x+u*(dx-.042),y+u*(i*.1+.018),u*.084,u*.084,paper,1,u*.042);
    }
    box(x+.07*u,y+.07*u,u*.86,u*.88,'#acc3bd',1,0,'#eadac0');
    box(x+.49*u,y+.22*u,u*.29,u*.29,'#bc5c42',1,.145*u);
    // Woodblock-style skyline, a snow cap and reflected ridges.
    for(let i=0;i<32;i++){
      const t=i/31, left=x+u*(.07+.86*t);
      const top=.42+Math.min(.34,Math.abs(t-.33)*.76);
      line(left,y+u*top,left,y+u*.83,top<.52?paper:indigo,u*.029);
      line(left,y+u*(.78-.18*t+.04*Math.sin(t*9)),left,y+u*.86,'#3d5e60',u*.029,.95);
    }
    type('POST  ·  85',x+.5*u,y+u*1.065,u*.89,u*.13,'#4b5146');
  }
  if(cfg.showPostmark){
    const ink='#46392d',cx=w-.235*s,cy=.157*s,r=.093*s;
    for(const radius of [r,r*.83]){
      // Slightly broken ink at the edge of the rubber die.
      const rng=mulberry32(p.decorSeed??0);
      for(let i=0;i<56;i++){
        const a=i*Math.PI/28,b=a+.118;
        line(cx+radius*Math.cos(a),cy+radius*Math.sin(a),cx+radius*Math.cos(b),cy+radius*Math.sin(b),ink,r*.052,.39+rng()*.33);
      }
    }
    type(cfg.postmarkText,cx,cy,r*1.48,r*.295,ink,'sans',.84);
    for(const k of [-1,1])line(cx-r*.68,cy+k*r*.245,cx+r*.68,cy+k*r*.245,ink,r*.035,.67);
    type('POST',cx,cy-r*.48,r*.86,r*.2,ink,'mono',.78);
    type(date?.slice(0,10).replace(/:/g,'.')??'AIR',cx,cy+r*.46,r*1.07,r*.21,ink,'mono',.78);
    for(let i=-1;i<=1;i++)line(cx-r*1.94,cy+i*r*.21,cx-r,cy+i*r*.21,ink,r*.042,.54);
  }
  return art;
}

// Stock, aperture and embossing for individual slide mounts and travel cards.
// Keep these below the photo, separately from the cancellation ink above it.
export function mountArt(doc:CollageDocument, p:PlacedPhoto, date?:string) {
  const {art,box,line,type}=press();
  const w=p.width,h=p.height,s=Math.min(w,h);
  if(doc.styleId==='film' && doc.film.style==='slideMount'){
    const cfg=doc.film, stock=FILM_STOCKS[cfg.stockColor];
    const light=cfg.stockColor==='ivoryLight';
    const ink=cfg.edgeInk || stock.edgeText;
    const x=w*.11,y=h*.13, bevel=s*.012;
    box(0,0,w,h,light?'#fffef7':stock.base,1,s*.04,light?'#c0b9aa':stock.frameBg);
    box(s*.004,s*.004,w-.008*s,h-.014*s,stock.base,1,s*.037,light?'#eae5d9':stock.frameBg);
    box(x-bevel,y-bevel,w-2*x+2*bevel,h-2*y+2*bevel,'#120d07',.48,bevel,'#fffced');
    box(x-bevel*.4,y-bevel*.4,w-2*x+.8*bevel,h-2*y+.8*bevel,'#271e17',.69);
    for(const side of [x*.5,w-x*.5]){
      for(let j=-4;j<=4;j++){
        const cy=h*.5+j*s*.023;
        line(side-x*.22,cy,side+x*.22,cy,'#23190d',s*.005,.21);
        line(side-x*.22,cy+s*.005,side+x*.22,cy+s*.005,'#fffef4',s*.005,.67);
      }
    }
    if(cfg.showEdgeCodes)type(cfg.filmLabel || 'POSITIVE',w*.5,y*.51,w*.68,s*.046,ink);
    if(cfg.showExifStamp && date)type(date.slice(0,7).replace(/:/g,'.'),w*.5,h-y*.52,w*.48,s*.037,ink);
    if(cfg.showFrameNumbers){
      const serial=(cfg.firstFrame??1)+(p.slotIndex??0);
      type(String(serial).padStart(3,'0'),w*.86,h-y*.52,w*.149,s*.036,ink);
      box(w*.086,h-y*.52-s*.009,s*.018,s*.018,'#ac5939',.88,s*.009);
    }
  }else if(doc.styleId==='postcard'||postcardFrame(doc,p)){
    const cfg=doc.postcard;
    box(0,0,w,h,'#ad9e86');
    box(0,0,w,h-s*.004,cfg.paperTint);
    box(0,0,w,h*.24,'#fff8e7',.23,0,cfg.paperTint);
    if(cfg.borderStyle==='airmail'){
      const pitch=w/Math.max(4,2*Math.round(w/(.143*s)));
      const th=.015*s;
      for(let i=0;i<Math.round(w/pitch);i++){
        for(const y of [s*.006,h-s*.01-th]){
          art.push({kind:'stripe',x:(i+.1)*pitch,y,w:pitch*.61,h:th,ink:i%2?'#455f74':'#b46045',alpha:.78});
        }
      }
    }else if(cfg.borderStyle==='classicDouble'){
      for(const a of [.017*s,.026*s]){
        for(const y of [a,h-a])line(a,y,w-a,y,'#897452',s*.002,.75);
        for(const x of [a,w-a])line(x,a,x,h-a,'#897452',s*.002,.75);
      }
    }else{
      const rng=mulberry32(p.decorSeed??1);
      for(let i=0;i<96;i++){
        const x=rng()*w,y=rng()*s*.05+(i%2?h-s*.055:0);
        line(x,y,Math.min(w,x+rng()*.073*s),y,'#795d3c',s*.0018,.16);
      }
    }
  }else return undefined;
  return art;
}

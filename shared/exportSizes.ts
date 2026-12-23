import type {StaticExportFormat} from './types';

type Rect={width:number;height:number};
export type JpegMeasurement={hdr:number;sdr:number};

// Decimal MB, matching the byte counts reported by the export pipeline.
// JPEG quantization has a pronounced final step at maximum quality.
const curve=[
  // quality, base JPEG, ISO gain map, HEIC (bytes/pixel)
  [.75,.21,.13,.21],[.85,.28,.16,.31],[.92,.36,.20,.48],
  [.95,.44,.24,.60],[.98,.55,.28,.77],[.99,.72,.30,.90],[1,1.03,.31,1.05],
];
export function stillSizes(mp:number,quality:number){
  const q=Math.max(.75,Math.min(1,quality));
  const index=curve.findIndex((v,i)=>i>0&&q<=v[0]);
  const a=curve[index-1],b=curve[index];
  const rate=(k:number)=>a[k]+(b[k]-a[k])*(q-a[0])/(b[0]-a[0]);
  return {sdr:mp*rate(1),hdr:mp*(rate(1)+rate(2)),heic:mp*rate(3)};
}

export function videoDimensions({width,height}:Rect,edge:number){
  const scale=Math.min(1,Math.max(720,Math.min(3840,edge||1920))/Math.max(width,height));
  const even=(n:number)=>Math.max(64,Math.floor(Math.round(n*scale)/2)*2);
  return {vidW:even(width),vidH:even(height)};
}

export function exportSizes(slices:Rect[],settings:{
  quality:number;edge:number;seconds:number;hdr:boolean;motionSDR:boolean;
  formats:StaticExportFormat[];measured?:JpegMeasurement;
  appleCoverFormat?:'heic'|'jpeg';liveCoverMaxEdge?:number|null;
}){
  const {quality,edge,hdr,motionSDR,formats,appleCoverFormat='heic',liveCoverMaxEdge=null}=settings;
  const seconds=Math.max(1.5,Math.min(8,settings.seconds));
  return slices.map(rect=>{
    const {width,height}=rect,mp=width*height/1e6;
    const {vidW,vidH}=videoDimensions(rect,edge);
    const pixels=vidW*vidH;
    // AVAssetWriter rates, in bits/s. Busy H.264 walls often exceed the target.
    const pq=Math.max(12e6,pixels*4.5)*seconds/8e6;
    const sdrVideo=Math.max(8e6,pixels*3)*seconds/8e6*1.42;
    const motionVideo=hdr&&!motionSDR?pq:sdrVideo;
    const measured=slices.length===1?settings.measured:undefined;
    const full={...stillSizes(mp,quality),...measured};
    const cap=liveCoverMaxEdge&&liveCoverMaxEdge>0?liveCoverMaxEdge:Math.max(width,height);
    const scale=Math.min(1,cap/Math.max(width,height));
    const coverSizes=scale===1?full:stillSizes(mp*scale*scale,quality);
    const reuse=scale===1&&hdr&&formats.includes('uhdr-jpeg');
    const cover=hdr?(reuse?full.hdr:coverSizes.hdr):coverSizes.sdr;
    const appleCover=appleCoverFormat==='jpeg'
      ?(hdr?(scale===1&&formats.includes('uhdr-jpeg')?full.hdr:coverSizes.hdr):coverSizes.sdr)
      :(scale===1&&formats.includes('hdr-heic')?full.heic:coverSizes.heic);
    return {...full,pq,sdrVideo,cover,motionVideo,motion:cover+motionVideo,
      apple:appleCover+(hdr?pq:sdrVideo),measuredCover:!!measured&&(reuse||scale===1)};
  });
}

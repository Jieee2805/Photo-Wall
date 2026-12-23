import {atlasArt} from '@shared/atlas';
import {imprint,postcardFrame} from '@shared/printArt';
import {drawPrint,posterPath} from './drawPrint';
import {posterMark} from '@shared/poster';
import { GradeFilter } from './GradeFilter';
import React, { useCallback, useEffect, useLayoutEffect, useMemo, useRef, useState } from 'react';
import { Maximize2, Minus, Plus, ScanEye, Sparkles, Play, Eye } from 'lucide-react';
import { isFreeformStyle, type PlacedPhoto, type PreviewQuality } from '@shared/types';
import { gradeFilters,proofSettings } from '@shared/colorGrading';
import { PhotoFinish } from './PhotoFinish';
import { normalizeCuts } from '@shared/slicing';
import { useStudioStore } from '../store/useStudioStore';
import { imagePyramid } from './imagePyramid';
import { subscribePbrReady } from './pbrProps';
import {
  getPhotoInnerRect,
  drawWallFastener, drawMount,
  renderForegroundChromeCanvas,
  renderInteractiveOverlay,
  renderUnderlayCanvas,
} from './renderCollage';
import { drawWallFrame } from './wallMaterials';
import { hitTestPhoto } from './spatialIndex';

const noFilter = () => 'none';
const MAX_DOM_HDR_CARDS = 420;
const HI_RES_ZOOM_THRESHOLD = 0.45;
const CACHE_MAX_EDGE = 3000;

interface LiveOverlayItem {
  item: PlacedPhoto;
  x: number;
  y: number;
  w: number;
  h: number;
  rotation: number;
}

// Match Swift fitCover. Scaling about the crop anchor also accounts for the
// extra overflow introduced by zoom on the previously fitted axis.
function coverStyle(item: PlacedPhoto): React.CSSProperties {
  const percent = (v: number) => 100 * (0.5 + Math.min(0.5, Math.max(-0.5, v || 0)));
  const anchor = `${percent(item.cropX)}% ${percent(item.cropY)}%`;
  return {
    width: '100%', height: '100%', display: 'block', objectFit: 'cover',
    objectPosition: anchor, transformOrigin: anchor,
    transform: item.cropZoom > 1 ? `scale(${item.cropZoom})` : undefined,
  };
}

const LiveVideoPlayer: React.FC<{
  item: PlacedPhoto;
  left: number;
  top: number;
  width: number;
  height: number;
  rotation: number;
  filter: string;
  sdrFinish?: {radius:number;paper:string;feather:number;grain:number;blur:number};
  onPlayback?: (id:string,active:boolean)=>void;
}> = ({ item, left, top, width, height, rotation, filter, onPlayback, sdrFinish }) => {
  const [ready, setReady] = useState(false);
  const src = `/api/photos/${encodeURIComponent(item.photoId)}/video`;

  useLayoutEffect(()=>{
    if(!ready || !onPlayback)return;
    onPlayback(item.photoId,true);
    return ()=>onPlayback(item.photoId,false);
  },[ready,onPlayback,item.photoId]);

  return (
    <div style={{
      position: 'absolute', left, top, width, height, overflow: 'hidden', borderRadius:sdrFinish?.radius,
      transform: rotation ? `rotate(${rotation}deg)` : undefined,
      pointerEvents: 'none', visibility: ready ? 'visible' : 'hidden',
    }}>
      <video key={src} src={src} autoPlay loop muted playsInline
        onCanPlay={() => setReady(true)} onError={()=>setReady(false)} style={{...coverStyle(item), filter}} />
      {sdrFinish && <PhotoFinish {...sdrFinish} item={item} live filter={filter} w={width} h={height}/>}
    </div>
  );
};

interface HdrPhotoCardProps {
  item: PlacedPhoto;
  doc: ReturnType<typeof useStudioStore.getState>['doc'];
  asset: ReturnType<typeof useStudioStore.getState>['photoById'][string];
  zoom: number;
  panX: number;
  panY: number;
  dpr: number;
  pbrVersion: number;
  previewQuality: PreviewQuality;
  hdrImgFilter: string;
  gain?:number;
  proof?:string;
  grain: number;
  isHiddenByLive: boolean;
}

// Only the paper and hardware are rasterized. A clear aperture keeps the original
// HDR <img> in the compositor and preserves stacking when cards overlap.
const WallTrim: React.FC<Pick<HdrPhotoCardProps, 'item' | 'doc' | 'asset' | 'zoom' | 'dpr' | 'pbrVersion'>> =
  ({ item, doc, asset, zoom, dpr, pbrVersion }) => {
    const ref = useRef<HTMLCanvasElement>(null);
    const wall = doc.photowall;
    const { width: w, height: h } = item;
    const pad = Math.ceil(Math.max(12, Math.min(w, h) * 0.16, wall.shadowElevation * (11 + wall.shadowSoftness * 25)));
    const width = w + 2 * pad, height = h + 2 * pad;
    // Quantize during continuous zoom and bound memory on a one-photo wall.
    const scale = Math.min(3072 / Math.max(width, height), 2 ** Math.ceil(Math.log2(dpr * zoom * 1.12)));
    // Layout regenerates item objects even for selection, tone and light-mask
    // edits. Do not reallocate hundreds of bitmaps unless the trim changed.
    const lastPaint = useRef('');
    const paintKey = [
      pbrVersion, doc.styleId,item.slotIndex,doc.styleId==='film'?JSON.stringify(doc.film):doc.styleId==='postcard'||postcardFrame(doc,item)?JSON.stringify(doc.postcard):'',
      w, h, scale, pad, item.decorSeed, item.tapeVariant, item.captionOverride,
      item.frameOverride ?? wall.frame, item.fastenerOverride ?? wall.fastener,
      item.fastenerColorOverride ?? wall.fastenerColor, wall.frameBorderWidth, wall.frameColor,
      wall.lift,wall.fixing,wall.mountMode,wall.shadowElevation, wall.shadowStrength, wall.lightAngle, wall.shadowSoftness, wall.shadowWarmth,
      wall.polaroidCaption, wall.showDateStamp, wall.showCameraStamp, asset.dateTaken, asset.cameraModel,
    ].join('|');
    useLayoutEffect(() => {
      const canvas = ref.current;
      if (!canvas || lastPaint.current === paintKey) return;
      canvas.width = Math.ceil(width * scale);
      canvas.height = Math.ceil(height * scale);
      const ctx = canvas.getContext('2d');
      if (!ctx) return;
      ctx.scale(canvas.width / width, canvas.height / height);
      ctx.translate(pad, pad);
      const inner = getPhotoInnerRect(doc, item);
      if(doc.styleId!=='photowall'||postcardFrame(doc,item))drawMount(ctx,doc,item,asset);
      else drawWallFrame(ctx, wall, w, h, inner, item.decorSeed ?? 12345, asset, item.captionOverride);
      ctx.clearRect(inner.x, inner.y, inner.w, inner.h);
      if(postcardFrame(doc,item))drawPrint(ctx,imprint(doc,item,asset.dateTaken));
      if(doc.styleId==='photowall')drawWallFastener(ctx, doc, item, 0, 0);
      lastPaint.current = paintKey;
    }, [doc, item, asset, wall, w, h, pad, width, height, scale, paintKey]);
    return <canvas ref={ref} aria-hidden="true" style={{ position: 'absolute', left: -pad * zoom,
      top: -pad * zoom, width: width * zoom, height: height * zoom, pointerEvents: 'none' }} />;
  };

let lastFailure=0;
const HdrPhotoCard: React.FC<HdrPhotoCardProps> = React.memo(({
  item,
  doc,
  asset,
  zoom,
  panX,
  panY,
  dpr,
  pbrVersion,
  previewQuality,
  hdrImgFilter, grain,gain,proof,
  isHiddenByLive,
}) => {
  const inner = getPhotoInnerRect(doc, item);
  const outerW = item.width * zoom;
  const outerH = item.height * zoom;
  const left = (item.x - item.width * 0.5) * zoom + panX;
  const top = (item.y - item.height * 0.5) * zoom + panY;

  const isFreeform = doc.styleId === 'photowall';
  const isPostcard = doc.styleId === 'postcard';
  const isGallery = doc.styleId === 'gallery';
  const isStandard = doc.styleId === 'standard';
  const isSlideMount = doc.styleId === 'film' && doc.film.style === 'slideMount';

  const bw = isStandard ? doc.standard.borderWidth * zoom : 0;
  const innerLeft = inner.x * zoom + bw;
  const innerTop = inner.y * zoom + bw;
  const innerW = Math.max(1, inner.w * zoom - bw * 2);
  const innerH = Math.max(1, inner.h * zoom - bw * 2);

  const screenLongPx = Math.max(innerW, innerH) * dpr;
  let imgSrc: string;
  if (previewQuality === 'original' || (previewQuality === 'hd' && screenLongPx > 920)) {
    imgSrc = `/api/photos/${encodeURIComponent(asset.id)}/original`;
  } else if (previewQuality === 'hd' && (screenLongPx > 260 || zoom >= 1)) {
    imgSrc = asset.isHDR
      ? `/api/photos/${encodeURIComponent(asset.id)}/thumb?size=1280&hdr=1`
      : `/api/photos/${encodeURIComponent(asset.id)}/thumb?size=1280`;
  } else {
    imgSrc = asset.isHDR
      ? `/api/photos/${encodeURIComponent(asset.id)}/thumb?size=480&hdr=1`
      : `/api/photos/${encodeURIComponent(asset.id)}/thumb?size=320`;
  }
  const unbalanced=imgSrc;
  if(proof){
    if(!asset.isHDR&&!imgSrc.endsWith('/original'))imgSrc='/api/photos/'+encodeURIComponent(asset.id)+'/thumb?size='+(imgSrc.includes('1280')?1280:480)+'&hdr=1';
    if(imgSrc.endsWith('/original'))imgSrc='/api/photos/'+encodeURIComponent(asset.id)+'/thumb?size=1280&hdr=1&full=1';
    imgSrc+='&gain='+(gain??1)+'&proof='+encodeURIComponent(proof);
  }


  // Keep the last decoded image visible while Core Image prepares its successor.
  const [ready,setReady]=useState<{id:string;url:string}>();
  useEffect(()=>{
    if(!proof){setReady(undefined);return}
    let active=true;
    const next=new Image();
    next.onload=()=>{if(active)setReady({id:asset.id,url:imgSrc})};
    next.onerror=()=>{if(active){
      if(Date.now()-lastFailure>30000){
        lastFailure=Date.now();
        useStudioStore.getState().showToast('校样重试失败，已保留上一画面。请检查原片与本机图像服务。');
      }
    }};
    next.src=imgSrc;
    return ()=>{active=false;next.onload=null;next.onerror=null;next.removeAttribute('src')};
  },[imgSrc,proof,asset.id]);
  let cardBg = 'transparent';
  let cardRadius = 0;
  let innerRadius = 0;
  if(isStandard){
    const outerR = doc.standard.tileShape === 'circle'
      ? Math.min(outerW, outerH) * 0.5
      : doc.standard.tileShape === 'rounded'
      ? Math.min(outerW, outerH) * 0.14
      : doc.standard.cornerRadius * zoom;
    innerRadius = doc.standard.tileShape === 'circle'
      ? Math.min(innerW, innerH) * 0.5
      : doc.standard.tileShape === 'rounded'
      ? Math.min(innerW, innerH) * 0.14
      : Math.max(0, doc.standard.cornerRadius * zoom - bw);
    if (bw > 0.2) {
      cardBg = doc.standard.borderColor;
      cardRadius = outerR;
    }
  }

  return (
    <div
      style={{
        position: 'absolute',
        left,
        top,
        width: Math.max(1, outerW),
        height: Math.max(1, outerH),
        transform: item.rotation ? `rotate(${item.rotation}deg)` : undefined,
        transformOrigin: 'center center',
        // Keep the video, trim and image in one stacking context even at zero rotation.
        isolation: 'isolate',
        background: cardBg,
        borderRadius: cardRadius,
        pointerEvents: 'none',
        overflow: 'visible',
      }}
    >
      <div
        style={{
          position: 'absolute',
          left: innerLeft,
          top: innerTop,
          width: innerW,
          height: innerH,
          borderRadius: isStandard && doc.standard.feather && !bw ? 0 : innerRadius,
          overflow: 'hidden',
          background: isStandard && doc.standard.feather ? doc.standard.bgColor : asset.dominantHex || '#DDD7CE',
          pointerEvents: 'none',
        }}
      >
        <img
            src={proof?(ready?.id===asset.id?ready.url:unbalanced):imgSrc}
            onError={e=>{if(proof&&e.currentTarget.src.includes('&gain='))e.currentTarget.src=unbalanced}}
            alt=""
            draggable={false}
            decoding="async"
            loading="eager"
            style={{
              ...coverStyle(item),
              // Hardware native XDR HDR glow on Apple Silicon / XDR displays!
              ['dynamicRangeLimit' as any]: 'no-limit',
              filter: proof?'none':hdrImgFilter,
              pointerEvents: 'none',
            }}
        />
        {isHiddenByLive && (
          <LiveVideoPlayer filter={hdrImgFilter} item={item} left={0} top={0} width={innerW} height={innerH} rotation={0} />
        )}
        {(grain > .015 || (isStandard && (!!doc.standard.feather || !!doc.standard.edgeBlur))) &&
          <PhotoFinish item={item} filter={hdrImgFilter} live={isHiddenByLive} blur={isStandard ? doc.standard.edgeBlur??0 : 0} w={innerW} h={innerH} radius={innerRadius} grain={grain}
            feather={isStandard ? doc.standard.feather ?? 0 : 0}
            paper={bw > 0 ? doc.standard.borderColor : doc.standard.bgColor}/>}
      </div>
      {(isFreeform||isSlideMount||isPostcard) && <WallTrim item={item} asset={asset} doc={doc} zoom={zoom} dpr={dpr} pbrVersion={pbrVersion} />}
    </div>
  );
});
HdrPhotoCard.displayName = 'HdrPhotoCard';

export const CanvasViewport: React.FC = () => {
  const containerRef = useRef<HTMLDivElement>(null);
  const displayCanvasRef = useRef<HTMLCanvasElement>(null);
  const underlayCacheCanvasRef = useRef<HTMLCanvasElement | null>(null);
  const chromeCacheCanvasRef = useRef<HTMLCanvasElement | null>(null);
  const underlayHiCanvasRef = useRef<HTMLCanvasElement>(null);
  const chromeHiCanvasRef = useRef<HTMLCanvasElement>(null);
  const cacheScaleRef = useRef<number>(0.6);

  const doc = useStudioStore((s) => s.doc);
  const placed = useStudioStore((s) => s.placed);
  const decorations = useStudioStore((s) => s.decorations);
  const allowTransform=isFreeformStyle(doc.styleId);
  const photoById = useStudioStore((s) => s.photoById);
  const selectedPhotoId = useStudioStore((s) => s.selectedPhotoId);
  const selectedStickerId = useStudioStore((s) => s.selectedStickerId);
  const interactionMode = useStudioStore((s) => s.interactionMode);
  const leftOpen = useStudioStore((s) => s.leftOpen);
  const livePreviewAll = useStudioStore((s) => s.livePreviewAll);
  const playingLiveIds = useStudioStore((s) => s.playingLiveIds);
  const focusTargetPhotoId = useStudioStore((s) => s.focusTargetPhotoId);
  const previewQuality = useStudioStore((s) => s.previewQuality);
  const trueHdrPreview = useStudioStore((s) => s.trueHdrPreview);
  const hdrPassthrough = useStudioStore((s) => s.hdrPassthrough);

  const selectPhoto = useStudioStore((s) => s.selectPhoto);
  const selectSticker = useStudioStore((s) => s.selectSticker);
  const updateSticker = useStudioStore((s) => s.updateSticker);
  const deleteSticker = useStudioStore((s) => s.deleteSticker);
  const openLightbox = useStudioStore((s) => s.openLightbox);
  const setInteractionMode = useStudioStore((s) => s.setInteractionMode);
  const requestFocusPhoto = useStudioStore((s) => s.requestFocusPhoto);
  const updatePhotoOverride = useStudioStore((s) => s.updatePhotoOverride);
  const swapSlots = useStudioStore((s) => s.swapSlots);
  const setDoc = useStudioStore((s) => s.setDoc);
  const togglePlayLivePhoto = useStudioStore((s) => s.togglePlayLivePhoto);
  const setPreviewQuality = useStudioStore((s) => s.setPreviewQuality);
  const toggleHdrPassthrough = useStudioStore((s) => s.toggleHdrPassthrough);

  const [size, setSize] = useState({ w: 960, h: 720 });
  const [view, setView] = useState({ zoom: 0.2, panX: 40, panY: 40 });
  const viewRef = useRef(view);
  viewRef.current = view;

  const [cleanView, setCleanView] = useState(false);
  const [spaceDown, setSpaceDown] = useState(false);
  const [cacheVersion, setCacheVersion] = useState(0);
  const [pbrVersion, setPbrVersion] = useState(0);
  const [isSettled, setIsSettled] = useState(true);
  const settleTimerRef = useRef<number | null>(null);

  const dpr = Math.min(2, typeof window !== 'undefined' ? window.devicePixelRatio || 1 : 1);

  const [mapSelected,setMapSelected]=useState(false);
  useEffect(()=>{setMapSelected(false)},[doc.styleId,interactionMode]);
  const dragState = useRef<{
    action?:'rotate'|'size'|'panInside'|'move';
    factor?:number;
    angle?:number;
    pan?:{panX:number;panY:number};
    map?:HTMLCanvasElement;
    mode: 'none' | 'pan' | 'moveMap' | 'moveSticker' | 'scaleSticker' | 'rotateSticker' | 'movePhoto' | 'cropPhoto' | 'rotatePhoto' | 'scalePhoto' | 'dragRowCut' | 'dragColCut';
    photoId?: string;
    stickerId?: string;
    cutIndex?: number;
    snapshotDoc?: ReturnType<typeof useStudioStore.getState>['doc'];
    startClientX: number;
    startClientY: number;
    startPanX: number;
    startPanY: number;
    startWorldX: number;
    startWorldY: number;
    origX: number;
    origY: number;
    origW: number;
    origH: number;
    origRot: number;
    origCropX?: number;
    origCropY?: number;
    dragOffsetX: number;
    dragOffsetY: number;
    swapTargetId: string | null;
    moved: boolean;
  }>({
    mode: 'none', startClientX: 0, startClientY: 0, startPanX: 0, startPanY: 0,
    startWorldX: 0, startWorldY: 0, origX: 0, origY: 0, origW: 0, origH: 0, origRot: 0,
    dragOffsetX: 0, dragOffsetY: 0, swapTargetId: null, moved: false,
  });

  // Keep the luminance plan stable while a photo is cropped or dragged.
  const gradeIds=useMemo(()=>placed.filter(p=>!p.hidden).map(p=>p.photoId).sort().join('\0'),[placed]);
  const grades = useMemo(() => gradeFilters(doc.tone,
    gradeIds.split('\0').map(id=>photoById[id]).filter(Boolean)),
    [doc.tone,gradeIds,photoById]);
  const filterFor = hdrPassthrough ? noFilter : grades.filter;
  // Hold the last native proof while scrubbing. A slider drag must not enqueue
  // hundreds of renders for every intermediate value.
  const [proof,setProof]=useState<{grades:typeof grades;tone:typeof doc.tone}>();
  const balance=(!!doc.tone.expandSDR||!!doc.tone.hdrBalance||grades.defs.size>0)&&trueHdrPreview&&doc.tone.hdrEnabled&&!hdrPassthrough;
  useEffect(()=>{
    if(!balance){setProof(undefined);return}
    const timer=window.setTimeout(()=>setProof({grades,tone:doc.tone}),360);
    return ()=>window.clearTimeout(timer);
  },[grades,doc.tone,balance]);
  const nativeProof=balance?proof:undefined;
  const graded = !nativeProof && !hdrPassthrough && grades.defs.size > 0;
  const grain = hdrPassthrough ? 0 : doc.tone.grain;

  const markInteracting = useCallback(() => {
    setIsSettled(false);
    if (settleTimerRef.current) window.clearTimeout(settleTimerRef.current);
    settleTimerRef.current = window.setTimeout(() => {
      settleTimerRef.current = null;
      setIsSettled(true);
    }, 60);
  }, []);

  const fitted = useRef(true);
  const setViewAtomic = useCallback((next: { zoom: number; panX: number; panY: number }, deferHiRes = false) => {
    fitted.current = false;
    viewRef.current = next;
    setView(next);
    if (deferHiRes) markInteracting();
  }, [markInteracting]);

  useEffect(() => {
    return () => {
      if (settleTimerRef.current) window.clearTimeout(settleTimerRef.current);
    };
  }, []);

  // Resize observer
  useEffect(() => {
    const el = containerRef.current;
    if (!el) return;
    const ro = new ResizeObserver((entries) => {
      const r = entries[0].contentRect;
      if (r.width > 0 && r.height > 0) setSize({ w: r.width, h: r.height });
    });
    ro.observe(el);
    return () => ro.disconnect();
  }, []);

  const fitToViewport = useCallback(
    (vw = size.w, vh = size.h) => {
      const W = doc.canvas.logicalWidth;
      const H = doc.canvas.logicalHeight;
      const pad = 30;
      const z = Math.max(0.03, Math.min((vw - pad * 2) / W, (vh - 120) / H));
      setViewAtomic({ zoom: z, panX: (vw - W * z) * 0.5, panY: (vh - H * z) * 0.5 - 6 });
      fitted.current = true;
      setIsSettled(true);
    },
    [doc.canvas.logicalWidth, doc.canvas.logicalHeight, size.w, size.h, setViewAtomic]
  );

  const zoomTo100 = useCallback(() => {
    const cur = viewRef.current;
    const sx = size.w * 0.5;
    const sy = size.h * 0.5;
    const wx = (sx - cur.panX) / cur.zoom;
    const wy = (sy - cur.panY) / cur.zoom;
    setViewAtomic({ zoom: 1.0, panX: sx - wx, panY: sy - wy });
    setIsSettled(true);
  }, [size.w, size.h, setViewAtomic]);

  // The first ResizeObserver measurement may differ from the initial placeholder.
  // Keep a fitted board fitted. Preserve the world centre after a manual pan or zoom.
  const previous = useRef({ key: '', ...size });
  useLayoutEffect(() => {
    if (size.w < 100 || size.h < 100) return;
    const key = `${doc.canvas.logicalWidth}x${doc.canvas.logicalHeight}`;
    const prev = previous.current;
    previous.current = { key, ...size };
    if (key === prev.key && prev.w === size.w && prev.h === size.h) return;
    const cur = viewRef.current;
    if (key !== prev.key || fitted.current) {
      fitToViewport(size.w, size.h);
    } else {
      setViewAtomic({ ...cur, panX: cur.panX + (size.w - prev.w) / 2, panY: cur.panY + (size.h - prev.h) / 2 });
    }
  }, [doc.canvas.logicalWidth, doc.canvas.logicalHeight, size, fitToViewport, setViewAtomic]);

  // Focus photo requested from sidebar library
  useEffect(() => {
    if (!focusTargetPhotoId) return;
    setCleanView(false);
    const target = placed.find((p) => p.photoId === focusTargetPhotoId);
    if (target) {
      const nz = Math.max(0.28, Math.min(2.2, Math.min(size.w / (target.width * 2.4), size.h / (target.height * 2.4))));
      setViewAtomic({ zoom: nz, panX: size.w * 0.5 - target.x * nz, panY: size.h * 0.5 - target.y * nz });
      setIsSettled(true);
      selectPhoto(target.photoId);
    }
    requestFocusPhoto(null);
  }, [focusTargetPhotoId, placed, size.w, size.h, selectPhoto, requestFocusPhoto, setViewAtomic]);

  // Compute visible viewport photos sorted by zIndex for DOM True XDR HDR layer
  const visibleHdrCards = useMemo(() => {
    if (!doc.tone.hdrEnabled || !trueHdrPreview) return [] as PlacedPhoto[];
    const vpX = -view.panX / view.zoom;
    const vpY = -view.panY / view.zoom;
    const vpW = size.w / view.zoom;
    const vpH = size.h / view.zoom;
    const vis: PlacedPhoto[] = [];
    for (let i = 0; i < placed.length; i++) {
      const p = placed[i];
      if (p.hidden || !photoById[p.photoId]) continue;
      const diag = Math.hypot(p.width, p.height) * 0.65;
      if (p.x + diag < vpX || p.x - diag > vpX + vpW || p.y + diag < vpY || p.y - diag > vpY + vpH) continue;
      vis.push(p);
    }
    vis.sort((a, b) => a.zIndex - b.zIndex);
    return vis;
  }, [doc.tone.hdrEnabled, trueHdrPreview, placed, photoById, view, size]);

  const poster = useMemo(()=>{
    const d=decorations.find(item=>item.kind==='poster');
    if(!d)return;
    const m=posterMark(doc,d);
    const photo=m.photoId&&photoById[m.photoId];
    if(!photo||!placed.some(p=>p.photoId===photo.id&&!p.hidden))return;
    const position=((m.cropX+.5)*100)+'% '+((m.cropY+.5)*100)+'%';
    const src = previewQuality === 'original'
      ? '/api/photos/'+encodeURIComponent(photo.id)+'/original'
      : '/api/photos/'+encodeURIComponent(photo.id)+'/thumb?size=1280'+(photo.isHDR?'&hdr=1':'');
    return <div style={{position:'absolute',left:d.x*view.zoom,top:d.y*view.zoom,
      width:d.width*view.zoom,height:d.height*view.zoom,overflow:'hidden',
      pointerEvents:'none',
      clipPath:'path(evenodd, "'+posterPath(m.contours,view.zoom)+'")'}}>
      <img src={src} alt="" draggable={false} style={{width:'100%',height:'100%',objectFit:'cover',
        objectPosition:position,transformOrigin:position,transform:'scale('+m.zoom+')',
        ['dynamicRangeLimit' as any]: 'no-limit',
        filter: nativeProof ? 'none' : filterFor(photo.id)}}/>
    </div>;
  },[doc,decorations,photoById,placed,view.zoom,previewQuality,nativeProof,filterFor]);

  const useDomHdrLayer = doc.tone.hdrEnabled && trueHdrPreview && visibleHdrCards.length <= MAX_DOM_HDR_CARDS;
  const [openWindows,setOpenWindows] = useState<ReadonlySet<string>>(()=>new Set());
  const onPlayback = useCallback((id:string,active:boolean)=>{
    setOpenWindows(prev=>{
      if(prev.has(id)===active)return prev;
      const next=new Set(prev);
      if(active)next.add(id);else next.delete(id);
      return next;
    });
  },[]);
  const liveWindows=useDomHdrLayer?undefined:openWindows;
  const crisp=useStudioStore(s=>s.crispMotion);
  const useHiResViewport = view.zoom >= HI_RES_ZOOM_THRESHOLD && (isSettled||crisp);

  // Rebuild cached offscreen Layer 1 & Layer 3 canvases (used for zoomed-out / moving GPU pans)
  // Tone changes are confined to DOM cards in the HDR path.
  const backingDoc=useRef(doc);
  if(!useDomHdrLayer||Object.keys(doc).some(k=>k!=='tone'&&doc[k as keyof typeof doc]!==backingDoc.current[k as keyof typeof doc]))backingDoc.current=doc;
  const backing=useDomHdrLayer?backingDoc.current:doc;
  const backingFilter=useDomHdrLayer?noFilter:filterFor;
  const backingGrain=useDomHdrLayer?0:grain;
  const rebuildCaches = useCallback(() => {
    const W = backing.canvas.logicalWidth;
    const H = backing.canvas.logicalHeight;
    const cScale = Math.min(1.0, CACHE_MAX_EDGE / Math.max(W, H));
    cacheScaleRef.current = cScale;
    const bw = Math.max(1, Math.round(W * cScale));
    const bh = Math.max(1, Math.round(H * cScale));

    if (!underlayCacheCanvasRef.current) underlayCacheCanvasRef.current = document.createElement('canvas');
    if (!chromeCacheCanvasRef.current) chromeCacheCanvasRef.current = document.createElement('canvas');
    const uc = underlayCacheCanvasRef.current;
    const cc = chromeCacheCanvasRef.current;
    if (uc.width !== bw || uc.height !== bh) { uc.width = bw; uc.height = bh; }
    if (cc.width !== bw || cc.height !== bh) { cc.width = bw; cc.height = bh; }

    const uctx = uc.getContext('2d', { alpha: true });
    const cctx = cc.getContext('2d', { alpha: true });
    if (uctx) {
      renderUnderlayCanvas(uctx, backing, placed, decorations, photoById, cScale, {
        drawPhotos: !useDomHdrLayer, liveWindows, filterFor:backingFilter, grain:backingGrain,
        wantHiRes: previewQuality !== 'fast',
        forceOriginal: previewQuality === 'original',
      });
    }
    if (cctx) {
      renderForegroundChromeCanvas(cctx, backing, placed, decorations, photoById, cScale);
    }
    setCacheVersion((v) => v + 1);
  }, [
    backing,
    placed,
    decorations,
    photoById,
    useDomHdrLayer, liveWindows,
    previewQuality, backingFilter, backingGrain,
  ]);

  const rebuildRafRef = useRef<number | null>(null);
  const scheduleCacheRebuild = useCallback(() => {
    if (rebuildRafRef.current != null) cancelAnimationFrame(rebuildRafRef.current);
    rebuildRafRef.current = requestAnimationFrame(() => {
      rebuildRafRef.current = null;
      rebuildCaches();
    });
  }, [rebuildCaches]);

  useEffect(() => {
    scheduleCacheRebuild();
    return () => {
      if (rebuildRafRef.current !== null) cancelAnimationFrame(rebuildRafRef.current);
      rebuildRafRef.current = null;
    };
  }, [scheduleCacheRebuild]);

  // Render crisp full-DPR Retina viewport-culled Layer 1 & Layer 3 when zoomed in (`>= 0.45`, including `100%`!)
  const renderHiResViewport = useCallback(() => {
    if (!useHiResViewport) return;
    const uCanvas = underlayHiCanvasRef.current;
    const cCanvas = chromeHiCanvasRef.current;
    if (!uCanvas || !cCanvas) return;
    const pw = Math.max(1, Math.round(size.w * dpr));
    const ph = Math.max(1, Math.round(size.h * dpr));
    if (uCanvas.width !== pw || uCanvas.height !== ph) { uCanvas.width = pw; uCanvas.height = ph; }
    if (cCanvas.width !== pw || cCanvas.height !== ph) { cCanvas.width = pw; cCanvas.height = ph; }

    const uctx = uCanvas.getContext('2d', { alpha: true });
    const cctx = cCanvas.getContext('2d', { alpha: true });
    const vp = {
      x: -viewRef.current.panX / viewRef.current.zoom,
      y: -viewRef.current.panY / viewRef.current.zoom,
      w: size.w / viewRef.current.zoom,
      h: size.h / viewRef.current.zoom,
    };
    const hiScale = viewRef.current.zoom * dpr;

    if (uctx) {
      uctx.setTransform(1, 0, 0, 1, 0, 0);
      uctx.clearRect(0, 0, pw, ph);
      renderUnderlayCanvas(uctx, backing, placed, decorations, photoById, hiScale, {
        drawPhotos: !useDomHdrLayer, liveWindows, filterFor:backingFilter, grain:backingGrain,
        wantHiRes: previewQuality !== 'fast',
        forceOriginal: previewQuality === 'original',
        viewportRect: vp,
      });
    }
    if (cctx) {
      cctx.setTransform(1, 0, 0, 1, 0, 0);
      cctx.clearRect(0, 0, pw, ph);
      renderForegroundChromeCanvas(cctx, backing, placed, decorations, photoById, hiScale, {
        viewportRect: vp,
      });
    }
  }, [useHiResViewport, size.w, size.h, dpr, backing, placed, decorations, photoById, useDomHdrLayer, liveWindows, previewQuality, backingFilter, backingGrain]);

  useLayoutEffect(() => {
    renderHiResViewport();
  }, [renderHiResViewport, view, cacheVersion]);

  useEffect(() => {
    imagePyramid.setOnReady(() => {
      if (!useDomHdrLayer||doc.photowall.backgroundId||doc.gallery.backgroundId) scheduleCacheRebuild();
    });
    return () => imagePyramid.setOnReady(null);
  }, [scheduleCacheRebuild, useDomHdrLayer]);

  useEffect(() => {
    return subscribePbrReady(() => {
      setPbrVersion((v) => v + 1);
      scheduleCacheRebuild();
    });
  }, [scheduleCacheRebuild]);

  // Keyboard shortcuts
  const prevPassthroughRef = useRef<boolean | null>(null);
  useEffect(() => {
    const onKeyDown = (e: KeyboardEvent) => {
      const isTextField =
        (e.target instanceof HTMLInputElement && e.target.type !== 'range' && e.target.type !== 'checkbox') ||
        e.target instanceof HTMLTextAreaElement ||
        e.target instanceof HTMLSelectElement;
      if (isTextField) return;
      if ((e.metaKey || e.ctrlKey) && e.key.toLowerCase() === 'z') {
        e.preventDefault();
        if (e.shiftKey) useStudioStore.getState().redo();
        else useStudioStore.getState().undo();
        return;
      }
      if (e.target instanceof HTMLInputElement) return;
      if (e.key === '\\' && !e.metaKey && !e.ctrlKey && !e.repeat) {
        prevPassthroughRef.current = useStudioStore.getState().hdrPassthrough;
        useStudioStore.setState({ hdrPassthrough: true });
        return;
      }
      if (e.key.toLowerCase() === 'p' && (useStudioStore.getState().lightboxPhotoId || useStudioStore.getState().exportModalOpen)) return;
      if (e.key.toLowerCase() === 'p' && !e.metaKey && !e.ctrlKey && !e.repeat) {
        selectPhoto(null);
        setCleanView(v => !v);
      } else if (e.code === 'Space') { e.preventDefault(); setSpaceDown(true); }
      else if (e.key.toLowerCase() === 'h' && !e.metaKey && !e.ctrlKey) setInteractionMode('pan');
      else if (e.key.toLowerCase() === 'v' && !e.metaKey && !e.ctrlKey) setInteractionMode('edit');
      else if (e.key === 'Escape') {
        setCleanView(false);
        selectPhoto(null);
        selectSticker(null);
      } else if ((e.key === 'Delete' || e.key === 'Backspace') && useStudioStore.getState().selectedStickerId) {
        e.preventDefault();
        deleteSticker(useStudioStore.getState().selectedStickerId!);
      }
    };
    const onKeyUp = (e: KeyboardEvent) => {
      if (e.code === 'Space') setSpaceDown(false);
      if (e.key === '\\' && prevPassthroughRef.current !== null) {
        useStudioStore.setState({ hdrPassthrough: prevPassthroughRef.current });
        prevPassthroughRef.current = null;
      }
    };
    const onBlur = () => {
      setSpaceDown(false);
      if (prevPassthroughRef.current !== null) {
        useStudioStore.setState({ hdrPassthrough: prevPassthroughRef.current });
        prevPassthroughRef.current = null;
      }
    };
    window.addEventListener('keydown', onKeyDown);
    window.addEventListener('keyup', onKeyUp);
    window.addEventListener('blur', onBlur);
    return () => {
      window.removeEventListener('keydown', onKeyDown);
      window.removeEventListener('keyup', onKeyUp);
      window.removeEventListener('blur', onBlur);
    };
  }, [selectPhoto, selectSticker, deleteSticker, setInteractionMode]);

  // Live Photo overlay items (works at ANY zoom level — up to 16 simultaneous visible live clips)
  const liveOverlays = useMemo<LiveOverlayItem[]>(() => {
    const activeIds = new Set<string>(playingLiveIds);
    if (livePreviewAll) {
      const candidates: Array<{ p: PlacedPhoto; dist: number }> = [];
      const cxV = size.w * 0.5;
      const cyV = size.h * 0.5;
      for (const p of placed) {
        const asset = photoById[p.photoId];
        if (!asset?.isLive || p.hidden) continue;
        const sx = p.x * view.zoom + view.panX;
        const sy = p.y * view.zoom + view.panY;
        if (sx < -120 || sx > size.w + 120 || sy < -120 || sy > size.h + 120) continue;
        candidates.push({ p, dist: Math.hypot(sx - cxV, sy - cyV) });
      }
      candidates.sort((a, b) => a.dist - b.dist);
      for (const c of candidates.slice(0, 16)) {
        activeIds.add(c.p.photoId);
      }
    }
    if (activeIds.size === 0) return [];
    const out: LiveOverlayItem[] = [];
    for (const p of placed) {
      if (p.hidden || !activeIds.has(p.photoId)) continue;
      const asset = photoById[p.photoId];
      if (!asset?.isLive) continue;
      const inner = getPhotoInnerRect(doc, p);
      if(doc.styleId==='standard'){
        const b = doc.standard.borderWidth;
        inner.x+=b;inner.y+=b;inner.w=Math.max(2,inner.w-b*2);inner.h=Math.max(2,inner.h-b*2);
      }
      const offX = inner.x + inner.w * 0.5 - p.width * 0.5;
      const offY = inner.y + inner.h * 0.5 - p.height * 0.5;
      const rad = (p.rotation * Math.PI) / 180;
      const cxWorld = p.x + offX * Math.cos(rad) - offY * Math.sin(rad);
      const cyWorld = p.y + offX * Math.sin(rad) + offY * Math.cos(rad);
      out.push({
        item: p,
        x: (cxWorld - inner.w * 0.5) * view.zoom + view.panX,
        y: (cyWorld - inner.h * 0.5) * view.zoom + view.panY,
        w: inner.w * view.zoom,
        h: inner.h * view.zoom,
        rotation: p.rotation,
      });
    }
    return out.sort((a,b)=>a.item.zIndex-b.item.zIndex);
  }, [playingLiveIds, livePreviewAll, placed, photoById, view, size, doc]);

  const playingLiveSet = useMemo(() => new Set(liveOverlays.map((o) => o.item.photoId)), [liveOverlays]);

  // Fast Layer 4 interactive overlay pass
  const paintOverlay = useCallback(() => {
    const canvas = displayCanvasRef.current;
    if (!canvas) return;
    const pw = Math.round(size.w * dpr);
    const ph = Math.round(size.h * dpr);
    if (canvas.width !== pw || canvas.height !== ph) {
      canvas.width = pw;
      canvas.height = ph;
    }
    const ctx = canvas.getContext('2d');
    if (!ctx) return;
    ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
    ctx.clearRect(0, 0, size.w, size.h);

    const ds = dragState.current;
    if (cleanView) return;
    renderInteractiveOverlay(ctx, {
      doc,
      placed,
      photoById,
      zoom: viewRef.current.zoom,
      panX: viewRef.current.panX,
      panY: viewRef.current.panY,
      selectedPhotoId,
      draggingPhotoId: ds.mode === 'movePhoto' && ds.moved ? (ds.photoId ?? null) : null,
      swapTargetPhotoId: ds.mode === 'movePhoto' ? ds.swapTargetId : null,
      dragOffsetX: ds.dragOffsetX,
      dragOffsetY: ds.dragOffsetY,
      playingLiveSet,
      freeform: allowTransform,
    });
    const map=decorations.find(d=>d.kind==='atlas');
    if(map&&interactionMode==='edit'&&mapSelected&&!selectedPhotoId){
      const {panX,panY,zoom}=viewRef.current;
      const moving=ds.mode==='moveMap'&&ds.moved;
      const factor=moving?ds.factor??1:1;
      const w=map.width*zoom*factor,h=map.height*zoom*factor;
      ctx.save();
      ctx.translate((map.x+map.width/2+(moving?ds.dragOffsetX:0))*zoom+panX,(map.y+map.height/2+(moving?ds.dragOffsetY:0))*zoom+panY);
      ctx.rotate(((moving?ds.angle:undefined)??map.rotation??0)*Math.PI/180);
      if(moving&&ds.map){
        ctx.save();
        ctx.shadowColor='rgba(28,22,16,0.26)';
        ctx.shadowBlur=18;
        ctx.shadowOffsetX=2;
        ctx.shadowOffsetY=7;
        ctx.drawImage(ds.map,-w/2,-h/2,w,h);
        ctx.restore();
      }
      ctx.lineWidth=1.5;ctx.strokeStyle='#405b70';ctx.fillStyle='#fffdf6';
      ctx.strokeRect(-w/2,-h/2,w,h);
      ctx.beginPath();ctx.moveTo(0,-h/2);ctx.lineTo(0,-h/2-26);ctx.stroke();
      ctx.beginPath();ctx.arc(0,-h/2-26,6,0,Math.PI*2);ctx.fill();ctx.stroke();
      ctx.fillRect(w/2-5,h/2-5,10,10);ctx.strokeRect(w/2-5,h/2-5,10,10);
      ctx.restore();
    }
    if (selectedStickerId && interactionMode === 'edit') {
      const stk = (doc.stickers ?? []).find((s) => s.id === selectedStickerId);
      if (stk) {
        const { panX, panY, zoom } = viewRef.current;
        const w = stk.width * zoom;
        const h = stk.height * zoom;
        ctx.save();
        ctx.translate(stk.x * zoom + panX, stk.y * zoom + panY);
        ctx.rotate((stk.rotation * Math.PI) / 180);
        ctx.lineWidth = 1.6;
        ctx.strokeStyle = '#B86B4B';
        ctx.fillStyle = '#FCFBF8';
        ctx.setLineDash([6, 4]);
        ctx.strokeRect(-w / 2, -h / 2, w, h);
        ctx.setLineDash([]);
        ctx.beginPath(); ctx.moveTo(0, -h / 2); ctx.lineTo(0, -h / 2 - 26); ctx.stroke();
        ctx.beginPath(); ctx.arc(0, -h / 2 - 26, 6, 0, Math.PI * 2); ctx.fill(); ctx.stroke();
        for (const [cx, cy] of [[-w / 2, -h / 2], [w / 2, -h / 2], [w / 2, h / 2], [-w / 2, h / 2]]) {
          ctx.beginPath(); ctx.arc(cx, cy, 5.5, 0, Math.PI * 2); ctx.fill(); ctx.stroke();
        }
        ctx.restore();
      }
    }
  }, [allowTransform, decorations,mapSelected,interactionMode,cleanView, doc, placed, photoById, selectedPhotoId, selectedStickerId, playingLiveSet, size, dpr]);

  useEffect(() => {
    paintOverlay();
  }, [paintOverlay, view, cacheVersion]);

  const cacheTransformStyle = useMemo<React.CSSProperties>(() => {
    const cScale = cacheScaleRef.current || 0.6;
    const cssScale = view.zoom / cScale;
    return {
      position: 'absolute',
      left: 0,
      top: 0,
      transformOrigin: '0 0',
      transform: `translate3d(${view.panX}px, ${view.panY}px, 0) scale(${cssScale})`,
      willChange: 'transform',
      pointerEvents: 'none',
    };
  }, [view, cacheVersion]);

  // Subtle shadow frame around the physical master canvas sheet
  const canvasSheetShadowStyle = useMemo<React.CSSProperties>(() => ({
    position: 'absolute',
    left: view.panX,
    top: view.panY,
    width: doc.canvas.logicalWidth * view.zoom,
    height: doc.canvas.logicalHeight * view.zoom,
    boxShadow: '0 2px 4px #35281c12, 0 15px 38px #35281c1c',
    pointerEvents: 'none',
  }), [view, doc.canvas.logicalWidth, doc.canvas.logicalHeight]);

  // EXACT cursor-locked atomic wheel / pinch zoom
  useEffect(() => {
    const el = containerRef.current;
    if (!el) return;
    const onWheel = (e: WheelEvent) => {
      e.preventDefault();
      const rect = el.getBoundingClientRect();
      const sx = e.clientX - rect.left;
      const sy = e.clientY - rect.top;
      const cur = viewRef.current;

      if (e.ctrlKey || e.metaKey || (!e.shiftKey && Math.abs(e.deltaY) >= Math.abs(e.deltaX))) {
        const factor = Math.exp(-e.deltaY * (e.ctrlKey ? 0.011 : 0.0020));
        const nz = Math.max(0.03, Math.min(4.5, cur.zoom * factor));
        const worldX = (sx - cur.panX) / cur.zoom;
        const worldY = (sy - cur.panY) / cur.zoom;
        setViewAtomic({
          zoom: nz,
          panX: sx - worldX * nz,
          panY: sy - worldY * nz,
        }, true);
      } else {
        setViewAtomic({
          zoom: cur.zoom,
          panX: cur.panX - e.deltaX,
          panY: cur.panY - e.deltaY,
        }, true);
      }
    };
    el.addEventListener('wheel', onWheel, { passive: false });
    return () => el.removeEventListener('wheel', onWheel);
  }, [setViewAtomic]);

  const screenToWorld = (clientX: number, clientY: number) => {
    const rect = containerRef.current!.getBoundingClientRect();
    const sx = clientX - rect.left;
    const sy = clientY - rect.top;
    const cur = viewRef.current;
    return { wx: (sx - cur.panX) / cur.zoom, wy: (sy - cur.panY) / cur.zoom };
  };

  const handlePointerDown = (e: React.PointerEvent<HTMLCanvasElement>) => {
    if (cleanView) { setCleanView(false); return; }
    const { wx, wy } = screenToWorld(e.clientX, e.clientY);
    const W = doc.canvas.logicalWidth;
    const H = doc.canvas.logicalHeight;
    const cur = viewRef.current;
    e.currentTarget.setPointerCapture(e.pointerId);

    if (doc.slice.enabled && doc.slice.showGuides) {
      const tol = 10 / cur.zoom;
      for (let i = 0; i < doc.slice.rowCuts.length; i++) {
        if (Math.abs(wy - doc.slice.rowCuts[i] * H) < tol && wx >= 0 && wx <= W) {
          dragState.current = { ...dragState.current, mode: 'dragRowCut', cutIndex: i, startClientX: e.clientX, startClientY: e.clientY, moved: false };
          return;
        }
      }
      for (let i = 0; i < doc.slice.colCuts.length; i++) {
        if (Math.abs(wx - doc.slice.colCuts[i] * W) < tol && wy >= 0 && wy <= H) {
          dragState.current = { ...dragState.current, mode: 'dragColCut', cutIndex: i, startClientX: e.clientX, startClientY: e.clientY, moved: false };
          return;
        }
      }
    }

    if (interactionMode === 'pan' || spaceDown || e.button === 1) {
      dragState.current = {
        ...dragState.current,
        mode: 'pan',
        startClientX: e.clientX,
        startClientY: e.clientY,
        startPanX: cur.panX,
        startPanY: cur.panY,
        moved: false,
      };
      return;
    }

    // Check freeform sticker handles & hit-testing first (topmost zIndex)
    const stickers = doc.stickers ?? [];
    if (stickers.length > 0 && !spaceDown && e.button === 0) {
      if (selectedStickerId) {
        const selS = stickers.find((s) => s.id === selectedStickerId);
        if (selS) {
          const dx = wx - selS.x; const dy = wy - selS.y;
          const rad = (-selS.rotation * Math.PI) / 180;
          const lx = dx * Math.cos(rad) - dy * Math.sin(rad);
          const ly = dx * Math.sin(rad) + dy * Math.cos(rad);
          const hitR = 14 / cur.zoom;
          if (Math.hypot(lx, ly - (-selS.height * 0.5 - 26 / cur.zoom)) < hitR) {
            dragState.current = { ...dragState.current, mode: 'rotateSticker', stickerId: selS.id, snapshotDoc: useStudioStore.getState().doc, origX: selS.x, origY: selS.y, origW: selS.width, origH: selS.height, origRot: selS.rotation, startClientX: e.clientX, startClientY: e.clientY, moved: false };
            return;
          }
          const corners = [[-selS.width * 0.5, -selS.height * 0.5], [selS.width * 0.5, -selS.height * 0.5], [selS.width * 0.5, selS.height * 0.5], [-selS.width * 0.5, selS.height * 0.5]];
          if (corners.some(([cx, cy]) => Math.hypot(lx - cx, ly - cy) < hitR)) {
            dragState.current = { ...dragState.current, mode: 'scaleSticker', stickerId: selS.id, snapshotDoc: useStudioStore.getState().doc, origX: selS.x, origY: selS.y, origW: selS.width, origH: selS.height, origRot: selS.rotation, startWorldX: wx, startWorldY: wy, startClientX: e.clientX, startClientY: e.clientY, moved: false };
            return;
          }
        }
      }
      const hitS = [...stickers]
        .sort((a, b) => b.zIndex - a.zIndex)
        .find((s) => {
          const dx = wx - s.x; const dy = wy - s.y;
          const rad = (-s.rotation * Math.PI) / 180;
          const lx = dx * Math.cos(rad) - dy * Math.sin(rad);
          const ly = dx * Math.sin(rad) + dy * Math.cos(rad);
          return Math.abs(lx) <= s.width * 0.5 && Math.abs(ly) <= s.height * 0.5;
        });
      if (hitS) {
        selectSticker(hitS.id);
        setMapSelected(false);
        dragState.current = { ...dragState.current, mode: 'moveSticker', stickerId: hitS.id, snapshotDoc: useStudioStore.getState().doc, origX: hitS.x, origY: hitS.y, origW: hitS.width, origH: hitS.height, origRot: hitS.rotation, startWorldX: wx, startWorldY: wy, startClientX: e.clientX, startClientY: e.clientY, moved: false };
        return;
      }
    }

    const freeform = allowTransform;
    if (freeform && selectedPhotoId) {
      const sel = placed.find((p) => p.photoId === selectedPhotoId);
      if (sel) {
        const dx = wx - sel.x; const dy = wy - sel.y;
        const rad = (-sel.rotation * Math.PI) / 180;
        const lx = dx * Math.cos(rad) - dy * Math.sin(rad);
        const ly = dx * Math.sin(rad) + dy * Math.cos(rad);
        const hitR = 14 / cur.zoom;
        if (Math.hypot(lx, ly - (-sel.height * 0.5 - 26 / cur.zoom)) < hitR) {
          dragState.current = { ...dragState.current, mode: 'rotatePhoto', photoId: sel.photoId, origX: sel.x, origY: sel.y, origW: sel.width, origH: sel.height, origRot: sel.rotation, startClientX: e.clientX, startClientY: e.clientY, moved: false };
          return;
        }
        const corners = [[-sel.width * 0.5, -sel.height * 0.5], [sel.width * 0.5, -sel.height * 0.5], [sel.width * 0.5, sel.height * 0.5], [-sel.width * 0.5, sel.height * 0.5]];
        if (corners.some(([cx, cy]) => Math.hypot(lx - cx, ly - cy) < hitR)) {
          dragState.current = { ...dragState.current, mode: 'scalePhoto', photoId: sel.photoId, origX: sel.x, origY: sel.y, origW: sel.width, origH: sel.height, origRot: sel.rotation, startWorldX: wx, startWorldY: wy, startClientX: e.clientX, startClientY: e.clientY, moved: false };
          return;
        }
      }
    }

    const map=decorations.find(d=>d.kind==='atlas');
    if(map&&interactionMode==='edit'&&!spaceDown&&e.button===0){
      const dx=wx-map.x-map.width/2,dy=wy-map.y-map.height/2,t=(map.rotation??0)*Math.PI/180;
      const u=dx*Math.cos(t)+dy*Math.sin(t),v=dy*Math.cos(t)-dx*Math.sin(t);
      const handles=mapSelected&&!selectedPhotoId;
      const rotate=handles&&Math.hypot(u,v+map.height/2+26/cur.zoom)<13/cur.zoom;
      const resize=handles&&Math.hypot(u-map.width/2,v-map.height/2)<14/cur.zoom;
      if(rotate||resize||(Math.abs(u)<=map.width/2&&Math.abs(v)<=map.height/2&&!hitTestPhoto(placed,wx,wy))){
      selectPhoto(null);setMapSelected(true);
      const paper=document.createElement('canvas');
      paper.width=Math.max(2,Math.min(2200,Math.ceil(map.width*cur.zoom*dpr)));
      paper.height=Math.ceil(paper.width*map.height/map.width);
      const g=paper.getContext('2d')!;
      g.scale(paper.width/map.width,paper.height/map.height);
      const wall=doc.styleId==='photowall';
      drawPrint(g,atlasArt((wall?doc.photowall:doc.gallery).atlas,map.width,map.height,
        placed.flatMap(p=>!p.hidden&&photoById[p.photoId]?[photoById[p.photoId]]:[]),wall));
      dragState.current={...dragState.current,mode:'moveMap',map:paper,startClientX:e.clientX,startClientY:e.clientY,
        origX:map.x,origY:map.y,origW:map.width,origH:map.height,dragOffsetX:0,dragOffsetY:0,moved:false,
        action:rotate?'rotate':resize?'size':e.altKey?'panInside':'move',startWorldX:dx,startWorldY:dy,origRot:map.rotation??0,
        factor:1,angle:map.rotation??0,pan:undefined};
      return;
      }
    }
    setMapSelected(false);
    const hit = hitTestPhoto(placed, wx, wy);
    if (hit) {
      selectPhoto(hit.photoId);
      if (e.altKey) {
        const curOv = doc.overrides[hit.photoId];
        dragState.current = {
          ...dragState.current, mode: 'cropPhoto', photoId: hit.photoId,
          snapshotDoc: useStudioStore.getState().doc,
          startClientX: e.clientX, startClientY: e.clientY, startWorldX: wx, startWorldY: wy,
          origX: hit.x, origY: hit.y, origW: hit.width, origH: hit.height, origRot: hit.rotation,
          origCropX: curOv?.cropX ?? hit.cropX ?? 0, origCropY: curOv?.cropY ?? hit.cropY ?? 0,
          dragOffsetX: 0, dragOffsetY: 0, swapTargetId: null, moved: false,
        };
        return;
      }
      dragState.current = {
        ...dragState.current, mode: 'movePhoto', photoId: hit.photoId,
        startClientX: e.clientX, startClientY: e.clientY, startWorldX: wx, startWorldY: wy,
        origX: hit.x, origY: hit.y, origW: hit.width, origH: hit.height, origRot: hit.rotation,
        dragOffsetX: 0, dragOffsetY: 0, swapTargetId: null, moved: false,
      };
      return;
    }

    selectPhoto(null);
    dragState.current = { ...dragState.current, mode: 'pan', startClientX: e.clientX, startClientY: e.clientY, startPanX: cur.panX, startPanY: cur.panY, moved: false };
  };

  const handlePointerMove = (e: React.PointerEvent<HTMLCanvasElement>) => {
    const ds = dragState.current;
    if (ds.mode === 'none') return;
    const dxC = e.clientX - ds.startClientX;
    const dyC = e.clientY - ds.startClientY;
    if (Math.hypot(dxC, dyC) > 4) ds.moved = true;

    if(ds.mode==='moveMap'){
      const dx=dxC/viewRef.current.zoom,dy=dyC/viewRef.current.zoom;
      const x=ds.startWorldX+dx,y=ds.startWorldY+dy;
      const wall=doc.styleId==='photowall',a=(wall?doc.photowall:doc.gallery).atlas;
      if(ds.action==='rotate'){
        const angle=ds.origRot+(Math.atan2(y,x)-Math.atan2(ds.startWorldY,ds.startWorldX))*180/Math.PI;
        const step=e.shiftKey?15:.5;
        ds.angle=((Math.round(angle/step)*step+540)%360)-180;
      }else if(ds.action==='size'){
        ds.factor=Math.hypot(x,y)/Math.max(1,Math.hypot(ds.startWorldX,ds.startWorldY));
      }else if(ds.action==='panInside'&&ds.map){
        const t=ds.origRot*Math.PI/180,clamp=(n:number)=>Math.max(-1,Math.min(1,n));
        ds.pan={panX:clamp((a?.panX??0)-(dx*Math.cos(t)+dy*Math.sin(t))/ds.origW*(a?.range??1)),
          panY:clamp((a?.panY??0)-(dy*Math.cos(t)-dx*Math.sin(t))/ds.origH*(a?.range??1))};
        const g=ds.map.getContext('2d')!;
        g.clearRect(0,0,ds.origW,ds.origH);
        drawPrint(g,atlasArt({...a,...ds.pan},ds.origW,ds.origH,placed.flatMap(p=>!p.hidden&&photoById[p.photoId]?[photoById[p.photoId]]:[]),wall));
      }else{ds.dragOffsetX=dx;ds.dragOffsetY=dy}
      paintOverlay();
      return;
    }
    if (ds.mode === 'pan') {
      setViewAtomic({ zoom: viewRef.current.zoom, panX: ds.startPanX + dxC, panY: ds.startPanY + dyC }, true);
      return;
    }

    const { wx, wy } = screenToWorld(e.clientX, e.clientY);
    if (ds.mode === 'moveSticker' && ds.stickerId) {
      updateSticker(ds.stickerId, { x: ds.origX + (wx - ds.startWorldX), y: ds.origY + (wy - ds.startWorldY) }, false);
      return;
    }
    if (ds.mode === 'rotateSticker' && ds.stickerId) {
      const ang = (Math.atan2(wy - ds.origY, wx - ds.origX) * 180) / Math.PI + 90;
      const step = e.shiftKey ? 15 : 0.5;
      const snapped = ((Math.round(ang / step) * step + 540) % 360) - 180;
      updateSticker(ds.stickerId, { rotation: snapped }, false);
      return;
    }
    if (ds.mode === 'scaleSticker' && ds.stickerId) {
      const d0 = Math.max(10, Math.hypot(ds.startWorldX - ds.origX, ds.startWorldY - ds.origY));
      const d1 = Math.max(10, Math.hypot(wx - ds.origX, wy - ds.origY));
      const factor = Math.max(0.25, Math.min(4.0, d1 / d0));
      updateSticker(ds.stickerId, { width: Math.round(ds.origW * factor), height: Math.round(ds.origH * factor) }, false);
      return;
    }
    if (ds.mode === 'dragRowCut' && ds.cutIndex != null) {
      const next = [...doc.slice.rowCuts];
      next[ds.cutIndex] = Math.max(0.05, Math.min(0.95, wy / doc.canvas.logicalHeight));
      setDoc((p) => ({ ...p, slice: { ...p.slice, rowCuts: normalizeCuts(next, p.slice.rows) } }), false);
      return;
    }
    if (ds.mode === 'dragColCut' && ds.cutIndex != null) {
      const next = [...doc.slice.colCuts];
      next[ds.cutIndex] = Math.max(0.05, Math.min(0.95, wx / doc.canvas.logicalWidth));
      setDoc((p) => ({ ...p, slice: { ...p.slice, colCuts: normalizeCuts(next, p.slice.cols) } }), false);
      return;
    }
    if (ds.mode === 'cropPhoto' && ds.photoId) {
      const dx = wx - ds.startWorldX;
      const dy = wy - ds.startWorldY;
      const rad = (-ds.origRot * Math.PI) / 180;
      const lx = dx * Math.cos(rad) - dy * Math.sin(rad);
      const ly = dx * Math.sin(rad) + dy * Math.cos(rad);
      const nextX = Math.max(-0.5, Math.min(0.5, (ds.origCropX ?? 0) - lx / Math.max(12, ds.origW)));
      const nextY = Math.max(-0.5, Math.min(0.5, (ds.origCropY ?? 0) - ly / Math.max(12, ds.origH)));
      updatePhotoOverride(ds.photoId, { cropX: Math.round(nextX * 1000) / 1000, cropY: Math.round(nextY * 1000) / 1000 }, false);
      return;
    }
    if (ds.mode === 'movePhoto' && ds.photoId) {
      ds.dragOffsetX = wx - ds.startWorldX;
      ds.dragOffsetY = wy - ds.startWorldY;
      if (!allowTransform) {
        const under = hitTestPhoto(placed.filter((p) => p.photoId !== ds.photoId), wx, wy);
        ds.swapTargetId = under ? under.photoId : null;
      } else {
        ds.swapTargetId = null;
      }
      paintOverlay();
      return;
    }
    if (ds.mode === 'rotatePhoto' && ds.photoId) {
      const ang = (Math.atan2(wy - ds.origY, wx - ds.origX) * 180) / Math.PI + 90;
      updatePhotoOverride(ds.photoId, { rotation: Math.round(Math.max(-180, Math.min(180, ang)) * 10) / 10 }, false);
      return;
    }
    if (ds.mode === 'scalePhoto' && ds.photoId) {
      const d0 = Math.max(10, Math.hypot(ds.startWorldX - ds.origX, ds.startWorldY - ds.origY));
      const d1 = Math.max(10, Math.hypot(wx - ds.origX, wy - ds.origY));
      const factor = Math.max(0.35, Math.min(3.5, d1 / d0));
      updatePhotoOverride(ds.photoId, { width: ds.origW * factor, height: ds.origH * factor }, false);
    }
  };

  const handlePointerUp = (e: React.PointerEvent<HTMLCanvasElement>) => {
    const ds = dragState.current;
    if(ds.mode==='moveMap'){
      if(interactionMode==='edit'&&ds.moved&&e.type!=='pointercancel'){
        const key=doc.styleId==='photowall'?'photowall':'gallery';
        const anchor={x:(ds.origX+ds.dragOffsetX+ds.origW/2)/doc.canvas.logicalWidth,
          y:(ds.origY+ds.dragOffsetY+ds.origH/2)/doc.canvas.logicalHeight};
        const wall=key==='photowall';
        const size=Math.max(.045,Math.min(wall?.86:.7,(doc[key].atlas?.size??(wall?.43:.31))*(ds.factor??1)));
        const patch=ds.action==='panInside'?ds.pan:ds.action==='size'?{anchor,size}:ds.action==='rotate'?{anchor,rotation:ds.angle}:{anchor};
        setDoc(p=>({...p,[key]:{...p[key],atlas:{...p[key].atlas,...patch}}}));
      }
      ds.map=undefined;
    }else if (ds.mode === 'pan' && !ds.moved) {
      const { wx, wy } = screenToWorld(e.clientX, e.clientY);
      const hit = hitTestPhoto(placed, wx, wy);
      selectPhoto(hit ? hit.photoId : null);
    } else if ((ds.mode === 'cropPhoto' || ds.mode === 'moveSticker' || ds.mode === 'scaleSticker' || ds.mode === 'rotateSticker') && ds.moved && ds.snapshotDoc) {
      useStudioStore.getState().commitHistory(ds.snapshotDoc);
      ds.snapshotDoc = undefined;
    } else if (ds.mode === 'movePhoto' && ds.photoId && ds.moved) {
      if (allowTransform) {
        updatePhotoOverride(ds.photoId, { x: ds.origX + ds.dragOffsetX, y: ds.origY + ds.dragOffsetY }, true);
      } else if (ds.swapTargetId) {
        swapSlots(ds.photoId, ds.swapTargetId);
      }
    }
    ds.mode = 'none'; ds.dragOffsetX = 0; ds.dragOffsetY = 0; ds.swapTargetId = null;
    paintOverlay();
  };

  const handleDoubleClick = (e: React.MouseEvent<HTMLCanvasElement>) => {
    const { wx, wy } = screenToWorld(e.clientX, e.clientY);
    const hit = hitTestPhoto(placed, wx, wy);
    if (hit) {
      const asset = photoById[hit.photoId];
      if (interactionMode === 'edit' && asset?.isLive) {
        togglePlayLivePhoto(hit.photoId);
      } else {
        openLightbox(hit.photoId);
      }
    }
  };

  return (
    <div
      ref={containerRef}
      className="relative flex-1 h-full overflow-hidden select-none"
      style={{
        backgroundColor: '#EDEAE3',
        backgroundImage: 'radial-gradient(rgba(80,68,55,0.052) 0.8px, transparent 1px)',
        backgroundSize: '24px 24px',
      }}
    >
      {/* Hidden GPU SVG Color Grading LUT Filter */}
      <svg width="0" height="0" style={{ position: 'absolute', pointerEvents: 'none' }} aria-hidden="true">
        <defs>
          {Array.from(grades.defs, ([id,lut])=><GradeFilter key={id} id={id} lut={lut}/>)}
        </defs>
      </svg>

      {/* Physical canvas sheet drop shadow */}
      {placed.length > 0 && <div style={canvasSheetShadowStyle} />}

      {/* Layer 1a: Cached offscreen underlay (zoomed out or actively dragging) */}
      <canvas
        ref={underlayCacheCanvasRef}
        style={{
          ...cacheTransformStyle,
          opacity: useHiResViewport ? 0 : 1,
          zIndex: 1,
        }}
      />

      {/* Layer 1b: Full-DPR Retina viewport-culled underlay (`zoom >= 0.45`, including `100%`!) */}
      <canvas
        ref={underlayHiCanvasRef}
        style={{
          position: 'absolute',
          left: 0,
          top: 0,
          width: size.w,
          height: size.h,
          opacity: useHiResViewport ? 1 : 0,
          pointerEvents: 'none',
          zIndex: 1,
        }}
      />

      {/* Layer 2: Native True XDR HDR <img> DOM Card Layer (NEVER put CSS filter on this container!) */}
      {useDomHdrLayer && (
        <div
          style={{
            position: 'absolute',
            left: view.panX,
            top: view.panY,
            width: doc.canvas.logicalWidth * view.zoom,
            height: doc.canvas.logicalHeight * view.zoom,
            overflow: 'hidden',
            pointerEvents: 'none',
            zIndex: 2,
          }}
        >
          {poster}
          {visibleHdrCards.map((item) => {
            const asset = photoById[item.photoId];
            if (!asset) return null;
            return (
              <HdrPhotoCard
                key={item.photoId}
                item={item}
                doc={doc}
                asset={asset}
                zoom={view.zoom}
                panX={0}
                panY={0}
                dpr={dpr}
                pbrVersion={pbrVersion}
                previewQuality={previewQuality}
                hdrImgFilter={balance&&(asset.isHDR||doc.tone.expandSDR)?'none':filterFor(item.photoId)} grain={grain} gain={nativeProof?.grades.gains.get(item.photoId)}
                proof={nativeProof&&(asset.isHDR?(nativeProof.grades.filter(item.photoId)!=='none'||nativeProof.grades.gains.has(item.photoId)):!!nativeProof.tone.expandSDR)?proofSettings(nativeProof.grades.table.get(item.photoId)??nativeProof.tone):undefined}
                isHiddenByLive={playingLiveSet.has(item.photoId)}
              />
            );
          })}
        </div>
      )}

      {/* SDR videos are visible only through windows in the ordered paper layer. */}
      {liveOverlays.length > 0 && !useDomHdrLayer && (
        <div
          style={{
            position: 'absolute',
            left: view.panX,
            top: view.panY,
            width: doc.canvas.logicalWidth * view.zoom,
            height: doc.canvas.logicalHeight * view.zoom,
            overflow: 'hidden',
            pointerEvents: 'none',
            zIndex: 0,
          }}
        >
          {liveOverlays.map((ov) => (
            <LiveVideoPlayer
              key={ov.item.photoId}
              item={ov.item} filter={filterFor(ov.item.photoId)}
              sdrFinish={doc.styleId==='standard' ? {
                radius:doc.standard.tileShape==='circle'?Math.min(ov.w,ov.h)*.5:doc.standard.tileShape==='rounded'?Math.min(ov.w,ov.h)*.14:
                  Math.max(0,doc.standard.cornerRadius-doc.standard.borderWidth)*view.zoom,
                grain, blur:doc.standard.edgeBlur??0, feather:doc.standard.feather??0,
                paper:doc.standard.borderWidth>0?doc.standard.borderColor:doc.standard.bgColor,
              }:undefined}
              onPlayback={onPlayback}
              left={ov.x - view.panX}
              top={ov.y - view.panY}
              width={ov.w}
              height={ov.h}
              rotation={ov.rotation}
            />
          ))}
        </div>
      )}

      {/* Layer 3a: Cached foreground chrome (optical atmosphere masks, outer frame, stamp) */}
      <canvas
        ref={chromeCacheCanvasRef}
        style={{
          ...cacheTransformStyle,
          opacity: useHiResViewport ? 0 : 1,
          zIndex: 4,
        }}
      />

      {/* Layer 3b: Full-DPR Retina viewport-culled foreground chrome (`zoom >= 0.45`) */}
      <canvas
        ref={chromeHiCanvasRef}
        style={{
          position: 'absolute',
          left: 0,
          top: 0,
          width: size.w,
          height: size.h,
          opacity: useHiResViewport ? 1 : 0,
          pointerEvents: 'none',
          zIndex: 4,
        }}
      />

      {/* Layer 4: Ultra-fast Interactive Overlay Canvas */}
      <canvas
        ref={displayCanvasRef}
        onPointerDown={handlePointerDown}
        onPointerMove={handlePointerMove}
        onPointerUp={handlePointerUp}
        onPointerCancel={handlePointerUp}
        onDoubleClick={handleDoubleClick}
        style={{
          position: 'relative',
          zIndex: 5,
          width: '100%',
          height: '100%',
          display: 'block',
          cursor: spaceDown || interactionMode === 'pan' ? 'grab' : allowTransform ? 'default' : 'pointer',
          touchAction: 'none',
        }}
      />

      {/* Top-Left Live Status Pills (tucked compactly when a photo is selected on narrow viewports so it never collides with PhotoSelectionBar) */}
      {!cleanView && (liveOverlays.length > 0 || (doc.tone.hdrEnabled && trueHdrPreview)) && !(selectedPhotoId && size.w < 920) && (
        <div className={`absolute top-3 ${leftOpen ? 'left-3' : 'left-12'} z-10 flex items-center gap-1.5 pointer-events-none transition-[left] duration-150`}>
          {doc.tone.hdrEnabled && trueHdrPreview && (
            <span
              className="pointer-events-auto inline-flex items-center gap-1.5 px-2.5 py-1 rounded-full text-[10.5px] font-medium"
              style={{
                background: 'rgba(252,251,248,0.92)',
                color: useDomHdrLayer && !graded ? '#8A6728' : '#6A6258',
                border: `1px solid ${useDomHdrLayer && !graded ? 'rgba(169,134,71,0.38)' : 'rgba(43,40,37,0.16)'}`,
                backdropFilter: 'blur(8px)',
              }}
            >
              <Sparkles className="w-3 h-3 shrink-0" />
              <span>
                {!useDomHdrLayer
                  ? '视口超 420 张 · 已切换高帧率总览'
                  : !graded
                  ? (nativeProof?(grades.defs.size?'真 HDR · 原生调色':'真 HDR · 高光均衡'):'真 XDR HDR 预览')
                  : '真 HDR · 更新调色中'}
              </span>
              {useDomHdrLayer && (grades.defs.size > 0||!!doc.tone.hdrBalance) && (
                <button
                  onClick={toggleHdrPassthrough}
                  className="inline-flex items-center gap-0.5 ml-1 px-1.5 py-0.5 rounded-full text-[9.5px] font-semibold cursor-pointer transition-colors"
                  style={{
                    background: hdrPassthrough ? 'rgba(169,134,71,0.18)' : 'rgba(74,98,116,0.12)',
                    color: hdrPassthrough ? '#7D5F24' : '#4A6274',
                  }}
                  title="在原片与调色校样之间切换"
                >
                  <Eye className="w-2.5 h-2.5" />
                  {hdrPassthrough ? '恢复调色' : '对比原片'}
                </button>
              )}
            </span>
          )}
          {liveOverlays.length > 0 && (
            <span
              className="inline-flex items-center gap-1 px-2.5 py-1 rounded-full text-[10.5px] font-medium tabular"
              style={{ background: 'rgba(184,107,75,0.92)', color: '#FCFBF8', backdropFilter: 'blur(8px)' }}
            >
              <Play className="w-2.5 h-2.5 fill-current" />
              {liveOverlays.length} 路实况播放中
            </span>
          )}
        </div>
      )}

      {/* Bottom Floating HUD: Browse/Edit + Zoom + 100% + Fit + Preview Quality */}
      {placed.length > 0 && (
        <div
          className={`bottom-hud ${size.w < 640 ? 'bottom-hud-compact' : ''} absolute bottom-3.5 left-1/2 -translate-x-1/2 z-10 flex items-center flex-nowrap gap-1 px-2 py-1 rounded-full whitespace-nowrap max-w-[calc(100%-16px)] overflow-x-auto`}
          style={{
            background: 'rgba(252,251,248,0.94)',
            border: '1px solid rgba(43,40,37,0.12)',
            boxShadow: '0 6px 20px rgba(43,40,37,0.12)',
            backdropFilter: 'blur(10px)',
          }}
        >
          <button
            className={`y-btn h-[26px] ${size.w < 640 ? 'w-7 px-0' : 'px-2.5'} rounded-full text-[11px] shrink-0 ${cleanView ? 'y-btn-active' : 'y-btn-ghost'}`}
            aria-pressed={cleanView}
            onClick={() => { selectPhoto(null); setCleanView(v => !v); }}
            title="隐藏实况标记和切分参考线，单击画布返回 (P)"
          >
            <ScanEye className="w-3.5 h-3.5" />{size.w >= 640 && (cleanView ? '返回工作台' : '净览')}
          </button>
          <span className="w-px h-3.5 bg-[rgba(43,40,37,0.12)] shrink-0 mx-0.5" />
          <button
            className="y-btn y-btn-ghost w-6 h-6 p-0 rounded-full shrink-0"
            onClick={() => {
              const cur = viewRef.current;
              const nz = Math.max(0.03, cur.zoom * 0.8);
              const sx = size.w * 0.5; const sy = size.h * 0.5;
              setViewAtomic({ zoom: nz, panX: sx - ((sx - cur.panX) / cur.zoom) * nz, panY: sy - ((sy - cur.panY) / cur.zoom) * nz });
            }}
            title="缩小"
          >
            <Minus className="w-3 h-3" />
          </button>
          <span className="tabular text-[11px] font-medium min-w-[36px] text-center shrink-0" style={{ color: 'var(--ink-primary)' }}>
            {Math.round(view.zoom * 100)}%
          </span>
          <button
            className="y-btn y-btn-ghost w-6 h-6 p-0 rounded-full shrink-0"
            onClick={() => {
              const cur = viewRef.current;
              const nz = Math.min(4.5, cur.zoom * 1.25);
              const sx = size.w * 0.5; const sy = size.h * 0.5;
              setViewAtomic({ zoom: nz, panX: sx - ((sx - cur.panX) / cur.zoom) * nz, panY: sy - ((sy - cur.panY) / cur.zoom) * nz });
            }}
            title="放大"
          >
            <Plus className="w-3 h-3" />
          </button>
          <button
            className={`y-btn ${size.w < 640 ? 'px-1.5' : 'px-2'} h-6 rounded-full text-[11px] tabular whitespace-nowrap shrink-0 ${Math.abs(view.zoom - 1) < 0.01 ? 'y-btn-active' : 'y-btn-ghost'}`}
            onClick={zoomTo100}
            title="缩放到 100% 原始画布像素并启用 Retina 全分辨率渲染"
          >
            100%
          </button>
          <button
            className={`y-btn y-btn-ghost ${size.w < 640 ? 'w-6 px-0' : 'px-2'} h-6 rounded-full text-[11px] whitespace-nowrap shrink-0`}
            onClick={() => fitToViewport()}
            title="适应画布"
          >
            <Maximize2 className="w-3 h-3 shrink-0" />
            {size.w >= 640 && '适应'}
          </button>
          <span className="w-px h-3.5 bg-[rgba(43,40,37,0.12)] shrink-0 mx-0.5" />
          {size.w < 640 ? (
            <select
              aria-label="预览画质"
              value={previewQuality}
              onChange={(e) => setPreviewQuality(e.target.value as PreviewQuality)}
              className="h-[22px] rounded-full px-1.5 text-[10.5px] font-medium outline-none cursor-pointer shrink-0"
              style={{ background: 'rgba(43,40,37,0.06)', color: 'var(--ink-primary)' }}
            >
              <option value="fast">流畅</option>
              <option value="hd">高清</option>
              <option value="original">原图</option>
            </select>
          ) : (
            <div className="flex items-center p-0.5 rounded-full shrink-0" style={{ background: 'rgba(43,40,37,0.06)' }}>
              {(
                [
                  ['fast', '流畅'],
                  ['hd', '高清'],
                  ['original', '原图'],
                ] as const
              ).map(([q, label]) => (
                <button
                  key={q}
                  onClick={() => setPreviewQuality(q)}
                  title={
                    q === 'fast'
                      ? '流畅预览：使用 480px HDR 缩略图'
                      : q === 'hd'
                      ? '高清智能：按视口自动升级 480→1280→原图'
                      : '原图直读：强制载入完整 Ultra HDR 原图'
                  }
                  className={`px-2 h-[22px] rounded-full text-[10.5px] font-medium cursor-pointer transition-colors ${previewQuality === q ? 'bg-[#FCFBF8] shadow-sm text-[#2B2825]' : 'text-[#70685F]'}`}
                >
                  {label}
                </button>
              ))}
            </div>
          )}
        </div>
      )}
    </div>
  );
};

import {hasReservedLayout} from '@shared/negativeSpace';
import { create } from 'zustand';
import { CURATED_MOODBOARDS, createDefaultDocument } from '@shared/palettes';
import { computeCanvasLogicalSize, generateLayout } from '@shared/layoutEngine';
import { makeEqualCuts } from '@shared/slicing';
import type {
  ArrangementMode,
  AtmosphereConfig,
  CanvasFrameConfig,
  CanvasRatioPresetId,
  CanvasSticker,
  CollageDocument,
  CollageStyleId,
  DecorativeLine,
  FastenerId,
  FrameId,
  InteractionMode,
  PhotoAsset,
  PhotoOverride,
  PlacedPhoto,
  PreviewQuality,
  TonePresetId,
} from '@shared/types';

export interface LibraryStats {
  total: number;
  hdrCount: number;
  liveCount: number;
  maxHeadroom: number;
  cameras: Record<string, number>;
}

interface StudioState {
  defaultFolder: string;
  photos: PhotoAsset[];
  photoById: Record<string, PhotoAsset>;
  stats: LibraryStats;
  isScanning: boolean;
  scanProgress: { done: number; total: number; message: string } | null;
  scanError: string | null;

  doc: CollageDocument;
  past: CollageDocument[];
  future: CollageDocument[];
  placed: PlacedPhoto[];
  decorations: DecorativeLine[];

  selectedPhotoId: string | null;
  selectedStickerId: string | null;
  lightboxPhotoId: string | null;
  interactionMode: InteractionMode; // 'pan' (browse) | 'edit' (drag/swap)
  leftTab: 'styles' | 'library';
  rightTab: 'layout' | 'material' | 'tone' | 'slice';
  leftOpen: boolean;
  rightOpen: boolean;
  exportModalOpen: boolean;
  momentsPreviewOpen: boolean;
  livePreviewAll: boolean;
  playingLiveIds: string[];
  focusTargetPhotoId: string | null;
  toastMessage: string | null;
  crispMotion:boolean;
  previewQuality: PreviewQuality;
  trueHdrPreview: boolean;
  hdrPassthrough: boolean;

  // Actions
  initHealth: () => Promise<void>;
  loadFolder: (folderPath: string) => Promise<void>;
  setDoc: (updater: (prev: CollageDocument) => CollageDocument, pushHistory?: boolean) => void;
  setStyle: (styleId: CollageStyleId) => void;
  shuffleSeed: () => void;
  setRatioPreset: (preset: CanvasRatioPresetId, w: number, h: number) => void;
  setArrangement: (arrangement: ArrangementMode) => void;
  setCanvasFrame: (patch: Partial<CanvasFrameConfig>, pushHistory?: boolean) => void;
  setAtmosphere: (patch: Partial<AtmosphereConfig>) => void;
  applyPhotoWallPreset: (preset: 'scrapbook' | 'polaroidWall' | 'twineGarland') => void;
  applyMoodboardPreset: (presetId: string) => void;
  commitHistory: (prevSnapshot: CollageDocument) => void;
  batchSetHero: (ids: string[], hero: boolean) => void;
  batchSetHidden: (ids: string[], hidden: boolean) => void;
  setPreviewQuality: (q: PreviewQuality) => void;
  toggleTrueHdrPreview: () => void;
  toggleHdrPassthrough: () => void;
  setTonePreset: (presetId: TonePresetId) => void;
  setSliceGrid: (rows: number, cols: number) => void;
  toggleFrameInPool: (frame: FrameId) => void;
  toggleFastenerInPool: (fastener: FastenerId) => void;
  toggleWashiColorInPool: (hex: string) => void;
  undo: () => void;
  redo: () => void;
  selectPhoto: (id: string | null) => void;
  selectSticker: (id: string | null) => void;
  addSticker: (sticker: Omit<CanvasSticker, 'id' | 'zIndex'>) => string;
  updateSticker: (id: string, patch: Partial<CanvasSticker>, pushHistory?: boolean) => void;
  deleteSticker: (id: string) => void;
  duplicateSticker: (id: string) => void;
  bringStickerToFront: (id: string) => void;
  openLightbox: (id: string | null) => void;
  setInteractionMode: (mode: InteractionMode) => void;
  requestFocusPhoto: (id: string | null) => void;
  setLeftTab: (tab: 'styles' | 'library') => void;
  setRightTab: (tab: 'layout' | 'material' | 'tone' | 'slice') => void;
  toggleLeftPanel: () => void;
  toggleRightPanel: () => void;
  setExportModalOpen: (open: boolean) => void;
  setMomentsPreviewOpen: (open: boolean) => void;
  toggleLivePreviewAll: () => void;
  togglePlayLivePhoto: (id: string) => void;
  showToast: (msg: string) => void;

  toggleHero: (photoId: string) => void;
  toggleHidden: (photoId: string) => void;
  updatePhotoOverride: (photoId: string, patch: Partial<PhotoOverride>, pushHistory?: boolean) => void;
  resetPhotoOverride: (photoId: string) => void;
  bringToFront: (photoId: string) => void;
  sendToBack: (photoId: string) => void;
  swapSlots: (photoIdA: string, photoIdB: string) => void;
  loadDocumentObject: (doc: CollageDocument) => Promise<void>;
}

const initialDoc = createDefaultDocument('');
let toastTimer: number | null = null;

function recompute(photos: PhotoAsset[], doc: CollageDocument) {
  if (photos.length === 0) return { placed: [] as PlacedPhoto[], decorations: [] as DecorativeLine[] };
  const res = generateLayout(photos, doc);
  return { placed: res.placed, decorations: res.decorations };
}

function statsFromPhotos(photos: PhotoAsset[]): LibraryStats {
  let hdrCount = 0;
  let liveCount = 0;
  let maxHeadroom = 1.0;
  const cameras: Record<string, number> = {};
  for (const p of photos) {
    if (p.isHDR) hdrCount++;
    if (p.isLive) liveCount++;
    if (p.headroom > maxHeadroom) maxHeadroom = p.headroom;
    if (p.cameraModel) cameras[p.cameraModel] = (cameras[p.cameraModel] ?? 0) + 1;
  }
  return { total: photos.length, hdrCount, liveCount, maxHeadroom, cameras };
}

export const useStudioStore = create<StudioState>((set, get) => ({
  defaultFolder: '',
  photos: [],
  photoById: {},
  stats: { total: 0, hdrCount: 0, liveCount: 0, maxHeadroom: 1, cameras: {} },
  isScanning: false,
  scanProgress: null,
  scanError: null,

  doc: initialDoc,
  past: [],
  future: [],
  placed: [],
  decorations: [],

  selectedPhotoId: null,
  selectedStickerId: null,
  lightboxPhotoId: null,
  interactionMode: 'pan', // Default Browse/Pan so dragging never accidentally moves photos!
  leftTab: 'styles',
  rightTab: 'material',
  leftOpen: true,
  rightOpen: true,
  exportModalOpen: false,
  momentsPreviewOpen: false,
  livePreviewAll: false,
  playingLiveIds: [],
  focusTargetPhotoId: null,
  toastMessage: null,
  crispMotion:typeof localStorage!=='undefined'&&localStorage.getItem('yo-crisp')==='1',
  previewQuality: 'hd',
  trueHdrPreview: true,
  hdrPassthrough: false,

  showToast: (msg) => {
    if (toastTimer) window.clearTimeout(toastTimer);
    set({ toastMessage: msg });
    toastTimer = window.setTimeout(() => set({ toastMessage: null }), 2400);
  },

  initHealth: async () => {
    try {
      let res:Response|undefined;
      for(const delay of [0,250,600,1200,2400]){
        if(delay)await new Promise(resolve=>setTimeout(resolve,delay));
        if(get().isScanning||get().photos.length)return;
        res=await fetch('/api/health',{cache:'no-store'}).catch(()=>undefined);
        if(res?.ok)break;
      }
      if(!res?.ok){get().showToast('暂时无法连接本地图像服务，请检查服务后刷新页面');return}
      const data = await res.json();
      set({ defaultFolder: data.defaultFolder || '' });
      if (data.loadedCount > 0) {
        const curRes = await fetch('/api/library/current');
        const cur = await curRes.json();
        if(get().isScanning||get().photos.length)return;
        if (Array.isArray(cur.photos) && cur.photos.length > 0) {
          const map: Record<string, PhotoAsset> = {};
          for (const p of cur.photos) map[p.id] = p;
          const nextDoc: CollageDocument = {
            ...get().doc,
            folderPath: cur.folderPath || '',
          };
          const { placed, decorations } = recompute(cur.photos, nextDoc);
          set({
            photos: cur.photos,
            photoById: map,
            stats: cur.stats || statsFromPhotos(cur.photos),
            doc: nextDoc,
            placed,
            decorations,
          });
          const hdrIds = cur.photos.filter((p: PhotoAsset) => p.isHDR).map((p: PhotoAsset) => p.id);
          if (hdrIds.length > 0) {
            fetch('/api/photos/prewarm-hdr', {
              method: 'POST',
              headers: { 'Content-Type': 'application/json' },
              body: JSON.stringify({ ids: hdrIds }),
            }).catch(() => {});
          }
        }
      }
    } catch {}
  },

  loadFolder: async (folderPath: string) => {
    const clean = folderPath.trim();
    if (!clean) return;
    set({
      isScanning: true,
      scanError: null,
      scanProgress: { done: 0, total: 1, message: '连接本地引擎并枚举照片...' },
    });

    try {
      const url = `/api/library/scan-stream?folderPath=${encodeURIComponent(clean)}`;
      await new Promise<void>((resolve, reject) => {
        const es = new EventSource(url);
        es.addEventListener('progress', (ev) => {
          try { set({ scanProgress: JSON.parse((ev as MessageEvent).data) }); } catch {}
        });
        es.addEventListener('done', (ev) => {
          try {
            const payload = JSON.parse((ev as MessageEvent).data);
            const photos: PhotoAsset[] = payload.photos || [];
            const map: Record<string, PhotoAsset> = {};
            for (const p of photos) map[p.id] = p;
            const curDoc = get().doc;
            const folderBase = clean.split('/').filter(Boolean).pop() || '旅行拾光';
            const nextDoc: CollageDocument = {
              ...curDoc,
              name: curDoc.folderPath ? curDoc.name : `${folderBase} · 旅行拾光`,
              folderPath: payload.folderPath || clean,
              photoOrder: photos.map((p) => p.id),
              overrides: {},
              heroIds: photos.slice(0, Math.min(4, Math.ceil(photos.length * 0.04))).map((p) => p.id),
            };
            const { placed, decorations } = recompute(photos, nextDoc);
            set({
              photos,
              photoById: map,
              stats: payload.stats || statsFromPhotos(photos),
              doc: nextDoc,
              placed,
              decorations,
              past: [],
              future: [],
              selectedPhotoId: null,
              isScanning: false,
              scanProgress: null,
              playingLiveIds: [],
              livePreviewAll: false,
            });
            const hdrIds = photos.filter((p) => p.isHDR).map((p) => p.id);
            if (hdrIds.length > 0) {
              fetch('/api/photos/prewarm-hdr', {
                method: 'POST',
                headers: { 'Content-Type': 'application/json' },
                body: JSON.stringify({ ids: hdrIds }),
              }).catch(() => {});
            }
            es.close();
            resolve();
          } catch (e) { es.close(); reject(e); }
        });
        es.addEventListener('error', (ev) => {
          let msg = '扫描文件夹失败，请确认路径存在且可读';
          try {
            const data = (ev as MessageEvent).data;
            if (data) msg = JSON.parse(data).error || msg;
          } catch {}
          es.close();
          reject(new Error(msg));
        });
      });
    } catch (err: any) {
      set({ isScanning: false, scanProgress: null, scanError: err?.message || '扫描失败' });
    }
  },

  setDoc: (updater, pushHistory = true) => {
    const { doc, past, photos } = get();
    const nextDoc = updater(doc);
    if (nextDoc === doc) return;
    const noLayoutChange = (Object.keys(nextDoc) as (keyof CollageDocument)[]).every(
      (k) => k === 'tone' || k === 'stickers' || nextDoc[k] === doc[k]
    );
    const { placed, decorations } = noLayoutChange ? get() : recompute(photos, nextDoc);
    set({
      doc: nextDoc,
      placed,
      decorations,
      past: pushHistory ? [...past.slice(-39), doc] : past,
      future: pushHistory ? [] : get().future,
    });
  },

  setStyle: (styleId) => {
    get().setDoc((prev) => ({
      ...prev,
      styleId,
      overrides: prev.styleId === styleId ? prev.overrides : retainCrops(prev),
    }));
    set({ selectedPhotoId: null, selectedStickerId: null, playingLiveIds: [] });
  },

  shuffleSeed: () => {
    get().setDoc((prev) => ({
      ...prev,
      seed: Math.floor(Math.random() * 9_000_000) + 1000,
      overrides: retainCrops(prev),
    }));
    get().showToast('已生成全新排版');
  },

  setRatioPreset: (preset, w, h) => {
    const { logicalWidth, logicalHeight } = computeCanvasLogicalSize(w, h);
    get().setDoc((prev) => ({
      ...prev,
      canvas: {
        ...prev.canvas,
        ratioPreset: preset,
        aspectWidth: w,
        aspectHeight: h,
        logicalWidth,
        logicalHeight,
      },
      overrides: retainCrops(prev),
    }));
  },

  setArrangement: (arrangement) => {
    get().setDoc((prev) => ({
      ...prev,
      arrangement,
      reservedOrder:undefined,
      overrides:Object.fromEntries(Object.entries(prev.overrides).map(([id,{x,y,width,height,rotation,...keep}])=>[id,keep])),
    }));
  },

  setCanvasFrame: (patch, pushHistory = true) => {
    get().setDoc((prev) => ({
      ...prev,
      canvasFrame: { ...prev.canvasFrame, ...patch },
      overrides: retainCrops(prev),
    }), pushHistory);
  },

  setAtmosphere: (patch) => {
    get().setDoc((prev) => {
      const nextAtm = { ...prev.atmosphere, ...patch };
      return {
        ...prev,
        atmosphere: nextAtm,
        photowall: {
          ...prev.photowall,
          komorebi: nextAtm.mode !== 'none',
          komorebiStrength: nextAtm.intensity,
          lightAngle: nextAtm.angle,
        },
      };
    }, patch.mode !== undefined);
  },

  applyPhotoWallPreset: (preset) => {
    get().setDoc((prev) => {
      if (preset === 'scrapbook') {
        return {
          ...prev,
          overrides: {},
          photowall: {
            ...prev.photowall,
            mountMode: 'wall',
            surface: 'warmFelt',
            surfaceTint: '#EDE6DA',
            density: 0.13,
            rotationJitter: 5.5,
            frame: 'galleryMat',
            frameMix: true,
            selectedFrames: ['galleryMat', 'polaroid', 'deckle', 'wood', 'stamp'],
            fastener: 'washiTape',
            fastenerMix: true,
            selectedFasteners: ['washiTape', 'scotchTape', 'corkPin', 'fineNail', 'brassPin', 'woodenPeg'],
          },
        };
      }
      if (preset === 'polaroidWall') {
        return {
          ...prev,
          overrides: {},
          photowall: {
            ...prev.photowall,
            mountMode: 'wall',
            surface: 'linen',
            surfaceTint: '#E6E0D3',
            density: 0.08,
            rotationJitter: 6.5,
            frame: 'polaroid',
            frameMix: false,
            selectedFrames: ['polaroid'],
            polaroidFormat: 'mini',
            polaroidCaption: true,
            showDateStamp: true,
            showCameraStamp: true,
            fastener: 'washiTape',
            fastenerMix: true,
            selectedFasteners: ['washiTape', 'scotchTape', 'corkPin', 'fineNail'],
          },
        };
      }
      return {
        ...prev,
        overrides: {},
        photowall: {
          ...prev.photowall,
          mountMode: 'twine',
          surface: 'warmFelt',
          surfaceTint: '#E9E2D4',
          density: 0.04,
          rotationJitter: 6.5,
          frame: 'polaroid',
          frameMix: false,
          selectedFrames: ['polaroid'],
          polaroidFormat: 'mini',
          polaroidCaption: true,
          showDateStamp: true,
          showCameraStamp: true,
          fastener: 'woodenPeg',
          fastenerMix: true,
          selectedFasteners: ['woodenPeg', 'clip'],
        },
      };
    });
    get().showToast(
      preset === 'scrapbook' ? '已切换：手账混搭照片墙' : preset === 'polaroidWall' ? '已切换：拍立得桌面散落' : '已切换：麻绳木夹垂挂串'
    );
  },

  applyMoodboardPreset: (presetId) => {
    const preset = CURATED_MOODBOARDS.find((m) => m.id === presetId);
    if (!preset) return;
    get().setDoc((prev) => {
      const patch = preset.apply(prev);
      const nextCanvas = { ...prev.canvas, ...(patch.canvas ?? {}) };
      const { logicalWidth, logicalHeight } = computeCanvasLogicalSize(nextCanvas.aspectWidth, nextCanvas.aspectHeight);
      return {
        ...prev,
        ...patch,
        canvas: { ...nextCanvas, logicalWidth, logicalHeight },
        canvasFrame: { ...prev.canvasFrame, ...(patch.canvasFrame ?? {}) },
        standard: { ...prev.standard, ...(patch.standard ?? {}) },
        photowall: { ...prev.photowall, ...(patch.photowall ?? {}) },
        atmosphere: { ...prev.atmosphere, ...(patch.atmosphere ?? {}) },
        film: { ...prev.film, ...(patch.film ?? {}) },
        zine: { ...prev.zine, ...(patch.zine ?? {}) },
        gallery: { ...prev.gallery, ...(patch.gallery ?? {}) },
        calendar: { ...prev.calendar, ...(patch.calendar ?? {}) },
        tone: { ...prev.tone, ...(patch.tone ?? {}) },
        slice: patch.slice
          ? { ...prev.slice, ...patch.slice }
          : { ...prev.slice, enabled: false, rows: 1, cols: 1, rowCuts: [], colCuts: [] },
        reservedOrder: undefined,
        overrides: retainCrops(prev),
      };
    });
    set({ selectedPhotoId: null, selectedStickerId: null, playingLiveIds: [] });
    get().showToast(`已应用策展方案：${preset.name}`);
  },

  commitHistory: (prevSnapshot) => {
    const { doc, past } = get();
    if (prevSnapshot === doc) return;
    if (past[past.length - 1] === prevSnapshot) return;
    set({ past: [...past.slice(-39), prevSnapshot], future: [] });
  },

  batchSetHero: (ids, hero) => {
    if (!ids.length) return;
    const setIds = new Set(ids);
    get().setDoc((prev) => {
      const next = hero
        ? Array.from(new Set([...prev.heroIds, ...ids]))
        : prev.heroIds.filter((id) => !setIds.has(id));
      return { ...prev, heroIds: next };
    });
    get().showToast(hero ? `已将 ${ids.length} 张设为主角` : `已取消 ${ids.length} 张的主角标记`);
  },

  batchSetHidden: (ids, hidden) => {
    if (!ids.length) return;
    const setIds = new Set(ids);
    get().setDoc((prev) => {
      const next = hidden
        ? Array.from(new Set([...prev.hiddenIds, ...ids]))
        : prev.hiddenIds.filter((id) => !setIds.has(id));
      return { ...prev, hiddenIds: next };
    });
    get().showToast(hidden ? `已隐藏 ${ids.length} 张照片` : `已恢复显示 ${ids.length} 张照片`);
  },

  setPreviewQuality: (q) => set({ previewQuality: q }),
  toggleTrueHdrPreview: () => set((s) => ({ trueHdrPreview: !s.trueHdrPreview })),
  toggleHdrPassthrough: () => set((s) => ({ hdrPassthrough: !s.hdrPassthrough })),

  setTonePreset: (presetId) => {
    get().setDoc((prev) => ({
      ...prev,
      tone: {
        ...prev.tone,
        preset: presetId,
        exposure: 0,
        contrast: 0,
        highlights: 0,
        shadows: 0,
        temperature: 0,
        tint: 0,
        saturation: 0,
        fade: 0,
      },
    }));
  },

  setSliceGrid: (rows, cols) => {
    const r = Math.max(1, Math.min(9, Math.round(rows)));
    const c = Math.max(1, Math.min(9, Math.round(cols)));
    get().setDoc((prev) => ({
      ...prev,
      slice: {
        ...prev.slice,
        enabled: r > 1 || c > 1,
        rows: r,
        cols: c,
        rowCuts: makeEqualCuts(r),
        colCuts: makeEqualCuts(c),
        showGuides: true,
      },
    }));
  },

  toggleFrameInPool: (frame) => {
    get().setDoc((prev) => {
      const cur = prev.photowall.selectedFrames?.length ? prev.photowall.selectedFrames : [prev.photowall.frame];
      const has = cur.includes(frame);
      if (has && cur.length === 1) return prev; // Keep at least 1 selected
      const next = has ? cur.filter((f) => f !== frame) : [...cur, frame];
      return {
        ...prev,
        photowall: {
          ...prev.photowall,
          selectedFrames: next,
          frame: next[0],
          frameMix: next.length > 1,
        },
      };
    });
  },

  toggleFastenerInPool: (fastener) => {
    get().setDoc((prev) => {
      const cur = prev.photowall.selectedFasteners?.length ? prev.photowall.selectedFasteners : [prev.photowall.fastener];
      const has = cur.includes(fastener);
      if (has && cur.length === 1) return prev;
      const next = has ? cur.filter((f) => f !== fastener) : [...cur, fastener];
      return {
        ...prev,
        photowall: {
          ...prev.photowall,
          selectedFasteners: next,
          fastener: next[0],
          fastenerMix: next.length > 1,
        },
      };
    });
  },

  toggleWashiColorInPool: (hex) => {
    get().setDoc((prev) => {
      const cur = prev.photowall.selectedWashiColors?.length ? prev.photowall.selectedWashiColors : [prev.photowall.fastenerColor];
      const has = cur.includes(hex);
      if (has && cur.length === 1) return prev;
      const next = has ? cur.filter((c) => c !== hex) : [...cur, hex];
      return {
        ...prev,
        photowall: {
          ...prev.photowall,
          selectedWashiColors: next,
          washiPalette: next,
          fastenerColor: next[0],
        },
      };
    });
  },

  undo: () => {
    const { past, future, doc, photos } = get();
    if (past.length === 0) return;
    const prev = past[past.length - 1];
    const { placed, decorations } = recompute(photos, prev);
    set({ doc: prev, placed, decorations, past: past.slice(0, -1), future: [doc, ...future.slice(0, 39)] });
  },

  redo: () => {
    const { past, future, doc, photos } = get();
    if (future.length === 0) return;
    const next = future[0];
    const { placed, decorations } = recompute(photos, next);
    set({ doc: next, placed, decorations, past: [...past, doc], future: future.slice(1) });
  },

  selectPhoto: (id) => set(id ? { selectedPhotoId: id, selectedStickerId: null } : { selectedPhotoId: null }),
  selectSticker: (id) => set(id ? { selectedStickerId: id, selectedPhotoId: null } : { selectedStickerId: null }),
  addSticker: (sticker) => {
    const id = `stk_${Date.now().toString(36)}_${Math.random().toString(36).slice(2, 6)}`;
    get().setDoc((prev) => {
      const existing = prev.stickers ?? [];
      const maxZ = existing.reduce((m, s) => Math.max(m, s.zIndex), 10);
      const next: CanvasSticker = { ...sticker, id, zIndex: maxZ + 1 };
      return { ...prev, stickers: [...existing, next] };
    }, true);
    set({ selectedStickerId: id, selectedPhotoId: null, interactionMode: 'edit' });
    return id;
  },
  updateSticker: (id, patch, pushHistory = true) => {
    get().setDoc((prev) => {
      const existing = prev.stickers ?? [];
      if (!existing.some((s) => s.id === id)) return prev;
      return {
        ...prev,
        stickers: existing.map((s) => (s.id === id ? { ...s, ...patch } : s)),
      };
    }, pushHistory);
  },
  deleteSticker: (id) => {
    get().setDoc((prev) => {
      const existing = prev.stickers ?? [];
      if (!existing.some((s) => s.id === id)) return prev;
      return { ...prev, stickers: existing.filter((s) => s.id !== id) };
    }, true);
    set((s) => (s.selectedStickerId === id ? { selectedStickerId: null } : {}));
  },
  duplicateSticker: (id) => {
    const cur = (get().doc.stickers ?? []).find((s) => s.id === id);
    if (!cur) return;
    const { id: _old, zIndex: _z, ...rest } = cur;
    get().addSticker({
      ...rest,
      x: Math.min(get().doc.canvas.logicalWidth - 80, rest.x + 80),
      y: Math.min(get().doc.canvas.logicalHeight - 80, rest.y + 80),
    });
  },
  bringStickerToFront: (id) => {
    const existing = get().doc.stickers ?? [];
    const maxZ = existing.reduce((m, s) => Math.max(m, s.zIndex), 10);
    get().updateSticker(id, { zIndex: maxZ + 1 }, true);
  },
  openLightbox: (id) => set({ lightboxPhotoId: id }),
  setInteractionMode: (mode) => {
    set({ interactionMode: mode });
    get().showToast(mode === 'pan' ? '已切换至浏览模式：拖拽画布平移，不会误碰照片' : '已切换至编辑模式：可直接拖拽调整照片');
  },
  requestFocusPhoto: (id) => set({ focusTargetPhotoId: id }),
  setLeftTab: (tab) => set({ leftTab: tab, leftOpen: true }),
  setRightTab: (tab) => set({ rightTab: tab, rightOpen: true }),
  toggleLeftPanel: () => set((s) => ({ leftOpen: !s.leftOpen })),
  toggleRightPanel: () => set((s) => ({ rightOpen: !s.rightOpen })),
  setExportModalOpen: (open) => set({ exportModalOpen: open }),
  setMomentsPreviewOpen: (open) => set({ momentsPreviewOpen: open }),

  toggleLivePreviewAll: () => {
    const next = !get().livePreviewAll;
    set({ livePreviewAll: next, playingLiveIds: [] });
    if (next) {
      // Trigger server hardware VideoToolbox pre-warm for first 16 live photos!
      const liveIds = get().placed
        .filter((p) => get().photoById[p.photoId]?.isLive && !p.hidden)
        .slice(0, 16)
        .map((p) => p.photoId);
      fetch('/api/photos/prewarm-live', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ ids: liveIds }),
      }).catch(() => {});
      get().showToast(`正在播放实况动态照片（最多 16 路并发）`);
    }
  },

  togglePlayLivePhoto: (id) => {
    set((s) => {
      const exists = s.playingLiveIds.includes(id);
      return {
        playingLiveIds: exists ? s.playingLiveIds.filter((x) => x !== id) : [...s.playingLiveIds.slice(-11), id],
      };
    });
  },

  toggleHero: (photoId) => {
    get().setDoc((prev) => {
      const has = prev.heroIds.includes(photoId);
      return { ...prev, heroIds: has ? prev.heroIds.filter((x) => x !== photoId) : [...prev.heroIds, photoId] };
    });
  },

  toggleHidden: (photoId) => {
    get().setDoc((prev) => {
      const has = prev.hiddenIds.includes(photoId);
      return { ...prev, hiddenIds: has ? prev.hiddenIds.filter((x) => x !== photoId) : [...prev.hiddenIds, photoId] };
    });
  },

  updatePhotoOverride: (photoId, patch, pushHistory = true) => {
    get().setDoc((prev) => ({
      ...prev,
      overrides: {
        ...prev.overrides,
        [photoId]: { ...(prev.overrides[photoId] ?? {}), ...patch },
      },
    }), pushHistory);
  },

  resetPhotoOverride: (photoId) => {
    get().setDoc((prev) => {
      const next = { ...prev.overrides };
      delete next[photoId];
      return { ...prev, overrides: next };
    });
  },

  bringToFront: (photoId) => {
    const maxZ = get().placed.reduce((m, p) => Math.max(m, p.zIndex), 10);
    get().updatePhotoOverride(photoId, { zIndex: maxZ + 1 });
  },

  sendToBack: (photoId) => {
    const minZ = get().placed.reduce((m, p) => Math.min(m, p.zIndex), 10);
    get().updatePhotoOverride(photoId, { zIndex: Math.max(1, minZ - 1) });
  },

  swapSlots: (photoIdA, photoIdB) => {
    if (photoIdA === photoIdB) return;
    get().setDoc((prev) => {
      const {placed,decorations}=get();
      if(hasReservedLayout(prev,placed.length,decorations)){
        const order=[...placed].sort((a,b)=>(a.slotIndex??0)-(b.slotIndex??0)).map(p=>p.photoId);
        const a=order.indexOf(photoIdA),b=order.indexOf(photoIdB);
        if(a<0||b<0)return prev;
        [order[a],order[b]]=[order[b],order[a]];
        return {...prev,reservedOrder:order};
      }
      const baseOrder = prev.photoOrder.length > 0 ? [...prev.photoOrder] : get().photos.map((p) => p.id);
      if (!baseOrder.includes(photoIdA)) baseOrder.push(photoIdA);
      if (!baseOrder.includes(photoIdB)) baseOrder.push(photoIdB);
      const ia = baseOrder.indexOf(photoIdA);
      const ib = baseOrder.indexOf(photoIdB);
      if (ia < 0 || ib < 0) return prev;
      [baseOrder[ia], baseOrder[ib]] = [baseOrder[ib], baseOrder[ia]];
      return { ...prev, photoOrder: baseOrder };
    });
  },

  loadDocumentObject: async (nextDoc: CollageDocument) => {
    const raw = nextDoc as any;
    if (nextDoc.folderPath && nextDoc.folderPath !== get().doc.folderPath) {
      await get().loadFolder(nextDoc.folderPath);
    }
    const { photos } = get();
    const def = createDefaultDocument(nextDoc.folderPath);

    let styleId: CollageStyleId = raw.styleId || def.styleId;
    let arrangement: ArrangementMode = raw.arrangement || def.arrangement;
    const photowall = { ...def.photowall, ...(raw.photowall || {}) };
    const standard = { ...def.standard, ...(raw.standard || {}) };

    // Migrate legacy v1/v2 merged templates transparently
    if (raw.styleId === 'polaroid') {
      styleId = 'photowall';
      const leg = raw.polaroid || {};
      photowall.mountMode = leg.garlandTwine ? 'twine' : 'wall';
      photowall.frame = 'polaroid';
      photowall.frameMix = false;
      photowall.selectedFrames = ['polaroid'];
      if (leg.format) photowall.polaroidFormat = leg.format;
      if (typeof leg.showDateStamp === 'boolean') photowall.showDateStamp = leg.showDateStamp;
      if (typeof leg.showCameraStamp === 'boolean') photowall.showCameraStamp = leg.showCameraStamp;
    } else if (raw.styleId === 'postcard') {
      styleId = 'photowall';
      photowall.mountMode = 'wall';
      photowall.frame = 'postcard';
      photowall.frameMix = false;
      photowall.selectedFrames = ['postcard'];
    } else if (raw.styleId === 'chromatic') {
      styleId = 'standard';
      const leg = raw.chromatic || {};
      arrangement =
        leg.sortBy === 'season' ? 'seasonsClockwise'
        : leg.sortBy === 'radial' ? 'colorRadial'
        : leg.sortBy === 'lightness' ? 'colorGradientDiag'
        : 'colorClockwise';
      if (typeof leg.gap === 'number') standard.gap = leg.gap;
      if (typeof leg.padding === 'number') standard.padding = leg.padding;
      if (leg.tileShape) standard.tileShape = leg.tileShape;
    }

    const merged: CollageDocument = {
      ...def,
      ...nextDoc,
      version: 3,
      styleId,
      arrangement,
      canvas: { ...def.canvas, ...nextDoc.canvas },
      canvasFrame: { ...def.canvasFrame, ...(raw.canvasFrame || {}) },
      photowall,
      standard,
      atmosphere: { ...def.atmosphere, ...(raw.atmosphere || {}) },
      film: { ...def.film, ...nextDoc.film },
      zine: { ...def.zine, ...nextDoc.zine },
      postcard: { ...def.postcard, ...(raw.postcard || {}) },
      gallery: { ...def.gallery, ...(raw.gallery || {}) },
      calendar: { ...def.calendar, ...(raw.calendar || {}) },
      stickers: Array.isArray(raw.stickers) ? raw.stickers : [],
      tone: { ...def.tone, ...nextDoc.tone },
      stamp: { ...def.stamp, ...nextDoc.stamp },
      slice: { ...def.slice, ...nextDoc.slice },
    };
    const { placed, decorations } = recompute(photos, merged);
    set({ doc: merged, placed, decorations, past: [], future: [], selectedPhotoId: null, selectedStickerId: null });
  },
}));

// Crops belong to the source, independent of the current arrangement.
export function retainCrops(doc:CollageDocument):CollageDocument['overrides']{
  const kept:CollageDocument['overrides']={};
  for(const [id,{cropX,cropY,cropZoom}] of Object.entries(doc.overrides))
    if(cropX||cropY||(cropZoom??1)>1)kept[id]={cropX,cropY,cropZoom};
  return kept;
}

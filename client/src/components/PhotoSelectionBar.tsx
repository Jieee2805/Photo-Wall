import React from 'react';
import {
  Star,
  ArrowUpToLine,
  ArrowDownToLine,
  Play,
  Square,
  RotateCcw,
  RotateCw,
  SlidersHorizontal,
  EyeOff,
  Maximize2,
  X,
} from 'lucide-react';
import { FASTENER_PRESETS, FRAME_PRESETS } from '@shared/palettes';
import { isFreeformStyle } from '@shared/types';
import { useStudioStore } from '../store/useStudioStore';

export const PhotoSelectionBar: React.FC = () => {
  const selectedPhotoId = useStudioStore((s) => s.selectedPhotoId);
  const doc = useStudioStore((s) => s.doc);
  const placed = useStudioStore((s) => s.placed);
  const photoById = useStudioStore((s) => s.photoById);
  const playingLiveIds = useStudioStore((s) => s.playingLiveIds);

  const selectPhoto = useStudioStore((s) => s.selectPhoto);
  const openLightbox = useStudioStore((s) => s.openLightbox);
  const setRightTab = useStudioStore((s) => s.setRightTab);
  const toggleHero = useStudioStore((s) => s.toggleHero);
  const toggleHidden = useStudioStore((s) => s.toggleHidden);
  const bringToFront = useStudioStore((s) => s.bringToFront);
  const sendToBack = useStudioStore((s) => s.sendToBack);
  const updatePhotoOverride = useStudioStore((s) => s.updatePhotoOverride);
  const resetPhotoOverride = useStudioStore((s) => s.resetPhotoOverride);
  const togglePlayLivePhoto = useStudioStore((s) => s.togglePlayLivePhoto);

  if (!selectedPhotoId) return null;
  const asset = photoById[selectedPhotoId];
  const item = placed.find((p) => p.photoId === selectedPhotoId);
  if (!asset || !item) return null;

  const isHero = doc.heroIds.includes(selectedPhotoId);
  const isPlaying = playingLiveIds.includes(selectedPhotoId);
  const freeform = isFreeformStyle(doc.styleId);
  const curFrame = item.frameOverride ?? doc.photowall.frame;
  const curFastener = item.fastenerOverride ?? doc.photowall.fastener;

  return (
    <div
      className="absolute top-3 left-1/2 -translate-x-1/2 z-20 flex items-center flex-nowrap gap-1 px-2.5 py-1.5 rounded-xl max-w-[calc(100%-24px)] overflow-x-auto whitespace-nowrap"
      style={{
        background: 'rgba(252,251,248,0.95)',
        border: '1px solid rgba(43,40,37,0.14)',
        boxShadow: '0 8px 28px rgba(43,40,37,0.12)',
        backdropFilter: 'blur(12px)',
      }}
    >
      <div className="flex items-center gap-1.5 pr-1.5 shrink-0" style={{ borderRight: '1px solid var(--hairline)' }}>
        <img
          src={`/api/photos/${encodeURIComponent(asset.id)}/thumb?size=320`}
          alt={asset.fileName}
          className="w-6 h-6 rounded object-cover shrink-0"
        />
        <div className="leading-tight hidden lg:block">
          <div className="text-[11px] font-medium max-w-[96px] truncate">{asset.fileName}</div>
          <div className="text-[10px] tabular" style={{ color: 'var(--ink-muted)' }}>
            {asset.width}×{asset.height}
            {asset.isHDR ? ` · HDR ${asset.headroom.toFixed(1)}×` : ''}
          </div>
        </div>
      </div>

      <button
        className="y-btn y-btn-ghost h-[26px] px-2 shrink-0 whitespace-nowrap"
        onClick={() => openLightbox(selectedPhotoId)}
        title="全屏查看原生 HDR Gain Map 与实况视频（也可双击照片）"
      >
        <Maximize2 className="w-3.5 h-3.5 shrink-0" />
        <span className="text-[11px]">查看原图/HDR</span>
      </button>

      <button
        className="y-btn y-btn-ghost h-[26px] px-2 shrink-0 whitespace-nowrap"
        onClick={() => setRightTab('tone')}
        title="在右侧调色栏精修单张裁切与色调（编辑模式按住 Option 拖拽照片可直接调整取景）"
      >
        <SlidersHorizontal className="w-3.5 h-3.5 shrink-0" />
        <span className="text-[11px]">裁切/调色</span>
      </button>

      <button
        className={`y-btn h-[26px] px-1.5 shrink-0 whitespace-nowrap ${isHero ? 'y-btn-active' : 'y-btn-ghost'}`}
        onClick={() => toggleHero(selectedPhotoId)}
        title="设为视觉主角照片（更大尺寸/杂志大跨页）"
      >
        <Star className={`w-3.5 h-3.5 shrink-0 ${isHero ? 'fill-current' : ''}`} />
      </button>

      {asset.isLive && (
        <button
          className={`y-btn h-[26px] px-2 shrink-0 whitespace-nowrap ${isPlaying ? 'y-btn-active' : 'y-btn-ghost'}`}
          onClick={() => togglePlayLivePhoto(selectedPhotoId)}
          title="在此照片框内播放实况视频"
          style={isPlaying ? { background: 'var(--accent-persimmon-soft)', color: '#8F492C', borderColor: 'rgba(184,107,75,0.34)' } : undefined}
        >
          {isPlaying ? <Square className="w-3 h-3 fill-current shrink-0" /> : <Play className="w-3.5 h-3.5 shrink-0" />}
          <span className="text-[11px]">{isPlaying ? '停止' : '实况'}</span>
        </button>
      )}

      {freeform && (
        <>
          <button
            className="y-btn y-btn-ghost w-[26px] h-[26px] p-0 shrink-0"
            onClick={() => updatePhotoOverride(selectedPhotoId, { rotation: Math.round((item.rotation - 3) * 10) / 10 })}
            title="逆时针旋转 3°"
          >
            <RotateCcw className="w-3 h-3" />
          </button>
          <button
            className="y-btn y-btn-ghost w-[26px] h-[26px] p-0 shrink-0"
            onClick={() => updatePhotoOverride(selectedPhotoId, { rotation: Math.round((item.rotation + 3) * 10) / 10 })}
            title="顺时针旋转 3°"
          >
            <RotateCw className="w-3 h-3" />
          </button>
          <button
            className="y-btn y-btn-ghost w-[26px] h-[26px] p-0 shrink-0"
            onClick={() => bringToFront(selectedPhotoId)}
            title="置于顶层"
          >
            <ArrowUpToLine className="w-3.5 h-3.5" />
          </button>
          <button
            className="y-btn y-btn-ghost w-[26px] h-[26px] p-0 shrink-0"
            onClick={() => sendToBack(selectedPhotoId)}
            title="置于底层"
          >
            <ArrowDownToLine className="w-3.5 h-3.5" />
          </button>

          {doc.styleId === 'photowall' && (
            <>
              <select
                value={curFrame}
                onChange={(e) => updatePhotoOverride(selectedPhotoId, { frameOverride: e.target.value as any })}
                className="h-[26px] rounded-md text-[11px] px-1 outline-none shrink-0"
                style={{ background: 'var(--paper-subtle)', border: '1px solid var(--hairline-strong)' }}
                title="单独更换此照片的相框"
              >
                {FRAME_PRESETS.map((f) => (
                  <option key={f.id} value={f.id}>{f.label}</option>
                ))}
              </select>
              <select
                value={curFastener}
                onChange={(e) => updatePhotoOverride(selectedPhotoId, { fastenerOverride: e.target.value as any })}
                className="h-[26px] rounded-md text-[11px] px-1 outline-none shrink-0"
                style={{ background: 'var(--paper-subtle)', border: '1px solid var(--hairline-strong)' }}
                title="单独更换此照片的固定物"
              >
                {FASTENER_PRESETS.map((f) => (
                  <option key={f.id} value={f.id}>{f.label}</option>
                ))}
              </select>
            </>
          )}
        </>
      )}

      <button
        className="y-btn y-btn-ghost w-[26px] h-[26px] p-0 shrink-0"
        onClick={() => resetPhotoOverride(selectedPhotoId)}
        title="重置此照片手动调整"
      >
        <RotateCcw className="w-3.5 h-3.5" />
      </button>
      <button
        className="y-btn y-btn-ghost w-[26px] h-[26px] p-0 shrink-0"
        onClick={() => {
          toggleHidden(selectedPhotoId);
          selectPhoto(null);
        }}
        title="从画布隐藏此照片"
      >
        <EyeOff className="w-3.5 h-3.5" />
      </button>
      <button
        className="y-btn y-btn-ghost w-[26px] h-[26px] p-0 shrink-0"
        onClick={() => selectPhoto(null)}
        title="取消选中"
      >
        <X className="w-3.5 h-3.5" />
      </button>
    </div>
  );
};

import React, { useEffect, useMemo, useState } from 'react';
import { X, Sparkles, Play, Square, Camera, Calendar, MapPin, ChevronLeft, ChevronRight } from 'lucide-react';
import { useStudioStore } from '../store/useStudioStore';

type LightboxViewMode = 'hdr1280' | 'hdrOrig' | 'sdr';

export const PhotoLightboxModal: React.FC = () => {
  const lightboxPhotoId = useStudioStore((s) => s.lightboxPhotoId);
  const photos = useStudioStore((s) => s.photos);
  const photoById = useStudioStore((s) => s.photoById);
  const openLightbox = useStudioStore((s) => s.openLightbox);

  const [viewMode, setViewMode] = useState<LightboxViewMode>('hdr1280');
  const [playVideo, setPlayVideo] = useState(true);

  const currentIndex = useMemo(
    () => (lightboxPhotoId ? photos.findIndex((p) => p.id === lightboxPhotoId) : -1),
    [photos, lightboxPhotoId]
  );

  // Reset video autoplay flag cleanly when switching photos
  useEffect(() => {
    setPlayVideo(true);
  }, [lightboxPhotoId]);

  // Keyboard navigation: Escape closes, Left/Right steps through photo library
  useEffect(() => {
    if (!lightboxPhotoId) return;
    const onKeyDown = (e: KeyboardEvent) => {
      if (e.key === 'Escape') {
        e.preventDefault();
        openLightbox(null);
      } else if (e.key === 'ArrowLeft' && photos.length > 1 && currentIndex >= 0) {
        e.preventDefault();
        const nextIdx = (currentIndex - 1 + photos.length) % photos.length;
        openLightbox(photos[nextIdx].id);
      } else if (e.key === 'ArrowRight' && photos.length > 1 && currentIndex >= 0) {
        e.preventDefault();
        const nextIdx = (currentIndex + 1) % photos.length;
        openLightbox(photos[nextIdx].id);
      }
    };
    window.addEventListener('keydown', onKeyDown);
    return () => window.removeEventListener('keydown', onKeyDown);
  }, [lightboxPhotoId, photos, currentIndex, openLightbox]);

  if (!lightboxPhotoId) return null;
  const asset = photoById[lightboxPhotoId];
  if (!asset) return null;

  const isHDRMode = viewMode !== 'sdr' && asset.isHDR;
  const aspect = Math.max(0.25, Math.min(4, asset.aspect || (asset.width / Math.max(1, asset.height)) || 4 / 3));
  const imgSrc =
    viewMode === 'hdrOrig'
      ? `/api/photos/${encodeURIComponent(asset.id)}/original`
      : viewMode === 'hdr1280' && asset.isHDR
      ? `/api/photos/${encodeURIComponent(asset.id)}/thumb?size=1280&hdr=1`
      : `/api/photos/${encodeURIComponent(asset.id)}/thumb?size=1280`;

  const videoSrc = `/api/photos/${encodeURIComponent(asset.id)}/video`;

  const goPrev = () => {
    if (photos.length <= 1 || currentIndex < 0) return;
    openLightbox(photos[(currentIndex - 1 + photos.length) % photos.length].id);
  };
  const goNext = () => {
    if (photos.length <= 1 || currentIndex < 0) return;
    openLightbox(photos[(currentIndex + 1) % photos.length].id);
  };

  return (
    <div
      className="y-backdrop fixed inset-0 z-50 flex items-center justify-center p-6"
      style={{ background: 'rgba(24,22,20,0.90)', backdropFilter: 'blur(12px)' }}
      onClick={() => openLightbox(null)}
    >
      {/* Left/Right Navigation */}
      {photos.length > 1 && (
        <>
          <button
            type="button"
            onClick={(e) => { e.stopPropagation(); goPrev(); }}
            className="absolute left-5 top-1/2 -translate-y-1/2 w-10 h-10 rounded-full flex items-center justify-center cursor-pointer transition-colors hover:bg-[rgba(255,255,255,0.2)]"
            style={{ background: 'rgba(255,255,255,0.10)', color: '#FAF7F0' }}
            title="上一张 (←)"
          >
            <ChevronLeft className="w-5 h-5" />
          </button>
          <button
            type="button"
            onClick={(e) => { e.stopPropagation(); goNext(); }}
            className="absolute right-5 top-1/2 -translate-y-1/2 w-10 h-10 rounded-full flex items-center justify-center cursor-pointer transition-colors hover:bg-[rgba(255,255,255,0.2)]"
            style={{ background: 'rgba(255,255,255,0.10)', color: '#FAF7F0' }}
            title="下一张 (→)"
          >
            <ChevronRight className="w-5 h-5" />
          </button>
        </>
      )}

      <div
        className="y-modal-panel relative max-w-[92vw] max-h-[90vh] flex flex-col items-center gap-3"
        style={{ width: `min(88vw, max(680px, calc(74vh * ${aspect.toFixed(4)})))` }}
        onClick={(e) => e.stopPropagation()}
      >
        {/* Top bar */}
        <div className="w-full flex flex-wrap items-center justify-between gap-2 text-[#F6F2EA]">
          <div className="flex items-center gap-2 min-w-0">
            <span className="text-[14px] font-medium truncate">{asset.fileName}</span>
            {currentIndex >= 0 && (
              <span className="text-[11px] tabular opacity-60 shrink-0">
                {currentIndex + 1} / {photos.length}
              </span>
            )}
            {asset.isHDR && (
              <span className="px-2 py-0.5 rounded-full text-[10.5px] font-medium tabular shrink-0" style={{ background: 'rgba(169,134,71,0.28)', color: '#F3D999', border: '1px solid rgba(243,217,153,0.35)' }}>
                <Sparkles className="w-3 h-3 inline mr-1 -mt-0.5" />
                HDR {asset.headroom.toFixed(1)}×
              </span>
            )}
            {asset.isLive && (
              <span className="px-2 py-0.5 rounded-full text-[10.5px] font-medium shrink-0" style={{ background: 'rgba(184,107,75,0.34)', color: '#FFD8C7', border: '1px solid rgba(255,216,199,0.35)' }}>
                LIVE 实况
              </span>
            )}
          </div>

          <div className="flex items-center gap-2 shrink-0">
            {/* 3-Way HDR / Original / SDR Toggle */}
            <div className="flex items-center p-0.5 rounded-full" style={{ background: 'rgba(255,255,255,0.12)', border: '1px solid rgba(255,255,255,0.18)' }}>
              {(
                [
                  ['hdr1280', asset.isHDR ? '1280 HDR' : '1280'],
                  ['hdrOrig', asset.isHDR ? '原图 HDR' : '原图'],
                  ['sdr', 'SDR 基准'],
                ] as const
              ).map(([m, label]) => (
                <button
                  key={m}
                  type="button"
                  onClick={() => { setPlayVideo(false); setViewMode(m); }}
                  className="px-2.5 h-[24px] rounded-full text-[10.5px] font-medium cursor-pointer transition-colors"
                  style={{
                    background: viewMode === m ? (m === 'sdr' ? 'rgba(255,255,255,0.24)' : 'rgba(243,217,153,0.30)') : 'transparent',
                    color: viewMode === m ? '#FAF7F0' : 'rgba(246,242,234,0.72)',
                  }}
                >
                  {label}
                </button>
              ))}
            </div>
            {asset.isLive && (
              <button
                type="button"
                className="y-btn h-[28px] px-3 text-[11px] rounded-full"
                style={{
                  background: playVideo ? 'rgba(184,107,75,0.42)' : 'rgba(255,255,255,0.12)',
                  color: '#FAF7F0',
                  border: '1px solid rgba(255,255,255,0.24)',
                }}
                onClick={() => setPlayVideo((v) => !v)}
              >
                {playVideo ? <Square className="w-3 h-3 fill-current" /> : <Play className="w-3 h-3 fill-current" />}
                {playVideo ? '显示静态 HDR' : '播放实况'}
              </button>
            )}
            <button
              type="button"
              className="y-btn w-8 h-8 p-0 rounded-full"
              style={{ background: 'rgba(255,255,255,0.14)', color: '#FAF7F0' }}
              onClick={() => openLightbox(null)}
              title="关闭 (Esc)"
            >
              <X className="w-4 h-4" />
            </button>
          </div>
        </div>

        {/* Media Display (dynamic-range-limit: no-limit + ZERO CSS filter for REAL XDR HDR glow!) */}
        <div
          className="relative rounded-xl overflow-hidden flex items-center justify-center"
          style={{
            background: '#161513',
            boxShadow: '0 24px 72px rgba(0,0,0,0.45)',
            width: `min(86vw, calc(74vh * ${aspect.toFixed(4)}))`,
            height: `min(74vh, calc(86vw / ${aspect.toFixed(4)}))`,
          }}
        >
          {asset.isLive && playVideo ? (
            <video
              src={videoSrc}
              autoPlay
              loop
              muted
              controls
              playsInline
              className="w-full h-full object-contain block"
            />
          ) : (
            <img
              key={imgSrc}
              src={imgSrc}
              alt={asset.fileName}
              className="w-full h-full object-contain block"
              style={{
                ['dynamicRangeLimit' as any]: isHDRMode ? 'no-limit' : 'standard',
              }}
            />
          )}
        </div>

        {/* EXIF Metadata Strip */}
        <div className="flex flex-wrap items-center justify-center gap-4 text-[11.5px] tabular" style={{ color: 'rgba(246,242,234,0.78)' }}>
          <span>{asset.width} × {asset.height} px</span>
          {asset.cameraModel && (
            <span className="inline-flex items-center gap-1">
              <Camera className="w-3.5 h-3.5 opacity-70" />
              {asset.cameraModel}
            </span>
          )}
          {(asset.focalLength || asset.aperture || asset.shutterSpeed || asset.iso) && (
            <span>
              {[asset.focalLength, asset.aperture, asset.shutterSpeed, asset.iso ? `ISO ${asset.iso}` : ''].filter(Boolean).join(' · ')}
            </span>
          )}
          {asset.dateTaken && (
            <span className="inline-flex items-center gap-1">
              <Calendar className="w-3.5 h-3.5 opacity-70" />
              {asset.dateTaken.slice(0, 16).replace(/:/g, '.')}
            </span>
          )}
          {asset.gps && (
            <span className="inline-flex items-center gap-1">
              <MapPin className="w-3.5 h-3.5 opacity-70" />
              {asset.gps.lat.toFixed(3)}°, {asset.gps.lng.toFixed(3)}°
            </span>
          )}
        </div>
      </div>
    </div>
  );
};

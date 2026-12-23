import React, { useEffect, useMemo, useState } from 'react';
import { X, Download, ChevronLeft, ChevronRight, Smartphone } from 'lucide-react';
import { computeExportDimensions } from '@shared/layoutEngine';
import { computeSlices } from '@shared/slicing';
import { renderForegroundChromeCanvas, renderUnderlayCanvas } from '../canvas/renderCollage';
import { useStudioStore } from '../store/useStudioStore';

export const MomentsPreviewModal: React.FC = () => {
  const open = useStudioStore((s) => s.momentsPreviewOpen);
  const setOpen = useStudioStore((s) => s.setMomentsPreviewOpen);
  const setExportModalOpen = useStudioStore((s) => s.setExportModalOpen);
  const doc = useStudioStore((s) => s.doc);
  const placed = useStudioStore((s) => s.placed);
  const decorations = useStudioStore((s) => s.decorations);
  const photoById = useStudioStore((s) => s.photoById);

  const [tiles, setTiles] = useState<string[]>([]);
  const [inspectIdx, setInspectIdx] = useState<number | null>(null);

  const dims = useMemo(() => computeExportDimensions(doc, placed), [doc, placed]);
  const slices = useMemo(() => {
    const cfg = doc.slice.enabled ? doc.slice : { ...doc.slice, enabled: true, rows: 3, cols: 3, rowCuts: [1 / 3, 2 / 3], colCuts: [1 / 3, 2 / 3] };
    return computeSlices(dims.canvasWidthPx, dims.canvasHeightPx, cfg);
  }, [dims.canvasWidthPx, dims.canvasHeightPx, doc.slice]);

  const rows = doc.slice.enabled ? doc.slice.rows : 3;
  const cols = doc.slice.enabled ? doc.slice.cols : 3;

  useEffect(() => {
    if (!open) {
      setInspectIdx(null);
      return;
    }
    const W = doc.canvas.logicalWidth;
    const H = doc.canvas.logicalHeight;
    const maxEdge = 1260;
    const scale = Math.min(1, maxEdge / Math.max(W, H));
    const cw = Math.max(1, Math.round(W * scale));
    const ch = Math.max(1, Math.round(H * scale));

    const comp = document.createElement('canvas');
    comp.width = cw;
    comp.height = ch;
    const ctx = comp.getContext('2d');
    if (!ctx) return;

    const u = document.createElement('canvas');
    u.width = cw;
    u.height = ch;
    const uctx = u.getContext('2d');
    if (uctx) {
      renderUnderlayCanvas(uctx, doc, placed, decorations, photoById, scale, {
        drawPhotos: true,
        wantHiRes: false,
      });
      ctx.drawImage(u, 0, 0);
    }

    const c = document.createElement('canvas');
    c.width = cw;
    c.height = ch;
    const cctx = c.getContext('2d');
    if (cctx) {
      renderForegroundChromeCanvas(cctx, doc, placed, decorations, photoById, scale);
      ctx.drawImage(c, 0, 0);
    }

    const sx = cw / Math.max(1, dims.canvasWidthPx);
    const sy = ch / Math.max(1, dims.canvasHeightPx);
    const urls: string[] = [];
    for (const s of slices) {
      const rx = Math.max(0, Math.round(s.x * sx));
      const ry = Math.max(0, Math.round(s.y * sy));
      const rw = Math.max(1, Math.min(cw - rx, Math.round(s.width * sx)));
      const rh = Math.max(1, Math.min(ch - ry, Math.round(s.height * sy)));
      const tc = document.createElement('canvas');
      tc.width = rw;
      tc.height = rh;
      const tctx = tc.getContext('2d');
      if (tctx) tctx.drawImage(comp, rx, ry, rw, rh, 0, 0, rw, rh);
      urls.push(tc.toDataURL('image/jpeg', 0.88));
    }
    setTiles(urls);
  }, [open, doc, placed, decorations, photoById, dims.canvasWidthPx, dims.canvasHeightPx, slices]);

  useEffect(() => {
    if (!open) return;
    const onKey = (e: KeyboardEvent) => {
      if (e.key === 'Escape') {
        if (inspectIdx !== null) setInspectIdx(null);
        else setOpen(false);
      } else if (inspectIdx !== null && e.key === 'ArrowLeft') {
        setInspectIdx((i) => (i === null ? null : (i - 1 + tiles.length) % tiles.length));
      } else if (inspectIdx !== null && e.key === 'ArrowRight') {
        setInspectIdx((i) => (i === null ? null : (i + 1) % tiles.length));
      }
    };
    window.addEventListener('keydown', onKey);
    return () => window.removeEventListener('keydown', onKey);
  }, [open, inspectIdx, tiles.length, setOpen]);

  if (!open) return null;

  return (
    <div
      className="y-backdrop fixed inset-0 z-50 flex items-center justify-center p-4"
      style={{ background: 'rgba(32,29,25,0.52)', backdropFilter: 'blur(8px)' }}
      onClick={() => setOpen(false)}
    >
      <div
        className="y-modal-panel w-full max-w-[460px] max-h-[90vh] rounded-2xl overflow-hidden flex flex-col"
        style={{
          background: 'var(--paper-surface)',
          border: '1px solid var(--hairline-strong)',
          boxShadow: '0 24px 64px rgba(24,20,16,0.28)',
        }}
        onClick={(e) => e.stopPropagation()}
      >
        {/* Header */}
        <div className="px-4 py-3 flex items-center justify-between" style={{ borderBottom: '1px solid var(--hairline)' }}>
          <div className="flex items-center gap-2">
            <Smartphone className="w-4 h-4" style={{ color: 'var(--accent-indigo)' }} />
            <div>
              <div className="text-[13.5px] font-medium">朋友圈九宫格实景模拟</div>
              <div className="text-[10.5px] tabular" style={{ color: 'var(--ink-muted)' }}>
                {rows} × {cols} 切片 · 点击任意格放大检查切缝
              </div>
            </div>
          </div>
          <button className="y-btn y-btn-ghost w-7 h-7 p-0 rounded-full" onClick={() => setOpen(false)}>
            <X className="w-4 h-4" />
          </button>
        </div>

        {/* Simulated mobile Moments feed card */}
        <div className="flex-1 overflow-y-auto p-5 bg-[#FFFFFF]">
          <div className="flex items-start gap-3">
            <div className="w-10 h-10 rounded-md shrink-0 flex items-center justify-center font-serif-jp text-[16px]" style={{ background: '#4A6274', color: '#FAF8F3' }}>
              余
            </div>
            <div className="flex-1 min-w-0 space-y-2.5">
              <div className="text-[14px] font-medium" style={{ color: '#576B95' }}>
                余白 · YOHAKU
              </div>
              <p className="text-[13.5px] leading-relaxed text-[#181818]">
                {doc.stamp.title || doc.name || '2026 年度旅行拾光'}，把这一年的光影拼成一张大画幅。
              </p>

              {/* Moments grid with authentic white 4px seam spacing */}
              <div
                className="grid gap-[4px]"
                style={{ gridTemplateColumns: `repeat(${cols}, minmax(0, 1fr))` }}
              >
                {tiles.map((url, idx) => (
                  <button
                    key={idx}
                    type="button"
                    onClick={() => setInspectIdx(idx)}
                    className="group relative aspect-square overflow-hidden cursor-zoom-in bg-[#EFECE6]"
                    title={`查看切片 ${String(idx + 1).padStart(2, '0')}`}
                  >
                    <img src={url} alt={`切片 ${idx + 1}`} className="w-full h-full object-cover" />
                    <span className="absolute bottom-1 right-1 px-1 rounded text-[9px] tabular opacity-0 group-hover:opacity-100 transition-opacity bg-black/55 text-white">
                      {String(idx + 1).padStart(2, '0')}
                    </span>
                  </button>
                ))}
              </div>

              <div className="flex items-center justify-between pt-1 text-[11px] text-[#9A9A9A]">
                <span>刚刚 · 实况 HDR</span>
                <span className="px-2 py-0.5 rounded bg-[#F7F7F7] text-[#576B95]">••</span>
              </div>
            </div>
          </div>
        </div>

        {/* Footer */}
        <div className="px-4 py-3 flex items-center justify-between" style={{ borderTop: '1px solid var(--hairline)', background: 'var(--paper-subtle)' }}>
          <span className="text-[10.5px]" style={{ color: 'var(--ink-muted)' }}>
            模拟白底灰缝预览（缩略合成）
          </span>
          <div className="flex gap-2">
            <button className="y-btn y-btn-subtle h-[30px] px-3" onClick={() => setOpen(false)}>
              返回微调
            </button>
            <button
              className="y-btn y-btn-primary h-[30px] px-3.5"
              onClick={() => {
                setOpen(false);
                setExportModalOpen(true);
              }}
            >
              <Download className="w-3.5 h-3.5" />
              前往导出
            </button>
          </div>
        </div>
      </div>

      {/* Single-slice zoom inspection */}
      {inspectIdx !== null && tiles[inspectIdx] && (
        <div
          className="fixed inset-0 z-60 flex items-center justify-center p-6 bg-black/82"
          onClick={(e) => {
            e.stopPropagation();
            setInspectIdx(null);
          }}
        >
          <button
            className="absolute left-5 top-1/2 -translate-y-1/2 w-10 h-10 rounded-full flex items-center justify-center bg-white/15 text-white cursor-pointer"
            onClick={(e) => {
              e.stopPropagation();
              setInspectIdx((inspectIdx - 1 + tiles.length) % tiles.length);
            }}
          >
            <ChevronLeft className="w-5 h-5" />
          </button>
          <div className="flex flex-col items-center gap-3" onClick={(e) => e.stopPropagation()}>
            <div className="text-white text-[13px] tabular">
              切片 {String(inspectIdx + 1).padStart(2, '0')} / {tiles.length}（{slices[inspectIdx]?.width.toLocaleString()} × {slices[inspectIdx]?.height.toLocaleString()} px）
            </div>
            <img src={tiles[inspectIdx]} alt="" className="max-w-[82vw] max-h-[76vh] rounded-md shadow-2xl" />
          </div>
          <button
            className="absolute right-5 top-1/2 -translate-y-1/2 w-10 h-10 rounded-full flex items-center justify-center bg-white/15 text-white cursor-pointer"
            onClick={(e) => {
              e.stopPropagation();
              setInspectIdx((inspectIdx + 1) % tiles.length);
            }}
          >
            <ChevronRight className="w-5 h-5" />
          </button>
        </div>
      )}
    </div>
  );
};

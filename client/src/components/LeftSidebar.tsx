import React, { useMemo, useRef, useState } from 'react';
import { Star, Eye, EyeOff, Layers, Images, Maximize2, CheckSquare, Square } from 'lucide-react';
import { STYLE_LIST } from '@shared/palettes';
import type { CollageStyleId } from '@shared/types';
import { useStudioStore } from '../store/useStudioStore';

// Illustrative contact sheets use a few local thumbnails, never original-size decodes.
const StyleMiniGraphic = React.memo(function StyleMiniGraphic({ id, sources }: {
  id: CollageStyleId; sources: string[];
}) {
  const count = { photowall: 3, standard: 5, gallery: 2, film: 4, postcard: 2, zine: 3, calendar: 6 }[id];
  return (
    <span className={`contact-sheet preview-${id}`} aria-hidden="true">
      {id === 'zine' && <strong>旅の手帳</strong>}
      {id === 'calendar' && <strong>2026</strong>}
      {Array.from({length:count}, (_,i) => (
        <span key={i}>{sources.length > 0 && <img alt="" src={sources[i % sources.length]} />}</span>
      ))}
    </span>
  );
});

export const LeftSidebar: React.FC = () => {
  const leftTab = useStudioStore((s) => s.leftTab);
  const setLeftTab = useStudioStore((s) => s.setLeftTab);
  const doc = useStudioStore((s) => s.doc);
  const photos = useStudioStore((s) => s.photos);
  const setStyle = useStudioStore((s) => s.setStyle);
  const toggleHero = useStudioStore((s) => s.toggleHero);
  const toggleHidden = useStudioStore((s) => s.toggleHidden);
  const batchSetHero = useStudioStore((s) => s.batchSetHero);
  const batchSetHidden = useStudioStore((s) => s.batchSetHidden);
  const requestFocusPhoto = useStudioStore((s) => s.requestFocusPhoto);
  const openLightbox = useStudioStore((s) => s.openLightbox);
  const selectedPhotoId = useStudioStore((s) => s.selectedPhotoId);

  const sheets = useMemo(() => {
    const hidden = new Set(doc.hiddenIds);
    const visible = photos.filter(p => !hidden.has(p.id));
    return STYLE_LIST.map((_,k) => Array.from({length:Math.min(5,visible.length)}, (_,i) => {
      const index = Math.floor(((k * 5 + i) * 0.382 % 1) * visible.length);
      return `/api/photos/${encodeURIComponent(visible[index].id)}/thumb?size=320`;
    }));
  }, [photos, doc.hiddenIds]);

  const [filter, setFilter] = useState<'all' | 'hdr' | 'live' | 'hero' | 'land' | 'port'>('all');
  const [sortBy, setSortBy] = useState<'date' | 'color' | 'name'>('date');
  const [monthFilter, setMonthFilter] = useState<string>('');
  const [cameraFilter, setCameraFilter] = useState<string>('');
  const [showLimit, setShowLimit] = useState(120);
  const [batchMode, setBatchMode] = useState(false);
  const [checkedIds, setCheckedIds] = useState<Set<string>>(() => new Set());
  const lastCheckedIdxRef = useRef<number | null>(null);

  const monthOptions = useMemo(() => {
    const set = new Set<string>();
    for (const p of photos) {
      if (p.dateTaken && p.dateTaken.length >= 7) set.add(p.dateTaken.slice(0, 7).replace(/:/g, '-'));
    }
    return Array.from(set).sort();
  }, [photos]);

  const cameraOptions = useMemo(() => {
    const set = new Set<string>();
    for (const p of photos) {
      if (p.cameraModel) set.add(p.cameraModel);
    }
    return Array.from(set).sort();
  }, [photos]);

  const filteredPhotos = useMemo(() => {
    const heroSet = new Set(doc.heroIds);
    let list = photos.filter((p) => {
      if (filter === 'hdr' && !p.isHDR) return false;
      if (filter === 'live' && !p.isLive) return false;
      if (filter === 'hero' && !heroSet.has(p.id)) return false;
      if (filter === 'land' && p.aspect < 1.01) return false;
      if (filter === 'port' && p.aspect > 0.99) return false;
      if (monthFilter && !(p.dateTaken && p.dateTaken.slice(0, 7).replace(/:/g, '-') === monthFilter)) return false;
      if (cameraFilter && p.cameraModel !== cameraFilter) return false;
      return true;
    });
    if (sortBy === 'color') list = [...list].sort((a, b) => a.oklch.h - b.oklch.h);
    else if (sortBy === 'name') list = [...list].sort((a, b) => a.fileName.localeCompare(b.fileName, undefined, { numeric: true }));
    return list;
  }, [photos, doc.heroIds, filter, monthFilter, cameraFilter, sortBy]);

  const toggleChecked = (idx: number, id: string, shiftKey: boolean) => {
    setCheckedIds((prev) => {
      const next = new Set(prev);
      if (shiftKey && lastCheckedIdxRef.current !== null) {
        const lo = Math.min(lastCheckedIdxRef.current, idx);
        const hi = Math.max(lastCheckedIdxRef.current, idx);
        for (let i = lo; i <= hi; i++) {
          const item = filteredPhotos[i];
          if (item) next.add(item.id);
        }
      } else {
        if (next.has(id)) next.delete(id);
        else next.add(id);
      }
      return next;
    });
    lastCheckedIdxRef.current = idx;
  };

  const heroSet = useMemo(() => new Set(doc.heroIds), [doc.heroIds]);
  const hiddenSet = useMemo(() => new Set(doc.hiddenIds), [doc.hiddenIds]);

  return (
    <aside
      className="w-[222px] xl:w-[242px] shrink-0 h-full flex flex-col overflow-hidden"
      style={{
        background: 'var(--paper-surface)',
        borderRight: '1px solid var(--hairline)',
      }}
    >
      {/* Tab Switcher */}
      <div className="p-2.5 flex gap-1" style={{ borderBottom: '1px solid var(--hairline)' }}>
        <button
          className={`y-btn flex-1 h-[30px] text-[11.5px] ${leftTab === 'styles' ? 'y-btn-active' : 'y-btn-ghost'}`}
          onClick={() => setLeftTab('styles')}
        >
          <Layers className="w-3.5 h-3.5" />
          样式模板
        </button>
        <button
          className={`y-btn flex-1 h-[30px] text-[11.5px] ${leftTab === 'library' ? 'y-btn-active' : 'y-btn-ghost'}`}
          onClick={() => setLeftTab('library')}
        >
          <Images className="w-3.5 h-3.5" />
          照片库
          {photos.length > 0 && (
            <span className="tabular text-[10px] opacity-75">{photos.length}</span>
          )}
        </button>
      </div>

      {/* Styles Tab */}
      {leftTab === 'styles' && (
        <div className="flex-1 overflow-y-auto y-scroll-panel template-list">
          {STYLE_LIST.map((st,i) => st.id === 'postcard' ? null : (
            <button key={st.id} onClick={() => setStyle(st.id)} className="template-entry"
              aria-pressed={doc.styleId === st.id || (doc.styleId === 'postcard' && st.id === 'photowall')} title={st.tagline}>
              <StyleMiniGraphic id={st.id} sources={sheets[i]} />
              <span className="template-label">
                <b>{st.id==='photowall' && doc.styleId==='postcard' ? '拟物照片墙 · 明信片' : st.name}</b><small>{st.jpName}</small>
              </span>
            </button>
          ))}
        </div>
      )}

      {/* Library Tab */}
      {leftTab === 'library' && (
        <div className="flex-1 flex flex-col overflow-hidden">
          <div className="p-2.5 space-y-2" style={{ borderBottom: '1px solid var(--hairline)' }}>
            <div className="flex flex-wrap gap-1">
              {(
                [
                  ['all', '全部'],
                  ['hdr', 'HDR'],
                  ['live', '实况'],
                  ['hero', '主角'],
                  ['land', '横图'],
                  ['port', '竖图'],
                ] as const
              ).map(([k, label]) => (
                <button
                  key={k}
                  onClick={() => setFilter(k)}
                  className="y-chip px-2 h-[22px] rounded-full text-[10.5px] cursor-pointer"
                  style={{
                    background: filter === k ? 'var(--accent-indigo)' : 'var(--stone-surface)',
                    color: filter === k ? '#FCFBF8' : 'var(--ink-secondary)',
                  }}
                >
                  {label}
                </button>
              ))}
            </div>
            <div className="flex items-center justify-between gap-1 text-[11px]">
              <span className="tabular" style={{ color: 'var(--ink-muted)' }}>
                显示 {filteredPhotos.length} 张
              </span>
              <div className="flex items-center gap-1">
                <button
                  type="button"
                  onClick={() => {
                    setBatchMode((v) => !v);
                    setCheckedIds(new Set());
                    lastCheckedIdxRef.current = null;
                  }}
                  className={`y-btn h-[22px] px-1.5 text-[10.5px] ${batchMode ? 'y-btn-active' : 'y-btn-ghost'}`}
                >
                  {batchMode ? '退出多选' : '批量'}
                </button>
                <select
                  value={sortBy}
                  onChange={(e) => setSortBy(e.target.value as any)}
                  className="text-[10.5px] rounded-md px-1 py-0.5 outline-none"
                  style={{ background: 'var(--paper-subtle)', border: '1px solid var(--hairline)' }}
                >
                  <option value="date">时间</option>
                  <option value="color">色相</option>
                  <option value="name">文件名</option>
                </select>
              </div>
            </div>
            {(monthOptions.length > 1 || cameraOptions.length > 1) && (
              <div className="grid grid-cols-2 gap-1">
                <select
                  aria-label="按月份筛选"
                  value={monthFilter}
                  onChange={(e) => setMonthFilter(e.target.value)}
                  className="text-[10.5px] rounded-md px-1 py-0.5 outline-none min-w-0"
                  style={{ background: 'var(--paper-subtle)', border: '1px solid var(--hairline)' }}
                >
                  <option value="">全部月份</option>
                  {monthOptions.map((m) => (
                    <option key={m} value={m}>{m}</option>
                  ))}
                </select>
                <select
                  aria-label="按机型筛选"
                  value={cameraFilter}
                  onChange={(e) => setCameraFilter(e.target.value)}
                  className="text-[10.5px] rounded-md px-1 py-0.5 outline-none min-w-0"
                  style={{ background: 'var(--paper-subtle)', border: '1px solid var(--hairline)' }}
                >
                  <option value="">全部机型</option>
                  {cameraOptions.map((c) => (
                    <option key={c} value={c}>{c.replace(' by Leica', ' · Leica')}</option>
                  ))}
                </select>
              </div>
            )}
          </div>

          <div className="flex-1 overflow-y-auto y-scroll-panel p-2 pr-2.5 space-y-1">
            {filteredPhotos.slice(0, showLimit).map((p, idx) => {
              const isHero = heroSet.has(p.id);
              const isHidden = hiddenSet.has(p.id);
              const isSel = selectedPhotoId === p.id;
              const isChecked = checkedIds.has(p.id);
              return (
                <div
                  key={p.id}
                  onClick={(e) => (batchMode ? toggleChecked(idx, p.id, e.shiftKey) : requestFocusPhoto(p.id))}
                  onDoubleClick={() => !batchMode && openLightbox(p.id)}
                  className="group flex items-center gap-2 p-1.5 rounded-lg cursor-pointer transition-colors hover:bg-[rgba(43,40,37,0.035)]"
                  style={{
                    background: isChecked || isSel ? 'var(--accent-indigo-soft)' : undefined,
                    opacity: isHidden ? 0.42 : 1,
                  }}
                >
                  {batchMode && (
                    <span className="shrink-0" style={{ color: isChecked ? 'var(--accent-indigo)' : 'var(--ink-faint)' }}>
                      {isChecked ? <CheckSquare className="w-3.5 h-3.5" /> : <Square className="w-3.5 h-3.5" />}
                    </span>
                  )}
                  <img
                    src={`/api/photos/${encodeURIComponent(p.id)}/thumb?size=320`}
                    loading="lazy"
                    alt={p.fileName}
                    className="w-9 h-9 rounded object-cover shrink-0"
                    style={{ background: p.dominantHex }}
                  />
                  <div className="min-w-0 flex-1">
                    <div className="text-[11px] font-medium truncate">{p.fileName}</div>
                    <div className="flex items-center gap-1.5 text-[10px] tabular" style={{ color: 'var(--ink-muted)' }}>
                      <span>{p.width}×{p.height}</span>
                      {p.isHDR && <span style={{ color: 'var(--accent-gold)' }}>HDR</span>}
                      {p.isLive && <span style={{ color: 'var(--accent-persimmon)' }}>实况</span>}
                    </div>
                  </div>
                  {!batchMode && (
                    <div className="flex items-center gap-0.5 shrink-0" onClick={(e) => e.stopPropagation()}>
                      <button
                        className="y-btn y-btn-ghost w-5 h-5 p-0 opacity-60 group-hover:opacity-100"
                        onClick={() => openLightbox(p.id)}
                        title="全屏查看原图 HDR / 实况"
                      >
                        <Maximize2 className="w-3 h-3" />
                      </button>
                      <button
                        className="y-btn y-btn-ghost w-5 h-5 p-0"
                        onClick={() => toggleHero(p.id)}
                        title="设为视觉主角"
                      >
                        <Star className={`w-3 h-3 ${isHero ? 'fill-[#A98647] text-[#A98647]' : ''}`} />
                      </button>
                      <button
                        className="y-btn y-btn-ghost w-5 h-5 p-0"
                        onClick={() => toggleHidden(p.id)}
                        title={isHidden ? '显示' : '隐藏'}
                      >
                        {isHidden ? <EyeOff className="w-3 h-3" /> : <Eye className="w-3 h-3 opacity-60" />}
                      </button>
                    </div>
                  )}
                </div>
              );
            })}
            {filteredPhotos.length > showLimit && (
              <button
                className="y-btn y-btn-subtle w-full h-[30px] mt-1"
                onClick={() => setShowLimit((n) => n + 160)}
              >
                加载更多（剩余 {filteredPhotos.length - showLimit} 张）
              </button>
            )}
          </div>

          {batchMode && (
            <div className="p-2 space-y-1.5" style={{ background: 'var(--paper-subtle)', borderTop: '1px solid var(--hairline)' }}>
              <div className="flex items-center justify-between text-[10.5px]">
                <span className="tabular font-medium" style={{ color: 'var(--ink-primary)' }}>
                  已选 {checkedIds.size} 张
                </span>
                <div className="flex gap-2">
                  <button
                    className="cursor-pointer hover:underline"
                    style={{ color: 'var(--accent-indigo)' }}
                    onClick={() => setCheckedIds(new Set(filteredPhotos.map((p) => p.id)))}
                  >
                    全选当前
                  </button>
                  <button
                    className="cursor-pointer hover:underline"
                    style={{ color: 'var(--ink-muted)' }}
                    onClick={() => setCheckedIds(new Set())}
                  >
                    清空
                  </button>
                </div>
              </div>
              <div className="grid grid-cols-2 gap-1">
                <button
                  className="y-btn y-btn-subtle h-[26px] text-[10.5px]"
                  disabled={checkedIds.size === 0}
                  onClick={() => batchSetHero(Array.from(checkedIds), true)}
                >
                  设为主角
                </button>
                <button
                  className="y-btn y-btn-subtle h-[26px] text-[10.5px]"
                  disabled={checkedIds.size === 0}
                  onClick={() => batchSetHero(Array.from(checkedIds), false)}
                >
                  取消主角
                </button>
                <button
                  className="y-btn y-btn-subtle h-[26px] text-[10.5px]"
                  disabled={checkedIds.size === 0}
                  onClick={() => batchSetHidden(Array.from(checkedIds), true)}
                >
                  批量隐藏
                </button>
                <button
                  className="y-btn y-btn-subtle h-[26px] text-[10.5px]"
                  disabled={checkedIds.size === 0}
                  onClick={() => batchSetHidden(Array.from(checkedIds), false)}
                >
                  恢复显示
                </button>
              </div>
            </div>
          )}
        </div>
      )}
    </aside>
  );
};

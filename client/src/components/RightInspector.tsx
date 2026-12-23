import React, { useMemo } from 'react';
import {
  LayoutGrid,
  Palette,
  SunMedium,
  Grid3x3,
  RotateCcw,
  Check,
  Sparkles,
  Smartphone,
} from 'lucide-react';
import { retainCrops, useStudioStore } from '../store/useStudioStore';
import { prewarmPbrSprites } from '../canvas/pbrProps';
import { minPhotos } from '@shared/negativeSpace';
import type { FastenerId, FrameId, GalleryFrameMaterial, PhotoAsset } from '@shared/types';
import { GradeFilter } from '../canvas/GradeFilter';
import { MaterialSample } from './MaterialSamples';
import {
  ARRANGEMENT_PRESETS,
  ATMOSPHERE_PRESETS,
  CANVAS_FRAME_PRESETS,
  CANVAS_RATIO_PRESETS,
  CANVAS_TARGET_PRESETS,
  FASTENER_PRESETS,
  FILM_CARTRIDGE_PRESETS,
  FILM_STOCKS,
  FILM_STYLE_PRESETS,
  FRAME_PRESETS,
  GALLERY_FRAME_MATERIALS,
  JAPANESE_BG_PALETTES,
  SURFACE_PRESETS,
  TONE_PRESETS,
  WASHI_TAPE_COLORS,
  normalizeFilmCartridge,
} from '@shared/palettes';
import { computeGradeLUT, planGrades } from '@shared/colorGrading';
import { computeExportDimensions } from '@shared/layoutEngine';
import { makeEqualCuts } from '@shared/slicing';
import { FamilyMenu, SectionTitle, SliderRow, ToggleRow } from './inspector/inspectorPrimitives';
import { ArrangementPicker } from './inspector/ArrangementPicker';
import { CuratedPresetsBar } from './inspector/CuratedPresetsBar';
import { AtlasPanel } from './inspector/AtlasPanel';
import { StickerPanel } from './inspector/StickerPanel';

function formatMB(mb: number): string {
  if (mb >= 1024) return `${(mb / 1024).toFixed(2)} GB`;
  if (mb >= 100) return `${Math.round(mb)} MB`;
  return `${mb.toFixed(1)} MB`;
}

function WallPaper({ photos, wall = false }: { photos: PhotoAsset[]; wall?: boolean }) {
  const key = wall ? 'photowall' : 'gallery';
  const cfg = useStudioStore((s) => s.doc[key]);
  const selected = useStudioStore((s) => s.selectedPhotoId);
  const setDoc = useStudioStore((s) => s.setDoc);
  const change = (backgroundId?: string, backgroundMix = cfg.backgroundMix ?? 0.45) =>
    setDoc((p) => ({ ...p, [key]: { ...p[key], backgroundId, backgroundMix } }));

  return (
    <div className="space-y-2">
      <label className="print-color">
        自定义墙色
        <input
          type="color"
          value={'surfaceTint' in cfg ? cfg.surfaceTint : cfg.wallColor}
          onChange={(e) => {
            const value = e.target.value;
            setDoc((p) => ({ ...p, [key]: { ...p[key], [wall ? 'surfaceTint' : 'wallColor']: value } }), false);
          }}
        />
      </label>
      <select
        aria-label="墙面图片"
        className="print-field"
        value={cfg.backgroundId ?? ''}
        onChange={(e) => change(e.target.value || undefined)}
      >
        <option value="">仅使用墙面材质</option>
        {photos.map((p) => (
          <option key={p.id} value={p.id}>
            {p.fileName}
          </option>
        ))}
      </select>
      {selected && photos.some((p) => p.id === selected) && (
        <button className="y-btn y-btn-subtle w-full h-[28px]" onClick={() => change(selected)}>
          用当前选中照片铺墙
        </button>
      )}
      {cfg.backgroundId && (
        <SliderRow
          label="背景照片浓度"
          value={cfg.backgroundMix ?? 0.45}
          min={0}
          max={1}
          step={0.01}
          onChange={(v) => change(cfg.backgroundId, v)}
        />
      )}
    </div>
  );
}

function PosterInk({ photos, template }: { photos: PhotoAsset[]; template: 'standard' | 'film' }) {
  const cfg = useStudioStore((s) => s.doc[template]);
  const setDoc = useStudioStore((s) => s.setDoc);
  const selected = useStudioStore((s) => s.selectedPhotoId);
  const fill = cfg.posterFill ?? 'gradient';
  const standard = useStudioStore((s) => s.doc.standard);
  const linked = template === 'standard' && cfg.posterLink !== false;
  const update = (patch: Partial<typeof cfg>, history = true) =>
    setDoc((p) => ({ ...p, [template]: { ...p[template], ...patch } }), history);
  const index = photos.findIndex((p) => p.id === cfg.posterPhotoId);
  const pick = (posterPhotoId: string) =>
    update({ posterPhotoId, posterX: 0, posterY: 0, posterZoom: 1, posterFill: 'photo' });
  const selectedPhoto = photos.find((p) => p.id === selected);
  const page = Math.max(0, Math.min(index - 2, photos.length - 5));

  return (
    <div className="y-card space-y-2">
      <div className="material-nav">
        {(
          [
            ['gradient', '渐变'],
            ['solid', '纯色'],
            ['photo', '照片蒙版'],
          ] as const
        ).map(([id, name]) => (
          <button
            key={id}
            aria-pressed={id === fill}
            onClick={() => {
              if (id === 'photo' && index < 0 && photos.length) pick((selectedPhoto ?? photos[0]).id);
              else update({ posterFill: id });
            }}
          >
            {name}
          </button>
        ))}
      </div>
      {fill !== 'photo' ? (
        <div className="flex items-center justify-between text-[11px]">
          {(fill === 'solid' ? (['posterSolid'] as const) : (['posterTop', 'posterBottom'] as const)).map((k) => (
            <label key={k} className="flex gap-2 items-center">
              {k === 'posterSolid' ? '数字颜色' : k === 'posterTop' ? '上端' : '下端'}
              <input
                type="color"
                value={cfg[k] ?? (k === 'posterSolid' ? '#f6efe0' : k === 'posterTop' ? '#ff779d' : '#ffe25b')}
                onChange={(e) => update({ [k]: e.target.value }, false)}
              />
            </label>
          ))}
        </div>
      ) : (
        <>
          <div className="grid grid-cols-5 gap-1">
            {photos.slice(page, page + 5).map((p) => (
              <button
                key={p.id}
                title={p.fileName}
                className="aspect-square overflow-hidden rounded-md cursor-pointer"
                style={{ outline: p.id === cfg.posterPhotoId ? '2px solid var(--accent-indigo)' : 'none' }}
                onClick={() => pick(p.id)}
              >
                <img
                  className="w-full h-full object-cover"
                  alt={p.fileName}
                  src={'/api/photos/' + encodeURIComponent(p.id) + '/thumb?size=320'}
                />
              </button>
            ))}
          </div>
          <select
            aria-label="数字蒙版照片"
            className="print-field w-full"
            value={index < 0 ? '' : cfg.posterPhotoId}
            onChange={(e) => pick(e.target.value)}
          >
            {index < 0 && (
              <option value="" disabled>
                请选择照片，暂用渐变
              </option>
            )}
            {photos.map((p, i) => (
              <option key={p.id} value={p.id}>
                {i + 1} · {p.fileName}
              </option>
            ))}
          </select>
          <div className="flex gap-1 text-[11px]">
            <button
              className="y-btn y-btn-subtle flex-1 h-[26px]"
              disabled={!selectedPhoto}
              onClick={() => selectedPhoto && pick(selectedPhoto.id)}
            >
              使用画布选中照片
            </button>
            <button
              className="y-btn y-btn-ghost px-2 h-[26px]"
              onClick={() => update({ posterX: 0, posterY: 0, posterZoom: 1 })}
            >
              居中复位
            </button>
          </div>
          <SliderRow
            label="照片放大"
            min={1}
            max={4}
            step={0.05}
            value={cfg.posterZoom ?? 1}
            onChange={(posterZoom) => update({ posterZoom }, false)}
          />
          {(['posterX', 'posterY'] as const).map((k) => (
            <SliderRow
              key={k}
              label={k === 'posterX' ? '横向取景' : '纵向取景'}
              min={-0.5}
              max={0.5}
              step={0.01}
              value={cfg[k] ?? 0}
              onChange={(v) => update({ [k]: v }, false)}
            />
          ))}
          <p className="text-[10px] text-[var(--ink-muted)]">同一张原图贯穿所有数字，放大后可调整取景位置。</p>
        </>
      )}
      {template === 'standard' && (
        <ToggleRow label="数字跟随照片圆角" checked={linked} onChange={(posterLink) => update({ posterLink })} />
      )}
      {linked && standard.tileShape === 'rect' && (
        <SliderRow
          label="照片与数字圆角"
          min={0}
          max={48}
          step={1}
          value={standard.cornerRadius}
          display={standard.cornerRadius + ' px'}
          onChange={(cornerRadius) => setDoc((p) => ({ ...p, standard: { ...p.standard, cornerRadius } }), false)}
        />
      )}
      {!linked && (
        <SliderRow
          label="数字圆角"
          min={0}
          max={160}
          step={1}
          value={cfg.posterRadius ?? 0}
          onChange={(posterRadius) => update({ posterRadius }, false)}
        />
      )}
    </div>
  );
}

function Digits({ photos }: { photos: PhotoAsset[] }) {
  const count = photos.length;
  const key = useStudioStore((s) =>
    s.doc.styleId === 'standard' ? 'standard' : s.doc.styleId === 'film' ? 'film' : 'photowall'
  );
  const cfg = useStudioStore((s) => s.doc[key]);
  const digits = cfg.digits ?? '';
  const setDoc = useStudioStore((s) => s.setDoc);
  const change = (value: string) =>
    setDoc((p) => ({ ...p, [key]: { ...p[key], digits: value.replace(/\D/g, '').slice(0, 6) } }));

  return (
    <>
      <SectionTitle title="数字镂空" />
      {key !== 'photowall' && (
        <ToggleRow
          label="数字海报"
          note="渐变、纯色或用一张照片填满数字"
          checked={!!('poster' in cfg && cfg.poster)}
          onChange={(poster) =>
            setDoc((p) => ({
              ...p,
              [key]: {
                ...p[key],
                poster,
                digits: poster ? digits || ('lastDigits' in cfg && cfg.lastDigits) || '2026' : '',
                lastDigits: digits || undefined,
              },
            }))
          }
        />
      )}
      {key !== 'photowall' && 'poster' in cfg && cfg.poster && <PosterInk template={key} photos={photos} />}
      {(key !== 'film' || ('poster' in cfg && cfg.poster)) && (
        <div className="y-card space-y-2">
          <div className="flex gap-2">
            <input
              className="print-field min-w-0 tracking-widest"
              inputMode="numeric"
              aria-label="镂空数字"
              placeholder="输入 1–6 位数字"
              value={digits}
              onChange={(e) => change(e.target.value)}
            />
            <button className="y-btn y-btn-subtle shrink-0 px-3 text-[11px]" onClick={() => change(digits ? '' : '2026')}>
              {digits ? '清除' : '试试 2026'}
            </button>
          </div>
          {digits && (
            <>
              <div className="material-nav">
                {(
                  [
                    ['square', '方体'],
                    ['round', '圆体'],
                  ] as const
                ).map(([v, label]) => (
                  <button
                    key={v}
                    aria-pressed={(cfg.digitShape ?? 'square') === v}
                    onClick={() => setDoc((p) => ({ ...p, [key]: { ...p[key], digitShape: v } }))}
                  >
                    {label}
                  </button>
                ))}
              </div>
              <SliderRow
                label="笔画粗细"
                value={cfg.digitWeight ?? 0.87}
                min={0.38}
                max={1.28}
                step={0.01}
                onChange={(digitWeight) => setDoc((p) => ({ ...p, [key]: { ...p[key], digitWeight } }), false)}
              />
              <SliderRow
                label="数字大小"
                value={cfg.digitScale ?? 1}
                min={0.55}
                max={'poster' in cfg && cfg.poster ? 1 : 1.12}
                step={0.01}
                onChange={(digitScale) => setDoc((p) => ({ ...p, [key]: { ...p[key], digitScale } }), false)}
              />
            </>
          )}
          <p className="text-[10.5px] leading-relaxed text-[var(--ink-muted)]">
            {digits && count < minPhotos(digits)
              ? '至少需要 ' + minPhotos(digits) + ' 张，暂时保留原排版。'
              : '照片自动避开笔画，支持调整数字大小和粗细。'}
          </p>
        </div>
      )}
    </>
  );
}

export const RightInspector: React.FC = () => {
  const [singleFrame, setSingleFrame] = React.useState(false);
  const [singleMount, setSingleMount] = React.useState(false);
  const [wallTab, setWallTab] = React.useState('相框');

  const photos = useStudioStore((s) => s.photos);
  const hiddenIds = useStudioStore((s) => s.doc.hiddenIds);
  const sample = useMemo(() => {
    const hidden = new Set(hiddenIds);
    return photos.find((p) => p.aspect > 1.15 && !hidden.has(p.id)) ?? photos.find((p) => !hidden.has(p.id));
  }, [photos, hiddenIds]);

  const rightTab = useStudioStore((s) => s.rightTab);
  const setRightTab = useStudioStore((s) => s.setRightTab);
  const setMomentsPreviewOpen = useStudioStore((s) => s.setMomentsPreviewOpen);
  const doc = useStudioStore((s) => s.doc);
  const placed = useStudioStore((s) => s.placed);
  const setDoc = useStudioStore((s) => s.setDoc);
  const setRatioPreset = useStudioStore((s) => s.setRatioPreset);
  const setArrangement = useStudioStore((s) => s.setArrangement);
  const setCanvasFrame = useStudioStore((s) => s.setCanvasFrame);
  const setAtmosphere = useStudioStore((s) => s.setAtmosphere);
  const trueHdrPreview = useStudioStore((s) => s.trueHdrPreview);
  const hdrPassthrough = useStudioStore((s) => s.hdrPassthrough);
  const toggleTrueHdrPreview = useStudioStore((s) => s.toggleTrueHdrPreview);
  const toggleHdrPassthrough = useStudioStore((s) => s.toggleHdrPassthrough);
  const setTonePreset = useStudioStore((s) => s.setTonePreset);
  const setSliceGrid = useStudioStore((s) => s.setSliceGrid);
  const toggleFrameInPool = useStudioStore((s) => s.toggleFrameInPool);
  const toggleFastenerInPool = useStudioStore((s) => s.toggleFastenerInPool);
  const toggleWashiColorInPool = useStudioStore((s) => s.toggleWashiColorInPool);

  const dims = useMemo(() => computeExportDimensions(doc, placed), [doc, placed]);
  const gradeLUT = useMemo(() => computeGradeLUT(doc.tone, 33), [doc.tone]);

  const activeFrames: FrameId[] = doc.photowall.selectedFrames?.length ? doc.photowall.selectedFrames : [doc.photowall.frame];
  const activeFasteners: FastenerId[] = doc.photowall.selectedFasteners?.length
    ? doc.photowall.selectedFasteners
    : [doc.photowall.fastener];
  const activeWashiColors: string[] = doc.photowall.selectedWashiColors?.length
    ? doc.photowall.selectedWashiColors
    : [doc.photowall.fastenerColor];

  const subjects = useMemo(() => {
    const ids = new Set(placed.filter((p) => !p.hidden).map((p) => p.photoId));
    return photos.filter((p) => ids.has(p.id));
  }, [photos, placed]);
  const auto = useMemo(() => planGrades(doc.tone, subjects), [doc.tone, subjects]);

  const updateTone = (patch: Partial<typeof doc.tone>, history = true) => {
    if (hdrPassthrough) toggleHdrPassthrough();
    setDoc((p) => ({ ...p, tone: { ...p.tone, ...patch } }), history);
  };
  const stripTotal = useStudioStore((s) => s.decorations.filter((d) => d.kind === 'filmStrip' || d.kind === 'contactFrame').length);
  const updateFilm = (patch: Partial<typeof doc.film>) => setDoc((p) => ({ ...p, film: { ...p.film, ...patch } }));
  const updateGallery = (patch: Partial<typeof doc.gallery>) => setDoc((p) => ({ ...p, gallery: { ...p.gallery, ...patch } }));

  const selected = useStudioStore((s) => s.selectedPhotoId);
  const one = selected && subjects.some((p) => p.id === selected) ? selected : '';
  const crop = doc.overrides[one] ?? {};
  const adjust = (delta: Partial<typeof crop>) =>
    setDoc((p) => ({ ...p, overrides: { ...p.overrides, [one]: { ...p.overrides[one], ...delta } } }), false);
  const local = doc.tone.locals?.[one] ?? {};
  const grade = (v: typeof local) =>
    setDoc((p) => ({ ...p, tone: { ...p.tone, locals: { ...p.tone.locals, [one]: v } } }), false);
  const proof = subjects.find((p) => p.id === selected) ?? sample;

  const hasToneAdjust =
    doc.tone.exposure !== 0 ||
    doc.tone.contrast !== 0 ||
    doc.tone.highlights !== 0 ||
    doc.tone.shadows !== 0 ||
    doc.tone.temperature !== 0 ||
    doc.tone.tint !== 0 ||
    doc.tone.saturation !== 0 ||
    doc.tone.fade !== 0 ||
    doc.tone.grain !== 0;

  return (
    <aside
      className="studio-inspector w-[294px] xl:w-[322px] shrink-0 h-full flex flex-col overflow-hidden"
      style={{
        background: 'var(--paper-surface)',
        borderLeft: '1px solid var(--hairline)',
      }}
    >
      {/* Inspector Tabs */}
      <div className="studio-tabs p-2 grid grid-cols-4 gap-1" style={{ borderBottom: '1px solid var(--hairline)' }}>
        {(
          [
            ['layout', '排版', LayoutGrid],
            ['material', '装裱', Palette],
            ['tone', '调色', SunMedium],
            ['slice', '切分', Grid3x3],
          ] as const
        ).map(([id, label, Icon]) => {
          const active = rightTab === id;
          return (
            <button
              key={id}
              onClick={() => setRightTab(id)}
              className={`y-btn h-[34px] px-1 gap-1 text-[12px] ${active ? 'y-btn-active' : 'y-btn-ghost'}`}
            >
              <Icon className="w-3.5 h-3.5" />
              <span>{label}</span>
            </button>
          );
        })}
      </div>

      {/* Live Output Readout Banner */}
      <div
        className="px-3.5 py-2 flex items-center justify-between gap-2 text-[10.5px] tabular"
        style={{ background: 'var(--paper-subtle)', borderBottom: '1px solid var(--hairline)' }}
      >
        <span className="truncate" style={{ color: 'var(--ink-secondary)' }}>
          {dims.canvasWidthPx.toLocaleString()} × {dims.canvasHeightPx.toLocaleString()} px
        </span>
        <span
          className="font-medium shrink-0 px-1.5 py-0.5 rounded-md"
          style={{
            background: dims.recommendedGigapixel ? 'var(--accent-persimmon-soft)' : 'var(--accent-indigo-soft)',
            color: dims.recommendedGigapixel ? 'var(--accent-persimmon)' : 'var(--accent-indigo)',
          }}
        >
          {dims.megapixels.toFixed(0)} MP
        </span>
      </div>

      {rightTab === 'material' && doc.styleId === 'photowall' && (
        <div className="material-nav" role="group" aria-label="照片墙材质">
          {['展墙', '相框', '固定物', '光影', '地图'].map((label) => (
            <button key={label} aria-pressed={wallTab === label} onClick={() => setWallTab(label)}>
              {label === '光影' ? '光与影' : label}
            </button>
          ))}
        </div>
      )}

      {/* Tab Content */}
      <div key={rightTab + doc.styleId + wallTab} className="flex-1 overflow-y-auto y-scroll-panel pl-3.5 pr-4 py-3 space-y-2.5">
        {/* === LAYOUT TAB === */}
        {rightTab === 'layout' && (
          <>
            <CuratedPresetsBar />

            <ArrangementPicker value={doc.arrangement} onChange={setArrangement} />

            {doc.arrangement.startsWith('color') && (
              <ToggleRow
                label="反转渐变方向"
                checked={!!doc.reverseColor}
                onChange={(reverseColor) => setDoc((p) => ({ ...p, reverseColor, reservedOrder: undefined }))}
              />
            )}

            {(doc.styleId === 'photowall' || doc.styleId === 'standard' || doc.styleId === 'film') && (
              <Digits photos={subjects} />
            )}

            <SectionTitle title="画布比例" />
            <div className="grid grid-cols-3 gap-1.5">
              {CANVAS_RATIO_PRESETS.map((r) => {
                const active = doc.canvas.ratioPreset === r.id;
                return (
                  <button
                    key={r.id}
                    onClick={() => setRatioPreset(r.id, r.w, r.h)}
                    className={`y-chip h-[30px] rounded-lg text-[11px] cursor-pointer border ${active ? 'y-chip-selected' : 'bg-[var(--paper-subtle)] border-[var(--hairline)] text-[var(--ink-primary)]'}`}
                  >
                    {r.label}
                  </button>
                );
              })}
            </div>

            <SectionTitle title="照片比例" />
            <div className="grid grid-cols-2 gap-1.5">
              {(
                [
                  ['native', '原生比例', '保持原图画幅'],
                  ['smart34', '智能 3:4 / 4:3', '竖3:4 横4:3'],
                  ['square', '正方 1:1', '统一方形裁切'],
                  ['smart32', '智能 2:3 / 3:2', '经典胶片比例'],
                ] as const
              ).map(([mode, title, note]) => {
                const active = doc.canvas.photoAspectMode === mode;
                return (
                  <button
                    key={mode}
                    onClick={() =>
                      setDoc((p) => ({
                        ...p,
                        canvas: { ...p.canvas, photoAspectMode: mode },
                        overrides: retainCrops(p),
                      }))
                    }
                    className={`y-chip text-left p-2 rounded-lg cursor-pointer border ${active ? 'y-chip-selected' : 'bg-[var(--paper-subtle)] border-[var(--hairline)]'}`}
                  >
                    <div className="text-[11px] font-medium">{title}</div>
                    <div className="text-[10px]" style={{ color: 'var(--ink-muted)' }}>{note}</div>
                  </button>
                );
              })}
            </div>

            <SectionTitle title="分辨率计算方式" />
            <div className="y-segmented w-full">
              <button
                type="button"
                className="y-segmented-btn flex-1 justify-center"
                data-active={doc.canvas.resolutionMode !== 'canvasTarget'}
                onClick={() => setDoc((p) => ({ ...p, canvas: { ...p.canvas, resolutionMode: 'perPhoto' } }))}
              >
                按单张清晰度
              </button>
              <button
                type="button"
                className="y-segmented-btn flex-1 justify-center"
                data-active={doc.canvas.resolutionMode === 'canvasTarget'}
                onClick={() => setDoc((p) => ({ ...p, canvas: { ...p.canvas, resolutionMode: 'canvasTarget' } }))}
              >
                按画布尺寸反推
              </button>
            </div>

            {doc.canvas.resolutionMode !== 'canvasTarget' ? (
              <div className="grid grid-cols-5 gap-1 pt-1">
                {(
                  [
                    ['720p', '720p'],
                    ['1080p', '1080p'],
                    ['1440p', '1440p'],
                    ['2k', '1800p'],
                    ['4k', '4K'],
                  ] as const
                ).map(([id, label]) => {
                  const active = doc.canvas.resolutionTarget === id;
                  return (
                    <button
                      key={id}
                      onClick={() =>
                        setDoc((p) => ({
                          ...p,
                          canvas: { ...p.canvas, resolutionMode: 'perPhoto', resolutionTarget: id },
                        }))
                      }
                      className={`y-chip h-[30px] rounded-lg text-[10.5px] font-medium tabular cursor-pointer border ${active ? 'y-chip-selected' : 'bg-[var(--paper-subtle)] border-[var(--hairline)] text-[var(--ink-primary)]'}`}
                    >
                      {label}
                    </button>
                  );
                })}
              </div>
            ) : (
              <div className="space-y-2 pt-1">
                <div className="grid grid-cols-2 gap-1.5">
                  {CANVAS_TARGET_PRESETS.map((cp) => {
                    const active = doc.canvas.canvasTargetPreset === cp.id;
                    return (
                      <button
                        key={cp.id}
                        onClick={() =>
                          setDoc((p) => ({
                            ...p,
                            canvas: { ...p.canvas, resolutionMode: 'canvasTarget', canvasTargetPreset: cp.id },
                          }))
                        }
                        className={`y-chip h-[29px] rounded-lg text-[10.5px] tabular cursor-pointer border ${active ? 'y-chip-selected' : 'bg-[var(--paper-subtle)] border-[var(--hairline)] text-[var(--ink-primary)]'}`}
                      >
                        {cp.label}
                      </button>
                    );
                  })}
                  <button
                    onClick={() =>
                      setDoc((p) => ({
                        ...p,
                        canvas: { ...p.canvas, resolutionMode: 'canvasTarget', canvasTargetPreset: 'custom' },
                      }))
                    }
                    className={`y-chip h-[29px] rounded-lg text-[10.5px] cursor-pointer col-span-2 border ${doc.canvas.canvasTargetPreset === 'custom' ? 'y-chip-selected' : 'bg-[var(--paper-subtle)] border-[var(--hairline)] text-[var(--ink-primary)]'}`}
                  >
                    自定义长边像素
                  </button>
                </div>
                {doc.canvas.canvasTargetPreset === 'custom' && (
                  <SliderRow
                    label="目标长边"
                    value={doc.canvas.customLongEdgePx || 16000}
                    min={2000}
                    max={60000}
                    step={500}
                    display={`${(doc.canvas.customLongEdgePx || 16000).toLocaleString()} px`}
                    onChange={(v) => setDoc((p) => ({ ...p, canvas: { ...p.canvas, customLongEdgePx: v } }), false)}
                  />
                )}
              </div>
            )}

            {/* Live Export Dimension & File Size Estimate Card */}
            <div className="y-card space-y-2 tabular">
              <div className="flex items-center justify-between text-[11px]">
                <span style={{ color: 'var(--ink-muted)' }}>预计输出尺寸</span>
                <span className="font-semibold" style={{ color: 'var(--ink-primary)' }}>
                  {dims.canvasWidthPx.toLocaleString()} × {dims.canvasHeightPx.toLocaleString()} px
                </span>
              </div>
              <div className="flex items-center justify-between text-[11px]">
                <span style={{ color: 'var(--ink-muted)' }}>单张等效清晰度</span>
                <span className="font-medium" style={{ color: 'var(--accent-indigo)' }}>
                  {dims.avgPhotoWidthPx} × {dims.avgPhotoHeightPx} px
                </span>
              </div>
              <div className="text-[10px] px-2 py-1 rounded-md text-center font-medium" style={{ background: 'var(--accent-indigo-soft)', color: 'var(--accent-indigo)' }}>
                {dims.qualityTierLabel}
              </div>
              <div className="pt-1.5 grid grid-cols-2 gap-1.5 text-[10px]" style={{ borderTop: '1px solid var(--hairline)' }}>
                <div className="flex justify-between">
                  <span style={{ color: 'var(--ink-muted)' }}>uHDR JPG</span>
                  <span className="font-medium">{formatMB(dims.estimatedSizes.uhdrJpegMB)}</span>
                </div>
                <div className="flex justify-between">
                  <span style={{ color: 'var(--ink-muted)' }}>HDR HEIC</span>
                  <span className="font-medium">{formatMB(dims.estimatedSizes.hdrHeicMB)}</span>
                </div>
                <div className="flex justify-between">
                  <span style={{ color: 'var(--ink-muted)' }}>无损 PNG</span>
                  <span className="font-medium">{formatMB(dims.estimatedSizes.sdrPngMB)}</span>
                </div>
                <div className="flex justify-between">
                  <span style={{ color: 'var(--ink-muted)' }}>BigTIFF</span>
                  <span className="font-medium">{formatMB(dims.estimatedSizes.bigtiffMB)}</span>
                </div>
              </div>
              {dims.recommendedGigapixel && (
                <div className="text-[10px] leading-snug" style={{ color: 'var(--accent-persimmon)' }}>
                  超过 12K，导出将自动启用 Metal 多线程无损分块渲染
                </div>
              )}
            </div>

            <SectionTitle title="画布留白" />
            <SliderRow
              label="边距缩放"
              value={doc.canvas.marginScale}
              min={0}
              max={2.0}
              step={0.05}
              display={`${Math.round(doc.canvas.marginScale * 100)}%`}
              onChange={(v) => setDoc((p) => ({ ...p, canvas: { ...p.canvas, marginScale: v } }), false)}
            />
          </>
        )}

        {/* === MATERIAL & FRAMING TAB === */}
        {rightTab === 'material' && (
          <>
            {doc.styleId === 'photowall' && (
              <>
                {wallTab === '地图' && <AtlasPanel photos={subjects} wall />}
                {wallTab === '展墙' && (
                  <>
                    <SectionTitle title="陈列方式" />
                    <div className="y-segmented w-full">
                      <button
                        type="button"
                        className="y-segmented-btn flex-1 justify-center"
                        data-active={doc.photowall.mountMode !== 'twine'}
                        onClick={() =>
                          setDoc((p) => ({
                            ...p,
                            photowall: { ...p.photowall, mountMode: 'wall' },
                            overrides: retainCrops(p),
                          }))
                        }
                      >
                        展墙贴画
                      </button>
                      <button
                        type="button"
                        className="y-segmented-btn flex-1 justify-center"
                        data-active={doc.photowall.mountMode === 'twine'}
                        onClick={() =>
                          setDoc((p) => ({
                            ...p,
                            photowall: {
                              ...p.photowall,
                              mountMode: 'twine',
                              fastener: 'woodenPeg',
                              selectedFasteners: ['woodenPeg', 'clip'],
                              fastenerMix: true,
                            },
                            overrides: retainCrops(p),
                          }))
                        }
                      >
                        麻绳垂挂串
                      </button>
                    </div>

                    <SectionTitle title="墙面材质" />
                    <WallPaper photos={subjects} wall />
                    <div className="grid grid-cols-2 gap-1.5">
                      {SURFACE_PRESETS.map((sf) => {
                        const active = doc.photowall.surface === sf.id;
                        return (
                          <button
                            key={sf.id}
                            onClick={() =>
                              setDoc((p) => ({
                                ...p,
                                photowall: { ...p.photowall, surface: sf.id, surfaceTint: sf.defaultTint },
                              }))
                            }
                            className={`y-chip flex items-center gap-2 p-1.5 rounded-lg text-left cursor-pointer border ${active ? 'y-chip-selected' : 'bg-[var(--paper-subtle)] border-[var(--hairline)]'}`}
                          >
                            <span className="surface-chip">
                              <MaterialSample surface={sf.id} tint={sf.defaultTint} />
                            </span>
                            <span className="text-[11px] font-medium truncate">{sf.label}</span>
                          </button>
                        );
                      })}
                    </div>

                    <div className="flex flex-wrap gap-1.5 pt-0.5">
                      {(SURFACE_PRESETS.find((s) => s.id === doc.photowall.surface)?.swatches ?? []).map((hex) => (
                        <button
                          key={hex}
                          onClick={() => setDoc((p) => ({ ...p, photowall: { ...p.photowall, surfaceTint: hex } }))}
                          className="w-6 h-6 rounded-full cursor-pointer transition-transform hover:scale-110"
                          style={{
                            background: hex,
                            border: doc.photowall.surfaceTint === hex ? '2px solid var(--accent-indigo)' : '1px solid rgba(43,40,37,0.16)',
                          }}
                        />
                      ))}
                    </div>

                    <SliderRow
                      label="肌理清晰度"
                      value={doc.photowall.surfaceTextureStrength}
                      min={0}
                      max={1}
                      step={0.05}
                      display={`${Math.round(doc.photowall.surfaceTextureStrength * 100)}%`}
                      onChange={(v) => setDoc((p) => ({ ...p, photowall: { ...p.photowall, surfaceTextureStrength: v } }), false)}
                    />
                    <SliderRow
                      label="展墙暗角晕影"
                      value={doc.photowall.vignetteStrength}
                      min={0}
                      max={0.8}
                      step={0.02}
                      display={`${Math.round(doc.photowall.vignetteStrength * 100)}%`}
                      onChange={(v) => setDoc((p) => ({ ...p, photowall: { ...p.photowall, vignetteStrength: v } }), false)}
                    />

                    <SectionTitle title="疏密与随机度" />
                    <SliderRow
                      label="疏密程度（负值重叠）"
                      value={doc.photowall.density}
                      min={-0.25}
                      max={0.35}
                      step={0.01}
                      display={
                        doc.photowall.density < 0
                          ? `重叠 ${Math.round(-doc.photowall.density * 100)}%`
                          : `留白 ${Math.round(doc.photowall.density * 100)}%`
                      }
                      onChange={(v) => setDoc((p) => ({ ...p, photowall: { ...p.photowall, density: v } }), false)}
                    />
                    <SliderRow
                      label="轻度旋转抖动"
                      value={doc.photowall.rotationJitter}
                      min={0}
                      max={18}
                      step={0.5}
                      display={`±${doc.photowall.rotationJitter.toFixed(1)}°`}
                      onChange={(v) => setDoc((p) => ({ ...p, photowall: { ...p.photowall, rotationJitter: v } }), false)}
                    />
                    <SliderRow
                      label="大小错落变化"
                      value={doc.photowall.scaleVariance}
                      min={0}
                      max={0.42}
                      step={0.02}
                      display={`${Math.round(doc.photowall.scaleVariance * 100)}%`}
                      onChange={(v) => setDoc((p) => ({ ...p, photowall: { ...p.photowall, scaleVariance: v } }), false)}
                    />

                    <ToggleRow
                      label="角落复古邮戳与压花点缀"
                      checked={doc.photowall.ephemera}
                      onChange={(v) => setDoc((p) => ({ ...p, photowall: { ...p.photowall, ephemera: v } }))}
                    />
                    {doc.photowall.ephemera && (
                      <section className="y-card space-y-2">
                        <div className="material-nav mx-0">
                          {(
                            [
                              ['pair', '对角'],
                              ['tl', '左上'],
                              ['tr', '右上'],
                              ['bl', '左下'],
                              ['br', '右下'],
                            ] as const
                          ).map(([id, label]) => (
                            <button
                              key={id}
                              aria-pressed={(doc.photowall.sealCorner ?? 'pair') === id}
                              onClick={() => setDoc((p) => ({ ...p, photowall: { ...p.photowall, sealCorner: id } }))}
                            >
                              {label}
                            </button>
                          ))}
                        </div>
                        {(
                          [
                            ['sealX', '距侧边', 0.015],
                            ['sealY', '距上下边', 0.02],
                            ['sealScale', '印章尺寸', 1],
                          ] as const
                        ).map(([key, label, initial]) => (
                          <SliderRow
                            key={key}
                            label={label}
                            value={doc.photowall[key] ?? initial}
                            min={key === 'sealScale' ? 0.5 : 0}
                            max={key === 'sealScale' ? 2 : 0.48}
                            step={0.005}
                            display={Math.round((doc.photowall[key] ?? initial) * 1000) / 10 + '%'}
                            onChange={(v) => setDoc((p) => ({ ...p, photowall: { ...p.photowall, [key]: v } }), false)}
                          />
                        ))}
                      </section>
                    )}
                  </>
                )}

                {wallTab === '相框' && (
                  <>
                    <SectionTitle
                      title={`相框样式（已选 ${activeFrames.length}）`}
                      right={
                        <div className="pool-actions">
                          <button aria-pressed={singleFrame} title="下一次点选只使用这一款" onClick={() => setSingleFrame(true)}>
                            单选
                          </button>
                          <button aria-pressed={!singleFrame} onClick={() => setSingleFrame(false)}>
                            混搭
                          </button>
                          <button
                            onClick={() => {
                              setSingleFrame(false);
                              setDoc((p) => ({
                                ...p,
                                photowall: {
                                  ...p.photowall,
                                  frameMix: true,
                                  selectedFrames: FRAME_PRESETS.map((f) => f.id),
                                },
                              }));
                            }}
                          >
                            全选
                          </button>
                        </div>
                      }
                    />
                    <div className="material-grid">
                      {FRAME_PRESETS.map((f) => (
                        <button
                          key={f.id}
                          className="material-tile"
                          aria-pressed={activeFrames.includes(f.id)}
                          onClick={() =>
                            singleFrame
                              ? setDoc((p) => ({
                                  ...p,
                                  photowall: { ...p.photowall, frame: f.id, frameMix: false, selectedFrames: [f.id] },
                                }))
                              : toggleFrameInPool(f.id)
                          }
                          title={f.jpLabel}
                        >
                          <MaterialSample
                            frame={f.id}
                            paper={doc.photowall.frameColor}
                            border={doc.photowall.frameBorderWidth}
                            src={sample && `/api/photos/${encodeURIComponent(sample.id)}/thumb?size=320`}
                          />
                          <span>{f.label}</span>
                          {activeFrames.includes(f.id) && <Check className="material-tick" />}
                        </button>
                      ))}
                    </div>
                    <SliderRow
                      label="相框留边宽度"
                      value={doc.photowall.frameBorderWidth}
                      min={0.4}
                      max={1.8}
                      step={0.05}
                      display={`${doc.photowall.frameBorderWidth.toFixed(2)}×`}
                      onChange={(v) => setDoc((p) => ({ ...p, photowall: { ...p.photowall, frameBorderWidth: v } }), false)}
                    />
                    {activeFrames.includes('polaroid') && (
                      <div className="y-card space-y-2 py-2">
                        <div className="text-[10.5px] font-medium" style={{ color: 'var(--ink-secondary)' }}>
                          拍立得相纸规格
                        </div>
                        {doc.canvas.photoAspectMode !== 'native' && (
                          <button
                            className="text-[11px] text-[#4a6274] cursor-pointer hover:underline"
                            onClick={() => setDoc((p) => ({ ...p, canvas: { ...p.canvas, photoAspectMode: 'native' } }))}
                          >
                            已使用统一比例，点此恢复相纸规格
                          </button>
                        )}
                        <div className="grid grid-cols-3 gap-1.5">
                          {(
                            [
                              ['mini', 'Mini 竖'],
                              ['square', 'Square 方'],
                              ['wide', 'Wide 横'],
                            ] as const
                          ).map(([id, label]) => (
                            <button
                              key={id}
                              onClick={() =>
                                setDoc((p) => ({
                                  ...p,
                                  canvas: { ...p.canvas, photoAspectMode: 'native' },
                                  photowall: { ...p.photowall, polaroidFormat: id },
                                }))
                              }
                              className={`y-chip h-[27px] rounded-lg text-[10.5px] cursor-pointer border ${doc.photowall.polaroidFormat === id ? 'y-chip-selected' : 'bg-[var(--paper-surface)] border-[var(--hairline)]'}`}
                            >
                              {label}
                            </button>
                          ))}
                        </div>
                      </div>
                    )}

                    <SectionTitle title="相纸底色" />
                    <div className="flex gap-2 items-center">
                      {['#FCF9F2', '#FFFFFF', '#F3E9D8', '#E2D8C5', '#D1DCD6', '#BCCCD5', '#514F49'].map((hex) => (
                        <button
                          key={hex}
                          className="paper-dot"
                          style={{ background: hex }}
                          title={hex}
                          aria-pressed={doc.photowall.frameColor === hex}
                          onClick={() => setDoc((p) => ({ ...p, photowall: { ...p.photowall, frameColor: hex } }))}
                        />
                      ))}
                      <input
                        type="color"
                        aria-label="自定义相纸底色"
                        className="w-7 h-7 cursor-pointer"
                        value={doc.photowall.frameColor}
                        onChange={(e) => {
                          const frameColor = e.currentTarget.value;
                          setDoc((p) => ({ ...p, photowall: { ...p.photowall, frameColor } }), false);
                        }}
                      />
                    </div>

                    <SectionTitle title="相纸贴合" />
                    <div className="material-nav">
                      {(['natural', 'flat', 'curl', 'mix'] as const).map((lift, i) => (
                        <button
                          key={lift}
                          aria-pressed={(doc.photowall.lift ?? 'natural') === lift}
                          onClick={() => setDoc((p) => ({ ...p, photowall: { ...p.photowall, lift } }))}
                        >
                          {['自然', '紧贴', '翘边', '混合'][i]}
                        </button>
                      ))}
                    </div>

                    {activeFrames.includes('polaroid') && (
                      <>
                        <SectionTitle title="拍立得题签" />
                        {(['printCity', 'printGPS', 'printSettings'] as const).map((k, i) => (
                          <ToggleRow
                            key={k}
                            label={['地点', '经纬度 · 将随成片公开', '拍摄参数'][i]}
                            checked={!!doc.photowall[k]}
                            onChange={(v) => setDoc((p) => ({ ...p, photowall: { ...p.photowall, [k]: v } }))}
                          />
                        ))}
                        <input
                          className="print-field"
                          maxLength={32}
                          placeholder="签名或一句短诗"
                          value={doc.photowall.signature ?? ''}
                          onChange={(e) => setDoc((p) => ({ ...p, photowall: { ...p.photowall, signature: e.target.value } }))}
                        />
                        <ToggleRow
                          label="拍立得底边印出拍摄日期"
                          checked={doc.photowall.showDateStamp}
                          onChange={(v) => setDoc((p) => ({ ...p, photowall: { ...p.photowall, showDateStamp: v } }))}
                        />
                        <ToggleRow
                          label="拍立得底边印出相机型号"
                          checked={doc.photowall.showCameraStamp}
                          onChange={(v) => setDoc((p) => ({ ...p, photowall: { ...p.photowall, showCameraStamp: v } }))}
                        />
                      </>
                    )}
                  </>
                )}

                {wallTab === '固定物' && (
                  <>
                    {doc.photowall.mountMode === 'wall' && (
                      <>
                        <SectionTitle title="固定位置" />
                        <div className="grid grid-cols-3 gap-1">
                          {(['auto', 'left', 'center', 'right', 'pair', 'varied'] as const).map((fixing, i) => {
                            const active = (doc.photowall.fixing ?? 'auto') === fixing;
                            return (
                              <button
                                key={fixing}
                                className={`y-chip h-[27px] rounded-md text-[11px] cursor-pointer border ${active ? 'y-chip-selected' : 'bg-[var(--paper-subtle)] border-[var(--hairline)]'}`}
                                onClick={() =>
                                  setDoc((p) => ({
                                    ...p,
                                    photowall: { ...p.photowall, fixing: fixing === 'auto' ? undefined : fixing },
                                  }))
                                }
                              >
                                {['原位', '偏左', '居中', '偏右', '双侧', '错落'][i]}
                              </button>
                            );
                          })}
                        </div>
                      </>
                    )}
                    <SectionTitle
                      title={`固定物（已选 ${activeFasteners.length}）`}
                      right={
                        <div className="pool-actions">
                          <button aria-pressed={singleMount} title="下一次点选只使用这一款" onClick={() => setSingleMount(true)}>
                            单选
                          </button>
                          <button aria-pressed={!singleMount} onClick={() => setSingleMount(false)}>
                            混搭
                          </button>
                          <button
                            onClick={() => {
                              setSingleMount(false);
                              setDoc((p) => ({
                                ...p,
                                photowall: {
                                  ...p.photowall,
                                  fastenerMix: true,
                                  selectedFasteners: FASTENER_PRESETS.map((f) => f.id),
                                },
                              }));
                            }}
                          >
                            全选
                          </button>
                        </div>
                      }
                    />
                    <div className="material-grid">
                      {FASTENER_PRESETS.map((f) => (
                        <button
                          key={f.id}
                          className="material-tile"
                          aria-pressed={activeFasteners.includes(f.id)}
                          onClick={() =>
                            singleMount
                              ? setDoc((p) => ({
                                  ...p,
                                  photowall: { ...p.photowall, fastener: f.id, fastenerMix: false, selectedFasteners: [f.id] },
                                }))
                              : toggleFastenerInPool(f.id)
                          }
                          title={f.jpLabel}
                        >
                          <MaterialSample
                            fastener={f.id}
                            tint={activeWashiColors.find((c) => c !== '#F0E8D8') ?? activeWashiColors[0]}
                            usePbr3D={doc.materialRenderMode === 'pbr3d'}
                          />
                          <span>{f.label}</span>
                          {activeFasteners.includes(f.id) && <Check className="material-tick" />}
                        </button>
                      ))}
                    </div>

                    <button
                      type="button"
                      aria-pressed={doc.materialRenderMode === 'pbr3d'}
                      onClick={() => {
                        const nextMode = doc.materialRenderMode === 'pbr3d' ? 'classic2d' : 'pbr3d';
                        setDoc((p) => {
                          const updated = { ...p, materialRenderMode: nextMode as 'classic2d' | 'pbr3d' };
                          if (nextMode === 'pbr3d') prewarmPbrSprites(updated);
                          return updated;
                        });
                      }}
                      className="w-full mt-1.5 px-2.5 py-1.5 rounded-lg border flex items-center justify-between text-[10.5px] cursor-pointer transition-colors"
                      style={{
                        background: doc.materialRenderMode === 'pbr3d' ? 'var(--accent-indigo-soft)' : 'var(--paper-subtle)',
                        borderColor: doc.materialRenderMode === 'pbr3d' ? 'rgba(74,98,116,0.45)' : 'var(--hairline)',
                        color: doc.materialRenderMode === 'pbr3d' ? 'var(--accent-indigo)' : 'var(--ink-secondary)',
                      }}
                    >
                      <span className="inline-flex items-center gap-1.5">
                        <span className="font-medium">3D 实体材质</span>
                        <span className="px-1 py-[1px] rounded text-[8.5px] font-semibold" style={{ background: 'rgba(74,98,116,0.14)', color: 'var(--accent-indigo)' }}>
                          Beta
                        </span>
                      </span>
                      <span className="text-[10px] font-medium">
                        {doc.materialRenderMode === 'pbr3d' ? '已开启' : '默认关闭'}
                      </span>
                    </button>

                    <SectionTitle
                      title={`和纸胶带配色（已选 ${activeWashiColors.length}）`}
                      right={
                        <button
                          className="text-[10px] underline-offset-2 hover:underline cursor-pointer"
                          style={{ color: 'var(--accent-indigo)' }}
                          onClick={() =>
                            setDoc((p) => ({
                              ...p,
                              photowall: {
                                ...p.photowall,
                                selectedWashiColors: WASHI_TAPE_COLORS.map((c) => c.hex),
                                washiPalette: WASHI_TAPE_COLORS.map((c) => c.hex),
                              },
                            }))
                          }
                        >
                          全选
                        </button>
                      }
                    />
                    <div className="flex flex-wrap gap-1.5">
                      {WASHI_TAPE_COLORS.map((c) => {
                        const checked = activeWashiColors.includes(c.hex);
                        return (
                          <button
                            key={c.id}
                            onClick={() => toggleWashiColorInPool(c.hex)}
                            className="relative w-7 h-5 rounded-md cursor-pointer transition-transform hover:scale-110 flex items-center justify-center"
                            title={c.label}
                            style={{
                              background: c.hex,
                              border: checked ? '2px solid var(--accent-indigo)' : '1px solid rgba(43,40,37,0.16)',
                            }}
                          >
                            {checked && <Check className="w-3 h-3" style={{ color: '#2B2825' }} />}
                          </button>
                        );
                      })}
                    </div>
                  </>
                )}

                {wallTab === '光影' && (
                  <>
                    <SectionTitle
                      title="照片阴影"
                      right={
                        <button
                          className="y-btn y-btn-ghost h-[22px] px-2 text-[10px]"
                          onClick={() =>
                            setDoc((p) => ({
                              ...p,
                              photowall: {
                                ...p.photowall,
                                shadowStrength: 1,
                                shadowElevation: 1,
                                shadowSoftness: 1.1,
                                shadowWarmth: 0.65,
                              },
                            }))
                          }
                        >
                          还原
                        </button>
                      }
                    />
                    <SliderRow
                      label="阴影浓度"
                      value={doc.photowall.shadowStrength ?? 1}
                      min={0}
                      max={2}
                      step={0.05}
                      display={Math.round((doc.photowall.shadowStrength ?? 1) * 100) + '%'}
                      onChange={(v) => setDoc((p) => ({ ...p, photowall: { ...p.photowall, shadowStrength: v } }), false)}
                    />
                    <SliderRow
                      label="悬浮阴影高度"
                      value={doc.photowall.shadowElevation}
                      min={0}
                      max={2.0}
                      step={0.05}
                      display={`${doc.photowall.shadowElevation.toFixed(2)}`}
                      onChange={(v) => setDoc((p) => ({ ...p, photowall: { ...p.photowall, shadowElevation: v } }), false)}
                    />
                    <SliderRow
                      label="阴影柔度"
                      value={doc.photowall.shadowSoftness}
                      min={0.25}
                      max={1.8}
                      step={0.05}
                      onChange={(v) => setDoc((p) => ({ ...p, photowall: { ...p.photowall, shadowSoftness: v } }), false)}
                    />
                    <SliderRow
                      label="阴影暖度"
                      value={doc.photowall.shadowWarmth}
                      min={0}
                      max={1}
                      step={0.05}
                      display={`${Math.round(doc.photowall.shadowWarmth * 100)}%`}
                      onChange={(v) => setDoc((p) => ({ ...p, photowall: { ...p.photowall, shadowWarmth: v } }), false)}
                    />
                    <SliderRow
                      label="日照角度"
                      value={doc.atmosphere.angle}
                      min={0}
                      max={360}
                      step={1}
                      display={`${Math.round(doc.atmosphere.angle)}°`}
                      onChange={(v) => setAtmosphere({ angle: v })}
                    />
                  </>
                )}
              </>
            )}

            {doc.styleId === 'gallery' && (
              <>
                <SectionTitle title="展览档案" />
                <div className="y-card space-y-2">
                  <input
                    className="print-field"
                    aria-label="地点"
                    placeholder="地点或场馆名称"
                    value={doc.gallery.venue ?? ''}
                    onChange={(e) => updateGallery({ venue: e.target.value })}
                  />
                  <FamilyMenu value={doc.gallery.fontFamily} choose={(fontFamily) => updateGallery({ fontFamily })} />
                  <div className="grid grid-cols-3 gap-1">
                    {(
                      [
                        ['camera', '日期与相机'],
                        ['place', '场馆'],
                        ['date', '仅日期'],
                        ['city', '到访城市'],
                        ['gps', '经纬度'],
                        ['settings', '拍摄参数'],
                      ] as const
                    ).map(([id, title]) => {
                      const active = (doc.gallery.captionMode ?? 'camera') === id;
                      return (
                        <button
                          key={id}
                          aria-pressed={active}
                          onClick={() => updateGallery({ captionMode: id })}
                          className={`y-chip h-[26px] rounded-md text-[10.5px] cursor-pointer border ${active ? 'y-chip-selected' : 'bg-[var(--paper-surface)] border-[var(--hairline)]'}`}
                        >
                          {title}
                        </button>
                      );
                    })}
                  </div>
                </div>
                <AtlasPanel photos={subjects} />
                <SectionTitle title="展厅墙面底色" />
                <WallPaper photos={subjects} />
                <div className="flex flex-wrap gap-1.5">
                  {['#F2EFE8', '#E9E5DC', '#DFE4DF', '#DDE2E6', '#E8DDD7', '#353330'].map((hex) => (
                    <button
                      key={hex}
                      onClick={() => setDoc((p) => ({ ...p, gallery: { ...p.gallery, wallColor: hex } }))}
                      className="w-7 h-7 rounded-lg cursor-pointer transition-transform hover:scale-110"
                      style={{
                        background: hex,
                        border: doc.gallery.wallColor === hex ? '2px solid var(--accent-indigo)' : '1px solid rgba(43,40,37,0.18)',
                      }}
                    />
                  ))}
                </div>
                <SectionTitle title="博物馆画框材质" />
                <div className="grid grid-cols-2 gap-1.5">
                  {(Object.entries(GALLERY_FRAME_MATERIALS) as Array<[GalleryFrameMaterial, (typeof GALLERY_FRAME_MATERIALS)[GalleryFrameMaterial]]>).map(
                    ([mat, spec]) => {
                      const active = doc.gallery.frameMaterial === mat;
                      return (
                        <button
                          key={mat}
                          onClick={() => setDoc((p) => ({ ...p, gallery: { ...p.gallery, frameMaterial: mat } }))}
                          className={`y-chip flex items-center gap-2 p-1.5 rounded-lg text-[11px] cursor-pointer border ${active ? 'y-chip-selected' : 'bg-[var(--paper-subtle)] border-[var(--hairline)]'}`}
                        >
                          <span className="w-5 h-5 rounded shrink-0" style={{ background: spec.outer, border: `1px solid ${spec.inner}` }} />
                          {spec.label}
                        </button>
                      );
                    }
                  )}
                </div>
                <label className="print-color">
                  卡纸底色
                  <input type="color" value={doc.gallery.matColor ?? '#faf7f1'} onChange={(e) => updateGallery({ matColor: e.target.value })} />
                </label>
                <SliderRow label="框条宽度" value={doc.gallery.railWidth ?? 1} min={0.4} max={1.4} step={0.05} onChange={(railWidth) => updateGallery({ railWidth })} />
                <SliderRow label="展厅射灯数量" value={doc.gallery.lightCount ?? 4} min={1} max={8} step={1} onChange={(lightCount) => updateGallery({ lightCount })} />
                <SliderRow label="卡纸留白宽度" value={doc.gallery.matWidth} min={0.4} max={2.0} step={0.05} display={`${doc.gallery.matWidth.toFixed(2)}×`} onChange={(v) => setDoc((p) => ({ ...p, gallery: { ...p.gallery, matWidth: v } }), false)} />
                <SliderRow label="展厅顶部射灯强度" value={doc.gallery.spotlightIntensity} min={0} max={1.0} step={0.05} display={`${Math.round(doc.gallery.spotlightIntensity * 100)}%`} onChange={(v) => setDoc((p) => ({ ...p, gallery: { ...p.gallery, spotlightIntensity: v } }), false)} />
                <SliderRow label="画作间距" value={doc.gallery.gap} min={12} max={88} step={2} display={`${doc.gallery.gap}px`} onChange={(v) => setDoc((p) => ({ ...p, gallery: { ...p.gallery, gap: v } }), false)} />
                <ToggleRow label="显示底部护墙板" checked={doc.gallery.showWainscot} onChange={(v) => setDoc((p) => ({ ...p, gallery: { ...p.gallery, showWainscot: v } }))} />
                <ToggleRow label="显示展品铭牌" note="日期与所选资料，缺少的数据自动略过" checked={doc.gallery.showPlacards} onChange={(v) => setDoc((p) => ({ ...p, gallery: { ...p.gallery, showPlacards: v } }))} />
                <div>
                  <div className="text-[11px] mb-1" style={{ color: 'var(--ink-secondary)' }}>展览标题</div>
                  <input
                    value={doc.gallery.galleryTitle}
                    onChange={(e) => setDoc((p) => ({ ...p, gallery: { ...p.gallery, galleryTitle: e.target.value } }))}
                    className="print-field"
                  />
                </div>
              </>
            )}

            {(doc.styleId === 'postcard' || (doc.styleId === 'photowall' && wallTab === '相框' && activeFrames.includes('postcard'))) && (
              <>
                <SectionTitle title="明信片边框样式" />
                <label className="print-color">
                  信纸底色
                  <input type="color" value={doc.postcard.paperTint} onChange={(e) => setDoc((p) => ({ ...p, postcard: { ...p.postcard, paperTint: e.target.value } }))} />
                </label>
                <div className="grid grid-cols-3 gap-1.5">
                  {(
                    [
                      ['airmail', '航空条纹'],
                      ['linenCream', '素麻信笺'],
                      ['classicDouble', '古典双线'],
                    ] as const
                  ).map(([id, label]) => {
                    const active = doc.postcard.borderStyle === id;
                    return (
                      <button
                        key={id}
                        onClick={() => setDoc((p) => ({ ...p, postcard: { ...p.postcard, borderStyle: id } }))}
                        className={`y-chip h-[30px] rounded-lg text-[10.5px] cursor-pointer border ${active ? 'y-chip-selected' : 'bg-[var(--paper-subtle)] border-[var(--hairline)]'}`}
                      >
                        {label}
                      </button>
                    );
                  })}
                </div>
                <ToggleRow label="贴上山景邮票" checked={doc.postcard.showStampCorner} onChange={(v) => setDoc((p) => ({ ...p, postcard: { ...p.postcard, showStampCorner: v } }))} />
                <ToggleRow label="加盖圆形墨水邮戳" checked={doc.postcard.showPostmark} onChange={(v) => setDoc((p) => ({ ...p, postcard: { ...p.postcard, showPostmark: v } }))} />
                {doc.postcard.showPostmark && (
                  <input
                    value={doc.postcard.postmarkText}
                    onChange={(e) => setDoc((p) => ({ ...p, postcard: { ...p.postcard, postmarkText: e.target.value } }))}
                    placeholder="2026 · 旅"
                    className="print-field"
                  />
                )}
              </>
            )}

            {doc.styleId === 'standard' && (
              <>
                <SectionTitle title="画幅形状" />
                <div className="grid grid-cols-2 gap-1.5">
                  {(
                    [
                      ['rect', '矩形 / 圆角'],
                      ['circle', '圆形色票'],
                    ] as const
                  ).map(([id, label]) => {
                    const active = (doc.standard.tileShape === 'rounded' ? 'rect' : doc.standard.tileShape) === id;
                    return (
                      <button
                        key={id}
                        onClick={() => setDoc((p) => ({ ...p, standard: { ...p.standard, tileShape: id } }))}
                        className={`y-chip h-[30px] rounded-lg text-[10.5px] font-medium cursor-pointer border ${active ? 'y-chip-selected' : 'bg-[var(--paper-subtle)] border-[var(--hairline)]'}`}
                      >
                        {label}
                      </button>
                    );
                  })}
                </div>
                <SectionTitle title="基础拼图参数" />
                <SliderRow label="照片间距" value={doc.standard.gap} min={0} max={100} step={2} display={`${doc.standard.gap}px`} onChange={(v) => setDoc((p) => ({ ...p, standard: { ...p.standard, gap: v } }), false)} />
                <SliderRow label="画布外边距" value={doc.standard.padding} min={0} max={160} step={4} display={`${doc.standard.padding}px`} onChange={(v) => setDoc((p) => ({ ...p, standard: { ...p.standard, padding: v } }), false)} />
                <ToggleRow
                  label="等宽矩阵"
                  checked={doc.standard.tileShape === 'circle' || doc.arrangement === 'colorRadial' || !!doc.standard.uniform}
                  onChange={(uniform) =>
                    setDoc((p) => ({
                      ...p,
                      arrangement: !uniform && p.arrangement === 'colorRadial' ? 'colorGradientH' : p.arrangement,
                      standard: { ...p.standard, uniform, tileShape: !uniform ? 'rect' : p.standard.tileShape },
                    }))
                  }
                />
                <SliderRow label="边缘柔焦" min={0} max={1} step={0.02} value={doc.standard.edgeBlur ?? 0} display={Math.round((doc.standard.edgeBlur ?? 0) * 100) + '%'} onChange={(edgeBlur) => setDoc((p) => ({ ...p, standard: { ...p.standard, edgeBlur } }), false)} />
                <SliderRow label="边缘羽化" min={0} max={0.32} step={0.01} value={doc.standard.feather ?? 0} display={Math.round((doc.standard.feather ?? 0) * 100) + '%'} onChange={(feather) => setDoc((p) => ({ ...p, standard: { ...p.standard, feather } }), false)} />
                {doc.standard.tileShape !== 'circle' && (
                  <SliderRow label="圆角大小" value={doc.standard.cornerRadius} min={0} max={48} step={1} display={`${doc.standard.cornerRadius}px`} onChange={(v) => setDoc((p) => ({ ...p, standard: { ...p.standard, tileShape: 'rect', cornerRadius: v } }), false)} />
                )}
                <SliderRow label="单图边框粗细" value={doc.standard.borderWidth} min={0} max={24} step={1} display={`${doc.standard.borderWidth}px`} onChange={(v) => setDoc((p) => ({ ...p, standard: { ...p.standard, borderWidth: v } }), false)} />
                {doc.standard.borderWidth > 0 && (
                  <div className="flex items-center gap-1.5 pt-0.5">
                    <span className="text-[10.5px] shrink-0 mr-1" style={{ color: 'var(--ink-secondary)' }}>边框色</span>
                    {['#FFFFFF', '#FCF9F2', '#E8E1D4', '#3A3530'].map((hex) => (
                      <button
                        key={hex}
                        onClick={() => setDoc((p) => ({ ...p, standard: { ...p.standard, borderColor: hex } }))}
                        className="w-5 h-5 rounded-full cursor-pointer"
                        style={{
                          background: hex,
                          border: doc.standard.borderColor === hex ? '2px solid var(--accent-indigo)' : '1px solid rgba(43,40,37,0.2)',
                        }}
                      />
                    ))}
                  </div>
                )}
                <SectionTitle title="背景底色" />
                <label className="print-color">
                  自定义底色 · {doc.standard.bgColor.toUpperCase()}
                  <input type="color" value={doc.standard.bgColor} onChange={(e) => setDoc((p) => ({ ...p, standard: { ...p.standard, bgColor: e.target.value } }))} />
                </label>
                <div className="grid grid-cols-6 gap-2">
                  {JAPANESE_BG_PALETTES.map((c) => (
                    <button
                      key={c.id}
                      onClick={() => setDoc((p) => ({ ...p, standard: { ...p.standard, bgColor: c.hex } }))}
                      className="w-8 h-8 rounded-lg cursor-pointer transition-transform hover:scale-110"
                      title={c.label}
                      style={{
                        background: c.hex,
                        border: doc.standard.bgColor === c.hex ? '2px solid var(--accent-indigo)' : '1px solid rgba(43,40,37,0.16)',
                      }}
                    />
                  ))}
                </div>
              </>
            )}

            {doc.styleId === 'film' && (
              <>
                {doc.film.style !== 'slideMount' && (() => {
                  const normCartridge = normalizeFilmCartridge(doc.film.cartridge);
                  const builtInLabels = new Set(['', 'YOHAKU 400', 'PRO 400H', 'VISION3 500T', ...FILM_CARTRIDGE_PRESETS.map((s) => s.edgeLabel)]);
                  const pickCartridge = (id: typeof normCartridge) => {
                    const spec = FILM_CARTRIDGE_PRESETS.find((s) => s.id === id);
                    setDoc((p) => {
                      const shouldSyncLabel = !!spec && builtInLabels.has((p.film.filmLabel || '').trim());
                      return {
                        ...p,
                        film: {
                          ...p.film,
                          cartridge: id,
                          ...(shouldSyncLabel ? { filmLabel: spec.edgeLabel } : {}),
                        },
                      };
                    });
                  };
                  return (
                    <>
                      <SectionTitle
                        title={doc.materialRenderMode === 'pbr3d' ? '胶卷暗盒（3D PBR Beta）' : '真实胶卷暗盒'}
                        right={
                          <button
                            type="button"
                            className="text-[10px] underline-offset-2 hover:underline cursor-pointer"
                            style={{ color: normCartridge === 'none' ? 'var(--accent-indigo)' : 'var(--ink-muted)' }}
                            onClick={() => pickCartridge('none')}
                          >
                            {normCartridge === 'none' ? '已隐藏' : '无暗盒'}
                          </button>
                        }
                      />
                      <div className="grid grid-cols-3 gap-1.5">
                        {FILM_CARTRIDGE_PRESETS.map((spec) => {
                          const active = normCartridge === spec.id;
                          const isPbr = doc.materialRenderMode === 'pbr3d';
                          return (
                            <button
                              key={spec.id}
                              type="button"
                              aria-pressed={active}
                              onClick={() => pickCartridge(spec.id)}
                              title={`${spec.brand} ${spec.name} · ${spec.desc}`}
                              className={`y-chip relative flex flex-col items-center p-1.5 rounded-lg cursor-pointer border transition-colors ${active ? 'y-chip-selected' : 'bg-[var(--paper-subtle)] border-[var(--hairline)]'}`}
                            >
                              <div className="w-full h-[64px] flex items-center justify-center overflow-hidden rounded-md" style={{ background: 'linear-gradient(180deg, rgba(252,250,245,0.8) 0%, rgba(235,229,218,0.6) 100%)' }}>
                                {isPbr ? (
                                  <img
                                    alt={`${spec.brand} ${spec.name}`}
                                    src={`/api/pbr/canister?stock=${encodeURIComponent(spec.id)}&lipSide=${(doc.film.canisterPlacement ?? 'end') === 'start' ? 'right' : 'left'}&w=320`}
                                    className="h-[60px] w-auto object-contain drop-shadow-sm"
                                    loading="lazy"
                                  />
                                ) : (
                                  <div
                                    className="w-[38px] h-[52px] rounded-[3px] relative overflow-hidden shadow-sm border border-black/15 flex flex-col items-center justify-between py-1"
                                    style={{ background: spec.swatch[0] }}
                                  >
                                    <div className="w-full h-[5px] bg-[#171513] absolute top-0 left-0" />
                                    <div className="w-full h-[5px] bg-[#171513] absolute bottom-0 left-0" />
                                    <div
                                      className="text-[7px] font-bold tracking-tight mt-1.5 leading-none"
                                      style={{ color: spec.id === 'fujiSuperia400' ? '#F7F6F0' : '#171411' }}
                                    >
                                      {spec.brand.slice(0, 6)}
                                    </div>
                                    <div
                                      className="text-[11px] font-bold leading-none tabular"
                                      style={{ color: spec.id === 'fujiSuperia400' ? '#F7F6F0' : spec.id === 'cinestill800t' ? '#B62A22' : '#171411' }}
                                    >
                                      {spec.iso}
                                    </div>
                                    <div className="w-[22px] h-[3px] rounded-full mb-1" style={{ background: spec.swatch[1] }} />
                                  </div>
                                )}
                              </div>
                              <div className="w-full text-center mt-1 leading-tight">
                                <div className="text-[9.5px] font-semibold truncate">{spec.brand}</div>
                                <div className="text-[9px] truncate" style={{ color: 'var(--ink-muted)' }}>{spec.name}</div>
                              </div>
                              {active && <Check className="material-tick" />}
                            </button>
                          );
                        })}
                      </div>
                      <button
                        type="button"
                        aria-pressed={doc.materialRenderMode === 'pbr3d'}
                        onClick={() => {
                          const nextMode = doc.materialRenderMode === 'pbr3d' ? 'classic2d' : 'pbr3d';
                          setDoc((p) => {
                            const updated = { ...p, materialRenderMode: nextMode as 'classic2d' | 'pbr3d' };
                            if (nextMode === 'pbr3d') prewarmPbrSprites(updated);
                            return updated;
                          });
                        }}
                        className="w-full px-2.5 py-1.5 rounded-lg border flex items-center justify-between text-[10.5px] cursor-pointer transition-colors"
                        style={{
                          background: doc.materialRenderMode === 'pbr3d' ? 'var(--accent-indigo-soft)' : 'var(--paper-subtle)',
                          borderColor: doc.materialRenderMode === 'pbr3d' ? 'rgba(74,98,116,0.45)' : 'var(--hairline)',
                          color: doc.materialRenderMode === 'pbr3d' ? 'var(--accent-indigo)' : 'var(--ink-secondary)',
                        }}
                      >
                        <span className="inline-flex items-center gap-1.5">
                          <span className="font-medium">3D 实体材质</span>
                          <span className="px-1 py-[1px] rounded text-[8.5px] font-semibold" style={{ background: 'rgba(74,98,116,0.14)', color: 'var(--accent-indigo)' }}>
                            Beta
                          </span>
                        </span>
                        <span className="text-[10px] font-medium">
                          {doc.materialRenderMode === 'pbr3d' ? '已开启' : '默认关闭'}
                        </span>
                      </button>
                      <ToggleRow
                        label="整幅单卷胶卷"
                        checked={!!doc.film.singleRoll}
                        note="将整张画布视作一卷连续 35mm 胶卷，一端片头、另一端 3D 暗盒"
                        onChange={(singleRoll) => setDoc((p) => ({ ...p, film: { ...p.film, singleRoll } }))}
                      />
                      {normCartridge !== 'none' && (
                        <div className="space-y-1">
                          <div className="text-[10.5px]" style={{ color: 'var(--ink-secondary)' }}>暗盒起止位置</div>
                          <div className="grid grid-cols-2 gap-1.5">
                            {([['start', '左上角起卷'], ['end', '右下角收卷']] as const).map(([placement, label]) => {
                              const activePlacement = doc.film.singleRoll
                                ? (doc.film.canisterPlacement ?? 'end') === placement
                                : (doc.film.canisterPlacement ?? 'start') === placement;
                              return (
                                <button
                                  key={placement}
                                  type="button"
                                  aria-pressed={activePlacement}
                                  onClick={() => updateFilm({ canisterPlacement: placement })}
                                  className={`y-chip h-[28px] rounded-md text-[10.5px] font-medium cursor-pointer border ${activePlacement ? 'y-chip-selected' : 'bg-[var(--paper-subtle)] border-[var(--hairline)]'}`}
                                >
                                  {label}
                                </button>
                              );
                            })}
                          </div>
                        </div>
                      )}
                      <ToggleRow
                        label="保留片头"
                        checked={!!doc.film.leader}
                        note="过短的胶片段自动省略片头和暗盒"
                        onChange={(leader) => setDoc((p) => ({ ...p, film: { ...p.film, leader } }))}
                      />
                    </>
                  );
                })()}
                <SectionTitle title="胶卷款式" />
                <div className="space-y-1.5">
                  {FILM_STYLE_PRESETS.map((fs) => {
                    const active = doc.film.style === fs.id;
                    return (
                      <button
                        key={fs.id}
                        onClick={() =>
                          setDoc((p) => ({
                            ...p,
                            overrides: retainCrops(p),
                            film: {
                              ...p.film,
                              style: fs.id,
                              subMode: fs.id === 'fuji120' || fs.id === 'hasselblad' ? 'contact120' : 'strip35',
                              stockColor: fs.id === 'slideMount' ? 'ivoryLight' : fs.id === 'cinema35' ? 'obsidian' : p.film.stockColor,
                            },
                          }))
                        }
                        className={`y-chip w-full text-left px-2.5 py-2 rounded-lg cursor-pointer flex items-center justify-between gap-2 border ${active ? 'y-chip-selected' : 'bg-[var(--paper-subtle)] border-[var(--hairline)]'}`}
                      >
                        <div className="min-w-0">
                          <div className="text-[11px] font-medium truncate">{fs.label}</div>
                          <div className="text-[9.5px] truncate mt-0.5" style={{ color: 'var(--ink-muted)' }}>{fs.desc}</div>
                        </div>
                        {active && <Check className="w-3.5 h-3.5 shrink-0" />}
                      </button>
                    );
                  })}
                </div>
                {doc.film.style !== 'slideMount' && (
                  <div className="grid grid-cols-2 gap-1.5 pt-0.5">
                    {(
                      [
                        ['horizontal', '横向卷轴'],
                        ['vertical', '纵向卷轴'],
                      ] as const
                    ).map(([id, label]) => {
                      const active = doc.film.orientation === id;
                      return (
                        <button
                          key={id}
                          onClick={() => setDoc((p) => ({ ...p, film: { ...p.film, orientation: id }, overrides: retainCrops(p) }))}
                          className={`y-chip h-[28px] rounded-lg text-[11px] cursor-pointer border ${active ? 'y-chip-selected' : 'bg-[var(--paper-subtle)] border-[var(--hairline)]'}`}
                        >
                          {label}
                        </button>
                      );
                    })}
                  </div>
                )}
                <SectionTitle title="片基色调" />
                <div className="grid grid-cols-2 gap-1.5">
                  {(Object.entries(FILM_STOCKS) as Array<[keyof typeof FILM_STOCKS, (typeof FILM_STOCKS)[keyof typeof FILM_STOCKS]]>).map(
                    ([k, st]) => {
                      const active = doc.film.stockColor === k;
                      return (
                        <button
                          key={k}
                          onClick={() => setDoc((p) => ({ ...p, film: { ...p.film, stockColor: k } }))}
                          className={`y-chip flex items-center gap-2 p-1.5 rounded-lg text-[11px] cursor-pointer border ${active ? 'y-chip-selected' : 'bg-[var(--paper-subtle)] border-[var(--hairline)]'}`}
                        >
                          <span className="w-5 h-5 rounded" style={{ background: st.base }} />
                          {st.label}
                        </button>
                      );
                    }
                  )}
                </div>
                <SectionTitle title="片基与排片" />
                <div className="y-card space-y-1.5">
                  {doc.film.style !== 'slideMount' && (
                    <>
                      <SliderRow
                        label="卷带数量"
                        min={0}
                        max={Math.max(1, Math.min(30, placed.length))}
                        step={1}
                        value={doc.film.rowsPerSheet}
                        display={!doc.film.rowsPerSheet ? '自动 · ' + stripTotal : stripTotal === doc.film.rowsPerSheet ? String(stripTotal) : stripTotal + ' 条 · 已保护画幅'}
                        onChange={(rowsPerSheet) => updateFilm({ rowsPerSheet })}
                      />
                      <SliderRow label="片边宽度" min={0.8} max={1.55} step={0.05} value={doc.film.rebateScale ?? 1} onChange={(rebateScale) => updateFilm({ rebateScale })} />
                      <SliderRow label="底片间距" min={6} max={32} step={1} value={doc.film.frameGap} onChange={(frameGap) => updateFilm({ frameGap })} />
                      <SliderRow label="起始帧号" min={1} max={100} step={1} value={doc.film.firstFrame ?? 1} onChange={(firstFrame) => updateFilm({ firstFrame })} />
                      <label className="print-color">
                        片边印色
                        <button onClick={() => updateFilm({ edgeInk: undefined })}>还原</button>
                        <input
                          type="color"
                          value={doc.film.edgeInk || FILM_STOCKS[doc.film.stockColor].edgeText}
                          onChange={(e) => updateFilm({ edgeInk: e.target.value })}
                        />
                      </label>
                    </>
                  )}
                  {doc.film.style === 'slideMount' && (
                    <>
                      <ToggleRow label="片框刻字" checked={doc.film.showEdgeCodes} onChange={(showEdgeCodes) => updateFilm({ showEdgeCodes })} />
                      <ToggleRow label="底边纪年" checked={doc.film.showExifStamp} onChange={(showExifStamp) => updateFilm({ showExifStamp })} />
                      <ToggleRow label="编号与定位点" checked={doc.film.showFrameNumbers} onChange={(showFrameNumbers) => updateFilm({ showFrameNumbers })} />
                      <label className="print-color">
                        刻字颜色
                        <input
                          type="color"
                          value={doc.film.edgeInk || FILM_STOCKS[doc.film.stockColor].edgeText}
                          onChange={(e) => updateFilm({ edgeInk: e.target.value })}
                        />
                      </label>
                    </>
                  )}
                  <SliderRow label="卷间留白" min={14} max={60} step={1} value={doc.film.stripGap} onChange={(stripGap) => updateFilm({ stripGap })} />
                </div>
                {(doc.film.style === 'kodak35' || doc.film.style === 'cinema35') && (
                  <>
                    <ToggleRow label="显示精细 KS-1870 齿孔" checked={doc.film.showSprockets} onChange={(v) => setDoc((p) => ({ ...p, film: { ...p.film, showSprockets: v } }))} />
                    {doc.film.showSprockets && (
                      <>
                        <SliderRow label="齿孔尺寸" min={0.65} max={1.2} step={0.05} value={doc.film.perforationScale ?? 1} onChange={(perforationScale) => updateFilm({ perforationScale })} />
                        <ToggleRow label="灯箱透光" checked={doc.film.lightboxGlow} onChange={(lightboxGlow) => updateFilm({ lightboxGlow })} />
                      </>
                    )}
                  </>
                )}
                {doc.film.style !== 'slideMount' && (
                  <>
                    <ToggleRow label="逐格帧号（1A ▲）" checked={doc.film.showFrameNumbers} onChange={(v) => setDoc((p) => ({ ...p, film: { ...p.film, showFrameNumbers: v } }))} />
                    <ToggleRow label="DX 光学条码" checked={doc.film.showDxBarcode} onChange={(v) => setDoc((p) => ({ ...p, film: { ...p.film, showDxBarcode: v } }))} />
                    <ToggleRow label="片边品牌编码" checked={doc.film.showEdgeCodes} onChange={(v) => setDoc((p) => ({ ...p, film: { ...p.film, showEdgeCodes: v } }))} />
                  </>
                )}
                <ToggleRow label="琥珀 LED 日期印记" note="右下角 '26 02 03 复古时间戳" checked={doc.film.showDateImprint} onChange={(v) => setDoc((p) => ({ ...p, film: { ...p.film, showDateImprint: v } }))} />
                {doc.film.style === 'hasselblad' && (
                  <ToggleRow label="主角红铅笔圈选" checked={doc.film.heroGreasePencil} onChange={(v) => setDoc((p) => ({ ...p, film: { ...p.film, heroGreasePencil: v } }))} />
                )}
                <div className="pt-1">
                  <div className="text-[11px] mb-1" style={{ color: 'var(--ink-secondary)' }}>片边印记文字</div>
                  <input value={doc.film.filmLabel} onChange={(e) => setDoc((p) => ({ ...p, film: { ...p.film, filmLabel: e.target.value } }))} className="print-field" />
                </div>
              </>
            )}

            {doc.styleId === 'zine' && (
              <>
                <SectionTitle title="跨页构图" />
                <div className="material-nav">
                  {(['classic', 'index', 'panorama', 'columns'] as const).map((spread, i) => (
                    <button key={spread} aria-pressed={(doc.zine.spread ?? 'classic') === spread} onClick={() => setDoc((p) => ({ ...p, zine: { ...p.zine, spread } }))}>
                      {['侧栏', '索引', '横幅', '分栏'][i]}
                    </button>
                  ))}
                </div>
                {doc.zine.spread === 'columns' && (
                  <SliderRow label="每章栏数" value={doc.zine.columns ?? 3} min={1} max={10} step={1} onChange={(columns) => setDoc((p) => ({ ...p, zine: { ...p.zine, columns } }), false)} />
                )}
                <SliderRow label="页边留白" value={doc.zine.margin} min={0} max={160} step={1} onChange={(margin) => setDoc((p) => ({ ...p, zine: { ...p.zine, margin } }), false)} />
                <SliderRow label="图间距" value={doc.zine.gap} min={0} max={60} step={1} onChange={(gap) => setDoc((p) => ({ ...p, zine: { ...p.zine, gap } }), false)} />
                <SectionTitle title="杂志刊系" />
                <div className="grid grid-cols-3 gap-1.5">
                  {(
                    [
                      ['premium', '&Premium'],
                      ['brutus', 'BRUTUS'],
                      ['kinfolk', 'Kinfolk'],
                    ] as const
                  ).map(([id, label]) => {
                    const active = doc.zine.edition === id;
                    return (
                      <button
                        key={id}
                        onClick={() => setDoc((p) => ({ ...p, zine: { ...p.zine, edition: id } }))}
                        className={`y-chip h-[28px] rounded-lg text-[10.5px] font-medium cursor-pointer border ${active ? 'y-chip-selected' : 'bg-[var(--paper-subtle)] border-[var(--hairline)]'}`}
                      >
                        {label}
                      </button>
                    );
                  })}
                </div>
                <SectionTitle title="杂志刊头与章节" />
                <FamilyMenu value={doc.zine.fontFamily} choose={(fontFamily) => setDoc((p) => ({ ...p, zine: { ...p.zine, fontFamily } }))} />
                <input className="print-field" aria-label="期号" maxLength={24} placeholder="VOL. 01" value={doc.zine.issue ?? ''} onChange={(e) => setDoc((p) => ({ ...p, zine: { ...p.zine, issue: e.target.value } }))} />
                <label className="print-color">纸张颜色<input type="color" value={doc.zine.bgColor} onChange={(e) => setDoc((p) => ({ ...p, zine: { ...p.zine, bgColor: e.target.value } }))} /></label>
                <label className="print-color">刊头印色<input type="color" value={doc.zine.accentColor} onChange={(e) => setDoc((p) => ({ ...p, zine: { ...p.zine, accentColor: e.target.value } }))} /></label>
                <SliderRow label="主图比重" min={0} max={1.8} step={0.1} value={doc.zine.heroFrequency} onChange={(heroFrequency) => setDoc((p) => ({ ...p, zine: { ...p.zine, heroFrequency } }), false)} />
                <ToggleRow label="显示顶部刊头" checked={doc.zine.showMasthead} onChange={(v) => setDoc((p) => ({ ...p, zine: { ...p.zine, showMasthead: v } }))} />
                <ToggleRow label="按月份自动分章" checked={doc.zine.showChapterHeaders} onChange={(v) => setDoc((p) => ({ ...p, zine: { ...p.zine, showChapterHeaders: v } }))} />
                <div className="space-y-1.5">
                  <input value={doc.zine.mastheadTitle} onChange={(e) => setDoc((p) => ({ ...p, zine: { ...p.zine, mastheadTitle: e.target.value } }))} placeholder="主标题" className="print-field" />
                  <input value={doc.zine.mastheadSubtitle} onChange={(e) => setDoc((p) => ({ ...p, zine: { ...p.zine, mastheadSubtitle: e.target.value } }))} placeholder="英文副标题" className="print-field" />
                </div>
              </>
            )}

            {doc.styleId === 'calendar' && (
              <>
                <SectionTitle title="十二ヶ月暦 · 编年历设置" />
                <div className="y-card space-y-2">
                  <input
                    className="print-field"
                    aria-label="年历主标题"
                    placeholder="2026 · 十二ヶ月暦"
                    value={doc.calendar.yearTitle}
                    onChange={(e) => setDoc((p) => ({ ...p, calendar: { ...p.calendar, yearTitle: e.target.value } }), false)}
                  />
                  <input
                    className="print-field"
                    aria-label="英文副标题"
                    placeholder="ANNUAL CHRONICLE"
                    value={doc.calendar.subtitle}
                    onChange={(e) => setDoc((p) => ({ ...p, calendar: { ...p.calendar, subtitle: e.target.value } }), false)}
                  />
                  <FamilyMenu
                    value={doc.calendar.fontFamily}
                    choose={(fontFamily) => setDoc((p) => ({ ...p, calendar: { ...p.calendar, fontFamily } }))}
                  />
                  <div className="grid grid-cols-3 gap-1.5">
                    {([['none', '无边框'], ['hairline', '极细眉线'], ['card', '和纸卡片']] as const).map(([id, label]) => (
                      <button
                        key={id}
                        type="button"
                        aria-pressed={doc.calendar.cardBorder === id}
                        onClick={() => setDoc((p) => ({ ...p, calendar: { ...p.calendar, cardBorder: id } }))}
                        className={`y-chip h-[28px] rounded-md text-[10.5px] cursor-pointer border ${doc.calendar.cardBorder === id ? 'y-chip-selected' : 'bg-[var(--paper-subtle)] border-[var(--hairline)]'}`}
                      >
                        {label}
                      </button>
                    ))}
                  </div>
                  <ToggleRow
                    label="显示顶部年历标题"
                    checked={doc.calendar.showYearHeader}
                    onChange={(showYearHeader) => setDoc((p) => ({ ...p, calendar: { ...p.calendar, showYearHeader } }))}
                  />
                  <ToggleRow
                    label="保留无照片月份（留白）"
                    checked={doc.calendar.showEmptyMonths}
                    onChange={(showEmptyMonths) => setDoc((p) => ({ ...p, calendar: { ...p.calendar, showEmptyMonths } }))}
                  />
                  <ToggleRow
                    label="附加传统和风月名（睦月…師走）"
                    checked={doc.calendar.showJapaneseMonths}
                    onChange={(showJapaneseMonths) => setDoc((p) => ({ ...p, calendar: { ...p.calendar, showJapaneseMonths } }))}
                  />
                  <ToggleRow
                    label="显示当月照片张数"
                    checked={doc.calendar.showMonthCounts}
                    onChange={(showMonthCounts) => setDoc((p) => ({ ...p, calendar: { ...p.calendar, showMonthCounts } }))}
                  />
                  <label className="print-color">
                    纸张底色
                    <input type="color" value={doc.calendar.bgColor} onChange={(e) => setDoc((p) => ({ ...p, calendar: { ...p.calendar, bgColor: e.target.value } }), false)} />
                  </label>
                  <label className="print-color">
                    主题印色
                    <input type="color" value={doc.calendar.accentColor} onChange={(e) => setDoc((p) => ({ ...p, calendar: { ...p.calendar, accentColor: e.target.value } }), false)} />
                  </label>
                  <SliderRow label="月份格间距" value={doc.calendar.cellGap} min={8} max={64} step={2} display={`${doc.calendar.cellGap}px`} onChange={(cellGap) => setDoc((p) => ({ ...p, calendar: { ...p.calendar, cellGap } }), false)} />
                  <SliderRow label="格内图间距" value={doc.calendar.gap} min={0} max={24} step={1} display={`${doc.calendar.gap}px`} onChange={(gap) => setDoc((p) => ({ ...p, calendar: { ...p.calendar, gap } }), false)} />
                  <SliderRow label="页边留白" value={doc.calendar.margin} min={20} max={140} step={4} display={`${doc.calendar.margin}px`} onChange={(margin) => setDoc((p) => ({ ...p, calendar: { ...p.calendar, margin } }), false)} />
                </div>
              </>
            )}

            {doc.styleId !== 'photowall' && doc.styleId !== 'gallery' && <AtlasPanel photos={subjects} />}

            {/* Universal Freeform Stickers / Tickets / Stamps / Multi-line Text Blocks */}
            <StickerPanel />

            {/* Global Master Canvas Outer Frame (belongs in 装裱!) */}
            <details className="inspector-accordion mt-2" open={doc.canvasFrame.style !== 'none'}>
              <summary>
                <span>大画布装裱外框（全模板）</span>
                <span className="text-[10px] font-normal mr-2" style={{ color: 'var(--ink-muted)' }}>
                  {CANVAS_FRAME_PRESETS.find((f) => f.id === doc.canvasFrame.style)?.label}
                </span>
              </summary>
              <div className="accordion-body space-y-2">
                <div className="grid grid-cols-2 gap-1.5">
                  {CANVAS_FRAME_PRESETS.map((cf) => {
                    const active = doc.canvasFrame.style === cf.id;
                    return (
                      <button
                        key={cf.id}
                        onClick={() => setCanvasFrame({ style: cf.id })}
                        title={cf.desc}
                        className={`y-chip flex items-center gap-1.5 p-1.5 rounded-lg text-[10.5px] cursor-pointer border ${active ? 'y-chip-selected' : 'bg-[var(--paper-subtle)] border-[var(--hairline)]'}`}
                      >
                        <span
                          className="w-4 h-4 rounded shrink-0"
                          style={{
                            background: cf.swatch === 'transparent' ? 'repeating-conic-gradient(#E8E3D9 0% 25%, #F8F5EE 0% 50%) 50% / 6px 6px' : cf.swatch,
                            border: '1px solid rgba(43,40,37,0.18)',
                          }}
                        />
                        <span className="truncate font-medium">{cf.label}</span>
                      </button>
                    );
                  })}
                </div>
                {doc.canvasFrame.style !== 'none' && (
                  <div className="space-y-2 pt-1">
                    <SliderRow
                      label="外框与衬卡宽度"
                      value={doc.canvasFrame.widthRatio}
                      min={0.015}
                      max={0.11}
                      step={0.005}
                      display={`${(doc.canvasFrame.widthRatio * 100).toFixed(1)}%`}
                      onChange={(v) => setCanvasFrame({ widthRatio: v }, false)}
                    />
                    <div className="flex items-center justify-between gap-2">
                      <span className="text-[10.5px]" style={{ color: 'var(--ink-secondary)' }}>衬卡底色</span>
                      <div className="flex items-center gap-1.5">
                        {['#FAF7F0', '#F2EDE2', '#E8E1D4', '#D7D0C4', '#2A2825'].map((hex) => (
                          <button
                            key={hex}
                            onClick={() => setCanvasFrame({ matColor: hex })}
                            className="w-5 h-5 rounded-full cursor-pointer"
                            style={{
                              background: hex,
                              border: doc.canvasFrame.matColor === hex ? '2px solid var(--accent-indigo)' : '1px solid rgba(43,40,37,0.2)',
                            }}
                          />
                        ))}
                      </div>
                    </div>
                    <ToggleRow label="衬卡内嵌细金/墨线" checked={doc.canvasFrame.innerLine} onChange={(v) => setCanvasFrame({ innerLine: v })} />
                    <ToggleRow label="画框底部题字铭文" checked={doc.canvasFrame.showCaption} onChange={(v) => setCanvasFrame({ showCaption: v })} />
                    {doc.canvasFrame.showCaption && (
                      <input
                        value={doc.canvasFrame.captionText}
                        onChange={(e) => setCanvasFrame({ captionText: e.target.value }, false)}
                        placeholder="2026 · YOHAKU TRAVEL ARCHIVE"
                        className="print-field font-mono"
                      />
                    )}
                  </div>
                )}
              </div>
            </details>

            {/* Environment Atmosphere */}
            {(doc.styleId !== 'photowall' || wallTab === '光影') && (
              <div className="y-card space-y-2 mt-2">
                <div className="flex items-center justify-between">
                  <span className="text-[11px] font-medium flex items-center gap-1.5" style={{ color: 'var(--ink-primary)' }}>
                    <SunMedium className="w-3.5 h-3.5" style={{ color: 'var(--accent-gold)' }} />
                    环境光影
                  </span>
                  <span className="text-[10px]" style={{ color: 'var(--ink-muted)' }}>
                    {ATMOSPHERE_PRESETS.find((a) => a.id === doc.atmosphere.mode)?.jpLabel}
                  </span>
                </div>
                <div className="material-grid">
                  {ATMOSPHERE_PRESETS.map((atm) => (
                    <button
                      key={atm.id}
                      onClick={() => setAtmosphere({ mode: atm.id })}
                      title={atm.desc}
                      aria-pressed={doc.atmosphere.mode === atm.id}
                      className="material-tile"
                    >
                      <MaterialSample light={atm.id} />
                      <span>{atm.label}</span>
                    </button>
                  ))}
                </div>
                {doc.atmosphere.mode !== 'none' && (
                  <div className="space-y-1.5 pt-1">
                    <SliderRow label="光影浓度" value={doc.atmosphere.intensity} min={0.1} max={1.0} step={0.02} display={`${Math.round(doc.atmosphere.intensity * 100)}%`} onChange={(v) => setAtmosphere({ intensity: v })} />
                    {doc.styleId !== 'photowall' && (
                      <SliderRow label="日照角度" value={doc.atmosphere.angle} min={0} max={360} step={1} display={`${Math.round(doc.atmosphere.angle)}°`} onChange={(v) => setAtmosphere({ angle: v })} />
                    )}
                    <SliderRow label="光学柔焦度" value={doc.atmosphere.softness} min={0.2} max={1.5} step={0.05} display={`${doc.atmosphere.softness.toFixed(2)}`} onChange={(v) => setAtmosphere({ softness: v })} />
                    <SliderRow label="阳光色温暖度" value={doc.atmosphere.warmth} min={0} max={1.0} step={0.05} display={`${Math.round(doc.atmosphere.warmth * 100)}%`} onChange={(v) => setAtmosphere({ warmth: v })} />
                  </div>
                )}
              </div>
            )}

            {/* Year-End Stamp & Canvas Badges */}
            <details className="inspector-accordion" open={doc.stamp.enabled}>
              <summary>岁末标题印记与角标</summary>
              <div className="accordion-body space-y-2">
                <ToggleRow label="显示年度标题落款" checked={doc.stamp.enabled} onChange={(v) => setDoc((p) => ({ ...p, stamp: { ...p.stamp, enabled: v } }))} />
                {doc.stamp.enabled && (
                  <div className="space-y-2">
                    <input value={doc.stamp.title} onChange={(e) => setDoc((p) => ({ ...p, stamp: { ...p.stamp, title: e.target.value } }))} placeholder="例如：2026 · 岁末拾光" className="print-field" />
                    <input value={doc.stamp.subtitle} onChange={(e) => setDoc((p) => ({ ...p, stamp: { ...p.stamp, subtitle: e.target.value } }))} placeholder="英文副标题" className="print-field" />
                    <div className="grid grid-cols-2 gap-1.5">
                      <select value={doc.stamp.position} onChange={(e) => setDoc((p) => ({ ...p, stamp: { ...p.stamp, position: e.target.value as any } }))} className="print-field">
                        <option value="bottom-right">右下角</option>
                        <option value="bottom-center">底部居中</option>
                        <option value="center-overlay">画面中央</option>
                        <option value="top-center">顶部居中</option>
                        <option value="top-left">左上角</option>
                      </select>
                      <select value={doc.stamp.style} onChange={(e) => setDoc((p) => ({ ...p, stamp: { ...p.stamp, style: e.target.value as any } }))} className="print-field">
                        <option value="minimal">极简题字</option>
                        <option value="framedCard">宣纸卡片</option>
                        <option value="seal">朱印落款</option>
                      </select>
                    </div>
                    <ToggleRow label="附加照片统计数字" checked={doc.stamp.showStats} onChange={(v) => setDoc((p) => ({ ...p, stamp: { ...p.stamp, showStats: v } }))} />
                  </div>
                )}
                <ToggleRow
                  label="预览时显示实况圆点角标"
                  note="不会印入导出成片中"
                  checked={doc.showLiveBadges}
                  onChange={(v) => setDoc((p) => ({ ...p, showLiveBadges: v }))}
                />
              </div>
            </details>
          </>
        )}

        {/* === TONE TAB === */}
        {rightTab === 'tone' && (
          <>
            <SectionTitle title="单张 · 裁切与调色" />
            {one ? (
              <div className="y-card space-y-2">
                <p className="truncate text-[11px] font-medium">{proof?.fileName}</p>
                <SliderRow label="画框内放大" value={crop.cropZoom ?? 1} min={1} max={5} step={0.01} onChange={(cropZoom) => adjust({ cropZoom })} />
                {(['cropX', 'cropY'] as const).map((k, i) => (
                  <SliderRow key={k} label={i ? '上下取景' : '左右取景'} value={crop[k] ?? 0} min={-0.5} max={0.5} step={0.01} onChange={(v) => adjust({ [k]: v })} />
                ))}
                {(['exposure', 'shadows', 'highlights', 'temperature', 'contrast', 'saturation'] as const).map((k, i) => (
                  <SliderRow key={k} label={['曝光', '暗部', '高光', '色温', '对比', '饱和'][i]} value={local[k] ?? 0} min={-1} max={1} step={0.01} onChange={(v) => grade({ ...local, [k]: v })} />
                ))}
                <div className="flex gap-2">
                  <button className="y-btn y-btn-subtle flex-1 h-[28px]" onClick={() => setDoc((p) => ({ ...p, overrides: { ...p.overrides, [one]: { ...p.overrides[one], cropX: 0, cropY: 0, cropZoom: 1 } } }))}>
                    复位裁切
                  </button>
                  <button className="y-btn y-btn-subtle flex-1 h-[28px]" onClick={() => setDoc((p) => ({ ...p, tone: { ...p.tone, locals: { ...p.tone.locals, [one]: {} } } }))}>
                    清除单张调色
                  </button>
                </div>
                <p className="text-[10px]" style={{ color: 'var(--ink-muted)' }}>
                  提示：编辑模式按住 Option 拖曳照片可直接微调框内取景。
                </p>
              </div>
            ) : (
              <p className="text-[11px]" style={{ color: 'var(--ink-muted)' }}>
                在编辑模式选中照片，可单独调整取景和色调。
              </p>
            )}

            <SectionTitle
              title="全组 · 照片调色"
              right={
                <button className="y-btn y-btn-subtle h-[24px] px-2 text-[10px]" title="快捷键：按住反斜杠 \ 瞬时对比原片" onClick={toggleHdrPassthrough}>
                  {hdrPassthrough ? '恢复调色' : '对比原片 (\\)'}
                </button>
              }
            />
            <div className="y-card space-y-2">
              <div className="flex items-center justify-between text-[11px]">
                <b>智能均衡</b>
                <span>提亮 {auto.lifted} / {subjects.length} 张</span>
              </div>
              <div className="material-nav">
                <button aria-pressed={!doc.tone.autoLift && !doc.tone.autoColor && !doc.tone.autoBalance} onClick={() => updateTone({ autoLift: 0, autoColor: 0, autoBalance: 0 })}>
                  关闭
                </button>
                <button aria-pressed={!!doc.tone.autoLift && !doc.tone.autoColor && !doc.tone.autoBalance} onClick={() => updateTone({ autoLift: 0.78, autoColor: 0, autoBalance: 0 })}>
                  暗部补光
                </button>
                <button aria-pressed={!!doc.tone.autoColor || !!doc.tone.autoBalance} onClick={() => updateTone({ autoLift: 0.78, autoColor: 0.72, autoBalance: 0.68 })}>
                  光色协调
                </button>
              </div>
              <SliderRow label="暗片提亮" value={doc.tone.autoLift ?? 0} min={0} max={1} step={0.02} display={Math.round((doc.tone.autoLift ?? 0) * 100) + '%'} onChange={(autoLift) => updateTone({ autoLift }, false)} />
              <SliderRow label="色彩校正 · 中性色与饱和度" value={doc.tone.autoColor ?? 0} min={0} max={1} step={0.02} display={Math.round((doc.tone.autoColor ?? 0) * 100) + '%'} onChange={(autoColor) => updateTone({ autoColor }, false)} />
              <SliderRow label="明暗匹配 · 高光保护" value={doc.tone.autoBalance ?? 0} min={0} max={1} step={0.02} display={Math.round((doc.tone.autoBalance ?? 0) * 100) + '%'} onChange={(autoBalance) => updateTone({ autoBalance }, false)} />
              <p className="text-[10.5px] text-[var(--ink-muted)]">本机测光 {subjects.filter((p) => p.meter).length} 张 · 收敛高光 {auto.recovered} 张</p>
              <select
                className="print-field"
                aria-label="主色排列方向"
                value={doc.arrangement.startsWith('color') ? doc.arrangement : ''}
                onChange={(e) => setArrangement(e.target.value as typeof doc.arrangement)}
              >
                <option value="" disabled>选择色彩排列方向</option>
                {ARRANGEMENT_PRESETS.filter((p) => p.id.startsWith('color')).map((p) => (
                  <option key={p.id} value={p.id}>{p.label}</option>
                ))}
              </select>
            </div>

            <SectionTitle title="HDR 亮度均衡" />
            <div className="y-card space-y-2">
              <ToggleRow
                label="平衡照片间的高光"
                checked={!!doc.tone.hdrBalance}
                note={auto.hdrCount > 1 ? `${auto.hdrCount} 张 HDR · 参考余量 ${auto.target.toFixed(2)}×` : '至少需要两张有高光余量的 HDR 照片'}
                onChange={(on) => updateTone({ hdrBalance: on ? 0.75 : 0 })}
              />
              {!!doc.tone.hdrBalance && (
                <>
                  <div className="flex items-center justify-between text-[11px] text-[var(--ink-secondary)]">
                    <span>降低增益 {Array.from(auto.gains.values()).filter((v) => v < 1).length} 张</span>
                    <span>提高增益 {Array.from(auto.gains.values()).filter((v) => v > 1).length} 张</span>
                  </div>
                  <SliderRow label="均衡强度" min={0.1} max={1} step={0.05} value={doc.tone.hdrBalance} display={Math.round(doc.tone.hdrBalance * 100) + '%'} onChange={(hdrBalance) => updateTone({ hdrBalance }, false)} />
                </>
              )}
              <SliderRow label="SDR 高光扩展" value={doc.tone.expandSDR ?? 0} min={0} max={1} step={0.05} onChange={(expandSDR) => setDoc((p) => ({ ...p, tone: { ...p.tone, expandSDR } }), false)} />
              <p className="text-[10px]" style={{ color: 'var(--ink-muted)' }}>
                仅在 HDR 预览与输出中模拟亮部光感，无法还原已过曝细节。
              </p>
            </div>

            <SectionTitle title="胶片色调 · 33³ LUT" />
            <div className="grid grid-cols-2 gap-1.5">
              {TONE_PRESETS.map((t) => {
                const active = doc.tone.preset === t.id;
                const swatchId = 'proof-' + t.id;
                const swatch = computeGradeLUT({
                  ...doc.tone,
                  preset: t.id,
                  exposure: 0, contrast: 0, shadows: 0, highlights: 0,
                  temperature: 0, tint: 0, saturation: 0, fade: 0,
                });
                return (
                  <button
                    key={t.id}
                    onClick={() => {
                      if (hdrPassthrough) toggleHdrPassthrough();
                      setTonePreset(t.id);
                    }}
                    className={`y-chip flex flex-col gap-1 p-1.5 rounded-lg text-left cursor-pointer border ${active ? 'y-chip-selected' : 'bg-[var(--paper-subtle)] border-[var(--hairline)]'}`}
                  >
                    <div className="relative w-full h-14 rounded-md overflow-hidden" style={{ background: t.swatchGradient }}>
                      {proof && (
                        <>
                          <svg width="0" height="0" className="absolute" aria-hidden="true">
                            <defs>
                              <GradeFilter id={swatchId} lut={swatch} />
                            </defs>
                          </svg>
                          <img
                            alt=""
                            className="w-full h-full object-cover"
                            src={'/api/photos/' + encodeURIComponent(proof.id) + '/thumb?size=320'}
                            style={{ filter: 'url(#' + swatchId + ')' }}
                          />
                        </>
                      )}
                    </div>
                    <div className="flex items-baseline justify-between gap-1">
                      <span className="text-[11px] font-medium truncate">{t.label}</span>
                      <span className="text-[9px] shrink-0" style={{ color: 'var(--ink-muted)' }}>{t.jpLabel}</span>
                    </div>
                  </button>
                );
              })}
            </div>

            <div className="y-card space-y-1.5">
              <div className="flex items-center justify-between pb-0.5">
                <span className="text-[11px] font-medium" style={{ color: 'var(--ink-primary)' }}>精细调色</span>
                {hasToneAdjust && (
                  <button
                    className="inline-flex items-center gap-1 text-[10px] cursor-pointer hover:underline"
                    style={{ color: 'var(--accent-indigo)' }}
                    onClick={() =>
                      setDoc((p) => ({
                        ...p,
                        tone: {
                          ...p.tone,
                          exposure: 0, contrast: 0, highlights: 0, shadows: 0,
                          temperature: 0, tint: 0, saturation: 0, fade: 0, grain: 0,
                        },
                      }))
                    }
                  >
                    <RotateCcw className="w-2.5 h-2.5" />
                    归零
                  </button>
                )}
              </div>
              <SliderRow label="胶片风格强度" value={doc.tone.strength} min={0} max={1} step={0.02} display={`${Math.round(doc.tone.strength * 100)}%`} onChange={(v) => setDoc((p) => ({ ...p, tone: { ...p.tone, strength: v } }), false)} />
              <SliderRow label="曝光补偿" value={doc.tone.exposure} min={-1.5} max={1.5} step={0.05} display={`${doc.tone.exposure >= 0 ? '+' : ''}${doc.tone.exposure.toFixed(2)} EV`} onChange={(v) => setDoc((p) => ({ ...p, tone: { ...p.tone, exposure: v } }), false)} />
              <SliderRow label="对比度" value={doc.tone.contrast} min={-0.5} max={0.5} step={0.02} display={`${doc.tone.contrast >= 0 ? '+' : ''}${Math.round(doc.tone.contrast * 100)}`} onChange={(v) => setDoc((p) => ({ ...p, tone: { ...p.tone, contrast: v } }), false)} />
              <SliderRow label="高光" value={doc.tone.highlights} min={-0.5} max={0.5} step={0.02} display={`${doc.tone.highlights >= 0 ? '+' : ''}${Math.round(doc.tone.highlights * 100)}`} onChange={(v) => setDoc((p) => ({ ...p, tone: { ...p.tone, highlights: v } }), false)} />
              <SliderRow label="阴影" value={doc.tone.shadows} min={-0.4} max={0.5} step={0.02} display={`${doc.tone.shadows >= 0 ? '+' : ''}${Math.round(doc.tone.shadows * 100)}`} onChange={(v) => setDoc((p) => ({ ...p, tone: { ...p.tone, shadows: v } }), false)} />
              <SliderRow label="色温（冷青↔暖琥珀）" value={doc.tone.temperature} min={-0.5} max={0.5} step={0.02} display={`${doc.tone.temperature >= 0 ? '+' : ''}${Math.round(doc.tone.temperature * 100)}`} onChange={(v) => setDoc((p) => ({ ...p, tone: { ...p.tone, temperature: v } }), false)} />
              <SliderRow label="色调（绿↔品红）" value={doc.tone.tint} min={-0.5} max={0.5} step={0.02} display={`${doc.tone.tint >= 0 ? '+' : ''}${Math.round(doc.tone.tint * 100)}`} onChange={(v) => setDoc((p) => ({ ...p, tone: { ...p.tone, tint: v } }), false)} />
              <SliderRow label="饱和度" value={doc.tone.saturation} min={-0.8} max={0.5} step={0.02} display={`${doc.tone.saturation >= 0 ? '+' : ''}${Math.round(doc.tone.saturation * 100)}`} onChange={(v) => setDoc((p) => ({ ...p, tone: { ...p.tone, saturation: v } }), false)} />
              <SliderRow label="褪色（雾感暗部）" value={doc.tone.fade} min={0} max={0.4} step={0.01} display={`${Math.round(doc.tone.fade * 100)}%`} onChange={(v) => setDoc((p) => ({ ...p, tone: { ...p.tone, fade: v } }), false)} />
              <SliderRow label="胶片银盐颗粒" value={doc.tone.grain} min={0} max={0.5} step={0.02} display={`${Math.round(doc.tone.grain * 100)}%`} onChange={(v) => setDoc((p) => ({ ...p, tone: { ...p.tone, grain: v } }), false)} />
            </div>

            <div className="y-card space-y-2">
              <div className="flex items-center gap-1.5 text-[11px] font-medium" style={{ color: '#7D5F24' }}>
                <Sparkles className="w-3.5 h-3.5" style={{ color: 'var(--accent-gold)' }} />
                硬件原生 XDR HDR 预览与导出
              </div>
              <ToggleRow label="启用 HDR 预览" note="关闭后仍可在导出时选择 HDR 格式" checked={doc.tone.hdrEnabled} onChange={(v) => setDoc((p) => ({ ...p, tone: { ...p.tone, hdrEnabled: v } }))} />
              {doc.tone.hdrEnabled && (
                <>
                  <ToggleRow label="画布真 XDR HDR 预览" note="使用原生增益图，在支持的屏幕上显示高光" checked={trueHdrPreview} onChange={toggleTrueHdrPreview} />
                  {(!gradeLUT.isIdentity || auto.table.size > 0 || !!doc.tone.hdrBalance || hdrPassthrough) && (
                    <button
                      onClick={toggleHdrPassthrough}
                      className="y-btn w-full h-[28px] text-[10.5px] font-medium"
                      style={{
                        background: hdrPassthrough ? 'rgba(169,134,71,0.18)' : 'var(--paper-surface)',
                        color: hdrPassthrough ? '#7D5F24' : 'var(--accent-indigo)',
                        border: `1px solid ${hdrPassthrough ? 'rgba(169,134,71,0.45)' : 'rgba(74,98,116,0.34)'}`,
                      }}
                    >
                      {hdrPassthrough ? '恢复调色与均衡' : '直通原片 · 暂停调色与均衡'}
                    </button>
                  )}
                  <SliderRow label="HDR 导出高光峰值" value={doc.tone.hdrHeadroom} min={1.5} max={5.0} step={0.1} display={`${doc.tone.hdrHeadroom.toFixed(1)}×`} onChange={(v) => setDoc((p) => ({ ...p, tone: { ...p.tone, hdrHeadroom: v } }), false)} />
                </>
              )}
            </div>
          </>
        )}

        {/* === SLICE TAB === */}
        {rightTab === 'slice' && (
          <>
            <SectionTitle title="快捷切分预设（朋友圈多图）" />
            <div className="grid grid-cols-3 gap-1.5">
              {(
                [
                  [1, 1, '不切分'],
                  [3, 3, '九宫格 3×3'],
                  [2, 2, '四宫格 2×2'],
                  [2, 3, '六宫格 2×3'],
                  [1, 3, '横三联 1×3'],
                  [3, 1, '竖三联 3×1'],
                ] as const
              ).map(([r, c, label]) => {
                const active = r === 1 && c === 1 ? !doc.slice.enabled : doc.slice.enabled && doc.slice.rows === r && doc.slice.cols === c;
                return (
                  <button
                    key={label}
                    onClick={() => setSliceGrid(r, c)}
                    className={`y-chip h-[32px] px-1 rounded-lg text-[10.5px] cursor-pointer border ${active ? 'y-chip-selected' : 'bg-[var(--paper-subtle)] border-[var(--hairline)]'}`}
                  >
                    {label}
                  </button>
                );
              })}
            </div>

            <SectionTitle
              title="自定义横竖刀数"
              right={
                <button
                  className="y-btn y-btn-ghost h-[22px] px-1.5 text-[10px]"
                  onClick={() =>
                    setDoc((p) => ({
                      ...p,
                      slice: { ...p.slice, rowCuts: makeEqualCuts(p.slice.rows), colCuts: makeEqualCuts(p.slice.cols) },
                    }))
                  }
                >
                  <RotateCcw className="w-3 h-3" />
                  均分重置
                </button>
              }
            />
            <SliderRow label="横向切分（行数）" value={doc.slice.rows} min={1} max={9} step={1} display={`${doc.slice.rows} 行（${Math.max(0, doc.slice.rows - 1)} 刀）`} onChange={(v) => setSliceGrid(v, doc.slice.cols)} />
            <SliderRow label="纵向切分（列数）" value={doc.slice.cols} min={1} max={9} step={1} display={`${doc.slice.cols} 列（${Math.max(0, doc.slice.cols - 1)} 刀）`} onChange={(v) => setSliceGrid(doc.slice.rows, v)} />
            <ToggleRow
              label="在画布显示裁切辅助线"
              note="可直接拖拽靛蓝虚线微调每一刀的位置"
              checked={doc.slice.showGuides}
              onChange={(v) => setDoc((p) => ({ ...p, slice: { ...p.slice, showGuides: v } }))}
            />

            {doc.slice.enabled && (
              <div className="y-card text-[11px] tabular space-y-2">
                <div className="font-medium">
                  共导出 {doc.slice.rows * doc.slice.cols} 张切片（01 → {String(doc.slice.rows * doc.slice.cols).padStart(2, '0')}）
                </div>
                <div style={{ color: 'var(--ink-secondary)' }}>
                  单张约 {dims.perSliceWidthPx.toLocaleString()} × {dims.perSliceHeightPx.toLocaleString()} px
                </div>
                <div style={{ color: 'var(--ink-muted)' }}>
                  单张 uHDR JPG 约 {formatMB(dims.estimatedSizes.uhdrJpegMB / (doc.slice.rows * doc.slice.cols))}
                </div>
                <button
                  type="button"
                  className="y-btn y-btn-primary w-full h-[32px] text-[11.5px]"
                  onClick={() => setMomentsPreviewOpen(true)}
                >
                  <Smartphone className="w-3.5 h-3.5" />
                  朋友圈九宫格实景预览
                </button>
              </div>
            )}
          </>
        )}
      </div>
    </aside>
  );
};

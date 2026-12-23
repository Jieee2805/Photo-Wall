import React from 'react';
import { Copy, ArrowUpToLine, Trash2, Sticker } from 'lucide-react';
import { STICKER_TEMPLATES, type StickerTemplateSpec } from '@shared/stickerArt';
import type { CanvasSticker } from '@shared/types';
import { useStudioStore } from '../../store/useStudioStore';
import { FamilyMenu, SliderRow } from './inspectorPrimitives';

const VARIANT_OPTIONS: Record<CanvasSticker['kind'], Array<[string, string]>> = {
  text: [
    ['vertical', '竖排题字'],
    ['washiCard', '和纸标题卡'],
    ['vellum', '半透描图纸'],
    ['plain', '无底题字'],
  ],
  ticket: [
    ['flight', '登机牌'],
    ['filmLabel', '胶卷档案签'],
    ['museum', '展厅入场券'],
  ],
  stamp: [
    ['hanko', '朱红印章'],
    ['airmail', '航空邮戳'],
    ['filmDate', '胶片日期'],
  ],
  note: [
    ['grid', '方格便签'],
    ['lined', '横线信纸'],
    ['plain', '素面纸卡'],
  ],
  tag: [
    ['pill', '圆角标签'],
    ['rect', '方角标签'],
  ],
};

export const StickerPanel: React.FC = () => {
  const doc = useStudioStore((s) => s.doc);
  const selectedStickerId = useStudioStore((s) => s.selectedStickerId);
  const selectSticker = useStudioStore((s) => s.selectSticker);
  const addSticker = useStudioStore((s) => s.addSticker);
  const updateSticker = useStudioStore((s) => s.updateSticker);
  const deleteSticker = useStudioStore((s) => s.deleteSticker);
  const duplicateSticker = useStudioStore((s) => s.duplicateSticker);
  const bringStickerToFront = useStudioStore((s) => s.bringStickerToFront);
  const showToast = useStudioStore((s) => s.showToast);

  const stickers = doc.stickers ?? [];
  const selected = stickers.find((s) => s.id === selectedStickerId) ?? null;

  const handleQuickAdd = (tpl: StickerTemplateSpec) => {
    const W = doc.canvas.logicalWidth;
    const H = doc.canvas.logicalHeight;
    const jitterX = (Math.random() - 0.5) * W * 0.14;
    const jitterY = (Math.random() - 0.5) * H * 0.14;
    const width = Math.round(W * tpl.widthRatio);
    const height = Math.round(H * tpl.heightRatio * (W / Math.max(1, H)));
    // Keep sticker height visually proportional to logical width/height
    const normalizedH = tpl.kind === 'stamp' && tpl.variant === 'hanko' ? width : Math.round(Math.min(H * 0.45, Math.max(H * 0.055, height * (H / W))));
    addSticker({
      kind: tpl.kind,
      variant: tpl.variant,
      x: Math.round(W * 0.5 + jitterX),
      y: Math.round(H * 0.5 + jitterY),
      width,
      height: normalizedH,
      rotation: tpl.kind === 'stamp' ? Math.round((Math.random() - 0.5) * 16) : tpl.kind === 'ticket' ? Math.round((Math.random() - 0.5) * 10) : 0,
      title: tpl.title,
      subtitle: tpl.subtitle,
      body: tpl.body,
      paperColor: tpl.paperColor,
      inkColor: tpl.inkColor,
      accentColor: tpl.accentColor,
      opacity: 1,
    });
    showToast(`已添加「${tpl.label}」，在画布上可直接拖拽缩放旋转`);
  };

  return (
    <details className="inspector-accordion mt-2" open={Boolean(selectedStickerId) || stickers.length > 0}>
      <summary>
        <span className="inline-flex items-center gap-1.5">
          <Sticker className="w-3.5 h-3.5" style={{ color: 'var(--accent-indigo)' }} />
          自由贴纸 / 票根 / 印章 / 题字
        </span>
        {stickers.length > 0 && (
          <span className="tabular text-[10px] font-normal mr-2" style={{ color: 'var(--ink-muted)' }}>
            {stickers.length} 个
          </span>
        )}
      </summary>
      <div className="accordion-body space-y-2.5">
        <div className="grid grid-cols-2 gap-1.5">
          {STICKER_TEMPLATES.map((tpl) => (
            <button
              key={tpl.id}
              type="button"
              onClick={() => handleQuickAdd(tpl)}
              className="y-chip h-[29px] px-2 rounded-lg text-[10.5px] font-medium cursor-pointer border bg-[var(--paper-subtle)] border-[var(--hairline)] text-left truncate hover:bg-[var(--accent-indigo-soft)]"
              title={`点击添加到画布：${tpl.label}`}
            >
              + {tpl.label}
            </button>
          ))}
        </div>

        {stickers.length > 0 && (
          <div className="space-y-1">
            <div className="text-[10px]" style={{ color: 'var(--ink-muted)' }}>
              已放置元素（点击选中编辑，Delete 删除）
            </div>
            <div className="max-h-[120px] overflow-y-auto y-scroll-panel space-y-1 pr-1">
              {[...stickers]
                .sort((a, b) => b.zIndex - a.zIndex)
                .map((st) => {
                  const active = st.id === selectedStickerId;
                  return (
                    <div
                      key={st.id}
                      onClick={() => selectSticker(st.id)}
                      className="flex items-center justify-between gap-2 px-2 py-1 rounded-md cursor-pointer text-[11px] border transition-colors"
                      style={{
                        background: active ? 'var(--accent-indigo-soft)' : 'var(--paper-subtle)',
                        borderColor: active ? 'rgba(74,98,116,0.45)' : 'var(--hairline)',
                        color: active ? 'var(--accent-indigo)' : 'var(--ink-primary)',
                      }}
                    >
                      <span className="truncate font-medium">{st.title || st.kind}</span>
                      <span className="text-[9.5px] shrink-0 opacity-70">
                        {VARIANT_OPTIONS[st.kind]?.find(([v]) => v === st.variant)?.[1] ?? st.kind}
                      </span>
                    </div>
                  );
                })}
            </div>
          </div>
        )}

        {selected && (
          <div className="y-card space-y-2">
            <div className="flex items-center justify-between gap-1">
              <span className="text-[11px] font-medium truncate" style={{ color: 'var(--ink-primary)' }}>
                编辑选中元素
              </span>
              <div className="flex items-center gap-0.5 shrink-0">
                <button
                  type="button"
                  title="置顶"
                  onClick={() => bringStickerToFront(selected.id)}
                  className="y-btn y-btn-ghost w-6 h-6 p-0"
                >
                  <ArrowUpToLine className="w-3 h-3" />
                </button>
                <button
                  type="button"
                  title="复制"
                  onClick={() => duplicateSticker(selected.id)}
                  className="y-btn y-btn-ghost w-6 h-6 p-0"
                >
                  <Copy className="w-3 h-3" />
                </button>
                <button
                  type="button"
                  title="删除"
                  onClick={() => deleteSticker(selected.id)}
                  className="y-btn y-btn-ghost w-6 h-6 p-0 hover:text-[#B23E2E]"
                >
                  <Trash2 className="w-3 h-3" />
                </button>
              </div>
            </div>

            <div className="grid grid-cols-2 gap-1.5">
              <select
                aria-label="贴纸样式"
                className="print-field"
                value={selected.variant}
                onChange={(e) => updateSticker(selected.id, { variant: e.target.value }, true)}
              >
                {(VARIANT_OPTIONS[selected.kind] ?? []).map(([v, label]) => (
                  <option key={v} value={v}>{label}</option>
                ))}
              </select>
              <FamilyMenu
                value={selected.fontFamily}
                choose={(fontFamily) => updateSticker(selected.id, { fontFamily }, true)}
              />
            </div>

            <input
              aria-label="主标题"
              className="print-field"
              placeholder="主标题"
              value={selected.title}
              onChange={(e) => updateSticker(selected.id, { title: e.target.value }, false)}
            />
            <input
              aria-label="副标题或日期"
              className="print-field"
              placeholder="副标题 / 日期"
              value={selected.subtitle ?? ''}
              onChange={(e) => updateSticker(selected.id, { subtitle: e.target.value }, false)}
            />
            {(selected.kind === 'ticket' || selected.kind === 'note') && (
              <textarea
                aria-label="多行正文"
                className="print-field resize-y min-h-[48px]"
                placeholder="多行正文..."
                value={selected.body ?? ''}
                onChange={(e) => updateSticker(selected.id, { body: e.target.value }, false)}
              />
            )}

            <div className="grid grid-cols-3 gap-1.5 text-[10.5px]">
              <label className="flex flex-col items-center gap-1" style={{ color: 'var(--ink-secondary)' }}>
                <span>纸底色</span>
                <input
                  type="color"
                  className="w-full h-6 cursor-pointer rounded"
                  value={selected.paperColor === 'transparent' ? '#FCF9F2' : selected.paperColor}
                  onChange={(e) => updateSticker(selected.id, { paperColor: e.target.value }, false)}
                />
              </label>
              <label className="flex flex-col items-center gap-1" style={{ color: 'var(--ink-secondary)' }}>
                <span>字墨色</span>
                <input
                  type="color"
                  className="w-full h-6 cursor-pointer rounded"
                  value={selected.inkColor}
                  onChange={(e) => updateSticker(selected.id, { inkColor: e.target.value }, false)}
                />
              </label>
              <label className="flex flex-col items-center gap-1" style={{ color: 'var(--ink-secondary)' }}>
                <span>点缀色</span>
                <input
                  type="color"
                  className="w-full h-6 cursor-pointer rounded"
                  value={selected.accentColor}
                  onChange={(e) => updateSticker(selected.id, { accentColor: e.target.value }, false)}
                />
              </label>
            </div>

            <SliderRow
              label="旋转角度"
              value={selected.rotation}
              min={-180}
              max={180}
              step={0.5}
              display={`${selected.rotation.toFixed(1)}°`}
              onChange={(rotation) => updateSticker(selected.id, { rotation }, false)}
            />
            <SliderRow
              label="不透明度"
              value={selected.opacity ?? 1}
              min={0.15}
              max={1}
              step={0.02}
              display={`${Math.round((selected.opacity ?? 1) * 100)}%`}
              onChange={(opacity) => updateSticker(selected.id, { opacity }, false)}
            />
          </div>
        )}
      </div>
    </details>
  );
};

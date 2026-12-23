import React, { useRef } from 'react';
import { fontCatalog } from '@shared/fontCatalog';
import type { CollageDocument } from '@shared/types';
import { useStudioStore } from '../../store/useStudioStore';

export const SectionTitle: React.FC<{ title: string; right?: React.ReactNode }> = ({ title, right }) => (
  <div className="flex items-center justify-between gap-2 pt-3 first:pt-0 pb-1.5">
    <span className="text-[11px] font-medium tracking-[0.04em]" style={{ color: 'var(--ink-secondary)' }}>
      {title}
    </span>
    {right}
  </div>
);

export const SliderRow: React.FC<{
  label: string;
  value: number;
  min: number;
  max: number;
  step: number;
  display?: string;
  onChange: (v: number) => void;
}> = ({ label, value, min, max, step, display, onChange }) => {
  const snapshotRef = useRef<CollageDocument | null>(null);
  const progress = max > min ? Math.max(0, Math.min(100, (100 * (value - min)) / (max - min))) : 0;

  const beginDrag = () => {
    snapshotRef.current = useStudioStore.getState().doc;
  };
  const endDrag = () => {
    const snap = snapshotRef.current;
    snapshotRef.current = null;
    if (snap) useStudioStore.getState().commitHistory(snap);
  };

  return (
    <div className="space-y-0.5">
      <div className="flex items-center justify-between gap-2 text-[11px]">
        <span style={{ color: 'var(--ink-secondary)' }}>{label}</span>
        <span className="tabular font-medium shrink-0" style={{ color: 'var(--ink-primary)' }}>
          {display ?? value.toFixed(step >= 1 ? 0 : 2)}
        </span>
      </div>
      <input
        type="range"
        aria-label={label}
        style={{ '--progress': `${progress}%` } as React.CSSProperties}
        className="y-slider"
        min={min}
        max={max}
        step={step}
        value={value}
        onPointerDown={beginDrag}
        onPointerUp={endDrag}
        onPointerCancel={endDrag}
        onKeyDown={(e) => {
          if (!snapshotRef.current && (e.key === 'ArrowLeft' || e.key === 'ArrowRight' || e.key === 'ArrowUp' || e.key === 'ArrowDown')) {
            beginDrag();
          }
        }}
        onKeyUp={endDrag}
        onBlur={endDrag}
        onChange={(e) => onChange(parseFloat(e.target.value))}
      />
    </div>
  );
};

export const ToggleRow: React.FC<{
  label: string;
  checked: boolean;
  onChange: (v: boolean) => void;
  note?: string;
}> = ({ label, checked, onChange, note }) => (
  <label className="flex items-center justify-between gap-3 py-1 pr-0.5 cursor-pointer select-none">
    <div className="min-w-0">
      <div className="text-[11.5px] leading-snug" style={{ color: 'var(--ink-primary)' }}>{label}</div>
      {note && <div className="text-[10px] leading-tight mt-0.5" style={{ color: 'var(--ink-muted)' }}>{note}</div>}
    </div>
    <button
      type="button"
      role="switch"
      aria-label={label}
      aria-checked={checked}
      onClick={() => onChange(!checked)}
      className="w-8 h-[18px] rounded-full p-0.5 transition-colors duration-150 shrink-0 cursor-pointer"
      style={{ background: checked ? 'var(--accent-indigo)' : 'rgba(43,40,37,0.18)' }}
    >
      <div
        className="w-3.5 h-3.5 rounded-full bg-[#FCFBF8] shadow-sm transition-transform duration-150"
        style={{ transform: checked ? 'translateX(14px)' : 'translateX(0)' }}
      />
    </button>
  </label>
);

const CURATED_FONTS: Array<[string, string]> = [
  ['Hiragino Mincho ProN', '和风明朝'],
  ['Songti SC', '典雅宋体'],
  ['Hiragino Sans', '清朗日系黑'],
  ['Hiragino Maru Gothic ProN', '温柔圆体'],
  ['PingFang SC', '现代苹方'],
  ['Avenir Next', '几何画廊无衬线'],
  ['Optima', '人文美术馆'],
  ['Baskerville', '经典出版衬线'],
  ['Didot', '时装杂志高对比'],
  ['Georgia', '书卷衬线'],
  ['DIN Condensed', '胶片工业窄体'],
  ['Menlo', '暗房等宽数字'],
];

const EXCLUDED_FONTS = new Set([
  'Webdings',
  'Wingdings',
  'Wingdings 2',
  'Wingdings 3',
  'Bodoni Ornaments',
  'GB18030 Bitmap',
  'Zapfino',
]);

export const FamilyMenu: React.FC<{ value?: string; choose: (name?: string) => void }> = ({ value, choose }) => {
  const curatedSet = new Set(CURATED_FONTS.map(([f]) => f));
  const moreFonts = Object.keys(fontCatalog).filter((f) => !curatedSet.has(f) && !EXCLUDED_FONTS.has(f));

  return (
    <select
      className="print-field"
      aria-label="策展字体"
      value={value ?? ''}
      style={{ fontFamily: value || undefined }}
      onChange={(e) => choose(e.target.value || undefined)}
    >
      <option value="">默认策展字体</option>
      <optgroup label="策展推荐 · 适配日系画册">
        {CURATED_FONTS.filter(([f]) => f in fontCatalog).map(([f, note]) => (
          <option key={f} value={f} style={{ fontFamily: f }}>
            {f} · {note}
          </option>
        ))}
      </optgroup>
      <optgroup label="更多本机字体">
        {moreFonts.map((f) => (
          <option key={f} value={f} style={{ fontFamily: f }}>
            {f}
          </option>
        ))}
      </optgroup>
    </select>
  );
};

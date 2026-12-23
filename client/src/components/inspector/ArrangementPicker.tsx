import React from 'react';
import { Check } from 'lucide-react';
import { ARRANGEMENT_PRESETS } from '@shared/palettes';
import type { ArrangementMode } from '@shared/types';
import { SectionTitle } from './inspectorPrimitives';

const GROUPS: Array<{ label: string; ids: ArrangementMode[] }> = [
  { label: '四季叙事', ids: ['seasonColorHybrid', 'seasonsClockwise'] },
  { label: '色彩流向', ids: ['colorClockwise', 'colorGradientH', 'colorGradientV', 'colorDown', 'colorUp', 'colorOrbit', 'colorGradientDiag', 'colorRadial'] },
  { label: '秩序与随机', ids: ['chronological', 'scatter'] },
];

const ArrangementGlyph: React.FC<{ id: ArrangementMode }> = ({ id }) => {
  switch (id) {
    case 'seasonColorHybrid':
    case 'seasonsClockwise':
      return (
        <svg width="22" height="14" viewBox="0 0 22 14" aria-hidden="true" className="shrink-0">
          <rect x="0.5" y="0.5" width="10" height="6" rx="1" fill="#BACCD8" />
          <rect x="11.5" y="0.5" width="10" height="6" rx="1" fill="#E8C6C0" />
          <rect x="11.5" y="7.5" width="10" height="6" rx="1" fill="#B5CBB4" />
          <rect x="0.5" y="7.5" width="10" height="6" rx="1" fill="#DFB285" />
          <path d="M9 3.5h4M16.5 5.5v3M13 10.5H9M5.5 8.5v-3" stroke="#2B2825" strokeOpacity="0.55" strokeWidth="1" fill="none" />
        </svg>
      );
    case 'colorClockwise':
      return (
        <svg width="22" height="14" viewBox="0 0 22 14" aria-hidden="true" className="shrink-0">
          <defs>
            <linearGradient id="ag-cw" x1="0" y1="0" x2="1" y2="1">
              <stop offset="0%" stopColor="#94B6CE" />
              <stop offset="35%" stopColor="#E6B6B0" />
              <stop offset="70%" stopColor="#A6C4A4" />
              <stop offset="100%" stopColor="#E1BA7B" />
            </linearGradient>
          </defs>
          <rect x="0.5" y="0.5" width="21" height="13" rx="2" fill="url(#ag-cw)" />
          <path d="M11 3a4 4 0 1 1-3.4 2" stroke="#2B2825" strokeOpacity="0.6" strokeWidth="1" fill="none" />
        </svg>
      );
    case 'colorGradientH':
      return (
        <svg width="22" height="14" viewBox="0 0 22 14" aria-hidden="true" className="shrink-0">
          <defs>
            <linearGradient id="ag-h" x1="0" y1="0" x2="1" y2="0">
              <stop offset="0%" stopColor="#8AAEC8" />
              <stop offset="50%" stopColor="#E8C6C0" />
              <stop offset="100%" stopColor="#E2B978" />
            </linearGradient>
          </defs>
          <rect x="0.5" y="0.5" width="21" height="13" rx="2" fill="url(#ag-h)" />
          <path d="M4 7h13m-2.5-2.5L17 7l-2.5 2.5" stroke="#2B2825" strokeOpacity="0.58" strokeWidth="1" fill="none" />
        </svg>
      );
    case 'colorGradientV':
      return (
        <svg width="22" height="14" viewBox="0 0 22 14" aria-hidden="true" className="shrink-0">
          <defs>
            <linearGradient id="ag-v" x1="0" y1="0" x2="0" y2="1">
              <stop offset="0%" stopColor="#8AAEC8" />
              <stop offset="50%" stopColor="#E8C6C0" />
              <stop offset="100%" stopColor="#E2B978" />
            </linearGradient>
          </defs>
          <rect x="0.5" y="0.5" width="21" height="13" rx="2" fill="url(#ag-v)" />
          <path d="M11 3v8m-2.2-2.2L11 11l2.2-2.2" stroke="#2B2825" strokeOpacity="0.58" strokeWidth="1" fill="none" />
        </svg>
      );
    case 'colorDown':
    case 'colorGradientDiag':
      return (
        <svg width="22" height="14" viewBox="0 0 22 14" aria-hidden="true" className="shrink-0">
          <defs>
            <linearGradient id="ag-d" x1="0" y1="0" x2="1" y2="1">
              <stop offset="0%" stopColor={id === 'colorGradientDiag' ? '#FAF4E8' : '#8AAEC8'} />
              <stop offset="100%" stopColor={id === 'colorGradientDiag' ? '#495D6D' : '#D99E76'} />
            </linearGradient>
          </defs>
          <rect x="0.5" y="0.5" width="21" height="13" rx="2" fill="url(#ag-d)" />
          <path d="M5 3l12 8m-3.2.2L17 11l-.5-3" stroke="#2B2825" strokeOpacity="0.55" strokeWidth="1" fill="none" />
        </svg>
      );
    case 'colorUp':
      return (
        <svg width="22" height="14" viewBox="0 0 22 14" aria-hidden="true" className="shrink-0">
          <defs>
            <linearGradient id="ag-u" x1="0" y1="1" x2="1" y2="0">
              <stop offset="0%" stopColor="#8AAEC8" />
              <stop offset="100%" stopColor="#E4B878" />
            </linearGradient>
          </defs>
          <rect x="0.5" y="0.5" width="21" height="13" rx="2" fill="url(#ag-u)" />
          <path d="M5 11L17 3m-3.3-.2L17 3l-.4 3.2" stroke="#2B2825" strokeOpacity="0.55" strokeWidth="1" fill="none" />
        </svg>
      );
    case 'colorOrbit':
    case 'colorRadial':
      return (
        <svg width="22" height="14" viewBox="0 0 22 14" aria-hidden="true" className="shrink-0">
          <defs>
            <radialGradient id={`ag-${id}`} cx="50%" cy="50%" r="60%">
              <stop offset="0%" stopColor={id === 'colorRadial' ? '#FFF8E8' : '#E8C6C0'} />
              <stop offset="55%" stopColor={id === 'colorRadial' ? '#C7D3D9' : '#B5CBB4'} />
              <stop offset="100%" stopColor={id === 'colorRadial' ? '#516575' : '#89A7BE'} />
            </radialGradient>
          </defs>
          <rect x="0.5" y="0.5" width="21" height="13" rx="2" fill={`url(#ag-${id})`} />
          <circle cx="11" cy="7" r="2.2" fill="none" stroke="#2B2825" strokeOpacity="0.48" strokeWidth="0.9" />
        </svg>
      );
    case 'chronological':
      return (
        <svg width="22" height="14" viewBox="0 0 22 14" aria-hidden="true" className="shrink-0">
          <rect x="0.5" y="0.5" width="21" height="13" rx="2" fill="#EFEAE0" />
          <path d="M3.5 4h15M3.5 7h15M3.5 10h11" stroke="#4A6274" strokeWidth="1.2" strokeLinecap="round" />
        </svg>
      );
    default:
      return (
        <svg width="22" height="14" viewBox="0 0 22 14" aria-hidden="true" className="shrink-0">
          <rect x="0.5" y="0.5" width="21" height="13" rx="2" fill="#EFEAE0" />
          <circle cx="5" cy="4.5" r="1.5" fill="#4A6274" />
          <circle cx="12" cy="9.5" r="1.5" fill="#B86B4B" />
          <circle cx="17" cy="4.5" r="1.5" fill="#5E7559" />
          <circle cx="8" cy="8.5" r="1.3" fill="#A98647" />
          <circle cx="16" cy="10" r="1.3" fill="#4A6274" opacity="0.6" />
        </svg>
      );
  }
};

export const ArrangementPicker: React.FC<{
  value: ArrangementMode;
  onChange: (id: ArrangementMode) => void;
}> = ({ value, onChange }) => {
  const byId = new Map(ARRANGEMENT_PRESETS.map((p) => [p.id, p]));

  return (
    <div className="space-y-2">
      <SectionTitle
        title="智能排列"
        right={<span className="text-[10px]" style={{ color: 'var(--accent-indigo)' }}>铺满整幅</span>}
      />
      {GROUPS.map((g) => (
        <div key={g.label} className="space-y-1">
          <div className="text-[10px] tracking-[0.04em]" style={{ color: 'var(--ink-muted)' }}>
            {g.label}
          </div>
          <div className={g.ids.length === 2 && g.label === '四季叙事' ? 'space-y-1' : 'grid grid-cols-2 gap-1.5'}>
            {g.ids.map((id) => {
              const fl = byId.get(id);
              if (!fl) return null;
              const active = value === id;
              const wide = g.label === '四季叙事';
              return (
                <button
                  key={id}
                  type="button"
                  onClick={() => onChange(id)}
                  title={fl.desc}
                  aria-pressed={active}
                  className={`y-chip rounded-lg cursor-pointer flex items-center gap-2 text-left ${wide ? 'w-full px-2.5 py-1.5' : 'h-[31px] px-2'}`}
                  style={{
                    background: active ? 'var(--accent-indigo-soft)' : 'var(--paper-subtle)',
                    border: active ? '1.5px solid rgba(74,98,116,0.52)' : '1px solid var(--hairline)',
                    color: active ? 'var(--accent-indigo)' : 'var(--ink-primary)',
                  }}
                >
                  <ArrangementGlyph id={id} />
                  <div className="min-w-0 flex-1">
                    <div className="text-[10.5px] font-medium truncate">{fl.label}</div>
                    {wide && (
                      <div className="text-[9.5px] truncate" style={{ color: active ? 'rgba(74,98,116,0.82)' : 'var(--ink-muted)' }}>
                        {fl.desc}
                      </div>
                    )}
                  </div>
                  {active && <Check className="w-3 h-3 shrink-0" />}
                </button>
              );
            })}
          </div>
        </div>
      ))}
    </div>
  );
};

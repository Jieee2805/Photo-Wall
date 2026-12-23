import React from 'react';
import { CURATED_MOODBOARDS } from '@shared/palettes';
import { useStudioStore } from '../../store/useStudioStore';

export const CuratedPresetsBar: React.FC = () => {
  const applyMoodboardPreset = useStudioStore((s) => s.applyMoodboardPreset);
  const styleId = useStudioStore((s) => s.doc.styleId);

  return (
    <details className="inspector-accordion first:border-t-0 first:pt-0" open>
      <summary>
        <span className="inline-flex items-center gap-1.5">
          <span>年度策展套装</span>
          <span className="text-[9.5px] font-normal" style={{ color: 'var(--ink-muted)' }}>
            一键联动配色/光影/外框
          </span>
        </span>
      </summary>
      <div className="accordion-body grid grid-cols-2 gap-1.5">
        {CURATED_MOODBOARDS.map((preset) => (
          <button
            key={preset.id}
            type="button"
            onClick={() => applyMoodboardPreset(preset.id)}
            title={preset.tagline}
            className="y-chip text-left p-2 rounded-lg cursor-pointer flex flex-col gap-1"
            style={{
              background: 'var(--paper-subtle)',
              border: '1px solid var(--hairline)',
            }}
          >
            <div className="flex items-center justify-between gap-1">
              <div className="flex items-center -space-x-1 shrink-0" aria-hidden="true">
                {preset.swatchColors.map((hex, i) => (
                  <span
                    key={i}
                    className="w-3 h-3 rounded-full"
                    style={{ background: hex, border: '1px solid rgba(43,40,37,0.18)' }}
                  />
                ))}
              </div>
              <span className="text-[9px] truncate" style={{ color: 'var(--ink-muted)' }}>
                {preset.jpName}
              </span>
            </div>
            <div className="text-[11px] font-medium truncate" style={{ color: 'var(--ink-primary)' }}>
              {preset.name}
            </div>
            <div className="text-[9.5px] truncate" style={{ color: 'var(--ink-muted)' }}>
              {preset.tagline}
            </div>
          </button>
        ))}
      </div>
      <span className="sr-only">当前模板：{styleId}</span>
    </details>
  );
};

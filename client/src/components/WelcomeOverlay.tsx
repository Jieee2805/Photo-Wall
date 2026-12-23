import React, { useState } from 'react';
import { FolderOpen, Sparkles, ArrowRight, Loader2 } from 'lucide-react';
import { useStudioStore } from '../store/useStudioStore';

export const WelcomeOverlay: React.FC = () => {
  const defaultFolder = useStudioStore((s) => s.defaultFolder);
  const isScanning = useStudioStore((s) => s.isScanning);
  const scanProgress = useStudioStore((s) => s.scanProgress);
  const scanError = useStudioStore((s) => s.scanError);
  const loadFolder = useStudioStore((s) => s.loadFolder);

  const [manualPath, setManualPath] = useState('');

  const handlePick = async () => {
    try {
      const res = await fetch('/api/system/pick-folder', { method: 'POST' });
      const data = await res.json();
      if (data.folderPath) await loadFolder(data.folderPath);
    } catch {}
  };

  return (
    <div
      className="fixed inset-0 top-[52px] z-20 flex items-center justify-center p-6"
      style={{ background: 'rgba(234,229,218,0.88)', backdropFilter: 'blur(6px)' }}
    >
      <div
        className="y-modal-panel max-w-[540px] w-full rounded-2xl p-9 text-center"
        style={{
          background: 'var(--paper-surface)',
          border: '1px solid var(--hairline-strong)',
          boxShadow: '0 24px 60px rgba(43,40,37,0.12)',
        }}
      >
        <div className="mb-5 flex justify-center">
          <div
            className="w-12 h-12 rounded-2xl flex items-center justify-center"
            style={{ background: 'var(--paper-subtle)', border: '1px solid var(--hairline)' }}
          >
            <svg width="26" height="26" viewBox="0 0 24 24" fill="none" aria-hidden="true">
              <rect x="2.5" y="2.5" width="19" height="19" rx="3" stroke="#2B2825" strokeWidth="1.4" />
              <rect x="5.5" y="5.5" width="7" height="9" rx="1" fill="#4A6274" fillOpacity="0.82" />
              <rect x="14" y="5.5" width="4.5" height="5" rx="0.8" fill="#B86B4B" fillOpacity="0.78" />
              <rect x="14" y="12" width="4.5" height="6.5" rx="0.8" fill="#6E826B" fillOpacity="0.72" />
              <rect x="5.5" y="16" width="7" height="2.5" rx="0.6" fill="#C9A86B" fillOpacity="0.7" />
            </svg>
          </div>
        </div>

        <h1 className="font-serif-jp text-[26px] font-medium tracking-[0.16em] mb-2" style={{ color: 'var(--ink-primary)' }}>
          余白 · 年度拾光拼图
        </h1>
        <p className="text-[13px] mb-7 max-w-[380px] mx-auto leading-relaxed" style={{ color: 'var(--ink-secondary)' }}>
          为上千张旅行记忆打造的日系高清拼图工坊。原生保留 Ultra HDR 宽动态高光与小米实况动图，支持超大像素归档与朋友圈九宫格切分。
        </p>

        {isScanning ? (
          <div
            className="rounded-xl p-5 text-left"
            style={{ background: 'var(--paper-subtle)', border: '1px solid var(--hairline)' }}
          >
            <div className="flex items-center gap-2.5 mb-2.5">
              <Loader2 className="w-4 h-4 animate-spin" style={{ color: 'var(--accent-indigo)' }} />
              <span className="text-[13px] font-medium">{scanProgress?.message || '正在读取照片库...'}</span>
            </div>
            <div className="h-1.5 rounded-full overflow-hidden" style={{ background: 'rgba(43,40,37,0.09)' }}>
              <div
                className="h-full rounded-full transition-[width] duration-200 ease-out"
                style={{
                  background: 'var(--accent-indigo)',
                  width: `${scanProgress && scanProgress.total > 0 ? Math.max(4, (scanProgress.done / scanProgress.total) * 100) : 12}%`,
                }}
              />
            </div>
            {scanProgress && scanProgress.total > 1 && (
              <div className="mt-2 text-[11px] tabular" style={{ color: 'var(--ink-muted)' }}>
                {scanProgress.done} / {scanProgress.total} 张已分析（首次扫描自动缓存缩略图与 HDR/实况索引）
              </div>
            )}
          </div>
        ) : (
          <div className="space-y-3">
            {defaultFolder && (
              <button
                className="y-btn y-btn-primary w-full h-[42px] text-[13px]"
                onClick={() => loadFolder(defaultFolder)}
              >
                <Sparkles className="w-4 h-4" />
                载入你的 2026 照片库（{defaultFolder}）
                <ArrowRight className="w-4 h-4 ml-1" />
              </button>
            )}

            <button
              className="y-btn y-btn-subtle w-full h-[38px] text-[13px]"
              onClick={handlePick}
            >
              <FolderOpen className="w-4 h-4" />
              从 Finder 选择其他照片文件夹
            </button>

            <div className="flex items-center gap-2 pt-2">
              <input
                type="text"
                value={manualPath}
                onChange={(e) => setManualPath(e.target.value)}
                onKeyDown={(e) => {
                  if (e.key === 'Enter' && manualPath.trim()) loadFolder(manualPath.trim());
                }}
                placeholder="或粘贴本地文件夹路径，按回车载入..."
                className="flex-1 h-[34px] px-3 rounded-lg text-[12px] outline-none"
                style={{
                  background: 'var(--paper-subtle)',
                  border: '1px solid var(--hairline-strong)',
                  color: 'var(--ink-primary)',
                }}
              />
              <button
                className="y-btn y-btn-subtle h-[34px] px-3"
                disabled={!manualPath.trim()}
                onClick={() => loadFolder(manualPath.trim())}
              >
                载入
              </button>
            </div>

            {scanError && (
              <div className="text-[12px] pt-1" style={{ color: 'var(--accent-persimmon)' }}>
                {scanError}
              </div>
            )}
          </div>
        )}
      </div>
    </div>
  );
};

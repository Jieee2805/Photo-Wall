import React, { useEffect, useRef, useState } from 'react';
import {
  Settings2, FolderOpen,
  Undo2,
  Redo2,
  Shuffle,
  Play,
  Square,
  Sparkles,
  Download,
  Bookmark,
  FolderCheck,
  Hand,
  MousePointer2,
  PanelLeft,
  PanelRight,
  Trash2,
} from 'lucide-react';
import { STYLE_LIST } from '@shared/palettes';
import { prewarmPbrSprites } from '../canvas/pbrProps';
import { useStudioStore } from '../store/useStudioStore';

const STYLE_NAME_MAP: Record<string, string> = Object.fromEntries(STYLE_LIST.map((s) => [s.id, s.name]));

export const TopBar: React.FC = () => {
  const crisp = useStudioStore((s) => s.crispMotion);
  const quality = useStudioStore((s) => s.previewQuality);
  const [settingsOpen, setSettingsOpen] = useState(false);
  const projectWrapRef = useRef<HTMLDivElement>(null);
  const settingsWrapRef = useRef<HTMLDivElement>(null);
  const stats = useStudioStore((s) => s.stats);
  const doc = useStudioStore((s) => s.doc);
  const defaultFolder = useStudioStore((s) => s.defaultFolder);
  const pastLen = useStudioStore((s) => s.past.length);
  const futureLen = useStudioStore((s) => s.future.length);
  const livePreviewAll = useStudioStore((s) => s.livePreviewAll);
  const isScanning = useStudioStore((s) => s.isScanning);
  const interactionMode = useStudioStore((s) => s.interactionMode);
  const leftOpen = useStudioStore((s) => s.leftOpen);
  const rightOpen = useStudioStore((s) => s.rightOpen);

  const loadFolder = useStudioStore((s) => s.loadFolder);
  const undo = useStudioStore((s) => s.undo);
  const redo = useStudioStore((s) => s.redo);
  const shuffleSeed = useStudioStore((s) => s.shuffleSeed);
  const toggleLivePreviewAll = useStudioStore((s) => s.toggleLivePreviewAll);
  const setDoc = useStudioStore((s) => s.setDoc);
  const setExportModalOpen = useStudioStore((s) => s.setExportModalOpen);
  const loadDocumentObject = useStudioStore((s) => s.loadDocumentObject);
  const setInteractionMode = useStudioStore((s) => s.setInteractionMode);
  const toggleLeftPanel = useStudioStore((s) => s.toggleLeftPanel);
  const toggleRightPanel = useStudioStore((s) => s.toggleRightPanel);
  const showToast = useStudioStore((s) => s.showToast);

  const [projectMenuOpen, setProjectMenuOpen] = useState(false);
  const [folderPopoverOpen, setFolderPopoverOpen] = useState(false);
  const [folderDraft, setFolderDraft] = useState('');
  const [projects, setProjects] = useState<Array<{ name: string; fileName: string; styleId: string }>>([]);

  const handlePickFolder = async () => {
    try {
      const res = await fetch('/api/system/pick-folder', { method: 'POST' });
      const data = await res.json();
      if (data.folderPath) {
        await loadFolder(data.folderPath);
      } else {
        setFolderDraft(doc.folderPath || defaultFolder || '');
        setFolderPopoverOpen(true);
      }
    } catch {
      setFolderDraft(doc.folderPath || defaultFolder || '');
      setFolderPopoverOpen(true);
    }
  };

  const handleSaveProject = async () => {
    try {
      const res = await fetch('/api/projects/save', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ name: doc.name, document: doc }),
      });
      if (res.ok) {
        showToast('已保存工程快照');
        fetchProjects();
      }
    } catch {}
  };

  const fetchProjects = async () => {
    try {
      const res = await fetch('/api/projects');
      const data = await res.json();
      setProjects(data.projects || []);
    } catch {}
  };

  useEffect(() => {
    if (projectMenuOpen) fetchProjects();
  }, [projectMenuOpen]);

  useEffect(() => {
    if (!projectMenuOpen && !settingsOpen && !folderPopoverOpen) return;
    const onKey = (e: KeyboardEvent) => {
      if (e.key === 'Escape') {
        setProjectMenuOpen(false);
        setSettingsOpen(false);
        setFolderPopoverOpen(false);
      }
    };
    const onDown = (e: MouseEvent) => {
      const t = e.target as Node;
      if (projectMenuOpen && projectWrapRef.current && !projectWrapRef.current.contains(t)) {
        setProjectMenuOpen(false);
      }
      if (settingsOpen && settingsWrapRef.current && !settingsWrapRef.current.contains(t)) {
        setSettingsOpen(false);
      }
    };
    window.addEventListener('keydown', onKey);
    window.addEventListener('mousedown', onDown);
    return () => {
      window.removeEventListener('keydown', onKey);
      window.removeEventListener('mousedown', onDown);
    };
  }, [projectMenuOpen, settingsOpen, folderPopoverOpen]);

  const handleDeleteProject = async (fileName: string, name: string) => {
    try {
      const res = await fetch(`/api/projects/${encodeURIComponent(fileName)}`, { method: 'DELETE' });
      if (res.ok) {
        setProjects((prev) => prev.filter((p) => p.fileName !== fileName));
        showToast(`已删除工程：${name}`);
      }
    } catch {}
  };

  return (
    <header
      className="h-[52px] shrink-0 px-3 flex items-center justify-between gap-2 relative z-30"
      style={{
        background: 'rgba(252,251,248,0.96)',
        borderBottom: '1px solid var(--hairline)',
        backdropFilter: 'blur(12px)',
      }}
    >
      {/* Left: Brand + Panel Toggle + Folder */}
      <div className="flex items-center gap-2 min-w-0">
        <button
          onClick={toggleLeftPanel}
          className={`y-btn w-[28px] h-[28px] p-0 shrink-0 ${leftOpen ? 'y-btn-ghost' : 'y-btn-active'}`}
          title={leftOpen ? '收起左侧栏' : '展开左侧栏'}
        >
          <PanelLeft className="w-3.5 h-3.5" />
        </button>

        <div className="flex items-center gap-1.5 shrink-0 pr-2" style={{ borderRight: '1px solid var(--hairline)' }}>
          <svg width="20" height="20" viewBox="0 0 24 24" fill="none" aria-hidden="true">
            <rect x="2.5" y="2.5" width="19" height="19" rx="3.5" stroke="#2B2825" strokeWidth="1.5" />
            <rect x="5.5" y="5.5" width="7" height="9" rx="1" fill="#4A6274" fillOpacity="0.86" />
            <rect x="14" y="5.5" width="4.5" height="5" rx="0.8" fill="#B86B4B" fillOpacity="0.82" />
            <rect x="14" y="12" width="4.5" height="6.5" rx="0.8" fill="#6E826B" fillOpacity="0.76" />
            <rect x="5.5" y="16" width="7" height="2.5" rx="0.6" fill="#C9A86B" fillOpacity="0.74" />
          </svg>
          <span className="font-serif-jp text-[15px] font-medium tracking-[0.14em]" style={{ color: 'var(--ink-primary)' }}>
            余白
          </span>
          <span className="text-[9.5px] tracking-[0.2em] hidden xl:inline" style={{ color: 'var(--ink-muted)' }}>
            YOHAKU
          </span>
        </div>

        <div className="relative shrink-0">
          <button
            className="y-btn y-btn-subtle h-[29px] px-2.5 shrink-0 whitespace-nowrap"
            onClick={handlePickFolder}
            disabled={isScanning}
          >
            <FolderOpen className="w-3.5 h-3.5 shrink-0" />
            <span className="text-[11.5px]">{doc.folderPath ? '切换文件夹' : '选择照片'}</span>
          </button>
          {folderPopoverOpen && (
            <div
              className="absolute left-0 mt-1.5 w-[300px] rounded-xl p-2.5 z-50 space-y-2"
              style={{
                background: 'var(--paper-surface)',
                border: '1px solid var(--hairline-strong)',
                boxShadow: '0 10px 32px rgba(43,40,37,0.14)',
              }}
            >
              <div className="text-[11px]" style={{ color: 'var(--ink-secondary)' }}>
                输入照片文件夹路径
              </div>
              <input
                autoFocus
                value={folderDraft}
                onChange={(e) => setFolderDraft(e.target.value)}
                onKeyDown={async (e) => {
                  if (e.key === 'Enter' && folderDraft.trim()) {
                    setFolderPopoverOpen(false);
                    await loadFolder(folderDraft.trim());
                  } else if (e.key === 'Escape') {
                    setFolderPopoverOpen(false);
                  }
                }}
                placeholder="/Users/jie/Pictures/2026"
                className="w-full h-[30px] px-2.5 rounded-lg text-[11.5px] outline-none"
                style={{
                  background: 'var(--paper-subtle)',
                  border: '1px solid var(--hairline-strong)',
                }}
              />
              <div className="flex justify-end gap-1.5">
                <button className="y-btn y-btn-ghost h-[26px] px-2 text-[11px]" onClick={() => setFolderPopoverOpen(false)}>
                  取消
                </button>
                <button
                  className="y-btn y-btn-primary h-[26px] px-3 text-[11px]"
                  disabled={!folderDraft.trim()}
                  onClick={async () => {
                    setFolderPopoverOpen(false);
                    await loadFolder(folderDraft.trim());
                  }}
                >
                  载入
                </button>
              </div>
            </div>
          )}
        </div>

        {stats.total > 0 && (
          <div
            className="hidden xl:flex items-center gap-1.5 px-2.5 h-[26px] rounded-full text-[10.5px] tabular whitespace-nowrap shrink-0"
            style={{ background: 'var(--paper-subtle)', color: 'var(--ink-secondary)', border: '1px solid var(--hairline)' }}
          >
            <FolderCheck className="w-3 h-3 shrink-0" style={{ color: 'var(--accent-matcha)' }} />
            <span className="max-w-[78px] truncate" title={doc.folderPath}>
              {doc.folderPath.split('/').filter(Boolean).pop()}
            </span>
            <span className="opacity-30">·</span>
            <span>{stats.total}</span>
            {stats.hdrCount > 0 && (
              <span style={{ color: 'var(--accent-gold)' }}>{stats.hdrCount} HDR</span>
            )}
            {stats.liveCount > 0 && (
              <span style={{ color: 'var(--accent-persimmon)' }}>{stats.liveCount} Live</span>
            )}
          </div>
        )}
      </div>

      {/* Center: Mode Switch + Actions */}
      <div className="flex items-center gap-1.5 shrink-0">
        {/* Browse vs Edit Segmented Control */}
        <div className="y-segmented" role="group" aria-label="画布交互模式">
          <button
            type="button"
            data-active={interactionMode === 'pan'}
            onClick={() => setInteractionMode('pan')}
            className="y-segmented-btn"
            title="浏览模式 (H)：拖拽画布自由平移，防止误碰照片"
          >
            <Hand className="w-3 h-3" />
            浏览
          </button>
          <button
            type="button"
            data-active={interactionMode === 'edit'}
            onClick={() => setInteractionMode('edit')}
            className="y-segmented-btn"
            title="编辑模式 (V)：直接拖拽照片调整位置、旋转与吸附换位"
          >
            <MousePointer2 className="w-3 h-3" />
            编辑
          </button>
        </div>

        <span className="w-px h-4 mx-0.5" style={{ background: 'var(--hairline-strong)' }} />

        <button
          className="y-btn y-btn-ghost w-[28px] h-[28px] p-0 shrink-0"
          onClick={undo}
          disabled={pastLen === 0}
          title="撤销 (Cmd+Z)"
        >
          <Undo2 className="w-3.5 h-3.5" />
        </button>
        <button
          className="y-btn y-btn-ghost w-[28px] h-[28px] p-0 shrink-0"
          onClick={redo}
          disabled={futureLen === 0}
          title="重做 (Cmd+Shift+Z)"
        >
          <Redo2 className="w-3.5 h-3.5" />
        </button>

        <button
          className="y-btn y-btn-ghost h-[29px] px-2 whitespace-nowrap shrink-0 text-[11.5px]"
          onClick={shuffleSeed}
          disabled={stats.total === 0}
          title="使用新的随机种子重新排版"
        >
          <Shuffle className="w-3.5 h-3.5 shrink-0" />
          <span className="hidden lg:inline">换一版</span>
        </button>

        <button
          className={`y-btn h-[29px] px-2.5 whitespace-nowrap shrink-0 text-[11.5px] ${livePreviewAll ? 'y-btn-active' : 'y-btn-ghost'}`}
          onClick={toggleLivePreviewAll}
          disabled={stats.liveCount === 0}
          title="在画布上播放当前视口内实况动态照片（最多 16 路）"
          style={livePreviewAll ? { background: 'var(--accent-persimmon-soft)', color: '#8F492C', borderColor: 'rgba(184,107,75,0.34)' } : undefined}
        >
          {livePreviewAll ? <Square className="w-3 h-3 fill-current shrink-0" /> : <Play className="w-3.5 h-3.5 shrink-0" />}
          <span>{livePreviewAll ? '停止实况' : '实况预览'}</span>
        </button>

        <button
          className={`y-btn h-[29px] px-2.5 whitespace-nowrap shrink-0 text-[11.5px] ${doc.tone.hdrEnabled ? 'y-btn-active' : 'y-btn-ghost'}`}
          onClick={() => {
            const next = !doc.tone.hdrEnabled;
            setDoc((p) => ({ ...p, tone: { ...p.tone, hdrEnabled: next } }));
            showToast(next ? '已开启原生 HDR 预览' : '已切换为 SDR 预览，仍可导出 HDR');
          }}
          title="切换 HDR 预览，导出动态范围由所选格式决定"
          style={doc.tone.hdrEnabled ? { background: 'rgba(169,134,71,0.14)', color: '#7D5F24', borderColor: 'rgba(169,134,71,0.38)' } : undefined}
        >
          <Sparkles className="w-3.5 h-3.5 shrink-0" />
          <span>真 HDR {doc.tone.hdrEnabled ? '开' : '关'}</span>
        </button>
      </div>

      {/* Right: Save + Export + Panel Toggle */}
      <div className="flex items-center gap-1.5 relative shrink-0">
        <div className="relative" ref={projectWrapRef}>
          <button
            className="y-btn y-btn-subtle h-[29px] px-2.5 whitespace-nowrap shrink-0 text-[11.5px]"
            onClick={() => { setSettingsOpen(false); setProjectMenuOpen((v) => !v); }}
          >
            <Bookmark className="w-3.5 h-3.5" />
            <span className="hidden sm:inline">工程</span>
          </button>
          {projectMenuOpen && (
            <div
              className="popover-panel absolute right-0 top-full mt-1.5 w-[256px] rounded-xl p-2 z-50"
              style={{
                background: 'var(--paper-surface)',
                border: '1px solid var(--hairline-strong)',
                boxShadow: '0 10px 32px rgba(43,40,37,0.14)',
              }}
            >
              <button
                className="y-btn y-btn-primary w-full h-[30px] mb-2"
                disabled={stats.total === 0}
                onClick={handleSaveProject}
              >
                保存当前工程快照
              </button>
              <div className="text-[11px] px-1 mb-1" style={{ color: 'var(--ink-muted)' }}>
                已保存的工程 ({projects.length})
              </div>
              <div className="max-h-[200px] overflow-y-auto space-y-1">
                {projects.length === 0 && (
                  <div className="text-[11px] px-1 py-2" style={{ color: 'var(--ink-faint)' }}>
                    暂无保存的工程
                  </div>
                )}
                {projects.map((pr) => (
                  <div
                    key={pr.fileName}
                    className="group flex items-center gap-1 px-2 py-1.5 rounded-lg hover:bg-[rgba(43,40,37,0.05)] transition-colors"
                  >
                    <button
                      className="flex-1 min-w-0 text-left cursor-pointer"
                      onClick={async () => {
                        const res = await fetch(`/api/projects/${encodeURIComponent(pr.fileName)}`);
                        const data = await res.json();
                        if (data.document) await loadDocumentObject(data.document);
                        setProjectMenuOpen(false);
                      }}
                    >
                      <div className="text-[12px] font-medium truncate">{pr.name}</div>
                      <div className="text-[10px]" style={{ color: 'var(--ink-muted)' }}>
                        {STYLE_NAME_MAP[pr.styleId] || pr.styleId}
                      </div>
                    </button>
                    <button
                      type="button"
                      className="y-btn y-btn-ghost w-6 h-6 p-0 opacity-0 group-hover:opacity-100 shrink-0"
                      title="删除此工程快照"
                      onClick={() => handleDeleteProject(pr.fileName, pr.name)}
                    >
                      <Trash2 className="w-3 h-3" style={{ color: 'var(--accent-persimmon)' }} />
                    </button>
                  </div>
                ))}
              </div>
            </div>
          )}
        </div>

        <div className="relative" ref={settingsWrapRef}>
          <button
            className={`y-btn w-[29px] h-[29px] p-0 shrink-0 ${settingsOpen ? 'y-btn-active' : 'y-btn-ghost'}`}
            aria-label="预览设置"
            title="预览设置"
            onClick={() => { setProjectMenuOpen(false); setSettingsOpen((v) => !v); }}
          >
            <Settings2 className="w-3.5 h-3.5" />
          </button>
          {settingsOpen && (
            <div
              className="popover-panel absolute right-0 top-full mt-1.5 w-[264px] rounded-xl p-3.5 z-50 space-y-3"
              style={{
                background: 'var(--paper-surface)',
                border: '1px solid var(--hairline-strong)',
                boxShadow: '0 10px 32px rgba(43,40,37,0.14)',
              }}
            >
              <div className="flex items-center justify-between">
                <span className="text-[12px] font-medium" style={{ color: 'var(--ink-primary)' }}>预览设置</span>
                <button className="y-btn y-btn-ghost h-[22px] px-2 text-[10.5px]" onClick={() => setSettingsOpen(false)}>
                  完成
                </button>
              </div>
              <div className="grid grid-cols-3 gap-1 p-0.5 rounded-lg" style={{ background: 'var(--stone-surface)' }}>
                {(['fast', 'hd', 'original'] as const).map((q, i) => (
                  <button
                    key={q}
                    type="button"
                    className={`y-btn h-[26px] text-[11px] rounded-md ${quality === q ? 'y-btn-active' : 'y-btn-ghost'}`}
                    style={quality === q ? { background: 'var(--paper-surface)', color: 'var(--ink-primary)', borderColor: 'var(--hairline-strong)', boxShadow: '0 1px 2px rgba(43,40,37,0.1)' } : undefined}
                    onClick={() => useStudioStore.getState().setPreviewQuality(q)}
                  >
                    {['流畅', '高清', '原图'][i]}
                  </button>
                ))}
              </div>
              <label className="flex items-start gap-2 cursor-pointer select-none">
                <input
                  type="checkbox"
                  checked={crisp}
                  className="mt-0.5 accent-[#4A6274]"
                  onChange={(e) => {
                    localStorage.setItem('yo-crisp', e.target.checked ? '1' : '0');
                    useStudioStore.setState({ crispMotion: e.target.checked });
                  }}
                />
                <span className="text-[11.5px] leading-snug" style={{ color: 'var(--ink-primary)' }}>
                  移动时保持高清背景
                  <span className="block text-[10px] mt-0.5" style={{ color: 'var(--ink-muted)' }}>
                    仅影响预览，平移缩放时持续重绘细节。
                  </span>
                </span>
              </label>
              <div className="pt-2.5 space-y-1.5" style={{ borderTop: '1px solid var(--hairline)' }}>
                <div className="text-[10px] tracking-[0.06em] font-medium" style={{ color: 'var(--ink-muted)' }}>
                  实验性功能 (Beta)
                </div>
                <label className="flex items-start gap-2 cursor-pointer select-none">
                  <input
                    type="checkbox"
                    checked={doc.materialRenderMode === 'pbr3d'}
                    className="mt-0.5 accent-[#4A6274]"
                    onChange={(e) => {
                      const nextMode = e.target.checked ? 'pbr3d' : 'classic2d';
                      setDoc((p) => {
                        const updated = { ...p, materialRenderMode: nextMode as 'classic2d' | 'pbr3d' };
                        if (nextMode === 'pbr3d') prewarmPbrSprites(updated);
                        return updated;
                      });
                      showToast(
                        nextMode === 'pbr3d'
                          ? '已开启 3D 实体材质 (Beta)：固定物与胶卷暗盒切换为 Metal PBR 渲染'
                          : '已切回经典手绘材质（默认）'
                      );
                    }}
                  />
                  <span className="text-[11.5px] leading-snug" style={{ color: 'var(--ink-primary)' }}>
                    <span className="inline-flex items-center gap-1.5">
                      <span>3D 实体材质</span>
                      <span
                        className="px-1.5 py-[1px] rounded text-[9px] font-semibold tracking-[0.04em]"
                        style={{ background: 'rgba(74,98,116,0.14)', color: 'var(--accent-indigo)' }}
                      >
                        Beta
                      </span>
                    </span>
                    <span className="block text-[10px] mt-0.5" style={{ color: 'var(--ink-muted)' }}>
                      开启后使用 macOS Metal 3D PBR 渲染固定物与胶卷暗盒；默认关闭，使用经典手绘材质。
                    </span>
                  </span>
                </label>
              </div>
            </div>
          )}
        </div>
        <button
          className="y-btn y-btn-primary h-[30px] px-3.5 whitespace-nowrap shrink-0 text-[11.5px]"
          disabled={stats.total === 0}
          onClick={() => setExportModalOpen(true)}
        >
          <Download className="w-3.5 h-3.5" />
          导出大图
        </button>

        <button
          onClick={toggleRightPanel}
          className={`y-btn w-[28px] h-[28px] p-0 shrink-0 ${rightOpen ? 'y-btn-ghost' : 'y-btn-active'}`}
          title={rightOpen ? '收起右侧参数栏' : '展开右侧参数栏'}
        >
          <PanelRight className="w-3.5 h-3.5" />
        </button>
      </div>
    </header>
  );
};

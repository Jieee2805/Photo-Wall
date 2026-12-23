import React, { useEffect, useMemo, useState } from 'react';
import { X, Download, FolderOpen, CheckCircle2, AlertTriangle, Loader2, Sparkles, Film, Check, Smartphone } from 'lucide-react';
import { computeExportDimensions } from '@shared/layoutEngine';
import { exportSizes,type JpegMeasurement } from '@shared/exportSizes';
import { computeSlices } from '@shared/slicing';
import type {
  ExportProgressEvent,
  LiveChoreography,
  LiveExportFormat,
  StaticExportFormat,
} from '@shared/types';
import { useStudioStore } from '../store/useStudioStore';

function formatMB(mb: number): string {
  if (mb >= 1000) return `${(mb / 1000).toFixed(2)} GB`;
  if (mb >= 100) return `${Math.round(mb)} MB`;
  return `${mb.toFixed(1)} MB`;
}

export const ExportModal: React.FC = () => {
  const open = useStudioStore((s) => s.exportModalOpen);
  const setOpen = useStudioStore((s) => s.setExportModalOpen);
  const setMomentsPreviewOpen = useStudioStore((s) => s.setMomentsPreviewOpen);
  const doc = useStudioStore((s) => s.doc);
  const photos = useStudioStore((s) => s.photos);
  const placed = useStudioStore((s) => s.placed);
  const decorations = useStudioStore((s) => s.decorations);
  const stats = useStudioStore((s) => s.stats);

  const [staticFormats, setStaticFormats] = useState<StaticExportFormat[]>(['uhdr-jpeg']);
  const [liveFormats, setLiveFormats] = useState<LiveExportFormat[]>([]);
  const [jpegQuality, setJpegQuality] = useState(0.92);
  const [videoMaxEdgePx, setVideoMaxEdgePx] = useState(1920);
  const [videoDurationSec, setVideoDurationSec] = useState(3.0);
  const [videoChoreography, setVideoChoreography] = useState<LiveChoreography>('wave');
  const [motionSDR,setMotionSDR]=useState(false);
  const [playbackEV,setPlaybackEV]=useState(0);
  const [videoTransfer, setVideoTransfer] = useState<'pq' | 'hlg'>('pq');
  const [appleLiveCoverFormat, setAppleLiveCoverFormat] = useState<'heic' | 'jpeg'>('heic');
  const [liveCoverMaxEdge, setLiveCoverMaxEdge] = useState<number | null>(null);
  const [importingPath, setImportingPath] = useState<string | null>(null);
  const [importDone, setImportDone] = useState<Record<string, boolean>>({});
  const showToast = useStudioStore((s) => s.showToast);

  const [jobState, setJobState] = useState<ExportProgressEvent | null>(null);
  const [isStarting, setIsStarting] = useState(false);
  const [selectedSliceIndices, setSelectedSliceIndices] = useState<number[]>([]);

  const dims = useMemo(() => computeExportDimensions(doc, placed), [doc, placed]);
  const slices = useMemo(() => computeSlices(dims.canvasWidthPx, dims.canvasHeightPx, doc.slice), [dims, doc.slice]);

  useEffect(() => {
    if (!open) return;
    setSelectedSliceIndices(slices.map((s) => s.index));
    if (dims.exceedsJpegLimit && staticFormats.includes('uhdr-jpeg') && !doc.slice.enabled) {
      setStaticFormats(['bigtiff', 'deepzoom']);
    }
  }, [open, slices.length]);

  const [probing,setProbing]=useState(false);
  const [probeError,setProbeError]=useState('');
  const probeInput=useMemo(()=>({document:doc,placed,decorations,jpegQuality,
    photos:photos.map(({id})=>({id}))}),[doc,placed,decorations,jpegQuality,photos]);
  const [trial,setTrial]=useState<{input:typeof probeInput;mb:JpegMeasurement}>();
  const measured=trial?.input===probeInput?trial.mb:undefined;
  const measure=async()=>{
    setProbing(true);setProbeError('');
    try{
      const response=await fetch('/api/estimate-jpeg',{method:'POST',headers:{'Content-Type':'application/json'},
        body:JSON.stringify(probeInput)});
      const data=await response.json();
      if(!response.ok)throw new Error(data.error||'试编码失败');
      setTrial({input:probeInput,mb:data});
    }catch(e){setProbeError(e instanceof Error?e.message:'试编码失败')}
    finally{setProbing(false)}
  };

  if (!open) return null;

  const toggleStatic = (f: StaticExportFormat) => {
    setStaticFormats((prev) => (prev.includes(f) ? prev.filter((x) => x !== f) : [...prev, f]));
  };
  const toggleLive = (f: LiveExportFormat) => {
    setLiveFormats((prev) => (prev.includes(f) ? prev.filter((x) => x !== f) : [...prev, f]));
  };

  const applyPreset = (id: 'wechat-hdr' | 'wechat-live' | 'giga' | 'video-hdr') => {
    if (id === 'wechat-hdr') {
      setStaticFormats(['uhdr-jpeg']);
      setLiveFormats([]);
    } else if (id === 'wechat-live') {
      setStaticFormats(['uhdr-jpeg']);
      setLiveFormats(['motion-jpg', 'apple-live']);
    } else if (id === 'giga') {
      setStaticFormats(['bigtiff', 'deepzoom']);
      setLiveFormats([]);
    } else if (id === 'video-hdr') {
      setStaticFormats([]);
      setLiveFormats(['video-hdr-mp4']);
      setVideoMaxEdgePx(3840);
    }
  };

  const startExport = async () => {
    if (staticFormats.length === 0 && liveFormats.length === 0) return;
    setIsStarting(true);
    setJobState(null);
    try {
      const res = await fetch('/api/export', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          document: doc,
          photos,
          placed,
          decorations,
          staticFormats,
          liveFormats,
          jpegQuality,
          videoMaxEdgePx,
          videoDurationSec,
          videoChoreography,
          videoTransfer, motionSDR, playbackEV,
          appleLiveCoverFormat,
          liveCoverMaxEdge,
          selectedSliceIndices:
            doc.slice.enabled && slices.length > 1 && selectedSliceIndices.length > 0 && selectedSliceIndices.length < slices.length
              ? selectedSliceIndices
              : undefined,
        }),
      });
      const data = await res.json();
      if (!res.ok) throw new Error(data.error || '启动导出失败');

      const es = new EventSource(`/api/export/${data.jobId}/events`);
      es.onmessage = (ev) => {
        try {
          const parsed = JSON.parse(ev.data) as ExportProgressEvent;
          setJobState(parsed);
          if (parsed.status === 'completed' || parsed.status === 'error') {
            es.close();
          }
        } catch {}
      };
      es.onerror = () => es.close();
    } catch (err: any) {
      setJobState({
        jobId: 'err',
        status: 'error',
        stage: '导出错误',
        percent: 0,
        currentSlice: 0,
        totalSlices: 1,
        message: err?.message || '未知错误',
        outputFiles: [],
        error: err?.message,
      });
    } finally {
      setIsStarting(false);
    }
  };

  const reveal = async (targetPath: string) => {
    await fetch('/api/system/reveal', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ targetPath }),
    });
  };

  const importToPhotos = async (targetPath: string) => {
    setImportingPath(targetPath);
    try {
      const res = await fetch('/api/system/import-photos', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ targetPath }),
      });
      const data = await res.json();
      if (!res.ok) throw new Error(data.error || '导入失败');
      setImportDone((prev) => ({ ...prev, [targetPath]: true }));
      showToast('已将实况照片导入 macOS「照片」App');
    } catch (err: any) {
      showToast(err?.message || '导入 macOS 照片失败');
    } finally {
      setImportingPath(null);
    }
  };

  const isRunning = isStarting || jobState?.status === 'running' || jobState?.status === 'queued';
  const formatBytes = (b: number) => {
    if (b >= 1e9) return `${(b / 1e9).toFixed(2)} GB`;
    if (b >= 1e6) return `${(b / 1e6).toFixed(1)} MB`;
    return `${Math.round(b / 1024)} KB`;
  };

  const est = dims.estimatedSizes;
  const sizes=exportSizes(slices,{quality:jpegQuality,edge:videoMaxEdgePx,seconds:videoDurationSec,
    hdr:doc.tone.hdrEnabled,motionSDR,formats:staticFormats,measured,
    appleCoverFormat:appleLiveCoverFormat,liveCoverMaxEdge});
  const range=(key:'hdr'|'sdr'|'heic'|'motion'|'apple'|'pq'|'sdrVideo')=>{
    const values=sizes.map(s=>s[key]);
    if(measured&&(key==='hdr'||key==='sdr'))return '试编码 '+formatBytes(values[0]*1e6);
    const spread=key==='motion'&&sizes[0].measuredCover?.3*sizes[0].motionVideo/values[0]:.24;
    const lo=Math.min(...values)*(1-spread),hi=Math.max(...values)*(1+spread);
    return (slices.length>1?'每片 ':'')+'约 '+formatMB(lo)+' – '+formatMB(hi);
  };

  const staticGroups: Array<{ label: string; cols: string; items: Array<[StaticExportFormat, string, string, string]> }> = [
    {
      label: '高动态 HDR',
      cols: 'grid-cols-1 sm:grid-cols-3',
      items: [
        ['uhdr-jpeg', 'Ultra HDR JPEG', 'ISO Gain Map 通用高清（始终含真 HDR）', range('hdr')],
        ['hdr-heic', 'HDR HEIC', 'Apple 原生高动态（>12K 自动分块）', range('heic')],
        ['hdr-png16', '16-bit HDR PNG', 'PQ 广色域母片（≤16K 单通道）', `≈ ${formatMB(est.png16MB)}`],
      ],
    },
    {
      label: '超大像素归档',
      cols: 'grid-cols-2',
      items: [
        ['bigtiff', 'BigTIFF 超大像素', '突破 65K · LZW 印刷级', `≈ ${formatMB(est.bigtiffMB)}`],
        ['deepzoom', 'Deep Zoom 网页', '无限放大交互看图包', `≈ ${formatMB(est.uhdrJpegMB * 1.45)}`],
      ],
    },
    {
      label: '标准兼容 SDR',
      cols: 'grid-cols-2',
      items: [
        ['sdr-jpeg', '标准 JPEG (SDR)', '轻量兼容 · 不含 HDR Gain Map', range('sdr')],
        ['sdr-png', '无损 PNG (SDR)', '高兼容性标准格式', `≈ ${formatMB(est.sdrPngMB)}`],
      ],
    },
  ];

  const coverResNote = liveCoverMaxEdge ? `${Math.round(liveCoverMaxEdge / 1024)}K 封面` : '与画布一致原分辨率';
  const motionCoverNote = !liveCoverMaxEdge && doc.tone.hdrEnabled && staticFormats.includes('uhdr-jpeg')
    ? '复用全尺寸静图封面'
    : coverResNote;
  const appleFmtLabel = appleLiveCoverFormat === 'jpeg' ? 'JPEG (.jpg)' : 'HEIF (.heic)';
  const appleCoverNote = `${appleFmtLabel} · ${coverResNote} · 单文件无散落 .mov`;
  const liveOptions: Array<[LiveExportFormat, string, string, string]> = [
    ['motion-jpg', '小米 / 安卓动态照片 (.jpg)', `${motionCoverNote} + 内嵌 MP4 实况`, range('motion')],
    ['apple-live', 'Apple 实况照片 (.livp 单文件)', appleCoverNote, range('apple')],
    ['video-hdr-mp4', '10-bit HDR 动态视频 (.mp4)', 'HEVC Main10 BT.2020 广色域', range('pq')],
    ['video-sdr-mp4', '高兼容动态视频 (.mp4)', 'H.264 Rec.709 朋友圈直发', range('sdrVideo')],
  ];

  return (
    <div
      className="y-backdrop fixed inset-0 z-50 flex items-center justify-center p-4"
      style={{ background: 'rgba(38,34,29,0.44)', backdropFilter: 'blur(6px)' }}
      onClick={() => !isRunning && setOpen(false)}
    >
      <div
        className="y-modal-panel w-full max-w-[700px] max-h-[88vh] rounded-2xl flex flex-col overflow-hidden"
        style={{
          background: 'var(--paper-surface)',
          border: '1px solid var(--hairline-strong)',
          boxShadow: '0 28px 72px rgba(28,24,20,0.24)',
        }}
        onClick={(e) => e.stopPropagation()}
      >
        {/* Header */}
        <div className="px-5 py-4 flex items-center justify-between" style={{ borderBottom: '1px solid var(--hairline)' }}>
          <div>
            <h2 className="font-serif-jp text-[18px] font-medium tracking-[0.06em]">导出高质量成片</h2>
            <p className="text-[11.5px] tabular mt-0.5" style={{ color: 'var(--ink-secondary)' }}>
              {dims.canvasWidthPx.toLocaleString()} × {dims.canvasHeightPx.toLocaleString()} px · {dims.megapixels.toFixed(0)} MP · {dims.qualityTierLabel}
              {doc.slice.enabled ? ` · 切分 ${slices.length} 张` : ''}
              {staticFormats.some((f) => f === 'uhdr-jpeg' || f === 'hdr-heic' || f === 'hdr-png16')
                ? ' · 真 HDR (ISO Gain Map)'
                : doc.tone.hdrEnabled
                ? ' · HDR 开'
                : ' · SDR'}
            </p>
          </div>
          <button className="y-btn y-btn-ghost w-8 h-8 p-0 rounded-full" onClick={() => !isRunning && setOpen(false)}>
            <X className="w-4 h-4" />
          </button>
        </div>

        {/* Body */}
        <div className="flex-1 overflow-y-auto y-scroll-panel p-5 pr-6 space-y-5">
          {/* Quick Presets */}
          <div>
            <div className="text-[11px] font-medium mb-2" style={{ color: 'var(--ink-secondary)' }}>快捷方案</div>
            <div className="grid grid-cols-2 sm:grid-cols-4 gap-2">
              {(
                [
                  ['wechat-hdr', '超清 HDR 静图', 'ISO Gain Map'],
                  ['wechat-live', '实况动图套装', '小米 + Apple'],
                  ['giga', '超大像素归档', 'BigTIFF + 网页缩放'],
                  ['video-hdr', '4K HDR 动态视频', '10-bit HEVC'],
                ] as const
              ).map(([id, title, sub]) => (
                <button
                  key={id}
                  onClick={() => applyPreset(id)}
                  className="y-chip text-left p-2.5 rounded-xl cursor-pointer hover:border-[rgba(74,98,116,0.38)]"
                  style={{ background: 'var(--paper-subtle)', border: '1px solid var(--hairline-strong)' }}
                >
                  <div className="text-[11.5px] font-medium">{title}</div>
                  <div className="text-[10px]" style={{ color: 'var(--ink-muted)' }}>{sub}</div>
                </button>
              ))}
            </div>
          </div>

          {dims.exceedsJpegLimit && !doc.slice.enabled && (
            <div
              className="flex items-start gap-2.5 p-3 rounded-xl text-[11.5px]"
              style={{ background: 'var(--accent-persimmon-soft)', color: '#7D422B', border: '1px solid rgba(184,107,75,0.28)' }}
            >
              <AlertTriangle className="w-4 h-4 shrink-0 mt-0.5" />
              <div>
                当前画布单边超过 JPEG 65,500 px 上限。建议选择 <strong>BigTIFF 超大像素格式</strong>、<strong>Deep Zoom 交互网页</strong>，或开启九宫格切分导出！
              </div>
            </div>
          )}

          <div className="flex gap-3 items-center text-[11px] leading-relaxed" style={{color:'var(--ink-secondary)'}}>
            <div className="flex-1">
              {probeError|| (measured?'JPEG 已按当前画布试编码。':'大小随纹理与画质变化，预估范围仅供参考。')}
              {liveFormats.includes('motion-jpg')&&sizes.length===1&&
                <div>安卓实况 · {sizes[0].measuredCover?'已测':''}封面 {formatMB(sizes[0].cover)} ＋ 视频约 {formatMB(sizes[0].motionVideo)}</div>}
            </div>
            {!doc.slice.enabled&&Math.max(dims.canvasWidthPx,dims.canvasHeightPx)<=12000&&
              <button className="y-btn px-3 py-1.5 text-[11px]" disabled={isRunning||probing||!!measured}
                title="用当前画布完整编码一次，耗时接近导出静图，不保存成片" onClick={measure}>
                {probing?'正在试编码…':measured?'试编码完成':'试编码 JPEG'}</button>}
          </div>

          {/* Slice Selection Grid (when slicing enabled) */}
          {doc.slice.enabled && slices.length > 1 && (
            <div className="p-3 rounded-xl space-y-2" style={{ background: 'var(--paper-subtle)', border: '1px solid var(--hairline)' }}>
              <div className="flex items-center justify-between gap-2 text-[11px]">
                <span className="font-medium">
                  选择导出切片（{selectedSliceIndices.length} / {slices.length}）
                </span>
                <div className="flex items-center gap-2 text-[10.5px]">
                  <button type="button" className="cursor-pointer hover:underline" style={{ color: 'var(--accent-indigo)' }} onClick={() => setSelectedSliceIndices(slices.map((s) => s.index))}>
                    全选
                  </button>
                  <button
                    type="button"
                    className="cursor-pointer hover:underline"
                    style={{ color: 'var(--accent-indigo)' }}
                    onClick={() => {
                      const mid = slices[Math.floor(slices.length / 2)];
                      if (mid) setSelectedSliceIndices([mid.index]);
                    }}
                  >
                    仅中心
                  </button>
                  <button
                    type="button"
                    className="cursor-pointer hover:underline"
                    style={{ color: 'var(--ink-muted)' }}
                    onClick={() => setSelectedSliceIndices(slices.map((s) => s.index).filter((i) => !selectedSliceIndices.includes(i)))}
                  >
                    反选
                  </button>
                  <button
                    type="button"
                    className="y-btn y-btn-subtle h-[22px] px-2 text-[10px]"
                    onClick={() => {
                      setOpen(false);
                      setMomentsPreviewOpen(true);
                    }}
                  >
                    <Smartphone className="w-3 h-3" />
                    实景预览
                  </button>
                </div>
              </div>
              <div className="grid gap-1.5" style={{ gridTemplateColumns: `repeat(${doc.slice.cols}, minmax(0, 1fr))` }}>
                {slices.map((s) => {
                  const on = selectedSliceIndices.includes(s.index);
                  return (
                    <button
                      key={s.index}
                      type="button"
                      onClick={() =>
                        setSelectedSliceIndices((prev) =>
                          prev.includes(s.index) ? prev.filter((x) => x !== s.index) : [...prev, s.index].sort((a, b) => a - b)
                        )
                      }
                      className={`y-chip h-[28px] rounded-md text-[10.5px] tabular cursor-pointer ${on ? 'y-chip-selected border' : 'border border-[var(--hairline)] bg-[var(--paper-surface)] opacity-55'}`}
                    >
                      {s.label}
                    </button>
                  );
                })}
              </div>
            </div>
          )}

          {/* Static Formats (grouped cleanly into HDR / Gigapixel / SDR) */}
          <div className="space-y-3">
            <div className="flex items-center justify-between">
              <span className="flex items-center gap-1.5 text-[11.5px] font-medium" style={{ color: 'var(--ink-primary)' }}>
                <Sparkles className="w-3.5 h-3.5" style={{ color: 'var(--accent-gold)' }} />
                静态高清格式（可多选 · Metal 并行单次合成）
              </span>
              <span className="text-[10.5px] tabular" style={{ color: 'var(--ink-muted)' }}>
                单张均约 {dims.avgPhotoWidthPx}×{dims.avgPhotoHeightPx} px
              </span>
            </div>
            {staticGroups.map((grp) => (
              <div key={grp.label} className="space-y-1.5">
                <div className="text-[10px] tracking-[0.04em]" style={{ color: 'var(--ink-muted)' }}>{grp.label}</div>
                <div className={`grid ${grp.cols} gap-2`}>
                  {grp.items.map(([fmt, title, desc, sizeEst]) => {
                    const checked = staticFormats.includes(fmt);
                    return (
                      <button
                        key={fmt}
                        onClick={() => toggleStatic(fmt)}
                        className="y-chip relative text-left p-2.5 rounded-xl cursor-pointer"
                        style={{
                          background: checked ? 'var(--accent-indigo-soft)' : 'var(--paper-subtle)',
                          border: checked ? '1.5px solid rgba(74,98,116,0.52)' : '1px solid var(--hairline)',
                        }}
                      >
                        <div className="flex items-start justify-between gap-1">
                          <div className="text-[11.5px] font-medium" style={{ color: checked ? 'var(--accent-indigo)' : 'var(--ink-primary)' }}>
                            {title}
                          </div>
                          {checked && (
                            <span className="w-4 h-4 rounded-full flex items-center justify-center shrink-0" style={{ background: 'var(--accent-indigo)', color: '#FAF8F3' }}>
                              <Check className="w-2.5 h-2.5" />
                            </span>
                          )}
                        </div>
                        <div className="text-[10px] mt-0.5" style={{ color: 'var(--ink-muted)' }}>{desc}</div>
                        <div className="text-[10px] tabular font-medium mt-1.5" style={{ color: checked ? 'var(--accent-indigo)' : 'var(--ink-secondary)' }}>
                          {sizeEst}
                        </div>
                      </button>
                    );
                  })}
                </div>
              </div>
            ))}
          </div>

          {/* Live Formats */}
          <div>
            <div className="flex items-center gap-1.5 text-[11.5px] font-medium mb-2" style={{ color: 'var(--ink-primary)' }}>
              <Film className="w-3.5 h-3.5" style={{ color: 'var(--accent-persimmon)' }} />
              实况动图与视频格式（当前含 {stats.liveCount} 张实况源图，可多选）
            </div>
            <div className="grid grid-cols-1 sm:grid-cols-2 gap-2">
              {liveOptions.map(([fmt, title, desc, sizeEst]) => {
                const checked = liveFormats.includes(fmt);
                return (
                  <button
                    key={fmt}
                    onClick={() => toggleLive(fmt)}
                    className="y-chip relative text-left p-2.5 rounded-xl cursor-pointer"
                    style={{
                      background: checked ? 'var(--accent-persimmon-soft)' : 'var(--paper-subtle)',
                      border: checked ? '1.5px solid rgba(184,107,75,0.52)' : '1px solid var(--hairline)',
                    }}
                  >
                    <div className="flex items-start justify-between gap-2">
                      <div className="text-[11.5px] font-medium" style={{ color: checked ? '#8B4B30' : 'var(--ink-primary)' }}>
                        {title}
                      </div>
                      {checked && (
                        <span className="w-4 h-4 rounded-full flex items-center justify-center shrink-0" style={{ background: 'var(--accent-persimmon)', color: '#FAF8F3' }}>
                          <Check className="w-2.5 h-2.5" />
                        </span>
                      )}
                    </div>
                    <div className="text-[10px] mt-0.5" style={{ color: 'var(--ink-muted)' }}>{desc}</div>
                    <div className="text-[10px] tabular font-medium mt-1" style={{ color: checked ? '#8B4B30' : 'var(--ink-secondary)' }}>
                      {sizeEst}
                    </div>
                  </button>
                );
              })}
            </div>

            {liveFormats.length > 0 && (
              <div className="mt-3 p-3 rounded-xl grid grid-cols-2 sm:grid-cols-4 gap-3 text-[11px]" style={{ background: 'var(--paper-subtle)', border: '1px solid var(--hairline)' }}>
                <div>
                  <div className="mb-1" style={{ color: 'var(--ink-muted)' }}>动态清晰度</div>
                  <select value={videoMaxEdgePx} onChange={(e) => setVideoMaxEdgePx(Number(e.target.value))} className="w-full h-[28px] rounded-md px-1.5" style={{ background: 'var(--paper-surface)', border: '1px solid var(--hairline-strong)' }}>
                    <option value={1280}>720p 轻量</option>
                    <option value={1920}>1080p 高清</option>
                    <option value={2560}>2K 细腻</option>
                    <option value={3840}>4K 超清</option>
                  </select>
                </div>
                <div>
                  <div className="mb-1" style={{ color: 'var(--ink-muted)' }}>时长</div>
                  <select value={videoDurationSec} onChange={(e) => setVideoDurationSec(Number(e.target.value))} className="w-full h-[28px] rounded-md px-1.5" style={{ background: 'var(--paper-surface)', border: '1px solid var(--hairline-strong)' }}>
                    <option value={2.0}>2 秒</option>
                    <option value={3.0}>3 秒</option>
                    <option value={4.5}>4.5 秒</option>
                    <option value={6.0}>6 秒</option>
                  </select>
                </div>
                <div>
                  <div className="mb-1" style={{ color: 'var(--ink-muted)' }}>动态编排</div>
                  <select value={videoChoreography} onChange={(e) => setVideoChoreography(e.target.value as any)} className="w-full h-[28px] rounded-md px-1.5" style={{ background: 'var(--paper-surface)', border: '1px solid var(--hairline-strong)' }}>
                    <option value="wave">浪涌错峰</option>
                    <option value="twinkle">星光闪烁</option>
                    <option value="sync">全体同步</option>
                  </select>
                </div>
                <div>
                  <div className="mb-1" style={{ color: 'var(--ink-muted)' }}>HDR 曲线</div>
                  <select value={videoTransfer} onChange={(e) => setVideoTransfer(e.target.value as any)} className="w-full h-[28px] rounded-md px-1.5" style={{ background: 'var(--paper-surface)', border: '1px solid var(--hairline-strong)' }}>
                    <option value="pq">PQ (HDR10)</option>
                    <option value="hlg">HLG (通用)</option>
                  </select>
                </div>
                <label className="col-span-full flex items-center gap-3">
                  <span className="shrink-0">播放曝光</span>
                  <input aria-label="播放曝光" className="y-slider flex-1" type="range" min={-1} max={1} step={0.1} value={playbackEV} onChange={(e) => setPlaybackEV(+e.target.value)} />
                  <span className="tabular shrink-0">{playbackEV.toFixed(1)} EV · 仅影响视频</span>
                </label>
                {(liveFormats.includes('apple-live') || liveFormats.includes('motion-jpg')) && (
                  <div className="col-span-full grid grid-cols-1 sm:grid-cols-2 gap-2.5 pt-1" style={{ borderTop: '1px solid var(--hairline)' }}>
                    <div>
                      <div className="mb-1" style={{ color: 'var(--ink-muted)' }}>实况封面分辨率</div>
                      <select
                        value={liveCoverMaxEdge ?? 0}
                        onChange={(e) => {
                          const v = Number(e.target.value);
                          setLiveCoverMaxEdge(v > 0 ? v : null);
                        }}
                        className="w-full h-[28px] rounded-md px-1.5"
                        style={{ background: 'var(--paper-surface)', border: '1px solid var(--hairline-strong)' }}
                      >
                        <option value={0}>与画布一致（原分辨率，超 12K 自动分块）</option>
                        <option value={8192}>8K 上限（8192 px）</option>
                        <option value={4096}>4K 轻量（4096 px）</option>
                      </select>
                    </div>
                    {liveFormats.includes('apple-live') && (
                      <div>
                        <div className="mb-1" style={{ color: 'var(--ink-muted)' }}>Apple 实况封面格式</div>
                        <div className="grid grid-cols-2 gap-1">
                          {([['heic', 'HEIF (.heic)'], ['jpeg', 'JPEG (.jpg)']] as const).map(([fmt, label]) => {
                            const active = appleLiveCoverFormat === fmt;
                            return (
                              <button
                                key={fmt}
                                type="button"
                                aria-pressed={active}
                                onClick={() => setAppleLiveCoverFormat(fmt)}
                                className={`y-chip h-[28px] rounded-md text-[10.5px] font-medium cursor-pointer border ${active ? 'y-chip-selected' : 'bg-[var(--paper-surface)] border-[var(--hairline-strong)]'}`}
                              >
                                {label}
                              </button>
                            );
                          })}
                        </div>
                      </div>
                    )}
                    {liveFormats.includes('apple-live') && (
                      <div className="col-span-full text-[10px] leading-relaxed" style={{ color: 'var(--ink-muted)' }}>
                        HEIF 与 JPEG 均完整保留 ISO 21496-1 真 HDR Gain Map，并与 HLG 实况视频封包为单个 <strong>.livp</strong> 文件（不再分开导出散落 .mov）；完成后也可一键导入 macOS「照片」App。
                      </div>
                    )}
                  </div>
                )}
                {liveFormats.includes('motion-jpg')&&doc.tone.hdrEnabled&&<label className="col-span-full flex gap-2 items-center">
                  <input type="checkbox" checked={motionSDR} onChange={e=>setMotionSDR(e.target.checked)}/>
                  安卓兼容播放 · 保留 HDR 封面，内嵌 SDR 视频。手机长按变暗时可试用。
                </label>}
              </div>
            )}
          </div>

          {/* Quality Slider */}
          <div className="flex items-center gap-4 px-1">
            <span className="text-[11px] shrink-0" style={{ color: 'var(--ink-secondary)' }}>有损压缩品质</span>
            <input
              type="range"
              className="y-slider flex-1"
              min={0.75}
              max={1.0}
              step={0.01}
              disabled={probing}
              value={jpegQuality}
              onChange={(e) => setJpegQuality(parseFloat(e.target.value))}
            />
            <span className="tabular text-[11px] font-medium w-10 text-right">{Math.round(jpegQuality * 100)}%</span>
          </div>

          {/* Progress & Output Gallery */}
          {jobState && (
            <div
              className="rounded-xl p-4 space-y-3"
              style={{ background: 'var(--paper-subtle)', border: '1px solid var(--hairline-strong)' }}
            >
              <div className="flex items-center justify-between text-[12px]">
                <div className="flex items-center gap-2 font-medium">
                  {jobState.status === 'completed' ? (
                    <CheckCircle2 className="w-4 h-4" style={{ color: 'var(--accent-matcha)' }} />
                  ) : jobState.status === 'error' ? (
                    <AlertTriangle className="w-4 h-4" style={{ color: 'var(--accent-persimmon)' }} />
                  ) : (
                    <Loader2 className="w-4 h-4 animate-spin" style={{ color: 'var(--accent-indigo)' }} />
                  )}
                  <span>{jobState.stage}</span>
                </div>
                <span className="tabular text-[11.5px]" style={{ color: 'var(--ink-secondary)' }}>{jobState.percent}%</span>
              </div>

              <div className="h-1.5 rounded-full overflow-hidden" style={{ background: 'rgba(43,40,37,0.09)' }}>
                <div
                  className="h-full rounded-full transition-[width] duration-200 ease-out"
                  style={{
                    width: `${jobState.percent}%`,
                    background: jobState.status === 'completed' ? 'var(--accent-matcha)' : jobState.status === 'error' ? 'var(--accent-persimmon)' : 'var(--accent-indigo)',
                  }}
                />
              </div>

              <div className="text-[11px]" style={{ color: 'var(--ink-secondary)' }}>{jobState.message}</div>

              {jobState.outputFiles.length > 0 && (
                <div className="space-y-1.5 max-h-[180px] overflow-y-auto pt-1">
                  {jobState.outputFiles.map((f) => (
                    <div
                      key={f.path}
                      className="flex items-center justify-between gap-2 px-2.5 py-1.5 rounded-lg text-[11px]"
                      style={{ background: 'var(--paper-surface)', border: '1px solid var(--hairline)' }}
                    >
                      <div className="min-w-0">
                        <div className="font-medium truncate">{f.fileName}</div>
                        <div className="tabular text-[10px]" style={{ color: 'var(--ink-muted)' }}>
                          {f.width.toLocaleString()}×{f.height.toLocaleString()} · {formatBytes(f.fileSizeBytes)}
                          {f.isHDR ? ' · HDR' : ''}
                          {f.isLive ? ' · 实况' : ''}
                          {f.playback && <div>动态合成 {f.playback.animated} / {f.playback.candidates} 张 · {f.playback.hdr?'HDR':'SDR'} 视频
                            {f.playback.animated<f.playback.candidates?' · 未解码的保留静帧':''}</div>}
                        </div>
                      </div>
                      <div className="flex items-center gap-1 shrink-0">
                        {f.format === 'apple-live' && (
                          <button
                            className="y-btn y-btn-subtle h-[24px] px-2 text-[10.5px] shrink-0"
                            disabled={importingPath === f.path || importDone[f.path]}
                            onClick={() => importToPhotos(f.path)}
                          >
                            {importingPath === f.path ? (
                              <Loader2 className="w-3 h-3 animate-spin" />
                            ) : importDone[f.path] ? (
                              <Check className="w-3 h-3" />
                            ) : (
                              <Sparkles className="w-3 h-3" />
                            )}
                            {importDone[f.path] ? '已导入照片' : '导入照片 App'}
                          </button>
                        )}
                        <button
                          className="y-btn y-btn-ghost h-[24px] px-2 text-[10.5px] shrink-0"
                          onClick={() => reveal(f.path)}
                        >
                          <FolderOpen className="w-3 h-3" />
                          定位
                        </button>
                      </div>
                    </div>
                  ))}
                </div>
              )}

              {jobState.status === 'completed' && jobState.outputDir && (
                <button
                  className="y-btn y-btn-subtle w-full h-[32px]"
                  onClick={() => reveal(jobState.outputDir!)}
                >
                  <FolderOpen className="w-3.5 h-3.5" />
                  在访达中打开导出文件夹
                </button>
              )}
            </div>
          )}
        </div>

        {/* Footer */}
        <div className="px-5 py-3.5 flex items-center justify-between gap-3" style={{ borderTop: '1px solid var(--hairline)', background: 'var(--paper-subtle)' }}>
          <div className="text-[11px]" style={{ color: 'var(--ink-muted)' }}>
            已选 {staticFormats.length} 种静图 · {liveFormats.length} 种实况
          </div>
          <div className="flex items-center gap-2">
            <button className="y-btn y-btn-subtle h-[34px] px-4" disabled={isRunning} onClick={() => setOpen(false)}>
              关闭
            </button>
            <button
              className="y-btn y-btn-primary h-[34px] px-5"
              disabled={isRunning || probing || (staticFormats.length === 0 && liveFormats.length === 0)}
              onClick={startExport}
            >
              {isRunning ? <Loader2 className="w-3.5 h-3.5 animate-spin" /> : <Download className="w-3.5 h-3.5" />}
              {isRunning ? '渲染中...' : '开始导出'}
            </button>
          </div>
        </div>
      </div>
    </div>
  );
};

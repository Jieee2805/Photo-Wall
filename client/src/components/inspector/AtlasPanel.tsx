import React, { useMemo } from 'react';
import { cityName, sites } from '@shared/places';
import { atlasArt, mapPick, placeNames, palettes } from '@shared/atlas';
import { located } from '@shared/geo';
import type { AtlasConfig, PhotoAsset } from '@shared/types';
import { drawPrint, printFonts } from '../../canvas/drawPrint';
import { useStudioStore } from '../../store/useStudioStore';
import { FamilyMenu, SectionTitle, SliderRow, ToggleRow } from './inspectorPrimitives';

const PlaceEditor: React.FC<{
  cfg: AtlasConfig;
  update: (v: AtlasConfig) => void;
  pick?: { lat: number; lng: number };
  photos: PhotoAsset[];
}> = ({ cfg, update, pick, photos }) => {
  const selected = useStudioStore((s) => s.selectedPhotoId);
  const photo = photos.find((p) => p.id === selected);
  const [name, setName] = React.useState('');
  const [lat, setLat] = React.useState('');
  const [lng, setLng] = React.useState('');
  const [radius, setRadius] = React.useState(2);
  const [edit, setEdit] = React.useState('');
  const el = React.useRef<HTMLDetailsElement>(null);

  function coords(g: { lat: number; lng: number }) {
    setLat(g.lat.toFixed(5));
    setLng(g.lng.toFixed(5));
  }
  React.useEffect(() => {
    if (pick) {
      coords(pick);
      if (el.current) el.current.open = true;
    }
  }, [pick]);

  const places = cfg.places ?? [];
  const valid = name.trim() && lat.trim() && lng.trim() && Math.abs(+lat) <= 90 && Math.abs(+lng) <= 180;
  function reset() {
    setEdit('');
    setLat('');
    setLng('');
    setName('');
    setRadius(2);
  }
  function save() {
    if (!valid) return;
    const c = { name: name.trim(), lat: +lat, lng: +lng, radius, id: edit || 'place-' + crypto.randomUUID() };
    update({ places: edit ? places.map((p) => (p.id === edit ? c : p)) : [...places, c], focus: undefined });
    reset();
  }

  return (
    <details ref={el} className="place-editor">
      <summary>自定义地点 · {places.length}</summary>
      <p>点击上方地图取点，也可以输入经纬度。范围内的照片归入此地点，设为 0 只放标记。</p>
      <input className="print-field" aria-label="自定义地点名称" maxLength={24} placeholder="地点名称，如 海边书店" value={name} onChange={(e) => setName(e.target.value)} />
      <div className="flex gap-1">
        <input className="print-field min-w-0" type="number" aria-label="纬度" placeholder="纬度" min="-90" max="90" value={lat} onChange={(e) => setLat(e.target.value)} />
        <input className="print-field min-w-0" type="number" aria-label="经度" placeholder="经度" min="-180" max="180" value={lng} onChange={(e) => setLng(e.target.value)} />
      </div>
      {photo?.gps && (
        <button className="y-btn y-btn-subtle w-full h-[28px]" onClick={() => coords(photo.gps!)}>
          使用选中照片的位置
        </button>
      )}
      <SliderRow label="归入范围" min={0} max={30} step={0.25} value={radius} display={radius + ' km'} onChange={setRadius} />
      <div className="flex gap-2">
        <button className="y-btn y-btn-primary flex-1 h-[28px]" disabled={!valid} onClick={save}>
          {edit ? '更新地点' : '添加地点'}
        </button>
        {edit && (
          <button className="y-btn y-btn-ghost h-[28px] px-2.5" onClick={reset}>
            取消
          </button>
        )}
      </div>
      {places.map((c) => (
        <div key={c.id} className="flex items-center gap-1">
          <button
            className="text-left truncate grow cursor-pointer hover:underline"
            onClick={() => {
              setName(c.name);
              coords(c);
              setRadius(c.radius);
              setEdit(c.id);
            }}
          >
            {c.name} · 修改
          </button>
          <button
            className="y-btn y-btn-ghost h-[24px] px-2"
            onClick={() => {
              update({
                places: places.filter((p) => p.id !== c.id),
                assignments: Object.fromEntries(Object.entries(cfg.assignments ?? {}).filter(([, v]) => v !== c.id)),
                focus: cfg.focus === c.id ? undefined : cfg.focus,
              });
              if (edit === c.id) reset();
            }}
          >
            移除
          </button>
        </div>
      ))}
      {photo && places.length > 0 && (
        <label className="block space-y-1">
          <span>选中照片的地点</span>
          <select
            className="print-field"
            value={cfg.assignments?.[photo.id] ?? ''}
            onChange={(e) => update({ assignments: { ...cfg.assignments, [photo.id]: e.target.value } })}
          >
            <option value="">按拍摄定位自动判断</option>
            {places.map((p) => (
              <option key={p.id} value={p.id}>
                {p.name}
              </option>
            ))}
          </select>
        </label>
      )}
    </details>
  );
};

export const AtlasPanel: React.FC<{ photos: PhotoAsset[]; wall?: boolean }> = ({ photos, wall = false }) => {
  const key = wall ? 'photowall' : 'gallery';
  const style = useStudioStore((s) => s.doc.styleId);
  const panel = style === 'postcard' || style === 'zine' || style === 'calendar';
  const { showRoute, atlas: a = {} } = useStudioStore((s) => s.doc[key]);
  const decorations = useStudioStore((s) => s.decorations);
  const rect = decorations.find((d) => d.kind === 'atlas');
  const setDoc = useStudioStore((s) => s.setDoc);
  const update = (patch: AtlasConfig, history = true) =>
    setDoc((p) => ({ ...p, [key]: { ...p[key], atlas: { ...p[key].atlas, ...patch } } }), history);

  const count = photos.filter(located).length;
  const names = useMemo(() => placeNames(photos, a), [photos, a]);
  const excluded = a.excludedCities ?? [];
  const recognized = useMemo(
    () => placeNames(photos, { ...a, excludedCities: [] }).filter(([c]) => !a.places?.some((p) => p.id === c[3])),
    [photos, a]
  );
  const [pick, setPick] = React.useState<{ lat: number; lng: number }>();
  const ref = React.useRef<HTMLCanvasElement>(null);

  React.useLayoutEffect(() => {
    const canvas = ref.current;
    if (!canvas || !rect) return;
    canvas.width = 920;
    canvas.height = Math.round((920 * rect.height) / rect.width);
    const ctx = canvas.getContext('2d')!;
    ctx.scale(920 / rect.width, 920 / rect.width);
    drawPrint(ctx, atlasArt(a, rect.width, rect.height, photos, wall));
  }, [a, rect, photos, wall, showRoute, decorations]);

  const mode = a.mode ?? 'route';
  const theme = a.theme ?? 'jade';
  const base = a.base ?? 'street';
  const ratio = a.ratio ?? (wall ? 1.7 : 2.38);
  const face = a.face ?? (a.lettering === 'simple' ? 'sans' : 'serif');
  const size = a.size ?? (wall ? 0.43 : 0.31);
  const grouping = a.group ?? (!a.focus && (mode === 'thread' || mode === 'cities') ? 'city' : 'photo');

  return (
    <>
      <SectionTitle title={wall ? '地图贴纸' : '足迹地图'} right={<span className="text-[10px] text-[var(--ink-muted)]">旅の足跡</span>} />
      <section className="y-card space-y-2 atlas-panel">
        <ToggleRow
          label={wall ? '把地图贴上墙' : '绘制足迹地图'}
          checked={!!showRoute}
          onChange={(value) =>
            setDoc((p) => ({
              ...p,
              [key]: { ...p[key], showRoute: value, atlas: p[key].atlas ?? { mode: 'thread', lettering: 'bilingual' } },
            }))
          }
          note={count ? `${count} 张有定位 · 编辑模式可拖拽地图` : '没有照片定位，可手动添加地点'}
        />

        {showRoute && (
          <>
            {rect && (
              <canvas
                ref={ref}
                aria-label="足迹地图校样"
                className="w-full rounded-sm"
                style={{ boxShadow: '0 4px 16px rgba(41,30,18,0.14), 0 1px 3px rgba(41,30,18,0.10)' }}
                title="点击取点，添加自定义地点"
                onClick={(e) => {
                  const b = e.currentTarget.getBoundingClientRect();
                  setPick(
                    mapPick(
                      photos,
                      a,
                      rect.width,
                      rect.height,
                      ((e.clientX - b.left) / b.width) * rect.width,
                      ((e.clientY - b.top) / b.height) * rect.height
                    )
                  );
                }}
              />
            )}

            {rect && (
              <div className="space-y-1">
                {/* Accordion 1: Base & Style (open by default) */}
                <details className="inspector-accordion" open>
                  <summary>底图与画法</summary>
                  <div className="accordion-body space-y-2">
                    <div className="atlas-bases" style={{ gridTemplateColumns: 'repeat(5,minmax(0,1fr))' }}>
                      {(
                        [
                          ['street', '街区'],
                          ['minimal', '极简'],
                          ['terrain', '地形'],
                          ['outline', '线描'],
                          ['admin', '行政区'],
                        ] as const
                      ).map(([id, name]) => (
                        <button key={id} aria-pressed={base === id} onClick={() => update({ base: id })}>
                          <svg viewBox="0 0 54 38" aria-hidden="true">
                            <rect width="54" height="38" fill="#f6f4ea" />
                            {id === 'terrain' ? (
                              Array.from({ length: 8 }, (_, i) => (
                                <path
                                  key={i}
                                  d={`M${-18 + i * 3} 40 Q ${6 + i * 4} ${30 - i * 3} ${21 + i * 2} ${34 - i * 4} T 59 ${-16 + i * 3}`}
                                  fill="none"
                                  stroke="#718579"
                                  strokeWidth=".75"
                                />
                              ))
                            ) : (
                              <>
                                {id === 'street' && <path d="M0 4L22 0L13 17L0 23Z M26 38L36 28L50 38Z" fill="#ced9bd" />}
                                {id !== 'minimal' && (
                                  <path d="M0 8L18 15L54 8M3 38L10 0M30 0L26 38M0 23L54 30M43 38L34 0M0 32L54 2M18 0L10 38" stroke="#928774" strokeWidth=".6" fill="none" />
                                )}
                                <path d="M0 31C13 28 21 19 31 21S42 10 54 5" stroke={id === 'outline' ? '#4e605d' : '#acc8cb'} strokeWidth={id === 'minimal' ? 10 : id === 'outline' ? 1.4 : 5} fill="none" />
                              </>
                            )}
                            <circle cx="31" cy="16" r="2.2" fill="#bd5942" />
                          </svg>
                          {name}
                        </button>
                      ))}
                    </div>
                    <div className="material-nav atlas-modes">
                      {(
                        [
                          ['route', '行程连线'],
                          ['dots', '地点标记'],
                          ['heat', '热力'],
                        ] as const
                      ).map(([id, title]) => (
                        <button
                          key={id}
                          aria-pressed={mode === id || (id === 'route' && mode === 'thread') || (id === 'dots' && mode === 'cities')}
                          onClick={() => update({ mode: id, pins: a.pins ?? mode === 'thread' })}
                        >
                          {title}
                        </button>
                      ))}
                    </div>
                    {(mode === 'route' || mode === 'thread') && (
                      <ToggleRow label="棉线缠绕" checked={mode === 'thread'} onChange={(v) => update({ mode: v ? 'thread' : 'route', pins: v || a.pins })} />
                    )}
                    <div className="material-nav">
                      <button aria-pressed={grouping === 'city'} disabled={!names.length} onClick={() => update({ group: 'city' })}>
                        每城一点
                      </button>
                      <button aria-pressed={grouping === 'photo'} onClick={() => update({ group: 'photo' })}>
                        按照片落点
                      </button>
                    </div>
                    {mode !== 'heat' && <ToggleRow label="立体图钉" checked={a.pins ?? mode === 'thread'} onChange={(pins) => update({ pins })} />}
                    {mode !== 'heat' && (a.pins ?? mode === 'thread') && (
                      <div className="grid grid-cols-3 gap-1">
                        {(
                          [
                            ['brass', '黄铜钉'],
                            ['red', '朱漆钉'],
                            ['silver', '雾银钉'],
                            ['wood', '榉木'],
                            ['porcelain', '白瓷'],
                            ['glass', '琉璃'],
                          ] as const
                        ).map(([id, label]) => {
                          const active = (a.pinMetal ?? 'brass') === id;
                          return (
                            <button
                              key={id}
                              aria-pressed={active}
                              onClick={() => update({ pinMetal: id })}
                              className={`y-chip h-[26px] rounded-md text-[10.5px] cursor-pointer ${active ? 'y-chip-selected border' : 'border border-[var(--hairline)] bg-[var(--paper-surface)]'}`}
                            >
                              {label}
                            </button>
                          );
                        })}
                      </div>
                    )}
                    {mode === 'thread' && <SliderRow label="棉线粗细" min={0.3} max={2.5} step={0.05} value={a.threadWidth ?? 1} onChange={(threadWidth) => update({ threadWidth }, false)} />}
                    <div className="grid grid-cols-4 gap-1">
                      {(
                        [
                          ['jade', '浅葱'],
                          ['sand', '砂岩'],
                          ['ink', '水墨'],
                          ['night', '夜航'],
                        ] as const
                      ).map(([id, title]) => {
                        const [, water, land, ink] = palettes[id];
                        return (
                          <button key={id} aria-label={title} aria-pressed={theme === id} className="atlas-paper" onClick={() => update({ theme: id, accent: undefined })}>
                            <span style={{ background: `linear-gradient(120deg,${water} 44%,${land} 45%)`, color: ink }}>●</span>
                            {title}
                          </button>
                        );
                      })}
                    </div>
                    <label className="print-color">
                      足迹颜色
                      <input type="color" value={a.accent ?? palettes[theme][4]} onChange={(e) => update({ accent: e.target.value })} />
                    </label>
                  </div>
                </details>

                {/* Accordion 2: Framing & Geometry */}
                <details className="inspector-accordion">
                  <summary>版面与取景</summary>
                  <div className="accordion-body space-y-2">
                    {!!names.length && (
                      <select
                        aria-label="足迹范围"
                        value={names.some(([c]) => c[3] === a.focus) ? a.focus : ''}
                        className="print-field"
                        onChange={(e) => update({ focus: e.target.value, panX: 0, panY: 0, range: 1 })}
                      >
                        <option value="">全程足迹 · {sites(photos, a).filter((p) => !p.manual).length} 张</option>
                        {names.map(([city, n]) => (
                          <option key={city[3]} value={city[3]}>
                            聚焦 {cityName(city, a)} · {n} 张
                          </option>
                        ))}
                      </select>
                    )}
                    <div className="material-nav">
                      {(['left', 'center', 'right'] as const).map((id, i) =>
                        !wall && i === 1 ? null : (
                          <button key={id} aria-pressed={!a.anchor && (a.position ?? 'right') === id} onClick={() => update({ position: id, anchor: undefined })}>
                            {(panel ? ['页首', '居中', '页尾'] : ['左上', '居中', '右上'])[i]}
                          </button>
                        )
                      )}
                    </div>
                    <SliderRow label={wall || style === 'film' || style === 'standard' ? '贴纸宽度' : '展签高度'} value={size} min={0.045} max={wall ? 0.86 : 0.7} step={0.005} display={Math.round(size * 1000) / 10 + '%'} onChange={(v) => update({ size: v }, false)} />
                    <SliderRow label="地图宽高比" value={ratio} min={0.67} max={3} step={0.01} display={ratio.toFixed(2) + ' ∶ 1'} onChange={(v) => update({ ratio: v }, false)} />
                    <div className="material-nav">
                      {(
                        [
                          ['竖幅', 0.75],
                          ['方幅', 1],
                          ['横幅', 1.5],
                          ['宽景', 2.38],
                        ] as const
                      ).map(([name, v]) => (
                        <button key={name} aria-pressed={ratio === v} onClick={() => update({ ratio: v })}>
                          {name}
                        </button>
                      ))}
                    </div>
                    {panel ? (
                      <p>地图独占页边，拖动地图可切换一侧。</p>
                    ) : wall || a.anchor || style !== 'gallery' ? (
                      <SliderRow label="照片压边" value={a.overlap ?? 0} min={0} max={0.12} step={0.005} display={a.overlap ? Math.round(a.overlap * 1000) / 10 + '%' : '留出纸边'} onChange={(overlap) => update({ overlap }, false)} />
                    ) : null}
                    <SliderRow label="贴纸旋转" value={a.rotation ?? 0} min={-180} max={180} step={0.5} display={(a.rotation ?? 0).toFixed(1) + '°'} onChange={(rotation) => update({ rotation }, false)} />
                    <div className="flex justify-between items-center pt-1">
                      <span className="text-[10.5px]">内部取景</span>
                      <button className="y-btn y-btn-ghost h-[22px] px-2 text-[10px]" onClick={() => update({ range: 1, panX: 0, panY: 0 })}>
                        全景复位
                      </button>
                    </div>
                    <SliderRow label="地图内缩放" value={1 / (a.range ?? 1)} min={0.25} max={12} step={0.05} display={(1 / (a.range ?? 1)).toFixed(2) + '×'} onChange={(z) => update({ range: 1 / z }, false)} />
                    {(['panX', 'panY'] as const).map((k, i) => (
                      <SliderRow key={k} label={i ? '纵向取景' : '横向取景'} min={-1} max={1} step={0.005} value={a[k] ?? 0} display={Math.round((a[k] ?? 0) * 100) + '%'} onChange={(v) => update({ [k]: v }, false)} />
                    ))}
                    <SliderRow label={mode === 'heat' ? '热区半径' : '标记大小'} value={a.point ?? 1} min={0.5} max={2} step={0.05} onChange={(point) => update({ point }, false)} />
                  </div>
                </details>

                {/* Accordion 3: Typography & Labels */}
                <details className="inspector-accordion">
                  <summary>题字与标注</summary>
                  <div className="accordion-body space-y-2">
                    <ToggleRow label="显示题头" checked={a.showTitle !== false} onChange={(showTitle) => update({ showTitle })} />
                    {a.showTitle !== false && (
                      <input aria-label="地图标题" className="print-field" maxLength={32} placeholder="旅の足跡" value={a.title ?? ''} onChange={(e) => update({ title: e.target.value })} />
                    )}
                    <div className="atlas-fonts" role="group" aria-label="地图字体">
                      {(
                        [
                          ['serif', '明朝'],
                          ['boldMincho', '太明朝'],
                          ['maru', '丸体'],
                          ['kaku', '细角体'],
                          ['sans', '黑体'],
                        ] as const
                      ).map(([id, name]) => (
                        <button key={id} aria-pressed={!a.fontFamily && face === id} onClick={() => update({ face: id, fontFamily: undefined })}>
                          <span style={{ fontFamily: printFonts[id], fontWeight: id === 'boldMincho' ? 600 : id === 'kaku' ? 200 : 400 }}>旅</span>
                          {name}
                        </button>
                      ))}
                    </div>
                    <FamilyMenu value={a.fontFamily} choose={(fontFamily) => update({ fontFamily })} />
                    <div className="material-nav">
                      {(['plain', 'keyline', 'double', 'oak'] as const).map((border, i) => (
                        <button key={border} aria-pressed={(a.border ?? 'plain') === border} onClick={() => update({ border })}>
                          {['白边', '细线', '双线', '木边'][i]}
                        </button>
                      ))}
                    </div>
                    <ToggleRow label="比例尺" checked={a.showScale !== false} onChange={(showScale) => update({ showScale })} />
                    <ToggleRow label="指北针" checked={a.compass !== false} onChange={(compass) => update({ compass })} />
                    {base !== 'admin' && <ToggleRow label="城市街区与路网" checked={a.local !== false} onChange={(local) => update({ local })} />}
                    {base !== 'admin' && a.local !== false && <ToggleRow label="街区地名" checked={a.localNames ?? base !== 'minimal'} onChange={(localNames) => update({ localNames })} />}
                    <ToggleRow label="经纬网格" checked={a.grid ?? base === 'street'} onChange={(grid) => update({ grid })} />
                    {mode !== 'cities' && <ToggleRow label="标注到访地点" checked={a.labels ?? mode !== 'heat'} onChange={(labels) => update({ labels })} />}
                    {(mode === 'cities' || (a.labels ?? mode !== 'heat')) && (
                      <>
                        <div className="material-nav">
                          <button aria-pressed={!a.english && a.lettering !== 'bilingual'} onClick={() => update({ lettering: 'mincho', english: false })}>
                            单行地名
                          </button>
                          <button aria-pressed={a.lettering === 'bilingual' && !a.english} onClick={() => update({ lettering: 'bilingual', english: false })}>
                            双语题签
                          </button>
                          <button aria-pressed={!!a.english} onClick={() => update({ english: true, lettering: 'mincho' })}>
                            英文
                          </button>
                        </div>
                        <SliderRow label="地名字号" value={a.labelSize ?? 1} min={0.3} max={1.6} step={0.05} onChange={(labelSize) => update({ labelSize }, false)} />
                        <ToggleRow label="尽量标全到访地" checked={a.allLabels ?? true} onChange={(allLabels) => update({ allLabels })} />
                        {a.allLabels === false && <SliderRow label="最多标注" value={a.labelLimit ?? 18} min={1} max={60} step={1} onChange={(labelLimit) => update({ labelLimit }, false)} />}
                        <details>
                          <summary className="cursor-pointer">校对地名 · {names.length} 处</summary>
                          <div className="pt-1.5 space-y-1">
                            {names.map(([city, n]) => (
                              <label key={city[3]} className="flex gap-2 items-center">
                                <span className="w-24 truncate shrink-0">
                                  {city[2]} · {n}
                                </span>
                                <input
                                  className="print-field min-w-0"
                                  placeholder={cityName(city, { english: a.english })}
                                  maxLength={24}
                                  value={a.aliases?.[city[3]] ?? ''}
                                  onChange={(e) => update({ aliases: { ...a.aliases, [city[3]]: e.target.value } })}
                                />
                              </label>
                            ))}
                          </div>
                        </details>
                      </>
                    )}
                  </div>
                </details>

                {/* Accordion 4: Place management & attribution */}
                <details className="inspector-accordion">
                  <summary>地点管理与来源</summary>
                  <div className="accordion-body space-y-2">
                    {!!recognized.length && (
                      <details className="place-editor">
                        <summary>
                          自动识别 · {recognized.length} 个地名{excluded.length > 0 && ` · 已移除 ${excluded.length}`}
                        </summary>
                        <div className="max-h-48 overflow-auto">
                          {recognized.map(([c, n]) => {
                            const id = c[3];
                            const off = excluded.includes(id);
                            return (
                              <div key={id} className="flex items-center gap-2 py-1 border-b border-[var(--hairline)]">
                                <span className={'flex-1 truncate ' + (off ? 'line-through opacity-50' : '')}>{cityName(c, a)}</span>
                                <span className="text-[var(--ink-muted)]">{n} 张</span>
                                <button
                                  className="y-btn y-btn-ghost h-[22px] px-2 text-[10px]"
                                  aria-label={(off ? '恢复' : '移除') + cityName(c, a)}
                                  onClick={() =>
                                    update({
                                      excludedCities: off ? excluded.filter((k) => k !== id) : [...excluded, id],
                                      ...(id === a.focus ? { focus: undefined, panX: 0, panY: 0, range: 1 } : {}),
                                    })
                                  }
                                >
                                  {off ? '恢复' : '移除'}
                                </button>
                              </div>
                            );
                          })}
                        </div>
                        {!!excluded.length && (
                          <button className="y-btn y-btn-subtle w-full h-[26px]" onClick={() => update({ excludedCities: [] })}>
                            恢复全部地名
                          </button>
                        )}
                      </details>
                    )}
                    <PlaceEditor cfg={a} photos={photos} update={update} pick={pick} />
                    <details className="atlas-sources">
                      <summary>离线地图来源与精度</summary>
                      <p>街区数据覆盖部分中日城市，其余地区使用概览图，仅供排版。</p>
                      <p>
                        <a href="https://www.naturalearthdata.com/" target="_blank" rel="noreferrer">Natural Earth</a> ·{' '}
                        <a href="https://www.geoboundaries.org/" target="_blank" rel="noreferrer">geoBoundaries</a> ·{' '}
                        <a href="https://registry.opendata.aws/terrain-tiles/" target="_blank" rel="noreferrer">Mapzen Terrain</a>
                      </p>
                      <p>
                        <a href="https://openfreemap.org/" target="_blank" rel="noreferrer">OpenFreeMap</a> ·{' '}
                        <a href="https://openmaptiles.org/" target="_blank" rel="noreferrer">© OpenMapTiles</a> ·{' '}
                        <a href="https://www.openstreetmap.org/copyright" target="_blank" rel="noreferrer">© OpenStreetMap</a>
                      </p>
                    </details>
                  </div>
                </details>
              </div>
            )}
          </>
        )}
      </section>
    </>
  );
};

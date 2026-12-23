import type {
  ArrangementMode,
  AtmosphereMode,
  CanvasFrameStyleId,
  CanvasTargetPresetId,
  CollageDocument,
  CollageStyleId,
  FastenerId,
  FilmCartridgeId,
  FilmStylePreset,
  FrameId,
  GalleryFrameMaterial,
  SurfaceId,
  TonePresetId,
} from './types';

export interface PaletteSwatch {
  id: string;
  label: string;
  hex: string;
  note?: string;
}

export const JAPANESE_BG_PALETTES: PaletteSwatch[] = [
  { id: 'washi', label: '和紙白', hex: '#F6F2EA' },
  { id: 'milk', label: '牛乳白', hex: '#FAF8F3' },
  { id: 'linen', label: '素麻灰', hex: '#E9E3D7' },
  { id: 'oatmeal', label: '燕麦暖', hex: '#E3D9C8' },
  { id: 'kraft', label: '牛皮原', hex: '#D8C3A5' },
  { id: 'cork', label: '浅软木', hex: '#CFAF86' },
  { id: 'matcha', label: '抹茶雾', hex: '#DCE2D7' },
  { id: 'mistBlue', label: '雾蓝灰', hex: '#DAE2E8' },
  { id: 'sakura', label: '樱粉霜', hex: '#F0E4E1' },
  { id: 'clay', label: '陶土粉', hex: '#DFC7BB' },
  { id: 'slate', label: '青灰石', hex: '#5D6466' },
  { id: 'sumi', label: '炭墨灰', hex: '#2B2825' },
];

export const WASHI_TAPE_COLORS: PaletteSwatch[] = [
  { id: 'creamDot', label: '奶白和纸', hex: '#F0E8D8' },
  { id: 'sakura', label: '樱粉雾', hex: '#E8C6C0' },
  { id: 'matcha', label: '抹茶青', hex: '#B9C7B0' },
  { id: 'mistBlue', label: '雾蓝条', hex: '#AEC0CE' },
  { id: 'persimmon', label: '柿茶棕', hex: '#D3A68A' },
  { id: 'mustard', label: '银杏黄', hex: '#E4CE99' },
  { id: 'lavender', label: '藤紫灰', hex: '#C6BECA' },
  { id: 'kraft', label: '牛皮细纹', hex: '#CCA982' },
];

export interface SurfacePreset {
  id: SurfaceId;
  label: string;
  jpLabel: string;
  defaultTint: string;
  swatches: string[];
  description: string;
}

export const SURFACE_PRESETS: SurfacePreset[] = [
  {
    id: 'warmFelt',
    label: '暖白毛毡',
    jpLabel: 'フェルト',
    defaultTint: '#EDE6DA',
    swatches: ['#EDE6DA', '#E3DACE', '#D8D4CC', '#F2ECE2'],
    description: '细密羊毛毡纤维与温柔漫反射',
  },
  {
    id: 'sageFelt',
    label: '青雾羊毛毡',
    jpLabel: '抹茶フェルト',
    defaultTint: '#CBD3C8',
    swatches: ['#CBD3C8', '#C6D1D8', '#C9C4BA', '#545E5A'],
    description: '日系低饱和莫兰迪毛毡展板',
  },
  {
    id: 'cork',
    label: '原木软木板',
    jpLabel: 'コルク',
    defaultTint: '#CFAF86',
    swatches: ['#CFAF86', '#C39F74', '#D9BE9A', '#B59066'],
    description: '天然颗粒肌理的温润软木墙面',
  },
  {
    id: 'kraft',
    label: '日系牛皮纸',
    jpLabel: 'クラフト紙',
    defaultTint: '#D8C2A2',
    swatches: ['#D8C2A2', '#CEB38E', '#E0CEB4', '#C0A27E'],
    description: '手账级天然草浆纤维与轻微斑点',
  },
  {
    id: 'washi',
    label: '和纸棉纸',
    jpLabel: '和紙',
    defaultTint: '#F6F2EA',
    swatches: ['#F6F2EA', '#FAF7F1', '#EFE8DC', '#ECEAE3'],
    description: '透亮柔润的越前和纸长纤维纹理',
  },
  {
    id: 'linen',
    label: '素麻亚麻布',
    jpLabel: 'リネン',
    defaultTint: '#E6E0D3',
    swatches: ['#E6E0D3', '#DCD5C8', '#D8DFE0', '#E5DCD6'],
    description: '经纬交织的精致日本粗织亚麻',
  },
  {
    id: 'plaster',
    label: '美术馆展墙',
    jpLabel: '漆喰',
    defaultTint: '#F0EDE7',
    swatches: ['#F0EDE7', '#E7E4DE', '#DCDAD5', '#3A3835'],
    description: '细腻矿物灰泥肌理与自然天光晕影',
  },
];

export interface FramePreset {
  id: FrameId;
  label: string;
  jpLabel: string;
}

export const FRAME_PRESETS: FramePreset[] = [
  { id: 'galleryMat', label: '宽留白画框', jpLabel: 'マット' },
  { id: 'polaroid', label: '经典拍立得', jpLabel: 'ポラロイド' },
  { id: 'wood', label: '原木细框', jpLabel: '木枠' },
  { id: 'deckle', label: '撕边手账纸', jpLabel: '耳付き和紙' },
  { id: 'postcard', label: '旅途明信片', jpLabel: '葉書' },
  { id: 'stamp', label: '邮票齿孔', jpLabel: '切手' },
  { id: 'metal', label: '香槟金属框', jpLabel: '真鍮' },
  { id: 'borderless', label: '无边框相纸', jpLabel: '縁なし' },
];

export interface FastenerPreset {
  id: FastenerId;
  label: string;
  jpLabel: string;
}

export const FASTENER_PRESETS: FastenerPreset[] = [
  { id: 'washiTape', label: '和纸胶带', jpLabel: 'マステ' },
  { id: 'scotchTape', label: '磨砂透明胶', jpLabel: 'テープ' },
  { id: 'corkPin', label: '软木图钉', jpLabel: 'コルク鋲' },
  { id: 'fineNail', label: '极细钢钉', jpLabel: '細釘' },
  { id: 'woodPushPin', label: '原木工字钉', jpLabel: '木製ピン' },
  { id: 'brassPin', label: '黄铜工字钉', jpLabel: '真鍮鋲' },
  { id: 'mapPin', label: '珍珠大头针', jpLabel: 'パールピン' },
  { id: 'woodenPeg', label: '迷你原木夹', jpLabel: '木クリップ' },
  { id: 'clip', label: '复古黄铜夹', jpLabel: 'クリップ' },
  { id: 'photoCorners', label: '复古相角贴', jpLabel: 'コーナー' },
  { id: 'none', label: '无固定物', jpLabel: 'なし' },
];

export interface ArrangementPreset {
  id: ArrangementMode;
  label: string;
  desc: string;
}

export const ARRANGEMENT_PRESETS: ArrangementPreset[] = [
  { id: 'seasonColorHybrid', label: '四季 · 季内按色彩', desc: '冬春夏秋顺时针，同季按色相和明度衔接' },
  { id: 'seasonsClockwise', label: '四季 · 季内按日期', desc: '从 12 月顺时针排到 11 月，同月按时间排序' },
  { id: 'colorGradientV', label: '纵向色阶 ↓', desc: '色相从上至下变化' },
  { id: 'colorDown', label: '对角色阶 ↘', desc: '从左上到右下按色相排列' },
  { id: 'colorUp', label: '对角色阶 ↗', desc: '从左下到右上按色相排列' },
  { id: 'colorOrbit', label: '同心色环 ◎', desc: '从中心向外依次过渡色相' },
  { id: 'colorClockwise', label: '四区色相顺时针', desc: '冷蓝→樱粉→翠绿→暖金顺时针平滑环流全画布' },
  { id: 'colorGradientH', label: '横幅色彩渐层', desc: '从左至右按色相丝滑渐变铺满' },
  { id: 'colorGradientDiag', label: '斜向晨昏光阶', desc: '左上明亮轻盈渐变至右下沉静夜色' },
  { id: 'colorRadial', label: '中心高光漫射', desc: '高光通透居中，向外温柔沉降过渡' },
  { id: 'chronological', label: '时间顺序铺排', desc: '严格按拍摄时间从早到晚流转' },
  { id: 'scatter', label: '有机随机散排', desc: '打散时间与色彩，随机平衡铺满' },
];

export interface AtmospherePreset {
  id: AtmosphereMode;
  label: string;
  jpLabel: string;
  desc: string;
}

export const ATMOSPHERE_PRESETS: AtmospherePreset[] = [
  { id: 'komorebi', label: '树影婆娑', jpLabel: '木漏れ日', desc: '真实高斯柔焦枝叶投影与斑驳暖金光斑' },
  { id:'shoji',label:'障子晨光',jpLabel:'朝凪',desc:'漫射晨光，暖白纸窗与渐隐木棂' },
  { id: 'windowSun', label: '午后斜窗', jpLabel: '窓影', desc: '透视斜射木格窗光束，冷暖明暗分明' },
  { id: 'venetianSoft', label: '柔光百叶', jpLabel: '柔ブラインド', desc: '渐弱衰减的细腻斜向百叶光栅' },
  { id: 'prismWarm', label: '棱镜虹光', jpLabel: 'プリズム', desc: '暖阳斜照叠加一角极淡彩虹折射光晕' },
  { id: 'goldenRim', label: '黄金暮光', jpLabel: '薄暮光', desc: '方向性暖金夕阳漫射与沉静冷调暗部' },
  { id: 'none', label: '纯净自然光', jpLabel: 'なし', desc: '关闭环境光影叠加' },
];

export interface FilmStyleSpec {
  id: FilmStylePreset;
  label: string;
  jpLabel: string;
  desc: string;
}

export const FILM_STYLE_PRESETS: FilmStyleSpec[] = [
  { id: 'kodak35', label: '35mm 柯达金卷', jpLabel: '35mm', desc: '紧致齿孔边 · 逐格帧号与 DX 光码' },
  { id: 'fuji120', label: '120 中画幅', jpLabel: '120判', desc: '极窄无齿孔片边 · 清透青绿印记' },
  { id: 'slideMount', label: '反转片幻灯框', jpLabel: 'スライド', desc: '透亮白灯箱 · 复古压纹幻灯纸框' },
  { id: 'hasselblad', label: '哈苏 6×6 印样', jpLabel: 'ハッセル', desc: '暗房接触印样 · 经典双 V 型缺口' },
  { id: 'cinema35', label: '电影宽银幕', jpLabel: 'シネマ', desc: '紧致横卷 · 暖红暗边电影编码' },
];

export interface CanvasFrameSpec {
  id: CanvasFrameStyleId;
  label: string;
  desc: string;
  swatch: string;
}

export const CANVAS_FRAME_PRESETS: CanvasFrameSpec[] = [
  { id: 'none', label: '无外框', desc: '画布直边', swatch: 'transparent' },
  { id: 'galleryMat', label: '美术馆卡纸', desc: '纯白宽留白斜切槽', swatch: '#FAF7F0' },
  { id: 'oakFrame', label: '白橡木画框', desc: '45°斜拼原木+衬卡', swatch: '#BA9971' },
  { id: 'walnutFrame', label: '胡桃木画框', desc: '沉稳深胡桃木框', swatch: '#5E4432' },
  { id: 'champagneFrame', label: '拉丝香槟金', desc: '极细金属博物馆框', swatch: '#C9B89A' },
  { id: 'matteBlack', label: '极简哑光黑', desc: '画廊级黑框配细线', swatch: '#2B2927' },
  { id: 'paperBorder', label: '手账留白边', desc: '暖白相纸四周白边', swatch: '#FCF9F2' },
  { id: 'filmMask', label: '暗房黑边', desc: '微糙胶片显影黑框', swatch: '#1D1C1A' },
];

export interface TonePresetSpec {
  id: TonePresetId;
  label: string;
  jpLabel: string;
  desc: string;
  swatchGradient: string;
}

export const TONE_PRESETS: TonePresetSpec[] = [
  { id: 'original', label: '忠实原色', jpLabel: '原色', desc: '直通原生 XDR HDR 影调', swatchGradient: 'linear-gradient(135deg, #D5DFE8 0%, #C8B8A8 100%)' },
  { id: 'airy', label: '日系清透', jpLabel: '透明感', desc: '提亮通透·微青暗部·轻盈空气感', swatchGradient: 'linear-gradient(135deg, #E8F4F8 0%, #F4EEE2 100%)' },
  { id: 'classicNeg', label: '富士 C-Neg', jpLabel: 'ネガ', desc: '青绿阴影·暖赤高光·复古街头感', swatchGradient: 'linear-gradient(135deg, #4E7A74 0%, #D99B78 100%)' },
  { id: 'classicChrome', label: '经典正片', jpLabel: 'クローム', desc: '克制低饱和·纪实硬朗层次', swatchGradient: 'linear-gradient(135deg, #6E7D82 0%, #C7B99D 100%)' },
  { id: 'pro400h', label: 'Pro 400H', jpLabel: '薄青', desc: '青薄荷通透高光·梦幻清冷日系', swatchGradient: 'linear-gradient(135deg, #B8DAD8 0%, #EDF0EC 100%)' },
  { id: 'portra400', label: 'Portra 400', jpLabel: '柔暖', desc: '奶油肤色·琥珀午后胶片质感', swatchGradient: 'linear-gradient(135deg, #DFBE9E 0%, #F3DFBE 100%)' },
  {id:'daylight',label:'日光 100',jpLabel:'DAYLIGHT',desc:'原创胶片曲线',swatchGradient:'linear-gradient(135deg,#ded1ad,#46616a)'},
  {id:'tungsten',label:'钨丝 800',jpLabel:'TUNGSTEN',desc:'原创胶片曲线',swatchGradient:'linear-gradient(135deg,#ded1ad,#46616a)'},
  {id:'slide50',label:'山野反转 50',jpLabel:'SLIDE50',desc:'原创胶片曲线',swatchGradient:'linear-gradient(135deg,#ded1ad,#46616a)'},
  {id:'rose',label:'樱雾 160',jpLabel:'ROSE',desc:'原创胶片曲线',swatchGradient:'linear-gradient(135deg,#ded1ad,#46616a)'},
  {id:'chrome',label:'蓝调 64',jpLabel:'CHROME',desc:'原创胶片曲线',swatchGradient:'linear-gradient(135deg,#ded1ad,#46616a)'},
  {id:'print',label:'暗房 320',jpLabel:'PRINT',desc:'原创胶片曲线',swatchGradient:'linear-gradient(135deg,#ded1ad,#46616a)'},
];

export interface StyleMeta {
  id: CollageStyleId;
  name: string;
  jpName: string;
  tagline: string;
  freeform: boolean;
  featured?: boolean;
  badge?: string;
}

export const STYLE_LIST: StyleMeta[] = [
  {
    id: 'photowall',
    name: '拟物照片墙',
    jpName: 'MEMORY WALL',
    tagline: '明信片混搭 · 地图贴纸 · 数字镂空 · 麻绳木夹串',
    freeform: true,
    featured: true,
  },
  {
    id: 'standard',
    name: '标准极简拼图',
    jpName: 'GRID',
    tagline: '矩形/圆角/圆形色票 · 无缝色阶流光 · 吸附换位',
    freeform: false,
  },
  {
    id: 'film',
    name: '复古胶卷印样',
    jpName: 'CONTACT SHEET',
    tagline: '35mm 金卷 · 120 · 幻灯框 · 哈苏印样 · 紧致无黑边',
    freeform: false,
    badge: '重做',
  },
  {
    id: 'gallery',
    name: '美术馆展厅',
    jpName: 'GALLERY',
    tagline: '离线足迹地图 · 展厅射灯 · 实木画框 · 展品铭牌',
    freeform: false,
  },
  {
    id: 'postcard',
    name: '旅途明信片簿',
    jpName: 'POSTCARD',
    tagline: '航空条纹边 · 邮票邮戳印记 · 寄给时光',
    freeform: false,
  },
  {
    id: 'zine',
    name: '画册杂志排印',
    jpName: 'EDITORIAL',
    tagline: '月份章节编排与大片留白 · 杂志跨页版式',
    freeform: false,
  },
  {
    id: 'calendar',
    name: '十二月编年历',
    jpName: 'TWELVE MONTHS',
    tagline: '按十二个月份网格排布全年回忆',
    freeform: false,
    badge: '新',
  },
];

export type NormalizedFilmCartridgeId =
  | 'none'
  | 'kodakGold200'
  | 'kodakPortra400'
  | 'kodakUltramax400'
  | 'fujiSuperia400'
  | 'ilfordHp5'
  | 'cinestill800t';

export interface FilmCartridgeSpec {
  id: Exclude<NormalizedFilmCartridgeId, 'none'>;
  brand: string;
  name: string;
  iso: string;
  code: string;
  edgeLabel: string;
  swatch: [string, string, string];
  desc: string;
}

export const FILM_CARTRIDGE_PRESETS: FilmCartridgeSpec[] = [
  {
    id: 'kodakGold200',
    brand: 'Kodak',
    name: 'Gold 200',
    iso: '200',
    code: 'GB 135-36',
    edgeLabel: 'KODAK GOLD 200',
    swatch: ['#F4B41A', '#C9241B', '#171512'],
    desc: '经典暖金烤漆铁壳 · 日光彩负',
  },
  {
    id: 'kodakPortra400',
    brand: 'Kodak',
    name: 'Portra 400',
    iso: '400',
    code: 'PORTRA 400',
    edgeLabel: 'KODAK PORTRA 400',
    swatch: ['#E6C57A', '#5C4026', '#C9241B'],
    desc: '哑光香槟金 · 专业人像负片',
  },
  {
    id: 'kodakUltramax400',
    brand: 'Kodak',
    name: 'UltraMax 400',
    iso: '400',
    code: 'GC 135-36',
    edgeLabel: 'KODAK 400 GC',
    swatch: ['#F5B718', '#1B499B', '#C9241B'],
    desc: '黄蓝撞色经典壳 · 高感光旅行卷',
  },
  {
    id: 'fujiSuperia400',
    brand: 'FUJIFILM',
    name: 'Superia 400',
    iso: '400',
    code: 'CH 135-36',
    edgeLabel: 'FUJI SUPERIA 400',
    swatch: ['#0E6B47', '#0A3E2A', '#E8E6DF'],
    desc: '富士墨绿金属壳 · 日系清透色调',
  },
  {
    id: 'ilfordHp5',
    brand: 'ILFORD',
    name: 'HP5 Plus 400',
    iso: '400',
    code: 'HP5 PLUS',
    edgeLabel: 'ILFORD HP5 PLUS',
    swatch: ['#F0EFEA', '#161618', '#A5A8AE'],
    desc: '黑白极简银灰壳 · 银盐纪实经典',
  },
  {
    id: 'cinestill800t',
    brand: 'CineStill',
    name: '800Tungsten',
    iso: '800T',
    code: '800T C-41',
    edgeLabel: 'CINESTILL 800T',
    swatch: ['#F3EEE2', '#B82924', '#1E1B18'],
    desc: '奶白红标电影卷 · 夜景灯光光晕',
  },
];

export function normalizeFilmCartridge(id?: FilmCartridgeId | string | null): NormalizedFilmCartridgeId {
  switch (id) {
    case 'honey':
    case 'kodakGold200':
      return 'kodakGold200';
    case 'kodakPortra400':
      return 'kodakPortra400';
    case 'kodakUltramax400':
      return 'kodakUltramax400';
    case 'fern':
    case 'fujiSuperia400':
      return 'fujiSuperia400';
    case 'carbon':
    case 'ilfordHp5':
      return 'ilfordHp5';
    case 'cinestill':
    case 'cinestill800t':
      return 'cinestill800t';
    default:
      return 'none';
  }
}

export const FILM_STOCKS = {
  obsidian: { label: '炭黑银盐', base: '#1E1D1B', edgeText: '#D9AE68', sprocketCut: '#EFECE6', frameBg: '#141311' },
  warmSepia: { label: '棕褐暖卷', base: '#2F2620', edgeText: '#E8C07D', sprocketCut: '#F2EDE4', frameBg: '#231B16' },
  softSlate: { label: '雾青负片', base: '#273033', edgeText: '#B7D4C9', sprocketCut: '#ECECE7', frameBg: '#1E2527' },
  ivoryLight: { label: '白灯箱印样', base: '#F5F2EB', edgeText: '#6F6457', sprocketCut: '#DDD6CA', frameBg: '#FFFFFF' },
} as const;

export const GALLERY_FRAME_MATERIALS: Record<GalleryFrameMaterial, { label: string; outer: string; inner: string; bevel: string }> = {
  oak: { label: '白橡木', outer: '#B8976F', inner: '#8C6B46', bevel: '#D2B794' },
  walnut: { label: '胡桃木', outer: '#5D4432', inner: '#3D2B1F', bevel: '#7D5F47' },
  maple: { label: '浅枫木', outer: '#D8C09B', inner: '#B89C73', bevel: '#E7D5B8' },
  champagne: { label: '香槟金', outer: '#C6B496', inner: '#8E7D60', bevel: '#E0D2B8' },
  matteBlack: { label: '哑光黑', outer: '#2E2C2A', inner: '#1A1918', bevel: '#4A4744' },
};

export const CANVAS_RATIO_PRESETS = [
  { id: '4:3' as const, label: '4:3 横版', w: 4, h: 3 },
  { id: '3:4' as const, label: '3:4 竖版', w: 3, h: 4 },
  { id: '1:1' as const, label: '1:1 正方', w: 1, h: 1 },
  { id: '3:2' as const, label: '3:2 相机', w: 3, h: 2 },
  { id: '2:3' as const, label: '2:3 海报', w: 2, h: 3 },
  { id: '16:9' as const, label: '16:9 宽屏', w: 16, h: 9 },
  { id: '9:16' as const, label: '9:16 手机', w: 9, h: 16 },
  { id: '21:9' as const, label: '21:9 电影', w: 21, h: 9 },
  { id: '1:2' as const, label: '1:2 长图', w: 1, h: 2 },
];

export const CANVAS_TARGET_PRESETS: Array<{ id: CanvasTargetPresetId; label: string; px: number }> = [
  { id: '4k', label: '4K (4096)', px: 4096 },
  { id: '6k', label: '6K (6144)', px: 6144 },
  { id: '8k', label: '8K (8192)', px: 8192 },
  { id: '12k', label: '12K (12000)', px: 12000 },
  { id: '16k', label: '16K (16000)', px: 16000 },
  { id: '24k', label: '24K (24000)', px: 24000 },
];

export function createDefaultDocument(folderPath = ''): CollageDocument {
  return {
    version: 3,
    name: '2026 年度旅行拾光',
    folderPath,
    styleId: 'photowall',
    materialRenderMode: 'classic2d',
    arrangement: 'seasonColorHybrid',
    seed: 202612,
    canvas: {
      ratioPreset: '4:3',
      aspectWidth: 4,
      aspectHeight: 3,
      logicalWidth: 4000,
      logicalHeight: 3000,
      resolutionMode: 'perPhoto',
      resolutionTarget: '1080p',
      canvasTargetPreset: '12k',
      customLongEdgePx: 16000,
      photoAspectMode: 'native',
      marginScale: 1.0,
    },
    canvasFrame: {
      style: 'none',
      widthRatio: 0.045,
      matColor: '#FAF7F0',
      innerLine: true,
      showCaption: false,
      captionText: '2026 · YOHAKU TRAVEL ARCHIVE',
    },
    standard: {
      gap: 16,
      padding: 36,
      cornerRadius: 6,
      bgColor: '#F6F2EA',
      borderWidth: 0,
      borderColor: '#FFFFFF',
      tileShape: 'rect',
    },
    photowall: {
      mountMode: 'wall',
      surface: 'warmFelt',
      surfaceTint: '#EDE6DA',
      surfaceTextureStrength: 0.85,
      vignetteStrength: 0.22,
      density: 0.13,
      scaleVariance: 0.14,
      rotationJitter: 5.5,
      frame: 'galleryMat',
      frameMix: true,
      selectedFrames: ['galleryMat', 'polaroid', 'deckle', 'wood', 'stamp'],
      frameBorderWidth: 1.0,
      frameColor: '#FCF9F2',
      polaroidFormat: 'mini',
      polaroidCaption: true,
      showDateStamp: true,
      showCameraStamp: true,
      fastener: 'washiTape',
      fastenerMix: true,
      selectedFasteners: ['washiTape', 'scotchTape', 'corkPin', 'fineNail', 'brassPin', 'woodenPeg'],
      fastenerColor: '#E8C6C0',
      washiPalette: ['#F0E8D8', '#E8C6C0', '#B9C7B0', '#AEC0CE', '#D3A68A', '#E4CE99'],
      selectedWashiColors: ['#F0E8D8', '#E8C6C0', '#B9C7B0', '#AEC0CE', '#D3A68A', '#E4CE99'],
      shadowElevation: 1.0,
      shadowSoftness: 1.1,
      shadowWarmth: 0.65,
      lightAngle: 132,
      komorebi: true,
      komorebiStrength: 0.48,
      showSeasonLabels: false,
      ephemera: false,
    },
    atmosphere: {
      mode: 'none',
      intensity: 0.48,
      angle: 132,
      softness: 0.85,
      warmth: 0.66,
      grain: 0.0,
    },
    film: {
      style: 'kodak35',
      subMode: 'strip35',
      orientation: 'horizontal',
      stockColor: 'obsidian',
      stripGap: 24,
      frameGap: 10,
      showSprockets: true,
      showEdgeCodes: true,
      showFrameNumbers: true,
      showDxBarcode: true,
      showExifStamp: true,
      showDateImprint: true,
      lightboxGlow: true,
      filmLabel: 'YOHAKU 400',
      rowsPerSheet: 0,
      heroGreasePencil: true,
    },
    zine: {
      edition: 'premium',
      bgColor: '#F7F4ED',
      accentColor: '#6E7D71',
      gap: 24,
      margin: 80,
      showMasthead: true,
      showChapterHeaders: true,
      mastheadTitle: '2026 · 岁末拾光',
      mastheadSubtitle: 'A YEAR OF LIGHT, MOTION & STILLNESS',
      heroFrequency: 1.0,
    },
    postcard: {
      surface: 'kraft',
      surfaceTint: '#E2D4BD',
      surfaceTextureStrength: 0.68,
      borderStyle: 'airmail',
      showPostmark: true,
      postmarkText: '2026 · 旅',
      showStampCorner: true,
      gap: 24,
      rotationJitter: 2.0,
      paperTint: '#FCF8F0',
      shadowElevation: 0.95,
    },
    gallery: {
      wallColor: '#F2EFE8',
      showWainscot: true,
      spotlightIntensity: 0.50,
      frameMaterial: 'oak',
      matWidth: 1.05,
      showPlacards: true,
      galleryTitle: '2026 ANNUAL EXHIBITION · 光影回廊',
      gap: 32,
      margin: 84,
    },
    calendar: {
      yearTitle: '2026 · 十二月历',
      subtitle: 'ANNUAL CHRONICLE',
      showYearHeader: true,
      showEmptyMonths: true,
      showJapaneseMonths: false,
      showMonthCounts: true,
      cardBorder: 'hairline',
      bgColor: '#F7F4EC',
      accentColor: '#4A6274',
      cellGap: 26,
      gap: 8,
      margin: 72,
    },
    stickers: [],
    tone: {
      preset: 'original',
      strength: 0.65,
      exposure: 0,
      contrast: 0,
      highlights: 0,
      shadows: 0,
      temperature: 0,
      tint: 0,
      saturation: 0,
      fade: 0,
      grain: 0,
      liftShadows: 0,
      softContrast: 0,
      warmth: 0,
      hdrEnabled: true,
      hdrHeadroom: 3.0,
      hdrPreviewBoost: false,
    },
    stamp: {
      enabled: false,
      title: '2026 · 岁末拾光',
      subtitle: 'TRAVEL JOURNAL',
      position: 'bottom-right',
      showStats: true,
      style: 'framedCard',
      scale: 1.0,
      inkColor: '#3A3530',
    },
    slice: {
      enabled: false,
      rows: 1,
      cols: 1,
      rowCuts: [],
      colCuts: [],
      overlapPx: 0,
      showGuides: true,
    },
    photoOrder: [],
    overrides: {},
    heroIds: [],
    hiddenIds: [],
    showLiveBadges: true,
    liveChoreography: 'wave',
    liveDurationSec: 3.0,
  };
}

export interface CuratedMoodboard {
  id: string;
  name: string;
  jpName: string;
  tagline: string;
  swatchColors: [string, string, string];
  apply: (base: CollageDocument) => Partial<CollageDocument>;
}

export const CURATED_MOODBOARDS: CuratedMoodboard[] = [
  {
    id: 'seasonsWashi',
    name: '四季和纸墙',
    jpName: '四季の壁',
    tagline: '暖白毛毡混搭相框与木夹，柔和清透',
    swatchColors: ['#EDE6DA', '#E8C6C0', '#4A6274'],
    apply: (b) => ({
      styleId: 'photowall',
      arrangement: 'seasonColorHybrid',
      canvas: { ...b.canvas, ratioPreset: '4:3', aspectWidth: 4, aspectHeight: 3, photoAspectMode: 'native', marginScale: 1.0 },
      canvasFrame: { ...b.canvasFrame, style: 'paperBorder', widthRatio: 0.03, innerLine: true, showCaption: false },
      photowall: {
        ...b.photowall,
        mountMode: 'wall',
        surface: 'warmFelt',
        surfaceTint: '#EDE6DA',
        density: 0.13,
        scaleVariance: 0.16,
        rotationJitter: 5.5,
        frameMix: true,
        selectedFrames: ['galleryMat', 'polaroid', 'deckle', 'wood', 'stamp'],
        fastenerMix: true,
        selectedFasteners: ['washiTape', 'scotchTape', 'corkPin', 'fineNail', 'brassPin'],
        shadowElevation: 1.0,
        ephemera: false,
        showRoute: false,
        digits: '',
      },
      atmosphere: { ...b.atmosphere, mode: 'komorebi', intensity: 0.42, warmth: 0.68 },
      tone: { ...b.tone, preset: 'airy', strength: 0.62 },
    }),
  },
  {
    id: 'kyotoTwine',
    name: '麻绳拍立得',
    jpName: 'ポラロイド',
    tagline: '素麻底面垂挂拍立得，午后斜窗暖光',
    swatchColors: ['#E6E0D3', '#C9A86B', '#8E785D'],
    apply: (b) => ({
      styleId: 'photowall',
      arrangement: 'seasonsClockwise',
      canvas: { ...b.canvas, ratioPreset: '4:3', aspectWidth: 4, aspectHeight: 3, photoAspectMode: 'native', marginScale: 1.0 },
      canvasFrame: { ...b.canvasFrame, style: 'none' },
      photowall: {
        ...b.photowall,
        mountMode: 'twine',
        surface: 'linen',
        surfaceTint: '#E6E0D3',
        density: 0.06,
        rotationJitter: 6.0,
        frame: 'polaroid',
        frameMix: false,
        selectedFrames: ['polaroid'],
        polaroidFormat: 'mini',
        showDateStamp: true,
        showCameraStamp: true,
        fastener: 'woodenPeg',
        fastenerMix: true,
        selectedFasteners: ['woodenPeg', 'clip'],
        showRoute: false,
        digits: '',
      },
      atmosphere: { ...b.atmosphere, mode: 'windowSun', intensity: 0.45, warmth: 0.72 },
      tone: { ...b.tone, preset: 'portra400', strength: 0.58 },
    }),
  },
  {
    id: 'poster2026',
    name: '2026 岁末海报',
    jpName: '年賀ポスター',
    tagline: '纵向渐变色阶环绕巨幅 2026 渐变数字',
    swatchColors: ['#F6F2EA', '#FF779D', '#FFE25B'],
    apply: (b) => ({
      styleId: 'standard',
      arrangement: 'colorGradientV',
      canvas: { ...b.canvas, ratioPreset: '3:4', aspectWidth: 3, aspectHeight: 4, photoAspectMode: 'smart34', marginScale: 1.0 },
      canvasFrame: { ...b.canvasFrame, style: 'paperBorder', widthRatio: 0.035, innerLine: true, showCaption: true, captionText: '2026 · YOHAKU TRAVEL ARCHIVE' },
      standard: {
        ...b.standard,
        gap: 6,
        padding: 28,
        cornerRadius: 4,
        borderWidth: 0,
        bgColor: '#F6F2EA',
        tileShape: 'rect',
        digits: '2026',
        poster: true,
        posterFill: 'gradient',
        posterTop: '#FF779D',
        posterBottom: '#FFE25B',
        digitShape: 'round',
        digitScale: 0.96,
      },
      atmosphere: { ...b.atmosphere, mode: 'none' },
      tone: { ...b.tone, preset: 'classicChrome', strength: 0.52 },
    }),
  },
  {
    id: 'tokyoGallery',
    name: '东京摄影年展',
    jpName: '美術館',
    tagline: '白橡木展框、射灯护墙板与忠诚原色',
    swatchColors: ['#F2EFE8', '#B8976F', '#353330'],
    apply: (b) => ({
      styleId: 'gallery',
      arrangement: 'seasonColorHybrid',
      canvas: { ...b.canvas, ratioPreset: '16:9', aspectWidth: 16, aspectHeight: 9, photoAspectMode: 'native', marginScale: 1.0 },
      canvasFrame: { ...b.canvasFrame, style: 'oakFrame', widthRatio: 0.035, innerLine: true, showCaption: true, captionText: '2026 ANNUAL EXHIBITION' },
      gallery: {
        ...b.gallery,
        wallColor: '#F2EFE8',
        frameMaterial: 'oak',
        showWainscot: true,
        showPlacards: true,
        spotlightIntensity: 0.52,
        matWidth: 1.05,
        showRoute: false,
      },
      atmosphere: { ...b.atmosphere, mode: 'none' },
      tone: { ...b.tone, preset: 'original', strength: 0.65 },
    }),
  },
  {
    id: 'kodak35Roll',
    name: '35mm 复古印样',
    jpName: 'フィルム',
    tagline: 'Kodak Gold 200 暗盒与片头，炭黑齿孔怀旧负片',
    swatchColors: ['#1E1D1B', '#F4B41A', '#C9241B'],
    apply: (b) => ({
      styleId: 'film',
      arrangement: 'chronological',
      canvas: { ...b.canvas, ratioPreset: '4:3', aspectWidth: 4, aspectHeight: 3, photoAspectMode: 'native', marginScale: 1.0 },
      canvasFrame: { ...b.canvasFrame, style: 'filmMask', widthRatio: 0.025, innerLine: false, showCaption: false },
      film: {
        ...b.film,
        style: 'kodak35',
        subMode: 'strip35',
        orientation: 'horizontal',
        stockColor: 'obsidian',
        cartridge: 'kodakGold200',
        filmLabel: 'KODAK GOLD 200',
        leader: true,
        singleRoll: false,
        canisterPlacement: 'start',
        showSprockets: true,
        showFrameNumbers: true,
        showDxBarcode: true,
        showEdgeCodes: true,
        showDateImprint: true,
        poster: false,
        digits: '',
      },
      atmosphere: { ...b.atmosphere, mode: 'none' },
      tone: { ...b.tone, preset: 'classicNeg', strength: 0.65 },
    }),
  },
  {
    id: 'atlasJournal',
    name: '旅途足迹手账',
    jpName: '旅の地図',
    tagline: '浅葱棉线地图贴纸搭配明信片与撕边纸',
    swatchColors: ['#FCF6EA', '#BDD5D1', '#BC4D33'],
    apply: (b) => ({
      styleId: 'photowall',
      arrangement: 'chronological',
      canvas: { ...b.canvas, ratioPreset: '4:3', aspectWidth: 4, aspectHeight: 3, photoAspectMode: 'native', marginScale: 1.0 },
      canvasFrame: { ...b.canvasFrame, style: 'galleryMat', widthRatio: 0.032, innerLine: true, showCaption: true, captionText: 'VOYAGE 2026' },
      photowall: {
        ...b.photowall,
        mountMode: 'wall',
        surface: 'washi',
        surfaceTint: '#F6F2EA',
        density: 0.10,
        rotationJitter: 4.5,
        frameMix: true,
        selectedFrames: ['deckle', 'postcard', 'polaroid', 'galleryMat'],
        fastenerMix: true,
        selectedFasteners: ['washiTape', 'brassPin', 'photoCorners'],
        showRoute: true,
        ephemera: true,
        digits: '',
        atlas: {
          ...b.photowall.atlas,
          mode: 'thread',
          base: 'street',
          theme: 'jade',
          lettering: 'bilingual',
          position: 'right',
          size: 0.42,
        },
      },
      atmosphere: { ...b.atmosphere, mode: 'shoji', intensity: 0.36, warmth: 0.6 },
      tone: { ...b.tone, preset: 'pro400h', strength: 0.56 },
    }),
  },
  {
    id: 'premiumZine',
    name: '月刊画册排印',
    jpName: 'EDITORIAL',
    tagline: '按月份自然分章，经典留白杂志排印',
    swatchColors: ['#F7F4ED', '#6E7D71', '#2B2825'],
    apply: (b) => ({
      styleId: 'zine',
      arrangement: 'chronological',
      canvas: { ...b.canvas, ratioPreset: '4:3', aspectWidth: 4, aspectHeight: 3, photoAspectMode: 'native', marginScale: 1.0 },
      canvasFrame: { ...b.canvasFrame, style: 'paperBorder', widthRatio: 0.025, innerLine: false, showCaption: false },
      zine: {
        ...b.zine,
        edition: 'premium',
        spread: 'classic',
        showMasthead: true,
        showChapterHeaders: true,
        bgColor: '#F7F4ED',
        accentColor: '#6E7D71',
      },
      atmosphere: { ...b.atmosphere, mode: 'none' },
      tone: { ...b.tone, preset: 'airy', strength: 0.48 },
    }),
  },
  {
    id: 'momentsNine',
    name: '朋友圈九宫格',
    jpName: '九分割',
    tagline: '1:1 预置 3×3 切刀与四季平滑色阶',
    swatchColors: ['#FAF8F3', '#4A6274', '#B9C7B0'],
    apply: (b) => ({
      styleId: 'standard',
      arrangement: 'seasonColorHybrid',
      canvas: { ...b.canvas, ratioPreset: '1:1', aspectWidth: 1, aspectHeight: 1, photoAspectMode: 'smart34', marginScale: 0.7 },
      canvasFrame: { ...b.canvasFrame, style: 'none' },
      standard: {
        ...b.standard,
        gap: 10,
        padding: 20,
        cornerRadius: 6,
        borderWidth: 0,
        bgColor: '#FAF8F3',
        tileShape: 'rect',
        digits: '',
        poster: false,
      },
      slice: {
        enabled: true,
        rows: 3,
        cols: 3,
        rowCuts: [1 / 3, 2 / 3],
        colCuts: [1 / 3, 2 / 3],
        overlapPx: 0,
        showGuides: true,
      },
      atmosphere: { ...b.atmosphere, mode: 'komorebi', intensity: 0.34, warmth: 0.65 },
      tone: { ...b.tone, preset: 'airy', strength: 0.50 },
    }),
  },
  {
    id: 'calendarChronicle',
    name: '十二月编年历',
    jpName: 'TWELVE MONTHS',
    tagline: '按十二个月份网格排布全年回忆，清雅和纸网格',
    swatchColors: ['#F7F4EC', '#4A6274', '#C6BFB2'],
    apply: (b) => ({
      styleId: 'calendar',
      arrangement: 'chronological',
      canvas: { ...b.canvas, ratioPreset: '4:3', aspectWidth: 4, aspectHeight: 3, photoAspectMode: 'native', marginScale: 1.0 },
      canvasFrame: { ...b.canvasFrame, style: 'paperBorder', widthRatio: 0.025, innerLine: true, showCaption: false },
      calendar: {
        ...b.calendar,
        yearTitle: '2026 · 十二月历',
        showYearHeader: true,
        showEmptyMonths: true,
        showJapaneseMonths: false,
        showMonthCounts: true,
        cardBorder: 'hairline',
        bgColor: '#F7F4EC',
        accentColor: '#4A6274',
      },
      atmosphere: { ...b.atmosphere, mode: 'none' },
      tone: { ...b.tone, preset: 'airy', strength: 0.45 },
    }),
  },
  {
    id: 'singleRoll35',
    name: '整幅单卷胶卷',
    jpName: '一本巻き',
    tagline: '整幅画布化作一卷 35mm 胶卷，首端片头 · 尾端 Kodak 400 暗盒',
    swatchColors: ['#2F2620', '#F5B718', '#1B499B'],
    apply: (b) => ({
      styleId: 'film',
      arrangement: 'chronological',
      canvas: { ...b.canvas, ratioPreset: '4:3', aspectWidth: 4, aspectHeight: 3, photoAspectMode: 'native', marginScale: 1.0 },
      canvasFrame: { ...b.canvasFrame, style: 'none' },
      film: {
        ...b.film,
        style: 'kodak35',
        subMode: 'strip35',
        orientation: 'horizontal',
        stockColor: 'warmSepia',
        cartridge: 'kodakUltramax400',
        filmLabel: 'KODAK 400 GC',
        leader: true,
        singleRoll: true,
        canisterPlacement: 'end',
        showSprockets: true,
        showFrameNumbers: true,
        showDxBarcode: true,
        showEdgeCodes: true,
        showDateImprint: true,
        lightboxGlow: true,
        poster: false,
        digits: '',
      },
      atmosphere: { ...b.atmosphere, mode: 'none' },
      tone: { ...b.tone, preset: 'portra400', strength: 0.55 },
    }),
  },
];

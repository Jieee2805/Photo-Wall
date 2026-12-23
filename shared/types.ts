import type {PosterStyle} from './poster';
export type CollageStyleId =
  | 'photowall'
  | 'standard'
  | 'film'
  | 'gallery'
  | 'postcard'
  | 'zine'
  | 'calendar';

export type ArrangementMode =
  | 'seasonColorHybrid'
  | 'seasonsClockwise'
  | 'colorClockwise'
  | 'colorGradientH'
  | 'colorGradientV'
  | 'colorDown'
  | 'colorUp'
  | 'colorOrbit'
  | 'colorGradientDiag'
  | 'colorRadial'
  | 'chronological'
  | 'scatter';

export type PhotoAspectMode = 'native' | 'smart34' | 'square' | 'smart32';

export type SurfaceId =
  | 'warmFelt'
  | 'sageFelt'
  | 'cork'
  | 'kraft'
  | 'washi'
  | 'linen'
  | 'plaster';

export type FrameId =
  | 'borderless'
  | 'polaroid'
  | 'galleryMat'
  | 'wood'
  | 'deckle'
  | 'postcard'
  | 'stamp'
  | 'metal';

export type FastenerId =
  | 'none'
  | 'washiTape'
  | 'scotchTape'
  | 'brassPin'
  | 'mapPin'
  | 'corkPin'
  | 'fineNail'
  | 'woodPushPin'
  | 'woodenPeg'
  | 'clip'
  | 'photoCorners';

export type AtmosphereMode =
  | 'none'
  | 'komorebi'
  | 'shoji'
  | 'windowSun'
  | 'venetianSoft'
  | 'prismWarm'
  | 'goldenRim';

export type FilmStylePreset =
  | 'kodak35'
  | 'fuji120'
  | 'slideMount'
  | 'hasselblad'
  | 'cinema35';

export type FilmCartridgeId =
  | 'none'
  | 'kodakGold200'
  | 'kodakPortra400'
  | 'kodakUltramax400'
  | 'fujiSuperia400'
  | 'ilfordHp5'
  | 'cinestill800t'
  // Legacy v3/v4 aliases retained for saved project compatibility:
  | 'honey'
  | 'fern'
  | 'carbon'
  | 'cinestill';

export type CanvasFrameStyleId =
  | 'none'
  | 'galleryMat'
  | 'oakFrame'
  | 'walnutFrame'
  | 'champagneFrame'
  | 'matteBlack'
  | 'paperBorder'
  | 'filmMask';

export type PreviewQuality = 'fast' | 'hd' | 'original';

export type TonePresetId =
  | 'daylight'
  | 'tungsten'
  | 'slide50'
  | 'rose'
  | 'chrome'
  | 'print'
  | 'original'
  | 'airy'
  | 'classicNeg'
  | 'classicChrome'
  | 'pro400h'
  | 'portra400'
  | 'warmCream'
  | 'softMist'
  | 'nordicBlue'
  | 'monochrome';

export type LiveChoreography = 'sync' | 'wave' | 'twinkle';

export type CanvasRatioPresetId =
  | '4:3'
  | '3:4'
  | '16:9'
  | '9:16'
  | '3:2'
  | '2:3'
  | '1:1'
  | '21:9'
  | '1:2'
  | 'custom';

export type ResolutionMode = 'perPhoto' | 'canvasTarget';

export type ResolutionTargetId = '720p' | '1080p' | '1440p' | '2k' | '4k' | 'custom';

export type CanvasTargetPresetId = '4k' | '6k' | '8k' | '12k' | '16k' | '24k' | 'custom';

export type InteractionMode = 'pan' | 'edit';

export type StaticExportFormat =
  | 'uhdr-jpeg'
  | 'hdr-heic'
  | 'hdr-png16'
  | 'sdr-jpeg'
  | 'sdr-png'
  | 'bigtiff'
  | 'deepzoom';

export type LiveExportFormat =
  | 'motion-jpg'
  | 'apple-live'
  | 'video-hdr-mp4'
  | 'video-sdr-mp4';

export type GalleryFrameMaterial = 'oak' | 'walnut' | 'maple' | 'champagne' | 'matteBlack';

export interface OklchColor {
  l: number;
  c: number;
  h: number;
}

export interface PhotoAsset {
  id: string;
  filePath: string;
  fileName: string;
  width: number;
  height: number;
  aspect: number;
  fileSize: number;
  mtimeMs: number;
  dateTaken?: string;
  timestampMs?: number;
  cameraModel?: string;
  lensModel?: string;
  focalLength?: string;
  aperture?: string;
  shutterSpeed?: string;
  iso?: number;
  gps?: { lat: number; lng: number };
  isHDR: boolean;
  headroom: number;
  isLive: boolean;
  mp4Offset?: number;
  mp4Length?: number;
  presentationTimestampUs?: number;
  videoDuration?: number;
  oklch: OklchColor;
  dominantHex: string;
  meter?: { low:number; mid:number; high:number; chroma:number; warm:number; green:number };
}

export interface PlacedPhoto {
  photoId: string;
  x: number;
  y: number;
  width: number;
  height: number;
  rotation: number;
  zIndex: number;
  cropX: number;
  cropY: number;
  cropZoom: number;
  isHero: boolean;
  hidden: boolean;
  slotIndex?: number;
  frameOverride?: FrameId;
  fastenerOverride?: FastenerId;
  fastenerColorOverride?: string;
  tapeVariant?: number;
  captionOverride?: string;
  locked?: boolean;
  decorSeed?: number;
  chapterLabel?: string;
  placardText?: string;
}

export interface CanvasFrameConfig {
  style: CanvasFrameStyleId;
  widthRatio: number;     // 0.015 .. 0.11 relative to min(W, H)
  matColor: string;
  innerLine: boolean;
  showCaption: boolean;
  captionText: string;
}

export interface CustomPlace {
  id:string;
  name:string;
  lat:number;
  lng:number;
  radius:number;
}

export interface AtlasConfig {
  excludedCities?:string[];
  rotation?:number;
  panX?:number;
  panY?:number;
  allLabels?:boolean;
  fontFamily?:string;
  showScale?:boolean;
  compass?:boolean;
  border?:'plain'|'keyline'|'double'|'oak';
  pins?:boolean;
  base?:'admin'|'street'|'minimal'|'terrain'|'outline';
  ratio?:number;
  showTitle?:boolean;
  overlap?:number;
  face?:'serif'|'sans'|'maru'|'kaku'|'boldMincho';
  group?:'city'|'photo';
  places?:CustomPlace[];
  assignments?:Record<string,string>;
  anchor?:{x:number;y:number};
  lettering?:'mincho'|'bilingual'|'simple';
  threadWidth?:number;
  pinMetal?:'wood'|'porcelain'|'glass'|'brass'|'red'|'silver';
  localNames?:boolean;
  mode?: 'route'|'dots'|'heat'|'cities'|'thread';
  theme?: 'jade'|'ink'|'sand'|'night';
  size?: number;
  range?: number;
  point?: number;
  position?: 'left'|'right'|'center';
  grid?: boolean;
  labels?: boolean;
  english?: boolean;
  accent?: string;
  title?: string;
  aliases?: Record<string,string>;
  focus?:string;
  labelSize?:number;
  labelLimit?:number;
  local?:boolean;
}

export interface StandardStyleConfig extends PosterStyle {
  poster?:boolean;
  lastDigits?:string;
  posterTop?:string;
  posterBottom?:string;
  digits?:string;
  digitWeight?:number;
  digitShape?:'round'|'square';
  digitScale?:number;
  feather?: number;
  edgeBlur?: number;
  uniform?: boolean;
  gap: number;
  padding: number;
  cornerRadius: number;
  bgColor: string;
  borderWidth: number;
  borderColor: string;
  tileShape: 'rect' | 'rounded' | 'circle';
}

export interface PhotoWallStyleConfig {
  backgroundId?:string;
  backgroundMix?:number;
  lift?:'flat'|'curl'|'mix'|'natural';
  fixing?:'left'|'center'|'right'|'pair'|'varied';
  printCity?:boolean;
  printGPS?:boolean;
  printSettings?:boolean;
  signature?:string;
  digits?:string;
  digitWeight?:number;
  digitShape?:'round'|'square';
  digitScale?:number;
  showRoute?:boolean;
  atlas?:AtlasConfig;
  mountMode: 'wall' | 'twine';
  surface: SurfaceId;
  surfaceTint: string;
  surfaceTextureStrength: number;
  vignetteStrength: number;
  density: number;
  scaleVariance: number;
  rotationJitter: number;
  frame: FrameId;
  frameMix: boolean;
  selectedFrames: FrameId[];
  frameBorderWidth: number;
  frameColor: string;
  polaroidFormat: 'mini' | 'square' | 'wide';
  polaroidCaption: boolean;
  showDateStamp: boolean;
  showCameraStamp: boolean;
  fastener: FastenerId;
  fastenerMix: boolean;
  selectedFasteners: FastenerId[];
  fastenerColor: string;
  washiPalette: string[];
  selectedWashiColors: string[];
  shadowElevation: number;
  shadowSoftness: number;
  shadowWarmth: number;
  lightAngle: number;
  komorebi: boolean;
  komorebiStrength: number;
  showSeasonLabels: boolean;
  ephemera: boolean;
  sealCorner?:'pair'|'tl'|'tr'|'bl'|'br';
  sealX?:number;
  sealY?:number;
  sealScale?:number;
  shadowStrength?:number;
}

export interface AtmosphereConfig {
  mode: AtmosphereMode;
  intensity: number;  // 0..1
  angle: number;      // degrees 0..360
  softness: number;   // 0.2..1.5
  warmth: number;     // 0..1
  grain: number;      // 0..0.5
}

export interface FilmStyleConfig extends PosterStyle {
  cartridge?: FilmCartridgeId;
  leader?: boolean;
  singleRoll?: boolean;
  canisterPlacement?: 'end' | 'start';
  poster?:boolean;
  lastDigits?:string;
  posterTop?:string;
  posterBottom?:string;
  digits?:string;
  digitWeight?:number;
  digitScale?:number;
  digitShape?:'round'|'square';
  perforationScale?: number;
  edgeInk?: string;
  firstFrame?: number;
  rebateScale?: number;
  style: FilmStylePreset;
  subMode: 'strip35' | 'contact120'; // legacy synced
  orientation: 'horizontal' | 'vertical';
  stockColor: 'obsidian' | 'warmSepia' | 'softSlate' | 'ivoryLight';
  stripGap: number;
  frameGap: number;
  showSprockets: boolean;
  showEdgeCodes: boolean;
  showFrameNumbers: boolean;
  showDxBarcode: boolean;
  showExifStamp: boolean;
  showDateImprint: boolean;
  lightboxGlow: boolean;
  filmLabel: string;
  rowsPerSheet: number;
  heroGreasePencil: boolean;
}

export interface ZineStyleConfig {
  fontFamily?:string;
  issue?:string;
  spread?:'classic'|'index'|'panorama'|'columns';
  columns?:number;
  edition: 'premium' | 'brutus' | 'kinfolk';
  bgColor: string;
  accentColor: string;
  gap: number;
  margin: number;
  showMasthead: boolean;
  showChapterHeaders: boolean;
  mastheadTitle: string;
  mastheadSubtitle: string;
  heroFrequency: number;
}

export interface PostcardStyleConfig {
  surface: SurfaceId;
  surfaceTint: string;
  surfaceTextureStrength: number;
  borderStyle: 'airmail' | 'linenCream' | 'classicDouble';
  showPostmark: boolean;
  postmarkText: string;
  showStampCorner: boolean;
  gap: number;
  rotationJitter: number;
  paperTint: string;
  shadowElevation: number;
}

export interface GalleryStyleConfig {
  backgroundId?:string;
  backgroundMix?:number;
  atlas?:AtlasConfig;
  venue?: string;
  showRoute?: boolean;
  captionMode?: 'camera' | 'date' | 'place' | 'city' | 'settings' | 'gps';
  fontFamily?:string;
  matColor?: string;
  railWidth?: number;
  lightCount?: number;
  wallColor: string;
  showWainscot: boolean;
  spotlightIntensity: number;
  frameMaterial: GalleryFrameMaterial;
  matWidth: number;
  showPlacards: boolean;
  galleryTitle: string;
  gap: number;
  margin: number;
}

export type LocalGrade = Partial<Pick<ToneConfig,'exposure'|'contrast'|'temperature'|'saturation'|'shadows'|'highlights'>>;
export interface ToneConfig {
  locals?: Record<string,LocalGrade>;
  expandSDR?:number;
  hdrBalance?: number;
  autoBalance?: number;
  autoLift?: number;
  autoColor?: number;
  preset: TonePresetId;
  strength: number;
  exposure: number;
  contrast: number;
  highlights: number;
  shadows: number;
  temperature: number;
  tint: number;
  saturation: number;
  fade: number;
  grain: number;
  liftShadows: number;
  softContrast: number;
  warmth: number;
  hdrEnabled: boolean;
  hdrHeadroom: number;
  hdrPreviewBoost: boolean;
}

export interface StampConfig {
  enabled: boolean;
  title: string;
  subtitle: string;
  position: 'top-center' | 'center-overlay' | 'bottom-right' | 'bottom-center' | 'top-left';
  showStats: boolean;
  style: 'minimal' | 'framedCard' | 'seal';
  scale: number;
  inkColor: string;
}

export interface SliceConfig {
  enabled: boolean;
  rows: number;
  cols: number;
  rowCuts: number[];
  colCuts: number[];
  overlapPx: number;
  showGuides: boolean;
}

export interface CanvasConfig {
  ratioPreset: CanvasRatioPresetId;
  aspectWidth: number;
  aspectHeight: number;
  logicalWidth: number;
  logicalHeight: number;
  resolutionMode: ResolutionMode;
  resolutionTarget: ResolutionTargetId;
  canvasTargetPreset: CanvasTargetPresetId;
  customLongEdgePx: number;
  photoAspectMode: PhotoAspectMode;
  marginScale: number;
}

export interface PhotoOverride {
  x?: number;
  y?: number;
  width?: number;
  height?: number;
  rotation?: number;
  zIndex?: number;
  cropX?: number;
  cropY?: number;
  cropZoom?: number;
  isHero?: boolean;
  hidden?: boolean;
  frameOverride?: FrameId;
  fastenerOverride?: FastenerId;
  fastenerColorOverride?: string;
  captionOverride?: string;
  locked?: boolean;
}

export interface FilmFramePos {
  x: number;
  y: number;
  w: number;
  h: number;
  num: number;
}

export interface CalendarStyleConfig {
  yearTitle: string;
  subtitle: string;
  showYearHeader: boolean;
  showEmptyMonths: boolean;
  showJapaneseMonths: boolean;
  showMonthCounts: boolean;
  cardBorder: 'none' | 'hairline' | 'card';
  bgColor: string;
  accentColor: string;
  fontFamily?: string;
  cellGap: number;
  gap: number;
  margin: number;
}

export type StickerKind = 'text' | 'ticket' | 'stamp' | 'note' | 'tag';

export interface CanvasSticker {
  id: string;
  kind: StickerKind;
  variant: string;
  x: number;          // center X in logical canvas coordinates
  y: number;          // center Y in logical canvas coordinates
  width: number;
  height: number;
  rotation: number;   // degrees
  zIndex: number;
  title: string;
  subtitle?: string;
  body?: string;
  paperColor: string;
  inkColor: string;
  accentColor: string;
  fontFamily?: string;
  opacity?: number;
}

export interface DecorativeLine {
  leadWidth?: number;
  tailWidth?: number;
  rollCapStart?: 'none' | 'leader' | 'canister' | 'both';
  rollCapEnd?: 'none' | 'leader' | 'canister';
  posterBands?:{x:number;y:number;w:number;h:number}[];
  rotation?:number;
  kind:
    | 'atlas'
    | 'poster'
    | 'chapter'
    | 'masthead'
    | 'filmStrip'
    | 'contactFrame'
    | 'calendarCell'
    | 'sticker'
    | 'rule'
    | 'seasonLabel'
    | 'twine'
    | 'wainscot'
    | 'ephemera'
    | 'spotlight';
  x: number;
  y: number;
  width: number;
  height: number;
  label?: string;
  sublabel?: string;
  besideMap?:boolean;
  color?: string;
  orientation?: 'horizontal' | 'vertical';
  sprocketSide?: 'both' | 'none';
  stripIndex?: number;
  frameCount?: number;
  sag?: number;
  filmStyle?: FilmStylePreset;
  framePositions?: FilmFramePos[];
}

export type MaterialRenderMode = 'classic2d' | 'pbr3d';

export interface CollageDocument {
  version: 3;
  name: string;
  folderPath: string;
  styleId: CollageStyleId;
  materialRenderMode?: MaterialRenderMode;
  arrangement: ArrangementMode;
  reverseColor?:boolean;
  reservedOrder?:string[];
  seed: number;
  canvas: CanvasConfig;
  canvasFrame: CanvasFrameConfig;
  standard: StandardStyleConfig;
  photowall: PhotoWallStyleConfig;
  atmosphere: AtmosphereConfig;
  film: FilmStyleConfig;
  zine: ZineStyleConfig;
  postcard: PostcardStyleConfig;
  gallery: GalleryStyleConfig;
  calendar: CalendarStyleConfig;
  stickers?: CanvasSticker[];
  tone: ToneConfig;
  stamp: StampConfig;
  slice: SliceConfig;
  photoOrder: string[];
  overrides: Record<string, PhotoOverride>;
  heroIds: string[];
  hiddenIds: string[];
  showLiveBadges: boolean;
  liveChoreography: LiveChoreography;
  liveDurationSec: number;
}

export interface EstimatedFileSizes {
  uhdrJpegMB: number;
  hdrHeicMB: number;
  sdrPngMB: number;
  png16MB: number;
  bigtiffMB: number;
  videoHdrMB: number;
  motionJpgEachMB: number;
}

export interface ComputedExportDimensions {
  canvasWidthPx: number;
  canvasHeightPx: number;
  exportScale: number;
  megapixels: number;
  avgPhotoWidthPx: number;
  avgPhotoHeightPx: number;
  perSliceWidthPx: number;
  perSliceHeightPx: number;
  qualityTierLabel: string;
  exceedsJpegLimit: boolean;
  recommendedGigapixel: boolean;
  estimatedSizes: EstimatedFileSizes;
}

export interface ExportJobRequest {
  document: CollageDocument;
  photos: PhotoAsset[];
  placed: PlacedPhoto[];
  decorations: DecorativeLine[];
  staticFormats: StaticExportFormat[];
  liveFormats: LiveExportFormat[];
  jpegQuality: number;
  videoMaxEdgePx: number;
  videoDurationSec: number;
  videoChoreography: LiveChoreography;
  videoTransfer: 'pq' | 'hlg';
  motionSDR?:boolean;
  playbackEV?:number;
  appleLiveCoverFormat?: 'heic' | 'jpeg';
  liveCoverMaxEdge?: number | null;
  outputSubdir?: string;
  selectedSliceIndices?: number[];
}

export interface ExportedFileInfo {
  playback?:{animated:number;candidates:number;hdr:boolean};
  path: string;
  fileName: string;
  format: string;
  sliceIndex?: number;
  width: number;
  height: number;
  fileSizeBytes: number;
  isHDR: boolean;
  isLive: boolean;
  isViewer?: boolean;
}

export interface ExportProgressEvent {
  jobId: string;
  status: 'queued' | 'running' | 'completed' | 'error' | 'cancelled';
  stage: string;
  percent: number;
  currentSlice: number;
  totalSlices: number;
  message: string;
  outputDir?: string;
  outputFiles: ExportedFileInfo[];
  error?: string;
}

export const FREEFORM_STYLES: ReadonlySet<CollageStyleId> = new Set([
  'photowall',
]);

export function isFreeformStyle(styleId: CollageStyleId): boolean {
  return FREEFORM_STYLES.has(styleId);
}

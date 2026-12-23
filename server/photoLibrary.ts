import {createHash} from 'node:crypto';
import sharp from 'sharp';
import fs from 'node:fs';
import fsp from 'node:fs/promises';
import path from 'node:path';
import { spawn } from 'node:child_process';
import type { PhotoAsset } from '../shared/types';

export const WORKSPACE_ROOT = path.resolve(__dirname, '..');
export const NATIVE_BIN = path.join(WORKSPACE_ROOT, 'native', 'bin', 'yohaku-engine');
export const CACHE_DIR = path.join(WORKSPACE_ROOT, '.yohaku-cache');
const INDEX_FILE = path.join(CACHE_DIR, 'index.json');
const THUMB320_DIR = path.join(CACHE_DIR, 'thumbs320');
const THUMB480_HDR_DIR = path.join(CACHE_DIR, 'thumbs480hdr');
const THUMB1280_DIR = path.join(CACHE_DIR, 'thumbs1280');
const THUMB1280_HDR_DIR = path.join(CACHE_DIR, 'thumbs1280hdr');
const VIDEO_COMPAT_DIR = path.join(CACHE_DIR, 'video-compat');

const IMAGE_EXTS = new Set(['.jpg', '.jpeg', '.heic', '.heif', '.png', '.webp', '.tif', '.tiff']);

export interface LibraryState {
  folderPath: string;
  photos: PhotoAsset[];
  byId: Map<string, PhotoAsset>;
}

const cacheByKey = new Map<string, PhotoAsset>();
let indexLoaded = false;

export const currentLibrary: LibraryState = {
  folderPath: '',
  photos: [],
  byId: new Map(),
};

function cacheKey(filePath: string, fileSize: number, mtimeMs: number): string {
  return `${filePath}|${fileSize}|${Math.floor(mtimeMs)}`;
}

async function ensureDirs(): Promise<void> {
  await fsp.mkdir(THUMB320_DIR, { recursive: true });
  await fsp.mkdir(THUMB480_HDR_DIR, { recursive: true });
  await fsp.mkdir(THUMB1280_DIR, { recursive: true });
  await fsp.mkdir(THUMB1280_HDR_DIR, { recursive: true });
  await fsp.mkdir(VIDEO_COMPAT_DIR, { recursive: true });
}

async function loadIndex(): Promise<void> {
  if (indexLoaded) return;
  indexLoaded = true;
  await ensureDirs();
  try {
    const raw = await fsp.readFile(INDEX_FILE, 'utf-8');
    const arr = JSON.parse(raw) as PhotoAsset[];
    for (const p of arr) {
      cacheByKey.set(cacheKey(p.filePath, p.fileSize, p.mtimeMs), p);
    }
  } catch {
    // fresh cache
  }
}

async function saveIndex(): Promise<void> {
  try {
    await ensureDirs();
    const arr = Array.from(cacheByKey.values());
    await fsp.writeFile(INDEX_FILE, JSON.stringify(arr), 'utf-8');
  } catch (err) {
    console.warn('[library] Failed saving cache index:', err);
  }
}

async function discoverImages(dirPath: string): Promise<string[]> {
  const results: string[] = [];
  async function walk(cur: string, depth: number) {
    if (depth > 4) return;
    let entries: fs.Dirent[];
    try {
      entries = await fsp.readdir(cur, { withFileTypes: true });
    } catch {
      return;
    }
    for (const entry of entries) {
      if (entry.name.startsWith('.')) continue;
      const full = path.join(cur, entry.name);
      if (entry.isDirectory()) {
        await walk(full, depth + 1);
      } else if (entry.isFile()) {
        const ext = path.extname(entry.name).toLowerCase();
        if (IMAGE_EXTS.has(ext)) {
          results.push(full);
        }
      }
    }
  }
  await walk(dirPath, 0);
  results.sort((a, b) => a.localeCompare(b, undefined, { numeric: true }));
  return results;
}

function runNativeScanChunk(paths: string[]): Promise<Array<PhotoAsset & { error?: string }>> {
  return new Promise((resolve, reject) => {
    const child = spawn(NATIVE_BIN, ['scan'], { stdio: ['pipe', 'pipe', 'pipe'] });
    const outChunks: Buffer[] = [];
    const errChunks: Buffer[] = [];
    child.stdout.on('data', (d) => outChunks.push(d));
    child.stderr.on('data', (d) => errChunks.push(d));
    child.on('error', reject);
    child.on('close', (code) => {
      if (code !== 0) {
        return reject(new Error(Buffer.concat(errChunks).toString('utf-8') || `scan exited ${code}`));
      }
      try {
        const parsed = JSON.parse(Buffer.concat(outChunks).toString('utf-8'));
        resolve(parsed);
      } catch (e) {
        reject(e);
      }
    });
    child.stdin.write(JSON.stringify({ paths, cacheDir: CACHE_DIR, thumbSize: 320 }));
    child.stdin.end();
  });
}

// Pool 48x48 SDR samples locally. Keep HDR metadata separate from display-referred RGB.
async function meterPhoto(asset: PhotoAsset) {
  const pixels=await sharp(path.join(THUMB320_DIR,asset.id+'.jpg')).resize(48,48,{fit:'fill'})
    .removeAlpha().toColourspace('srgb').raw().toBuffer();
  const levels:number[]=[];
  let warm=0, green=0, neutral=0, chroma=0;
  for(let i=0;i<pixels.length;i+=3){
    const r=pixels[i]/255,g=pixels[i+1]/255,b=pixels[i+2]/255;
    const y=.2126*r+.7152*g+.0722*b, c=Math.max(r,g,b)-Math.min(r,g,b);
    levels.push(y);chroma+=c;
    if(y>.24&&y<.9&&c<.105){
      warm+=r-b;green+=g-(r+b)/2;neutral++;
    }
  }
  levels.sort((a,b)=>a-b);
  const q=(p:number)=>levels[Math.floor(levels.length*p)];
  const weight=Math.max(neutral,levels.length*.15);
  asset.meter={low:q(.1),mid:q(.5),high:q(.96),chroma:chroma/levels.length,warm:warm/weight,green:green/weight};
}

export async function scanFolder(
  folderPath: string,
  onProgress?: (done: number, total: number, message: string) => void
): Promise<PhotoAsset[]> {
  await loadIndex();
  const resolved = path.resolve(folderPath.trim());
  const stat = await fsp.stat(resolved);
  if (!stat.isDirectory()) {
    throw new Error(`路径不是文件夹: ${resolved}`);
  }

  onProgress?.(0, 1, '正在枚举照片文件...');
  const allPaths = await discoverImages(resolved);
  if (allPaths.length === 0) {
    currentLibrary.folderPath = resolved;
    currentLibrary.photos = [];
    currentLibrary.byId = new Map();
    return [];
  }

  const cached: PhotoAsset[] = [];
  const toScan: string[] = [];

  for (const fp of allPaths) {
    try {
      const st = await fsp.stat(fp);
      const key = cacheKey(fp, st.size, st.mtimeMs);
      const hit = cacheByKey.get(key);
      if (hit && fs.existsSync(path.join(THUMB320_DIR, `${hit.id}.jpg`))) {
        cached.push(hit);
      } else {
        toScan.push(fp);
      }
    } catch {
      toScan.push(fp);
    }
  }

  const total = allPaths.length;
  let done = cached.length;
  const fresh: PhotoAsset[] = [];

  if (toScan.length > 0) {
    const chunkSize = 32;
    for (let i = 0; i < toScan.length; i += chunkSize) {
      const chunk = toScan.slice(i, i + chunkSize);
      onProgress?.(done, total, `正在解析 HDR / 实况动图与色彩 (${done}/${total})...`);
      const batch = await runNativeScanChunk(chunk);
      for (const item of batch) {
        if (!item.error && item.width > 0 && item.height > 0) {
          const { error: _err, ...asset } = item;
          cacheByKey.set(cacheKey(asset.filePath, asset.fileSize, asset.mtimeMs), asset);
          fresh.push(asset);
        }
        done++;
      }
    }

  }

  const combined = [...cached, ...fresh].sort((a, b) =>
    (a.timestampMs ?? 0) - (b.timestampMs ?? 0) || a.fileName.localeCompare(b.fileName, undefined, { numeric: true })
  );

  const missing=combined.filter(p=>!p.meter);
  if(missing.length){
    onProgress?.(total,total,'正在本机分析明暗与色偏…');
    for(let i=0;i<missing.length;i+=8)await Promise.allSettled(missing.slice(i,i+8).map(meterPhoto));
  }
  if(missing.length||fresh.length)await saveIndex();
  currentLibrary.folderPath = resolved;
  currentLibrary.photos = combined;
  currentLibrary.byId = new Map(combined.map((p) => [p.id, p]));
  onProgress?.(total, total, `已完成扫描：${combined.length} 张照片`);
  return combined;
}

const thumbJobs = new Map<string, Promise<string | null>>();

// Bound full-resolution Core Image work even with several simultaneous viewports.
type ProofTask={args:string[];resolve:()=>void;reject:(e:unknown)=>void};
const queue:ProofTask[]=[];
let running=0;
async function drainProof(){
  if(!queue.length||running>=2)return;
  const first=queue.shift()!, batch=[first], edge=Number(first.args[3]);
  const limit=edge<=480?6:edge<=1280?3:1;
  while(batch.length<limit&&queue[0]?.args[3]===first.args[3])batch.push(queue.shift()!);
  running++;
  try{
    const items=batch.map(({args:[,srcPath,dstPath,,gain,proof]})=>({srcPath,dstPath,gain:Number(gain),proof:proof?JSON.parse(proof):undefined}));
    await runOneShot(NATIVE_BIN,['batch-thumb-hdr',JSON.stringify({maxEdge:edge,items})]).catch(()=>{});
    for(const job of batch){
      if(!fs.existsSync(job.args[2])){
        try{await runOneShot(NATIVE_BIN,job.args)}catch(err){job.reject(err);continue}
      }
      job.resolve();
    }
  }catch(err){batch.forEach(j=>j.reject(err))}
  finally{running--;void drainProof()}
}
function renderProof(args:string[]){
  return new Promise<void>((resolve,reject)=>{
    queue.push({args,resolve,reject});
    if(queue.length<=2)setTimeout(drainProof,18);
  });
}

export async function getThumbPath(id: string, size: 320 | 480 | 1280, wantHDR = false, gain=1, full=false, proof?:string): Promise<string | null> {
  await ensureDirs();
  await loadIndex();
  const asset = currentLibrary.byId.get(id) ?? Array.from(cacheByKey.values()).find((p) => p.id === id);
  if (!asset) return null;

  if(proof&&asset.isHDR)proof=JSON.stringify({...JSON.parse(proof),expandSDR:0});
  if(wantHDR && (asset.isHDR || proof) && (gain!==1 || proof) && size!==320){
    const edge=full?Math.max(asset.width,asset.height):size;
    const hash=createHash('sha256').update(proof??'').digest('hex').slice(0,20);
    const key=asset.id+'_proof33b_'+edge+'_'+Math.round(gain*20)+'_'+hash;
    const file=path.join(size===480?THUMB480_HDR_DIR:THUMB1280_HDR_DIR,key+'.jpg');
    if(fs.existsSync(file))return file;
    const pending=thumbJobs.get(key);
    if(pending)return pending;
    const job=renderProof(['thumb-hdr',asset.filePath,file,String(edge),String(gain),proof??''])
      .then(()=>file).finally(()=>thumbJobs.delete(key));
    thumbJobs.set(key,job);
    return job;
  }
  if (size === 320) {
    const p320 = path.join(THUMB320_DIR, `${id}.jpg`);
    if (fs.existsSync(p320)) return p320;
    const key = `320_${id}`;
    if (thumbJobs.has(key)) return thumbJobs.get(key)!;
    const j = runOneShot(NATIVE_BIN, ['thumb', asset.filePath, p320, '320'])
      .then(() => (fs.existsSync(p320) ? p320 : null))
      .finally(() => thumbJobs.delete(key));
    thumbJobs.set(key, j);
    return j;
  }

  if (size === 480 && wantHDR && asset.isHDR) {
    const p480 = path.join(THUMB480_HDR_DIR, `${id}.jpg`);
    if (fs.existsSync(p480)) return p480;
    const key = `480h_${id}`;
    if (thumbJobs.has(key)) return thumbJobs.get(key)!;
    const j = runOneShot(NATIVE_BIN, ['thumb-hdr', asset.filePath, p480, '480'])
      .then(() => (fs.existsSync(p480) ? p480 : null))
      .finally(() => thumbJobs.delete(key));
    thumbJobs.set(key, j);
    return j;
  }

  if (wantHDR && asset.isHDR) {
    const pHdr = path.join(THUMB1280_HDR_DIR, `${id}.jpg`);
    if (fs.existsSync(pHdr)) return pHdr;
    const key = `1280h_${id}`;
    if (thumbJobs.has(key)) return thumbJobs.get(key)!;
    const j = runOneShot(NATIVE_BIN, ['thumb-hdr', asset.filePath, pHdr, '1280'])
      .then(() => (fs.existsSync(pHdr) ? pHdr : null))
      .finally(() => thumbJobs.delete(key));
    thumbJobs.set(key, j);
    return j;
  }

  const targetEdge = size === 480 ? 480 : 1280;
  const p1280 = path.join(THUMB1280_DIR, `${id}.jpg`);
  if (fs.existsSync(p1280)) return p1280;
  const key = `1280_${id}`;
  if (thumbJobs.has(key)) return thumbJobs.get(key)!;
  const j = runOneShot(NATIVE_BIN, ['thumb', asset.filePath, p1280, String(targetEdge)])
    .then(() => (fs.existsSync(p1280) ? p1280 : null))
    .finally(() => thumbJobs.delete(key));
  thumbJobs.set(key, j);
  return j;
}

let prewarmHdrPromise: Promise<{ generated: number; total: number }> | null = null;

/** Parallel native Swift batch generation of 480px true ISO 21496-1 Gain Map HDR thumbnails */
export async function prewarmHDRThumbs(ids?: string[]): Promise<{ generated: number; total: number }> {
  await ensureDirs();
  await loadIndex();
  if (prewarmHdrPromise) return prewarmHdrPromise;

  const list = ids && ids.length > 0
    ? ids.map((id) => currentLibrary.byId.get(id)).filter((x): x is PhotoAsset => Boolean(x && x.isHDR))
    : currentLibrary.photos.filter((p) => p.isHDR);

  const missing = list
    .map((p) => ({ srcPath: p.filePath, dstPath: path.join(THUMB480_HDR_DIR, `${p.id}.jpg`) }))
    .filter((it) => !fs.existsSync(it.dstPath));

  if (missing.length === 0) return { generated: list.length, total: list.length };

  const reqFile = path.join(CACHE_DIR, `prewarm_hdr_${Date.now()}.json`);
  prewarmHdrPromise = (async () => {
    try {
      await fsp.writeFile(reqFile, JSON.stringify({ maxEdge: 480, items: missing }), 'utf-8');
      await runOneShot(NATIVE_BIN, ['batch-thumb-hdr', reqFile]);
      return { generated: list.length, total: list.length };
    } finally {
      try { await fsp.unlink(reqFile); } catch {}
      prewarmHdrPromise = null;
    }
  })();
  return prewarmHdrPromise;
}

export async function getPhotoAssetByIdAsync(id: string): Promise<PhotoAsset | undefined> {
  await loadIndex();
  return currentLibrary.byId.get(id) ?? Array.from(cacheByKey.values()).find((p) => p.id === id);
}

export function getPhotoAssetById(id: string): PhotoAsset | undefined {
  return currentLibrary.byId.get(id) ?? Array.from(cacheByKey.values()).find((p) => p.id === id);
}

const compatJobs = new Map<string, Promise<string>>();

/**
 * Generates an instant-play, auto-rotated 480p H.264 +faststart preview proxy
 * using Apple Silicon hardware VideoToolbox (with automatic libx264 fallback!).
 */
export async function getCompatVideoPath(asset: PhotoAsset): Promise<string> {
  await ensureDirs();
  const outMp4 = path.join(VIDEO_COMPAT_DIR, `${asset.id}_p480.mp4`);
  if (fs.existsSync(outMp4)) return outMp4;

  const existing = compatJobs.get(asset.id);
  if (existing) return existing;

  const job = (async () => {
    const rawMp4 = path.join(VIDEO_COMPAT_DIR, `${asset.id}_raw_${Date.now()}.mp4`);
    await runOneShot(NATIVE_BIN, [
      'extract-mp4',
      asset.filePath,
      String(asset.mp4Offset ?? 0),
      String(asset.mp4Length ?? 0),
      rawMp4,
    ]);
    try {
      await runOneShot('ffmpeg', [
        '-y',
        '-i', rawMp4,
        '-vf', "scale='min(640,iw)':-2",
        '-c:v', 'h264_videotoolbox',
        '-b:v', '2M',
        '-pix_fmt', 'yuv420p',
        '-movflags', '+faststart',
        '-an',
        outMp4,
      ]);
    } catch {
      // Fallback to software libx264 ultrafast if VideoToolbox rejects unusual Xiaomi clip profiles
      await runOneShot('ffmpeg', [
        '-y',
        '-i', rawMp4,
        '-vf', "scale='min(640,iw)':-2",
        '-c:v', 'libx264',
        '-preset', 'ultrafast',
        '-crf', '26',
        '-pix_fmt', 'yuv420p',
        '-movflags', '+faststart',
        '-an',
        outMp4,
      ]);
    } finally {
      try { await fsp.unlink(rawMp4); } catch {}
    }
    return outMp4;
  })();

  compatJobs.set(asset.id, job);
  try {
    return await job;
  } finally {
    compatJobs.delete(asset.id);
  }
}

export function prewarmLiveClips(ids: string[]): void {
  const unique = Array.from(new Set(ids)).slice(0, 16);
  let cursor = 0;
  const workers = 3;
  const pump = async () => {
    while (cursor < unique.length) {
      const id = unique[cursor++];
      const asset = await getPhotoAssetByIdAsync(id);
      if (asset?.isLive && asset.mp4Offset != null && asset.mp4Length != null) {
        try { await getCompatVideoPath(asset); } catch {}
      }
    }
  };
  for (let i = 0; i < workers; i++) { void pump(); }
}

export function runOneShot(cmd: string, args: string[]): Promise<void> {
  return new Promise((resolve, reject) => {
    const child = spawn(cmd, args, { stdio: ['ignore', 'pipe', 'pipe'] });
    const errChunks: Buffer[] = [];
    child.stderr.on('data', (d) => errChunks.push(d));
    child.on('error', reject);
    child.on('close', (code) => {
      if (code === 0) resolve();
      else reject(new Error(`${path.basename(cmd)} failed (${code}): ${Buffer.concat(errChunks).toString('utf-8').slice(-500)}`));
    });
  });
}

export function computeLibraryStats(photos: PhotoAsset[]) {
  let hdrCount = 0;
  let liveCount = 0;
  let maxHeadroom = 1.0;
  const cameras: Record<string, number> = {};
  for (const p of photos) {
    if (p.isHDR) hdrCount++;
    if (p.isLive) liveCount++;
    if (p.headroom > maxHeadroom) maxHeadroom = p.headroom;
    if (p.cameraModel) cameras[p.cameraModel] = (cameras[p.cameraModel] ?? 0) + 1;
  }
  return { total: photos.length, hdrCount, liveCount, maxHeadroom, cameras };
}

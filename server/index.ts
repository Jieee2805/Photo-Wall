import {cityTile} from './cityDetail';
import {readProofSettings} from '../shared/colorGrading';
import fs from 'node:fs';
import path from 'node:path';
import express from 'express';
import cors from 'cors';
import {
  NATIVE_BIN,
  WORKSPACE_ROOT,
  computeLibraryStats,
  currentLibrary,
  getCompatVideoPath,
  getPhotoAssetByIdAsync,
  getThumbPath,
  prewarmHDRThumbs,
  prewarmLiveClips,
  runOneShot,
  scanFolder,
} from './photoLibrary';
import { EXPORTS_ROOT, getJob, measureJpeg, startExportJob, subscribeJob } from './exportPipeline';
import { getCanisterPropPath, getFastenerPropPath } from './pbrPropService';
import { deleteProject, listProjects, loadProject, pickFolderMacOS, revealInFinder, saveProject } from './projectStore';
import type { ExportJobRequest } from '../shared/types';

const PORT = Number(process.env.PORT || 3721);
const DEFAULT_SAMPLE_FOLDER = '/Users/jie/Pictures/2026';

async function ensureNativeBinary() {
  if (!fs.existsSync(NATIVE_BIN)) {
    console.log('[server] Native binary missing, building yohaku-engine...');
    await runOneShot('bash', [path.join(WORKSPACE_ROOT, 'scripts', 'build-native.sh')]);
  }
}

const app = express();
app.use(cors());
app.use(express.json({ limit: '50mb' }));

app.get('/api/atlas/:key',(req,res)=>{
  const data=cityTile(req.params.key);
  if(!data)return res.sendStatus(404);
  res.set({'Content-Type':'application/json','Content-Encoding':'gzip','Cache-Control':'private, max-age=0, must-revalidate'});
  res.send(data);
});

// 3D PBR Studio Prop Sprites (rendered offline via macOS SceneKit + Metal and cached immutably)
app.get('/api/pbr/canister', async (req, res) => {
  try {
    const stock = String(req.query.stock || 'kodakGold200');
    const lipSide = req.query.lipSide === 'right' ? 'right' : 'left';
    const w = Number(req.query.w) || 960;
    const p = await getCanisterPropPath(stock, lipSide, w);
    if (!p) return res.status(404).end();
    res.setHeader('Cache-Control', 'public, max-age=31536000, immutable');
    res.sendFile(p, { dotfiles: 'allow' });
  } catch (err: any) {
    res.status(500).json({ error: err?.message || 'PBR canister render failed' });
  }
});

app.get('/api/pbr/fastener', async (req, res) => {
  try {
    const type = String(req.query.type || 'brassPin');
    const angle = Number(req.query.angle);
    const color = String(req.query.color || 'E8C6C0');
    const size = Number(req.query.size) || 384;
    const variant = Number(req.query.variant) || 0;
    const p = await getFastenerPropPath(type, angle, color, size, variant);
    if (!p) return res.status(404).end();
    res.setHeader('Cache-Control', 'public, max-age=31536000, immutable');
    res.sendFile(p, { dotfiles: 'allow' });
  } catch (err: any) {
    res.status(500).json({ error: err?.message || 'PBR fastener render failed' });
  }
});

// Health & environment defaults
app.get('/api/health', (_req, res) => {
  res.json({
    ok: true,
    nativeReady: fs.existsSync(NATIVE_BIN),
    defaultFolder: fs.existsSync(DEFAULT_SAMPLE_FOLDER) ? DEFAULT_SAMPLE_FOLDER : '',
    exportsRoot: EXPORTS_ROOT,
    loadedFolder: currentLibrary.folderPath,
    loadedCount: currentLibrary.photos.length,
  });
});

// Scan library (JSON)
app.post('/api/library/scan', async (req, res) => {
  try {
    const folderPath = String(req.body?.folderPath || '').trim();
    if (!folderPath) {
      return res.status(400).json({ error: '请提供有效的照片文件夹路径' });
    }
    const photos = await scanFolder(folderPath);
    res.json({
      folderPath: currentLibrary.folderPath,
      photos,
      stats: computeLibraryStats(photos),
    });
  } catch (err: any) {
    res.status(500).json({ error: err?.message || '扫描失败' });
  }
});

// Scan library (SSE streaming progress)
app.get('/api/library/scan-stream', async (req, res) => {
  const folderPath = String(req.query.folderPath || '').trim();
  res.setHeader('Content-Type', 'text/event-stream');
  res.setHeader('Cache-Control', 'no-cache');
  res.setHeader('Connection', 'keep-alive');
  res.flushHeaders();

  const send = (event: string, data: unknown) => {
    res.write(`event: ${event}\ndata: ${JSON.stringify(data)}\n\n`);
  };

  try {
    const photos = await scanFolder(folderPath, (done, total, message) => {
      send('progress', { done, total, message });
    });
    send('done', {
      folderPath: currentLibrary.folderPath,
      photos,
      stats: computeLibraryStats(photos),
    });
  } catch (err: any) {
    send('error', { error: err?.message || '扫描失败' });
  } finally {
    res.end();
  }
});

// Current loaded library snapshot
app.get('/api/library/current', (_req, res) => {
  res.json({
    folderPath: currentLibrary.folderPath,
    photos: currentLibrary.photos,
    stats: computeLibraryStats(currentLibrary.photos),
  });
});

// Serve 320px, 480px HDR, or 1280px cached thumbnails (pass ?hdr=1 for genuine ISO 21496-1 Gain Map HDR preview!)
app.get('/api/photos/:id/thumb', async (req, res) => {
  try {
    const rawSize = Number(req.query.size);
    const size: 320 | 480 | 1280 = rawSize === 1280 ? 1280 : rawSize === 480 ? 480 : 320;
    const wantHDR = req.query.hdr === '1';
    const rawGain=Number(req.query.gain);
    const gain=Number.isFinite(rawGain)?Math.max(8,Math.min(32,Math.round(rawGain*20)))/20:1;
    const p = await getThumbPath(req.params.id, size, wantHDR, gain,req.query.full==='1',readProofSettings(String(req.query.proof??'')));
    if (!p) return res.status(404).end();
    res.setHeader('Cache-Control', 'public, max-age=86400');
    res.sendFile(p, { dotfiles: 'allow' });
  } catch (err: any) {
    res.status(500).json({ error: err?.message || 'Thumbnail error' });
  }
});

// Stream untouched original photo (for 100%+ zoom razor-sharp native HDR inspection!)
app.get('/api/photos/:id/original', async (req, res) => {
  try {
    const asset = await getPhotoAssetByIdAsync(req.params.id);
    if (!asset || !fs.existsSync(asset.filePath)) return res.status(404).end();
    const ext = path.extname(asset.filePath).toLowerCase();
    const mime =
      ext === '.png' ? 'image/png'
      : ext === '.heic' || ext === '.heif' ? 'image/heic'
      : ext === '.webp' ? 'image/webp'
      : ext === '.tif' || ext === '.tiff' ? 'image/tiff'
      : 'image/jpeg';
    res.setHeader('Content-Type', mime);
    res.setHeader('Cache-Control', 'public, max-age=86400');
    res.sendFile(asset.filePath);
  } catch (err: any) {
    res.status(500).json({ error: err?.message || 'Original stream error' });
  }
});

// Pre-warm 480px true ISO 21496-1 Gain Map HDR thumbnails in parallel
app.post('/api/photos/prewarm-hdr', async (req, res) => {
  try {
    const ids = Array.isArray(req.body?.ids) ? req.body.ids.map(String) : undefined;
    const result = await prewarmHDRThumbs(ids);
    res.json({ ok: true, ...result });
  } catch (err: any) {
    res.status(500).json({ error: err?.message || 'HDR prewarm failed' });
  }
});

// Pre-warm instant H.264 Live preview proxies in background
app.post('/api/photos/prewarm-live', (req, res) => {
  const ids = Array.isArray(req.body?.ids) ? req.body.ids.map(String) : [];
  prewarmLiveClips(ids);
  res.json({ ok: true, count: Math.min(16, ids.length) });
});

// Instant auto-rotated H.264 +faststart Live Photo preview (pass ?raw=1 for raw Xiaomi HEVC byte-range stream)
app.get('/api/photos/:id/video', async (req, res) => {
  const asset = await getPhotoAssetByIdAsync(req.params.id);
  if (!asset || !asset.isLive || asset.mp4Offset == null || asset.mp4Length == null) {
    return res.status(404).json({ error: 'Not a Live Photo' });
  }

  if (req.query.raw !== '1') {
    try {
      const mp4File = await getCompatVideoPath(asset);
      res.setHeader('Content-Type', 'video/mp4');
      res.setHeader('Cache-Control', 'public, max-age=86400');
      return res.sendFile(mp4File, { dotfiles: 'allow' });
    } catch (err: any) {
      return res.status(500).json({ error: err?.message || 'Transcode error' });
    }
  }

  const baseStart = asset.mp4Offset;
  const totalLen = asset.mp4Length;
  const range = req.headers.range;

  res.setHeader('Content-Type', 'video/mp4');
  res.setHeader('Accept-Ranges', 'bytes');
  res.setHeader('Cache-Control', 'public, max-age=86400');

  if (!range) {
    res.status(200);
    res.setHeader('Content-Length', totalLen);
    return fs.createReadStream(asset.filePath, {
      start: baseStart,
      end: baseStart + totalLen - 1,
    }).pipe(res);
  }

  const m = range.match(/bytes=(\d*)-(\d*)/);
  if (!m) return res.status(416).end();
  const relStart = m[1] ? parseInt(m[1], 10) : 0;
  const relEnd = m[2] ? Math.min(totalLen - 1, parseInt(m[2], 10)) : totalLen - 1;
  if (relStart >= totalLen || relStart > relEnd) {
    res.setHeader('Content-Range', `bytes */${totalLen}`);
    return res.status(416).end();
  }

  res.status(206);
  res.setHeader('Content-Range', `bytes ${relStart}-${relEnd}/${totalLen}`);
  res.setHeader('Content-Length', relEnd - relStart + 1);
  fs.createReadStream(asset.filePath, {
    start: baseStart + relStart,
    end: baseStart + relEnd,
  }).pipe(res);
});

app.post('/api/estimate-jpeg',async(req,res)=>{
  try {
    res.json(await measureJpeg(req.body));
  } catch(err) {
    res.status(400).json({error:err instanceof Error && !err.message.includes('failed') ? err.message : '试编码失败，请使用预估范围'});
  }
});

// Export job API
app.post('/api/export', (req, res) => {
  try {
    const body = req.body as ExportJobRequest;
    if (!body?.document || !Array.isArray(body.photos) || !Array.isArray(body.placed)) {
      return res.status(400).json({ error: 'Invalid export payload' });
    }
    const jobId = startExportJob(body);
    res.json({ jobId });
  } catch (err: any) {
    res.status(500).json({ error: err?.message || 'Failed starting export' });
  }
});

app.get('/api/export/:jobId', (req, res) => {
  const job = getJob(req.params.jobId);
  if (!job) return res.status(404).json({ error: 'Job not found' });
  res.json(job);
});

app.get('/api/export/:jobId/events', (req, res) => {
  res.setHeader('Content-Type', 'text/event-stream');
  res.setHeader('Cache-Control', 'no-cache');
  res.setHeader('Connection', 'keep-alive');
  res.flushHeaders();

  const unsub = subscribeJob(req.params.jobId, (ev) => {
    res.write(`data: ${JSON.stringify(ev)}\n\n`);
    if (ev.status === 'completed' || ev.status === 'error' || ev.status === 'cancelled') {
      res.end();
    }
  });
  req.on('close', () => unsub());
});

// System helpers (native macOS folder picker + reveal in Finder)
app.post('/api/system/pick-folder', async (_req, res) => {
  const selected = await pickFolderMacOS();
  res.json({ folderPath: selected });
});

app.post('/api/system/reveal', async (req, res) => {
  try {
    await revealInFinder(String(req.body?.targetPath || EXPORTS_ROOT));
    res.json({ ok: true });
  } catch (err: any) {
    res.status(500).json({ error: err?.message || 'Cannot open Finder' });
  }
});

// Direct one-click import of a single-file .livp Live Photo into macOS Photos app
app.post('/api/system/import-photos', async (req, res) => {
  try {
    const rawTarget = String(req.body?.targetPath || '').trim();
    if (!rawTarget) return res.status(400).json({ error: '缺少 .livp 文件路径' });
    const resolved = path.resolve(rawTarget);
    const allowedRoot = path.resolve(EXPORTS_ROOT);
    if (!resolved.startsWith(allowedRoot + path.sep)) {
      return res.status(403).json({ error: '仅允许导入导出目录内的 .livp 文件' });
    }
    if (!resolved.toLowerCase().endsWith('.livp') || !fs.existsSync(resolved)) {
      return res.status(404).json({ error: '未找到对应的 .livp 实况文件' });
    }
    await runOneShot(NATIVE_BIN, ['import-live-photo', resolved]);
    res.json({ ok: true });
  } catch (err: any) {
    res.status(500).json({ error: err?.message || '导入 macOS 照片失败' });
  }
});

// Project save/load
app.get('/api/projects', async (_req, res) => {
  res.json({ projects: await listProjects() });
});

app.post('/api/projects/save', async (req, res) => {
  try {
    const filePath = await saveProject(String(req.body?.name || 'yohaku'), req.body?.document);
    res.json({ ok: true, filePath });
  } catch (err: any) {
    res.status(500).json({ error: err?.message || 'Save failed' });
  }
});

app.get('/api/projects/:fileName', async (req, res) => {
  try {
    const doc = await loadProject(req.params.fileName);
    res.json({ document: doc });
  } catch (err: any) {
    res.status(404).json({ error: err?.message || 'Project not found' });
  }
});

app.delete('/api/projects/:fileName', async (req, res) => {
  try {
    await deleteProject(req.params.fileName);
    res.json({ ok: true });
  } catch (err: any) {
    res.status(400).json({ error: err?.message || 'Delete failed' });
  }
});

// Serve built client static files when running in production mode
const clientDist = path.join(WORKSPACE_ROOT, 'dist', 'client');
if (fs.existsSync(clientDist)) {
  app.use(express.static(clientDist));
  app.use((req, res, next) => {
    if (req.path.startsWith('/api/')) return next();
    res.sendFile(path.join(clientDist, 'index.html'));
  });
}

ensureNativeBinary()
  .then(() => {
    app.listen(PORT, '127.0.0.1', () => {
      console.log(`[yohaku-server] Running at http://127.0.0.1:${PORT}`);
    });
  })
  .catch((err) => {
    console.error('[yohaku-server] Startup error:', err);
    process.exit(1);
  });

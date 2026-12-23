import fs from 'node:fs';
import fsp from 'node:fs/promises';
import path from 'node:path';
import { execFile } from 'node:child_process';
import type { CollageDocument } from '../shared/types';
import { WORKSPACE_ROOT } from './photoLibrary';

export const PROJECTS_DIR = path.join(WORKSPACE_ROOT, 'projects');

export async function saveProject(name: string, doc: CollageDocument): Promise<string> {
  await fsp.mkdir(PROJECTS_DIR, { recursive: true });
  const safe = name.replace(/[^\w\u4e00-\u9fa5-]+/g, '_').slice(0, 64) || 'yohaku_project';
  const filePath = path.join(PROJECTS_DIR, `${safe}.yohaku.json`);
  await fsp.writeFile(filePath, JSON.stringify({ ...doc, name }, null, 2), 'utf-8');
  return filePath;
}

export async function listProjects(): Promise<Array<{ name: string; fileName: string; updatedAt: number; styleId: string; folderPath: string }>> {
  await fsp.mkdir(PROJECTS_DIR, { recursive: true });
  const files = await fsp.readdir(PROJECTS_DIR);
  const out = [];
  for (const f of files) {
    if (!f.endsWith('.yohaku.json')) continue;
    try {
      const full = path.join(PROJECTS_DIR, f);
      const st = await fsp.stat(full);
      const doc = JSON.parse(await fsp.readFile(full, 'utf-8')) as CollageDocument;
      out.push({
        name: doc.name || f.replace(/\.yohaku\.json$/, ''),
        fileName: f,
        updatedAt: st.mtimeMs,
        styleId: doc.styleId,
        folderPath: doc.folderPath,
      });
    } catch {}
  }
  return out.sort((a, b) => b.updatedAt - a.updatedAt);
}

export async function loadProject(fileName: string): Promise<CollageDocument> {
  const safe = path.basename(fileName);
  const full = path.join(PROJECTS_DIR, safe);
  if (!fs.existsSync(full)) throw new Error('工程文件不存在');
  return JSON.parse(await fsp.readFile(full, 'utf-8')) as CollageDocument;
}

export async function deleteProject(fileName: string): Promise<void> {
  const safe = path.basename(fileName);
  if (!safe.endsWith('.yohaku.json')) throw new Error('无效的工程文件名');
  const full = path.resolve(PROJECTS_DIR, safe);
  if (path.dirname(full) !== path.resolve(PROJECTS_DIR)) throw new Error('非法路径');
  if (!fs.existsSync(full)) throw new Error('工程文件不存在');
  await fsp.unlink(full);
}

export function pickFolderMacOS(): Promise<string | null> {
  return new Promise((resolve) => {
    execFile(
      'osascript',
      ['-e', 'POSIX path of (choose folder with prompt "选择旅行照片文件夹")'],
      (err, stdout) => {
        if (err) return resolve(null);
        const trimmed = stdout.trim().replace(/\/+$/, '');
        resolve(trimmed || null);
      }
    );
  });
}

export function revealInFinder(targetPath: string): Promise<void> {
  return new Promise((resolve, reject) => {
    const exists = fs.existsSync(targetPath);
    if (!exists) return reject(new Error('路径不存在'));
    const stat = fs.statSync(targetPath);
    const args = stat.isDirectory() ? [targetPath] : ['-R', targetPath];
    execFile('open', args, (err) => {
      if (err) reject(err);
      else resolve();
    });
  });
}

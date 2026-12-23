type ReadyCallback = () => void;

interface CacheEntry {
  img: HTMLImageElement;
  loaded: boolean;
  failed: boolean;
  lastUsed: number;
}

const MAX_320_ENTRIES = 2200;
const MAX_1280_ENTRIES = 260;
const MAX_ORIG_ENTRIES = 24;
const MAX_CONCURRENT = 8;

export function previewTierLimit(count: number) {
  if (count > MAX_1280_ENTRIES) return 320;
  if (count > MAX_ORIG_ENTRIES) return 950;
  return Infinity;
}

type Tier = 320 | 1280 | 'orig';

class ImagePyramid {
  private cache320 = new Map<string, CacheEntry>();
  private cache1280 = new Map<string, CacheEntry>();
  private cacheOrig = new Map<string, CacheEntry>();
  private queue: Array<{ id: string; tier: Tier; url: string }> = [];
  private inFlight = new Set<string>();
  private onReady: ReadyCallback | null = null;
  private rafScheduled = false;
  private tick = 0;

  setOnReady(cb: ReadyCallback | null) {
    this.onReady = cb;
  }

  getBestImage(photoId: string, renderedPxLongEdge: number, forceOriginal = false): HTMLImageElement | null {
    this.tick++;
    const wantOrig = forceOriginal || renderedPxLongEdge > 950;
    const wantHi = wantOrig || renderedPxLongEdge > 340;

    if (wantOrig) {
      const orig = this.cacheOrig.get(photoId);
      if (orig && orig.loaded) {
        orig.lastUsed = this.tick;
        return orig.img;
      }
      if (!orig) this.enqueue(photoId, 'orig');
    }

    if (wantHi) {
      const hi = this.cache1280.get(photoId);
      if (hi && hi.loaded) {
        hi.lastUsed = this.tick;
        return hi.img;
      }
      if (!hi) this.enqueue(photoId, 1280);
    }

    const lo = this.cache320.get(photoId);
    if (lo && lo.loaded) {
      lo.lastUsed = this.tick;
      return lo.img;
    }
    if (!lo) this.enqueue(photoId, 320);
    return null;
  }

  private enqueue(id: string, tier: Tier) {
    const key = `${id}_${tier}`;
    if (this.inFlight.has(key)) return;
    if (this.queue.some((q) => q.id === id && q.tier === tier)) return;
    const url = tier === 'orig'
      ? `/api/photos/${encodeURIComponent(id)}/original`
      : `/api/photos/${encodeURIComponent(id)}/thumb?size=${tier}`;
    if (tier === 'orig' || tier === 1280) {
      this.queue.unshift({ id, tier, url });
    } else {
      this.queue.push({ id, tier, url });
    }
    this.pump();
  }

  private cacheFor(tier: Tier) {
    return tier === 'orig' ? this.cacheOrig : tier === 1280 ? this.cache1280 : this.cache320;
  }

  private maxFor(tier: Tier) {
    return tier === 'orig' ? MAX_ORIG_ENTRIES : tier === 1280 ? MAX_1280_ENTRIES : MAX_320_ENTRIES;
  }

  private pump() {
    while (this.inFlight.size < MAX_CONCURRENT && this.queue.length > 0) {
      const task = this.queue.shift()!;
      const key = `${task.id}_${task.tier}`;
      const cache = this.cacheFor(task.tier);
      if (cache.has(task.id)) continue;

      const img = new Image();
      img.decoding = 'async';
      const entry: CacheEntry = { img, loaded: false, failed: false, lastUsed: this.tick };
      cache.set(task.id, entry);
      this.inFlight.add(key);

      const done = (ok: boolean) => {
        this.inFlight.delete(key);
        entry.loaded = ok;
        entry.failed = !ok;
        this.evict(cache, this.maxFor(task.tier));
        if (ok) this.scheduleNotify();
        this.pump();
      };

      img.onload = () => done(true);
      img.onerror = () => done(false);
      img.src = task.url;
    }
  }

  private evict(cache: Map<string, CacheEntry>, max: number) {
    if (cache.size <= max) return;
    const sorted = Array.from(cache.entries()).sort((a, b) => a[1].lastUsed - b[1].lastUsed);
    const toRemove = cache.size - max;
    for (let i = 0; i < toRemove; i++) cache.delete(sorted[i][0]);
  }

  private scheduleNotify() {
    if (this.rafScheduled || !this.onReady) return;
    this.rafScheduled = true;
    requestAnimationFrame(() => {
      this.rafScheduled = false;
      this.onReady?.();
    });
  }

  clear() {
    this.cache320.clear();
    this.cache1280.clear();
    this.cacheOrig.clear();
    this.queue = [];
    this.inFlight.clear();
  }
}

export const imagePyramid = new ImagePyramid();

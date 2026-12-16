import { url } from '@kit.ArkTS';
import { RoutedProbeRequest } from '../../client/RoutedProbe';
import { readText, writeTextAsync } from '../../shared/Files';
import { isCustomService, ServiceSlot, serviceSlotUrl } from './Services';

const ICON_TTL = 24 * 60 * 60 * 1000;
const RETRY_AFTER = 10 * 60 * 1000;
const CACHE_LIMIT = 32;
const PNG_PREFIX = 'data:image/png;base64,';

interface CachedFavicon {
  origin: string;
  png: string;
  savedAt: number;
}

function validPng(data: string): boolean {
  return typeof data === 'string' && data.length < 65536 && data.startsWith('iVBORw0KGgo');
}

// 只解析站点首页中的同源图标。绝不把用户输入的路径、查询参数或凭据转给图标服务。
function declaredIcon(html: string, origin: string): string {
  const links = html.match(/<link\b[^>]{1,2048}>/gi) ?? [];
  for (const link of links) {
    const rel = /\srel\s*=\s*["']?([^"'<>]+)["']/i.exec(link);
    const href = /\shref\s*=\s*["']([^"']+)["']/i.exec(link);
    if (rel === null || href === null || !/(^|\s)(icon|apple-touch-icon)(\s|$)/i.test(rel[1])) { continue; }
    try {
      const target = url.URL.parseURL(href[1], origin + '/');
      if (target.origin === origin && target.username === '' && target.password === '' &&
        !target.pathname.toLowerCase().endsWith('.svg') && target.href.length <= 2048) {
        return target.href;
      }
    } catch (_) {
      continue;
    }
  }
  return '';
}

/** 首页和服务列表共享图标；只处理当前可见范围内的自定义网站，按来源串行获取。 */
@ObservedV2
export class ServiceFaviconStore {
  @Trace images: Record<string, string> = {};
  private origins: Map<string, string> = new Map<string, string>();
  private cache: Map<string, CachedFavicon> = new Map<string, CachedFavicon>();
  private retryAt: Map<string, number> = new Map<string, number>();
  private current?: RoutedProbeRequest;
  private generation: number = 0;
  private route: string = '';
  private path: string = '';
  private loaded?: Promise<void>;
  private writes: Promise<void> = Promise.resolve();
  private targets: string[] = [];
  private slots: ServiceSlot[] = [];

  observe(filesDir: string, cacheDir: string, route: string, slots: ServiceSlot[], activeIds: string[]): void {
    const changed = slots !== this.slots;
    if (changed) {
      this.slots = slots;
      this.origins.clear();
      for (const slot of slots) {
        if (!isCustomService(slot)) { continue; }
        try {
          this.origins.set(slot.id, url.URL.parseURL(serviceSlotUrl(slot)).origin);
        } catch (_) {
          continue;
        }
      }
    }
    if (this.origins.size === 0 && this.loaded === undefined) { return; }
    const targets: string[] = [];
    for (const id of activeIds) {
      const origin = this.origins.get(id);
      if (origin !== undefined && !targets.includes(origin)) { targets.push(origin); }
    }
    if (!changed && this.route === route && targets.length === this.targets.length &&
      targets.every((value: string, i: number): boolean => value === this.targets[i])) { return; }
    this.suspend();
    this.targets = targets;
    this.route = route;
    this.path = cacheDir + '/service-icons.json';
    if (this.loaded === undefined) { this.loaded = this.load(); }
    this.refresh(filesDir, this.generation);
  }

  suspend(): void {
    this.generation++;
    this.current?.cancel();
    this.current = undefined;
    this.targets = [];
  }

  private async load(): Promise<void> {
    try {
      const items = JSON.parse(await readText(this.path) ?? '[]') as CachedFavicon[];
      if (!Array.isArray(items)) { return; }
      for (const item of items.slice(-CACHE_LIMIT)) {
        if (typeof item.origin === 'string' && validPng(item.png) && Number.isFinite(item.savedAt)) {
          this.cache.set(item.origin, item);
        }
      }
    } catch (_) {
      // 缓存可由系统清理，损坏不影响服务配置与连通性检测。
    }
  }

  private publish(): void {
    const images: Record<string, string> = {};
    this.origins.forEach((origin: string, id: string): void => {
      const cached = this.cache.get(origin);
      if (cached !== undefined) { images[id] = PNG_PREFIX + cached.png; }
    });
    this.images = images;
  }

  private persist(): void {
    this.writes = this.writes.then(async (): Promise<void> => {
      const entries: CachedFavicon[] = [];
      this.cache.forEach((value: CachedFavicon): void => { entries.push(value); });
      await writeTextAsync(this.path, JSON.stringify(entries.slice(-CACHE_LIMIT)));
    }).catch((): void => {});
  }

  private async refresh(filesDir: string, generation: number): Promise<void> {
    await this.loaded;
    if (generation !== this.generation) { return; }
    const retained = new Set<string>();
    this.origins.forEach((origin: string): void => { retained.add(origin); });
    const count = this.cache.size;
    this.cache.forEach((item: CachedFavicon): void => {
      if (!retained.has(item.origin)) { this.cache.delete(item.origin); }
    });
    this.retryAt.forEach((_time: number, key: string): void => {
      if (!retained.has(key)) { this.retryAt.delete(key); }
    });
    if (this.cache.size !== count) { this.persist(); }
    this.publish();
    for (const origin of this.targets) {
      const now = Date.now();
      const old = this.cache.get(origin);
      if (old !== undefined && now >= old.savedAt && now - old.savedAt < ICON_TTL) { continue; }
      if ((this.retryAt.get(origin) ?? 0) > now) { continue; }
      const png = await this.fetchIcon(filesDir, origin, generation);
      if (generation !== this.generation) { return; }
      if (!validPng(png)) {
        this.retryAt.set(origin, now + RETRY_AFTER);
        continue;
      }
      this.cache.delete(origin);
      this.cache.set(origin, { origin: origin, png: png, savedAt: now });
      this.publish();
      this.persist();
    }
  }

  private async fetchIcon(filesDir: string, origin: string, generation: number): Promise<string> {
    const first = await this.request(filesDir, origin + '/favicon.ico', false, generation);
    if (validPng(first) || generation !== this.generation) { return first; }
    const html = await this.request(filesDir, origin + '/', true, generation);
    if (generation !== this.generation) { return ''; }
    const link = declaredIcon(html, origin);
    const next = link !== '' && link !== origin + '/favicon.ico' ? link : origin + '/apple-touch-icon.png';
    return this.request(filesDir, next, false, generation);
  }

  private async request(filesDir: string, target: string, html: boolean, generation: number): Promise<string> {
    if (generation !== this.generation) { return ''; }
    const request = new RoutedProbeRequest();
    this.current = request;
    try {
      const response = await request.run(filesDir, {
        url: target, method: 'GET', bodyMode: html ? 'small' : 'favicon', noRedirect: true
      }, 4000, true);
      return response.status === 200 ? response.body : '';
    } catch (_) {
      return '';
    } finally {
      if (request === this.current) { this.current = undefined; }
    }
  }
}

export const serviceFavicons: ServiceFaviconStore = new ServiceFaviconStore();

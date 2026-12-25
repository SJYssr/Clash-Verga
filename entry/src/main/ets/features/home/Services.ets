import { url, util } from '@kit.ArkTS';
import { newId } from '../../shared/profiles/Store';

export interface ServiceInfo {
  id: string;
  name: ResourceStr;
  url: string;
  icon: Resource;
}

export interface ServiceSlot {
  id: string;
  visible: boolean;
  legacy: boolean;
  raw: Record<string, Object>;
}

export const SERVICE_CATALOG: ServiceInfo[] = [
  { id: 'google', name: 'Google', url: 'https://www.google.com/generate_204', icon: $r('app.media.svc_google') },
  { id: 'github', name: 'GitHub', url: 'https://github.com/', icon: $r('app.media.svc_github') },
  { id: 'youtube', name: 'YouTube', url: 'https://www.youtube.com/generate_204', icon: $r('app.media.svc_youtube') },
  { id: 'chatgpt', name: 'ChatGPT', url: 'https://chatgpt.com/', icon: $r('app.media.svc_chatgpt') },
  { id: 'claude', name: 'Claude', url: 'https://claude.ai/', icon: $r('app.media.svc_claude') },
  { id: 'gemini', name: 'Gemini', url: 'https://gemini.google.com/', icon: $r('app.media.svc_gemini') },
  { id: 'netflix', name: 'Netflix', url: 'https://www.netflix.com/', icon: $r('app.media.svc_netflix') },
  { id: 'disney-plus', name: 'Disney+', url: 'https://www.disneyplus.com/', icon: $r('app.media.svc_disney') },
  { id: 'prime-video', name: 'Prime Video', url: 'https://www.primevideo.com/', icon: $r('app.media.svc_primevideo') },
  { id: 'spotify', name: 'Spotify', url: 'https://open.spotify.com/', icon: $r('app.media.svc_spotify') },
  { id: 'tiktok', name: 'TikTok', url: 'https://www.tiktok.com/', icon: $r('app.media.svc_tiktok') },
  { id: 'discord', name: 'Discord', url: 'https://discord.com/', icon: $r('app.media.svc_discord') },
  { id: 'bilibili', name: $r('app.string.svc_bilibili'), url: 'https://www.bilibili.com/',
    icon: $r('app.media.svc_bilibili') }
];

const LEGACY_SERVICES: ServiceInfo[] = [
  { id: 'telegram', name: 'Telegram', url: 'https://web.telegram.org/', icon: $r('app.media.svc_telegram') },
  { id: 'x', name: 'X', url: 'https://x.com/', icon: $r('app.media.svc_x') },
  { id: 'instagram', name: 'Instagram', url: 'https://www.instagram.com/', icon: $r('app.media.svc_instagram') },
  { id: 'wikipedia', name: $r('app.string.svc_wikipedia'), url: 'https://www.wikipedia.org/',
    icon: $r('app.media.svc_wikipedia') },
  { id: 'reddit', name: 'Reddit', url: 'https://www.reddit.com/', icon: $r('app.media.svc_reddit') },
  { id: 'perplexity', name: 'Perplexity', url: 'https://www.perplexity.ai/', icon: $r('app.media.svc_perplexity') },
  { id: 'deepseek', name: 'DeepSeek', url: 'https://chat.deepseek.com/', icon: $r('app.media.svc_deepseek') },
  { id: 'poe', name: 'Poe', url: 'https://poe.com/', icon: $r('app.media.svc_poe') },
  { id: 'huggingface', name: 'Hugging Face', url: 'https://huggingface.co/', icon: $r('app.media.svc_huggingface') },
  { id: 'baidu', name: $r('app.string.svc_baidu'), url: 'https://www.baidu.com/', icon: $r('app.media.svc_baidu') },
  { id: 'netease', name: $r('app.string.svc_netease'), url: 'https://music.163.com/', icon: $r('app.media.svc_netease') }
];

export function serviceInfo(id: string): ServiceInfo | undefined {
  return SERVICE_CATALOG.find((info: ServiceInfo): boolean => info.id === id) ??
    LEGACY_SERVICES.find((info: ServiceInfo): boolean => info.id === id);
}

const CUSTOM_SERVICE_PREFIX = 'web.';
const MAX_SERVICE_URL_BYTES = 2048;

function websiteAddress(input: string): url.URL | undefined {
  // 片段不会发送给网站，也不参与服务去重。内核按最终请求地址的 UTF-8 字节数限制长度。
  const text = input.trim().split('#', 1)[0];
  if (text === '' || text.length > MAX_SERVICE_URL_BYTES || /[\s\\\x00-\x1f\x7f]|%(?![a-f\d]{2})/i.test(text)) {
    return undefined;
  }
  const absolute = /^https?:\/\//i.test(text);
  const address = absolute ? text : 'https://' + text;
  const authority = address.slice(address.indexOf('//') + 2).split(/[/?]/)[0];
  if (authority === '' || authority.includes('@') || authority.endsWith(':')) { return undefined; }
  try {
    const parsed = url.URL.parseURL(address);
    const host = parsed.hostname;
    if ((parsed.protocol !== 'http:' && parsed.protocol !== 'https:') || parsed.username !== '' ||
      parsed.password !== '' || parsed.port === '0' || host === '' || /(^[.-]|\.\.|[.]-|-[.]|-$)/.test(host) ||
      (!absolute && !host.includes('.') && !host.startsWith('[') && host !== 'localhost') ||
      new util.TextEncoder().encodeInto(parsed.href).byteLength > MAX_SERVICE_URL_BYTES) {
      return undefined;
    }
    return parsed;
  } catch (_error) {
    return undefined;
  }
}

export function isCustomService(slot: ServiceSlot): boolean {
  return !slot.legacy && slot.id.startsWith(CUSTOM_SERVICE_PREFIX);
}

export function serviceSlotName(slot: ServiceSlot): ResourceStr {
  const name = slot.raw['name'];
  if (typeof name === 'string' && name.trim() !== '') { return name; }
  return serviceInfo(slot.id)?.name ?? slot.id;
}

export function serviceSlotUrl(slot: ServiceSlot): string {
  if (isCustomService(slot)) { return slot.raw['url'] as string; }
  return serviceInfo(slot.id)?.url ?? '';
}

// 仅首页或原探测地址恢复专用规则。同域的其他路径、端口和查询参数仍按用户填写的网址检测。
function matchingService(address: string): ServiceInfo | undefined {
  const target = address.replace(/^https:\/\/www\./, 'https://');
  const matches = (info: ServiceInfo): boolean => {
    const probe = info.url.replace(/^https:\/\/www\./, 'https://');
    return target === probe || target === probe.replace(/\/generate_204$/, '/');
  };
  return SERVICE_CATALOG.find(matches) ?? LEGACY_SERVICES.find(matches);
}

export function createCustomService(source: string, name: string, slots: ServiceSlot[]): ServiceSlot {
  const target = websiteAddress(source);
  if (target === undefined) { throw new Error('invalid'); }
  const builtin = matchingService(target.href);
  if (slots.some((slot: ServiceSlot): boolean => slot.id === builtin?.id || serviceSlotUrl(slot) === target.href)) {
    throw new Error('duplicate');
  }
  const label = name.trim();
  if (builtin !== undefined) {
    const raw: Record<string, Object> = { 'id': builtin.id, 'visible': true };
    if (label !== '') { raw['name'] = label; }
    return { id: builtin.id, visible: true, legacy: LEGACY_SERVICES.includes(builtin), raw: raw };
  }
  const id = newId(CUSTOM_SERVICE_PREFIX);
  return {
    id: id, visible: true, legacy: false,
    raw: { 'id': id, 'visible': true, 'url': target.href, 'name': label || target.host }
  };
}

export function decodeServiceSlots(stored: Record<string, Object>[], includeDefaults: boolean = false): ServiceSlot[] {
  const slots: ServiceSlot[] = [];
  const seen: Set<string> = new Set<string>();
  for (const record of stored) {
    const id = record['id'] as string;
    if (typeof id !== 'string' || id === '' || seen.has(id)) {
      continue;
    }
    const visible = record['visible'];
    if (visible !== undefined && typeof visible !== 'boolean') {
      throw new Error('invalid service visibility');
    }
    seen.add(id);
    // 备份可以来自其他设备，恢复时也要验证网址。未知服务和无效记录保留原字段，但不发起请求。
    const source = record['url'];
    const target = id.startsWith(CUSTOM_SERVICE_PREFIX) && typeof source === 'string' ?
      websiteAddress(source) : undefined;
    if (target !== undefined) {
      const name = record['name'];
      const normalized = cloneServiceRecord(record);
      normalized['url'] = target.href;
      normalized['name'] = typeof name === 'string' && name.trim() !== '' ? name.trim() : target.host;
      slots.push({ id: id, visible: visible !== false, legacy: false, raw: normalized });
      continue;
    }
    slots.push({
      id: id,
      visible: visible === undefined ? true : visible as boolean,
      legacy: !SERVICE_CATALOG.some((info: ServiceInfo): boolean => info.id === id),
      raw: record
    });
  }
  if (!includeDefaults) { return slots; }
  for (const info of SERVICE_CATALOG) {
    if (!seen.has(info.id)) {
      slots.push({ id: info.id, visible: true, legacy: false, raw: { 'id': info.id, 'visible': true } });
    }
  }
  return slots;
}

function cloneServiceValue(value: Object): Object {
  if (Array.isArray(value)) {
    return (value as Object[]).map((item: Object): Object => cloneServiceValue(item));
  }
  if (value !== null && typeof value === 'object') {
    return cloneServiceRecord(value as Record<string, Object>);
  }
  return value;
}

function cloneServiceRecord(source: Record<string, Object>): Record<string, Object> {
  const copy: Record<string, Object> = {};
  for (const key of Object.keys(source)) {
    copy[key] = cloneServiceValue(source[key]);
  }
  return copy;
}

export function encodeServiceSlots(slots: ServiceSlot[]): Record<string, Object>[] {
  return slots.map((slot: ServiceSlot): Record<string, Object> => {
    const record = cloneServiceRecord(slot.raw);
    record['id'] = slot.id;
    record['visible'] = slot.visible;
    return record;
  });
}

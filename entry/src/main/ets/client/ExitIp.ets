import { RoutedProbeRequest } from './RoutedProbe';
import { RoutedProbeError, RoutedProbeFailure } from './ProbeProtocol';
import { EXIT_IP_QUALITY_SOURCES, ExitIpQuality, exitIpQualityUrl, parseExitIpQuality } from './ExitIpQuality';

// 优先使用一次请求即可返回地址、地区、运营商与类型的服务。所有候选都经过同一条路由。
const IPL_LOCATION = 'https://iplocate.io/api/lookup/';
const IDENT_LOCATION = 'https://ident.me/json';
const IPAPI_LOCATION = 'https://api.ipapi.is/';
const LOOKUP_URLS: string[] = [IPL_LOCATION, IDENT_LOCATION, 'https://ipwho.is/', 'https://api.ip.sb/geoip',
  IPAPI_LOCATION];
const LOOKUP_BUDGET_MS = 15000;
const RETRY_DELAY_MS = 1800;
const TIMEOUT_MS = 5000;
const REFRESH_MS = 60000;
const QUALITY_MAX_AGE_MS = 3 * 24 * 60 * 60 * 1000;
const QUALITY_TIMEOUT_MS = 8000;
const QUALITY_CACHE_LIMIT = 32;

interface ExitIpConnection {
  org?: string;
  isp?: string;
  asn?: number;
}

interface ExitLookupAsn {
  asn?: number | string;
  name?: string;
  org?: string;
  descr?: string;
}

interface ExitLookupLocation {
  country?: string;
  country_code?: string;
}

interface ExitLookupResponse {
  success?: boolean;
  ip?: string;
  country?: string;
  country_code?: string;
  cc?: string;
  aso?: string;
  connection?: ExitIpConnection;
  organization?: string;
  asn_organization?: string;
  asn?: number | string | ExitLookupAsn;
  location?: ExitLookupLocation;
}

export interface ExitLocation {
  ip: string;
  country: string;
  countryCode: string;
  org: string;
  asn: string;
}

function field(value: string | undefined, limit: number = 160): string {
  return typeof value === 'string' ? value.trim().slice(0, limit) : '';
}

// 不同服务的 ASN 分别位于 connection.asn、asn 或 asn.asn。只读取展示所需字段。
export function parseExitLocation(text: string): ExitLocation | undefined {
  let body: ExitLookupResponse;
  try { body = JSON.parse(text) as ExitLookupResponse; } catch (_error) { return undefined; }
  if (body === null || typeof body !== 'object' || body.success === false) { return undefined; }
  const address = field(body.ip);
  if (!validExitAddress(address)) { return undefined; }
  const nested = typeof body.asn === 'object' && body.asn !== null ? body.asn : undefined;
  const rawAsn = body.connection?.asn ?? nested?.asn ?? (typeof body.asn !== 'object' ? body.asn : undefined);
  const number = rawAsn === undefined || rawAsn === null ? '' : rawAsn.toString().trim().toUpperCase().replace(/^AS/, '');
  const code = (field(body.country_code) || field(body.cc) || field(body.location?.country_code)).toUpperCase();
  return {
    ip: address,
    country: field(body.country) || field(body.location?.country),
    countryCode: /^[A-Z]{2}$/.test(code) ? code : '',
    org: field(body.connection?.org) || field(body.connection?.isp) || field(body.asn_organization) ||
      field(body.organization) || field(body.aso) || field(nested?.name) || field(nested?.org) || field(nested?.descr),
    asn: /^[1-9][0-9]{0,9}$/.test(number) && Number(number) <= 4294967295 ? 'AS' + number : ''
  };
}

export interface ExitIp {
  ip: string;
  country: string;
  countryCode: string;
  org: string;
  asn: string;
  source: string;
  checkedAt: number;
  route: string;
  routed: boolean;
  bootId: string;
  revision: number;
}

export function validExitAddress(address: string): boolean {
  if (new RegExp('^[0-9]{1,3}(\\.[0-9]{1,3}){3}$').test(address)) {
    return address.split('.').every((part: string): boolean => Number(part) <= 255);
  }
  if (!address.includes(':') || address.length > 39 || !new RegExp('^[0-9a-fA-F:]+$').test(address)) {
    return false;
  }
  const halves = address.split('::');
  if (halves.length > 2 || halves.some((half: string): boolean => half.startsWith(':') || half.endsWith(':'))) {
    return false;
  }
  const groups = address.split(':').filter((part: string): boolean => part !== '');
  if (!groups.every((part: string): boolean => part.length <= 4)) {
    return false;
  }
  return halves.length === 2 ? groups.length < 8 : groups.length === 8 &&
    !address.startsWith(':') && !address.endsWith(':');
}

function qualityProvider(url: string): string {
  if (url === IPL_LOCATION) { return 'iplocate.io'; }
  if (url === IDENT_LOCATION) { return 'ident.me'; }
  if (url === IPAPI_LOCATION) { return 'ipapi.is'; }
  return '';
}

@ObservedV2
export class ExitIpProbe {
  @Trace result: ExitIp | undefined = undefined;
  @Trace busy: boolean = false;
  @Trace failed: boolean = false;
  @Trace stale: boolean = false;
  @Trace failure: RoutedProbeFailure | '' = '';
  @Trace quality: ExitIpQuality | undefined = undefined;
  @Trace qualityBusy: boolean = false;
  @Trace qualityFailed: boolean = false;
  private generation: number = 0;
  private retryTimer: number = -1;
  private retryUsed: boolean = false;
  private automatic: boolean = false;
  private filesDir: string = '';
  private route: string = '';
  private routed: boolean = false;
  private observing: boolean = false;
  private lastStartedAt: number = 0;
  private request?: RoutedProbeRequest;
  private qualityCache: Map<string, ExitIpQuality> = new Map();

  observe(filesDir: string, route: string, routed: boolean, active: boolean, automatic: boolean = true): void {
    const routedChanged = routed !== this.routed;
    const changed = route !== this.route || routedChanged;
    this.filesDir = filesDir;
    this.automatic = automatic;
    if (changed) {
      this.cancel();
      this.route = route;
      this.retryUsed = false;
      this.routed = routed;
      // 保持在已连接转发态时（如刚连上后后台自动测速组陆续更新 revision），保留已显示的出口 IP 与质量并标为 stale，
      // 待新探测返回后原地替换，避免出口卡片反复回退骨架屏。
      if (routedChanged || !routed) {
        this.result = undefined;
        this.quality = undefined;
        this.stale = false;
      } else {
        this.stale = this.result !== undefined;
      }
      this.qualityFailed = false;
      this.failed = false;
      this.failure = '';
      this.lastStartedAt = 0;
    }
    this.observing = active;
    if (!active) {
      this.retryUsed = false;
      // 离页期间可能切换网络或节点，回到前台时即使同一路由仍要重测。
      if (this.busy || routed) {
        this.lastStartedAt = 0;
      }
      this.cancel();
      this.stale = this.result !== undefined;
      return;
    }
    if (automatic && !this.busy && (this.lastStartedAt === 0 || Date.now() - this.lastStartedAt >= REFRESH_MS)) {
      this.refresh(false);
    }
  }

  private cancelRetry(): void {
    if (this.retryTimer !== -1) {
      clearTimeout(this.retryTimer);
      this.retryTimer = -1;
    }
  }

  // VPN 刚切换时控制器和路由可能尚未稳定。同一次路由只补一次，切页、断开和手动刷新均使旧任务失效。
  private retryLater(generation: number): void {
    if (this.retryUsed || !this.automatic || !this.observing || !this.routed || this.failure === 'cancelled') {
      return;
    }
    this.retryUsed = true;
    this.retryTimer = setTimeout((): void => {
      this.retryTimer = -1;
      if (this.observing && this.routed && this.automatic && generation === this.generation && !this.busy) {
        this.refresh(false);
      }
    }, RETRY_DELAY_MS);
  }

  cancel(): void {
    this.cancelRetry();
    this.generation++;
    this.request?.cancel();
    this.request = undefined;
    this.busy = false;
    this.qualityBusy = false;
  }

  async refresh(forceQuality: boolean = true): Promise<void> {
    if (!this.observing || this.busy) {
      return;
    }
    this.cancelRetry();
    const generation = ++this.generation;
    const route = this.route;
    const routed = this.routed;
    this.busy = true;
    this.failed = false;
    this.failure = '';
    this.stale = this.result !== undefined;
    this.lastStartedAt = Date.now();
    const deadline = this.lastStartedAt + LOOKUP_BUDGET_MS;
    let reason: RoutedProbeFailure = 'invalidResponse';
    try {
      for (const source of LOOKUP_URLS) {
        if (generation !== this.generation) {
          return;
        }
        const remaining = deadline - Date.now();
        if (remaining <= 0) { throw new RoutedProbeError('timeout'); }
        const request = new RoutedProbeRequest();
        this.request = request;
        try {
          const response = await request.run(this.filesDir, { url: source, method: 'GET', bodyMode: 'json' },
            Math.min(remaining, TIMEOUT_MS), routed);
          if (generation !== this.generation) {
            return;
          }
          if (response.status !== 200) {
            reason = 'transport';
            continue;
          }
          const location = parseExitLocation(response.body);
          if (location === undefined) { reason = 'invalidResponse'; continue; }
          this.result = {
            ip: location.ip, country: location.country, countryCode: location.countryCode,
            org: location.org, asn: location.asn,
            source: source,
            checkedAt: Date.now(),
            route: route,
            routed: routed,
            bootId: response.bootId,
            revision: response.revision
          };
          this.stale = false;
          const provider = qualityProvider(source);
          const inline = provider === '' ? undefined : parseExitIpQuality(response.body, location.ip, provider);
          if (inline !== undefined) {
            this.applyQuality(inline);
            return;
          }
          await this.refreshQuality(generation, this.result, forceQuality);
          return;
        } catch (e) {
          if (generation !== this.generation) {
            return;
          }
          if (e instanceof RoutedProbeError && (e.reason === 'routeChanged' || e.reason === 'capacity' ||
            e.reason === 'controller' || e.reason === 'cancelled')) {
            throw e;
          }
          reason = e instanceof RoutedProbeError ? e.reason : 'transport';
        } finally {
          if (this.request === request) {
            this.request = undefined;
          }
        }
      }
      throw new RoutedProbeError(reason);
    } catch (e) {
      if (generation === this.generation) {
        this.failed = true;
        this.failure = e instanceof RoutedProbeError ? e.reason : 'transport';
        if (this.failure === 'routeChanged') {
          if (forceQuality || !routed) {
            this.result = undefined;
            this.quality = undefined;
            this.stale = false;
          } else {
            this.stale = this.result !== undefined;
          }
        }
      }
    } finally {
      if (generation === this.generation) {
        this.busy = false;
        if (this.failed && !forceQuality) { this.retryLater(generation); }
      }
    }
  }

  private applyQuality(quality: ExitIpQuality): void {
    this.quality = quality;
    this.qualityFailed = false;
    if (this.qualityCache.size >= QUALITY_CACHE_LIMIT && !this.qualityCache.has(quality.ip)) {
      for (const oldest of this.qualityCache.keys()) {
        this.qualityCache.delete(oldest);
        break;
      }
    }
    this.qualityCache.set(quality.ip, quality);
  }

  private async refreshQuality(generation: number, result: ExitIp, force: boolean): Promise<void> {
    const cached = this.qualityCache.get(result.ip);
    if (force || this.quality?.ip !== result.ip) {
      this.quality = undefined;
    }
    this.qualityFailed = false;
    if (!force && cached !== undefined && Date.now() - cached.checkedAt < QUALITY_MAX_AGE_MS) {
      this.quality = cached;
      return;
    }
    this.qualityBusy = true;
    const deadline = Date.now() + QUALITY_TIMEOUT_MS;
    try {
      for (const source of EXIT_IP_QUALITY_SOURCES) {
        if (source === qualityProvider(result.source)) { continue; }
        if (generation !== this.generation || this.result !== result) {
          return;
        }
        if (Date.now() >= deadline) {
          break;
        }
        const request = new RoutedProbeRequest();
        this.request = request;
        try {
          const response = await request.run(this.filesDir,
            { url: exitIpQualityUrl(source, result.ip), method: 'GET', bodyMode: 'json' },
            Math.min(TIMEOUT_MS, deadline - Date.now()), result.routed);
          if (generation !== this.generation || this.result !== result) {
            return;
          }
          // 质量结果按 result.ip 强校验且跨路由缓存；后台自动探测时同 boot 的无关自动组 revision 递增不应丢弃有效结果。
          if (response.bootId !== result.bootId || (force && response.revision !== result.revision)) {
            throw new RoutedProbeError('routeChanged');
          }
          if (response.status !== 200) {
            continue;
          }
          const quality = parseExitIpQuality(response.body, result.ip, source);
          if (quality === undefined) {
            continue;
          }
          this.applyQuality(quality);
          return;
        } catch (e) {
          if (generation !== this.generation) {
            return;
          }
          if (e instanceof RoutedProbeError && e.reason === 'routeChanged') {
            throw e;
          }
        } finally {
          if (this.request === request) {
            this.request = undefined;
          }
        }
      }
      this.qualityFailed = true;
    } finally {
      if (generation === this.generation) {
        this.qualityBusy = false;
      }
    }
  }
}

export function flagOf(countryCode: string): string {
  if (!new RegExp('^[A-Za-z]{2}$').test(countryCode)) {
    return '';
  }
  const upper = countryCode.toUpperCase();
  // 鸿蒙中文系统字体不绘制台湾地区旗表情，展示时回退为中国国旗。
  const normalized = upper === 'TW' ? 'CN' : upper;
  return String.fromCodePoint(0x1F1E6 + normalized.charCodeAt(0) - 65, 0x1F1E6 + normalized.charCodeAt(1) - 65);
}

export const exitIpProbe: ExitIpProbe = new ExitIpProbe();

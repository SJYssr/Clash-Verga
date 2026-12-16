import { ServiceCheckTask, ServiceResult, ServiceTarget } from '../../client/ServiceCheck';
import { RoutedProbeError } from '../../client/ProbeProtocol';
import { serviceInfo, ServiceSlot, serviceSlotUrl } from './Services';

const RESULT_TTL_MS = 60000;

@ObservedV2
export class DashboardServiceState {
  @Trace results: Record<string, ServiceResult> = {};
  @Trace busy: boolean = false;
  @Trace busyIds: string[] = [];
  @Trace failed: boolean = false;
  private generation: number = 0;
  private filesDir: string = '';
  private route: string = '';
  private routed: boolean = false;
  private visible: boolean = false;
  private task?: ServiceCheckTask;
  private watchedIds: string[] = [];
  private slots: ServiceSlot[] = [];
  private urls: Map<string, string> = new Map<string, string>();
  private attempted: Set<string> = new Set<string>();
  private automaticPaused: boolean = false;

  observe(filesDir: string, route: string, routed: boolean, visible: boolean, ids: string[],
    slots: ServiceSlot[] = []): void {
    const routeChanged = filesDir !== this.filesDir || route !== this.route || routed !== this.routed;
    const entering = visible && !this.visible;
    const targetsChanged = ids.length !== this.watchedIds.length ||
      ids.some((id: string, index: number): boolean => id !== this.watchedIds[index]);
    if (slots !== this.slots) { this.updateTargets(slots); }
    if (routeChanged) {
      this.abort();
      this.results = {};
      this.failed = false;
    } else if (targetsChanged && this.busyIds.some((id: string): boolean => !ids.includes(id))) {
      this.abort();
    }
    if (routeChanged || entering) {
      this.automaticPaused = false;
    }
    if (routeChanged || entering || targetsChanged) {
      this.attempted.clear();
      for (const id of this.busyIds) {
        this.attempted.add(id);
      }
    }
    this.filesDir = filesDir;
    this.route = route;
    this.routed = routed;
    this.visible = visible;
    this.watchedIds = ids;
    if (!visible) {
      this.abort();
    } else {
      this.startPending();
    }
  }

  // 恢复备份后，编号相同的网站也可能换了地址。旧请求不能把结果写到新目标上。
  private updateTargets(slots: ServiceSlot[]): void {
    const urls = new Map<string, string>();
    for (const slot of slots) { urls.set(slot.id, serviceSlotUrl(slot)); }
    const changed = new Set<string>();
    this.urls.forEach((url: string, id: string): void => {
      if (url !== urls.get(id)) { changed.add(id); }
    });
    this.slots = slots;
    this.urls = urls;
    if (changed.size === 0) { return; }
    if (this.busyIds.some((id: string): boolean => changed.has(id))) {
      this.abort();
      this.attempted.clear();
    }
    const retained: Record<string, ServiceResult> = {};
    for (const id of Object.keys(this.results)) {
      if (!changed.has(id)) { retained[id] = this.results[id]; }
    }
    this.results = retained;
    changed.forEach((id: string): void => { this.attempted.delete(id); });
  }

  cancel(): void {
    this.automaticPaused = true;
    this.abort();
  }

  suspend(): void {
    this.visible = false;
    this.abort();
  }

  private abort(): void {
    this.generation++;
    this.task?.cancel();
    this.task = undefined;
    this.busy = false;
    // 没有进行中的检测时不换数组：换成新的空数组也会让读它的服务格全部重算，断开那一帧白白多出约 4ms。
    if (this.busyIds.length > 0) {
      this.busyIds = [];
    }
  }

  private startPending(): void {
    if (!this.visible || this.busy || this.automaticPaused) {
      return;
    }
    const now = Date.now();
    const pending: string[] = [];
    for (const id of this.watchedIds) {
      const result = this.results[id];
      if (!this.attempted.has(id) &&
        (result === undefined || now < result.checkedAt || now - result.checkedAt >= RESULT_TTL_MS)) {
        pending.push(id);
      }
    }
    if (pending.length > 0) {
      this.run(pending);
    }
  }

  async run(ids: string[]): Promise<void> {
    if (!this.visible || this.busy) {
      return;
    }
    const targets: ServiceTarget[] = [];
    for (const id of ids) {
      this.attempted.add(id);
      const url = this.urls.get(id) ?? serviceInfo(id)?.url ?? '';
      if (url !== '') {
        targets.push({ id: id, url: url });
      }
    }
    if (targets.length === 0) {
      return;
    }
    const generation = ++this.generation;
    const task = new ServiceCheckTask();
    this.task = task;
    this.busy = true;
    this.failed = false;
    this.busyIds = targets.map((target: ServiceTarget): string => target.id);
    try {
      await task.run(this.filesDir, targets, this.route, this.routed, (result: ServiceResult): void => {
        if (generation !== this.generation || !this.visible) {
          return;
        }
        const merged: Record<string, ServiceResult> = {};
        for (const id of Object.keys(this.results)) {
          merged[id] = this.results[id];
        }
        merged[result.id] = result;
        this.results = merged;
        if (this.busyIds.includes(result.id)) {
          this.busyIds = this.busyIds.filter((id: string): boolean => id !== result.id);
        }
      });
    } catch (e) {
      if (generation === this.generation) {
        this.failed = true;
        for (const id of this.watchedIds) {
          this.attempted.add(id);
        }
        if (e instanceof RoutedProbeError && e.reason === 'routeChanged') {
          this.results = {};
        }
      }
    } finally {
      if (generation === this.generation) {
        this.task = undefined;
        this.busy = false;
        if (this.busyIds.length > 0) {
          this.busyIds = [];
        }
        this.startPending();
      }
    }
  }
}

export const dashboardServiceState: DashboardServiceState = new DashboardServiceState();

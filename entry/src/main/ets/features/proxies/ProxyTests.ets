import {
  cancelProxyDelayOwner, getSharedProxyDelay, ProxyDelayPhase, ProxyDelayTarget, ProxyDelayUpdate,
  proxyMemberNode, ProxyNodeSnapshot, ProxySnapshot, PROXY_TEST_URL, testProxyDelays
} from '../../client/Proxies';
import { newId } from '../../shared/profiles/Store';
import {
  canTestProxy, defaultProxyStyle, proxyDelayKey, proxyGroupNames, proxyMembers, resolveProxyLeaf
} from './ProxyLogic';

const DELAY_FLUSH_MS = 300;
const MAX_DELAY_RESULTS = 8192;

export class ProxyTestSession {
  readonly latest: Map<string, number> = new Map<string, number>();
  readonly completed: Map<string, number> = new Map<string, number>();
  readonly phases: Map<string, ProxyDelayPhase> = new Map<string, ProxyDelayPhase>();
  readonly testingGroups: Set<string> = new Set<string>();
  private owner: string = newId('proxy.page.');
  // 记录每批点亮整组测速状态的组名；单节点测速只冻结排序。
  private activeBatches: Map<string, string[]> = new Map<string, string[]>();
  private buffered: Map<string, ProxyDelayUpdate> = new Map<string, ProxyDelayUpdate>();
  private groupHolds: Map<string, number> = new Map<string, number>();
  private frozenCompleted: Map<string, Map<string, number>> = new Map<string, Map<string, number>>();
  private cacheOrder: string[] = [];
  private timer: number = -1;
  private inconclusive: number = 0;
  private generation: number = 0;
  private onChange: (rebuild: boolean) => void;
  private onNotice: (notice: string) => void;

  constructor(onChange: (rebuild: boolean) => void, onNotice: (notice: string) => void) {
    this.onChange = onChange;
    this.onNotice = onNotice;
  }

  running(): boolean {
    return this.activeBatches.size > 0;
  }

  completedFor(groupName: string): Map<string, number> {
    return this.frozenCompleted.get(groupName) ?? this.completed;
  }

  seed(snapshot: ProxySnapshot, defaultTestUrl: string = PROXY_TEST_URL): void {
    if (this.activeBatches.size > 0) {
      return;
    }
    for (const name of proxyGroupNames(snapshot)) {
      const group = snapshot.nodes[name];
      for (const member of group.members) {
        const leaf = resolveProxyLeaf(snapshot, member, group.url, group.name, defaultTestUrl);
        if (!leaf.resolved) {
          continue;
        }
        const key = proxyDelayKey(snapshot, leaf);
        const shared = getSharedProxyDelay(snapshot.bootId, snapshot.configRevision, leaf.url, leaf.id);
        const history = proxyMemberNode(snapshot, leaf.group, leaf.id)?.extra[leaf.url]?.history ?? [];
        const historyDelay = history[history.length - 1]?.delay ?? 0;
        const delay = shared !== undefined ? shared : historyDelay;
        if (delay !== 0) {
          this.remember(key, delay);
          this.completed.set(key, delay);
        }
      }
    }
  }

  start(filesDir: string, snapshot: ProxySnapshot, groupName: string, query: string,
    nodeName: string = '', defaultTestUrl: string = PROXY_TEST_URL): void {
    if (!snapshot.online) {
      this.onNotice('offline');
      return;
    }
    const all = groupName === '' && nodeName === '';
    if (!all && snapshot.nodes[groupName] === undefined) {
      return;
    }
    const batchKey = JSON.stringify([groupName, nodeName]);
    if (this.activeBatches.has(batchKey) || (nodeName === '' && this.testingGroups.has(groupName))) {
      return;
    }
    const targets: Map<string, ProxyDelayTarget> = new Map<string, ProxyDelayTarget>();
    const groups: string[] = [];
    const names = all ? proxyGroupNames(snapshot) : [groupName];
    for (const name of names) {
      if (this.addTargets(snapshot, snapshot.nodes[name], all ? '' : query, nodeName, defaultTestUrl, targets)) {
        groups.push(name);
      }
    }
    if (targets.size === 0) {
      this.onNotice('unresolved');
      return;
    }
    const generation = this.generation;
    const inconclusive = this.inconclusive;
    const keys = Array.from<string>(targets.keys());
    // 全部测速共用一份排序快照，避免为重复出现的节点逐组解析并复制历史结果。
    const frozen = all ? new Map<string, number>(this.completed) : undefined;
    this.activeBatches.set(batchKey, nodeName === '' ? groups : []);
    for (const name of groups) {
      this.holdGroup(snapshot, name, defaultTestUrl, frozen);
      if (nodeName === '') {
        this.testingGroups.add(name);
      }
    }
    try {
      testProxyDelays(filesDir, this.owner, Array.from<ProxyDelayTarget>(targets.values()),
        (update: ProxyDelayUpdate): void => {
          if (generation === this.generation) {
            this.buffered.set(update.key, update);
            if (this.timer === -1) {
              this.timer = setTimeout((): void => this.flush(), DELAY_FLUSH_MS);
            }
          }
        }, (): void => {
          if (generation !== this.generation) {
            return;
          }
          this.flush();
          for (const key of keys) {
            const delay = this.latest.get(key);
            if (delay !== undefined) {
              this.completed.set(key, delay);
            }
          }
          this.releaseBatch(batchKey, groups);
          this.onChange(true);
          // 整组测完报一声；有节点没得出结论时保留那条提示。
          if (nodeName === '' && !this.testingGroups.has(groupName) && inconclusive === this.inconclusive) {
            this.onNotice('tested');
          }
        });
      this.onChange(false);
    } catch (e) {
      this.releaseBatch(batchKey, groups);
      this.onNotice('capacity');
      this.onChange(false);
    }
  }

  private addTargets(snapshot: ProxySnapshot, group: ProxyNodeSnapshot, query: string, nodeName: string,
    defaultTestUrl: string, targets: Map<string, ProxyDelayTarget>): boolean {
    let members = group.members;
    if (nodeName !== '') {
      members = members.includes(nodeName) ? [nodeName] : [];
    } else if (query.trim() !== '') {
      members = proxyMembers(snapshot, group, query, defaultProxyStyle(), this.completed, defaultTestUrl)
        .map((member: ProxyNodeSnapshot): string => member.id);
    }
    let testable = false;
    for (const id of members) {
      const leaf = resolveProxyLeaf(snapshot, id, group.url, group.name, defaultTestUrl);
      if (!leaf.resolved || leaf.retired) { continue; }
      const node = proxyMemberNode(snapshot, leaf.group, leaf.id);
      if (node === undefined || !canTestProxy(node)) { continue; }
      // 多组可能完全共享同一批出口。即使没有新增请求，也要冻结这个组的排序。
      testable = true;
      const key = proxyDelayKey(snapshot, leaf);
      if (!targets.has(key)) {
        targets.set(key, {
          key: key, profile: snapshot.profile, name: leaf.name, id: leaf.id, group: leaf.group, url: leaf.url,
          expectedBootId: snapshot.bootId, expectedRevision: snapshot.configRevision
        });
      }
    }
    return testable;
  }

  private releaseBatch(key: string, groups: string[]): void {
    this.activeBatches.delete(key);
    for (const group of groups) {
      this.releaseGroup(group);
    }
    this.testingGroups.clear();
    this.activeBatches.forEach((names: string[]): void => {
      for (const name of names) { this.testingGroups.add(name); }
    });
  }

  cancel(clearResults: boolean = false): void {
    this.generation++;
    cancelProxyDelayOwner(this.owner);
    if (this.timer !== -1) {
      clearTimeout(this.timer);
      this.timer = -1;
    }
    this.buffered.clear();
    this.phases.clear();
    this.activeBatches.clear();
    this.testingGroups.clear();
    this.groupHolds.clear();
    this.frozenCompleted.clear();
    if (clearResults) {
      this.latest.clear();
      this.completed.clear();
      this.cacheOrder = [];
    }
    this.onChange(false);
  }

  private flush(): void {
    if (this.timer !== -1) {
      clearTimeout(this.timer);
      this.timer = -1;
    }
    let noConclusion = false;
    this.buffered.forEach((update: ProxyDelayUpdate): void => {
      if (update.phase === 'idle') {
        this.phases.delete(update.key);
      } else {
        this.phases.set(update.key, update.phase);
      }
      if (update.delay !== undefined) {
        this.remember(update.key, update.delay);
      }
      noConclusion = noConclusion || update.noConclusion;
    });
    this.buffered.clear();
    if (noConclusion) {
      this.inconclusive++;
      this.onNotice('noConclusion');
    }
    this.onChange(false);
  }

  private holdGroup(snapshot: ProxySnapshot, groupName: string, defaultTestUrl: string,
    shared?: Map<string, number>): void {
    const holds = this.groupHolds.get(groupName) ?? 0;
    if (holds === 0 && shared !== undefined) {
      this.frozenCompleted.set(groupName, shared);
    } else if (holds === 0) {
      const frozen: Map<string, number> = new Map<string, number>();
      const group = snapshot.nodes[groupName];
      for (const member of group.members) {
        const leaf = resolveProxyLeaf(snapshot, member, group.url, group.name, defaultTestUrl);
        if (leaf.resolved) {
          const key = proxyDelayKey(snapshot, leaf);
          const delay = this.completed.get(key);
          if (delay !== undefined) {
            frozen.set(key, delay);
          }
        }
      }
      this.frozenCompleted.set(groupName, frozen);
    }
    this.groupHolds.set(groupName, holds + 1);
  }

  private releaseGroup(groupName: string): void {
    const holds = this.groupHolds.get(groupName) ?? 0;
    if (holds > 1) {
      this.groupHolds.set(groupName, holds - 1);
    } else {
      this.groupHolds.delete(groupName);
      this.frozenCompleted.delete(groupName);
    }
  }

  private remember(key: string, delay: number): void {
    if (!this.latest.has(key)) {
      this.cacheOrder.push(key);
    }
    this.latest.set(key, delay);
    if (this.cacheOrder.length > MAX_DELAY_RESULTS) {
      const oldest = this.cacheOrder.shift();
      if (oldest !== undefined) {
        this.latest.delete(oldest);
        this.completed.delete(oldest);
      }
    }
  }
}

import { ProxySnapshot, ProxyNodeSnapshot } from '../../client/Proxies';
import { GroupSummary } from '../../client/Controller';

export type VergePage = 'connections' | 'rules' | 'logs' | 'test' | 'traffic' | 'profile' | 'proxies';
export type VergeImport = 'link' | 'file' | 'scan';

// 离线只展示配置能确定的选择。自动组、负载均衡组的实际出站由内核运行时决定。
export function savedMainGroup(snapshot: ProxySnapshot): GroupSummary | undefined {
  if (snapshot.online || snapshot.mode === 'direct') { return undefined; }
  const groups = snapshot.groups.filter((name: string): boolean => {
    const item = snapshot.nodes[name];
    return item !== undefined && !item.hidden && (snapshot.mode === 'global' || name !== 'GLOBAL');
  });
  const root = snapshot.mode === 'global' && groups.includes('GLOBAL') ? 'GLOBAL' : groups[0];
  if (!root) { return undefined; }
  const seen = new Set<string>();
  let current: ProxyNodeSnapshot | undefined = snapshot.nodes[root];
  while (current && current.type === 'Selector') {
    if (seen.has(current.name) || !current.now || !current.members.includes(current.now)) { return undefined; }
    seen.add(current.name);
    current = snapshot.nodes[current.now];
  }
  if (!current || current.missing) { return undefined; }
  return { group: root, node: current.name, nodeId: current.id, type: current.type,
    testUrl: '', delay: 0, retired: false, groups: groups };
}

export function shouldPrepareCore(foreground: boolean, readable: boolean, requested: boolean,
  autoConnect: boolean, hasProfile: boolean): boolean {
  return foreground && readable && !requested && autoConnect && hasProfile;
}

export function vergeAction(hasProfile: boolean, loaded: boolean, stopping: boolean, busy: boolean,
  shouldStop: boolean): 'import' | 'stop' | 'start' | 'wait' {
  if (stopping) { return 'wait'; }
  if (shouldStop) { return 'stop'; }
  if (!loaded || busy) { return 'wait'; }
  return hasProfile ? 'start' : 'import';
}

// 保留旧布局顺序和别名。已移除的卡片在读取时过滤，不改写磁盘上的历史配置。
export const DEFAULT_DASHBOARD_CARDS: string[] = ['mode', 'services', 'exit', 'lan', 'profile', 'vpn', 'connections'];
export const LEGACY_DASHBOARD_CARDS: string[] = ['exit', 'lan', 'services', 'profile', 'connections'];
export const DASHBOARD_CARDS: string[] = ['mode', 'routes', 'shortcuts', 'services', 'exit', 'profile', 'connections', 'vpn', 'lan',
  'traffic'];

// 占半宽的卡片：相邻两张并排成一行，出口与内网 IP 占整行以完整显示地址与归属信息。
const HALF_WIDTH_CARDS: string[] = ['profile', 'vpn'];

export function dashboardCardHalf(id: string): boolean {
  return HALF_WIDTH_CARDS.includes(id);
}

const CARD_NAMES: Record<string, string> = {
  'status': 'exit', 'currentOutbound': 'exit', 'networkSpeed': 'speed', 'outboundMode': 'mode', 'outboundModeV2': 'mode',
  'profiles': 'profile', 'vpnButton': 'vpn', 'serviceStatus': 'services',
  'connectionStats': 'connections', 'intranetIp': 'lan', 'memoryInfo': 'memory',
  'connections': 'connections', 'requests': 'connections', 'dnsQueries': 'connections',
  'trafficUsage': 'traffic', 'networkDetection': 'lan', 'lanp': 'lan'
};

export function dashboardCards(stored: string[]): string[] {
  const cards: string[] = [];
  for (const name of stored) {
    const id = CARD_NAMES[name] ?? name;
    if (DASHBOARD_CARDS.includes(id) && !cards.includes(id)) {
      cards.push(id);
    }
  }
  return cards;
}

// 旧版允许清空首页。取消编辑入口后仍需能切换出站模式、管理服务和查看出口。
export function visibleDashboardCards(stored: string[]): string[] {
  const cards = dashboardCards(stored);
  if (!cards.includes('mode')) { cards.unshift('mode'); }
  if (!cards.includes('exit')) { cards.splice(cards.indexOf('mode') + 1, 0, 'exit'); }
  if (!cards.includes('services')) { cards.splice(cards.indexOf('mode') + 1, 0, 'services'); }
  return cards;
}

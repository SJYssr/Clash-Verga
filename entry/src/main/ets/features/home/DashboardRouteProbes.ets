import { ExitIpProbe } from '../../client/ExitIp';

// 同一次切换可能先收到选中通知，再收到内核运行状态。短暂合并两次通知，只测最终路线。
const ROUTE_SETTLE_MS = 240;

export class DashboardRouteProbes {
  private exit: ExitIpProbe;
  private cancelLatency: () => void;
  private testLatency: () => void;
  private signature: string = '';
  private generation: number = 0;
  private timer: number = -1;
  private needsLatency: boolean = false;
  private hasConnected: boolean = false;

  constructor(exit: ExitIpProbe, cancelLatency: () => void, testLatency: () => void) {
    this.exit = exit;
    this.cancelLatency = cancelLatency;
    this.testLatency = testLatency;
  }

  observe(filesDir: string, route: string, routed: boolean, active: boolean, allowLatency: boolean): void {
    const signature = JSON.stringify([route, routed, active, allowLatency]);
    if (signature === this.signature) { return; }
    this.signature = signature;
    const generation = ++this.generation;
    if (this.timer !== -1) {
      clearTimeout(this.timer);
      this.timer = -1;
    }
    this.cancelLatency();
    if (routed) { this.hasConnected = true; }
    this.needsLatency = active && routed && allowLatency;
    // 先让旧请求失效。首次连接立即获取出口，有旧值时原位显示，等路由稳定再替换。
    const deferRouted = active && routed && this.exit.result?.routed === true;
    this.exit.observe(filesDir, route, routed, active, routed && !deferRouted);
    // 只在实际连过后补查直连出口，未连接的冷启动不主动向外部服务发送请求。
    const deferDirect = active && !routed && this.hasConnected && this.exit.result === undefined && !this.exit.busy;
    if (!this.needsLatency && !deferRouted && !deferDirect) { return; }
    this.timer = setTimeout((): void => {
      if (generation !== this.generation) { return; }
      this.timer = -1;
      if (deferRouted || deferDirect) { this.exit.observe(filesDir, route, routed, true, true); }
      if (this.needsLatency) {
        this.needsLatency = false;
        this.testLatency();
      }
    }, ROUTE_SETTLE_MS);
  }

  // 用户已点按测速，不再为同一次切换补测。
  manualLatency(): void {
    this.needsLatency = false;
  }
}

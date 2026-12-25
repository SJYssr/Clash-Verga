import { AbilityConstant, common, wantAgent, WantAgent } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { BusinessError } from '@kit.BasicServicesKit';
import { backgroundTaskManager } from '@kit.BackgroundTasksKit';
import { notificationManager } from '@kit.NotificationKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { traffic } from './Traffic';

const DOMAIN = 0x0A11;
const TAG = 'BackgroundKeep';
const PREF_KEEP = 'backgroundKeep';
const TRAFFIC_CONSUMER = 'keepalive';
// 旧版额外发布的状态栏通知 ID 与标签，启动时做一次性清理避免升级后残留重复通知。
const LEGACY_STATUS_ID = 0x5647;
const LEGACY_STATUS_LABEL = 'verga.connection';
const NOTIFICATION_NOT_FOUND = 1600007;
// 长时任务保活心跳上限（系统要求 10 分钟内至少更新一次通知）。
const KEEPALIVE_HEARTBEAT_MS = 5 * 60 * 1000;
// 刚收到严重内存压力时推迟恢复，避免新宿主启动峰值再次触发回收。
const PRESSURE_DELAY_MS = 30000;
const PRESSURE_LEVELS: AbilityConstant.MemoryLevel[] = [
  AbilityConstant.MemoryLevel.MEMORY_LEVEL_CRITICAL, AbilityConstant.MemoryLevel.MEMORY_LEVEL_BACKGROUND_CRITICAL
];

// 系统取消后回前台重新申请。用户手动移除后等到下次连接或主动重试。
export type BackgroundKeepState = 'off' | 'idle' | 'active' | 'suspended' | 'stopped' | 'removed' | 'failed';
export type BackgroundKeepChannel = 'taskKeeping' | 'dataTransfer';

function formatSpeed(bytesPerSecond: number): string {
  if (!Number.isFinite(bytesPerSecond) || bytesPerSecond <= 0) {
    return '0 B/s';
  }
  if (bytesPerSecond < 1024) {
    return `${Math.round(bytesPerSecond)} B/s`;
  }
  const units = ['KB/s', 'MB/s', 'GB/s', 'TB/s'];
  let value = bytesPerSecond / 1024;
  let unit = 0;
  while (value >= 1024 && unit < units.length - 1) {
    value /= 1024;
    ++unit;
  }
  return `${value.toFixed(value < 10 ? 1 : 0)} ${units[unit]}`;
}

@ObservedV2
export class BackgroundKeep {
  @Trace enabled: boolean = false;
  @Trace state: BackgroundKeepState = 'off';
  @Trace channel: BackgroundKeepChannel = 'dataTransfer';
  @Trace notificationAllowed: boolean = false;
  @Trace suspendReason: number = 0;
  @Trace lastTrafficText: string = '';
  private context?: common.UIAbilityContext;
  private prefs?: preferences.Preferences;
  private wanted: boolean = false;
  private removedByUser: boolean = false;
  private task?: backgroundTaskManager.ContinuousTaskNotification;
  // 记录启动当前长时任务的 Ability 上下文，避免卡片与主界面先后调用 restore() 后用错上下文停止任务。
  private taskContext?: common.UIAbilityContext;
  private activeChannel?: BackgroundKeepChannel;
  private agent?: WantAgent;
  private timer: number = -1;
  private work: Promise<void> = Promise.resolve();
  private listening: boolean = false;
  private pressureUntil: number = 0;
  private latestUp: number = 0;
  private latestDown: number = 0;
  private trafficAttached: boolean = false;
  private lastPublishedText: string = '';
  private lastPublishedAt: number = 0;
  private publishing: boolean = false;
  private pendingPublish: boolean = false;
  private pendingForce: boolean = false;
  private requiresProgressValue: boolean = false;

  get running(): boolean {
    return this.state === 'active' && this.task !== undefined;
  }

  get needsNotification(): boolean {
    return this.channel === 'dataTransfer';
  }

  get permissionMissing(): boolean {
    return this.enabled && this.needsNotification && !this.notificationAllowed;
  }

  restore(context: common.UIAbilityContext): void {
    this.context = context;
    this.channel = this.detectChannel();
    this.prefs = preferences.getPreferencesSync(context, { name: 'settings' });
    // 全新安装默认开启后台保活；已保存的用户关闭选择仍按 false 保留。
    this.enabled = this.prefs.getSync(PREF_KEEP, true) as boolean;
    this.listen(context);
    this.clearLegacyStatusNotification();
    this.refreshNotificationStatus().then((): void => { this.reconcile(); }).catch((): void => {});
    this.reconcile();
  }

  // 只在用户主动打开开关时请求系统通知授权。启动、回前台及恢复连接都不弹框。
  async setEnabled(context: common.UIAbilityContext, enabled: boolean): Promise<void> {
    if (enabled && this.needsNotification) {
      await this.notificationsAllowed(context);
    }
    this.prefs?.putSync(PREF_KEEP, enabled);
    await this.prefs?.flush();
    this.enabled = enabled;
    this.removedByUser = false;
    this.suspendReason = 0;
    this.reconcile();
  }

  /** 用户希望保持连接时持有任务；宿主恢复期间保持不变。 */
  sync(wanted: boolean): void {
    if (wanted && !this.wanted) {
      this.removedByUser = false;
      this.suspendReason = 0;
    }
    this.wanted = wanted;
    this.reconcile();
  }

  foreground(): void {
    this.refreshNotificationStatus().then((): void => {
      if (this.enabled && (this.state === 'stopped' || this.state === 'failed' || this.permissionMissing ||
        (this.running && this.activeChannel === 'dataTransfer'))) {
        this.reconcile();
      }
    }).catch((): void => {});
  }

  retry(): void {
    if (!this.enabled || !this.wanted) {
      return;
    }
    this.removedByUser = false;
    this.suspendReason = 0;
    this.work = this.work.then(async (): Promise<void> => {
      const context = this.context;
      if (context === undefined) {
        return;
      }
      if (this.task !== undefined && this.state === 'suspended') {
        await this.stop(context);
      }
      await this.apply();
    }).catch((): void => {});
  }

  async refreshNotificationStatus(): Promise<boolean> {
    try {
      const allowed = await notificationManager.isNotificationEnabled();
      this.notificationAllowed = allowed;
      return allowed;
    } catch (_error) {
      return this.notificationAllowed;
    }
  }

  pressureDelayMs(): number {
    return Math.max(0, this.pressureUntil - Date.now());
  }

  private detectChannel(): BackgroundKeepChannel {
    try {
      const request = new backgroundTaskManager.ContinuousTaskRequest();
      request.backgroundTaskModes = [backgroundTaskManager.BackgroundTaskMode.MODE_TASK_KEEPING];
      request.backgroundTaskSubmodes = [backgroundTaskManager.BackgroundTaskSubmode.SUBMODE_NORMAL_NOTIFICATION];
      if (request.isModeSupported()) {
        return 'taskKeeping';
      }
    } catch (_error) {
      // 非 2in1 设备未具备计算任务 ACL 时回退到 dataTransfer。
    }
    return 'dataTransfer';
  }

  private async notificationsAllowed(context: common.UIAbilityContext): Promise<boolean> {
    if (await this.refreshNotificationStatus()) {
      return true;
    }
    try {
      await notificationManager.requestEnableNotification(context);
    } catch (_error) {
      // 忽略拒绝异常，通过下方查询返回真实授权状态。
    }
    return await this.refreshNotificationStatus();
  }

  private reconcile(): void {
    this.work = this.work.then((): Promise<void> => this.apply()).catch((): void => {});
  }

  // 仅清理旧版本可能遗留在通知栏里的独立状态通知，不再发送第二条常驻通知。
  private clearLegacyStatusNotification(): void {
    this.work = this.work.then(async (): Promise<void> => {
      try {
        await notificationManager.cancel(LEGACY_STATUS_ID, LEGACY_STATUS_LABEL);
      } catch (error) {
        const code = (error as BusinessError).code ?? -1;
        if (code !== NOTIFICATION_NOT_FOUND) {
          hilog.warn(DOMAIN, TAG, 'legacy status cleanup failed %{public}d', code);
        }
      }
    });
  }

  private desired(): boolean {
    return this.enabled && this.wanted && !this.removedByUser;
  }

  private async apply(): Promise<void> {
    const context = this.context;
    if (context === undefined) {
      return;
    }
    if (!this.desired() || this.permissionMissing) {
      if (this.task !== undefined) {
        await this.stop(context);
      }
      this.suspendReason = 0;
      if (!this.enabled) {
        this.state = 'off';
      } else if (this.permissionMissing) {
        this.state = 'failed';
      } else {
        this.state = this.wanted && this.removedByUser ? 'removed' : 'idle';
      }
      return;
    }
    if (this.task === undefined) {
      this.suspendReason = 0;
      await this.start(context);
    } else if (this.activeChannel === 'dataTransfer' && this.state === 'active') {
      this.attachTraffic(context);
    }
  }

  private async ensureMainAgent(context: common.UIAbilityContext): Promise<WantAgent> {
    if (this.agent === undefined) {
      this.agent = await wantAgent.getWantAgent({
        wants: [{ bundleName: context.applicationInfo.name, abilityName: 'EntryAbility' }],
        actionType: wantAgent.OperationType.START_ABILITY,
        requestCode: 0,
        actionFlags: [wantAgent.WantAgentFlags.UPDATE_PRESENT_FLAG]
      });
    }
    return this.agent;
  }

  private async start(context: common.UIAbilityContext): Promise<void> {
    const agent = await this.ensureMainAgent(context);
    if (this.channel === 'taskKeeping') {
      try {
        const task = await backgroundTaskManager.startBackgroundRunning(context, ['taskKeeping'], agent);
        this.task = task;
        this.taskContext = context;
        this.activeChannel = 'taskKeeping';
        this.state = 'active';
        hilog.info(DOMAIN, TAG, 'continuous task started (taskKeeping)');
        return;
      } catch (error) {
        hilog.warn(DOMAIN, TAG, 'taskKeeping refused %{public}d, checking fallback', (error as BusinessError).code ?? -1);
        this.channel = 'dataTransfer';
        if (!await this.refreshNotificationStatus()) {
          this.state = 'failed';
          return;
        }
      }
    }
    await this.startDataTransfer(context, agent);
  }

  private async startDataTransfer(context: common.UIAbilityContext, agent: WantAgent): Promise<void> {
    try {
      const task = await backgroundTaskManager.startBackgroundRunning(context, ['dataTransfer'], agent);
      this.task = task;
      this.taskContext = context;
      this.activeChannel = 'dataTransfer';
      this.state = 'active';
      this.latestUp = !traffic.stale && Number.isFinite(traffic.up) && traffic.up > 0 ? traffic.up : 0;
      this.latestDown = !traffic.stale && Number.isFinite(traffic.down) && traffic.down > 0 ? traffic.down : 0;
      hilog.info(DOMAIN, TAG, 'continuous task started (dataTransfer)');
      await this.publish(true);
      this.attachTraffic(context);
      clearInterval(this.timer);
      this.timer = setInterval((): void => { this.heartbeat(); }, KEEPALIVE_HEARTBEAT_MS);
    } catch (error) {
      this.state = 'failed';
      hilog.warn(DOMAIN, TAG, 'continuous task refused %{public}d', (error as BusinessError).code ?? -1);
    }
  }

  // 直接订阅内核 /traffic 推送（由 mihomo 按 1 秒推送实时速率），避免虚拟网卡 vpn-tun 在系统流量统计中读不到计数。
  private attachTraffic(context: common.UIAbilityContext): void {
    if (this.task === undefined || this.activeChannel !== 'dataTransfer' || this.state !== 'active') {
      return;
    }
    traffic.addSpeedListener(TRAFFIC_CONSUMER, (up: number, down: number): void => {
      this.onTrafficSample(up, down);
    });
    this.trafficAttached = true;
    const filesDir = context.filesDir ?? '';
    if (filesDir !== '') {
      traffic.start(filesDir, TRAFFIC_CONSUMER);
    }
  }

  private detachTraffic(): void {
    traffic.removeSpeedListener(TRAFFIC_CONSUMER);
    if (this.trafficAttached) {
      this.trafficAttached = false;
      traffic.stop(TRAFFIC_CONSUMER);
    }
  }

  private onTrafficSample(up: number, down: number): void {
    this.latestUp = Number.isFinite(up) && up > 0 ? up : 0;
    this.latestDown = Number.isFinite(down) && down > 0 ? down : 0;
    this.schedulePublish(false);
  }

  private heartbeat(): void {
    const context = this.context;
    if (context === undefined || this.task === undefined || this.activeChannel !== 'dataTransfer' ||
      this.state !== 'active') {
      return;
    }
    this.attachTraffic(context);
    this.schedulePublish(true);
  }

  private schedulePublish(force: boolean): void {
    if (this.task === undefined || this.activeChannel !== 'dataTransfer' || this.state !== 'active') {
      return;
    }
    if (this.publishing) {
      this.pendingPublish = true;
      if (force) {
        this.pendingForce = true;
      }
      return;
    }
    this.publish(force).catch((): void => {});
  }

  private clearTask(): void {
    clearInterval(this.timer);
    this.timer = -1;
    this.detachTraffic();
    this.task = undefined;
    this.taskContext = undefined;
    this.activeChannel = undefined;
    this.lastTrafficText = '';
    this.suspendReason = 0;
    this.latestUp = 0;
    this.latestDown = 0;
    this.lastPublishedText = '';
    this.lastPublishedAt = 0;
    this.publishing = false;
    this.pendingPublish = false;
    this.pendingForce = false;
  }

  private async stop(context: common.UIAbilityContext): Promise<void> {
    const owner = this.taskContext ?? context;
    this.clearTask();
    try {
      await backgroundTaskManager.stopBackgroundRunning(owner);
      hilog.info(DOMAIN, TAG, 'continuous task stopped');
    } catch (error) {
      hilog.warn(DOMAIN, TAG, 'continuous task stop failed %{public}d', (error as BusinessError).code ?? -1);
    }
  }

  private formatTrafficText(context: common.UIAbilityContext, upBps: number, downBps: number): string {
    const text = context.resourceManager.getStringByNameSync('keep_notification_text', formatSpeed(upBps),
      formatSpeed(downBps));
    this.lastTrafficText = text;
    return text;
  }

  private buildLiveViewRequest(notificationId: number, title: string, text: string,
    includeProgress: boolean): notificationManager.NotificationRequest {
    const templateData: Record<string, Object> = includeProgress ?
      { 'title': title, 'fileName': text, 'progressValue': 0 } :
      { 'title': title, 'fileName': text };
    return {
      id: notificationId,
      notificationSlotType: notificationManager.SlotType.LIVE_VIEW,
      isAlertOnce: true,
      tapDismissed: false,
      wantAgent: this.agent,
      content: {
        notificationContentType: notificationManager.ContentType.NOTIFICATION_CONTENT_SYSTEM_LIVE_VIEW,
        systemLiveView: { typeCode: 8, title: title, text: text }
      },
      template: { name: 'downloadTemplate', data: templateData }
    };
  }

  // 常驻实况窗由内核实时网速推送驱动更新；网速文案未变化时跳过冗余发布，每 5 分钟发一次保活心跳。
  // 不传 progressValue 避免渲染右侧进度圈，也避免传 100 触发完成态退出常驻。
  private async publish(force: boolean = false): Promise<void> {
    const task = this.task;
    const context = this.context;
    if (this.publishing || task === undefined || context === undefined || this.activeChannel !== 'dataTransfer') {
      return;
    }
    this.publishing = true;
    try {
      const now = Date.now();
      const text = this.formatTrafficText(context, this.latestUp, this.latestDown);
      if (this.task !== task) {
        return;
      }
      const textChanged = text !== this.lastPublishedText;
      const heartbeatDue = force || this.lastPublishedAt === 0 || now - this.lastPublishedAt >= KEEPALIVE_HEARTBEAT_MS;
      if (!textChanged && !heartbeatDue) {
        return;
      }
      const title = context.resourceManager.getStringByNameSync('keep_notification_title');
      if (!this.requiresProgressValue) {
        try {
          await notificationManager.publish(this.buildLiveViewRequest(task.notificationId, title, text, false));
          this.lastPublishedText = text;
          this.lastPublishedAt = now;
          return;
        } catch (error) {
          hilog.warn(DOMAIN, TAG, 'live view update without progress failed %{public}d',
            (error as BusinessError).code ?? -1);
          this.requiresProgressValue = true;
        }
      }
      // 若系统版本强制校验 progressValue，则降级回传未完成进度 0 以维持常驻与 10 分钟保活续期，绝不传 100。
      try {
        await notificationManager.publish(this.buildLiveViewRequest(task.notificationId, title, text, true));
        this.lastPublishedText = text;
        this.lastPublishedAt = now;
      } catch (error) {
        hilog.warn(DOMAIN, TAG, 'progress update failed %{public}d', (error as BusinessError).code ?? -1);
      }
    } finally {
      this.publishing = false;
      if (this.pendingPublish && this.task === task && this.activeChannel === 'dataTransfer' &&
        this.state === 'active') {
        const forceNext = this.pendingForce;
        this.pendingPublish = false;
        this.pendingForce = false;
        this.publish(forceNext).catch((): void => {});
      }
    }
  }

  private listen(context: common.UIAbilityContext): void {
    if (this.listening) {
      return;
    }
    this.listening = true;
    try {
      backgroundTaskManager.on('continuousTaskCancel', (info: backgroundTaskManager.ContinuousTaskCancelInfo): void => {
        if (this.task === undefined || info.id !== this.task.continuousTaskId) {
          return;
        }
        this.clearTask();
        const byUser = info.reason === backgroundTaskManager.ContinuousTaskCancelReason.USER_CANCEL ||
          info.reason === backgroundTaskManager.ContinuousTaskCancelReason.USER_CANCEL_REMOVE_NOTIFICATION;
        this.removedByUser = byUser;
        this.state = byUser ? 'removed' : 'stopped';
        hilog.info(DOMAIN, TAG, 'continuous task cancelled %{public}d/%{public}d', info.reason,
          info.detailedReason ?? -1);
      });
      backgroundTaskManager.on('continuousTaskSuspend',
        (info: backgroundTaskManager.ContinuousTaskSuspendInfo): void => {
          if (this.task !== undefined && info.continuousTaskId === this.task.continuousTaskId) {
            this.suspendReason = info.suspendReason;
            this.state = 'suspended';
            this.detachTraffic();
            hilog.info(DOMAIN, TAG, 'continuous task suspended %{public}d', info.suspendReason);
          }
        });
      backgroundTaskManager.on('continuousTaskActive', (info: backgroundTaskManager.ContinuousTaskActiveInfo): void => {
        if (this.task !== undefined && info.id === this.task.continuousTaskId) {
          this.suspendReason = 0;
          this.state = 'active';
          if (this.context !== undefined && this.activeChannel === 'dataTransfer') {
            this.attachTraffic(this.context);
          }
          hilog.info(DOMAIN, TAG, 'continuous task active');
        }
      });
    } catch (_error) {
      hilog.warn(DOMAIN, TAG, 'continuous task listeners unavailable');
    }
    try {
      context.getApplicationContext().on('environment', {
        onConfigurationUpdated: (): void => {},
        onMemoryLevel: (level: AbilityConstant.MemoryLevel): void => {
          if (PRESSURE_LEVELS.includes(level)) {
            this.pressureUntil = Date.now() + PRESSURE_DELAY_MS;
          }
        }
      });
    } catch (_error) {
      hilog.warn(DOMAIN, TAG, 'memory pressure listener unavailable');
    }
  }
}

export const backgroundKeep: BackgroundKeep = new BackgroundKeep();

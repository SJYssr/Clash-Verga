import { AbilityConstant, common, wantAgent, WantAgent } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { BusinessError } from '@kit.BasicServicesKit';
import { backgroundTaskManager } from '@kit.BackgroundTasksKit';
import { statistics } from '@kit.NetworkKit';
import { notificationManager } from '@kit.NotificationKit';
import { hilog } from '@kit.PerformanceAnalysisKit';

const DOMAIN = 0x0A11;
const TAG = 'BackgroundKeep';
const PREF_KEEP = 'backgroundKeep';
const TUN_NAME = 'vpn-tun';
// 旧版额外发布的状态栏通知 ID 与标签，启动时做一次性清理避免升级后残留重复通知。
const LEGACY_STATUS_ID = 0x5647;
const LEGACY_STATUS_LABEL = 'verga.connection';
const NOTIFICATION_NOT_FOUND = 1600007;
// 数据传输长时任务必须在 10 分钟内更新实况窗通知，否则系统取消任务。
const PROGRESS_INTERVAL_MS = 5 * 60 * 1000;
// 刚收到严重内存压力时推迟恢复，避免新宿主启动峰值再次触发回收。
const PRESSURE_DELAY_MS = 30000;
const PRESSURE_LEVELS: AbilityConstant.MemoryLevel[] = [
  AbilityConstant.MemoryLevel.MEMORY_LEVEL_CRITICAL, AbilityConstant.MemoryLevel.MEMORY_LEVEL_BACKGROUND_CRITICAL
];

// 系统取消后回前台重新申请。用户手动移除后等到下次连接或主动重试。
export type BackgroundKeepState = 'off' | 'idle' | 'active' | 'suspended' | 'stopped' | 'removed' | 'failed';
export type BackgroundKeepChannel = 'taskKeeping' | 'dataTransfer';

function formatBytes(bytes: number): string {
  if (bytes < 1024) {
    return `${Math.max(0, Math.round(bytes))} B`;
  }
  const units = ['KB', 'MB', 'GB', 'TB'];
  let value = bytes / 1024;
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
      if (this.enabled && (this.state === 'stopped' || this.state === 'failed' || this.permissionMissing)) {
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
      hilog.info(DOMAIN, TAG, 'continuous task started (dataTransfer)');
      await this.publish();
      clearInterval(this.timer);
      this.timer = setInterval((): void => { this.publish(); }, PROGRESS_INTERVAL_MS);
    } catch (error) {
      this.state = 'failed';
      hilog.warn(DOMAIN, TAG, 'continuous task refused %{public}d', (error as BusinessError).code ?? -1);
    }
  }

  private clearTask(): void {
    clearInterval(this.timer);
    this.timer = -1;
    this.task = undefined;
    this.taskContext = undefined;
    this.activeChannel = undefined;
    this.lastTrafficText = '';
    this.suspendReason = 0;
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

  private async sampleTraffic(context: common.UIAbilityContext): Promise<string> {
    let received = 0;
    let sent = 0;
    try {
      received = await statistics.getIfaceRxBytes(TUN_NAME);
      sent = await statistics.getIfaceTxBytes(TUN_NAME);
    } catch (_error) {
      // 隧道正在重建时读不到计数，照常更新展示。
    }
    const text = context.resourceManager.getStringByNameSync('keep_notification_text', formatBytes(sent),
      formatBytes(received));
    this.lastTrafficText = text;
    return text;
  }

  // 常驻实况窗显示隧道累计流量并定时刷新保活；不传 progressValue 避免渲染右侧进度圈，也避免传 100 触发完成态退出常驻。
  private async publish(): Promise<void> {
    const task = this.task;
    const context = this.context;
    if (task === undefined || context === undefined || this.activeChannel !== 'dataTransfer') {
      return;
    }
    const text = await this.sampleTraffic(context);
    if (this.task !== task) {
      return;
    }
    const title = context.resourceManager.getStringByNameSync('keep_notification_title');
    try {
      await notificationManager.publish({
        id: task.notificationId,
        notificationSlotType: notificationManager.SlotType.LIVE_VIEW,
        isAlertOnce: true,
        tapDismissed: false,
        wantAgent: this.agent,
        content: {
          notificationContentType: notificationManager.ContentType.NOTIFICATION_CONTENT_SYSTEM_LIVE_VIEW,
          systemLiveView: { typeCode: 8, title: title, text: text }
        },
        template: { name: 'downloadTemplate', data: { title: title, fileName: text } }
      });
      return;
    } catch (error) {
      hilog.warn(DOMAIN, TAG, 'live view update without progress failed %{public}d',
        (error as BusinessError).code ?? -1);
    }
    // 若系统版本强制校验 progressValue，则降级回传未完成进度 0 以维持常驻与 10 分钟保活续期，绝不传 100。
    try {
      await notificationManager.publish({
        id: task.notificationId,
        notificationSlotType: notificationManager.SlotType.LIVE_VIEW,
        isAlertOnce: true,
        tapDismissed: false,
        wantAgent: this.agent,
        content: {
          notificationContentType: notificationManager.ContentType.NOTIFICATION_CONTENT_SYSTEM_LIVE_VIEW,
          systemLiveView: { typeCode: 8, title: title, text: text }
        },
        template: { name: 'downloadTemplate', data: { title: title, fileName: text, progressValue: 0 } }
      });
    } catch (error) {
      hilog.warn(DOMAIN, TAG, 'progress update failed %{public}d', (error as BusinessError).code ?? -1);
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
            hilog.info(DOMAIN, TAG, 'continuous task suspended %{public}d', info.suspendReason);
          }
        });
      backgroundTaskManager.on('continuousTaskActive', (info: backgroundTaskManager.ContinuousTaskActiveInfo): void => {
        if (this.task !== undefined && info.id === this.task.continuousTaskId) {
          this.suspendReason = 0;
          this.state = 'active';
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

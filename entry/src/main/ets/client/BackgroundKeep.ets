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
// 系统接管实况窗的 ID。状态栏提醒单独使用固定的 ID 和标签，防止撤销时影响传输任务。
const STATUS_ID = 0x5647;
const STATUS_LABEL = 'verga.connection';
const NOTIFICATION_NOT_FOUND = 1600007;
// API 23 起可写。NotificationKit 未导出 NotificationFlagStatus.TYPE_CLOSE。
const REMINDER_OFF = 2;
// 数据传输长时任务必须在 10 分钟内更新实况窗进度，否则系统取消任务。
const PROGRESS_INTERVAL_MS = 5 * 60 * 1000;
// 进度条按隧道累计流量循环，每 64 MiB 一圈。
const PROGRESS_WINDOW_BYTES = 64 * 1024 * 1024;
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
  @Trace lastProgress: number = 0;
  private context?: common.UIAbilityContext;
  private prefs?: preferences.Preferences;
  private wanted: boolean = false;
  private removedByUser: boolean = false;
  private task?: backgroundTaskManager.ContinuousTaskNotification;
  private activeChannel?: BackgroundKeepChannel;
  private agent?: WantAgent;
  private timer: number = -1;
  private work: Promise<void> = Promise.resolve();
  private statusVisible: boolean = false;
  private statusPublished?: boolean;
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
    this.enabled = this.prefs.getSync(PREF_KEEP, false) as boolean;
    this.listen(context);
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

  setStatusVisible(visible: boolean): void {
    if (visible === this.statusVisible) { return; }
    this.statusVisible = visible;
    this.queueStatusNotification();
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
    this.queueStatusNotification();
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
    this.queueStatusNotification();
  }

  // 进出后台与任务启停共用队列，避免迟到的发布回调在断开后留下图标。
  private queueStatusNotification(): void {
    this.work = this.work.then((): Promise<void> => this.updateStatusNotification());
  }

  private async updateStatusNotification(): Promise<void> {
    const visible = this.statusVisible && this.desired() && this.running && this.notificationAllowed &&
      this.activeChannel === 'dataTransfer';
    if (visible === this.statusPublished) { return; }
    try {
      if (!visible) {
        // 首次进入时也清理进程异常退出前可能遗留的通知。
        await notificationManager.cancel(STATUS_ID, STATUS_LABEL);
        this.statusPublished = false;
        return;
      }
      const context = this.context;
      if (context === undefined || this.agent === undefined) { return; }
      // 沿用应用的分层图标，系统实况窗仍按原来的周期更新流量。
      await notificationManager.publish({
        id: STATUS_ID,
        label: STATUS_LABEL,
        notificationSlotType: notificationManager.SlotType.SERVICE_INFORMATION,
        notificationFlags: {
          soundEnabled: REMINDER_OFF, vibrationEnabled: REMINDER_OFF,
          bannerEnabled: REMINDER_OFF, lockScreenEnabled: REMINDER_OFF
        },
        isAlertOnce: true,
        tapDismissed: false,
        wantAgent: this.agent,
        content: {
          notificationContentType: notificationManager.ContentType.NOTIFICATION_CONTENT_BASIC_TEXT,
          normal: {
            title: context.resourceManager.getStringByNameSync('keep_notification_title'),
            text: context.resourceManager.getStringByNameSync('keep_status_text')
          }
        }
      });
      this.statusPublished = true;
    } catch (error) {
      const code = (error as BusinessError).code ?? -1;
      if (!visible && code === NOTIFICATION_NOT_FOUND) {
        this.statusPublished = false;
        return;
      }
      hilog.warn(DOMAIN, TAG, 'status icon update failed %{public}d', code);
    }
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
    this.activeChannel = undefined;
    this.lastTrafficText = '';
    this.lastProgress = 0;
    this.suspendReason = 0;
  }

  private async stop(context: common.UIAbilityContext): Promise<void> {
    this.clearTask();
    try {
      await backgroundTaskManager.stopBackgroundRunning(context);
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
    this.lastProgress = Math.floor(((received + sent) % PROGRESS_WINDOW_BYTES) * 100 / PROGRESS_WINDOW_BYTES);
    return text;
  }

  // 实况窗显示隧道累计流量，进度随流量前进，满足数据传输任务的进度更新要求。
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
    const progress = this.lastProgress;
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
        template: { name: 'downloadTemplate', data: { title: title, fileName: text, progressValue: progress } }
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
        this.queueStatusNotification();
        hilog.info(DOMAIN, TAG, 'continuous task cancelled %{public}d/%{public}d', info.reason,
          info.detailedReason ?? -1);
      });
      backgroundTaskManager.on('continuousTaskSuspend',
        (info: backgroundTaskManager.ContinuousTaskSuspendInfo): void => {
          if (this.task !== undefined && info.continuousTaskId === this.task.continuousTaskId) {
            this.suspendReason = info.suspendReason;
            this.state = 'suspended';
            this.queueStatusNotification();
            hilog.info(DOMAIN, TAG, 'continuous task suspended %{public}d', info.suspendReason);
          }
        });
      backgroundTaskManager.on('continuousTaskActive', (info: backgroundTaskManager.ContinuousTaskActiveInfo): void => {
        if (this.task !== undefined && info.id === this.task.continuousTaskId) {
          this.suspendReason = 0;
          this.state = 'active';
          this.queueStatusNotification();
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

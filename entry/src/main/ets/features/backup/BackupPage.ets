import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { CloudBackupState, cloudBackupState, CloudSyncErrorKey } from '../../client/CloudBackup';
import { appAccount, HuaweiAccountState } from '../../client/HuaweiAccount';
import { accountSyncErrorLabel } from '../../components/AccountLabels';
import { appAppearance, AppearanceState } from '../../components/AppearanceState';
import { uiResourceText } from '../../components/ResourceText';
import { CapsuleSeg, CapsuleSegOption } from '../../components/CapsuleSeg';
import { DestinationTitle } from '../../components/DestinationTitle';
import { formatBytes, formatUpdatedAgo } from '../../components/Format';
import { ScrollDestination } from '../../components/ScrollDestination';
import { ListRow } from '../../components/ListRow';
import {
  NoteCard, PrimaryButton, SecondaryButton, SheetOptionCard, SheetOptionItem, SheetTitleBar
} from '../../components/SheetParts';
import { CARD_RADIUS, PAGE_GUTTER } from '../../components/Theme';
import {
  backupDateName, BackupPhase, BackupPlan, BackupPolicy, BackupScope, BackupSettings
} from '../../shared/backup/BackupModel';
import {
  applySavedBackup, BackupControl, chooseBackupFile, chooseBackupTarget, exportBackup,
  readBackupSettings, restoreBackup, writeBackupSettings
} from '../../client/BackupService';
import { SymbolIcon } from '../../components/SymbolIcon';

const POLICY_OPTIONS: CapsuleSegOption[] = [
  { key: 'merge', label: $r('app.string.backup_merge') },
  { key: 'replace', label: $r('app.string.backup_replace') }
];

type BackupOperation = 'export' | 'restore' | 'restoreCloud';
type BackupPrompt = BackupOperation | 'overwrite';

let cachedBackupSettings: BackupSettings | undefined = undefined;

@ComponentV2
export struct BackupPage {
  @Param reduceMotion: boolean = false;
  @Event onChanged: () => void = (): void => {};
  @Local private appStyle: AppearanceState = appAppearance;
  @Local private cloud: CloudBackupState = cloudBackupState;
  @Local private account: HuaweiAccountState = appAccount;
  @Local private settings: BackupSettings = cachedBackupSettings ?? { policy: 'merge' };
  @Local private configReady: boolean = cachedBackupSettings !== undefined;
  @Local private busy: boolean = false;
  @Local private restoring: boolean = false;
  @Local private canceled: boolean = false;
  @Local private operationPhase: BackupPhase = 'idle';
  @Local private pendingApply: boolean = false;
  @Local private sheetVisible: boolean = false;
  @Local private prompt: BackupPrompt = 'export';
  @Local private removed: number = 0;
  @Local private removedNames: string = '';
  private visible: boolean = false;
  private afterSheet?: () => void;
  private answerOverwrite?: (choice: boolean) => void;

  aboutToDisappear(): void {
    this.visible = false;
    this.canceled = true;
    this.finishOverwrite(false);
  }

  private context(): common.UIAbilityContext {
    return this.getUIContext().getHostContext() as common.UIAbilityContext;
  }

  private notify(label: ResourceStr): void {
    if (this.visible) { this.getUIContext().getPromptAction().showToast({ message: label }); }
  }

  private async load(): Promise<void> {
    try {
      const loaded = await readBackupSettings(this.context().filesDir);
      cachedBackupSettings = loaded;
      this.settings = loaded;
      this.configReady = true;
    } catch (_error) {
      if (cachedBackupSettings === undefined) {
        this.notify($r('app.string.backup_error_io'));
      }
    }
  }

  private errorText(message: string): ResourceStr {
    switch (message) {
      case 'backup_invalid': return $r('app.string.backup_error_invalid');
      case 'backup_version': return $r('app.string.backup_error_version');
      case 'backup_limit': return $r('app.string.backup_error_limit');
      case 'backup_changed': return $r('app.string.backup_error_conflict');
      case 'backup_cloud_empty': return $r('app.string.backup_cloud_err_empty');
      case 'backup_cloud_download': return $r('app.string.backup_cloud_err_download');
      case 'backup_cloud_unavailable': return $r('app.string.backup_cloud_unavailable');
      default: return $r('app.string.backup_error_io');
    }
  }

  private async saveSettings(next: BackupSettings): Promise<void> {
    this.busy = true;
    try {
      await writeBackupSettings(this.context().filesDir, next);
      cachedBackupSettings = next;
      this.settings = next;
      // 备份策略属于备份数据，修改后调度一次自动同步。
      appAccount.scheduleAutoSync(this.context());
    } catch (error) {
      this.notify(this.errorText((error as Error).message));
    } finally { this.busy = false; }
  }

  private show(prompt: BackupPrompt): void {
    this.prompt = prompt;
    this.sheetVisible = true;
  }

  private dismiss(next: () => void): void {
    this.afterSheet = next;
    this.sheetVisible = false;
  }

  private sheetClosed(): void {
    const next = this.afterSheet;
    this.afterSheet = undefined;
    if (next !== undefined) { next(); }
    else { this.finishOverwrite(false); }
  }

  private finishOverwrite(choice: boolean): void {
    const answer = this.answerOverwrite;
    this.answerOverwrite = undefined;
    answer?.(choice);
  }

  private confirmOverwrite(plan: BackupPlan): Promise<boolean> {
    if (this.canceled || !this.visible) { return Promise.resolve(false); }
    return new Promise<boolean>((resolve: (choice: boolean) => void): void => {
      this.answerOverwrite = resolve;
      this.removed = plan.removed;
      this.removedNames = (plan.removedNames ?? []).join('、');
      this.show('overwrite');
    });
  }

  private async run(scope: BackupScope, operation: BackupOperation): Promise<void> {
    const restore = operation !== 'export';
    this.canceled = false;
    this.busy = true;
    this.restoring = restore;
    this.operationPhase = 'idle';
    const policy = this.settings.policy;
    const context = this.context();
    const control: BackupControl = {
      phase: (current: BackupPhase): void => { this.operationPhase = current; },
      canceled: (): boolean => this.canceled
    };
    try {
      if (restore) {
        let file: string | undefined;
        if (operation === 'restore') {
          file = await chooseBackupFile(context);
        } else {
          this.operationPhase = 'transfer';
          file = await this.cloud.prepareRestoreFile(context, true);
        }
        if (file === undefined) { return; }
        const outcome = await restoreBackup(context, scope, policy, file, control,
          (plan: BackupPlan): Promise<boolean> => this.confirmOverwrite(plan));
        if (outcome.canceled) { return; }
        if (!outcome.plan?.changes && !outcome.plan?.settings) {
          this.notify($r('app.string.backup_empty'));
          return;
        }
        this.pendingApply = outcome.pendingApply;
        this.onChanged();
        await this.load();
        await this.cloud.refresh(context);
        // 本地文件导入改变了备份数据，登录状态下触发自动上传；从云空间恢复不再重复回写。
        if (operation === 'restore') {
          appAccount.scheduleAutoSync(context);
        } else {
          await this.cloud.markSyncedAfterRestore(context);
        }
        this.notify(this.pendingApply ? $r('app.string.backup_restore_pending') : $r('app.string.backup_restored'));
      } else {
        const saved = await exportBackup(context, scope, control,
          (): Promise<string | undefined> => chooseBackupTarget(context, backupDateName(new Date())));
        if (saved) { this.notify($r('app.string.backup_exported')); }
      }
    } catch (error) {
      if ((error as Error).message !== 'backup_canceled') {
        hilog.warn(0xD000, 'ArkClashBackup', '备份阶段 %{public}s 未完成 %{public}d',
          this.operationPhase, (error as BusinessError).code ?? 0);
        this.notify(this.errorText((error as Error).message));
      }
    } finally {
      this.busy = false;
      this.operationPhase = 'idle';
      this.restoring = false;
    }
  }

  private async retryApply(): Promise<void> {
    this.busy = true;
    try {
      await applySavedBackup(this.context());
      this.pendingApply = false;
      this.onChanged();
      this.notify($r('app.string.backup_restored'));
    } catch (_error) {
      this.notify($r('app.string.backup_restore_pending'));
    } finally { this.busy = false; }
  }

  private phaseText(): ResourceStr {
    switch (this.operationPhase) {
      case 'snapshot': return $r('app.string.backup_phase_snapshot');
      case 'pack': return $r('app.string.backup_phase_pack');
      case 'transfer': return this.restoring ? $r('app.string.backup_phase_read') : $r('app.string.backup_phase_write');
      case 'unpack': return $r('app.string.backup_phase_unpack');
      case 'validate': return $r('app.string.backup_phase_validate');
      case 'commit': return $r('app.string.backup_phase_commit');
      case 'apply': return $r('app.string.backup_phase_apply');
      default: return '';
    }
  }

  private sheetTitle(): ResourceStr {
    switch (this.prompt) {
      case 'export': return $r('app.string.backup_export');
      case 'restoreCloud':
      case 'restore': return $r('app.string.backup_restore');
      case 'overwrite': return $r('app.string.backup_replace');
    }
  }

  private cloudErrorText(key: CloudSyncErrorKey): ResourceStr {
    switch (key) {
      case 'switch_off': return $r('app.string.backup_cloud_err_switch_off');
      case 'network': return $r('app.string.backup_cloud_err_network');
      case 'wifi': return $r('app.string.backup_cloud_err_wifi');
      case 'battery': return $r('app.string.backup_cloud_err_battery');
      case 'storage_full': return $r('app.string.backup_cloud_err_storage_full');
      case 'local_full': return $r('app.string.backup_cloud_err_local_full');
      case 'overheat': return $r('app.string.backup_cloud_err_overheat');
      case 'server': return $r('app.string.backup_cloud_err_server');
      case 'upload_failed': return $r('app.string.backup_cloud_err_upload_failed');
      default: return $r('app.string.backup_error_io');
    }
  }

  private cloudTitle(): ResourceStr {
    if (this.cloud.status === 'synced') {
      return $r('app.string.backup_cloud_synced');
    }
    if (this.cloud.status === 'pending') {
      return $r('app.string.backup_cloud_pending');
    }
    return $r('app.string.backup_cloud_title');
  }

  private cloudSubtitle(): ResourceStr {
    if (this.cloud.status === 'synced') {
      const stamp = Math.max(this.cloud.lastSyncedAt, this.cloud.archiveUpdatedAt);
      return stamp > 0 ?
        formatUpdatedAgo(stamp, Date.now()) : $r('app.string.backup_cloud_huawei');
    }
    if (this.cloud.status === 'pending') {
      return this.cloud.lastError !== '' ?
        this.cloudErrorText(this.cloud.lastError) : $r('app.string.backup_cloud_waiting');
    }
    if (this.cloud.status === 'unavailable') {
      return $r('app.string.backup_cloud_unavailable');
    }
    if (this.cloud.lastError !== '') {
      return this.cloudErrorText(this.cloud.lastError);
    }
    if (this.cloud.archiveExists) {
      return $r('app.string.backup_cloud_found');
    }
    return $r('app.string.backup_cloud_off');
  }

  private async openCloudSpace(): Promise<void> {
    const opened = await this.cloud.openCloudSettings(this.context());
    if (!opened) {
      this.notify($r('app.string.backup_cloud_open_failed'));
    }
  }

  @Monitor('account.restoreEpoch')
  onCloudRestored(): void {
    if (this.account.restoreEpoch > 0 && this.visible) {
      this.load().catch((): void => {});
      this.cloud.refresh(this.context()).catch((): void => {});
    }
  }

  private async triggerCloudSync(): Promise<void> {
    if (this.busy || this.cloud.busy) {
      return;
    }
    this.canceled = false;
    this.busy = true;
    this.restoring = false;
    this.operationPhase = 'idle';
    const context = this.context();
    const control: BackupControl = {
      phase: (current: BackupPhase): void => { this.operationPhase = current; },
      canceled: (): boolean => this.canceled
    };
    try {
      // 先拉取华为云空间最新目录元数据，避免新设备本地为空时直接覆盖云端已有订阅备份。
      const pullErr = await this.cloud.pullFromCloud(context);
      if (pullErr === 'switch_off') {
        this.notify($r('app.string.backup_cloud_err_switch_off'));
        await this.openCloudSpace();
        return;
      }
      if (pullErr !== '' && !this.cloud.archiveExists) {
        this.notify(this.cloudErrorText(pullErr));
        return;
      }

      const localEmpty = this.cloud.profilesCount === 0 && this.cloud.rulesCount === 0;
      const cloudHasNewer = this.cloud.archiveExists &&
        (localEmpty || this.cloud.lastSyncedAt === 0 || this.cloud.archiveUpdatedAt > this.cloud.lastSyncedAt);
      let restoredAny = false;

      if (cloudHasNewer) {
        this.restoring = true;
        this.operationPhase = 'transfer';
        const file = await this.cloud.prepareRestoreFile(context);
        const outcome = await restoreBackup(context, 'all', this.settings.policy, file, control,
          (plan: BackupPlan): Promise<boolean> => this.confirmOverwrite(plan));
        if (outcome.canceled) {
          return;
        }
        if (outcome.plan?.changes === true || outcome.plan?.settings === true) {
          restoredAny = true;
          this.pendingApply = outcome.pendingApply;
          this.onChanged();
          await this.load();
          await this.cloud.refresh(context);
        }
        this.restoring = false;
      }

      // 本地原本为空且云端已有备份并已恢复时，直接标记已同步，不把刚拉下来的归档重复上传。
      if (localEmpty && this.cloud.archiveExists) {
        await this.cloud.markSyncedAfterRestore(context);
        await appAccount.syncFromCloudBackup(context);
        this.notify(restoredAny ?
          (this.pendingApply ? $r('app.string.backup_restore_pending') : $r('app.string.backup_restored')) :
          $r('app.string.backup_cloud_synced'));
        return;
      }

      const ok = await this.cloud.syncNow(context, 'all', control);
      await appAccount.syncFromCloudBackup(context);
      if (ok) {
        this.notify(restoredAny ?
          (this.pendingApply ? $r('app.string.backup_restore_pending') : $r('app.string.backup_restored')) :
          (this.cloud.status === 'synced' ?
            $r('app.string.backup_cloud_synced') : $r('app.string.backup_cloud_waiting')));
      } else if (!this.canceled) {
        if (this.cloud.lastError === 'switch_off') {
          this.notify($r('app.string.backup_cloud_err_switch_off'));
          await this.openCloudSpace();
        } else if (this.cloud.lastError !== '') {
          this.notify(this.cloudErrorText(this.cloud.lastError));
        }
      }
    } catch (error) {
      if ((error as Error).message !== 'backup_canceled') {
        this.notify(this.errorText((error as Error).message));
      }
    } finally {
      this.busy = false;
      this.restoring = false;
      this.operationPhase = 'idle';
    }
  }

  @Builder
  Header() { DestinationTitle({ titleText: $r('app.string.backup_title') }) }

  @Builder
  Heading(title: ResourceStr) {
    Text(title).fontFamily(this.appStyle.fontFamily).fontSize(13).fontWeight(600).fontColor($r('sys.color.font_secondary'))
      .width('100%').textAlign(TextAlign.Start).padding({ left: 4, right: 4 })
  }

  @Builder
  Rule() {
    Divider().color(this.appStyle.palette.divider).margin({ left: 16, right: 16 })
  }

  @Builder
  CloudCard() {
    Column() {
      Row({ space: 12 }) {
        Stack() {
          SymbolIcon({
            symbol: this.cloud.status === 'synced' ? $r('sys.symbol.checkmark_circle_fill') : $r('sys.symbol.cloud'),
            iconSize: 26,
            iconColor: this.cloud.status === 'synced' ? $r('app.color.success_foreground') :
              (this.cloud.lastError !== '' ?
                $r('app.color.warning') : this.appStyle.palette.brand)
          })
        }
        .width(42)
        .height(42)
        .flexShrink(0)

        Column({ space: 2 }) {
          Text(this.cloudTitle())
            .fontFamily(this.appStyle.fontFamily)
            .fontSize(16)
            .fontWeight(600)
            .fontColor($r('sys.color.font_primary'))
            .maxLines(1)
          Text(this.cloudSubtitle())
            .fontFamily(this.appStyle.fontFamily)
            .fontSize(13)
            .fontColor($r('sys.color.font_secondary'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        if (this.cloud.status !== 'unavailable') {
          Button({ type: ButtonType.Capsule, buttonStyle: ButtonStyleMode.NORMAL }) {
            if (this.cloud.busy) {
              LoadingProgress().width(16).height(16).color(
                this.cloud.status === 'disabled' ? this.appStyle.palette.onBrand : this.appStyle.palette.brand)
            } else {
              Text(this.cloud.status === 'disabled' && this.cloud.lastError === 'switch_off' ?
                $r('app.string.backup_cloud_enable') : $r('app.string.backup_cloud_sync_now'))
                .fontFamily(this.appStyle.fontFamily)
                .fontSize(13)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.cloud.status === 'disabled' ?
                  this.appStyle.palette.onBrand : this.appStyle.palette.brand)
            }
          }
          .stateEffect(false).attributeModifier(this.appStyle.buttonLight())
          .height(32)
          .padding({ left: 14, right: 14 })
          .backgroundColor(this.cloud.status === 'disabled' ?
            this.appStyle.palette.brand : this.appStyle.palette.surfaceBlock)
          .enabled(!this.busy && !this.cloud.busy)
          .onClick((): void => { this.triggerCloudSync(); })
        }
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 14, bottom: 14 })
      .alignItems(VerticalAlign.Center)

      if (this.cloud.status !== 'unavailable' && this.cloud.archiveExists) {
        this.Rule()
        ListRow({
          title: $r('app.string.backup_cloud_restore'),
          value: formatBytes(this.cloud.archiveSize),
          onTap: (): void => this.show('restoreCloud')
        }).enabled(!this.busy && !this.cloud.busy)
      }

      if (this.cloud.status !== 'unavailable') {
        this.Rule()
        ListRow({
          title: $r('app.string.backup_cloud_manage'),
          onTap: (): void => { this.openCloudSpace(); }
        })
      }
    }
    .width('100%')
    .borderRadius(CARD_RADIUS)
    .clip(true)
    .backgroundColor(this.appStyle.palette.cardBackground)
  }

  private accountTitle(): ResourceStr {
    if (!this.account.signedIn) {
      return $r('app.string.account_sync_signed_out');
    }
    return this.account.nickName !== '' ? this.account.nickName : $r('app.string.account_huawei_title');
  }

  private accountSyncSubtitle(): ResourceStr {
    if (!this.account.signedIn) {
      return '';
    }
    if (this.account.syncing || this.cloud.busy) {
      return $r('app.string.account_sync_syncing');
    }
    const err = this.account.syncError !== '' ? this.account.syncError : this.cloud.lastError;
    if (err !== '') {
      return accountSyncErrorLabel(err);
    }
    if (this.cloud.status === 'pending') {
      return $r('app.string.backup_cloud_waiting');
    }
    const stamp = Math.max(this.account.lastSyncedAt, this.cloud.lastSyncedAt);
    if (stamp > 0) {
      const ago = uiResourceText(this.getUIContext(), formatUpdatedAgo(stamp, Date.now()));
      return $r('app.string.account_sync_synced', ago);
    }
    return $r('app.string.account_sync_never');
  }

  @Builder
  AccountSyncCard() {
    Column({ space: 8 }) {
      this.Heading($r('app.string.account_sync_section'))
      Column() {
        ListRow({
          icon: $r('sys.symbol.cloud'),
          iconColor: this.account.signedIn && this.account.syncError !== '' ?
            $r('app.color.status_error') : this.appStyle.palette.brand,
          title: this.accountTitle(),
          subtitle: this.accountSyncSubtitle(),
          busy: this.account.syncing,
          chevron: false
        })
      }
      .width('100%')
      .borderRadius(CARD_RADIUS)
      .clip(true)
      .backgroundColor(this.appStyle.palette.cardBackground)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  CloudSummarySection() {
    Column({ space: 8 }) {
      this.Heading($r('app.string.backup_cloud_contents'))
      Column() {
        ListRow({
          icon: $r('sys.symbol.doc_text'),
          title: $r('app.string.backup_cloud_profiles'),
          value: $r('app.string.dns_override_count', this.cloud.profilesCount),
          chevron: false
        })
        this.Rule()
        ListRow({
          icon: $r('sys.symbol.list_bullet'),
          title: $r('app.string.backup_cloud_rules'),
          value: $r('app.string.tools_count_rules', this.cloud.rulesCount),
          chevron: false
        })
        this.Rule()
        ListRow({
          icon: $r('sys.symbol.slider_horizontal_2'),
          title: $r('app.string.backup_cloud_settings'),
          chevron: false
        })
      }
      .width('100%')
      .borderRadius(CARD_RADIUS)
      .clip(true)
      .backgroundColor(this.appStyle.palette.cardBackground)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  LocalFilesSection() {
    Column({ space: 8 }) {
      this.Heading($r('app.string.backup_local'))
      Column() {
        ListRow({
          icon: $r('sys.symbol.square_and_arrow_down'),
          title: $r('app.string.backup_export_file'),
          onTap: (): void => this.show('export')
        })
        this.Rule()
        ListRow({
          icon: $r('sys.symbol.arrow_down'),
          title: $r('app.string.backup_restore_file'),
          onTap: (): void => this.show('restore')
        })
      }
      .width('100%')
      .backgroundColor(this.appStyle.palette.cardBackground)
      .borderRadius(CARD_RADIUS)
      .clip(true)
      .enabled(this.configReady && !this.busy)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  Policy() {
    Column({ space: 8 }) {
      this.Heading($r('app.string.backup_policy'))
      Column() {
        CapsuleSeg({
          options: POLICY_OPTIONS,
          selectedIndex: this.settings.policy === 'replace' ? 1 : 0,
          reduceMotion: this.reduceMotion,
          onSelect: (index: number): void => {
            const policy: BackupPolicy = index === 1 ? 'replace' : 'merge';
            if (this.settings.policy !== policy) {
              this.saveSettings({ policy: policy });
            }
          }
        })
      }
      .width('100%')
      .padding(14)
      .backgroundColor(this.appStyle.palette.cardBackground)
      .borderRadius(CARD_RADIUS)
      .enabled(this.configReady && !this.busy)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  private scopeOptions(): SheetOptionItem[] {
    return [
      {
        key: 'profiles',
        title: $r('app.string.backup_profiles'),
        subtitle: $r('app.string.backup_profiles_hint'),
        icon: $r('sys.symbol.doc_text')
      },
      {
        key: 'all',
        title: $r('app.string.backup_all'),
        subtitle: $r('app.string.backup_all_hint'),
        icon: $r('sys.symbol.layer')
      }
    ];
  }

  @Builder
  ScopePicker() {
    Column({ space: 14 }) {
      SheetTitleBar({
        heading: this.sheetTitle(),
        onClose: (): void => { this.sheetVisible = false; }
      })
      SheetOptionCard({
        options: this.scopeOptions(),
        onSelect: (key: string): void => this.selectScope(key === 'all' ? 'all' : 'profiles')
      })
      Text(this.prompt === 'export' ? $r('app.string.backup_sensitive') : $r('app.string.backup_restore_hint'))
        .fontFamily(this.appStyle.fontFamily)
        .fontSize(12.5)
        .lineHeight(18)
        .fontColor($r('sys.color.font_secondary'))
        .width('100%')
        .padding({ left: 4, right: 4 })
    }
    .width('100%')
  }

  private selectScope(scope: BackupScope): void {
    const operation = this.prompt;
    if (operation !== 'overwrite') {
      this.dismiss((): void => { this.run(scope, operation); });
    }
  }

  @Builder
  Confirmation() {
    Column({ space: 14 }) {
      SheetTitleBar({
        heading: this.sheetTitle(),
        subheading: $r('app.string.backup_confirm_overwrite', this.removed),
        onClose: (): void => { this.sheetVisible = false; }
      })
      if (this.removedNames !== '') {
        NoteCard({
          icon: $r('sys.symbol.exclamationmark_circle'),
          text: this.removedNames,
          error: true
        })
      }
      Row({ space: 10 }) {
        SecondaryButton({
          label: $r('app.string.action_cancel'),
          onPress: (): void => { this.sheetVisible = false; }
        }).layoutWeight(1)
        PrimaryButton({
          label: $r('app.string.backup_replace'),
          danger: true,
          onPress: (): void => this.dismiss((): void => { this.finishOverwrite(true); })
        }).layoutWeight(1)
      }
      .width('100%')
      .margin({ top: 4 })
    }
    .width('100%')
  }

  @Builder
  Sheet() {
    Scroll() {
      Column() {
        if (this.prompt === 'overwrite') { this.Confirmation() }
        else { this.ScopePicker() }
      }
      .width('100%')
      .padding({ left: PAGE_GUTTER, right: PAGE_GUTTER, top: 20, bottom: 24 })
    }
    .width('100%')
    .scrollBar(BarState.Off)
  }

  build() {
    ScrollDestination({
      heading: (): void => this.Header(),
      pageShown: (): void => {
        this.visible = true;
        this.load();
        this.cloud.refresh(this.context()).catch((): void => {});
      },
      pageHidden: (): void => { this.visible = false; }
    }) {
      Scroll() {
        Column({ space: 16 }) {
          this.CloudCard()
          this.AccountSyncCard()
          if (this.cloud.archiveExists && (this.cloud.status === 'synced' || this.cloud.status === 'pending')) {
            this.CloudSummarySection()
          }
          this.LocalFilesSection()
          this.Policy()
          if (this.operationPhase !== 'idle') {
            Row({ space: 8 }) {
              LoadingProgress().width(22).height(22)
              Text(this.phaseText()).fontSize(15).layoutWeight(1)
              if (!this.canceled && (this.operationPhase === 'pack' || this.operationPhase === 'snapshot' ||
                this.restoring && this.operationPhase !== 'commit' && this.operationPhase !== 'apply')) {
                Button($r('app.string.action_cancel'), { buttonStyle: ButtonStyleMode.TEXTUAL })
                  .stateEffect(false).attributeModifier(this.appStyle.buttonLight('brand'))
                  .onClick((): void => { this.canceled = true; })
              }
            }.padding(12).width('100%')
          }
          if (this.pendingApply) {
            ListRow({ title: $r('app.string.backup_retry_apply'), onTap: (): void => { this.retryApply(); } }).enabled(!this.busy)
          }
          if (!this.configReady && !this.busy) {
            Button($r('app.string.action_retry')).stateEffect(false).attributeModifier(this.appStyle.buttonLight('brand'))
              .onClick((): void => { this.load(); })
          }
        }.width('100%').padding({ left: PAGE_GUTTER, right: PAGE_GUTTER, top: 16, bottom: 28 })
      }
      .width('100%').height('100%').align(Alignment.Top).scrollBar(BarState.Off)
      .clipContent(ContentClipMode.SAFE_AREA)
      .bindSheet($$this.sheetVisible, this.Sheet, {
        scrollSizeMode: ScrollSizeMode.CONTINUOUS,
        height: SheetSize.FIT_CONTENT,
        preferType: SheetType.BOTTOM,
        showClose: false,
        keyboardAvoidMode: SheetKeyboardAvoidMode.NONE,
        systemMaterial: this.appStyle.sheetMaterial(),
        onDisappear: (): void => this.sheetClosed()
      })
    }
  }
}

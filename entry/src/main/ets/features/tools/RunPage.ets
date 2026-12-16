import { common } from '@kit.AbilityKit';
import { BackgroundKeep, backgroundKeep } from '../../client/BackgroundKeep';
import { Connection, connection } from '../../client/Connection';
import { AppearanceState, appAppearance } from '../../components/AppearanceState';
import { DestinationTitle } from '../../components/DestinationTitle';
import { InlineExpand } from '../../components/InlineExpand';
import { ScrollDestination } from '../../components/ScrollDestination';
import { uiResourceText } from '../../components/ResourceText';
import { PAGE_GUTTER } from '../../components/Theme';
import { SettingsSection } from './SettingsSection';

// 与 backgroundTaskManager.ContinuousTaskSuspendReason（API 20 / 26）数值对齐。
const SUSPEND_DATA_LOW_SPEED = 4;
const SUSPEND_USER_UNAUTHORIZED = 19;

@ComponentV2
export struct RunPage {
  @Param foreground: boolean = true;
  @Param reduceMotion: boolean = false;
  @Local private appStyle: AppearanceState = appAppearance;
  @Local private conn: Connection = connection;
  @Local private keep: BackgroundKeep = backgroundKeep;
  @Local private autoConnectSaving: boolean = false;
  @Local private keepSaving: boolean = false;
  private active: boolean = false;

  private context(): common.UIAbilityContext {
    return this.getUIContext().getHostContext() as common.UIAbilityContext;
  }

  private toast(message: ResourceStr): void {
    if (this.active && this.foreground) {
      this.getUIContext().getPromptAction().showToast({ message: message });
    }
  }

  private async changeAutoConnect(isOn: boolean): Promise<void> {
    if (this.autoConnectSaving || isOn === this.conn.autoConnect) {
      return;
    }
    this.autoConnectSaving = true;
    try {
      await this.conn.setAutoConnect(isOn);
    } catch (_error) {
      this.toast($r('app.string.network_save_failed'));
    } finally {
      this.autoConnectSaving = false;
    }
  }

  private async changeKeep(isOn: boolean): Promise<void> {
    if (this.keepSaving || isOn === this.keep.enabled) {
      return;
    }
    this.keepSaving = true;
    try {
      await this.keep.setEnabled(this.context(), isOn);
    } catch (_error) {
      this.toast($r('app.string.network_save_failed'));
    } finally {
      this.keepSaving = false;
    }
  }

  private hasKeepIssue(): boolean {
    return this.keep.enabled && (this.keep.permissionMissing ||
      this.keep.state === 'suspended' || this.keep.state === 'stopped' ||
      this.keep.state === 'removed' || this.keep.state === 'failed');
  }

  private keepSuspendText(): ResourceStr {
    switch (this.keep.suspendReason) {
      case SUSPEND_DATA_LOW_SPEED: return $r('app.string.run_keep_suspended_low_speed');
      case SUSPEND_USER_UNAUTHORIZED: return $r('app.string.run_keep_suspended_unauthorized');
      default: return $r('app.string.network_keep_alive_suspended');
    }
  }

  private keepIssueText(): ResourceStr {
    if (this.keep.permissionMissing) {
      return $r('app.string.network_keep_alive_notification');
    }
    switch (this.keep.state) {
      case 'suspended': return this.keepSuspendText();
      case 'stopped': return $r('app.string.network_keep_alive_stopped');
      case 'removed': return $r('app.string.network_keep_alive_removed');
      default: return $r('app.string.network_keep_alive_failed');
    }
  }

  private keepIssueDot(): ResourceColor {
    return this.keep.state === 'suspended' ? $r('app.color.warning') : $r('app.color.status_error');
  }

  private canRetryKeep(): boolean {
    const wantsConnection = this.conn.connected || this.conn.intent === 'started';
    return !this.keep.permissionMissing && wantsConnection;
  }

  private previewSubtitle(): ResourceStr {
    if (this.keep.channel === 'taskKeeping') {
      return $r('app.string.run_channel_task_keeping');
    }
    if (!this.conn.connected) {
      return $r('app.string.status_disconnected');
    }
    return this.keep.running && this.keep.lastTrafficText !== '' ?
      this.keep.lastTrafficText : $r('app.string.keep_notification_text', '—', '—');
  }

  @Builder
  HeaderTitle() {
    DestinationTitle({ titleText: $r('app.string.tools_run') })
  }

  @Builder
  Rule() {
    Divider().color(this.appStyle.palette.divider).margin({ left: 16, right: 16 })
  }

  // 仅在保活任务被系统暂停、停止或拒绝时展示异常说明与重试入口；正常态不额外占行。
  @Builder
  IssueRow() {
    Row({ space: 12 }) {
      Row({ space: 8 }) {
        Circle({ width: 6, height: 6 })
          .fill(this.keepIssueDot())
          .strokeWidth(0)
        Text(this.keepIssueText())
          .fontFamily(this.appStyle.fontFamily)
          .fontSize(14)
          .fontColor($r('sys.color.font_secondary'))
          .layoutWeight(1)
      }
      .alignItems(VerticalAlign.Center)
      .layoutWeight(1)
      if (this.canRetryKeep()) {
        Text($r('app.string.run_keep_retry_inline'))
          .fontFamily(this.appStyle.fontFamily)
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.appStyle.palette.brand)
          .padding({ left: 4, top: 8, bottom: 8 })
          .onClick((): void => { this.keep.retry(); })
      }
    }
    .width('100%')
    .constraintSize({ minHeight: 52 })
    .padding({ left: 16, right: 16 })
  }

  @Builder
  KeepPreview() {
    Column() {
      Column() {
        Row({ space: 12 }) {
          Stack() {
            Image($r('app.media.background')).width(38).height(38).draggable(false)
            Image($r('app.media.foreground')).width(39).height(39).draggable(false)
          }
          .width(38).height(38).borderRadius(10).clip(true)
          Column({ space: 2 }) {
            Text(this.keep.needsNotification && this.conn.connected && this.keep.running ?
              $r('app.string.keep_notification_title') : $r('app.string.app_title'))
              .fontFamily(this.appStyle.fontFamily)
              .fontSize(15)
              .fontWeight(FontWeight.Bold)
              .fontColor($r('sys.color.font_primary'))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            Text(this.previewSubtitle())
              .fontFamily(this.appStyle.fontFamily)
              .fontSize(13)
              .fontColor($r('sys.color.font_secondary'))
              .fontFeature('"tnum" on')
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)
          if (this.keep.needsNotification) {
            Progress({
              value: this.conn.connected && this.keep.running ? this.keep.lastProgress : 0,
              total: 100, type: ProgressType.Ring
            })
              .width(38)
              .height(38)
              .style({ strokeWidth: 5 })
              .color(this.appStyle.palette.brand)
              .backgroundColor(this.appStyle.palette.track)
          }
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
        .padding({ left: 14, right: 14, top: 14, bottom: 14 })
        .borderRadius(22)
        .backgroundColor(this.appStyle.palette.cardBackground)
        .border({ width: 1, color: this.appStyle.palette.divider })
      }
      .width('100%')
      .padding(10)
      .borderRadius(26)
      .backgroundColor(this.appStyle.palette.surfaceBlock)
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 0, bottom: 14 })
  }

  @Builder
  ConnectionRows() {
    RunToggleRow({
      label: $r('app.string.run_auto_connect'),
      checked: this.conn.autoConnect,
      available: !this.autoConnectSaving,
      onToggle: (isOn: boolean): void => { this.changeAutoConnect(isOn); }
    })
    this.Rule()
    RunToggleRow({
      label: $r('app.string.run_keep_alive'),
      checked: this.keep.enabled,
      available: !this.keepSaving,
      onToggle: (isOn: boolean): void => { this.changeKeep(isOn); }
    })
    InlineExpand({
      expanded: this.keep.enabled,
      reduceMotion: this.reduceMotion,
      content: (): void => this.KeepExpandedBody()
    })
  }

  @Builder
  KeepExpandedBody() {
    this.KeepPreview()
    if (this.hasKeepIssue()) {
      this.Rule()
      this.IssueRow()
    }
  }

  build() {
    ScrollDestination({
      heading: (): void => this.HeaderTitle(),
      pageShown: (): void => {
        this.active = true;
        this.keep.foreground();
      },
      pageHidden: (): void => { this.active = false; }
    }) {
      Scroll() {
        SettingsSection({
          heading: $r('app.string.run_section_connection'),
          rows: (): void => this.ConnectionRows()
        })
          .padding({ left: PAGE_GUTTER, right: PAGE_GUTTER, top: 16, bottom: 28 })
      }
      .width('100%')
      .height('100%')
      .align(Alignment.Top)
      .clipContent(ContentClipMode.SAFE_AREA)
      .scrollBar(BarState.Off)
    }
  }
}

@ComponentV2
struct RunToggleRow {
  @Local private appStyle: AppearanceState = appAppearance;
  @Param @Require label: Resource;
  @Param checked: boolean = false;
  @Param available: boolean = true;
  @Event onToggle: (isOn: boolean) => void = (): void => {};

  build() {
    Row({ space: 12 }) {
      Text(this.label)
        .fontFamily(this.appStyle.fontFamily)
        .fontSize(16)
        .fontColor(this.available ? $r('sys.color.font_primary') : $r('sys.color.font_secondary'))
        .layoutWeight(1)
      Toggle({ type: ToggleType.Switch, isOn: this.checked })
        .accessibilityText(uiResourceText(this.getUIContext(), this.label))
        .selectedColor(this.appStyle.palette.brand)
        .enabled(this.available)
        .onChange((isOn: boolean): void => this.onToggle(isOn))
    }
    .width('100%')
    .constraintSize({ minHeight: 56 })
    .padding({ left: 16, right: 16 })
  }
}

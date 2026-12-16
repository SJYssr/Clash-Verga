import { VergaGlyph } from '../../components/VergaGlyph';
import { AppearanceState, appAppearance } from '../../components/AppearanceState';
import { connection, Connection } from '../../client/Connection';
import { ServiceResult } from '../../client/ServiceCheck';
import { ServiceAvailability } from '../../client/ServiceRuleTypes';
import { uiResourceText } from '../../components/ResourceText';
import { dashboardLink, DashboardLink } from './DashboardLink';
import { dashboardServiceState, DashboardServiceState } from './DashboardServiceState';
import { dashboardSettings, DashboardSettings } from './DashboardSettings';
import { isCustomService, ServiceSlot, serviceInfo, serviceSlotIcon, serviceSlotName, serviceSlotUrl } from './Services';
import { serviceIconResource } from './ServiceIcons';
import { SymbolIcon } from '../../components/SymbolIcon';
import { AppGlyph } from '../../components/AppGlyph';

export function serviceAvailabilityLabel(status: ServiceAvailability): ResourceStr {
  switch (status) {
    case 'available': return $r('app.string.dash_unlock_available');
    case 'restricted': return $r('app.string.dash_unlock_restricted');
    case 'unavailable': return $r('app.string.dash_unlock_unavailable');
    case 'disallowed-isp': return $r('app.string.dash_unlock_isp');
    case 'blocked': return $r('app.string.dash_unlock_blocked');
    case 'unsupported-region': return $r('app.string.dash_unlock_region');
    case 'originals-only': return $r('app.string.dash_unlock_originals');
    case 'coming-soon': return $r('app.string.dash_unlock_soon');
    case 'timeout': return $r('app.string.dash_unlock_timeout');
    case 'failed': return $r('app.string.dash_unlock_failed');
    default: return '—';
  }
}

export function serviceConnectivityLabel(result: ServiceResult | undefined, checking: boolean): ResourceStr {
  if (checking) {
    return $r('app.string.services_checking');
  }
  if (result === undefined) {
    return $r('app.string.dash_service_untested');
  }
  if (result.availability === 'available') {
    return result.delay > 0 ? $r('app.string.dash_service_reachable', result.delay) :
      serviceAvailabilityLabel(result.availability);
  }
  if (result.availability !== 'unknown') { return serviceAvailabilityLabel(result.availability); }
  if (result.failure === 'capacity') {
    return $r('app.string.dash_probe_busy');
  }
  if (result.controlStatus > 0 || result.failure === 'controller' || result.failure === 'invalidResponse') {
    return result.failure === 'timeout' ? $r('app.string.dash_probe_timeout') : $r('app.string.dash_probe_failed');
  }
  switch (result.reachability) {
    case 'reachable': return $r('app.string.dash_service_reachable', result.delay);
    case 'restricted': return result.httpCode === 405 ?
      $r('app.string.dash_service_method_unsupported', result.httpCode) :
      $r('app.string.dash_service_restricted', result.httpCode);
    case 'timeout': return $r('app.string.dash_service_timeout');
    case 'unreachable': return $r('app.string.dash_service_unreachable', result.httpCode);
    default: return $r('app.string.dash_service_failed');
  }
}

/** 首页卡片格子里没有延迟时的短状态词；完整说明在抽屉里。 */
export function serviceShortLabel(result: ServiceResult | undefined): ResourceStr {
  if (result === undefined) { return $r('app.string.dash_svc_untested'); }
  switch (result.availability) {
    case 'restricted':
    case 'disallowed-isp': return $r('app.string.dash_svc_restricted');
    case 'blocked': return $r('app.string.dash_svc_blocked');
    case 'unsupported-region': return $r('app.string.dash_svc_region');
    case 'originals-only': return $r('app.string.dash_svc_originals');
    case 'coming-soon': return $r('app.string.dash_svc_soon');
    case 'unavailable': return $r('app.string.dash_svc_unavailable');
    case 'timeout': return $r('app.string.dash_service_timeout');
    case 'available': return $r('app.string.dash_svc_available');
    default: break;
  }
  if (result.failure === 'capacity') { return $r('app.string.dash_svc_busy'); }
  if (result.failure === 'timeout' || result.reachability === 'timeout') { return $r('app.string.dash_service_timeout'); }
  if (result.reachability === 'restricted') { return $r('app.string.dash_svc_restricted'); }
  return result.reachability === 'reachable' ? $r('app.string.dash_svc_available') : $r('app.string.dash_svc_failed');
}

/** 首页卡片显示的延迟毫秒数；没有可用延迟返回 0。「可达」判定与 serviceConnectivityLabel 保持一致。 */
export function serviceLatency(result: ServiceResult | undefined): number {
  if (result === undefined || result.delay <= 0) { return 0; }
  if (result.availability === 'available') { return result.delay; }
  if (result.availability !== 'unknown') { return 0; }
  if (result.failure === 'capacity' || result.failure === 'controller' || result.failure === 'invalidResponse' ||
    result.controlStatus > 0) {
    return 0;
  }
  return result.reachability === 'reachable' ? result.delay : 0;
}

/** 服务确实不可用（区别于受限、未检测）：用错误色显示。 */
export function serviceFailed(result: ServiceResult): boolean {
  switch (result.availability) {
    case 'unavailable':
    case 'blocked':
    case 'failed':
    case 'timeout':
      return true;
    case 'unknown':
      return result.reachability === 'unreachable' || result.reachability === 'timeout' || result.reachability === 'failed';
    default:
      return false;
  }
}

@ComponentV2
export struct DashboardServiceRow {
  @Local private appStyle: AppearanceState = appAppearance;
  // 直接订阅共享的 @ObservedV2 状态：列表行按 slotId 稳定复用，开关与检测结果到达后原地刷新。
  @Local private conn: Connection = connection;
  // 与卡片一致看隔帧的连接状态，检测结果也是按它清空和发起的。
  @Local private link: DashboardLink = dashboardLink;
  @Local private settings: DashboardSettings = dashboardSettings;
  @Local private state: DashboardServiceState = dashboardServiceState;
  @Param slotId: string = '';
  @Event onRemove: () => void = () => {};
  @Event onToggle: (visible: boolean) => void = () => {};
  @Event onRun: () => void = () => {};

  private slot(): ServiceSlot | undefined {
    return this.settings.services.find((item: ServiceSlot): boolean => item.id === this.slotId);
  }

  private result(): ServiceResult | undefined {
    return this.state.results[this.slotId];
  }

  private checking(): boolean {
    return this.state.busy && this.state.busyIds.includes(this.slotId);
  }

  private off(): boolean {
    return !this.link.connected;
  }

  private canRun(): boolean {
    const slot = this.slot();
    return slot !== undefined && slot.visible && serviceSlotUrl(slot) !== '' &&
      !this.state.busy && !this.conn.busy && !this.conn.modePending;
  }

  private canDisable(): boolean {
    return this.settings.services.some((item: ServiceSlot): boolean => item.id !== this.slotId && item.visible);
  }

  private title(): ResourceStr {
    const slot = this.slot();
    return slot === undefined ? this.slotId : serviceSlotName(slot);
  }

  private custom(): boolean {
    const slot = this.slot();
    return slot !== undefined && isCustomService(slot);
  }

  private icon(): Resource {
    const slot = this.slot();
    return serviceIconResource(slot === undefined ? 'globe' : serviceSlotIcon(slot));
  }

  private accessibleName(): string {
    try {
      return uiResourceText(this.getUIContext(), this.title());
    } catch (error) {
      return this.slotId;
    }
  }

  private statusLabel(): ResourceStr {
    if (!this.slot()?.visible) { return $r('app.string.dash_service_off'); }
    if (this.off()) { return $r('app.string.dash_service_untested'); }
    const result = this.result();
    // 已有结果时刷新保留旧读数，只用低透明度示意进行中，不先清空再填。
    const initialChecking = this.checking() && result === undefined;
    return this.state.failed && result === undefined && !initialChecking ?
      $r('app.string.dash_probe_failed') : serviceConnectivityLabel(result, initialChecking);
  }

  private statusColor(): ResourceColor {
    if (!this.slot()?.visible || this.off()) { return $r('sys.color.font_tertiary'); }
    const result = this.result();
    if (result === undefined) {
      return this.state.failed ? $r('app.color.status_error') : $r('sys.color.font_tertiary');
    }
    if (result.reachability === 'reachable') {
      return $r('app.color.success_foreground');
    }
    return result.reachability === 'restricted' || result.failure === 'capacity' ?
      $r('app.color.warning') : $r('app.color.status_error');
  }

  @Builder
  ServiceSummary() {
    Row({ space: 12 }) {
      Stack() {
        if (this.custom()) {
          VergaGlyph({ source: this.icon(), edge: 23, ink: this.appStyle.palette.brand })
        } else if (serviceInfo(this.slotId) !== undefined) {
          Image(serviceInfo(this.slotId)?.icon).width(24).height(24).objectFit(ImageFit.Contain)
        } else {
          Text(this.slotId.slice(0, 1).toUpperCase()).fontFamily(this.appStyle.fontFamily).fontSize(18)
        }
      }
      .width(40)
      .height(40)
      .borderRadius(12)
      .backgroundColor(this.custom() ? this.appStyle.palette.brandSoft : $r('app.color.service_icon_background'))
      Column({ space: 2 }) {
        Text(this.title())
          .fontFamily(this.appStyle.fontFamily)
          .fontSize(16)
          .lineHeight(22)
          .fontWeight(500)
          .fontColor($r('sys.color.font_primary'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
        Row({ space: 5 }) {
          if (this.checking() && !this.off() && this.slot()?.visible) {
            LoadingProgress().width(13).height(13).color(this.appStyle.palette.brand)
          }
          Text(this.statusLabel())
            .fontFamily(this.appStyle.fontFamily)
            .fontSize(12)
            .lineHeight(16)
            .fontFeature('"tnum" on')
            .fontColor(this.statusColor())
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .flexShrink(1)
          if (this.slot()?.visible && !this.off() && (this.result()?.region ?? '') !== '') {
            Text(this.result()?.region ?? '')
              .fontFamily(this.appStyle.fontFamily)
              .fontSize(12)
              .lineHeight(16)
              .fontColor($r('sys.color.font_secondary'))
              .maxLines(1)
          }
        }
        .width('100%')
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
    }
    .width('100%')
    .padding({ left: 8, right: 4, top: 12, bottom: 12 })
    .opacity(this.slot()?.visible ? 1 : 0.6)
  }

  build() {
    Row({ space: 8 }) {
      Button({ type: ButtonType.Normal, buttonStyle: ButtonStyleMode.TEXTUAL }) {
        this.ServiceSummary()
      }
      .layoutWeight(1)
      .padding(0)
      .borderRadius(16)
      .stateEffect(this.canRun())
      .accessibilityText(this.accessibleName())
      .accessibilityDescription(uiResourceText(this.getUIContext(), this.statusLabel()))
      .onClick((): void => { if (this.canRun()) { this.onRun(); } })
      if (this.custom()) {
        Button({ type: ButtonType.Circle, buttonStyle: ButtonStyleMode.TEXTUAL }) {
          SymbolIcon({ symbol: $r('sys.symbol.trash'), iconSize: 18, iconColor: $r('app.color.status_error') })
        }
        .id('verga-service-remove')
        .width(40)
        .height(40)
        .padding(0)
        .accessibilityText($r('app.string.dash_service_remove'))
        .enabled(!this.slot()?.visible || this.canDisable())
        .onClick((): void => this.onRemove())
      }
      Toggle({ type: ToggleType.Switch, isOn: this.slot()?.visible ?? false })
        .enabled(!this.slot()?.visible || this.canDisable())
        .selectedColor(this.appStyle.palette.brand)
        .accessibilityText(this.accessibleName())
        .onChange((visible: boolean): void => {
          if (visible !== this.slot()?.visible) { this.onToggle(visible); }
        })
      AppGlyph({ name: 'sort', iconSize: 18, iconColor: $r('sys.color.font_tertiary') })
    }
    .width('100%')
    .padding({ right: 10 })
    .constraintSize({ minHeight: 64 })
  }
}

import { VergaGlyph } from '../../components/VergaGlyph';
import { AppearanceState, appAppearance } from '../../components/AppearanceState';
import { common } from '@kit.AbilityKit';
import { connection, Connection } from '../../client/Connection';
import { AppGlyph } from '../../components/AppGlyph';
import { DASHBOARD_CARD, HEADER_ACTION, HEADER_GAP,
  HEADER_ICON_SIZE, PAGE_GUTTER } from '../../components/Theme';
import { uiResourceText } from '../../components/ResourceText';
import { DashboardCardHeader } from './DashboardCardHeader';
import { dashboardLink, DashboardLink } from './DashboardLink';
import { DashboardServiceRow, serviceFailed, serviceLatency, serviceShortLabel } from './DashboardServiceRow';
import { dashboardServiceState, DashboardServiceState } from './DashboardServiceState';
import { dashboardSettings, DashboardSettings } from './DashboardSettings';
import { createCustomService, isCustomService, serviceInfo, ServiceSlot, serviceSlotIcon, serviceSlotName } from './Services';
import { serviceIconResource } from './ServiceIcons';
import { WebsiteServiceDraft, WebsiteServiceSheet } from './WebsiteServiceSheet';
import { PrimaryButton, SecondaryButton, SheetTitleBar } from '../../components/SheetParts';

// 延迟达到这个值（毫秒）就按偏慢显示。
const SLOW_LATENCY_MS = 200;

@ComponentV2
export struct DashboardServices {
  @Local private appStyle: AppearanceState = appAppearance;
  @Param visible: boolean = false;
  @Param interactive: boolean = true;
  @Param motionEnabled: boolean = false;
  @Param profileId: string = '';
  @Local conn: Connection = connection;
  // 卡片和检测都跟随隔帧的连接状态（DashboardLink），连接、断开那一帧不重算这张卡。
  @Local link: DashboardLink = dashboardLink;
  @Local settings: DashboardSettings = dashboardSettings;
  @Local state: DashboardServiceState = dashboardServiceState;
  @Local details: boolean = false;
  @Local adding: boolean = false;
  @Local removing: boolean = false;
  @Local draft: WebsiteServiceDraft = new WebsiteServiceDraft();
  @Local removalTarget?: ServiceSlot;
  private readonly serviceList: Scroller = new Scroller();
  private context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
  private manualGeneration: number = 0;

  aboutToAppear(): void {
    this.sync();
  }

  aboutToDisappear(): void {
    this.manualGeneration++;
    this.state.suspend();
  }

  @Monitor('visible', 'interactive', 'details', 'adding', 'removing', 'settings.ready', 'settings.revision', 'profileId',
    'conn.routeRevision', 'conn.mode', 'conn.modePending', 'conn.sessionMode', 'conn.forward', 'conn.state',
    'link.connected')
  sync(): void {
    this.manualGeneration++;
    const route = `${this.profileId}:${this.conn.routeRevision}:${this.conn.mode}:` +
      `${this.conn.sessionMode}:${this.conn.forward}`;
    const ids = this.enabledIds();
    // 未连接时不检测，卡片和抽屉都显示未测。link.connected 为真时连接一定不在切换中，不另看 conn.busy：
    // 断开那一帧还看 busy 会立刻中止进行中的检测，服务格跟着在眼罩那一帧重算。
    this.state.observe(this.context.filesDir, route, this.link.connected,
      this.visible && this.interactive && this.link.connected && this.settings.ready &&
        !this.conn.modePending && !this.adding && !this.removing,
      this.details ? ids : ids.slice(0, 4), this.settings.services);
    if (!this.visible) {
      this.details = false;
      this.adding = false;
      this.removing = false;
    }
  }

  private enabledSlots(): ServiceSlot[] {
    return this.settings.services.filter((slot: ServiceSlot): boolean => slot.visible);
  }

  private enabledIds(): string[] {
    return this.enabledSlots().map((slot: ServiceSlot): string => slot.id);
  }

  private async setVisible(id: string, visible: boolean): Promise<void> {
    if (this.settings.saving || this.settings.hasDraft) { return; }
    const slots = this.settings.services.map((slot: ServiceSlot): ServiceSlot => ({
      id: slot.id, visible: slot.id === id ? visible : slot.visible, legacy: slot.legacy, raw: slot.raw
    }));
    try {
      await this.settings.commit({ services: slots }, this.settings.revision);
    } catch (e) {
      // 首页统一消费 settings.failure，抽屉不重复提示。
    }
  }

  private openAdd(): void {
    if (!this.details || this.settings.saving || this.settings.hasDraft) { return; }
    this.draft = new WebsiteServiceDraft();
    this.adding = true;
  }

  private closeAdd(dismiss: () => void): void {
    if (this.settings.saving) { return; }
    if (this.draft.dirty()) {
      this.draft.discard = true;
    } else {
      dismiss();
    }
  }

  private async saveWebsite(): Promise<void> {
    if (!this.adding || this.settings.saving || this.settings.hasDraft || this.draft.discard) { return; }
    let slot: ServiceSlot;
    try {
      slot = createCustomService(this.draft.url, this.draft.name, this.draft.icon, this.settings.services);
    } catch (e) {
      this.draft.issue = (e as Error).message === 'duplicate' ?
        $r('app.string.dash_service_duplicate') : $r('app.string.dash_service_invalid');
      return;
    }
    try {
      // 新服务排到首位，保存后在首页和详情都能直接看到。
      await this.settings.commit({ services: [slot, ...this.settings.services] }, this.settings.revision);
    } catch (e) {
      // 表单已保留原始输入。重试时按最新列表重新校验，避免覆盖别处保存的变更。
      this.draft.issue = this.settings.failure === 'conflict' ? $r('app.string.dash_save_conflict') :
        $r('app.string.dash_save_failed');
      this.settings.discardDraft();
      return;
    }
    this.adding = false;
    if (this.details && this.visible) { this.serviceList.scrollToIndex(0); }
  }

  private async removeWebsite(): Promise<void> {
    const slot = this.removalTarget;
    if (slot === undefined || !isCustomService(slot) || this.settings.saving || this.settings.hasDraft) { return; }
    const remaining = this.settings.services.filter((item: ServiceSlot): boolean => item.id !== slot.id);
    try {
      await this.settings.commit({ services: remaining }, this.settings.revision);
    } catch (e) {
      // 首页保留删除失败的草稿，可重试或放弃。
    }
    this.removing = false;
  }

  private async move(from: number, to: number): Promise<void> {
    if (this.settings.saving || this.settings.hasDraft) { return; }
    const slots = this.settings.services.slice();
    if (from < 0 || from >= slots.length || to < 0 || to >= slots.length || from === to) {
      return;
    }
    const moved = slots.splice(from, 1)[0];
    slots.splice(to, 0, moved);
    try {
      await this.settings.commit({ services: slots }, this.settings.revision);
    } catch (e) {
    }
  }

  private async run(ids: string[]): Promise<void> {
    if (!this.visible || !this.details || !this.interactive || this.conn.busy || this.conn.modePending || this.state.busy) {
      return;
    }
    if (!this.link.connected) {
      this.getUIContext().getPromptAction().showToast({ message: $r('app.string.dash_check_after_connect') });
      return;
    }
    const generation = ++this.manualGeneration;
    await this.state.run(ids);
    if (generation === this.manualGeneration && this.visible && this.details && this.state.failed) {
      this.getUIContext().getPromptAction().showToast({ message: $r('app.string.dash_probe_failed') });
    }
  }


  @Builder
  SheetHeader() {
    Row({ space: HEADER_GAP }) {
      Column({ space: 1 }) {
        Text($r('app.string.card_services'))
          .fontFamily(this.appStyle.fontFamily)
          .fontSize(20)
          .lineHeight(26)
          .fontWeight(600)
          .fontColor($r('sys.color.font_primary'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text($r('app.string.dash_service_count', this.enabledSlots().length))
          .fontFamily(this.appStyle.fontFamily)
          .fontSize(12.5)
          .lineHeight(17)
          .fontColor($r('sys.color.font_secondary'))
          .maxLines(1)
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
      Button({ type: ButtonType.Circle, buttonStyle: ButtonStyleMode.TEXTUAL, stateEffect: true }) {
        if (this.state.busy) {
          LoadingProgress().width(HEADER_ICON_SIZE).height(HEADER_ICON_SIZE).color(this.appStyle.palette.brand)
            .hitTestBehavior(HitTestMode.None)
        } else {
          AppGlyph({ name: 'sync', iconSize: HEADER_ICON_SIZE, iconColor: $r('sys.color.font_primary') })
        }
      }
      .attributeModifier(HEADER_ACTION)
      .systemMaterial(this.appStyle.headerMaterial())
      .enabled(!this.conn.busy && !this.conn.modePending)
      .accessibilityText(this.state.busy ? $r('app.string.action_cancel') : $r('app.string.dash_check_all'))
      .onClick((): void => {
        if (this.state.busy) {
          this.manualGeneration++;
          this.state.cancel();
        } else {
          this.run(this.enabledIds());
        }
      })
      Button({ type: ButtonType.Capsule, buttonStyle: ButtonStyleMode.TEXTUAL }) {
        Row({ space: 4 }) {
          AppGlyph({ name: 'add', iconSize: 18, iconColor: this.appStyle.palette.brand })
          Text($r('app.string.dash_service_add'))
            .fontFamily(this.appStyle.fontFamily)
            .fontSize(14)
            .fontWeight(500)
            .fontColor(this.appStyle.palette.brand)
            .maxLines(1)
        }
      }
      .id('verga-service-add')
      .height(40)
      .padding({ left: 12, right: 14 })
      .backgroundColor(this.appStyle.palette.brandSoft)
      .enabled(!this.settings.saving && !this.settings.hasDraft)
      .accessibilityText($r('app.string.dash_service_add'))
      .onClick((): void => this.openAdd())
    }
    .width('100%')
    .padding({ left: PAGE_GUTTER, right: PAGE_GUTTER, top: 16, bottom: 8 })
  }

  @Builder
  AddWebsite() {
    WebsiteServiceSheet({
      draft: this.draft,
      busy: this.settings.saving,
      onSave: (): void => { this.saveWebsite(); },
      onClose: (): void => this.closeAdd((): void => { this.adding = false; }),
      onDiscard: (): void => { this.adding = false; }
    })
  }

  @Builder
  RemoveWebsite() {
    Scroll() {
      Column({ space: 16 }) {
        SheetTitleBar({ heading: $r('app.string.dash_service_remove'),
          subheading: $r('app.string.dash_service_remove_confirm', this.removalTarget === undefined ? '' :
            uiResourceText(this.getUIContext(), serviceSlotName(this.removalTarget))),
          closable: !this.settings.saving, onClose: (): void => { this.removing = false; } })
        Row({ space: 10 }) {
          SecondaryButton({ label: $r('app.string.action_cancel'), available: !this.settings.saving,
            onPress: (): void => { this.removing = false; } }).layoutWeight(1)
          PrimaryButton({ label: $r('app.string.action_delete'), danger: true, busy: this.settings.saving,
            onPress: (): void => { this.removeWebsite(); } }).layoutWeight(1)
        }
        .width('100%')
      }
      .padding({ left: PAGE_GUTTER, right: PAGE_GUTTER, top: 24, bottom: 24 })
      .width('100%')
    }
    .width('100%')
  }

  @Builder
  Details() {
    Column({ space: 8 }) {
      this.SheetHeader()
      List({ space: 0, scroller: this.serviceList }) {
        ForEach(this.settings.services, (slot: ServiceSlot): void => {
          ListItem() {
            DashboardServiceRow({
              slotId: slot.id,
              onToggle: (visible: boolean): void => { this.setVisible(slot.id, visible); },
              onRun: (): void => { this.run([slot.id]); },
              onRemove: (): void => {
                this.removalTarget = slot;
                this.removing = true;
              }
            })
          }
        }, (slot: ServiceSlot): string => slot.id)
          .onMove((from: number, to: number): void => { this.move(from, to); })
      }
      .width('100%')
      .padding({ left: PAGE_GUTTER, right: PAGE_GUTTER })
      .layoutWeight(1)
      .scrollBar(BarState.Off)
      .divider({ strokeWidth: 0.5, color: this.appStyle.palette.divider, startMargin: 64, endMargin: 16 })
      .enabled(!this.settings.saving && !this.settings.hasDraft)
      Column()
        .bindSheet($$this.adding, this.AddWebsite, {
          height: SheetSize.FIT_CONTENT, preferType: SheetType.BOTTOM, showClose: false,
          systemMaterial: this.appStyle.sheetMaterial(), scrollSizeMode: ScrollSizeMode.CONTINUOUS,
          keyboardAvoidMode: SheetKeyboardAvoidMode.TRANSLATE_AND_RESIZE,
          onWillDismiss: (action: DismissSheetAction): void => this.closeAdd((): void => action.dismiss())
        })
      Column()
        .bindSheet($$this.removing, this.RemoveWebsite, {
          height: SheetSize.FIT_CONTENT, preferType: SheetType.BOTTOM, showClose: false,
          systemMaterial: this.appStyle.sheetMaterial(),
          onWillDismiss: (action: DismissSheetAction): void => { if (!this.settings.saving) { action.dismiss(); } }
        })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .height('100%')
    .padding({ top: 8, bottom: 24 })
  }

  // 仅首次尚无结果时显示转圈；已有结果后再次刷新保留旧读数，新结果到位原地替换。
  private initialChecking(slot: ServiceSlot): boolean {
    return this.link.connected && this.state.busyIds.includes(slot.id) && this.state.results[slot.id] === undefined;
  }

  private latencyOf(slot: ServiceSlot): number {
    return this.link.connected && !this.initialChecking(slot) ? serviceLatency(this.state.results[slot.id]) : 0;
  }

  private statusWord(slot: ServiceSlot): ResourceStr {
    if (!this.link.connected) { return $r('app.string.dash_svc_untested'); }
    return this.state.failed && this.state.results[slot.id] === undefined ? $r('app.string.dash_svc_failed') :
      serviceShortLabel(this.state.results[slot.id]);
  }

  private dotColor(slot: ServiceSlot): ResourceColor {
    if (!this.link.connected || this.initialChecking(slot)) { return $r('sys.color.font_tertiary'); }
    const result = this.state.results[slot.id];
    if (result?.reachability === 'reachable') { return $r('app.color.status_connected'); }
    return result === undefined && !this.state.failed ? $r('sys.color.font_tertiary') : $r('app.color.warning');
  }

  // 数字延迟 200ms 以内用主色，更慢用告警色；没有延迟时显示状态文字，不可用类用错误色。
  private valueColor(slot: ServiceSlot, latency: number): ResourceColor {
    if (latency > 0) {
      return latency < SLOW_LATENCY_MS ? $r('sys.color.font_primary') : $r('app.color.warning');
    }
    const result = this.state.results[slot.id];
    if (!this.link.connected || result === undefined) { return $r('sys.color.font_tertiary'); }
    return serviceFailed(result) ? $r('app.color.status_error') : $r('app.color.warning');
  }

  /** 首页卡片里的单个服务：品牌图标带状态点，下面是大号延迟。 */
  @Builder
  ServiceCell(slot: ServiceSlot) {
    Column({ space: 8 }) {
      Stack({ alignContent: Alignment.BottomEnd }) {
        Stack() {
          if (isCustomService(slot)) {
            VergaGlyph({ source: serviceIconResource(serviceSlotIcon(slot)), edge: 22, ink: this.appStyle.palette.brand })
          } else if (serviceInfo(slot.id) !== undefined) {
            Image(serviceInfo(slot.id)?.icon)
              .width(22)
              .height(22)
              .objectFit(ImageFit.Contain)
          } else {
            Text(slot.id.slice(0, 1).toUpperCase()).fontFamily(this.appStyle.fontFamily).fontSize(16)
          }
        }
        .width(40)
        .height(40)
        .borderRadius(13)
        .backgroundColor(isCustomService(slot) ? this.appStyle.palette.brandSoft : $r('app.color.service_icon_background'))
        // 用带边框的圆角 Row 代替 Circle.fill，状态切换时颜色可平滑过渡。
        Row()
          .width(13)
          .height(13)
          .borderRadius(6.5)
          .backgroundColor(this.dotColor(slot))
          .border({ width: 2.5, color: this.appStyle.palette.cardBackground })
          .animation({ duration: this.motionEnabled ? 200 : 0, curve: Curve.EaseOut })
          .offset({ x: 3, y: 3 })
      }
      .width(40)
      .height(40)
      .grayscale(this.link.connected ? 0 : 1)
      .opacity(this.link.connected ? 1 : 0.55)
      Row({ space: 1 }) {
        if (this.initialChecking(slot)) {
          LoadingProgress().width(16).height(16).color(this.appStyle.palette.brand)
        } else if (this.latencyOf(slot) > 0) {
          Text(this.latencyOf(slot).toString())
            .fontFamily(this.appStyle.fontFamily)
            .fontSize(this.latencyOf(slot) < SLOW_LATENCY_MS ? 17 : 14)
            .lineHeight(20)
            .height(20)
            .fontWeight(600)
            .fontFeature('"tnum" on')
            .fontColor(this.valueColor(slot, this.latencyOf(slot)))
            .maxLines(1)
          Text('ms')
            .fontFamily(this.appStyle.fontFamily)
            .fontSize(11)
            .lineHeight(20)
            .height(20)
            .fontColor($r('sys.color.font_tertiary'))
        } else {
          Text(this.statusWord(slot))
            .fontFamily(this.appStyle.fontFamily)
            .fontSize(13)
            .lineHeight(20)
            .height(20)
            .fontWeight(500)
            .fontColor(this.valueColor(slot, 0))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
      }
      .height(20)
      .opacity(this.link.connected && this.state.busyIds.includes(slot.id) &&
        this.state.results[slot.id] !== undefined ? 0.55 : 1)
      .constraintSize({ maxWidth: '100%' })
    }
    .width('25%')
    .padding({ left: 2, right: 2 })
    .accessibilityText(uiResourceText(this.getUIContext(), serviceSlotName(slot)))
  }

  build() {
    Column({ space: 14 }) {
      DashboardCardHeader({ title: $r('app.string.card_services'), glyph: 'verified', chevron: true,
        chevronVisible: this.interactive })
      Row() {
        ForEach(this.enabledSlots().slice(0, 4), (slot: ServiceSlot): void => {
          this.ServiceCell(slot)
        }, (slot: ServiceSlot): string => slot.id)
      }
      .width('100%')
      .height(68)
    }
    .alignItems(HorizontalAlign.Start)
    .attributeModifier(DASHBOARD_CARD)
    .backgroundColor(this.appStyle.palette.cardBackground)
    .onClick((): void => { if (this.interactive) { this.details = true; } })
    .bindSheet($$this.details, this.Details, {
      detents: [SheetSize.MEDIUM, SheetSize.LARGE], scrollSizeMode: ScrollSizeMode.CONTINUOUS, preferType: SheetType.BOTTOM,
      systemMaterial: this.appStyle.sheetMaterial(), showClose: false,
      onDisappear: (): void => { this.adding = false; this.removing = false; this.removalTarget = undefined; }
    })
  }
}

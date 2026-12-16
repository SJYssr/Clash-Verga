import { AppearanceState, appAppearance } from '../../components/AppearanceState';
import { common } from '@kit.AbilityKit';
import { connection, Connection } from '../../client/Connection';
import { AppGlyph } from '../../components/AppGlyph';
import { HEADER_ACTION, HEADER_GAP, HEADER_ICON_SIZE, PAGE_GUTTER } from '../../components/Theme';
import { VergaGlyph } from '../../components/VergaGlyph';
import { uiResourceText } from '../../components/ResourceText';
import { dashboardLink, DashboardLink } from './DashboardLink';
import {
  DashboardServiceRow, serviceConnectivityLabel, serviceLatency, serviceShortLabel, serviceStatusInk
} from './DashboardServiceRow';
import { dashboardServiceState, DashboardServiceState } from './DashboardServiceState';
import { dashboardSettings, DashboardSettings } from './DashboardSettings';
import { createCustomService, ServiceSlot, serviceSlotName } from './Services';
import { serviceFavicons } from './ServiceIcons';
import { DashboardServiceIcon } from './DashboardServiceIcon';
import { WebsiteServiceDraft, WebsiteServiceSheet } from './WebsiteServiceSheet';
import { PrimaryButton, SecondaryButton, SheetTitleBar } from '../../components/SheetParts';

// 延迟达到这个值（毫秒）就按偏慢显示。
const SLOW_LATENCY_MS = 200;
const STRIP_HEIGHT = 76;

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
  @Local private firstService: number = 0;
  @Local private capacity: number = 4;
  @Local private inView: boolean = false;
  private windowPending: boolean = false;
  private listBound: boolean = false;
  private readonly serviceList: Scroller = new Scroller();
  private context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
  private manualGeneration: number = 0;

  aboutToAppear(): void {
    this.sync();
  }

  aboutToDisappear(): void {
    this.windowPending = false;
    this.manualGeneration++;
    this.state.suspend();
    serviceFavicons.suspend();
  }

  @Monitor('visible', 'interactive', 'inView', 'details', 'adding', 'removing', 'settings.ready', 'settings.revision',
    'profileId',
    'conn.routeRevision', 'conn.mode', 'conn.modePending', 'conn.sessionMode', 'conn.forward', 'conn.state',
    'link.connected')
  sync(): void {
    this.windowPending = false;
    this.manualGeneration++;
    const route = `${this.profileId}:${this.conn.routeRevision}:${this.conn.mode}:` +
      `${this.conn.sessionMode}:${this.conn.forward}`;
    const ids = this.enabledIds();
    // 未连接时不检测，卡片和抽屉都显示未测。link.connected 为真时连接一定不在切换中，不另看 conn.busy：
    // 断开那一帧还看 busy 会立刻中止进行中的检测，服务格跟着在眼罩那一帧重算。
    const active = this.visible && this.interactive && (this.inView || this.details) && this.link.connected &&
      this.settings.ready && !this.conn.modePending && !this.adding && !this.removing;
    this.firstService = Math.min(this.firstService, Math.max(0, ids.length - this.capacity));
    const targets = this.details ? ids : ids.slice(this.firstService, this.firstService + this.capacity);
    this.state.observe(this.context.filesDir, route, this.link.connected, active, targets, this.settings.services);
    serviceFavicons.observe(this.context.filesDir, this.context.cacheDir, route, this.settings.services, active ? targets : []);
    if (!this.visible) {
      this.details = false;
      this.adding = false;
      this.removing = false;
    }
  }

  // Swiper 在翻页结束时报告索引。上次检测未结束时只记最后一页，避免反复中断、重测重叠的服务。
  @Monitor('firstService', 'capacity')
  onWindowChange(): void {
    if (this.details || !this.visible || !this.inView) { return; }
    this.windowPending = true;
    this.resumeWindow();
  }

  @Monitor('state.busy')
  resumeWindow(): void {
    if (this.windowPending && !this.state.busy && this.visible && this.inView && !this.details) { this.sync(); }
  }

  @Computed
  get enabledSlots(): ServiceSlot[] {
    return this.settings.services.filter((slot: ServiceSlot): boolean => slot.visible);
  }

  private enabledIds(): string[] {
    return this.enabledSlots.map((slot: ServiceSlot): string => slot.id);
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

  private manage(): void {
    if (this.visible && this.interactive && !this.adding && !this.removing) { this.details = true; }
  }

  private openRemove(slot: ServiceSlot): void {
    if (!this.interactive || !this.visible || this.settings.saving || this.settings.hasDraft || this.adding) { return; }
    this.removalTarget = slot;
    this.removing = true;
  }

  private openAdd(): void {
    if (!this.interactive || !this.visible || this.settings.saving || this.settings.hasDraft || this.removing) { return; }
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
      slot = createCustomService(this.draft.url, this.draft.name, this.settings.services);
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
    this.firstService = 0;
    this.adding = false;
    if (this.details && this.visible && this.listBound) { this.serviceList.scrollToIndex(0); }
  }

  private async removeService(): Promise<void> {
    const slot = this.removalTarget;
    if (slot === undefined || this.settings.saving || this.settings.hasDraft) { return; }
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
        Text($r('app.string.dash_service_count', this.enabledSlots.length))
          .fontFamily(this.appStyle.fontFamily)
          .fontSize(12.5)
          .lineHeight(17)
          .fontColor($r('sys.color.font_secondary'))
          .maxLines(1)
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
      Button({ type: ButtonType.Circle, buttonStyle: ButtonStyleMode.TEXTUAL, stateEffect: false }) {
        if (this.state.busy) {
          LoadingProgress().width(HEADER_ICON_SIZE).height(HEADER_ICON_SIZE).color(this.appStyle.palette.brand)
            .hitTestBehavior(HitTestMode.None)
        } else {
          AppGlyph({ name: 'sync', iconSize: HEADER_ICON_SIZE, iconColor: $r('sys.color.font_primary') })
        }
      }
      .attributeModifier(HEADER_ACTION)
      .attributeModifier(this.appStyle.buttonLight())
      .enabled(this.enabledSlots.length > 0 && !this.conn.busy && !this.conn.modePending)
      .accessibilityText(this.state.busy ? $r('app.string.action_cancel') : $r('app.string.dash_check_all'))
      .onClick((): void => {
        if (this.state.busy) {
          this.manualGeneration++;
          this.state.cancel();
        } else {
          this.run(this.enabledIds());
        }
      })
      Button({ type: ButtonType.Circle, buttonStyle: ButtonStyleMode.TEXTUAL, stateEffect: false }) {
        AppGlyph({ name: 'add', iconSize: HEADER_ICON_SIZE, iconColor: this.appStyle.palette.brand })
      }
      .id('verga-service-add')
      .attributeModifier(HEADER_ACTION)
      .attributeModifier(this.appStyle.buttonLight())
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
  RemoveService() {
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
            onPress: (): void => { this.removeService(); } }).layoutWeight(1)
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
      if (this.settings.services.length === 0) {
        Text($r('app.string.dash_service_empty'))
          .fontFamily(this.appStyle.fontFamily)
          .fontSize(14)
          .fontColor($r('sys.color.font_secondary'))
          .margin({ top: 32 })
          .alignSelf(ItemAlign.Center)
      }
      List({ space: 0, scroller: this.serviceList }) {
        ForEach(this.settings.services, (slot: ServiceSlot): void => {
          ListItem() {
            DashboardServiceRow({
              slotId: slot.id,
              onToggle: (visible: boolean): void => { this.setVisible(slot.id, visible); },
              onRun: (): void => { this.run([slot.id]); },
              onRemove: (): void => this.openRemove(slot)
            })
          }
        }, (slot: ServiceSlot): string => slot.id)
          .onMove((from: number, to: number): void => { this.move(from, to); })
      }
      .width('100%')
      .padding({ left: PAGE_GUTTER, right: PAGE_GUTTER })
      .layoutWeight(1)
      .scrollBar(BarState.Off)
      .onAppear((): void => { this.listBound = true; })
      .onDisAppear((): void => { this.listBound = false; })
      .divider({ strokeWidth: 0.5, color: this.appStyle.palette.divider, startMargin: 64, endMargin: 16 })
      .enabled(!this.settings.saving && !this.settings.hasDraft)
      this.Actions()
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .height('100%')
    .padding({ top: 8, bottom: 24 })
  }

  @Builder
  Actions() {
    Stack() {
      Column()
        .bindSheet($$this.adding, this.AddWebsite, {
          height: SheetSize.FIT_CONTENT, preferType: SheetType.BOTTOM, showClose: false,
          systemMaterial: this.appStyle.sheetMaterial(), scrollSizeMode: ScrollSizeMode.CONTINUOUS,
          keyboardAvoidMode: SheetKeyboardAvoidMode.TRANSLATE_AND_RESIZE,
          onWillDismiss: (action: DismissSheetAction): void => this.closeAdd((): void => action.dismiss())
        })
      Column()
        .bindSheet($$this.removing, this.RemoveService, {
          height: SheetSize.FIT_CONTENT, preferType: SheetType.BOTTOM, showClose: false,
          systemMaterial: this.appStyle.sheetMaterial(),
          onWillDismiss: (action: DismissSheetAction): void => { if (!this.settings.saving) { action.dismiss(); } }
        })
    }
    .width(0).height(0)
  }

  @Builder
  Heading() {
    Row({ space: 8 }) {
      Button({ type: ButtonType.Normal }) {
        Row({ space: 5 }) {
          Text($r('app.string.card_services'))
            .fontFamily(this.appStyle.fontFamily).fontSize(16).fontWeight(600).lineHeight(23)
            .fontColor(this.appStyle.isDark ? $r('sys.color.font_primary') : '#191B2E')
            .maxFontScale(1.35).maxLines(1).flexShrink(1).textOverflow({ overflow: TextOverflow.Ellipsis })
          VergaGlyph({ source: $r('app.media.sub_forward'), edge: 16, ink: $r('sys.color.font_tertiary') })
        }
        .width('100%')
      }
      .stateEffect(false).attributeModifier(this.appStyle.buttonLight('inline'))
      .id('verga-services').layoutWeight(1).height(40).padding(0).borderRadius(12)
      .backgroundColor(Color.Transparent).accessibilityText($r('app.string.dash_service_details'))
      .onClick((): void => this.manage())
      Button({ type: ButtonType.Circle }) {
        Stack() {
          VergaGlyph({ source: $r('app.media.verga_plus'), edge: 18, ink: this.appStyle.palette.brand })
        }
        .width(30).height(30).borderRadius(15).backgroundColor(this.appStyle.palette.brandSoft)
      }
      .stateEffect(false).attributeModifier(this.appStyle.buttonLight())
      .id('verga-service-quick-add').width(40).height(40).padding(0).backgroundColor(Color.Transparent)
      .enabled(this.interactive && !this.settings.saving && !this.settings.hasDraft)
      .accessibilityText($r('app.string.dash_service_add')).onClick((): void => this.openAdd())
    }
    .width('100%').height(40).padding({ left: 10, right: 2 })
  }

  @Builder
  Strip() {
    if (this.enabledSlots.length === 0) {
      Text(this.settings.services.length === 0 ? $r('app.string.dash_service_empty') :
        $r('app.string.dash_service_all_off'))
        .fontFamily(this.appStyle.fontFamily).fontSize(14).fontColor($r('sys.color.font_secondary'))
        .textAlign(TextAlign.Center).maxLines(2).width('100%').height(STRIP_HEIGHT)
        .attributeModifier(this.appStyle.buttonLight('inline'))
        .onClick((): void => this.manage())
    } else {
      Swiper() {
        ForEach(this.enabledSlots, (slot: ServiceSlot): void => {
          DashboardServiceTile({
            slotId: slot.id, motion: this.motionEnabled,
            onOpen: (): void => this.manage(),
            onRemove: (): void => this.openRemove(slot)
          })
        }, (slot: ServiceSlot): string => slot.id)
      }
      .width('100%').height(STRIP_HEIGHT).index(this.firstService)
      .displayCount(Math.min(this.capacity, this.enabledSlots.length))
      .nextMargin(this.enabledSlots.length > this.capacity ? 34 : 0, true)
      .loop(false).indicator(false).effectMode(EdgeEffect.None)
      .nestedScroll(SwiperNestedScrollMode.SELF_FIRST)
      .disableSwipe(!this.interactive || this.enabledSlots.length <= this.capacity)
      .duration(this.motionEnabled ? 280 : 0)
      .onSizeChange((_before: SizeOptions, after: SizeOptions): void => {
        const available = Number(after.width);
        if (available > 0) { this.capacity = available < 292 ? 3 : 4; }
      })
      .onChange((index: number): void => {
        this.firstService = Math.max(0, Math.min(index, this.enabledSlots.length - this.capacity));
      })
    }
  }

  build() {
    Stack() {
      Column({ space: 6 }) {
        this.Heading()
        this.Strip()
      }
      .width('100%').padding({ left: 10, right: 10, top: 8, bottom: 14 })
      .borderRadius(26).backgroundColor(this.appStyle.palette.cardBackground)
      .onVisibleAreaChange([0.0], (visible: boolean, ratio: number): void => {
        this.inView = visible && ratio > 0;
      })
      if (!this.details) { this.Actions() }
    }
    .width('100%')
    .bindSheet($$this.details, this.Details, {
      detents: [SheetSize.MEDIUM, SheetSize.LARGE], scrollSizeMode: ScrollSizeMode.CONTINUOUS, preferType: SheetType.BOTTOM,
      systemMaterial: this.appStyle.sheetMaterial(), showClose: false,
      onDisappear: (): void => { this.adding = false; this.removing = false; this.removalTarget = undefined; }
    })
  }
}

@ComponentV2
struct DashboardServiceTile {
  @Param @Require slotId: string;
  @Param motion: boolean = false;
  @Event onOpen: () => void = (): void => {};
  @Event onRemove: () => void = (): void => {};
  @Local private ui: AppearanceState = appAppearance;
  @Local private link: DashboardLink = dashboardLink;
  @Local private settings: DashboardSettings = dashboardSettings;
  @Local private state: DashboardServiceState = dashboardServiceState;

  @Computed
  get title(): ResourceStr {
    const slot = this.settings.services.find((item: ServiceSlot): boolean => item.id === this.slotId);
    return slot === undefined ? this.slotId : serviceSlotName(slot);
  }

  @Computed
  get checking(): boolean {
    return this.link.connected && this.state.busyIds.includes(this.slotId);
  }

  @Computed
  get latency(): number {
    return this.link.connected ? serviceLatency(this.state.results[this.slotId]) : 0;
  }

  private label(full: boolean): ResourceStr {
    if (!this.link.connected) { return $r('app.string.dash_svc_untested'); }
    const result = this.state.results[this.slotId];
    if (result === undefined && this.checking) { return $r('app.string.services_checking'); }
    if (result === undefined && this.state.failed) { return $r('app.string.dash_svc_failed'); }
    return full ? serviceConnectivityLabel(result, false) : serviceShortLabel(result);
  }

  private statusInk(): ResourceColor {
    if (!this.link.connected) { return $r('sys.color.font_secondary'); }
    return serviceStatusInk(this.state.results[this.slotId], this.state.failed && !this.checking);
  }

  @Builder
  Mark() {
    Stack({ alignContent: Alignment.BottomEnd }) {
      DashboardServiceIcon({ slotId: this.slotId, edge: 24, tileSize: 36 })
      Row().width(11).height(11).borderRadius(6)
        .backgroundColor(this.statusInk())
        .border({ width: 2, color: this.ui.palette.cardBackground })
        .animation({ duration: this.motion ? 180 : 0, curve: Curve.EaseOut })
        .offset({ x: 2, y: 1 })
    }
    .width(36).height(36)
    .grayscale(this.link.connected ? 0 : 1).opacity(this.link.connected ? 1 : 0.55)
  }

  @Builder
  Reading() {
    Row({ space: 2 }) {
      if (this.checking && this.state.results[this.slotId] === undefined) {
        LoadingProgress().width(13).height(13).color(this.ui.palette.brand)
      } else if (this.latency > 0) {
        Text($r('app.string.dash_service_reachable', this.latency))
          .fontFamily(this.ui.fontFamily).fontSize(12).lineHeight(16).fontWeight(FontWeight.Medium)
          .fontFeature('"tnum" on').maxFontScale(1.15).maxLines(1)
          .fontColor(this.latency < SLOW_LATENCY_MS ? $r('sys.color.font_secondary') : $r('app.color.warning'))
      } else {
        Text(this.label(false))
          .fontFamily(this.ui.fontFamily).fontSize(12).lineHeight(16).maxFontScale(1.15).maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis }).fontColor(this.statusInk())
      }
    }
    .width('100%').justifyContent(FlexAlign.Center).height(16)
    .opacity(this.checking && this.state.results[this.slotId] !== undefined ? 0.55 : 1)
  }

  build() {
    Button({ type: ButtonType.Normal }) {
      Column() {
        this.Mark()
        Text(this.title).fontFamily(this.ui.fontFamily).fontSize(13).lineHeight(18).height(18)
          .maxFontScale(1.2).fontWeight(FontWeight.Medium).fontColor($r('sys.color.font_primary'))
          .textAlign(TextAlign.Center).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%').margin({ top: 5, bottom: 1 })
        this.Reading()
      }
      .width('100%').padding({ left: 3, right: 3 })
    }
    .stateEffect(false).attributeModifier(this.ui.buttonLight('inline'))
    .height(STRIP_HEIGHT).padding(0).borderRadius(16).backgroundColor(Color.Transparent)
    .accessibilityText(uiResourceText(this.getUIContext(), this.title))
    .accessibilityDescription(uiResourceText(this.getUIContext(), this.label(true)))
    .onClick((): void => this.onOpen())
    .priorityGesture(LongPressGesture({ duration: 450 }).onAction((): void => this.onRemove()))
  }
}

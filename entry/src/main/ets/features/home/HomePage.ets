import { ProfileSummary } from '../../shared/profiles/Summary';
import { VergeImport, VergePage } from './VergeModel';
import { VergeRoutes } from './VergeRoutes';
import { VergeShortcuts } from './VergeShortcuts';
import { AppearanceState, appAppearance } from '../../components/AppearanceState';
import { common } from '@kit.AbilityKit';
import { accessibility } from '@kit.AccessibilityKit';
import { curves, LengthMetrics } from '@kit.ArkUI';
import { TabPage } from '../../components/TabPage';
import { DiagnosticFeedTarget } from '../../client/Diagnostics';
import { DashboardConnections } from './DashboardConnections';
import { DashboardLan } from './DashboardLan';
import { dashboardCardHalf, visibleDashboardCards } from './DashboardLayout';
import { DashboardUsage } from './DashboardUsage';
import { DashboardProfile } from './DashboardProfile';
import { DashboardServices } from './DashboardServices';
import { dashboardSettings, DashboardSettings } from './DashboardSettings';
import { DashboardVpn } from './DashboardVpn';
import { DashboardLiveStatus } from './DashboardLiveStatus';
import { DashboardExit } from './DashboardExit';
import { DashboardHero, HOME_GUTTER } from './DashboardHero';
import { HeroScrollState } from './DashboardParallax';
import { connectionPower, dashboardLink, DashboardLink } from './DashboardLink';
import { DashboardSky } from './DashboardSky';
import { DashboardMiniRate, heroPin } from './DashboardMiniRate';
import { connection, Connection } from '../../client/Connection';
import {
  DASHBOARD_CARD, FLOATING_BAR_INSET, HEADER_ACTION, HEADER_GAP, TAB_HEADER_HEIGHT
} from '../../components/Theme';
import { VergaGlyph } from '../../components/VergaGlyph';

// 首屏视差在滚动 200vp 内完成，再往下只需记住已越过的位置，不再逐帧刷新首屏和天色。
const HERO_SCROLL_LIMIT = 320;
// 卡片之间的横纵间距，设计稿「首页」是 12。
const CARD_GAP = 12;
const PAGE_ID = 'dash_page';
const CONTENT_MAX_WIDTH = 560;
// 卡片面板顶边离标题栏不到这个距离时，速率图已滚出视野，标题旁改显示实时速率。
const HERO_PIN_MARGIN = 152;
// 入场动画总长约 0.9 秒；结束后把各属性的动画参数还原，不影响之后的状态过渡和滚动跟手。
const ENTER_WINDOW = 1300;
const ENTER_SHEET_CURVE = curves.cubicBezierCurve(0.2, 0.8, 0.2, 1);

// 入场只在本次进程首次构建首页时播放，切页签回来走原生页签转场。
let homeEnterPlayed = false;

@ComponentV2
export struct HomePage {
  @Local private appStyle: AppearanceState = appAppearance;
  @Param @Require scroller: Scroller;
  @Param topInset: number = 0;
  @Param profileLoaded: boolean = true;
  @Param profileReady: boolean = false;
  @Param profileId: string = '';
  @Param profileName: string = '';
  @Param profileSummary: ProfileSummary | undefined = undefined;
  @Param scanAvailable: boolean = false;
  @Event onImportSource: (source: VergeImport) => void = (_source: VergeImport): void => {};
  @Event onVergePage: (page: VergePage) => void = (_page: VergePage): void => {};
  @Param profileUpdatable: boolean = true;
  @Param profileSource: string = '';
  @Param profileProxyCount: number = -1;
  @Param profileRuleCount: number = -1;
  @Param routeRevision: string = '';
  @Param usedBytes: number = 0;
  @Param totalBytes: number = 0;
  @Param expireAt: number = 0;
  @Param visible: boolean = false;
  @Event onAddProfile: () => void = () => {};
  @Event onOpenProfiles: () => void = () => {};
  @Event onOpenProfile: () => void = (): void => { this.onOpenProfiles(); };
  @Event onOpenNodes: (group: string) => void = (_group: string): void => {};
  @Event onTestLatency: (group: string) => void = (_group: string): void => {};
  @Param latencyTesting: boolean = false;
  @Param latencyRevision: number = 0;
  @Event onOpenResources: () => void = () => {};
  @Event onOpenDiagnostic: (target: DiagnosticFeedTarget) => void = (_target: DiagnosticFeedTarget): void => {};
  @Local settings: DashboardSettings = dashboardSettings;
  @Local reduceMotion: boolean = true;
  @Local loadingSettings: boolean = false;
  @Local conn: Connection = connection;
  @Local private link: DashboardLink = dashboardLink;
  private readonly heroScroll: HeroScrollState = new HeroScrollState();
  @Local pageWidth: number = 0;
  @Local pageHeight: number = 0;
  @Local entering: boolean = false;
  @Local private sheetShown: boolean = true;
  @Local private heroHeight: number = 0;
  private enterTimer: number = -1;
  private reductionListener: (enabled: boolean) => void = (enabled: boolean): void => {
    this.reduceMotion = enabled;
  };
  private appeared: boolean = false;
  private recoveryShown: boolean = false;
  private context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;

  aboutToAppear(): void {
    this.appeared = true;
    this.reduceMotion = accessibility.isAnimationReduceEnabledSync();
    accessibility.onAnimationReduceStateChange(this.reductionListener);
    if (!homeEnterPlayed) {
      homeEnterPlayed = true;
      this.entering = !this.reduceMotion;
      this.sheetShown = !this.entering;
      if (this.entering) {
        this.enterTimer = setTimeout((): void => {
          this.enterTimer = -1;
          this.entering = false;
        }, ENTER_WINDOW);
      }
    }
    this.link.sync(connectionPower(this.conn));
    this.loadSettings();
  }

  aboutToDisappear(): void {
    this.appeared = false;
    if (this.enterTimer !== -1) {
      clearTimeout(this.enterTimer);
      this.enterTimer = -1;
    }
    heroPin.pinned = false;
    accessibility.offAnimationReduceStateChange(this.reductionListener);
  }

  // 天色和卡片隔帧跟上连接状态（DashboardLink），连接、断开那一帧只重算首屏和连接开关。
  // 首页不可见时没有要保护的帧，直接对齐。
  @Monitor('conn.state', 'conn.coreReady', 'conn.forward', 'conn.vpnCreated', 'conn.tunAttached', 'visible')
  followLink(): void {
    const power = connectionPower(this.conn);
    if (this.visible) {
      this.link.follow(this.getUIContext(), power);
    } else {
      this.link.sync(power);
    }
  }

  @Computed
  get displayedCards(): string[] {
    // 出站模式已放入节点卡。保留磁盘上的布局顺序，避免升级时重复出现。
    return visibleDashboardCards(this.settings.cards).filter((id: string): boolean => id !== 'mode');
  }

  @Monitor('settings.failure')
  settingsFailureChanged(): void {
    if (!this.appeared || !this.visible || this.settings.failure === '') { return; }
    this.getUIContext().getPromptAction().showToast({ message: this.settings.failure === 'conflict' ?
      $r('app.string.dash_save_conflict') : $r('app.string.dash_save_failed') });
  }

  private async loadSettings(): Promise<void> {
    if (this.settings.ready || this.loadingSettings) { return; }
    this.loadingSettings = true;
    try {
      await this.settings.load(this.context);
    } finally {
      this.loadingSettings = false;
    }
  }

  private recoverDraft(): void {
    if (this.recoveryShown) { return; }
    this.recoveryShown = true;
    let choice: 'retry' | 'discard' | undefined = undefined;
    this.getUIContext().showActionSheet({
      title: $r('app.string.profile_unsaved_title'),
      message: this.settings.failure === 'conflict' ? $r('app.string.dash_save_conflict') :
        $r('app.string.profile_unsaved_message'),
      alignment: DialogAlignment.Bottom, systemMaterial: this.appStyle.sheetMaterial(), autoCancel: true,
      sheets: [
        { title: $r('app.string.dash_retry_save'), action: (): void => { choice = 'retry'; } },
        { title: $r('app.string.profile_discard'), action: (): void => { choice = 'discard'; } }
      ],
      confirm: { value: $r('app.string.action_cancel'), defaultFocus: true, action: (): void => {} },
      onWillDismiss: (action: DismissDialogAction): void => action.dismiss(),
      onDidDisappear: (): void => {
        this.recoveryShown = false;
        if (!this.appeared || !this.visible || this.settings.saving) { return; }
        if (choice === 'discard') {
          this.settings.discardDraft();
        } else if (choice === 'retry') {
          this.settings.retryDraft().catch((): void => {});
        }
      }
    });
  }

  @Builder
  Card(id: string) {
    if (id === 'routes') {
      VergeRoutes({ visible: this.visible, interactive: this.visible, profile: this.profileId, name: this.profileName,
        ready: this.profileReady, loaded: this.profileLoaded, summary: this.profileSummary,
        scanAvailable: this.scanAvailable, latencyTesting: this.latencyTesting, latencyRevision: this.latencyRevision,
        onImport: (source: VergeImport): void => this.onImportSource(source),
        onOpenProfiles: (): void => this.onOpenProfiles(),
        onOpenNodes: (group: string): void => this.onOpenNodes(group),
        onTest: (group: string): void => this.onTestLatency(group) })
    } else if (id === 'shortcuts') {
      VergeShortcuts({ interactive: this.visible, open: (page: VergePage): void => this.onVergePage(page) })
    } else if (id === 'exit') {
      DashboardExit({ visible: this.visible, interactive: this.visible,
        motionEnabled: this.visible && !this.reduceMotion })
    } else if (id === 'profile') {
      DashboardProfile({
        visible: this.visible, interactive: this.visible, profileLoaded: this.profileLoaded,
        profileReady: this.profileReady, profileName: this.profileName,
        profileUpdatable: this.profileUpdatable, profileSource: this.profileSource, usedBytes: this.usedBytes,
        totalBytes: this.totalBytes, expireAt: this.expireAt,
        proxyCount: this.profileProxyCount, ruleCount: this.profileRuleCount,
        onAdd: (): void => { this.onAddProfile(); },
        onDetails: (): void => { this.onOpenProfile(); }
      })
    } else if (id === 'vpn') {
      DashboardVpn({ visible: this.visible, interactive: this.visible,
        motionEnabled: this.visible && !this.reduceMotion })
    } else if (id === 'services') {
      DashboardServices({ visible: this.visible, interactive: this.visible,
        motionEnabled: this.visible && !this.reduceMotion, profileId: this.profileId })
    } else if (id === 'connections') {
      DashboardConnections({ visible: this.visible, interactive: this.visible,
        onOpen: (target: DiagnosticFeedTarget): void => { this.onOpenDiagnostic(target); } })
    } else if (id === 'lan') {
      DashboardLan({ visible: this.visible, interactive: this.visible,
        motionEnabled: this.visible && !this.reduceMotion, routeRevision: this.routeRevision })
    } else if (id === 'traffic') {
      DashboardUsage({ visible: this.visible })
    }
  }

  private trackScroll(offset: number): void {
    const pinned = this.heroHeight > 0 && offset > this.heroHeight - HERO_PIN_MARGIN;
    if (pinned !== heroPin.pinned) {
      heroPin.pinned = pinned;
    }
    // 顶部下拉回弹的负偏移要保留，天色靠它跟手；写入独立可观察对象，避免每帧触发 HomePage 重建。
    const next = Math.min(HERO_SCROLL_LIMIT, offset);
    if (next !== this.heroScroll.offset) {
      this.heroScroll.offset = next;
    }
  }

  private sheetMinHeight(): number {
    if (this.pageHeight <= 0) { return 0; }
    return Math.max(0, this.pageHeight - this.topInset - TAB_HEADER_HEIGHT - this.heroHeight);
  }

  private sheetBottomPadding(): number {
    return this.appStyle.floating ? FLOATING_BAR_INSET : 16;
  }

  @Builder
  DashboardContent() {
    Column() {
      DashboardHero({
        visible: this.visible, interactive: this.visible,
        motionEnabled: this.visible && !this.reduceMotion,
        profileLoaded: this.profileLoaded, profileReady: this.profileReady, profileId: this.profileId,
        summary: this.profileSummary, latencyTesting: this.latencyTesting, latencyRevision: this.latencyRevision,
        onOpenNodes: (group: string): void => this.onOpenNodes(group),
        onTestLatency: (group: string): void => this.onTestLatency(group),
        scroll: this.heroScroll, entering: this.entering,
        onImport: (): void => this.onAddProfile(),
        onTraffic: (): void => this.onVergePage('traffic')
      })
        .width('100%')
        .constraintSize({ maxWidth: CONTENT_MAX_WIDTH })
        .padding({ left: HOME_GUTTER, right: HOME_GUTTER })
        .onSizeChange((_previous: SizeOptions, current: SizeOptions): void => {
          const height = Number(current.height);
          if (height > 0) { this.heroHeight = height; }
        })
      Column() {
        this.Cards()
      }
      .width('100%')
      .constraintSize({ minHeight: this.sheetMinHeight() })
      .padding({ left: HOME_GUTTER, right: HOME_GUTTER, top: CARD_GAP, bottom: this.sheetBottomPadding() })
      .opacity(this.sheetShown ? 1 : 0)
      .translate({ y: this.sheetShown ? 0 : 28 })
      .onAppear((): void => {
        if (this.sheetShown) { return; }
        if (this.entering) {
          this.getUIContext().animateTo({ duration: 600, delay: 360, curve: ENTER_SHEET_CURVE }, (): void => {
            this.sheetShown = true;
          });
        } else {
          this.sheetShown = true;
        }
      })
    }
    .width('100%')
  }

  private skeletonHeight(id: string): number {
    if (dashboardCardHalf(id)) { return 138; }
    if (id === 'services') { return 144; }
    if (id === 'exit') { return 138; }
    if (id === 'lan') { return 110; }
    if (id === 'connections') { return 188; }
    return 132;
  }

  @Builder
  SkeletonCard(id: string) {
    Column({ space: 14 }) {
      Row().width(76).height(14).borderRadius(4).backgroundColor(this.appStyle.palette.track)
      Column({ space: 8 }) {
        Row().width('68%').height(18).borderRadius(5).backgroundColor(this.appStyle.palette.track)
        Row().width('48%').height(13).borderRadius(4).backgroundColor(this.appStyle.palette.track)
      }
      .alignItems(HorizontalAlign.Start)
      .width('100%')
    }
    .alignItems(HorizontalAlign.Start)
    .width('100%')
    .height(this.skeletonHeight(id))
    .attributeModifier(DASHBOARD_CARD)
    .backgroundColor(this.appStyle.palette.cardBackground)
    .opacity(0.6)
  }

  @Builder
  Cards() {
    if (this.settings.ready) {
      if (this.settings.hasDraft && !this.settings.saving) {
        Button($r('app.string.dash_retry_save'))
          .stateEffect(false).attributeModifier(this.appStyle.buttonLight())
          .backgroundColor(this.appStyle.palette.brandSoft)
          .fontColor(this.appStyle.palette.brand)
          .margin({ bottom: CARD_GAP })
          .onClick((): void => { this.recoverDraft(); })
      }
      Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.SpaceBetween, alignItems: ItemAlign.Stretch,
        space: { cross: LengthMetrics.vp(CARD_GAP) } }) {
        ForEach(this.displayedCards, (id: string): void => {
          Row() { this.Card(id) }
            .width(dashboardCardHalf(id) ? `calc(50% - ${CARD_GAP / 2}vp)` : '100%')
        }, (id: string): string => id)
      }
      .width('100%')
      .constraintSize({ maxWidth: CONTENT_MAX_WIDTH })
    } else if (this.settings.failure === '') {
      // 首次读取布局配置期间用与真实卡片同版式的骨架占位，避免居中转圈突然撑开。
      Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.SpaceBetween, alignItems: ItemAlign.Stretch,
        space: { cross: LengthMetrics.vp(CARD_GAP) } }) {
        ForEach(this.displayedCards, (id: string): void => {
          Row() { this.SkeletonCard(id) }
            .width(dashboardCardHalf(id) ? `calc(50% - ${CARD_GAP / 2}vp)` : '100%')
        }, (id: string): string => id)
      }
      .width('100%')
      .constraintSize({ maxWidth: CONTENT_MAX_WIDTH })
    } else {
      Column() {
        Row({ space: 8 }) {
          Text($r('app.string.dash_save_failed'))
            .fontFamily(this.appStyle.fontFamily)
            .fontSize(14)
            .lineHeight(20)
            .height(20)
            .fontColor($r('app.color.status_error'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
          Text($r('app.string.dash_retry'))
            .fontFamily(this.appStyle.fontFamily)
            .fontSize(14)
            .lineHeight(20)
            .height(20)
            .fontWeight(600)
            .fontColor(this.appStyle.palette.brand)
            .maxLines(1)
        }
        .width('100%')
      }
      .width('100%')
      .constraintSize({ maxWidth: CONTENT_MAX_WIDTH, minHeight: 72 })
      .justifyContent(FlexAlign.Center)
      .attributeModifier(DASHBOARD_CARD)
      .backgroundColor(this.appStyle.palette.cardBackground)
      .attributeModifier(this.appStyle.buttonLight('inline'))
      .onClick((): void => { this.loadSettings(); })
    }
  }

  @Builder
  HomeTitleBar() {
    Row({ space: HEADER_GAP }) {
      Text() {
        Span('Clash ').fontColor(this.appStyle.isDark ? $r('sys.color.font_primary') : '#191B2E')
        Span('Verga').fontColor(this.appStyle.palette.brand)
      }
      .fontFamily(this.appStyle.fontFamily).letterSpacing(-0.85).fontWeight(FontWeight.Bold)
      .minFontSize(17).maxFontSize(27).lineHeight(36).maxLines(1).flexShrink(1)
      DashboardMiniRate({ motionEnabled: this.visible && !this.reduceMotion })
      Blank().layoutWeight(1)
      DashboardLiveStatus({ visible: this.visible, onOpenResources: (): void => this.onOpenResources() })
      Button({ type: ButtonType.Circle }) {
        VergaGlyph({ source: $r('app.media.verga_activity'), edge: 21,
          ink: this.appStyle.isDark ? $r('sys.color.icon_primary') : '#191B2E' })
      }
      .stateEffect(false).attributeModifier(this.appStyle.buttonLight())
      .attributeModifier(HEADER_ACTION).backgroundColor(this.appStyle.palette.cardBackground)
      .id('verga-activity')
      .accessibilityText($r('app.string.dash_records'))
      .onClick((): void => { this.onOpenDiagnostic('live'); })
    }
    .width('100%').height(TAB_HEADER_HEIGHT)
    .padding({ left: HOME_GUTTER, right: HOME_GUTTER })
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      DashboardSky({ power: this.link.power, contentTop: this.topInset + TAB_HEADER_HEIGHT, skyWidth: this.pageWidth,
        motionEnabled: this.visible && !this.reduceMotion, entering: this.entering, scroll: this.heroScroll })
      TabPage({ customTitle: true, titleContent: (): void => this.HomeTitleBar(),
        topInset: this.topInset, scroller: this.scroller, content: (): void => this.DashboardContent(),
        gutter: 0, contentOwnsBottomInset: true,
        onScrollOffset: (offset: number): void => { this.trackScroll(offset); } })
    }
    .id(PAGE_ID)
    .width('100%')
    .height('100%')
    .onSizeChange((_previous: SizeOptions, current: SizeOptions): void => {
      this.pageWidth = Number(current.width);
      this.pageHeight = Number(current.height);
    })
  }
}

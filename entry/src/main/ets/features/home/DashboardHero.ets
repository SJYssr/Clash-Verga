import { ProfileSummary } from '../../shared/profiles/Summary';
import { savedMainGroup, vergeAction } from './VergeModel';
import { common } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { curves, display } from '@kit.ArkUI';
import { AppearanceState, appAppearance } from '../../components/AppearanceState';
import { VergaGlyph } from '../../components/VergaGlyph';
import { DashboardModeCard } from './DashboardModeCard';
import { DashboardRates } from './DashboardRates';
import { NodeTagChip } from '../../components/NodeTagChip';
import { connection, Connection, ConnectionState } from '../../client/Connection';
import { getMainGroup, GroupSummary } from '../../client/Controller';
import { exitIpProbe, ExitIpProbe } from '../../client/ExitIp';
import { generalSettingsState, GeneralSettingsState } from '../../client/GeneralSettings';
import { getSharedProxyDelay, proxyDelayState, ProxyDelayState, observeProxySelections,
  ProxySelectionChange, readOfflineProxies } from '../../client/Proxies';
import { traffic, Traffic } from '../../client/Traffic';
import { generalTestUrl } from '../../shared/GeneralSettings';
import { MaskPower } from './DashboardHeroColors';
import { connectionPower } from './DashboardLink';
import { PulseDots } from '../../components/PulseDots';
import { DashboardMask } from './DashboardMask';
import { displayNodeText, NodeNameParts, nodeRegionCode, nodeRegionName, splitNodeTag } from '../../components/NodeRegion';
import { LeafBadge } from '../../components/LeafBadge';
import { HeroScrollState, PARALLAX_SHRINK, parallaxProgress, parallaxShift } from './DashboardParallax';
import {
  homeHasPendingCleanup, homeRunActionLabel, homeRunFailureMessage, homeRuntimeAppearsStarted, homeShouldStopRuntime
} from './HomeRunControls';

export const HOME_GUTTER = 20;
// 与 HomePage 的内容区上限一致，首帧按屏宽预估开关宽度，避免 onSizeChange 后二次改高度。
const HERO_CONTENT_MAX_WIDTH = 560;
const LATENCY_PILL_MIN_WIDTH = 73;
const HERO_HEIGHT = 184;
// 入场只动 opacity / transform，第一帧就是真实内容、可以点。
const ENTER_RISE = 12;
// 直连时节点仍可辨认，模式开关保持原对比度。
const DIRECT_OPACITY = 0.60;
const ENTER_MASK_SCALE = 0.92;
const ENTER_CURVE = curves.cubicBezierCurve(0.2, 0.8, 0.2, 1);
const ENTER_MASK_CURVE = curves.cubicBezierCurve(0.22, 1.25, 0.36, 1);

// 本次运行最后一次拿到的主代理组，断开后只保留节点名。
let lastGroup: GroupSummary | undefined = undefined;
let lastProfile: string = '';

function heroUptime(milliseconds: number): string {
  const seconds = Math.max(0, Math.floor(milliseconds / 1000));
  const hours = Math.floor(seconds / 3600);
  if (hours > 999) { return '999:59:59'; }
  const pad = (number: number): string => number.toString().padStart(2, '0');
  return `${pad(hours)}:${pad(Math.floor(seconds / 60) % 60)}:${pad(seconds % 60)}`;
}

/**
 * 首页首屏：节点行、连接开关和实时速率。下方卡片面板从它后面盖上来，
 * 首屏随滚动带视差淡出。只在页面可见时订阅流量和刷新计时。
 */
@ComponentV2
export struct DashboardHero {
  @Local private appStyle: AppearanceState = appAppearance;
  @Param visible: boolean = false;
  @Param interactive: boolean = true;
  @Param motionEnabled: boolean = false;
  @Param profileLoaded: boolean = true;
  @Param profileReady: boolean = false;
  @Param summary: ProfileSummary | undefined = undefined;
  @Event onImport: () => void = (): void => {};
  @Event onTraffic: () => void = (): void => {};
  @Param profileId: string = '';
  @Param scroll: HeroScrollState = new HeroScrollState();
  @Param entering: boolean = false;
  @Param latencyTesting: boolean = false;
  // 测速结束后递增，首屏重读内核里的最新延迟。
  @Param latencyRevision: number = 0;
  @Event onOpenNodes: (group: string) => void = (_group: string): void => {};
  @Event onTestLatency: (group: string) => void = (_group: string): void => {};
  @Local conn: Connection = connection;
  @Local private general: GeneralSettingsState = generalSettingsState;
  @Local private delayState: ProxyDelayState = proxyDelayState;
  @Local stats: Traffic = traffic;
  @Local probe: ExitIpProbe = exitIpProbe;
  @Local group: GroupSummary | undefined = undefined;
  @Local clock: number = Date.now();
  @Local heroWidth: number = 0;
  @Local private shown: boolean = true;
  private timer: number = -1;
  private appeared: boolean = false;
  private detachSelection?: () => void;
  private groupGeneration: number = 0;
  private context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;

  aboutToAppear(): void {
    this.shown = !this.entering;
    this.appeared = true;
    this.detachSelection = observeProxySelections((change: ProxySelectionChange): void => {
      if (change.identity.profile === this.profileId) { this.refreshGroup(); }
    });
    this.heroWidth = this.initialHeroWidth();
    this.sync();
    this.refreshGroup();
  }

  private initialHeroWidth(): number {
    try {
      const screenWidth = this.getUIContext().px2vp(display.getDefaultDisplaySync().width);
      if (screenWidth > HOME_GUTTER * 2) {
        return Math.min(HERO_CONTENT_MAX_WIDTH, screenWidth) - HOME_GUTTER * 2;
      }
    } catch (_error) {
      // 拿不到屏幕宽度时回退到 onSizeChange 回填。
    }
    return 0;
  }

  aboutToDisappear(): void {
    this.appeared = false;
    this.detachSelection?.();
    this.groupGeneration++;
    this.stats.stop('dashboard-hero');
    this.stopTimer();
  }

  @Monitor('visible', 'profileId', 'conn.routeRevision', 'conn.forward', 'conn.mode', 'conn.sessionMode', 'conn.state',
    'conn.intent', 'conn.tunAttached', 'conn.coreReady', 'conn.vpnCreated', 'conn.hostState')
  sync(): void {
    if (!this.appeared) { return; }
    if (this.visible && this.conn.connected) {
      this.stats.start(this.context.filesDir, 'dashboard-hero');
    } else {
      this.stats.stop('dashboard-hero');
    }
    // 仅在宿主已确认非 unknown 且停止转发时清空曲线，避免冷启动首次检查前误清空历史或保活订阅。
    if (this.conn.hostState !== 'unknown' && this.conn.forward === 'stopped' && this.conn.intent === 'stopped') {
      this.stats.reset();
    }
    this.syncClock();
  }

  @Monitor('heroVisible')
  syncClock(): void {
    if (this.appeared && this.heroVisible && this.conn.connected && this.timer === -1) {
      this.clock = Date.now();
      this.timer = setInterval((): void => { this.clock = Date.now(); }, 1000);
    } else if (!this.appeared || !this.heroVisible || !this.conn.connected) {
      this.stopTimer();
    }
  }

  private withSharedDelay(group: GroupSummary | undefined): GroupSummary | undefined {
    if (group === undefined || group.nodeId === '' || group.testUrl === '') {
      return group;
    }
    const shared = getSharedProxyDelay(this.conn.bootId, this.conn.configRevision, group.testUrl, group.nodeId);
    if (shared === undefined || shared === group.delay) {
      return group;
    }
    return {
      group: group.group, node: group.node, nodeId: group.nodeId, testUrl: group.testUrl,
      type: group.type, delay: shared, retired: group.retired, groups: group.groups
    };
  }

  @Monitor('delayState.version')
  syncSharedDelay(): void {
    if (!this.appeared || !this.visible || !this.conn.connected) { return; }
    const next = this.withSharedDelay(this.group);
    if (next !== this.group) {
      lastGroup = next;
      this.group = next;
    }
  }

  @Monitor('visible', 'profileId', 'conn.coreReady', 'conn.routeRevision', 'conn.mode', 'conn.state',
    'latencyRevision', 'conn.bootId', 'general.saved', 'summary', 'conn.configRevision')
  refreshGroup(): void {
    const generation = ++this.groupGeneration;
    if (this.profileId === '' || this.profileId !== lastProfile) {
      lastProfile = this.profileId;
      lastGroup = undefined;
      this.group = undefined;
    }
    if (!this.appeared || !this.visible || this.profileId === '') { return; }
    if (this.group === undefined) { this.group = lastGroup; }
    this.readMainGroup().then((group: GroupSummary | undefined): void => {
      // 直连模式没有可见的组，保留上一次的节点，变淡显示。
      if (generation === this.groupGeneration && this.appeared && !(group === undefined && this.conn.mode === 'direct')) {
        const merged = this.withSharedDelay(group);
        lastGroup = merged;
        this.group = merged;
      }
    }).catch((): void => {});
  }

  private async readMainGroup(): Promise<GroupSummary | undefined> {
    if (this.conn.coreReady) {
      return getMainGroup(this.context.filesDir, generalTestUrl(this.general.saved));
    }
    if (this.summary === undefined) { return undefined; }
    const snapshot = await readOfflineProxies(this.context.filesDir, this.profileId,
      this.summary, this.conn.mode || 'rule', false);
    return savedMainGroup(snapshot);
  }

  private stopTimer(): void {
    if (this.timer !== -1) {
      clearInterval(this.timer);
      this.timer = -1;
    }
  }

  private power(): MaskPower {
    return connectionPower(this.conn);
  }

  private cleanupPending(): boolean {
    return homeHasPendingCleanup(this.conn.forward, this.conn.listenersOpen, this.conn.tunAttached,
      this.conn.vpnCreated, this.conn.hostState);
  }

  private shouldStop(): boolean {
    return homeShouldStopRuntime(this.conn.intent, this.conn.forward, this.conn.listenersOpen, this.conn.tunAttached,
      this.conn.vpnCreated, this.conn.hostState);
  }

  private action(): string {
    return vergeAction(this.profileReady, this.profileLoaded,
      this.conn.state === ConnectionState.Disconnecting, this.conn.busy, this.shouldStop());
  }

  @Computed
  get heroVisible(): boolean {
    return this.visible && parallaxProgress(this.scroll.offset) < 1;
  }

  private canToggle(): boolean {
    return this.heroVisible && this.interactive && this.action() !== 'wait';
  }

  private primaryAction(): void {
    if (!this.canToggle()) { return; }
    if (this.action() === 'import') { this.onImport(); return; }
    this.toggleRun();
  }

  private showError(message: ResourceStr): void {
    if (this.appeared && this.visible) {
      this.getUIContext().getPromptAction().showToast({ message: message, duration: 4000 });
    }
  }

  private async toggleRun(): Promise<void> {
    if (!this.canToggle() || (this.conn.busy && !this.shouldStop())) {
      return;
    }
    const shouldStop = this.shouldStop();
    try {
      if (shouldStop) {
        await this.conn.disconnect(this.context);
      } else {
        hilog.info(0x0A11, 'ArkClashBench', 'vpn_connect_click');
        await this.conn.connect(this.context);
      }
    } catch (e) {
      this.showError(homeRunFailureMessage((e as Error).message, this.cleanupPending(),
        shouldStop ? $r('app.string.dash_vpn_stop_failed') : $r('app.string.dash_vpn_connect_failed')));
    }
  }

  @Monitor('conn.backgroundConnectFailureId')
  onBackgroundConnectFailure(): void {
    if (!this.appeared || !this.visible || this.conn.backgroundConnectFailureId <= 0) {
      return;
    }
    this.showError(homeRunFailureMessage(this.conn.error, this.cleanupPending(),
      $r('app.string.dash_vpn_connect_failed')));
  }

  private statusText(): ResourceStr {
    if (this.conn.hostState === 'unknown' && !this.conn.busy) {
      return $r('app.string.dash_runtime_unknown');
    }
    if (this.cleanupPending() && this.conn.state !== ConnectionState.Disconnecting) {
      return $r('app.string.dash_cleanup_required');
    }
    if (this.conn.forward === 'paused') {
      return $r('app.string.dash_paused');
    }
    if (this.conn.connected) {
      return $r('app.string.status_connected');
    }
    if (this.conn.state === ConnectionState.Disconnecting) {
      return $r('app.string.status_disconnecting');
    }
    if (this.conn.forward === 'preparing' || this.conn.state === ConnectionState.Connecting) {
      return $r('app.string.status_connecting');
    }
    return $r('app.string.status_disconnected');
  }

  private statusColor(): ResourceColor {
    if (this.cleanupPending() || (this.conn.hostState === 'unknown' && !this.conn.busy)) {
      return $r('app.color.warning');
    }
    if (this.conn.connected) {
      return $r('app.color.success_foreground');
    }
    return this.power() === 'busy' ? this.appStyle.palette.brand : $r('sys.color.font_secondary');
  }

  private canRetryStatus(): boolean {
    return this.interactive && (this.cleanupPending() || this.conn.hostState === 'unknown') &&
      this.conn.state !== ConnectionState.Disconnecting;
  }

  private nodeName(): ResourceStr {
    // 列表还在读取或内核刚就绪尚未查到运行配置时，不提前闪成「未添加配置」。
    if (this.profileLoaded && !this.profileReady && !this.conn.busy && !this.conn.coreReady) {
      return $r('app.string.action_add_subscription');
    }
    if (this.group !== undefined && this.group.node !== '') {
      return this.group.node;
    }
    return this.conn.mode === 'direct' ? $r('app.string.mode_direct') : $r('app.string.node_after_connect');
  }

  private nodeKey(): string {
    return this.group?.node ?? '';
  }

  private nodeOpacity(): number {
    return this.conn.mode === 'direct' ? DIRECT_OPACITY : 1;
  }

  private statusDetail(): ResourceStr {
    if (this.conn.connected && this.conn.connectedAt > 0) {
      return heroUptime(this.clock - this.conn.connectedAt);
    }
    if (this.conn.state === ConnectionState.Disconnecting || this.conn.state === ConnectionState.Connecting ||
      this.conn.forward === 'preparing' || this.conn.busy) { return ''; }
    if (this.action() === 'import') { return $r('app.string.verga_waiting'); }
    if (this.action() === 'start' && this.power() === 'off' && !this.cleanupPending() && this.conn.hostState !== 'unknown') {
      return $r('app.string.verga_ready');
    }
    return '';
  }

  private nodeDetail(): ResourceStr {
    if (this.action() === 'import') { return $r('app.string.verge_first_detail'); }
    if (this.group === undefined) { return $r('app.string.verge_selected_node'); }
    const detail = [nodeRegionName(this.group.node), this.group.type]
      .filter((part: string): boolean => part !== '').join(' · ');
    return detail || $r('app.string.verge_selected_node');
  }

  @Computed
  get currentDelay(): number {
    return this.conn.connected && this.conn.mode !== 'direct' && !this.conn.modePending ?
      this.group?.delay ?? 0 : 0;
  }

  private latency(): ResourceStr {
    const delay = this.currentDelay;
    if (delay === -1) { return $r('app.string.proxy_test_timeout'); }
    if (delay === -2) { return $r('app.string.proxy_test_failed'); }
    return delay > 0 ? `${delay}` : '—';
  }

  private openNodes(): void {
    if (this.interactive && this.action() === 'import') { this.onImport(); return; }
    if (this.interactive && this.profileReady && this.conn.mode !== 'direct') {
      this.onOpenNodes(this.group?.group ?? '');
    }
  }

  private testLatency(): void {
    if (!this.interactive || this.latencyTesting || this.conn.mode === 'direct') { return; }
    if (!this.conn.connected || this.group === undefined) {
      this.getUIContext().getPromptAction().showToast({ message: $r('app.string.dash_test_after_connect') });
      return;
    }
    this.onTestLatency(this.group.group);
  }

  // 连接后以实测出口为准；未连接、直连或还没测到时用节点名里的地区。
  private countryCode(): string {
    const measured = this.conn.connected && this.conn.mode !== 'direct' && !this.probe.stale ?
      (this.probe.result?.countryCode ?? '').toUpperCase() : '';
    return measured !== '' ? measured : nodeRegionCode(this.group?.node ?? '');
  }

  private maskWidth(): number {
    return this.heroWidth > 0 ? Math.min(178, this.heroWidth * 0.50) : 168;
  }

  @Builder
  NodeBadge() {
    LeafBadge({ code: this.countryCode(), glyph: this.countryCode() === '' ? 'proxies' : '',
      active: this.conn.connected })
  }

  // 名称拆出倍率前缀；占位文案（Resource）不拆。
  private nodeParts(): NodeNameParts {
    const name = this.nodeName();
    return typeof name === 'string' ? splitNodeTag(name) : { name: '', tag: '', multiplier: 0 };
  }

  private nodeTitle(): ResourceStr {
    const name = this.nodeName();
    if (typeof name !== 'string') { return name; }
    const text = splitNodeTag(name).name;
    return this.countryCode() === nodeRegionCode(text) && this.countryCode() !== '' ?
      text.replace(new RegExp('\\p{Regional_Indicator}{2}', 'gu'), '').trim() || displayNodeText(text) : displayNodeText(text);
  }

  @Builder
  LatencyPill() {
    Button({ type: ButtonType.Capsule }) {
      Row({ space: 6 }) {
        VergaGlyph({ source: $r('app.media.px_gauge'), edge: 16, ink: this.appStyle.palette.brand })
        if (this.latencyTesting) {
          PulseDots({ motionEnabled: this.motionEnabled })
        } else {
          Text() {
            Span(this.latency()).fontSize(14).fontWeight(600)
              .fontColor(this.currentDelay < 0 ? $r('app.color.status_error') : this.ink())
            Span(this.currentDelay > 0 ? ' ms' : '').fontSize(12).fontColor(this.muted())
          }
          .fontFamily(this.appStyle.fontFamily).fontFeature('"tnum" on').maxLines(1)
        }
      }
    }
    .stateEffect(false).attributeModifier(this.appStyle.buttonLight())
    .height(34).constraintSize({ minWidth: LATENCY_PILL_MIN_WIDTH }).padding({ left: 12, right: 12 })
    .backgroundColor(this.appStyle.isDark ? '#8F2C273F' : '#CFFFFFFF')
    .id('verga-latency').accessibilityDescription($r('app.string.dash_latency'))
    .clickEffect(this.motionEnabled ? { level: ClickEffectLevel.LIGHT, scale: 0.95 } : null)
    .onClick((): void => this.testLatency())
    .opacity(this.nodeOpacity())
  }

  private ink(): ResourceColor {
    return this.appStyle.isDark ? $r('sys.color.font_primary') : '#191B2E';
  }

  private muted(): ResourceColor {
    return this.appStyle.isDark ? $r('sys.color.font_secondary') : '#656A81';
  }

  @Builder
  Status() {
    Column() {
      Row({ space: 9 }) {
        Stack() {
          Circle().width(17).height(17).fill(this.statusColor()).opacity(0.15)
          Circle().width(9).height(9).fill(this.statusColor())
        }.width(17).height(17)
        Text(this.statusText()).fontFamily(this.appStyle.fontFamily)
          .fontWeight(FontWeight.Bold).letterSpacing(-0.5).fontColor(this.ink())
          .maxFontSize(32).minFontSize(15).maxLines(this.cleanupPending() || this.conn.hostState === 'unknown' ? 2 : 1).constraintSize({ maxHeight: 50 })
          .textOverflow({ overflow: TextOverflow.Ellipsis }).flexShrink(1)
      }
      .width('100%').constraintSize({ minHeight: 43 })
      .attributeModifier(this.appStyle.buttonLight('inline', this.canRetryStatus()))
      .onClick((): void => { if (this.canRetryStatus()) { this.toggleRun(); } })
      .accessibilityGroup(true)
      Text(this.statusDetail()).fontFamily(this.appStyle.fontFamily).fontSize(this.conn.connected ? 19 : 14)
        .fontWeight(FontWeight.Medium).fontFeature('"tnum" on').fontColor(this.muted())
        .height(26).maxFontScale(1.2).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        .margin({ top: 3, bottom: 16 })
      this.LatencyPill()
    }
    .alignItems(HorizontalAlign.Start).layoutWeight(1).padding({ left: 6 })
    .opacity(this.shown ? 1 : 0).translate({ y: this.shown ? 0 : ENTER_RISE })
    .animation(this.enterMotion(500, 60))
  }

  @Builder
  NodeRow() {
    Button({ type: ButtonType.Normal }) {
      Row({ space: 12 }) {
        this.NodeBadge()
        Column({ space: 3 }) {
          Stack({ alignContent: Alignment.Start }) {
            ForEach([this.nodeKey()], (_key: string): void => {
              Text(this.nodeTitle()).fontFamily(this.appStyle.fontFamily).fontSize(17).lineHeight(24)
                .fontWeight(600).fontColor(this.ink()).maxLines(1).maxFontScale(1.2)
                .textOverflow({ overflow: TextOverflow.Ellipsis }).wordBreak(WordBreak.BREAK_ALL)
                .transition(this.motionEnabled ? TransitionEffect.asymmetric(
                  TransitionEffect.OPACITY.combine(TransitionEffect.translate({ y: 10 })),
                  TransitionEffect.OPACITY.combine(TransitionEffect.translate({ y: -10 })))
                  .animation({ duration: 300, curve: ENTER_CURVE }) : TransitionEffect.IDENTITY)
            }, (key: string): string => key)
          }.width('100%').height(24)
          Row({ space: 6 }) {
            Text(this.nodeDetail()).fontFamily(this.appStyle.fontFamily).fontSize(12.5).lineHeight(18)
              .fontColor(this.muted()).maxLines(1).maxFontScale(1.2).flexShrink(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            if (this.nodeParts().tag !== '') {
              NodeTagChip({ tag: this.nodeParts().tag, multiplier: this.nodeParts().multiplier, vertical: 2 })
            }
          }.width('100%').height(19)
        }.alignItems(HorizontalAlign.Start).layoutWeight(1)
        if (this.action() === 'import' || (this.profileReady && this.conn.mode !== 'direct')) {
          VergaGlyph({ source: $r('app.media.verga_chevron_down'), edge: 18, ink: this.muted() })
        }
      }.width('100%')
    }
    .stateEffect(false).attributeModifier(this.appStyle.buttonLight('inline'))
    .id('verga-node-picker').width('100%').height(68).borderRadius(19)
    .padding({ left: 6, right: 9 }).backgroundColor(Color.Transparent)
    .opacity(this.nodeOpacity()).clickEffect(this.motionEnabled ? { level: ClickEffectLevel.LIGHT, scale: 0.985 } : null)
    .onClick((): void => this.openNodes())
  }

  private enterMotion(duration: number, delay: number, curve: ICurve = ENTER_CURVE): AnimateParam {
    return this.entering && this.motionEnabled ? { duration: duration, delay: delay, curve: curve } : { duration: 0 };
  }

  @Builder
  ConnectionHeader() {
    Row() {
      this.Status()
      Row() {
        DashboardMask({
          power: this.power(),
          failedTrigger: this.conn.connectFailureId,
          motionEnabled: this.heroVisible && this.motionEnabled,
          interactive: this.canToggle(),
          maskWidth: this.maskWidth(),
          label: this.action() === 'import' ? $r('app.string.action_add_subscription') :
            homeRunActionLabel(this.conn.intent, this.conn.forward, this.conn.listenersOpen, this.conn.tunAttached,
            this.conn.vpnCreated, this.conn.hostState),
          onToggle: (): void => { this.primaryAction(); }
        })
      }
      .width(this.maskWidth())
      .id('verga-primary')
      .height(this.maskWidth()).margin({ right: 10 })
      .justifyContent(FlexAlign.Center)
      .opacity(this.shown ? 1 : 0)
      .scale({ x: this.shown ? 1 : ENTER_MASK_SCALE, y: this.shown ? 1 : ENTER_MASK_SCALE })
      .animation(this.enterMotion(700, 120, ENTER_MASK_CURVE))
    }
    .width('100%').height(HERO_HEIGHT)
    .translate({ y: parallaxShift(this.scroll.offset) })
    .scale({ x: 1 - parallaxProgress(this.scroll.offset) * PARALLAX_SHRINK,
      y: 1 - parallaxProgress(this.scroll.offset) * PARALLAX_SHRINK, centerY: 0 })
    .opacity(1 - parallaxProgress(this.scroll.offset))
    .hitTestBehavior(this.heroVisible ? HitTestMode.Default : HitTestMode.None)
    .accessibilityLevel(this.heroVisible ? 'auto' : 'no-hide-descendants')
  }

  build() {
    Column() {
      this.ConnectionHeader()
      DashboardRates({ connected: this.conn.connected, motion: this.motionEnabled,
        active: this.visible,
        onOpen: (): void => { if (this.interactive && this.visible) { this.onTraffic(); } } })
        .opacity(this.shown ? 1 : 0).translate({ y: this.shown ? 0 : ENTER_RISE })
        .animation(this.enterMotion(450, 160))
      Column({ space: 4 }) {
        this.NodeRow()
        DashboardModeCard({ visible: this.visible, interactive: this.interactive, motionEnabled: this.motionEnabled })
      }
      .width('100%').padding({ left: 10, right: 10, top: 4, bottom: 10 })
      .borderRadius(26).backgroundColor(this.appStyle.palette.cardBackground)
      .shadow({ radius: 14, offsetY: 3, color: this.appStyle.isDark ? '#10000000' : '#08583D9F' })
      .margin({ top: 6 }).opacity(this.shown ? 1 : 0).translate({ y: this.shown ? 0 : ENTER_RISE })
      .animation(this.enterMotion(500, 220))
    }
    .width('100%')
    .onAppear((): void => { this.shown = true; })
    .onSizeChange((_previous: SizeOptions, current: SizeOptions): void => { this.heroWidth = Number(current.width); })
  }
}

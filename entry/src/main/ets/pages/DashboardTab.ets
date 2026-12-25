import { VergeImport, VergePage } from '../features/home/VergeModel';
import { qrScanSupported, scanProfileQr } from '../client/ProfileQrScanner';
import { errorString } from '../shared/profiles/Errors';
import { describeError } from '../features/profiles/ProfileErrors';
import { common } from '@kit.AbilityKit';
import { AppearanceState, appAppearance } from '../components/AppearanceState';
import { uiResourceText } from '../components/ResourceText';
import { connection, Connection } from '../client/Connection';
import { generalSettingsState } from '../client/GeneralSettings';
import { exitIpProbe } from '../client/ExitIp';
import { observeProxySelections, ProxySelectionChange, readOnlineProxies } from '../client/Proxies';
import { DashboardRouteProbes } from '../features/home/DashboardRouteProbes';
import { proxyGroupNames } from '../features/proxies/ProxyLogic';
import { proxyNoticeLabel } from '../features/proxies/ProxyNotice';
import { ProxyTestSession } from '../features/proxies/ProxyTests';
import { generalTestUrl } from '../shared/GeneralSettings';
import { NodeSheet } from './NodeSheet';
import { DiagnosticFeedTarget } from '../client/Diagnostics';
import { HomePage } from '../features/home/HomePage';
import { ProfileDetailsSheet } from '../features/profiles/ProfileDetailsSheet';
import { ProfileImportSheet } from '../features/profiles/ProfileImportSheet';
import { ProfileItem, ProfileStore } from '../features/profiles/Profiles';

@ComponentV2
export struct DashboardTab {
  @Local private appStyle: AppearanceState = appAppearance;
  @Param @Require store: ProfileStore;
  @Param @Require scroller: Scroller;
  @Param topInset: number = 0;
  @Param visible: boolean = false;
  @Event onOpenProfiles: () => void = () => {};
  @Event onOpenResources: () => void = () => {};
  @Event onOpenDiagnostic: (target: DiagnosticFeedTarget) => void = (_target: DiagnosticFeedTarget): void => {};
  @Event onRuntimePreview: (profile: string, name: string) => void = (_profile: string, _name: string): void => {};
  @Local conn: Connection = connection;
  @Local detailShown: boolean = false;
  @Local detailItem: ProfileItem | undefined = undefined;
  @Event onVergePage: (page: VergePage) => void = (_page: VergePage): void => {};
  @Local private initialSource: string = '';
  private mounted: boolean = false;
  private picking: boolean = false;
  private pendingSource: string = '';
  private pendingError: string = '';
  private readonly canScan: boolean = qrScanSupported();
  @Local addShown: boolean = false;
  @Local adding: boolean = false;
  @Local nodeShown: boolean = false;
  @Local nodeGroup: string = '';
  @Local latencyTesting: boolean = false;
  @Local latencyRevision: number = 0;
  private latencyGeneration: number = 0;
  private selectionRevision: number = 0;
  private detachSelection?: () => void;
  private probes: DashboardRouteProbes = new DashboardRouteProbes(exitIpProbe,
    (): void => this.cancelLatency(), (): void => { this.testLatency(''); });
  private context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
  // 首屏点延迟只测主代理组当前选中的节点；结果进内核的测速历史，首屏随后重读。
  private latencyTests: ProxyTestSession = new ProxyTestSession((finished: boolean): void => {
    if (finished && this.latencyTesting) {
      this.latencyTesting = false;
      this.latencyRevision++;
    }
  }, (notice: string): void => {
    if (this.visible && this.latencyTesting) {
      this.getUIContext().getPromptAction().showToast({ message: proxyNoticeLabel(notice) });
    }
  });

  aboutToAppear(): void {
    this.mounted = true;
    this.syncProbes();
  }

  private async newProfile(source: VergeImport): Promise<void> {
    if (!this.visible || this.addShown || this.picking || this.adding) { return; }
    if (source === 'link') {
      this.initialSource = '';
      this.addShown = true;
      return;
    }
    this.picking = true;
    try {
      if (source === 'file') {
        const failure = await this.store.importLocal();
        if (this.mounted) { this.pendingError = failure ?? ''; }
      } else {
        const result = await scanProfileQr(this.context);
        if (this.mounted) { this.pendingSource = result ?? ''; }
      }
    } catch (error) {
      if (this.mounted) { this.pendingError = errorString(error as Object); }
    } finally {
      this.picking = false;
      this.showPickerResult();
    }
  }

  // 系统扫码或选文件期间页面可能暂时失去焦点，返回后再展示结果。
  @Monitor('visible')
  showPickerResult(): void {
    if (!this.mounted || !this.visible || this.picking) { return; }
    if (this.pendingSource !== '') {
      this.initialSource = this.pendingSource;
      this.pendingSource = '';
      this.addShown = true;
    }
    if (this.pendingError !== '') {
      const ui = this.getUIContext();
      ui.getPromptAction().showToast({
        message: uiResourceText(ui,
          $r('app.string.import_failed', uiResourceText(ui, describeError(this.pendingError))))
      });
      this.pendingError = '';
    }
  }

  aboutToDisappear(): void {
    this.mounted = false;
    this.syncProbes();
  }

  @Monitor('visible', 'activeProfile', 'conn.state', 'conn.bootId', 'conn.configRevision', 'conn.routeRevision',
    'conn.mode', 'conn.modePending', 'conn.sessionMode', 'conn.coreReady', 'conn.forward', 'conn.tunAttached',
    'conn.vpnCreated', 'conn.hostState', 'conn.intent', 'conn.listenersOpen', 'conn.coreStarting',
    'conn.recovering', 'conn.networkRevision')
  syncProbes(): void {
    const visible = this.mounted && this.visible;
    if (!visible) {
      this.detachSelection?.();
      this.detachSelection = undefined;
      if (this.mounted) { this.nodeShown = false; }
    } else if (this.detachSelection === undefined) {
      this.detachSelection = observeProxySelections((change: ProxySelectionChange): void => {
        const identity = change.identity;
        if (change.result.changed && identity.online && identity.profile === this.activeProfile?.id &&
          identity.bootId === this.conn.bootId && identity.configRevision === this.conn.configRevision) {
          this.selectionRevision++;
          this.syncProbes();
        }
      });
    }
    const routed = this.conn.connected;
    const profile = this.activeProfile?.id ?? '';
    const route = routed ? JSON.stringify([this.conn.bootId, profile, this.conn.configRevision,
      this.conn.routeRevision, this.conn.mode, this.conn.sessionMode, this.selectionRevision]) :
      'direct:' + this.conn.networkRevision;
    const active = visible && !this.conn.modePending && (routed || this.conn.forwardingStopped);
    this.probes.observe(this.context.filesDir, route, routed, active, profile !== '' && this.conn.mode !== 'direct');
  }

  private cancelLatency(): void {
    this.latencyGeneration++;
    this.latencyTests.cancel();
    this.latencyTesting = false;
  }

  private async testLatency(group: string): Promise<void> {
    const profile = this.activeProfile?.id ?? '';
    if (!this.mounted || !this.visible || !this.conn.connected || this.conn.modePending ||
      this.conn.mode === 'direct' || this.latencyTesting || profile === '') { return; }
    const manual = group !== '';
    if (manual) {
      this.probes.manualLatency();
      this.cancelLatency();
    }
    const generation = ++this.latencyGeneration;
    this.latencyTesting = manual;
    try {
      if (!generalSettingsState.loaded) {
        await generalSettingsState.load(this.context);
        if (generation !== this.latencyGeneration) { return; }
      }
      const snapshot = await readOnlineProxies(this.context.filesDir, profile, this.store.summary);
      if (generation !== this.latencyGeneration) { return; }
      if (snapshot.bootId !== this.conn.bootId || snapshot.configRevision !== this.conn.configRevision ||
        snapshot.mode !== this.conn.mode || !this.conn.connected || this.conn.modePending ||
        !this.mounted || !this.visible || profile !== this.activeProfile?.id) {
        this.latencyTesting = false;
        return;
      }
      const target = manual ? group : proxyGroupNames(snapshot)[0] ?? '';
      const selected = snapshot.nodes[target]?.nowId ?? '';
      // 空目标会被测速会话解释成全组测试，自动刷新只允许当前选中的单个节点。
      if (target === '' || selected === '') {
        this.latencyTesting = false;
        return;
      }
      this.latencyTests.start(this.context.filesDir, snapshot, target, '', selected,
        generalTestUrl(generalSettingsState.saved));
      if (!this.latencyTests.running()) {
        this.latencyTesting = false;
      }
    } catch (e) {
      if (generation === this.latencyGeneration) {
        this.latencyTesting = false;
        if (manual && this.mounted && this.visible) {
          this.getUIContext().getPromptAction().showToast({ message: $r('app.string.proxy_test_no_conclusion') });
        }
      }
    }
  }

  @Builder
  Nodes() {
    NodeSheet({ visible: this.visible && this.nodeShown, profileId: this.activeProfile?.id ?? '',
      profileReady: this.store.ready, summary: this.store.summary, initialGroup: this.nodeGroup,
      onClose: (): void => { this.nodeShown = false; } })
  }

  @Computed
  get activeProfile(): ProfileItem | undefined {
    return this.store.active();
  }

  @Builder
  Details() {
    if (this.detailItem !== undefined) {
      ProfileDetailsSheet({ store: this.store, item: this.detailItem, visible: this.visible && this.detailShown,
        runtimePreviewAvailable: true,
        onRuntimePreview: (): void => {
          const item = this.detailItem;
          this.detailShown = false;
          if (item !== undefined) { this.onRuntimePreview(item.id, item.name); }
        } })
    }
  }

  @Builder
  Import() {
    ProfileImportSheet({ store: this.store, initialSource: this.initialSource,
      onDone: (): void => { this.adding = false; this.addShown = false; },
      onBusy: (busy: boolean): void => { this.adding = busy; },
      onClose: (): void => { if (!this.adding) { this.addShown = false; } } })
  }

  build() {
    Column() {
      Column() {
        Column() {
          HomePage({
            scroller: this.scroller, topInset: this.topInset, visible: this.visible,
            profileLoaded: this.store.loaded,
            profileReady: this.store.ready,
            profileId: this.activeProfile?.id ?? '',
            profileProxyCount: this.store.summary?.proxies ?? -1,
            profileRuleCount: this.store.summary?.rules ?? -1,
            profileSource: this.activeProfile?.isSubscription === true ? 'url' :
              (this.activeProfile?.type === 'custom' ? 'custom' : 'local'),
            routeRevision: this.conn.routeRevision,
            onOpenProfile: (): void => {
              this.detailItem = this.activeProfile;
              this.detailShown = this.detailItem !== undefined;
            },
            profileName: this.activeProfile?.name ?? '',
            profileUpdatable: this.activeProfile?.isSubscription ?? false,
            usedBytes: (this.activeProfile?.state.usage?.upload ?? 0) +
              (this.activeProfile?.state.usage?.download ?? 0),
            totalBytes: this.activeProfile?.state.usage?.total ?? 0,
            expireAt: this.activeProfile?.state.usage?.expire ?? 0,
            onAddProfile: (): void => { this.newProfile('link'); },
            profileSummary: this.store.summary, scanAvailable: this.canScan,
            onVergePage: (page: VergePage): void => this.onVergePage(page),
            onImportSource: (source: VergeImport): void => { this.newProfile(source); },
            onOpenProfiles: (): void => this.onOpenProfiles(),
            onOpenNodes: (group: string): void => {
              this.nodeGroup = group;
              this.nodeShown = true;
            },
            latencyTesting: this.latencyTesting,
            latencyRevision: this.latencyRevision,
            onTestLatency: (group: string): void => { this.testLatency(group); },
            onOpenResources: (): void => this.onOpenResources(),
            onOpenDiagnostic: (target: DiagnosticFeedTarget): void => this.onOpenDiagnostic(target)
          })
        }
        .width('100%')
        .height('100%')
        .bindSheet($$this.detailShown, this.Details, {
          title: { title: $r('app.string.profile_details_title') },
          detents: [SheetSize.MEDIUM, SheetSize.LARGE], scrollSizeMode: ScrollSizeMode.CONTINUOUS,
          systemMaterial: this.appStyle.sheetMaterial(), showClose: true,
          onDisappear: (): void => { this.detailItem = undefined; }
        })
      }
      .width('100%')
      .height('100%')
      .bindSheet($$this.nodeShown, this.Nodes, {
        detents: ['76%', SheetSize.LARGE], scrollSizeMode: ScrollSizeMode.CONTINUOUS, preferType: SheetType.BOTTOM,
        systemMaterial: this.appStyle.sheetMaterial(), showClose: false,
        // 抽屉里测过速或换过节点，收起后首屏重读当前节点和延迟。
        onDisappear: (): void => { this.latencyRevision++; }
      })
    }
    .width('100%')
    .height('100%')
    .bindSheet($$this.addShown, this.Import, {
      scrollSizeMode: ScrollSizeMode.CONTINUOUS,
      height: SheetSize.LARGE, systemMaterial: this.appStyle.sheetMaterial(), showClose: false,
      onDisappear: (): void => { this.initialSource = ''; },
      onWillDismiss: (action: DismissSheetAction): void => { if (!this.adding) { action.dismiss(); } }
    })
  }
}

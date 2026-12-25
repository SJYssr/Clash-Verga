import { TabTap } from '../components/TabTap';
import { VergaTab } from '../components/VergaTab';
import { shouldPrepareCore, VergePage } from '../features/home/VergeModel';
import { dashboardSettings } from '../features/home/DashboardSettings';
import { BackupPage } from '../features/backup/BackupPage';
import { applyBackupPreferences } from '../client/BackupPreferences';
import { clearVpnNetworkSettingsCache } from '../client/VpnNetworkSettings';
import { GeneralPage } from '../features/tools/GeneralPage';
import { LogsPage } from '../features/tools/LogsPage';
import { common } from '@kit.AbilityKit';
import { loginComponentManager } from '@kit.AccountKit';
import { accessibility } from '@kit.AccessibilityKit';
import { AppStorageV2 } from '@kit.ArkUI';
import { BusinessError } from '@kit.BasicServicesKit';
import { HdsBarStyle, HdsTabs, HdsTabsBarChangeMode, HdsTabsController, HdsTabsFloatingStyle } from '@kit.UIDesignKit';
import { cloudBackupState, CloudBackupState } from '../client/CloudBackup';
import { connection, Connection } from '../client/Connection';
import { DiagnosticFeedTarget } from '../client/Diagnostics';
import { generalSettingsState } from '../client/GeneralSettings';
import { traffic } from '../client/Traffic';
import { accountLoginErrorLabel } from '../components/AccountLabels';
import { AppearanceState, appAppearance } from '../components/AppearanceState';
import { OfficialLoginPanel } from '../components/OfficialLoginPanel';
import {
  DEFAULT_ROW_EXPAND_PROFILE, ROW_EXPAND_TIMEOUT_MS, RowCornerRadii, RowExpandController, RowExpandLayer,
  RowExpandProfile, RowExpandRect, destinationMask, isRectVisibleInHost, measureRowRect
} from '../components/RowExpandTransition';
import {
  DOCKED_BAR_HEIGHT, FLOATING_BAR_HEIGHT, FLOATING_BAR_MARGIN, TAB_BAR_MATERIAL, TAB_LABEL_SIZE
} from '../components/Theme';
import { ConnectionBar } from '../features/home/ConnectionBar';
import { ProfileItem, ProfileStore } from '../features/profiles/Profiles';
import { ProfilesPage } from '../features/profiles/ProfilesPage';
import {
  PROFILE_CARD_EXPAND_PROFILE, PROFILE_IMPORT_CORNERS, PROFILE_IMPORT_EXPAND_PROFILE,
  PROFILE_OVERVIEW_EXPAND_PROFILE, ProfileRowGhost, ProfileRowOrigin, profileCardCorners
} from '../features/profiles/ProfileRowMeta';
import { ProfileImportSheet } from '../features/profiles/ProfileImportSheet';
import { ProfileInstallInbox } from './ProfileInstallInbox';
import { ProxiesPage, PolicyTarget } from '../features/proxies/ProxiesPage';
import {
  POLICY_CURRENT_CORNERS, POLICY_CURRENT_EXPAND_PROFILE, POLICY_GROUP_EXPAND_PROFILE, PolicyRowGhost,
  PolicyRowOrigin, findPolicyGroup, policyGroupCorners, policyPrimaryGroup
} from '../features/proxies/PolicyRowMeta';
import { PolicyNodesPage } from '../features/proxies/PolicyNodesPage';
import { ProxyBrowser } from '../features/proxies/Proxies';
import { AboutPage } from '../features/tools/AboutPage';
import { ExtensionsPage } from '../features/tools/ExtensionsPage';
import { NetworkPage } from '../features/tools/NetworkPage';
import { RunPage } from '../features/tools/RunPage';
import { SpeedSubscriptionPage } from '../features/tools/SpeedSubscriptionPage';
import { ToolRowGhost, ToolRowOrigin, toolRowCorners } from '../features/tools/ToolRowMeta';
import { ToolRoute } from '../features/tools/ToolRoutes';
import { ToolsPage } from '../features/tools/ToolsPage';
import { toolsSummary } from '../features/tools/ToolsSummary';
import { KernelResourcesPage } from '../features/resources/KernelResourcesPage';
import { ResourcesPage, ResourcesScope } from '../features/resources/ResourcesPage';
import { ConnectionsPage } from '../features/tools/ConnectionsPage';
import { RequestFeed } from '../features/tools/RecordLogic';
import { DnsPage } from '../features/tools/DnsPage';
import { DnsOverridesPage } from '../features/tools/DnsOverridesPage';
import { ProfileImportPage } from '../features/profiles/ProfileImportPage';
import { ProfileOverviewPage } from '../features/profiles/ProfileOverviewPage';
import { ProfileExtensionPage } from '../features/profiles/ProfileExtensionPage';
import { ProfileRuntimePreviewPage } from '../features/profiles/ProfileRuntimePreviewPage';
import { ScriptEditorPage } from '../features/profiles/ScriptEditorPage';
import { LocalProxiesPage } from '../features/profiles/LocalProxiesPage';
import { ScriptsPage } from '../features/profiles/ScriptsPage';
import { AddedRulesPage } from '../features/tools/AddedRulesPage';
import { RuleSetsPage } from '../features/tools/RuleSetsPage';
import { RuleTestPage } from '../features/tools/RuleTestPage';
import { TrafficStatsPage } from '../features/tools/TrafficStatsPage';
import { ProxyFiltersPage } from '../features/tools/ProxyFiltersPage';
import { IconSetPreviewPage, IconSetsPage } from '../features/tools/IconSetsPage';
import { TabGlyph } from '../components/TabGlyph';
import { WindowInsets, windowInsets } from '../components/WindowInsets';
import { DashboardTab } from './DashboardTab';
import { appAccount, HuaweiAccountState } from '../client/HuaweiAccount';
import lazy { syncDesktopWidgets } from './DesktopWidgets';

enum Tab {
  Home,
  Proxies,
  Profiles,
  Tools
}

interface IconSetRouteArgument {
  id: string;
}

interface ScriptRouteArgument { id: string; }

interface ProfilePreviewRouteArgument {
  id: string;
  name: string;
}

interface ConnectionsRouteArgument {
  feed?: RequestFeed;
  query?: string;
}

interface LogsRouteArgument {
  initialView?: string;
}

interface ResourcesRouteArgument {
  scope?: ResourcesScope;
}

interface RuleTestRouteArgument {
  target?: string;
}

type RootOriginKind = 'tool' | 'policy' | 'profile';

interface RootExpandOrigin {
  kind: RootOriginKind;
  tab: Tab;
  route: ToolRoute;
  rowId: string;
  rect: RowExpandRect;
  profile: RowExpandProfile;
  tool?: ToolRowOrigin;
  policy?: PolicyRowOrigin;
  profileOrigin?: ProfileRowOrigin;
}

interface ActiveRootOrigin {
  destId: string;
  origin: RootExpandOrigin;
}

const TRANSITION_HOST_ID = 'main_transition_host';

@Entry
@ComponentV2
struct Index {
  @Local private appStyle: AppearanceState = appAppearance;
  @Local private tabAlpha: number = 1;
  @Local stack: NavPathStack = new NavPathStack();
  @Local tab: number = Tab.Home;
  // 由 HDS 的选择事件启动滑块，页面可见性仍等 onChange 确认，不从触点位置推算页签。
  @Local private tabIndicator: number = Tab.Home;
  private tabTap: TabTap = new TabTap();
  // 滑动转场进行中的目标页签：仅用于提前唤醒代理页加载，不修改绑定给 HdsTabs.index 的 tab 以免打断滑动动画。
  @Local private enteringTab: number = -1;
  @Local foreground: boolean = true;
  @Local private mainVisible: boolean = true;
  @Local profiles: ProfileStore = new ProfileStore();
  @Local private installInbox: ProfileInstallInbox = AppStorageV2.connect(ProfileInstallInbox,
    () => new ProfileInstallInbox())!;
  @Local private installSource: string = '';
  @Local private installShown: boolean = false;
  @Local private installingProfile: boolean = false;
  @Local proxySearching: boolean = false;
  @Local private proxyBrowser: ProxyBrowser = new ProxyBrowser();
  @Local closeProxySearchSignal: number = 0;
  @Local toolsSearching: boolean = false;
  @Local closeToolsSearchSignal: number = 0;
  @Local conn: Connection = connection;
  @Local insets: WindowInsets = windowInsets();
  @Local miniBarExpanded: boolean = false;
  @Local reduceMotion: boolean = true;
  @Local private rowTransition: RowExpandController = new RowExpandController();
  @Local private ghostOrigin: RootExpandOrigin | undefined = undefined;
  @Local private account: HuaweiAccountState = appAccount;
  @Local private cloud: CloudBackupState = cloudBackupState;
  @Local private loginPanelOpen: boolean = false;
  private firstLaunchHandled: boolean = false;
  private firstLaunchPermTimer: number = -1;
  private firstLaunchWaitResolve?: () => void;
  private pendingOrigin: RootExpandOrigin | undefined = undefined;
  private activeRootOrigin: ActiveRootOrigin | undefined = undefined;
  private popTransitionArmed: boolean = false;
  private navBarCleanupTimer: number = -1;
  private reductionListener: (enabled: boolean) => void = (enabled: boolean): void => {
    this.reduceMotion = enabled;
    this.appStyle.reduceButtonMotion = enabled;
    if (enabled) {
      if (this.tabAlpha !== 1) {
        this.getUIContext().animateTo({ duration: 0 }, () => { this.tabAlpha = 1; });
      }
      this.clearNavBarCleanup();
      this.popTransitionArmed = false;
      this.pendingOrigin = undefined;
      this.rowTransition.cancelImmediately();
      this.ghostOrigin = undefined;
    }
  };
  private tabs: HdsTabsController = new HdsTabsController();
  // 每个页签一个 Scroller，绑定给 HdsTabs：首页之外的页面滚动时页签栏收起、连接条展开。
  private scrollers: Scroller[] = [new Scroller(), new ListScroller(), new ListScroller(), new Scroller()];
  private context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
  private warmRequested: boolean = false;
  private proxiesPreloaded: boolean = false;
  private proxiesPreloadTimer: number = -1;

  aboutToAppear(): void {
    this.reduceMotion = accessibility.isAnimationReduceEnabledSync();
    this.appStyle.reduceButtonMotion = this.reduceMotion;
    accessibility.onAnimationReduceStateChange(this.reductionListener);
    this.profiles.load(this.context);
    this.conn.restore(this.context);
    applyBackupPreferences(this.context).then((changed: boolean): void => {
      if (changed) { this.reloadAfterRestore(); }
    }).catch((): void => {});
    this.conn.setDiagnosticsReceiverMounted(true);
    this.syncProfiles();
    // 加载账号与云备份状态；首次启动依次拉起 Account Kit 官方登录卡片弹窗与系统通知、相机权限申请弹窗。
    this.cloud.refresh(this.context).catch((): void => {});
    this.account.load(this.context).then((): void => {
      if (!this.account.onboardingDone && !this.installShown && this.installInbox.pending === '') {
        this.startFirstLaunchOfficialFlow();
      }
    }).catch((): void => {});
    this.scrollers.forEach((scroller: Scroller, index: number) => this.tabs.bindScroller(index, scroller));
  }

  aboutToDisappear(): void {
    this.cancelProxiesPreload();
    this.cancelFirstLaunchPermTimer();
    this.clearNavBarCleanup();
    this.popTransitionArmed = false;
    this.rowTransition.cancelImmediately();
    this.pendingOrigin = undefined;
    this.activeRootOrigin = undefined;
    this.ghostOrigin = undefined;
    this.conn.setDiagnosticsReceiverMounted(false);
    this.foreground = false;
    accessibility.offAnimationReduceStateChange(this.reductionListener);
    this.scrollers.forEach((scroller: Scroller) => this.tabs.unbindScroller(scroller));
    traffic.stop('shell');
    this.conn.observe(this.context, false);
    this.profiles.setForeground(false);
    this.installInbox.finish();
  }

  @Monitor('installInbox.pending', 'foreground', 'profiles.loaded', 'profiles.loadError', 'loginPanelOpen')
  showPendingInstall(): void {
    if (!this.foreground || !this.profiles.loaded || this.profiles.loadError !== '' || this.installSource !== '' ||
      this.loginPanelOpen || this.installInbox.pending === '') { return; }
    this.installSource = this.installInbox.take();
    this.installShown = true;
  }

  private finishInstall(): void {
    this.installSource = '';
    this.installInbox.finish();
    this.showPendingInstall();
  }

  // 配置的更新由谁负责、要不要订阅 VPN 进程的推送，取决于连接状态和应用是否在前台（ADR-0009）。
  // @Monitor 不在初始化时触发，aboutToAppear 里先按缓存的状态调一次。
  @Monitor('conn.state', 'conn.hostState', 'conn.coreReady', 'foreground', 'profiles.loaded', 'profiles.loadError')
  syncProfiles(): void {
    this.conn.observe(this.context, this.foreground);
    if (!this.profiles.loaded) {
      return;
    }
    this.profiles.setCoreReady(this.conn.coreReady, this.conn.offlineWritable);
    // 交接：正在连接、正在断开时界面不发起新的更新。
    this.profiles.setForeground(this.foreground && !this.conn.busy);
    // 用户点连接、手动启动内核或提前开启自动连接后，才允许启动 VPN 扩展。
    if (shouldPrepareCore(this.foreground, this.profiles.loadError === '', this.warmRequested,
      this.conn.autoConnect, this.profiles.active() !== undefined)) {
      this.warmRequested = true;
      this.conn.ensureReady(this.context, true).catch((): void => {});
    }
  }

  private reloadAfterRestore(): void {
    clearVpnNetworkSettingsCache();
    this.profiles.reloadAfterRestore();
    dashboardSettings.refresh(this.context).catch((): void => {});
    generalSettingsState.load(this.context).catch((): void => {});
    toolsSummary.refresh(this.context).catch((): void => {});
    this.conn.restore(this.context);
    this.appStyle.load(this.context).catch((): void => {});
  }

  private backupChanged(): void {
    this.reloadAfterRestore();
  }

  @Monitor('account.restoreEpoch')
  onAccountRestored(): void {
    if (this.account.restoreEpoch <= 0) {
      return;
    }
    this.reloadAfterRestore();
    if (this.foreground) {
      const count = this.account.restoredProfilesCount;
      this.getUIContext().getPromptAction().showToast({
        message: count > 0 ?
          $r('app.string.account_sync_restored_count', count) : $r('app.string.account_sync_restored')
      });
    }
  }

  @Monitor('profiles.localMutationEpoch')
  onProfilesMutated(): void {
    if (this.profiles.localMutationEpoch > 0) {
      this.account.scheduleAutoSync(this.context);
    }
  }

  private cancelFirstLaunchPermTimer(): void {
    if (this.firstLaunchPermTimer !== -1) {
      clearTimeout(this.firstLaunchPermTimer);
      this.firstLaunchPermTimer = -1;
    }
    const resolve = this.firstLaunchWaitResolve;
    this.firstLaunchWaitResolve = undefined;
    if (resolve !== undefined) {
      resolve();
    }
  }

  private waitFirstLaunchStep(delayMs: number): Promise<void> {
    this.cancelFirstLaunchPermTimer();
    return new Promise<void>((resolve: () => void): void => {
      this.firstLaunchWaitResolve = resolve;
      this.firstLaunchPermTimer = setTimeout((): void => {
        this.firstLaunchPermTimer = -1;
        this.firstLaunchWaitResolve = undefined;
        resolve();
      }, delayMs);
    });
  }

  /** 首次启动官方流程：先展示 Account Kit 官方 LoginPanel 卡片弹窗，再依次拉起系统通知与相机权限申请弹窗。 */
  private startFirstLaunchOfficialFlow(): void {
    if (this.account.onboardingDone || this.firstLaunchHandled) {
      return;
    }
    if (canIUse('SystemCapability.AuthenticationServices.HuaweiID.UIComponent')) {
      this.loginPanelOpen = true;
      return;
    }
    // 设备缺少 UIComponent 能力时直接走官方 AuthorizationWithHuaweiIDRequest，结束后继续申请权限。
    this.account.login(this.context).catch((): boolean => false).finally((): void => {
      this.scheduleFirstLaunchPermission();
    });
  }

  /** 等登录/授权半模态退场且窗口焦点稳定后，再依次拉起系统官方通知与相机权限弹窗，避免双弹窗焦点冲突导致闪退。 */
  private scheduleFirstLaunchPermission(): void {
    if (this.firstLaunchHandled) {
      return;
    }
    this.firstLaunchHandled = true;
    this.cancelFirstLaunchPermTimer();
    this.firstLaunchPermTimer = setTimeout((): void => {
      this.firstLaunchPermTimer = -1;
      if (!this.foreground) {
        this.account.completeOnboarding(this.context).catch((): void => {});
        return;
      }
      this.runFirstLaunchPermissions().catch((): void => {});
    }, 350);
  }

  private async runFirstLaunchPermissions(): Promise<void> {
    try {
      await this.account.requestNotificationPermission(this.context, false).catch((): boolean => false);
      if (!this.foreground) {
        return;
      }
      // 等待通知系统弹窗退场且窗口重新获焦，再拉起相机权限官方弹窗，避免焦点交错触发 12100009。
      await this.waitFirstLaunchStep(250);
      if (!this.foreground) {
        return;
      }
      await this.account.requestCameraPermission(this.context, false).catch((): boolean => false);
    } finally {
      this.account.completeOnboarding(this.context).catch((): void => {});
    }
  }

  private handleLoginPanelCredential(credential: loginComponentManager.HuaweiIDCredential): void {
    this.loginPanelOpen = false;
    this.account.completeButtonLogin(this.context, credential).then((ok: boolean): void => {
      if (!ok && this.account.loginError !== '' && this.account.loginError !== 'cancel') {
        this.getUIContext().getPromptAction().showToast({ message: accountLoginErrorLabel(this.account.loginError) });
      }
    }).catch((): void => {
      this.getUIContext().getPromptAction().showToast({ message: $r('app.string.account_login_err_general') });
    }).finally((): void => {
      this.scheduleFirstLaunchPermission();
    });
  }

  private handleLoginPanelError(error: BusinessError): void {
    const key = this.account.handleButtonLoginError(error);
    if (key !== 'cancel') {
      this.getUIContext().getPromptAction().showToast({ message: accountLoginErrorLabel(key) });
    }
  }

  private handleLoginPanelDismiss(): void {
    this.loginPanelOpen = false;
    this.scheduleFirstLaunchPermission();
  }

  private activeProfile(): ProfileItem | undefined {
    return this.profiles.active();
  }

  private proxyProfileResolving(): boolean {
    if (!this.profiles.loaded) {
      return true;
    }
    return this.profiles.coreReady && this.profiles.running === '' &&
      this.profiles.current !== '' && this.profiles.applyError === '';
  }

  private cancelProxiesPreload(): void {
    if (this.proxiesPreloadTimer !== -1) {
      clearTimeout(this.proxiesPreloadTimer);
      this.proxiesPreloadTimer = -1;
    }
  }

  // 首屏就绪后延后挂载代理页签，让 ProxyBrowser 能在用户选完配置时后台预热，不影响冷启动耗时。
  private scheduleProxiesPreload(): void {
    if (this.proxiesPreloaded || this.proxiesPreloadTimer !== -1 || this.tab === Tab.Proxies) {
      return;
    }
    this.proxiesPreloadTimer = setTimeout((): void => {
      this.proxiesPreloadTimer = -1;
      if (!this.foreground || this.proxiesPreloaded) {
        return;
      }
      this.proxiesPreloaded = true;
      this.tabs.preloadItems([Tab.Proxies]).catch((): void => {
        this.proxiesPreloaded = false;
      });
    }, 350);
  }

  @Monitor('conn.state', 'conn.hostState', 'conn.configRevision', 'conn.forward', 'profiles.current')
  updateDesktopForms(): void {
    syncDesktopWidgets(this.context);
  }


  // 流量推送只在有人看的时候订阅：主页可见且连接条展开着。
  @Monitor('tab', 'foreground', 'mainVisible', 'miniBarExpanded', 'conn.state')
  syncTraffic(): void {
    const watching = this.foreground && this.mainVisible && this.miniBarExpanded;
    if (watching && this.conn.connected) {
      traffic.start(this.context.filesDir, 'shell');
    } else {
      traffic.stop('shell');
    }
  }

  onPageShow(): void {
    this.foreground = true;
    this.scheduleProxiesPreload();
    this.account.foreground(this.context);
  }

  onPageHide(): void {
    this.cancelProxiesPreload();
    this.enteringTab = -1;
    this.warmRequested = false;
    this.foreground = false;
  }

  onBackPress(): boolean {
    if (this.tab === Tab.Proxies && this.proxySearching) {
      ++this.closeProxySearchSignal;
      return true;
    }
    if (this.tab === Tab.Tools && this.toolsSearching) {
      ++this.closeToolsSearchSignal;
      return true;
    }
    return false;
  }

  // 往下看内容时展开连接条、收起页签栏，往回滚时恢复。滚动不会自动触发，要应用自己调控制器。
  private onScrollDirection(down: boolean): void {
    if (this.appStyle.floating && down !== this.miniBarExpanded) {
      this.tabs.applyMiniBarStyle(down ? HdsBarStyle.EXPAND : HdsBarStyle.COLLAPSE);
    }
  }

  private topInset(): number {
    return this.getUIContext().px2vp(this.insets.top);
  }

  private floatingStyle(): HdsTabsFloatingStyle | undefined {
    if (!this.appStyle.floating) { return undefined; }
    return {
      barBottomMargin: FLOATING_BAR_MARGIN,
      adaptToHandedness: true,
      lightColor: this.appStyle.palette.tabLight,
      systemMaterialEffect: TAB_BAR_MATERIAL,
      // 设置里关掉连接按钮就不放迷你栏，只剩页签。
      miniBar: this.appStyle.runButton ? {
        miniBarBuilder: () => this.MiniBar(),
        onBarStyleChange: (miniBarStyle: HdsBarStyle, _tabBarStyle: HdsBarStyle, _miniBarWidth: number,
          _tabBarWidth: number, _mode: HdsTabsBarChangeMode) => {
          this.miniBarExpanded = this.appStyle.floating && miniBarStyle === HdsBarStyle.EXPAND;
        }
      } : undefined
    };
  }

  private switchTab(index: number): void {
    this.tabIndicator = index;
    if (index === this.tab) { return; }
    if (this.appStyle.motion === 'fade' && !this.reduceMotion) {
      const ui = this.getUIContext();
      ui.animateTo({ duration: 0 }, () => { this.tabAlpha = 0; this.tab = index; });
      ui.animateTo({ duration: 220, curve: Curve.EaseOut }, () => { this.tabAlpha = 1; });
    } else {
      this.tab = index;
    }
    if (index === Tab.Proxies) {
      this.proxiesPreloaded = true;
      this.cancelProxiesPreload();
    }
    if (index !== Tab.Tools && this.toolsSearching) { ++this.closeToolsSearchSignal; }
    this.onScrollDirection(false);
  }

  @Monitor('appStyle.floating')
  resetMiniBar(): void {
    this.miniBarExpanded = false;
  }

  private clearNavBarCleanup(): void {
    if (this.navBarCleanupTimer >= 0) {
      clearTimeout(this.navBarCleanupTimer);
      this.navBarCleanupTimer = -1;
    }
  }

  private scheduleNavBarCleanup(): void {
    this.clearNavBarCleanup();
    this.navBarCleanupTimer = setTimeout((): void => {
      this.navBarCleanupTimer = -1;
      if (this.mainVisible && !this.rowTransition.active && !this.popTransitionArmed && this.stack.size() === 0) {
        this.activeRootOrigin = undefined;
        this.pendingOrigin = undefined;
        destinationMask.clear();
      }
    }, 48);
  }

  private armRootTransition(origin: RootExpandOrigin | undefined): void {
    this.clearNavBarCleanup();
    this.popTransitionArmed = false;
    if (origin !== undefined && !this.reduceMotion && this.tab === origin.tab && this.stack.size() === 0) {
      this.pendingOrigin = origin;
      destinationMask.pendingHiddenRoute = origin.route;
    } else {
      this.pendingOrigin = undefined;
      destinationMask.pendingHiddenRoute = '';
    }
  }

  private openPolicyRoute(target: PolicyTarget, origin?: PolicyRowOrigin): void {
    if (!this.mainVisible || this.stack.size() !== 0) {
      return;
    }
    if (origin !== undefined && this.rowTransition.active) {
      return;
    }
    const rootOrigin: RootExpandOrigin | undefined = origin === undefined ? undefined : {
      kind: 'policy',
      tab: Tab.Proxies,
      route: ToolRoute.PolicyNodes,
      rowId: origin.rowId,
      rect: origin.rect,
      profile: origin.kind === 'group' ? POLICY_GROUP_EXPAND_PROFILE : POLICY_CURRENT_EXPAND_PROFILE,
      policy: origin
    };
    this.armRootTransition(rootOrigin);
    this.stack.pushPath({ name: ToolRoute.PolicyNodes, param: target });
  }

  private openProfileImport(source: string, origin?: ProfileRowOrigin): void {
    if (origin !== undefined && this.rowTransition.active) {
      return;
    }
    const rootOrigin: RootExpandOrigin | undefined = origin === undefined ? undefined : {
      kind: 'profile',
      tab: Tab.Profiles,
      route: ToolRoute.ProfileImport,
      rowId: origin.rowId,
      rect: origin.rect,
      profile: PROFILE_IMPORT_EXPAND_PROFILE,
      profileOrigin: origin
    };
    this.armRootTransition(rootOrigin);
    this.stack.pushPath({ name: ToolRoute.ProfileImport, param: source });
  }

  private openProfileOverview(id: string, origin?: ProfileRowOrigin): void {
    if (origin !== undefined && this.rowTransition.active) {
      return;
    }
    const rootOrigin: RootExpandOrigin | undefined = origin === undefined ? undefined : {
      kind: 'profile',
      tab: Tab.Profiles,
      route: ToolRoute.ProfileOverview,
      rowId: origin.rowId,
      rect: origin.rect,
      profile: PROFILE_OVERVIEW_EXPAND_PROFILE,
      profileOrigin: origin
    };
    this.armRootTransition(rootOrigin);
    this.stack.pushPath({ name: ToolRoute.ProfileOverview, param: id });
  }

  private openProfileExtension(profile: string, origin?: ProfileRowOrigin): void {
    if (origin !== undefined && this.rowTransition.active) {
      return;
    }
    const rootOrigin: RootExpandOrigin | undefined = origin === undefined ? undefined : {
      kind: 'profile',
      tab: Tab.Profiles,
      route: ToolRoute.ProfileExtension,
      rowId: origin.rowId,
      rect: origin.rect,
      profile: PROFILE_CARD_EXPAND_PROFILE,
      profileOrigin: origin
    };
    this.armRootTransition(rootOrigin);
    const argumentsForPage: ScriptRouteArgument = { id: profile };
    this.stack.pushPath({ name: ToolRoute.ProfileExtension, param: argumentsForPage });
  }

  private openProfileRuntimePreview(profile: string, name: string, origin?: ProfileRowOrigin): void {
    if (origin !== undefined && this.rowTransition.active) {
      return;
    }
    const rootOrigin: RootExpandOrigin | undefined = origin === undefined ? undefined : {
      kind: 'profile',
      tab: Tab.Profiles,
      route: ToolRoute.ProfileRuntimePreview,
      rowId: origin.rowId,
      rect: origin.rect,
      profile: PROFILE_CARD_EXPAND_PROFILE,
      profileOrigin: origin
    };
    this.armRootTransition(rootOrigin);
    const argumentsForPage: ProfilePreviewRouteArgument = { id: profile, name: name };
    this.stack.pushPath({ name: ToolRoute.ProfileRuntimePreview, param: argumentsForPage });
  }

  private openScriptEditor(id: string): void {
    const argumentsForPage: ScriptRouteArgument = { id: id };
    this.stack.pushPath({ name: ToolRoute.ScriptEditor, param: argumentsForPage });
  }

  private openIconSet(id: string): void {
    const argument: IconSetRouteArgument = { id: id };
    this.stack.pushPath({ name: ToolRoute.IconSetPreview, param: argument });
  }

  private openDiagnostic(target: DiagnosticFeedTarget, query: string = ''): void {
    if (target === 'dns') {
      this.stack.pushPath({ name: ToolRoute.Dns });
      return;
    }
    const argument: ConnectionsRouteArgument = { feed: target, query: query };
    this.stack.pushPath({ name: target === 'recent' ? ToolRoute.Requests : ToolRoute.Connections, param: argument });
  }

  private openAddRuleForTarget(target: string): void {
    const argument: RuleTestRouteArgument = { target: target };
    this.stack.pushPath({ name: ToolRoute.AddedRules, param: argument });
  }

  private openRuleTestForTarget(target: string): void {
    const argument: RuleTestRouteArgument = { target: target };
    this.stack.pushPath({ name: ToolRoute.RuleTest, param: argument });
  }

  private openVergePage(page: VergePage): void {
    switch (page) {
      case 'connections': this.openDiagnostic('live'); break;
      case 'rules': this.openToolRoute(ToolRoute.AddedRules); break;
      case 'logs':
        if (generalSettingsState.saved.captureLogs) {
          this.openToolRoute(ToolRoute.Logs);
        } else {
          const argument: LogsRouteArgument = { initialView: 'events' };
          this.stack.pushPath({ name: ToolRoute.Logs, param: argument });
        }
        break;
      case 'test': this.openToolRoute(ToolRoute.RuleTest); break;
      case 'traffic': this.openToolRoute(ToolRoute.TrafficStats); break;
      case 'profile': this.tabs.changeIndex(Tab.Profiles); break;
      case 'proxies': this.tabs.changeIndex(Tab.Proxies); break;
    }
  }

  private openToolRoute(route: ToolRoute, origin?: ToolRowOrigin): void {
    if (origin !== undefined && this.rowTransition.active) {
      return;
    }
    const rootOrigin: RootExpandOrigin | undefined = origin === undefined ? undefined : {
      kind: 'tool',
      tab: Tab.Tools,
      route: route,
      rowId: origin.rowId,
      rect: origin.rect,
      profile: DEFAULT_ROW_EXPAND_PROFILE,
      tool: origin
    };
    this.armRootTransition(rootOrigin);
    if (route === ToolRoute.Connections) {
      this.openDiagnostic('live');
      return;
    }
    if (route === ToolRoute.Requests) {
      this.openDiagnostic('recent');
      return;
    }
    this.stack.pushPath({ name: route });
  }

  private resolveLiveOrFallbackRect(rowId: string, savedRect: RowExpandRect, corners: RowCornerRadii,
    allowFallback: boolean): RowExpandRect | undefined {
    const ui = this.getUIContext();
    const fresh = measureRowRect(ui, rowId, TRANSITION_HOST_ID, corners);
    if (fresh !== undefined && isRectVisibleInHost(fresh)) {
      return fresh;
    }
    // 返回首帧 NavBar 仍处隐藏/偏移态或尚未完成重排时，getRectangleById 可能返回离屏坐标；
    // 此时若允许回退则沿用进入时采样的位置，待淡出阶段结束后再由 refreshRect 采样实时位置。
    if (!allowFallback) {
      return undefined;
    }
    // 返回首帧 NavBar 尚未完成布局时沿用进入时记录的位置；若窗口尺寸已变（如旋转或分屏）则退回系统默认转场。
    try {
      const host = ui.getComponentUtils().getRectangleById(TRANSITION_HOST_ID);
      if (host !== undefined && savedRect.hostWidth > 0 && savedRect.hostHeight > 0) {
        const curW = ui.px2vp(host.size.width);
        const curH = ui.px2vp(host.size.height);
        if (Math.abs(curW - savedRect.hostWidth) > 2 || Math.abs(curH - savedRect.hostHeight) > 2) {
          return undefined;
        }
      }
    } catch (_e) {
      return undefined;
    }
    const fallback: RowExpandRect = {
      x: savedRect.x,
      y: savedRect.y,
      width: savedRect.width,
      height: savedRect.height,
      topRadius: corners.top,
      bottomRadius: corners.bottom,
      hostWidth: savedRect.hostWidth,
      hostHeight: savedRect.hostHeight
    };
    return isRectVisibleInHost(fallback) ? fallback : undefined;
  }

  private resolveCurrentOriginRect(origin: RootExpandOrigin): RowExpandRect | undefined {
    if (origin.kind === 'tool' && origin.tool !== undefined) {
      const corners = toolRowCorners(origin.tool.entry.route, generalSettingsState.saved.captureLogs);
      if (corners === undefined) {
        return undefined;
      }
      return this.resolveLiveOrFallbackRect(origin.rowId, origin.rect, corners, true);
    }
    if (origin.kind === 'policy' && origin.policy !== undefined) {
      const policy = origin.policy;
      if (this.proxySearching || (this.activeProfile()?.id ?? '') !== policy.profile) {
        return undefined;
      }
      if (policy.kind === 'current') {
        const livePrimary = policyPrimaryGroup(this.proxyBrowser.groups, this.conn.mode);
        if (livePrimary === undefined) {
          return undefined;
        }
        return this.resolveLiveOrFallbackRect(origin.rowId, origin.rect, POLICY_CURRENT_CORNERS, true);
      }
      const liveGroup = findPolicyGroup(this.proxyBrowser.groups, policy.profile, policy.groupName);
      if (liveGroup === undefined) {
        return undefined;
      }
      return this.resolveLiveOrFallbackRect(origin.rowId, origin.rect,
        policyGroupCorners(liveGroup.first, liveGroup.last), true);
    }
    if (origin.kind === 'profile' && origin.profileOrigin !== undefined) {
      const profileOrigin = origin.profileOrigin;
      if (profileOrigin.kind === 'importLink') {
        if (!this.profiles.loaded || this.profiles.loadError !== '' || this.profiles.items.length === 0) {
          return undefined;
        }
        return this.resolveLiveOrFallbackRect(origin.rowId, origin.rect, PROFILE_IMPORT_CORNERS,
          this.profiles.items.length === profileOrigin.itemCount);
      }
      const corners = profileCardCorners(this.profiles, profileOrigin.profileId);
      if (corners === undefined) {
        return undefined;
      }
      // 详情页里把备用订阅切换为「正在使用」后，优先直接收回到新的「正在使用」卡片实时位置；
      // 仅在新卡片不在当前可视区时才退回默认转场，不再一刀切回退系统侧滑。
      const selectedChanged = (this.profiles.selectedId() === profileOrigin.profileId) !== profileOrigin.wasSelected;
      return this.resolveLiveOrFallbackRect(origin.rowId, origin.rect, corners, !selectedChanged);
    }
    return undefined;
  }

  private customRouteTransition(from: NavContentInfo, to: NavContentInfo,
    operation: NavigationOperation): NavigationAnimatedTransition | undefined {
    if (operation === NavigationOperation.PUSH && from.index === -1) {
      this.clearNavBarCleanup();
      this.popTransitionArmed = false;
      const pending = this.pendingOrigin;
      this.pendingOrigin = undefined;
      if (pending === undefined || this.reduceMotion || this.tab !== pending.tab ||
        to.name !== pending.route || to.navDestinationId === undefined || to.navDestinationId === '') {
        destinationMask.pendingHiddenRoute = '';
        this.activeRootOrigin = undefined;
        return undefined;
      }
      const destId = to.navDestinationId;
      this.activeRootOrigin = { destId: destId, origin: pending };
      let token = 0;
      const animation: NavigationAnimatedTransition = {
        timeout: ROW_EXPAND_TIMEOUT_MS,
        transition: (proxy: NavigationTransitionProxy): void => {
          this.ghostOrigin = pending;
          token = this.rowTransition.beginOpen(pending.rect, destId, proxy, pending.profile);
        },
        onTransitionEnd: (_success: boolean): void => {
          this.rowTransition.onSystemEnd(token);
        }
      };
      return animation;
    }
    if (operation === NavigationOperation.POP && to.index === -1) {
      this.clearNavBarCleanup();
      this.pendingOrigin = undefined;
      const tracked = this.activeRootOrigin;
      this.activeRootOrigin = undefined;
      if (tracked === undefined || this.reduceMotion || this.tab !== tracked.origin.tab ||
        from.navDestinationId !== tracked.destId) {
        this.popTransitionArmed = false;
        destinationMask.clear();
        return undefined;
      }
      const initialRect = this.resolveCurrentOriginRect(tracked.origin);
      if (initialRect === undefined) {
        this.popTransitionArmed = false;
        destinationMask.clear();
        return undefined;
      }
      const destId = tracked.destId;
      const origin = tracked.origin;
      this.popTransitionArmed = true;
      let token = 0;
      const animation: NavigationAnimatedTransition = {
        timeout: ROW_EXPAND_TIMEOUT_MS,
        transition: (proxy: NavigationTransitionProxy): void => {
          this.popTransitionArmed = false;
          this.ghostOrigin = origin;
          const live = this.resolveCurrentOriginRect(origin) ?? initialRect;
          token = this.rowTransition.beginClose(live, destId, proxy,
            (): RowExpandRect | undefined => this.resolveCurrentOriginRect(origin), origin.profile);
        },
        onTransitionEnd: (_success: boolean): void => {
          this.popTransitionArmed = false;
          this.rowTransition.onSystemEnd(token);
        }
      };
      return animation;
    }
    if (operation === NavigationOperation.REPLACE && (from.index <= 0 || to.index <= 0)) {
      this.clearNavBarCleanup();
      this.popTransitionArmed = false;
      this.pendingOrigin = undefined;
      this.activeRootOrigin = undefined;
      destinationMask.clear();
    }
    return undefined;
  }

  @Builder
  TransitionRowGhost() {
    if (this.ghostOrigin !== undefined) {
      if (this.ghostOrigin.kind === 'tool' && this.ghostOrigin.tool !== undefined) {
        ToolRowGhost({ entry: this.ghostOrigin.tool.entry, controller: this.rowTransition })
      } else if (this.ghostOrigin.kind === 'policy' && this.ghostOrigin.policy !== undefined) {
        PolicyRowGhost({
          origin: this.ghostOrigin.policy,
          browser: this.proxyBrowser,
          controller: this.rowTransition
        })
      } else if (this.ghostOrigin.kind === 'profile' && this.ghostOrigin.profileOrigin !== undefined) {
        ProfileRowGhost({
          origin: this.ghostOrigin.profileOrigin,
          store: this.profiles,
          controller: this.rowTransition
        })
      }
    }
  }

  @Builder
  Routes(name: string, param: Object) {
    if (name === ToolRoute.Run) {
      RunPage({ foreground: this.foreground, reduceMotion: this.reduceMotion })
    } else if (name === ToolRoute.General) {
      GeneralPage()
    } else if (name === ToolRoute.Logs) {
      LogsPage({
        foreground: this.foreground,
        reduceMotion: this.reduceMotion,
        initialView: param !== undefined ? ((param as LogsRouteArgument).initialView ?? '') : ''
      })
    } else if (name === ToolRoute.Extensions) {
      ExtensionsPage({ onOpen: (route: ToolRoute): void => { this.stack.pushPath({ name: route }); } })
    } else if (name === ToolRoute.Network) {
      NetworkPage({
        foreground: this.foreground,
        reduceMotion: this.reduceMotion
      })
    } else if (name === ToolRoute.SpeedSubscription) {
      SpeedSubscriptionPage({ foreground: this.foreground, reduceMotion: this.reduceMotion })
    } else if (name === ToolRoute.KernelResources) {
      KernelResourcesPage({
        foreground: this.foreground,
        reduceMotion: this.reduceMotion,
        onOpenResources: (scope: ResourcesScope): void => {
          const argument: ResourcesRouteArgument = { scope: scope };
          this.stack.pushPath({ name: ToolRoute.Resources, param: argument });
        },
        onOpenEvents: (): void => {
          const argument: LogsRouteArgument = { initialView: 'events' };
          this.stack.pushPath({ name: ToolRoute.Logs, param: argument });
        }
      })
    } else if (name === ToolRoute.DnsOverrides) {
      DnsOverridesPage({ foreground: this.foreground, reduceMotion: this.reduceMotion })
    } else if (name === ToolRoute.AddedRules) {
      AddedRulesPage({
        foreground: this.foreground,
        reduceMotion: this.reduceMotion,
        initialTarget: param !== undefined ? ((param as RuleTestRouteArgument).target ?? '') : ''
      })
    } else if (name === ToolRoute.LocalProxies) {
      LocalProxiesPage({ foreground: this.foreground })
    } else if (name === ToolRoute.RuleSets) {
      RuleSetsPage({ foreground: this.foreground })
    } else if (name === ToolRoute.ProxyFilters) {
      ProxyFiltersPage({ foreground: this.foreground })
    } else if (name === ToolRoute.IconSets) {
      IconSetsPage({ foreground: this.foreground, onPreview: (id: string): void => this.openIconSet(id) })
    } else if (name === ToolRoute.IconSetPreview) {
      IconSetPreviewPage({ setId: (param as IconSetRouteArgument).id })
    } else if (name === ToolRoute.Scripts) {
      ScriptsPage({ foreground: this.foreground, reduceMotion: this.reduceMotion,
        onEdit: (id: string): void => this.openScriptEditor(id) })
    } else if (name === ToolRoute.ScriptEditor) {
      ScriptEditorPage({ scriptId: (param as ScriptRouteArgument).id, foreground: this.foreground,
        onClose: (): void => { this.stack.pop(); } })
    } else if (name === ToolRoute.PolicyNodes) {
      PolicyNodesPage({ browser: this.proxyBrowser, target: param as PolicyTarget, foreground: this.foreground,
        reduceMotion: this.reduceMotion,
        onClose: (): void => { this.stack.pop(); } })
    } else if (name === ToolRoute.ProfileImport) {
      ProfileImportPage({ store: this.profiles, initialSource: param as string, reduceMotion: this.reduceMotion,
        onClose: (): void => { this.stack.pop(); } })
    } else if (name === ToolRoute.ProfileOverview) {
      ProfileOverviewPage({ store: this.profiles, profileId: param as string,
        onClose: (): void => { this.stack.pop(); } })
    } else if (name === ToolRoute.ProfileExtension) {
      ProfileExtensionPage({ profileId: (param as ScriptRouteArgument).id, currentProfile: this.profiles.current,
        foreground: this.foreground, onScripts: (): void => { this.stack.pushPath({ name: ToolRoute.Scripts }); },
        onStandardRules: (): void => { this.stack.pushPath({ name: ToolRoute.ProfileRules, param: param }); } })
    } else if (name === ToolRoute.ProfileRuntimePreview) {
      ProfileRuntimePreviewPage({ profileId: (param as ProfilePreviewRouteArgument).id,
        profileName: (param as ProfilePreviewRouteArgument).name, foreground: this.foreground })
    } else if (name === ToolRoute.ProfileRules) {
      AddedRulesPage({ profileId: (param as ScriptRouteArgument).id,
        foreground: this.foreground, reduceMotion: this.reduceMotion,
        onGlobalRules: (): void => { this.stack.pushPath({ name: ToolRoute.AddedRules }); } })
    } else if (name === ToolRoute.Resources) {
      ResourcesPage({
        foreground: this.foreground,
        scope: param !== undefined ? ((param as ResourcesRouteArgument).scope ?? 'all') : 'all',
        onScript: (id: string): void => this.openScriptEditor(id)
      })
    } else if (name === ToolRoute.Connections) {
      ConnectionsPage({
        foreground: this.foreground,
        initialFeed: 'live',
        initialQuery: param !== undefined ? ((param as ConnectionsRouteArgument).query ?? '') : '',
        onAddRule: (target: string): void => this.openAddRuleForTarget(target),
        onRuleTest: (target: string): void => this.openRuleTestForTarget(target)
      })
    } else if (name === ToolRoute.Requests) {
      ConnectionsPage({
        foreground: this.foreground,
        initialFeed: 'recent',
        initialQuery: param !== undefined ? ((param as ConnectionsRouteArgument).query ?? '') : '',
        onAddRule: (target: string): void => this.openAddRuleForTarget(target),
        onRuleTest: (target: string): void => this.openRuleTestForTarget(target)
      })
    } else if (name === ToolRoute.Dns) {
      DnsPage({
        foreground: this.foreground,
        onAddRule: (target: string): void => this.openAddRuleForTarget(target),
        onRuleTest: (target: string): void => this.openRuleTestForTarget(target)
      })
    } else if (name === ToolRoute.RuleTest) {
      RuleTestPage({
        foreground: this.foreground,
        initialTarget: param !== undefined ? ((param as RuleTestRouteArgument).target ?? '') : '',
        onAddRule: (target: string): void => this.openAddRuleForTarget(target)
      })
    } else if (name === ToolRoute.TrafficStats) {
      TrafficStatsPage({
        foreground: this.foreground,
        reduceMotion: this.reduceMotion,
        onAddRule: (target: string): void => this.openAddRuleForTarget(target),
        onRuleTest: (target: string): void => this.openRuleTestForTarget(target)
      })
    } else if (name === ToolRoute.Backup) {
      BackupPage({ reduceMotion: this.reduceMotion, onChanged: (): void => this.backupChanged() })
    } else if (name === ToolRoute.About) {
      AboutPage({ foreground: this.foreground })
    }
  }

  @Builder
  InstallSheet() {
    ProfileImportSheet({ store: this.profiles, initialSource: this.installSource,
      onBusy: (busy: boolean): void => { this.installingProfile = busy; },
      onClose: (): void => { if (!this.installingProfile) { this.installShown = false; } },
      onDone: (): void => {
        this.installShown = false;
        if (this.mainVisible) { this.tabs.changeIndex(Tab.Profiles); }
      } })
  }

  private trackTabTouch(event: TouchEvent): void {
    if (event.type === TouchType.Cancel || event.touches.length > 1) {
      this.tabTap.end(true);
      return;
    }
    const touch = event.changedTouches[0] ?? event.touches[0];
    if (touch !== undefined) {
      if (event.type === TouchType.Down) { this.tabTap.start(touch.windowX, touch.windowY); }
      else { this.tabTap.move(touch.windowX, touch.windowY); }
    }
    if (event.type === TouchType.Up) { this.tabTap.end(false); }
  }

  @Builder
  TabItem(icon: string, label: Resource, index: number) {
    if (this.appStyle.config.iconSet === 'verga') {
      VergaTab({
        name: icon, label: label, index: index, selected: this.tab === index,
        indicatorIndex: this.tabIndicator, motion: this.foreground && !this.reduceMotion
      }).onTouch((event: TouchEvent): void => this.trackTabTouch(event))
    } else {
      Column({ space: 2 }) {
        TabGlyph({ name: icon, selected: this.tab === index, motion: !this.reduceMotion && this.foreground })
        Text(label)
          .fontFamily(this.appStyle.fontFamily)
          .fontSize(TAB_LABEL_SIZE).maxLines(1).maxFontScale(1.25)
          .fontWeight(this.tab === index ? 600 : 500)
          .fontColor(this.tab === index ? this.appStyle.palette.brand : $r('sys.color.font_secondary'))
      }
      .id('verga-tab-' + icon)
      .accessibilityGroup(true)
      .accessibilityText(label)
      .accessibilitySelected(this.tab === index)
      .justifyContent(FlexAlign.Center)
      .width('100%')
      .height('100%')
    }
  }

  build() {
    // 动态换色走界面主题作用域，弹出的菜单可从宿主节点继承主题。
    WithTheme({ theme: this.appStyle.componentTheme }) {
      this.PageContent()
    }
  }

  @Builder
  PageContent() {
    // 窗口是沉浸式布局（EntryAbility）：背景和 Tabs 铺满整个窗口，悬浮栏的 barBottomMargin
    // 从屏幕底边算起；各页签用 TabPage 让开状态栏，内容从标题栏下面滚过去。
    Stack() {
      this.Backdrop()
      Navigation(this.stack) {
        HdsTabs({ barPosition: BarPosition.End, controller: this.tabs, index: this.tab }) {
          TabContent() {
            DashboardTab({
              store: this.profiles, scroller: this.scrollers[Tab.Home], topInset: this.topInset(),
              visible: this.tab === Tab.Home && this.foreground && this.mainVisible,
              onOpenProfiles: () => this.tabs.changeIndex(Tab.Profiles),
              onVergePage: (page: VergePage): void => this.openVergePage(page),
              onOpenResources: (): void => { this.stack.pushPath({ name: ToolRoute.Resources }); },
              onOpenDiagnostic: (target: DiagnosticFeedTarget): void => this.openDiagnostic(target),
              onRuntimePreview: (profile: string, name: string): void => this.openProfileRuntimePreview(profile, name)
            })
          }
          .tabBar(this.TabItem('dashboard', $r('app.string.tab_home'), Tab.Home))
          .opacity(this.tabAlpha)

          TabContent() {
            ProxiesPage({
              browser: this.proxyBrowser,
              onBrowse: (target: PolicyTarget, origin?: PolicyRowOrigin): void => this.openPolicyRoute(target, origin),
              scroller: this.scrollers[Tab.Proxies],
              topInset: this.topInset(),
              visible: this.foreground && (this.tab === Tab.Proxies || this.enteringTab === Tab.Proxies),
              transitionHostId: TRANSITION_HOST_ID,
              profileId: this.activeProfile()?.id ?? '',
              profileReady: this.profiles.ready && (this.conn.coreReady || !this.profiles.summaryPending),
              profileResolving: this.proxyProfileResolving(),
              summary: this.profiles.summary,
              online: this.conn.coreReady,
              offlineWritable: this.conn.offlineWritable,
              onOpenProfiles: () => this.tabs.changeIndex(Tab.Profiles),
              onScrollDirection: (down: boolean) => this.onScrollDirection(down),
              closeSearchSignal: this.closeProxySearchSignal,
              onSearchingChanged: (searching: boolean): void => { this.proxySearching = searching; }
            })
          }
          .tabBar(this.TabItem('proxies', $r('app.string.tab_proxies'), Tab.Proxies))
          .opacity(this.tabAlpha)

          TabContent() {
            ProfilesPage({
              scroller: this.scrollers[Tab.Profiles],
              onScrollDirection: (down: boolean) => this.onScrollDirection(down),
              store: this.profiles,
              topInset: this.topInset(),
              visible: this.foreground && this.mainVisible && this.tab === Tab.Profiles,
              reduceMotion: this.reduceMotion,
              transitionHostId: TRANSITION_HOST_ID,
              onImport: (source: string, origin?: ProfileRowOrigin): void => this.openProfileImport(source, origin),
              onOverview: (id: string, origin?: ProfileRowOrigin): void => this.openProfileOverview(id, origin),
              onExtension: (profile: string, origin?: ProfileRowOrigin): void =>
                this.openProfileExtension(profile, origin),
              onRuntimePreview: (profile: string, name: string, origin?: ProfileRowOrigin): void =>
                this.openProfileRuntimePreview(profile, name, origin),
            })
          }
          .tabBar(this.TabItem('profiles', $r('app.string.tab_profiles'), Tab.Profiles))
          .opacity(this.tabAlpha)

          TabContent() {
            ToolsPage({
              scroller: this.scrollers[Tab.Tools],
              onScrollDirection: (down: boolean): void => this.onScrollDirection(down),
              topInset: this.topInset(),
              // 行展开/收回动画期间工具页仍露在屏幕外侧，延后退订避免「连接」等实时数值在首帧突然消失。
              visible: this.tab === Tab.Tools && this.foreground && (this.mainVisible || this.rowTransition.active),
              reduceMotion: this.reduceMotion,
              transitionHostId: TRANSITION_HOST_ID,
              closeSearchSignal: this.closeToolsSearchSignal,
              onSearchingChanged: (searching: boolean): void => { this.toolsSearching = searching; },
              onOpen: (route: ToolRoute, origin?: ToolRowOrigin): void => this.openToolRoute(route, origin)
            })
          }
          .tabBar(this.TabItem('tools', $r('app.string.tab_tools'), Tab.Tools))
          .opacity(this.tabAlpha)
        }
        .scrollable(false)
        .animationDuration(this.reduceMotion || this.appStyle.motion === 'fade' ? 0 : 280)
        .barOverlap(this.appStyle.floating)
        .barHeight(this.appStyle.floating ? FLOATING_BAR_HEIGHT : DOCKED_BAR_HEIGHT)
        .barBackgroundColor(this.appStyle.floating ? Color.Transparent : this.appStyle.palette.cardBackground)
        .vertical(false)
        .barFloatingStyle(this.floatingStyle())
        .onContentWillChange((): boolean => this.tabTap.allowsChange())
        .onSelected((index: number): void => { this.tabIndicator = index; })
        .onAnimationStart((_index: number, targetIndex: number): void => {
          this.enteringTab = !this.reduceMotion && this.appStyle.motion !== 'fade' && targetIndex !== this.tab
            ? targetIndex : -1;
        })
        .onChange((index: number) => {
          this.enteringTab = -1;
          this.switchTab(index);
        })
        // 不避让键盘：输入法弹出时页签栏留在键盘后面，不被顶到屏幕中间。
        .expandSafeArea([SafeAreaType.KEYBOARD])
        .height(LayoutPolicy.matchParent)
        .safeAreaPadding({ bottom: this.appStyle.floating ? 0 : this.getUIContext().px2vp(this.insets.bottom) })
        .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], this.appStyle.floating ?
          [LayoutSafeAreaEdge.TOP, LayoutSafeAreaEdge.BOTTOM] : [LayoutSafeAreaEdge.TOP])
      }
      .id(TRANSITION_HOST_ID)
      .expandSafeArea([SafeAreaType.KEYBOARD])
      // 转场蒙层跟随整页铺到状态栏背后，标题和按钮在各个 NavDestination 内避让。
      .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP])
      .backgroundColor(Color.Transparent)
      .mode(NavigationMode.Stack)
      .hideTitleBar(true)
      .hideToolBar(true)
      .onNavBarStateChange((visible: boolean): void => {
        this.mainVisible = visible;
        if (visible) {
          if (!this.rowTransition.active && !this.popTransitionArmed && this.stack.size() === 0) {
            // stack.pop() 触发返回时 NavBar 可见回调可能早于 customNavContentTransition(POP)，
            // 延后清理避免误抹 activeRootOrigin 导致退场退化为系统侧滑。
            this.scheduleNavBarCleanup();
          }
        } else {
          this.clearNavBarCleanup();
          if (!this.rowTransition.active && this.pendingOrigin === undefined &&
            destinationMask.pendingHiddenRoute !== '') {
            destinationMask.pendingHiddenRoute = '';
          }
        }
      })
      .customNavContentTransition((from: NavContentInfo, to: NavContentInfo,
        operation: NavigationOperation): NavigationAnimatedTransition | undefined => {
        return this.customRouteTransition(from, to, operation);
      })
      .navDestination(this.Routes)
      .bindSheet($$this.installShown, this.InstallSheet(), {
        scrollSizeMode: ScrollSizeMode.CONTINUOUS,
        height: SheetSize.LARGE, systemMaterial: this.appStyle.sheetMaterial(), showClose: false,
        onWillDismiss: (action: DismissSheetAction): void => { if (!this.installingProfile) { action.dismiss(); } },
        onDisappear: (): void => this.finishInstall()
      })
      if (this.rowTransition.active) {
        RowExpandLayer({
          controller: this.rowTransition,
          topInset: this.topInset(),
          ghost: (): void => this.TransitionRowGhost()
        })
      }
      // Account Kit 官方 LoginPanel 必须直接挂载在页面层，不能放在自定义弹窗或 bindSheet 内。
      OfficialLoginPanel({
        visibleFlag: this.loginPanelOpen,
        onCredential: (credential: loginComponentManager.HuaweiIDCredential): void =>
          this.handleLoginPanelCredential(credential),
        onLoginError: (error: BusinessError): void => this.handleLoginPanelError(error),
        onDismiss: (): void => this.handleLoginPanelDismiss()
      })
    }
    .width('100%')
    .height('100%')
    .expandSafeArea([SafeAreaType.KEYBOARD])
  }

  @Builder
  MiniBar() {
    ConnectionBar({
      expanded: this.miniBarExpanded,
      visible: this.foreground && this.mainVisible,
      profileId: this.activeProfile()?.id ?? '',
      motionEnabled: !this.reduceMotion,
      onOpen: () => this.tabs.changeIndex(Tab.Proxies)
    })
  }
  @Builder
  Backdrop() {
    Column()
      .width('100%')
      .height('100%')
      .backgroundColor(this.appStyle.palette.pageBackground)
  }
}

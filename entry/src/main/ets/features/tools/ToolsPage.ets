import { common } from '@kit.AbilityKit';
import { loginComponentManager } from '@kit.AccountKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { appUpdateState, AppUpdateState } from '../../client/AppUpdate';
import { BackgroundKeep, backgroundKeep } from '../../client/BackgroundKeep';
import { CloudBackupState, cloudBackupState } from '../../client/CloudBackup';
import { Connection, connection } from '../../client/Connection';
import { DiagnosticStats, diagnosticStats } from '../../client/Diagnostics';
import { GeneralSettingsState, generalSettingsState } from '../../client/GeneralSettings';
import { appAccount, HuaweiAccountState, ManualSyncOutcome } from '../../client/HuaweiAccount';
import { TrafficUsage, trafficUsage } from '../../client/TrafficUsage';
import { accountLoginErrorLabel, accountSyncErrorLabel } from '../../components/AccountLabels';
import { AppearanceState, appAppearance } from '../../components/AppearanceState';
import { HeaderSearch } from '../../components/HeaderSearch';
import { HuaweiAccountCard } from '../../components/HuaweiAccountCard';
import { IllustratedEmpty } from '../../components/IllustratedEmpty';
import { ListRow } from '../../components/ListRow';
import { uiResourceText } from '../../components/ResourceText';
import { measureRowRect, rowCornerRadii } from '../../components/RowExpandTransition';
import {
  SecondaryButton, SheetOptionCard, SheetOptionItem, SheetTitleBar
} from '../../components/SheetParts';
import { SymbolIcon } from '../../components/SymbolIcon';
import { TabPage } from '../../components/TabPage';
import { PAGE_GUTTER, TAB_HEADER_HEIGHT } from '../../components/Theme';
import { VERGA_TILE_GAP, VERGA_TILE_SIZE } from '../../components/VergaTile';
import { maskPhoneNumber } from '../../shared/account/AccountModel';
import { SettingsSection } from './SettingsSection';
import {
  TOOL_SECTION_RADIUS, ToolGroup, ToolRowOrigin, ToolsEntry, toolEntryValue, toolEntryValueDot, toolGroupEntries, toolRowId
} from './ToolRowMeta';
import { ToolRoute } from './ToolRoutes';
import {
  buildToolSearchIndex, filterToolSearchItems, splitToolHighlight, ToolHighlightSegment, ToolSearchItem
} from './ToolSearchIndex';
import { ToolsOverview } from './ToolsOverview';
import { toolsSummary, ToolsSummaryState } from './ToolsSummary';

const TOOLS_INSET = 20;

@ComponentV2
export struct ToolsPage {
  @Local private appStyle: AppearanceState = appAppearance;
  @Local private conn: Connection = connection;
  @Local private keep: BackgroundKeep = backgroundKeep;
  @Local private stats: DiagnosticStats = diagnosticStats;
  @Local private usage: TrafficUsage = trafficUsage;
  @Local private general: GeneralSettingsState = generalSettingsState;
  @Local private updates: AppUpdateState = appUpdateState;
  @Local private summary: ToolsSummaryState = toolsSummary;
  @Local private account: HuaweiAccountState = appAccount;
  @Local private cloud: CloudBackupState = cloudBackupState;
  @Local private searching: boolean = false;
  @Local private searchQuery: string = '';
  @Local private accountSheetOpen: boolean = false;
  @Local private accountActionBusy: boolean = false;
  @Param @Require scroller: Scroller;
  @Param topInset: number = 0;
  @Param visible: boolean = false;
  @Param reduceMotion: boolean = true;
  /** 顶层转场覆盖层宿主容器的 id，用于把被点行坐标换算到覆盖层坐标系。 */
  @Param transitionHostId: string = '';
  /** 系统返回时由宿主递增，搜索开着就先收起搜索。 */
  @Param closeSearchSignal: number = 0;
  @Event onScrollDirection: (down: boolean) => void = (_down: boolean): void => {};
  @Event onSearchingChanged: (searching: boolean) => void = (_searching: boolean): void => {};
  @Event onOpen: (route: ToolRoute, origin?: ToolRowOrigin) => void =
    (_route: ToolRoute, _origin?: ToolRowOrigin): void => {};
  private readonly searchIndex: ToolSearchItem[] = buildToolSearchIndex();
  private afterAccountSheet?: () => void;

  aboutToAppear(): void {
    this.syncVisibility();
  }

  aboutToDisappear(): void {
    this.stats.stop('tools');
    this.usage.stop('tools');
  }

  private hostContext(): common.UIAbilityContext | undefined {
    return this.getUIContext().getHostContext() as common.UIAbilityContext | undefined;
  }

  private toast(label: ResourceStr): void {
    if (this.visible) {
      this.getUIContext().getPromptAction().showToast({ message: label });
    }
  }

  @Monitor('closeSearchSignal')
  handleCloseSearchSignal(): void {
    if (this.searching) {
      this.setSearchOpen(false);
    }
  }

  @Monitor('visible', 'conn.coreReady', 'conn.hostState', 'conn.bootId', 'conn.configRevision')
  syncVisibility(): void {
    const context = this.hostContext();
    if (context === undefined) {
      return;
    }
    const ready = this.conn.coreReady && this.conn.hostState === 'running';
    this.stats.observe(context.filesDir, this.visible, ready, this.conn.bootId, this.conn.configRevision, 'tools');
    this.usage.observe(context.filesDir, this.visible, ready, this.conn.bootId, 'tools');
    if (this.visible) {
      this.summary.refresh(context).catch((): void => {});
      this.cloud.refresh(context).catch((): void => {});
    }
  }

  private setSearchOpen(open: boolean): void {
    if (this.searching === open && (open || this.searchQuery === '')) {
      return;
    }
    this.searching = open;
    if (!open) {
      this.searchQuery = '';
    }
    this.onSearchingChanged(open);
  }

  private openDirectly(route: ToolRoute): void {
    this.setSearchOpen(false);
    this.onOpen(route);
  }

  private openFromRow(entry: ToolsEntry, index: number, count: number): void {
    if (this.reduceMotion) {
      this.onOpen(entry.route);
      return;
    }
    const rowId = toolRowId(entry.route);
    const rect = measureRowRect(this.getUIContext(), rowId, this.transitionHostId,
      rowCornerRadii(index, count, TOOL_SECTION_RADIUS));
    if (rect === undefined) {
      this.onOpen(entry.route);
      return;
    }
    const origin: ToolRowOrigin = { entry: entry, rowId: rowId, rect: rect };
    this.onOpen(entry.route, origin);
  }

  private handleButtonCredential(credential: loginComponentManager.HuaweiIDCredential): void {
    const context = this.hostContext();
    if (context === undefined) {
      return;
    }
    this.account.completeButtonLogin(context, credential).then((ok: boolean): void => {
      if (!ok && this.account.loginError !== '' && this.account.loginError !== 'cancel') {
        this.toast(accountLoginErrorLabel(this.account.loginError));
      }
    }).catch((): void => {
      this.toast($r('app.string.account_login_err_general'));
    });
  }

  private handleButtonError(error: BusinessError): void {
    const key = this.account.handleButtonLoginError(error);
    if (key !== 'cancel') {
      this.toast(accountLoginErrorLabel(key));
    }
  }

  private handleFallbackLogin(): void {
    const context = this.hostContext();
    if (context === undefined) {
      return;
    }
    this.account.login(context).then((ok: boolean): void => {
      if (!ok && this.account.loginError !== '' && this.account.loginError !== 'cancel') {
        this.toast(accountLoginErrorLabel(this.account.loginError));
      }
    }).catch((): void => {
      this.toast($r('app.string.account_login_err_general'));
    });
  }

  private handleManualSync(): void {
    const context = this.hostContext();
    if (context === undefined || this.account.syncing || this.cloud.busy) {
      return;
    }
    this.account.syncManual(context).then((outcome: ManualSyncOutcome): void => {
      if (outcome === 'synced') {
        this.toast($r('app.string.backup_cloud_synced'));
      } else if (outcome === 'pending') {
        this.toast($r('app.string.backup_cloud_waiting'));
      } else if (outcome === 'failed') {
        if (this.account.syncError === 'switch_off') {
          this.toast($r('app.string.backup_cloud_err_switch_off'));
          this.cloud.openCloudSettings(context).catch((): void => {});
        } else if (this.account.syncError !== '') {
          this.toast(accountSyncErrorLabel(this.account.syncError));
        }
      }
    }).catch((): void => {
      this.toast($r('app.string.account_sync_err_general'));
    });
  }

  private dismissAccountSheet(next?: () => void): void {
    this.afterAccountSheet = next;
    this.accountSheetOpen = false;
  }

  private onAccountSheetDisappear(): void {
    const next = this.afterAccountSheet;
    this.afterAccountSheet = undefined;
    if (next !== undefined) {
      next();
    }
  }

  private handleAccountOption(key: string): void {
    const context = this.hostContext();
    if (context === undefined || this.accountActionBusy) {
      return;
    }
    if (key === 'sync') {
      this.dismissAccountSheet((): void => this.handleManualSync());
      return;
    }
    if (key === 'profile') {
      this.dismissAccountSheet((): void => {
        this.account.authorizeProfile(context).then((ok: boolean): void => {
          if (ok) {
            this.toast($r('app.string.account_profile_updated'));
          } else if (this.account.loginError !== '' && this.account.loginError !== 'cancel') {
            this.toast(accountLoginErrorLabel(this.account.loginError));
          }
        }).catch((): void => {});
      });
      return;
    }
    if (key === 'backup') {
      this.dismissAccountSheet((): void => this.openDirectly(ToolRoute.Backup));
      return;
    }
    if (key === 'permissions') {
      this.dismissAccountSheet((): void => {
        // 直接拉起系统官方通知权限申请弹窗或官方半模态通知设置页。
        this.account.requestNotificationPermission(context, true).catch((): boolean => false);
      });
      return;
    }
    if (key === 'camera_permission') {
      this.dismissAccountSheet((): void => {
        const alreadyGranted = this.account.cameraGranted;
        // 直接拉起系统官方相机权限申请弹窗或二次授权卡片；已授权时提示当前已开启。
        this.account.requestCameraPermission(context, true).then((allowed: boolean): void => {
          if (allowed && alreadyGranted) {
            this.toast($r('app.string.account_camera_permission_granted'));
          }
        }).catch((): void => {});
      });
      return;
    }
    if (key === 'revoke') {
      this.accountActionBusy = true;
      this.account.revokeAuthorization(context).then((revoked: boolean): void => {
        this.accountSheetOpen = false;
        this.toast(revoked ? $r('app.string.account_revoked') : $r('app.string.account_revoke_local_only'));
      }).catch((): void => {
        this.toast($r('app.string.account_login_err_general'));
      }).finally((): void => {
        this.accountActionBusy = false;
      });
    }
  }

  private handleLogout(): void {
    const context = this.hostContext();
    if (context === undefined || this.accountActionBusy) {
      return;
    }
    this.accountActionBusy = true;
    this.account.logout(context).then((): void => {
      this.accountSheetOpen = false;
      this.toast($r('app.string.account_logged_out'));
    }).finally((): void => {
      this.accountActionBusy = false;
    });
  }

  private accountSheetOptions(): SheetOptionItem[] {
    return [
      {
        key: 'sync',
        title: $r('app.string.account_action_sync_now'),
        subtitle: $r('app.string.account_action_sync_desc'),
        icon: $r('sys.symbol.arrow_2_circlepath')
      },
      {
        key: 'profile',
        title: this.account.profileAuthorized ?
          $r('app.string.account_action_refresh_profile') : $r('app.string.account_action_authorize_profile'),
        subtitle: $r('app.string.account_action_profile_desc'),
        icon: $r('sys.symbol.person_badge_checkmark_fill')
      },
      {
        key: 'permissions',
        title: $r('app.string.account_action_permissions'),
        subtitle: $r('app.string.account_action_permissions_desc'),
        icon: $r('sys.symbol.checkmark_shield_fill')
      },
      {
        key: 'camera_permission',
        title: $r('app.string.account_action_camera_permission'),
        subtitle: $r('app.string.account_action_camera_permission_desc'),
        icon: $r('sys.symbol.camera_fill')
      },
      {
        key: 'backup',
        title: $r('app.string.backup_title'),
        subtitle: $r('app.string.account_action_backup_desc'),
        icon: $r('sys.symbol.cloud')
      },
      {
        key: 'revoke',
        title: $r('app.string.account_action_revoke'),
        subtitle: $r('app.string.account_action_revoke_desc'),
        icon: $r('sys.symbol.lock_shield'),
        danger: true
      }
    ];
  }

  private accountDetailSubtitle(): ResourceStr {
    if (this.account.phoneNumber !== '') {
      return maskPhoneNumber(this.account.phoneNumber);
    }
    return $r('app.string.account_huawei_subtitle');
  }

  private groupEntries(group: ToolGroup): ToolsEntry[] {
    return toolGroupEntries(group, this.general.saved.captureLogs);
  }

  private entryValue(route: ToolRoute): ResourceStr {
    return toolEntryValue(route, this.conn, this.keep, this.stats,
      this.usage, this.updates, this.summary, this.cloud);
  }

  private entryValueDot(route: ToolRoute): ResourceColor | undefined {
    return toolEntryValueDot(route, this.conn, this.keep, this.stats, this.updates, this.cloud);
  }

  private filteredSearchItems(): ToolSearchItem[] {
    const ui = this.getUIContext();
    return filterToolSearchItems(
      this.searchIndex,
      this.searchQuery,
      (item: ToolSearchItem): string => uiResourceText(ui, item.title),
      (item: ToolSearchItem): string => uiResourceText(ui, item.section)
    );
  }

  @Builder
  TitleText() {
    Text($r('app.string.tab_tools'))
      .fontFamily(this.appStyle.fontFamily)
      .fontSize(27).lineHeight(38).letterSpacing(-0.3)
      .fontWeight(FontWeight.Bold)
      .fontColor(this.appStyle.isDark ? $r('sys.color.font_primary') : '#191B2E')
      .maxLines(1)
      .textOverflow({ overflow: TextOverflow.Ellipsis })
  }

  @Builder
  Toolbar() {
    Row() {
      HeaderSearch({
        title: (): void => this.TitleText(),
        open: this.searching,
        query: this.searchQuery,
        placeholder: $r('app.string.tools_search_placeholder'),
        searchLabel: $r('app.string.tools_search_placeholder'),
        clearLabel: $r('app.string.header_search_clear'),
        closeLabel: $r('app.string.header_search_close'),
        matchCount: this.searchQuery.trim() !== '' ? this.filteredSearchItems().length : -1,
        motionEnabled: !this.reduceMotion,
        onOpen: (): void => this.setSearchOpen(true),
        onClose: (): void => this.setSearchOpen(false),
        onQuery: (nextQuery: string): void => { this.searchQuery = nextQuery; }
      })
        .layoutWeight(1)
    }
    .width('100%')
    .height(TAB_HEADER_HEIGHT)
    .padding({ left: TOOLS_INSET, right: TOOLS_INSET })
  }

  @Builder
  SearchHitRow(item: ToolSearchItem) {
    Row({ space: 12 }) {
      Column() {
        SymbolIcon({ symbol: item.icon, iconSize: 22, iconColor: $r('sys.color.icon_secondary') })
      }
      .width(40)
      .height(40)
      .borderRadius(12)
      .backgroundColor(this.appStyle.palette.tileBackground)
      .justifyContent(FlexAlign.Center)
      .alignItems(HorizontalAlign.Center)

      Column({ space: 2 }) {
        Text() {
          ForEach(splitToolHighlight(uiResourceText(this.getUIContext(), item.title), this.searchQuery),
            (segment: ToolHighlightSegment): void => {
              Span(segment.text)
                .fontColor(segment.highlighted ? this.appStyle.palette.brand : $r('sys.color.font_primary'))
            }, (segment: ToolHighlightSegment, index: number): string => `${index}:${segment.highlighted}:${segment.text}`)
        }
        .fontFamily(this.appStyle.fontFamily)
        .fontSize(16)
        .lineHeight(22)
        .fontWeight(FontWeight.Medium)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })

        Text(item.section)
          .fontFamily(this.appStyle.fontFamily)
          .fontSize(13)
          .lineHeight(18)
          .fontColor($r('sys.color.font_secondary'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      SymbolIcon({ symbol: $r('sys.symbol.chevron_right'), iconSize: 18, iconColor: $r('sys.color.font_tertiary') })
    }
    .width('100%')
    .constraintSize({ minHeight: 64 })
    .padding({ left: 14, right: 14, top: 10, bottom: 10 })
    .attributeModifier(this.appStyle.buttonLight('inline'))
    .stateStyles({
      pressed: {
        .backgroundColor($r('sys.color.interactive_pressed'))
      },
      normal: {
        .backgroundColor(Color.Transparent)
      }
    })
    .onClick((): void => this.openDirectly(item.route))
  }

  @Builder
  SearchResults(hits: ToolSearchItem[]) {
    if (hits.length === 0) {
      Column() {
        IllustratedEmpty({
          kind: 'noMatch',
          motion: !this.reduceMotion,
          heading: $r('app.string.tools_search_empty_title'),
          hint: $r('app.string.tools_search_empty_hint')
        })
      }
      .width('100%')
      .height(420)
    } else {
      Column() {
        ForEach(hits, (item: ToolSearchItem, index: number): void => {
          if (index > 0) {
            Divider()
              .color(this.appStyle.palette.divider)
              .margin({ left: 66, right: 0 })
          }
          this.SearchHitRow(item)
        }, (item: ToolSearchItem): string => item.id)
      }
      .width('100%')
      .borderRadius(TOOL_SECTION_RADIUS)
      .clip(true)
      .backgroundColor(this.appStyle.palette.cardBackground)
    }
  }

  @Builder
  AccountDetailSheet() {
    Scroll() {
      Column({ space: 14 }) {
        SheetTitleBar({
          heading: this.account.nickName !== '' ?
            this.account.nickName : $r('app.string.account_huawei_title'),
          subheading: this.accountDetailSubtitle(),
          closable: !this.accountActionBusy,
          onClose: (): void => { this.accountSheetOpen = false; }
        })
        SheetOptionCard({
          options: this.accountSheetOptions(),
          interactive: !this.accountActionBusy,
          onSelect: (key: string): void => this.handleAccountOption(key)
        })
        SecondaryButton({
          label: $r('app.string.account_logout'),
          danger: true,
          available: !this.accountActionBusy,
          onPress: (): void => this.handleLogout()
        })
      }
      .width('100%')
      .padding({ left: PAGE_GUTTER, right: PAGE_GUTTER, top: 20, bottom: 24 })
    }
    .width('100%')
    .scrollBar(BarState.Off)
  }

  @Builder
  Content() {
    if (this.searchQuery.trim() !== '') {
      this.SearchResults(this.filteredSearchItems())
    } else {
      Column({ space: 18 }) {
        // 顶部官方华为账号与云同步主卡
        HuaweiAccountCard({
          signedIn: this.account.signedIn,
          accountId: this.account.accountId,
          nickName: this.account.nickName,
          avatarSrc: this.account.displayAvatar,
          phoneNumber: this.account.phoneNumber,
          profileAuthorized: this.account.profileAuthorized,
          profileLoading: this.account.profileState === 'loading',
          loggingIn: this.account.loggingIn,
          loginErrorKey: this.account.loginError,
          syncing: this.account.syncing || this.cloud.busy,
          syncPending: this.cloud.status === 'pending',
          syncErrorKey: this.account.syncError !== '' ? this.account.syncError : this.cloud.lastError,
          lastSyncedAt: Math.max(this.account.lastSyncedAt, this.cloud.lastSyncedAt),
          profilesCount: this.cloud.profilesCount,
          cardRadius: TOOL_SECTION_RADIUS,
          reduceMotion: this.reduceMotion,
          onButtonCredential: (credential: loginComponentManager.HuaweiIDCredential): void =>
            this.handleButtonCredential(credential),
          onButtonError: (error: BusinessError): void => this.handleButtonError(error),
          onFallbackLogin: (): void => this.handleFallbackLogin(),
          onSyncNow: (): void => this.handleManualSync(),
          onOpenDetails: (): void => { this.accountSheetOpen = true; }
        })

        // 实时流量与连接概览卡片
        ToolsOverview({
          conn: this.conn, usage: this.usage, stats: this.stats,
          captureLogs: this.general.saved.captureLogs,
          reduceMotion: this.reduceMotion,
          onOpen: (route: ToolRoute): void => this.openDirectly(route)
        })

        // 常用与备份设置分组
        SettingsSection({
          sectionRadius: TOOL_SECTION_RADIUS,
          heading: $r('app.string.tools_group_daily'),
          rows: (): void => this.Rows(ToolGroup.Daily)
        })

        SettingsSection({
          sectionRadius: TOOL_SECTION_RADIUS,
          heading: $r('app.string.tools_group_rules'),
          rows: (): void => this.Rows(ToolGroup.Rules)
        })

        SettingsSection({
          sectionRadius: TOOL_SECTION_RADIUS,
          heading: $r('app.string.tools_group_network_kernel'),
          rows: (): void => this.Rows(ToolGroup.NetworkKernel)
        })

        SettingsSection({
          sectionRadius: TOOL_SECTION_RADIUS,
          heading: $r('app.string.tools_other'),
          rows: (): void => this.Rows(ToolGroup.Other)
        })
      }
      .width('100%')
    }
  }

  build() {
    Stack() {
      TabPage({
        customTitle: true, gutter: TOOLS_INSET,
        titleContent: (): void => this.Toolbar(),
        topInset: this.topInset,
        scroller: this.scroller,
        onScrollDirection: (down: boolean): void => this.onScrollDirection(down),
        content: (): void => this.Content()
      })
      Column()
        .bindSheet($$this.accountSheetOpen, this.AccountDetailSheet, {
          scrollSizeMode: ScrollSizeMode.CONTINUOUS,
          height: SheetSize.FIT_CONTENT,
          preferType: SheetType.BOTTOM,
          showClose: false,
          systemMaterial: this.appStyle.sheetMaterial(),
          onWillDismiss: (action: DismissSheetAction): void => {
            if (!this.accountActionBusy) {
              action.dismiss();
            }
          },
          onDisappear: (): void => this.onAccountSheetDisappear()
        })
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  Rows(group: ToolGroup) {
    ForEach(this.groupEntries(group), (entry: ToolsEntry, index: number): void => {
      if (index > 0) {
        Divider()
          .color(this.appStyle.palette.divider)
          .margin({ left: this.appStyle.config.iconSet === 'verga' ? 16 + VERGA_TILE_SIZE + VERGA_TILE_GAP : 54, right: 16 })
      }
      Column() {
        ListRow({
          iconName: entry.icon, settingsIcon: true,
          title: entry.title,
          value: this.entryValue(entry.route),
          valueDot: this.entryValueDot(entry.route),
          onTap: (): void => this.openFromRow(entry, index, this.groupEntries(group).length)
        })
      }
      .width('100%')
      .id(toolRowId(entry.route))
    }, (entry: ToolsEntry): string => entry.route)
  }
}

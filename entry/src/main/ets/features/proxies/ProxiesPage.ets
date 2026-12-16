import { AppearanceState, appAppearance } from '../../components/AppearanceState';
import { accessibility } from '@kit.AccessibilityKit';
import { common } from '@kit.AbilityKit';
import { Connection, connection } from '../../client/Connection';
import { GeneralSettingsState, generalSettingsState } from '../../client/GeneralSettings';
import { TabPage } from '../../components/TabPage';
import { FLOATING_BAR_INSET, HEADER_ACTION, PAGE_GUTTER, TAB_HEADER_HEIGHT } from '../../components/Theme';
import { generalTestUrl } from '../../shared/GeneralSettings';
import { proxyNoticeLabel } from './ProxyNotice';
import { ProfileSummary } from '../../shared/profiles/Summary';
import { ProxyBrowser } from './Proxies';
import { ProxyEmpty, ProxyEmptyKind } from './ProxyEmpty';
import { ProxyGroupList } from './ProxyGroupList';
import { ProxySkeleton } from './ProxySkeleton';
import { ProxyNoticeState, ProxyStateCard } from './ProxyStateCard';
import { ProxyToolbar } from './ProxyToolbar';

import { ProxyGroupView } from './ProxyView';
import { ProxyActionHost, ProxyActionRequest } from './ProxyActionHost';
import { PolicyCurrent, PolicyGroupRow } from './PolicyRows';
import {
  POLICY_CURRENT_CORNERS, POLICY_CURRENT_ROW_ID, PolicyOriginKind, PolicyRowOrigin, policyGroupCorners,
  policyGroupRowId, policyPrimaryGroup
} from './PolicyRowMeta';
import { PolicySection, PolicyTestButton } from './PolicyControls';
import { measureRowRect } from '../../components/RowExpandTransition';
import { VergaGlyph } from '../../components/VergaGlyph';

export interface PolicyTarget {
  profile: string;
  group: string;
  search: boolean;
}

@ComponentV2
export struct ProxiesPage {
  @Local private appStyle: AppearanceState = appAppearance;
  @Param @Require scroller: Scroller;
  @Param topInset: number = 0;
  @Param visible: boolean = false;
  @Param profileId: string = '';
  @Param summary: ProfileSummary | undefined = undefined;
  @Param profileReady: boolean = false;
  @Param profileResolving: boolean = false;
  @Param online: boolean = false;
  @Param offlineWritable: boolean = false;
  @Event onScrollDirection: (down: boolean) => void = () => {};
  @Event onOpenProfiles: () => void = () => {};
  /** 系统返回时由宿主递增，搜索开着就先收起搜索。 */
  @Param closeSearchSignal: number = 0;
  @Param transitionHostId: string = '';
  @Event onSearchingChanged: (searching: boolean) => void = (_searching: boolean): void => {};
  @Event onBrowse: (target: PolicyTarget, origin?: PolicyRowOrigin) => void =
    (_target: PolicyTarget, _origin?: PolicyRowOrigin): void => {};
  @Param @Require browser: ProxyBrowser;
  @Local private actions: ProxyActionRequest = new ProxyActionRequest();
  @Local link: Connection = connection;
  @Local general: GeneralSettingsState = generalSettingsState;
  @Local reduceMotion: boolean = true;
  @Local searchShown: boolean = false;
  @Local pageHeight: number = 0;
  private reductionListener: (enabled: boolean) => void = (enabled: boolean): void => {
    this.reduceMotion = enabled;
  };
  private availableWidth: number = 0;
  private scrollingDown: boolean = false;
  private savedProfile: string = '';
  private restoreListPending: boolean = true;
  private listOwner: string = '';

  aboutToAppear(): void {
    this.reduceMotion = accessibility.isAnimationReduceEnabledSync();
    accessibility.onAnimationReduceStateChange(this.reductionListener);
    if (!this.general.loaded) {
      this.general.load(this.getUIContext().getHostContext() as common.UIAbilityContext).catch((): void => {});
    }
    this.browser.showPolicy('');
    this.configureBrowser();
  }

  aboutToDisappear(): void {
    accessibility.offAnimationReduceStateChange(this.reductionListener);
    this.listOwner = '';
    this.browser.suspend();
  }

  @Monitor('visible', 'profileId', 'summary', 'profileReady', 'profileResolving', 'online', 'offlineWritable',
    'link.mode', 'link.bootId', 'link.coreReady', 'link.configRevision', 'general.saved')
  configureBrowser(): void {
    const transientEmpty = this.profileId === '' && this.profileResolving;
    if (!transientEmpty && this.savedProfile !== this.profileId) {
      this.savedProfile = this.profileId;
      this.restoreListPending = true;
      if (this.searchShown) { this.showSearch(false); }
    }
    this.browser.configure({
      context: this.getUIContext().getHostContext() as common.UIAbilityContext,
      profile: this.profileId, summary: this.summary, ready: this.profileReady, visible: this.visible,
      online: this.link.coreReady, offlineWritable: this.offlineWritable,
      bootId: this.link.bootId, mode: this.link.mode === '' ? 'rule' : this.link.mode,
      configRevision: this.link.configRevision,
      picker: false, initialGroup: '',
      defaultTestUrl: generalTestUrl(this.general.saved),
      resolving: this.profileResolving
    });
  }

  private toast(message: Resource): void {
    if (!this.visible || this.profileId === '') {
      return;
    }
    const ui = this.getUIContext();
    const context = ui.getHostContext();
    if (context !== undefined) {
      ui.getPromptAction().showToast({ message: context.resourceManager.getStringSync(message.id) });
    }
  }

  @Monitor('browser.notice', 'browser.noticeVersion')
  showNotice(): void {
    if (this.browser.notice !== '') {
      this.toast(proxyNoticeLabel(this.browser.notice));
    }
  }

  @Monitor('browser.loadError')
  showLoadError(): void {
    if (this.browser.loadError && this.browser.stale) {
      this.toast($r('app.string.proxy_stale'));
    }
  }

  @Monitor('browser.appearance.error')
  showPreferenceError(): void {
    if (this.browser.preferenceError) {
      this.toast($r('app.string.proxy_preferences_failed'));
    }
  }

  @Monitor('browser.appearance.style')
  applyStyle(): void {
    this.resizeNodes();
  }

  @Monitor('browser.groups')
  restoreListScroll(): void {
    if (this.restoreListPending && this.visible &&
      this.browser.groups.length > 0 && this.listOwner === 'groups') {
      this.restoreListPending = false;
      // contentStartOffset 会让首屏的原生偏移为负。直接滚到 0 会把当前卡片藏进标题栏。
      const saved = this.browser.listOffsets.get(this.profileId);
      if (saved !== undefined && saved > 0) {
        this.scroller.scrollTo({ xOffset: 0, yOffset: saved - this.contentInset() - 2, animation: false });
      }
    }
  }

  private listReady(owner: string): void {
    this.listOwner = owner;
    this.restoreListScroll();
  }

  private listRelease(owner: string): void {
    if (this.listOwner === owner) {
      this.listOwner = '';
      this.restoreListPending = true;
    }
  }

  private didScroll(offset: number, source: ScrollSource): void {
    if (this.listOwner === '') {
      return;
    }
    if (this.listOwner === 'groups') {
      const position = this.scroller.currentOffset().yOffset + offset + this.contentInset() + 2;
      this.browser.listOffsets.set(this.profileId, Math.max(0, position));
    }
    if (!this.visible || source === ScrollSource.EDGE_EFFECT) {
      return;
    }
    let down = this.scrollingDown;
    if (this.scroller.currentOffset().yOffset <= 0 && offset <= 0) {
      down = false;
    } else if ((source === ScrollSource.DRAG || source === ScrollSource.FLING) && Math.abs(offset) >= 2) {
      down = offset > 0;
    }
    if (down !== this.scrollingDown) {
      this.scrollingDown = down;
      this.onScrollDirection(down);
    }
  }

  private resizeNodes(): void {
    if (this.availableWidth > 0) {
      this.browser.resize(this.availableWidth - PAGE_GUTTER * 2 - 20);
    }
  }

  private motionEnabled(): boolean {
    return this.visible && !this.reduceMotion;
  }

  @Computed
  get primary(): ProxyGroupView | undefined {
    return policyPrimaryGroup(this.browser.groups, this.link.mode);
  }

  @Computed
  get testing(): boolean {
    return this.browser.groups.some((group: ProxyGroupView): boolean => group.testing);
  }

  private browse(group: ProxyGroupView | undefined, search: boolean = false): void {
    if (group !== undefined && group.profile === this.profileId && this.visible) {
      this.onBrowse({ profile: group.profile, group: group.name, search: search });
    }
  }

  private browseFromOrigin(group: ProxyGroupView | undefined, kind: PolicyOriginKind, search: boolean = false): void {
    if (group === undefined || group.profile !== this.profileId || !this.visible) {
      return;
    }
    const target: PolicyTarget = { profile: group.profile, group: group.name, search: search };
    if (this.reduceMotion || this.transitionHostId === '') {
      this.onBrowse(target);
      return;
    }
    const rowId = kind === 'current' ? POLICY_CURRENT_ROW_ID : policyGroupRowId(group.name);
    const corners = kind === 'current' ? POLICY_CURRENT_CORNERS : policyGroupCorners(group.first, group.last);
    const rect = measureRowRect(this.getUIContext(), rowId, this.transitionHostId, corners);
    if (rect === undefined) {
      this.onBrowse(target);
      return;
    }
    const origin: PolicyRowOrigin = {
      kind: kind,
      profile: group.profile,
      groupName: group.name,
      rowId: rowId,
      rect: rect,
      snapshot: group
    };
    this.onBrowse(target, origin);
  }

  @Builder
  private titleToolbar() {
    if (this.searchShown) {
      ProxyToolbar({
        browser: this.browser,
        active: this.visible,
        motionEnabled: !this.reduceMotion,
        searching: this.searchShown,
        onSearch: (shown: boolean): void => this.showSearch(shown)
      })
    } else {
      Row({ space: 10 }) {
        Text($r('app.string.tab_proxies')).fontFamily(this.appStyle.fontFamily).fontSize(27)
          .lineHeight(38).letterSpacing(-0.3).fontWeight(FontWeight.Bold)
          .fontColor(this.appStyle.isDark ? $r('sys.color.font_primary') : '#191B2E')
          .layoutWeight(1).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        if (this.profileId !== '' && this.primary !== undefined) {
          Button({ type: ButtonType.Circle }) {
            VergaGlyph({ source: $r('app.media.px_search'), edge: 21,
              ink: this.appStyle.isDark ? $r('sys.color.icon_primary') : '#191B2E' })
          }
          .stateEffect(false).attributeModifier(this.appStyle.buttonLight())
          .attributeModifier(HEADER_ACTION).backgroundColor(this.appStyle.palette.cardBackground)
          .accessibilityText($r('app.string.proxy_search')).id('policy-search')
          .onClick((): void => this.browse(this.primary, true))
          .gesture(LongPressGesture().onAction((): void => this.showSearch(true)))
          PolicyTestButton({ testing: this.testing, onTest: (): void => this.browser.test('') })
        }
      }
      .width('100%').height(TAB_HEADER_HEIGHT).padding({ left: 20, right: 20 })
    }
  }

  @Builder
  private overview() {
    List({ scroller: this.scroller }) {
      if (this.noticeState() !== '') {
        ListItem() {
          ProxyStateCard({ kind: this.noticeState(), available: !this.link.modePending && !this.link.busy,
            onRuleMode: (): void => { this.useRuleMode(); } }).margin({ bottom: 12 })
        }
      }
      if (this.primary !== undefined) {
        ListItem() {
          Column() {
            PolicyCurrent({ group: this.primary, motion: this.motionEnabled(),
              onOpen: (): void => this.browseFromOrigin(this.primary, 'current'),
              onSearch: (): void => this.browseFromOrigin(this.primary, 'current', true) })
          }
          .width('100%')
          .id(POLICY_CURRENT_ROW_ID)
        }
      }
      ListItem() {
        PolicySection({ caption: $r('app.string.policy_groups'), action: $r('app.string.dash_test_all'),
          busy: this.testing, onPress: (): void => this.browser.test('') }).margin({ top: 16 })
      }
      LazyForEach(this.browser.source, (group: ProxyGroupView): void => {
        ListItem() {
          Column() {
            PolicyGroupRow({ group: group, motion: this.motionEnabled(),
              first: group.first, last: group.last, primary: this.primary === group,
              onOpen: (): void => this.browseFromOrigin(group, 'group') })
          }
          .width('100%')
          .id(policyGroupRowId(group.name))
        }
      }, (group: ProxyGroupView): string => group.key)
    }
    .width('100%').layoutWeight(1).padding({ left: 20, right: 20 })
    .contentStartOffset(this.contentInset() + 2)
    .contentEndOffset(this.appStyle.floating ? FLOATING_BAR_INSET : 16)
    .cachedCount(3).scrollBar(BarState.Off).edgeEffect(EdgeEffect.Spring)
    .onWillScroll((offset: number, _state: ScrollState, source: ScrollSource): void => {
      if (this.listOwner === 'groups') { this.didScroll(offset, source); }
    })
    .onAppear((): void => this.listReady('groups'))
    .onDisAppear((): void => this.listRelease('groups'))
  }

  private emptyKind(): ProxyEmptyKind {
    if (this.profileId === '') {
      return 'noProfile';
    }
    if (this.browser.query.trim() !== '') {
      return 'noMatch';
    }
    if (!this.link.coreReady) {
      return 'coreIdle';
    }
    return this.browser.loadError ? 'failed' : 'noGroups';
  }

  // 直连模式优先说明；否则只在没连接、但选择仍能保存时提示。
  private noticeState(): ProxyNoticeState {
    if (this.link.mode === 'direct') {
      return 'direct';
    }
    return !this.link.connected && !this.link.busy && !this.link.coreStarting &&
      (this.browser.online || this.browser.offlineWritable) ? 'offline' : '';
  }

  private async useRuleMode(): Promise<void> {
    try {
      await this.link.changeMode('rule');
      this.toast($r('app.string.proxy_rule_switched'));
    } catch (e) {
      this.toast($r('app.string.dash_mode_failed'));
    }
  }

  @Monitor('closeSearchSignal')
  closeSearchOnBack(): void {
    if (this.searchShown) {
      this.showSearch(false);
    }
  }

  private setSearchShown(shown: boolean): void {
    if (this.searchShown !== shown) {
      this.searchShown = shown;
      this.onSearchingChanged(shown);
    }
  }

  private showSearch(shown: boolean): void {
    this.setSearchShown(shown);
    this.browser.showPolicy(shown ? undefined : '');
  }

  private contentInset(): number {
    return this.topInset + TAB_HEADER_HEIGHT;
  }

  @Builder
  private pageContent() {
    Column() {
      if (this.browser.groups.length === 0) {
        List({ scroller: this.scroller }) {
          ListItem() {
            if (!this.browser.loadError && (
              this.browser.loading ||
              (this.profileId === '' && this.profileResolving) ||
              (this.profileId !== '' && (!this.browser.settled || !this.profileReady))
            )) {
              ProxySkeleton({ motionEnabled: this.motionEnabled() })
            } else {
              Column() {
                ProxyEmpty({
                  kind: this.emptyKind(), motion: !this.reduceMotion, visible: this.visible,
                  available: !this.link.coreStarting,
                  onProfiles: (): void => this.onOpenProfiles(),
                  onStart: (): void => { this.browser.startCore(); },
                  onRetry: (): void => { this.browser.refresh(); }
                })
              }
              .width('100%')
              .height(Math.max(0, this.pageHeight - this.contentInset()))
            }
          }
        }
        .layoutWeight(1)
        .width('100%')
        .padding({ left: PAGE_GUTTER, right: PAGE_GUTTER })
        .safeAreaPadding({ top: this.contentInset() })
        .contentStartOffset(0)
        .contentEndOffset((this.appStyle.floating ? FLOATING_BAR_INSET : 16))
        .clipContent(ContentClipMode.BOUNDARY)
        .edgeEffect(EdgeEffect.Spring)
        .onWillScroll((offset: number, _state: ScrollState, source: ScrollSource): void => {
          if (this.listOwner === 'empty') { this.didScroll(offset, source); }
        })
        .onAppear((): void => this.listReady('empty'))
        .onDisAppear((): void => this.listRelease('empty'))
      } else if (!this.searchShown) {
        this.overview()
      } else {
        ProxyGroupList({
          browser: this.browser, scroller: this.scroller, active: this.visible,
          contentInset: this.contentInset(),
          notice: this.noticeState(),
          modeBusy: this.link.modePending || this.link.busy,
          onRuleMode: (): void => { this.useRuleMode(); },
          motionEnabled: !this.reduceMotion,
          onNodeActions: (group: string, node: string): void => { this.actions.open(group, node); },
          onScrollerReady: (): void => this.listReady('search'),
          onScrollerRelease: (): void => this.listRelease('search'),
          onListScroll: (offset: number, source: ScrollSource) => this.didScroll(offset, source)
        })
          .layoutWeight(1)
      }
    }
    .width('100%')
    .height('100%')
    .onSizeChange((_before: SizeOptions, after: SizeOptions): void => {
      this.availableWidth = Number(after.width);
      this.pageHeight = Number(after.height);
      this.resizeNodes();
    })
  }

  build() {
    ProxyActionHost({ browser: this.browser, request: this.actions, visible: this.visible }) {
      TabPage({
        title: $r('app.string.tab_proxies'),
        noProfile: this.profileId === '' && !this.profileResolving, proxyPanel: true, motion: !this.reduceMotion,
        visible: this.visible,
        onEmptyAction: (): void => this.onOpenProfiles(),
        scroller: this.scroller,
        topInset: this.topInset,
        contentOwnsScroll: true,
        customTitle: true,
        titleContent: (): void => this.titleToolbar(),
        content: (): void => this.pageContent()
      })
    }
  }
}

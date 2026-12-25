import { AppearanceState, appAppearance } from '../../components/AppearanceState';
import { ScrollDestination } from '../../components/ScrollDestination';
import { HEADER_ACTION } from '../../components/Theme';
import { VergaGlyph } from '../../components/VergaGlyph';
import { PolicySection, PolicyTestButton } from './PolicyControls';
import { policyName } from './PolicyLabels';
import { PolicyNodeRow } from './PolicyRows';
import { ProxyBrowser } from './Proxies';
import { PolicyTarget } from './ProxiesPage';
import { ProxyActionHost, ProxyActionRequest } from './ProxyActionHost';
import { copyProxyStyle } from './ProxyLogic';
import { ProxyGroupView, ProxyNodeRow, ProxyNodeView } from './ProxyView';

const QUERY_INPUT = 'policy-node-input';

@ComponentV2
export struct PolicyNodesPage {
  @Local private ui: AppearanceState = appAppearance;
  @Param @Require browser: ProxyBrowser;
  @Param @Require target: PolicyTarget;
  @Param foreground: boolean = false;
  @Param reduceMotion: boolean = false;
  @Event onClose: () => void = (): void => {};
  @Local private shown: boolean = false;
  @Local private actions: ProxyActionRequest = new ProxyActionRequest();
  private scroller: Scroller = new Scroller();
  private listBound: boolean = false;
  private waitingFor: string = '';
  private focused: boolean = false;

  @Computed
  get group(): ProxyGroupView | undefined {
    return this.browser.groups.find((group: ProxyGroupView): boolean =>
      group.name === this.target.group && group.profile === this.target.profile);
  }

  aboutToAppear(): void {
    this.browser.showPolicy(this.target.group);
  }

  aboutToDisappear(): void {
    this.waitingFor = '';
    this.browser.showPolicy('');
  }

  private close(): void {
    if (!this.shown) { return; }
    this.shown = false;
    this.onClose();
  }

  @Monitor('browser.groups', 'browser.settledOperation', 'foreground', 'shown')
  syncPage(): void {
    if (!this.shown || !this.foreground) { return; }
    // 只有本页提交的选择落定才返回。配置更新移除了该组时，也不能再操作同名旧节点。
    if (this.group === undefined || (this.waitingFor !== '' && this.waitingFor === this.browser.settledOperation)) {
      this.close();
    }
  }

  private show(): void {
    this.shown = true;
    if (this.target.search && !this.focused) {
      this.focused = true;
      try {
        this.getUIContext().getFocusController().requestFocus(QUERY_INPUT);
      } catch (_error) {
        this.focused = false;
      }
    }
  }

  private select(node: ProxyNodeView): void {
    const group = this.group;
    if (group === undefined || !node.selectable || node.pending || !group.nodes.includes(node)) { return; }
    if (group.type === 'Selector' && node.selected && !group.nodes.some((item: ProxyNodeView): boolean => item.pending)) {
      this.close();
      return;
    }
    this.waitingFor = this.browser.choose(group.name, node.id);
  }

  private handleBack(): boolean {
    if (this.browser.query !== '') {
      this.browser.setQuery('');
      return true;
    }
    return false;
  }

  private sort(): void {
    const style = copyProxyStyle(this.browser.style);
    style.sortType = style.sortType === 'delay' ? 'none' : 'delay';
    this.browser.changeStyle(style);
    if (this.listBound) { this.scroller.scrollToIndex(0, false, ScrollAlign.START); }
  }

  @Builder
  private heading() {
    Row({ space: 10 }) {
      Button({ type: ButtonType.Circle }) {
        VergaGlyph({ source: $r('app.media.sub_back'), edge: 22,
          ink: this.ui.isDark ? $r('sys.color.icon_primary') : '#191B2E' })
      }
      .stateEffect(false).attributeModifier(this.ui.buttonLight())
      .attributeModifier(HEADER_ACTION).backgroundColor(this.ui.palette.cardBackground)
      .accessibilityText($r('app.string.sub_back')).id('policy-back').onClick((): void => this.close())
      Text(policyName(this.target.group)).fontFamily(this.ui.fontFamily).fontSize(22).lineHeight(32)
        .fontWeight(FontWeight.Bold).fontColor(this.ui.isDark ? $r('sys.color.font_primary') : '#191B2E')
        .layoutWeight(1).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
      PolicyTestButton({ singleGroup: true, testing: this.group?.testing ?? false,
        onTest: (): void => { if (this.group !== undefined) { this.browser.test(this.group.name); } } })
    }
    .width('100%').height('100%').padding({ left: 20, right: 20 })
  }

  @Builder
  private search() {
    Row({ space: 9 }) {
      VergaGlyph({ source: $r('app.media.px_find'), edge: 18,
        ink: this.ui.isDark ? $r('sys.color.font_secondary') : '#656A81' })
      TextInput({ text: this.browser.query, placeholder: $r('app.string.policy_find') })
        .id(QUERY_INPUT).layoutWeight(1).height(45).padding(0).backgroundColor(Color.Transparent)
        .fontFamily(this.ui.fontFamily).fontSize(15).fontColor(this.ui.isDark ? $r('sys.color.font_primary') : '#191B2E')
        .placeholderColor(this.ui.isDark ? $r('sys.color.font_secondary') : '#82869B')
        .cancelButton({ style: CancelButtonStyle.INPUT }).enterKeyType(EnterKeyType.Search)
        .onChange((value: string): void => {
          if (this.browser.query !== value) { this.browser.setQuery(value); }
        })
    }
    .width('100%').height(45).padding({ left: 17, right: 12 }).borderRadius(24)
    .backgroundColor(this.ui.isDark ? this.ui.palette.track : '#EAECF4')
  }

  @Builder
  private rows(group: ProxyGroupView) {
    List({ scroller: this.scroller }) {
      ListItem() { this.search() }
      ListItem() {
        PolicySection({ caption: $r('app.string.dash_node_count', group.rowCount), sorting: true,
          action: this.browser.style.sortType === 'delay' ?
            $r('app.string.policy_default_order') : $r('app.string.policy_delay_order'),
          onPress: (): void => this.sort() }).margin({ top: 16 })
      }
      if (group.rowCount === 0) {
        ListItem() {
          Text(this.browser.query.trim() === '' ? $r('app.string.proxy_group_empty') : $r('app.string.proxy_search_empty'))
            .fontFamily(this.ui.fontFamily).fontSize(14).fontColor($r('sys.color.font_secondary'))
            .width('100%').height(72).textAlign(TextAlign.Center)
            .borderRadius(24).backgroundColor(this.ui.palette.cardBackground)
        }
      }
      LazyForEach(group.rows, (row: ProxyNodeRow): void => {
        ListItem() {
          PolicyNodeRow({ node: row.nodes[0], motion: this.shown && this.foreground && !this.reduceMotion,
            first: row.first, last: row.last,
            onSelect: (): void => this.select(row.nodes[0]),
            onActions: (): void => this.actions.open(group.name, row.nodes[0].id),
            onTest: (): void => this.browser.test(group.name, row.nodes[0].id) })
        }
      }, (row: ProxyNodeRow): string => row.key)
    }
    .width('100%').height('100%').padding({ left: 20, right: 20 })
    .contentStartOffset(12).contentEndOffset(28).cachedCount(4).scrollBar(BarState.Off)
    .clipContent(ContentClipMode.SAFE_AREA).edgeEffect(EdgeEffect.Spring)
    .onAppear((): void => { this.listBound = true; })
    .onDisAppear((): void => { this.listBound = false; })
  }

  build() {
    ScrollDestination({ customBack: true, heading: (): void => this.heading(),
      pageShown: (): void => this.show(), pageHidden: (): void => { this.shown = false; },
      handleBack: (): boolean => this.handleBack() }) {
      ProxyActionHost({ browser: this.browser, request: this.actions, visible: this.foreground && this.shown }) {
        if (this.group !== undefined) { this.rows(this.group) }
      }
    }
  }
}

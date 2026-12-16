import { VERGA_TILE_GAP, VERGA_TILE_SIZE } from '../../components/VergaTile';
import { common } from '@kit.AbilityKit';
import { appUpdateState, AppUpdateState } from '../../client/AppUpdate';
import { BackgroundKeep, backgroundKeep } from '../../client/BackgroundKeep';
import { Connection, connection } from '../../client/Connection';
import { DiagnosticStats, diagnosticStats } from '../../client/Diagnostics';
import { GeneralSettingsState, generalSettingsState } from '../../client/GeneralSettings';
import { TrafficUsage, trafficUsage } from '../../client/TrafficUsage';
import { AppearanceState, appAppearance } from '../../components/AppearanceState';
import { HeaderSearch } from '../../components/HeaderSearch';
import { IllustratedEmpty } from '../../components/IllustratedEmpty';
import { ListRow } from '../../components/ListRow';
import { uiResourceText } from '../../components/ResourceText';
import { measureRowRect, rowCornerRadii } from '../../components/RowExpandTransition';
import { TabPage } from '../../components/TabPage';
import { TAB_HEADER_HEIGHT } from '../../components/Theme';
import { ToolsOverview } from './ToolsOverview';
import { SettingsSection } from './SettingsSection';
import {
  TOOL_SECTION_RADIUS, ToolGroup, ToolRowOrigin, ToolsEntry, toolEntryValue, toolEntryValueDot, toolGroupEntries, toolRowId
} from './ToolRowMeta';
import { ToolRoute } from './ToolRoutes';
import {
  buildToolSearchIndex, filterToolSearchItems, splitToolHighlight, ToolHighlightSegment, ToolSearchItem
} from './ToolSearchIndex';
import { toolsSummary, ToolsSummaryState } from './ToolsSummary';
import { SymbolIcon } from '../../components/SymbolIcon';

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
  @Local private searching: boolean = false;
  @Local private searchQuery: string = '';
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

  aboutToAppear(): void {
    this.syncVisibility();
  }

  aboutToDisappear(): void {
    this.stats.stop('tools');
    this.usage.stop('tools');
  }

  @Monitor('closeSearchSignal')
  handleCloseSearchSignal(): void {
    if (this.searching) {
      this.setSearchOpen(false);
    }
  }

  @Monitor('visible', 'conn.coreReady', 'conn.hostState', 'conn.bootId', 'conn.configRevision')
  syncVisibility(): void {
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext | undefined;
    if (context === undefined) {
      return;
    }
    const ready = this.conn.coreReady && this.conn.hostState === 'running';
    this.stats.observe(context.filesDir, this.visible, ready, this.conn.bootId, this.conn.configRevision, 'tools');
    this.usage.observe(context.filesDir, this.visible, ready, this.conn.bootId, 'tools');
    if (this.visible) {
      this.summary.refresh(context).catch((): void => {});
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

  private groupEntries(group: ToolGroup): ToolsEntry[] {
    return toolGroupEntries(group, this.general.saved.captureLogs);
  }

  private entryValue(route: ToolRoute): ResourceStr {
    return toolEntryValue(route, this.conn, this.keep, this.stats,
      this.usage, this.updates, this.summary);
  }

  private entryValueDot(route: ToolRoute): ResourceColor | undefined {
    return toolEntryValueDot(route, this.conn, this.keep, this.stats, this.updates);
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
  Content() {
    if (this.searchQuery.trim() !== '') {
      this.SearchResults(this.filteredSearchItems())
    } else {
      Column({ space: 18 }) {
        Column({ space: 12 }) {
          ToolsOverview({
            conn: this.conn, usage: this.usage, stats: this.stats,
            captureLogs: this.general.saved.captureLogs,
            reduceMotion: this.reduceMotion,
            onOpen: (route: ToolRoute): void => this.openDirectly(route)
          })
          SettingsSection({
            sectionRadius: TOOL_SECTION_RADIUS,
            rows: (): void => this.Rows(ToolGroup.Daily)
          })
        }
        .width('100%')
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
    TabPage({
      customTitle: true, gutter: TOOLS_INSET,
      titleContent: (): void => this.Toolbar(),
      topInset: this.topInset,
      scroller: this.scroller,
      onScrollDirection: (down: boolean): void => this.onScrollDirection(down),
      content: (): void => this.Content()
    })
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

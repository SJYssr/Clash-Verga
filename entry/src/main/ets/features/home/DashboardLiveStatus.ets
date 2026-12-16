import { common } from '@kit.AbilityKit';
import { connection, Connection } from '../../client/Connection';
import { ControllerSocket, ControllerSocketState } from '../../client/ControllerSocket';
import { parseGeoEvent } from '../../client/GeoResources';
import { AppearanceState, appAppearance } from '../../components/AppearanceState';
import { formatBytes } from '../../components/Format';
import { ListRow } from '../../components/ListRow';
import { CARD_RADIUS, HEADER_ACTION, HEADER_ICON_SIZE, PAGE_GUTTER } from '../../components/Theme';
import { GeoResourceStatus } from '../../shared/GeoResources';
import { SymbolIcon } from '../../components/SymbolIcon';

@ComponentV2
export struct DashboardLiveStatus {
  @Param visible: boolean = false;
  @Event onOpenResources: () => void = (): void => {};
  @Local private appStyle: AppearanceState = appAppearance;
  @Local private conn: Connection = connection;
  @Local private expanded: boolean = false;
  @Local private resources: GeoResourceStatus[] = [];
  @Local private resourceError: boolean = false;
  @Local private openResources: boolean = false;
  private mounted: boolean = false;
  private socket?: ControllerSocket;
  private observedBoot: string = '';
  private resourceRevision: number = -1;
  private context = this.getUIContext().getHostContext() as common.UIAbilityContext;

  aboutToAppear(): void {
    this.mounted = true;
    this.observeGeo();
  }

  aboutToDisappear(): void {
    this.mounted = false;
    this.stopGeo();
  }

  @Monitor('visible', 'conn.coreReady', 'conn.bootId')
  observeGeo(): void {
    const boot = this.mounted && this.visible && this.conn.coreReady ? this.conn.bootId : '';
    if (!this.visible) { this.expanded = false; }
    if (this.observedBoot === boot) { return; }
    this.stopGeo();
    if (boot !== '') { this.startGeo(boot); }
  }

  private stopGeo(): void {
    const socket = this.socket;
    this.socket = undefined;
    socket?.stop();
    this.observedBoot = '';
    this.resourceRevision = -1;
    this.resources = [];
    this.resourceError = false;
  }

  private startGeo(boot: string): void {
    this.observedBoot = boot;
    const socket = new ControllerSocket('/arkclash/geo/events', (text: string): void => {
      if (this.socket !== socket) { return; }
      try {
        const snapshot = parseGeoEvent(text);
        if (snapshot.bootId !== boot || snapshot.revision <= this.resourceRevision) { return; }
        this.resourceRevision = snapshot.revision;
        this.resources = snapshot.items;
        this.resourceError = false;
      } catch (_error) {
        socket.fail('geo_invalid_data');
      }
    }, (state: ControllerSocketState): void => {
      if (this.socket !== socket || state === 'open' || state === 'connecting') { return; }
      this.resources = [];
      this.resourceRevision = -1;
      this.resourceError = state === 'failed' || state === 'closed';
    });
    this.socket = socket;
    socket.start(this.context.filesDir);
  }

  private startCore(): void {
    this.conn.ensureReady(this.context).catch((): void => {
      if (this.visible && this.expanded) {
        this.getUIContext().getPromptAction().showToast({ message: $r('app.string.dash_start_failed') });
      }
    });
  }

  @Computed
  get downloads(): GeoResourceStatus[] {
    return this.resources.filter((item: GeoResourceStatus): boolean => item.phase !== 'idle');
  }

  @Computed
  get failures(): GeoResourceStatus[] {
    return this.resources.filter((item: GeoResourceStatus): boolean => item.outcome === 'failed');
  }

  // 有资源任务时标题栏才多出这个入口；内核启动瞬间的未就绪不算，避免冷启动时闪现。
  @Computed
  get noticeCount(): number {
    return this.downloads.length + this.failures.length;
  }

  @Computed
  get statusCount(): number {
    return this.noticeCount + (this.conn.coreReady ? 0 : 1);
  }

  private coreLabel(): ResourceStr {
    if (this.conn.coreStarting) { return $r('app.string.live_status_core_starting'); }
    if (!this.conn.coreReady) {
      return this.conn.hostState === 'stopped' ? $r('app.string.live_status_core_stopped') :
        $r('app.string.live_status_core_unknown');
    }
    return this.conn.coreVersion === '' ? $r('app.string.live_status_core_ready') : `mihomo ${this.conn.coreVersion}`;
  }

  private resourceLabel(): ResourceStr {
    if (this.resourceError) { return $r('app.string.live_status_resources_unavailable'); }
    if (this.downloads.length > 0) { return $r('app.string.live_status_resources_active', this.downloads.length); }
    if (this.failures.length > 0) { return $r('app.string.live_status_resources_failed', this.failures.length); }
    return '';
  }

  @Builder
  DownloadRow(item: GeoResourceStatus) {
    Column({ space: 6 }) {
      Row({ space: 12 }) {
        Text(item.id.toUpperCase()).layoutWeight(1).fontSize(15)
        Text(item.phase === 'queued' ? $r('app.string.geo_queued') : (item.totalBytes ?? 0) > 0 ?
          $r('app.string.live_status_bytes_total', formatBytes(item.receivedBytes ?? 0), formatBytes(item.totalBytes ?? 0)) :
          $r('app.string.live_status_bytes_received', formatBytes(item.receivedBytes ?? 0)))
          .fontSize(13).fontColor($r('sys.color.font_secondary')).fontFeature('"tnum" on')
      }.width('100%')
      if (item.phase === 'updating' && (item.totalBytes ?? 0) > 0) {
        Progress({ value: Math.min(item.receivedBytes ?? 0, item.totalBytes ?? 0), total: item.totalBytes })
          .width('100%').color(this.appStyle.palette.brand)
      }
    }.width('100%').padding({ left: 16, right: 16, top: 10, bottom: 12 })
  }

  @Builder
  StatusSheet() {
    Scroll() {
      Column({ space: 12 }) {
        Column() {
          ListRow({ title: $r('app.string.about_core'), value: this.coreLabel(), chevron: false })
          if (!this.conn.coreReady && !this.conn.coreStarting && !this.conn.busy) {
            ListRow({ title: $r('app.string.live_status_start_core'), onTap: (): void => this.startCore() })
          }
        }.width('100%').borderRadius(CARD_RADIUS).backgroundColor(this.appStyle.palette.cardBackground)
        Column() {
          ListRow({ title: $r('app.string.tools_resources'), value: this.resourceLabel(), onTap: (): void => {
            this.openResources = true;
            this.expanded = false;
          } })
          Repeat(this.downloads).each((item: RepeatItem<GeoResourceStatus>): void => {
            this.DownloadRow(item.item)
          }).key((item: GeoResourceStatus): string => item.operationId)
          ForEach(this.failures, (item: GeoResourceStatus) => {
            ListRow({ title: item.id.toUpperCase(), value: $r('app.string.live_status_resource_failed'),
              chevron: false })
          }, (item: GeoResourceStatus): string => item.operationId)
        }.width('100%').borderRadius(CARD_RADIUS).backgroundColor(this.appStyle.palette.cardBackground)
      }.width('100%').padding({ left: PAGE_GUTTER, right: PAGE_GUTTER, top: 12, bottom: 24 })
    }.width('100%').align(Alignment.Top).scrollBar(BarState.Off)
  }

  build() {
    Button({ type: ButtonType.Circle }) {
      Stack() {
        Stack({ alignContent: Alignment.TopEnd }) {
          SymbolIcon({ symbol: this.conn.coreStarting ? $r('sys.symbol.waveform_path_ecg_square') :
            !this.conn.coreReady ? $r('sys.symbol.exclamationmark_circle') :
            this.downloads.length > 0 ? $r('sys.symbol.arrow_down_to_line') : $r('sys.symbol.checkmark_circle'), iconSize: HEADER_ICON_SIZE, iconColor: this.conn.coreReady ? this.appStyle.palette.brand : $r('sys.color.icon_primary') })
          if (this.statusCount > 0) {
            Text(this.statusCount.toString()).fontSize(9).fontWeight(600)
              .fontColor(this.appStyle.palette.onBrand).backgroundColor(this.appStyle.palette.brand)
              .borderRadius(8).padding({ left: 4, right: 4, top: 1, bottom: 1 }).offset({ x: 6, y: -4 })
          }
        }
      }
      .width('100%')
      .height('100%')
      .borderRadius(20)
      .backgroundColor($r('sys.color.comp_background_tertiary'))
    }
    .attributeModifier(HEADER_ACTION)
    .backgroundColor(Color.Transparent)
    .stateEffect(false).attributeModifier(this.appStyle.buttonLight())
    // 抽屉打开期间保持挂载，通知清零时抽屉不会被连带关掉。
    .visibility(this.noticeCount > 0 || this.expanded ? Visibility.Visible : Visibility.None)
    .accessibilityText(this.statusCount > 0 ? $r('app.string.live_status_count', this.statusCount) :
      $r('app.string.live_status_title'))
    .onClick((): void => { this.expanded = true; })
    .bindSheet($$this.expanded, this.StatusSheet, {
      scrollSizeMode: ScrollSizeMode.CONTINUOUS,
      title: { title: $r('app.string.live_status_title') }, height: SheetSize.LARGE, showClose: true,
      systemMaterial: this.appStyle.sheetMaterial(),
      onDisappear: (): void => {
        if (this.openResources) { this.openResources = false; this.onOpenResources(); }
      }
    })
  }
}

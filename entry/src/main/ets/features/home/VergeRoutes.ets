import { common } from '@kit.AbilityKit';
import { AppearanceState, appAppearance } from '../../components/AppearanceState';
import { SymbolIcon } from '../../components/SymbolIcon';
import { DASHBOARD_CARD } from '../../components/Theme';
import { connection, Connection } from '../../client/Connection';
import { getMainGroup, GroupSummary } from '../../client/Controller';
import { generalSettingsState, GeneralSettingsState } from '../../client/GeneralSettings';
import { getSharedProxyDelay, proxyDelayState, ProxyDelayState, readOfflineProxies,
  observeProxySelections, ProxySelectionChange } from '../../client/Proxies';
import { generalTestUrl } from '../../shared/GeneralSettings';
import { ProfileSummary } from '../../shared/profiles/Summary';
import { displayNodeText } from '../../components/NodeRegion';
import { savedMainGroup, VergeImport } from './VergeModel';

@ComponentV2
export struct VergeRoutes {
  @Local private ui: AppearanceState = appAppearance;
  @Local private conn: Connection = connection;
  @Local private general: GeneralSettingsState = generalSettingsState;
  @Local private delays: ProxyDelayState = proxyDelayState;
  @Local private group?: GroupSummary;
  @Param visible: boolean = false;
  @Param interactive: boolean = true;
  @Param profile: string = '';
  @Param name: string = '';
  @Param ready: boolean = false;
  @Param loaded: boolean = false;
  @Param summary: ProfileSummary | undefined = undefined;
  @Param scanAvailable: boolean = false;
  @Param latencyTesting: boolean = false;
  @Param latencyRevision: number = 0;
  @Event onImport: (source: VergeImport) => void = (_source: VergeImport): void => {};
  @Event onOpenProfiles: () => void = (): void => {};
  @Event onOpenNodes: (group: string) => void = (_group: string): void => {};
  @Event onTest: (group: string) => void = (_group: string): void => {};
  private context = this.getUIContext().getHostContext() as common.UIAbilityContext;
  private generation: number = 0;
  private mounted: boolean = false;
  private detach?: () => void;
  private lastTarget: string = '';

  aboutToAppear(): void {
    this.mounted = true;
    this.detach = observeProxySelections((change: ProxySelectionChange): void => {
      if (change.identity.profile === this.profile) { this.reload(); }
    });
    this.reload();
  }

  aboutToDisappear(): void {
    this.mounted = false;
    this.generation++;
    this.detach?.();
  }

  @Monitor('visible', 'ready', 'profile', 'summary', 'conn.bootId', 'conn.mode', 'conn.routeRevision',
    'conn.coreReady', 'conn.configRevision', 'latencyRevision', 'general.saved')
  reload(): void {
    const generation = ++this.generation;
    const target = JSON.stringify([this.profile, this.conn.bootId, this.conn.configRevision, this.conn.mode]);
    if (target !== this.lastTarget || !this.ready) {
      this.group = undefined;
      this.lastTarget = target;
    }
    if (!this.mounted || !this.visible || !this.ready || this.profile === '' || this.conn.mode === 'direct') {
      return;
    }
    this.readGroup().then((group?: GroupSummary): void => {
      if (this.mounted && generation === this.generation) { this.group = group; }
    }).catch((): void => {
      if (this.mounted && generation === this.generation) { this.group = undefined; }
    });
  }

  private async readGroup(): Promise<GroupSummary | undefined> {
    if (this.conn.coreReady) {
      return getMainGroup(this.context.filesDir, generalTestUrl(this.general.saved));
    }
    if (this.summary === undefined) { return undefined; }
    return savedMainGroup(await readOfflineProxies(this.context.filesDir, this.profile, this.summary,
      this.conn.mode || 'rule', false));
  }

  @Computed
  get delay(): number {
    if (!this.conn.coreReady || !this.group) { return 0; }
    if (this.delays.version > 0 && this.group.testUrl !== '' && this.group.nodeId !== '') {
      return getSharedProxyDelay(this.conn.bootId, this.conn.configRevision,
        this.group.testUrl, this.group.nodeId) ?? this.group.delay;
    }
    return this.group.delay;
  }

  private delayText(): ResourceStr {
    if (this.delay < 0) {
      return this.delay === -1 ? $r('app.string.proxy_test_timeout') : $r('app.string.proxy_test_failed');
    }
    return this.delay > 0 ? this.delay.toString() + ' ms' : $r('app.string.verge_untested');
  }

  private nodeText(): ResourceStr {
    if (this.conn.mode === 'direct') { return $r('app.string.verge_net_direct'); }
    if (this.group && this.group.node) { return displayNodeText(this.group.node); }
    return this.summary && this.summary.groups.length > 0 ?
      $r('app.string.verge_unknown_node') : $r('app.string.verge_choose');
  }

  private open(first: boolean): void {
    if (!this.interactive || !this.loaded) { return; }
    if (!this.ready) {
      this.onImport(first ? 'file' : this.scanAvailable ? 'scan' : 'link');
    } else if (first) {
      this.onOpenProfiles();
    } else {
      this.onOpenNodes(this.group?.group ?? '');
    }
  }

  @Builder
  Line(first: boolean) {
    Row({ space: 6 }) {
      Button({ type: ButtonType.Normal, buttonStyle: ButtonStyleMode.TEXTUAL }) {
        Row({ space: 12 }) {
          Stack() {
            SymbolIcon({
              symbol: this.ready ? (first ? $r('sys.symbol.cloud') : $r('sys.symbol.paperplane')) :
                (first ? $r('sys.symbol.folder') : this.scanAvailable ? $r('sys.symbol.qrcode') : $r('sys.symbol.link')),
              iconSize: 21, iconColor: this.ui.palette.brand
            })
          }.width(38).height(38).borderRadius(13).backgroundColor(this.ui.palette.brandSoft)
          Column({ space: 3 }) {
            Text(this.ready ? (first ? $r('app.string.verge_current_subscription') : $r('app.string.verge_selected_node')) :
              (first ? $r('app.string.verge_file') :
                this.scanAvailable ? $r('app.string.verge_scan') : $r('app.string.verge_qr_link')))
              .fontFamily(this.ui.fontFamily)
              .fontSize(this.ready ? 12 : 16).fontWeight(this.ready ? 400 : 500)
              .fontColor(this.ready ? $r('sys.color.font_secondary') : $r('sys.color.font_primary'))
              .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
            Text(this.ready ? (first ? this.name : this.nodeText()) :
              (first ? $r('app.string.verge_file_detail') : this.scanAvailable ?
                $r('app.string.verge_scan_detail') : $r('app.string.action_add_subscription')))
              .fontFamily(this.ui.fontFamily)
              .fontSize(this.ready ? 16 : 12).fontWeight(this.ready ? 500 : 400)
              .fontColor(this.ready ? $r('sys.color.font_primary') : $r('sys.color.font_secondary'))
              .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)
          if (first && this.ready && this.summary && this.summary.proxies >= 0) {
            Text($r('app.string.verge_node_count', this.summary.proxies))
              .fontSize(12).fontColor($r('sys.color.font_secondary')).maxLines(1)
              .constraintSize({ maxWidth: '35%' }).textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          SymbolIcon({ symbol: $r('sys.symbol.chevron_right'), iconSize: 15, iconColor: $r('sys.color.icon_secondary') })
        }.width('100%')
      }
      .stateEffect(false).attributeModifier(this.ui.buttonLight('inline'))
      .id(first ? 'verga-profile-row' : 'verga-node-row')
      .backgroundColor(Color.Transparent).layoutWeight(1).height(65).borderRadius(15).padding(0)
      .onClick((): void => this.open(first))
      if (!first && this.ready && this.conn.connected && this.conn.mode !== 'direct' && this.group) {
        Button({ type: ButtonType.Capsule }) {
          if (this.latencyTesting) {
            LoadingProgress().width(16).height(16).color(this.ui.palette.brand)
          } else {
            Text(this.delayText()).fontSize(12).fontWeight(500).fontFeature('"tnum" on')
              .fontColor(this.delay < 0 ? $r('app.color.warning') : this.ui.palette.brand)
          }
        }
        .stateEffect(false).attributeModifier(this.ui.buttonLight())
        .height(34).constraintSize({ minWidth: 58 }).padding({ left: 9, right: 9 })
        .backgroundColor(this.ui.palette.brandSoft)
        .enabled(!this.latencyTesting && this.interactive)
        .onClick((): void => { if (this.group) { this.onTest(this.group.group); } })
      }
    }
    .width('100%')
  }

  build() {
    Column() {
      this.Line(true)
      Divider().color(this.ui.palette.divider).strokeWidth(0.5).margin({ left: 50 })
      this.Line(false)
    }.attributeModifier(DASHBOARD_CARD)
    .padding({ top: 5, bottom: 5, left: 17, right: 16 })
    .opacity(this.loaded ? 1 : 0.6)
    .backgroundColor(this.ui.palette.cardBackground)
  }
}

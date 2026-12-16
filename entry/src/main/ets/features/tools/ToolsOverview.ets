import { Connection, ConnectionState } from '../../client/Connection';
import { DiagnosticStats } from '../../client/Diagnostics';
import { TrafficUsage, USAGE_DAYS } from '../../client/TrafficUsage';
import { AppearanceState, appAppearance } from '../../components/AppearanceState';
import { AppIcon } from '../../components/AppIcon';
import { splitBytes } from '../../components/Format';
import { VergaGlyph } from '../../components/VergaGlyph';
import { VergaSurface } from '../../components/VergaSurface';
import { ToolGroup, ToolsEntry, toolGroupEntries, toolRowId } from './ToolRowMeta';
import { ToolRoute } from './ToolRoutes';

const OVERVIEW_HEIGHT = 136;
const DAY_SLOTS: number[] = new Array<number>(USAGE_DAYS).fill(0).map((_day: number, index: number): number => index);

@ComponentV2
export struct ToolsOverview {
  @Local private ui: AppearanceState = appAppearance;
  @Param @Require conn: Connection;
  @Param @Require stats: DiagnosticStats;
  @Param @Require usage: TrafficUsage;
  @Param captureLogs: boolean = false;
  @Param reduceMotion: boolean = true;
  @Event onOpen: (route: ToolRoute) => void = (_route: ToolRoute): void => {};

  @Computed
  get records(): ToolsEntry[] {
    return toolGroupEntries(ToolGroup.Records, this.captureLogs).filter((entry: ToolsEntry): boolean =>
      entry.route !== ToolRoute.Connections && entry.route !== ToolRoute.TrafficStats);
  }

  @Computed
  get today(): string[] {
    const days = this.usage.days;
    return days.length > 0 ? splitBytes(days[days.length - 1]) : ['—', ''];
  }

  @Computed
  get peak(): number {
    return this.usage.days.reduce((max: number, day: number): number => Math.max(max, day), 1);
  }

  private barHeight(day: number): number {
    const bytes = this.usage.days[day] ?? 0;
    return bytes > 0 ? Math.max(5, 25 * bytes / this.peak) : 2;
  }

  private ink(): ResourceColor {
    return this.ui.isDark ? $r('sys.color.font_primary') : '#191B2E';
  }

  private muted(): ResourceColor {
    return this.ui.isDark ? $r('sys.color.font_secondary') : '#656A81';
  }

  private connectionStatus(): Resource {
    if (this.conn.state === ConnectionState.Disconnecting) { return $r('app.string.status_disconnecting'); }
    if (this.conn.state === ConnectionState.Connecting || this.conn.forward === 'preparing') {
      return $r('app.string.status_connecting');
    }
    if (this.conn.hostState === 'unknown') { return $r('app.string.dash_runtime_unknown'); }
    if (this.conn.forward === 'paused') { return $r('app.string.dash_paused'); }
    return this.conn.connected ? $r('app.string.status_connected') : $r('app.string.status_disconnected');
  }

  @Builder
  private Heading(label: Resource) {
    Row({ space: 4 }) {
      Text(label).fontFamily(this.ui.fontFamily).minFontSize(11).maxFontSize(14).fontWeight(FontWeight.Medium)
        .fontColor(this.ink()).maxFontScale(1.15).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)
      VergaGlyph({ source: $r('app.media.verga_arrow_up_right'), edge: 16, ink: this.muted() })
    }
    .width('100%').height(21)
  }

  @Builder
  private Week() {
    Row({ space: 10 }) {
      Row({ space: 5 }) {
        ForEach(DAY_SLOTS, (day: number): void => {
          Column()
            .layoutWeight(1).height(this.barHeight(day)).borderRadius(4)
            .backgroundColor(this.ui.palette.brand)
            .opacity((this.usage.days[day] ?? 0) === 0 ? 0.16 : day === USAGE_DAYS - 1 ? 1 : 0.4)
        }, (day: number): string => day.toString())
      }
      .alignItems(VerticalAlign.Bottom).layoutWeight(1).constraintSize({ maxWidth: 108 }).height(25)
      .accessibilityLevel('no-hide-descendants')
      Text($r('app.string.traffic_range_week')).fontFamily(this.ui.fontFamily).fontSize(12)
        .fontColor(this.muted()).maxFontScale(1.15).maxLines(1)
    }
    .width('100%').height(25).alignItems(VerticalAlign.Bottom)
  }

  @Builder
  private Traffic() {
    Button({ type: ButtonType.Normal }) {
      Column() {
        this.Heading($r('app.string.tools_usage_today'))
        Row({ space: 5 }) {
          Text(this.today[0]).fontFamily(this.ui.fontFamily).fontFeature('"tnum" on')
            .minFontSize(19).maxFontSize(34).maxFontScale(1.1).fontWeight(600).letterSpacing(-0.9)
            .fontColor(this.ink()).maxLines(1).flexShrink(1)
          if (this.today[1] !== '') {
            Text(this.today[1]).fontFamily(this.ui.fontFamily).fontSize(15).maxFontScale(1.1)
              .fontWeight(FontWeight.Medium).fontColor(this.muted()).maxLines(1).margin({ top: 11 })
          }
        }
        .width('100%').height(44)
        this.Week()
      }
      .width('100%').height(100).alignItems(HorizontalAlign.Start).justifyContent(FlexAlign.SpaceBetween)
    }
    .stateEffect(false).attributeModifier(this.ui.buttonLight('inline'))
    .layoutWeight(61).height(OVERVIEW_HEIGHT).padding({ left: 20, right: 18 })
    .backgroundColor(Color.Transparent).borderRadius(22).id(toolRowId(ToolRoute.TrafficStats))
    .clickEffect(this.reduceMotion ? null : { level: ClickEffectLevel.LIGHT, scale: 0.98 })
    .onClick((): void => this.onOpen(ToolRoute.TrafficStats))
  }

  @Builder
  private Connections() {
    Button({ type: ButtonType.Normal }) {
      Column() {
        this.Heading($r('app.string.tools_active_connections'))
        Text(this.conn.connected && this.stats.synced ? this.stats.live.toString() : '—')
          .width('100%').height(44).fontFamily(this.ui.fontFamily).fontFeature('"tnum" on')
          .minFontSize(18).maxFontSize(32).heightAdaptivePolicy(TextHeightAdaptivePolicy.MIN_FONT_SIZE_FIRST)
          .maxFontScale(1.1).fontWeight(600).letterSpacing(-0.8).fontColor(this.ink()).maxLines(1)
        Row({ space: 6 }) {
          Circle().width(7).height(7)
            .fill(this.conn.connected ? $r('app.color.status_connected') : this.ui.palette.controlMuted)
          Text(this.connectionStatus()).fontFamily(this.ui.fontFamily).minFontSize(10).maxFontSize(12).maxFontScale(1.15)
            .fontColor(this.muted()).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).layoutWeight(1)
        }
        .width('100%').height(25)
      }
      .width('100%').height(100).alignItems(HorizontalAlign.Start).justifyContent(FlexAlign.SpaceBetween)
    }
    .stateEffect(false).attributeModifier(this.ui.buttonLight('inline'))
    .layoutWeight(39).height(OVERVIEW_HEIGHT).padding({ left: 13, right: 11 })
    .backgroundColor(Color.Transparent).borderRadius(22)
    .id(toolRowId(ToolRoute.Connections))
    .clickEffect(this.reduceMotion ? null : { level: ClickEffectLevel.LIGHT, scale: 0.97 })
    .onClick((): void => this.onOpen(ToolRoute.Connections))
  }

  @Builder
  private Record(entry: ToolsEntry) {
    Button({ type: ButtonType.Normal }) {
      Row({ space: 7 }) {
        AppIcon({ name: entry.icon, iconSize: 18, iconColor: this.ui.palette.brand })
        Column() {
          Text(entry.title).fontFamily(this.ui.fontFamily).minFontSize(10).maxFontSize(14).fontWeight(FontWeight.Medium)
            .fontColor(this.ink()).maxLines(1).maxFontScale(1.15).textOverflow({ overflow: TextOverflow.Ellipsis })
          if (entry.route === ToolRoute.Requests && this.conn.connected && this.stats.synced && this.stats.failed > 0) {
            Text($r('app.string.tools_failed_count', this.stats.failed)).fontFamily(this.ui.fontFamily).fontSize(11)
              .fontFeature('"tnum" on').fontColor($r('app.color.status_error')).maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
        }.flexShrink(1).alignItems(HorizontalAlign.Start)
      }
      .width('100%').justifyContent(FlexAlign.Center)
    }
    .stateEffect(false).attributeModifier(this.ui.buttonLight('inline'))
    .layoutWeight(1).height(58).padding({ left: 4, right: 4 })
    .backgroundColor(Color.Transparent).id(toolRowId(entry.route))
    .clickEffect(this.reduceMotion ? null : { level: ClickEffectLevel.LIGHT, scale: 0.96 })
    .onClick((): void => this.onOpen(entry.route))
  }

  build() {
    Column() {
      Stack() {
        VergaSurface({ heightVp: OVERVIEW_HEIGHT })
        Row() {
          this.Traffic()
          this.Connections()
        }
        .width('100%').height(OVERVIEW_HEIGHT).padding({ right: 10 })
      }
      .width('100%').height(OVERVIEW_HEIGHT)
      Row() {
        ForEach(this.records, (entry: ToolsEntry, index: number): void => {
          if (index > 0) {
            Divider().vertical(true).height(17).strokeWidth(1).color(this.ui.palette.divider)
          }
          this.Record(entry)
        }, (entry: ToolsEntry): string => entry.route)
      }
      .width('100%').height(58)
    }
    .width('100%').borderRadius(26).clip(true).backgroundColor(this.ui.palette.cardBackground)
  }
}

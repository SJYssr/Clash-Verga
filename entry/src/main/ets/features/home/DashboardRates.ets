import { Traffic, traffic, TrafficSample } from '../../client/Traffic';
import { AppearanceState, appAppearance } from '../../components/AppearanceState';
import { VergaGlyph } from '../../components/VergaGlyph';
import { dashboardRateValue, dashboardTraffic, DashboardTrafficValue } from './DashboardFormat';
import { dashboardTrafficGraph, DashboardTrafficGraph, trafficCursor, trafficPosition } from './TrafficChart';

const TRACE_HEIGHT = 24;
const RATE_GAP = 17;
const RATE_INSET = 6;

@ComponentV2
struct TransferStream {
  @Param upload: boolean = false;
  @Param snapshot: TrafficSample[] = [];
  @Param cursor: number = -1;
  @Param active: boolean = false;
  @Param connected: boolean = false;
  @Local private ui: AppearanceState = appAppearance;
  @Local private stats: Traffic = traffic;
  @Local private plotWidth: number = 0;

  @Computed
  get readings(): TrafficSample[] {
    if (this.cursor >= 0) { return this.snapshot; }
    if (!this.active || !this.connected || this.stats.stale) { return []; }
    return this.stats.samples;
  }

  @Computed
  get graph(): DashboardTrafficGraph {
    if (this.plotWidth <= 0 || this.readings.length < 2) {
      return { line: '', area: '' };
    }
    const context = this.getUIContext();
    return dashboardTrafficGraph(this.readings, this.upload, context.vp2px(this.plotWidth), context.vp2px(TRACE_HEIGHT));
  }

  @Computed
  get sample(): TrafficSample | undefined {
    if (this.cursor < 0) { return undefined; }
    return this.snapshot.find((item: TrafficSample): boolean => item.timestamp === this.cursor);
  }

  @Computed
  get rate(): DashboardTrafficValue {
    if (this.cursor >= 0) {
      const sample = this.sample;
      return sample?.available ? dashboardRateValue(this.upload ? sample.up : sample.down) : { amount: '—', unit: '' };
    }
    if (!this.active || (this.connected && this.stats.stale)) { return { amount: '—', unit: '' }; }
    return dashboardRateValue(this.connected ? (this.upload ? this.stats.up : this.stats.down) : 0);
  }

  private detail(): ResourceStr {
    if (!this.active) { return ''; }
    if (this.cursor < 0) {
      return $r('app.string.traffic_total', dashboardTraffic(this.connected ?
        (this.upload ? this.stats.upTotal : this.stats.downTotal) : 0));
    }
    const sample = this.sample;
    if (!sample?.available) { return '—'; }
    const time = new Date(sample.capturedAt ?? sample.timestamp);
    return [time.getHours(), time.getMinutes(), time.getSeconds()]
      .map((part: number): string => part.toString().padStart(2, '0')).join(':');
  }

  private accent(): ResourceColor {
    return this.upload ? (this.ui.isDark ? '#6FD1DC' : '#147E94') : this.ui.palette.brand;
  }

  private muted(): ResourceColor {
    return this.ui.isDark ? $r('sys.color.font_secondary') : '#656A81';
  }

  @Builder
  Plot() {
    Stack({ alignContent: Alignment.BottomStart }) {
      if (this.graph.area !== '') {
        Path().commands(this.graph.area).width('100%').height(TRACE_HEIGHT)
          .fill(this.accent()).fillOpacity(this.ui.isDark ? 0.17 : 0.10).strokeWidth(0)
        Path().commands(this.graph.line).width('100%').height(TRACE_HEIGHT)
          .fillOpacity(0).stroke(this.accent()).strokeWidth(1.5)
          .strokeLineCap(LineCapStyle.Round).strokeLineJoin(LineJoinStyle.Round)
      } else {
        Row().width('100%').height(1.5).borderRadius(1).backgroundColor(this.ui.palette.divider)
      }
      if (this.cursor >= 0) {
        Row().width(1.5).height(TRACE_HEIGHT).borderRadius(1).backgroundColor(this.accent())
          .translate({ x: Math.max(0, this.plotWidth - 1.5) * trafficPosition(this.snapshot, this.cursor) })
      }
    }
    .width('100%').height(TRACE_HEIGHT).clip(true).accessibilityLevel('no-hide-descendants')
    .onSizeChange((_before: SizeOptions, after: SizeOptions): void => {
      this.plotWidth = Number(after.width);
    })
  }

  build() {
    Column({ space: 3 }) {
      Row({ space: 5 }) {
        VergaGlyph({ source: this.upload ? $r('app.media.verga_arrow_up') : $r('app.media.verga_arrow_down'),
          edge: 15, ink: this.accent() })
        Text(this.upload ? $r('app.string.traffic_upload') : $r('app.string.traffic_download'))
          .fontFamily(this.ui.fontFamily).fontSize(13).fontWeight(600).fontColor(this.accent())
          .maxFontScale(1.15).maxLines(1)
        Text(this.detail())
          .fontFamily(this.ui.fontFamily).fontSize(11).fontColor(this.cursor >= 0 ? this.accent() : this.muted())
          .fontFeature('"tnum" on')
          .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).layoutWeight(1)
      }.width('100%').height(19)
      Row({ space: 5 }) {
        Text(this.rate.amount)
          .fontFamily(this.ui.fontFamily).fontSize(30).letterSpacing(-0.9).fontWeight(FontWeight.Bold)
          .fontFeature('"tnum" on').fontColor(this.ui.isDark ? $r('sys.color.font_primary') : '#1F2137')
          .maxFontScale(1.15).minFontSize(19).maxFontSize(30).maxLines(1).flexShrink(1)
        Text(this.rate.unit).fontFamily(this.ui.fontFamily).fontSize(12).fontWeight(FontWeight.Medium)
          .fontColor(this.muted()).maxFontScale(1.15).maxLines(1).margin({ bottom: 5 })
      }
      .alignItems(VerticalAlign.Bottom).height(36)
      this.Plot()
    }
    .layoutWeight(1).alignItems(HorizontalAlign.Start).accessibilityGroup(true)
  }
}

@ComponentV2
export struct DashboardRates {
  @Local private ui: AppearanceState = appAppearance;
  @Param active: boolean = false;
  @Param connected: boolean = false;
  @Param motion: boolean = false;
  @Event onOpen: () => void = (): void => {};

  @Local private snapshot: TrafficSample[] = [];
  @Local private cursor: number = -1;
  @Local private stats: Traffic = traffic;
  private chartWidth: number = 0;
  private touchX: number = 0;
  private origin: number = 0;
  @Local private inView: boolean = true;

  @Monitor('active', 'connected', 'inView')
  resetCursor(): void {
    this.cursor = -1;
    this.snapshot = [];
  }

  private streamWidth(): number {
    return Math.max(1, (this.chartWidth - RATE_INSET * 2 - RATE_GAP * 2 - 1) / 2);
  }

  private inspect(): void {
    if (!this.active || !this.inView || !this.connected || this.stats.stale || this.stats.samples.length < 2) { return; }
    // 按住后固定这一屏的时间轴，后台推送继续写入原数组；两侧读数共用同一时刻。
    this.snapshot = this.stats.samples.slice();
    this.origin = this.touchX > this.chartWidth / 2 ? this.chartWidth - RATE_INSET - this.streamWidth() : RATE_INSET;
    this.cursor = trafficCursor(this.snapshot, (this.touchX - this.origin) / this.streamWidth());
  }

  private touch(event: TouchEvent): void {
    if (event.type === TouchType.Up || event.type === TouchType.Cancel || event.touches.length !== 1) {
      if (this.cursor >= 0) { this.resetCursor(); }
      return;
    }
    this.touchX = event.touches[0].x;
    if (this.cursor >= 0) {
      this.cursor = trafficCursor(this.snapshot, (this.touchX - this.origin) / this.streamWidth());
    }
  }

  build() {
    Row({ space: RATE_GAP }) {
      TransferStream({ cursor: this.cursor, snapshot: this.snapshot, active: this.active && this.inView,
        connected: this.connected })
      Divider().vertical(true).height(54).strokeWidth(1)
        .color(this.ui.isDark ? '#1FFFFFFF' : '#1A574D88')
      TransferStream({ cursor: this.cursor, snapshot: this.snapshot, active: this.active && this.inView,
        connected: this.connected, upload: true })
    }
    .width('100%').padding({ left: RATE_INSET, right: RATE_INSET, top: 6, bottom: 10 })
    .borderRadius(20)
    .attributeModifier(this.ui.buttonLight('inline'))
    .id('verga-traffic').accessibilityDescription($r('app.string.verga_records'))
    .onSizeChange((_before: SizeOptions, after: SizeOptions): void => { this.chartWidth = Number(after.width); })
    .clickEffect(this.motion ? { level: ClickEffectLevel.LIGHT, scale: 0.987 } : null)
    .onTouch((event: TouchEvent): void => this.touch(event))
    .gesture(LongPressGesture({ duration: 320, repeat: false })
      .onAction((): void => this.inspect())
      .onActionEnd((): void => this.resetCursor())
      .onActionCancel((): void => { if (this.cursor >= 0) { this.resetCursor(); } }))
    .onClick((): void => { if (this.active && this.cursor < 0) { this.onOpen(); } })
    .onVisibleAreaChange([0.0], (visible: boolean, ratio: number): void => {
      this.inView = visible && ratio > 0;
    })
  }
}

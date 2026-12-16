import { curves } from '@kit.ArkUI';
import { DEFAULT_APPEARANCE_SEED } from '../../components/AppearancePalette';
import { AppearanceState, appAppearance } from '../../components/AppearanceState';
import { connection, Connection } from '../../client/Connection';
import { OutboundMode } from '../../client/Controller';
import { VergaGlyph } from '../../components/VergaGlyph';
import { SymbolIcon } from '../../components/SymbolIcon';
import { alphaColor } from './DashboardHeroColors';

interface ModeSegmentOption {
  mode: OutboundMode;
  symbol: Resource;
  glyph: Resource;
  label: Resource;
}

const MODE_OPTIONS: ModeSegmentOption[] = [
  { mode: 'rule', symbol: $r('sys.symbol.list_bullet'),
    glyph: $r('app.media.verga_mode_rule'), label: $r('app.string.mode_rule') },
  { mode: 'global', symbol: $r('sys.symbol.worldclock'),
    glyph: $r('app.media.verga_mode_global'), label: $r('app.string.mode_global') },
  { mode: 'direct', symbol: $r('sys.symbol.arrow_right'),
    glyph: $r('app.media.verga_mode_direct'), label: $r('app.string.mode_direct') }
];
const SEGMENT_HEIGHT = 38;
const SEGMENT_GAP = 4;
const INNER_RADIUS = 15;

/**
 * 出站模式卡：规则 / 全局 / 直连。
 * 使用 onSizeChange 计算滑块宽度，避免原生 CapsuleSegmentButtonV2 在滚动每一帧触发 onAreaChange 重排。
 */
@ComponentV2
export struct DashboardModeCard {
  @Local private appStyle: AppearanceState = appAppearance;
  @Local private conn: Connection = connection;
  @Local private trackWidth: number = 0;
  @Local private dragPosition: number = -1;
  @Local private pendingIndex: number = -1;
  private dragOrigin: number = -1;
  @Param visible: boolean = false;
  @Param interactive: boolean = true;
  @Param motionEnabled: boolean = false;

  private selectedIndex(): number {
    const mode = this.conn.mode as OutboundMode;
    for (let i = 0; i < MODE_OPTIONS.length; i++) {
      if (MODE_OPTIONS[i].mode === mode) {
        return i;
      }
    }
    return 0;
  }

  private thumbWidth(): number {
    return Math.max(0, (this.trackWidth - SEGMENT_GAP * (MODE_OPTIONS.length - 1)) / MODE_OPTIONS.length);
  }

  private thumbPosition(): number {
    if (this.dragPosition >= 0) { return this.dragPosition; }
    return this.pendingIndex >= 0 ? this.pendingIndex : this.selectedIndex();
  }

  private segmentColor(index: number): ResourceColor {
    return this.trackWidth > 0 && Math.round(this.thumbPosition()) === index ?
      Color.White : this.appStyle.palette.controlMuted;
  }

  private available(): boolean {
    return this.visible && this.interactive && this.pendingIndex < 0 && !this.conn.modePending && !this.conn.busy;
  }

  @Monitor('visible', 'interactive', 'conn.state', 'conn.mode', 'conn.modePending')
  cancelDrag(): void {
    this.dragOrigin = -1;
    this.dragPosition = -1;
  }

  aboutToDisappear(): void {
    this.cancelDrag();
  }

  private startDrag(index: number, event: GestureEvent): void {
    if (!this.available() || index !== this.selectedIndex() || this.thumbWidth() <= 0) { return; }
    this.dragOrigin = index;
    this.moveDrag(event);
  }

  private moveDrag(event: GestureEvent): void {
    if (this.dragOrigin < 0) { return; }
    if (!this.available() || this.dragOrigin !== this.selectedIndex() ||
      Math.abs(event.offsetY) > SEGMENT_HEIGHT * 1.5 || !Number.isFinite(event.offsetX)) {
      this.cancelDrag();
      return;
    }
    // 位移相对于按下点，反向滑动和越界回拖都只取当前位置，不累加路过的格数。
    const position = this.dragOrigin + event.offsetX / (this.thumbWidth() + SEGMENT_GAP);
    this.dragPosition = Math.max(0, Math.min(MODE_OPTIONS.length - 1, position));
  }

  private finishDrag(event: GestureEvent): void {
    this.moveDrag(event);
    if (this.dragOrigin < 0) { return; }
    const target = Math.round(this.dragPosition);
    const moved = target !== this.dragOrigin;
    this.cancelDrag();
    if (moved) { this.choose(target); }
  }

  private async choose(index: number): Promise<void> {
    const option = MODE_OPTIONS[index];
    if (!this.available() || this.dragOrigin >= 0 || option === undefined || option.mode === this.conn.mode) {
      return;
    }
    this.pendingIndex = index;
    try {
      await this.conn.changeMode(option.mode);
    } catch (e) {
      if (this.visible) {
        this.getUIContext().getPromptAction().showToast({ message: $r('app.string.dash_mode_failed') });
      }
    } finally {
      this.pendingIndex = -1;
    }
  }

  build() {
    Column() {
      Stack({ alignContent: Alignment.Start }) {
        if (this.thumbWidth() > 0) {
          Row()
            .width(this.thumbWidth())
            .height(SEGMENT_HEIGHT)
            .borderRadius(INNER_RADIUS)
            .backgroundColor(DEFAULT_APPEARANCE_SEED)
            .shadow({ radius: 6, color: alphaColor(DEFAULT_APPEARANCE_SEED, 0.19), offsetY: 2 })
            .translate({ x: (this.thumbWidth() + SEGMENT_GAP) * this.thumbPosition() })
            .animation(this.motionEnabled && this.dragPosition < 0 ?
              { curve: curves.springMotion(0.32, 0.86) } : { duration: 0 })
            .hitTestBehavior(HitTestMode.None)
        }
        Row({ space: SEGMENT_GAP }) {
          ForEach(MODE_OPTIONS, (option: ModeSegmentOption, index: number) => {
            Button({ type: ButtonType.Normal, buttonStyle: ButtonStyleMode.TEXTUAL }) {
              Row({ space: 7 }) {
                if (this.appStyle.config.iconSet === 'verga') {
                  VergaGlyph({ source: option.glyph, edge: 17, ink: this.segmentColor(index) })
                } else {
                  SymbolIcon({ symbol: option.symbol, iconSize: 17, iconColor: this.segmentColor(index) })
                }
                Text(option.label)
                  .fontFamily(this.appStyle.fontFamily)
                  .fontSize(14).lineHeight(20)
                  .maxFontScale(1)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.segmentColor(index))
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
              }
              .alignItems(VerticalAlign.Center)
            }
            .stateEffect(false).attributeModifier(this.appStyle.buttonLight('inline'))
            .layoutWeight(1)
            .height(SEGMENT_HEIGHT)
            .padding({ left: 6, right: 6 })
            .borderRadius(INNER_RADIUS)
            .backgroundColor(Color.Transparent)
            .id('verga-mode-' + option.mode)
            .clickEffect(this.motionEnabled ? { level: ClickEffectLevel.LIGHT, scale: 0.96 } : null)
            .accessibilityText(option.label)
            .accessibilitySelected(this.selectedIndex() === index)
            .onClick((): void => { this.choose(index); })
            // 仅当前滑块识别横拖，其余位置保留页签滑动，纵向手势仍交给首页。
            .gesture(PanGesture({ fingers: 1, distance: 8,
              direction: this.selectedIndex() === index ? PanDirection.Horizontal : PanDirection.None })
              .onActionStart((event: GestureEvent): void => this.startDrag(index, event))
              .onActionUpdate((event: GestureEvent): void => this.moveDrag(event))
              .onActionEnd((event: GestureEvent): void => this.finishDrag(event))
              .onActionCancel((): void => this.cancelDrag()))
          }, (option: ModeSegmentOption): string => option.mode)
        }
        .width('100%')
        .height(SEGMENT_HEIGHT)
      }
      .width('100%')
      .height(SEGMENT_HEIGHT)
      .enabled(this.available())
      .hitTestBehavior(this.interactive ? HitTestMode.Default : HitTestMode.None)
      .accessibilityDescription(this.conn.modeError)
      .onSizeChange((_oldSize: SizeOptions, newSize: SizeOptions): void => {
        const width = Number(newSize.width ?? 0);
        if (Number.isFinite(width) && width > 0 && Math.abs(width - this.trackWidth) > 0.5) {
          this.cancelDrag();
          this.trackWidth = width;
        }
      })
    }
    .width('100%')
    .padding(4)
    .borderRadius(19)
    .backgroundColor(this.appStyle.isDark ? this.appStyle.palette.controlRail : '#F2F0FA')
  }
}

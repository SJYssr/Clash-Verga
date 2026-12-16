import { curves } from '@kit.ArkUI';
import { AppearanceState, appAppearance } from '../../components/AppearanceState';
import { connection, Connection } from '../../client/Connection';
import { OutboundMode } from '../../client/Controller';
import { VergaGlyph } from '../../components/VergaGlyph';
import { SymbolIcon } from '../../components/SymbolIcon';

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
const SEGMENT_HEIGHT = 42;
const SEGMENT_GAP = 4;
const INNER_RADIUS = SEGMENT_HEIGHT / 2;

/**
 * 出站模式卡：规则 / 全局 / 直连。
 * 使用 onSizeChange 计算滑块宽度，避免原生 CapsuleSegmentButtonV2 在滚动每一帧触发 onAreaChange 重排。
 */
@ComponentV2
export struct DashboardModeCard {
  @Local private appStyle: AppearanceState = appAppearance;
  @Local private conn: Connection = connection;
  @Local private trackWidth: number = 0;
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

  private segmentColor(index: number): ResourceColor {
    return this.selectedIndex() === index ? this.appStyle.palette.brand : this.appStyle.palette.controlMuted;
  }

  private async choose(index: number): Promise<void> {
    const option = MODE_OPTIONS[index];
    if (!this.visible || !this.interactive || option === undefined || option.mode === this.conn.mode ||
      this.conn.modePending || this.conn.busy) {
      return;
    }
    try {
      await this.conn.changeMode(option.mode);
    } catch (e) {
      this.getUIContext().getPromptAction().showToast({ message: $r('app.string.dash_mode_failed') });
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
            .backgroundColor(this.appStyle.palette.cardBackground)
            .shadow({ radius: 6, color: '#14384478', offsetY: 2 })
            .translate({ x: (this.thumbWidth() + SEGMENT_GAP) * this.selectedIndex() })
            .animation(this.motionEnabled ? { curve: curves.springMotion(0.32, 0.86) } : { duration: 0 })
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
          }, (option: ModeSegmentOption): string => option.mode)
        }
        .width('100%')
        .height(SEGMENT_HEIGHT)
      }
      .width('100%')
      .height(SEGMENT_HEIGHT)
      .enabled(!this.conn.modePending && !this.conn.busy)
      .hitTestBehavior(this.interactive ? HitTestMode.Default : HitTestMode.None)
      .accessibilityDescription(this.conn.modeError)
      .onSizeChange((_oldSize: SizeOptions, newSize: SizeOptions): void => {
        const width = Number(newSize.width ?? 0);
        if (Number.isFinite(width) && width > 0 && Math.abs(width - this.trackWidth) > 0.5) {
          this.trackWidth = width;
        }
      })
    }
    .width('100%')
    .padding({ left: 6, right: 6, top: 4, bottom: 4 })
    .borderRadius(25)
    .backgroundColor(this.appStyle.palette.controlRail)
  }
}

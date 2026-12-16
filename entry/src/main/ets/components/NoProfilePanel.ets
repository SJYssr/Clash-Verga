import { curves } from '@kit.ArkUI';
import { AppearanceState, appAppearance } from './AppearanceState';
import { FLOATING_BAR_INSET, PAGE_GUTTER, TAB_HEADER_HEIGHT } from './Theme';
import { SymbolIcon } from './SymbolIcon';

// 两个一级页共用同一可视区。固定图标槽和标题行，不让不同长度的说明改变图标的基线。
@ComponentV2
export struct NoProfilePanel {
  @Local private ui: AppearanceState = appAppearance;
  @Param proxy: boolean = false;
  @Param motion: boolean = true;
  @Param topInset: number = 0;
  @Param @Require scroller: Scroller;
  @Event onImport: () => void = (): void => {};
  @Local private viewport: number = 0;
  @Local private entered: boolean = false;

  private top(): number {
    return this.topInset + TAB_HEADER_HEIGHT;
  }

  private bottom(): number {
    return this.ui.floating ? FLOATING_BAR_INSET : 16;
  }

  private bodyHeight(): number {
    return Math.max(330, this.viewport - this.top() - this.bottom());
  }

  private settle(delay: number): AnimateParam {
    return this.motion ? { curve: curves.responsiveSpringMotion(0.42, 0.84), delay: delay } : { duration: 0 };
  }

  @Builder
  private Emblem() {
    Stack() {
      Circle().width(132).height(132).fill(this.ui.palette.brandSoft).opacity(0.44)
        .scale({ x: this.entered ? 1 : 0.74, y: this.entered ? 1 : 0.74 })
        .animation(this.settle(0))
      Circle().width(108).height(108).fill(this.ui.palette.brandSoft)
        .scale({ x: this.entered ? 1 : 0.8, y: this.entered ? 1 : 0.8 })
        .animation(this.settle(40))
      Stack() {
        Circle().width(84).height(84).fill(this.ui.palette.cardBackground)
          .shadow({ radius: 16, color: this.ui.isDark ? '#30000000' : '#14235094', offsetY: 5 })
        SymbolIcon({ symbol: this.proxy ? $r('sys.symbol.paperplane_fill') : $r('sys.symbol.doc_text_fill'),
          iconSize: 40, iconColor: this.ui.palette.brand })
          .id('verga-empty-symbol')
      }
      .scale({ x: this.entered ? 1 : 0.7, y: this.entered ? 1 : 0.7 })
      .rotate({ angle: this.entered ? 0 : -9 })
      .animation(this.settle(80))
    }
    .width(144).height(144)
    .id('verga-empty-emblem')
    .accessibilityLevel('no-hide-descendants')
  }

  @Builder
  private Details() {
    Column() {
      this.Emblem()
      Text(this.proxy ? $r('app.string.verge_empty_proxy') : $r('app.string.verge_empty_profiles'))
        .id('verga-empty-title')
        .fontFamily(this.ui.fontFamily).fontSize(21).lineHeight(29).fontWeight(600)
        .textAlign(TextAlign.Center).maxFontScale(1.35)
        .fontColor($r('sys.color.font_primary')).margin({ top: 18 })
      Text(this.proxy ? $r('app.string.verge_empty_proxy_info') : $r('app.string.verge_empty_profiles_info'))
        .fontFamily(this.ui.fontFamily).fontSize(14).lineHeight(21).maxFontScale(1.3)
        .textAlign(TextAlign.Center).fontColor($r('sys.color.font_secondary'))
        .width('100%').constraintSize({ maxWidth: 290, minHeight: 42 })
        .margin({ top: 6 })
      Button({ type: ButtonType.Capsule }) {
        Row({ space: 6 }) {
          SymbolIcon({ symbol: this.proxy ? $r('sys.symbol.doc_text') : $r('sys.symbol.plus'), iconSize: 18,
            iconColor: this.ui.palette.onBrand })
          Text(this.proxy ? $r('app.string.proxy_open_profiles') : $r('app.string.action_add_subscription'))
            .fontFamily(this.ui.fontFamily).fontWeight(600).fontSize(15).maxFontScale(1.3)
            .fontColor(this.ui.palette.onBrand)
        }
      }
      .id('verga-empty-action')
      .height(44).constraintSize({ minWidth: 136 }).padding({ left: 20, right: 20 })
      .margin({ top: 20 }).backgroundColor(this.ui.palette.brand)
      .clickEffect(this.motion ? { level: ClickEffectLevel.LIGHT, scale: 0.96 } : null)
      .onClick((): void => this.onImport())
    }
    .width('100%').padding({ left: PAGE_GUTTER, right: PAGE_GUTTER })
    .constraintSize({ minHeight: this.bodyHeight() })
    .justifyContent(FlexAlign.Center)
    .opacity(this.entered ? 1 : 0)
    .translate({ y: this.entered ? 0 : 8 })
    .animation(this.settle(0))
  }

  build() {
    List({ scroller: this.scroller }) {
      ListItem() { this.Details() }
    }
    .width('100%').height('100%').contentStartOffset(this.top()).contentEndOffset(this.bottom())
    .scrollBar(BarState.Off).edgeEffect(EdgeEffect.Spring)
    .onSizeChange((_old: SizeOptions, next: SizeOptions): void => {
      this.viewport = Number(next.height);
      // 页面高度测量完成后再入场，首帧不会从最小高度对应的位置跳到屏幕中间。
      this.entered = this.viewport > 0;
    })
  }
}

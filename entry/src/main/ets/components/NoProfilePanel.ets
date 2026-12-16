import { VergaGlyph } from './VergaGlyph';
import { curves } from '@kit.ArkUI';
import { AppearanceState, appAppearance } from './AppearanceState';
import { FLOATING_BAR_INSET, PAGE_GUTTER, TAB_HEADER_HEIGHT } from './Theme';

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
      if (!this.ui.isDark) {
        Image($r('app.media.sub_halo')).width(138).height(138).draggable(false)
          .scale({ x: this.entered ? 1 : 0.74, y: this.entered ? 1 : 0.74 })
          .animation(this.settle(0))
        Image($r('app.media.sub_glow')).width(112).height(112).draggable(false)
          .scale({ x: this.entered ? 1 : 0.8, y: this.entered ? 1 : 0.8 })
          .animation(this.settle(40))
      } else {
        Circle().width(132).height(132).fill(this.ui.palette.brandSoft).opacity(0.44)
          .scale({ x: this.entered ? 1 : 0.74, y: this.entered ? 1 : 0.74 })
          .animation(this.settle(0))
        Circle().width(108).height(108).fill(this.ui.palette.brandSoft)
          .scale({ x: this.entered ? 1 : 0.8, y: this.entered ? 1 : 0.8 })
          .animation(this.settle(40))
      }
      Stack() {
        if (!this.ui.isDark) {
          Image(this.proxy ? $r('app.media.px_disc') : $r('app.media.sub_disc'))
            .width(118).height(118).translate({ y: 5 }).draggable(false)
        } else {
          Circle().width(84).height(84).fill(this.ui.palette.cardBackground)
            .shadow({ radius: 16, color: '#30000000', offsetY: 5 })
        }
        VergaGlyph({
          source: this.proxy ? $r('app.media.px_empty') : $r('app.media.sub_empty'),
          edge: 40, ink: this.ui.palette.brand
        }).id(this.proxy ? 'verga-empty-symbol' : 'verga-empty-subscription')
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
        .fontFamily(this.ui.fontFamily).fontSize(22).lineHeight(32).fontWeight(700)
        .letterSpacing(this.proxy ? -0.2 : 0)
        .textAlign(TextAlign.Center).maxFontScale(1.35)
        .fontColor(this.ui.isDark ? $r('sys.color.font_primary') : '#191B2E')
        .margin({ top: 14 })
      Text(this.proxy ? $r('app.string.verge_empty_proxy_info') : $r('app.string.verge_empty_profiles_info'))
        .fontFamily(this.ui.fontFamily).fontSize(13).lineHeight(19).maxFontScale(1.3)
        .textAlign(TextAlign.Center).fontColor(this.ui.isDark ? $r('sys.color.font_secondary') : '#656A81')
        .width('100%').constraintSize({ maxWidth: 312, minHeight: 38 })
        .margin({ top: 6 })
      Button({ type: ButtonType.Capsule }) {
        Row({ space: 7 }) {
          VergaGlyph({
            source: this.proxy ? $r('app.media.px_open') : $r('app.media.sub_plus'),
            edge: 20, ink: this.ui.palette.onBrand
          })
          Text(this.proxy ? $r('app.string.verge_open_subscriptions') : $r('app.string.action_add_subscription'))
            .fontFamily(this.ui.fontFamily).fontWeight(this.proxy ? 500 : 600).fontSize(16).maxFontScale(1.3)
            .fontColor(this.ui.palette.onBrand)
        }
      }
      .stateEffect(false).attributeModifier(this.ui.buttonLight('brand'))
      .id('verga-empty-action')
      .height(50).constraintSize({ minWidth: 154 }).padding({ left: 20, right: 20 })
      .margin({ top: 18 }).backgroundColor(this.ui.palette.brand)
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

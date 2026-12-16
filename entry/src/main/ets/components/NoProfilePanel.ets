import { curves } from '@kit.ArkUI';
import { AppearanceState, appAppearance } from './AppearanceState';
import { FLOATING_BAR_INSET, PAGE_GUTTER, TAB_HEADER_HEIGHT } from './Theme';
import { VergaEmptyArt } from './VergaEmptyArt';
import { VergaGlyph } from './VergaGlyph';

const ENTER_DELAY_MS = 16;

// 两个一级页共用同一可视区。固定插画槽和标题行，不让不同长度的说明改变插画的基线。
@ComponentV2
export struct NoProfilePanel {
  @Local private ui: AppearanceState = appAppearance;
  @Param proxy: boolean = false;
  @Param motion: boolean = true;
  @Param visible: boolean = true;
  @Param topInset: number = 0;
  @Param @Require scroller: Scroller;
  @Event onImport: () => void = (): void => {};
  @Local private viewport: number = 0;
  @Local private entered: boolean = false;
  @Local private contentOpacity: number = 0;
  @Local private contentOffsetY: number = 10;
  private mounted: boolean = false;
  private enterTimer: number = -1;

  aboutToAppear(): void {
    this.mounted = true;
    if (!this.motion) {
      this.snapToRest();
    }
  }

  aboutToDisappear(): void {
    this.mounted = false;
    this.clearTimers();
  }

  @Monitor('visible', 'motion')
  onActiveChanged(): void {
    this.syncAnimation();
  }

  private clearTimers(): void {
    if (this.enterTimer >= 0) {
      clearTimeout(this.enterTimer);
      this.enterTimer = -1;
    }
  }

  private snapToRest(): void {
    this.entered = true;
    this.contentOpacity = 1;
    this.contentOffsetY = 0;
  }

  private resetEnterValues(): void {
    this.entered = false;
    this.contentOpacity = 0;
    this.contentOffsetY = 10;
  }

  private playEntrance(): void {
    if (!this.mounted || !this.visible || !this.motion || this.viewport <= 0) {
      return;
    }
    this.entered = true;
    this.getUIContext().animateTo({ curve: curves.responsiveSpringMotion(0.42, 0.84) }, (): void => {
      this.contentOpacity = 1;
      this.contentOffsetY = 0;
    });
  }

  private syncAnimation(): void {
    if (!this.mounted || this.viewport <= 0) {
      return;
    }
    if (!this.motion) {
      this.clearTimers();
      this.getUIContext().animateTo({ duration: 0 }, (): void => {
        this.snapToRest();
      });
      return;
    }
    if (!this.visible) {
      this.clearTimers();
      // 切离页签或后台预加载期间重置入场态，切回可见时再完整播放入场与环境动效。
      this.getUIContext().animateTo({ duration: 0 }, (): void => {
        this.resetEnterValues();
      });
      return;
    }
    if (!this.entered && this.enterTimer < 0) {
      this.enterTimer = setTimeout((): void => {
        this.enterTimer = -1;
        this.playEntrance();
      }, ENTER_DELAY_MS);
    }
  }

  private top(): number {
    return this.topInset + TAB_HEADER_HEIGHT;
  }

  private bottom(): number {
    return this.ui.floating ? FLOATING_BAR_INSET : 16;
  }

  private bodyHeight(): number {
    return Math.max(340, this.viewport - this.top() - this.bottom());
  }

  @Builder
  private Emblem() {
    Stack() {
      VergaEmptyArt({
        scene: this.proxy ? 'proxy' : 'subscription',
        motion: this.motion,
        visible: this.visible && this.viewport > 0,
        emblemId: this.proxy ? 'verga-empty-symbol' : 'verga-empty-subscription'
      })
    }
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
        .margin({ top: 12 })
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
    .opacity(this.contentOpacity)
    .translate({ y: this.contentOffsetY })
  }

  build() {
    List({ scroller: this.scroller }) {
      ListItem() { this.Details() }
    }
    .width('100%').height('100%').contentStartOffset(this.top()).contentEndOffset(this.bottom())
    .scrollBar(BarState.Off).edgeEffect(EdgeEffect.Spring)
    .onSizeChange((_old: SizeOptions, next: SizeOptions): void => {
      this.viewport = Number(next.height);
      // 页面高度测量完成后再启动动效，首帧不会从最小高度对应的位置跳到屏幕中间。
      this.syncAnimation();
    })
  }
}

import { VergaGlyph } from './VergaGlyph';
import { curves } from '@kit.ArkUI';
import { AppearanceState, appAppearance } from './AppearanceState';
import { FLOATING_BAR_INSET, PAGE_GUTTER, TAB_HEADER_HEIGHT } from './Theme';

// 空状态图标的温和呼吸与悬浮动效限 30fps，兼顾流畅感与待机省电；离屏、切页或减弱动态时立即停止。
const AMBIENT_FRAME_RATE: ExpectedFrameRateRange = { min: 0, max: 30, expected: 30 };
const HALO_BREATHE_MS = 2600;
const GLOW_BREATHE_MS = 2200;
const FLOAT_PERIOD_MS = 2000;
const ENTER_DELAY_MS = 16;
const AMBIENT_START_DELAY_MS = 320;

// 两个一级页共用同一可视区。固定图标槽和标题行，不让不同长度的说明改变图标的基线。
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
  @Local private haloEnterScale: number = 0.74;
  @Local private glowEnterScale: number = 0.8;
  @Local private discEnterScale: number = 0.7;
  @Local private discEnterAngle: number = -9;
  @Local private contentOpacity: number = 0;
  @Local private contentOffsetY: number = 10;
  @Local private haloPulseScale: number = 1;
  @Local private haloPulseAlpha: number = 1;
  @Local private glowPulseScale: number = 1;
  @Local private glowPulseAlpha: number = 1;
  @Local private discFloatY: number = 0;
  @Local private discFloatAngle: number = 0;
  @Local private glyphPulseScale: number = 1;
  private mounted: boolean = false;
  private ambientRunning: boolean = false;
  private enterTimer: number = -1;
  private ambientTimer: number = -1;

  aboutToAppear(): void {
    this.mounted = true;
    if (!this.motion) {
      this.snapToRest();
    }
  }

  aboutToDisappear(): void {
    this.mounted = false;
    this.clearTimers();
    this.ambientRunning = false;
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
    if (this.ambientTimer >= 0) {
      clearTimeout(this.ambientTimer);
      this.ambientTimer = -1;
    }
  }

  private snapToRest(): void {
    this.entered = true;
    this.haloEnterScale = 1;
    this.glowEnterScale = 1;
    this.discEnterScale = 1;
    this.discEnterAngle = 0;
    this.contentOpacity = 1;
    this.contentOffsetY = 0;
    this.resetAmbientValues();
  }

  private resetEnterValues(): void {
    this.entered = false;
    this.haloEnterScale = 0.74;
    this.glowEnterScale = 0.8;
    this.discEnterScale = 0.7;
    this.discEnterAngle = -9;
    this.contentOpacity = 0;
    this.contentOffsetY = 10;
  }

  private resetAmbientValues(): void {
    this.haloPulseScale = 1;
    this.haloPulseAlpha = 1;
    this.glowPulseScale = 1;
    this.glowPulseAlpha = 1;
    this.discFloatY = 0;
    this.discFloatAngle = 0;
    this.glyphPulseScale = 1;
  }

  private stopAmbient(): void {
    if (this.ambientTimer >= 0) {
      clearTimeout(this.ambientTimer);
      this.ambientTimer = -1;
    }
    if (!this.ambientRunning) {
      return;
    }
    this.ambientRunning = false;
    if (!this.mounted) {
      this.resetAmbientValues();
      return;
    }
    this.getUIContext().animateTo({ duration: 0 }, (): void => {
      this.resetAmbientValues();
    });
  }

  private startAmbient(): void {
    if (!this.mounted || !this.visible || !this.motion || this.viewport <= 0 || this.ambientRunning) {
      return;
    }
    this.ambientRunning = true;
    const ui = this.getUIContext();
    const tiltEnd = this.proxy ? 4 : -3.5;
    // 直接从静止基准位起步做往返缓动，与入场弹簧无缝衔接，不产生瞬跳。
    ui.animateTo({
      duration: HALO_BREATHE_MS,
      curve: Curve.EaseInOut,
      iterations: -1,
      playMode: PlayMode.Alternate,
      expectedFrameRateRange: AMBIENT_FRAME_RATE
    }, (): void => {
      this.haloPulseScale = 1.09;
      this.haloPulseAlpha = 0.72;
    });
    ui.animateTo({
      duration: GLOW_BREATHE_MS,
      delay: 260,
      curve: Curve.EaseInOut,
      iterations: -1,
      playMode: PlayMode.Alternate,
      expectedFrameRateRange: AMBIENT_FRAME_RATE
    }, (): void => {
      this.glowPulseScale = 1.07;
      this.glowPulseAlpha = 0.78;
    });
    ui.animateTo({
      duration: FLOAT_PERIOD_MS,
      delay: 120,
      curve: Curve.EaseInOut,
      iterations: -1,
      playMode: PlayMode.Alternate,
      expectedFrameRateRange: AMBIENT_FRAME_RATE
    }, (): void => {
      this.discFloatY = -7;
      this.discFloatAngle = tiltEnd;
      this.glyphPulseScale = 1.06;
    });
  }

  private playEntrance(): void {
    if (!this.mounted || !this.visible || !this.motion || this.viewport <= 0) {
      return;
    }
    this.entered = true;
    const ui = this.getUIContext();
    ui.animateTo({ curve: curves.responsiveSpringMotion(0.42, 0.84) }, (): void => {
      this.contentOpacity = 1;
      this.contentOffsetY = 0;
      this.haloEnterScale = 1;
    });
    ui.animateTo({ curve: curves.responsiveSpringMotion(0.42, 0.84), delay: 45 }, (): void => {
      this.glowEnterScale = 1;
    });
    ui.animateTo({ curve: curves.responsiveSpringMotion(0.46, 0.76), delay: 90 }, (): void => {
      this.discEnterScale = 1;
      this.discEnterAngle = 0;
    });
    this.ambientTimer = setTimeout((): void => {
      this.ambientTimer = -1;
      this.startAmbient();
    }, AMBIENT_START_DELAY_MS);
  }

  private syncAnimation(): void {
    if (!this.mounted || this.viewport <= 0) {
      return;
    }
    if (!this.motion) {
      this.clearTimers();
      this.stopAmbient();
      this.getUIContext().animateTo({ duration: 0 }, (): void => {
        this.snapToRest();
      });
      return;
    }
    if (!this.visible) {
      this.clearTimers();
      this.stopAmbient();
      // 切离页签或后台预加载期间重置入场态，切回可见时再完整播放入场与呼吸动效。
      this.getUIContext().animateTo({ duration: 0 }, (): void => {
        this.resetEnterValues();
      });
      return;
    }
    if (!this.entered) {
      if (this.enterTimer >= 0) {
        return;
      }
      this.enterTimer = setTimeout((): void => {
        this.enterTimer = -1;
        this.playEntrance();
      }, ENTER_DELAY_MS);
      return;
    }
    if (!this.ambientRunning && this.ambientTimer < 0) {
      this.startAmbient();
    }
  }

  private top(): number {
    return this.topInset + TAB_HEADER_HEIGHT;
  }

  private bottom(): number {
    return this.ui.floating ? FLOATING_BAR_INSET : 16;
  }

  private bodyHeight(): number {
    return Math.max(330, this.viewport - this.top() - this.bottom());
  }

  @Builder
  private Emblem() {
    Stack() {
      // 外圈光晕：外层承接入场弹性缩放，内层承接持续呼吸缩放，避免动画属性互相覆盖。
      Stack() {
        if (!this.ui.isDark) {
          Image($r('app.media.sub_halo')).width(138).height(138).draggable(false)
            .scale({ x: this.haloPulseScale, y: this.haloPulseScale })
            .opacity(this.haloPulseAlpha)
        } else {
          Circle().width(132).height(132).fill(this.ui.palette.brandSoft)
            .scale({ x: this.haloPulseScale, y: this.haloPulseScale })
            .opacity(0.44 * this.haloPulseAlpha)
        }
      }
      .scale({ x: this.haloEnterScale, y: this.haloEnterScale })

      Stack() {
        if (!this.ui.isDark) {
          Image($r('app.media.sub_glow')).width(112).height(112).draggable(false)
            .scale({ x: this.glowPulseScale, y: this.glowPulseScale })
            .opacity(this.glowPulseAlpha)
        } else {
          Circle().width(108).height(108).fill(this.ui.palette.brandSoft)
            .scale({ x: this.glowPulseScale, y: this.glowPulseScale })
            .opacity(this.glowPulseAlpha)
        }
      }
      .scale({ x: this.glowEnterScale, y: this.glowEnterScale })

      Stack() {
        Stack() {
          if (!this.ui.isDark) {
            Image(this.proxy ? $r('app.media.px_disc') : $r('app.media.sub_disc'))
              .width(118).height(118).translate({ y: 5 }).draggable(false)
          } else {
            Circle().width(84).height(84).fill(this.ui.palette.cardBackground)
              .shadow({ radius: 16, color: '#30000000', offsetY: 5 })
          }
          Stack() {
            VergaGlyph({
              source: this.proxy ? $r('app.media.px_empty') : $r('app.media.sub_empty'),
              edge: 40, ink: this.ui.palette.brand
            }).id(this.proxy ? 'verga-empty-symbol' : 'verga-empty-subscription')
          }
          .scale({ x: this.glyphPulseScale, y: this.glyphPulseScale })
        }
        .translate({ y: this.discFloatY })
        .rotate({ angle: this.discFloatAngle })
      }
      .scale({ x: this.discEnterScale, y: this.discEnterScale })
      .rotate({ angle: this.discEnterAngle })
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

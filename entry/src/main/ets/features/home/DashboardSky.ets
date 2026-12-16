import { curves } from '@kit.ArkUI';
import { AppearanceState, appAppearance } from '../../components/AppearanceState';
import { alphaColor, clearColor, mixColor, MaskPower, skyColors, SkyColors } from './DashboardHeroColors';
import { HeroScrollState, PARALLAX_SHRINK, parallaxProgress, parallaxShift } from './DashboardParallax';

const SKY_HEIGHT = 354;
const MASK_CENTER = 92;
const SKY_FADE_OUT = 900;
const SKY_CURVE = curves.cubicBezierCurve(0.28, 0.06, 0.22, 1);
// 首屏淡没时天色保留四成，标题栏背后还留一点主题色。
const SCROLL_FADE = 0.6;
// 入场：光晕从 1.08 倍收回并淡入，像连接开关的光亮起来。
const ENTER_CURVE = curves.cubicBezierCurve(0.2, 0.7, 0.2, 1);
// 色晕漂移每秒只走二十来 vp，30 帧看不出差别；不限帧时首页静止着也按 120Hz 一直重画。
const DRIFT_FRAME_RATE: ExpectedFrameRateRange = { min: 0, max: 30, expected: 30 };

/**
 * 一团会漂移的色晕：径向渐变（中心有色、向外透明），没有模糊滤镜。active 时在原位附近缓慢往返漂移，
 * 周期各不相同，叠在一起会互相混色；不 active（页面不可见、减弱动态、未连接）时停在原位，不做持续动画。
 */
@ComponentV2
struct SkyBloom {
  @Param centerX: number = 0;
  @Param centerY: number = 0;
  @Param radius: number = 100;
  @Param color: string = '#00000000';
  @Param driftX: number = 0;
  @Param driftY: number = 0;
  @Param period: number = 20000;
  @Param active: boolean = false;
  @Param settle: boolean = false;
  @Local private offsetX: number = 0;
  @Local private offsetY: number = 0;
  @Local private grow: number = 1;
  private timer: number = -1;

  aboutToAppear(): void {
    this.sync();
  }

  aboutToDisappear(): void {
    if (this.timer >= 0) { clearTimeout(this.timer); }
  }

  @Monitor('active')
  sync(): void {
    if (this.timer >= 0) { clearTimeout(this.timer); this.timer = -1; }
    // 跳出监听回调后再开启动画。断开时随背景缓慢归位，离屏与减弱动态时立即停止。
    this.timer = setTimeout((): void => {
      this.timer = -1;
      const ui = this.getUIContext();
      if (this.active) {
        ui.animateTo({ duration: this.period, curve: Curve.EaseInOut, iterations: -1, playMode: PlayMode.Alternate,
          expectedFrameRateRange: DRIFT_FRAME_RATE },
          (): void => { this.offsetX = this.driftX; this.offsetY = this.driftY; this.grow = 1.3; });
      } else {
        ui.animateTo({ duration: this.settle ? SKY_FADE_OUT : 0, curve: Curve.EaseInOut,
          expectedFrameRateRange: DRIFT_FRAME_RATE },
          (): void => { this.offsetX = 0; this.offsetY = 0; this.grow = 1; });
      }
    }, 0);
  }

  build() {
    Column()
      .width(this.radius * 2)
      .height(this.radius * 2)
      .radialGradient({
        center: [this.radius, this.radius],
        radius: this.radius,
        colors: [[this.color, 0], [alphaColor(this.color, 0.5), 0.45], [clearColor(this.color), 1]]
      })
      .position({ x: this.centerX - this.radius, y: this.centerY - this.radius })
      .translate({ x: this.offsetX, y: this.offsetY })
      .scale({ x: this.grow, y: this.grow })
  }
}

/**
 * 首页背后的背景：浅底上几团小而软的色晕（径向渐变，没有模糊滤镜），已连接时各按不同周期缓慢漂移、
 * 偶尔交叠混色，连上时从连接开关位置向外晕开；未连接是珍珠白底上几乎看不见的几团淡色，静止不动。
 * 整层跟着首屏的连接开关滚动。持续漂移只在首页可见且没开减弱动态时才跑。
 */
@ComponentV2
export struct DashboardSky {
  @Local private appStyle: AppearanceState = appAppearance;
  @Param power: MaskPower = 'off';
  @Param contentTop: number = 0;
  @Param skyWidth: number = 0;
  @Param motionEnabled: boolean = false;
  @Param entering: boolean = false;
  @Param scroll: HeroScrollState = new HeroScrollState();
  @Local private shown: boolean = true;

  aboutToAppear(): void {
    this.shown = !this.entering;
  }

  private colors(): SkyColors {
    return skyColors(this.appStyle.palette.brand, this.appStyle.isDark, this.appStyle.palette.pageBackground);
  }

  // 已连接的五团色晕：主题色 + 紫 / 青 / 淡粉，都是浅色，叠在一起会互相混色。
  private bloom(index: number): string {
    const dark = this.appStyle.isDark;
    const base = dark ? 0xFF0E1220 : 0xFFFFFFFF;
    const hues: number[] = [this.appStyle.palette.brand, 0xFF7B61FF, 0xFF2FB8E8, 0xFF3FC8D8, 0xFFE58AD8];
    const mixes: number[] = dark ? [0.45, 0.38, 0.4, 0.3, 0.3] : [0.34, 0.38, 0.32, 0.26, 0.22];
    const alphas: number[] = dark ? [0.34, 0.3, 0.3, 0.28, 0.28] : [0.52, 0.5, 0.44, 0.4, 0.36];
    return alphaColor(mixColor(base, hues[index], mixes[index]), alphas[index]);
  }

  private offBloom(index: number): string {
    if (this.appStyle.isDark) {
      return alphaColor([0xFF1C2A44, 0xFF241F3B, 0xFF2A2230][index], [0.5, 0.4, 0.28][index]);
    }
    return alphaColor([0xFFD6E4FA, 0xFFE5E0F6, 0xFFF6E5DE][index], [0.4, 0.38, 0.3][index]);
  }

  private layerOpacity(on: boolean): number {
    if (on) {
      return this.power === 'on' ? 1 : this.power === 'busy' ? 0.45 : 0;
    }
    return this.power === 'on' ? 0 : 1;
  }

  @Computed
  get skyVisible(): boolean {
    return this.motionEnabled && this.scroll.offset < 240;
  }

  @Computed
  get drifting(): boolean {
    return this.skyVisible && this.power !== 'off';
  }

  private skyMotion(): AnimateParam {
    if (!this.skyVisible) { return { duration: 0 }; }
    return { duration: this.power === 'off' ? SKY_FADE_OUT : this.power === 'busy' ? 720 : 1200, curve: SKY_CURVE };
  }

  private silkOpacity(): number {
    const rest = 0.15;
    const connected = this.appStyle.isDark ? 0.25 : 0.44;
    return rest + (connected - rest) * this.layerOpacity(true);
  }

  // 参数只用来区分两层；随状态变化的值都在内部读 this，按值传参的 @Builder 才能刷新。
  @Builder
  Layer(on: boolean) {
    Stack({ alignContent: Alignment.TopStart }) {
      if (on) {
        // 几团小而软的色晕，散在左边缘 / 右上 / 右下，连接开关周围和大部分区域保持干净的底色（设计稿「流动晕染」）
        SkyBloom({ centerX: this.skyWidth * 0.64, centerY: this.contentTop + 62, radius: 156, color: this.bloom(0), driftX: 130, driftY: 70,
          period: 9000, active: this.drifting, settle: this.skyVisible })
        SkyBloom({ centerX: this.skyWidth - 30, centerY: this.contentTop - 10, radius: 125, color: this.bloom(1), driftX: -120, driftY: 80,
          period: 11000, active: this.drifting, settle: this.skyVisible })
        SkyBloom({ centerX: this.skyWidth - 60, centerY: this.contentTop + 195, radius: 135, color: this.bloom(2), driftX: -130, driftY: -70,
          period: 13000, active: this.drifting, settle: this.skyVisible })
        SkyBloom({ centerX: 40, centerY: this.contentTop + 220, radius: 110, color: this.bloom(3), driftX: 110, driftY: -55,
          period: 10000, active: this.drifting, settle: this.skyVisible })
        SkyBloom({ centerX: this.skyWidth - 10, centerY: this.contentTop + 180, radius: 100, color: this.bloom(4), driftX: -100, driftY: 60,
          period: 12000, active: this.drifting, settle: this.skyVisible })
      } else {
        // 未连接：珍珠白底上几乎看不见的冷蓝 / 淡紫 / 暖桃，静止不动
        SkyBloom({ centerX: 10, centerY: this.contentTop + 90, radius: 125, color: this.offBloom(0), active: false })
        SkyBloom({ centerX: this.skyWidth - 20, centerY: this.contentTop, radius: 120, color: this.offBloom(1), active: false })
        SkyBloom({ centerX: this.skyWidth - 50, centerY: this.contentTop + 195, radius: 125, color: this.offBloom(2), active: false })
      }
    }
    .width('100%')
    .height(this.contentTop + SKY_HEIGHT)
    .linearGradient({
      angle: 180,
      colors: [[on ? this.colors().onTop : this.colors().offTop, 0],
        [on ? this.colors().onMid : this.colors().offMid, on ? 0.5 : 0.6],
        [this.appStyle.palette.pageBackground, 1]]
    })
    .opacity(this.layerOpacity(on))
    // 只淡入淡出，不缩放：这一层是整块矩形，缩放时它的边会像一个方形在扩散。
    .animation(this.skyMotion())
  }

  // 上滑时让光晕中心和连接开关中心走同样的距离，包括首屏缩小带来的那一段。
  private rise(): number {
    const offset = Math.max(0, this.scroll.offset);
    return offset - parallaxShift(offset) + MASK_CENTER * PARALLAX_SHRINK * parallaxProgress(offset);
  }

  // 顶部下拉时不能整层下移，否则屏幕顶端露出页面底色：以顶边为锚点拉长，让光晕中心跟上连接开关。
  private stretch(): number {
    return 1 + Math.max(0, -this.scroll.offset) / (this.contentTop + MASK_CENTER);
  }

  @Builder
  Glows() {
    Stack({ alignContent: Alignment.TopStart }) {
      this.Layer(false)
      this.Layer(true)
      Image($r('app.media.verga_silk')).draggable(false).objectFit(ImageFit.Fill)
        .width('100%').height(228).position({ x: 0, y: this.contentTop - 33 })
        .opacity(this.silkOpacity())
        .translate({ y: (1 - this.layerOpacity(true)) * 8 })
        .scale({ x: 1.04 - this.layerOpacity(true) * 0.04, y: 1, centerX: '72%' })
        .animation(this.skyMotion())
      // 卡片全部关闭时色晕底边直接露出；叠加底部淡出，避免漂移放大后在 SKY_HEIGHT 处被硬裁切。
      Column()
        .width('100%')
        .height(96)
        .position({ x: 0, y: this.contentTop + SKY_HEIGHT - 96 })
        .linearGradient({
          angle: 180,
          colors: [
            [clearColor(this.appStyle.palette.pageBackground), 0],
            [alphaColor(this.appStyle.palette.pageBackground, 0.55), 0.55],
            [this.appStyle.palette.pageBackground, 1]
          ]
        })
    }
    .width('100%')
    .height(this.contentTop + SKY_HEIGHT)
    .clip(true)
    .opacity(this.shown ? 1 : 0)
    .scale({ x: this.shown ? 1 : 1.08, y: this.shown ? 1 : 1.08, centerX: '50%',
      centerY: this.contentTop + MASK_CENTER })
    .animation({ duration: this.entering && this.motionEnabled ? 800 : 0, curve: ENTER_CURVE })
    .onAppear((): void => { this.shown = true; })
  }

  // 滚动变换放在外层，不受内层入场动画的影响。
  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      this.Glows()
    }
    .width('100%')
    .height(this.contentTop + SKY_HEIGHT)
    .translate({ y: -this.rise() })
    .scale({ y: this.stretch(), centerY: 0 })
    .opacity(1 - SCROLL_FADE * parallaxProgress(this.scroll.offset))
    .hitTestBehavior(HitTestMode.None)
    .accessibilityLevel('no')
  }
}

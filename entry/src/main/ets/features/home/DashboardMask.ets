import { appAppearance } from '../../components/AppearanceState';
import { curves } from '@kit.ArkUI';
import { CometDust, CometGlint } from './DashboardCometEffects';
import { MaskPower } from './DashboardHeroColors';
import { CYCLE_MS, OrbitClock, OrbitTrack, ORBIT_CAMERA, VIOLET_ORBIT, ROSE_ORBIT, orbitAngle } from './DashboardOrbit';

export const DASHBOARD_ORBIT_SIZE = 222;
const ORBIT_FRAME_RATE: ExpectedFrameRateRange = { min: 0, max: 30, expected: 30 };
const REVEAL_CURVE = curves.cubicBezierCurve(0.32, 0.08, 0.16, 1);
const RELEASE_CURVE = curves.springMotion(0.38, 0.73);

// 失败时的晃动：每帧 [位移, 时长]，对应设计稿 550ms 的关键帧。
const SHAKE_FRAMES: number[][] = [[-7, 83], [6, 83], [-4, 83], [3, 83], [-1, 83], [0, 135]];
const SHAKE_DELAY = 150;
// 失败描边闪红时长，略长于延迟加晃动总耗时，结束后回到常态描边。
const FAILED_RIM_MS = 750;

// 成功时只播放一次。星芒与连接态一起卸载，断开或切出首页时不留下等待回调。
@ComponentV2
struct ConnectionSparkle {
  @Param edge: number = 252;
  @Local private flashAlpha: number = 0;
  @Local private spread: number = 0.62;
  @Local private turn: number = -18;

  private light(flashAlpha: number, spread: number, turn: number): void {
    this.flashAlpha = flashAlpha;
    this.spread = spread;
    this.turn = turn;
  }

  build() {
    Image($r('app.media.verga_orbit_sparks'))
      .width(this.edge)
      .height(this.edge)
      .opacity(this.flashAlpha)
      .scale({ x: this.spread, y: this.spread })
      .rotate({ angle: this.turn })
      .hitTestBehavior(HitTestMode.None)
      .accessibilityLevel('no')
      .onAppear((): void => {
        this.getUIContext().keyframeAnimateTo({ iterations: 1 }, [
          { duration: 270, curve: Curve.EaseOut, event: (): void => this.light(1, 0.94, -5) },
          { duration: 220, curve: Curve.Linear, event: (): void => this.light(0.96, 1.04, 0) },
          { duration: 570, curve: Curve.EaseOut, event: (): void => this.light(0, 1.15, 10) }
        ]);
      })
  }
}

@ComponentV2
export struct DashboardMask {
  @Param power: MaskPower = 'off';
  @Param motionEnabled: boolean = false;
  @Param interactive: boolean = true;
  @Param failedTrigger: number = 0;
  @Param maskWidth: number = DASHBOARD_ORBIT_SIZE;
  @Param label: Resource = $r('app.string.action_connect');
  @Event onToggle: () => void = (): void => {};
  @Local private shift: number = 0;
  @Local private rimAlert: boolean = false;
  @Local private mounted: boolean = false;
  @Local private pressed: boolean = false;
  @Local private sparkle: boolean = false;
  @Local private elapsed: number = 0;
  @Local private glide: number = 0;
  private readonly clock: OrbitClock = new OrbitClock();
  private rimTimer: number = -1;

  private clearRimTimer(): void {
    if (this.rimTimer !== -1) {
      clearTimeout(this.rimTimer);
      this.rimTimer = -1;
    }
  }

  @Computed
  get powered(): boolean {
    return this.power !== 'off';
  }

  @Monitor('powered')
  onPowerChange(): void {
    // 连接时先快后慢，断开时顺势滑行一小段。只在启停边沿追加行程，连接成功不重复加速。
    if (this.mounted && this.motionEnabled) {
      this.glide += this.powered ? 380 : 230;
    }
    if (this.powered) {
      this.clearRimTimer();
      this.rimAlert = false;
    }
  }

  @Monitor('power')
  onConnectionChange(): void {
    this.sparkle = this.power === 'on' && this.mounted && this.motionEnabled;
  }

  @Monitor('failedTrigger')
  shake(): void {
    if (this.failedTrigger <= 0 || !this.mounted) {
      return;
    }
    this.clearRimTimer();
    this.rimAlert = true;
    this.rimTimer = setTimeout((): void => {
      this.rimTimer = -1;
      if (this.mounted) {
        this.rimAlert = false;
      }
    }, FAILED_RIM_MS);
    if (!this.motionEnabled) {
      return;
    }
    const frames: KeyframeState[] = SHAKE_FRAMES.map<KeyframeState>((frame: number[]): KeyframeState => ({
      duration: frame[1], curve: Curve.EaseInOut, event: (): void => { this.shift = frame[0]; }
    }));
    this.getUIContext().keyframeAnimateTo({ delay: SHAKE_DELAY, iterations: 1 }, frames);
  }

  aboutToDisappear(): void {
    this.mounted = false;
    this.clearRimTimer();
  }

  @Computed
  get unit(): number {
    return this.maskWidth / DASHBOARD_ORBIT_SIZE;
  }

  @Computed
  get spinning(): boolean {
    return this.mounted && this.motionEnabled && this.powered;
  }

  @Monitor('spinning')
  syncOrbit(): void {
    this.elapsed = this.clock.sync(this.spinning, Date.now());
  }

  private revolution(period: number): AnimateParam {
    return this.spinning ?
      { duration: period, curve: Curve.Linear, iterations: -1, expectedFrameRateRange: ORBIT_FRAME_RATE } :
      { duration: 0 };
  }

  private angle(track: OrbitTrack): number {
    return orbitAngle(track, this.elapsed) + (this.spinning ? 360 * track.direction : 0);
  }

  private glideMotion(): AnimateParam {
    if (!this.motionEnabled) { return { duration: 0 }; }
    return this.powered ? { duration: 660, curve: REVEAL_CURVE } : { duration: 430, curve: Curve.EaseOut };
  }

  @Monitor('motionEnabled', 'interactive')
  resetTouch(): void {
    if (!this.motionEnabled || !this.interactive) { this.pressed = false; }
    if (!this.motionEnabled) { this.sparkle = false; }
  }

  private pressMotion(): AnimateParam {
    if (!this.motionEnabled) { return { duration: 0 }; }
    return this.pressed ? { duration: 88, curve: Curve.EaseOut } : { curve: RELEASE_CURVE };
  }

  @Builder
  Layer(source: Resource, edge: number, dx: number = 0, dy: number = 0) {
    Image(source)
      .width(edge * this.unit)
      .height(edge * this.unit)
      .objectFit(ImageFit.Contain)
      .translate({ x: dx * this.unit, y: dy * this.unit })
      .draggable(false)
      .hitTestBehavior(HitTestMode.None)
      .accessibilityLevel('no')
  }

  @Builder
  Tail(track: OrbitTrack, texture: Resource) {
    Stack() {
      // 144 单位画布中，圆心为 (22,122)，球心为 (122,122)。逆行时只镜像尾光与星屑。
      Image(texture)
        .width(track.radius * 1.44 * this.unit)
        .height(track.radius * 1.44 * this.unit)
        .translate({ x: track.radius * 0.5 * this.unit, y: -track.radius * 0.5 * this.unit })
      if (this.spinning) {
        CometDust({ edge: this.maskWidth, radius: track.radius * this.unit, orbitPeriod: track.period })
        CometDust({ edge: this.maskWidth, radius: track.radius * this.unit, orbitPeriod: track.period, second: true })
      }
    }
    .width(this.maskWidth)
    .height(this.maskWidth)
    .scale({ x: 1, y: track.direction })
    .opacity(this.spinning ? 1 : 0)
    .animation({ duration: this.motionEnabled ? (this.powered ? 460 : 520) : 0, curve: Curve.EaseInOut })
  }

  @Builder
  Orbit(track: OrbitTrack, pearl: Resource, tail: Resource, beadSize: number) {
    Stack() {
      Stack() {
        Stack() {
          Stack() {
            this.Tail(track, tail)
            // 反向抵消自转，校正投影缩短，让珠体保持圆形，高光固定在同一侧。
            Stack() {
              Image(pearl)
                .objectFit(ImageFit.Fill)
                .rotate({ angle: -360 * track.direction * this.glide / track.period })
                .animation(this.glideMotion())
                .width(beadSize * this.unit)
                .height(beadSize * this.unit / Math.cos(track.tilt * Math.PI / 180))
              if (this.spinning) {
                CometGlint({ edge: beadSize * 1.65 * this.unit, elapsed: this.elapsed + this.glide })
              }
            }
            .rotate({ angle: -this.angle(track) })
            .animation(this.revolution(track.period))
            .translate({ x: track.radius * this.unit })
          }
          .rotate({ angle: this.angle(track) })
          .animation(this.revolution(track.period))
          .width(this.maskWidth)
          .height(this.maskWidth)
        }
        .rotate({ angle: 360 * track.direction * this.glide / track.period })
        .animation(this.glideMotion())
        .width(this.maskWidth)
        .height(this.maskWidth)
      }
      .width(this.maskWidth)
      .height(this.maskWidth)
      .rotate({ x: 1, angle: track.tilt, perspective: -this.getUIContext().vp2px(ORBIT_CAMERA * this.unit) })
    }
    .width(this.maskWidth)
    .height(this.maskWidth)
    .rotate({ angle: track.axis })
    .opacity(this.power === 'off' ? 0.54 : 1)
    .animation({ duration: this.motionEnabled ? 320 : 0, curve: Curve.EaseOut })
    .hitTestBehavior(HitTestMode.None)
    .accessibilityLevel('no-hide-descendants')
  }

  @Computed
  get lightAngle(): number {
    return (this.elapsed / CYCLE_MS + (this.spinning ? 1 : 0)) * 360;
  }

  private rippleMotion(duration: number): AnimateParam {
    return this.spinning ? { duration: duration, curve: Curve.EaseInOut, iterations: -1,
      playMode: PlayMode.Alternate, expectedFrameRateRange: ORBIT_FRAME_RATE } : { duration: 0 };
  }

  @Builder
  Aurora() {
    // 冷暖光带一起绕行，各自往复偏转。颜色错开的速度比光珠慢，交叠的位置随时间变化。
    Stack() {
      Stack() {
        Image($r('app.media.verga_orbit_tide'))
          .rotate({ angle: this.spinning ? 15 : -12 })
          .scale(this.spinning ? { x: 1.04, y: 0.96 } : { x: 0.97, y: 1.03 })
          .animation(this.rippleMotion(3250))
          .width(240 * this.unit)
          .height(240 * this.unit)
        Image($r('app.media.verga_orbit_bloom'))
          .rotate({ angle: this.spinning ? -14 : 9 })
          .scale(this.spinning ? { x: 0.96, y: 1.04 } : { x: 1.03, y: 0.96 })
          .animation(this.rippleMotion(2450))
          .width(240 * this.unit)
          .height(240 * this.unit)
      }
      .rotate({ angle: this.lightAngle })
      .animation(this.revolution(CYCLE_MS))
    }
    .opacity(this.powered ? 1 : this.pressed ? 0.55 : 0.18)
    .rotate({ angle: this.powered ? 0 : -48 })
    .scale(this.powered ? { x: 1, y: 1 } : this.pressed ? { x: 0.98, y: 0.98 } : { x: 0.83, y: 0.83 })
    .animation({ duration: this.motionEnabled ? (this.pressed ? 100 : this.powered ? 820 : 560) : 0, curve: REVEAL_CURVE })
    .hitTestBehavior(HitTestMode.None)
    .accessibilityLevel('no-hide-descendants')
  }

  @Builder
  Medallion() {
    Stack() {
      // 底色始终不透明，整块遮光层沿斜向平移。连接中与已连接只换底色，快速反向时沿原进度收回。
      this.Layer($r('app.media.verga_orbit_on_core'), 194, 0, 10)
      Image($r('app.media.verga_orbit_prism'))
        .rotate({ angle: -this.lightAngle })
        .animation(this.revolution(CYCLE_MS))
        .width(150 * this.unit)
        .height(150 * this.unit)
      Image($r('app.media.verga_orbit_busy_core'))
        .width(194 * this.unit)
        .height(194 * this.unit)
        .translate({ y: 10 * this.unit })
        .opacity(this.power === 'busy' ? 1 : 0)
        .animation({ duration: this.motionEnabled ? 300 : 0, curve: Curve.EaseOut })
      Stack() {
        // 242vp 中前 152vp 完全覆盖圆盘，余下 90vp 柔化扫过图标的光线。
        Image($r('app.media.verga_orbit_veil'))
          .width(154 * this.unit)
          .height(242 * this.unit)
          .translate({ y: (this.powered ? -197 : 45) * this.unit })
          .animation({ duration: this.motionEnabled ? (this.powered ? 640 : 540) : 0, curve: REVEAL_CURVE })
      }
      .width(150 * this.unit)
      .height(150 * this.unit)
      .borderRadius(75 * this.unit)
      .clip(true)
      .rotate({ angle: -28 })
      this.Layer($r('app.media.verga_orbit_core_ring'), 150)
      this.Layer($r('app.media.verga_orbit_cat'), 160)
      this.Layer($r('app.media.verga_orbit_highlight'), 148)
    }
    .width(this.maskWidth)
    .height(this.maskWidth)
    .scale(this.pressed ? { x: 0.95, y: 0.95 } : { x: 1, y: 1 })
    .animation(this.pressMotion())
    .hitTestBehavior(HitTestMode.None)
    .accessibilityLevel('no-hide-descendants')
  }

  build() {
    Stack() {
      Image($r('app.media.verga_orbit_glow'))
        .width(this.maskWidth)
        .height(this.maskWidth)
        .opacity(this.powered ? 1 : 0.1)
        .scale(this.powered ? { x: 1.04, y: 1.04 } : { x: 0.78, y: 0.78 })
        .animation({ duration: this.motionEnabled ? 610 : 0, curve: REVEAL_CURVE })
        .hitTestBehavior(HitTestMode.None)
      this.Aurora()
      this.Medallion()
      if (this.sparkle) {
        ConnectionSparkle({ edge: 252 * this.unit })
      }
      this.Orbit(ROSE_ORBIT, $r('app.media.verga_orbit_rose'), $r('app.media.verga_orbit_rose_tail'), 32)
      this.Orbit(VIOLET_ORBIT, $r('app.media.verga_orbit_violet'), $r('app.media.verga_orbit_violet_tail'), 41)
      if (this.rimAlert) {
        Row()
          .width(150 * this.unit)
          .height(150 * this.unit)
          .borderRadius(75 * this.unit)
          .border({ width: 1.5, color: $r('app.color.mask_rim_failed') })
      }
    }
    .width(this.maskWidth)
    .height(this.maskWidth)
    .borderRadius(this.maskWidth / 2)
    .attributeModifier(appAppearance.buttonLight('brand', this.interactive))
    .translate({ x: this.shift })
    .onTouch((event: TouchEvent): void => {
      if (event.type === TouchType.Down) {
        this.pressed = this.interactive && this.motionEnabled;
      } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
        this.pressed = false;
      }
    })
    .accessibilityGroup(true)
    .accessibilityText(this.label)
    .onClick((): void => { if (this.interactive) { this.onToggle(); } })
    .onAppear((): void => { this.mounted = true; })
  }
}

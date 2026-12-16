import { MaskPower } from './DashboardHeroColors';

export const DASHBOARD_ORBIT_SIZE = 222;
const ORBIT_PERIOD_MS = 7200;
const ORBIT_FRAME_RATE: ExpectedFrameRateRange = { min: 0, max: 30, expected: 30 };

interface OrbitFrame {
  halo: Resource;
  ring: Resource;
  disc: Resource;
  core: Resource;
  bead: Resource;
  beadX: number;
  beadY: number;
  dot: Resource;
  dotX: number;
  dotY: number;
}

// 两颗光珠取设计稿可见圆的左上角，导出的阴影余量在布局时统一补偿。
const ORBIT_FRAMES: Record<string, OrbitFrame> = {
  'off': {
    halo: $r('app.media.verga_orbit_off_halo'), ring: $r('app.media.verga_orbit_off_ring'),
    disc: $r('app.media.verga_orbit_off_disc'), core: $r('app.media.verga_orbit_off_core'),
    bead: $r('app.media.verga_orbit_off_bead'), beadX: 36.62, beadY: 25.32,
    dot: $r('app.media.verga_orbit_off_dot'), dotX: 166.61, dotY: 176.3
  },
  'busy': {
    halo: $r('app.media.verga_orbit_busy_halo'), ring: $r('app.media.verga_orbit_busy_ring'),
    disc: $r('app.media.verga_orbit_busy_disc'), core: $r('app.media.verga_orbit_busy_core'),
    bead: $r('app.media.verga_orbit_busy_bead'), beadX: 207.23, beadY: 128.94,
    dot: $r('app.media.verga_orbit_busy_dot'), dotX: 20.37, dotY: 87.48
  },
  'on': {
    halo: $r('app.media.verga_orbit_on_halo'), ring: $r('app.media.verga_orbit_on_ring'),
    disc: $r('app.media.verga_orbit_on_disc'), core: $r('app.media.verga_orbit_on_core'),
    bead: $r('app.media.verga_orbit_on_bead'), beadX: 187.3, beadY: 39.8,
    dot: $r('app.media.verga_orbit_on_dot'), dotX: 37.46, dotY: 163.89
  }
};

// 每个关键帧的光珠起点不同。切换配色时抵消角度差，让两颗光珠沿同一条轨道继续走。
function beadAngle(frame: OrbitFrame): number {
  return Math.atan2(frame.beadY - 105, frame.beadX - 105) * 180 / Math.PI;
}

// 失败时的晃动：每帧 [位移, 时长]，对应设计稿 550ms 的关键帧。
const SHAKE_FRAMES: number[][] = [[-7, 83], [6, 83], [-4, 83], [3, 83], [-1, 83], [0, 135]];
const SHAKE_DELAY = 150;
// 失败描边闪红时长，略长于延迟加晃动总耗时，结束后回到常态描边。
const FAILED_RIM_MS = 750;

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
  @Local private orbitOrigin: number = beadAngle(ORBIT_FRAMES['off']);
  private orbitStart: number = -1;
  private rimTimer: number = -1;

  private clearRimTimer(): void {
    if (this.rimTimer !== -1) {
      clearTimeout(this.rimTimer);
      this.rimTimer = -1;
    }
  }

  @Monitor('power')
  onPowerChange(): void {
    if (this.power !== 'off') {
      this.clearRimTimer();
      this.rimAlert = false;
    }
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
    return this.mounted && this.motionEnabled && this.power !== 'off';
  }

  // 页面隐藏、熄屏和滚出首屏都会关闭 motionEnabled。只在暂停时记录进度，旋转由渲染线程完成。
  @Monitor('power', 'motionEnabled', 'mounted')
  syncOrbit(): void {
    if (this.power === 'off') {
      this.orbitStart = -1;
      this.orbitOrigin = beadAngle(ORBIT_FRAMES['off']);
    } else if (this.spinning) {
      if (this.orbitStart < 0) { this.orbitStart = Date.now(); }
    } else if (this.orbitStart >= 0) {
      const elapsed = Math.max(0, Date.now() - this.orbitStart);
      this.orbitOrigin = (this.orbitOrigin + elapsed * 360 / ORBIT_PERIOD_MS) % 360;
      this.orbitStart = -1;
    }
  }

  private fade(): TransitionEffect {
    return this.motionEnabled ?
      TransitionEffect.OPACITY.animation({ duration: 240, curve: Curve.EaseOut }) : TransitionEffect.IDENTITY;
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
  Surface(frame: OrbitFrame) {
    Stack() {
      this.Layer(frame.halo, 216)
      this.Layer(frame.ring, 210)
      this.Layer(frame.disc, 180)
      this.Layer($r('app.media.verga_orbit_inner_ring'), 180)
      // 150vp 的核心图层带有左右 22、上 12、下 32 的阴影，实际圆心比图片中心高 10。
      this.Layer(frame.core, 194, 0, 10)
    }
    .width(this.maskWidth)
    .height(this.maskWidth)
    .transition(this.fade())
  }

  @Builder
  Beads(frame: OrbitFrame) {
    Stack() {
      // 以画板中心 (111, 111) 为原点，直径分别为 12 和 6，大珠的阴影额外下移 1。
      this.Layer(frame.bead, 29, frame.beadX - 105, frame.beadY - 104)
      this.Layer(frame.dot, 6, frame.dotX - 108, frame.dotY - 108)
    }
    .rotate({ angle: this.spinning ? this.orbitOrigin - beadAngle(frame) : 0 })
    .width(this.maskWidth)
    .height(this.maskWidth)
    .transition(this.fade())
  }

  build() {
    Stack() {
      ForEach([this.power], (state: MaskPower): void => {
        this.Surface(ORBIT_FRAMES[state])
      }, (state: MaskPower): string => state)
      this.Layer($r('app.media.verga_orbit_core_ring'), 150)
      this.Layer($r('app.media.verga_orbit_cat'), 160)
      this.Layer($r('app.media.verga_orbit_highlight'), 148)
      Stack() {
        ForEach([this.power], (state: MaskPower): void => {
          this.Beads(ORBIT_FRAMES[state])
        }, (state: MaskPower): string => state)
      }
      .rotate({ angle: this.spinning ? 360 : 0 })
      .animation(this.spinning ?
        { duration: ORBIT_PERIOD_MS, curve: Curve.Linear, iterations: -1, expectedFrameRateRange: ORBIT_FRAME_RATE } :
        { duration: 0 })
      .width(this.maskWidth)
      .height(this.maskWidth)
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
    .translate({ x: this.shift })
    .clickEffect(this.interactive && this.motionEnabled ? { level: ClickEffectLevel.LIGHT, scale: 0.97 } : null)
    .accessibilityGroup(true)
    .accessibilityText(this.label)
    .onClick((): void => { if (this.interactive) { this.onToggle(); } })
    .onAppear((): void => {
      this.orbitOrigin = beadAngle(ORBIT_FRAMES[this.power]);
      this.mounted = true;
    })
  }
}

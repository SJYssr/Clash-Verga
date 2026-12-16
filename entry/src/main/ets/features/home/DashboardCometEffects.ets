import { PASS_INTERVAL_MS, PASS_PEAK_MS } from './DashboardOrbit';

const EFFECT_RATE: ExpectedFrameRateRange = { min: 0, max: 30, expected: 30 };

// 只在光球运动期间挂载。用负延迟对齐当前圈内进度，切页恢复时无需逐帧计算两球距离。
@ComponentV2
export struct CometGlint {
  @Param edge: number = 64;
  @Param elapsed: number = 0;
  @Local private intensity: number = 0;
  @Local private gleamScale: number = 0.6;

  private glimmer(intensity: number, factor: number): void {
    this.intensity = intensity;
    this.gleamScale = factor;
  }

  build() {
    Image($r('app.media.verga_orbit_glint'))
      .width(this.edge)
      .height(this.edge)
      .scale({ x: this.gleamScale, y: this.gleamScale })
      .opacity(this.intensity)
      .onAppear((): void => {
        this.getUIContext().keyframeAnimateTo({
          iterations: -1, delay: -(this.elapsed % PASS_INTERVAL_MS), expectedFrameRateRange: EFFECT_RATE
        }, [
          { duration: PASS_PEAK_MS - 320, event: (): void => this.glimmer(0, 0.6) },
          { duration: 320, curve: Curve.EaseInOut, event: (): void => this.glimmer(1, 1.1) },
          { duration: 460, curve: Curve.EaseOut, event: (): void => this.glimmer(0, 1.35) },
          { duration: PASS_INTERVAL_MS - PASS_PEAK_MS - 460, event: (): void => this.glimmer(0, 0.6) }
        ]);
      })
  }
}

// 星屑脱离球体后逐渐落后、扩散。两簇交替，完全透明时才回到球心附近。
@ComponentV2
export struct CometDust {
  @Param edge: number = 222;
  @Param radius: number = 100;
  @Param orbitPeriod: number = 7800;
  @Param second: boolean = false;
  @Local private intensity: number = 0;
  @Local private spread: number = 0.22;
  @Local private drift: number = 0;

  private phase(t: number, alpha: number): void {
    this.intensity = alpha;
    this.spread = 0.22 + t * 1.08;
    this.drift = -t * (this.second ? 46 : 55);
  }

  private emit(): void {
    const duration = Math.round(this.orbitPeriod * 0.19);
    const step = Math.floor(duration / 4);
    this.getUIContext().keyframeAnimateTo({
      iterations: -1, delay: this.second ? -2 * step : 0, expectedFrameRateRange: EFFECT_RATE
    }, [
      { duration: step, curve: Curve.Linear, event: (): void => this.phase(0.25, 0.98) },
      { duration: step, curve: Curve.Linear, event: (): void => this.phase(0.5, 0.84) },
      { duration: duration - step * 2, curve: Curve.Linear, event: (): void => this.phase(1, 0) }
    ]);
  }

  build() {
    Stack() {
      Image($r('app.media.verga_orbit_dust'))
        .width(0.39 * this.radius)
        .height(0.43 * this.radius)
        .opacity(this.intensity)
        .scale({ x: this.second ? -this.spread : this.spread, y: this.spread })
        .translate({ x: this.radius, y: -this.radius * 0.08 })
    }
    .width(this.edge)
    .height(this.edge)
    .rotate({ angle: this.drift })
    .onAppear((): void => this.emit())
  }
}

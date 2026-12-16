import { curves } from '@kit.ArkUI';
import { appearanceFade } from './AppearancePalette';
import { AppearanceState, appAppearance } from './AppearanceState';
import { SymbolIcon } from './SymbolIcon';

export type VergaEmptyScene = 'proxy' | 'subscription' | 'empty' | 'connecting' | 'noMatch' | 'failed';

// 环境动效限 30fps，兼顾丝滑质感与待机省电；离屏、切页或开启减弱动态时立即停掉。
const AMBIENT_FRAME_RATE: ExpectedFrameRateRange = { min: 0, max: 30, expected: 30 };
const ENTER_DELAY_MS = 16;
const AMBIENT_START_DELAY_MS = 300;
const RIPPLE_PERIOD_MS = 2100;
const RIPPLE_STAGGER_MS = 1050;
const ERROR_HEX_LIGHT = 0xFFE5484D;
const ERROR_HEX_DARK = 0xFFFF6B6B;

function tintAlpha(color: number, alpha: number): number {
  const clamped = Math.max(0, Math.min(1, alpha));
  return ((Math.round(clamped * 255) << 24) | (color & 0x00FFFFFF)) >>> 0;
}

function tintAlphaHex(color: number, alpha: number): string {
  const clamped = Math.max(0, Math.min(1, alpha));
  const a = Math.round(clamped * 255).toString(16).padStart(2, '0').toUpperCase();
  const rgb = (color & 0x00FFFFFF).toString(16).padStart(6, '0').toUpperCase();
  return `#${a}${rgb}`;
}

@Builder
function emptySlot(): void {}

/**
 * Clash Verga 原创空状态与连接态动效插画系统：
 * - proxy：星轨路由棱镜（双层轨道、双信标公转与悬浮路由翼棱镜）
 * - subscription：悬浮订阅卡组（三层叠放订阅卡、云端链路徽章与悬浮加号星标）
 * - connecting：脉冲遥测握手波（双层扩散声呐波纹、轨道数据包与律动遥测柱）
 * - empty：静谧棱镜视窗（斜角磨砂底板、悬浮棱镜卡与微光几何星点）
 * - noMatch：扫描棱镜（慢旋雷达圈与轻摆检索徽章）
 * - failed：断链警示徽章（柔和警示光晕、虚线断环与呼吸告警卡）
 *
 * 所有状态（connecting / empty / noMatch / failed）共用 148vp 高度，避免状态切换时页面纵向跳动。
 */
@ComponentV2
export struct VergaEmptyArt {
  @Local private ui: AppearanceState = appAppearance;
  @Param scene: VergaEmptyScene = 'empty';
  @Param motion: boolean = true;
  @Param visible: boolean = true;
  @Param icon?: Resource = undefined;
  @Param emblemId: string = '';
  @Param hasCustomFront: boolean = false;
  @BuilderParam customFront: () => void = emptySlot;

  // 外层入场弹簧属性（与内层无限环境动画隔离，避免 ArkUI 动画属性互相覆盖）
  @Local private stageEntered: boolean = false;
  @Local private enterAuraScale: number = 0.72;
  @Local private enterBackScale: number = 0.84;
  @Local private enterBackY: number = 14;
  @Local private enterHeroScale: number = 0.74;
  @Local private enterHeroY: number = 12;
  @Local private enterHeroAngle: number = -7;
  @Local private enterHeroAlpha: number = 0;

  // 内层 30fps 环境循环属性：一律从静止基准位起步，与入场弹簧无缝衔接
  @Local private auraPulseScale: number = 1;
  @Local private auraPulseAlpha: number = 1;
  @Local private orbitSpinOuter: number = 0;
  @Local private orbitSpinInner: number = 0;
  @Local private heroFloatY: number = 0;
  @Local private heroFloatAngle: number = 0;
  @Local private backFloatY: number = 0;
  @Local private backFloatAngle: number = 0;
  @Local private midFloatY: number = 0;
  @Local private midFloatAngle: number = 0;
  @Local private sparkFloatY: number = 0;
  @Local private sparkPulseScale: number = 1;
  @Local private rippleAScale: number = 0.86;
  @Local private rippleAAlpha: number = 0.48;
  @Local private rippleBScale: number = 0.86;
  @Local private rippleBAlpha: number = 0;
  @Local private eqBarA: number = 0.56;
  @Local private eqBarB: number = 1.0;
  @Local private eqBarC: number = 0.72;
  @Local private scanTilt: number = 0;
  @Local private glyphBreathe: number = 1;

  private mounted: boolean = false;
  private ambientRunning: boolean = false;
  private activeScene: VergaEmptyScene = 'empty';
  private animationEpoch: number = 0;
  private enterTimer: number = -1;
  private ambientTimer: number = -1;
  private rippleBTimer: number = -1;

  aboutToAppear(): void {
    this.mounted = true;
    this.activeScene = this.scene;
    if (!this.motion) {
      this.snapToRest();
    } else if (this.visible) {
      this.scheduleEntrance();
    }
  }

  aboutToDisappear(): void {
    this.mounted = false;
    ++this.animationEpoch;
    this.clearTimers();
    this.ambientRunning = false;
  }

  @Monitor('visible', 'motion', 'scene')
  onStateChanged(): void {
    if (!this.mounted) {
      return;
    }
    const sceneChanged = this.activeScene !== this.scene;
    this.activeScene = this.scene;
    if (!this.motion) {
      ++this.animationEpoch;
      this.clearTimers();
      this.stopAmbient();
      this.getUIContext().animateTo({ duration: 0 }, (): void => {
        this.snapToRest();
      });
      return;
    }
    if (!this.visible) {
      ++this.animationEpoch;
      this.clearTimers();
      this.stopAmbient();
      this.getUIContext().animateTo({ duration: 0 }, (): void => {
        this.resetEnterValues();
      });
      return;
    }
    if (sceneChanged) {
      ++this.animationEpoch;
      this.clearTimers();
      this.stopAmbient();
      this.getUIContext().animateTo({ duration: 0 }, (): void => {
        this.resetEnterValues();
      });
      this.scheduleEntrance();
      return;
    }
    if (!this.stageEntered) {
      this.scheduleEntrance();
    } else if (!this.ambientRunning && this.ambientTimer < 0) {
      this.startAmbient(this.animationEpoch);
    }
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
    if (this.rippleBTimer >= 0) {
      clearTimeout(this.rippleBTimer);
      this.rippleBTimer = -1;
    }
  }

  private snapToRest(): void {
    this.stageEntered = true;
    this.enterAuraScale = 1;
    this.enterBackScale = 1;
    this.enterBackY = 0;
    this.enterHeroScale = 1;
    this.enterHeroY = 0;
    this.enterHeroAngle = 0;
    this.enterHeroAlpha = 1;
    this.resetAmbientValues();
  }

  private resetEnterValues(): void {
    this.stageEntered = false;
    this.enterAuraScale = 0.72;
    this.enterBackScale = 0.84;
    this.enterBackY = 14;
    this.enterHeroScale = 0.74;
    this.enterHeroY = 12;
    this.enterHeroAngle = this.scene === 'subscription' ? 6 : -7;
    this.enterHeroAlpha = 0;
  }

  private resetAmbientValues(): void {
    this.auraPulseScale = 1;
    this.auraPulseAlpha = 1;
    this.orbitSpinOuter = 0;
    this.orbitSpinInner = 0;
    this.heroFloatY = 0;
    this.heroFloatAngle = 0;
    this.backFloatY = 0;
    this.backFloatAngle = 0;
    this.midFloatY = 0;
    this.midFloatAngle = 0;
    this.sparkFloatY = 0;
    this.sparkPulseScale = 1;
    this.rippleAScale = 0.86;
    this.rippleAAlpha = this.motion ? 0.48 : 0.3;
    this.rippleBScale = this.motion ? 0.86 : 1.42;
    this.rippleBAlpha = this.motion ? 0 : 0.16;
    this.eqBarA = 0.56;
    this.eqBarB = 1.0;
    this.eqBarC = 0.72;
    this.scanTilt = 0;
    this.glyphBreathe = 1;
  }

  private stopAmbient(): void {
    if (this.ambientTimer >= 0) {
      clearTimeout(this.ambientTimer);
      this.ambientTimer = -1;
    }
    if (this.rippleBTimer >= 0) {
      clearTimeout(this.rippleBTimer);
      this.rippleBTimer = -1;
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

  private scheduleEntrance(): void {
    if (this.enterTimer >= 0) {
      return;
    }
    const epoch = this.animationEpoch;
    this.enterTimer = setTimeout((): void => {
      this.enterTimer = -1;
      this.playEntrance(epoch);
    }, ENTER_DELAY_MS);
  }

  private playEntrance(epoch: number): void {
    if (!this.mounted || !this.visible || !this.motion || epoch !== this.animationEpoch) {
      return;
    }
    this.stageEntered = true;
    const ui = this.getUIContext();
    ui.animateTo({ curve: curves.responsiveSpringMotion(0.42, 0.84) }, (): void => {
      this.enterAuraScale = 1;
      this.enterHeroAlpha = 1;
    });
    ui.animateTo({ curve: curves.responsiveSpringMotion(0.44, 0.82), delay: 40 }, (): void => {
      this.enterBackScale = 1;
      this.enterBackY = 0;
    });
    ui.animateTo({ curve: curves.responsiveSpringMotion(0.46, 0.76), delay: 80 }, (): void => {
      this.enterHeroScale = 1;
      this.enterHeroY = 0;
      this.enterHeroAngle = 0;
    });
    this.ambientTimer = setTimeout((): void => {
      this.ambientTimer = -1;
      this.startAmbient(epoch);
    }, AMBIENT_START_DELAY_MS);
  }

  private startAmbient(epoch: number): void {
    if (!this.mounted || !this.visible || !this.motion || epoch !== this.animationEpoch || this.ambientRunning) {
      return;
    }
    this.ambientRunning = true;
    const ui = this.getUIContext();

    // 共用柔和背景光晕呼吸
    ui.animateTo({
      duration: 2800,
      curve: Curve.EaseInOut,
      iterations: -1,
      playMode: PlayMode.Alternate,
      expectedFrameRateRange: AMBIENT_FRAME_RATE
    }, (): void => {
      this.auraPulseScale = 1.09;
      this.auraPulseAlpha = 0.74;
    });

    if (this.scene === 'proxy') {
      ui.animateTo({
        duration: 18000,
        curve: Curve.Linear,
        iterations: -1,
        playMode: PlayMode.Normal,
        expectedFrameRateRange: AMBIENT_FRAME_RATE
      }, (): void => {
        this.orbitSpinOuter = 360;
      });
      ui.animateTo({
        duration: 9200,
        curve: Curve.Linear,
        iterations: -1,
        playMode: PlayMode.Normal,
        expectedFrameRateRange: AMBIENT_FRAME_RATE
      }, (): void => {
        this.orbitSpinInner = 360;
      });
      ui.animateTo({
        duration: 2300,
        curve: Curve.EaseInOut,
        iterations: -1,
        playMode: PlayMode.Alternate,
        expectedFrameRateRange: AMBIENT_FRAME_RATE
      }, (): void => {
        this.heroFloatY = -6.5;
        this.heroFloatAngle = 3.5;
        this.glyphBreathe = 1.05;
      });
      ui.animateTo({
        duration: 1900,
        delay: 240,
        curve: Curve.EaseInOut,
        iterations: -1,
        playMode: PlayMode.Alternate,
        expectedFrameRateRange: AMBIENT_FRAME_RATE
      }, (): void => {
        this.sparkFloatY = -5;
        this.sparkPulseScale = 1.18;
      });
      return;
    }

    if (this.scene === 'subscription') {
      ui.animateTo({
        duration: 2600,
        curve: Curve.EaseInOut,
        iterations: -1,
        playMode: PlayMode.Alternate,
        expectedFrameRateRange: AMBIENT_FRAME_RATE
      }, (): void => {
        this.backFloatY = -3.5;
        this.backFloatAngle = -3.5;
      });
      ui.animateTo({
        duration: 2400,
        delay: 160,
        curve: Curve.EaseInOut,
        iterations: -1,
        playMode: PlayMode.Alternate,
        expectedFrameRateRange: AMBIENT_FRAME_RATE
      }, (): void => {
        this.midFloatY = -4;
        this.midFloatAngle = 3.2;
      });
      ui.animateTo({
        duration: 2200,
        delay: 80,
        curve: Curve.EaseInOut,
        iterations: -1,
        playMode: PlayMode.Alternate,
        expectedFrameRateRange: AMBIENT_FRAME_RATE
      }, (): void => {
        this.heroFloatY = -6;
        this.heroFloatAngle = -2.2;
      });
      ui.animateTo({
        duration: 1850,
        delay: 280,
        curve: Curve.EaseInOut,
        iterations: -1,
        playMode: PlayMode.Alternate,
        expectedFrameRateRange: AMBIENT_FRAME_RATE
      }, (): void => {
        this.sparkFloatY = -5.5;
        this.sparkPulseScale = 1.08;
      });
      return;
    }

    if (this.scene === 'connecting') {
      ui.animateTo({
        duration: RIPPLE_PERIOD_MS,
        curve: Curve.EaseOut,
        iterations: -1,
        playMode: PlayMode.Normal,
        expectedFrameRateRange: AMBIENT_FRAME_RATE
      }, (): void => {
        this.rippleAScale = 2.08;
        this.rippleAAlpha = 0;
      });
      // 第二道声呐波在第一道扩散至中段后再点亮起跑，避免起跑前静止停在中心。
      this.rippleBTimer = setTimeout((): void => {
        this.rippleBTimer = -1;
        if (!this.mounted || !this.visible || !this.motion || !this.ambientRunning || epoch !== this.animationEpoch) {
          return;
        }
        const ctx = this.getUIContext();
        ctx.animateTo({ duration: 0 }, (): void => {
          this.rippleBScale = 0.86;
          this.rippleBAlpha = 0.48;
        });
        ctx.animateTo({
          duration: RIPPLE_PERIOD_MS,
          curve: Curve.EaseOut,
          iterations: -1,
          playMode: PlayMode.Normal,
          expectedFrameRateRange: AMBIENT_FRAME_RATE
        }, (): void => {
          this.rippleBScale = 2.08;
          this.rippleBAlpha = 0;
        });
      }, RIPPLE_STAGGER_MS);

      ui.animateTo({
        duration: 3200,
        curve: Curve.Linear,
        iterations: -1,
        playMode: PlayMode.Normal,
        expectedFrameRateRange: AMBIENT_FRAME_RATE
      }, (): void => {
        this.orbitSpinInner = 360;
      });
      ui.animateTo({
        duration: 760,
        curve: Curve.EaseInOut,
        iterations: -1,
        playMode: PlayMode.Alternate,
        expectedFrameRateRange: AMBIENT_FRAME_RATE
      }, (): void => {
        this.eqBarA = 1.0;
      });
      ui.animateTo({
        duration: 760,
        delay: 180,
        curve: Curve.EaseInOut,
        iterations: -1,
        playMode: PlayMode.Alternate,
        expectedFrameRateRange: AMBIENT_FRAME_RATE
      }, (): void => {
        this.eqBarB = 0.42;
      });
      ui.animateTo({
        duration: 760,
        delay: 360,
        curve: Curve.EaseInOut,
        iterations: -1,
        playMode: PlayMode.Alternate,
        expectedFrameRateRange: AMBIENT_FRAME_RATE
      }, (): void => {
        this.eqBarC = 0.36;
      });
      ui.animateTo({
        duration: 1800,
        curve: Curve.EaseInOut,
        iterations: -1,
        playMode: PlayMode.Alternate,
        expectedFrameRateRange: AMBIENT_FRAME_RATE
      }, (): void => {
        this.glyphBreathe = 1.035;
      });
      return;
    }

    if (this.scene === 'noMatch') {
      ui.animateTo({
        duration: 16000,
        curve: Curve.Linear,
        iterations: -1,
        playMode: PlayMode.Normal,
        expectedFrameRateRange: AMBIENT_FRAME_RATE
      }, (): void => {
        this.orbitSpinOuter = 360;
      });
      ui.animateTo({
        duration: 2400,
        curve: Curve.EaseInOut,
        iterations: -1,
        playMode: PlayMode.Alternate,
        expectedFrameRateRange: AMBIENT_FRAME_RATE
      }, (): void => {
        this.heroFloatY = -5;
        this.scanTilt = 10;
      });
      ui.animateTo({
        duration: 1900,
        delay: 200,
        curve: Curve.EaseInOut,
        iterations: -1,
        playMode: PlayMode.Alternate,
        expectedFrameRateRange: AMBIENT_FRAME_RATE
      }, (): void => {
        this.sparkFloatY = -4.5;
        this.sparkPulseScale = 1.16;
      });
      return;
    }

    if (this.scene === 'failed') {
      ui.animateTo({
        duration: 2400,
        curve: Curve.EaseInOut,
        iterations: -1,
        playMode: PlayMode.Alternate,
        expectedFrameRateRange: AMBIENT_FRAME_RATE
      }, (): void => {
        this.heroFloatY = -4.5;
        this.glyphBreathe = 1.045;
      });
      ui.animateTo({
        duration: 1500,
        curve: Curve.EaseInOut,
        iterations: -1,
        playMode: PlayMode.Alternate,
        expectedFrameRateRange: AMBIENT_FRAME_RATE
      }, (): void => {
        this.sparkPulseScale = 1.22;
      });
      return;
    }

    // empty：静谧棱镜视窗
    ui.animateTo({
      duration: 2800,
      curve: Curve.EaseInOut,
      iterations: -1,
      playMode: PlayMode.Alternate,
      expectedFrameRateRange: AMBIENT_FRAME_RATE
    }, (): void => {
      this.backFloatY = -3.5;
      this.backFloatAngle = -2.2;
    });
    ui.animateTo({
      duration: 2400,
      delay: 100,
      curve: Curve.EaseInOut,
      iterations: -1,
      playMode: PlayMode.Alternate,
      expectedFrameRateRange: AMBIENT_FRAME_RATE
    }, (): void => {
      this.heroFloatY = -5;
    });
    ui.animateTo({
      duration: 2000,
      delay: 240,
      curve: Curve.EaseInOut,
      iterations: -1,
      playMode: PlayMode.Alternate,
      expectedFrameRateRange: AMBIENT_FRAME_RATE
    }, (): void => {
      this.sparkFloatY = -5;
      this.sparkPulseScale = 1.15;
    });
  }

  private accentHex(): number {
    return this.scene === 'failed' ? (this.ui.isDark ? ERROR_HEX_DARK : ERROR_HEX_LIGHT) : this.ui.palette.brand;
  }

  private auraCenter(): number {
    return tintAlpha(this.accentHex(), this.ui.isDark ? 0.24 : 0.19);
  }

  private auraMid(): number {
    return tintAlpha(this.accentHex(), this.ui.isDark ? 0.09 : 0.08);
  }

  private hairlineBorder(): number {
    return tintAlpha(this.accentHex(), this.ui.isDark ? 0.28 : 0.16);
  }

  private orbitColor(alpha: number): number {
    return tintAlpha(this.accentHex(), this.ui.isDark ? alpha * 1.15 : alpha);
  }

  private cardShadow(): ShadowOptions {
    return {
      radius: this.ui.isDark ? 20 : 18,
      offsetY: 6,
      color: this.ui.isDark ? '#42000000' : tintAlphaHex(this.accentHex(), 0.14)
    };
  }

  private secondaryCardShadow(): ShadowOptions {
    return {
      radius: 12,
      offsetY: 3,
      color: this.ui.isDark ? '#2E000000' : '#10000000'
    };
  }

  private silkTop(): number {
    return this.ui.isDark ? 0x16FFFFFF : 0xD8FFFFFF;
  }

  private silkBottom(): number {
    return this.ui.isDark ? 0x00FFFFFF : 0x00FFFFFF;
  }

  private stageWidth(): number {
    if (this.scene === 'empty') {
      return this.hasCustomFront ? 236 : 208;
    }
    if (this.scene === 'subscription') {
      return 184;
    }
    return 168;
  }

  private stageHeight(): number {
    if (this.scene === 'proxy' || this.scene === 'subscription') {
      return 158;
    }
    // 统一诊断/列表页各状态高度，状态切换不抖动。
    return 148;
  }

  // Path 的坐标使用物理像素，换算后在不同 DPI 设备上保持锐利。
  private pt(x: number, y: number): string {
    const ctx = this.getUIContext();
    return `${ctx.vp2px(x)} ${ctx.vp2px(y)}`;
  }

  private routeWingBody(): string {
    return `M${this.pt(32.5, 5.5)} L${this.pt(5.5, 16.5)} L${this.pt(16.5, 21.5)} L${this.pt(21.5, 32.5)} Z`;
  }

  private routeWingRib(): string {
    return `M${this.pt(16.5, 21.5)} L${this.pt(29.5, 8.5)}`;
  }

  private subCrestTop(): string {
    return `M${this.pt(11, 2.5)} L${this.pt(19.5, 7.5)} L${this.pt(11, 12.5)} L${this.pt(2.5, 7.5)} Z`;
  }

  private subCrestMid(): string {
    return `M${this.pt(3.2, 12.1)} L${this.pt(11, 16.6)} L${this.pt(18.8, 12.1)}`;
  }

  private subCrestLow(): string {
    return `M${this.pt(4.6, 16.3)} L${this.pt(11, 20.0)} L${this.pt(17.4, 16.3)}`;
  }

  private emptyPrismOuter(): string {
    return `M${this.pt(11, 2.2)} L${this.pt(19.8, 11)} L${this.pt(11, 19.8)} L${this.pt(2.2, 11)} Z`;
  }

  private emptyPrismInner(): string {
    return `M${this.pt(11, 6.8)} L${this.pt(15.2, 11)} L${this.pt(11, 15.2)} L${this.pt(6.8, 11)} Z`;
  }

  @Builder
  private AmbientAura(size: number) {
    Stack() {
      Column()
        .width(size)
        .height(size)
        .radialGradient({
          center: ['50%', '50%'],
          radius: size / 2,
          colors: [
            [this.auraCenter(), 0],
            [this.auraMid(), 0.52],
            [appearanceFade(this.accentHex()), 1]
          ]
        })
        .scale({ x: this.auraPulseScale, y: this.auraPulseScale })
        .opacity(this.auraPulseAlpha)
    }
    .scale({ x: this.enterAuraScale, y: this.enterAuraScale })
    .opacity(this.enterHeroAlpha)
  }

  @Builder
  private Bar(barWidth: number, barHeight: number, color: ResourceColor) {
    Row()
      .width(barWidth)
      .height(barHeight)
      .borderRadius(barHeight / 2)
      .backgroundColor(color)
  }

  // 场景 1：代理为空 · 星轨路由棱镜
  @Builder
  private ProxyScene() {
    Stack() {
      this.AmbientAura(154)

      // 外圈缓慢公转的虚线轨道
      Stack() {
        Circle()
          .width(136)
          .height(136)
          .fill(Color.Transparent)
          .stroke(this.orbitColor(0.24))
          .strokeWidth(1.2)
          .strokeDashArray([4, 7])
          .rotate({ angle: this.orbitSpinOuter })
      }
      .scale({ x: this.enterBackScale, y: this.enterBackScale })
      .opacity(this.enterHeroAlpha)

      // 内圈双信标公转轨道
      Stack() {
        Stack() {
          Circle()
            .width(106)
            .height(106)
            .fill(Color.Transparent)
            .stroke(this.orbitColor(0.22))
            .strokeWidth(1)
          // 主轨道节点（顶部发光信标）
          Stack() {
            Circle().width(14).height(14).fill(this.orbitColor(0.22))
            Circle().width(7).height(7).fill(this.ui.palette.brand)
          }
          .position({ x: 46, y: -7 })
          // 副轨道节点（底部对向信标）
          Circle()
            .width(5.5)
            .height(5.5)
            .fill(this.ui.palette.dashSeriesSecondary)
            .position({ x: 50.25, y: 103.25 })
        }
        .width(106)
        .height(106)
        .rotate({ angle: this.orbitSpinInner })
      }
      .scale({ x: this.enterBackScale, y: this.enterBackScale })
      .opacity(this.enterHeroAlpha)

      // 右上角微光棱晶星点
      Stack() {
        Row()
          .width(7)
          .height(7)
          .borderRadius(2)
          .backgroundColor(this.orbitColor(0.42))
          .rotate({ angle: 45 })
          .scale({ x: this.sparkPulseScale, y: this.sparkPulseScale })
          .translate({ y: this.sparkFloatY })
      }
      .translate({ x: 52, y: -44 })
      .opacity(this.enterHeroAlpha)

      // 居中悬浮磨砂路由棱镜核心
      Stack() {
        Stack() {
          // 棱镜卡底与丝光高光层
          Column()
            .width(78)
            .height(78)
            .borderRadius(26)
            .backgroundColor(this.ui.palette.cardBackground)
            .linearGradient({
              angle: 145,
              colors: [[this.silkTop(), 0], [this.silkBottom(), 0.58]]
            })
            .border({ width: 1, color: this.hairlineBorder() })
            .shadow(this.cardShadow())

          // 原创 Clash Verga 路由翼矢量徽标
          Stack() {
            Path()
              .width(38)
              .height(38)
              .commands(this.routeWingBody())
              .fill(this.ui.palette.brand)
              .strokeWidth(0)
            Path()
              .width(38)
              .height(38)
              .commands(this.routeWingRib())
              .fillOpacity(0)
              .stroke(this.ui.palette.onBrand)
              .strokeOpacity(0.82)
              .strokeWidth(1.9)
              .strokeLineCap(LineCapStyle.Round)
            Circle()
              .width(5)
              .height(5)
              .fill(this.orbitColor(0.55))
              .translate({ x: -10.5, y: 10.5 })
          }
          .width(38)
          .height(38)
          .scale({ x: this.glyphBreathe, y: this.glyphBreathe })
          .id(this.emblemId !== '' ? this.emblemId : 'verga-art-proxy')
        }
        .translate({ y: this.heroFloatY })
        .rotate({ angle: this.heroFloatAngle })
      }
      .scale({ x: this.enterHeroScale, y: this.enterHeroScale })
      .translate({ y: this.enterHeroY })
      .rotate({ angle: this.enterHeroAngle })
      .opacity(this.enterHeroAlpha)
    }
    .width(this.stageWidth())
    .height(this.stageHeight())
  }

  // 场景 2：订阅为空 · 悬浮订阅卡组
  @Builder
  private SubscriptionScene() {
    Stack() {
      this.AmbientAura(158)

      // 后层左倾半透订阅卡
      Stack() {
        Column()
          .width(96)
          .height(62)
          .borderRadius(18)
          .backgroundColor(this.ui.palette.brandSoft)
          .border({ width: 1, color: this.hairlineBorder() })
          .shadow(this.secondaryCardShadow())
          .translate({ x: -20, y: -14 + this.backFloatY })
          .rotate({ angle: -11 + this.backFloatAngle })
      }
      .scale({ x: this.enterBackScale, y: this.enterBackScale })
      .translate({ y: this.enterBackY })
      .opacity(this.enterHeroAlpha * 0.85)

      // 中层右倾次级订阅卡
      Stack() {
        Column()
          .width(104)
          .height(66)
          .borderRadius(19)
          .backgroundColor(this.ui.palette.tileBackground)
          .border({ width: 1, color: this.hairlineBorder() })
          .shadow(this.secondaryCardShadow())
          .translate({ x: 18, y: -7 + this.midFloatY })
          .rotate({ angle: 7.5 + this.midFloatAngle })
      }
      .scale({ x: this.enterBackScale, y: this.enterBackScale })
      .translate({ y: this.enterBackY })
      .opacity(this.enterHeroAlpha * 0.92)

      // 前层主悬浮订阅卡 + 右上角加号星标
      Stack() {
        Stack() {
          // 订阅主卡面
          Row({ space: 10 }) {
            Stack() {
              Path()
                .width(22)
                .height(22)
                .commands(this.subCrestTop())
                .fill(this.ui.palette.brand)
                .strokeWidth(0)
              Path()
                .width(22)
                .height(22)
                .commands(this.subCrestMid())
                .fillOpacity(0)
                .stroke(this.ui.palette.brand)
                .strokeOpacity(0.7)
                .strokeWidth(1.8)
                .strokeLineCap(LineCapStyle.Round)
                .strokeLineJoin(LineJoinStyle.Round)
              Path()
                .width(22)
                .height(22)
                .commands(this.subCrestLow())
                .fillOpacity(0)
                .stroke(this.ui.palette.brand)
                .strokeOpacity(0.38)
                .strokeWidth(1.8)
                .strokeLineCap(LineCapStyle.Round)
                .strokeLineJoin(LineJoinStyle.Round)
            }
            .width(36)
            .height(36)
            .borderRadius(13)
            .backgroundColor(this.ui.palette.brandSoft)
            .border({ width: 0.8, color: this.hairlineBorder() })
            .id(this.emblemId !== '' ? this.emblemId : 'verga-art-subscription')

            Column({ space: 6 }) {
              this.Bar(56, 7.5, this.orbitColor(0.24))
              this.Bar(38, 5.5, this.ui.palette.divider)
              // 底部订阅用量光条
              Row({ space: 4 }) {
                Row()
                  .width(28)
                  .height(4)
                  .borderRadius(2)
                  .backgroundColor(this.ui.palette.brand)
                Row()
                  .width(16)
                  .height(4)
                  .borderRadius(2)
                  .backgroundColor(this.ui.palette.track)
              }
              .margin({ top: 2 })
            }
            .alignItems(HorizontalAlign.Start)
          }
          .width(126)
          .height(78)
          .padding({ left: 12, right: 12 })
          .borderRadius(22)
          .backgroundColor(this.ui.palette.cardBackground)
          .linearGradient({
            angle: 145,
            colors: [[this.silkTop(), 0], [this.silkBottom(), 0.55]]
          })
          .border({ width: 1, color: this.hairlineBorder() })
          .shadow(this.cardShadow())
          .translate({ y: 4 })

          // 悬浮加号星标徽章
          Stack() {
            Circle()
              .width(28)
              .height(28)
              .fill(this.ui.palette.brand)
              .stroke(this.ui.palette.cardBackground)
              .strokeWidth(2.5)
              .shadow({ radius: 10, offsetY: 3, color: tintAlphaHex(this.accentHex(), 0.32) })
            Row()
              .width(11)
              .height(2)
              .borderRadius(1)
              .backgroundColor(this.ui.palette.onBrand)
            Column()
              .width(2)
              .height(11)
              .borderRadius(1)
              .backgroundColor(this.ui.palette.onBrand)
          }
          .width(28)
          .height(28)
          .translate({ x: 54, y: -32 + this.sparkFloatY })
          .scale({ x: this.sparkPulseScale, y: this.sparkPulseScale })
        }
        .translate({ y: this.heroFloatY })
        .rotate({ angle: this.heroFloatAngle })
      }
      .scale({ x: this.enterHeroScale, y: this.enterHeroScale })
      .translate({ y: this.enterHeroY })
      .rotate({ angle: this.enterHeroAngle })
      .opacity(this.enterHeroAlpha)
    }
    .width(this.stageWidth())
    .height(this.stageHeight())
  }

  // 场景 3：正在连接诊断流 · 脉冲遥测握手波
  @Builder
  private ConnectingScene() {
    Stack() {
      this.AmbientAura(146)

      // 扩散声呐波纹 A
      Circle()
        .width(68)
        .height(68)
        .fill(Color.Transparent)
        .stroke(this.ui.palette.brand)
        .strokeWidth(1.6)
        .scale({ x: this.rippleAScale, y: this.rippleAScale })
        .opacity(this.rippleAAlpha * this.enterHeroAlpha)

      // 扩散声呐波纹 B（半周期错峰）
      Circle()
        .width(68)
        .height(68)
        .fill(Color.Transparent)
        .stroke(this.ui.palette.brand)
        .strokeWidth(1.4)
        .scale({ x: this.rippleBScale, y: this.rippleBScale })
        .opacity(this.rippleBAlpha * this.enterHeroAlpha)

      // 轨道遥测环与两枚流动数据包
      Stack() {
        Stack() {
          Circle()
            .width(102)
            .height(102)
            .fill(Color.Transparent)
            .stroke(this.orbitColor(0.24))
            .strokeWidth(1.1)
            .strokeDashArray([3, 6])
          Stack() {
            Circle().width(13).height(13).fill(this.orbitColor(0.24))
            Circle().width(6.5).height(6.5).fill(this.ui.palette.brand)
          }
          .position({ x: 44.5, y: -6.5 })
          Circle()
            .width(5)
            .height(5)
            .fill(this.ui.palette.dashSeriesSecondary)
            .position({ x: 48.5, y: 99.5 })
        }
        .width(102)
        .height(102)
        .rotate({ angle: this.orbitSpinInner })
      }
      .scale({ x: this.enterBackScale, y: this.enterBackScale })
      .opacity(this.enterHeroAlpha)

      // 居中磨砂遥测核心 + 三道律动波形柱
      Stack() {
        Stack() {
          Column()
            .width(74)
            .height(74)
            .borderRadius(24)
            .backgroundColor(this.ui.palette.cardBackground)
            .linearGradient({
              angle: 145,
              colors: [[this.silkTop(), 0], [this.silkBottom(), 0.56]]
            })
            .border({ width: 1, color: this.hairlineBorder() })
            .shadow(this.cardShadow())

          Row({ space: 6 }) {
            Row()
              .width(5.5)
              .height(26)
              .borderRadius(3)
              .backgroundColor(this.ui.palette.dashSeriesSecondary)
              .scale({ x: 1, y: this.eqBarA })
            Row()
              .width(5.5)
              .height(26)
              .borderRadius(3)
              .backgroundColor(this.ui.palette.brand)
              .scale({ x: 1, y: this.eqBarB })
            Row()
              .width(5.5)
              .height(26)
              .borderRadius(3)
              .backgroundColor(this.orbitColor(0.68))
              .scale({ x: 1, y: this.eqBarC })
          }
          .alignItems(VerticalAlign.Center)
          .height(28)
        }
        .scale({ x: this.glyphBreathe, y: this.glyphBreathe })
      }
      .scale({ x: this.enterHeroScale, y: this.enterHeroScale })
      .translate({ y: this.enterHeroY })
      .opacity(this.enterHeroAlpha)
    }
    .width(this.stageWidth())
    .height(this.stageHeight())
  }

  // 场景 4：界面为空 · 静谧棱镜视窗
  @Builder
  private EmptyScene() {
    Stack() {
      this.AmbientAura(152)

      // 后层斜角磨砂底板
      Stack() {
        Column()
          .width(this.hasCustomFront ? 196 : 160)
          .height(62)
          .borderRadius(19)
          .backgroundColor(this.ui.palette.brandSoft)
          .border({ width: 1, color: this.hairlineBorder() })
          .shadow(this.secondaryCardShadow())
          .translate({ x: -5, y: -15 + this.backFloatY })
          .rotate({ angle: -4.5 + this.backFloatAngle })
      }
      .scale({ x: this.enterBackScale, y: this.enterBackScale })
      .translate({ y: this.enterBackY })
      .opacity(this.enterHeroAlpha * 0.78)

      // 左上角空心微环与右下角棱晶星点
      Circle()
        .width(8)
        .height(8)
        .fill(Color.Transparent)
        .stroke(this.orbitColor(0.42))
        .strokeWidth(1.5)
        .translate({ x: this.hasCustomFront ? -98 : -84, y: -36 + this.sparkFloatY })
        .scale({ x: this.sparkPulseScale, y: this.sparkPulseScale })
        .opacity(this.enterHeroAlpha)

      Row()
        .width(6.5)
        .height(6.5)
        .borderRadius(2)
        .backgroundColor(this.orbitColor(0.38))
        .rotate({ angle: 45 })
        .translate({ x: this.hasCustomFront ? 96 : 82, y: 34 - this.sparkFloatY * 0.8 })
        .scale({ x: this.sparkPulseScale, y: this.sparkPulseScale })
        .opacity(this.enterHeroAlpha)

      // 前层主悬浮棱镜视窗卡
      Stack() {
        Stack() {
          if (this.hasCustomFront) {
            Column() {
              this.customFront()
            }
            .width(222)
            .height(68)
            .padding({ left: 14, right: 14 })
            .justifyContent(FlexAlign.Center)
            .borderRadius(21)
            .backgroundColor(this.ui.palette.cardBackground)
            .linearGradient({
              angle: 150,
              colors: [[this.silkTop(), 0], [this.silkBottom(), 0.55]]
            })
            .border({ width: 1, color: this.hairlineBorder() })
            .shadow(this.cardShadow())
          } else {
            Row({ space: 12 }) {
              Stack() {
                if (this.icon !== undefined) {
                  SymbolIcon({ symbol: this.icon, iconSize: 20, iconColor: this.ui.palette.brand })
                } else {
                  Path()
                    .width(22)
                    .height(22)
                    .commands(this.emptyPrismOuter())
                    .fillOpacity(0)
                    .stroke(this.ui.palette.brand)
                    .strokeWidth(1.8)
                    .strokeLineJoin(LineJoinStyle.Round)
                  Path()
                    .width(22)
                    .height(22)
                    .commands(this.emptyPrismInner())
                    .fill(this.ui.palette.brand)
                    .strokeWidth(0)
                }
              }
              .width(38)
              .height(38)
              .borderRadius(14)
              .backgroundColor(this.ui.palette.brandSoft)
              .border({ width: 0.8, color: this.hairlineBorder() })

              Column({ space: 6 }) {
                this.Bar(72, 8, this.orbitColor(0.22))
                this.Bar(46, 6, this.ui.palette.divider)
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)

              // 右侧微型遥测状态胶囊
              Row({ space: 3 }) {
                Circle()
                  .width(5.5)
                  .height(5.5)
                  .fill(this.ui.palette.brand)
                  .scale({ x: this.sparkPulseScale, y: this.sparkPulseScale })
                this.Bar(12, 4, this.orbitColor(0.32))
              }
              .padding({ left: 7, right: 7 })
              .height(20)
              .borderRadius(10)
              .backgroundColor(this.ui.palette.brandSoft)
            }
            .width(192)
            .height(72)
            .padding({ left: 13, right: 13 })
            .borderRadius(21)
            .backgroundColor(this.ui.palette.cardBackground)
            .linearGradient({
              angle: 150,
              colors: [[this.silkTop(), 0], [this.silkBottom(), 0.55]]
            })
            .border({ width: 1, color: this.hairlineBorder() })
            .shadow(this.cardShadow())
          }
        }
        .translate({ y: 4 + this.heroFloatY })
      }
      .scale({ x: this.enterHeroScale, y: this.enterHeroScale })
      .translate({ y: this.enterHeroY })
      .opacity(this.enterHeroAlpha)
    }
    .width(this.stageWidth())
    .height(this.stageHeight())
  }

  // 场景 5：搜索无匹配 · 扫描棱镜
  @Builder
  private NoMatchScene() {
    Stack() {
      this.AmbientAura(146)

      Stack() {
        Circle()
          .width(114)
          .height(114)
          .fill(Color.Transparent)
          .stroke(this.orbitColor(0.24))
          .strokeWidth(1.2)
          .strokeDashArray([4, 7])
          .rotate({ angle: this.orbitSpinOuter })
      }
      .scale({ x: this.enterBackScale, y: this.enterBackScale })
      .opacity(this.enterHeroAlpha)

      Row()
        .width(6.5)
        .height(6.5)
        .borderRadius(2)
        .backgroundColor(this.orbitColor(0.45))
        .rotate({ angle: 45 })
        .translate({ x: 46, y: -36 + this.sparkFloatY })
        .scale({ x: this.sparkPulseScale, y: this.sparkPulseScale })
        .opacity(this.enterHeroAlpha)

      Stack() {
        Stack() {
          Column()
            .width(76)
            .height(76)
            .borderRadius(25)
            .backgroundColor(this.ui.palette.cardBackground)
            .linearGradient({
              angle: 145,
              colors: [[this.silkTop(), 0], [this.silkBottom(), 0.56]]
            })
            .border({ width: 1, color: this.hairlineBorder() })
            .shadow(this.cardShadow())

          Stack() {
            SymbolIcon({ symbol: $r('sys.symbol.magnifyingglass'), iconSize: 30, iconColor: this.ui.palette.brand })
          }
          .rotate({ angle: this.scanTilt })
        }
        .translate({ y: this.heroFloatY })
      }
      .scale({ x: this.enterHeroScale, y: this.enterHeroScale })
      .translate({ y: this.enterHeroY })
      .opacity(this.enterHeroAlpha)
    }
    .width(this.stageWidth())
    .height(this.stageHeight())
  }

  // 场景 6：连接或加载失败 · 断链警示徽章
  @Builder
  private FailedScene() {
    Stack() {
      this.AmbientAura(146)

      Circle()
        .width(110)
        .height(110)
        .fill(Color.Transparent)
        .stroke(this.orbitColor(0.28))
        .strokeWidth(1.3)
        .strokeDashArray([6, 8])
        .scale({ x: this.enterBackScale, y: this.enterBackScale })
        .opacity(this.enterHeroAlpha)

      Stack() {
        Stack() {
          Column()
            .width(76)
            .height(76)
            .borderRadius(25)
            .backgroundColor($r('app.color.error_soft'))
            .border({ width: 1, color: this.hairlineBorder() })
            .shadow(this.cardShadow())

          Stack() {
            SymbolIcon({
              symbol: $r('sys.symbol.exclamationmark_triangle'),
              iconSize: 30,
              iconColor: $r('app.color.status_error')
            })
          }
          .scale({ x: this.glyphBreathe, y: this.glyphBreathe })

          // 右上角脉冲告警小圆点
          Circle()
            .width(12)
            .height(12)
            .fill($r('app.color.status_error'))
            .stroke(this.ui.palette.cardBackground)
            .strokeWidth(2)
            .translate({ x: 31, y: -31 })
            .scale({ x: this.sparkPulseScale, y: this.sparkPulseScale })
        }
        .translate({ y: this.heroFloatY })
      }
      .scale({ x: this.enterHeroScale, y: this.enterHeroScale })
      .translate({ y: this.enterHeroY })
      .opacity(this.enterHeroAlpha)
    }
    .width(this.stageWidth())
    .height(this.stageHeight())
  }

  build() {
    Stack() {
      if (this.scene === 'proxy') {
        this.ProxyScene()
      } else if (this.scene === 'subscription') {
        this.SubscriptionScene()
      } else if (this.scene === 'connecting') {
        this.ConnectingScene()
      } else if (this.scene === 'noMatch') {
        this.NoMatchScene()
      } else if (this.scene === 'failed') {
        this.FailedScene()
      } else {
        this.EmptyScene()
      }
    }
    .width(this.stageWidth())
    .height(this.stageHeight())
    .accessibilityLevel('no-hide-descendants')
  }
}

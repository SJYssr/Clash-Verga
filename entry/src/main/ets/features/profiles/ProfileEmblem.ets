import { curves } from '@kit.ArkUI';
import { AppearanceState, appAppearance } from '../../components/AppearanceState';
import { SymbolIcon } from '../../components/SymbolIcon';
import { ProfileItem, ProfileStore } from './Profiles';

export interface ProfileEmblemSpec {
  bucket: number;
  ink: ResourceColor;
  surface: ResourceColor;
  outlineSymbol: Resource;
  activeSymbol: Resource;
}

interface EmblemTone {
  lightInk: string;
  lightSurface: string;
  darkInk: string;
  darkSurface: string;
  outlineSymbol: Resource;
  activeSymbol: Resource;
}

const REMOTE_EMBLEMS: EmblemTone[] = [
  {
    lightInk: '', lightSurface: '', darkInk: '', darkSurface: '',
    outlineSymbol: $r('sys.symbol.cloud'), activeSymbol: $r('sys.symbol.cloud_fill')
  },
  {
    lightInk: '#3372DD', lightSurface: '#E6F1FF', darkInk: '#99C2FF', darkSurface: '#233C60',
    outlineSymbol: $r('sys.symbol.worldclock'), activeSymbol: $r('sys.symbol.worldclock_fill')
  },
  {
    lightInk: '#D83985', lightSurface: '#FFE8F4', darkInk: '#FF9CA0', darkSurface: '#4D2A42',
    outlineSymbol: $r('sys.symbol.paperplane'), activeSymbol: $r('sys.symbol.paperplane_fill')
  },
  {
    lightInk: '#008765', lightSurface: '#DAF7EA', darkInk: '#67D9B0', darkSurface: '#203C39',
    outlineSymbol: $r('sys.symbol.bolt'), activeSymbol: $r('sys.symbol.bolt_fill')
  },
  {
    lightInk: '#BF6512', lightSurface: '#FFF0DE', darkInk: '#FFBB75', darkSurface: '#4C341F',
    outlineSymbol: $r('sys.symbol.layer'), activeSymbol: $r('sys.symbol.layer_fill')
  },
  {
    lightInk: '#0E8AA8', lightSurface: '#E0F5FA', darkInk: '#6BD5EC', darkSurface: '#1D3B44',
    outlineSymbol: $r('sys.symbol.wifi_router'), activeSymbol: $r('sys.symbol.wifi_router_fill')
  }
];

const LOCAL_EMBLEMS: EmblemTone[] = [
  {
    lightInk: '#3372DD', lightSurface: '#E6F1FF', darkInk: '#99C2FF', darkSurface: '#233C60',
    outlineSymbol: $r('sys.symbol.doc_text'), activeSymbol: $r('sys.symbol.doc_text_fill')
  },
  {
    lightInk: '#008765', lightSurface: '#DAF7EA', darkInk: '#67D9B0', darkSurface: '#203C39',
    outlineSymbol: $r('sys.symbol.folder'), activeSymbol: $r('sys.symbol.folder_fill')
  },
  {
    lightInk: '#BF6512', lightSurface: '#FFF0DE', darkInk: '#FFBB75', darkSurface: '#4C341F',
    outlineSymbol: $r('sys.symbol.doc_plaintext'), activeSymbol: $r('sys.symbol.doc_plaintext_fill')
  }
];

const CHECK_FLASH_MS = 480;
const RING_DURATION_MS = 640;
const RING2_DURATION_MS = 780;

function hashProfileId(id: string): number {
  let hash = 2166136261;
  for (let index = 0; index < id.length; index++) {
    hash ^= id.charCodeAt(index);
    hash = Math.imul(hash, 16777619);
  }
  return hash >>> 0;
}

/**
 * 为每个订阅分配稳定的专属色与图标桶：
 * 在同类订阅数量不超过色板容量时按列表顺序消解哈希冲突，保证不同订阅图标互不重样，
 * 且切换「正在使用」不会改变任何订阅已有的专属图标与色系。
 */
export function resolveProfileEmblemBucket(id: string, isSubscription: boolean, items: ProfileItem[]): number {
  const count = isSubscription ? REMOTE_EMBLEMS.length : LOCAL_EMBLEMS.length;
  const used = new Set<number>();
  for (let index = 0; index < items.length; index++) {
    const entry = items[index];
    if (entry.isSubscription !== isSubscription) {
      continue;
    }
    let bucket = hashProfileId(entry.id) % count;
    if (used.size < count) {
      while (used.has(bucket)) {
        bucket = (bucket + 1) % count;
      }
      used.add(bucket);
    }
    if (entry.id === id) {
      return bucket;
    }
  }
  return hashProfileId(id) % count;
}

export function resolveProfileEmblem(id: string, isSubscription: boolean, items: ProfileItem[], isDark: boolean,
  monochrome: boolean, brand: ResourceColor, brandSoft: ResourceColor): ProfileEmblemSpec {
  const pool = isSubscription ? REMOTE_EMBLEMS : LOCAL_EMBLEMS;
  const bucket = resolveProfileEmblemBucket(id, isSubscription, items);
  const tone = pool[bucket] ?? pool[0];
  if (monochrome || tone.lightInk === '') {
    return {
      bucket: bucket,
      ink: brand,
      surface: brandSoft,
      outlineSymbol: tone.outlineSymbol,
      activeSymbol: tone.activeSymbol
    };
  }
  return {
    bucket: bucket,
    ink: isDark ? tone.darkInk : tone.lightInk,
    surface: isDark ? tone.darkSurface : tone.lightSurface,
    outlineSymbol: tone.outlineSymbol,
    activeSymbol: tone.activeSymbol
  };
}

/**
 * 订阅专属徽标：
 * - 其他配置里呈线框图标，切入「正在使用」后呈实心图标并点亮右下角激活圆点；
 * - 切换订阅时播放品牌脉冲扩散环、弹性回弹与短暂勾选确认动效，让图标与状态变化一目了然。
 */
@ComponentV2
export struct ProfileEmblem {
  @Local private ui: AppearanceState = appAppearance;
  @Param @Require item: ProfileItem;
  @Param @Require store: ProfileStore;
  @Param active: boolean = false;
  @Param edge: number = 44;
  @Param radius: number = 14;
  @Param motion: boolean = false;
  @Param celebrate: boolean = false;
  @Local private tileScale: number = 1;
  @Local private tileAngle: number = 0;
  @Local private glyphScale: number = 1;
  @Local private glyphAngle: number = 0;
  @Local private ringScale: number = 0.82;
  @Local private ringAlpha: number = 0;
  @Local private ring2Scale: number = 0.82;
  @Local private ring2Alpha: number = 0;
  @Local private showCheck: boolean = false;
  @Local private dotScale: number = 1;
  private mounted: boolean = false;
  private seenId: string = '';
  private stageTimer: number = -1;
  private checkTimer: number = -1;
  private morphTimer: number = -1;
  private switchEpoch: number = 0;

  aboutToAppear(): void {
    this.mounted = true;
    this.seenId = this.item.id;
    if (this.active && this.motion && this.celebrate) {
      this.playSwitchMorph();
    }
  }

  aboutToDisappear(): void {
    this.mounted = false;
    ++this.switchEpoch;
    this.clearTimers();
  }

  private clearTimers(): void {
    if (this.stageTimer >= 0) {
      clearTimeout(this.stageTimer);
      this.stageTimer = -1;
    }
    if (this.checkTimer >= 0) {
      clearTimeout(this.checkTimer);
      this.checkTimer = -1;
    }
    if (this.morphTimer >= 0) {
      clearTimeout(this.morphTimer);
      this.morphTimer = -1;
    }
  }

  @Monitor('item', 'item.id')
  onProfileSwitched(): void {
    const nextId = this.item.id;
    if (!this.mounted || nextId === this.seenId) {
      return;
    }
    const hadPrevious = this.seenId !== '';
    this.seenId = nextId;
    if (!hadPrevious || !this.active || !this.motion) {
      return;
    }
    this.playSwitchMorph();
  }

  private playSwitchMorph(): void {
    this.clearTimers();
    const epoch = ++this.switchEpoch;
    // 先落到初始姿态，下一帧再启动双环扩散、弹性回弹与勾选确认变形，避免同帧批处理抵消动画。
    this.showCheck = true;
    this.tileScale = 0.54;
    this.tileAngle = -24;
    this.glyphScale = 0.65;
    this.glyphAngle = 0;
    this.ringScale = 0.82;
    this.ringAlpha = 0.9;
    this.ring2Scale = 0.82;
    this.ring2Alpha = 0.6;
    this.dotScale = 0.1;
    this.stageTimer = setTimeout((): void => {
      this.stageTimer = -1;
      if (!this.mounted || epoch !== this.switchEpoch) {
        return;
      }
      const ctx = this.getUIContext();
      ctx.animateTo({ curve: curves.responsiveSpringMotion(0.42, 0.64) }, (): void => {
        this.tileScale = 1;
        this.tileAngle = 0;
        this.glyphScale = 1;
      });
      ctx.animateTo({ duration: RING_DURATION_MS, curve: Curve.EaseOut }, (): void => {
        this.ringScale = 1.95;
        this.ringAlpha = 0;
      });
      ctx.animateTo({ duration: RING2_DURATION_MS, delay: 110, curve: Curve.EaseOut }, (): void => {
        this.ring2Scale = 2.3;
        this.ring2Alpha = 0;
      });
      this.checkTimer = setTimeout((): void => {
        this.checkTimer = -1;
        if (!this.mounted || epoch !== this.switchEpoch) {
          return;
        }
        this.showCheck = false;
        this.glyphScale = 0.62;
        this.glyphAngle = 18;
        this.morphTimer = setTimeout((): void => {
          this.morphTimer = -1;
          if (!this.mounted || epoch !== this.switchEpoch) {
            return;
          }
          this.getUIContext().animateTo({ curve: curves.responsiveSpringMotion(0.38, 0.68) }, (): void => {
            this.glyphScale = 1;
            this.glyphAngle = 0;
            this.dotScale = 1;
          });
        }, 16);
      }, CHECK_FLASH_MS);
    }, 16);
  }

  private spec(): ProfileEmblemSpec {
    return resolveProfileEmblem(
      this.item.id,
      this.item.isSubscription,
      this.store.items,
      this.ui.isDark,
      this.ui.config.style === 'monochrome',
      this.ui.palette.brand,
      this.ui.palette.brandSoft
    );
  }

  private checkInk(spec: ProfileEmblemSpec): ResourceColor {
    if (this.ui.config.style === 'monochrome' || spec.bucket === 0) {
      return this.ui.palette.onBrand;
    }
    return this.ui.isDark ? '#121320' : '#FFFFFF';
  }

  private iconSize(): number {
    return Math.round(this.edge * 0.5);
  }

  build() {
    Stack() {
      // 切换确认双层脉冲扩散环
      if (this.active) {
        Column()
          .width(this.edge)
          .height(this.edge)
          .borderRadius(this.radius)
          .border({ width: 2.2, color: this.spec().ink })
          .scale({ x: this.ringScale, y: this.ringScale })
          .opacity(this.ringAlpha)
        Column()
          .width(this.edge)
          .height(this.edge)
          .borderRadius(this.radius)
          .border({ width: 1.5, color: this.spec().ink })
          .scale({ x: this.ring2Scale, y: this.ring2Scale })
          .opacity(this.ring2Alpha)
      }

      Stack() {
        Stack() {
          SymbolIcon({
            symbol: this.showCheck ? $r('sys.symbol.checkmark') :
              (this.active ? this.spec().activeSymbol : this.spec().outlineSymbol),
            iconSize: this.iconSize(),
            iconColor: this.showCheck ? this.checkInk(this.spec()) : this.spec().ink
          })
        }
        .scale({ x: this.glyphScale, y: this.glyphScale })
        .rotate({ angle: this.glyphAngle })
      }
      .width(this.edge)
      .height(this.edge)
      .borderRadius(this.radius)
      .backgroundColor(this.showCheck ? this.spec().ink : this.spec().surface)
      .scale({ x: this.tileScale, y: this.tileScale })
      .rotate({ angle: this.tileAngle })

      // 正在使用卡片图标右下角的活跃小圆点，直观区分当前生效与候选配置
      if (this.active && !this.showCheck) {
        Circle()
          .width(10)
          .height(10)
          .fill(this.spec().ink)
          .stroke(this.ui.palette.cardBackground)
          .strokeWidth(2)
          .translate({ x: this.edge / 2 - 4, y: this.edge / 2 - 4 })
          .scale({ x: this.dotScale, y: this.dotScale })
      }
    }
    .width(this.edge)
    .height(this.edge)
    .hitTestBehavior(HitTestMode.None)
    .accessibilityLevel('no-hide-descendants')
  }
}

import { AppearanceState, appAppearance } from './AppearanceState';
import { VergaGlyph } from './VergaGlyph';
import { AppIcon } from './AppIcon';

export const VERGA_TILE_SIZE = 34;
export const VERGA_TILE_GAP = 12;

// ArkUI 单独加载桌面图标的背景 SVG 时会丢失渐变，只剩末端的紫色。
// 用同一组色标铺满容器，圆角由各处的外框裁切。
@ComponentV2
export struct VergaLogo {
  build() {
    Image($r('app.media.foreground'))
      .width('100%').height('100%').draggable(false)
      .linearGradient({ angle: 152, colors: [['#FA80B7', 0.05], ['#C671EA', 0.49], ['#8B73F7', 0.92]] })
  }
}

interface TileColors {
  ink: ResourceColor;
  surface: ResourceColor;
}

@ComponentV2
export struct VergaTile {
  @Local private ui: AppearanceState = appAppearance;
  @Param name: string = '';
  @Param source: Resource | undefined = undefined;
  @Param selected: boolean = false;

  @Computed
  get glyph(): string {
    switch (this.name) {
      case 'run': return 'manage';
      case 'verified': return 'split';
      case 'theme': return 'night';
      case 'locate': return 'speedtest';
      default: return this.name;
    }
  }

  @Computed
  get colors(): TileColors {
    const accent: TileColors = { ink: this.ui.palette.brand, surface: this.ui.palette.brandSoft };
    if (this.ui.config.style === 'monochrome' || this.selected) { return accent; }
    const dark = this.ui.isDark;
    switch (this.name) {
      case 'connections':
      case 'record':
        return { ink: dark ? '#67D9B0' : '#008765', surface: dark ? '#203C39' : '#DAF7EA' };
      case 'verified':
      case 'logs':
      case 'scan':
      case 'script':
      case 'profiles':
      case 'lan':
      case 'network':
        return { ink: dark ? '#99C2FF' : '#3372DD', surface: dark ? '#233C60' : '#E6F1FF' };
      case 'theme':
      case 'link':
      case 'subscription':
        return { ink: dark ? '#FF9CA0' : '#D83985', surface: dark ? '#4D2A42' : '#FFE8F4' };
      case 'expiry':
      case 'folder':
      case 'speedtest':
      case 'traffic':
      case 'locate':
        return { ink: dark ? '#FFBB75' : '#BF6512', surface: dark ? '#4C341F' : '#FFF0DE' };
      default: return accent;
    }
  }

  build() {
    Stack() {
      if (this.name === 'about') {
        VergaLogo()
      } else if (this.source !== undefined) {
        VergaGlyph({ source: this.source, edge: 18, ink: this.colors.ink })
      } else {
        AppIcon({ name: this.glyph, iconSize: this.selected ? 22 : 18, iconColor: this.colors.ink })
      }
    }
    .width(this.selected ? 44 : VERGA_TILE_SIZE)
    .height(this.selected ? 44 : VERGA_TILE_SIZE)
    .borderRadius(this.selected ? 15 : 11)
    .clip(this.name === 'about')
    .backgroundColor(this.name === 'about' ? Color.Transparent : this.colors.surface)
    .hitTestBehavior(HitTestMode.None)
    .accessibilityLevel('no-hide-descendants')
  }
}

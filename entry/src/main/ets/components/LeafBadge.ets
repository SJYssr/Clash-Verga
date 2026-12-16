import { VergaGlyph } from './VergaGlyph';
import { AppearanceState, appAppearance } from './AppearanceState';
import { AppGlyph } from './AppGlyph';
import { SymbolIcon } from './SymbolIcon';

export const REGION_BADGE_SIZE = 42;

interface RegionBadgeTint {
  ink: string;
  fill: string;
  darkInk: string;
  darkFill: string;
}

const WARM_BADGE: RegionBadgeTint = {
  ink: '#CC505C', fill: '#FFE8F4', darkInk: '#FF9CA0', darkFill: '#4D2A42'
};
const ORANGE_BADGE: RegionBadgeTint = {
  ink: '#BF6512', fill: '#FFF0DE', darkInk: '#FFBB75', darkFill: '#4C341F'
};
const BLUE_BADGE: RegionBadgeTint = {
  ink: '#3372DD', fill: '#E6F1FF', darkInk: '#99C2FF', darkFill: '#233C60'
};

/** 地区色只表示出口，选中与否由节点行的勾或图钉标记。 */
@ComponentV2
export struct LeafBadge {
  @Local private appStyle: AppearanceState = appAppearance;
  @Param code: string = '';
  @Param leafSize: number = REGION_BADGE_SIZE;
  @Param codeSize: number = 0; // 最小字号，默认按 42vp 的标记等比缩放。
  @Param active: boolean = true;
  @Param glyph: string = ''; // 非空时优先于地区码。
  @Param plain: boolean = false;
  @Param ghost: boolean = false;

  @Computed
  get tint(): RegionBadgeTint | undefined {
    if (this.glyph !== '' || this.plain || this.appStyle.config.style === 'monochrome') {
      return undefined;
    }
    switch (this.code) {
      case 'JP':
      case 'HK': return WARM_BADGE;
      case 'SG':
      case 'DE': return ORANGE_BADGE;
      case 'US': return BLUE_BADGE;
      default: return undefined;
    }
  }

  private accented(): boolean {
    return this.active || this.plain || this.glyph === 'bolt' || this.code === 'AUTO';
  }

  private ink(): ResourceColor {
    if (this.tint !== undefined) {
      return this.appStyle.isDark ? this.tint.darkInk : this.tint.ink;
    }
    return this.accented() ? this.appStyle.palette.brand : $r('sys.color.font_secondary');
  }

  private surface(): ResourceColor {
    if (this.ghost || this.plain) { return Color.Transparent; }
    if (this.tint !== undefined) {
      return this.appStyle.isDark ? this.tint.darkFill : this.tint.fill;
    }
    return this.accented() ? this.appStyle.palette.brandSoft : this.appStyle.palette.track;
  }

  build() {
    Stack() {
      if (this.ghost) {
        SymbolIcon({ symbol: $r('sys.symbol.worldclock'), iconSize: this.leafSize / 2,
          iconColor: $r('sys.color.font_tertiary') })
      } else if (this.appStyle.config.iconSet === 'verga' &&
        (this.glyph === 'bolt' || (this.glyph === '' && this.code === 'AUTO'))) {
        VergaGlyph({ source: $r('app.media.verga_mode_auto'), edge: this.leafSize / 2, ink: this.ink() })
      } else if (this.glyph !== '' || this.code === 'AUTO') {
        AppGlyph({ name: this.glyph || 'bolt', iconSize: this.leafSize / 2, iconColor: this.ink() })
      } else if (this.code !== '') {
        Text(this.code)
          .fontFamily(this.appStyle.fontFamily)
          .fontSize(Math.max(this.codeSize, 16 * this.leafSize / REGION_BADGE_SIZE))
          .lineHeight(22 * this.leafSize / REGION_BADGE_SIZE)
          .fontWeight(600)
          .letterSpacing(-0.25 * this.leafSize / REGION_BADGE_SIZE)
          .fontColor(this.ink())
          .maxLines(1)
          .maxFontScale(1)
      }
    }
    .width(this.leafSize)
    .height(this.leafSize)
    .backgroundColor(this.surface())
    .border({ width: this.ghost ? 1 : 0, color: $r('sys.color.font_tertiary'),
      radius: this.leafSize / 3, style: this.ghost ? BorderStyle.Dashed : BorderStyle.Solid })
    .accessibilityLevel('no')
  }
}

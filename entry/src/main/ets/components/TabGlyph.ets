import { AppearanceState, appAppearance } from './AppearanceState';
import { AppIcon } from './AppIcon';
import { harmonySymbol } from './HarmonySymbols';

// 仅在另一个页签完成切换后触发。首页冷启动、普通重绘与再次点选同一页签均不播放。
@ComponentV2
export struct TabGlyph {
  @Local private ui: AppearanceState = appAppearance;
  @Param name: string = '';
  @Param selected: boolean = false;
  @Param motion: boolean = true;
  @Local private sequence: number = 0;

  @Monitor('selected')
  onSelectionChanged(): void {
    if (this.selected && this.motion) { ++this.sequence; }
  }

  private color(): ResourceColor {
    return this.selected ? this.ui.palette.brand : $r('sys.color.icon_secondary');
  }

  build() {
    Stack() {
      if (this.ui.config.iconSet === 'harmony') {
        SymbolGlyph(harmonySymbol(this.name, this.selected))
          .fontSize(23)
          .fontWeight(this.selected ? FontWeight.Medium : FontWeight.Regular)
          .fontColor([this.color()])
          .symbolEffect(new BounceSymbolEffect(EffectScope.WHOLE, EffectDirection.UP), this.motion ? this.sequence : 0)
      } else {
        AppIcon({ name: this.name, iconSize: 24, solid: this.selected, iconColor: this.color() })
          .scale({ x: this.selected ? 1 : 0.94, y: this.selected ? 1 : 0.94 })
          .animation({ duration: this.motion ? 200 : 0, curve: Curve.EaseOut })
      }
    }
    .width(26).height(25)
    .accessibilityLevel('no-hide-descendants')
    .hitTestBehavior(HitTestMode.None)
  }
}

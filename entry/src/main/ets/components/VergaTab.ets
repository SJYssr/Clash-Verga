import { AppearanceState, appAppearance } from './AppearanceState';
import { VergaGlyph } from './VergaGlyph';

@ComponentV2
export struct VergaTab {
  @Local private ui: AppearanceState = appAppearance;
  @Param name: string = '';
  @Param @Require label: Resource;
  @Param selected: boolean = false;

  @Computed
  get glyph(): Resource {
    switch (this.name) {
      case 'proxies':
        return this.selected ? $r('app.media.verga_tab_proxy_selected') : $r('app.media.verga_tab_proxy');
      case 'profiles':
        return this.selected ? $r('app.media.verga_tab_profile_selected') : $r('app.media.verga_tab_profile');
      case 'tools':
        return this.selected ? $r('app.media.verga_tab_settings_selected') : $r('app.media.verga_tab_settings');
      default:
        return this.selected ? $r('app.media.verga_tab_home_selected') : $r('app.media.verga_tab_home');
    }
  }

  private ink(): ResourceColor {
    return this.selected ? this.ui.palette.brand : this.ui.palette.controlMuted;
  }

  private selectionColor(): ResourceColor {
    if (!this.selected) { return Color.Transparent; }
    if (!this.ui.floating) { return this.ui.palette.brandSoft; }
    return this.ui.isDark ? '#337E59E7' : '#167150E4';
  }

  build() {
    Stack() {
      Column({ space: 1 }) {
        VergaGlyph({ source: this.glyph, edge: 21, ink: this.ink() })
        Text(this.label)
          .fontFamily(this.ui.fontFamily)
          .fontSize(11).lineHeight(16).fontWeight(FontWeight.Medium)
          .fontColor(this.ink())
          .maxLines(1).maxFontScale(1.25)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .justifyContent(FlexAlign.Center)
      .width('100%').constraintSize({ maxWidth: 80 })
      .height(this.ui.floating ? 51 : 44)
      .borderRadius(26)
      // 悬浮栏的动态高光由 HDS 绘制，选中底色保持半透明。
      .backgroundColor(this.selectionColor())
    }
    .width('100%').height('100%')
    .id('verga-tab-' + this.name)
    .accessibilityGroup(true)
    .accessibilityText(this.label)
    .accessibilitySelected(this.selected)
  }
}

import { curves } from '@kit.ArkUI';
import { DEFAULT_APPEARANCE_SEED } from './AppearancePalette';
import { AppearanceState, appAppearance } from './AppearanceState';
import { VergaGlyph } from './VergaGlyph';

@ComponentV2
export struct VergaTab {
  @Local private ui: AppearanceState = appAppearance;
  @Param name: string = '';
  @Param @Require label: Resource;
  @Param selected: boolean = false;
  @Param @Require indicatorIndex: number;
  @Param @Require index: number;
  @Param motion: boolean = false;
  @Local private cellWidth: number = 0;

  private glyph(lit: boolean): Resource {
    switch (this.name) {
      case 'proxies':
        return lit ? $r('app.media.verga_tab_proxy_selected') : $r('app.media.verga_tab_proxy');
      case 'profiles':
        return lit ? $r('app.media.verga_tab_profile_selected') : $r('app.media.verga_tab_profile');
      case 'tools':
        return lit ? $r('app.media.verga_tab_settings_selected') : $r('app.media.verga_tab_settings');
      default:
        return lit ? $r('app.media.verga_tab_home_selected') : $r('app.media.verga_tab_home');
    }
  }

  private travel(): AnimateParam {
    return this.motion ?
      { curve: curves.springMotion(0.32, 0.86) } : { duration: 0 };
  }

  @Builder
  private Caption(lit: boolean) {
    Column({ space: 1 }) {
      VergaGlyph({ source: this.glyph(lit), edge: 21, ink: lit ? Color.White : this.ui.palette.controlMuted })
      Text(this.label)
        .fontFamily(this.ui.fontFamily)
        .fontSize(11).lineHeight(16).fontWeight(FontWeight.Medium)
        .fontColor(lit ? Color.White : this.ui.palette.controlMuted)
        .maxLines(1).maxFontScale(1.25)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .justifyContent(FlexAlign.Center)
    .width('100%').height(this.ui.floating ? 50 : 42)
    .hitTestBehavior(HitTestMode.None).accessibilityLevel('no-hide-descendants')
  }

  build() {
    Stack() {
      this.Caption(false)
      if (this.cellWidth > 0) {
        // 滑块裁剪反白层，文字做等量反向位移。跨越两格时，只反白滑块覆盖的部分。
        Stack() {
          Stack() {
            this.Caption(true)
          }
          .width(this.cellWidth)
          .translate({ x: (this.index - this.indicatorIndex) * this.cellWidth })
          .animation(this.travel())
        }
        .width(Math.max(1, this.cellWidth - 3)).height(this.ui.floating ? 50 : 42)
        .borderRadius(26).clip(true).backgroundColor(DEFAULT_APPEARANCE_SEED)
        .translate({ x: (this.indicatorIndex - this.index) * this.cellWidth })
        .animation(this.travel())
        .hitTestBehavior(HitTestMode.None).accessibilityLevel('no-hide-descendants')
      }
    }
    .width('100%').height('100%')
    .clip(true)
    .id('verga-tab-' + this.name)
    .onSizeChange((_before: SizeOptions, after: SizeOptions): void => {
      const width = Number(after.width);
      if (Number.isFinite(width) && width > 0 && Math.abs(this.cellWidth - width) > 0.5) {
        this.cellWidth = width;
      }
    })
    .accessibilityGroup(true)
    .accessibilityText(this.label)
    .accessibilitySelected(this.selected)
  }
}

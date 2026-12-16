import { appAppearance, AppearanceState } from '../../components/AppearanceState';
import { HEADER_ACTION } from '../../components/Theme';
import { VergaGlyph } from '../../components/VergaGlyph';

@ComponentV2
export struct ProfilePageTitle {
  @Param @Require titleText: ResourceStr;
  @Event onBack: () => void = (): void => {};
  @Local private ui: AppearanceState = appAppearance;

  build() {
    Row({ space: 10 }) {
      Button({ type: ButtonType.Circle }) {
        VergaGlyph({ source: $r('app.media.sub_back'), edge: 22,
          ink: this.ui.isDark ? $r('sys.color.icon_primary') : '#191B2E' })
      }
      .stateEffect(false).attributeModifier(this.ui.buttonLight())
      .attributeModifier(HEADER_ACTION).backgroundColor(this.ui.palette.cardBackground)
      .accessibilityText($r('app.string.sub_back')).id('subscription-back').onClick((): void => this.onBack())
      Text(this.titleText).fontFamily(this.ui.fontFamily).fontWeight(FontWeight.Bold).fontSize(22).lineHeight(32)
        .fontColor(this.ui.isDark ? $r('sys.color.font_primary') : '#191B2E')
        .layoutWeight(1).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .width('100%').height('100%').padding({ left: 20, right: 20 })
  }
}

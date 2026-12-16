import { AppearanceState, appAppearance } from '../../components/AppearanceState';
import { HEADER_ACTION } from '../../components/Theme';
import { VergaGlyph } from '../../components/VergaGlyph';

@ComponentV2
export struct PolicyTestButton {
  @Local private ui: AppearanceState = appAppearance;
  @Param testing: boolean = false;
  @Param singleGroup: boolean = false;
  @Event onTest: () => void = (): void => {};

  build() {
    Button({ type: ButtonType.Circle }) {
      if (this.testing) {
        LoadingProgress().width(21).height(21).color(this.ui.palette.brand)
      } else {
        VergaGlyph({ source: $r('app.media.px_gauge'), edge: 21,
          ink: this.ui.isDark ? $r('sys.color.icon_primary') : '#191B2E' })
      }
    }
    .stateEffect(false).attributeModifier(this.ui.buttonLight())
    .attributeModifier(HEADER_ACTION).backgroundColor(this.ui.palette.cardBackground)
    .accessibilityText(this.singleGroup ? $r('app.string.proxy_test_current_group') : $r('app.string.dash_test_all'))
    .id(this.singleGroup ? 'policy-test-group' : 'policy-test-all')
    .enabled(!this.testing).onClick((): void => this.onTest())
  }
}

@ComponentV2
export struct PolicySection {
  @Local private ui: AppearanceState = appAppearance;
  @Param @Require caption: ResourceStr;
  @Param @Require action: ResourceStr;
  @Param busy: boolean = false;
  @Param sorting: boolean = false;
  @Event onPress: () => void = (): void => {};

  build() {
    Row() {
      Text(this.caption).fontFamily(this.ui.fontFamily).fontSize(14).lineHeight(20)
        .fontWeight(FontWeight.Medium).fontColor(this.ui.isDark ? $r('sys.color.font_secondary') : '#656A81')
        .layoutWeight(1).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
      Button({ type: ButtonType.Capsule }) {
        Text(this.busy ? $r('app.string.proxy_test_running') : this.action)
          .fontFamily(this.ui.fontFamily).fontSize(13).fontWeight(FontWeight.Medium)
          .fontColor(this.ui.palette.brand).maxLines(1)
      }
      .stateEffect(false).attributeModifier(this.ui.buttonLight('inline'))
      .id(this.sorting ? 'policy-sort' : 'policy-check-all')
      .height(34).padding({ left: 8, right: 3 }).backgroundColor(Color.Transparent)
      .enabled(!this.busy).onClick((): void => this.onPress())
    }
    .height(36).width('100%').padding({ left: 3 })
  }
}

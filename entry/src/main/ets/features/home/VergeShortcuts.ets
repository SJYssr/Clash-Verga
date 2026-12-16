import { appAppearance, AppearanceState } from '../../components/AppearanceState';
import { SymbolIcon } from '../../components/SymbolIcon';
import { DASHBOARD_CARD } from '../../components/Theme';
import { VergePage } from './VergeModel';

@ComponentV2
export struct VergeShortcuts {
  @Local private ui: AppearanceState = appAppearance;
  @Param interactive: boolean = true;
  @Event open: (page: VergePage) => void = (_page: VergePage): void => {};

  @Builder
  Shortcut(page: VergePage, title: Resource, icon: Resource, light: string, dark: string, background: string) {
    Button({ type: ButtonType.Normal, buttonStyle: ButtonStyleMode.TEXTUAL }) {
      Column({ space: 7 }) {
        Stack() {
          SymbolIcon({ symbol: icon, iconSize: 23, iconColor: this.ui.isDark ? dark : light })
        }
        .width(44).height(44)
        .borderRadius(16)
        .backgroundColor(this.ui.isDark ? '#18' + dark.slice(1) : background)
        Text(title)
          .fontFamily(this.ui.fontFamily)
          .fontSize(13).fontWeight(500).maxLines(1).maxFontScale(1.25)
          .fontColor($r('sys.color.font_primary'))
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }.width('100%')
    }
    .stateEffect(false).attributeModifier(this.ui.buttonLight('inline'))
    .id('verga-' + page)
    .layoutWeight(1).padding(0).borderRadius(16)
    .backgroundColor(Color.Transparent)
    .accessibilityText(title)
    .onClick((): void => { if (this.interactive) { this.open(page); } })
  }

  build() {
    Column() {
      Row() {
        this.Shortcut('connections', $r('app.string.verge_connections'), $r('sys.symbol.link'),
          '#2467F2', '#80ADFF', '#E8F0FF')
        this.Shortcut('rules', $r('app.string.verge_rules'), $r('sys.symbol.arrow_triangle_divide'),
          '#088569', '#5ADFC0', '#DCF7EF')
        this.Shortcut('logs', $r('app.string.verge_logs'), $r('sys.symbol.doc_plaintext'),
          '#7650D9', '#C4A2FF', '#F1EBFF')
        this.Shortcut('test', $r('app.string.verge_test'), $r('sys.symbol.gauge_with_dots_needle_33percent'),
          '#CD6306', '#FFB368', '#FFF0DB')
      }.width('100%')
    }
    .attributeModifier(DASHBOARD_CARD)
    .padding({ top: 16, bottom: 15, left: 5, right: 5 })
    .backgroundColor(this.ui.palette.cardBackground)
  }
}

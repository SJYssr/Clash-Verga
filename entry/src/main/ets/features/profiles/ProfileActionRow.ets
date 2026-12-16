import { AppearanceState, appAppearance } from '../../components/AppearanceState';
import { VergaGlyph } from '../../components/VergaGlyph';
import { VergaTile, VERGA_TILE_GAP } from '../../components/VergaTile';

@ComponentV2
export struct ProfileActionRow {
  @Local private ui: AppearanceState = appAppearance;
  @Param @Require glyph: string;
  @Param source: Resource | undefined = undefined;
  @Param @Require label: ResourceStr;
  @Param value: ResourceStr = '';
  @Param busy: boolean = false;
  @Event onTap: () => void = (): void => {};

  build() {
    Button({ type: ButtonType.Normal, buttonStyle: ButtonStyleMode.TEXTUAL }) {
      Row({ space: VERGA_TILE_GAP }) {
        VergaTile({ name: this.glyph, source: this.source })
        Text(this.label)
          .fontFamily(this.ui.fontFamily).fontSize(16).fontWeight(FontWeight.Medium).lineHeight(24)
          .fontColor(this.ui.isDark ? $r('sys.color.font_primary') : '#191B2E')
          .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1).textAlign(TextAlign.Start)
        if (this.value !== '') {
          Text(this.value)
            .fontFamily(this.ui.fontFamily).fontSize(13).lineHeight(19)
            .fontColor(this.ui.palette.controlMuted)
            .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).constraintSize({ maxWidth: '42%' })
        }
        if (this.busy) {
          LoadingProgress().width(16).height(16).color(this.ui.palette.brand)
        } else {
          VergaGlyph({ source: $r('app.media.sub_forward'), edge: 16,
            ink: this.ui.isDark ? this.ui.palette.controlMuted : '#82869B' })
        }
      }
      .width('100%').constraintSize({ minHeight: 62 }).padding({ left: 16, right: 16, top: 10, bottom: 10 })
    }
    .stateEffect(false).attributeModifier(this.ui.buttonLight('inline'))
    .width('100%').padding(0).borderRadius(0).backgroundColor(Color.Transparent)
    .onClick((): void => this.onTap())
  }
}

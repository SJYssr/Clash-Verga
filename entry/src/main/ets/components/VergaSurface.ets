import { appAppearance, AppearanceState } from './AppearanceState';

// 装饰层独立于文字和交互控件，避免上层内容跟着背景一起降低不透明度。
@ComponentV2
export struct VergaSurface {
  @Local private ui: AppearanceState = appAppearance;
  @Param heightVp: number = 130;
  @Param fadeBottom: boolean = false;

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      Image($r('app.media.verga_silk'))
        .width('100%').height(this.heightVp).objectFit(ImageFit.Fill)
        .opacity(this.ui.isDark ? 0.32 : 0.56).draggable(false)
      if (this.fadeBottom) {
        Row().width('100%').height(this.heightVp * 0.56)
          .linearGradient({ angle: 180, colors: [[this.ui.isDark ? '#001E1F29' : '#00FFFFFF', 0],
            [this.ui.palette.cardBackground, 1]] })
      }
    }
    .width('100%').height(this.heightVp)
    .linearGradient({ angle: 110, colors: [[this.ui.palette.cardBackground, 0.08],
      [this.ui.isDark ? '#292638' : '#F6F4FF', 0.68], [this.ui.isDark ? '#342B51' : '#EDE9FF', 1]] })
    .hitTestBehavior(HitTestMode.None).accessibilityLevel('no-hide-descendants')
  }
}

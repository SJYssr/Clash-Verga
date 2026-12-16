// 原稿以 stroke 绘线且 fill 为 none；按透明度着色可保留线条空心和抗锯齿边缘。
@ComponentV2
export struct VergaGlyph {
  @Param @Require source: Resource;
  @Param edge: number = 24;
  @Param ink: ResourceColor = $r('sys.color.icon_primary');

  build() {
    Stack() {
      Image(this.source)
        .width(this.edge)
        .height(this.edge)
        .objectFit(ImageFit.Contain)
        .draggable(false)
      Row()
        .width(this.edge)
        .height(this.edge)
        .backgroundColor(this.ink)
        .blendMode(BlendMode.SRC_IN)
    }
    .width(this.edge)
    .height(this.edge)
    .blendMode(BlendMode.SRC_OVER, BlendApplyType.OFFSCREEN)
    .hitTestBehavior(HitTestMode.None)
    .accessibilityLevel('no-hide-descendants')
  }
}

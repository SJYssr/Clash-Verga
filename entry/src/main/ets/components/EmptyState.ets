import { EmptyAction, EmptyKind, IllustratedEmpty } from './IllustratedEmpty';
import { VergaEmptyScene } from './VergaEmptyArt';

/**
 * 没有内容或正在建立诊断流时的统一占位：
 * 空状态、连接中、无匹配与失败统一交由 IllustratedEmpty + VergaEmptyArt 渲染原创动效插画，
 * 页面图标画在棱镜视窗内，有主操作时放一枚胶囊按钮。
 */
@ComponentV2
export struct EmptyState {
  @Param icon: Resource = $r('sys.symbol.doc_text');
  @Param title: ResourceStr = '';
  @Param hint: ResourceStr = '';
  @Param actionIcon: Resource = $r('sys.symbol.xmark');
  @Param actionLabel: ResourceStr = '';
  @Param kind: EmptyKind = 'empty';
  @Param scene: VergaEmptyScene | '' = '';
  @Param motion: boolean = true;
  @Param visible: boolean = true;
  @Event onAction: () => void = () => {};

  @Builder
  Actions() {
    if (this.actionLabel !== '') {
      EmptyAction({
        icon: this.kind === 'failed' ? $r('sys.symbol.arrow_clockwise') : this.actionIcon,
        label: this.actionLabel,
        primary: true,
        motion: this.motion,
        onPress: (): void => this.onAction()
      })
    }
  }

  build() {
    IllustratedEmpty({
      kind: this.kind,
      scene: this.scene,
      icon: this.icon,
      motion: this.motion,
      visible: this.visible,
      heading: this.title,
      hint: this.hint,
      actionsForNoMatch: true,
      actions: (): void => { this.Actions(); }
    })
      .width('100%')
      .height('100%')
  }
}

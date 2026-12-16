import { AppearanceState, appAppearance } from './AppearanceState';
import { ENTER_OFFSET, enterMotion, pressEffect } from './SheetParts';
import { SymbolIcon } from './SymbolIcon';
import { VergaEmptyArt, VergaEmptyScene } from './VergaEmptyArt';

export type EmptyKind = 'empty' | 'noMatch' | 'failed' | 'connecting';

const ACTION_HEIGHT = 44;

@Builder
function noContent() {}

/**
 * 列表页与诊断页的统一空状态容器：
 * 视觉插画由原创动效组件 VergaEmptyArt 呈现（空状态、连接中、无匹配、失败及代理/订阅专属场景），
 * 各状态共用固定插画高度与标题间距，切换状态不产生纵向抖动。
 */
@ComponentV2
export struct IllustratedEmpty {
  @Local private appStyle: AppearanceState = appAppearance;
  @Param kind: EmptyKind = 'empty';
  @Param scene: VergaEmptyScene | '' = '';
  @Param icon?: Resource = undefined;
  @Param motion: boolean = true;
  @Param visible: boolean = true;
  @Param @Require heading: ResourceStr;
  @Param hint: ResourceStr = '';
  // 搜索无结果时通常不放操作；EmptyState 有「清除筛选」这类入口时设为 true。
  @Param actionsForNoMatch: boolean = false;
  // 调用方传入了 front 自定义卡面内容时置为 true。
  @Param hasFront: boolean = false;
  @BuilderParam front: () => void = noContent;
  // 操作按钮，用 EmptyAction；搜索无结果或连接中不显示这一行。
  @BuilderParam actions: () => void = noContent;
  @Local private entered: boolean = false;

  aboutToAppear(): void {
    this.entered = !this.motion;
  }

  private artScene(): VergaEmptyScene {
    if (this.scene !== '') {
      return this.scene as VergaEmptyScene;
    }
    return this.kind;
  }

  build() {
    Column() {
      VergaEmptyArt({
        scene: this.artScene(),
        motion: this.motion,
        visible: this.visible,
        icon: this.icon,
        hasCustomFront: this.hasFront && this.artScene() === 'empty',
        customFront: (): void => { this.front(); }
      })
      Column({ space: 8 }) {
        Text(this.heading)
          .fontFamily(this.appStyle.fontFamily)
          .fontSize(20)
          .lineHeight(26)
          .fontWeight(600)
          .fontColor($r('sys.color.font_primary'))
          .textAlign(TextAlign.Center)
        if (this.hint !== '') {
          Text(this.hint)
            .fontFamily(this.appStyle.fontFamily)
            .fontSize(14)
            .lineHeight(21)
            .fontColor($r('sys.color.font_secondary'))
            .textAlign(TextAlign.Center)
            .constraintSize({ maxWidth: 300 })
        }
      }
      .margin({ top: 18 })
      .opacity(this.entered ? 1 : 0)
      .translate({ y: this.entered ? 0 : ENTER_OFFSET })
      .animation(enterMotion(this.motion, 3))
      if (this.kind !== 'connecting' && (this.kind !== 'noMatch' || this.actionsForNoMatch)) {
        Row({ space: 12 }) {
          this.actions()
        }
        .margin({ top: 24 })
        .opacity(this.entered ? 1 : 0)
        .translate({ y: this.entered ? 0 : ENTER_OFFSET })
        .animation(enterMotion(this.motion, 4))
      }
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Center)
    // 视觉重心略高于几何中心，下方多留一些。
    .padding({ left: 32, right: 32, bottom: 88 })
    .onAppear((): void => { this.entered = true; })
  }
}

/**
 * 占位页的胶囊按钮：主操作品牌底，次操作浅品牌底配品牌色字。
 * hasMenu 为真时点按弹出 menu 里的菜单（锚定在按钮上），不再触发 onPress。
 */
@ComponentV2
export struct EmptyAction {
  @Local private appStyle: AppearanceState = appAppearance;
  @Param @Require icon: Resource;
  @Param @Require label: ResourceStr;
  @Param primary: boolean = false;
  @Param motion: boolean = true;
  @Param available: boolean = true;
  @Param hasMenu: boolean = false;
  @BuilderParam menu: () => void = noContent;
  @Event onPress: () => void = (): void => {};
  @Local private menuShown: boolean = false;

  build() {
    Button({ type: ButtonType.Capsule, stateEffect: false }) {
      Row({ space: 6 }) {
        SymbolIcon({ symbol: this.icon, iconSize: 18, iconColor: this.primary ? this.appStyle.palette.onBrand : this.appStyle.palette.brand })
        Text(this.label)
          .fontFamily(this.appStyle.fontFamily)
          .fontSize(15)
          .fontWeight(600)
          .fontColor(this.primary ? this.appStyle.palette.onBrand : this.appStyle.palette.brand)
          .maxLines(1)
      }
    }
    .attributeModifier(this.appStyle.buttonLight())
    .height(ACTION_HEIGHT)
    .padding({ left: 18, right: 20 })
    .backgroundColor(this.primary ? this.appStyle.palette.brand : this.appStyle.palette.brandSoft)
    .clickEffect(pressEffect(this.motion))
    .enabled(this.available)
    .bindMenu(this.menuShown, this.menu, { onDisappear: (): void => { this.menuShown = false; } })
    .onClick((): void => {
      if (this.hasMenu) {
        this.menuShown = true;
      } else {
        this.onPress();
      }
    })
  }
}

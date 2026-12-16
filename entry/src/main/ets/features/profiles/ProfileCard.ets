import { curves } from '@kit.ArkUI';
import { AppearanceState, appAppearance } from '../../components/AppearanceState';
import {
  HEADER_MENU_FONT, HEADER_MENU_RADIUS, HEADER_MENU_SUB_MODE, HEADER_MENU_WIDTH, HEADER_SUB_MENU_WIDTH
} from '../../components/HeaderMenu';
import { menuIcon, menuSymbol } from '../../components/MenuIcon';
import { SymbolIcon } from '../../components/SymbolIcon';
import { VergaGlyph } from '../../components/VergaGlyph';
import { ProfileEmblem } from './ProfileEmblem';
import { ProfileItem, ProfileStore } from './Profiles';
import { ProfileCaption, ProfileSummaryCard } from './ProfileSummaryCard';

@ComponentV2
export struct ProfileCard {
  @Local private appStyle: AppearanceState = appAppearance;
  @Param @Require item: ProfileItem;
  @Param motion: boolean = false;
  @Param selected: boolean = false;
  @Param applying: boolean = false;
  @Param running: boolean = false;
  @Param removable: boolean = true;
  @Param currentTime: number = 0;
  @Param @Require store: ProfileStore;
  @Param first: boolean = false;
  @Param last: boolean = false;
  @Param ghost: boolean = false;
  @Param promoted: boolean = false;
  @Param arrived: boolean = false;
  @Param arriveSerial: number = 0;
  @Event onOverview: () => void = (): void => {};
  @Event onSort: () => void = (): void => {};
  @Event onSelect: () => void = (): void => {};
  @Event onEdit: () => void = (): void => {};
  @Event onRemove: () => void = (): void => {};
  @Event onCopy: () => void = (): void => {};
  @Event onShare: () => void = (): void => {};
  @Event onExport: () => void = (): void => {};
  @Event onUpdate: () => void = (): void => {};
  @Param extensionAvailable: boolean = false;
  @Event onExtension: () => void = (): void => {};
  @Param runtimePreviewAvailable: boolean = false;
  @Event onRuntimePreview: () => void = (): void => {};
  @Event onDetails: () => void = (): void => {};
  @Local private launching: boolean = false;
  @Local private arrowOffsetY: number = 0;
  @Local private arrowScale: number = 1;
  @Local private buttonScale: number = 1;
  @Local private rowOffsetY: number = 0;
  @Local private rowScale: number = 1;
  @Local private rowOpacity: number = 1;
  private contextMenuOpen: boolean = false;
  private mounted: boolean = false;
  private launchTimer: number = -1;
  private demoteTimer: number = -1;
  private lastArriveSerial: number = 0;
  private seenItemId: string = '';

  aboutToAppear(): void {
    this.mounted = true;
    this.seenItemId = this.item.id;
    if (this.arrived && this.arriveSerial > 0 && !this.ghost && !this.selected && this.motion) {
      this.lastArriveSerial = this.arriveSerial;
      this.playDemoteEntrance();
    }
  }

  aboutToDisappear(): void {
    this.mounted = false;
    this.clearLaunchTimer();
    this.clearDemoteTimer();
  }

  private clearLaunchTimer(): void {
    if (this.launchTimer >= 0) {
      clearTimeout(this.launchTimer);
      this.launchTimer = -1;
    }
  }

  private clearDemoteTimer(): void {
    if (this.demoteTimer >= 0) {
      clearTimeout(this.demoteTimer);
      this.demoteTimer = -1;
    }
  }

  private resetMotionState(): void {
    this.launching = false;
    this.arrowOffsetY = 0;
    this.arrowScale = 1;
    this.buttonScale = 1;
    this.rowOffsetY = 0;
    this.rowScale = 1;
    this.rowOpacity = 1;
  }

  @Monitor('item', 'item.id')
  onItemRecycled(): void {
    if (this.item.id === this.seenItemId) {
      return;
    }
    this.seenItemId = this.item.id;
    this.clearLaunchTimer();
    this.clearDemoteTimer();
    this.resetMotionState();
  }

  @Monitor('arrived', 'arriveSerial')
  onArrivedChanged(): void {
    if (!this.mounted || !this.arrived || this.arriveSerial === 0 ||
      this.arriveSerial === this.lastArriveSerial || this.ghost || this.selected || !this.motion) {
      return;
    }
    this.lastArriveSerial = this.arriveSerial;
    this.playDemoteEntrance();
  }

  private playDemoteEntrance(): void {
    this.clearDemoteTimer();
    // 原「正在使用」配置从上方轻柔落入「其他配置」行位，形成与顶部卡片升入呼应的双向动效。
    this.rowOffsetY = -36;
    this.rowScale = 0.93;
    this.rowOpacity = 0.18;
    this.demoteTimer = setTimeout((): void => {
      this.demoteTimer = -1;
      if (!this.mounted) {
        return;
      }
      this.getUIContext().animateTo({ curve: curves.responsiveSpringMotion(0.46, 0.76) }, (): void => {
        this.rowOffsetY = 0;
        this.rowScale = 1;
        this.rowOpacity = 1;
      });
    }, 16);
  }

  private triggerQuickUse(): void {
    if (this.contextMenuOpen || !this.canQuickUse() || this.launching) {
      return;
    }
    if (!this.motion) {
      this.onSelect();
      return;
    }
    this.clearLaunchTimer();
    this.launching = true;
    const ui = this.getUIContext();
    ui.animateTo({ curve: curves.responsiveSpringMotion(0.32, 0.66) }, (): void => {
      this.arrowOffsetY = -14;
      this.arrowScale = 1.24;
      this.buttonScale = 1.16;
      this.rowOffsetY = -18;
      this.rowScale = 0.96;
      this.rowOpacity = 0.35;
    });
    this.launchTimer = setTimeout((): void => {
      this.launchTimer = -1;
      if (!this.mounted) {
        return;
      }
      this.onSelect();
      this.launchTimer = setTimeout((): void => {
        this.launchTimer = -1;
        if (!this.mounted) {
          return;
        }
        this.getUIContext().animateTo({ curve: curves.responsiveSpringMotion(0.36, 0.82) }, (): void => {
          this.resetMotionState();
        });
      }, 280);
    }, 135);
  }

  @Builder
  DetailsMenu() {
    Menu() {
      if (this.extensionAvailable) {
        MenuItem({ content: $r('app.string.profile_extension') }).onClick((): void => this.onExtension())
      }
      if (this.runtimePreviewAvailable) {
        MenuItem({ content: $r('app.string.profile_runtime_preview') }).onClick((): void => this.onRuntimePreview())
      }
      MenuItem({ content: $r('app.string.profile_details_title') }).onClick((): void => this.onDetails())
      if (this.item.isSubscription) {
        MenuItem({ content: $r('app.string.action_copy_link') }).onClick((): void => this.onCopy())
        MenuItem({ content: $r('app.string.profile_qr_share') }).onClick((): void => this.onShare())
      }
      MenuItem({ content: $r('app.string.profile_export') }).onClick((): void => this.onExport())
    }
    .font(HEADER_MENU_FONT)
    .width(HEADER_SUB_MENU_WIDTH)
    .radius(HEADER_MENU_RADIUS)
  }

  @Builder
  MoreMenu() {
    Menu() {
      if (!this.selected) {
        MenuItem({ content: $r('app.string.profile_overview_use') })
          .enabled(!this.applying).onClick((): void => this.onSelect())
      }
      if (this.store.items.length > 1) {
        MenuItem({ content: $r('app.string.profile_sort') }).onClick((): void => this.onSort())
      }
      MenuItem({ content: $r('app.string.action_edit'), startIcon: menuIcon($r('sys.symbol.pencil_line')),
        symbolStartIcon: menuSymbol($r('sys.symbol.pencil_line')) })
        .enabled(!this.item.updating)
        .onClick((): void => this.onEdit())
      if (this.item.isSubscription) {
        MenuItem({ content: $r('app.string.action_update'), startIcon: menuIcon($r('sys.symbol.arrow_clockwise')),
          symbolStartIcon: menuSymbol($r('sys.symbol.arrow_clockwise')) })
          .enabled(!this.item.updating)
          .onClick((): void => this.onUpdate())
      }
      MenuItem({ content: $r('app.string.action_more'), startIcon: menuIcon($r('sys.symbol.ellipsis_circle')),
        symbolStartIcon: menuSymbol($r('sys.symbol.ellipsis_circle')), builder: this.DetailsMenu })
      MenuItemGroup() {
        MenuItem({ content: $r('app.string.action_delete'), startIcon: menuIcon($r('sys.symbol.trash'), true),
          symbolStartIcon: menuSymbol($r('sys.symbol.trash'), true) })
          .contentFontColor($r('app.color.status_error'))
          .enabled(this.removable && !this.item.updating)
          .onClick((): void => this.onRemove())
      }
    }
    .font(HEADER_MENU_FONT)
    .width(HEADER_MENU_WIDTH)
    .radius(HEADER_MENU_RADIUS)
    .subMenuExpandingMode(HEADER_MENU_SUB_MODE)
    .enabled(!this.item.updating)
  }

  private canQuickUse(): boolean {
    return !this.applying && !this.item.updating && this.store.pending === '';
  }

  // 右侧向上箭头快捷切换槽位：点击直接启用对应订阅并移至「正在使用」；切换或更新时原地显示进度，布局不抖动。
  @Builder
  private QuickUseSlot() {
    if (this.ghost) {
      Stack() {
        if (this.applying || this.item.updating) {
          LoadingProgress().width(20).height(20).color(this.appStyle.palette.brand)
        } else {
          Stack() {
            SymbolIcon({ symbol: $r('sys.symbol.arrow_up'), iconSize: 17, iconColor: this.appStyle.palette.brand })
          }
          .width(34)
          .height(34)
          .borderRadius(17)
          .backgroundColor(this.appStyle.palette.brandSoft)
        }
      }
      .width(34)
      .height(34)
    } else {
      Stack() {
        if (this.applying || this.item.updating) {
          LoadingProgress().width(20).height(20).color(this.appStyle.palette.brand)
        } else {
          Button({ type: ButtonType.Circle }) {
            Stack() {
              SymbolIcon({
                symbol: $r('sys.symbol.arrow_up'),
                iconSize: 17,
                iconColor: this.launching ? this.appStyle.palette.onBrand : this.appStyle.palette.brand
              })
            }
            .translate({ y: this.arrowOffsetY })
            .scale({ x: this.arrowScale, y: this.arrowScale })
          }
          .stateEffect(false)
          .attributeModifier(this.appStyle.buttonLight(this.launching ? 'brand' : 'inline'))
          .width(34)
          .height(34)
          .padding(0)
          .backgroundColor(this.launching ? this.appStyle.palette.brand : this.appStyle.palette.brandSoft)
          .scale({ x: this.buttonScale, y: this.buttonScale })
          .opacity(this.canQuickUse() || this.launching ? 1 : 0.45)
          .clickEffect(this.motion ? { level: ClickEffectLevel.LIGHT, scale: 0.92 } : null)
          .enabled(this.canQuickUse())
          .responseRegion({ x: -5, y: -5, width: 44, height: 44 })
          .id('profile-quick-use-' + this.item.id)
          .accessibilityText($r('app.string.profile_overview_use'))
          .onClick((): void => {
            this.triggerQuickUse();
          })
        }
      }
      .width(34)
      .height(34)
      // 禁用态或切换中截住该区域点击，防止穿透到整行误开订阅详情。
      .onClick((): void => {})
    }
  }

  @Builder
  AlternativeBody() {
    Row({ space: 12 }) {
      ProfileEmblem({ item: this.item, store: this.store, active: false, edge: 34, radius: 11, motion: false })
      ProfileCaption({ store: this.store, item: this.item, small: true }).layoutWeight(1)
      if (!this.applying && !this.item.updating && this.running) {
        Text($r('app.string.profile_running')).fontColor(this.appStyle.palette.brand).fontSize(12)
      }
      this.QuickUseSlot()
      VergaGlyph({ source: $r('app.media.sub_forward'), edge: 16,
        ink: this.appStyle.isDark ? $r('sys.color.icon_secondary') : '#8B90A5' })
    }
    .width('100%').constraintSize({ minHeight: 78 })
    .padding({ left: 16, right: 16 })
  }

  @Builder
  Alternative() {
    Column() {
      if (this.ghost) {
        this.AlternativeBody()
      } else {
        Row() {
          this.AlternativeBody()
        }
        .width('100%')
        .attributeModifier(this.appStyle.buttonLight('inline'))
        .clickEffect(this.motion ? { level: ClickEffectLevel.LIGHT, scale: 0.98 } : null)
        .translate({ y: this.rowOffsetY })
        .scale({ x: this.rowScale, y: this.rowScale })
        .opacity(this.rowOpacity)
        .onClick((): void => { if (!this.contextMenuOpen) { this.onOverview(); } })
      }
      if (!this.last) {
        Divider().color(this.appStyle.isDark ? this.appStyle.palette.divider : '#ECEEF5')
          .margin({ left: 19, right: 19 }).strokeWidth(1)
      }
    }
    .width('100%')
    .backgroundColor(this.ghost ? Color.Transparent : this.appStyle.palette.cardBackground)
    .borderRadius(this.ghost ? 0 : { topLeft: this.first ? 24 : 0, topRight: this.first ? 24 : 0,
      bottomLeft: this.last ? 24 : 0, bottomRight: this.last ? 24 : 0 })
    .clip(!this.ghost)
  }

  build() {
    if (this.ghost) {
      Column() {
        if (this.selected) {
          ProfileSummaryCard({ store: this.store, item: this.item, currentTime: this.currentTime, ghost: true })
        } else {
          this.Alternative()
        }
      }
      .width('100%')
      .hitTestBehavior(HitTestMode.None)
    } else {
      Column() {
        if (this.selected) {
          ProfileSummaryCard({ store: this.store, item: this.item, motion: this.motion, promoted: this.promoted,
            currentTime: this.currentTime,
            onOverview: (): void => { if (!this.contextMenuOpen) { this.onOverview(); } },
            onUpdate: (): void => this.onUpdate(), onEdit: (): void => this.onEdit() })
        } else {
          this.Alternative()
        }
      }
      .width('100%')
      .bindContextMenu(this.MoreMenu(), ResponseType.LongPress, {
        onWillAppear: (): void => { this.contextMenuOpen = true; },
        onDidDisappear: (): void => { this.contextMenuOpen = false; }
      })
    }
  }
}

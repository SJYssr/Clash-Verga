import { VergaTile } from '../../components/VergaTile';
import { AppearanceState, appAppearance } from '../../components/AppearanceState';
import {
  HEADER_MENU_FONT, HEADER_MENU_RADIUS, HEADER_MENU_SUB_MODE, HEADER_MENU_WIDTH, HEADER_SUB_MENU_WIDTH
} from '../../components/HeaderMenu';
import { menuIcon, menuSymbol } from '../../components/MenuIcon';
import { VergaGlyph } from '../../components/VergaGlyph';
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
  private contextMenuOpen: boolean = false;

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

  @Builder
  AlternativeBody() {
    Row({ space: 12 }) {
      VergaTile({ name: this.item.isSubscription ? 'subscription' : 'profiles',
        source: this.item.isSubscription ? $r('app.media.sub_remote') : $r('app.media.sub_local') })
      ProfileCaption({ store: this.store, item: this.item, small: true }).layoutWeight(1)
      if (this.applying || this.item.updating) {
        LoadingProgress().width(20).height(20).color(this.appStyle.palette.brand)
      } else {
        if (this.running) {
          Text($r('app.string.profile_running')).fontColor(this.appStyle.palette.brand).fontSize(12)
        }
        VergaGlyph({ source: $r('app.media.sub_forward'), edge: 16,
          ink: this.appStyle.isDark ? $r('sys.color.icon_secondary') : '#8B90A5' })
      }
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
        Button({ type: ButtonType.Normal }) {
          this.AlternativeBody()
        }
        .stateEffect(false).attributeModifier(this.appStyle.buttonLight('inline'))
        .width('100%').padding(0).backgroundColor(Color.Transparent).borderRadius(0)
        .clickEffect(this.motion ? { level: ClickEffectLevel.LIGHT, scale: 0.98 } : null)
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
          ProfileSummaryCard({ store: this.store, item: this.item, motion: this.motion, currentTime: this.currentTime,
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

import { loginComponentManager } from '@kit.AccountKit';
import { LengthMetrics } from '@kit.ArkUI';
import { BusinessError } from '@kit.BasicServicesKit';
import { maskAccountId } from '../shared/account/AccountModel';
import { accountLoginErrorLabel, accountSyncErrorLabel } from './AccountLabels';
import { AppearanceState, appAppearance } from './AppearanceState';
import { HuaweiLoginButton } from './HuaweiLoginButton';
import {
  enterMotion, ENTER_OFFSET, PrimaryButton, SHEET_CARD_RADIUS
} from './SheetParts';
import { SymbolIcon } from './SymbolIcon';
import { HEADER_ACTION, PAGE_GUTTER } from './Theme';
import { VergaSurface } from './VergaSurface';
import { VergaLogo } from './VergaTile';

/**
 * 首次登录与权限申请半模态卡片：
 * 1) 官方 Account Kit 华为账号登录与授权卡片（内嵌官方 LoginWithHuaweiIDButton，登录后自动拉取并恢复云端订阅）；
 * 2) 系统权限申请卡片（通知权限官方弹窗、华为云空间同步入口、VPN 隧道按需授权说明）。
 * 任何一项拒绝或跳过均不阻断进入应用。
 */
@ComponentV2
export struct FirstLaunchSheet {
  @Local private appStyle: AppearanceState = appAppearance;
  @Local private entered: boolean = false;
  @Local private avatarFailed: boolean = false;
  @Param signedIn: boolean = false;
  @Param accountId: string = '';
  @Param nickName: string = '';
  @Param avatarSrc: string = '';
  @Param profileAuthorized: boolean = false;
  @Param loggingIn: boolean = false;
  @Param loginErrorKey: string = '';
  @Param syncing: boolean = false;
  @Param syncErrorKey: string = '';
  @Param profilesCount: number = 0;
  @Param notificationGranted: boolean = false;
  @Param notificationBusy: boolean = false;
  @Param cloudStatus: string = 'disabled';
  @Param cloudErrorKey: string = '';
  @Param reduceMotion: boolean = false;
  @Event onButtonCredential: (credential: loginComponentManager.HuaweiIDCredential) => void =
    (_credential: loginComponentManager.HuaweiIDCredential): void => {};
  @Event onButtonError: (error: BusinessError) => void = (_error: BusinessError): void => {};
  @Event onFallbackLogin: () => void = (): void => {};
  @Event onAuthorizeProfile: () => void = (): void => {};
  @Event onRequestNotification: () => void = (): void => {};
  @Event onOpenCloudSettings: () => void = (): void => {};
  @Event onFinish: () => void = (): void => {};

  aboutToAppear(): void {
    this.entered = this.reduceMotion;
  }

  @Monitor('avatarSrc')
  resetAvatarFailure(): void {
    this.avatarFailed = false;
  }

  private motionEnabled(): boolean {
    return !this.reduceMotion;
  }

  private accountBadgeText(): Resource {
    if (this.syncing) {
      return $r('app.string.account_sync_btn_busy');
    }
    if (this.signedIn) {
      return $r('app.string.onboarding_badge_authorized');
    }
    return $r('app.string.onboarding_badge_pending');
  }

  private accountBadgeBg(): ResourceColor {
    if (this.syncing) {
      return this.appStyle.palette.brandSoft;
    }
    if (this.signedIn) {
      return $r('app.color.success_soft');
    }
    return this.appStyle.palette.tileBackground;
  }

  private accountBadgeFg(): ResourceColor {
    if (this.syncing) {
      return this.appStyle.palette.brand;
    }
    if (this.signedIn) {
      return $r('app.color.success_foreground');
    }
    return $r('sys.color.font_secondary');
  }

  private signedInTitle(): ResourceStr {
    if (this.nickName !== '') {
      return this.nickName;
    }
    return maskAccountId(this.accountId);
  }

  private signedInSyncLine(): ResourceStr {
    if (this.syncing) {
      return $r('app.string.onboarding_syncing_profiles');
    }
    if (this.syncErrorKey !== '') {
      return accountSyncErrorLabel(this.syncErrorKey);
    }
    if (this.profilesCount > 0) {
      return $r('app.string.onboarding_synced_profiles', this.profilesCount);
    }
    return $r('app.string.onboarding_synced_ready');
  }

  private cloudDescText(): Resource {
    if (this.cloudStatus === 'synced') {
      return $r('app.string.onboarding_perm_cloud_ready');
    }
    if (this.cloudErrorKey === 'switch_off') {
      return $r('app.string.onboarding_perm_cloud_off');
    }
    if (this.cloudStatus === 'unavailable') {
      return $r('app.string.backup_cloud_unavailable');
    }
    return $r('app.string.onboarding_perm_cloud_desc');
  }

  @Builder
  ScopeBullet(icon: Resource, text: Resource) {
    Row({ space: 8 }) {
      SymbolIcon({ symbol: icon, iconSize: 15, iconColor: this.appStyle.palette.brand })
      Text(text)
        .fontFamily(this.appStyle.fontFamily)
        .fontSize(13)
        .lineHeight(18)
        .fontColor($r('sys.color.font_secondary'))
        .layoutWeight(1)
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  AccountKitCard() {
    Stack({ alignContent: Alignment.Top }) {
      VergaSurface({ heightVp: 82, fadeBottom: true })
      Column({ space: 14 }) {
        Row({ space: 12 }) {
          Stack() {
            SymbolIcon({
              symbol: this.signedIn ? $r('sys.symbol.person_badge_checkmark_fill') : $r('sys.symbol.person_crop_circle_fill'),
              iconSize: 22,
              iconColor: this.appStyle.palette.brand
            })
          }
          .width(42)
          .height(42)
          .borderRadius(14)
          .backgroundColor(this.appStyle.palette.brandSoft)
          .flexShrink(0)

          Column({ space: 2 }) {
            Text($r('app.string.onboarding_account_title'))
              .fontFamily(this.appStyle.fontFamily)
              .fontSize(16)
              .lineHeight(22)
              .fontWeight(600)
              .fontColor($r('sys.color.font_primary'))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            Text($r('app.string.onboarding_account_subtitle'))
              .fontFamily(this.appStyle.fontFamily)
              .fontSize(12.5)
              .lineHeight(17)
              .fontColor($r('sys.color.font_secondary'))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)

          Text(this.accountBadgeText())
            .fontFamily(this.appStyle.fontFamily)
            .fontSize(11.5)
            .fontWeight(600)
            .fontColor(this.accountBadgeFg())
            .padding({ left: 9, right: 9, top: 4, bottom: 4 })
            .borderRadius(12)
            .backgroundColor(this.accountBadgeBg())
            .maxLines(1)
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        Column({ space: 6 }) {
          this.ScopeBullet($r('sys.symbol.checkmark_shield_fill'), $r('app.string.onboarding_account_scope_profile'))
          this.ScopeBullet($r('sys.symbol.cloud_fill'), $r('app.string.onboarding_account_scope_cloud'))
        }
        .width('100%')
        .padding({ left: 12, right: 12, top: 10, bottom: 10 })
        .borderRadius(14)
        .backgroundColor(this.appStyle.palette.tileBackground)

        if (!this.signedIn) {
          HuaweiLoginButton({
            buttonHeight: 44,
            buttonRadius: 22,
            enabledFlag: !this.loggingIn,
            onCredential: (credential: loginComponentManager.HuaweiIDCredential): void =>
              this.onButtonCredential(credential),
            onLoginError: (error: BusinessError): void => this.onButtonError(error),
            onFallbackPress: (): void => this.onFallbackLogin()
          })
        } else {
          Row({ space: 12 }) {
            if (this.avatarSrc !== '' && !this.avatarFailed) {
              Image(this.avatarSrc)
                .width(40)
                .height(40)
                .borderRadius(20)
                .objectFit(ImageFit.Cover)
                .draggable(false)
                .onError((): void => { this.avatarFailed = true; })
            } else {
              Stack() {
                SymbolIcon({ symbol: $r('sys.symbol.person_fill'), iconSize: 20, iconColor: this.appStyle.palette.brand })
              }
              .width(40)
              .height(40)
              .borderRadius(20)
              .backgroundColor(this.appStyle.palette.brandSoft)
            }

            Column({ space: 2 }) {
              Text(this.signedInTitle())
                .fontFamily(this.appStyle.fontFamily)
                .fontSize(15)
                .fontWeight(600)
                .fontColor($r('sys.color.font_primary'))
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
              Row({ space: 6 }) {
                if (this.syncing) {
                  LoadingProgress()
                    .width(13)
                    .height(13)
                    .color(this.appStyle.palette.brand)
                }
                Text(this.signedInSyncLine())
                  .fontFamily(this.appStyle.fontFamily)
                  .fontSize(12.5)
                  .fontFeature('"tnum" on')
                  .fontColor(this.syncErrorKey !== '' ? $r('app.color.status_error') : $r('sys.color.font_secondary'))
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .layoutWeight(1)
              }
              .width('100%')
              .alignItems(VerticalAlign.Center)
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)

            if (!this.profileAuthorized) {
              Button({ type: ButtonType.Capsule, buttonStyle: ButtonStyleMode.NORMAL }) {
                Text($r('app.string.account_authorize_profile_short'))
                  .fontFamily(this.appStyle.fontFamily)
                  .fontSize(12)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.appStyle.palette.brand)
              }
              .stateEffect(false)
              .attributeModifier(this.appStyle.buttonLight())
              .height(30)
              .padding({ left: 10, right: 10 })
              .backgroundColor(this.appStyle.palette.brandSoft)
              .enabled(!this.loggingIn)
              .onClick((): void => this.onAuthorizeProfile())
            }
          }
          .width('100%')
          .padding({ left: 12, right: 12, top: 10, bottom: 10 })
          .borderRadius(14)
          .backgroundColor(this.appStyle.palette.surfaceBlock)
          .alignItems(VerticalAlign.Center)
        }

        if (this.loginErrorKey !== '' && this.loginErrorKey !== 'cancel') {
          Text(accountLoginErrorLabel(this.loginErrorKey))
            .fontFamily(this.appStyle.fontFamily)
            .fontSize(12.5)
            .lineHeight(17)
            .fontColor($r('app.color.status_error'))
            .width('100%')
        }
      }
      .width('100%')
      .padding(16)
    }
    .width('100%')
    .borderRadius(SHEET_CARD_RADIUS)
    .clip(true)
    .backgroundColor(this.appStyle.palette.cardBackground)
  }

  @Builder
  PermissionCard() {
    Column() {
      Column({ space: 2 }) {
        Text($r('app.string.onboarding_perm_title'))
          .fontFamily(this.appStyle.fontFamily)
          .fontSize(16)
          .lineHeight(22)
          .fontWeight(600)
          .fontColor($r('sys.color.font_primary'))
        Text($r('app.string.onboarding_perm_subtitle'))
          .fontFamily(this.appStyle.fontFamily)
          .fontSize(12.5)
          .lineHeight(17)
          .fontColor($r('sys.color.font_secondary'))
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .padding({ left: 16, right: 16, top: 16, bottom: 12 })

      Divider()
        .color(this.appStyle.palette.divider)
        .margin({ left: 16, right: 16 })

      // 1. 通知与实况窗权限
      Row({ space: 12 }) {
        Stack() {
          SymbolIcon({ symbol: $r('sys.symbol.bell_fill'), iconSize: 19, iconColor: this.appStyle.palette.brand })
        }
        .width(38)
        .height(38)
        .borderRadius(19)
        .backgroundColor(this.appStyle.palette.brandSoft)
        .flexShrink(0)

        Column({ space: 2 }) {
          Text($r('app.string.onboarding_perm_notify_title'))
            .fontFamily(this.appStyle.fontFamily)
            .fontSize(15)
            .lineHeight(20)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('sys.color.font_primary'))
            .maxLines(1)
          Text($r('app.string.onboarding_perm_notify_desc'))
            .fontFamily(this.appStyle.fontFamily)
            .fontSize(12.5)
            .lineHeight(17)
            .fontColor($r('sys.color.font_secondary'))
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        if (this.notificationGranted) {
          Row({ space: 4 }) {
            SymbolIcon({
              symbol: $r('sys.symbol.checkmark_circle_fill'),
              iconSize: 14,
              iconColor: $r('app.color.success_foreground')
            })
            Text($r('app.string.onboarding_perm_granted'))
              .fontFamily(this.appStyle.fontFamily)
              .fontSize(12)
              .fontWeight(600)
              .fontColor($r('app.color.success_foreground'))
          }
          .height(30)
          .padding({ left: 10, right: 10 })
          .borderRadius(15)
          .backgroundColor($r('app.color.success_soft'))
        } else {
          Button({ type: ButtonType.Capsule, buttonStyle: ButtonStyleMode.NORMAL }) {
            if (this.notificationBusy) {
              LoadingProgress()
                .width(14)
                .height(14)
                .color(this.appStyle.palette.onBrand)
            } else {
              Text($r('app.string.onboarding_perm_grant'))
                .fontFamily(this.appStyle.fontFamily)
                .fontSize(12.5)
                .fontWeight(600)
                .fontColor(this.appStyle.palette.onBrand)
            }
          }
          .stateEffect(false)
          .attributeModifier(this.appStyle.buttonLight('brand'))
          .height(30)
          .constraintSize({ minWidth: 66 })
          .padding({ left: 12, right: 12 })
          .backgroundColor(this.appStyle.palette.brand)
          .enabled(!this.notificationBusy)
          .onClick((): void => this.onRequestNotification())
        }
      }
      .width('100%')
      .padding({ left: 16, right: 14, top: 12, bottom: 12 })
      .alignItems(VerticalAlign.Center)

      Divider()
        .color(this.appStyle.palette.divider)
        .margin({ left: 66, right: 16 })

      // 2. 华为云空间数据同步
      Row({ space: 12 }) {
        Stack() {
          SymbolIcon({ symbol: $r('sys.symbol.cloud_fill'), iconSize: 19, iconColor: this.appStyle.palette.brand })
        }
        .width(38)
        .height(38)
        .borderRadius(19)
        .backgroundColor(this.appStyle.palette.brandSoft)
        .flexShrink(0)

        Column({ space: 2 }) {
          Text($r('app.string.onboarding_perm_cloud_title'))
            .fontFamily(this.appStyle.fontFamily)
            .fontSize(15)
            .lineHeight(20)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('sys.color.font_primary'))
            .maxLines(1)
          Text(this.cloudDescText())
            .fontFamily(this.appStyle.fontFamily)
            .fontSize(12.5)
            .lineHeight(17)
            .fontColor(this.cloudErrorKey === 'switch_off' ? $r('app.color.warning') : $r('sys.color.font_secondary'))
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        if (this.cloudStatus === 'synced') {
          Row({ space: 4 }) {
            SymbolIcon({
              symbol: $r('sys.symbol.checkmark_circle_fill'),
              iconSize: 14,
              iconColor: $r('app.color.success_foreground')
            })
            Text($r('app.string.onboarding_perm_ready'))
              .fontFamily(this.appStyle.fontFamily)
              .fontSize(12)
              .fontWeight(600)
              .fontColor($r('app.color.success_foreground'))
          }
          .height(30)
          .padding({ left: 10, right: 10 })
          .borderRadius(15)
          .backgroundColor($r('app.color.success_soft'))
        } else if (this.cloudStatus !== 'unavailable') {
          Button({ type: ButtonType.Capsule, buttonStyle: ButtonStyleMode.NORMAL }) {
            Text(this.cloudErrorKey === 'switch_off' ?
              $r('app.string.backup_cloud_enable') : $r('app.string.onboarding_perm_open_settings'))
              .fontFamily(this.appStyle.fontFamily)
              .fontSize(12.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.appStyle.palette.brand)
          }
          .stateEffect(false)
          .attributeModifier(this.appStyle.buttonLight())
          .height(30)
          .constraintSize({ minWidth: 66 })
          .padding({ left: 12, right: 12 })
          .backgroundColor(this.appStyle.palette.brandSoft)
          .onClick((): void => this.onOpenCloudSettings())
        }
      }
      .width('100%')
      .padding({ left: 16, right: 14, top: 12, bottom: 12 })
      .alignItems(VerticalAlign.Center)

      Divider()
        .color(this.appStyle.palette.divider)
        .margin({ left: 66, right: 16 })

      // 3. VPN 隧道权限（系统按需授权说明）
      Row({ space: 12 }) {
        Stack() {
          SymbolIcon({ symbol: $r('sys.symbol.lock_shield_fill'), iconSize: 19, iconColor: this.appStyle.palette.brand })
        }
        .width(38)
        .height(38)
        .borderRadius(19)
        .backgroundColor(this.appStyle.palette.brandSoft)
        .flexShrink(0)

        Column({ space: 2 }) {
          Text($r('app.string.onboarding_perm_vpn_title'))
            .fontFamily(this.appStyle.fontFamily)
            .fontSize(15)
            .lineHeight(20)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('sys.color.font_primary'))
            .maxLines(1)
          Text($r('app.string.onboarding_perm_vpn_desc'))
            .fontFamily(this.appStyle.fontFamily)
            .fontSize(12.5)
            .lineHeight(17)
            .fontColor($r('sys.color.font_secondary'))
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        Text($r('app.string.onboarding_perm_on_demand'))
          .fontFamily(this.appStyle.fontFamily)
          .fontSize(11.5)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('sys.color.font_secondary'))
          .padding({ left: 9, right: 9, top: 5, bottom: 5 })
          .borderRadius(12)
          .backgroundColor(this.appStyle.palette.tileBackground)
      }
      .width('100%')
      .padding({ left: 16, right: 14, top: 12, bottom: 14 })
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .borderRadius(SHEET_CARD_RADIUS)
    .clip(true)
    .backgroundColor(this.appStyle.palette.cardBackground)
  }

  build() {
    Column() {
      // 固定标题栏
      Row({ space: 14 }) {
        Stack() {
          VergaLogo()
        }
        .width(46)
        .height(46)
        .borderRadius(14)
        .clip(true)
        .flexShrink(0)

        Column({ space: 3 }) {
          Text($r('app.string.onboarding_welcome_title'))
            .fontFamily(this.appStyle.fontFamily)
            .fontSize(20)
            .lineHeight(26)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('sys.color.font_primary'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Text($r('app.string.onboarding_welcome_subtitle'))
            .fontFamily(this.appStyle.fontFamily)
            .fontSize(13)
            .lineHeight(18)
            .fontColor($r('sys.color.font_secondary'))
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        Button({ type: ButtonType.Circle }) {
          SymbolIcon({ symbol: $r('sys.symbol.xmark'), iconSize: 20, iconColor: $r('sys.color.icon_primary') })
        }
        .attributeModifier(HEADER_ACTION)
        .stateEffect(false)
        .attributeModifier(this.appStyle.buttonLight())
        .accessibilityText($r('app.string.action_close'))
        .onClick((): void => this.onFinish())
      }
      .width('100%')
      .padding({ left: PAGE_GUTTER, right: PAGE_GUTTER, top: 20, bottom: 14 })
      .alignItems(VerticalAlign.Center)

      // 可滚动卡片区
      Scroll() {
        Column({ space: 14 }) {
          Column() {
            this.AccountKitCard()
          }
          .width('100%')
          .opacity(this.entered ? 1 : 0)
          .translate({ y: this.entered ? 0 : ENTER_OFFSET })
          .animation(enterMotion(this.motionEnabled(), 0))

          Column() {
            this.PermissionCard()
          }
          .width('100%')
          .opacity(this.entered ? 1 : 0)
          .translate({ y: this.entered ? 0 : ENTER_OFFSET })
          .animation(enterMotion(this.motionEnabled(), 1))
        }
        .width('100%')
        .padding({ left: PAGE_GUTTER, right: PAGE_GUTTER, top: 4, bottom: 16 })
      }
      .width('100%')
      .layoutWeight(1)
      .align(Alignment.Top)
      .scrollBar(BarState.Off)
      .fadingEdge(true, { fadingEdgeLength: LengthMetrics.vp(16) })

      // 固定底部操作栏
      Column({ space: 8 }) {
        PrimaryButton({
          label: this.signedIn ? $r('app.string.onboarding_start_use') : $r('app.string.onboarding_continue_later'),
          onPress: (): void => this.onFinish()
        })
      }
      .width('100%')
      .padding({ left: PAGE_GUTTER, right: PAGE_GUTTER, top: 10, bottom: 24 })
    }
    .width('100%')
    .height('100%')
    .onAppear((): void => {
      this.entered = true;
    })
  }
}

import { loginComponentManager } from '@kit.AccountKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { maskPhoneNumber } from '../shared/account/AccountModel';
import { accountLoginErrorLabel, accountSyncErrorLabel } from './AccountLabels';
import { AppearanceState, appAppearance } from './AppearanceState';
import { formatUpdatedAgo } from './Format';
import { HuaweiLoginButton } from './HuaweiLoginButton';
import { uiResourceText } from './ResourceText';
import { SymbolIcon } from './SymbolIcon';
import { VergaSurface } from './VergaSurface';

/**
 * 设置页顶部的官方华为账号与云同步卡片：
 * - 未登录态：品牌账号头图 + Account Kit 官方 LoginWithHuaweiIDButton；
 * - 已登录态：56vp 头像、昵称、认证徽章，下方集成实时云同步状态条与原地“立即同步”胶囊。
 * 仅依赖 components/ 与 shared/，由页面层注入状态与回调，不直接耦合 client/。
 */
@ComponentV2
export struct HuaweiAccountCard {
  @Local private appStyle: AppearanceState = appAppearance;
  @Local private avatarFailed: boolean = false;
  @Param signedIn: boolean = false;
  @Param accountId: string = '';
  @Param nickName: string = '';
  @Param avatarSrc: string = '';
  @Param phoneNumber: string = '';
  @Param profileAuthorized: boolean = false;
  @Param profileLoading: boolean = false;
  @Param loggingIn: boolean = false;
  @Param loginErrorKey: string = '';
  @Param syncing: boolean = false;
  @Param syncPending: boolean = false;
  @Param syncErrorKey: string = '';
  @Param lastSyncedAt: number = 0;
  @Param profilesCount: number = 0;
  @Param cardRadius: number = 24;
  @Param reduceMotion: boolean = false;
  @Event onButtonCredential: (credential: loginComponentManager.HuaweiIDCredential) => void =
    (_credential: loginComponentManager.HuaweiIDCredential): void => {};
  @Event onButtonError: (error: BusinessError) => void = (_error: BusinessError): void => {};
  @Event onFallbackLogin: () => void = (): void => {};
  @Event onSyncNow: () => void = (): void => {};
  @Event onOpenDetails: () => void = (): void => {};

  @Monitor('avatarSrc')
  resetAvatarFailure(): void {
    this.avatarFailed = false;
  }

  private displayName(): ResourceStr {
    if (this.nickName !== '') {
      return this.nickName;
    }
    return $r('app.string.account_profile_no_nickname');
  }

  private displaySubtitle(): ResourceStr {
    if (this.phoneNumber !== '') {
      return maskPhoneNumber(this.phoneNumber);
    }
    return $r('app.string.account_huawei_subtitle');
  }

  private syncSummary(): ResourceStr {
    if (this.syncing) {
      return $r('app.string.account_sync_syncing');
    }
    if (this.syncErrorKey !== '') {
      return accountSyncErrorLabel(this.syncErrorKey);
    }
    if (this.syncPending) {
      return $r('app.string.backup_cloud_waiting');
    }
    if (this.lastSyncedAt > 0) {
      const ago = uiResourceText(this.getUIContext(), formatUpdatedAgo(this.lastSyncedAt, Date.now()));
      if (this.profilesCount > 0) {
        return $r('app.string.account_sync_synced_with_count', ago, this.profilesCount);
      }
      return $r('app.string.account_sync_synced', ago);
    }
    if (this.profilesCount > 0) {
      return $r('app.string.account_sync_ready_count', this.profilesCount);
    }
    return $r('app.string.account_sync_never');
  }

  private syncDotColor(): ResourceColor {
    if (this.syncing) {
      return this.appStyle.palette.brand;
    }
    if (this.syncErrorKey !== '') {
      return $r('app.color.status_error');
    }
    if (this.syncPending) {
      return $r('app.color.warning');
    }
    if (this.lastSyncedAt > 0) {
      return $r('app.color.status_connected');
    }
    return $r('app.color.status_idle');
  }

  private syncTextColor(): ResourceColor {
    if (this.syncErrorKey !== '') {
      return $r('app.color.status_error');
    }
    return $r('sys.color.font_secondary');
  }

  @Builder
  AvatarCircle() {
    if (this.signedIn && this.avatarSrc !== '' && !this.avatarFailed) {
      Image(this.avatarSrc)
        .width(56)
        .height(56)
        .borderRadius(28)
        .objectFit(ImageFit.Cover)
        .border({ width: 1, color: this.appStyle.palette.divider })
        .draggable(false)
        .flexShrink(0)
        .accessibilityText($r('app.string.account_avatar_content'))
        .onError((): void => { this.avatarFailed = true; })
    } else {
      Stack() {
        if (this.signedIn && this.profileLoading) {
          LoadingProgress()
            .width(24)
            .height(24)
            .color(this.appStyle.palette.brand)
        } else {
          SymbolIcon({
            symbol: this.signedIn ? $r('sys.symbol.person_fill') : $r('sys.symbol.person_crop_circle_fill'),
            iconSize: this.signedIn ? 26 : 30,
            iconColor: this.appStyle.palette.brand
          })
        }
      }
      .width(56)
      .height(56)
      .borderRadius(28)
      .backgroundColor(this.appStyle.palette.brandSoft)
      .border({ width: 1, color: this.appStyle.palette.brandPulse })
      .flexShrink(0)
      .accessibilityText($r('app.string.account_avatar_content'))
    }
  }

  @Builder
  SignedOutContent() {
    Column({ space: 14 }) {
      Row({ space: 14 }) {
        this.AvatarCircle()
        Column({ space: 4 }) {
          Row({ space: 8 }) {
            Text($r('app.string.account_huawei_title'))
              .fontFamily(this.appStyle.fontFamily)
              .fontSize(18)
              .lineHeight(24)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.appStyle.isDark ? $r('sys.color.font_primary') : '#191B2E')
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .flexShrink(1)
            Text($r('app.string.account_official_badge'))
              .fontFamily(this.appStyle.fontFamily)
              .fontSize(11)
              .fontWeight(600)
              .fontColor(this.appStyle.palette.brand)
              .padding({ left: 8, right: 8, top: 2, bottom: 2 })
              .borderRadius(10)
              .backgroundColor(this.appStyle.palette.brandSoft)
              .maxLines(1)
          }
          .alignItems(VerticalAlign.Center)

          Text($r('app.string.account_card_signed_out_desc'))
            .fontFamily(this.appStyle.fontFamily)
            .fontSize(13)
            .lineHeight(18)
            .fontColor($r('sys.color.font_secondary'))
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      HuaweiLoginButton({
        buttonHeight: 44,
        buttonRadius: 22,
        enabledFlag: !this.loggingIn,
        onCredential: (credential: loginComponentManager.HuaweiIDCredential): void => this.onButtonCredential(credential),
        onLoginError: (error: BusinessError): void => this.onButtonError(error),
        onFallbackPress: (): void => this.onFallbackLogin()
      })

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
    .padding({ left: 18, right: 18, top: 18, bottom: 16 })
  }

  @Builder
  SignedInContent() {
    Column() {
      Button({ type: ButtonType.Normal, buttonStyle: ButtonStyleMode.TEXTUAL }) {
        Row({ space: 14 }) {
          this.AvatarCircle()
          Column({ space: 4 }) {
            Row({ space: 6 }) {
              Text(this.displayName())
                .fontFamily(this.appStyle.fontFamily)
                .fontSize(18)
                .lineHeight(24)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.appStyle.isDark ? $r('sys.color.font_primary') : '#191B2E')
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .flexShrink(1)
              SymbolIcon({
                symbol: $r('sys.symbol.checkmark_shield_fill'),
                iconSize: 16,
                iconColor: this.appStyle.palette.brand
              })
            }
            .alignItems(VerticalAlign.Center)

            Text(this.displaySubtitle())
              .fontFamily(this.appStyle.fontFamily)
              .fontSize(13)
              .lineHeight(18)
              .fontFeature('"tnum" on')
              .fontColor($r('sys.color.font_secondary'))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)

          SymbolIcon({
            symbol: $r('sys.symbol.chevron_right'),
            iconSize: 18,
            iconColor: $r('sys.color.font_tertiary')
          })
        }
        .width('100%')
        .padding({ left: 18, right: 14, top: 16, bottom: 14 })
        .alignItems(VerticalAlign.Center)
      }
      .stateEffect(false)
      .attributeModifier(this.appStyle.buttonLight('inline'))
      .width('100%')
      .padding(0)
      .borderRadius(0)
      .backgroundColor(Color.Transparent)
      .clickEffect(this.reduceMotion ? null : { level: ClickEffectLevel.LIGHT, scale: 0.99 })
      .onClick((): void => this.onOpenDetails())

      Divider()
        .color(this.appStyle.palette.divider)
        .margin({ left: 18, right: 18 })

      Row({ space: 10 }) {
        Row()
          .width(8)
          .height(8)
          .borderRadius(4)
          .backgroundColor(this.syncDotColor())
        Text(this.syncSummary())
          .fontFamily(this.appStyle.fontFamily)
          .fontSize(13)
          .lineHeight(18)
          .fontFeature('"tnum" on')
          .fontColor(this.syncTextColor())
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)

        Button({ type: ButtonType.Capsule, buttonStyle: ButtonStyleMode.NORMAL }) {
          Row({ space: 5 }) {
            if (this.syncing) {
              LoadingProgress()
                .width(14)
                .height(14)
                .color(this.appStyle.palette.brand)
            } else {
              SymbolIcon({
                symbol: $r('sys.symbol.arrow_2_circlepath'),
                iconSize: 14,
                iconColor: this.appStyle.palette.brand
              })
            }
            Text(this.syncing ? $r('app.string.account_sync_btn_busy') : $r('app.string.backup_cloud_sync_now'))
              .fontFamily(this.appStyle.fontFamily)
              .fontSize(12.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.appStyle.palette.brand)
              .maxLines(1)
          }
        }
        .stateEffect(false)
        .attributeModifier(this.appStyle.buttonLight())
        .height(32)
        .constraintSize({ minWidth: 84 })
        .padding({ left: 12, right: 12 })
        .backgroundColor(this.appStyle.palette.brandSoft)
        .enabled(!this.syncing)
        .onClick((): void => this.onSyncNow())
      }
      .width('100%')
      .height(52)
      .padding({ left: 18, right: 14 })
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
  }

  build() {
    Stack({ alignContent: Alignment.Top }) {
      VergaSurface({ heightVp: 98, fadeBottom: true })
      if (this.signedIn) {
        this.SignedInContent()
      } else {
        this.SignedOutContent()
      }
    }
    .width('100%')
    .borderRadius(this.cardRadius)
    .clip(true)
    .backgroundColor(this.appStyle.palette.cardBackground)
  }
}

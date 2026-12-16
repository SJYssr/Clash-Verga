import { loginComponentManager, LoginWithHuaweiIDButton } from '@kit.AccountKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { AppearanceState, appAppearance } from './AppearanceState';

/**
 * 封装 Account Kit 官方 LoginWithHuaweiIDButton 组件：
 * 使用华为官方图标与文案样式、支持深浅色自适应与内置加载态，
 * 并在不具备 UIComponent 系统能力的环境下平滑降级到普通授权按钮。
 */
@ComponentV2
export struct HuaweiLoginButton {
  @Local private appStyle: AppearanceState = appAppearance;
  @Param buttonHeight: number = 44;
  @Param buttonRadius: number = 22;
  @Param enabledFlag: boolean = true;
  @Param fallbackLabel: ResourceStr = $r('app.string.account_login');
  @Event onCredential: (credential: loginComponentManager.HuaweiIDCredential) => void =
    (_credential: loginComponentManager.HuaweiIDCredential): void => {};
  @Event onLoginError: (error: BusinessError) => void = (_error: BusinessError): void => {};
  @Event onFallbackPress: () => void = (): void => {};

  private readonly supported: boolean =
    canIUse('SystemCapability.AuthenticationServices.HuaweiID.UIComponent');
  private readonly controller: loginComponentManager.LoginWithHuaweiIDButtonController =
    new loginComponentManager.LoginWithHuaweiIDButtonController()
      .setAgreementStatus(loginComponentManager.AgreementStatus.ACCEPTED)
      .onClickLoginWithHuaweiIDButton(
        (error: BusinessError, response: loginComponentManager.HuaweiIDCredential): void => {
          if (error) {
            this.onLoginError(error);
            return;
          }
          if (response) {
            this.onCredential(response);
          }
        }
      );

  aboutToAppear(): void {
    this.syncEnabled();
  }

  @Monitor('enabledFlag')
  syncEnabled(): void {
    try {
      this.controller.setEnabled(this.enabledFlag);
    } catch (_error) {}
  }

  private buttonParams(): loginComponentManager.LoginWithHuaweiIDButtonParams {
    const style = new loginComponentManager.ButtonStyle()
      .buttonSize({ width: '100%', height: this.buttonHeight })
      .loadingStyle({ show: true });
    return {
      style: loginComponentManager.Style.BUTTON_RED,
      loginType: loginComponentManager.LoginType.ID,
      borderRadius: this.buttonRadius,
      supportDarkMode: true,
      textAndIconStyle: true,
      extraStyle: {
        buttonStyle: style
      }
    };
  }

  build() {
    if (this.supported) {
      Row() {
        LoginWithHuaweiIDButton({
          params: this.buttonParams(),
          controller: this.controller
        })
      }
      .width('100%')
      .height(this.buttonHeight)
    } else {
      Button({ type: ButtonType.Capsule, stateEffect: false }) {
        Text(this.fallbackLabel)
          .fontFamily(this.appStyle.fontFamily)
          .fontSize(15)
          .fontWeight(600)
          .fontColor(this.appStyle.palette.onBrand)
          .maxLines(1)
      }
      .attributeModifier(this.appStyle.buttonLight('brand'))
      .width('100%')
      .height(this.buttonHeight)
      .backgroundColor(this.appStyle.palette.brand)
      .enabled(this.enabledFlag)
      .onClick((): void => this.onFallbackPress())
    }
  }
}

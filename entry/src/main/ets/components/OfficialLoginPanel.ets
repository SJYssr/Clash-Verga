import { loginComponentManager, LoginPanel } from '@kit.AccountKit';
import { BusinessError } from '@kit.BasicServicesKit';

/**
 * 封装 Account Kit 官方半模态登录卡片弹窗（LoginPanel）。
 * LoginPanel 的 show 参数要求绑定 V1 @State 局部变量且只能挂在主页面层，
 * 因此以独立 @Component 承接 @ComponentV2 页面传入的显隐状态与回调。
 */
@Component
export struct OfficialLoginPanel {
  @Prop @Watch('onVisibleFlagChange') visibleFlag: boolean = false;
  @State @Watch('onPanelShowChange') panelShow: boolean = false;
  onCredential: (credential: loginComponentManager.HuaweiIDCredential) => void =
    (_credential: loginComponentManager.HuaweiIDCredential): void => {};
  onLoginError: (error: BusinessError) => void = (_error: BusinessError): void => {};
  onDismiss: () => void = (): void => {};

  // 防止关闭按钮、可选按钮与 @Link show 内部回写重复触发结束回调。
  private settled: boolean = true;

  private readonly controller: loginComponentManager.LoginPanelController =
    new loginComponentManager.LoginPanelController()
      .setAgreementStatus(loginComponentManager.AgreementStatus.ACCEPTED)
      .onClickLoginWithHuaweiIDButton(
        (error: BusinessError, response: loginComponentManager.HuaweiIDCredential): void => {
          if (error) {
            this.onLoginError(error);
            return;
          }
          if (response && !this.settled) {
            this.settled = true;
            this.panelShow = false;
            this.onCredential(response);
          }
        }
      )
      .onClickOptionalLoginButton((): void => {
        this.dismissOnce();
      })
      .onClickCloseButton((): void => {
        this.dismissOnce();
      });

  aboutToAppear(): void {
    this.onVisibleFlagChange();
  }

  private onVisibleFlagChange(): void {
    if (this.visibleFlag) {
      this.settled = false;
      this.panelShow = true;
    } else {
      this.settled = true;
      this.panelShow = false;
    }
  }

  private onPanelShowChange(): void {
    if (!this.panelShow && !this.settled) {
      this.settled = true;
      this.onDismiss();
    }
  }

  private dismissOnce(): void {
    if (this.settled) {
      return;
    }
    this.settled = true;
    this.panelShow = false;
    this.onDismiss();
  }

  private panelParams(): loginComponentManager.LoginPanelParams {
    return {
      appInfo: {
        appIcon: $r('app.media.startIcon'),
        appName: $r('app.string.app_title'),
        appDescription: $r('app.string.account_card_signed_out_desc')
      },
      loginType: loginComponentManager.LoginType.ID,
      optionalLoginButtonAttr: {
        text: $r('app.string.account_login_later')
      }
    };
  }

  build() {
    if (this.panelShow) {
      Stack() {
        LoginPanel({
          show: this.panelShow,
          params: this.panelParams(),
          controller: this.controller
        })
      }
      .width('100%')
      .height('100%')
    }
  }
}

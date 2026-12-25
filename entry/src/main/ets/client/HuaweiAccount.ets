import { common } from '@kit.AbilityKit';
import { authentication, loginComponentManager } from '@kit.AccountKit';
import { preferences } from '@kit.ArkData';
import { util } from '@kit.ArkTS';
import { BusinessError } from '@kit.BasicServicesKit';
import { cloudFunction } from '@kit.CloudFoundationKit';
import { fileIo as fs, fileUri } from '@kit.CoreFileKit';
import { http } from '@kit.NetworkKit';
import { notificationManager } from '@kit.NotificationKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import {
  CloudProfileResult, parseCloudProfileResult, ProfileState
} from '../shared/account/AccountModel';
import { BackupPlan, BackupPolicy, BackupSettings } from '../shared/backup/BackupModel';
import { backgroundKeep } from './BackgroundKeep';
import { BackupControl, readBackupSettings, restoreBackup } from './BackupService';
import { checkCameraPermission, requestCameraPermission as requestSystemCameraPermission } from './CameraPermission';
import { cloudBackupState } from './CloudBackup';
import { registerAutoSyncHandler } from './SyncTrigger';

export type ManualSyncOutcome = 'synced' | 'pending' | 'busy' | 'failed';

const DOMAIN = 0xD000;
const TAG = 'HuaweiAccount';
const PREF_ONBOARDING_DONE = 'onboardingDone';
const PREF_SIGNED_IN = 'huaweiAccountSignedIn';
const PREF_ACCOUNT_ID = 'huaweiAccountId';
const PREF_NICK_NAME = 'huaweiAccountNickName';
const PREF_AVATAR_URL = 'huaweiAccountAvatarUrl';
const PREF_AVATAR_LOCAL = 'huaweiAccountAvatarLocal';
const PREF_PHONE_NUMBER = 'huaweiAccountPhoneNumber';
const PREF_PROFILE_AUTHORIZED = 'huaweiAccountProfileAuthorized';
const PREF_PROFILE_STATE = 'huaweiAccountProfileState';
const PREF_PROFILE_ERROR = 'huaweiAccountProfileError';
const PREF_SYNCED_AT = 'huaweiAccountSyncedAt';
const LOCAL_AVATAR_FILE = 'huawei-account-avatar.img';
// 防抖窗口：合并连续的数据变更，避免每次小修改都触发一次端云同步。
const AUTO_SYNC_DEBOUNCE_MS = 4000;
// AGC 云函数名与超时，需与 cloudfunctions/huawei-account-profile 保持一致。
const CLOUD_FUNCTION_NAME = 'huawei-account-profile';
const CLOUD_FUNCTION_TIMEOUT_MS = 10000;
// 云函数调用错误码：网络异常与客户端内部错误。
const CLOUD_ERR_NETWORK = 1008210001;
const CLOUD_ERR_CLIENT = 1008210009;
const MAX_AVATAR_BYTES = 4 * 1024 * 1024;

// Account Kit 常见错误码，用于区分指纹校验、scope 未授权、取消授权、未登录与网络错误。
const ERR_FINGERPRINT = 1001500001;
const ERR_SCOPE_UNSUPPORTED = 1001500003;
const ERR_LOGIN_OUT = 1001502001;
const ERR_NETWORK = 1001502005;
const ERR_USER_CANCEL = 1001502012;
const ERR_SCOPE_NOT_REQUESTED = 1001502014;
const ERR_NOTIFICATION_DENIED = 1600004;

export type SyncReason = 'login' | 'foreground' | 'change' | 'manual';

interface CloudProfileRequest {
  code: string;
}

const IDLE_CONTROL: BackupControl = {
  phase: (): void => {},
  canceled: (): boolean => false
};

export function mapAccountLoginErrorKey(error: BusinessError | undefined): string {
  if (error === undefined) {
    return 'general';
  }
  if (error.code === ERR_USER_CANCEL) {
    return 'cancel';
  }
  if (error.code === ERR_LOGIN_OUT) {
    return 'login_out';
  }
  if (error.code === ERR_NETWORK) {
    return 'network';
  }
  if (error.code === ERR_FINGERPRINT) {
    return 'fingerprint';
  }
  return 'general';
}

// 云函数失败码映射为卡片可读的降级提示键。
function profileErrorKey(errorCode: string, errorMessage: string): string {
  if (errorCode === 'parse_error') {
    return 'cloud';
  }
  if (errorCode === 'empty_profile') {
    return 'empty';
  }
  if (errorCode.includes('scope') || errorCode.includes('permission') || errorCode.includes('403')) {
    return 'auth';
  }
  if (errorMessage.includes('scope') || errorMessage.includes('permission')) {
    return 'auth';
  }
  return 'cloud';
}

@ObservedV2
export class HuaweiAccountState {
  @Trace signedIn: boolean = false;
  @Trace accountId: string = '';
  @Trace nickName: string = '';
  @Trace avatarUrl: string = '';
  @Trace avatarLocalUri: string = '';
  @Trace phoneNumber: string = '';
  @Trace profileAuthorized: boolean = false;
  @Trace profileState: ProfileState = 'idle';
  @Trace profileError: string = '';
  @Trace lastSyncedAt: number = 0;
  @Trace syncing: boolean = false;
  @Trace syncError: string = '';
  // 从华为云空间恢复出配置/规则/设置变更后递增，由 Index 监听并重载订阅与偏好。
  @Trace restoreEpoch: number = 0;
  @Trace restoredProfilesCount: number = 0;
  // 首次登录引导与权限申请卡片是否已完成（持久化标记）。
  @Trace onboardingDone: boolean = false;
  @Trace loaded: boolean = false;
  @Trace loggingIn: boolean = false;
  @Trace loginError: string = '';
  @Trace notificationGranted: boolean = false;
  @Trace cameraGranted: boolean = false;
  private context?: common.UIAbilityContext;
  private prefs?: preferences.Preferences;
  private syncTimer: number = -1;
  private syncQueued: boolean = false;
  private avatarDownloadGen: number = 0;

  /** 展示用头像源：优先本地缓存文件，避免远端头像链接过期导致空白。 */
  get displayAvatar(): string {
    if (this.avatarLocalUri !== '') {
      return this.avatarLocalUri;
    }
    return this.avatarUrl;
  }

  /** 读取 preferences 恢复登录态、资料缓存、通知权限状态与首次引导完成标志。 */
  async load(context: common.UIAbilityContext): Promise<void> {
    this.context = context;
    try {
      const prefs = await preferences.getPreferences(context, { name: 'settings' });
      this.prefs = prefs;
      const done = await prefs.get(PREF_ONBOARDING_DONE, false) as boolean;
      const signedIn = await prefs.get(PREF_SIGNED_IN, false) as boolean;
      const accountId = await prefs.get(PREF_ACCOUNT_ID, '') as string;
      const nickName = await prefs.get(PREF_NICK_NAME, '') as string;
      const avatarUrl = await prefs.get(PREF_AVATAR_URL, '') as string;
      const savedAvatarLocal = await prefs.get(PREF_AVATAR_LOCAL, '') as string;
      const phoneNumber = await prefs.get(PREF_PHONE_NUMBER, '') as string;
      const profileAuthorized = await prefs.get(PREF_PROFILE_AUTHORIZED, false) as boolean;
      const lastSyncedAt = await prefs.get(PREF_SYNCED_AT, 0) as number;
      this.onboardingDone = done;
      this.signedIn = signedIn && accountId !== '';
      this.accountId = this.signedIn ? accountId : '';
      this.nickName = this.signedIn ? nickName : '';
      this.avatarUrl = this.signedIn ? avatarUrl : '';
      this.avatarLocalUri = this.signedIn ? await this.verifyLocalAvatar(context, savedAvatarLocal) : '';
      this.phoneNumber = this.signedIn ? phoneNumber : '';
      const hasProfile = this.nickName !== '' || this.avatarUrl !== '' || this.avatarLocalUri !== '' ||
        this.phoneNumber !== '';
      this.profileAuthorized = this.signedIn && (profileAuthorized || hasProfile);
      this.profileState = this.signedIn ? (hasProfile ? 'ready' : 'idle') : 'idle';
      this.profileError = '';
      this.lastSyncedAt = this.signedIn ? lastSyncedAt : 0;
    } catch (error) {
      hilog.warn(DOMAIN, TAG, 'load account prefs failed %{public}d', (error as BusinessError).code ?? -1);
    } finally {
      this.loaded = true;
    }
    await this.refreshPermissions();
    if (this.signedIn) {
      this.foreground(context);
    }
  }

  /** 标记首次登录与权限申请卡片已完成，避免后续启动重复弹出。 */
  async completeOnboarding(context: common.UIAbilityContext): Promise<void> {
    this.onboardingDone = true;
    await this.persistOnboardingDone(context);
  }

  /** 刷新通知与相机权限真实状态并与后台保活模块保持同步。 */
  async refreshPermissions(): Promise<void> {
    this.notificationGranted = await backgroundKeep.refreshNotificationStatus();
    this.cameraGranted = await checkCameraPermission();
  }

  /**
   * 申请系统相机权限：优先拉起系统官方授权弹窗；若此前已拒绝导致系统不再弹窗且允许二次引导，
   * 改为打开官方相机权限设置卡片，并同步更新 cameraGranted 状态。
   */
  async requestCameraPermission(context: common.UIAbilityContext,
    openSettingsOnDenied: boolean = true): Promise<boolean> {
    const allowed = await requestSystemCameraPermission(context, openSettingsOnDenied);
    this.cameraGranted = allowed;
    return allowed;
  }

  /**
   * 申请系统通知权限：优先拉起系统官方授权弹窗；若此前已拒绝导致系统不再弹窗，
   * 改为打开官方半模态通知设置页，并在返回后刷新真实状态。
   */
  async requestNotificationPermission(context: common.UIAbilityContext,
    openSettingsOnDenied: boolean = true): Promise<boolean> {
    if (await backgroundKeep.refreshNotificationStatus()) {
      this.notificationGranted = true;
      return true;
    }
    let denied = false;
    try {
      await notificationManager.requestEnableNotification(context);
    } catch (error) {
      const code = (error as BusinessError).code ?? 0;
      denied = code === ERR_NOTIFICATION_DENIED || code !== 0;
    }
    let allowed = await backgroundKeep.refreshNotificationStatus();
    if (!allowed && denied && openSettingsOnDenied) {
      try {
        await notificationManager.openNotificationSettings(context);
      } catch (_error) {}
      allowed = await backgroundKeep.refreshNotificationStatus();
    }
    this.notificationGranted = allowed;
    if (allowed) {
      backgroundKeep.foreground();
    }
    return allowed;
  }

  /**
   * 接收官方 LoginWithHuaweiIDButton 返回的登录凭据：立即建立会话并拉取云端备份，
   * 随后在首次未授头像昵称时拉起 Account Kit 官方授权弹窗获取头像与昵称。
   */
  async completeButtonLogin(context: common.UIAbilityContext,
    credential: loginComponentManager.HuaweiIDCredential): Promise<boolean> {
    if (this.loggingIn) {
      return false;
    }
    this.loggingIn = true;
    this.loginError = '';
    this.context = context;
    try {
      const openId = credential.openID ?? '';
      const unionId = credential.unionID ?? '';
      const code = credential.authorizationCode ?? '';
      const accountId = openId !== '' ? openId : unionId;
      if (accountId === '') {
        this.loginError = 'general';
        return false;
      }
      const sameAccount = this.signedIn && this.accountId === accountId;
      this.signedIn = true;
      this.accountId = accountId;
      if (!sameAccount) {
        this.nickName = '';
        this.avatarUrl = '';
        this.avatarLocalUri = '';
        this.phoneNumber = '';
        this.profileAuthorized = false;
      }
      this.profileState = this.profileAuthorized ? 'ready' : 'loading';
      this.profileError = '';
      this.syncError = '';
      await this.persistSession(context, accountId);

      // 立即触发一次“拉取云端 → 恢复订阅 → 必要时上传”同步，不等待资料授权结果。
      const syncPromise = this.syncNow(context, 'login').catch((): void => {});
      // 首次登录时顺接官方 AuthorizationWithHuaweiIDRequest 弹窗，申请头像与昵称授权。
      const authResult = await this.executeProfileAuthorization(context, true);
      if (!authResult && code !== '' && !this.profileAuthorized) {
        // 未通过客户端 profile scope 拿到资料时，静默尝试云函数补全，不产生红字告警。
        this.enrichProfileFromCloud(context, code, accountId).catch((): void => {});
      }
      await syncPromise;
      return true;
    } catch (error) {
      hilog.warn(DOMAIN, TAG, 'complete button login failed %{public}d', (error as BusinessError).code ?? -1);
      this.loginError = 'general';
      return false;
    } finally {
      this.loggingIn = false;
    }
  }

  /** 处理官方 LoginWithHuaweiIDButton 回调中的异常错误码。 */
  handleButtonLoginError(error: BusinessError | undefined): string {
    const key = mapAccountLoginErrorKey(error);
    this.loginError = key;
    hilog.warn(DOMAIN, TAG, 'huawei login button failed %{public}d', error?.code ?? -1);
    return key;
  }

  /**
   * 直接发起 Account Kit 官方登录与资料授权请求（AuthorizationWithHuaweiIDRequest）。
   * 申请 openid + profile scope 以弹出官方华为账号登录/头像昵称授权页；
   * 若 profile scope 不可用则自动降级为基础 LoginWithHuaweiIDRequest，确保登录不中断。
   */
  async login(context: common.UIAbilityContext): Promise<boolean> {
    if (this.loggingIn) {
      return false;
    }
    this.loggingIn = true;
    this.loginError = '';
    this.context = context;
    try {
      const provider = new authentication.HuaweiIDProvider();
      const controller = new authentication.AuthenticationController(context);
      const authRequest = provider.createAuthorizationWithHuaweiIDRequest();
      // Account Kit 获取头像昵称只需传入 profile scope，无需企业级账号权限。
      authRequest.scopes = ['openid', 'profile'];
      authRequest.permissions = ['serviceauthcode'];
      authRequest.forceAuthorization = true;
      const authState = util.generateRandomUUID();
      authRequest.state = authState;

      try {
        const raw = await controller.executeRequest(authRequest);
        const response = raw as authentication.AuthorizationWithHuaweiIDResponse;
        if ((response.state ?? '') !== authState) {
          this.loginError = 'general';
          hilog.warn(DOMAIN, TAG, 'authorize state mismatch');
          return false;
        }
        const cred = response.data;
        const openId = cred?.openID ?? '';
        const unionId = cred?.unionID ?? '';
        const accountId = openId !== '' ? openId : unionId;
        const code = cred?.authorizationCode ?? '';
        if (accountId === '') {
          this.loginError = 'general';
          return false;
        }
        await this.applyAuthorizedSession(context, accountId, cred?.nickName ?? '', cred?.avatarUri ?? '', code);
        await this.syncNow(context, 'login');
        return true;
      } catch (authError) {
        const biz = authError as BusinessError;
        if (biz.code !== ERR_SCOPE_NOT_REQUESTED && biz.code !== ERR_SCOPE_UNSUPPORTED) {
          this.loginError = mapAccountLoginErrorKey(biz);
          hilog.warn(DOMAIN, TAG, 'authorize request failed %{public}d', biz.code ?? -1);
          return false;
        }
        hilog.warn(DOMAIN, TAG, 'profile scope unsupported %{public}d, falling back to basic login', biz.code);
      }

      // 降级：仅执行基础华为账号登录，保证云端同步可用。
      const loginRequest = provider.createLoginWithHuaweiIDRequest();
      loginRequest.forceLogin = true;
      const loginState = util.generateRandomUUID();
      loginRequest.state = loginState;
      let loginResponse: authentication.LoginWithHuaweiIDResponse;
      try {
        loginResponse = await controller.executeRequest(loginRequest) as authentication.LoginWithHuaweiIDResponse;
      } catch (error) {
        const biz = error as BusinessError;
        this.loginError = mapAccountLoginErrorKey(biz);
        hilog.warn(DOMAIN, TAG, 'basic login request failed %{public}d', biz.code ?? -1);
        return false;
      }
      if ((loginResponse.state ?? '') !== loginState) {
        this.loginError = 'general';
        return false;
      }
      const basicCred = loginResponse.data;
      const openId = basicCred?.openID ?? '';
      const unionId = basicCred?.unionID ?? '';
      const accountId = openId !== '' ? openId : unionId;
      const code = basicCred?.authorizationCode ?? '';
      if (accountId === '') {
        this.loginError = 'general';
        return false;
      }
      await this.applyAuthorizedSession(context, accountId, '', '', code);
      await this.syncNow(context, 'login');
      return true;
    } catch (error) {
      hilog.warn(DOMAIN, TAG, 'login failed %{public}d', (error as BusinessError).code ?? -1);
      this.loginError = 'general';
      return false;
    } finally {
      this.loggingIn = false;
    }
  }

  /** 已登录状态下单独发起官方头像与昵称授权请求（用于补充授权或刷新资料）。 */
  async authorizeProfile(context: common.UIAbilityContext): Promise<boolean> {
    if (!this.signedIn || this.loggingIn) {
      return false;
    }
    this.loggingIn = true;
    this.loginError = '';
    this.context = context;
    try {
      return await this.executeProfileAuthorization(context, false);
    } finally {
      this.loggingIn = false;
    }
  }

  private async executeProfileAuthorization(context: common.UIAbilityContext,
    silentCancel: boolean): Promise<boolean> {
    const accountId = this.accountId;
    if (!this.signedIn || accountId === '') {
      return false;
    }
    this.profileState = 'loading';
    this.profileError = '';
    try {
      const provider = new authentication.HuaweiIDProvider();
      const authRequest = provider.createAuthorizationWithHuaweiIDRequest();
      authRequest.scopes = ['openid', 'profile'];
      authRequest.permissions = ['serviceauthcode'];
      authRequest.forceAuthorization = true;
      const requestState = util.generateRandomUUID();
      authRequest.state = requestState;
      const controller = new authentication.AuthenticationController(context);
      const response = await controller.executeRequest(authRequest) as authentication.AuthorizationWithHuaweiIDResponse;
      if (!this.signedIn || this.accountId !== accountId) {
        return false;
      }
      if ((response.state ?? '') !== requestState) {
        this.profileState = this.profileAuthorized ? 'ready' : 'idle';
        return false;
      }
      const cred = response.data;
      const nick = cred?.nickName ?? '';
      const avatar = cred?.avatarUri ?? '';
      const code = cred?.authorizationCode ?? '';
      if (nick !== '' || avatar !== '') {
        if (nick !== '') { this.nickName = nick; }
        if (avatar !== '') { this.avatarUrl = avatar; }
        this.profileAuthorized = true;
        this.profileState = 'ready';
        this.profileError = '';
        await this.persistProfile(context, accountId);
        if (avatar !== '') {
          this.cacheAvatarLocally(context, avatar, accountId).catch((): void => {});
        }
        return true;
      }
      if (code !== '') {
        await this.enrichProfileFromCloud(context, code, accountId);
        return this.profileAuthorized;
      }
      this.profileState = this.profileAuthorized ? 'ready' : 'idle';
      return this.profileAuthorized;
    } catch (error) {
      const biz = error as BusinessError;
      if (!this.signedIn || this.accountId !== accountId) {
        return false;
      }
      if (!silentCancel && biz.code !== ERR_USER_CANCEL) {
        this.loginError = mapAccountLoginErrorKey(biz);
      }
      hilog.warn(DOMAIN, TAG, 'profile authorization failed %{public}d', biz.code ?? -1);
      this.profileState = this.profileAuthorized ? 'ready' : 'idle';
      return false;
    }
  }

  private async applyAuthorizedSession(context: common.UIAbilityContext, accountId: string,
    nickName: string, avatarUri: string, code: string): Promise<void> {
    const sameAccount = this.signedIn && this.accountId === accountId;
    this.signedIn = true;
    this.accountId = accountId;
    if (!sameAccount) {
      this.nickName = '';
      this.avatarUrl = '';
      this.avatarLocalUri = '';
      this.phoneNumber = '';
      this.profileAuthorized = false;
    }
    if (nickName !== '') { this.nickName = nickName; }
    if (avatarUri !== '') { this.avatarUrl = avatarUri; }
    const gotProfile = this.nickName !== '' || this.avatarUrl !== '';
    this.profileAuthorized = this.profileAuthorized || gotProfile;
    this.profileState = this.profileAuthorized ? 'ready' : (code !== '' ? 'loading' : 'idle');
    this.profileError = '';
    this.syncError = '';
    await this.persistSession(context, accountId);
    if (gotProfile) {
      await this.persistProfile(context, accountId);
      if (avatarUri !== '') {
        this.cacheAvatarLocally(context, avatarUri, accountId).catch((): void => {});
      }
    } else if (code !== '') {
      this.enrichProfileFromCloud(context, code, accountId).catch((): void => {});
    }
  }

  /** 将 Account Kit 返回的头像下载到本地沙箱缓存，防止远端链接更新后失效。 */
  private async cacheAvatarLocally(context: common.UIAbilityContext, remoteUrl: string,
    accountId: string): Promise<void> {
    if (remoteUrl === '' || (!remoteUrl.startsWith('https://') && !remoteUrl.startsWith('http://'))) {
      return;
    }
    const gen = ++this.avatarDownloadGen;
    const req = http.createHttp();
    try {
      const resp = await req.request(remoteUrl, {
        method: http.RequestMethod.GET,
        expectDataType: http.HttpDataType.ARRAY_BUFFER,
        connectTimeout: 8000,
        readTimeout: 10000,
        maxLimit: MAX_AVATAR_BYTES
      });
      if (gen !== this.avatarDownloadGen || !this.signedIn || this.accountId !== accountId) {
        return;
      }
      if (resp.responseCode < 200 || resp.responseCode >= 300) {
        return;
      }
      const data = resp.result as ArrayBuffer;
      if (data === undefined || data.byteLength <= 0 || data.byteLength > MAX_AVATAR_BYTES) {
        return;
      }
      const targetPath = `${context.filesDir}/${LOCAL_AVATAR_FILE}`;
      const file = await fs.open(targetPath, fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC);
      try {
        await fs.write(file.fd, data);
      } finally {
        await fs.close(file);
      }
      if (gen !== this.avatarDownloadGen || !this.signedIn || this.accountId !== accountId) {
        return;
      }
      this.avatarLocalUri = fileUri.getUriFromPath(targetPath);
      await this.persistProfile(context, accountId);
    } catch (_error) {
      // 下载缓存失败时沿用原始 avatarUrl，不影响展示。
    } finally {
      req.destroy();
    }
  }

  private async verifyLocalAvatar(context: common.UIAbilityContext, savedUri: string): Promise<string> {
    if (savedUri === '') {
      return '';
    }
    const targetPath = `${context.filesDir}/${LOCAL_AVATAR_FILE}`;
    const exists = await fs.access(targetPath).catch((): boolean => false);
    return exists ? fileUri.getUriFromPath(targetPath) : '';
  }

  /** 可选通过 AGC 云函数以授权码补全头像、昵称与手机号；云函数未部署时不覆盖本地已授权资料，也不显示误导性错误。 */
  private async enrichProfileFromCloud(context: common.UIAbilityContext, code: string,
    accountId: string): Promise<void> {
    if (!this.signedIn || this.accountId !== accountId || code === '') {
      return;
    }
    try {
      const payload: CloudProfileRequest = { code: code };
      const params: cloudFunction.FunctionParams = {
        name: CLOUD_FUNCTION_NAME,
        version: '$latest',
        timeout: CLOUD_FUNCTION_TIMEOUT_MS,
        data: payload
      };
      const response = await cloudFunction.call(params);
      if (!this.signedIn || this.accountId !== accountId) {
        return;
      }
      const result: CloudProfileResult = parseCloudProfileResult(response.result);
      if (!result.ok) {
        hilog.info(DOMAIN, TAG, 'cloud profile skipped %{public}s', profileErrorKey(result.errorCode, result.errorMessage));
        this.profileState = this.profileAuthorized ? 'ready' : 'idle';
        return;
      }
      if (result.nickName !== '') { this.nickName = result.nickName; }
      if (result.avatarUrl !== '') { this.avatarUrl = result.avatarUrl; }
      if (result.phoneNumber !== '') { this.phoneNumber = result.phoneNumber; }
      const hasAny = this.nickName !== '' || this.avatarUrl !== '' || this.phoneNumber !== '';
      this.profileAuthorized = this.profileAuthorized || hasAny;
      this.profileState = this.profileAuthorized ? 'ready' : 'idle';
      this.profileError = '';
      await this.persistProfile(context, accountId);
      if (result.avatarUrl !== '' && this.avatarLocalUri === '') {
        this.cacheAvatarLocally(context, result.avatarUrl, accountId).catch((): void => {});
      }
    } catch (error) {
      if (!this.signedIn || this.accountId !== accountId) {
        return;
      }
      const biz = error as BusinessError;
      const kind = biz.code === CLOUD_ERR_NETWORK || biz.code === CLOUD_ERR_CLIENT ? 'network' : 'cloud';
      hilog.info(DOMAIN, TAG, 'cloud profile unavailable %{public}s/%{public}d', kind, biz.code ?? -1);
      this.profileState = this.profileAuthorized ? 'ready' : 'idle';
    }
  }

  /** 撤销 Account Kit 官方授权并退出本地登录态，返回云端撤销是否成功。 */
  async revokeAuthorization(context: common.UIAbilityContext): Promise<boolean> {
    let revoked = false;
    try {
      const provider = new authentication.HuaweiIDProvider();
      const request = provider.createCancelAuthorizationRequest();
      request.state = util.generateRandomUUID();
      const controller = new authentication.AuthenticationController(context);
      await controller.executeRequest(request);
      revoked = true;
    } catch (error) {
      hilog.warn(DOMAIN, TAG, 'cancel authorization failed %{public}d', (error as BusinessError).code ?? -1);
    }
    await this.logout(context);
    return revoked;
  }

  /** 退出登录：清空会话与头像/昵称/手机号缓存并停止自动同步，不删除本地订阅与云端备份。 */
  async logout(context: common.UIAbilityContext): Promise<void> {
    this.cancelScheduledSync();
    this.avatarDownloadGen++;
    this.syncQueued = false;
    this.signedIn = false;
    this.accountId = '';
    this.nickName = '';
    this.avatarUrl = '';
    this.avatarLocalUri = '';
    this.phoneNumber = '';
    this.profileAuthorized = false;
    this.profileState = 'idle';
    this.profileError = '';
    this.lastSyncedAt = 0;
    this.syncing = false;
    this.syncError = '';
    this.loginError = '';
    cloudBackupState.resetOnSignOut();
    await fs.unlink(`${context.filesDir}/${LOCAL_AVATAR_FILE}`).catch((): void => {});
    try {
      const prefs = await this.ensurePrefs(context);
      prefs.putSync(PREF_SIGNED_IN, false);
      prefs.putSync(PREF_ACCOUNT_ID, '');
      prefs.putSync(PREF_NICK_NAME, '');
      prefs.putSync(PREF_AVATAR_URL, '');
      prefs.putSync(PREF_AVATAR_LOCAL, '');
      prefs.putSync(PREF_PHONE_NUMBER, '');
      prefs.putSync(PREF_PROFILE_AUTHORIZED, false);
      prefs.putSync(PREF_PROFILE_STATE, 'idle');
      prefs.putSync(PREF_PROFILE_ERROR, '');
      prefs.putSync(PREF_SYNCED_AT, 0);
      await prefs.flush();
    } catch (error) {
      hilog.warn(DOMAIN, TAG, 'clear session failed %{public}d', (error as BusinessError).code ?? -1);
    }
  }

  /** 应用回到前台时刷新通知权限并检查一次云端备份；未登录时不发起同步。 */
  foreground(context: common.UIAbilityContext): void {
    this.context = context;
    this.refreshPermissions().catch((): void => {});
    if (!this.loaded || !this.signedIn) {
      return;
    }
    this.syncNow(context, 'foreground').catch((): void => {});
  }

  /** 用户手动点击「立即同步」：完整执行拉取云端元数据 → 恢复合并 → 必要时上传。 */
  async syncManual(context: common.UIAbilityContext): Promise<ManualSyncOutcome> {
    if (!this.signedIn) {
      return 'failed';
    }
    if (this.syncing || cloudBackupState.busy) {
      return 'busy';
    }
    return await this.syncNow(context, 'manual');
  }

  /** 将 BackupPage 主动触发的端云同步结果同步到账号卡片状态，消除同屏两张卡片的状态分裂。 */
  async syncFromCloudBackup(context: common.UIAbilityContext): Promise<void> {
    if (!this.signedIn) {
      return;
    }
    if (cloudBackupState.lastError !== '') {
      this.syncError = cloudBackupState.lastError;
      return;
    }
    this.syncError = '';
    if (cloudBackupState.status === 'synced' && cloudBackupState.lastSyncedAt > 0) {
      const stamp = Math.max(this.lastSyncedAt, cloudBackupState.lastSyncedAt);
      this.lastSyncedAt = stamp;
      await this.persistSyncedAt(context, stamp);
    }
  }

  /** 本地备份数据变更后防抖调度自动同步；未登录时为空操作。 */
  scheduleAutoSync(context?: common.UIAbilityContext): void {
    if (!this.signedIn) {
      return;
    }
    const target = context ?? this.context;
    if (target === undefined) {
      return;
    }
    this.context = target;
    this.cancelScheduledSync();
    this.syncTimer = setTimeout((): void => {
      this.syncTimer = -1;
      if (!this.signedIn) {
        return;
      }
      const runContext = this.context ?? target;
      this.syncNow(runContext, 'change').catch((): void => {});
    }, AUTO_SYNC_DEBOUNCE_MS);
  }

  /**
   * 执行“拉取云端目录 → 必要时下载并恢复合并 → 通知界面重载 → 必要时上传”双向同步，带并发互斥。
   * 关键不变量：绝不在未先拉取云端元数据时用全新安装的空本地数据覆盖云端归档；
   * 后台无交互确认时绝不按 replace 策略静默删除本地已有配置或规则。
   */
  async syncNow(context: common.UIAbilityContext, reason: SyncReason): Promise<ManualSyncOutcome> {
    if (!this.signedIn) {
      return 'failed';
    }
    if (this.syncing || cloudBackupState.busy) {
      if (reason === 'change') {
        this.syncQueued = true;
      }
      return 'busy';
    }
    this.syncing = true;
    this.syncError = '';
    this.context = context;
    try {
      if (reason === 'change') {
        await cloudBackupState.refresh(context);
      } else {
        // 登录、回前台、手动同步必须先触发 FileSync.start 拉取云空间目录元数据，否则新设备看不到云端归档。
        const pullErr = await cloudBackupState.pullFromCloud(context);
        if (!this.signedIn) {
          return 'failed';
        }
        if (pullErr === 'switch_off') {
          this.syncError = 'switch_off';
          return 'failed';
        }
        if (pullErr !== '' && !cloudBackupState.archiveExists) {
          this.syncError = pullErr;
          return 'failed';
        }
      }
      if (!this.signedIn) {
        return 'failed';
      }

      const archiveExists = cloudBackupState.archiveExists;
      const localEmptyBefore = cloudBackupState.profilesCount === 0 && cloudBackupState.rulesCount === 0;
      const cloudNewer = this.lastSyncedAt === 0 ||
        (cloudBackupState.archiveUpdatedAt > 0 && cloudBackupState.archiveUpdatedAt > this.lastSyncedAt);
      let restoredChanged = false;

      if (archiveExists && (reason === 'login' || reason === 'manual' ||
        (reason === 'foreground' && (cloudNewer || localEmptyBefore)))) {
        const settings: BackupSettings = await readBackupSettings(context.filesDir);
        const effectivePolicy: BackupPolicy = localEmptyBefore ? settings.policy : 'merge';
        const file = await cloudBackupState.prepareRestoreFile(context);
        const outcome = await restoreBackup(context, 'all', effectivePolicy, file, this.control(),
          (plan: BackupPlan): Promise<boolean> => Promise.resolve(plan.removed === 0));
        if (outcome.plan?.changes === true || outcome.plan?.settings === true) {
          restoredChanged = true;
          await cloudBackupState.refresh(context);
          this.restoredProfilesCount = cloudBackupState.profilesCount;
          this.restoreEpoch++;
        }
      }

      if (!this.signedIn) {
        return 'failed';
      }

      let uploadNeeded = false;
      if (reason === 'change') {
        uploadNeeded = true;
      } else if (!archiveExists) {
        // 云端尚无备份时，仅当本地存在实际数据时才上传，避免上传空归档。
        uploadNeeded = !localEmptyBefore;
      } else if (reason === 'manual') {
        // 手动同步：若原本本地为空且刚从云端恢复，无需把完全相同的归档再传回云端；否则把合并后的本地上传。
        uploadNeeded = !localEmptyBefore;
      } else if (!localEmptyBefore && restoredChanged) {
        // 本地原有数据与云端归档发生合并后，把合并结果回写云端。
        uploadNeeded = true;
      }

      if (uploadNeeded) {
        const ok = await cloudBackupState.syncNow(context, 'all');
        if (!ok) {
          this.syncError = cloudBackupState.lastError !== '' ? cloudBackupState.lastError : 'io';
          return 'failed';
        }
        if (cloudBackupState.status === 'synced') {
          const now = Math.max(Date.now(), cloudBackupState.lastSyncedAt);
          this.lastSyncedAt = now;
          this.syncError = '';
          await this.persistSyncedAt(context, now);
          return 'synced';
        }
        this.syncError = '';
        return 'pending';
      } else if (archiveExists) {
        const stamp = Math.max(Date.now(), cloudBackupState.archiveUpdatedAt);
        await cloudBackupState.markSyncedAfterRestore(context, stamp);
        if (cloudBackupState.lastError !== '') {
          this.syncError = cloudBackupState.lastError;
          return 'failed';
        }
        if (cloudBackupState.status === 'synced') {
          this.lastSyncedAt = stamp;
          this.syncError = '';
          await this.persistSyncedAt(context, stamp);
          return 'synced';
        }
        this.syncError = '';
        return 'pending';
      }
      return 'synced';
    } catch (error) {
      const message = (error as Error).message;
      if (message === 'backup_cloud_empty') {
        if (cloudBackupState.profilesCount > 0 || cloudBackupState.rulesCount > 0) {
          const ok = await cloudBackupState.syncNow(context, 'all');
          if (ok) {
            if (cloudBackupState.status === 'synced') {
              const now = Math.max(Date.now(), cloudBackupState.lastSyncedAt);
              this.lastSyncedAt = now;
              this.syncError = '';
              await this.persistSyncedAt(context, now);
              return 'synced';
            }
            this.syncError = '';
            return 'pending';
          } else {
            this.syncError = cloudBackupState.lastError !== '' ? cloudBackupState.lastError : 'io';
          }
        }
      } else if (message === 'backup_cloud_unavailable') {
        this.syncError = 'switch_off';
      } else if (message === 'backup_cloud_download' || message === 'backup_invalid' ||
        message === 'backup_version' || message === 'backup_limit' || message === 'backup_changed' ||
        message === 'backup_apply') {
        this.syncError = 'restore';
      } else {
        hilog.warn(DOMAIN, TAG, 'auto sync failed %{public}d', (error as BusinessError).code ?? -1);
        this.syncError = 'io';
      }
      return 'failed';
    } finally {
      this.syncing = false;
      if (this.syncQueued && this.signedIn) {
        this.syncQueued = false;
        this.scheduleAutoSync(this.context ?? context);
      }
    }
  }

  private control(): BackupControl {
    return IDLE_CONTROL;
  }

  private cancelScheduledSync(): void {
    if (this.syncTimer !== -1) {
      clearTimeout(this.syncTimer);
      this.syncTimer = -1;
    }
  }

  private async ensurePrefs(context: common.UIAbilityContext): Promise<preferences.Preferences> {
    if (this.prefs === undefined) {
      this.prefs = await preferences.getPreferences(context, { name: 'settings' });
    }
    return this.prefs;
  }

  private async persistOnboardingDone(context: common.UIAbilityContext): Promise<void> {
    try {
      const prefs = await this.ensurePrefs(context);
      prefs.putSync(PREF_ONBOARDING_DONE, true);
      await prefs.flush();
    } catch (error) {
      hilog.warn(DOMAIN, TAG, 'persist onboarding failed %{public}d', (error as BusinessError).code ?? -1);
    }
  }

  private async persistSession(context: common.UIAbilityContext, accountId: string): Promise<void> {
    try {
      const prefs = await this.ensurePrefs(context);
      prefs.putSync(PREF_SIGNED_IN, true);
      prefs.putSync(PREF_ACCOUNT_ID, accountId);
      prefs.putSync(PREF_NICK_NAME, this.nickName);
      prefs.putSync(PREF_AVATAR_URL, this.avatarUrl);
      prefs.putSync(PREF_AVATAR_LOCAL, this.avatarLocalUri);
      prefs.putSync(PREF_PHONE_NUMBER, this.phoneNumber);
      prefs.putSync(PREF_PROFILE_AUTHORIZED, this.profileAuthorized);
      prefs.putSync(PREF_PROFILE_STATE, this.profileState);
      prefs.putSync(PREF_PROFILE_ERROR, '');
      await prefs.flush();
    } catch (error) {
      hilog.warn(DOMAIN, TAG, 'persist session failed %{public}d', (error as BusinessError).code ?? -1);
    }
  }

  private async persistProfile(context: common.UIAbilityContext, accountId: string): Promise<void> {
    if (this.accountId !== accountId) {
      return;
    }
    try {
      const prefs = await this.ensurePrefs(context);
      prefs.putSync(PREF_NICK_NAME, this.nickName);
      prefs.putSync(PREF_AVATAR_URL, this.avatarUrl);
      prefs.putSync(PREF_AVATAR_LOCAL, this.avatarLocalUri);
      prefs.putSync(PREF_PHONE_NUMBER, this.phoneNumber);
      prefs.putSync(PREF_PROFILE_AUTHORIZED, this.profileAuthorized);
      prefs.putSync(PREF_PROFILE_STATE, this.profileState);
      prefs.putSync(PREF_PROFILE_ERROR, this.profileError);
      await prefs.flush();
    } catch (error) {
      hilog.warn(DOMAIN, TAG, 'persist profile failed %{public}d', (error as BusinessError).code ?? -1);
    }
  }

  private async persistSyncedAt(context: common.UIAbilityContext, now: number): Promise<void> {
    try {
      const prefs = await this.ensurePrefs(context);
      prefs.putSync(PREF_SYNCED_AT, now);
      await prefs.flush();
    } catch (error) {
      hilog.warn(DOMAIN, TAG, 'persist syncedAt failed %{public}d', (error as BusinessError).code ?? -1);
    }
  }
}

export const appAccount: HuaweiAccountState = new HuaweiAccountState();
registerAutoSyncHandler((context?: common.UIAbilityContext): void => {
  appAccount.scheduleAutoSync(context);
});

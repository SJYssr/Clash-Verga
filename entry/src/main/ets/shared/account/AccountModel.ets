/** 华为账号身份信息，由 Account Kit 登录响应得到。 */
export interface AccountIdentity {
  accountId: string;
  displayName: string;
  avatarUrl: string;
}

/** 账号资料获取状态：idle 未登录，loading 获取中，ready 已就绪，failed 降级展示。 */
export type ProfileState = 'idle' | 'loading' | 'ready' | 'failed';

/** 账号会话快照，用于展示与持久化。 */
export interface AccountSnapshot {
  signedIn: boolean;
  accountId: string;
  nickName: string;
  avatarUrl: string;
  phoneNumber: string;
  profileState: ProfileState;
  lastSyncedAt: number;
}

/** 首次启动系统弹窗流程完成状态。 */
export interface OnboardingStatus {
  onboardingDone: boolean;
}

/** 云函数 huawei-account-profile 的返回结构。 */
export interface CloudProfileResult {
  ok: boolean;
  nickName: string;
  avatarUrl: string;
  phoneNumber: string;
  openId: string;
  unionId: string;
  errorCode: string;
  errorMessage: string;
}

/** 云函数返回体的原始字段，解析时逐项校验，避免直接信任外部 JSON。 */
interface CloudProfileRaw {
  ok?: boolean;
  nickName?: string;
  avatarUrl?: string;
  phoneNumber?: string;
  openId?: string;
  unionId?: string;
  errorCode?: string;
  errorMessage?: string;
}

/** 默认未完成首次启动流程：仅首次安装/清空数据后自动拉起系统弹窗。 */
export const DEFAULT_ONBOARDING_STATUS: OnboardingStatus = { onboardingDone: false };

/** 空身份：登录回调缺少必要字段时返回，调用方据此判定登录失败。 */
export const EMPTY_ACCOUNT_IDENTITY: AccountIdentity = { accountId: '', displayName: '', avatarUrl: '' };

function textValue(value: string | undefined): string {
  return typeof value === 'string' ? value : '';
}

/** 构造解析失败时的降级结果。 */
function failedResult(errorCode: string, errorMessage: string): CloudProfileResult {
  return {
    ok: false,
    nickName: '',
    avatarUrl: '',
    phoneNumber: '',
    openId: '',
    unionId: '',
    errorCode: errorCode,
    errorMessage: errorMessage
  };
}

/** 严格解析云函数返回：支持 JSON 字符串或对象，字段缺失时按空串处理。 */
export function parseCloudProfileResult(raw: Object | string): CloudProfileResult {
  let record: CloudProfileRaw;
  try {
    if (typeof raw === 'string') {
      record = JSON.parse(raw) as CloudProfileRaw;
    } else if (raw !== null && typeof raw === 'object') {
      record = raw as CloudProfileRaw;
    } else {
      return failedResult('parse_error', '');
    }
  } catch (_error) {
    return failedResult('parse_error', '');
  }
  if (record === null || record === undefined) {
    return failedResult('parse_error', '');
  }
  if (record.ok !== true) {
    const errorCode = textValue(record.errorCode);
    return failedResult(errorCode !== '' ? errorCode : 'cloud_error', textValue(record.errorMessage));
  }
  return {
    ok: true,
    nickName: textValue(record.nickName),
    avatarUrl: textValue(record.avatarUrl),
    phoneNumber: textValue(record.phoneNumber),
    openId: textValue(record.openId),
    unionId: textValue(record.unionId),
    errorCode: '',
    errorMessage: ''
  };
}

/** 脱敏账号标识：保留首尾少量字符，避免在界面完整暴露用户标识。 */
export function maskAccountId(accountId: string): string {
  if (accountId.length <= 8) {
    return accountId;
  }
  return `${accountId.slice(0, 4)}****${accountId.slice(accountId.length - 4)}`;
}

/** 脱敏手机号：保留前 3 位与后 4 位，避免在界面完整展示手机号。 */
export function maskPhoneNumber(phone: string): string {
  if (phone === '') {
    return '';
  }
  if (phone.length >= 7) {
    return `${phone.slice(0, 3)}****${phone.slice(phone.length - 4)}`;
  }
  if (phone.length >= 3) {
    return `${phone.slice(0, 1)}***${phone.slice(phone.length - 1)}`;
  }
  return '****';
}

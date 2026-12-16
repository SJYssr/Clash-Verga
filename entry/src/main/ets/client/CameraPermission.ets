import { abilityAccessCtrl, bundleManager, common, Permissions } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';

const DOMAIN = 0xD000;
const TAG = 'CameraPermission';
export const CAMERA_PERMISSION: Permissions = 'ohos.permission.CAMERA';

// accessTokenId 在当前应用进程生命周期内固定，首次查询后缓存避免重复向 BMS 拉取 BundleInfo。
let cachedTokenId: number = 0;

async function selfAccessTokenId(): Promise<number> {
  if (cachedTokenId > 0) {
    return cachedTokenId;
  }
  const info = await bundleManager.getBundleInfoForSelf(bundleManager.BundleFlag.GET_BUNDLE_INFO_WITH_APPLICATION);
  const tokenId = info.appInfo.accessTokenId;
  if (tokenId > 0) {
    cachedTokenId = tokenId;
  }
  return tokenId;
}

/** 异步检查当前应用是否已获得相机权限。 */
export async function checkCameraPermission(): Promise<boolean> {
  try {
    const tokenId = await selfAccessTokenId();
    if (tokenId <= 0) {
      return false;
    }
    const atManager = abilityAccessCtrl.createAtManager();
    const status = await atManager.checkAccessToken(tokenId, CAMERA_PERMISSION);
    return status === abilityAccessCtrl.GrantStatus.PERMISSION_GRANTED;
  } catch (error) {
    hilog.warn(DOMAIN, TAG, 'check camera permission failed %{public}d', (error as BusinessError).code ?? -1);
    return false;
  }
}

/**
 * 申请系统相机权限：
 * - 已授权时直接返回 true，不重复弹出授权框；
 * - 未授权时调用官方弹窗 requestPermissionsFromUser；
 * - 若此前已拒绝导致系统不再弹窗（dialogShownResults[0] === false），在 openSettingsOnDenied 为 true 时
 *   调用官方二次授权卡片 requestPermissionOnSetting，并返回最终授权状态。
 */
export async function requestCameraPermission(context: common.UIAbilityContext,
  openSettingsOnDenied: boolean = true): Promise<boolean> {
  if (await checkCameraPermission()) {
    return true;
  }
  const atManager = abilityAccessCtrl.createAtManager();
  let denied = false;
  let dialogShown = false;
  try {
    const result = await atManager.requestPermissionsFromUser(context, [CAMERA_PERMISSION]);
    if (result.authResults.length > 0 && result.authResults[0] === abilityAccessCtrl.GrantStatus.PERMISSION_GRANTED) {
      return true;
    }
    denied = result.authResults.length > 0 && result.authResults[0] === abilityAccessCtrl.GrantStatus.PERMISSION_DENIED;
    dialogShown = result.dialogShownResults !== undefined && result.dialogShownResults.length > 0 &&
      result.dialogShownResults[0] === true;
  } catch (error) {
    hilog.warn(DOMAIN, TAG, 'request camera permission failed %{public}d', (error as BusinessError).code ?? -1);
    return await checkCameraPermission();
  }
  if (!openSettingsOnDenied || !denied || dialogShown) {
    return await checkCameraPermission();
  }
  try {
    const statuses = await atManager.requestPermissionOnSetting(context, [CAMERA_PERMISSION]);
    if (statuses.length > 0 && statuses[0] === abilityAccessCtrl.GrantStatus.PERMISSION_GRANTED) {
      return true;
    }
  } catch (error) {
    hilog.warn(DOMAIN, TAG, 'open camera permission setting failed %{public}d', (error as BusinessError).code ?? -1);
  }
  return await checkCameraPermission();
}

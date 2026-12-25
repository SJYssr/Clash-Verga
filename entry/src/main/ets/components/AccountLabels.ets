/** 自动同步错误键到界面文案的统一映射，供设置页账号卡片、首次引导与备份页共用。 */
export function accountSyncErrorLabel(key: string): ResourceStr {
  switch (key) {
    case 'network': return $r('app.string.backup_cloud_err_network');
    case 'wifi': return $r('app.string.backup_cloud_err_wifi');
    case 'battery': return $r('app.string.backup_cloud_err_battery');
    case 'storage_full': return $r('app.string.backup_cloud_err_storage_full');
    case 'local_full': return $r('app.string.backup_cloud_err_local_full');
    case 'overheat': return $r('app.string.backup_cloud_err_overheat');
    case 'server': return $r('app.string.backup_cloud_err_server');
    case 'upload_failed': return $r('app.string.backup_cloud_err_upload_failed');
    case 'switch_off': return $r('app.string.backup_cloud_err_switch_off');
    case 'restore': return $r('app.string.account_sync_err_restore');
    default: return $r('app.string.account_sync_err_general');
  }
}

/** Account Kit 登录与授权失败键到界面文案的映射。 */
export function accountLoginErrorLabel(key: string): Resource {
  switch (key) {
    case 'cancel': return $r('app.string.account_login_err_cancel');
    case 'login_out': return $r('app.string.account_login_err_login_out');
    case 'network': return $r('app.string.account_login_err_network');
    case 'fingerprint': return $r('app.string.account_login_err_fingerprint');
    default: return $r('app.string.account_login_err_general');
  }
}

/** 账号资料获取失败键到界面文案的映射。 */
export function accountProfileErrorLabel(key: string): Resource {
  switch (key) {
    case 'network': return $r('app.string.account_profile_err_network');
    case 'auth': return $r('app.string.account_profile_err_auth');
    case 'empty': return $r('app.string.account_profile_err_empty');
    default: return $r('app.string.account_profile_err_cloud');
  }
}

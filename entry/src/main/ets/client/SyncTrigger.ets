import { common } from '@kit.AbilityKit';

type AutoSyncHandler = (context?: common.UIAbilityContext) => void;

let autoSyncHandler: AutoSyncHandler | undefined = undefined;

/** 由华为账号模块在启动时登记自动同步调度器，避免底层存储模块与账号模块产生循环依赖。 */
export function registerAutoSyncHandler(handler: AutoSyncHandler): void {
  autoSyncHandler = handler;
}

/** 本地可备份配置或规则发生变更后调度一次防抖云同步；未登录或未初始化时为空操作。 */
export function notifyBackupDataChanged(context?: common.UIAbilityContext): void {
  autoSyncHandler?.(context);
}

import { readOptionalText, writeProfileText } from './Store';
import {
  DEFAULT_SUBSCRIPTION_PREFS, normalizeSubscriptionPrefs, SUBSCRIPTION_PREFS_FILE, SubscriptionPrefs
} from './SubscriptionPrefsModel';

export { DEFAULT_SUBSCRIPTION_PREFS, normalizeSubscriptionPrefs, SUBSCRIPTION_PREFS_FILE } from './SubscriptionPrefsModel';
export type { SubscriptionPrefs } from './SubscriptionPrefsModel';

/** 读取订阅下载与默认自动更新偏好，供 UI 进程与 VPN 进程共用；缺失或损坏时回退安全默认值。 */
export async function readSubscriptionPrefs(filesDir: string): Promise<SubscriptionPrefs> {
  if (filesDir === '') {
    return { verifyTls: DEFAULT_SUBSCRIPTION_PREFS.verifyTls,
      autoUpdateMinutes: DEFAULT_SUBSCRIPTION_PREFS.autoUpdateMinutes };
  }
  try {
    const text = await readOptionalText(`${filesDir}/${SUBSCRIPTION_PREFS_FILE}`);
    if (text === undefined) {
      return { verifyTls: DEFAULT_SUBSCRIPTION_PREFS.verifyTls,
        autoUpdateMinutes: DEFAULT_SUBSCRIPTION_PREFS.autoUpdateMinutes };
    }
    const parsed = JSON.parse(text) as Partial<SubscriptionPrefs>;
    return normalizeSubscriptionPrefs(parsed);
  } catch (_error) {
    return { verifyTls: DEFAULT_SUBSCRIPTION_PREFS.verifyTls,
      autoUpdateMinutes: DEFAULT_SUBSCRIPTION_PREFS.autoUpdateMinutes };
  }
}

export async function writeSubscriptionPrefs(filesDir: string, prefs: SubscriptionPrefs): Promise<void> {
  if (filesDir === '') {
    return;
  }
  const normalized = normalizeSubscriptionPrefs(prefs);
  await writeProfileText(`${filesDir}/${SUBSCRIPTION_PREFS_FILE}`, JSON.stringify(normalized));
}

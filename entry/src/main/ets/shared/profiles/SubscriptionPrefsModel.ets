export interface SubscriptionPrefs {
  verifyTls: boolean;
  autoUpdateMinutes: number;
}

export const SUBSCRIPTION_PREFS_FILE = 'subscription-prefs.json';
const ALLOWED_AUTO_UPDATE_MINUTES: number[] = [0, 360, 720, 1440];

export const DEFAULT_SUBSCRIPTION_PREFS: SubscriptionPrefs = {
  verifyTls: true,
  autoUpdateMinutes: 1440
};

export function normalizeSubscriptionPrefs(raw?: Partial<SubscriptionPrefs>): SubscriptionPrefs {
  const verifyTls = raw?.verifyTls !== false;
  const minutes = raw?.autoUpdateMinutes;
  const autoUpdateMinutes = typeof minutes === 'number' && ALLOWED_AUTO_UPDATE_MINUTES.includes(minutes) ?
    minutes : DEFAULT_SUBSCRIPTION_PREFS.autoUpdateMinutes;
  return { verifyTls: verifyTls, autoUpdateMinutes: autoUpdateMinutes };
}

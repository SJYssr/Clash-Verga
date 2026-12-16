import { i18n } from '@kit.LocalizationKit';
import { ExitIp } from '../../client/ExitIp';
import { RoutedProbeFailure } from '../../client/ProbeProtocol';

export function exitRegion(result: ExitIp | undefined): string {
  if (result === undefined) { return ''; }
  if (result.countryCode !== '') {
    try {
      const locale = i18n.System.getSystemLocaleInstance().toString();
      const name = i18n.System.getDisplayCountry(result.countryCode, locale, true);
      if (name !== '') { return name; }
    } catch (_error) {
      // 语言服务不可用时仍展示本次查询返回的国家或地区。
    }
  }
  return result.country || result.countryCode;
}

export function exitFailureLabel(reason: RoutedProbeFailure | ''): ResourceStr {
  switch (reason) {
    case 'capacity': return $r('app.string.dash_probe_busy');
    case 'routeChanged': return $r('app.string.dash_probe_changed');
    case 'timeout': return $r('app.string.dash_probe_timeout');
    case 'transport': return $r('app.string.verge_exit_transport');
    case 'controller': return $r('app.string.verge_exit_controller');
    case 'invalidResponse': return $r('app.string.verge_exit_response');
    default: return $r('app.string.dash_exit_failed');
  }
}

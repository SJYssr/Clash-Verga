import * as fs from 'fs';
import * as path from 'path';
import { getNode, HvigorNode } from '@ohos/hvigor';
import { hapTasks, OhosHapContext, OhosPluginId } from '@ohos/hvigor-ohos-plugin';

// 内核版本只维护 core/go.mod 一处，构建期同步注入到 BuildProfile，供 UI 离线直连拉订阅时拼默认 User-Agent。
function readMihomoVersion(): string {
  const goModPath = path.resolve(__dirname, '../core/go.mod');
  const goMod = fs.readFileSync(goModPath, 'utf8');
  const match = /^\s*(?:require\s+)?github\.com\/metacubex\/mihomo\s+v?([0-9]+\.[0-9]+\.[0-9]+[^\s]*)/m.exec(goMod);
  if (match === null) {
    throw new Error(`未能在 ${goModPath} 中解析 mihomo 版本号`);
  }
  return match[1];
}

getNode(__filename).afterNodeEvaluate((node: HvigorNode) => {
  const abi = process.env.ABI ?? 'arm64-v8a';
  if (abi !== 'arm64-v8a' && abi !== 'x86_64') {
    throw new Error(`不支持的 ABI：${abi}（仅支持 arm64-v8a、x86_64）`);
  }
  const variant = process.env.VARIANT ?? 'default';
  if (variant !== 'default' && variant !== 'tablet-pc') {
    throw new Error(`不支持的 VARIANT：${variant}（仅支持 default、tablet-pc）`);
  }
  const hapContext = node.getContext(OhosPluginId.OHOS_HAP_PLUGIN) as OhosHapContext;
  const profile = hapContext.getBuildProfileOpt();
  const buildOption = profile.buildOption ?? {};
  buildOption.externalNativeOptions = {
    ...buildOption.externalNativeOptions,
    abiFilters: [abi]
  };
  // CMake 的 abiFilters 不过滤预编译库；打包时用 minimatch 排除非选中 ABI。
  const nativeLib = buildOption.nativeLib ?? {};
  nativeLib.filter = {
    ...nativeLib.filter,
    excludes: [...(nativeLib.filter?.excludes ?? []), `!${abi}/**`]
  };
  buildOption.nativeLib = nativeLib;
  const arkOptions = buildOption.arkOptions ?? {};
  arkOptions.buildProfileFields = {
    ...(arkOptions.buildProfileFields ?? {}),
    MIHOMO_VERSION: readMihomoVersion()
  };
  buildOption.arkOptions = arkOptions;
  profile.buildOption = buildOption;
  hapContext.setBuildProfileOpt(profile);

  // 平板与 PC 的后台策略取决于安装包是否包含 phone 声明（ADR-0046）。
  if (variant === 'tablet-pc') {
    const moduleJson = hapContext.getModuleJsonOpt();
    moduleJson.module.deviceTypes = ['tablet', '2in1'];
    hapContext.setModuleJsonOpt(moduleJson);
  }
});

export default {
  system: hapTasks, /* Built-in plugin of Hvigor. It cannot be modified. */
  plugins: []       /* Custom plugin to extend the functionality of Hvigor. */
}

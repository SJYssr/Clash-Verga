# ADR-0054 VPN 仅按包名排除应用自身

## 状态

已采纳。取代 [ADR-0045](0045-installed-app-picker-acl.md) 及 [ADR-0020](0020-vpn-network-settings.md)、[ADR-0046](0046-adaptive-background-keepalive-and-run-settings.md) 中有关用户应用名单和选择器权限的决定。

## 背景

手机用户需要在应用内直接查看完整的已安装应用列表。HarmonyOS 7 的 [getInstalledBundleList](https://developer.huawei.com/consumer/cn/doc/harmonyos-references/js-apis-bundlemanager/) 仅支持 PC 和二合一设备，且需要企业权限。内置应用目录无法反映设备实际安装情况，系统选择器也只能返回用户选中的条目。

## 决定

所有构建变体均移除名单编辑、应用目录和选择器。系统 VPN 的 `blockedApplications` 固定只包含本应用的包名，保留进程保护和内核出站套接字绑定。其他应用遵循系统路由及现有代理规则。

## 后果

旧名单在下次建立隧道时失效。读取旧网络设置、导出和恢复备份时只采用当前支持的网络字段，保留 MTU、IPv6、DNS、协议栈及路由。用户下次保存网络设置时会以当前格式覆盖旧偏好。

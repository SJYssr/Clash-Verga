# Clash Verga 使用指南

首次安装可参考[从源码安装](../README.md#从源码安装)。如果已有发布包，请按下面的步骤核验并签名。

## 安装发布包

安装需要 HarmonyOS 7（API 26）及以上的 ARM64 设备。电脑需安装带 HarmonyOS SDK API 26 的 DevEco Studio 或 Command Line Tools。`hdc` 位于安装目录下的 `sdk/default/openharmony/toolchains/`，macOS 的 DevEco Studio 从应用包的 `Contents/` 目录开始找。将 `hdc` 所在目录加入 `PATH`，也可在命令中填写其完整路径。[华为 HDC 文档](https://developer.huawei.com/consumer/cn/doc/harmonyos-Guides/hdc)

从同一个发布页下载 HAP 和 `SHA256SUMS`，保留下载时的文件名。在 Linux 上可在下载目录运行 `sha256sum -c SHA256SUMS --ignore-missing`，确认下载的 HAP 显示 `OK`。其他平台可计算 HAP 的 SHA-256，并与校验文件中同名条目的值核对。[GitHub Releases](https://github.com/SJYssr/Clash-Verga/releases)

### 安装已签名 HAP

Release 仅提供未签名包，按下一节完成签名后即可通过 `hdc` 安装。

1. 在设备上开启开发者模式和 USB 调试，用数据线连接电脑并同意调试授权。运行 `hdc list targets` 确认设备已连接。
2. 在电脑的下载目录运行 `hdc install -r "Clash-verga-<版本>-signed.hap"`，将文件名替换为签名后的输出路径。

如果已解压同版本源码，也可将签名包保存为 `dist/Clash-verga-<版本>-release-signed.hap`（平板/PC 专用包为 `dist/Clash-verga-<版本>-release-tablet-pc-signed.hap`），在项目根目录运行 `make install MODE=release`（或附加 `VARIANT=tablet-pc`）。

### 给未签名 HAP 签名

校验 `Clash-verga-<版本>-unsigned.hap`（平板或 PC 推荐下载不含 `phone` 声明与受限 ACL 的 `Clash-verga-<版本>-tablet-pc-unsigned.hap`）后，准备调试密钥库（`.p12`）、签名证书（`.cer`）和调试 Profile（`.p7b`）。Profile 需匹配包名 `io.verge.harmony.client` 与签名证书，并包含目标设备的 UDID。请按安装包实际声明的权限配置 Profile。[华为调试 Profile 指南](https://developer.huawei.com/consumer/cn/doc/App/agc-help-debug-profile-0000002248181278/)

`hap-sign-tool.jar` 位于 `hdc` 同目录下的 `lib/` 中。将示例路径、版本和密钥别名换成实际值，在终端执行并按提示输入密码。[华为命令行签名指南](https://developer.huawei.com/consumer/cn/doc/HarmonyOS-Guides/ide-hmos-command-line-building-app/)

```sh
java -jar "/path/to/hap-sign-tool.jar" sign-app \
  -mode localSign -signAlg SHA256withECDSA -compatibleVersion 26 -pwdInputMode 1 \
  -keystoreFile "/path/to/debug.p12" -keyAlias "debugKey" \
  -appCertFile "/path/to/debug.cer" -profileFile "/path/to/debug.p7b" \
  -inFile "/path/to/Clash-verga-<版本>-unsigned.hap" \
  -outFile "Clash-verga-<版本>-signed.hap"
```

用 `hdc install -r "Clash-verga-<版本>-signed.hap"` 安装签名输出的 HAP。

如果账号无法为原包名申请调试 Profile，在源码的 `AppScope/app.json5` 中把 `bundleName` 改成自己的包名，再用 DevEco Studio 自动签名并构建。[从源码安装](../README.md#从源码安装)

## 连接与断开

在「订阅」选中一份配置，到「代理」选择节点。在首页选好出站模式后点猫头图标，按提示允许创建 VPN。图标周围的小球持续转动表示已连接。

首页左上角显示节点延迟。连接或切换节点后会刷新出口信息，断开时会查询当前网络的直连出口。首次打开且还未连接时不会主动查询直连地址。手动点出口信息可重新查询。

## 服务状态

点首页的「服务状态」就能开关服务、拖动排序，或点某一项重新检测。前 4 个已启用的服务会显示在首页。

点右上角「＋」，输入网站链接，可选填名称。只填域名时默认使用 HTTPS，名称留空时显示网站域名。保存后，新服务默认启用并排在第一位。连接后会自动获取网站图标，未获取到时显示地球图标。

点服务右侧的垃圾桶并确认，即可删除该服务，包括默认服务。删空后仍可从首页进入「服务状态」，点「＋」重新添加。

连接 VPN 后，应用会按当前分流规则检测网站。请使用适合反复访问的公开网址，避免填写带有密码或访问令牌的链接。断开时服务显示「未检测」，不会向自定义网站发起直连检测。

## 配置与订阅

- 在「订阅」点右上角「＋」打开「添加」。可选择「从链接导入」「文件」「扫码导入」或「从相册识码」。批量导入的节点分享链接会合成一份配置。
- 选择「新建自定义配置」可从空白组装，也可通过「导入配置结构」打开已有 YAML。自定义配置可编辑代理组、成员、拨号链和规则。
- 网页可以用 `clash://install-config?url=<经过 URL 编码的订阅地址>` 打开导入表单。`clashmeta` 和 `flclash` 协议也受支持，确认保存后开始下载。订阅卡片的「更多 → 订阅二维码」可展示订阅地址供扫码分享。
- 导入 age 加密订阅时，在单条链接表单填写 age 私钥。解密需要内核就绪，可先在「代理」点「启动内核」。手动或自动更新会使用已保存的私钥，可从配置编辑页更换。
- 添加和更新订阅时，转发已启动就按当前出站规则下载，暂停或未启动时通过系统网络直连。
- 当前订阅更新后，内核在线时会尝试热切换。切换沿用已建立的 VPN 隧道，部分旧连接可能需要重建。应用失败时保留原运行配置并显示错误。
- 内核就绪后可在「代理」选择节点，也可在连接 VPN 前对单个节点或整组执行延迟测试。普通断开会保留内核、节点选择和测试结果。
- 对于 `type: tailscale` 的节点，可在配置中提供 `auth-key`，也可在「代理」长按节点，点「登录 Tailscale」并在浏览器中授权。若 tailnet 要求管理员批准设备，批准后即可使用。在 `dns.nameserver-policy` 中用 `ts://节点名` 解析 tailnet 域名，用节点的 `exit-node` 指定已获批准的出口节点。

## 资源与诊断

- 在「设置 → 内核与资源」管理 MMDB、ASN、GEOIP 和 GEOSITE。HAP 内置 MMDB 和 GEOSITE。离线可查看文件和保存设置，连接后可按项或全部下载。自动更新默认开启，间隔 24 小时。编辑页的「恢复默认」只修改草稿，保存后的地址在下次更新时使用。离开页面后下载会继续。
- 同一页面还可查看正在运行的代理集合和规则集合。连接 VPN 后可手动更新远程 Provider。内核就绪后可为支持本地替换的项目选择文件。
- 在「设置 → 连接」查看活跃连接和最近请求，可搜索、筛选、分组或关闭活跃连接。「设置 → DNS 查询」可查看查询、缓存命中和上游结果。采集通道保持连接时，离开页面或退到后台后仍会记录活动。列表在前台可见时更新，记录只保存在内存，热切换会清除旧记录。清理 DNS 缓存会保留诊断记录和 Fake-IP 映射。
- 在「设置 → 内核与资源」打开「记录日志」，选择需要的内核日志等级。进入「设置 → 日志」后，新记录显示在顶部。翻看旧记录或点「暂停」会保留阅读位置，点「继续」或新增条数可回到最新。搜索支持中文摘要和脱敏正文。
- 点一条日志可查看毫秒时间和完整脱敏正文，也可复制这一条。右上角导出当前保留的全部实时记录，包含被搜索或等级筛选隐藏的记录。离开日志页后界面停止订阅。

## 进阶配置

- 在「设置 → 扩展 → 脚本」新建或导入 JavaScript，再从订阅或普通本地配置的「更多 → 覆写」选中脚本。`main(config)` 接收配置对象，返回结果会继续应用附加规则。结构化自定义配置在编辑器里管理自身的规则。
- 在「订阅 → 更多 → 覆写 → 配置附加规则」管理单份配置的规则、选择 MATCH 目标和停用指定全局规则。添加规则时可选用或新建命名出口，再到配置的「命名出口」为它指定节点或代理组。当前配置可在覆写页立即应用，退出该页时也会应用已保存的更改。
- 在「设置 → DNS」逐项覆写上游策略、Fallback 筛选、Fake-IP 和缓存设置。移除覆写项并保存后恢复配置值。在「设置 → 访问控制」打开开关，选择「白名单」（只有选中的应用走代理）或「黑名单」（选中的应用不走代理），从内置目录勾选，或点「添加应用」从已安装应用选择（仅含该权限的通用包支持）、输入包名，保存并重连后生效。在「设置 → 后台保活」可开启适合设备的保活方式，按提示完成对应授权。
- 在「设置 → 测速与订阅」设置测速链接、超时时间和切换节点后的连接清理方式。「设置 → DNS」中的「追加系统 DNS」默认关闭。开启后，内核会保留已有上游，并追加当前默认网络的 DNS。

### 自定义资源

打开「设置 → 扩展」，选择要管理的资源。

- 在「代理」维护本地节点库，支持协议表单和批量编辑分享链接。
- 在「规则集」新建规则集，或从文件和 URL 导入 YAML、Text、MRS。保存后在「附加规则」选择 `RULE-SET`、规则集和出站策略。远程规则集可手动同步。
- 在「筛选」管理正则预设。编辑配置内容时点「插入筛选」，选中代理组或代理集合，再选包含或排除匹配项，最后保存配置。
- 在「图标集」从文件或 URL 导入图标集 JSON。编辑配置文件时点「选择图标」，可给代理组选图标、输入图标 URL 或移除图标。

## 外观与备份

Clash Verga 使用统一的紫色配色，底部导航栏的沉浸光感强度跟随系统设置。

在「设置 → 备份与恢复」导出本地 ZIP，或绑定 WebDAV 后手动上传与恢复。恢复时可选「仅配置及资源」或「全部数据」，并选择合并或覆盖。ZIP 未加密，请按敏感文件保存。

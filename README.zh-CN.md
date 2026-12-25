<p align="center">
  <img src="entry/src/main/resources/base/media/startIcon.png" width="88" height="88" alt="Clash Verga">
</p>

<h1 align="center">Clash Verga</h1>

<p align="center">
  <strong>HarmonyOS 7 原生代理客户端 · Mihomo 内核 · GPL-3.0 开源网络工具</strong>
</p>

<p align="center">
  <a href="#重要声明">重要声明</a> ·
  <a href="#核心功能">核心功能</a> ·
  <a href="#界面预览">界面预览</a> ·
  <a href="#快速上手教程">快速上手</a> ·
  <a href="#从源码安装">从源码安装</a> ·
  <a href="#常见问题排查">常见问题</a>
</p>

---

## 重要声明

> [!IMPORTANT]
> **开源工具与免责声明**
>
> Clash Verga 是基于 [GNU GPL-3.0](LICENSE) 协议发布的**开源网络工具**，仅提供本地网络代理配置、规则分流与诊断能力。
>
> - 本项目及开发者**不提供、不内置、不推荐任何代理服务器、节点或订阅服务**，亦不对任何第三方配置或订阅内容承担责任。
> - 请在使用过程中**严格遵守所在地法律法规**，仅用于合法合规的网络调试与学习用途；因使用本软件产生的一切后果与相关责任均由**使用者自行承担**。

---

## 简介

**Clash Verga** 是一款专为 **HarmonyOS 7（API 26+）** 打造的原生代理客户端，界面采用 ArkTS / ArkUI 编写，底层集成交叉编译的 **Mihomo** 内核并通过系统 VPN 能力转发流量。

应用采用 **UI 与 VPN 进程隔离架构**——界面进程不加载内核动态库，冷启动轻量迅速；代理核心运行于独立的 VPN 扩展进程中，配合常驻实况窗展示实时上传与下载网速，兼顾流畅度、低功耗与长连接稳定性。

## 核心功能

| 能力模块 | 说明 |
| --- | --- |
| **首页仪表盘** | 一键连接/断开系统 VPN、切换出站模式、查看当前配置与节点延迟、实时吞吐趋势、出口地址与服务可用性探测，支持自定义卡片布局。 |
| **代理与测速** | 策略组折叠/展开浏览、单节点与整组延迟测试、搜索筛选、节点速选抽屉；每份配置独立记忆上次的节点选择。 |
| **订阅与配置管理** | 支持订阅链接、本地 YAML、摄像头扫码/相册识码、批量链接、外部 `clash://install-config` 协议、age 加密订阅与可视化自定义配置编排；支持一键切换启用与自定义默认自动更新频率。 |
| **分流与扩展能力** | 支持附加规则、规则测试、规则集、本地节点库、代理过滤器、JavaScript 覆写脚本、DNS 覆写与自定义 Hosts、通用入站端口及局域网代理共享。 |
| **实时诊断与统计** | 内置活跃连接、最近请求、DNS 查询、内核日志与运行事件排查，以及今天 / 7 天 / 30 天分时与出口流量统计。 |
| **后台保活与云备份** | 系统实况窗常驻保活并显示**实时上传/下载网速**；支持华为账号登录与华为云空间端云备份同步，同时提供本地 ZIP 文件导出与恢复。 |

---

## 宣传片

https://github.com/user-attachments/assets/2c1b2803-95e2-49b2-824e-a001f7e54762

<p align="center">
  36 秒 · 60 fps　｜　下载原片：
  <a href="https://github.com/SJYssr/Clash-Verga/releases/download/media-v2/Clash-Verga-V2-4K.mp4">4K 横屏</a> ·
  <a href="https://github.com/SJYssr/Clash-Verga/releases/download/media-v2/Clash-Verga-V2-Vertical.mp4">1080p 竖屏</a>
</p>

## 界面预览

<p align="center">
  <img src="docs/assets/figma-home.png" width="32%" alt="首页 · 已连接，显示节点延迟、实时流量和服务状态">
  <img src="docs/assets/figma-proxy.png" width="32%" alt="代理 · 当前节点和各策略组的选择">
  <img src="docs/assets/figma-subscriptions.png" width="32%" alt="订阅 · 用量、到期日和多种导入方式">
</p>

<p align="center">
  <img src="docs/assets/figma-home-dark.png" width="32%" alt="深色首页 · 连接动效与底部导航栏">
  <img src="docs/assets/figma-traffic.png" width="32%" alt="流量统计 · 分时用量及各出口的流量分布">
  <img src="docs/assets/figma-settings.png" width="32%" alt="设置 · 账号同步、活跃连接、后台保活和备份与恢复">
</p>

<p align="center"><sub>说明：以上为 Figma 界面原稿，宣传片与设计稿中展示的节点、延迟和流量均为演示数据。</sub></p>

---

## 快速上手教程

> [!NOTE]
> 请先完成[安装](#从源码安装)，并提前准备好**您自己合法拥有的** Mihomo 兼容 YAML 配置文件或订阅链接（本软件不提供任何代理服务器或订阅服务）。

### 第 1 步：首次启动与权限说明

首次打开 Clash Verga 时，系统会依次引导可选的华为账号登录与权限确认，您可以按需授权或跳过：

- **华为账号（可选）**：用于将本地订阅、附加规则与设置通过华为云空间加密同步，未登录不影响本地全部代理功能。
- **通知权限（推荐开启）**：用于连接 VPN 后在通知栏与实况窗维持后台保活，并实时展示当前上传与下载网速。
- **相机权限（按需申请）**：仅在使用「扫码导入订阅」时调用，首次跳过也可在点击扫码时再授权。

### 第 2 步：导入配置

切换到顶部/底部的 **「订阅」** 页，点击右上角 **＋** 或页面底部的快捷导入按钮，任选其一：

1. **从链接导入**：粘贴订阅链接（或 `clash://install-config?url=...` 链接），可选填写配置名称与 age 解密私钥；也支持切换为「批量导入」一次添加多条链接。
2. **本地文件导入**：从设备文件管理中选取已有的 `.yaml` / `.yml` 配置文件。
3. **扫码 / 相册识码**：扫描订阅二维码或节点分享链接二维码。
4. **新建自定义配置**：从空白或已有结构可视化编排代理组、本地节点与分流规则。

导入完成后，在「其他配置」列表中点击条目右侧的 **↑** 箭头即可一键切换启用；点击「正在使用」卡片可进入配置详情查看用量、编辑链接、覆写脚本或预览运行态配置。

### 第 3 步：选择节点与出站模式

1. 进入 **「代理」** 页展开策略组并点选节点，也可在 **「首页」** 点击顶部节点名快速切换。
2. 在首页选择合适的出站模式：

| 出站模式 | 流量转发方式 | 适用场景 |
| --- | --- | --- |
| **规则** | 按当前配置中的分流规则（含附加规则、规则集）自动决定直连或走代理 | 日常使用（推荐），国内外流量自动分流 |
| **全局** | 所有流量统一走 `GLOBAL` 策略组选定的出口 | 临时测试单一节点，或全流量统一出口 |
| **直连** | 流量不经过代理节点，直接由本机网络发出（系统 VPN 保持连接） | 对比代理与直连的网络访问效果 |

> [!TIP]
> 切换到 **「直连」** 仅改变分流路径，不会停止系统 VPN。如需彻底关闭 VPN 隧道，请在首页点击中央连接按钮断开。

### 第 4 步：连接 VPN 与日常使用

1. 在首页点击中央猫头图标，首次连接时按系统弹窗允许创建 VPN。
2. 状态变为 **「已连接」** 后，通知栏实况窗会常驻显示当前实时上传/下载网速（`↑ X/s  ↓ Y/s`）。
3. 点击首页延迟数字可立即测速；点击 **「出口信息」** 或 **「服务状态」** 可手动刷新检测。
4. 更多进阶功能（发布包命令行签名、Tailscale 节点授权、JS 覆写脚本、Geo 数据库管理、自定义服务探测等）请查阅完整指南：[docs/usage.md](docs/usage.md)。

---

## 从源码安装

以下步骤适用于 **HarmonyOS 7（API 26）ARM64 真机**。若您已获得未签名发布包（`.hap`），可直接参考 [docs/usage.md](docs/usage.md#安装发布包) 完成校验与签名安装。

### 环境准备

| 依赖项 | 版本 / 要求 | 说明 |
| --- | --- | --- |
| **目标设备** | HarmonyOS 7（API 26+），`arm64-v8a` | 需开启开发者模式与 USB 调试 |
| **开发工具** | DevEco Studio + HarmonyOS SDK `26.0.0`（含 Native/NDK） | 若未装在默认路径，构建前需导出 `DEVECO_HOME` |
| **Go 工具链** | 见 [`.go-version`](.go-version) | 用于编译 Mihomo 原生内核 `libclash.so` |
| **基础工具** | Git、Bash、Make、Python 3、Node.js / npm、OHPM、Hvigor | macOS / Linux 宿主机环境 |

### 1. 克隆仓库并构建 Geo 数据与内核

```sh
git clone https://github.com/SJYssr/Clash-Verga.git
cd Clash-Verga
make geodata
make core
```

- `make geodata`：下载并按 [`geodata.lock`](geodata.lock) 校验内置地理数据库（MMDB / GeoSite）。
- `make core`：准备打补丁的 Go 工具链并交叉编译 `libclash.so` 到工程原生库目录。首次构建需要联网。

### 2. 配置设备签名

1. 使用 **DevEco Studio** 打开仓库根目录。
2. 用数据线连接已开启开发者模式和 USB 调试的手机并信任该电脑。
3. 打开 **File → Project Structure → Signing Configs**，为当前设备配置 **调试（Debug）自动签名**。
   - 若账号无法为仓库默认包名申请 Profile，可在 [`AppScope/app.json5`](AppScope/app.json5) 中将 `bundleName` 修改为您自己的包名后再生成签名。
   - 证书与加密密码仅保存在本机 `build-profile.json5` 中，切勿提交到公开仓库。

### 3. 打包并安装到真机

```sh
# 打包 Debug 安装包并直接安装启动（日常真机测试推荐）
make hap MODE=debug
make run MODE=debug

# 或打包正式 Release 产物（输出到 dist/，用于发布归档）
make hap MODE=release
```

`make hap` 会自动安装前端依赖、构建脚本编辑器并将签名/未签名 `.hap` 输出到 `dist/` 目录；`make run` 会通过 `hdc` 安装并启动应用。

> [!WARNING]
> HarmonyOS 禁止通过 USB `hdc install` 侧载使用 **Release 发布 Profile** 签名的安装包（会报错 `9568322`）。真机调试安装请确保当前签名配置为 **Debug Profile**。

---

## 常见问题排查

| 常见问题 | 排查与解决步骤 |
| --- | --- |
| **导入后找不到节点 / 订阅更新失败** | 在「订阅」确认配置已选中；若订阅服务器使用自签名证书，可在 **设置 → 测速与订阅** 中关闭「验证订阅 TLS 证书」后重试，或核对 User-Agent 设置。 |
| **已连接但网页打不开** | 打开 **设置 → 连接 / 请求 / DNS 查询** 检查连接命中和解析结果；需要内核原始详情时，在 **设置 → 内核与资源** 开启「记录日志」后前往「日志」页查看。 |
| **同一节点在不同网站分流不一致** | 打开 **设置 → 规则测试** 输入目标域名或 IP，确认实际命中的规则与最终出站策略。 |
| **锁屏或切后台后连接断开** | 打开 **设置 → 后台保活** 开启开关，并在手机系统设置中确保允许 Clash Verga 发送通知与实况窗显示。 |
| **云空间同步显示待上传或失败** | 前往 **设置 → 备份与恢复** 检查华为云空间同步开关、网络与剩余空间；恢复策略默认为「合并」，选择「替换」前请确认会清理本地不在云端中的旧配置。 |
| **USB 安装报错 `9568322`** | 说明安装包未签名或使用了 Release Profile 签名；请切回包含本机设备 UDID 的 Debug 签名配置后重新执行 `make hap MODE=debug && make run MODE=debug`。 |

---

## 隐私与问题反馈

- **出口检测说明**：首页出口检测会访问第三方 IP 查询服务；断开代理后的直连检测会向查询服务暴露当前公网 IP。刚启动且未连接时，应用不会主动发起直连查询。
- **脱敏提醒**：分享截图或前往 [GitHub Issues](https://github.com/SJYssr/Clash-Verga/issues) 提交反馈前，请务必遮盖订阅链接、节点地址/凭据、访问记录与公网 IP；导出诊断包时请选择默认「脱敏导出」。
- **反馈建议附带**：应用版本、HarmonyOS 系统版本、当前出站模式、以及可稳定复现的操作步骤。

---

## 开源协议与致谢

- 本项目基于 **[GNU General Public License v3.0](LICENSE)** 开源，使用、修改或再分发请严格遵守 GPL-3.0 协议条款。
- 核心代理能力由 [MetaCubeX / mihomo](https://github.com/MetaCubeX/mihomo) 驱动，界面设计与交互灵感致敬 [Clash Verge Rev](https://github.com/clash-verge-rev/clash-verge-rev) 等开源社区项目。
- 再次声明：**Clash Verga 仅为开源网络工具，不提供任何代理服务器或订阅服务，请合法合规使用，一切相关责任由使用者自行承担。**

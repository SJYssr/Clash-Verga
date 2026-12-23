<p align="center">
  <img src="entry/src/main/resources/base/media/startIcon.png" width="84" height="84" alt="Clash Verga">
</p>

<h1 align="center">Clash Verga</h1>

<p align="center">
  HarmonyOS 7 原生代理客户端 · Mihomo 内核 · 社区版
</p>

<p align="center">
  <a href="#从源码安装">从源码安装</a> ·
  <a href="#首次连接">首次连接</a> ·
  <a href="#figma-界面原稿">界面原稿</a> ·
  <a href="#选择出站模式">出站模式</a> ·
  <a href="#排查连接问题">排查连接问题</a>
</p>

Clash Verga 通过 HarmonyOS 系统 VPN 转发流量。你可以在首页切换节点、查看实时速率和出口地址，也可以在「代理」页为不同策略组选择节点。每份配置都会记住上次的节点选择。

## 宣传片

https://github.com/user-attachments/assets/2c1b2803-95e2-49b2-824e-a001f7e54762

<p align="center">
  36 秒 · 60 fps　｜　下载原片　
  <a href="https://github.com/SJYssr/Clash-Verga/releases/download/media-v2/Clash-Verga-V2-4K.mp4">4K 横屏</a> ·
  <a href="https://github.com/SJYssr/Clash-Verga/releases/download/media-v2/Clash-Verga-V2-Vertical.mp4">1080p 竖屏</a>
</p>

## Figma 界面原稿

<p align="center">
  <img src="docs/assets/figma-home.png" width="32%" alt="首页 · 已连接，显示节点延迟、实时流量和服务状态">
  <img src="docs/assets/figma-proxy.png" width="32%" alt="代理 · 当前节点和各策略组的选择">
  <img src="docs/assets/figma-subscriptions.png" width="32%" alt="订阅 · 用量、到期日和三种导入方式">
</p>

<p align="center">
  <img src="docs/assets/figma-home-dark.png" width="32%" alt="深色首页 · 连接动效与紫色导航栏">
  <img src="docs/assets/figma-traffic.png" width="32%" alt="流量统计 · 分时用量及各出口的流量分布">
  <img src="docs/assets/figma-settings.png" width="32%" alt="设置 · 活跃连接、后台保活和备份与恢复">
</p>

<p align="center"><sub>宣传片与设计稿中的节点、延迟和流量均为演示数据。</sub></p>

## 首次连接

应用不提供节点或订阅。请先[从源码安装](#从源码安装)，并准备自己的订阅链接或兼容 Mihomo 的 YAML 配置文件。

1. 打开「订阅」，点右上角的 **＋**，粘贴订阅链接或从本地选择 YAML 文件。支持扫码的设备也可以识别二维码。
2. 选中要使用的配置，进入「代理」页选择节点。回到首页后，点顶部的节点名也能打开节点列表。
3. 在首页选择「规则」，点中央的猫头图标。首次连接时，按系统提示允许创建 VPN。
4. 看到「已连接」后，图标周围的小球会持续转动。点延迟数字可以重新测速。再次点猫头图标即可断开。

首页会在连接或切换节点后刷新出口信息。断开后，首页会自动查询当前网络的直连出口。刚打开应用且尚未连接时，不会主动查询直连地址。

## 选择出站模式

| 模式 | 流量怎么走 | 适合什么时候用 |
| --- | --- | --- |
| 规则 | 按当前配置中的规则选择直连或代理 | 日常使用，按域名、地址等条件分流 |
| 全局 | 使用全局策略组中选定的出站方式 | 临时验证某个节点，或统一切换出口 |
| 直连 | 不经过代理节点，系统 VPN 可以保持连接 | 对照当前网络与代理的访问结果 |

若要完全停止 VPN，请在首页断开连接。切到「直连」只会改变流量路径。

## 从源码安装

以下步骤适用于 **HarmonyOS 7（API 26）ARM64 真机**。在电脑上准备 DevEco Studio 和 HarmonyOS 26.0.0 SDK（含 Native 工具链），以及 Git、Bash、Make、Python 3 和 Go。Go 版本以 [`.go-version`](.go-version) 为准。构建还会用到 Node.js、npm、OHPM 和 Hvigor。

### 1. 获取代码并准备内核

```sh
git clone https://github.com/SJYssr/Clash-Verga.git
cd Clash-Verga
make geodata
make core
```

首次构建需要联网。`make geodata` 下载并校验地理数据库，`make core` 准备项目专用的 Go 工具链并编译原生库。若 DevEco Studio 位于自定义目录，请先设置 `DEVECO_HOME`。

### 2. 为设备签名

在 DevEco Studio 打开仓库根目录。连接已开启开发者模式和 USB 调试的手机，在 **File → Project Structure → Signing Configs** 中为当前设备配置自动签名。证书和签名密码只保存在本机。

### 3. 打包并运行

```sh
make hap
make run
```

`make hap` 会安装工程依赖、构建脚本编辑器，并将应用包写入 `dist/`。`make run` 安装并启动已生成的签名包。若目录中只有 `-unsigned.hap`，请完成签名配置后重新运行这两条命令。

## 排查连接问题

| 遇到的情况 | 可以先检查 |
| --- | --- |
| 导入后找不到节点 | 在「订阅」确认当前配置已选中，检查订阅能否更新、配置是否包含可用节点。 |
| 同一个节点在不同网站表现不同 | 在「设置」的「规则测试」中输入目标地址，查看命中的规则和出站策略。 |
| 已连接但网页打不开 | 在「设置」的「记录」分组查看连接和 DNS 查询。需要更详细的信息时，在「内核与资源」开启「记录日志」。 |
| 锁屏后连接不稳定 | 打开「设置 → 后台保活」，并在手机系统设置中允许 Clash Verga 发送通知。 |

## 隐私与反馈

出口检测会请求第三方 IP 查询服务。断开代理后，这些服务可以看到当前网络的公网地址。分享截图或[提交问题](https://github.com/SJYssr/Clash-Verga/issues)前，请遮盖订阅链接、节点信息、访问记录和 IP 地址。

反馈时请附上应用版本、HarmonyOS 版本、出站模式和可复现的操作步骤。

## 许可证

项目采用 [GNU GPL v3](LICENSE)。

# 安全策略

## 支持的版本

安全修复面向 Clash Verga 的当前维护版本。反馈时请注明[发布版本](https://github.com/SJYssr/Clash-Verga/releases)或构建所用的提交号。

## 报告漏洞

请通过仓库维护者提供的私密渠道报告漏洞。如果仓库已启用 [GitHub 私密漏洞报告](https://github.com/SJYssr/Clash-Verga/security/advisories/new)，可直接使用该入口。请勿在公开的 issue 或 PR 中披露漏洞细节。报告请包括以下信息。

- 受影响的版本和设备
- 复现步骤
- 可能造成的影响，比如流量绕过代理、DNS 泄露、本机 controller 被其他应用访问

不要附上你自己的订阅链接、节点地址或 secret。

维护者会尽快回复，修复发版后公开致谢（如果你愿意）。

## 范围

- Clash Verga 维护的代码：ArkTS 界面、VPN 扩展、NAPI 桥、`core/` 下的 Go 封装、构建与发版流程。
- mihomo、sing-tun、gVisor 等上游项目本身的漏洞，请报告给对应项目；如果 Clash Verga 的集成方式受到影响，也欢迎告诉我们。

# Claude Safe Launcher (Claude 安全环境前置自检启动器)

一个专为 Windows 打造的 **Fail-Closed（一票否决制）Claude 安全环境前置检测与启动器**（含现代深色 WPF 桌面 GUI 与 CLI 脚本）。

在启动 Claude Desktop、独立隔离版 Chrome 或 Claude Code CLI 之前，强制校验代理内核、TUN 接管、IPv6 泄漏防护、全链路 Fake-IP 与多域名出口 IP 一致性、系统时区/语言对齐以及历史被封账号残留——**任何一项异常即锁定禁止启动**，防止误用直连 IP、国内系统环境或旧账号残余导致风控。

---

## 核心特性

- **17 项前置门禁（一票否决）**：
  1. **代理内核与 TUN 网卡**：检测 `verge-mihomo` / `mihomo` / `clash` / `sing-box` 进程及指定 TUN 网卡状态为 `Up`；确认系统代理关闭（`ProxyEnable=0`）且非 TUN 网卡 IPv4 `Forwarding` 为 `Disabled`（避免 TUN 路由回环）。
  2. **IPv6 泄漏防护**：确保活跃物理网卡禁用 `ms_tcpip6`，本机不存在 `2xxx`/`3xxx` 公网 IPv6 地址。
  3. **DNS 与全链路出口一致性**：
     - 检测 `claude.ai`、`api.anthropic.com`、`sentry.io`、`statsigapi.net`、`stripe.com`、`hcaptcha.com`、`challenges.cloudflare.com`、`clientservices.googleapis.com` 均命中 Fake-IP（`198.18.*`）且零 AAAA 记录；
     - 实测 `claude.ai/cdn-cgi/trace`、`challenges.cloudflare.com/cdn-cgi/trace` 与 `api.ipify.org` 出口 IP 完全匹配期望的住宅出口 IP 及地区代码；
     - 实测 `clientservices.googleapis.com/chrome-variations/seed` 返回期望的 `X-Country`（如 `us`），防止 Chrome Finch Variations 被标记为其他地区。
  4. **系统本地化对齐**：核验 Windows 时区、国家/地区（`GeoId`）及用户首选语言首位（如 `en-US`）。
  5. **历史残留扫描**：核验 Desktop `config.json` 语言配置、隔离 Chrome `Local State` 的 `variations_country`，并扫描 `.claude.json`、`settings.json` 与桌面端 `Local Storage` 是否残留自定义黑名单账号 UUID 或 `zh-Hans`。
- **独立无黑框桌面 GUI（WPF）**：基于 Windows 原生 PresentationFramework 构建深色卡片界面，异步后台检测不卡顿，提供「重新检测」与「复制禁用物理网卡 IPv6 管理员命令」按钮。
- **开箱即用 Chrome 隔离初始化**：`Install-Shortcuts.ps1` 可一键初始化独立的 `--user-data-dir` Chrome 环境（强制 `en-US`、禁用 WebRTC 非代理 UDP `disable_non_proxied_udp`、禁用地理定位与内置 DoH），与日常 Chrome 彻底物理隔离。

---

## 快速开始

1. 克隆或下载本仓库后，复制 `launcher-config.example.json` 为 `launcher-config.json`：
   ```powershell
   Copy-Item launcher-config.example.json launcher-config.json
   ```
2. 编辑 `launcher-config.json`，按你的实际环境修改以下核心字段：
   - `expectedExitIp`：期望出口 IP（支持单字符串 `"203.0.113.10"` 或数组 `["203.0.113.10", "203.0.113.11"]`）
   - `expectedCountry`：期望国家代码（如 `"US"`）
   - `expectedTimezone`：匹配节点时区的 Windows 时区 ID（如 `"Central Standard Time"`）
   - `tunName`：你的 Clash/sing-box TUN 虚拟网卡名（如 `"Meta"` 或 `"SakuraiTunnel"`）
   - `bannedAccountIds`：可选，填入需要严防残留的旧账号 UUID 列表
3. （可选）运行初始化脚本生成桌面快捷方式并自动创建独立隔离的 Chrome 数据目录：
   ```powershell
   powershell -NoProfile -ExecutionPolicy Bypass -File .\Install-Shortcuts.ps1
   ```
4. 双击桌面的 **Claude 安全启动器** 快捷方式（或直接运行 `Run-GUI.vbs` / `仅检测环境.cmd`）即可使用。

---

## 文件说明

| 文件 | 说明 |
| :--- | :--- |
| `ClaudeLauncher-GUI.ps1` | WPF 深色桌面图形启动器（支持 `-SelfTest` 参数命令行自检） |
| `Launch-Claude.ps1` | 命令行门禁启动器（支持 `-Target Menu\|Desktop\|Chrome\|Cli` 与 `-CheckOnly`） |
| `Run-GUI.vbs` | 无命令行黑框静默拉起 `ClaudeLauncher-GUI.ps1` |
| `Install-Shortcuts.ps1` | 一键创建桌面快捷方式并初始化隔离版 Chrome 目录 |
| `launcher-config.example.json` | 配置文件示例模板（真实的 `launcher-config.json` 已被 `.gitignore` 忽略） |
| `启动-*.cmd` / `仅检测环境.cmd` | 对应不同客户端与纯检测模式的便捷批处理入口 |

---

## 注意事项

- 本工具仅作**本地代理与系统环境一致性前置检查**，不提供任何代理节点或账号服务。
- 请勿将个人真实 `launcher-config.json` 提交到公开仓库。
- Windows PowerShell 5.1 下 `.ps1` 脚本均采用 **UTF-8 with BOM** 编码保存以确保中文界面正常渲染。

## License

[MIT](LICENSE)

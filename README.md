# Claude Safe Launcher v2.0 (Claude 安全环境工具箱)

一个专为 Windows 打造的 **Fail-Closed（一票否决制）Claude 安全环境检测、IP 深度体检与一键配置工具箱**（含三标签页现代深色 WPF 桌面 GUI 与 CLI 脚本）。

---

## 三大核心模块

### 1. 安全门禁与启动（17 项一票否决）
在启动 Claude Desktop、独立隔离版 Chrome 或 Claude Code CLI 之前，强制校验以下全部条件，**任意一项异常即锁定禁止启动**：
- **代理与 TUN**：检测 `verge-mihomo` / `mihomo` / `clash` / `sing-box` 内核进程、TUN 虚拟网卡 `Up`、系统代理关闭（`ProxyEnable=0`）、非 TUN 网卡 IPv4 `Forwarding` 为 `Disabled`。
- **IPv6 防泄漏**：活跃物理网卡禁用 `ms_tcpip6`，本机无 `2xxx`/`3xxx` 公网 IPv6 地址。
- **DNS 与全链路出口一致性**：
  - 核心及伴随域名（`claude.ai`、`api.anthropic.com`、`sentry.io`、`statsigapi.net`、`stripe.com`、`hcaptcha.com`、`challenges.cloudflare.com`、`clientservices.googleapis.com`）均命中 Fake-IP（`198.18.*`）且零 AAAA 记录；
  - `claude.ai/cdn-cgi/trace`、`challenges.cloudflare.com/cdn-cgi/trace` 与 `api.ipify.org` 出口 IP 完全匹配期望出口 IP 及地区代码；
  - `clientservices.googleapis.com/chrome-variations/seed` 返回期望的 `X-Country`（如 `us`）。
- **系统本地化与残留扫描**：校验 Windows 时区、国家/地区（`GeoId`）、首选语言首位（如 `en-US`）、Desktop `locale`、隔离 Chrome `variations_country`，并扫描 `.claude.json`、`settings.json` 与 Desktop `Local Storage` 是否残留指定黑名单账号 ID 或 `zh-Hans`。

### 2. IP 深度体检（多库交叉验证）
- 联合查询 **Cloudflare Trace**、**ipinfo.io**、**ip-api.com**、**ipwho.is**，实时输出：
  - 主出口 IP 与多源一致性（检测是否存在 AI 组与默认出口分流分裂）；
  - 运营商 / ASN、`connection.type`（`isp` / `hosting` / `business`）、代理与机房 IDC 标记（`proxy` / `hosting`）；
  - **出口 IANA 时区 vs 本机 Windows 时区匹配检测**（自动推荐对应的 Windows 时区 ID）；
  - **Anthropic API 实测探测**（无 Key 请求 `/v1/messages` 验证返回 `HTTP 401` 正常放行，而非 `403` 风控）；
  - **IPv6 直连泄露主动探测**（确认 `curl -6` 无法连通外网）；
  - 支持**一键将当前检测出口写入配置**及**复制完整体检报告**。

### 3. 一键环境配置与修复
- **一键基础环境对齐**：自动将 Windows 地区改为目标国家、首选语言置顶 `en-US`（自动保留已有中文输入法）、写入 Desktop `locale=en-US`、创建/修复隔离版 Chrome 与快捷方式。
- **一键对齐系统时区**：将系统时区同步为节点对应时区（非管理员权限时自动拉起 UAC）。
- **一键禁用物理网卡 IPv6 与 IPv4 转发**：自动拉起管理员 UAC 一键清理物理网卡 `ms_tcpip6` 与异常转发。
- **一键安全备份并清理旧账号残留**：停止 Claude 进程，归档备份历史会话、`.claude.json` 与指纹存储后恢复洁净状态（保留用户 `Skills`、`Agents`、`CLAUDE.md`、`MCP` 配置与大体积离线虚拟机镜像）。
- **一键导出 Clash Verge 防泄漏脚本模板**：导出 `clash-verge-claude-guard.example.js`，锁定 Claude 全系与伴随域名走 AI 组 DoH 解析。

---

## 快速开始

1. 复制 `launcher-config.example.json` 为 `launcher-config.json`，填写你的 `expectedExitIp`（支持单字符串或 IP 数组）、`expectedTimezone` 与 `tunName`：
   ```powershell
   Copy-Item launcher-config.example.json launcher-config.json
   ```
2. 运行初始化脚本生成桌面快捷方式与隔离 Chrome 数据目录：
   ```powershell
   powershell -NoProfile -ExecutionPolicy Bypass -File .\Install-Shortcuts.ps1
   ```
3. 双击桌面 **Claude 安全启动器** 快捷方式（或运行 `Run-GUI.vbs`），也可通过命令行模式使用：
   - 仅运行 17 项安全自检：`.\Launch-Claude.ps1 -CheckOnly`
   - 仅运行多源 IP 深度体检：`.\Launch-Claude.ps1 -IpCheck`（或双击 `一键IP体检.cmd`）

---

## 文件说明

| 文件 | 说明 |
| :--- | :--- |
| `ClaudeLauncher.Core.ps1` | 共享核心模块（配置加载、17 项门禁、IP 深度体检、环境配置与清理函数） |
| `ClaudeLauncher-GUI.ps1` | 三标签页深色 WPF 桌面工具箱（支持 `-SelfTest`） |
| `Launch-Claude.ps1` | CLI 命令行模式（支持 `-CheckOnly`、`-IpCheck`、`-Target`） |
| `Install-Shortcuts.ps1` | 一键初始化隔离 Chrome 与桌面/开始菜单快捷方式 |
| `Run-GUI.vbs` | 无黑框静默启动桌面工具 |
| `launcher-config.example.json` | 脱敏配置模板（个人 `launcher-config.json` 已被 `.gitignore` 忽略） |
| `*.cmd` | 桌面端 / 隔离浏览器 / CLI / 纯检测 / IP 体检一键批处理入口 |

## License

[MIT](LICENSE)

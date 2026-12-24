# Claude Safe Launcher v2.1 (Claude 安全环境工具箱)

一个专为 Windows 打造的 **Fail-Closed（一票否决制）Claude 安全环境检测、IP 深度体检、防直连守护与全局 AI 实时译英工具箱**（含四标签页现代深色 WPF 桌面 GUI、`Alt + ~` 全局实时译英悬浮输入条与 CLI 脚本）。

---

## 四大核心模块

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
- **出口 IP 预设管理与防直连守护联动**：支持配置多组 Claude 允许出口 IP 预设（支持逗号分隔多 IP），并与后台防直连守护脚本（`guardScriptPath`）热联动；支持非白名单 IP 严格拦截（覆盖 Claude Desktop、Claude Code CLI 与隔离 Chrome）。
- **远程隔离容器联动（`remoteSshHost`）**：可选绑定远端 SSH 隔离容器（如 `claude-dev`），支持在工具箱一键检测容器出口 IP、API 401、IPv6 阻断与语言残留；启动本地/远程终端时自动优先调用 **Tabby Terminal**（支持绑定自定义 Tabby Profile，未安装时回退 Windows Terminal / PowerShell）。

### 4. AI 实时译英悬浮输入条（全局 `Alt + ~`）
- **全局热键呼出**：在任何软件（Claude Desktop、隔离 Chrome、Claude Code 终端、编辑器或聊天工具）中按 **`Alt + ~`**，即在当前窗口前方弹出极简悬浮输入条并记住原窗口焦点。
- **保留本地中文输入习惯 + 停顿自动译英**：继续使用微软拼音 / 搜狗等系统输入法打中文，停顿约 `550 ms`（可调）自动调用 DeepSeek API（`deepseek-chat`）流式/快速预览英文；**严格保留代码块、文件路径、命令参数、JSON 与变量名**。
- **确认后再发送**：按下 `Enter` 自动隐藏输入条并将英文粘贴回原输入框（默认 `autoSend: false`，由你确认无误后再按回车发送；支持 `Shift + Enter` 换行与可选自动发送）。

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
| `ClaudeLauncher.Core.ps1` | 共享核心模块（配置加载、17 项门禁、IP 深度体检、环境配置、IP 预设管理与 DeepSeek 翻译） |
| `ClaudeLauncher-GUI.ps1` | 四标签页深色 WPF 桌面工具箱（支持 `-SelfTest`） |
| `ClaudeTranslateBar.ps1` | 全局 `Alt + ~` 悬浮 AI 实时译英输入条（支持 `-SelfTest`） |
| `Launch-Claude.ps1` | CLI 命令行模式（支持 `-CheckOnly`、`-IpCheck`、`-Target` 含 `Remote`） |
| `Install-Shortcuts.ps1` | 一键初始化隔离 Chrome 与桌面/开始菜单快捷方式 |
| `Run-GUI.vbs` | 无黑框静默启动桌面工具 |
| `launcher-config.example.json` | 脱敏配置模板（个人 `launcher-config.json` 已被 `.gitignore` 忽略） |
| `*.cmd` | 桌面端 / 隔离浏览器 / CLI / 纯检测 / IP 体检一键批处理入口 |

## License

[MIT](LICENSE)

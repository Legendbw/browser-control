# browser-control  让AI接管你的Edge浏览器

> 一个 Claude Code / Playwright MCP 技能：让 AI 直接读取并操作你**已登录**的本机 Edge 浏览器。

**browser-control** 提供两样东西：

1. 一份**幂等启动脚本**，用独立用户数据目录拉起带 CDP 调试端口（9222）的 Edge —— 绕开 Chromium 136+ 在默认配置目录下**静默禁用远程调试**这个坑。
2. 一份**操作手册**（`SKILL.md`），把 Playwright MCP 的浏览器工具整理成"读页面、取数据、点按输入、排错"的配方，供 Claude Code 等 Agent 直接遵循。

---

## 特性

- ✅ **复用登录态**：调试实例使用复制的日常配置（Cookie、书签、扩展、设置），打开网页即是已登录状态
- ✅ **不影响日常浏览器**：独立 `--user-data-dir`，可与日常 Edge 同时运行
- ✅ **幂等**：端口已就绪时立即返回，不重启、不丢会话
- ✅ **只停自己的实例**：重启时仅结束使用调试目录的 Edge 进程
- ✅ **零外部依赖**：纯 PowerShell，无需 Node / Python
- ✅ **完整排错清单**：`ECONNREFUSED`、端口静默不监听、MCP 假死、坏标签句柄、登录丢失等

## 工作原理

```
┌──────────────┐   MCP (stdio)   ┌──────────────────┐   CDP/WebSocket   ┌────────────────────┐
│ Claude Code  │ ◄─────────────► │ Playwright MCP   │ ◄───────────────► │ Edge (debug 实例)  │
└──────────────┘                 └──────────────────┘   127.0.0.1:9222    └────────────────────┘
                                                                                    ▲
                                                          start-browser.ps1 ────────┘
                                                          (独立 user-data-dir)
```

Playwright MCP 通过 `--cdp-endpoint http://127.0.0.1:9222` 连接到 Edge，因此 Agent 看到的就是用户真实浏览器里的页面与登录态。

## 环境要求

| 项目 | 要求 |
|---|---|
| 操作系统 | Windows 10 / 11 |
| 浏览器 | Microsoft Edge（Chromium 内核，136+ 同样适用） |
| PowerShell | 5.1 或 PowerShell 7 |
| Agent 侧 | 已配置 Playwright MCP，并指向 `http://127.0.0.1:9222` |

## 安装

### 方式一：作为 Claude Code 技能安装

```powershell
git clone https://github.com/Legendbw/browser-control.git "$env:USERPROFILE\.claude\skills\browser-control"
```

或手动把本仓库文件放到 `%USERPROFILE%\.claude\skills\browser-control\`，确保 `SKILL.md` 位于该目录根部。

### 方式二：仅使用启动脚本

下载 `start-browser.ps1` 到任意位置即可运行，无需安装。

## 快速开始

### 1. 启动可调试浏览器

```powershell
powershell -ExecutionPolicy Bypass -File "$env:USERPROFILE\.claude\skills\browser-control\start-browser.ps1"
```

看到以下输出即表示就绪：

```
READY: Edg/xxx 监听 127.0.0.1:9222
```

- 首次运行会把日常 Edge 配置复制到 `%USERPROFILE%\edge-debug-profile`（排除缓存，保留登录数据）
- 之后再运行是幂等的：端口已监听则秒回

### 2. 配置 Playwright MCP

在项目或全局 MCP 配置中加入（示例）：

```json
{
  "mcpServers": {
    "playwright": {
      "command": "npx",
      "args": ["-y", "@playwright/mcp@latest", "--cdp-endpoint", "http://127.0.0.1:9222"]
    }
  }
}
```

或使用 CLI：

```powershell
claude mcp add playwright -- npx -y "@playwright/mcp@latest" --cdp-endpoint http://127.0.0.1:9222
```

### 3. 让 Agent 使用技能

在 Claude Code 中直接说：

> 帮我看看浏览器当前页面上的表格数据

Agent 会加载本技能，按 `SKILL.md` 的指引操作。

## 脚本参数

| 参数 | 默认值 | 说明 |
|---|---|---|
| `-ProfileDir` | `%USERPROFILE%\edge-debug-profile` | 调试实例的用户数据目录（自动创建） |
| `-Port` | `9222` | CDP 调试端口 |
| `-EdgeExe` | `C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe` | Edge 可执行文件路径 |
| `-Restart` | 关闭 | 强制重启调试实例（会结束当前调试窗口并重新拉起） |

示例：

```powershell
# 使用 9333 端口与自定义目录
powershell -ExecutionPolicy Bypass -File .\start-browser.ps1 -Port 9333 -ProfileDir D:\edge-debug

# 强制重启
powershell -ExecutionPolicy Bypass -File .\start-browser.ps1 -Restart
```

## 关键设计：为什么必须用独立用户数据目录

Chromium 136+ 在**默认用户配置目录**下会**静默忽略** `--remote-debugging-port`：

- 进程正常启动、窗口正常显示
- 但 9222 端口**根本不监听**
- 表现为"浏览器明明开着却连不上"（`ECONNREFUSED`）

因此本脚本用 `--user-data-dir=<独立目录>` 启动，这是唯一可靠的解法。**不要**反复尝试"默认目录 + 调试端口"，**不要**靠杀进程硬解决。

## 工具对照（Playwright MCP）

| 目的 | 工具 / 做法 |
|---|---|
| 读页面结构（首选） | `browser_snapshot`（传 `filename` 落盘再读取，适合大页面） |
| 看渲染效果 | `browser_take_screenshot`（可存 PNG 后查看） |
| 读写数据 / 调接口 | `browser_evaluate`：`fetch(url, { credentials: 'include' })`，自带登录态 |
| 点击 / 输入 / 选择 | `browser_click`、`browser_type`、`browser_fill_form`、`browser_select_option` |
| 定位元素 | `browser_find`（按文本/角色），或快照中的 `ref` |
| 等待 | `browser_wait_for`（元素/文本/超时） |
| 多标签 | `browser_tabs`（list / new / select / close） |
| 诊断卡死 | `browser_console_messages`、`browser_network_requests` |
| 处理弹窗 | `browser_handle_dialog` |
| 导航 | `browser_navigate`、`browser_navigate_back` |

> 若工具调用报 `InputValidationError`（schema 未加载），先通过 ToolSearch 载入对应 `mcp__playwright__*` 工具 schema 再调用。

## 常用配方

**读取表格数据（避免快照过大）**

```js
async () => {
  const rows = [...document.querySelectorAll('table tbody tr')].map(tr =>
    [...tr.cells].map(td => td.innerText.trim()));
  return { title: document.title, url: location.href, count: rows.length, rows: rows.slice(0, 20) };
}
```

**带登录态调用站点接口**

```js
async () => {
  return await fetch('/api/xxx', { credentials: 'include' }).then(r => r.json());
}
```

**页面卡死时先取证再动手**

1. `browser_console_messages` 查看异常堆栈
2. `browser_network_requests` 查看失败请求与状态码
3. 修数据 / 清状态**之后**才刷新，不要靠反复刷新"修复"

## 故障排查

### 1. `connect ECONNREFUSED 127.0.0.1:9222`

先运行 `start-browser.ps1`，九成情况可解决。

仍不监听时依次检查：

- Edge 路径是否正确（`C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe`）
- 调试目录下是否有**不带调试端口**的 Edge 在跑（脚本会结束它再重启）
- 是否误用了默认配置目录（136+ 静默禁用调试端口）
- `netstat -ano | findstr :9222` 确认端口未被其他进程占用

确认命令行确实带参数：

```powershell
Get-CimInstance Win32_Process -Filter "Name='msedge.exe'" |
  Where-Object { $_.CommandLine -notmatch '--type=' } |
  Select-Object ProcessId, CommandLine | Format-List
```

### 2. 页面跳回登录页

站点的**会话 Cookie 只存在内存**，浏览器重启即失效（学校教务、CAS 统一认证、企业内网等都会出现）。这属于浏览器行为，不是脚本 bug。

- 让用户在**调试窗口**里手动登录一次；不要追问密码，也不要代填凭据
- 不传 `-Restart` 且端口已就绪时，脚本不碰浏览器，登录状态不会丢
- 想跨重启保留登录：在调试窗口设置中开启"启动时继续上次浏览位置"

### 3. MCP 调用 120 秒无响应，但浏览器本身正常

分层验证，不要急着重启浏览器：

1. 确认 CDP 活着：
   ```powershell
   (Invoke-WebRequest http://127.0.0.1:9222/json/list -UseBasicParsing).Content
   ```
2. CDP 正常而 MCP 挂起 → **某个标签页的 Playwright 句柄损坏**。典型表现为 `page.url()` 为空、`title()` / `evaluate()` 永久挂起（常见于被浏览器休眠/回收的标签）。`browser_tabs` 会遍历所有标签，一个坏句柄就拖死整个调用。

用 `playwright-core` 定位并关闭坏句柄（关闭后 MCP 通常立即恢复）：

```js
// 需先安装 playwright-core：npm i -g playwright-core
const { execSync } = require('node:child_process');
const globalRoot = execSync('npm root -g').toString().trim();
const pw = require(globalRoot + '/playwright-core');
const b = await pw.chromium.connectOverCDP('http://127.0.0.1:9222', { timeout: 10000 });
const bad = b.contexts()[0].pages().find(p => !p.url());
if (bad) await bad.close({ runBeforeUnload: false });
process.exit(0);
```

> ⚠️ 坏句柄背后往往是**用户的真实标签页**（句柄坏了但页面还在）。关闭等于替用户关掉该标签，事后要告知并帮他重新打开。关不掉再退一步：`start-browser.ps1 -Restart`。
>
> ⚠️ **不要对 `edge://newtab`（新建标签页）执行 `browser_evaluate`** —— 实测会永久挂起，并堵死后续所有 MCP 调用。

### 4. MCP 进程本身没了（工具直接报 server 不可用）

在 Claude Code 中执行 `/mcp` → 选择 `playwright` → **Reconnect**。只重启 MCP 服务进程，浏览器与登录状态不受影响。

## 安全与隐私

- 调试实例复制的是**本地用户配置**（含 Cookie），请勿将 `edge-debug-profile` 目录提交到任何仓库
- 本仓库的默认路径均使用 `%USERPROFILE%` / `%LOCALAPPDATA%` 变量，可安全公开
- 本技能不会上传、外传任何浏览数据；所有数据仅在本机进程间流动
- 建议在隔离的调试配置目录中操作，避免日常配置被误改

## 目录结构

```
browser-control/
├── README.md            # 本文档
├── SKILL.md             # Claude Code 技能定义与操作手册
├── start-browser.ps1    # 幂等启动脚本（UTF-8 with BOM）
├── LICENSE              # MIT
└── .gitignore
```

## License

[MIT](LICENSE) © 2026 Legendbw

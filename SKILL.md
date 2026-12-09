---
name: browser-control
description: 读取并操纵本机 Edge 浏览器（Playwright MCP 通过 CDP 127.0.0.1:9222 连接）。包含可调试浏览器的幂等启动脚本、"默认配置目录静默禁用调试端口"这个坑的处理办法，以及读页面/截图/点击/输入/取接口数据/看控制台与网络请求的工具配方和排错清单。触发词：读取浏览器、看看我的浏览器、浏览器页面、操作浏览器、控制浏览器、截图页面、Playwright 连不上、ECONNREFUSED 9222、CDP 9222、browser-control。
---

# 浏览器控制（Playwright MCP + Edge CDP 9222）

## 适用场景

- 需要读取用户当前浏览器里的页面内容（正文、表格、列表、表单状态）
- 需要在用户已登录的站点上点击、填写、翻页、下载
- 需要看页面的控制台报错、网络请求（排查"页面卡住/按钮没反应"）
- 任何"帮我看看浏览器""读取浏览器页面"类请求

前提：Playwright MCP 已配置为连接 `http://127.0.0.1:9222`（CDP）。

## 第 1 步：启动可调试浏览器（新会话先做这一步）

连不上时的报错是 `connect ECONNREFUSED 127.0.0.1:9222` —— 浏览器没起来，或起来了但没开调试端口。

跑本技能自带的脚本（幂等，已就绪会秒回）。脚本与本文件同目录：

```powershell
powershell -ExecutionPolicy Bypass -File "$env:USERPROFILE\.claude\skills\browser-control\start-browser.ps1"
```

- `READY: Edg/... 监听 127.0.0.1:9222` → 可以继续
- `ERROR: ...` → 见「故障排查」

脚本做的事：

1. 端口已在监听 → 直接返回，不动浏览器
2. 否则**只结束使用调试目录的 Edge**，用户日常 Edge 不受影响（两个实例可同时运行，已实测）
3. 首次运行时把日常配置 `%LOCALAPPDATA%\Microsoft\Edge\User Data` 复制到
   `%USERPROFILE%\edge-debug-profile`（排除各类 Cache，保留 Cookie / 书签 / 扩展）
4. 以 `--user-data-dir=<调试目录> --remote-debugging-port=9222 --remote-allow-origins=* --no-first-run --restore-last-session` 启动，轮询端口直到就绪

可选参数：`-Restart` 强制重启调试实例；`-Port`、`-ProfileDir`、`-EdgeExe` 可覆盖默认值。

## 硬性约束（踩过的坑）

**为什么必须用独立配置目录**：Edge / Chrome 136+ 在**默认**配置目录下会**静默忽略**
`--remote-debugging-port` —— 进程正常、窗口正常显示，但端口根本不监听，表现为
"浏览器明明开着却连不上"。不要反复试"默认目录 + 调试端口"，也不要用杀进程硬解决，
换 `--user-data-dir` 才是正解。

**脚本编码**：`start-browser.ps1` 含中文注释，必须是**带 BOM 的 UTF-8**。否则 Windows
PowerShell 5.1 会把中文按 ANSI 解成乱码，报 `Missing closing '}'` 一类的假语法错误。
修改脚本后补 BOM：

```powershell
$p="$env:USERPROFILE\.claude\skills\browser-control\start-browser.ps1"
$c=[IO.File]::ReadAllText($p,[Text.Encoding]::UTF8)
[IO.File]::WriteAllText($p,$c,(New-Object Text.UTF8Encoding($true)))
```

## 登录状态

站点的**会话 Cookie 只存在内存**，浏览器一重启就全部失效（学校教务、CAS 统一认证、企业内部系统等都会
跳登录页）。这是浏览器的行为，不是脚本 bug。

- 重启后让用户在**调试窗口**里手动登录一次即可；别追问密码，也不要代填凭据
- 不传 `-Restart`、且端口已就绪时脚本不碰浏览器，登录状态不会丢
- 想跨重启保留登录：在调试窗口设置里打开"启动时继续上次浏览位置"

## 读取与操作：工具对照

| 目的 | 工具 / 做法 |
|---|---|
| 读页面结构（首选） | `browser_snapshot`（传 `filename` 落盘再读取，适合大页面） |
| 给人看 / 看渲染效果 | `browser_take_screenshot`（可存 PNG 后读取查看） |
| 读数据 / 调接口 | `browser_evaluate`：`fetch(url, {credentials:'include'})`，带登录态 |
| 点击 / 输入 / 选择 | `browser_click`、`browser_type`、`browser_fill_form`、`browser_select_option` |
| 定位元素 | `browser_find`（按文本/角色查找）、快照里的 `ref` |
| 等待 | `browser_wait_for`（元素/文本/超时） |
| 多标签 | `browser_tabs`（list / new / select / close） |
| 诊断卡死 | `browser_console_messages`、`browser_network_requests`（可按 URL 过滤单条） |
| 弹窗 | `browser_handle_dialog` |
| 导航 | `browser_navigate`、`browser_navigate_back` |

> 若直接调用浏览器工具报 `InputValidationError`（schema 未加载），先用 ToolSearch 查
> `select:mcp__playwright__browser_tabs,mcp__playwright__browser_snapshot,mcp__playwright__browser_navigate,mcp__playwright__browser_click,mcp__playwright__browser_evaluate,mcp__playwright__browser_take_screenshot`
> 把需要的工具 schema 拉进来再调用。

## 常用配方

**读页面上的完整数据（避免快照太大）**

```js
async () => {
  const rows = [...document.querySelectorAll('table tbody tr')].map(tr =>
    [...tr.cells].map(td => td.innerText.trim()));
  return { title: document.title, url: location.href, count: rows.length, rows: rows.slice(0, 20) };
}
```

**带登录态调接口**

```js
async () => {
  const r = await fetch('/api/xxx', { credentials: 'include' }).then(x => x.json());
  return r;
}
```

**页面"卡死"时先取证再动手**

1. `browser_console_messages` 看异常堆栈
2. `browser_network_requests` 看失败的请求与状态码
3. 修数据/清状态**之后**才刷新，不要靠反复刷新"修复"

## 故障排查

1. `ECONNREFUSED 127.0.0.1:9222` → 先跑启动脚本，九成情况解决。
2. 仍不监听：
   - Edge 路径是否为 `C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe`
   - 调试目录下是否有**不带端口**的 Edge 在跑（脚本会结束它再重启）
   - 是否误用了默认配置目录（136+ 静默禁用调试端口）
   - `netstat -ano | findstr :9222` 看端口是否被别的进程占用
3. 确认命令行确实带参数：

   ```powershell
   Get-CimInstance Win32_Process -Filter "Name='msedge.exe'" |
     Where-Object { $_.CommandLine -notmatch '--type=' } |
     Select-Object ProcessId,CommandLine | Format-List
   ```

4. 页面跳登录页 → 会话 Cookie 丢失（见「登录状态」），让用户重新登录。
5. 快照为空或工具超时 → 页面可能停在加载中，用 `browser_wait_for` 等待，或先
   `browser_navigate` 到目标 URL 再看。

6. **浏览器工具调用 120 秒无响应（MCP "假死"），但浏览器本身正常**

   先分层验证，别急着重启浏览器：

   - CDP 是否活着：`(Invoke-WebRequest http://127.0.0.1:9222/json/list -UseBasicParsing).Content`
   - CDP 正常而 MCP 挂起 → **某个标签页的 Playwright 句柄损坏**。典型表现：`page.url()` 为空、
     `title()` / `evaluate()` 永久挂起（常见于被 Edge 休眠/回收的标签）。MCP 的 `browser_tabs`
     会遍历所有标签，一个坏句柄就拖死整个调用，且客户端取消无效、`/mcp` 重连也无效。

   用 playwright-core 定位并关闭坏句柄（实测关闭后 MCP 立即恢复，无需重启浏览器）：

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

   注意：坏句柄背后往往是**用户的真实标签页**（句柄坏了但页面还在），关闭等于替用户关掉
   该标签，事后要告知并帮他重新打开。关不掉再退一步：`start-browser.ps1 -Restart`。

   **不要对 `edge://newtab`（新建标签页）执行 `browser_evaluate`** —— 实测会永久挂起并把
   后续所有 MCP 调用一起堵死。

7. **MCP 进程本身没了**（工具直接报 server 不可用）：让用户执行 `/mcp` → 选 `playwright`
   → **Reconnect**。只重启 MCP 服务进程，浏览器和登录状态不受影响。

## 已知配置

- 调试配置目录：`%USERPROFILE%\edge-debug-profile`
- 日常配置目录（**不要**用它开调试端口）：`%LOCALAPPDATA%\Microsoft\Edge\User Data`
- 建议将 navigate / click / evaluate / snapshot / take_screenshot / tabs / console_messages /
  network_requests / find / wait_for 加入 `permissions.allow`，减少重复授权。

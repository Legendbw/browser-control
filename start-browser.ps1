<#
  start-browser.ps1 —— 为 Playwright MCP 准备一个带 CDP 调试端口的 Edge。

  背景（2026-11 实测，必须知道）：
    Edge / Chrome 136+ 在「默认用户配置目录」下会静默忽略 --remote-debugging-port，
    进程起来了但 9222 端口根本不监听，MCP 报 connect ECONNREFUSED。
    因此必须使用独立的 --user-data-dir。

  做法：把日常配置复制一份到 $ProfileDir（排除各类缓存），之后一直用这份跑。
    - 与日常 Edge 互不影响，可以同时运行（不同 user-data-dir 即不同实例）
    - 首次运行才复制；之后再跑不会覆盖已有的登录状态

  注意：会话 Cookie（如教务系统 JSESSIONID、CAS 单据）只存在内存，
  浏览器重启即失效，需要在新窗口里重新登录一次。

  用法：
    powershell -ExecutionPolicy Bypass -File start-browser.ps1            # 幂等启动
    powershell -ExecutionPolicy Bypass -File start-browser.ps1 -Restart   # 强制重启调试实例
#>
param(
    [string]$ProfileDir = (Join-Path $env:USERPROFILE 'edge-debug-profile'),
    [int]$Port = 9222,
    [string]$EdgeExe = 'C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe',
    [switch]$Restart
)

$ErrorActionPreference = 'Stop'

function Test-Cdp {
    param([int]$P)
    try {
        $r = Invoke-WebRequest -Uri "http://127.0.0.1:$P/json/version" -UseBasicParsing -TimeoutSec 2
        return ($r.StatusCode -eq 200)
    } catch {
        return $false
    }
}

if (-not $Restart -and (Test-Cdp -P $Port)) {
    Write-Output "READY: 127.0.0.1:$Port 已在监听，直接连接"
    exit 0
}

# 只结束使用【本调试目录】的 Edge 进程，日常 Edge 不受影响
$mine = Get-CimInstance Win32_Process -Filter "Name='msedge.exe'" |
        Where-Object { $_.CommandLine -and $_.CommandLine -like "*$ProfileDir*" }
if ($mine) {
    $mine | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
    Start-Sleep -Milliseconds 1500
}

# 首次使用：从日常配置复制一份（排除缓存），保留 Cookie / 书签 / 扩展 / 设置
if (-not (Test-Path (Join-Path $ProfileDir 'Local State'))) {
    $src = Join-Path $env:LOCALAPPDATA 'Microsoft\Edge\User Data'
    if (-not (Test-Path $src)) { Write-Output "ERROR: 找不到 Edge 配置目录 $src"; exit 1 }
    Write-Output "首次初始化：复制配置文件 $src -> $ProfileDir"
    $null = robocopy $src $ProfileDir /E /NFL /NDL /NJH /R:1 /W:1 `
        /XD Cache 'Code Cache' GPUCache DawnCache DawnGraphiteCache DawnWebGPUCache `
             GrShaderCache ShaderCache old_ShaderCache_000 GPUPersistentCache `
             Crashpad BrowserMetrics component_crx_cache extensions_crx_cache 'Edge Entity Extraction'
    if ($LASTEXITCODE -ge 8) { Write-Output "ERROR: 配置复制失败 (robocopy=$LASTEXITCODE)"; exit 1 }
}

Start-Process -FilePath $EdgeExe -ArgumentList @(
    "--user-data-dir=$ProfileDir",
    "--remote-debugging-port=$Port",
    '--remote-allow-origins=*',
    '--no-first-run',
    '--restore-last-session'
)

for ($i = 0; $i -lt 30; $i++) {
    Start-Sleep -Milliseconds 500
    if (Test-Cdp -P $Port) { break }
}

if (Test-Cdp -P $Port) {
    $v = (Invoke-WebRequest -Uri "http://127.0.0.1:$Port/json/version" -UseBasicParsing).Content | ConvertFrom-Json
    Write-Output "READY: $($v.Browser) 监听 127.0.0.1:$Port"
    exit 0
}

Write-Output "ERROR: 端口 $Port 未监听。确认 Edge 路径正确，且该调试目录未被其他窗口占用。"
exit 1

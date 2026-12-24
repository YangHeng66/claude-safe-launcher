#requires -Version 5.1
param(
    [ValidateSet('Menu', 'Desktop', 'Chrome', 'Cli', 'Remote')]
    [string]$Target = 'Menu',
    [switch]$CheckOnly,
    [switch]$IpCheck
)

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

. (Join-Path $PSScriptRoot 'ClaudeLauncher.Core.ps1')

$Cfg = Get-LauncherConfig -RootDir $PSScriptRoot
if (-not $Cfg) {
    Write-Host "未找到 launcher-config.json，请先复制 launcher-config.example.json 为 launcher-config.json 并修改配置。" -ForegroundColor Red
    exit 1
}

if ($Target -eq 'Remote') {
    try {
        Start-RemoteClaudeSession -RootDir $PSScriptRoot -HostAlias $Cfg.RemoteSshHost
        Write-Host "已启动远程隔离容器会话 ($($Cfg.RemoteSshHost))。" -ForegroundColor Green
        exit 0
    } catch {
        Write-Host "启动远程容器失败：$($_.Exception.Message)" -ForegroundColor Red
        exit 1
    }
}

try { if (-not [Console]::IsOutputRedirected) { Clear-Host } } catch {}

if ($IpCheck) {
    Write-Host "================================================================" -ForegroundColor Cyan
    Write-Host "  Claude 安全启动器 - 多源 IP 深度体检" -ForegroundColor Cyan
    Write-Host "================================================================`n" -ForegroundColor Cyan
    $rep = Invoke-IpDeepInspection -OnProgress { param($m) Write-Host "  $m" -ForegroundColor DarkCyan }
    Write-Host "`n---------------- 体检汇总 ----------------" -ForegroundColor White
    Write-Host "  结论       : $($rep.Verdict)" -ForegroundColor $(if ($rep.IpConsistent -and $rep.AnthropicOk -and $rep.Ipv6LeakSafe) { 'Green' } else { 'Yellow' })
    Write-Host "  出口 IP    : $($rep.PrimaryIp) (多源一致: $($rep.IpConsistent))"
    Write-Host "  地区/机房  : $($rep.CountryCode) | $($rep.CityRegion) | CF Colo: $($rep.CfColo)"
    Write-Host "  ASN/ISP    : $($rep.AsnOrg) | $($rep.Isp)"
    Write-Host "  网络类型   : $($rep.ConnType) | ip-api proxy=$($rep.IpApiProxy), hosting=$($rep.IpApiHosting)"
    Write-Host "  时区匹配   : 出口 $($rep.IanaTimezone) (推荐Win: $($rep.RecommendedWinTz)) | 本机 $($rep.CurrentWinTz)"
    Write-Host "  API 状态   : $($rep.AnthropicApi)"
    Write-Host "  IPv6 防护  : $(if ($rep.Ipv6LeakSafe) { '安全 (直连超时)' } else { "泄露: $($rep.Ipv6LeakedAddr)" })"
    Write-Host "------------------------------------------`n" -ForegroundColor White
    exit $(if ($rep.IpConsistent -and $rep.AnthropicOk -and $rep.Ipv6LeakSafe) { 0 } else { 1 })
}

Write-Host "================================================================" -ForegroundColor Cyan
Write-Host "  Claude 安全环境前置自检启动器 (Fail-Closed Gatekeeper)" -ForegroundColor Cyan
Write-Host "  目标出口: $($Cfg.AllowedIpText) ($($Cfg.ExpectedCountry)) | 时区: $($Cfg.ExpectedTimezone)" -ForegroundColor DarkCyan
Write-Host "================================================================`n" -ForegroundColor Cyan

$defs = @{}
foreach ($d in (Get-PreflightDefinitions -Cfg $Cfg)) { $defs[$d.Id] = $d.Title }

$results = Invoke-PreflightChecks -Cfg $Cfg -OnResult {
    param($item)
    $label = if ($defs.ContainsKey($item.Id)) { $defs[$item.Id] } else { $item.Id }
    $color = switch ($item.Status) { 'PASS' { 'Green' } 'WARN' { 'Yellow' } default { 'Red' } }
    Write-Host ("  [{0}] {1,-28} {2}" -f $item.Status, $label, $item.Detail) -ForegroundColor $color
}

$fails = @($results.Values | Where-Object { $_.Status -eq 'FAIL' })
Write-Host "`n================================================================" -ForegroundColor Cyan
if ($fails.Count -gt 0) {
    Write-Host "  [已阻止启动] 检测到 $($fails.Count) 项环境异常，禁止启动 Claude。" -ForegroundColor Red
    exit 1
}
Write-Host "  [全部通过] 环境检测 100% 洁净安全，允许启动！" -ForegroundColor Green
Write-Host "================================================================`n" -ForegroundColor Cyan

if ($CheckOnly) { exit 0 }

function Launch-Desktop { Start-TranslateBarIfConfigured -RootDir $PSScriptRoot; Start-Process 'explorer.exe' -ArgumentList "shell:AppsFolder\$($Cfg.ClaudeAppId)" }
function Launch-Chrome {
    Start-TranslateBarIfConfigured -RootDir $PSScriptRoot
    $cTag = $Cfg.ExpectedCountry.ToLower()
    Start-Process -FilePath $Cfg.ChromeExe -ArgumentList "--user-data-dir=`"$($Cfg.ChromeDataDir)`" --lang=$($Cfg.ExpectedFirstLang) --variations-override-country=$cTag --no-first-run --no-default-browser-check"
}
function Launch-Cli {
    Start-TranslateBarIfConfigured -RootDir $PSScriptRoot
    $wt = Get-Command wt.exe -ErrorAction SilentlyContinue
    if ($wt) { Start-Process 'wt.exe' -ArgumentList "new-tab -d `"$env:USERPROFILE`" `"$($Cfg.ClaudeCliExe)`"" }
    else { Start-Process -FilePath $Cfg.ClaudeCliExe -WorkingDirectory $env:USERPROFILE }
}

switch ($Target) {
    'Desktop' { Launch-Desktop }
    'Chrome'  { Launch-Chrome }
    'Cli'     { Launch-Cli }
    'Menu' {
        Write-Host "  [1] Claude Desktop  [2] Claude Chrome  [3] Claude Code  [4] 远程 Claude 容器  [0] 退出"
        $choice = Read-Host "请选择 [1/2/3/4/0] (默认 1)"
        if ([string]::IsNullOrWhiteSpace($choice)) { $choice = '1' }
        switch ($choice.Trim()) {
            '1' { Launch-Desktop }
            '2' { Launch-Chrome }
            '3' { Launch-Cli }
            '4' { Start-RemoteClaudeSession -RootDir $PSScriptRoot -HostAlias $Cfg.RemoteSshHost }
        }
    }
}

#requires -Version 5.1
<#
.SYNOPSIS
    初始化 launcher-config.json、隔离版 Chrome 数据目录与桌面快捷方式
#>
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'ClaudeLauncher.Core.ps1')

$CfgPath = Join-Path $PSScriptRoot 'launcher-config.json'
$ExamplePath = Join-Path $PSScriptRoot 'launcher-config.example.json'
if (-not (Test-Path $CfgPath)) {
    Copy-Item $ExamplePath $CfgPath
    Write-Host "已从模板生成 $CfgPath，请编辑其中的 expectedExitIp 与 tunName。" -ForegroundColor Yellow
}

$Cfg = Get-LauncherConfig -RootDir $PSScriptRoot
$msg = Initialize-IsolatedChromeEnv -Cfg $Cfg -RootDir $PSScriptRoot
Write-Host $msg -ForegroundColor Green

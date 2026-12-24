#requires -Version 5.1
<#
.SYNOPSIS
    初始化 launcher-config.json、隔离版 Chrome 数据目录与桌面快捷方式
#>
$ErrorActionPreference = 'Stop'
$CfgPath = Join-Path $PSScriptRoot 'launcher-config.json'
$ExamplePath = Join-Path $PSScriptRoot 'launcher-config.example.json'

if (-not (Test-Path $CfgPath)) {
    Copy-Item $ExamplePath $CfgPath
    Write-Host "已从模板生成 $CfgPath，请编辑其中的 expectedExitIp 与 tunName。" -ForegroundColor Yellow
}

$Cfg = Get-Content $CfgPath -Raw -Encoding UTF8 | ConvertFrom-Json
$ChromeDataDir = [Environment]::ExpandEnvironmentVariables([string]$Cfg.chromeDataDir)
$DefaultDir = Join-Path $ChromeDataDir 'Default'
if (-not (Test-Path $DefaultDir)) {
    New-Item -ItemType Directory -Path $DefaultDir -Force | Out-Null
    $ls = @{ dns_over_https = @{ mode = 'off' }; intl = @{ app_locale = $Cfg.expectedFirstLang }; variations_country = ([string]$Cfg.expectedCountry).ToLower() }
    [System.IO.File]::WriteAllText((Join-Path $ChromeDataDir 'Local State'), ($ls | ConvertTo-Json -Depth 5), [System.Text.UTF8Encoding]::new($false))

    $pref = @{
        profile = @{ name = 'Claude Isolated'; default_content_setting_values = @{ geolocation = 2 } }
        intl = @{ accept_languages = "$($Cfg.expectedFirstLang),en"; selected_languages = "$($Cfg.expectedFirstLang),en" }
        webrtc = @{ ip_handling_policy = 'disable_non_proxied_udp'; multiple_routes_enabled = $false; nonproxied_udp_enabled = $false }
        dns_over_https = @{ mode = 'off' }
        browser = @{ has_seen_welcome_page = $true }
    }
    [System.IO.File]::WriteAllText((Join-Path $DefaultDir 'Preferences'), ($pref | ConvertTo-Json -Depth 6), [System.Text.UTF8Encoding]::new($false))
    Write-Host "已初始化隔离 Chrome 配置目录: $ChromeDataDir" -ForegroundColor Green
}

$VbsPath = Join-Path $PSScriptRoot 'Run-GUI.vbs'
$DesktopLnk = Join-Path ([Environment]::GetFolderPath('Desktop')) 'Claude 安全启动器.lnk'
$wsh = New-Object -ComObject WScript.Shell
$sc = $wsh.CreateShortcut($DesktopLnk)
$sc.TargetPath = "$env:SystemRoot\System32\wscript.exe"
$sc.Arguments = "`"$VbsPath`""
$sc.WorkingDirectory = $PSScriptRoot
$sc.Description = 'Claude 安全环境检测与启动器'
$sc.Save()
Write-Host "已创建桌面快捷方式: $DesktopLnk" -ForegroundColor Green

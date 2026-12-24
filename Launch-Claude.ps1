#requires -Version 5.1
param(
    [ValidateSet('Menu', 'Desktop', 'Chrome', 'Cli')]
    [string]$Target = 'Menu',
    [switch]$CheckOnly
)

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

$ConfigPath = Join-Path $PSScriptRoot 'launcher-config.json'
if (-not (Test-Path $ConfigPath)) {
    Write-Host "未找到 launcher-config.json，请先复制 launcher-config.example.json 为 launcher-config.json 并修改配置。" -ForegroundColor Red
    exit 1
}

$Cfg = Get-Content $ConfigPath -Raw -Encoding UTF8 | ConvertFrom-Json
$AllowedIps    = @($Cfg.expectedExitIp | Where-Object { $_ } | ForEach-Object { [string]$_ })
$ChromeDataDir = [Environment]::ExpandEnvironmentVariables([string]$Cfg.chromeDataDir)
$ClaudeCliExe  = [Environment]::ExpandEnvironmentVariables([string]$Cfg.claudeCliExe)
$DnsTargets    = if ($Cfg.dnsTargets -and $Cfg.dnsTargets.Count -gt 0) { @($Cfg.dnsTargets) } else { @('claude.ai', 'api.anthropic.com', 'challenges.cloudflare.com') }
$BannedIds     = @($Cfg.bannedAccountIds | Where-Object { $_ } | ForEach-Object { [string]$_ })

$Failures = New-Object System.Collections.Generic.List[string]

function Step-Pass([string]$Label, [string]$Detail) {
    Write-Host ("  [PASS] {0,-26} {1}" -f $Label, $Detail) -ForegroundColor Green
}

function Step-Fail([string]$Label, [string]$Reason) {
    Write-Host ("  [FAIL] {0,-26} {1}" -f $Label, $Reason) -ForegroundColor Red
    $script:Failures.Add("$Label`: $Reason")
}

function Get-Trace([string]$Url) {
    $lines = @(curl.exe -sS --noproxy '*' --max-time 8 $Url 2>$null)
    if (-not $lines -or $lines.Count -eq 0) { return $null }
    $raw = $lines -join "`n"
    $ip   = if ($raw -match '(?m)^ip=(.+)$') { $Matches[1].Trim() } else { '' }
    $loc  = if ($raw -match '(?m)^loc=(.+)$') { $Matches[1].Trim() } else { '' }
    $colo = if ($raw -match '(?m)^colo=(.+)$') { $Matches[1].Trim() } else { '' }
    if ($ip -or $loc) { return [pscustomobject]@{ Ip = $ip; Loc = $loc; Colo = $colo } }
    return $null
}

try { if (-not [Console]::IsOutputRedirected) { Clear-Host } } catch {}
Write-Host "================================================================" -ForegroundColor Cyan
Write-Host "  Claude 安全环境前置自检启动器 (Fail-Closed Gatekeeper)" -ForegroundColor Cyan
Write-Host "  目标出口: $($AllowedIps -join ' / ') ($($Cfg.expectedCountry)) | 时区: $($Cfg.expectedTimezone)" -ForegroundColor DarkCyan
Write-Host "================================================================`n" -ForegroundColor Cyan

Write-Host "[1/5] 代理内核与 TUN 网卡检查..." -ForegroundColor White
$coreProc = Get-Process | Where-Object { $_.ProcessName -match '^(verge-mihomo|mihomo|clash-meta|clash|sing-box)$' }
if ($coreProc) { Step-Pass "代理内核" "$($coreProc[0].ProcessName) 运行中" } else { Step-Fail "代理内核" "未检测到代理内核进程" }

$tun = Get-NetAdapter -Name $Cfg.tunName -ErrorAction SilentlyContinue
if ($tun -and $tun.Status -eq 'Up') { Step-Pass "TUN 虚拟网卡" "$($Cfg.tunName) 状态 Up" } else { Step-Fail "TUN 虚拟网卡" "$($Cfg.tunName) 未启动或未连接" }

$wi = Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings' -ErrorAction SilentlyContinue
if (-not $Cfg.requireSystemProxyOff -or ($wi -and $wi.ProxyEnable -eq 0)) { Step-Pass "系统代理状态" "ProxyEnable=$($wi.ProxyEnable)" } else { Step-Fail "系统代理状态" "ProxyEnable=$($wi.ProxyEnable)，请关闭系统代理" }

$fwdEnabled = @(Get-NetIPInterface -AddressFamily IPv4 -ErrorAction SilentlyContinue | Where-Object { $_.InterfaceAlias -ne $Cfg.tunName -and $_.Forwarding -eq 'Enabled' } | ForEach-Object { $_.InterfaceAlias })
if ($fwdEnabled.Count -eq 0) { Step-Pass "IPv4 路由转发" "非 TUN 网卡均为 Disabled" } else { Step-Fail "IPv4 路由转发" "网卡 [$($fwdEnabled -join ', ')] 开启了 Forwarding" }

Write-Host "`n[2/5] IPv6 泄漏防护检查..." -ForegroundColor White
$tunRegex = '^(' + [regex]::Escape($Cfg.tunName) + '|utun\d*|Loopback|isatap|Teredo)'
$v6En = @(Get-NetAdapterBinding -ComponentID ms_tcpip6 -ErrorAction SilentlyContinue | Where-Object { $_.Enabled -and $_.Name -notmatch $tunRegex -and (Get-NetAdapter -Name $_.Name -ErrorAction SilentlyContinue).Status -eq 'Up' } | ForEach-Object { $_.Name })
if ($v6En.Count -eq 0) { Step-Pass "活跃物理网卡 IPv6" "已全部禁用 ms_tcpip6" } else { Step-Fail "活跃物理网卡 IPv6" "网卡 [$($v6En -join ', ')] 仍开启着 IPv6" }

$pubV6 = @(Get-NetIPAddress -AddressFamily IPv6 -ErrorAction SilentlyContinue | Where-Object { $_.InterfaceAlias -ne $Cfg.tunName -and $_.IPAddress -match '^[23]' } | ForEach-Object { "$($_.InterfaceAlias):$($_.IPAddress)" })
if ($pubV6.Count -eq 0) { Step-Pass "公网 IPv6 地址" "本机无任何公网 IPv6 地址" } else { Step-Fail "公网 IPv6 地址" ($pubV6 -join ', ') }

Write-Host "`n[3/5] DNS 解析与全链路出口一致性测试..." -ForegroundColor White
$dnsBad = @()
foreach ($d in $DnsTargets) {
    try {
        $addrs = [System.Net.Dns]::GetHostAddresses($d)
        $v4 = @($addrs | Where-Object { $_.AddressFamily -eq 'InterNetwork' } | ForEach-Object { $_.IPAddressToString })
        $v6 = @($addrs | Where-Object { $_.AddressFamily -eq 'InterNetworkV6' } | ForEach-Object { $_.IPAddressToString })
        if ($v6.Count -gt 0) { $dnsBad += "$d(含IPv6)" }
        elseif ($Cfg.requireFakeIp -and -not ($v4 | Where-Object { $_ -like '198.18.*' })) { $dnsBad += "$d(非FakeIP)" }
        elseif ($v4.Count -eq 0) { $dnsBad += "$d(无IPv4)" }
    } catch { $dnsBad += "$d(解析失败)" }
}
if ($dnsBad.Count -eq 0) { Step-Pass "核心与伴随域名 DNS" "$($DnsTargets.Count) 个域名解析正常且零 AAAA" } else { Step-Fail "核心与伴随域名 DNS" ($dnsBad -join '; ') }

$trCl = Get-Trace 'https://claude.ai/cdn-cgi/trace'
if ($trCl -and ($trCl.Ip -in $AllowedIps) -and $trCl.Loc -eq $Cfg.expectedCountry) { Step-Pass "Claude 主站出口" "ip=$($trCl.Ip) | loc=$($trCl.Loc) | colo=$($trCl.Colo)" }
else { $got = if ($trCl) { "ip=$($trCl.Ip), loc=$($trCl.Loc)" } else { '连接失败' }; Step-Fail "Claude 主站出口" "实际: $got" }

$trCf = Get-Trace 'https://challenges.cloudflare.com/cdn-cgi/trace'
if ($trCf -and ($trCf.Ip -in $AllowedIps) -and $trCf.Loc -eq $Cfg.expectedCountry) { Step-Pass "CF 验证码出口" "ip=$($trCf.Ip) | loc=$($trCf.Loc)" }
else { $got = if ($trCf) { "ip=$($trCf.Ip), loc=$($trCf.Loc)" } else { '连接失败' }; Step-Fail "CF 验证码出口" "实际: $got" }

$ipify = (@(curl.exe -sS --noproxy '*' --max-time 8 'https://api.ipify.org' 2>$null) -join '').Trim()
if ($ipify -and ($ipify -in $AllowedIps)) { Step-Pass "默认全局出口" "ip=$ipify" } else { Step-Fail "默认全局出口" "实际: $ipify" }

$vh = @(curl.exe -sS -I --noproxy '*' --max-time 8 'https://clientservices.googleapis.com/chrome-variations/seed' 2>$null) -join "`n"
$expC = ([string]$Cfg.expectedCountry).ToLower()
if ($vh -match "(?im)^X-Country:\s*$expC\b") { Step-Pass "Google Variations" "X-Country: $expC" } else { Step-Fail "Google Variations" "未检测到 X-Country: $expC" }

Write-Host "`n[4/5] 系统本地化特征对齐检查..." -ForegroundColor White
$tz = (Get-TimeZone).Id
if ($tz -eq $Cfg.expectedTimezone) { Step-Pass "系统时区" $tz } else { Step-Fail "系统时区" "当前 '$tz'" }

$geo = (Get-WinHomeLocation).GeoId
if ($geo -eq $Cfg.expectedGeoId) { Step-Pass "系统国家/地区" "GeoId=$geo" } else { Step-Fail "系统国家/地区" "GeoId=$geo" }

$langs = @(Get-WinUserLanguageList | ForEach-Object { $_.LanguageTag })
if ($langs.Count -gt 0 -and $langs[0] -eq $Cfg.expectedFirstLang) { Step-Pass "首选语言顺序" ($langs -join ' -> ') } else { Step-Fail "首选语言顺序" "首位为 '$($langs[0])'" }

Write-Host "`n[5/5] 历史账号残留与本地配置污染检查..." -ForegroundColor White
$dcfg = Join-Path $env:APPDATA 'Claude\config.json'
if (Test-Path $dcfg) {
    $dc = Get-Content $dcfg -Raw -Encoding UTF8 | ConvertFrom-Json
    if ($dc.locale -eq $Cfg.expectedFirstLang) { Step-Pass "Desktop locale" $dc.locale } else { Step-Fail "Desktop locale" "当前 '$($dc.locale)'" }
} else { Step-Pass "Desktop locale" "干净未初始化" }

$clsPath = Join-Path $ChromeDataDir 'Local State'
if (Test-Path $clsPath) {
    $cls = Get-Content $clsPath -Raw -Encoding UTF8 | ConvertFrom-Json
    if ($cls.variations_country -eq 'cn') { Step-Fail "隔离 Chrome 国家码" "variations_country=cn" } else { Step-Pass "隔离 Chrome 国家码" "variations_country=$($cls.variations_country)" }
} else { Step-Pass "隔离 Chrome 国家码" "未初始化" }

$scanFiles = @()
if (Test-Path (Join-Path $env:USERPROFILE '.claude.json')) { $scanFiles += Join-Path $env:USERPROFILE '.claude.json' }
if (Test-Path (Join-Path $env:USERPROFILE '.claude\settings.json')) { $scanFiles += Join-Path $env:USERPROFILE '.claude\settings.json' }
$lsDir = Join-Path $env:APPDATA 'Claude\Local Storage\leveldb'
if (Test-Path $lsDir) { $scanFiles += @(Get-ChildItem $lsDir -File -ErrorAction SilentlyContinue | Where-Object { $_.Extension -in @('.ldb', '.log') } | Select-Object -ExpandProperty FullName) }
$dirty = @()
foreach ($sf in $scanFiles) {
    try {
        $txt = [System.Text.Encoding]::UTF8.GetString([System.IO.File]::ReadAllBytes($sf))
        foreach ($bid in $BannedIds) { if ($txt.IndexOf($bid, [System.StringComparison]::OrdinalIgnoreCase) -ge 0) { $dirty += "$(Split-Path $sf -Leaf)(旧UUID)" } }
        if ($sf -like '*Local Storage*' -and $txt.IndexOf('zh-Hans', [System.StringComparison]::Ordinal) -ge 0) { $dirty += "$(Split-Path $sf -Leaf)(zh-Hans)" }
    } catch {}
}
if ($dirty.Count -eq 0) { Step-Pass "旧账号与语言残留" "活跃配置与存储零命中" } else { Step-Fail "旧账号与语言残留" ($dirty -join ', ') }

Write-Host "`n================================================================" -ForegroundColor Cyan
if ($Failures.Count -gt 0) {
    Write-Host "  [已阻止启动] 检测到 $($Failures.Count) 项环境异常，禁止启动 Claude。" -ForegroundColor Red
    exit 1
}
Write-Host "  [全部通过] 环境检测 100% 洁净安全，允许启动！" -ForegroundColor Green
Write-Host "================================================================`n" -ForegroundColor Cyan

if ($CheckOnly) { exit 0 }

function Launch-Desktop { Start-Process 'explorer.exe' -ArgumentList "shell:AppsFolder\$($Cfg.claudeAppId)" }
function Launch-Chrome {
    $cTag = ([string]$Cfg.expectedCountry).ToLower()
    Start-Process -FilePath $Cfg.chromeExe -ArgumentList "--user-data-dir=`"$ChromeDataDir`" --lang=$($Cfg.expectedFirstLang) --variations-override-country=$cTag --no-first-run --no-default-browser-check"
}
function Launch-Cli {
    $wt = Get-Command wt.exe -ErrorAction SilentlyContinue
    if ($wt) { Start-Process 'wt.exe' -ArgumentList "new-tab -d `"$env:USERPROFILE`" `"$ClaudeCliExe`"" }
    else { Start-Process -FilePath $ClaudeCliExe -WorkingDirectory $env:USERPROFILE }
}

switch ($Target) {
    'Desktop' { Launch-Desktop }
    'Chrome'  { Launch-Chrome }
    'Cli'     { Launch-Cli }
    'Menu' {
        Write-Host "  [1] Claude Desktop  [2] Claude Chrome  [3] Claude Code  [0] 退出"
        $choice = Read-Host "请选择 [1/2/3/0] (默认 1)"
        if ([string]::IsNullOrWhiteSpace($choice)) { $choice = '1' }
        switch ($choice.Trim()) { '1' { Launch-Desktop } '2' { Launch-Chrome } '3' { Launch-Cli } }
    }
}

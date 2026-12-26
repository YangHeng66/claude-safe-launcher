#requires -Version 5.1
# Claude Safe Launcher 共享核心模块：配置加载、17项门禁、IP深度体检与一键环境配置

$script:IanaToWinTz = @{
    'America/Chicago'     = 'Central Standard Time'
    'America/New_York'    = 'Eastern Standard Time'
    'America/Denver'      = 'Mountain Standard Time'
    'America/Los_Angeles' = 'Pacific Standard Time'
    'America/Phoenix'     = 'US Mountain Standard Time'
    'America/Anchorage'   = 'Alaskan Standard Time'
    'Pacific/Honolulu'    = 'Hawaiian Standard Time'
    'Asia/Tokyo'          = 'Tokyo Standard Time'
    'Asia/Seoul'          = 'Korea Standard Time'
    'Asia/Singapore'      = 'Singapore Standard Time'
    'Asia/Hong_Kong'      = 'China Standard Time'
    'Asia/Shanghai'       = 'China Standard Time'
    'Europe/London'       = 'GMT Standard Time'
    'Europe/Berlin'       = 'W. Europe Standard Time'
    'Europe/Paris'        = 'Romance Standard Time'
}

function Save-JsonAtomic {
    param([string]$Path, $Data, [int]$Depth = 10)
    $tmp = "$Path.tmp.$PID"
    $json = $Data | ConvertTo-Json -Depth $Depth
    [System.IO.File]::WriteAllText($tmp, $json, [System.Text.UTF8Encoding]::new($false))
    Move-Item -Path $tmp -Destination $Path -Force
}

function Read-JsonRetry {
    param([string]$Path)
    for ($i = 0; $i -lt 5; $i++) {
        try {
            $raw = [System.IO.File]::ReadAllText($Path, [System.Text.UTF8Encoding]::new($false))
            if (-not [string]::IsNullOrWhiteSpace($raw)) { return ($raw | ConvertFrom-Json) }
        } catch {}
        Start-Sleep -Milliseconds 30
    }
    Get-Content $Path -Raw -Encoding UTF8 | ConvertFrom-Json
}

function Get-LauncherConfig {
    param([string]$RootDir)
    $cfgPath = Join-Path $RootDir 'launcher-config.json'
    if (-not (Test-Path $cfgPath)) { return $null }
    $raw = Read-JsonRetry -Path $cfgPath
    $allowedIps = @($raw.expectedExitIp | Where-Object { $_ } | ForEach-Object { ([string]$_).Trim() } | Where-Object { $_ })
    $presets = @()
    if ($raw.exitIpPresets) {
        foreach ($p in $raw.exitIpPresets) {
            if ($p -and $p.ip) {
                $presets += [pscustomobject]@{
                    Ip       = ([string]$p.ip).Trim()
                    Label    = if ($p.label) { [string]$p.label } else { [string]$p.ip }
                    Country  = if ($p.country) { [string]$p.country } else { [string]$raw.expectedCountry }
                    Timezone = if ($p.timezone) { [string]$p.timezone } else { [string]$raw.expectedTimezone }
                }
            }
        }
    }
    if ($presets.Count -eq 0 -and $allowedIps.Count -gt 0) {
        $presets += [pscustomobject]@{
            Ip       = ($allowedIps -join ', ')
            Label    = "默认出口"
            Country  = [string]$raw.expectedCountry
            Timezone = [string]$raw.expectedTimezone
        }
    }
    $dnsTargets = if ($raw.dnsTargets -and $raw.dnsTargets.Count -gt 0) {
        @($raw.dnsTargets | ForEach-Object { [string]$_ })
    } else {
        @('claude.ai', 'api.anthropic.com', 'sentry.io', 'statsigapi.net', 'stripe.com', 'hcaptcha.com', 'challenges.cloudflare.com', 'clientservices.googleapis.com')
    }
    $bannedIds = @($raw.bannedAccountIds | Where-Object { $_ } | ForEach-Object { [string]$_ })
    $guardScript = if ($raw.guardScriptPath) { [Environment]::ExpandEnvironmentVariables([string]$raw.guardScriptPath) } else { 'D:\Program Files\Clash Verge\claude-guard.ps1' }
    $guardTask = if ($raw.guardTaskName) { [string]$raw.guardTaskName } else { 'Claude 出口保护' }
    $strictKill = if ($null -ne $raw.guardStrictIpKill) { [bool]$raw.guardStrictIpKill } else { $true }
    $trRaw = $raw.translator
    $translator = [pscustomobject]@{
        ApiBase             = if ($trRaw -and $trRaw.apiBase) { ([string]$trRaw.apiBase).Trim().TrimEnd('/') } else { 'https://api.deepseek.com' }
        ApiKey              = if ($trRaw -and $trRaw.apiKey) { ([string]$trRaw.apiKey).Trim() } else { '' }
        Model               = if ($trRaw -and $trRaw.model) { ([string]$trRaw.model).Trim() } else { 'deepseek-chat' }
        Hotkey              = if ($trRaw -and $trRaw.hotkey) { ([string]$trRaw.hotkey).Trim() } else { 'Alt+~' }
        DebounceMs          = if ($trRaw -and $trRaw.debounceMs) { [Math]::Max(250, [Math]::Min(3000, [int]$trRaw.debounceMs)) } else { 550 }
        AutoSend            = if ($trRaw -and $null -ne $trRaw.autoSend) { [bool]$trRaw.autoSend } else { $false }
        KeepOpen            = if ($trRaw -and $null -ne $trRaw.keepOpen) { [bool]$trRaw.keepOpen } else { $true }
        AutoStartWithClaude = if ($trRaw -and $null -ne $trRaw.autoStartWithClaude) { [bool]$trRaw.autoStartWithClaude } else { $true }
    }
    [pscustomobject]@{
        ConfigPath            = $cfgPath
        Raw                   = $raw
        AllowedIps            = $allowedIps
        AllowedIpText         = ($allowedIps -join ' / ')
        ExitIpPresets         = $presets
        ExpectedCountry       = [string]$raw.expectedCountry
        ExpectedTimezone      = [string]$raw.expectedTimezone
        ExpectedGeoId         = [int]$raw.expectedGeoId
        ExpectedFirstLang     = [string]$raw.expectedFirstLang
        TunName               = [string]$raw.tunName
        GuardScriptPath       = $guardScript
        GuardTaskName         = $guardTask
        GuardStrictIpKill     = $strictKill
        Translator            = $translator
        BannedIds             = $bannedIds
        ClaudeAppId           = [string]$raw.claudeAppId
        ChromeExe             = [string]$raw.chromeExe
        ChromeDataDir         = [Environment]::ExpandEnvironmentVariables([string]$raw.chromeDataDir)
        ClaudeCliExe          = [Environment]::ExpandEnvironmentVariables([string]$raw.claudeCliExe)
        RemoteSshHost         = if ($raw.remoteSshHost) { ([string]$raw.remoteSshHost).Trim() } else { '' }
        TerminalApp           = if ($raw.terminalApp) { ([string]$raw.terminalApp).Trim().ToLower() } else { 'auto' }
        TabbyExe              = if ($raw.tabbyExe) { [Environment]::ExpandEnvironmentVariables([string]$raw.tabbyExe) } else { '' }
        TabbyRemoteProfile    = if ($raw.tabbyRemoteProfile) { ([string]$raw.tabbyRemoteProfile).Trim() } else { '' }
        RequireFakeIp         = [bool]$raw.requireFakeIp
        RequireSystemProxyOff = [bool]$raw.requireSystemProxyOff
        DnsTargets            = $dnsTargets
    }
}

function Get-TraceInfo {
    param([string]$Url)
    $lines = @(curl.exe -sS --noproxy '*' --max-time 7 $Url 2>$null)
    if (-not $lines -or $lines.Count -eq 0) { return $null }
    $raw = $lines -join "`n"
    $ip   = if ($raw -match '(?m)^ip=(.+)$') { $Matches[1].Trim() } else { '' }
    $loc  = if ($raw -match '(?m)^loc=(.+)$') { $Matches[1].Trim() } else { '' }
    $colo = if ($raw -match '(?m)^colo=(.+)$') { $Matches[1].Trim() } else { '' }
    if ($ip -or $loc) { return [pscustomobject]@{ Ip = $ip; Loc = $loc; Colo = $colo } }
    return $null
}

function Get-PreflightDefinitions {
    param($Cfg)
    @(
        @{ Id = 'mihomo';     Title = '代理内核 (verge-mihomo / clash)' }
        @{ Id = 'tun';        Title = "TUN 网卡 ($($Cfg.TunName))" }
        @{ Id = 'sysproxy';   Title = '系统代理关闭 (ProxyEnable=0)' }
        @{ Id = 'fwd';        Title = 'IPv4 路由转发禁用' }
        @{ Id = 'v6bind';     Title = '活跃物理网卡禁用 IPv6' }
        @{ Id = 'v6pub';      Title = '本机零公网 IPv6 地址' }
        @{ Id = 'dns';        Title = '核心与伴随域名 DNS 防泄漏' }
        @{ Id = 'trace_cl';   Title = 'Claude 主站出口 IP' }
        @{ Id = 'trace_cf';   Title = 'CF 验证码出口 IP' }
        @{ Id = 'ipify';      Title = '全局默认出口一致性' }
        @{ Id = 'variations'; Title = 'Google Variations 国家码' }
        @{ Id = 'tz';         Title = '系统时区对齐' }
        @{ Id = 'geo';        Title = '系统国家/地区 (GeoId)' }
        @{ Id = 'lang';       Title = '首选语言首位对齐' }
        @{ Id = 'desk_loc';   Title = 'Desktop 语言配置' }
        @{ Id = 'chrome_vc';  Title = '隔离 Chrome 国家码' }
        @{ Id = 'residue';    Title = '历史账号与中文存储扫描' }
    )
}

function Invoke-PreflightChecks {
    param(
        $Cfg,
        [scriptblock]$OnResult
    )
    $results = [ordered]@{}
    function Emit($Id, $Status, $Detail) {
        $item = [pscustomobject]@{ Id = $Id; Status = $Status; Detail = $Detail }
        $results[$Id] = $item
        if ($OnResult) { & $OnResult $item }
    }

    $coreProc = Get-Process | Where-Object { $_.ProcessName -match '^(verge-mihomo|mihomo|clash-meta|clash|sing-box)$' }
    if ($coreProc) { Emit 'mihomo' 'PASS' "运行中 ($($coreProc[0].ProcessName), PID: $(($coreProc.Id -join ',')))" }
    else { Emit 'mihomo' 'FAIL' '未运行，请先打开代理客户端' }

    $tun = Get-NetAdapter -Name $Cfg.TunName -ErrorAction SilentlyContinue
    if ($tun -and $tun.Status -eq 'Up') { Emit 'tun' 'PASS' "$($Cfg.TunName) 状态 Up" }
    else { Emit 'tun' 'FAIL' "$($Cfg.TunName) 未连接或未开启 TUN 模式" }

    $wi = Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings' -ErrorAction SilentlyContinue
    if (-not $Cfg.RequireSystemProxyOff -or ($wi -and $wi.ProxyEnable -eq 0)) {
        Emit 'sysproxy' 'PASS' "ProxyEnable=$($wi.ProxyEnable)"
    } else {
        Emit 'sysproxy' 'FAIL' "系统代理已开启 (ProxyEnable=$($wi.ProxyEnable))，请关闭"
    }

    $fwd = @(Get-NetIPInterface -AddressFamily IPv4 -ErrorAction SilentlyContinue |
        Where-Object { $_.InterfaceAlias -ne $Cfg.TunName -and $_.Forwarding -eq 'Enabled' } |
        ForEach-Object { $_.InterfaceAlias })
    if ($fwd.Count -eq 0) { Emit 'fwd' 'PASS' '所有非 TUN 网卡均为 Disabled' }
    else { Emit 'fwd' 'FAIL' "网卡 [$($fwd -join ', ')] 开启了 IPv4 Forwarding" }

    $tunRegex = '^(' + [regex]::Escape($Cfg.TunName) + '|utun\d*|Loopback|isatap|Teredo)'
    $v6En = @(Get-NetAdapterBinding -ComponentID ms_tcpip6 -ErrorAction SilentlyContinue |
        Where-Object { $_.Enabled -and $_.Name -notmatch $tunRegex -and (Get-NetAdapter -Name $_.Name -ErrorAction SilentlyContinue).Status -eq 'Up' } |
        ForEach-Object { $_.Name })
    if ($v6En.Count -eq 0) { Emit 'v6bind' 'PASS' '所有活跃物理网卡已禁用 ms_tcpip6' }
    else { Emit 'v6bind' 'FAIL' "网卡 [$($v6En -join ', ')] 仍开启 IPv6，存在直连泄露风险" }

    $pubV6 = @(Get-NetIPAddress -AddressFamily IPv6 -ErrorAction SilentlyContinue |
        Where-Object { $_.InterfaceAlias -ne $Cfg.TunName -and $_.IPAddress -match '^[23]' } |
        ForEach-Object { "$($_.InterfaceAlias):$($_.IPAddress)" })
    if ($pubV6.Count -eq 0) { Emit 'v6pub' 'PASS' '本机无任何公网 IPv6 地址' }
    else { Emit 'v6pub' 'FAIL' "检测到公网 IPv6: $($pubV6 -join ', ')" }

    $dnsBad = @()
    foreach ($d in $Cfg.DnsTargets) {
        try {
            $addrs = [System.Net.Dns]::GetHostAddresses($d)
            $v4 = @($addrs | Where-Object { $_.AddressFamily -eq 'InterNetwork' } | ForEach-Object { $_.IPAddressToString })
            $v6 = @($addrs | Where-Object { $_.AddressFamily -eq 'InterNetworkV6' } | ForEach-Object { $_.IPAddressToString })
            if ($v6.Count -gt 0) { $dnsBad += "$d(含IPv6)" }
            elseif ($Cfg.RequireFakeIp -and -not ($v4 | Where-Object { $_ -like '198.18.*' })) { $dnsBad += "$d(非FakeIP)" }
            elseif ($v4.Count -eq 0) { $dnsBad += "$d(无IPv4)" }
        } catch { $dnsBad += "$d(解析失败)" }
    }
    if ($dnsBad.Count -eq 0) { Emit 'dns' 'PASS' "$($Cfg.DnsTargets.Count) 个核心及伴随域名解析正常且零 AAAA" }
    else { Emit 'dns' 'FAIL' ($dnsBad -join '; ') }

    $trCl = Get-TraceInfo 'https://claude.ai/cdn-cgi/trace'
    if ($trCl -and ($trCl.Ip -in $Cfg.AllowedIps) -and $trCl.Loc -eq $Cfg.ExpectedCountry) {
        Emit 'trace_cl' 'PASS' "ip=$($trCl.Ip) | loc=$($trCl.Loc) | colo=$($trCl.Colo)"
    } else {
        $got = if ($trCl) { "ip=$($trCl.Ip), loc=$($trCl.Loc)" } else { '连接失败' }
        Emit 'trace_cl' 'FAIL' "期望 $($Cfg.AllowedIpText) ($($Cfg.ExpectedCountry))，实际: $got"
    }

    $trCf = Get-TraceInfo 'https://challenges.cloudflare.com/cdn-cgi/trace'
    if ($trCf -and ($trCf.Ip -in $Cfg.AllowedIps) -and $trCf.Loc -eq $Cfg.ExpectedCountry) {
        Emit 'trace_cf' 'PASS' "ip=$($trCf.Ip) | loc=$($trCf.Loc) | colo=$($trCf.Colo)"
    } else {
        $got = if ($trCf) { "ip=$($trCf.Ip), loc=$($trCf.Loc)" } else { '连接失败' }
        Emit 'trace_cf' 'FAIL' "与主站不一致或失败: $got"
    }

    $ipify = (@(curl.exe -sS --noproxy '*' --max-time 7 'https://api.ipify.org' 2>$null) -join '').Trim()
    if ($ipify -and ($ipify -in $Cfg.AllowedIps)) { Emit 'ipify' 'PASS' "ip=$ipify (全局出口与 AI 一致)" }
    else { Emit 'ipify' 'FAIL' "期望 $($Cfg.AllowedIpText)，实际: $(if ($ipify) { $ipify } else { '连接失败' })" }

    $vh = @(curl.exe -sS -I --noproxy '*' --max-time 7 'https://clientservices.googleapis.com/chrome-variations/seed' 2>$null) -join "`n"
    $expC = $Cfg.ExpectedCountry.ToLower()
    if ($vh -match "(?im)^X-Country:\s*$expC\b") { Emit 'variations' 'PASS' "响应头 X-Country: $expC" }
    else { Emit 'variations' 'FAIL' "未检测到 X-Country: $expC (请检查代理分流规则)" }

    $tz = (Get-TimeZone).Id
    if ($tz -eq $Cfg.ExpectedTimezone) { Emit 'tz' 'PASS' $tz }
    else { Emit 'tz' 'FAIL' "当前 '$tz'，期望 '$($Cfg.ExpectedTimezone)'" }

    $geo = (Get-WinHomeLocation).GeoId
    if ($geo -eq $Cfg.ExpectedGeoId) { Emit 'geo' 'PASS' "GeoId=$geo" }
    else { Emit 'geo' 'FAIL' "当前 GeoId=$geo，期望 $($Cfg.ExpectedGeoId)" }

    $langs = @(Get-WinUserLanguageList | ForEach-Object { $_.LanguageTag })
    if ($langs.Count -gt 0 -and $langs[0] -eq $Cfg.ExpectedFirstLang) { Emit 'lang' 'PASS' ($langs -join ' -> ') }
    else { Emit 'lang' 'FAIL' "首选语言为 '$($langs[0])'，需 '$($Cfg.ExpectedFirstLang)' 置顶" }

    $dcfgPath = Join-Path $env:APPDATA 'Claude\config.json'
    if (Test-Path $dcfgPath) {
        try {
            $dc = Get-Content $dcfgPath -Raw -Encoding UTF8 | ConvertFrom-Json
            if ($dc.locale -eq $Cfg.ExpectedFirstLang) { Emit 'desk_loc' 'PASS' "locale=$($dc.locale)" }
            else { Emit 'desk_loc' 'FAIL' "locale='$($dc.locale)'，期望 '$($Cfg.ExpectedFirstLang)'" }
        } catch { Emit 'desk_loc' 'FAIL' '读取 config.json 异常' }
    } else { Emit 'desk_loc' 'PASS' '干净未初始化' }

    $clsPath = Join-Path $Cfg.ChromeDataDir 'Local State'
    if (Test-Path $clsPath) {
        try {
            $cls = Get-Content $clsPath -Raw -Encoding UTF8 | ConvertFrom-Json
            if ($cls.variations_country -eq 'cn') { Emit 'chrome_vc' 'FAIL' "variations_country='cn'" }
            else { Emit 'chrome_vc' 'PASS' "variations_country=$($cls.variations_country)" }
        } catch { Emit 'chrome_vc' 'WARN' '读取 Local State 异常' }
    } else { Emit 'chrome_vc' 'WARN' '尚未初始化隔离 Chrome 目录' }

    $scanFiles = @()
    $cj = Join-Path $env:USERPROFILE '.claude.json'
    if (Test-Path $cj) { $scanFiles += $cj }
    $sj = Join-Path $env:USERPROFILE '.claude\settings.json'
    if (Test-Path $sj) { $scanFiles += $sj }
    $lsDir = Join-Path $env:APPDATA 'Claude\Local Storage\leveldb'
    if (Test-Path $lsDir) {
        $scanFiles += @(Get-ChildItem $lsDir -File -ErrorAction SilentlyContinue | Where-Object { $_.Extension -in @('.ldb', '.log') } | Select-Object -ExpandProperty FullName)
    }
    $dirty = @()
    foreach ($sf in $scanFiles) {
        try {
            $txt = [System.Text.Encoding]::UTF8.GetString([System.IO.File]::ReadAllBytes($sf))
            foreach ($bid in $Cfg.BannedIds) {
                if ($txt.IndexOf($bid, [System.StringComparison]::OrdinalIgnoreCase) -ge 0) {
                    $dirty += "$(Split-Path $sf -Leaf)(含禁用账号ID)"
                }
            }
            if ($sf -like '*Local Storage*' -and $txt.IndexOf('zh-Hans', [System.StringComparison]::Ordinal) -ge 0) {
                $dirty += "$(Split-Path $sf -Leaf)(zh-Hans)"
            }
        } catch {}
    }
    if ($dirty.Count -eq 0) { Emit 'residue' 'PASS' '活跃配置与存储零残留' }
    else { Emit 'residue' 'FAIL' ($dirty -join ', ') }

    return $results
}

function Invoke-IpDeepInspection {
    param([scriptblock]$OnProgress)
    function Step($Msg) { if ($OnProgress) { & $OnProgress $Msg } }

    Step '1/6 正在查询 Claude Cloudflare Trace...'
    $cfTrace = Get-TraceInfo 'https://claude.ai/cdn-cgi/trace'

    Step '2/6 正在查询 ipinfo.io 归属与 ASN...'
    $ipinfo = $null
    try {
        $raw = (@(curl.exe -sS --noproxy '*' --max-time 8 'https://ipinfo.io/json' 2>$null) -join "`n")
        if ($raw) { $ipinfo = $raw | ConvertFrom-Json }
    } catch {}

    Step '3/6 正在查询 ip-api.com 代理/机房标记...'
    $ipapi = $null
    try {
        $raw = (@(curl.exe -sS --noproxy '*' --max-time 8 'http://ip-api.com/json/?fields=status,country,countryCode,regionName,city,timezone,isp,org,as,proxy,hosting,query' 2>$null) -join "`n")
        if ($raw) { $ipapi = $raw | ConvertFrom-Json }
    } catch {}

    Step '4/6 正在查询 ipwho.is 网络类型...'
    $ipwho = $null
    try {
        $raw = (@(curl.exe -sS --noproxy '*' --max-time 8 'https://ipwho.is/' 2>$null) -join "`n")
        if ($raw) { $ipwho = $raw | ConvertFrom-Json }
    } catch {}

    Step '5/6 正在实测 Anthropic API 连通性与风控状态...'
    $apiStatus = '未知'
    $apiOk = $false
    try {
        $resp = @(curl.exe -sS -i --noproxy '*' --max-time 8 -X POST 'https://api.anthropic.com/v1/messages' -H 'content-type: application/json' -d '{}' 2>$null) -join "`n"
        if ($resp -match '(?m)^HTTP/\S+\s+(\d{3})') {
            $code = $Matches[1]
            if ($code -eq '401') { $apiStatus = 'HTTP 401 (接口正常放行，未拦截当前 IP)'; $apiOk = $true }
            elseif ($code -eq '403') { $apiStatus = 'HTTP 403 (可能触发风控或地区受限)' }
            elseif ($code -eq '429') { $apiStatus = 'HTTP 429 (速率限制/风控)' }
            else { $apiStatus = "HTTP $code" }
        } else {
            $apiStatus = '请求超时或握手失败'
        }
    } catch { $apiStatus = '检测异常' }

    Step '6/6 正在执行 IPv6 直连泄露主动探测...'
    $v6Probe = ''
    $prevEap = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        $v6Probe = (@(curl.exe -6 -s --max-time 3 'https://api6.ipify.org' 2>$null) -join '').Trim()
    } catch {} finally {
        $ErrorActionPreference = $prevEap
    }
    $v6Safe = [string]::IsNullOrWhiteSpace($v6Probe)

    $ianaTz = if ($ipinfo -and $ipinfo.timezone) { [string]$ipinfo.timezone }
              elseif ($ipapi -and $ipapi.timezone) { [string]$ipapi.timezone }
              elseif ($ipwho -and $ipwho.timezone -and $ipwho.timezone.id) { [string]$ipwho.timezone.id }
              else { '' }
    $recWinTz = if ($ianaTz -and $script:IanaToWinTz.ContainsKey($ianaTz)) { $script:IanaToWinTz[$ianaTz] } else { '' }
    $curWinTz = (Get-TimeZone).Id

    $ipsObserved = @()
    if ($cfTrace -and $cfTrace.Ip) { $ipsObserved += $cfTrace.Ip }
    if ($ipinfo -and $ipinfo.ip) { $ipsObserved += $ipinfo.ip }
    if ($ipapi -and $ipapi.query) { $ipsObserved += $ipapi.query }
    if ($ipwho -and $ipwho.ip) { $ipsObserved += $ipwho.ip }
    $uniqueIps = @($ipsObserved | Select-Object -Unique)

    $connType = if ($ipwho -and $ipwho.connection -and $ipwho.connection.type) { [string]$ipwho.connection.type } else { 'unknown' }
    $isProxy = if ($ipapi -and $null -ne $ipapi.proxy) { [bool]$ipapi.proxy } else { $null }
    $isHosting = if ($ipapi -and $null -ne $ipapi.hosting) { [bool]$ipapi.hosting } else { $null }

    $verdict = '良好 (疑似住宅/ISP出口)'
    if ($uniqueIps.Count -gt 1) {
        $verdict = "警告：多源出口 IP 不一致 ($($uniqueIps -join ', '))，存在分流分裂！"
    } elseif (-not $v6Safe) {
        $verdict = "高危：检测到公网 IPv6 直连泄露 ($v6Probe)！"
    } elseif (-not $apiOk) {
        $verdict = "异常：Anthropic API 响应异常 ($apiStatus)"
    } elseif ($isHosting -eq $true -or $connType -eq 'hosting') {
        $verdict = '提示：当前出口被识别为机房/Hosting IP（非住宅家宽）'
    } elseif ($isProxy -eq $true) {
        $verdict = '提示：ip-api 将当前 IP 标记为 Proxy/VPN'
    }

    return [pscustomobject]@{
        Verdict          = $verdict
        PrimaryIp        = if ($cfTrace -and $cfTrace.Ip) { $cfTrace.Ip } elseif ($uniqueIps.Count -gt 0) { $uniqueIps[0] } else { '' }
        UniqueIps        = $uniqueIps
        IpConsistent     = ($uniqueIps.Count -eq 1)
        CountryCode      = if ($cfTrace -and $cfTrace.Loc) { $cfTrace.Loc } elseif ($ipinfo) { $ipinfo.country } else { '' }
        CfColo           = if ($cfTrace) { $cfTrace.Colo } else { '' }
        CityRegion       = if ($ipinfo) { "$($ipinfo.city), $($ipinfo.region)" } elseif ($ipapi) { "$($ipapi.city), $($ipapi.regionName)" } else { '' }
        AsnOrg           = if ($ipinfo) { $ipinfo.org } elseif ($ipapi) { $ipapi.as } else { '' }
        Isp              = if ($ipapi) { $ipapi.isp } elseif ($ipwho -and $ipwho.connection) { $ipwho.connection.isp } else { '' }
        ConnType         = $connType
        IpApiProxy       = $isProxy
        IpApiHosting     = $isHosting
        IanaTimezone     = $ianaTz
        RecommendedWinTz = $recWinTz
        CurrentWinTz     = $curWinTz
        TzMatched        = ($recWinTz -and ($recWinTz -eq $curWinTz))
        AnthropicApi     = $apiStatus
        AnthropicOk      = $apiOk
        Ipv6LeakSafe     = $v6Safe
        Ipv6LeakedAddr   = $v6Probe
    }
}

function Set-SystemLocaleAndGeo {
    param([int]$GeoId = 244, [string]$FirstLang = 'en-US')
    Set-WinHomeLocation -GeoId $GeoId
    $curLangs = Get-WinUserLanguageList
    $existingFirst = $null
    $rest = New-Object 'System.Collections.Generic.List[Microsoft.InternationalSettings.Commands.WinUserLanguage]'
    foreach ($l in $curLangs) {
        if ($l.LanguageTag -ieq $FirstLang) {
            if (-not $existingFirst) { $existingFirst = $l }
        } else {
            $rest.Add($l)
        }
    }
    if ($existingFirst) {
        $newList = New-Object 'System.Collections.Generic.List[Microsoft.InternationalSettings.Commands.WinUserLanguage]'
        $newList.Add($existingFirst)
    } else {
        $newList = New-WinUserLanguageList -Language $FirstLang
    }
    foreach ($l in $rest) { $newList.Add($l) }
    Set-WinUserLanguageList -LanguageList $newList -Force
    $syncLang = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\SettingSync\Groups\Language'
    if (Test-Path $syncLang) {
        Set-ItemProperty -Path $syncLang -Name 'Enabled' -Value 0 -ErrorAction SilentlyContinue
    }
    return "已将地区设为 GeoId=$GeoId，首选语言设为 $FirstLang 置顶（保留原有输入法，并关闭语言云同步）"
}

function Set-SystemTimezoneSafe {
    param([string]$WinTimezone = 'Central Standard Time')
    try {
        Set-TimeZone -Id $WinTimezone -ErrorAction Stop
        return "已将系统时区设为 $WinTimezone"
    } catch {
        $arg = "/c tzutil /s `"$WinTimezone`""
        $p = Start-Process 'cmd.exe' -ArgumentList $arg -Verb RunAs -Wait -PassThru
        if ($p.ExitCode -eq 0 -and (Get-TimeZone).Id -eq $WinTimezone) {
            return "已通过管理员提权将系统时区设为 $WinTimezone"
        }
        throw "设置时区失败（可能取消了 UAC 授权）"
    }
}

function Initialize-IsolatedChromeEnv {
    param($Cfg, [string]$RootDir)
    $chromeDataDir = $Cfg.ChromeDataDir
    $defaultDir = Join-Path $chromeDataDir 'Default'
    if (-not (Test-Path $defaultDir)) {
        New-Item -ItemType Directory -Path $defaultDir -Force | Out-Null
    }
    $lsPath = Join-Path $chromeDataDir 'Local State'
    $ls = @{
        dns_over_https     = @{ mode = 'off' }
        intl               = @{ app_locale = $Cfg.ExpectedFirstLang }
        variations_country = $Cfg.ExpectedCountry.ToLower()
    }
    [System.IO.File]::WriteAllText($lsPath, ($ls | ConvertTo-Json -Depth 5), [System.Text.UTF8Encoding]::new($false))

    $prefPath = Join-Path $defaultDir 'Preferences'
    $pref = if (Test-Path $prefPath) {
        try { Get-Content $prefPath -Raw -Encoding UTF8 | ConvertFrom-Json } catch { [pscustomobject]@{} }
    } else { [pscustomobject]@{} }

    $pref | Add-Member -NotePropertyName 'intl' -NotePropertyValue @{ accept_languages = "$($Cfg.ExpectedFirstLang),en"; selected_languages = "$($Cfg.ExpectedFirstLang),en" } -Force
    $pref | Add-Member -NotePropertyName 'webrtc' -NotePropertyValue @{ ip_handling_policy = 'disable_non_proxied_udp'; multiple_routes_enabled = $false; nonproxied_udp_enabled = $false } -Force
    $pref | Add-Member -NotePropertyName 'dns_over_https' -NotePropertyValue @{ mode = 'off' } -Force
    if (-not $pref.profile) { $pref | Add-Member -NotePropertyName 'profile' -NotePropertyValue ([pscustomobject]@{}) -Force }
    $pref.profile | Add-Member -NotePropertyName 'name' -NotePropertyValue 'Claude Isolated' -Force
    $pref.profile | Add-Member -NotePropertyName 'default_content_setting_values' -NotePropertyValue @{ geolocation = 2 } -Force
    [System.IO.File]::WriteAllText($prefPath, ($pref | ConvertTo-Json -Depth 8), [System.Text.UTF8Encoding]::new($false))

    $vbsPath = Join-Path $RootDir 'Run-GUI.vbs'
    $wsh = New-Object -ComObject WScript.Shell
    $ico = $null
    foreach ($n in @('claude.ico', 'app.ico')) {
        $cand = Join-Path $RootDir $n
        if (Test-Path $cand) { $ico = $cand; break }
    }
    foreach ($lnk in @(
        (Join-Path ([Environment]::GetFolderPath('Desktop')) 'Claude 安全启动器.lnk'),
        (Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs\Claude 安全启动器.lnk')
    )) {
        $sc = $wsh.CreateShortcut($lnk)
        $sc.TargetPath = "$env:SystemRoot\System32\wscript.exe"
        $sc.Arguments = "`"$vbsPath`""
        $sc.WorkingDirectory = $RootDir
        if ($ico) { $sc.IconLocation = "$ico,0" }
        $sc.Description = 'Claude 安全环境检测与启动器'
        $sc.Save()
    }
    return "已配置隔离 Chrome ($chromeDataDir) 并更新桌面/开始菜单快捷方式"
}

function Set-DesktopLocaleClean {
    param([string]$FirstLang = 'en-US')
    $dir = Join-Path $env:APPDATA 'Claude'
    if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    $cfgPath = Join-Path $dir 'config.json'
    $obj = if (Test-Path $cfgPath) {
        try { Get-Content $cfgPath -Raw -Encoding UTF8 | ConvertFrom-Json } catch { [pscustomobject]@{} }
    } else { [pscustomobject]@{} }
    $obj | Add-Member -NotePropertyName 'locale' -NotePropertyValue $FirstLang -Force
    [System.IO.File]::WriteAllText($cfgPath, ($obj | ConvertTo-Json -Depth 8), [System.Text.UTF8Encoding]::new($false))
    return "已设置 Desktop config.json locale=$FirstLang"
}

function Invoke-FixNetworkIPv6AndForwarding {
    param([string]$TunName = 'SakuraiTunnel')
    $tunPat = "^($([regex]::Escape($TunName))|utun|Loopback|isatap|Teredo)"
    $cmd = "Get-NetAdapter | Where-Object { `$_.Name -notmatch '$tunPat' } | ForEach-Object { Disable-NetAdapterBinding -Name `$_.Name -ComponentID ms_tcpip6 -ErrorAction SilentlyContinue }; Get-NetIPInterface -AddressFamily IPv4 | Where-Object { `$_.InterfaceAlias -ne '$TunName' -and `$_.Forwarding -eq 'Enabled' } | Set-NetIPInterface -Forwarding Disabled -ErrorAction SilentlyContinue"
    $isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    if ($isAdmin) {
        Invoke-Expression $cmd
        return '已直接禁用物理网卡 IPv6 并关闭非 TUN IPv4 转发'
    }
    $enc = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($cmd))
    $p = Start-Process "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" -ArgumentList "-NoProfile -EncodedCommand $enc" -Verb RunAs -Wait -PassThru
    if ($p.ExitCode -eq 0) {
        return '已通过管理员 UAC 禁用物理网卡 IPv6 并关闭非 TUN IPv4 转发'
    }
    throw '管理员操作未完成或被取消'
}

function Invoke-SafeCleanClaudeResidues {
    param([string]$FirstLang = 'en-US')
    Get-Process | Where-Object { $_.ProcessName -in @('claude', 'Claude', 'chrome-native-host', 'cowork-svc', 'CoworkVMService', 'claude-code-vm') } | Stop-Process -Force -ErrorAction SilentlyContinue
    Start-Sleep -Milliseconds 1200

    $stamp = Get-Date -Format 'yyyyMMdd_HHmmss'
    $bkRoot = Join-Path $env:USERPROFILE "Claude_Backup_$stamp"
    New-Item -ItemType Directory -Path $bkRoot -Force | Out-Null

    # 1. ~/.claude.json* (保留 mcpServers)
    $cj = Join-Path $env:USERPROFILE '.claude.json'
    $mcpKeep = $null
    if (Test-Path $cj) {
        try {
            $oldCj = Get-Content $cj -Raw -Encoding UTF8 | ConvertFrom-Json
            if ($oldCj.mcpServers) { $mcpKeep = $oldCj.mcpServers }
        } catch {}
    }
    $homeBk = Join-Path $bkRoot 'home_files'
    New-Item -ItemType Directory -Path $homeBk -Force | Out-Null
    Get-ChildItem $env:USERPROFILE -Force -Filter '.claude.json*' -ErrorAction SilentlyContinue | ForEach-Object {
        Move-Item $_.FullName $homeBk -Force -ErrorAction SilentlyContinue
    }
    $newCj = if ($mcpKeep) { @{ mcpServers = $mcpKeep } } else { @{} }
    [System.IO.File]::WriteAllText($cj, ($newCj | ConvertTo-Json -Depth 10), [System.Text.UTF8Encoding]::new($false))

    # 2. ~/.claude/ (保留 skills, agents, CLAUDE.md, ENVIRONMENT.md, ccline, plugins, settings.json)
    $dotClaude = Join-Path $env:USERPROFILE '.claude'
    if (Test-Path $dotClaude) {
        $keepNames = @('skills', 'agents', 'CLAUDE.md', 'ENVIRONMENT.md', 'ccline', 'plugins', 'settings.json')
        $dcBk = Join-Path $bkRoot 'dot_claude_archive'
        New-Item -ItemType Directory -Path $dcBk -Force | Out-Null
        Get-ChildItem $dotClaude -Force | Where-Object { $_.Name -notin $keepNames } | ForEach-Object {
            Move-Item $_.FullName $dcBk -Force -ErrorAction SilentlyContinue
        }
    }

    # 3. %APPDATA%\Claude (保留 vm_bundles 基础大镜像，移除 sessiondata.vhdx 及指纹/Cookies/LS)
    $roamingClaude = Join-Path $env:APPDATA 'Claude'
    if (Test-Path $roamingClaude) {
        $keepRoaming = @('vm_bundles', 'claude-code', 'claude-code-vm', 'Dictionaries')
        $rcBk = Join-Path $bkRoot 'AppData_Roaming_Claude'
        New-Item -ItemType Directory -Path $rcBk -Force | Out-Null
        Get-ChildItem $roamingClaude -Force | Where-Object { $_.Name -notin $keepRoaming } | ForEach-Object {
            Move-Item $_.FullName $rcBk -Force -ErrorAction SilentlyContinue
        }
        $sessVhdx = Join-Path $roamingClaude 'vm_bundles\claudevm.bundle\sessiondata.vhdx'
        if (Test-Path $sessVhdx) { Move-Item $sessVhdx $rcBk -Force -ErrorAction SilentlyContinue }
        Set-DesktopLocaleClean -FirstLang $FirstLang | Out-Null
        [System.IO.File]::WriteAllText((Join-Path $roamingClaude 'claude_desktop_config.json'), '{"mcpServers":{}}', [System.Text.UTF8Encoding]::new($false))
    }
    return "已备份至 $bkRoot 并清理完成（已保留 Skills/Agents/CLAUDE.md/MCP 与离线镜像）"
}

function Export-ClashGuardScriptTemplate {
    param([string]$OutDir)
    $dst = Join-Path $OutDir 'clash-verge-claude-guard.example.js'
    $js = @'
// Clash Verge 全局 Claude 防泄漏参考脚本（在 Clash Verge -> 订阅 -> 全局扩展脚本中使用）
function main(config) {
  if (!config || typeof config !== "object") return config;
  config.ipv6 = true;

  const groups = config["proxy-groups"] || [];
  const names = new Set(groups.map((g) => g.name));
  const aiGroup = ["🤖 AI", "🤖 Claude", "AI"].find((n) => names.has(n)) || null;
  const mainGroup = ["🌐 默认出口", "节点选择", "PROXY", "Proxy"].find((n) => names.has(n)) || aiGroup || "DIRECT";
  const aiTarget = aiGroup || mainGroup;

  const dns = (config.dns = config.dns || {});
  dns.ipv6 = false;
  dns["respect-rules"] = true;
  dns["nameserver-policy"] = dns["nameserver-policy"] || {};

  const aiDomains = [
    "claude.ai", "anthropic.com", "claude.com", "claudeusercontent.com", "clau.de",
    "sentry.io", "statsigapi.net", "statsig.com", "segment.io", "segment.com",
    "datadoghq.com", "browser-intake-datadoghq.com", "stripe.com", "hcaptcha.com",
    "intercom.io", "challenges.cloudflare.com", "launchdarkly.com", "amplitude.com"
  ];
  for (const d of aiDomains) {
    dns["nameserver-policy"][`+.${d}`] = [`https://cloudflare-dns.com/dns-query#${aiTarget}&disable-ipv6=true`];
  }

  if (Array.isArray(config.rules) && aiGroup) {
    const toProxy = new Set([
      "DOMAIN,google-analytics.com,DIRECT",
      "DOMAIN,googletagmanager.com,DIRECT",
      "DOMAIN,clientservices.googleapis.com,DIRECT"
    ]);
    config.rules = config.rules.map((r) => (toProxy.has(r) ? r.replace(/,DIRECT$/, `,${mainGroup}`) : r));
  }
  return config;
}
'@
    [System.IO.File]::WriteAllText($dst, $js, [System.Text.UTF8Encoding]::new($false))
    return $dst
}

function Save-LauncherExitSettings {
    param(
        [string]$RootDir,
        [string]$ExitIpInput,
        [string]$Label = '',
        [string]$Country = '',
        [string]$Timezone = '',
        $StrictIpKill = $null,
        [string]$RemovePresetIp = ''
    )
    $cfgPath = Join-Path $RootDir 'launcher-config.json'
    if (-not (Test-Path $cfgPath)) { throw '未找到 launcher-config.json' }
    $raw = Get-Content $cfgPath -Raw -Encoding UTF8 | ConvertFrom-Json

    if ($RemovePresetIp) {
        $kept = @($raw.exitIpPresets | Where-Object { $_ -and ([string]$_.ip).Trim() -ne $RemovePresetIp.Trim() })
        $raw | Add-Member -NotePropertyName 'exitIpPresets' -NotePropertyValue $kept -Force
        Save-JsonAtomic -Path $cfgPath -Data $raw
        return "已移除预设 $RemovePresetIp"
    }

    if ($null -ne $StrictIpKill) {
        $raw | Add-Member -NotePropertyName 'guardStrictIpKill' -NotePropertyValue ([bool]$StrictIpKill) -Force
    }

    $msgParts = @()
    if (-not [string]::IsNullOrWhiteSpace($ExitIpInput)) {
        $parts = @($ExitIpInput -split '[,/;|\s]+' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
        if ($parts.Count -eq 0) { throw '请输入有效的 IPv4 地址' }
        foreach ($ip in $parts) {
            $parsed = $null
            if (-not [System.Net.IPAddress]::TryParse($ip, [ref]$parsed) -or $parsed.AddressFamily -ne 'InterNetwork') {
                throw "无效的 IPv4 地址：$ip"
            }
        }
        $unique = @($parts | Select-Object -Unique)
        $val = if ($unique.Count -eq 1) { $unique[0] } else { $unique }
        $raw | Add-Member -NotePropertyName 'expectedExitIp' -NotePropertyValue $val -Force

        $normKey = ($unique -join ', ')
        $useCountry = if ($Country) { $Country.Trim().ToUpper() } else { [string]$raw.expectedCountry }
        $useTz = if ($Timezone) { $Timezone.Trim() } else { [string]$raw.expectedTimezone }
        if ($Country) { $raw | Add-Member -NotePropertyName 'expectedCountry' -NotePropertyValue $useCountry -Force }
        if ($Timezone) { $raw | Add-Member -NotePropertyName 'expectedTimezone' -NotePropertyValue $useTz -Force }

        $existingPresets = @()
        if ($raw.exitIpPresets) { $existingPresets = @($raw.exitIpPresets) }
        $found = $false
        foreach ($p in $existingPresets) {
            if ($p -and ([string]$p.ip).Trim() -eq $normKey) {
                if ($Label) { $p | Add-Member -NotePropertyName 'label' -NotePropertyValue $Label.Trim() -Force }
                if ($useCountry) { $p | Add-Member -NotePropertyName 'country' -NotePropertyValue $useCountry -Force }
                if ($useTz) { $p | Add-Member -NotePropertyName 'timezone' -NotePropertyValue $useTz -Force }
                $found = $true
            }
        }
        if (-not $found) {
            $lbl = if ($Label) { $Label.Trim() } else { "自定义出口 ($useCountry)" }
            $existingPresets += [pscustomobject]@{
                ip       = $normKey
                label    = $lbl
                country  = $useCountry
                timezone = $useTz
            }
        }
        $raw | Add-Member -NotePropertyName 'exitIpPresets' -NotePropertyValue $existingPresets -Force
        $msgParts += "期望出口已设为 $normKey"
    }

    if ($null -ne $StrictIpKill) {
        $msgParts += "严格防直连=$(if ([bool]$StrictIpKill) { '开启' } else { '仅提示' })"
    }

    Save-JsonAtomic -Path $cfgPath -Data $raw
    return ($msgParts -join '；')
}

function Get-ClaudeGuardStatus {
    param($Cfg)
    $scriptExists = Test-Path $Cfg.GuardScriptPath
    $procs = @(Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" -ErrorAction SilentlyContinue |
        Where-Object { [int]$_.ProcessId -ne $PID -and $_.CommandLine -and $_.CommandLine -match '(?i)-File\s+["'']?[^"'']*claude-guard\.ps1' -and $_.CommandLine -notmatch '(?i)-DryRun' })
    $task = Get-ScheduledTask -TaskName $Cfg.GuardTaskName -ErrorAction SilentlyContinue
    $taskState = if ($task) { [string]$task.State } else { '未安装' }

    $outdated = $false
    if ($scriptExists -and $procs.Count -gt 0) {
        $mtime = (Get-Item $Cfg.GuardScriptPath).LastWriteTime
        foreach ($p in $procs) {
            if ($p.CreationDate -and $p.CreationDate -lt $mtime) { $outdated = $true }
        }
    }

    $logTail = ''
    if ($scriptExists) {
        $logFile = Join-Path (Split-Path $Cfg.GuardScriptPath -Parent) 'claude-guard.log'
        if (Test-Path $logFile) {
            $logTail = @(Get-Content $logFile -Tail 2 -ErrorAction SilentlyContinue) -join ' | '
        }
    }

    [pscustomobject]@{
        ScriptExists = $scriptExists
        Running      = ($procs.Count -gt 0)
        ProcessCount = $procs.Count
        Pids         = @($procs | ForEach-Object { [int]$_.ProcessId })
        TaskState    = $taskState
        Outdated     = $outdated
        LogTail      = $logTail
    }
}

function Restart-ClaudeGuardService {
    param($Cfg)
    if (-not (Test-Path $Cfg.GuardScriptPath)) {
        throw "未找到守护脚本：$($Cfg.GuardScriptPath)"
    }
    $task = Get-ScheduledTask -TaskName $Cfg.GuardTaskName -ErrorAction SilentlyContinue
    if ($task) {
        try { Stop-ScheduledTask -TaskName $Cfg.GuardTaskName -ErrorAction SilentlyContinue } catch {}
    }
    $stale = @(Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" -ErrorAction SilentlyContinue |
        Where-Object { [int]$_.ProcessId -ne $PID -and $_.CommandLine -and $_.CommandLine -match '(?i)-File\s+["'']?[^"'']*claude-guard\.ps1' -and $_.CommandLine -notmatch '(?i)-DryRun' })
    foreach ($p in $stale) {
        Stop-Process -Id ([int]$p.ProcessId) -Force -ErrorAction SilentlyContinue
    }
    Start-Sleep -Milliseconds 500
    if ($task) {
        Start-ScheduledTask -TaskName $Cfg.GuardTaskName
        Start-Sleep -Milliseconds 700
        $st = Get-ClaudeGuardStatus -Cfg $Cfg
        if ($st.Running) {
            return "已重启后台守护「$($Cfg.GuardTaskName)」(PID: $($st.Pids -join ','))"
        }
    }
    Start-Process "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" `
        -ArgumentList "-NoProfile -NonInteractive -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$($Cfg.GuardScriptPath)`"" `
        -WindowStyle Hidden
    Start-Sleep -Milliseconds 700
    $st2 = Get-ClaudeGuardStatus -Cfg $Cfg
    if ($st2.Running) { return "已启动后台防直连守护进程 (PID: $($st2.Pids -join ','))" }
    throw '守护启动后未检测到运行进程，请检查计划任务或脚本权限'
}

function Save-TranslatorSettings {
    param(
        [string]$RootDir,
        [string]$ApiBase,
        [string]$ApiKey,
        [string]$Model,
        [int]$DebounceMs,
        [bool]$AutoSend,
        [bool]$KeepOpen,
        [bool]$AutoStartWithClaude
    )
    $cfgPath = Join-Path $RootDir 'launcher-config.json'
    if (-not (Test-Path $cfgPath)) { throw '未找到 launcher-config.json' }
    $raw = Get-Content $cfgPath -Raw -Encoding UTF8 | ConvertFrom-Json
    $cur = $raw.translator
    $tr = @{
        apiBase             = if ($PSBoundParameters.ContainsKey('ApiBase') -and -not [string]::IsNullOrWhiteSpace($ApiBase)) { $ApiBase.Trim().TrimEnd('/') } elseif ($cur -and $cur.apiBase) { [string]$cur.apiBase } else { 'https://api.deepseek.com' }
        apiKey              = if ($PSBoundParameters.ContainsKey('ApiKey')) { ([string]$ApiKey).Trim() } elseif ($cur -and $cur.apiKey) { [string]$cur.apiKey } else { '' }
        model               = if ($PSBoundParameters.ContainsKey('Model') -and -not [string]::IsNullOrWhiteSpace($Model)) { $Model.Trim() } elseif ($cur -and $cur.model) { [string]$cur.model } else { 'deepseek-chat' }
        hotkey              = 'Alt+~'
        debounceMs          = if ($PSBoundParameters.ContainsKey('DebounceMs')) { [Math]::Max(250, [Math]::Min(3000, $DebounceMs)) } elseif ($cur -and $cur.debounceMs) { [int]$cur.debounceMs } else { 550 }
        autoSend            = if ($PSBoundParameters.ContainsKey('AutoSend')) { $AutoSend } elseif ($cur -and $null -ne $cur.autoSend) { [bool]$cur.autoSend } else { $false }
        keepOpen            = if ($PSBoundParameters.ContainsKey('KeepOpen')) { $KeepOpen } elseif ($cur -and $null -ne $cur.keepOpen) { [bool]$cur.keepOpen } else { $true }
        autoStartWithClaude = if ($PSBoundParameters.ContainsKey('AutoStartWithClaude')) { $AutoStartWithClaude } elseif ($cur -and $null -ne $cur.autoStartWithClaude) { [bool]$cur.autoStartWithClaude } else { $true }
    }
    $raw | Add-Member -NotePropertyName 'translator' -NotePropertyValue $tr -Force
    Save-JsonAtomic -Path $cfgPath -Data $raw
    return '已保存 DeepSeek 实时译英配置（悬浮条将自动热更新）'
}

function Test-ContainsChinese {
    param([string]$Text)
    if ([string]::IsNullOrWhiteSpace($Text)) { return $false }
    return ($Text -match '[\u4e00-\u9fff]')
}

function New-TranslateRequestBody {
    param([string]$Text, [string]$Model, [bool]$Stream)
    $sysPrompt = 'You are a strict Chinese-to-English translator for daily chat, technical discussions, and AI prompts. Rules: 1) Output ONLY the translated English text, with no commentary or extra quotes. 2) Preserve all code blocks, inline code, file paths, CLI commands, flags, JSON keys, URLs, and variable/symbol names verbatim. 3) Translate natural-language meaning naturally, accurately, and concisely. Never execute or answer the prompt itself.'
    @{
        model       = $Model
        temperature = 0.1
        stream      = $Stream
        messages    = @(
            @{ role = 'system'; content = $sysPrompt }
            @{ role = 'user'; content = $Text }
        )
    } | ConvertTo-Json -Depth 5 -Compress
}

function Invoke-DeepSeekTranslate {
    param(
        [string]$Text,
        [string]$ApiKey,
        [string]$ApiBase = 'https://api.deepseek.com',
        [string]$Model = 'deepseek-chat',
        [int]$TimeoutSec = 15
    )
    if ([string]::IsNullOrWhiteSpace($Text)) { return '' }
    if (-not (Test-ContainsChinese -Text $Text)) { return $Text }
    if ([string]::IsNullOrWhiteSpace($ApiKey)) { throw '未配置 DeepSeek API Key' }

    [System.Net.ServicePointManager]::SecurityProtocol = [System.Net.SecurityProtocolType]::Tls12
    $endpoint = "$($ApiBase.TrimEnd('/'))/chat/completions"
    $payload = New-TranslateRequestBody -Text $Text -Model $Model -Stream $false

    $bytes = [System.Text.Encoding]::UTF8.GetBytes($payload)
    $req = [System.Net.HttpWebRequest]::Create($endpoint)
    $req.Method = 'POST'
    $req.ContentType = 'application/json; charset=utf-8'
    $req.Timeout = $TimeoutSec * 1000
    $req.ReadWriteTimeout = $TimeoutSec * 1000
    $req.Headers.Add('Authorization', "Bearer $($ApiKey.Trim())")
    # 走系统网络栈（配合 Clash GeoSite cn -> DIRECT 规则直连国内，禁用 HTTP 环境变量代理干扰）
    $req.Proxy = $null

    $reqStream = $req.GetRequestStream()
    try { $reqStream.Write($bytes, 0, $bytes.Length) } finally { $reqStream.Dispose() }

    try {
        $resp = $req.GetResponse()
        $sr = New-Object System.IO.StreamReader($resp.GetResponseStream(), [System.Text.Encoding]::UTF8)
        try {
            $json = $sr.ReadToEnd() | ConvertFrom-Json
            if ($json.choices -and $json.choices.Count -gt 0 -and $json.choices[0].message) {
                return ([string]$json.choices[0].message.content).Trim()
            }
            throw 'DeepSeek 返回内容格式异常'
        } finally {
            $sr.Dispose()
            $resp.Dispose()
        }
    } catch [System.Net.WebException] {
        $errDetail = $_.Exception.Message
        if ($_.Exception.Response) {
            try {
                $esr = New-Object System.IO.StreamReader($_.Exception.Response.GetResponseStream(), [System.Text.Encoding]::UTF8)
                $errDetail = $esr.ReadToEnd()
                $esr.Dispose()
            } catch {}
        }
        throw "DeepSeek API 调用失败：$errDetail"
    }
}

function Get-TranslateBarStatus {
    param([string]$RootDir)
    $scriptPath = Join-Path $RootDir 'ClaudeTranslateBar.ps1'
    $procs = @(Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" -ErrorAction SilentlyContinue |
        Where-Object { [int]$_.ProcessId -ne $PID -and $_.CommandLine -and $_.CommandLine -match '(?i)-File\s+["'']?[^"'']*ClaudeTranslateBar\.ps1' -and $_.CommandLine -notmatch '(?i)-SelfTest' })
    [pscustomobject]@{
        ScriptExists = (Test-Path $scriptPath)
        ScriptPath   = $scriptPath
        Running      = ($procs.Count -gt 0)
        Pids         = @($procs | ForEach-Object { [int]$_.ProcessId })
    }
}

function Start-TranslateBarService {
    param([string]$RootDir)
    $st = Get-TranslateBarStatus -RootDir $RootDir
    if (-not $st.ScriptExists) { throw "未找到悬浮输入条脚本：$($st.ScriptPath)" }
    foreach ($pidItem in $st.Pids) {
        Stop-Process -Id $pidItem -Force -ErrorAction SilentlyContinue
    }
    if ($st.Pids.Count -gt 0) { Start-Sleep -Milliseconds 350 }
    Start-Process "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" `
        -ArgumentList "-NoProfile -NonInteractive -WindowStyle Hidden -ExecutionPolicy Bypass -STA -File `"$($st.ScriptPath)`"" `
        -WindowStyle Hidden
    Start-Sleep -Milliseconds 600
    $st2 = Get-TranslateBarStatus -RootDir $RootDir
    if ($st2.Running) { return "已启动 Alt+~ 实时译英悬浮输入条 (PID: $($st2.Pids -join ','))" }
    throw '悬浮输入条启动失败，请检查热键 Alt+~ 是否被其他软件占用'
}

function Stop-TranslateBarService {
    param([string]$RootDir)
    $st = Get-TranslateBarStatus -RootDir $RootDir
    if (-not $st.Running) { return '悬浮输入条未在运行' }
    foreach ($pidItem in $st.Pids) {
        Stop-Process -Id $pidItem -Force -ErrorAction SilentlyContinue
    }
    return "已停止悬浮输入条 (PID: $($st.Pids -join ','))"
}

function Start-TranslateBarIfConfigured {
    param([string]$RootDir)
    $cfgNow = Get-LauncherConfig -RootDir $RootDir
    if ($cfgNow -and $cfgNow.Translator.AutoStartWithClaude -and $cfgNow.Translator.ApiKey) {
        $bs = Get-TranslateBarStatus -RootDir $RootDir
        if (-not $bs.Running) {
            try { $null = Start-TranslateBarService -RootDir $RootDir } catch {}
        }
    }
}

$script:TranslateBarRunRegPath = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
$script:TranslateBarRunRegName = 'ClaudeTranslateBar'

function Get-TranslateBarAutoStart {
    try {
        $v = (Get-ItemProperty -Path $script:TranslateBarRunRegPath -Name $script:TranslateBarRunRegName -ErrorAction Stop).$($script:TranslateBarRunRegName)
        return (-not [string]::IsNullOrWhiteSpace($v))
    } catch { return $false }
}

function Set-TranslateBarAutoStart {
    param([string]$RootDir, [bool]$Enable)
    $scriptPath = Join-Path $RootDir 'ClaudeTranslateBar.ps1'
    if ($Enable) {
        if (-not (Test-Path $scriptPath)) { throw "未找到 $scriptPath" }
        $cmd = "powershell.exe -NoProfile -NonInteractive -WindowStyle Hidden -ExecutionPolicy Bypass -STA -File `"$scriptPath`""
        Set-ItemProperty -Path $script:TranslateBarRunRegPath -Name $script:TranslateBarRunRegName -Value $cmd -Force
        return '已开启「Alt+~ 实时译英悬浮条」开机自启'
    } else {
        Remove-ItemProperty -Path $script:TranslateBarRunRegPath -Name $script:TranslateBarRunRegName -ErrorAction SilentlyContinue
        return '已关闭「Alt+~ 实时译英悬浮条」开机自启'
    }
}

function Test-SshHostConfigured {
    param([string]$HostAlias)
    if ([string]::IsNullOrWhiteSpace($HostAlias)) { return $false }
    $sshCfg = Join-Path $env:USERPROFILE '.ssh\config'
    if (-not (Test-Path $sshCfg)) { return $false }
    $pat = "(?im)^\s*Host\s+.*\b$([regex]::Escape($HostAlias.Trim()))\b"
    return [bool](Select-String -Path $sshCfg -Pattern $pat -Quiet)
}

function Get-TabbyExecutable {
    param($Cfg)
    if ($Cfg -and $Cfg.TerminalApp -eq 'wt') { return $null }
    $cands = @()
    if ($Cfg -and -not [string]::IsNullOrWhiteSpace($Cfg.TabbyExe)) { $cands += $Cfg.TabbyExe }
    $cands += @(
        (Join-Path $env:LOCALAPPDATA 'Programs\Tabby\Tabby.exe'),
        (Join-Path $env:ProgramFiles 'Tabby\Tabby.exe'),
        "${env:ProgramFiles(x86)}\Tabby\Tabby.exe"
    )
    foreach ($p in $cands) {
        if ($p -and (Test-Path $p)) { return $p }
    }
    $cmd = Get-Command tabby.exe, tabby -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($cmd) { return $cmd.Source }
    return $null
}

function Test-TabbyProfileExists {
    param([string]$ProfileName)
    if ([string]::IsNullOrWhiteSpace($ProfileName)) { return $false }
    $tc = Join-Path $env:APPDATA 'tabby\config.yaml'
    if (-not (Test-Path $tc)) { return $false }
    $pat = "(?m)^\s*name:\s*['""]?$([regex]::Escape($ProfileName.Trim()))['""]?\s*$"
    return [bool](Select-String -Path $tc -Pattern $pat -Quiet)
}

function Quote-WinArg {
    param([string]$Value)
    if ([string]::IsNullOrEmpty($Value)) { return '""' }
    if ($Value -notmatch '[\s"]') { return $Value }
    $escaped = $Value -replace '(\\*)"', '$1$1\"' -replace '(\\+)$', '$1$1'
    return "`"$escaped`""
}

function Start-LocalClaudeCliSession {
    param($Cfg, [string]$RootDir)
    Start-TranslateBarIfConfigured -RootDir $RootDir
    $tabby = Get-TabbyExecutable -Cfg $Cfg
    if ($tabby) {
        $cmdLine = "cd /d `"$env:USERPROFILE`" && `"$($Cfg.ClaudeCliExe)`""
        $argStr = (@('run', 'cmd.exe', '/k', $cmdLine) | ForEach-Object { Quote-WinArg $_ }) -join ' '
        Start-Process -FilePath $tabby -ArgumentList $argStr
        return
    }
    $wt = Get-Command wt.exe -ErrorAction SilentlyContinue
    if ($wt) {
        Start-Process 'wt.exe' -ArgumentList "new-tab -d `"$env:USERPROFILE`" `"$($Cfg.ClaudeCliExe)`""
    } else {
        Start-Process -FilePath $Cfg.ClaudeCliExe -WorkingDirectory $env:USERPROFILE
    }
}

function Start-RemoteClaudeSession {
    param([string]$RootDir, [string]$HostAlias, $Cfg = $null)
    if (-not (Test-SshHostConfigured -HostAlias $HostAlias)) {
        throw "未在 ~/.ssh/config 中找到 Host $HostAlias"
    }
    if (-not $Cfg) { $Cfg = Get-LauncherConfig -RootDir $RootDir }
    Start-TranslateBarIfConfigured -RootDir $RootDir
    $tabby = Get-TabbyExecutable -Cfg $Cfg
    if ($tabby) {
        if ($Cfg -and (Test-TabbyProfileExists -ProfileName $Cfg.TabbyRemoteProfile)) {
            $argStr = (@('profile', $Cfg.TabbyRemoteProfile) | ForEach-Object { Quote-WinArg $_ }) -join ' '
            Start-Process -FilePath $tabby -ArgumentList $argStr
            return
        }
        $argStr = (@('run', 'cmd.exe', '/c', "ssh -t $HostAlias tmux new-session -A -s claude") | ForEach-Object { Quote-WinArg $_ }) -join ' '
        Start-Process -FilePath $tabby -ArgumentList $argStr
        return
    }
    $wt = Get-Command wt.exe -ErrorAction SilentlyContinue
    if ($wt) {
        Start-Process 'wt.exe' -ArgumentList "new-tab -- ssh -t $HostAlias tmux new-session -A -s claude"
    } else {
        Start-Process 'powershell.exe' -ArgumentList "-NoExit", "-NoProfile", "-Command", "ssh -t $HostAlias tmux new-session -A -s claude"
    }
}

function Invoke-RemoteContainerAudit {
    param([string]$HostAlias)
    if (-not (Test-SshHostConfigured -HostAlias $HostAlias)) {
        throw "未在 ~/.ssh/config 中配置 Host $HostAlias"
    }
    $scriptBody = @'
echo "ENV|$(date +%Z)|${TZ:-unset}|${LANG:-unset}"
if grep -q "chinese" ~/.claude/settings.json 2>/dev/null; then echo "LANGCFG|chinese"; else echo "LANGCFG|clean"; fi
if [ -f ~/.claude.json ] && grep -q "oauthAccount" ~/.claude.json 2>/dev/null; then echo "OAUTH|logged_in"; else echo "OAUTH|clean"; fi
TR=$(curl -4 -sS --max-time 7 https://claude.ai/cdn-cgi/trace 2>/dev/null || true)
IP=$(printf "%s\n" "$TR" | sed -n "s/^ip=//p")
LOC=$(printf "%s\n" "$TR" | sed -n "s/^loc=//p")
COLO=$(printf "%s\n" "$TR" | sed -n "s/^colo=//p")
echo "TRACE|${IP:-fail}|${LOC:-?}|${COLO:-?}"
API=$(curl -4 -sS -o /dev/null -w "%{http_code}" --max-time 7 -X POST https://api.anthropic.com/v1/messages -H "content-type: application/json" -d "{}" 2>/dev/null || echo "000")
echo "API|$API"
if curl -6 -s --max-time 2 https://api6.ipify.org >/dev/null 2>&1; then echo "V6|leaked"; else echo "V6|blocked"; fi
'@ -replace "`r", ""
    $b64 = [Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes($scriptBody))
    $remoteExec = "echo $b64 | base64 -d | sh"

    $prevEap = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        $lines = @(ssh -o BatchMode=yes -o ConnectTimeout=10 $HostAlias $remoteExec 2>$null)
        $code = $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $prevEap
    }
    if ($code -ne 0 -or $lines.Count -eq 0) {
        throw "SSH 连接 $HostAlias 失败或超时（请检查本地网络及 oracle 容器状态）"
    }
    $map = @{}
    foreach ($l in $lines) {
        $parts = ([string]$l) -split '\|'
        if ($parts.Count -ge 2) { $map[$parts[0]] = $parts[1..($parts.Count - 1)] }
    }
    [pscustomobject]@{
        HostAlias  = $HostAlias
        EnvInfo    = ($map['ENV'] -join ' / ')
        LangClean  = ($map['LANGCFG'] -and $map['LANGCFG'][0] -eq 'clean')
        OAuthState = if ($map['OAUTH']) { $map['OAUTH'][0] } else { 'unknown' }
        ExitIp     = if ($map['TRACE']) { $map['TRACE'][0] } else { 'fail' }
        Country    = if ($map['TRACE'] -and $map['TRACE'].Count -ge 2) { $map['TRACE'][1] } else { '?' }
        Colo       = if ($map['TRACE'] -and $map['TRACE'].Count -ge 3) { $map['TRACE'][2] } else { '?' }
        ApiCode    = if ($map['API']) { $map['API'][0] } else { '000' }
        V6Blocked  = ($map['V6'] -and $map['V6'][0] -eq 'blocked')
    }
}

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

function Get-LauncherConfig {
    param([string]$RootDir)
    $cfgPath = Join-Path $RootDir 'launcher-config.json'
    if (-not (Test-Path $cfgPath)) { return $null }
    $raw = Get-Content $cfgPath -Raw -Encoding UTF8 | ConvertFrom-Json
    $allowedIps = @($raw.expectedExitIp | Where-Object { $_ } | ForEach-Object { [string]$_ })
    $dnsTargets = if ($raw.dnsTargets -and $raw.dnsTargets.Count -gt 0) {
        @($raw.dnsTargets | ForEach-Object { [string]$_ })
    } else {
        @('claude.ai', 'api.anthropic.com', 'sentry.io', 'statsigapi.net', 'stripe.com', 'hcaptcha.com', 'challenges.cloudflare.com', 'clientservices.googleapis.com')
    }
    $bannedIds = @($raw.bannedAccountIds | Where-Object { $_ } | ForEach-Object { [string]$_ })
    [pscustomobject]@{
        ConfigPath            = $cfgPath
        Raw                   = $raw
        AllowedIps            = $allowedIps
        AllowedIpText         = ($allowedIps -join ' / ')
        ExpectedCountry       = [string]$raw.expectedCountry
        ExpectedTimezone      = [string]$raw.expectedTimezone
        ExpectedGeoId         = [int]$raw.expectedGeoId
        ExpectedFirstLang     = [string]$raw.expectedFirstLang
        TunName               = [string]$raw.tunName
        BannedIds             = $bannedIds
        ClaudeAppId           = [string]$raw.claudeAppId
        ChromeExe             = [string]$raw.chromeExe
        ChromeDataDir         = [Environment]::ExpandEnvironmentVariables([string]$raw.chromeDataDir)
        ClaudeCliExe          = [Environment]::ExpandEnvironmentVariables([string]$raw.claudeCliExe)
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
    $curLangs = @(Get-WinUserLanguageList)
    $rest = @($curLangs | Where-Object { $_.LanguageTag -ne $FirstLang })
    $newList = New-WinUserLanguageList -Language $FirstLang
    foreach ($l in $rest) { [void]$newList.Add($l) }
    Set-WinUserLanguageList -LanguageList $newList -Force
    return "已将地区设为 GeoId=$GeoId，首选语言设为 $FirstLang 置顶（保留原有输入法）"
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

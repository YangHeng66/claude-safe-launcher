#requires -Version 5.1
param([switch]$SelfTest)

Add-Type -AssemblyName PresentationFramework
Add-Type -AssemblyName PresentationCore
Add-Type -AssemblyName WindowsBase

$ConfigPath = Join-Path $PSScriptRoot 'launcher-config.json'
if (-not (Test-Path $ConfigPath)) {
    $msg = "未找到 launcher-config.json。`n`n请先复制 launcher-config.example.json 为 launcher-config.json，并填写你的 expectedExitIp、expectedTimezone 与 tunName 后再启动。"
    if (-not $SelfTest) {
        [System.Windows.MessageBox]::Show($msg, "Claude 安全启动器 - 缺少配置", [System.Windows.MessageBoxButton]::OK, [System.Windows.MessageBoxImage]::Warning) | Out-Null
    } else {
        [Console]::WriteLine($msg)
    }
    exit 1
}

$Cfg = Get-Content $ConfigPath -Raw -Encoding UTF8 | ConvertFrom-Json
$ChromeDataDir = [Environment]::ExpandEnvironmentVariables([string]$Cfg.chromeDataDir)
$ClaudeCliExe  = [Environment]::ExpandEnvironmentVariables([string]$Cfg.claudeCliExe)
$AllowedIps    = @($Cfg.expectedExitIp | Where-Object { $_ } | ForEach-Object { [string]$_ })
$AllowedIpText = $AllowedIps -join ' / '
$DnsTargets    = if ($Cfg.dnsTargets -and $Cfg.dnsTargets.Count -gt 0) { @($Cfg.dnsTargets) } else { @('claude.ai', 'api.anthropic.com', 'challenges.cloudflare.com') }
$BannedIds     = @($Cfg.bannedAccountIds | Where-Object { $_ } | ForEach-Object { [string]$_ })

$CheckDefs = @(
    @{ Id = 'mihomo';     Title = '代理内核 (verge-mihomo / clash)' }
    @{ Id = 'tun';        Title = "TUN 网卡 ($($Cfg.tunName))" }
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

[xml]$XAML = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Claude 安全启动器" Height="740" Width="760" MinHeight="640" MinWidth="660"
        WindowStartupLocation="CenterScreen" Background="#121418" Foreground="#ECEEF2"
        FontFamily="Microsoft YaHei UI, Segoe UI" ResizeMode="CanResizeWithGrip">
    <Window.Resources>
        <Style TargetType="Button" x:Key="BaseBtn">
            <Setter Property="Foreground" Value="#FFFFFF"/>
            <Setter Property="FontSize" Value="13"/>
            <Setter Property="FontWeight" Value="SemiBold"/>
            <Setter Property="Padding" Value="16,10"/>
            <Setter Property="BorderThickness" Value="0"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="bd" Background="{TemplateBinding Background}" CornerRadius="8" Padding="{TemplateBinding Padding}">
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="bd" Property="Opacity" Value="0.88"/>
                            </Trigger>
                            <Trigger Property="IsEnabled" Value="False">
                                <Setter TargetName="bd" Property="Background" Value="#252932"/>
                                <Setter Property="Foreground" Value="#636B78"/>
                                <Setter Property="Cursor" Value="Arrow"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>
    </Window.Resources>

    <Grid Margin="20">
        <Grid.RowDefinitions>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="*"/>
            <RowDefinition Height="Auto"/>
        </Grid.RowDefinitions>

        <DockPanel Grid.Row="0" Margin="0,0,0,14">
            <StackPanel DockPanel.Dock="Left">
                <TextBlock Text="Claude 安全环境启动器" FontSize="20" FontWeight="Bold" Foreground="#F5F7FA"/>
                <TextBlock Text="Fail-Closed 门禁 · 目标出口 $AllowedIpText ($($Cfg.expectedCountry)) · 时区 $($Cfg.expectedTimezone)"
                           FontSize="12" Foreground="#8C95A6" Margin="0,4,0,0"/>
            </StackPanel>
            <StackPanel DockPanel.Dock="Right" Orientation="Horizontal" VerticalAlignment="Center">
                <Button x:Name="BtnCopyFix" Content="复制禁用IPv6命令" Style="{StaticResource BaseBtn}"
                        Background="#232832" Foreground="#B8C0CC" Padding="12,7" FontSize="12" Margin="0,0,8,0"
                        ToolTip="若检测出物理网卡开启了IPv6，点此复制管理员PowerShell修复命令"/>
                <Button x:Name="BtnRecheck" Content="重新检测" Style="{StaticResource BaseBtn}"
                        Background="#2A3140" Padding="14,7" FontSize="12"/>
            </StackPanel>
        </DockPanel>

        <Border x:Name="BannerBorder" Grid.Row="1" Background="#1D222C" BorderBrush="#2E3646" BorderThickness="1"
                CornerRadius="10" Padding="14,12" Margin="0,0,0,14">
            <DockPanel>
                <Border x:Name="BadgeBorder" DockPanel.Dock="Left" Background="#3B311B" CornerRadius="6" Padding="10,4" Margin="0,0,12,0" VerticalAlignment="Center">
                    <TextBlock x:Name="BadgeText" Text="检测中" FontSize="12" FontWeight="Bold" Foreground="#F5B942"/>
                </Border>
                <StackPanel VerticalAlignment="Center">
                    <TextBlock x:Name="BannerTitle" Text="正在逐项核验网络、DNS、系统本地化与旧账号残留..." FontSize="14" FontWeight="SemiBold" Foreground="#F0F2F5"/>
                    <TextBlock x:Name="BannerSub" Text="所有 $($CheckDefs.Count) 项检测全部通过后，下方启动按钮才会解锁" FontSize="12" Foreground="#949EAE" Margin="0,2,0,0"/>
                </StackPanel>
            </DockPanel>
        </Border>

        <Border Grid.Row="2" Background="#171A21" BorderBrush="#262B36" BorderThickness="1" CornerRadius="10" Padding="8">
            <ScrollViewer VerticalScrollBarVisibility="Auto">
                <StackPanel x:Name="CheckListPanel"/>
            </ScrollViewer>
        </Border>

        <Grid Grid.Row="3" Margin="0,14,0,0">
            <Grid.ColumnDefinitions>
                <ColumnDefinition Width="*"/>
                <ColumnDefinition Width="10"/>
                <ColumnDefinition Width="*"/>
                <ColumnDefinition Width="10"/>
                <ColumnDefinition Width="*"/>
            </Grid.ColumnDefinitions>
            <Button x:Name="BtnDesktop" Grid.Column="0" Content="启动 Claude Desktop" Style="{StaticResource BaseBtn}" Background="#D97757" IsEnabled="False"/>
            <Button x:Name="BtnChrome"  Grid.Column="2" Content="启动 Claude Chrome"  Style="{StaticResource BaseBtn}" Background="#2E6CE6" IsEnabled="False"/>
            <Button x:Name="BtnCli"     Grid.Column="4" Content="启动 Claude Code"    Style="{StaticResource BaseBtn}" Background="#2A8F6B" IsEnabled="False"/>
        </Grid>
    </Grid>
</Window>
"@

$Reader = New-Object System.Xml.XmlNodeReader $XAML
$Window = [Windows.Markup.XamlReader]::Load($Reader)

foreach ($icoName in @('claude.ico', 'app.ico')) {
    $icoPath = Join-Path $PSScriptRoot $icoName
    if (Test-Path $icoPath) {
        try { $Window.Icon = [System.Windows.Media.Imaging.BitmapFrame]::Create([Uri]$icoPath); break } catch {}
    }
}

$CheckListPanel = $Window.FindName('CheckListPanel')
$BannerBorder   = $Window.FindName('BannerBorder')
$BadgeBorder    = $Window.FindName('BadgeBorder')
$BadgeText      = $Window.FindName('BadgeText')
$BannerTitle    = $Window.FindName('BannerTitle')
$BannerSub      = $Window.FindName('BannerSub')
$BtnRecheck     = $Window.FindName('BtnRecheck')
$BtnCopyFix     = $Window.FindName('BtnCopyFix')
$BtnDesktop     = $Window.FindName('BtnDesktop')
$BtnChrome      = $Window.FindName('BtnChrome')
$BtnCli         = $Window.FindName('BtnCli')

$RowRefs = @{}
$BrushConverter = New-Object System.Windows.Media.BrushConverter
function Brush([string]$Hex) { $BrushConverter.ConvertFromString($Hex) }

foreach ($def in $CheckDefs) {
    $rowBorder = New-Object System.Windows.Controls.Border
    $rowBorder.CornerRadius = New-Object System.Windows.CornerRadius(6)
    $rowBorder.Padding = New-Object System.Windows.Thickness(10, 7, 10, 7)
    $rowBorder.Margin = New-Object System.Windows.Thickness(2, 2, 2, 2)
    $rowBorder.Background = Brush '#1B1F27'

    $grid = New-Object System.Windows.Controls.Grid
    $c1 = New-Object System.Windows.Controls.ColumnDefinition; $c1.Width = New-Object System.Windows.GridLength(68)
    $c2 = New-Object System.Windows.Controls.ColumnDefinition; $c2.Width = New-Object System.Windows.GridLength(225)
    $c3 = New-Object System.Windows.Controls.ColumnDefinition; $c3.Width = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star)
    $grid.ColumnDefinitions.Add($c1)
    $grid.ColumnDefinitions.Add($c2)
    $grid.ColumnDefinitions.Add($c3)

    $badge = New-Object System.Windows.Controls.Border
    $badge.CornerRadius = New-Object System.Windows.CornerRadius(4)
    $badge.Padding = New-Object System.Windows.Thickness(6, 2, 6, 2)
    $badge.HorizontalAlignment = 'Left'
    $badge.VerticalAlignment = 'Center'
    $badge.Background = Brush '#2B303B'
    $statusTb = New-Object System.Windows.Controls.TextBlock
    $statusTb.Text = 'WAIT'
    $statusTb.FontSize = 11
    $statusTb.FontWeight = 'Bold'
    $statusTb.Foreground = Brush '#8C95A6'
    $badge.Child = $statusTb
    [System.Windows.Controls.Grid]::SetColumn($badge, 0)

    $titleTb = New-Object System.Windows.Controls.TextBlock
    $titleTb.Text = $def.Title
    $titleTb.FontSize = 12.5
    $titleTb.FontWeight = 'SemiBold'
    $titleTb.Foreground = Brush '#DCE1E8'
    $titleTb.VerticalAlignment = 'Center'
    [System.Windows.Controls.Grid]::SetColumn($titleTb, 1)

    $detailTb = New-Object System.Windows.Controls.TextBlock
    $detailTb.Text = '等待检测...'
    $detailTb.FontSize = 12
    $detailTb.Foreground = Brush '#7E8796'
    $detailTb.TextWrapping = 'Wrap'
    $detailTb.VerticalAlignment = 'Center'
    [System.Windows.Controls.Grid]::SetColumn($detailTb, 2)

    $grid.Children.Add($badge) | Out-Null
    $grid.Children.Add($titleTb) | Out-Null
    $grid.Children.Add($detailTb) | Out-Null
    $rowBorder.Child = $grid
    $CheckListPanel.Children.Add($rowBorder) | Out-Null

    $RowRefs[$def.Id] = @{ Row = $rowBorder; Badge = $badge; Status = $statusTb; Detail = $detailTb }
}

$State = [hashtable]::Synchronized(@{
    Running  = $false
    Finished = $false
    Results  = @{}
    FailCnt  = 0
    WarnCnt  = 0
})

$WorkerScript = {
    param($State, $Cfg, $AllowedIps, $DnsTargets, $BannedIds, $ChromeDataDir)
    function Set-Res($Id, $Status, $Detail) {
        $State.Results[$Id] = @{ Status = $Status; Detail = $Detail }
    }
    function Get-TraceLocal($Url) {
        $lines = @(curl.exe -sS --noproxy '*' --max-time 7 $Url 2>$null)
        if (-not $lines -or $lines.Count -eq 0) { return $null }
        $raw = $lines -join "`n"
        $ip   = if ($raw -match '(?m)^ip=(.+)$') { $Matches[1].Trim() } else { '' }
        $loc  = if ($raw -match '(?m)^loc=(.+)$') { $Matches[1].Trim() } else { '' }
        $colo = if ($raw -match '(?m)^colo=(.+)$') { $Matches[1].Trim() } else { '' }
        if ($ip -or $loc) { return [pscustomobject]@{ Ip = $ip; Loc = $loc; Colo = $colo } }
        return $null
    }

    try {
        $coreProc = Get-Process | Where-Object { $_.ProcessName -match '^(verge-mihomo|mihomo|clash-meta|clash|sing-box)$' }
        if ($coreProc) { Set-Res 'mihomo' 'PASS' "运行中 ($($coreProc[0].ProcessName), PID: $(($coreProc.Id -join ',')))" }
        else { Set-Res 'mihomo' 'FAIL' '未运行，请先打开代理客户端' }

        $tun = Get-NetAdapter -Name $Cfg.tunName -ErrorAction SilentlyContinue
        if ($tun -and $tun.Status -eq 'Up') { Set-Res 'tun' 'PASS' "$($Cfg.tunName) 状态 Up" }
        else { Set-Res 'tun' 'FAIL' "$($Cfg.tunName) 未连接或未开启 TUN 模式" }

        $wi = Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings' -ErrorAction SilentlyContinue
        if (-not $Cfg.requireSystemProxyOff -or ($wi -and $wi.ProxyEnable -eq 0)) {
            Set-Res 'sysproxy' 'PASS' "ProxyEnable=$($wi.ProxyEnable)"
        } else {
            Set-Res 'sysproxy' 'FAIL' "系统代理已开启 (ProxyEnable=$($wi.ProxyEnable))，请关闭"
        }

        $fwd = @(Get-NetIPInterface -AddressFamily IPv4 -ErrorAction SilentlyContinue |
            Where-Object { $_.InterfaceAlias -ne $Cfg.tunName -and $_.Forwarding -eq 'Enabled' } |
            ForEach-Object { $_.InterfaceAlias })
        if ($fwd.Count -eq 0) { Set-Res 'fwd' 'PASS' '所有非 TUN 网卡均为 Disabled' }
        else { Set-Res 'fwd' 'FAIL' "网卡 [$($fwd -join ', ')] 开启了 IPv4 Forwarding" }

        $tunRegex = '^(' + [regex]::Escape($Cfg.tunName) + '|utun\d*|Loopback|isatap|Teredo)'
        $v6En = @(Get-NetAdapterBinding -ComponentID ms_tcpip6 -ErrorAction SilentlyContinue |
            Where-Object { $_.Enabled -and $_.Name -notmatch $tunRegex -and (Get-NetAdapter -Name $_.Name -ErrorAction SilentlyContinue).Status -eq 'Up' } |
            ForEach-Object { $_.Name })
        if ($v6En.Count -eq 0) { Set-Res 'v6bind' 'PASS' '所有活跃物理网卡已禁用 ms_tcpip6' }
        else { Set-Res 'v6bind' 'FAIL' "网卡 [$($v6En -join ', ')] 仍开启 IPv6，存在直连泄露风险" }

        $pubV6 = @(Get-NetIPAddress -AddressFamily IPv6 -ErrorAction SilentlyContinue |
            Where-Object { $_.InterfaceAlias -ne $Cfg.tunName -and $_.IPAddress -match '^[23]' } |
            ForEach-Object { "$($_.InterfaceAlias):$($_.IPAddress)" })
        if ($pubV6.Count -eq 0) { Set-Res 'v6pub' 'PASS' '本机无任何公网 IPv6 地址' }
        else { Set-Res 'v6pub' 'FAIL' "检测到公网 IPv6: $($pubV6 -join ', ')" }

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
        if ($dnsBad.Count -eq 0) { Set-Res 'dns' 'PASS' "$($DnsTargets.Count) 个核心及伴随域名解析正常且零 AAAA" }
        else { Set-Res 'dns' 'FAIL' ($dnsBad -join '; ') }

        $trCl = Get-TraceLocal 'https://claude.ai/cdn-cgi/trace'
        if ($trCl -and ($trCl.Ip -in $AllowedIps) -and $trCl.Loc -eq $Cfg.expectedCountry) {
            Set-Res 'trace_cl' 'PASS' "ip=$($trCl.Ip) | loc=$($trCl.Loc) | colo=$($trCl.Colo)"
        } else {
            $got = if ($trCl) { "ip=$($trCl.Ip), loc=$($trCl.Loc)" } else { '连接失败' }
            Set-Res 'trace_cl' 'FAIL' "期望 $($AllowedIps -join '/') ($($Cfg.expectedCountry))，实际: $got"
        }

        $trCf = Get-TraceLocal 'https://challenges.cloudflare.com/cdn-cgi/trace'
        if ($trCf -and ($trCf.Ip -in $AllowedIps) -and $trCf.Loc -eq $Cfg.expectedCountry) {
            Set-Res 'trace_cf' 'PASS' "ip=$($trCf.Ip) | loc=$($trCf.Loc) | colo=$($trCf.Colo)"
        } else {
            $got = if ($trCf) { "ip=$($trCf.Ip), loc=$($trCf.Loc)" } else { '连接失败' }
            Set-Res 'trace_cf' 'FAIL' "与主站不一致或失败: $got"
        }

        $ipify = (@(curl.exe -sS --noproxy '*' --max-time 7 'https://api.ipify.org' 2>$null) -join '').Trim()
        if ($ipify -and ($ipify -in $AllowedIps)) { Set-Res 'ipify' 'PASS' "ip=$ipify (全局出口与 AI 一致)" }
        else { Set-Res 'ipify' 'FAIL' "期望 $($AllowedIps -join '/')，实际: $(if ($ipify) { $ipify } else { '连接失败' })" }

        $vh = @(curl.exe -sS -I --noproxy '*' --max-time 7 'https://clientservices.googleapis.com/chrome-variations/seed' 2>$null) -join "`n"
        $expCountryLower = ([string]$Cfg.expectedCountry).ToLower()
        if ($vh -match "(?im)^X-Country:\s*$expCountryLower\b") { Set-Res 'variations' 'PASS' "响应头 X-Country: $expCountryLower" }
        else { Set-Res 'variations' 'FAIL' "未检测到 X-Country: $expCountryLower (请检查代理分流规则)" }

        $tz = (Get-TimeZone).Id
        if ($tz -eq $Cfg.expectedTimezone) { Set-Res 'tz' 'PASS' $tz }
        else { Set-Res 'tz' 'FAIL' "当前 '$tz'，期望 '$($Cfg.expectedTimezone)'" }

        $geo = (Get-WinHomeLocation).GeoId
        if ($geo -eq $Cfg.expectedGeoId) { Set-Res 'geo' 'PASS' "GeoId=$geo" }
        else { Set-Res 'geo' 'FAIL' "当前 GeoId=$geo，期望 $($Cfg.expectedGeoId)" }

        $langs = @(Get-WinUserLanguageList | ForEach-Object { $_.LanguageTag })
        if ($langs.Count -gt 0 -and $langs[0] -eq $Cfg.expectedFirstLang) { Set-Res 'lang' 'PASS' ($langs -join ' -> ') }
        else { Set-Res 'lang' 'FAIL' "首选语言为 '$($langs[0])'，需 '$($Cfg.expectedFirstLang)' 置顶" }

        $dcfgPath = Join-Path $env:APPDATA 'Claude\config.json'
        if (Test-Path $dcfgPath) {
            try {
                $dc = Get-Content $dcfgPath -Raw -Encoding UTF8 | ConvertFrom-Json
                if ($dc.locale -eq $Cfg.expectedFirstLang) { Set-Res 'desk_loc' 'PASS' "locale=$($dc.locale)" }
                else { Set-Res 'desk_loc' 'FAIL' "locale='$($dc.locale)'，期望 '$($Cfg.expectedFirstLang)'" }
            } catch { Set-Res 'desk_loc' 'FAIL' '读取 config.json 异常' }
        } else { Set-Res 'desk_loc' 'PASS' '干净未初始化' }

        $clsPath = Join-Path $ChromeDataDir 'Local State'
        if (Test-Path $clsPath) {
            try {
                $cls = Get-Content $clsPath -Raw -Encoding UTF8 | ConvertFrom-Json
                if ($cls.variations_country -eq 'cn') { Set-Res 'chrome_vc' 'FAIL' "variations_country='cn'" }
                else { Set-Res 'chrome_vc' 'PASS' "variations_country=$($cls.variations_country)" }
            } catch { Set-Res 'chrome_vc' 'WARN' '读取 Local State 异常' }
        } else { Set-Res 'chrome_vc' 'WARN' '尚未初始化隔离 Chrome 目录' }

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
                foreach ($bid in $BannedIds) {
                    if ($txt.IndexOf($bid, [System.StringComparison]::OrdinalIgnoreCase) -ge 0) {
                        $dirty += "$(Split-Path $sf -Leaf)(含禁用账号ID)"
                    }
                }
                if ($sf -like '*Local Storage*' -and $txt.IndexOf('zh-Hans', [System.StringComparison]::Ordinal) -ge 0) {
                    $dirty += "$(Split-Path $sf -Leaf)(zh-Hans)"
                }
            } catch {}
        }
        if ($dirty.Count -eq 0) { Set-Res 'residue' 'PASS' '活跃配置与存储零残留' }
        else { Set-Res 'residue' 'FAIL' ($dirty -join ', ') }
    } finally {
        $f = 0; $w = 0
        foreach ($k in $State.Results.Keys) {
            if ($State.Results[$k].Status -eq 'FAIL') { $f++ }
            elseif ($State.Results[$k].Status -eq 'WARN') { $w++ }
        }
        $State.FailCnt  = $f
        $State.WarnCnt  = $w
        $State.Running  = $false
        $State.Finished = $true
    }
}

$script:ActivePS = $null
$Timer = New-Object System.Windows.Threading.DispatcherTimer
$Timer.Interval = [TimeSpan]::FromMilliseconds(80)

function Start-Checks {
    if ($State.Running) { return }
    $State.Running  = $true
    $State.Finished = $false
    $State.Results.Clear()
    $State.FailCnt = 0
    $State.WarnCnt = 0

    $BtnDesktop.IsEnabled = $false
    $BtnChrome.IsEnabled  = $false
    $BtnCli.IsEnabled     = $false
    $BtnRecheck.IsEnabled = $false

    $BannerBorder.Background  = Brush '#1D222C'
    $BannerBorder.BorderBrush = Brush '#2E3646'
    $BadgeBorder.Background   = Brush '#3B311B'
    $BadgeText.Foreground     = Brush '#F5B942'
    $BadgeText.Text           = '检测中'
    $BannerTitle.Text         = '正在逐项核验网络、DNS、系统本地化与旧账号残留...'
    $BannerSub.Text           = '全部检测通过后，下方启动按钮会自动解锁'

    foreach ($def in $CheckDefs) {
        $r = $RowRefs[$def.Id]
        $r.Badge.Background  = Brush '#2B303B'
        $r.Status.Foreground = Brush '#8C95A6'
        $r.Status.Text       = 'RUN'
        $r.Detail.Foreground = Brush '#7E8796'
        $r.Detail.Text       = '检测中...'
        $r.Row.Background    = Brush '#1B1F27'
    }

    $ps = [PowerShell]::Create()
    [void]$ps.AddScript($WorkerScript).AddArgument($State).AddArgument($Cfg).AddArgument($AllowedIps).AddArgument($DnsTargets).AddArgument($BannedIds).AddArgument($ChromeDataDir)
    $script:ActivePS = $ps
    [void]$ps.BeginInvoke()
    $Timer.Start()
}

$Timer.Add_Tick({
    foreach ($def in $CheckDefs) {
        $id = $def.Id
        if ($State.Results.ContainsKey($id)) {
            $res = $State.Results[$id]
            $r = $RowRefs[$id]
            if ($r.Status.Text -ne $res.Status) {
                $r.Status.Text = $res.Status
                $r.Detail.Text = $res.Detail
                switch ($res.Status) {
                    'PASS' {
                        $r.Badge.Background  = Brush '#1A3829'
                        $r.Status.Foreground = Brush '#4ADE80'
                        $r.Detail.Foreground = Brush '#A6B0BE'
                        $r.Row.Background    = Brush '#1B1F27'
                    }
                    'WARN' {
                        $r.Badge.Background  = Brush '#3B311B'
                        $r.Status.Foreground = Brush '#FBBF24'
                        $r.Detail.Foreground = Brush '#FDE68A'
                        $r.Row.Background    = Brush '#232019'
                    }
                    'FAIL' {
                        $r.Badge.Background  = Brush '#421C22'
                        $r.Status.Foreground = Brush '#F87171'
                        $r.Detail.Foreground = Brush '#FCA5A5'
                        $r.Row.Background    = Brush '#281A1E'
                    }
                }
            }
        }
    }

    if ($State.Finished) {
        $Timer.Stop()
        if ($script:ActivePS) {
            try { $script:ActivePS.Dispose() } catch {}
            $script:ActivePS = $null
        }
        $BtnRecheck.IsEnabled = $true
        if ($State.FailCnt -eq 0) {
            $BannerBorder.Background  = Brush '#152A21'
            $BannerBorder.BorderBrush = Brush '#255B41'
            $BadgeBorder.Background   = Brush '#1A3D2C'
            $BadgeText.Foreground     = Brush '#4ADE80'
            $BadgeText.Text           = '全部通过'
            $BannerTitle.Text         = "环境洁净安全 · 所有 $($CheckDefs.Count) 项检测均已过关"
            $BannerSub.Text           = "当前出口 $AllowedIpText ($($Cfg.expectedCountry))，请选择下方客户端安全启动"
            $BtnDesktop.IsEnabled     = $true
            $BtnChrome.IsEnabled      = $true
            $BtnCli.IsEnabled         = $true
        } else {
            $BannerBorder.Background  = Brush '#2C171B'
            $BannerBorder.BorderBrush = Brush '#6E2832'
            $BadgeBorder.Background   = Brush '#4A1D24'
            $BadgeText.Foreground     = Brush '#F87171'
            $BadgeText.Text           = '已锁定'
            $BannerTitle.Text         = "发现 $($State.FailCnt) 项安全异常，已禁止启动 Claude"
            $BannerSub.Text           = '请处理下方标红 [FAIL] 项后点击右上角「重新检测」'
            $BtnDesktop.IsEnabled     = $false
            $BtnChrome.IsEnabled      = $false
            $BtnCli.IsEnabled         = $false
        }
        if ($SelfTest) {
            foreach ($def in $CheckDefs) {
                $res = $State.Results[$def.Id]
                [Console]::WriteLine(("  [{0}] {1}: {2}" -f $res.Status, $def.Title, $res.Detail))
            }
            [Console]::WriteLine("SELFTEST_FINISHED FailCnt=$($State.FailCnt) WarnCnt=$($State.WarnCnt) DesktopBtn=$($BtnDesktop.IsEnabled)")
            $Window.Close()
        }
    }
})

$BtnRecheck.Add_Click({ Start-Checks })
$BtnCopyFix.Add_Click({
    $cmd = "Get-NetAdapter | Where-Object { `$_.Name -notmatch `"^($([regex]::Escape($Cfg.tunName))|utun|Loopback)`" } | ForEach-Object { Disable-NetAdapterBinding -Name `$_.Name -ComponentID ms_tcpip6 -ErrorAction SilentlyContinue }"
    [System.Windows.Clipboard]::SetText($cmd)
    $BannerSub.Text = '已复制禁用物理网卡 IPv6 命令到剪贴板，请在管理员 PowerShell 中粘贴运行后点击「重新检测」'
})

$BtnDesktop.Add_Click({
    if ($State.FailCnt -eq 0 -and $State.Finished) {
        Start-Process 'explorer.exe' -ArgumentList "shell:AppsFolder\$($Cfg.claudeAppId)"
    }
})
$BtnChrome.Add_Click({
    if ($State.FailCnt -eq 0 -and $State.Finished) {
        $langTag = $Cfg.expectedFirstLang
        $cTag = ([string]$Cfg.expectedCountry).ToLower()
        $cArgs = "--user-data-dir=`"$ChromeDataDir`" --lang=$langTag --variations-override-country=$cTag --no-first-run --no-default-browser-check"
        Start-Process -FilePath $Cfg.chromeExe -ArgumentList $cArgs
    }
})
$BtnCli.Add_Click({
    if ($State.FailCnt -eq 0 -and $State.Finished) {
        $wt = Get-Command wt.exe -ErrorAction SilentlyContinue
        if ($wt) { Start-Process 'wt.exe' -ArgumentList "new-tab -d `"$env:USERPROFILE`" `"$ClaudeCliExe`"" }
        else { Start-Process -FilePath $ClaudeCliExe -WorkingDirectory $env:USERPROFILE }
    }
})

$Window.Add_Loaded({ Start-Checks })
[void]$Window.ShowDialog()

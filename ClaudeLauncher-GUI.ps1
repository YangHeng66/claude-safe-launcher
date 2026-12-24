#requires -Version 5.1
param([switch]$SelfTest)

Add-Type -AssemblyName PresentationFramework
Add-Type -AssemblyName PresentationCore
Add-Type -AssemblyName WindowsBase

$CorePath = Join-Path $PSScriptRoot 'ClaudeLauncher.Core.ps1'
. $CorePath

$Cfg = Get-LauncherConfig -RootDir $PSScriptRoot
if (-not $Cfg) {
    $msg = "未找到 launcher-config.json。`n`n请先复制 launcher-config.example.json 为 launcher-config.json，并填写你的 expectedExitIp、expectedTimezone 与 tunName 后再启动。"
    if (-not $SelfTest) {
        [System.Windows.MessageBox]::Show($msg, "Claude 安全启动器 - 缺少配置", [System.Windows.MessageBoxButton]::OK, [System.Windows.MessageBoxImage]::Warning) | Out-Null
    } else {
        [Console]::WriteLine($msg)
    }
    exit 1
}

$CheckDefs = Get-PreflightDefinitions -Cfg $Cfg

[xml]$XAML = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Claude 安全环境工具箱 v2.0" Height="780" Width="820" MinHeight="680" MinWidth="720"
        WindowStartupLocation="CenterScreen" Background="#121418" Foreground="#ECEEF2"
        FontFamily="Microsoft YaHei UI, Segoe UI" ResizeMode="CanResizeWithGrip">
    <Window.Resources>
        <Style TargetType="Button" x:Key="BaseBtn">
            <Setter Property="Foreground" Value="#FFFFFF"/>
            <Setter Property="FontSize" Value="13"/>
            <Setter Property="FontWeight" Value="SemiBold"/>
            <Setter Property="Padding" Value="14,9"/>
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
        <Style TargetType="Button" x:Key="TabBtn">
            <Setter Property="Foreground" Value="#9AA4B4"/>
            <Setter Property="Background" Value="Transparent"/>
            <Setter Property="FontSize" Value="13"/>
            <Setter Property="FontWeight" Value="SemiBold"/>
            <Setter Property="Padding" Value="16,8"/>
            <Setter Property="BorderThickness" Value="0"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="bd" Background="{TemplateBinding Background}" CornerRadius="7" Padding="{TemplateBinding Padding}">
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="bd" Property="Opacity" Value="0.9"/>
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
        </Grid.RowDefinitions>

        <!-- 顶部标题栏 -->
        <DockPanel Grid.Row="0" Margin="0,0,0,14">
            <StackPanel DockPanel.Dock="Left">
                <TextBlock Text="Claude 安全环境工具箱" FontSize="20" FontWeight="Bold" Foreground="#F5F7FA"/>
                <TextBlock x:Name="HeaderSub" Text="目标出口: $($Cfg.AllowedIpText) ($($Cfg.ExpectedCountry)) · 时区: $($Cfg.ExpectedTimezone) · TUN: $($Cfg.TunName)"
                           FontSize="12" Foreground="#8C95A6" Margin="0,4,0,0"/>
            </StackPanel>
            <StackPanel DockPanel.Dock="Right" Orientation="Horizontal" VerticalAlignment="Center">
                <Button x:Name="BtnOpenCfg" Content="编辑配置" Style="{StaticResource BaseBtn}" Background="#232832" Foreground="#B8C0CC" Padding="12,7" FontSize="12" Margin="0,0,8,0"/>
                <Button x:Name="BtnRecheck" Content="全部重检" Style="{StaticResource BaseBtn}" Background="#2A3140" Padding="14,7" FontSize="12"/>
            </StackPanel>
        </DockPanel>

        <!-- 导航切换栏 -->
        <Border Grid.Row="1" Background="#171A21" BorderBrush="#262B36" BorderThickness="1" CornerRadius="9" Padding="4" Margin="0,0,0,14">
            <StackPanel Orientation="Horizontal">
                <Button x:Name="TabBtnGate"  Content="1. 安全门禁与启动" Style="{StaticResource TabBtn}" Background="#2B3445" Foreground="#FFFFFF" Margin="0,0,4,0"/>
                <Button x:Name="TabBtnIp"    Content="2. IP 深度体检"      Style="{StaticResource TabBtn}" Margin="0,0,4,0"/>
                <Button x:Name="TabBtnSetup" Content="3. 一键环境配置"    Style="{StaticResource TabBtn}"/>
            </StackPanel>
        </Border>

        <!-- View 1: 安全门禁与启动 -->
        <Grid x:Name="ViewGate" Grid.Row="2" Visibility="Visible">
            <Grid.RowDefinitions>
                <RowDefinition Height="Auto"/>
                <RowDefinition Height="*"/>
                <RowDefinition Height="Auto"/>
            </Grid.RowDefinitions>

            <Border x:Name="BannerBorder" Grid.Row="0" Background="#1D222C" BorderBrush="#2E3646" BorderThickness="1"
                    CornerRadius="10" Padding="14,11" Margin="0,0,0,12">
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

            <Border Grid.Row="1" Background="#171A21" BorderBrush="#262B36" BorderThickness="1" CornerRadius="10" Padding="8">
                <ScrollViewer VerticalScrollBarVisibility="Auto">
                    <StackPanel x:Name="CheckListPanel"/>
                </ScrollViewer>
            </Border>

            <Grid Grid.Row="2" Margin="0,12,0,0">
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

        <!-- View 2: IP 深度体检 -->
        <Grid x:Name="ViewIp" Grid.Row="2" Visibility="Collapsed">
            <Grid.RowDefinitions>
                <RowDefinition Height="Auto"/>
                <RowDefinition Height="*"/>
                <RowDefinition Height="Auto"/>
            </Grid.RowDefinitions>

            <Border x:Name="IpBannerBorder" Grid.Row="0" Background="#1D222C" BorderBrush="#2E3646" BorderThickness="1" CornerRadius="10" Padding="14,12" Margin="0,0,0,12">
                <DockPanel>
                    <StackPanel DockPanel.Dock="Right" Orientation="Horizontal" VerticalAlignment="Center">
                        <Button x:Name="BtnApplyIpToCfg" Content="设为期望出口IP" Style="{StaticResource BaseBtn}" Background="#2A8F6B" Padding="12,7" FontSize="12" Margin="0,0,8,0" IsEnabled="False"/>
                        <Button x:Name="BtnCopyIpReport" Content="复制报告" Style="{StaticResource BaseBtn}" Background="#232832" Padding="12,7" FontSize="12" Margin="0,0,8,0" IsEnabled="False"/>
                        <Button x:Name="BtnRunIp" Content="开始深度体检" Style="{StaticResource BaseBtn}" Background="#2E6CE6" Padding="14,7" FontSize="12"/>
                    </StackPanel>
                    <StackPanel VerticalAlignment="Center">
                        <TextBlock x:Name="IpVerdictTitle" Text="点击「开始深度体检」评估当前出口 IP 纯净度与 AI 可用性" FontSize="14" FontWeight="SemiBold" Foreground="#F0F2F5"/>
                        <TextBlock x:Name="IpVerdictSub" Text="将综合检查 Cloudflare Trace、ipinfo.io、ip-api.com、ipwho.is、Anthropic API 401 及 IPv6 直连探测" FontSize="12" Foreground="#949EAE" Margin="0,3,0,0"/>
                    </StackPanel>
                </DockPanel>
            </Border>

            <Border Grid.Row="1" Background="#171A21" BorderBrush="#262B36" BorderThickness="1" CornerRadius="10" Padding="12">
                <ScrollViewer VerticalScrollBarVisibility="Auto">
                    <StackPanel x:Name="IpDetailsPanel"/>
                </ScrollViewer>
            </Border>

            <TextBlock Grid.Row="2" Text="提示：ipinfo.io 随 AI 分流（若规则命中），ip-api / ipwho.is 随默认出口；若两边 IP 不同，说明当前策略组存在分流分裂。"
                       FontSize="11.5" Foreground="#7E8796" Margin="4,10,0,0"/>
        </Grid>

        <!-- View 3: 一键环境配置 -->
        <Grid x:Name="ViewSetup" Grid.Row="2" Visibility="Collapsed">
            <Grid.RowDefinitions>
                <RowDefinition Height="*"/>
                <RowDefinition Height="Auto"/>
            </Grid.RowDefinitions>

            <ScrollViewer Grid.Row="0" VerticalScrollBarVisibility="Auto">
                <StackPanel x:Name="SetupPanel">
                    <!-- 卡片 1 -->
                    <Border Background="#171A21" BorderBrush="#262B36" BorderThickness="1" CornerRadius="10" Padding="14" Margin="0,0,0,10">
                        <DockPanel>
                            <Button x:Name="BtnSetupAll" DockPanel.Dock="Right" Content="一键配置全部基础项" Style="{StaticResource BaseBtn}" Background="#D97757" VerticalAlignment="Center"/>
                            <StackPanel Margin="0,0,16,0">
                                <TextBlock Text="一键基础环境对齐（推荐新环境 / 修复中文泄露）" FontSize="14" FontWeight="Bold" Foreground="#F5F7FA"/>
                                <TextBlock Text="自动执行：系统地区改为目标国家、首选语言 en-US 置顶（保留中文输入法）、设置 Desktop locale=en-US、创建/修复隔离版 Chrome 与快捷方式。"
                                           FontSize="12" Foreground="#949EAE" TextWrapping="Wrap" Margin="0,4,0,0"/>
                            </StackPanel>
                        </DockPanel>
                    </Border>

                    <!-- 卡片 2 -->
                    <Border Background="#171A21" BorderBrush="#262B36" BorderThickness="1" CornerRadius="10" Padding="14" Margin="0,0,0,10">
                        <DockPanel>
                            <Button x:Name="BtnSetupTz" DockPanel.Dock="Right" Content="对齐系统时区" Style="{StaticResource BaseBtn}" Background="#2E6CE6" VerticalAlignment="Center"/>
                            <StackPanel Margin="0,0,16,0">
                                <TextBlock Text="同步系统时区至节点所在时区" FontSize="14" FontWeight="SemiBold" Foreground="#F5F7FA"/>
                                <TextBlock Text="将 Windows 时区设为 $($Cfg.ExpectedTimezone)（若当前非管理员权限会弹出 UAC 确认）。"
                                           FontSize="12" Foreground="#949EAE" TextWrapping="Wrap" Margin="0,4,0,0"/>
                            </StackPanel>
                        </DockPanel>
                    </Border>

                    <!-- 卡片 3 -->
                    <Border Background="#171A21" BorderBrush="#262B36" BorderThickness="1" CornerRadius="10" Padding="14" Margin="0,0,0,10">
                        <DockPanel>
                            <Button x:Name="BtnSetupNet" DockPanel.Dock="Right" Content="禁用物理IPv6与转发" Style="{StaticResource BaseBtn}" Background="#2E6CE6" VerticalAlignment="Center"/>
                            <StackPanel Margin="0,0,16,0">
                                <TextBlock Text="修复网络层防泄漏（需要管理员 UAC 授权）" FontSize="14" FontWeight="SemiBold" Foreground="#F5F7FA"/>
                                <TextBlock Text="自动禁用所有物理网卡（排除 TUN 与虚拟网卡）的 IPv6 协议绑定，并关闭非 TUN 网卡的 IPv4 路由转发。"
                                           FontSize="12" Foreground="#949EAE" TextWrapping="Wrap" Margin="0,4,0,0"/>
                            </StackPanel>
                        </DockPanel>
                    </Border>

                    <!-- 卡片 4 -->
                    <Border Background="#171A21" BorderBrush="#262B36" BorderThickness="1" CornerRadius="10" Padding="14" Margin="0,0,0,10">
                        <DockPanel>
                            <Button x:Name="BtnSetupChrome" DockPanel.Dock="Right" Content="初始化/修复隔离Chrome" Style="{StaticResource BaseBtn}" Background="#2A8F6B" VerticalAlignment="Center"/>
                            <StackPanel Margin="0,0,16,0">
                                <TextBlock Text="重建独立隔离浏览器配置与快捷方式" FontSize="14" FontWeight="SemiBold" Foreground="#F5F7FA"/>
                                <TextBlock Text="独立数据目录：$($Cfg.ChromeDataDir)。强制启用 en-US、禁用 WebRTC 非代理 UDP、禁用定位与内置 DoH。"
                                           FontSize="12" Foreground="#949EAE" TextWrapping="Wrap" Margin="0,4,0,0"/>
                            </StackPanel>
                        </DockPanel>
                    </Border>

                    <!-- 卡片 5 -->
                    <Border Background="#171A21" BorderBrush="#262B36" BorderThickness="1" CornerRadius="10" Padding="14" Margin="0,0,0,10">
                        <DockPanel>
                            <Button x:Name="BtnSetupClean" DockPanel.Dock="Right" Content="备份并清理旧号残留" Style="{StaticResource BaseBtn}" Background="#B43B47" VerticalAlignment="Center"/>
                            <StackPanel Margin="0,0,16,0">
                                <TextBlock Text="安全清理历史账号指纹与本地会话残留（自动备份）" FontSize="14" FontWeight="SemiBold" Foreground="#F5F7FA"/>
                                <TextBlock Text="停止 Claude 进程，自动备份后清理 .claude.json 历史、旧会话、Desktop Cookies/Local Storage 与 sessiondata.vhdx；保留 Skills、Agents、CLAUDE.md、MCP 与大体积离线镜像。"
                                           FontSize="12" Foreground="#949EAE" TextWrapping="Wrap" Margin="0,4,0,0"/>
                            </StackPanel>
                        </DockPanel>
                    </Border>

                    <!-- 卡片 6 -->
                    <Border Background="#171A21" BorderBrush="#262B36" BorderThickness="1" CornerRadius="10" Padding="14" Margin="0,0,0,6">
                        <DockPanel>
                            <Button x:Name="BtnExportClash" DockPanel.Dock="Right" Content="导出Clash防泄漏脚本" Style="{StaticResource BaseBtn}" Background="#2A3140" VerticalAlignment="Center"/>
                            <StackPanel Margin="0,0,16,0">
                                <TextBlock Text="生成 Clash Verge 全局防泄漏扩展脚本模板" FontSize="14" FontWeight="SemiBold" Foreground="#F5F7FA"/>
                                <TextBlock Text="在工具目录导出 clash-verge-claude-guard.example.js，包含全量 Claude 伴随域名 DoH 锁定与 Google Variations 代理修正规则。"
                                           FontSize="12" Foreground="#949EAE" TextWrapping="Wrap" Margin="0,4,0,0"/>
                            </StackPanel>
                        </DockPanel>
                    </Border>
                </StackPanel>
            </ScrollViewer>

            <Border Grid.Row="1" Background="#171A21" BorderBrush="#262B36" BorderThickness="1" CornerRadius="8" Padding="12,9" Margin="0,10,0,0">
                <TextBlock x:Name="SetupStatusText" Text="操作日志：准备就绪" FontSize="12" Foreground="#A6B0BE" TextWrapping="Wrap"/>
            </Border>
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

$BrushConverter = New-Object System.Windows.Media.BrushConverter
function Brush([string]$Hex) { $BrushConverter.ConvertFromString($Hex) }

# Bind controls
$HeaderSub      = $Window.FindName('HeaderSub')
$BtnOpenCfg     = $Window.FindName('BtnOpenCfg')
$BtnRecheck     = $Window.FindName('BtnRecheck')
$TabBtnGate     = $Window.FindName('TabBtnGate')
$TabBtnIp       = $Window.FindName('TabBtnIp')
$TabBtnSetup    = $Window.FindName('TabBtnSetup')
$ViewGate       = $Window.FindName('ViewGate')
$ViewIp         = $Window.FindName('ViewIp')
$ViewSetup      = $Window.FindName('ViewSetup')

$CheckListPanel = $Window.FindName('CheckListPanel')
$BannerBorder   = $Window.FindName('BannerBorder')
$BadgeBorder    = $Window.FindName('BadgeBorder')
$BadgeText      = $Window.FindName('BadgeText')
$BannerTitle    = $Window.FindName('BannerTitle')
$BannerSub      = $Window.FindName('BannerSub')
$BtnDesktop     = $Window.FindName('BtnDesktop')
$BtnChrome      = $Window.FindName('BtnChrome')
$BtnCli         = $Window.FindName('BtnCli')

$IpBannerBorder  = $Window.FindName('IpBannerBorder')
$IpVerdictTitle  = $Window.FindName('IpVerdictTitle')
$IpVerdictSub    = $Window.FindName('IpVerdictSub')
$IpDetailsPanel  = $Window.FindName('IpDetailsPanel')
$BtnRunIp        = $Window.FindName('BtnRunIp')
$BtnApplyIpToCfg = $Window.FindName('BtnApplyIpToCfg')
$BtnCopyIpReport = $Window.FindName('BtnCopyIpReport')

$SetupStatusText = $Window.FindName('SetupStatusText')
$BtnSetupAll     = $Window.FindName('BtnSetupAll')
$BtnSetupTz      = $Window.FindName('BtnSetupTz')
$BtnSetupNet     = $Window.FindName('BtnSetupNet')
$BtnSetupChrome  = $Window.FindName('BtnSetupChrome')
$BtnSetupClean   = $Window.FindName('BtnSetupClean')
$BtnExportClash  = $Window.FindName('BtnExportClash')

function Switch-Tab([string]$Name) {
    $ViewGate.Visibility  = if ($Name -eq 'Gate')  { 'Visible' } else { 'Collapsed' }
    $ViewIp.Visibility    = if ($Name -eq 'Ip')    { 'Visible' } else { 'Collapsed' }
    $ViewSetup.Visibility = if ($Name -eq 'Setup') { 'Visible' } else { 'Collapsed' }

    foreach ($pair in @(@($TabBtnGate, 'Gate'), @($TabBtnIp, 'Ip'), @($TabBtnSetup, 'Setup'))) {
        if ($pair[1] -eq $Name) {
            $pair[0].Background = Brush '#2B3445'
            $pair[0].Foreground = Brush '#FFFFFF'
        } else {
            $pair[0].Background = [System.Windows.Media.Brushes]::Transparent
            $pair[0].Foreground = Brush '#9AA4B4'
        }
    }
}
$TabBtnGate.Add_Click({ Switch-Tab 'Gate' })
$TabBtnIp.Add_Click({ Switch-Tab 'Ip' })
$TabBtnSetup.Add_Click({ Switch-Tab 'Setup' })

# 构建 Tab1 列表行
$RowRefs = @{}
foreach ($def in $CheckDefs) {
    $rowBorder = New-Object System.Windows.Controls.Border
    $rowBorder.CornerRadius = New-Object System.Windows.CornerRadius(6)
    $rowBorder.Padding = New-Object System.Windows.Thickness(10, 6, 10, 6)
    $rowBorder.Margin = New-Object System.Windows.Thickness(2)
    $rowBorder.Background = Brush '#1B1F27'

    $grid = New-Object System.Windows.Controls.Grid
    $c1 = New-Object System.Windows.Controls.ColumnDefinition; $c1.Width = New-Object System.Windows.GridLength(68)
    $c2 = New-Object System.Windows.Controls.ColumnDefinition; $c2.Width = New-Object System.Windows.GridLength(225)
    $c3 = New-Object System.Windows.Controls.ColumnDefinition; $c3.Width = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star)
    $grid.ColumnDefinitions.Add($c1); $grid.ColumnDefinitions.Add($c2); $grid.ColumnDefinitions.Add($c3)

    $badge = New-Object System.Windows.Controls.Border
    $badge.CornerRadius = New-Object System.Windows.CornerRadius(4)
    $badge.Padding = New-Object System.Windows.Thickness(6, 2, 6, 2)
    $badge.HorizontalAlignment = 'Left'; $badge.VerticalAlignment = 'Center'
    $badge.Background = Brush '#2B303B'
    $statusTb = New-Object System.Windows.Controls.TextBlock
    $statusTb.Text = 'WAIT'; $statusTb.FontSize = 11; $statusTb.FontWeight = 'Bold'; $statusTb.Foreground = Brush '#8C95A6'
    $badge.Child = $statusTb
    [System.Windows.Controls.Grid]::SetColumn($badge, 0)

    $titleTb = New-Object System.Windows.Controls.TextBlock
    $titleTb.Text = $def.Title; $titleTb.FontSize = 12.5; $titleTb.FontWeight = 'SemiBold'; $titleTb.Foreground = Brush '#DCE1E8'; $titleTb.VerticalAlignment = 'Center'
    [System.Windows.Controls.Grid]::SetColumn($titleTb, 1)

    $detailTb = New-Object System.Windows.Controls.TextBlock
    $detailTb.Text = '等待检测...'; $detailTb.FontSize = 12; $detailTb.Foreground = Brush '#7E8796'; $detailTb.TextWrapping = 'Wrap'; $detailTb.VerticalAlignment = 'Center'
    [System.Windows.Controls.Grid]::SetColumn($detailTb, 2)

    $grid.Children.Add($badge) | Out-Null; $grid.Children.Add($titleTb) | Out-Null; $grid.Children.Add($detailTb) | Out-Null
    $rowBorder.Child = $grid
    $CheckListPanel.Children.Add($rowBorder) | Out-Null
    $RowRefs[$def.Id] = @{ Row = $rowBorder; Badge = $badge; Status = $statusTb; Detail = $detailTb }
}

# 构建 Tab2 详情行辅助
function Render-IpDetails($Info) {
    $IpDetailsPanel.Children.Clear()
    $items = @(
        @{ K = '主出口 IP / 一致性';   V = "$($Info.PrimaryIp)  |  $(if ($Info.IpConsistent) { '多源一致 (无分流分裂)' } else { '警告: ' + ($Info.UniqueIps -join ', ') })" }
        @{ K = '国家 / 城市 / 机房';   V = "$($Info.CountryCode)  |  $($Info.CityRegion)  |  CF Colo: $($Info.CfColo)" }
        @{ K = 'ASN 与运营商 (ISP)';   V = "$($Info.AsnOrg)  |  ISP: $($Info.Isp)" }
        @{ K = '网络类型 (ipwho.is)';  V = "$($Info.ConnType)  (isp=住宅宽带 / hosting=机房)" }
        @{ K = '代理/机房标记 (ip-api)'; V = "Proxy: $($Info.IpApiProxy)  |  Hosting/IDC: $($Info.IpApiHosting)" }
        @{ K = '出口时区 vs 本机时区'; V = "出口: $($Info.IanaTimezone) (建议Win时区: $($Info.RecommendedWinTz))  |  本机: $($Info.CurrentWinTz) $(if ($Info.TzMatched) { '[匹配]' } else { '[不匹配]' })" }
        @{ K = 'Anthropic API 可用性'; V = $Info.AnthropicApi }
        @{ K = 'IPv6 直连泄露主动探测'; V = $(if ($Info.Ipv6LeakSafe) { '安全（无法通过直连 IPv6 探测外网）' } else { "泄露: $($Info.Ipv6LeakedAddr)" }) }
    )
    foreach ($pair in $items) {
        $row = New-Object System.Windows.Controls.Border
        $row.CornerRadius = New-Object System.Windows.CornerRadius(6)
        $row.Padding = New-Object System.Windows.Thickness(12, 9, 12, 9)
        $row.Margin = New-Object System.Windows.Thickness(0, 0, 0, 6)
        $row.Background = Brush '#1B1F27'
        $g = New-Object System.Windows.Controls.Grid
        $c1 = New-Object System.Windows.Controls.ColumnDefinition; $c1.Width = New-Object System.Windows.GridLength(195)
        $c2 = New-Object System.Windows.Controls.ColumnDefinition; $c2.Width = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star)
        $g.ColumnDefinitions.Add($c1); $g.ColumnDefinitions.Add($c2)
        $k = New-Object System.Windows.Controls.TextBlock; $k.Text = $pair.K; $k.FontSize = 12.5; $k.FontWeight = 'SemiBold'; $k.Foreground = Brush '#94A0B2'
        $v = New-Object System.Windows.Controls.TextBlock; $v.Text = $pair.V; $v.FontSize = 12.5; $v.Foreground = Brush '#ECEEF2'; $v.TextWrapping = 'Wrap'
        [System.Windows.Controls.Grid]::SetColumn($k, 0); [System.Windows.Controls.Grid]::SetColumn($v, 1)
        $g.Children.Add($k) | Out-Null; $g.Children.Add($v) | Out-Null
        $row.Child = $g
        $IpDetailsPanel.Children.Add($row) | Out-Null
    }
}

# 后台状态容器
$State = [hashtable]::Synchronized(@{
    GateRunning  = $false
    GateFinished = $false
    GateResults  = @{}
    FailCnt      = 0
    WarnCnt      = 0
    IpRunning    = $false
    IpFinished   = $false
    IpProgress   = ''
    IpReport     = $null
})

$GateWorker = {
    param($State, $CorePath, $RootDir)
    . $CorePath
    try {
        $cfg = Get-LauncherConfig -RootDir $RootDir
        $res = Invoke-PreflightChecks -Cfg $cfg -OnResult {
            param($item)
            $State.GateResults[$item.Id] = @{ Status = $item.Status; Detail = $item.Detail }
        }
        $f = 0; $w = 0
        foreach ($v in $res.Values) {
            if ($v.Status -eq 'FAIL') { $f++ }
            elseif ($v.Status -eq 'WARN') { $w++ }
        }
        $State.FailCnt = $f; $State.WarnCnt = $w
    } finally {
        $State.GateRunning  = $false
        $State.GateFinished = $true
    }
}

$IpWorker = {
    param($State, $CorePath)
    . $CorePath
    try {
        $State.IpReport = Invoke-IpDeepInspection -OnProgress {
            param($msg)
            $State.IpProgress = $msg
        }
    } finally {
        $State.IpRunning  = $false
        $State.IpFinished = $true
    }
}

$script:GatePS = $null
$script:IpPS   = $null
$Timer = New-Object System.Windows.Threading.DispatcherTimer
$Timer.Interval = [TimeSpan]::FromMilliseconds(80)

function Start-GateChecks {
    if ($State.GateRunning) { return }
    $script:Cfg = Get-LauncherConfig -RootDir $PSScriptRoot
    $HeaderSub.Text = "目标出口: $($Cfg.AllowedIpText) ($($Cfg.ExpectedCountry)) · 时区: $($Cfg.ExpectedTimezone) · TUN: $($Cfg.TunName)"
    $State.GateRunning  = $true
    $State.GateFinished = $false
    $State.GateResults.Clear()
    $State.FailCnt = 0; $State.WarnCnt = 0

    $BtnDesktop.IsEnabled = $false; $BtnChrome.IsEnabled = $false; $BtnCli.IsEnabled = $false; $BtnRecheck.IsEnabled = $false
    $BannerBorder.Background = Brush '#1D222C'; $BannerBorder.BorderBrush = Brush '#2E3646'
    $BadgeBorder.Background  = Brush '#3B311B'; $BadgeText.Foreground = Brush '#F5B942'; $BadgeText.Text = '检测中'
    $BannerTitle.Text = '正在逐项核验网络、DNS、系统本地化与旧账号残留...'
    $BannerSub.Text   = "所有 $($CheckDefs.Count) 项检测全部通过后，下方启动按钮才会解锁"

    foreach ($def in $CheckDefs) {
        $r = $RowRefs[$def.Id]
        $r.Badge.Background = Brush '#2B303B'; $r.Status.Foreground = Brush '#8C95A6'; $r.Status.Text = 'RUN'
        $r.Detail.Foreground = Brush '#7E8796'; $r.Detail.Text = '检测中...'; $r.Row.Background = Brush '#1B1F27'
    }

    $ps = [PowerShell]::Create()
    [void]$ps.AddScript($GateWorker).AddArgument($State).AddArgument($CorePath).AddArgument($PSScriptRoot)
    $script:GatePS = $ps
    [void]$ps.BeginInvoke()
    if (-not $Timer.IsEnabled) { $Timer.Start() }
}

function Start-IpInspection {
    if ($State.IpRunning) { return }
    $State.IpRunning  = $true
    $State.IpFinished = $false
    $State.IpReport   = $null
    $State.IpProgress = '准备执行 IP 深度体检...'
    $BtnRunIp.IsEnabled        = $false
    $BtnApplyIpToCfg.IsEnabled = $false
    $BtnCopyIpReport.IsEnabled = $false
    $IpVerdictTitle.Text       = '正在进行多源 IP 体检与风控探测...'
    $IpVerdictSub.Text         = $State.IpProgress

    $ps = [PowerShell]::Create()
    [void]$ps.AddScript($IpWorker).AddArgument($State).AddArgument($CorePath)
    $script:IpPS = $ps
    [void]$ps.BeginInvoke()
    if (-not $Timer.IsEnabled) { $Timer.Start() }
}

$Timer.Add_Tick({
    foreach ($def in $CheckDefs) {
        $id = $def.Id
        if ($State.GateResults.ContainsKey($id)) {
            $res = $State.GateResults[$id]
            $r = $RowRefs[$id]
            if ($r.Status.Text -ne $res.Status) {
                $r.Status.Text = $res.Status; $r.Detail.Text = $res.Detail
                switch ($res.Status) {
                    'PASS' { $r.Badge.Background = Brush '#1A3829'; $r.Status.Foreground = Brush '#4ADE80'; $r.Detail.Foreground = Brush '#A6B0BE'; $r.Row.Background = Brush '#1B1F27' }
                    'WARN' { $r.Badge.Background = Brush '#3B311B'; $r.Status.Foreground = Brush '#FBBF24'; $r.Detail.Foreground = Brush '#FDE68A'; $r.Row.Background = Brush '#232019' }
                    'FAIL' { $r.Badge.Background = Brush '#421C22'; $r.Status.Foreground = Brush '#F87171'; $r.Detail.Foreground = Brush '#FCA5A5'; $r.Row.Background = Brush '#281A1E' }
                }
            }
        }
    }

    if ($State.IpRunning -and $State.IpProgress) {
        $IpVerdictSub.Text = $State.IpProgress
    }

    if ($State.GateFinished) {
        $State.GateFinished = $false
        if ($script:GatePS) { try { $script:GatePS.Dispose() } catch {}; $script:GatePS = $null }
        $BtnRecheck.IsEnabled = $true
        if ($State.FailCnt -eq 0) {
            $BannerBorder.Background = Brush '#152A21'; $BannerBorder.BorderBrush = Brush '#255B41'
            $BadgeBorder.Background = Brush '#1A3D2C'; $BadgeText.Foreground = Brush '#4ADE80'; $BadgeText.Text = '全部通过'
            $BannerTitle.Text = "环境洁净安全 · 所有 $($CheckDefs.Count) 项检测均已过关"
            $BannerSub.Text   = "当前出口 $($Cfg.AllowedIpText) ($($Cfg.ExpectedCountry))，请选择下方客户端安全启动"
            $BtnDesktop.IsEnabled = $true; $BtnChrome.IsEnabled = $true; $BtnCli.IsEnabled = $true
        } else {
            $BannerBorder.Background = Brush '#2C171B'; $BannerBorder.BorderBrush = Brush '#6E2832'
            $BadgeBorder.Background = Brush '#4A1D24'; $BadgeText.Foreground = Brush '#F87171'; $BadgeText.Text = '已锁定'
            $BannerTitle.Text = "发现 $($State.FailCnt) 项安全异常，已禁止启动 Claude"
            $BannerSub.Text   = '可切换到「3. 一键环境配置」修复问题后再点「全部重检」'
            $BtnDesktop.IsEnabled = $false; $BtnChrome.IsEnabled = $false; $BtnCli.IsEnabled = $false
        }
        if ($SelfTest) {
            foreach ($def in $CheckDefs) {
                $res = $State.GateResults[$def.Id]
                [Console]::WriteLine(("  [{0}] {1}: {2}" -f $res.Status, $def.Title, $res.Detail))
            }
            [Console]::WriteLine("SELFTEST_FINISHED FailCnt=$($State.FailCnt) WarnCnt=$($State.WarnCnt) DesktopBtn=$($BtnDesktop.IsEnabled)")
            $Window.Close()
        }
    }

    if ($State.IpFinished) {
        $State.IpFinished = $false
        if ($script:IpPS) { try { $script:IpPS.Dispose() } catch {}; $script:IpPS = $null }
        $BtnRunIp.IsEnabled = $true
        if ($State.IpReport) {
            $rep = $State.IpReport
            $IpVerdictTitle.Text = "体检结论：$($rep.Verdict)"
            $IpVerdictSub.Text   = "出口 IP: $($rep.PrimaryIp) | 地区: $($rep.CountryCode) | 类型: $($rep.ConnType) | Anthropic API: $(if ($rep.AnthropicOk) { '可用' } else { '异常' })"
            Render-IpDetails $rep
            $BtnCopyIpReport.IsEnabled = $true
            if ($rep.PrimaryIp) { $BtnApplyIpToCfg.IsEnabled = $true }
        } else {
            $IpVerdictTitle.Text = 'IP 体检失败'
            $IpVerdictSub.Text   = '无法连接到检测接口，请检查网络或代理状态'
        }
    }

    if (-not $State.GateRunning -and -not $State.IpRunning) {
        $Timer.Stop()
    }
})

# 事件绑定
$BtnRecheck.Add_Click({ Start-GateChecks })
$BtnOpenCfg.Add_Click({
    if (Get-Command code -ErrorAction SilentlyContinue) { Start-Process 'code' -ArgumentList "`"$($Cfg.ConfigPath)`"" }
    else { Start-Process 'notepad.exe' -ArgumentList "`"$($Cfg.ConfigPath)`"" }
})
$BtnRunIp.Add_Click({ Start-IpInspection })

$BtnApplyIpToCfg.Add_Click({
    if ($State.IpReport -and $State.IpReport.PrimaryIp) {
        $raw = Get-Content $Cfg.ConfigPath -Raw -Encoding UTF8 | ConvertFrom-Json
        $raw.expectedExitIp = $State.IpReport.PrimaryIp
        if ($State.IpReport.CountryCode) { $raw.expectedCountry = $State.IpReport.CountryCode }
        if ($State.IpReport.RecommendedWinTz) { $raw.expectedTimezone = $State.IpReport.RecommendedWinTz }
        [System.IO.File]::WriteAllText($Cfg.ConfigPath, ($raw | ConvertTo-Json -Depth 10), [System.Text.UTF8Encoding]::new($false))
        $IpVerdictSub.Text = "已将 $($State.IpReport.PrimaryIp) ($($State.IpReport.CountryCode)) 写入 launcher-config.json，正在重新核验门禁..."
        Start-GateChecks
    }
})

$BtnCopyIpReport.Add_Click({
    if ($State.IpReport) {
        $r = $State.IpReport
        $txt = @"
[Claude 安全启动器 - IP 深度体检报告]
结论: $($r.Verdict)
主出口 IP: $($r.PrimaryIp) (多源一致: $($r.IpConsistent))
国家/城市: $($r.CountryCode) / $($r.CityRegion) (CF Colo: $($r.CfColo))
ASN/ISP: $($r.AsnOrg) / $($r.Isp)
网络类型: $($r.ConnType) | ip-api proxy=$($r.IpApiProxy), hosting=$($r.IpApiHosting)
时区对齐: 出口 $($r.IanaTimezone) / 本机 $($r.CurrentWinTz)
Anthropic API: $($r.AnthropicApi)
IPv6 泄露探测: $(if ($r.Ipv6LeakSafe) { '安全' } else { $r.Ipv6LeakedAddr })
"@
        [System.Windows.Clipboard]::SetText($txt)
        $IpVerdictSub.Text = '已复制完整 IP 体检报告到剪贴板'
    }
})

# 一键配置事件
function Run-SetupAction([string]$Name, [scriptblock]$Action) {
    try {
        $SetupStatusText.Foreground = Brush '#F5B942'
        $SetupStatusText.Text = "正在执行：$Name..."
        $msg = & $Action
        $SetupStatusText.Foreground = Brush '#4ADE80'
        $SetupStatusText.Text = "完成：$msg"
        Start-GateChecks
    } catch {
        $SetupStatusText.Foreground = Brush '#F87171'
        $SetupStatusText.Text = "失败 ($Name)：$($_.Exception.Message)"
    }
}

$BtnSetupAll.Add_Click({
    Run-SetupAction '一键配置全部基础项' {
        $m1 = Set-SystemLocaleAndGeo -GeoId $Cfg.ExpectedGeoId -FirstLang $Cfg.ExpectedFirstLang
        $m2 = Set-DesktopLocaleClean -FirstLang $Cfg.ExpectedFirstLang
        $m3 = Initialize-IsolatedChromeEnv -Cfg $Cfg -RootDir $PSScriptRoot
        "$m1；$m2；$m3"
    }
})
$BtnSetupTz.Add_Click({
    Run-SetupAction '对齐系统时区' { Set-SystemTimezoneSafe -WinTimezone $Cfg.ExpectedTimezone }
})
$BtnSetupNet.Add_Click({
    Run-SetupAction '禁用物理网卡 IPv6 与 IPv4 转发' { Invoke-FixNetworkIPv6AndForwarding -TunName $Cfg.TunName }
})
$BtnSetupChrome.Add_Click({
    Run-SetupAction '初始化/修复隔离 Chrome' { Initialize-IsolatedChromeEnv -Cfg $Cfg -RootDir $PSScriptRoot }
})
$BtnSetupClean.Add_Click({
    $ans = [System.Windows.MessageBox]::Show(
        "将停止所有 Claude 进程，把旧历史会话、Cookies 与指纹归档备份后恢复洁净状态（会自动保留 Skills、Agents、CLAUDE.md、MCP 与大体积离线镜像）。是否继续？",
        "确认备份并清理",
        [System.Windows.MessageBoxButton]::YesNo,
        [System.Windows.MessageBoxImage]::Question
    )
    if ($ans -eq [System.Windows.MessageBoxResult]::Yes) {
        Run-SetupAction '备份并清理旧账号残留' { Invoke-SafeCleanClaudeResidues -FirstLang $Cfg.ExpectedFirstLang }
    }
})
$BtnExportClash.Add_Click({
    Run-SetupAction '导出 Clash 防泄漏脚本模板' {
        $dst = Export-ClashGuardScriptTemplate -OutDir $PSScriptRoot
        "已导出模板至 $dst"
    }
})

# 启动客户端事件
$BtnDesktop.Add_Click({
    if ($State.FailCnt -eq 0) { Start-Process 'explorer.exe' -ArgumentList "shell:AppsFolder\$($Cfg.ClaudeAppId)" }
})
$BtnChrome.Add_Click({
    if ($State.FailCnt -eq 0) {
        $cTag = $Cfg.ExpectedCountry.ToLower()
        Start-Process -FilePath $Cfg.ChromeExe -ArgumentList "--user-data-dir=`"$($Cfg.ChromeDataDir)`" --lang=$($Cfg.ExpectedFirstLang) --variations-override-country=$cTag --no-first-run --no-default-browser-check"
    }
})
$BtnCli.Add_Click({
    if ($State.FailCnt -eq 0) {
        $wt = Get-Command wt.exe -ErrorAction SilentlyContinue
        if ($wt) { Start-Process 'wt.exe' -ArgumentList "new-tab -d `"$env:USERPROFILE`" `"$($Cfg.ClaudeCliExe)`"" }
        else { Start-Process -FilePath $Cfg.ClaudeCliExe -WorkingDirectory $env:USERPROFILE }
    }
})

$Window.Add_Loaded({ Start-GateChecks })
[void]$Window.ShowDialog()

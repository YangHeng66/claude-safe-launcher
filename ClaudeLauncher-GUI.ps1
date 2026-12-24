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
        Title="Claude 安全环境工具箱 v2.1" Height="820" Width="850" MinHeight="700" MinWidth="740"
        WindowStartupLocation="CenterScreen" Background="#121418" Foreground="#ECEEF2"
        FontFamily="Microsoft YaHei UI, Segoe UI" ResizeMode="CanResizeWithGrip">
    <Window.Resources>
        <Style TargetType="TextBox" x:Key="DarkInput">
            <Setter Property="Background" Value="#121418"/>
            <Setter Property="Foreground" Value="#ECEEF2"/>
            <Setter Property="CaretBrush" Value="#ECEEF2"/>
            <Setter Property="BorderBrush" Value="#2E3646"/>
            <Setter Property="BorderThickness" Value="1"/>
            <Setter Property="Padding" Value="8,5"/>
            <Setter Property="FontSize" Value="12.5"/>
            <Setter Property="VerticalContentAlignment" Value="Center"/>
        </Style>
        <Style TargetType="ComboBox" x:Key="DarkCombo">
            <Setter Property="Background" Value="#121418"/>
            <Setter Property="Foreground" Value="#ECEEF2"/>
            <Setter Property="BorderBrush" Value="#2E3646"/>
            <Setter Property="BorderThickness" Value="1"/>
            <Setter Property="Padding" Value="8,4"/>
            <Setter Property="FontSize" Value="12.5"/>
            <Setter Property="ItemContainerStyle">
                <Setter.Value>
                    <Style TargetType="ComboBoxItem">
                        <Setter Property="Background" Value="#1A1E26"/>
                        <Setter Property="Foreground" Value="#ECEEF2"/>
                        <Setter Property="Padding" Value="8,5"/>
                    </Style>
                </Setter.Value>
            </Setter>
        </Style>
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
                <Button x:Name="TabBtnGate"  Content="1. 安全门禁与启动"      Style="{StaticResource TabBtn}" Background="#2B3445" Foreground="#FFFFFF" Margin="0,0,4,0"/>
                <Button x:Name="TabBtnIp"    Content="2. IP 深度体检"           Style="{StaticResource TabBtn}" Margin="0,0,4,0"/>
                <Button x:Name="TabBtnSetup" Content="3. 一键环境配置"         Style="{StaticResource TabBtn}" Margin="0,0,4,0"/>
                <Button x:Name="TabBtnTrans" Content="4. AI 实时译英 (Alt+~)"  Style="{StaticResource TabBtn}"/>
            </StackPanel>
        </Border>

        <!-- View 1: 安全门禁与启动 -->
        <Grid x:Name="ViewGate" Grid.Row="2" Visibility="Visible">
            <Grid.RowDefinitions>
                <RowDefinition Height="Auto"/>
                <RowDefinition Height="Auto"/>
                <RowDefinition Height="*"/>
                <RowDefinition Height="Auto"/>
            </Grid.RowDefinitions>

            <Border x:Name="BannerBorder" Grid.Row="0" Background="#1D222C" BorderBrush="#2E3646" BorderThickness="1"
                    CornerRadius="10" Padding="14,11" Margin="0,0,0,10">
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

            <!-- Claude 出口 IP 选择与运行中防直连守护控制条 -->
            <Border Grid.Row="1" Background="#171A21" BorderBrush="#262B36" BorderThickness="1" CornerRadius="10" Padding="12,9" Margin="0,0,0,10">
                <DockPanel>
                    <StackPanel DockPanel.Dock="Right" Orientation="Horizontal" VerticalAlignment="Center">
                        <Border x:Name="GuardBadge" Background="#1A3829" CornerRadius="6" Padding="8,4" Margin="0,0,8,0" VerticalAlignment="Center">
                            <TextBlock x:Name="GuardBadgeText" Text="守护检测中" FontSize="11.5" FontWeight="SemiBold" Foreground="#4ADE80"/>
                        </Border>
                        <CheckBox x:Name="ChkStrictKill" Content="非白名单强杀" Foreground="#CBD5E1" FontSize="12" VerticalAlignment="Center" Margin="0,0,8,0"
                                  ToolTip="运行中只要发现切换到直连或非当前所选 IP，2~3 秒内结束 Desktop/CLI/隔离 Chrome"/>
                        <Button x:Name="BtnRestartGuard" Content="重启守护" Style="{StaticResource BaseBtn}" Background="#2A3140" Padding="10,6" FontSize="12"/>
                    </StackPanel>

                    <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
                        <TextBlock Text="Claude IP:" FontSize="12.5" FontWeight="SemiBold" Foreground="#C5CDD9" VerticalAlignment="Center" Margin="0,0,8,0"/>
                        <ComboBox x:Name="CmbExitPreset" Style="{StaticResource DarkCombo}" Width="210" Margin="0,0,6,0" Foreground="#111111"/>
                        <TextBox x:Name="TxtExitIp" Style="{StaticResource DarkInput}" Width="145" Margin="0,0,6,0" ToolTip="支持输入单个或多个 IPv4（逗号分隔）"/>
                        <Button x:Name="BtnApplyExitIp" Content="应用" Style="{StaticResource BaseBtn}" Background="#2A8F6B" Padding="11,6" FontSize="12"/>
                    </StackPanel>
                </DockPanel>
            </Border>

            <Border Grid.Row="2" Background="#171A21" BorderBrush="#262B36" BorderThickness="1" CornerRadius="10" Padding="8">
                <ScrollViewer VerticalScrollBarVisibility="Auto">
                    <StackPanel x:Name="CheckListPanel"/>
                </ScrollViewer>
            </Border>

            <Grid Grid.Row="3" Margin="0,12,0,0">
                <Grid.ColumnDefinitions>
                    <ColumnDefinition Width="*"/>
                    <ColumnDefinition Width="8"/>
                    <ColumnDefinition Width="*"/>
                    <ColumnDefinition Width="8"/>
                    <ColumnDefinition Width="*"/>
                    <ColumnDefinition Width="8"/>
                    <ColumnDefinition Width="*"/>
                </Grid.ColumnDefinitions>
                <Button x:Name="BtnDesktop"   Grid.Column="0" Content="启动 Claude Desktop" Style="{StaticResource BaseBtn}" Background="#D97757" IsEnabled="False" Padding="10,9"/>
                <Button x:Name="BtnChrome"    Grid.Column="2" Content="启动 Claude Chrome"  Style="{StaticResource BaseBtn}" Background="#2E6CE6" IsEnabled="False" Padding="10,9"/>
                <Button x:Name="BtnCli"       Grid.Column="4" Content="启动 Claude Code"    Style="{StaticResource BaseBtn}" Background="#2A8F6B" IsEnabled="False" Padding="10,9"/>
                <Button x:Name="BtnRemoteCli" Grid.Column="6" Content="远程 Claude (容器)"  Style="{StaticResource BaseBtn}" Background="#6366F1" IsEnabled="False" Padding="10,9"
                        ToolTip="经 SSH 连入远程隔离容器（内置 nftables 防火墙锁死家宽出口 + tmux 持久化，即使本地门禁未过也可安全救急使用）"/>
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
                    <!-- 卡片 0: Claude 出口 IP 预设管理与防直连守护 -->
                    <Border Background="#171A21" BorderBrush="#262B36" BorderThickness="1" CornerRadius="10" Padding="14" Margin="0,0,0,10">
                        <StackPanel>
                            <DockPanel Margin="0,0,0,8">
                                <StackPanel DockPanel.Dock="Right" Orientation="Horizontal">
                                    <Button x:Name="BtnSavePreset" Content="保存预设并启用" Style="{StaticResource BaseBtn}" Background="#2A8F6B" Padding="12,7" FontSize="12" Margin="0,0,6,0"/>
                                    <Button x:Name="BtnDelPreset" Content="删除当前预设" Style="{StaticResource BaseBtn}" Background="#3A252B" Padding="10,7" FontSize="12"/>
                                </StackPanel>
                                <StackPanel>
                                    <TextBlock Text="Claude 出口 IP 预设管理 &amp; 运行中防直连守护" FontSize="14" FontWeight="Bold" Foreground="#F5F7FA"/>
                                    <TextBlock Text="配置多个允许的家宽/节点 IP（与后台防直连守护实时联动，改后 2 秒内自动生效；覆盖 Desktop / CLI / 隔离 Chrome）。"
                                               FontSize="12" Foreground="#949EAE" TextWrapping="Wrap" Margin="0,3,0,0"/>
                                </StackPanel>
                            </DockPanel>
                            <Grid Margin="0,2,0,6">
                                <Grid.ColumnDefinitions>
                                    <ColumnDefinition Width="170"/>
                                    <ColumnDefinition Width="8"/>
                                    <ColumnDefinition Width="*"/>
                                    <ColumnDefinition Width="8"/>
                                    <ColumnDefinition Width="80"/>
                                    <ColumnDefinition Width="8"/>
                                    <ColumnDefinition Width="180"/>
                                </Grid.ColumnDefinitions>
                                <TextBox x:Name="TxtPresetIp" Grid.Column="0" Style="{StaticResource DarkInput}" ToolTip="IP 地址（多个可用逗号分隔）"/>
                                <TextBox x:Name="TxtPresetLabel" Grid.Column="2" Style="{StaticResource DarkInput}" ToolTip="备注名，如：美国德州家宽 / 备用家宽"/>
                                <TextBox x:Name="TxtPresetCountry" Grid.Column="4" Style="{StaticResource DarkInput}" Text="$($Cfg.ExpectedCountry)" ToolTip="国家代码，如 US"/>
                                <TextBox x:Name="TxtPresetTz" Grid.Column="6" Style="{StaticResource DarkInput}" Text="$($Cfg.ExpectedTimezone)" ToolTip="Windows 时区名"/>
                            </Grid>
                            <TextBlock x:Name="SetupGuardDetail" Text="守护状态：检查中..." FontSize="11.5" Foreground="#8C95A6"/>
                        </StackPanel>
                    </Border>

                    <!-- 卡片 0.5: 远程隔离开发容器体检 (claude-dev) -->
                    <Border Background="#171A21" BorderBrush="#262B36" BorderThickness="1" CornerRadius="10" Padding="14" Margin="0,0,0,10">
                        <DockPanel>
                            <Button x:Name="BtnAuditRemote" DockPanel.Dock="Right" Content="检测远程容器环境" Style="{StaticResource BaseBtn}" Background="#6366F1" VerticalAlignment="Center"/>
                            <StackPanel Margin="0,0,16,0">
                                <TextBlock Text="远程隔离容器环境体检（claude-dev · 云端 tmux 持久化）" FontSize="14" FontWeight="SemiBold" Foreground="#F5F7FA"/>
                                <TextBlock Text="检测 SSH 远程隔离容器的出口 IP、Anthropic API 401、IPv6 阻断、语言配置及旧指纹是否洁净，适合长时间跑任务与出差救急。"
                                           FontSize="12" Foreground="#949EAE" TextWrapping="Wrap" Margin="0,4,0,0"/>
                            </StackPanel>
                        </DockPanel>
                    </Border>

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

        <!-- View 4: AI 实时译英 (Alt+~) -->
        <Grid x:Name="ViewTrans" Grid.Row="2" Visibility="Collapsed">
            <Grid.RowDefinitions>
                <RowDefinition Height="Auto"/>
                <RowDefinition Height="*"/>
                <RowDefinition Height="Auto"/>
            </Grid.RowDefinitions>

            <Border Grid.Row="0" Background="#1D222C" BorderBrush="#2E3646" BorderThickness="1" CornerRadius="10" Padding="14,12" Margin="0,0,0,12">
                <DockPanel>
                    <StackPanel DockPanel.Dock="Right" Orientation="Horizontal" VerticalAlignment="Center">
                        <Button x:Name="BtnStartBar" Content="开启/重启悬浮条" Style="{StaticResource BaseBtn}" Background="#2A8F6B" Padding="12,7" FontSize="12" Margin="0,0,8,0"/>
                        <Button x:Name="BtnStopBar"  Content="停止悬浮条"      Style="{StaticResource BaseBtn}" Background="#3A252B" Padding="12,7" FontSize="12"/>
                    </StackPanel>
                    <StackPanel VerticalAlignment="Center">
                        <StackPanel Orientation="Horizontal">
                            <TextBlock Text="悬浮 AI 实时译英输入条" FontSize="14" FontWeight="Bold" Foreground="#F0F2F5"/>
                            <Border x:Name="BarBadge" Background="#252B36" CornerRadius="5" Padding="8,2" Margin="10,0,0,0" VerticalAlignment="Center">
                                <TextBlock x:Name="BarBadgeText" Text="未运行" FontSize="11.5" FontWeight="SemiBold" Foreground="#94A3B8"/>
                            </Border>
                        </StackPanel>
                        <TextBlock Text="全局快捷键 Alt + ~ 呼出，保留搜狗/微软拼音打字手感，停顿自动译英，Enter 粘贴到原窗口由你确认发送"
                                   FontSize="12" Foreground="#949EAE" Margin="0,4,0,0"/>
                    </StackPanel>
                </DockPanel>
            </Border>

            <ScrollViewer Grid.Row="1" VerticalScrollBarVisibility="Auto">
                <StackPanel>
                    <Border Background="#171A21" BorderBrush="#262B36" BorderThickness="1" CornerRadius="10" Padding="16" Margin="0,0,0,10">
                        <StackPanel>
                            <TextBlock Text="DeepSeek 接口与翻译设置" FontSize="14" FontWeight="Bold" Foreground="#F5F7FA" Margin="0,0,0,10"/>

                            <Grid Margin="0,0,0,10">
                                <Grid.ColumnDefinitions>
                                    <ColumnDefinition Width="150"/>
                                    <ColumnDefinition Width="*"/>
                                </Grid.ColumnDefinitions>
                                <TextBlock Grid.Column="0" Text="DeepSeek API Key" FontSize="12.5" Foreground="#C5CDD9" VerticalAlignment="Center"/>
                                <PasswordBox x:Name="PwdDeepSeekKey" Grid.Column="1" Background="#121418" Foreground="#ECEEF2" CaretBrush="#ECEEF2"
                                             BorderBrush="#2E3646" BorderThickness="1" Padding="8,6" FontSize="12.5"/>
                            </Grid>

                            <Grid Margin="0,0,0,10">
                                <Grid.ColumnDefinitions>
                                    <ColumnDefinition Width="150"/>
                                    <ColumnDefinition Width="*"/>
                                    <ColumnDefinition Width="16"/>
                                    <ColumnDefinition Width="80"/>
                                    <ColumnDefinition Width="140"/>
                                </Grid.ColumnDefinitions>
                                <TextBlock Grid.Column="0" Text="API 地址 (Base URL)" FontSize="12.5" Foreground="#C5CDD9" VerticalAlignment="Center"/>
                                <TextBox x:Name="TxtTransApiBase" Grid.Column="1" Style="{StaticResource DarkInput}" Text="https://api.deepseek.com"/>
                                <TextBlock Grid.Column="3" Text="模型" FontSize="12.5" Foreground="#C5CDD9" VerticalAlignment="Center"/>
                                <TextBox x:Name="TxtTransModel" Grid.Column="4" Style="{StaticResource DarkInput}" Text="deepseek-chat"/>
                            </Grid>

                            <Grid Margin="0,0,0,12">
                                <Grid.ColumnDefinitions>
                                    <ColumnDefinition Width="150"/>
                                    <ColumnDefinition Width="100"/>
                                    <ColumnDefinition Width="18"/>
                                    <ColumnDefinition Width="*"/>
                                </Grid.ColumnDefinitions>
                                <TextBlock Grid.Column="0" Text="停顿预览延迟 (ms)" FontSize="12.5" Foreground="#C5CDD9" VerticalAlignment="Center"/>
                                <TextBox x:Name="TxtTransDebounce" Grid.Column="1" Style="{StaticResource DarkInput}" Text="550"/>
                                <StackPanel Grid.Column="3" Orientation="Horizontal" VerticalAlignment="Center">
                                    <CheckBox x:Name="ChkTransKeepOpen" Content="保持显示" Foreground="#CBD5E1" FontSize="12" Margin="0,0,10,0" IsChecked="True"/>
                                    <CheckBox x:Name="ChkTransAutoStart" Content="随Claude启动" Foreground="#CBD5E1" FontSize="12" Margin="0,0,10,0" IsChecked="True"/>
                                    <CheckBox x:Name="ChkTransAutoSend"  Content="自动发送" Foreground="#CBD5E1" FontSize="12" Margin="0,0,10,0"/>
                                    <CheckBox x:Name="ChkTransBootStart" Content="开机自启" Foreground="#60A5FA" FontSize="12"/>
                                </StackPanel>
                            </Grid>

                            <StackPanel Orientation="Horizontal">
                                <Button x:Name="BtnSaveTrans" Content="保存设置并热同步" Style="{StaticResource BaseBtn}" Background="#2E6CE6" Padding="14,8" FontSize="12.5" Margin="0,0,10,0"/>
                                <Button x:Name="BtnTestTrans" Content="测试 DeepSeek 翻译连通性" Style="{StaticResource BaseBtn}" Background="#2A3140" Padding="14,8" FontSize="12.5"/>
                            </StackPanel>
                        </StackPanel>
                    </Border>

                    <Border Background="#171A21" BorderBrush="#262B36" BorderThickness="1" CornerRadius="10" Padding="14">
                        <StackPanel>
                            <TextBlock Text="使用说明与防泄露机制" FontSize="13.5" FontWeight="SemiBold" Foreground="#F5F7FA" Margin="0,0,0,6"/>
                            <TextBlock FontSize="12" Foreground="#949EAE" TextWrapping="Wrap" LineHeight="20"
                                       Text="1. 按 Alt + ~ 在 Claude Desktop、隔离 Chrome 或 Claude Code 中呼出悬浮输入条，用系统中文输入法正常输入；&#x0A;2. 停顿约 0.55 秒后下方自动显示地道英文预览（严格保留代码块、路径、命令与标识符）；&#x0A;3. 按 Enter 立即将译文粘贴进刚才的输入框，由你亲自确认后再按回车发送；按 Shift+Enter 可换行，Esc 隐藏；&#x0A;4. api.deepseek.com 走国内直连 DIRECT，不经过美国家宽节点，不注入官方客户端进程。"/>
                        </StackPanel>
                    </Border>
                </StackPanel>
            </ScrollViewer>

            <Border Grid.Row="2" Background="#171A21" BorderBrush="#262B36" BorderThickness="1" CornerRadius="8" Padding="12,9" Margin="0,10,0,0">
                <TextBlock x:Name="TransStatusText" Text="状态：配置完 API Key 后点击「开启/重启悬浮条」，随时按 Alt + ~ 即可使用" FontSize="12" Foreground="#A6B0BE" TextWrapping="Wrap"/>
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
$TabBtnTrans    = $Window.FindName('TabBtnTrans')
$ViewGate       = $Window.FindName('ViewGate')
$ViewIp         = $Window.FindName('ViewIp')
$ViewSetup      = $Window.FindName('ViewSetup')
$ViewTrans      = $Window.FindName('ViewTrans')

$CheckListPanel = $Window.FindName('CheckListPanel')
$CmbExitPreset  = $Window.FindName('CmbExitPreset')
$TxtExitIp      = $Window.FindName('TxtExitIp')
$BtnApplyExitIp = $Window.FindName('BtnApplyExitIp')
$ChkStrictKill  = $Window.FindName('ChkStrictKill')
$GuardBadge     = $Window.FindName('GuardBadge')
$GuardBadgeText = $Window.FindName('GuardBadgeText')
$BtnRestartGuard = $Window.FindName('BtnRestartGuard')
$BannerBorder   = $Window.FindName('BannerBorder')
$BadgeBorder    = $Window.FindName('BadgeBorder')
$BadgeText      = $Window.FindName('BadgeText')
$BannerTitle    = $Window.FindName('BannerTitle')
$BannerSub      = $Window.FindName('BannerSub')
$BtnDesktop     = $Window.FindName('BtnDesktop')
$BtnChrome      = $Window.FindName('BtnChrome')
$BtnCli         = $Window.FindName('BtnCli')
$BtnRemoteCli   = $Window.FindName('BtnRemoteCli')

$IpBannerBorder  = $Window.FindName('IpBannerBorder')
$IpVerdictTitle  = $Window.FindName('IpVerdictTitle')
$IpVerdictSub    = $Window.FindName('IpVerdictSub')
$IpDetailsPanel  = $Window.FindName('IpDetailsPanel')
$BtnRunIp        = $Window.FindName('BtnRunIp')
$BtnApplyIpToCfg = $Window.FindName('BtnApplyIpToCfg')
$BtnCopyIpReport = $Window.FindName('BtnCopyIpReport')

$SetupStatusText = $Window.FindName('SetupStatusText')
$SetupGuardDetail = $Window.FindName('SetupGuardDetail')
$TxtPresetIp      = $Window.FindName('TxtPresetIp')
$TxtPresetLabel   = $Window.FindName('TxtPresetLabel')
$TxtPresetCountry = $Window.FindName('TxtPresetCountry')
$TxtPresetTz      = $Window.FindName('TxtPresetTz')
$BtnSavePreset    = $Window.FindName('BtnSavePreset')
$BtnDelPreset     = $Window.FindName('BtnDelPreset')
$BtnAuditRemote   = $Window.FindName('BtnAuditRemote')
$BtnSetupAll     = $Window.FindName('BtnSetupAll')
$BtnSetupTz      = $Window.FindName('BtnSetupTz')
$BtnSetupNet     = $Window.FindName('BtnSetupNet')
$BtnSetupChrome  = $Window.FindName('BtnSetupChrome')
$BtnSetupClean   = $Window.FindName('BtnSetupClean')
$BtnExportClash  = $Window.FindName('BtnExportClash')

$BarBadge          = $Window.FindName('BarBadge')
$BarBadgeText      = $Window.FindName('BarBadgeText')
$BtnStartBar       = $Window.FindName('BtnStartBar')
$BtnStopBar        = $Window.FindName('BtnStopBar')
$PwdDeepSeekKey    = $Window.FindName('PwdDeepSeekKey')
$TxtTransApiBase   = $Window.FindName('TxtTransApiBase')
$TxtTransModel     = $Window.FindName('TxtTransModel')
$TxtTransDebounce  = $Window.FindName('TxtTransDebounce')
$ChkTransKeepOpen  = $Window.FindName('ChkTransKeepOpen')
$ChkTransAutoStart = $Window.FindName('ChkTransAutoStart')
$ChkTransAutoSend  = $Window.FindName('ChkTransAutoSend')
$ChkTransBootStart = $Window.FindName('ChkTransBootStart')
$BtnSaveTrans      = $Window.FindName('BtnSaveTrans')
$BtnTestTrans      = $Window.FindName('BtnTestTrans')
$TransStatusText   = $Window.FindName('TransStatusText')

function Switch-Tab([string]$Name) {
    $ViewGate.Visibility  = if ($Name -eq 'Gate')  { 'Visible' } else { 'Collapsed' }
    $ViewIp.Visibility    = if ($Name -eq 'Ip')    { 'Visible' } else { 'Collapsed' }
    $ViewSetup.Visibility = if ($Name -eq 'Setup') { 'Visible' } else { 'Collapsed' }
    $ViewTrans.Visibility = if ($Name -eq 'Trans') { 'Visible' } else { 'Collapsed' }

    foreach ($pair in @(@($TabBtnGate, 'Gate'), @($TabBtnIp, 'Ip'), @($TabBtnSetup, 'Setup'), @($TabBtnTrans, 'Trans'))) {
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
$TabBtnTrans.Add_Click({ Refresh-TranslatorControls; Switch-Tab 'Trans' })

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
    IpRunning     = $false
    IpFinished    = $false
    IpProgress    = ''
    IpReport      = $null
    TransRunning  = $false
    TransFinished = $false
    TransResult   = ''
    TransError    = ''
    TransMs       = 0
    RemoteRunning  = $false
    RemoteFinished = $false
    RemoteReport   = $null
    RemoteError    = ''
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

$script:GatePS   = $null
$script:IpPS     = $null
$script:TransPS  = $null
$script:RemotePS = $null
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
            [Console]::WriteLine("SELFTEST_FINISHED FailCnt=$($State.FailCnt) WarnCnt=$($State.WarnCnt) DesktopBtn=$($BtnDesktop.IsEnabled) RemoteBtn=$($BtnRemoteCli.IsEnabled)")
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

    if ($State.TransFinished) {
        $State.TransFinished = $false
        if ($script:TransPS) { try { $script:TransPS.Dispose() } catch {}; $script:TransPS = $null }
        $BtnTestTrans.IsEnabled = $true
        if ($State.TransError) {
            $TransStatusText.Foreground = Brush '#F87171'
            $TransStatusText.Text = "测试失败：$($State.TransError)"
        } else {
            $TransStatusText.Foreground = Brush '#4ADE80'
            $TransStatusText.Text = "测试成功 ($($State.TransMs) ms)：$($State.TransResult)"
        }
    }

    if ($State.RemoteFinished) {
        $State.RemoteFinished = $false
        if ($script:RemotePS) { try { $script:RemotePS.Dispose() } catch {}; $script:RemotePS = $null }
        $BtnAuditRemote.IsEnabled = $true
        if ($State.RemoteError) {
            $SetupStatusText.Foreground = Brush '#F87171'
            $SetupStatusText.Text = "远程检测失败：$($State.RemoteError)"
        } elseif ($State.RemoteReport) {
            $rr = $State.RemoteReport
            $ok = ($rr.ExitIp -in $Cfg.AllowedIps) -and $rr.LangClean -and ($rr.ApiCode -eq '401') -and $rr.V6Blocked
            $SetupStatusText.Foreground = Brush $(if ($ok) { '#4ADE80' } else { '#F5B942' })
            $SetupStatusText.Text = "远程容器 ($($rr.HostAlias))：出口 $($rr.ExitIp) ($($rr.Country)/$($rr.Colo)) | API HTTP $($rr.ApiCode) | IPv6阻断=$($rr.V6Blocked) | 语言洁净=$($rr.LangClean) | 环境=$($rr.EnvInfo)"
        }
    }

    if (-not $State.GateRunning -and -not $State.IpRunning -and -not $State.TransRunning -and -not $State.RemoteRunning) {
        $Timer.Stop()
    }
})

# 事件绑定
function Refresh-GuardAndIpControls {
    $script:Cfg = Get-LauncherConfig -RootDir $PSScriptRoot
    $script:SuppressComboEvent = $true
    try {
        $CmbExitPreset.Items.Clear()
        $curKey = ($Cfg.AllowedIps -join ', ')
        $matchIdx = -1
        for ($i = 0; $i -lt $Cfg.ExitIpPresets.Count; $i++) {
            $p = $Cfg.ExitIpPresets[$i]
            $item = New-Object System.Windows.Controls.ComboBoxItem
            $item.Content = "$($p.Ip) · $($p.Label)"
            $item.Tag = $p
            [void]$CmbExitPreset.Items.Add($item)
            if ($p.Ip -eq $curKey) { $matchIdx = $i }
        }
        $customItem = New-Object System.Windows.Controls.ComboBoxItem
        $customItem.Content = '自定义输入...'
        $customItem.Tag = $null
        [void]$CmbExitPreset.Items.Add($customItem)
        $CmbExitPreset.SelectedIndex = if ($matchIdx -ge 0) { $matchIdx } else { $CmbExitPreset.Items.Count - 1 }
        $TxtExitIp.Text = $curKey
        $ChkStrictKill.IsChecked = $Cfg.GuardStrictIpKill

        $TxtPresetIp.Text = $curKey
        $TxtPresetLabel.Text = if ($matchIdx -ge 0) { $Cfg.ExitIpPresets[$matchIdx].Label } else { '自定义出口' }
        $TxtPresetCountry.Text = $Cfg.ExpectedCountry
        $TxtPresetTz.Text = $Cfg.ExpectedTimezone
    } finally {
        $script:SuppressComboEvent = $false
    }

    $gs = Get-ClaudeGuardStatus -Cfg $Cfg
    if (-not $gs.ScriptExists) {
        $GuardBadge.Background = Brush '#3B311B'; $GuardBadgeText.Foreground = Brush '#FBBF24'
        $GuardBadgeText.Text = '未找到守护脚本'
        $SetupGuardDetail.Text = "守护状态：未找到 $($Cfg.GuardScriptPath)"
    } elseif ($gs.Running -and $gs.Outdated) {
        $GuardBadge.Background = Brush '#3B311B'; $GuardBadgeText.Foreground = Brush '#FBBF24'
        $GuardBadgeText.Text = '旧版运行中 · 需重启'
        $SetupGuardDetail.Text = "守护状态：旧进程 PID $($gs.Pids -join ',') 尚未加载新版脚本，请点「重启守护」 | 最近日志：$($gs.LogTail)"
    } elseif ($gs.Running) {
        $GuardBadge.Background = Brush '#1A3829'; $GuardBadgeText.Foreground = Brush '#4ADE80'
        $GuardBadgeText.Text = if ($Cfg.GuardStrictIpKill) { '守护运行中 · 严格拦截' } else { '守护运行中 · 仅提示' }
        $SetupGuardDetail.Text = "守护状态：运行中 (PID $($gs.Pids -join ','), 任务 $($gs.TaskState)) | 最近日志：$($gs.LogTail)"
    } else {
        $GuardBadge.Background = Brush '#421C22'; $GuardBadgeText.Foreground = Brush '#F87171'
        $GuardBadgeText.Text = '防直连守护未运行'
        $SetupGuardDetail.Text = "守护状态：未运行 (任务 $($gs.TaskState))，建议立即点击「重启守护」"
    }
    Refresh-TranslatorControls
    $remoteOk = (-not [string]::IsNullOrWhiteSpace($Cfg.RemoteSshHost)) -and (Test-SshHostConfigured -HostAlias $Cfg.RemoteSshHost)
    $BtnRemoteCli.IsEnabled = $remoteOk
    $BtnAuditRemote.IsEnabled = $remoteOk
}

function Refresh-TranslatorControls {
    $tr = (Get-LauncherConfig -RootDir $PSScriptRoot).Translator
    $PwdDeepSeekKey.Password   = $tr.ApiKey
    $TxtTransApiBase.Text      = $tr.ApiBase
    $TxtTransModel.Text        = $tr.Model
    $TxtTransDebounce.Text       = [string]$tr.DebounceMs
    $ChkTransKeepOpen.IsChecked  = $tr.KeepOpen
    $ChkTransAutoStart.IsChecked = $tr.AutoStartWithClaude
    $ChkTransAutoSend.IsChecked  = $tr.AutoSend
    $ChkTransBootStart.IsChecked = (Get-TranslateBarAutoStart)

    $bs = Get-TranslateBarStatus -RootDir $PSScriptRoot
    if ($bs.Running) {
        $BarBadge.Background = Brush '#1A3829'; $BarBadgeText.Foreground = Brush '#4ADE80'
        $BarBadgeText.Text = "运行中 (PID $($bs.Pids -join ','))"
    } else {
        $BarBadge.Background = Brush '#252B36'; $BarBadgeText.Foreground = Brush '#94A3B8'
        $BarBadgeText.Text = '未运行'
    }
}

$CmbExitPreset.Add_SelectionChanged({
    if ($script:SuppressComboEvent) { return }
    $sel = $CmbExitPreset.SelectedItem
    if ($sel -and $sel.Tag) {
        $p = $sel.Tag
        $TxtExitIp.Text = $p.Ip
        $TxtPresetIp.Text = $p.Ip
        $TxtPresetLabel.Text = $p.Label
        if ($p.Country) { $TxtPresetCountry.Text = $p.Country }
        if ($p.Timezone) { $TxtPresetTz.Text = $p.Timezone }
    }
})

$BtnApplyExitIp.Add_Click({
    try {
        $sel = $CmbExitPreset.SelectedItem
        $c = ''; $tz = ''; $lbl = ''
        if ($sel -and $sel.Tag -and $sel.Tag.Ip -eq $TxtExitIp.Text.Trim()) {
            $c = $sel.Tag.Country; $tz = $sel.Tag.Timezone; $lbl = $sel.Tag.Label
        }
        $msg = Save-LauncherExitSettings -RootDir $PSScriptRoot -ExitIpInput $TxtExitIp.Text -Label $lbl -Country $c -Timezone $tz -StrictIpKill ([bool]$ChkStrictKill.IsChecked)
        Refresh-GuardAndIpControls
        $BannerSub.Text = "$msg（后台防直连守护已同步），正在重新检测..."
        Start-GateChecks
    } catch {
        [System.Windows.MessageBox]::Show($_.Exception.Message, '出口 IP 格式错误', [System.Windows.MessageBoxButton]::OK, [System.Windows.MessageBoxImage]::Warning) | Out-Null
    }
})

$ChkStrictKill.Add_Click({
    try {
        $null = Save-LauncherExitSettings -RootDir $PSScriptRoot -StrictIpKill ([bool]$ChkStrictKill.IsChecked)
        Refresh-GuardAndIpControls
    } catch {}
})

$BtnRestartGuard.Add_Click({
    try {
        $msg = Restart-ClaudeGuardService -Cfg (Get-LauncherConfig -RootDir $PSScriptRoot)
        Refresh-GuardAndIpControls
        $BannerSub.Text = $msg
        $SetupStatusText.Foreground = Brush '#4ADE80'
        $SetupStatusText.Text = "完成：$msg"
    } catch {
        [System.Windows.MessageBox]::Show($_.Exception.Message, '守护控制异常', [System.Windows.MessageBoxButton]::OK, [System.Windows.MessageBoxImage]::Error) | Out-Null
    }
})

$BtnSavePreset.Add_Click({
    Run-SetupAction '保存并切换 Claude 出口 IP 预设' {
        $msg = Save-LauncherExitSettings -RootDir $PSScriptRoot -ExitIpInput $TxtPresetIp.Text -Label $TxtPresetLabel.Text -Country $TxtPresetCountry.Text -Timezone $TxtPresetTz.Text -StrictIpKill ([bool]$ChkStrictKill.IsChecked)
        Refresh-GuardAndIpControls
        $msg
    }
})

$BtnDelPreset.Add_Click({
    Run-SetupAction '删除当前出口 IP 预设' {
        if ($Cfg.ExitIpPresets.Count -le 1) { throw '至少保留一条预设出口' }
        $msg = Save-LauncherExitSettings -RootDir $PSScriptRoot -RemovePresetIp $TxtPresetIp.Text
        Refresh-GuardAndIpControls
        $msg
    }
})

$BtnRecheck.Add_Click({ Refresh-GuardAndIpControls; Start-GateChecks })
$BtnOpenCfg.Add_Click({
    if (Get-Command code -ErrorAction SilentlyContinue) { Start-Process 'code' -ArgumentList "`"$($Cfg.ConfigPath)`"" }
    else { Start-Process 'notepad.exe' -ArgumentList "`"$($Cfg.ConfigPath)`"" }
})
$BtnRunIp.Add_Click({ Start-IpInspection })

$BtnApplyIpToCfg.Add_Click({
    if ($State.IpReport -and $State.IpReport.PrimaryIp) {
        $lbl = if ($State.IpReport.Isp) { "$($State.IpReport.CountryCode) $($State.IpReport.Isp)" } else { '' }
        $msg = Save-LauncherExitSettings -RootDir $PSScriptRoot -ExitIpInput $State.IpReport.PrimaryIp -Label $lbl -Country $State.IpReport.CountryCode -Timezone $State.IpReport.RecommendedWinTz
        Refresh-GuardAndIpControls
        $IpVerdictSub.Text = "$msg，已写入配置并同步防直连守护，正在重新核验门禁..."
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

# 翻译设置与悬浮条控制事件
$BtnSaveTrans.Add_Click({
    try {
        $deb = 550
        [void][int]::TryParse($TxtTransDebounce.Text.Trim(), [ref]$deb)
        $msg = Save-TranslatorSettings -RootDir $PSScriptRoot `
            -ApiBase $TxtTransApiBase.Text `
            -ApiKey $PwdDeepSeekKey.Password `
            -Model $TxtTransModel.Text `
            -DebounceMs $deb `
            -KeepOpen ([bool]$ChkTransKeepOpen.IsChecked) `
            -AutoSend ([bool]$ChkTransAutoSend.IsChecked) `
            -AutoStartWithClaude ([bool]$ChkTransAutoStart.IsChecked)
        $bootMsg = Set-TranslateBarAutoStart -RootDir $PSScriptRoot -Enable ([bool]$ChkTransBootStart.IsChecked)
        Refresh-TranslatorControls
        $TransStatusText.Foreground = Brush '#4ADE80'
        $TransStatusText.Text = "完成：$msg；$bootMsg"
    } catch {
        $TransStatusText.Foreground = Brush '#F87171'
        $TransStatusText.Text = "保存失败：$($_.Exception.Message)"
    }
})

$ChkTransBootStart.Add_Click({
    try {
        $m = Set-TranslateBarAutoStart -RootDir $PSScriptRoot -Enable ([bool]$ChkTransBootStart.IsChecked)
        $TransStatusText.Foreground = Brush '#4ADE80'
        $TransStatusText.Text = $m
    } catch {
        $TransStatusText.Foreground = Brush '#F87171'
        $TransStatusText.Text = "设置开机自启失败：$($_.Exception.Message)"
    }
})

$BtnStartBar.Add_Click({
    try {
        $msg = Start-TranslateBarService -RootDir $PSScriptRoot
        Refresh-TranslatorControls
        $TransStatusText.Foreground = Brush '#4ADE80'
        $TransStatusText.Text = "完成：$msg（按 Alt + ~ 呼出输入条）"
    } catch {
        $TransStatusText.Foreground = Brush '#F87171'
        $TransStatusText.Text = "启动失败：$($_.Exception.Message)"
    }
})

$BtnStopBar.Add_Click({
    $msg = Stop-TranslateBarService -RootDir $PSScriptRoot
    Refresh-TranslatorControls
    $TransStatusText.Foreground = Brush '#F5B942'
    $TransStatusText.Text = $msg
})

$BtnTestTrans.Add_Click({
    if ($State.TransRunning) { return }
    $key = $PwdDeepSeekKey.Password.Trim()
    if (-not $key) {
        $TransStatusText.Foreground = Brush '#F87171'
        $TransStatusText.Text = '测试失败：请先在上方填写 DeepSeek API Key'
        return
    }
    $State.TransRunning = $true
    $State.TransFinished = $false
    $State.TransResult = ''
    $State.TransError = ''
    $State.TransMs = 0
    $BtnTestTrans.IsEnabled = $false
    $TransStatusText.Foreground = Brush '#F5B942'
    $TransStatusText.Text = '正在异步调用 DeepSeek 接口测试翻译...'

    $transWorker = {
        param($State, $CorePath, $Key, $Base, $Model)
        . $CorePath
        $sw = [System.Diagnostics.Stopwatch]::StartNew()
        try {
            $State.TransResult = Invoke-DeepSeekTranslate -Text '帮我检查 C:\app\server.py 为什么启动报错' -ApiKey $Key -ApiBase $Base -Model $Model
        } catch {
            $State.TransError = $_.Exception.Message
        } finally {
            $sw.Stop()
            $State.TransMs = $sw.ElapsedMilliseconds
            $State.TransRunning = $false
            $State.TransFinished = $true
        }
    }
    $ps = [PowerShell]::Create()
    [void]$ps.AddScript($transWorker).AddArgument($State).AddArgument($CorePath).AddArgument($key).AddArgument($TxtTransApiBase.Text).AddArgument($TxtTransModel.Text)
    $script:TransPS = $ps
    [void]$ps.BeginInvoke()
    if (-not $Timer.IsEnabled) { $Timer.Start() }
})

# 启动客户端事件
$BtnDesktop.Add_Click({
    if ($State.FailCnt -eq 0) {
        Start-TranslateBarIfConfigured -RootDir $PSScriptRoot
        Start-Process 'explorer.exe' -ArgumentList "shell:AppsFolder\$($Cfg.ClaudeAppId)"
    }
})
$BtnChrome.Add_Click({
    if ($State.FailCnt -eq 0) {
        Start-TranslateBarIfConfigured -RootDir $PSScriptRoot
        $cTag = $Cfg.ExpectedCountry.ToLower()
        Start-Process -FilePath $Cfg.ChromeExe -ArgumentList "--user-data-dir=`"$($Cfg.ChromeDataDir)`" --lang=$($Cfg.ExpectedFirstLang) --variations-override-country=$cTag --no-first-run --no-default-browser-check"
    }
})
$BtnAuditRemote.Add_Click({
    if ($State.RemoteRunning) { return }
    $alias = $Cfg.RemoteSshHost
    if ([string]::IsNullOrWhiteSpace($alias)) {
        $SetupStatusText.Foreground = Brush '#F87171'
        $SetupStatusText.Text = '未在 launcher-config.json 中配置 remoteSshHost'
        return
    }
    $State.RemoteRunning = $true
    $State.RemoteFinished = $false
    $State.RemoteReport = $null
    $State.RemoteError = ''
    $BtnAuditRemote.IsEnabled = $false
    $SetupStatusText.Foreground = Brush '#F5B942'
    $SetupStatusText.Text = "正在通过 SSH 检测远程隔离容器 $alias..."

    $remoteWorker = {
        param($State, $CorePath, $Alias)
        . $CorePath
        try {
            $State.RemoteReport = Invoke-RemoteContainerAudit -HostAlias $Alias
        } catch {
            $State.RemoteError = $_.Exception.Message
        } finally {
            $State.RemoteRunning = $false
            $State.RemoteFinished = $true
        }
    }
    $ps = [PowerShell]::Create()
    [void]$ps.AddScript($remoteWorker).AddArgument($State).AddArgument($CorePath).AddArgument($alias)
    $script:RemotePS = $ps
    [void]$ps.BeginInvoke()
    if (-not $Timer.IsEnabled) { $Timer.Start() }
})

$BtnCli.Add_Click({
    if ($State.FailCnt -eq 0) {
        Start-TranslateBarIfConfigured -RootDir $PSScriptRoot
        $wt = Get-Command wt.exe -ErrorAction SilentlyContinue
        if ($wt) { Start-Process 'wt.exe' -ArgumentList "new-tab -d `"$env:USERPROFILE`" `"$($Cfg.ClaudeCliExe)`"" }
        else { Start-Process -FilePath $Cfg.ClaudeCliExe -WorkingDirectory $env:USERPROFILE }
    }
})
$BtnRemoteCli.Add_Click({
    try {
        Start-RemoteClaudeSession -RootDir $PSScriptRoot -HostAlias $Cfg.RemoteSshHost
    } catch {
        [System.Windows.MessageBox]::Show($_.Exception.Message, '启动远程 Claude 失败', [System.Windows.MessageBoxButton]::OK, [System.Windows.MessageBoxImage]::Error) | Out-Null
    }
})

$Window.Add_Loaded({ Refresh-GuardAndIpControls; Start-GateChecks })
[void]$Window.ShowDialog()

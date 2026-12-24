#requires -Version 5.1
param(
    [switch]$SelfTest,
    [switch]$ShowOnStart
)

Add-Type -AssemblyName PresentationFramework
Add-Type -AssemblyName PresentationCore
Add-Type -AssemblyName WindowsBase

$RootDir = $PSScriptRoot
$CorePath = Join-Path $RootDir 'ClaudeLauncher.Core.ps1'
. $CorePath

Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
using System.Threading;

public static class ClaudeInputNative {
    public const int WM_HOTKEY = 0x0312;
    public const uint MOD_ALT = 0x0001;
    public const uint MOD_NOREPEAT = 0x4000;
    public const uint VK_OEM_3 = 0xC0; // ~ / ` 键
    public const uint KEYEVENTF_KEYUP = 0x0002;
    public const byte VK_SHIFT = 0x10;
    public const byte VK_CONTROL = 0x11;
    public const byte VK_MENU = 0x12;
    public const byte VK_RETURN = 0x0D;
    public const byte VK_V = 0x56;

    [DllImport("user32.dll", SetLastError = true)]
    public static extern bool RegisterHotKey(IntPtr hWnd, int id, uint fsModifiers, uint vk);

    [DllImport("user32.dll", SetLastError = true)]
    public static extern bool UnregisterHotKey(IntPtr hWnd, int id);

    [DllImport("user32.dll")]
    public static extern IntPtr GetForegroundWindow();

    [DllImport("user32.dll")]
    public static extern bool SetForegroundWindow(IntPtr hWnd);

    [DllImport("user32.dll")]
    public static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint lpdwProcessId);

    [DllImport("kernel32.dll")]
    public static extern uint GetCurrentThreadId();

    [DllImport("user32.dll")]
    public static extern bool AttachThreadInput(uint idAttach, uint idAttachTo, bool fAttach);

    [DllImport("user32.dll")]
    public static extern bool IsIconic(IntPtr hWnd);

    [DllImport("user32.dll")]
    public static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);

    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    public static extern int GetWindowText(IntPtr hWnd, System.Text.StringBuilder lpString, int nMaxCount);

    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    public static extern int GetClassName(IntPtr hWnd, System.Text.StringBuilder lpClassName, int nMaxCount);

    [DllImport("user32.dll")]
    public static extern void keybd_event(byte bVk, byte bScan, uint dwFlags, UIntPtr dwExtraInfo);

    public static string GetWindowLabel(IntPtr hWnd) {
        if (hWnd == IntPtr.Zero) return "";
        var cls = new System.Text.StringBuilder(128);
        GetClassName(hWnd, cls, cls.Capacity);
        string c = cls.ToString();
        if (c == "Shell_TrayWnd" || c == "Shell_SecondaryTrayWnd" || c == "Progman" || c == "WorkerW" || c == "NotifyIconOverflowWindow" || c == "Windows.UI.Core.CoreWindow") return "";
        var sb = new System.Text.StringBuilder(128);
        GetWindowText(hWnd, sb, sb.Capacity);
        string t = sb.ToString().Trim();
        if (t.Length > 22) t = t.Substring(0, 22) + "...";
        return t;
    }

    public static void ForceForeground(IntPtr targetHwnd) {
        if (targetHwnd == IntPtr.Zero) return;
        if (IsIconic(targetHwnd)) ShowWindow(targetHwnd, 9); // SW_RESTORE
        IntPtr fg = GetForegroundWindow();
        uint curTid = GetCurrentThreadId();
        uint fgPid, tgtPid;
        uint fgTid = fg != IntPtr.Zero ? GetWindowThreadProcessId(fg, out fgPid) : 0;
        uint tgtTid = GetWindowThreadProcessId(targetHwnd, out tgtPid);
        if (fgTid != 0 && fgTid != curTid) AttachThreadInput(curTid, fgTid, true);
        if (tgtTid != 0 && tgtTid != curTid) AttachThreadInput(curTid, tgtTid, true);
        SetForegroundWindow(targetHwnd);
        if (tgtTid != 0 && tgtTid != curTid) AttachThreadInput(curTid, tgtTid, false);
        if (fgTid != 0 && fgTid != curTid) AttachThreadInput(curTid, fgTid, false);
    }

    public static void PasteAndOptionalEnter(IntPtr targetHwnd, bool autoEnter) {
        ForceForeground(targetHwnd);
        Thread.Sleep(75);
        // 清理可能残留的 Alt / Shift 修饰键，避免按成 Alt+V
        keybd_event(VK_MENU, 0, KEYEVENTF_KEYUP, UIntPtr.Zero);
        keybd_event(VK_SHIFT, 0, KEYEVENTF_KEYUP, UIntPtr.Zero);
        Thread.Sleep(15);
        keybd_event(VK_CONTROL, 0, 0, UIntPtr.Zero);
        keybd_event(VK_V, 0, 0, UIntPtr.Zero);
        Thread.Sleep(15);
        keybd_event(VK_V, 0, KEYEVENTF_KEYUP, UIntPtr.Zero);
        keybd_event(VK_CONTROL, 0, KEYEVENTF_KEYUP, UIntPtr.Zero);
        if (autoEnter) {
            Thread.Sleep(80);
            keybd_event(VK_RETURN, 0, 0, UIntPtr.Zero);
            keybd_event(VK_RETURN, 0, KEYEVENTF_KEYUP, UIntPtr.Zero);
        }
    }
}
"@

if (-not $SelfTest) {
    $created = $false
    $script:BarMutex = [Threading.Mutex]::new($true, 'Local\ClaudeTranslateBar', [ref]$created)
    if (-not $created) { exit 0 }
}

$script:Cfg = Get-LauncherConfig -RootDir $RootDir
if (-not $script:Cfg) { exit 1 }
$script:CfgMtime = (Get-Item $script:Cfg.ConfigPath).LastWriteTimeUtc

function Sync-BarConfig {
    try {
        $mt = (Get-Item $script:Cfg.ConfigPath -ErrorAction Stop).LastWriteTimeUtc
        if ($mt -ne $script:CfgMtime) {
            $script:Cfg = Get-LauncherConfig -RootDir $RootDir
            $script:CfgMtime = $mt
        }
    } catch {}
}

[xml]$BarXAML = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="AI 实时译英输入条" Width="740" SizeToContent="Height" MinHeight="125" MaxHeight="340"
        WindowStyle="None" AllowsTransparency="True" Background="Transparent"
        Topmost="True" ShowInTaskbar="False" ResizeMode="NoResize"
        FontFamily="Microsoft YaHei UI, Segoe UI">
    <Border Background="#F214171D" BorderBrush="#384357" BorderThickness="1.2" CornerRadius="12" Padding="14,11" Margin="8">
        <Border.Effect>
            <DropShadowEffect BlurRadius="18" ShadowDepth="4" Opacity="0.55" Color="#000000"/>
        </Border.Effect>
        <StackPanel>
            <!-- 顶栏（可拖拽） -->
            <DockPanel x:Name="DragHeader" Background="Transparent" Margin="0,0,0,8" Cursor="SizeAll">
                <StackPanel DockPanel.Dock="Right" Orientation="Horizontal" VerticalAlignment="Center">
                    <CheckBox x:Name="ChkKeepOpen" Content="保持显示" Foreground="#9CA6B8" FontSize="11.5" VerticalAlignment="Center" Margin="0,0,10,0" Cursor="Hand" ToolTip="上屏后不自动关闭悬浮条，便于连续输入"/>
                    <CheckBox x:Name="ChkAutoSend" Content="粘贴后自动发送" Foreground="#9CA6B8" FontSize="11.5" VerticalAlignment="Center" Margin="0,0,10,0" Cursor="Hand"/>
                    <Button x:Name="BtnClear" Content="清空" Background="#232833" Foreground="#B8C0CC" BorderThickness="0" Padding="8,3" FontSize="11.5" Margin="0,0,6,0" Cursor="Hand"/>
                    <Button x:Name="BtnHide" Content="Esc 隐藏" Background="#232833" Foreground="#B8C0CC" BorderThickness="0" Padding="8,3" FontSize="11.5" Cursor="Hand"/>
                </StackPanel>
                <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
                    <Border Background="#1E2D3D" CornerRadius="5" Padding="7,2" Margin="0,0,8,0">
                        <TextBlock Text="Alt + ~" FontSize="11" FontWeight="Bold" Foreground="#60A5FA"/>
                    </Border>
                    <TextBlock Text="AI 实时译英" FontSize="12.5" FontWeight="Bold" Foreground="#E5E9F0" VerticalAlignment="Center" Margin="0,0,6,0"/>
                    <TextBlock x:Name="TargetLabelText" Text="" FontSize="11" Foreground="#64748B" VerticalAlignment="Center" Margin="0,0,8,0"/>
                    <Border x:Name="StatusBadge" Background="#252B36" CornerRadius="5" Padding="7,2">
                        <TextBlock x:Name="StatusText" Text="就绪 · 输入中文停顿预览，Enter 上屏" FontSize="11" Foreground="#94A3B8"/>
                    </Border>
                </StackPanel>
            </DockPanel>

            <!-- 中文输入框 -->
            <Border Background="#101318" BorderBrush="#2C3444" BorderThickness="1" CornerRadius="8" Padding="8,6">
                <TextBox x:Name="TxtCnInput" Background="Transparent" Foreground="#F1F5F9" CaretBrush="#F1F5F9"
                         BorderThickness="0" FontSize="14" TextWrapping="Wrap" MaxHeight="110"
                         VerticalScrollBarVisibility="Auto" AcceptsReturn="True"/>
            </Border>

            <!-- 英文实时预览区 -->
            <Border x:Name="PreviewBox" Background="#191E28" BorderBrush="#252D3B" BorderThickness="1" CornerRadius="8" Padding="10,7" Margin="0,7,0,0">
                <DockPanel>
                    <TextBlock DockPanel.Dock="Left" Text="EN" FontSize="10.5" FontWeight="Bold" Foreground="#4ADE80" Margin="0,2,8,0" VerticalAlignment="Top"/>
                    <TextBox x:Name="TxtEnPreview" Background="Transparent" Foreground="#A7F3D0" BorderThickness="0"
                             FontSize="13" IsReadOnly="True" TextWrapping="Wrap" MaxHeight="115"
                             VerticalScrollBarVisibility="Auto" Text="在此输入中文，停顿片刻自动生成英文；按 Enter 粘贴到原输入框（Shift+Enter 换行）"/>
                </DockPanel>
            </Border>
        </StackPanel>
    </Border>
</Window>
"@

$Reader = New-Object System.Xml.XmlNodeReader $BarXAML
$Window = [Windows.Markup.XamlReader]::Load($Reader)

$DragHeader      = $Window.FindName('DragHeader')
$ChkKeepOpen     = $Window.FindName('ChkKeepOpen')
$ChkAutoSend     = $Window.FindName('ChkAutoSend')
$BtnClear        = $Window.FindName('BtnClear')
$BtnHide         = $Window.FindName('BtnHide')
$TargetLabelText = $Window.FindName('TargetLabelText')
$StatusBadge     = $Window.FindName('StatusBadge')
$StatusText      = $Window.FindName('StatusText')
$TxtCnInput      = $Window.FindName('TxtCnInput')
$TxtEnPreview    = $Window.FindName('TxtEnPreview')

$ChkKeepOpen.IsChecked = $script:Cfg.Translator.KeepOpen
$ChkAutoSend.IsChecked = $script:Cfg.Translator.AutoSend
$DragHeader.Add_MouseLeftButtonDown({ try { $Window.DragMove() } catch {} })

$script:TargetHwnd = [IntPtr]::Zero
$script:State = [hashtable]::Synchronized(@{
    SeqId            = 0
    LastSource       = ''
    LastEnglish      = ''
    LastError        = ''
    PendingSource    = ''
    PendingSeq       = 0
    Translating      = $false
    CommitRequested  = $false
    ActivePS         = $null
})

function Set-BarStatus([string]$Text, [string]$Bg = '#252B36', [string]$Fg = '#94A3B8') {
    $bc = New-Object System.Windows.Media.BrushConverter
    $StatusBadge.Background = $bc.ConvertFromString($Bg)
    $StatusText.Foreground  = $bc.ConvertFromString($Fg)
    $StatusText.Text        = $Text
}

function Position-BarNearBottomCenter {
    $wa = [System.Windows.SystemParameters]::WorkArea
    $Window.Left = $wa.Left + ($wa.Width - $Window.Width) / 2
    $Window.Top  = $wa.Bottom - 230
}

function Hide-AndRestoreFocus {
    $DebounceTimer.Stop()
    $script:State.CommitRequested = $false
    $Window.Hide()
    if ($script:TargetHwnd -ne [IntPtr]::Zero) {
        [ClaudeInputNative]::ForceForeground($script:TargetHwnd)
    }
}

function Commit-TextToTarget([string]$TextToPaste) {
    if ([string]::IsNullOrWhiteSpace($TextToPaste)) { return }
    $copied = $false
    for ($i = 0; $i -lt 5; $i++) {
        try {
            [System.Windows.Clipboard]::SetText($TextToPaste)
            $copied = $true
            break
        } catch {
            Start-Sleep -Milliseconds 30
        }
    }
    if (-not $copied) {
        Set-BarStatus '写入剪贴板失败' '#421C22' '#F87171'
        return
    }
    $autoEnter = [bool]$ChkAutoSend.IsChecked
    $keepOpen  = [bool]$ChkKeepOpen.IsChecked
    $tgt = $script:TargetHwnd
    $DebounceTimer.Stop()
    $script:State.CommitRequested = $false
    $TxtCnInput.Text = ''
    $script:State.LastSource  = ''
    $script:State.LastEnglish = ''
    if (-not $keepOpen) {
        $Window.Hide()
        [ClaudeInputNative]::PasteAndOptionalEnter($tgt, $autoEnter)
    } else {
        [ClaudeInputNative]::PasteAndOptionalEnter($tgt, $autoEnter)
        if ($autoEnter) {
            Start-Sleep -Milliseconds 60
            [ClaudeInputNative]::ForceForeground($Hwnd)
            $Window.Activate() | Out-Null
            $TxtCnInput.Focus() | Out-Null
            Set-BarStatus '已粘贴并发送 · 可继续输入下一句' '#1A3829' '#4ADE80'
        } else {
            Set-BarStatus '已粘贴到原窗口 · 回车确认发送，Alt+~ 切回继续打字' '#1A3829' '#4ADE80'
        }
    }
}

function Start-TranslateAsync([string]$SourceText, [bool]$CommitWhenDone) {
    Sync-BarConfig
    $trimmed = $SourceText.Trim()
    if (-not $trimmed) { return }
    if (-not (Test-ContainsChinese -Text $trimmed)) {
        $script:State.LastSource  = $trimmed
        $script:State.LastEnglish = $trimmed
        $TxtEnPreview.Text = $trimmed
        Set-BarStatus '纯英文 · 按 Enter 直接上屏' '#1A3829' '#4ADE80'
        if ($CommitWhenDone) { Commit-TextToTarget $trimmed }
        return
    }
    if ($script:State.LastSource -eq $trimmed -and $script:State.LastEnglish) {
        $TxtEnPreview.Text = $script:State.LastEnglish
        Set-BarStatus '已译好 · 按 Enter 上屏' '#1A3829' '#4ADE80'
        if ($CommitWhenDone) { Commit-TextToTarget $script:State.LastEnglish }
        return
    }

    $trCfg = $script:Cfg.Translator
    if ([string]::IsNullOrWhiteSpace($trCfg.ApiKey)) {
        $TxtEnPreview.Text = '尚未配置 DeepSeek API Key，请打开 Claude 启动器「4. AI 实时译英」填写保存。'
        Set-BarStatus '缺少 API Key' '#421C22' '#F87171'
        $script:State.CommitRequested = $false
        return
    }

    $script:State.SeqId++
    $seq = $script:State.SeqId
    $script:State.PendingSource = $trimmed
    $script:State.PendingSeq    = $seq
    $script:State.Translating   = $true
    $script:State.CommitRequested = $CommitWhenDone
    $script:State.LastError     = ''

    Set-BarStatus $(if ($CommitWhenDone) { '正在快译并上屏...' } else { 'DeepSeek 翻译中...' }) '#3B311B' '#F5B942'

    $worker = {
        param($State, $CorePath, $Text, $ApiKey, $ApiBase, $Model, $Seq)
        . $CorePath
        try {
            $eng = Invoke-DeepSeekTranslate -Text $Text -ApiKey $ApiKey -ApiBase $ApiBase -Model $Model
            if ($Seq -eq $State.SeqId) {
                $State.LastSource  = $Text
                $State.LastEnglish = $eng
                $State.LastError   = ''
            }
        } catch {
            if ($Seq -eq $State.SeqId) {
                $State.LastError = $_.Exception.Message
            }
        } finally {
            if ($Seq -eq $State.SeqId) {
                $State.Translating = $false
            }
        }
    }

    $ps = [PowerShell]::Create()
    [void]$ps.AddScript($worker).AddArgument($script:State).AddArgument($CorePath).AddArgument($trimmed).AddArgument($trCfg.ApiKey).AddArgument($trCfg.ApiBase).AddArgument($trCfg.Model).AddArgument($seq)
    $script:State.ActivePS = $ps
    [void]$ps.BeginInvoke()
    if (-not $PollTimer.IsEnabled) { $PollTimer.Start() }
}

$DebounceTimer = New-Object System.Windows.Threading.DispatcherTimer
$DebounceTimer.Interval = [TimeSpan]::FromMilliseconds($script:Cfg.Translator.DebounceMs)
$DebounceTimer.Add_Tick({
    $DebounceTimer.Stop()
    $txt = $TxtCnInput.Text.Trim()
    if ($txt) { Start-TranslateAsync -SourceText $txt -CommitWhenDone $false }
})

$PollTimer = New-Object System.Windows.Threading.DispatcherTimer
$PollTimer.Interval = [TimeSpan]::FromMilliseconds(40)
$PollTimer.Add_Tick({
    if ($script:State.Translating) { return }
    $PollTimer.Stop()
    if ($script:State.ActivePS) { try { $script:State.ActivePS.Dispose() } catch {}; $script:State.ActivePS = $null }

    if ($script:State.LastError) {
        $TxtEnPreview.Text = $script:State.LastError
        Set-BarStatus '翻译失败' '#421C22' '#F87171'
        $script:State.CommitRequested = $false
        return
    }

    $curTxt = $TxtCnInput.Text.Trim()
    if ($script:State.LastEnglish -and $script:State.LastSource -eq $curTxt) {
        $TxtEnPreview.Text = $script:State.LastEnglish
        Set-BarStatus '已译好 · Enter 粘贴到原窗口' '#1A3829' '#4ADE80'
        if ($script:State.CommitRequested) {
            Commit-TextToTarget $script:State.LastEnglish
        }
    }
})

$TxtCnInput.Add_TextChanged({
    Sync-BarConfig
    $DebounceTimer.Interval = [TimeSpan]::FromMilliseconds($script:Cfg.Translator.DebounceMs)
    $script:State.CommitRequested = $false
    $cur = $TxtCnInput.Text.Trim()
    if (-not $cur) {
        $DebounceTimer.Stop()
        $TxtEnPreview.Text = '在此输入中文，停顿片刻自动生成英文；按 Enter 粘贴到原输入框（Shift+Enter 换行）'
        Set-BarStatus '就绪 · 输入中文停顿预览，Enter 上屏' '#252B36' '#94A3B8'
        return
    }
    if (-not (Test-ContainsChinese -Text $cur)) {
        $DebounceTimer.Stop()
        $TxtEnPreview.Text = $cur
        $script:State.LastSource  = $cur
        $script:State.LastEnglish = $cur
        Set-BarStatus '纯英文 · Enter 直接上屏' '#1A3829' '#4ADE80'
        return
    }
    if ($script:State.LastSource -ne $cur) {
        Set-BarStatus '输入中 · 停顿自动译英...' '#252B36' '#94A3B8'
        $DebounceTimer.Stop()
        $DebounceTimer.Start()
    }
})

$TxtCnInput.Add_PreviewKeyDown({
    param($sender, $e)
    if ($e.Key -eq [System.Windows.Input.Key]::Escape) {
        $e.Handled = $true
        Hide-AndRestoreFocus
        return
    }
    if ($e.Key -eq [System.Windows.Input.Key]::Enter) {
        $mods = [System.Windows.Input.Keyboard]::Modifiers
        if (($mods -band [System.Windows.Input.ModifierKeys]::Shift) -eq [System.Windows.Input.ModifierKeys]::Shift) {
            return # Shift+Enter 插入换行
        }
        $e.Handled = $true
        $DebounceTimer.Stop()
        $cur = $TxtCnInput.Text.Trim()
        if (-not $cur) {
            Hide-AndRestoreFocus
            return
        }
        if ($script:State.LastSource -eq $cur -and $script:State.LastEnglish -and -not $script:State.Translating) {
            Commit-TextToTarget $script:State.LastEnglish
        } else {
            Start-TranslateAsync -SourceText $cur -CommitWhenDone $true
        }
    }
})

$BtnClear.Add_Click({
    $TxtCnInput.Text = ''
    $TxtCnInput.Focus() | Out-Null
})
$BtnHide.Add_Click({ Hide-AndRestoreFocus })
$ChkKeepOpen.Add_Click({
    try { $null = Save-TranslatorSettings -RootDir $RootDir -KeepOpen ([bool]$ChkKeepOpen.IsChecked) } catch {}
    $TxtCnInput.Focus() | Out-Null
})
$ChkAutoSend.Add_Click({
    try { $null = Save-TranslatorSettings -RootDir $RootDir -AutoSend ([bool]$ChkAutoSend.IsChecked) } catch {}
    $TxtCnInput.Focus() | Out-Null
})

# 创建隐藏句柄并挂载全局 Alt + ~ 热键
$Helper = New-Object System.Windows.Interop.WindowInteropHelper($Window)
$Hwnd = $Helper.EnsureHandle()
$HwndSource = [System.Windows.Interop.HwndSource]::FromHwnd($Hwnd)
$HotKeyId = 9001

function Update-TargetWindow([IntPtr]$Candidate) {
    if ($Candidate -eq [IntPtr]::Zero -or $Candidate -eq $Hwnd) { return }
    $lbl = [ClaudeInputNative]::GetWindowLabel($Candidate)
    if ($lbl) {
        $script:TargetHwnd = $Candidate
        $TargetLabelText.Text = "→ $lbl"
    }
}

# 悬浮条常驻显示期间，实时追踪用户用鼠标切到的最新外部聊天/编辑器窗口，防止贴回旧窗口
$FocusWatchTimer = New-Object System.Windows.Threading.DispatcherTimer
$FocusWatchTimer.Interval = [TimeSpan]::FromMilliseconds(300)
$FocusWatchTimer.Add_Tick({
    if (-not $Window.IsVisible) { return }
    $fg = [ClaudeInputNative]::GetForegroundWindow()
    if ($fg -ne [IntPtr]::Zero -and $fg -ne $Hwnd) {
        Update-TargetWindow $fg
    }
})
$FocusWatchTimer.Start()

$WndProc = {
    param([IntPtr]$hwnd, [int]$msg, [IntPtr]$wParam, [IntPtr]$lParam, [ref]$handled)
    if ($msg -eq [ClaudeInputNative]::WM_HOTKEY -and $wParam.ToInt32() -eq $HotKeyId) {
        $handled.Value = $true
        $fg = [ClaudeInputNative]::GetForegroundWindow()
        if ($Window.IsVisible) {
            if ($fg -ne $Hwnd) {
                Sync-BarConfig
                $ChkKeepOpen.IsChecked = $script:Cfg.Translator.KeepOpen
                $ChkAutoSend.IsChecked = $script:Cfg.Translator.AutoSend
                Update-TargetWindow $fg
                [ClaudeInputNative]::ForceForeground($Hwnd)
                $Window.Activate() | Out-Null
                $TxtCnInput.Focus() | Out-Null
            } else {
                Hide-AndRestoreFocus
            }
        } else {
            Sync-BarConfig
            $ChkKeepOpen.IsChecked = $script:Cfg.Translator.KeepOpen
            $ChkAutoSend.IsChecked = $script:Cfg.Translator.AutoSend
            Update-TargetWindow $fg
            Position-BarNearBottomCenter
            $Window.Show()
            [ClaudeInputNative]::ForceForeground($Hwnd)
            $Window.Activate() | Out-Null
            $TxtCnInput.Focus() | Out-Null
            $TxtCnInput.SelectAll()
        }
    }
    return [IntPtr]::Zero
}
$HwndSource.AddHook($WndProc)

$Registered = [ClaudeInputNative]::RegisterHotKey($Hwnd, $HotKeyId, ([ClaudeInputNative]::MOD_ALT -bor [ClaudeInputNative]::MOD_NOREPEAT), [ClaudeInputNative]::VK_OEM_3)

if ($SelfTest) {
    $passDirect = Invoke-DeepSeekTranslate -Text 'git status --short' -ApiKey ''
    $missingOk = $false
    try { $null = Invoke-DeepSeekTranslate -Text '测试中文' -ApiKey '' } catch { $missingOk = $true }
    if ($Registered) { [void][ClaudeInputNative]::UnregisterHotKey($Hwnd, $HotKeyId) }
    [Console]::WriteLine("TRANSLATEBAR_SELFTEST HotkeyReg=$Registered EnglishPassthrough=$([bool]($passDirect -eq 'git status --short')) MissingKeyBlocked=$missingOk")
    if (-not $missingOk) { exit 1 }
    exit 0
}

if (-not $Registered) {
    [System.Windows.MessageBox]::Show('全局快捷键 Alt + ~ 注册失败，可能被其他软件占用。', 'AI 实时译英输入条', [System.Windows.MessageBoxButton]::OK, [System.Windows.MessageBoxImage]::Warning) | Out-Null
    exit 2
}

if ($ShowOnStart) {
    Position-BarNearBottomCenter
    $Window.Show()
    [ClaudeInputNative]::ForceForeground($Hwnd)
    $TxtCnInput.Focus() | Out-Null
}

$App = New-Object System.Windows.Application
$App.ShutdownMode = [System.Windows.ShutdownMode]::OnExplicitShutdown
try {
    [void]$App.Run()
} finally {
    [void][ClaudeInputNative]::UnregisterHotKey($Hwnd, $HotKeyId)
}

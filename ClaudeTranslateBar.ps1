#requires -Version 5.1
param(
    [switch]$SelfTest,
    [switch]$ShowOnStart
)

Add-Type -AssemblyName PresentationFramework
Add-Type -AssemblyName PresentationCore
Add-Type -AssemblyName WindowsBase
Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes

$RootDir = $PSScriptRoot
$CorePath = Join-Path $RootDir 'ClaudeLauncher.Core.ps1'
. $CorePath

Add-Type -ReferencedAssemblies 'PresentationCore', 'WindowsBase', 'System.Web.Extensions', 'UIAutomationClient', 'UIAutomationTypes' -TypeDefinition @"
using System;
using System.Collections.Generic;
using System.IO;
using System.Net;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;
using System.Web.Script.Serialization;
using System.Windows.Automation;
using System.Windows.Interop;

public static class ClaudeInputNative {
    public const int WM_HOTKEY = 0x0312;
    public const int WM_MOUSEACTIVATE = 0x0021;
    public const uint MOD_ALT = 0x0001;
    public const uint MOD_NOREPEAT = 0x4000;
    public const uint VK_OEM_3 = 0xC0; // ~ / ` 键
    const uint KEYEVENTF_KEYUP = 0x0002;
    const byte VK_SHIFT = 0x10;
    const byte VK_CONTROL = 0x11;
    const byte VK_MENU = 0x12;
    const byte VK_RETURN = 0x0D;
    const byte VK_V = 0x56;

    [StructLayout(LayoutKind.Sequential)] struct RECT { public int L, T, R, B; }
    [StructLayout(LayoutKind.Sequential)] struct POINT { public int X, Y; }
    [StructLayout(LayoutKind.Sequential)] struct MONITORINFO { public int cbSize; public RECT rcMonitor; public RECT rcWork; public uint dwFlags; }

    [DllImport("user32.dll", SetLastError = true)] public static extern bool RegisterHotKey(IntPtr hWnd, int id, uint fsModifiers, uint vk);
    [DllImport("user32.dll", SetLastError = true)] public static extern bool UnregisterHotKey(IntPtr hWnd, int id);
    [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] public static extern bool IsWindow(IntPtr hWnd);
    [DllImport("user32.dll")] public static extern bool IsHungAppWindow(IntPtr hWnd);
    [DllImport("user32.dll")] static extern bool SetForegroundWindow(IntPtr hWnd);
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint lpdwProcessId);
    [DllImport("kernel32.dll")] static extern uint GetCurrentThreadId();
    [DllImport("user32.dll")] static extern bool AttachThreadInput(uint idAttach, uint idAttachTo, bool fAttach);
    [DllImport("user32.dll")] static extern bool IsIconic(IntPtr hWnd);
    [DllImport("user32.dll")] static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetWindowText(IntPtr hWnd, StringBuilder lpString, int nMaxCount);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetClassName(IntPtr hWnd, StringBuilder lpClassName, int nMaxCount);
    [DllImport("user32.dll")] static extern void keybd_event(byte bVk, byte bScan, uint dwFlags, UIntPtr dwExtraInfo);
    [DllImport("user32.dll")] static extern short GetAsyncKeyState(int vKey);
    [DllImport("user32.dll")] static extern IntPtr MonitorFromWindow(IntPtr hWnd, uint flags);
    [DllImport("user32.dll")] static extern IntPtr MonitorFromPoint(POINT pt, uint flags);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern bool GetMonitorInfo(IntPtr hMonitor, ref MONITORINFO mi);
    [DllImport("user32.dll")] static extern bool GetCursorPos(out POINT pt);

    public static bool PillMode;
    static Action onHotKey;
    static int hotKeyId;

    public static void AttachHook(HwndSource source, int id, Action handler) {
        hotKeyId = id;
        onHotKey = handler;
        source.AddHook(Hook);
    }

    static IntPtr Hook(IntPtr hwnd, int msg, IntPtr wParam, IntPtr lParam, ref bool handled) {
        if (msg == WM_HOTKEY && wParam.ToInt32() == hotKeyId) {
            handled = true;
            onHotKey();
        } else if (msg == WM_MOUSEACTIVATE && PillMode) {
            // 胶囊状态下按住拖动时不抢焦点，松开且没移动才算点击展开
            handled = true;
            return new IntPtr(3); // MA_NOACTIVATE
        }
        return IntPtr.Zero;
    }

    static double[] WorkArea(IntPtr monitor) {
        var mi = new MONITORINFO();
        mi.cbSize = Marshal.SizeOf(typeof(MONITORINFO));
        GetMonitorInfo(monitor, ref mi);
        return new double[] { mi.rcWork.L, mi.rcWork.T, mi.rcWork.R, mi.rcWork.B };
    }

    public static double[] WorkAreaFromWindow(IntPtr hWnd) {
        return WorkArea(MonitorFromWindow(hWnd, hWnd == IntPtr.Zero ? 1u : 2u));
    }

    public static double[] WorkAreaFromCursor() {
        POINT p; GetCursorPos(out p);
        return WorkArea(MonitorFromPoint(p, 2));
    }

    public static double[] CursorPos() {
        POINT p; GetCursorPos(out p);
        return new double[] { p.X, p.Y };
    }

    static readonly uint ownPid = (uint)System.Diagnostics.Process.GetCurrentProcess().Id;
    static uint lastPid;
    static string lastName;

    public static bool IsOwnWindow(IntPtr hWnd) {
        uint pid; GetWindowThreadProcessId(hWnd, out pid);
        return pid == ownPid;
    }

    static readonly System.Text.RegularExpressions.Regex ClaudeTab =
        new System.Text.RegularExpressions.Regex(@"(^|[-\u2013\u2014] )Claude [-\u2013\u2014] (Google Chrome|Mozilla Firefox|.*Edge)$");

    public static bool IsClaudeTabTitle(string title) { return ClaudeTab.IsMatch(title); }

    // Claude 桌面端按进程名认；网页版只能靠浏览器标题
    public static bool IsClaudeWindow(IntPtr hWnd) {
        uint pid; GetWindowThreadProcessId(hWnd, out pid);
        if (pid == 0) return false;
        if (pid != lastPid) {
            try { using (var p = System.Diagnostics.Process.GetProcessById((int)pid)) lastName = p.ProcessName.ToLowerInvariant(); }
            catch { return false; }
            lastPid = pid;
        }
        string name = lastName;
        if (name == "claude") return true;
        return (name == "chrome" || name == "msedge" || name == "firefox") && IsClaudeTabTitle(GetWindowLabel(hWnd));
    }

    public static string GetWindowLabel(IntPtr hWnd) {
        if (hWnd == IntPtr.Zero) return "";
        var cls = new StringBuilder(128);
        GetClassName(hWnd, cls, cls.Capacity);
        string c = cls.ToString();
        if (c == "Shell_TrayWnd" || c == "Shell_SecondaryTrayWnd" || c == "Progman" || c == "WorkerW" || c == "NotifyIconOverflowWindow" || c == "Windows.UI.Core.CoreWindow") return "";
        var sb = new StringBuilder(512);
        GetWindowText(hWnd, sb, sb.Capacity);
        return sb.ToString().Trim();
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

    public static bool SwitchTo(IntPtr target, int timeoutMs) {
        if (!IsWindow(target) || IsHungAppWindow(target)) return false;
        ForceForeground(target);
        for (int t = 0; t < timeoutMs; t += 15) {
            if (GetForegroundWindow() == target) return true;
            Thread.Sleep(15);
        }
        return GetForegroundWindow() == target;
    }

    // 物理按键还按着就切窗口，系统的按键重复会落到目标窗口里，造成误发送或重复粘贴
    static void WaitReleased(int vk, int timeoutMs) {
        for (int t = 0; t < timeoutMs && (GetAsyncKeyState(vk) & 0x8000) != 0; t += 10) Thread.Sleep(10);
    }
    public static void WaitEnterReleased(int timeoutMs) { WaitReleased(VK_RETURN, timeoutMs); }
    public static void WaitPasteKeyReleased(int timeoutMs) { WaitReleased(VK_V, timeoutMs); }

    public static bool IsMouseDown() {
        return GetAsyncKeyState(1) < 0 || GetAsyncKeyState(2) < 0 || GetAsyncKeyState(4) < 0;
    }

    public static void SendPaste() {
        Thread.Sleep(60);
        // 清理可能残留的 Alt / Shift 修饰键，避免按成 Alt+V
        keybd_event(VK_MENU, 0, KEYEVENTF_KEYUP, UIntPtr.Zero);
        keybd_event(VK_SHIFT, 0, KEYEVENTF_KEYUP, UIntPtr.Zero);
        Thread.Sleep(15);
        keybd_event(VK_CONTROL, 0, 0, UIntPtr.Zero);
        keybd_event(VK_V, 0, 0, UIntPtr.Zero);
        Thread.Sleep(15);
        keybd_event(VK_V, 0, KEYEVENTF_KEYUP, UIntPtr.Zero);
        keybd_event(VK_CONTROL, 0, KEYEVENTF_KEYUP, UIntPtr.Zero);
    }

    public static bool SendEnter(IntPtr target) {
        Thread.Sleep(80);
        if (GetForegroundWindow() != target) return false;
        keybd_event(VK_RETURN, 0, 0, UIntPtr.Zero);
        keybd_event(VK_RETURN, 0, KEYEVENTF_KEYUP, UIntPtr.Zero);
        return true;
    }
}

// 在后台线程里通过 UI Automation 跟踪 Claude 输入框（含外层圆角框）的屏幕位置，避免跨进程调用卡住界面
public static class ComposerTracker {
    static readonly AutoResetEvent wake = new AutoResetEvent(false);
    static readonly ManualResetEvent first = new ManualResetEvent(false);
    static readonly Condition editCondition = new AndCondition(
        new PropertyCondition(AutomationElement.ControlTypeProperty, ControlType.Edit),
        new PropertyCondition(AutomationElement.IsKeyboardFocusableProperty, true));
    static readonly object gate = new object();
    static IntPtr watched;
    static double[] rect;
    static int version;
    static Thread thread;
    static AutomationElement edit, card;

    public static double[] Current { get { lock (gate) return rect; } }
    // 位置每变一次加一，界面据此判断要不要移动
    public static int Version { get { return Thread.VolatileRead(ref version); } }

    static bool Same(double[] a, double[] b) {
        if (a == null || b == null) return a == b;
        for (int i = 0; i < 4; i++) if (a[i] != b[i]) return false;
        return true;
    }

    public static void Start() {
        if (thread != null) return;
        thread = new Thread(Loop);
        thread.IsBackground = true;
        thread.SetApartmentState(ApartmentState.MTA);
        thread.Start();
    }

    public static void Watch(IntPtr hWnd) {
        lock (gate) {
            if (hWnd == watched) return;
            watched = hWnd;
            rect = null;
            version++;
            first.Reset();
        }
        wake.Set();
    }

    public static double[] WaitCurrent(int ms) { first.WaitOne(ms); return Current; }

    // 首次用 UI Automation 要加载组件，Chromium 也要现建无障碍树，合计近 1 秒；启动时先做掉
    static void Warmup() {
        foreach (var p in System.Diagnostics.Process.GetProcessesByName("claude")) {
            using (p) {
                try { if (p.MainWindowHandle != IntPtr.Zero) Find(p.MainWindowHandle); } catch (Exception) { }
            }
        }
        edit = card = null;
    }

    static void Loop() {
        Warmup();
        IntPtr cur = IntPtr.Zero;
        var sinceFind = System.Diagnostics.Stopwatch.StartNew();
        var sinceMove = System.Diagnostics.Stopwatch.StartNew();
        while (true) {
            IntPtr h;
            lock (gate) h = watched;
            if (h != cur) { cur = h; edit = card = null; }
            if (h == IntPtr.Zero) { wake.WaitOne(); continue; }
            double[] now = null;
            try {
                if (!ClaudeInputNative.IsHungAppWindow(h)) {
                    // Claude 在前台时焦点可能换到分屏的另一个输入框，查得勤一些
                    int every = ClaudeInputNative.GetForegroundWindow() == h ? 500 : 2000;
                    if (edit == null || sinceFind.ElapsedMilliseconds > every) { Find(h); sinceFind.Restart(); }
                    if (card != null) {
                        var b = card.Current.BoundingRectangle;
                        if (!b.IsEmpty && b.Width > 0 && b.Height > 0) now = new double[] { b.Left, b.Top, b.Right, b.Bottom };
                    }
                }
            } catch (Exception) { }
            if (now == null) edit = card = null;
            lock (gate) {
                if (watched == h) {
                    if (!Same(rect, now)) { rect = now; version++; sinceMove.Restart(); }
                    if (now != null) first.Set();
                }
            }
            wake.WaitOne(now == null ? 250 : sinceMove.ElapsedMilliseconds < 1500 ? 40 : 120);
        }
    }

    static bool IsComposer(AutomationElement e) { return e.Current.ClassName.Contains("ProseMirror"); }

    static void Find(IntPtr h) {
        var root = AutomationElement.FromHandle(h);
        AutomationElement best = null;
        int bestScore = -1;
        double bestBottom = 0;
        foreach (AutomationElement e in root.FindAll(TreeScope.Descendants, editCondition)) {
            if (!IsComposer(e) || e.Current.IsOffscreen) continue;
            var b = e.Current.BoundingRectangle;
            if (b.IsEmpty) continue;
            int score = e.Current.HasKeyboardFocus ? 2 : (edit != null && Automation.Compare(e, edit)) ? 1 : 0;
            if (score > bestScore || (score == bestScore && b.Bottom > bestBottom)) { best = e; bestScore = score; bestBottom = b.Bottom; }
        }
        edit = best;
        card = best;
        if (best == null) return;
        double inner = best.Current.BoundingRectangle.Height;
        double slack = root.Current.BoundingRectangle.Height * 0.3;
        for (var p = TreeWalker.ControlViewWalker.GetParent(best); p != null; p = TreeWalker.ControlViewWalker.GetParent(p)) {
            var b = p.Current.BoundingRectangle;
            // 再往外就是整个会话区了
            if (b.IsEmpty || b.Height - inner > slack) break;
            card = p;
        }
    }
}

public sealed class ClipboardBackup {
    public List<KeyValuePair<uint, byte[]>> Items = new List<KeyValuePair<uint, byte[]>>();
}

public static class BarClipboard {
    const uint CF_UNICODETEXT = 13;
    const long MaxBackupBytes = 64L * 1024 * 1024;

    [DllImport("user32.dll", SetLastError = true)] static extern bool OpenClipboard(IntPtr hWnd);
    [DllImport("user32.dll")] static extern bool CloseClipboard();
    [DllImport("user32.dll")] static extern bool EmptyClipboard();
    [DllImport("user32.dll")] static extern uint EnumClipboardFormats(uint format);
    [DllImport("user32.dll")] static extern IntPtr GetClipboardData(uint format);
    [DllImport("user32.dll")] static extern IntPtr SetClipboardData(uint format, IntPtr hMem);
    [DllImport("user32.dll")] static extern IntPtr GetClipboardOwner();
    [DllImport("user32.dll")] public static extern uint GetClipboardSequenceNumber();
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern uint RegisterClipboardFormat(string name);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetClipboardFormatName(uint format, StringBuilder name, int max);
    [DllImport("kernel32.dll")] static extern IntPtr GlobalAlloc(uint flags, UIntPtr bytes);
    [DllImport("kernel32.dll")] static extern IntPtr GlobalLock(IntPtr h);
    [DllImport("kernel32.dll")] static extern bool GlobalUnlock(IntPtr h);
    [DllImport("kernel32.dll")] static extern UIntPtr GlobalSize(IntPtr h);
    [DllImport("kernel32.dll")] static extern IntPtr GlobalFree(IntPtr h);

    static bool Open(IntPtr owner) {
        for (int i = 0; i < 10; i++) {
            if (OpenClipboard(owner)) return true;
            Thread.Sleep(20);
        }
        return false;
    }

    // 这些格式的句柄不是 HGLOBAL（位图、图元文件、私有 GDI 对象），不能按内存块复制；位图另有 CF_DIB 可还原
    static bool IsHandleFormat(uint f) {
        return f == 2 || f == 3 || f == 9 || f == 14 || (f >= 0x80 && f <= 0x8E) || (f >= 0x200 && f <= 0x3FF);
    }

    static bool IsOleInternal(uint f) {
        if (f < 0xC000) return false;
        var sb = new StringBuilder(128);
        GetClipboardFormatName(f, sb, sb.Capacity);
        string n = sb.ToString();
        return n == "DataObject" || n == "Ole Private Data";
    }

    // 返回 null 表示无法完整备份，此时不应还原
    public static ClipboardBackup Backup(IntPtr hwnd) {
        IntPtr owner = GetClipboardOwner();
        if (owner != IntPtr.Zero && ClaudeInputNative.IsHungAppWindow(owner)) return null;
        if (!Open(hwnd)) return null;
        try {
            var b = new ClipboardBackup();
            long total = 0;
            uint f = 0;
            bool any = false;
            while ((f = EnumClipboardFormats(f)) != 0) {
                any = true;
                if (IsHandleFormat(f) || IsOleInternal(f)) continue;
                IntPtr h = GetClipboardData(f);
                if (h == IntPtr.Zero) continue;
                long size = (long)GlobalSize(h).ToUInt64();
                if (size <= 0) continue;
                total += size;
                if (total > MaxBackupBytes) return null;
                IntPtr p = GlobalLock(h);
                if (p == IntPtr.Zero) continue;
                var data = new byte[size];
                Marshal.Copy(p, data, 0, data.Length);
                GlobalUnlock(h);
                b.Items.Add(new KeyValuePair<uint, byte[]>(f, data));
            }
            return any && b.Items.Count == 0 ? null : b;
        } finally { CloseClipboard(); }
    }

    static bool Put(uint format, byte[] data) {
        IntPtr h = GlobalAlloc(0x0002, new UIntPtr((uint)data.Length));
        if (h == IntPtr.Zero) return false;
        IntPtr p = GlobalLock(h);
        Marshal.Copy(data, 0, p, data.Length);
        GlobalUnlock(h);
        if (SetClipboardData(format, h) != IntPtr.Zero) return true;
        GlobalFree(h);
        return false;
    }

    // 译文和还原内容都不写进 Win+V 历史，也不走云剪贴板
    static void PutHistoryExclusion() {
        Put(RegisterClipboardFormat("CanIncludeInClipboardHistory"), new byte[4]);
        Put(RegisterClipboardFormat("CanUploadToCloudClipboard"), new byte[4]);
    }

    // 返回写入后的剪贴板序号，0 表示失败
    public static uint SetText(IntPtr hwnd, string text) {
        if (!Open(hwnd)) return 0;
        bool ok;
        try {
            EmptyClipboard();
            ok = Put(CF_UNICODETEXT, Encoding.Unicode.GetBytes(text.Replace("\r\n", "\n").Replace("\n", "\r\n") + "\0"));
            PutHistoryExclusion();
        } finally { CloseClipboard(); }
        return ok ? GetClipboardSequenceNumber() : 0;
    }

    public static bool Restore(IntPtr hwnd, ClipboardBackup b, uint expectedSeq) {
        if (b == null || GetClipboardSequenceNumber() != expectedSeq) return false;
        if (!Open(hwnd)) return false;
        try {
            EmptyClipboard();
            foreach (var kv in b.Items) Put(kv.Key, kv.Value);
            if (b.Items.Count > 0) PutHistoryExclusion();
            return true;
        } finally { CloseClipboard(); }
    }
}

public sealed class TranslateJob {
    public string Source;
    public volatile string Partial = "";
    public volatile string Error;
    public volatile bool Done;
    volatile bool cancelled;
    volatile HttpWebRequest req;

    public static TranslateJob Start(string source, string endpoint, string apiKey, string body, int timeoutMs) {
        var job = new TranslateJob();
        job.Source = source;
        ThreadPool.QueueUserWorkItem(delegate { job.Run(endpoint, apiKey, body, timeoutMs); });
        return job;
    }

    static long lastUsedTicks;

    // 呼出时先把 TLS 连接放进连接池，第一句就不用再等握手；不带 Key，响应内容无所谓
    public static void Prewarm(string url) {
        if (DateTime.UtcNow.Ticks - Interlocked.Read(ref lastUsedTicks) < TimeSpan.FromSeconds(20).Ticks) return;
        Interlocked.Exchange(ref lastUsedTicks, DateTime.UtcNow.Ticks);
        ThreadPool.QueueUserWorkItem(delegate {
            try {
                var r = (HttpWebRequest)WebRequest.Create(url);
                r.Proxy = null;
                r.Timeout = 5000;
                r.ServicePoint.ConnectionLimit = 6;
                WebResponse resp;
                try { resp = r.GetResponse(); } catch (WebException ex) { resp = ex.Response; }
                if (resp != null) using (resp) using (var sr = new StreamReader(resp.GetResponseStream())) sr.ReadToEnd();
            } catch { }
        });
    }

    public void Cancel() {
        cancelled = true;
        var r = req;
        if (r != null) try { r.Abort(); } catch { }
    }

    void Run(string endpoint, string apiKey, string body, int timeoutMs) {
        try {
            var r = (HttpWebRequest)WebRequest.Create(endpoint);
            r.Method = "POST";
            r.ContentType = "application/json; charset=utf-8";
            r.Accept = "text/event-stream";
            r.Timeout = timeoutMs;
            r.ReadWriteTimeout = timeoutMs;
            r.ServicePoint.Expect100Continue = false;
            r.ServicePoint.ConnectionLimit = 6;
            r.Headers.Add("Authorization", "Bearer " + apiKey);
            r.Proxy = null; // 与 Invoke-DeepSeekTranslate 一致：交给 TUN 规则直连，不用系统代理
            req = r;
            if (cancelled) return;
            byte[] bytes = Encoding.UTF8.GetBytes(body);
            using (var rs = r.GetRequestStream()) rs.Write(bytes, 0, bytes.Length);
            using (var resp = r.GetResponse())
            using (var sr = new StreamReader(resp.GetResponseStream(), Encoding.UTF8)) ReadStream(sr);
        } catch (WebException ex) {
            if (!cancelled) Error = "翻译失败：" + Describe(ex);
        } catch (Exception ex) {
            if (!cancelled) Error = "翻译失败：" + ex.Message;
        } finally { Interlocked.Exchange(ref lastUsedTicks, DateTime.UtcNow.Ticks); Done = true; }
    }

    void ReadStream(TextReader sr) {
        var js = new JavaScriptSerializer();
        var text = new StringBuilder();
        bool finished = false;
        string line;
        while (!cancelled && (line = sr.ReadLine()) != null) {
            if (!line.StartsWith("data:")) continue;
            string data = line.Substring(5).Trim();
            if (data == "[DONE]") { finished = true; break; }
            if (data.Length == 0) continue;
            var root = js.DeserializeObject(data) as Dictionary<string, object>;
            object o;
            if (root == null || !root.TryGetValue("choices", out o)) continue;
            var choices = o as object[];
            if (choices == null || choices.Length == 0) continue;
            var choice = choices[0] as Dictionary<string, object>;
            if (choice == null) continue;
            if (choice.TryGetValue("delta", out o)) {
                var delta = o as Dictionary<string, object>;
                if (delta != null && delta.TryGetValue("content", out o) && o is string) {
                    text.Append((string)o);
                    Partial = text.ToString().TrimStart();
                }
            }
            if (choice.TryGetValue("finish_reason", out o) && o is string) {
                if ((string)o != "stop") { Error = "译文不完整（" + o + "），请缩短后重试"; return; }
                finished = true;
            }
        }
        if (cancelled) return;
        // 开着自动发送时绝不能把半截译文发出去
        if (!finished) Error = "连接中断，译文不完整，按 Enter 重试";
        else if (Partial.Trim().Length == 0) Error = "接口返回了空译文，按 Enter 重试";
    }

    static string Describe(WebException ex) {
        if (ex.Response == null) return ex.Message;
        try {
            using (var sr = new StreamReader(ex.Response.GetResponseStream(), Encoding.UTF8)) {
                string raw = sr.ReadToEnd();
                try {
                    var root = (Dictionary<string, object>)new JavaScriptSerializer().DeserializeObject(raw);
                    return (string)((Dictionary<string, object>)root["error"])["message"];
                } catch { return raw.Length > 0 ? raw : ex.Message; }
            }
        } catch { return ex.Message; }
    }
}
"@

[System.Net.ServicePointManager]::SecurityProtocol = [System.Net.SecurityProtocolType]::Tls12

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
        Title="AI 实时译英输入条" Width="700" Height="380"
        WindowStyle="None" AllowsTransparency="True" Background="Transparent"
        Topmost="True" ShowInTaskbar="False" ShowActivated="False" ResizeMode="NoResize"
        FontFamily="Microsoft YaHei UI, Segoe UI">
    <Window.Resources>
        <ControlTemplate x:Key="IconTpl" TargetType="ButtonBase">
            <Border x:Name="Bd" Background="Transparent" CornerRadius="5" Width="26" Height="26">
                <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
                <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="Bd" Property="Background" Value="#2A3140"/></Trigger>
                <Trigger Property="ToggleButton.IsChecked" Value="True">
                    <Setter TargetName="Bd" Property="Background" Value="#1E3A5F"/>
                    <Setter Property="Foreground" Value="#60A5FA"/>
                </Trigger>
            </ControlTemplate.Triggers>
        </ControlTemplate>
        <Style x:Key="IconBase" TargetType="ButtonBase">
            <Setter Property="Template" Value="{StaticResource IconTpl}"/>
            <Setter Property="FontFamily" Value="Segoe MDL2 Assets"/>
            <Setter Property="FontSize" Value="12"/>
            <Setter Property="Foreground" Value="#94A3B8"/>
            <Setter Property="Focusable" Value="False"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="VerticalAlignment" Value="Top"/>
            <Setter Property="Margin" Value="2,1,0,0"/>
        </Style>
    </Window.Resources>
    <Grid x:Name="Root" Margin="10" VerticalAlignment="Bottom">
        <!-- 阴影单独一层：和文字放在一起时，每敲一个字都会重算整块模糊 -->
        <Border x:Name="CardShadow" Background="#14171D" CornerRadius="10">
            <Border.Effect>
                <DropShadowEffect BlurRadius="12" ShadowDepth="2" Opacity="0.45" Color="#000000"/>
            </Border.Effect>
        </Border>
        <Border x:Name="Card" Background="#14171D" BorderBrush="#384357" BorderThickness="1" CornerRadius="10" Padding="10,7">
            <StackPanel>
                <DockPanel>
                    <Border x:Name="DotArea" DockPanel.Dock="Left" Background="Transparent" Width="22" Height="28" VerticalAlignment="Top" Cursor="SizeAll" ToolTip="就绪">
                        <Ellipse x:Name="StatusDot" Width="8" Height="8" Fill="#64748B"/>
                    </Border>
                    <Button x:Name="BtnHide" DockPanel.Dock="Right" Style="{StaticResource IconBase}" Content="&#xE711;" ToolTip="隐藏 (Esc)"/>
                    <Button x:Name="BtnMenu" DockPanel.Dock="Right" Style="{StaticResource IconBase}" Content="&#xE713;" ToolTip="设置与快捷键"/>
                    <ToggleButton x:Name="BtnPin" DockPanel.Dock="Right" Style="{StaticResource IconBase}" Content="&#xE718;" ToolTip="锁定目标：只发给当前这个窗口"/>
                    <TextBlock x:Name="TargetLabelText" DockPanel.Dock="Right" MaxWidth="130" FontSize="11" Foreground="#64748B"
                               TextTrimming="CharacterEllipsis" VerticalAlignment="Top" Margin="8,7,4,0" Cursor="SizeAll"/>
                    <Grid>
                        <TextBlock x:Name="PlaceholderText" FontSize="14" Foreground="#566176" IsHitTestVisible="False" Margin="3,4,0,0" TextTrimming="CharacterEllipsis"/>
                        <TextBox x:Name="TxtCnInput" Background="Transparent" Foreground="#F1F5F9" CaretBrush="#F1F5F9"
                                 BorderThickness="0" FontSize="14" TextWrapping="Wrap" MaxHeight="110" Padding="0,4,0,4"
                                 VerticalScrollBarVisibility="Auto" AcceptsReturn="True"/>
                    </Grid>
                </DockPanel>
                <Border x:Name="PreviewBox" Visibility="Collapsed" BorderBrush="#252D3B" BorderThickness="0,1,0,0" Margin="0,5,0,0" Padding="0,5,0,1">
                    <DockPanel>
                        <TextBlock DockPanel.Dock="Left" Text="EN" FontSize="10" FontWeight="Bold" Foreground="#4ADE80" Width="22" Margin="0,3,0,0" VerticalAlignment="Top"/>
                        <TextBox x:Name="TxtEnPreview" Background="Transparent" Foreground="#A7F3D0" BorderThickness="0"
                                 FontSize="13" IsReadOnly="True" TextWrapping="Wrap" MaxHeight="130" VerticalScrollBarVisibility="Auto"/>
                    </DockPanel>
                </Border>
                <TextBlock x:Name="ErrorText" Visibility="Collapsed" Foreground="#F87171" FontSize="11.5" TextWrapping="Wrap" MaxHeight="50" Margin="22,5,4,2"/>
            </StackPanel>
        </Border>

        <Border x:Name="EdgeLeft" Width="8" HorizontalAlignment="Left" Background="Transparent" Cursor="SizeWE" ToolTip="拖动调整宽度"/>
        <Border x:Name="EdgeRight" Width="8" HorizontalAlignment="Right" Background="Transparent" Cursor="SizeWE" ToolTip="拖动调整宽度"/>

        <Border x:Name="Pill" Visibility="Collapsed" HorizontalAlignment="Center" Background="#F214171D" BorderBrush="#384357" BorderThickness="1"
                CornerRadius="13" Height="26" Padding="10,0" Opacity="0.75" Cursor="Hand" ToolTip="点击或 Alt+~ 展开 · 拖动换位置 · 右键隐藏">
            <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
                <Ellipse x:Name="PillDot" Width="7" Height="7" Fill="#64748B" Margin="0,1,6,0"/>
                <TextBlock x:Name="PillText" Text="译英" FontSize="11.5" Foreground="#B8C0CC"/>
            </StackPanel>
        </Border>

        <Popup x:Name="MenuPopup" StaysOpen="False" AllowsTransparency="True" Placement="Top" VerticalOffset="-6">
            <Border Background="#1A1F29" BorderBrush="#384357" BorderThickness="1" CornerRadius="8" Padding="12,10">
                <StackPanel>
                    <CheckBox x:Name="ChkAutoSend" Content="粘贴后自动发送" Foreground="#D5DBE5" FontSize="12" Focusable="False" Cursor="Hand"/>
                    <CheckBox x:Name="ChkKeepOpen" Content="发送后保持显示" Foreground="#D5DBE5" FontSize="12" Focusable="False" Cursor="Hand" Margin="0,8,0,0"/>
                    <CheckBox x:Name="ChkAutoShow" Content="切到 Claude 时自动展开" Foreground="#D5DBE5" FontSize="12" Focusable="False" Cursor="Hand" Margin="0,8,0,0"/>
                    <CheckBox x:Name="ChkPinInput" Content="贴住 Claude 输入框" Foreground="#D5DBE5" FontSize="12" Focusable="False" Cursor="Hand" Margin="0,8,0,0"/>
                    <Button x:Name="BtnClear" Focusable="False" Cursor="Hand" HorizontalAlignment="Left" Margin="0,9,0,0">
                        <Button.Template>
                            <ControlTemplate TargetType="Button">
                                <Border Background="#2A3140" CornerRadius="5" Padding="10,4"><TextBlock Text="清空输入" FontSize="11.5" Foreground="#D5DBE5"/></Border>
                            </ControlTemplate>
                        </Button.Template>
                    </Button>
                    <TextBlock x:Name="HelpText" FontSize="11" Foreground="#7C879A" Margin="0,10,0,0" LineHeight="18"/>
                </StackPanel>
            </Border>
        </Popup>
    </Grid>
</Window>
"@

$Reader = New-Object System.Xml.XmlNodeReader $BarXAML
$Window = [Windows.Markup.XamlReader]::Load($Reader)

foreach ($n in 'Root', 'Card', 'CardShadow', 'EdgeLeft', 'EdgeRight', 'DotArea', 'StatusDot', 'BtnHide', 'BtnMenu', 'BtnPin', 'TargetLabelText', 'PlaceholderText', 'TxtCnInput',
    'PreviewBox', 'TxtEnPreview', 'ErrorText', 'Pill', 'PillDot', 'PillText', 'MenuPopup', 'ChkAutoSend', 'ChkKeepOpen', 'ChkAutoShow', 'ChkPinInput', 'BtnClear', 'HelpText') {
    Set-Variable -Name $n -Value $Window.FindName($n)
}
$MenuPopup.PlacementTarget = $BtnMenu

$script:TargetHwnd      = [IntPtr]::Zero
$script:Job             = $null
$script:LastSource      = ''
$script:LastEnglish     = ''
$script:CommitRequested = $false
$script:CommitInvert    = $false
$script:Committing      = $false
$script:Composing       = $false
$script:History         = New-Object System.Collections.Generic.List[object]
$script:HistIndex       = -1
$script:ClipBackup      = $null
$script:ClipSeq         = [uint32]0

# ---------- 状态显示 ----------

$script:Brushes = @{}
$script:StatusKey = ''
function Get-Brush([string]$Hex) {
    if (-not $script:Brushes.ContainsKey($Hex)) {
        $script:Brushes[$Hex] = (New-Object System.Windows.Media.BrushConverter).ConvertFromString($Hex)
    }
    $script:Brushes[$Hex]
}

function Set-BarStatus([ValidateSet('Idle', 'Busy', 'Ready', 'Error')][string]$Kind, [string]$Text) {
    $key = "$Kind|$Text|$($TargetLabelText.ToolTip)"
    if ($key -ceq $script:StatusKey) { return }
    $script:StatusKey = $key
    $color = @{ Idle = '#64748B'; Busy = '#F5B942'; Ready = '#4ADE80'; Error = '#F87171' }[$Kind]
    $StatusDot.Fill = Get-Brush $color
    $PillDot.Fill   = Get-Brush $color
    $DotArea.ToolTip = $(if ($TargetLabelText.ToolTip) { "$Text`n$($TargetLabelText.ToolTip)" } else { $Text })
    if ($Kind -eq 'Error') {
        $ErrorText.Text = $Text
        $ErrorText.Visibility = 'Visible'
    } else {
        $ErrorText.Visibility = 'Collapsed'
    }
}

function Show-Preview([string]$Text, [bool]$Final) {
    $TxtEnPreview.Text = $Text
    $TxtEnPreview.Foreground = Get-Brush $(if ($Final) { '#A7F3D0' } else { '#7C9A8E' })
    if (-not $Final) { $TxtEnPreview.ScrollToEnd() }
    $PreviewBox.Visibility = $(if ($Text) { 'Visible' } else { 'Collapsed' })
}

function Update-Hints {
    $auto = [bool]$ChkAutoSend.IsChecked
    $PlaceholderText.Text = $(if ($auto) { '输入中文，Enter 发送英文' } else { '输入中文，Enter 粘贴英文' })
    $HelpText.Text = @(
        $(if ($auto) { 'Enter 粘贴并发送 · Ctrl+Enter 只粘贴' } else { 'Enter 只粘贴 · Ctrl+Enter 粘贴并发送' })
        'Shift+Enter 换行 · ↑ / ↓ 翻看发过的句子'
        'Alt+~ 呼出或隐藏 · Esc 隐藏'
    ) -join "`n"
}

function Sync-Checkboxes {
    Sync-BarConfig
    $ChkKeepOpen.IsChecked = $script:Cfg.Translator.KeepOpen
    $ChkAutoSend.IsChecked = $script:Cfg.Translator.AutoSend
    Update-Hints
}
Sync-Checkboxes

# ---------- 位置：窗口固定大小且透明，卡片贴着锚定边伸缩，展开时锚定边不动 ----------

$StatePath = Join-Path $RootDir 'translatebar-state.json'
$script:Pos = @{ RelX = 0.5; RelY = 0.86; GrowDown = $false }
$ChkAutoShow.IsChecked = $true
$ChkPinInput.IsChecked = $true
$script:PinOffset  = @{ X = 0.0; Y = 0.0 }
$script:Pinned     = $false
$script:PinRect    = $null
$script:PinVersion = -1
$script:PinLostAt  = $null
$script:GrowDown   = $false
$script:BarWidth   = 560.0
$script:TargetIsClaude = $false
if (Test-Path $StatePath) {
    try {
        $s = Read-JsonRetry -Path $StatePath
        $script:Pos = @{ RelX = [double]$s.relX; RelY = [double]$s.relY; GrowDown = [bool]$s.growDown }
        if ($null -ne $s.autoShow) { $ChkAutoShow.IsChecked = [bool]$s.autoShow }
        if ($null -ne $s.barWidth) { $script:BarWidth = [double]$s.barWidth }
        if ($null -ne $s.pinInput) { $ChkPinInput.IsChecked = [bool]$s.pinInput }
        if ($null -ne $s.pinDx) { $script:PinOffset = @{ X = [double]$s.pinDx; Y = [double]$s.pinDy } }
    } catch {}
}
$PillShift = New-Object System.Windows.Media.TranslateTransform
$Pill.RenderTransform = $PillShift

function ConvertTo-Dip([double[]]$Px) {
    $k = $HwndSource.CompositionTarget.TransformFromDevice.M11
    , [double[]]($Px | ForEach-Object { $_ * $k })
}

function Limit([double]$V, [double]$Min, [double]$Max) { [Math]::Max($Min, [Math]::Min($Max, $V)) }

function Set-BarAnchor([double]$X, [double]$Y, [double[]]$Wa) {
    $m = 10
    $script:AnchorX = Limit $X ($Wa[0] + 30) ($Wa[2] - 30)
    $script:AnchorY = $(if ($script:GrowDown) { Limit $Y $Wa[1] ($Wa[3] - 50) } else { Limit $Y ($Wa[1] + 50) $Wa[3] })
    $half = $Window.Width / 2
    $left = Limit ($script:AnchorX - $half) ($Wa[0] - $m) ([Math]::Max($Wa[0] - $m, $Wa[2] - $Window.Width + $m))
    $Window.Left = $left
    if ($script:GrowDown) {
        $Root.VerticalAlignment = 'Top'
        $Pill.VerticalAlignment = 'Top'
        $Window.Top = $script:AnchorY - $m
    } else {
        $Root.VerticalAlignment = 'Bottom'
        $Pill.VerticalAlignment = 'Bottom'
        $Window.Top = $script:AnchorY - $Window.Height + $m
    }
    if ($script:Pinned) {
        $Pill.HorizontalAlignment = 'Right'
        $PillShift.X = 0
    } else {
        $Pill.HorizontalAlignment = 'Center'
        $PillShift.X = $script:AnchorX - ($left + $half)
    }
}

function Set-BarWidth([double]$Width) {
    $script:BarWidth = Limit $Width 300 1100
    $Window.Width = $script:BarWidth + 20
    # 太窄时让位给输入框，目标窗口名改到状态圆点的提示里看
    $TargetLabelText.Visibility = $(if ($script:BarWidth -lt 440) { 'Collapsed' } else { 'Visible' })
}
Set-BarWidth $script:BarWidth

function Move-BarToSaved {
    $script:Pinned = $false
    $script:PinRect = $null
    $script:GrowDown = $script:Pos.GrowDown
    $wa = ConvertTo-Dip ([ClaudeInputNative]::WorkAreaFromWindow($script:TargetHwnd))
    Set-BarAnchor ($wa[0] + $script:Pos.RelX * ($wa[2] - $wa[0])) ($wa[1] + $script:Pos.RelY * ($wa[3] - $wa[1])) $wa
}

# 贴住输入框时的基准点：输入框上沿正中，向上留一点空隙
function Get-PinBase { , [double[]]@((($script:PinRect[0] + $script:PinRect[2]) / 2), ($script:PinRect[1] - 6)) }

function Move-BarToInput([double[]]$PxRect) {
    $script:Pinned = $true
    $script:PinRect = ConvertTo-Dip $PxRect
    $script:GrowDown = $false
    $base = Get-PinBase
    $wa = ConvertTo-Dip ([ClaudeInputNative]::WorkAreaFromWindow($script:TargetHwnd))
    Set-BarAnchor ($base[0] + $script:PinOffset.X) ($base[1] + $script:PinOffset.Y) $wa
}

function Watch-Input {
    $on = $ChkPinInput.IsChecked -and $script:TargetIsClaude
    [ComposerTracker]::Watch($(if ($on) { $script:TargetHwnd } else { [IntPtr]::Zero }))
    $on
}

function Move-Bar {
    if (Watch-Input) {
        $px = [ComposerTracker]::WaitCurrent(300)
        if ($px) {
            $script:PinLostAt = $null
            Move-BarToInput $px
            return
        }
    }
    Move-BarToSaved
}

if ($ChkPinInput.IsChecked) { [ComposerTracker]::Start() }
$PinTimer = New-Object System.Windows.Threading.DispatcherTimer
$PinTimer.Interval = [TimeSpan]::FromMilliseconds(50)
$PinTimer.Add_Tick({
    if ($script:Drag -or $script:Committing) { return }
    $v = [ComposerTracker]::Version
    if ($v -ne $script:PinVersion) {
        $script:PinVersion = $v
        $px = [ComposerTracker]::Current
        if ($px) {
            $script:PinLostAt = $null
            Move-BarToInput $px
        } else {
            $script:PinLostAt = [DateTime]::UtcNow
        }
    } elseif ($script:PinLostAt -and $script:Pinned -and ([DateTime]::UtcNow - $script:PinLostAt).TotalMilliseconds -gt 1500) {
        # 页面切换时输入框会短暂消失，确认真的没了再退回自由位置
        $script:PinLostAt = $null
        Move-BarToSaved
    }
})
$Window.Add_IsVisibleChanged({
    if ($Window.IsVisible) { $PinTimer.Start() } else { $PinTimer.Stop(); [ComposerTracker]::Watch([IntPtr]::Zero) }
})

function Save-BarState {
    try {
        Save-JsonAtomic -Path $StatePath -Data @{
            relX = [Math]::Round($script:Pos.RelX, 4); relY = [Math]::Round($script:Pos.RelY, 4); growDown = $script:Pos.GrowDown
            autoShow = [bool]$ChkAutoShow.IsChecked; pinInput = [bool]$ChkPinInput.IsChecked
            barWidth = [Math]::Round($script:BarWidth, 1)
            pinDx = [Math]::Round($script:PinOffset.X, 1); pinDy = [Math]::Round($script:PinOffset.Y, 1)
        }
    } catch {}
}

function Save-BarAnchor {
    if ($script:Pinned) {
        $base = Get-PinBase
        $dx = $script:AnchorX - $base[0]
        $dy = $script:AnchorY - $base[1]
        # 拖回输入框附近就重新吸附
        if ([Math]::Abs($dx) -lt 16 -and [Math]::Abs($dy) -lt 16) { $dx = 0; $dy = 0 }
        $script:PinOffset = @{ X = $dx; Y = $dy }
        Set-BarAnchor ($base[0] + $dx) ($base[1] + $dy) (ConvertTo-Dip ([ClaudeInputNative]::WorkAreaFromCursor()))
        Save-BarState
        return
    }
    $wa = ConvertTo-Dip ([ClaudeInputNative]::WorkAreaFromCursor())
    $h = $Root.ActualHeight
    $top = $(if ($script:GrowDown) { $script:AnchorY } else { $script:AnchorY - $h })
    # 放在屏幕上半部就向下展开，否则向上展开，避免译文伸出屏幕
    $script:Pos.GrowDown = ($top + $h / 2) -lt (($wa[1] + $wa[3]) / 2)
    $script:GrowDown = $script:Pos.GrowDown
    Set-BarAnchor $script:AnchorX $(if ($script:Pos.GrowDown) { $top } else { $top + $h }) $wa
    $script:Pos.RelX = ($script:AnchorX - $wa[0]) / ($wa[2] - $wa[0])
    $script:Pos.RelY = ($script:AnchorY - $wa[1]) / ($wa[3] - $wa[1])
    Save-BarState
}

$script:Drag = $null
$DragStart = {
    param($sender, $e)
    $c = ConvertTo-Dip ([ClaudeInputNative]::CursorPos())
    $script:Drag = @{ X = $c[0]; Y = $c[1]; Ax = $script:AnchorX; Ay = $script:AnchorY; Moved = $false }
    [void]$sender.CaptureMouse()
    $e.Handled = $true
}
$DragMove = {
    if (-not $script:Drag) { return }
    $c = ConvertTo-Dip ([ClaudeInputNative]::CursorPos())
    $dx = $c[0] - $script:Drag.X
    $dy = $c[1] - $script:Drag.Y
    if (-not $script:Drag.Moved -and ([Math]::Abs($dx) + [Math]::Abs($dy)) -lt 4) { return }
    $script:Drag.Moved = $true
    Set-BarAnchor ($script:Drag.Ax + $dx) ($script:Drag.Ay + $dy) (ConvertTo-Dip ([ClaudeInputNative]::WorkAreaFromCursor()))
}
$DragEnd = {
    param($sender, $e)
    if (-not $script:Drag) { return }
    $moved = $script:Drag.Moved
    $script:Drag = $null
    $sender.ReleaseMouseCapture()
    if ($moved) { Save-BarAnchor }
    elseif ($sender -eq $Pill) { Enter-Bar }
}
foreach ($el in $Card, $Pill) {
    $el.Add_MouseLeftButtonDown($DragStart)
    $el.Add_MouseMove($DragMove)
    $el.Add_MouseLeftButtonUp($DragEnd)
}

# 拖边缘时左右对称伸缩，中心不动，这样仍对齐输入框
$ResizeStart = {
    param($sender, $e)
    $c = ConvertTo-Dip ([ClaudeInputNative]::CursorPos())
    $script:Drag = @{ X = $c[0]; Width = $script:BarWidth; Sign = $(if ($sender -eq $EdgeLeft) { -1 } else { 1 }) }
    [void]$sender.CaptureMouse()
    $e.Handled = $true
}
$ResizeMove = {
    if (-not $script:Drag) { return }
    $c = ConvertTo-Dip ([ClaudeInputNative]::CursorPos())
    Set-BarWidth ($script:Drag.Width + 2 * $script:Drag.Sign * ($c[0] - $script:Drag.X))
    Set-BarAnchor $script:AnchorX $script:AnchorY (ConvertTo-Dip ([ClaudeInputNative]::WorkAreaFromWindow($Hwnd)))
}
$ResizeEnd = {
    param($sender, $e)
    if (-not $script:Drag) { return }
    $script:Drag = $null
    $sender.ReleaseMouseCapture()
    Save-BarState
}
foreach ($el in $EdgeLeft, $EdgeRight) {
    $el.Add_MouseLeftButtonDown($ResizeStart)
    $el.Add_MouseMove($ResizeMove)
    $el.Add_MouseLeftButtonUp($ResizeEnd)
}
$Pill.Add_MouseEnter({ $Pill.Opacity = 1 })
$Pill.Add_MouseLeave({ $Pill.Opacity = 0.75 })
$Pill.Add_MouseRightButtonUp({ $Window.Hide() })

# ---------- 展开 / 收起 / 隐藏 ----------

function Set-PillMode([bool]$On) {
    if ($On) {
        $MenuPopup.IsOpen = $false
        $draft = ($TxtCnInput.Text.Trim() -replace '\s+', ' ')
        if ($draft.Length -gt 8) { $draft = $draft.Substring(0, 8) + '…' }
        $PillText.Text = $(if ($draft) { "草稿：$draft" } else { '译英' })
    }
    $Card.Visibility = $(if ($On) { 'Collapsed' } else { 'Visible' })
    $CardShadow.Visibility = $EdgeLeft.Visibility = $EdgeRight.Visibility = $Card.Visibility
    $Pill.Visibility = $(if ($On) { 'Visible' } else { 'Collapsed' })
    [ClaudeInputNative]::PillMode = $On
}

function Enter-Bar {
    $CollapseTimer.Stop()
    Set-PillMode $false
    if (-not $Window.IsVisible) { $Window.Show() }
    [ClaudeInputNative]::ForceForeground($Hwnd)
    [void]$Window.Activate()
    [void]$TxtCnInput.Focus()
}

function Open-Bar([IntPtr]$Target) {
    Sync-Checkboxes
    [TranslateJob]::Prewarm($script:Cfg.Translator.ApiBase)
    Update-TargetWindow $Target
    Move-Bar
    Enter-Bar
}

function Hide-AndRestoreFocus {
    $DebounceTimer.Stop()
    $script:CommitRequested = $false
    $MenuPopup.IsOpen = $false
    # 先切走再隐藏：隐藏后本进程就没有资格把焦点交给别的窗口了
    if ($script:TargetHwnd -ne [IntPtr]::Zero) { [void][ClaudeInputNative]::SwitchTo($script:TargetHwnd, 200) }
    $Window.Hide()
}

$CollapseTimer = New-Object System.Windows.Threading.DispatcherTimer
$CollapseTimer.Interval = [TimeSpan]::FromMilliseconds(250)
$CollapseTimer.Add_Tick({
    $CollapseTimer.Stop()
    if ($Window.IsVisible -and -not $Window.IsActive -and -not $script:Committing -and -not $script:Drag) { Set-PillMode $true }
})
$Window.Add_Deactivated({ $CollapseTimer.Start() })
$Window.Add_Activated({
    $CollapseTimer.Stop()
    if ([ClaudeInputNative]::PillMode) { Set-PillMode $false }
})

# ---------- 目标窗口 ----------

function Update-TargetWindow([IntPtr]$Candidate) {
    if ($BtnPin.IsChecked) {
        if ([ClaudeInputNative]::IsWindow($script:TargetHwnd)) { return }
        $BtnPin.IsChecked = $false
    }
    if ($Candidate -eq [IntPtr]::Zero -or [ClaudeInputNative]::IsOwnWindow($Candidate)) { return }
    $lbl = [ClaudeInputNative]::GetWindowLabel($Candidate)
    if ($lbl) {
        $script:TargetHwnd = $Candidate
        $script:TargetIsClaude = [ClaudeInputNative]::IsClaudeWindow($Candidate)
        if ($Window.IsVisible) { [void](Watch-Input) }
        $TargetLabelText.Text = "→ $lbl"
        $TargetLabelText.ToolTip = "发送到：$lbl"
    }
}

$BtnPin.Add_Click({
    if ($BtnPin.IsChecked -and -not [ClaudeInputNative]::IsWindow($script:TargetHwnd)) {
        $BtnPin.IsChecked = $false
        Set-BarStatus Error '还没有目标窗口：先点一下要发送到的窗口，再回来锁定'
    }
    [void]$TxtCnInput.Focus()
})

# 只在"切到 Claude"这一刻展开并接管光标，之后点回 Claude 不再抢；手动隐藏后，要切走再回来才会重新出现
$script:OnClaude  = $false
$script:AutoShown = $false
function Update-AutoShow([IntPtr]$Foreground) {
    if ($script:Committing -or $script:Drag -or $Foreground -eq [IntPtr]::Zero -or [ClaudeInputNative]::IsOwnWindow($Foreground)) { return }
    # 任务栏、开始菜单等没有标签的系统窗口不算离开
    if (-not [ClaudeInputNative]::GetWindowLabel($Foreground)) { return }
    if ([ClaudeInputNative]::IsClaudeWindow($Foreground)) {
        # 鼠标还按着说明正在选字或拖动，等松开后的下一轮再展开
        if ($script:OnClaude -or [ClaudeInputNative]::IsMouseDown()) { return }
        $script:OnClaude = $true
        if (-not $ChkAutoShow.IsChecked) { return }
        if (-not $Window.IsVisible) { $script:AutoShown = $true }
        Open-Bar $Foreground
        $CollapseTimer.Start() # 系统拒绝切换焦点时退回胶囊
        return
    }
    if (-not $script:OnClaude) { return }
    $script:OnClaude = $false
    if ($script:AutoShown -and -not $TxtCnInput.Text.Trim()) {
        $script:AutoShown = $false
        $Window.Hide()
    }
}

$FocusWatchTimer = New-Object System.Windows.Threading.DispatcherTimer
$FocusWatchTimer.Interval = [TimeSpan]::FromMilliseconds(300)
$FocusWatchTimer.Add_Tick({
    $fg = [ClaudeInputNative]::GetForegroundWindow()
    Update-AutoShow $fg
    if ($Window.IsVisible) { Update-TargetWindow $fg }
})
$FocusWatchTimer.Start()

# ---------- 粘贴上屏 ----------

$ClipRestoreTimer = New-Object System.Windows.Threading.DispatcherTimer
$ClipRestoreTimer.Interval = [TimeSpan]::FromMilliseconds(700)
$ClipRestoreTimer.Add_Tick({
    $ClipRestoreTimer.Stop()
    [void][BarClipboard]::Restore($Hwnd, $script:ClipBackup, $script:ClipSeq)
    $script:ClipBackup = $null
})

function Invoke-PasteToTarget([string]$Text, [bool]$AutoEnter) {
    $tgt = $script:TargetHwnd
    if (-not [ClaudeInputNative]::IsWindow($tgt)) { return '没有可用的目标窗口：先点一下要发送到的窗口，再按 Enter' }
    [ClaudeInputNative]::WaitEnterReleased(800)
    if (-not [ClaudeInputNative]::SwitchTo($tgt, 400)) { return '没能切换到目标窗口，内容未发送，按 Enter 重试' }

    # 上一次还没来得及还原时，剪贴板里是我们自己的译文，沿用更早的备份
    $pending = $ClipRestoreTimer.IsEnabled -and [BarClipboard]::GetClipboardSequenceNumber() -eq $script:ClipSeq
    $ClipRestoreTimer.Stop()
    if (-not $pending) { $script:ClipBackup = [BarClipboard]::Backup($Hwnd) }
    $script:ClipSeq = [BarClipboard]::SetText($Hwnd, $Text)
    if ($script:ClipSeq -eq 0) { return '写入剪贴板失败，内容未发送，按 Enter 重试' }

    if ([ClaudeInputNative]::GetForegroundWindow() -ne $tgt) {
        $ClipRestoreTimer.Start()
        return '目标窗口失去焦点，内容未发送，按 Enter 重试'
    }
    [ClaudeInputNative]::SendPaste()
    $sent = (-not $AutoEnter) -or [ClaudeInputNative]::SendEnter($tgt)
    $ClipRestoreTimer.Start()
    if (-not $sent) { return '已粘贴，但目标窗口失去焦点，没有按发送。请到目标窗口确认' }
    return ''
}

# 翻译条只收文字；光标在这里时按 Ctrl+V 贴截图或文件，原样转给目标窗口
function Send-ClipboardToTarget {
    $script:Committing = $true
    try {
        [ClaudeInputNative]::WaitPasteKeyReleased(800)
        if (-not [ClaudeInputNative]::SwitchTo($script:TargetHwnd, 400)) {
            Enter-Bar
            Set-BarStatus Error '没能切换到目标窗口，图片或文件未粘贴'
            return
        }
        [ClaudeInputNative]::SendPaste()
        Start-Sleep -Milliseconds 250
        Enter-Bar
        Set-BarStatus Ready '已把图片或文件粘贴到目标窗口'
    } finally { $script:Committing = $false }
}

function Commit-TextToTarget([string]$TextToPaste) {
    $autoEnter = [bool]$ChkAutoSend.IsChecked -xor $script:CommitInvert
    $keepOpen  = [bool]$ChkKeepOpen.IsChecked
    $source    = $TxtCnInput.Text.Trim()
    $DebounceTimer.Stop()
    $script:CommitRequested = $false
    $script:Committing = $true
    try {
        $err = Invoke-PasteToTarget $TextToPaste $autoEnter
        if ($err) {
            Enter-Bar
            Set-BarStatus Error $err
            return
        }
        if ($script:History.Count -eq 0 -or $script:History[$script:History.Count - 1].Source -ne $source) {
            $script:History.Add([pscustomobject]@{ Source = $source; English = $TextToPaste })
            if ($script:History.Count -gt 50) { $script:History.RemoveAt(0) }
        }
        $script:HistIndex = -1
        $TxtCnInput.Text = ''
        if (-not $keepOpen) {
            $Window.Hide()
        } elseif ($autoEnter) {
            Start-Sleep -Milliseconds 60
            Enter-Bar
        }
        Set-BarStatus Ready $(if ($autoEnter) { '已发送' } else { '已粘贴，未发送' })
    } finally {
        $script:Committing = $false
        if ($Window.IsVisible -and -not $Window.IsActive) { $CollapseTimer.Start() }
    }
}

# ---------- 翻译 ----------

function Stop-Job {
    if ($script:Job) { $script:Job.Cancel(); $script:Job = $null }
    $PollTimer.Stop()
}

function Set-Translated([string]$Source, [string]$English) {
    $script:LastSource  = $Source
    $script:LastEnglish = $English
    Show-Preview $English $true
    Set-BarStatus Ready '已译好，按 Enter 上屏'
}

function Start-Translate([string]$Source) {
    $DebounceTimer.Stop()
    if ($script:Job -and $script:Job.Source -ceq $Source) { return }
    Stop-Job
    Sync-BarConfig
    $tr = $script:Cfg.Translator
    if ([string]::IsNullOrWhiteSpace($tr.ApiKey)) {
        $script:CommitRequested = $false
        Set-BarStatus Error '尚未配置 DeepSeek API Key，请打开 Claude 启动器「4. AI 实时译英」填写保存'
        return
    }
    Set-BarStatus Busy '翻译中…'
    $body = New-TranslateRequestBody -Text $Source -Model $tr.Model -Stream $true
    $script:Job = [TranslateJob]::Start($Source, "$($tr.ApiBase.TrimEnd('/'))/chat/completions", $tr.ApiKey, $body, 15000)
    $PollTimer.Start()
}

$DebounceTimer = New-Object System.Windows.Threading.DispatcherTimer
$DebounceTimer.Add_Tick({
    $DebounceTimer.Stop()
    $cur = $TxtCnInput.Text.Trim()
    if (-not $cur) { return }
    if ($script:Composing -and $TxtCnInput.Text.Substring(0, $TxtCnInput.CaretIndex) -match "[A-Za-z']\s*$") {
        $DebounceTimer.Start()
        return
    }
    Start-Translate $cur
})

$PollTimer = New-Object System.Windows.Threading.DispatcherTimer
$PollTimer.Interval = [TimeSpan]::FromMilliseconds(40)
$PollTimer.Add_Tick({
    $job = $script:Job
    if (-not $job) { $PollTimer.Stop(); return }
    if (-not $job.Done) {
        if ($job.Partial -and $job.Partial -cne $TxtEnPreview.Text) { Show-Preview $job.Partial $false }
        return
    }
    $PollTimer.Stop()
    $script:Job = $null
    if ($job.Error) {
        $script:CommitRequested = $false
        Set-BarStatus Error $job.Error
        return
    }
    Set-Translated $job.Source $job.Partial.Trim()
    if ($script:CommitRequested) { Commit-TextToTarget $script:LastEnglish }
})

$TxtCnInput.Add_TextChanged({
    $script:CommitRequested = $false
    $PlaceholderText.Visibility = $(if ($TxtCnInput.Text) { 'Collapsed' } else { 'Visible' })
    $cur = $TxtCnInput.Text.Trim()
    if ($script:Job -and $script:Job.Source -cne $cur) { Stop-Job }
    $DebounceTimer.Stop()
    if (-not $cur) {
        Show-Preview '' $true
        Set-BarStatus Idle '就绪'
        return
    }
    if ($cur -ceq $script:LastSource) {
        Set-Translated $cur $script:LastEnglish
        return
    }
    if (-not (Test-ContainsChinese -Text $cur)) {
        Set-Translated $cur $cur
        return
    }
    if ($script:Job) { return }
    Set-BarStatus Idle '停顿后自动翻译'
    if ($TxtEnPreview.Text) { $TxtEnPreview.Foreground = Get-Brush '#7C9A8E' }
    # 句末标点说明这句打完了，只留一点时间给连打的 ？！
    $sentenceEnd = $cur -match '[。？！?!][\u201d\u2019"」）)]?$'
    $DebounceTimer.Interval = [TimeSpan]::FromMilliseconds($(if ($sentenceEnd) { 60 } else { $script:Cfg.Translator.DebounceMs }))
    $DebounceTimer.Start()
})

# 拼音还在组词时输入框文本可能仍为空，先收起占位提示，免得和拼音叠在一起
[System.Windows.Input.TextCompositionManager]::AddPreviewTextInputStartHandler($TxtCnInput, [System.Windows.Input.TextCompositionEventHandler]{
    $PlaceholderText.Visibility = 'Collapsed'
    $script:Composing = $true
})
[System.Windows.Input.TextCompositionManager]::AddPreviewTextInputHandler($TxtCnInput, [System.Windows.Input.TextCompositionEventHandler]{
    $script:Composing = $false
})

# ---------- 按键 ----------

function Show-HistoryItem([int]$Index) {
    if ($Index -ge $script:History.Count) {
        $script:HistIndex = -1
        $TxtCnInput.Text = ''
        return
    }
    $script:HistIndex = [Math]::Max(0, $Index)
    $item = $script:History[$script:HistIndex]
    $script:LastSource  = $item.Source
    $script:LastEnglish = $item.English
    $TxtCnInput.Text = $item.Source
    $TxtCnInput.CaretIndex = $TxtCnInput.Text.Length
}

$TxtCnInput.Add_PreviewKeyDown({
    param($sender, $e)
    # 组词中的按键都会标成 ImeProcessed；收到普通按键说明组词已结束或被取消
    if ($e.Key -ne [System.Windows.Input.Key]::ImeProcessed) { $script:Composing = $false }
    $mods = [System.Windows.Input.Keyboard]::Modifiers
    if ($e.Key -eq [System.Windows.Input.Key]::V -and $mods -eq [System.Windows.Input.ModifierKeys]::Control) {
        $hasOther = $false
        try { $hasOther = -not [System.Windows.Clipboard]::ContainsText() -and ([System.Windows.Clipboard]::ContainsImage() -or [System.Windows.Clipboard]::ContainsFileDropList()) } catch {}
        if ($hasOther) {
            $e.Handled = $true
            if (-not $e.IsRepeat) { Send-ClipboardToTarget }
        }
        return
    }
    switch ($(if ($e.Key -eq [System.Windows.Input.Key]::Enter) { 'Enter' } else { $e.Key.ToString() })) {
        'Escape' {
            $e.Handled = $true
            if ($MenuPopup.IsOpen) { $MenuPopup.IsOpen = $false } else { Hide-AndRestoreFocus }
        }
        { $_ -in 'Up', 'Down' } {
            if ([int]$mods -ne 0 -or $script:History.Count -eq 0) { return }
            $browsing = $script:HistIndex -ge 0 -and $TxtCnInput.Text -ceq $script:History[$script:HistIndex].Source
            if ($browsing) {
                $e.Handled = $true
                Show-HistoryItem ($script:HistIndex + $(if ($_ -eq 'Up') { -1 } else { 1 }))
            } elseif ($_ -eq 'Up' -and -not $TxtCnInput.Text) {
                $e.Handled = $true
                Show-HistoryItem ($script:History.Count - 1)
            }
        }
        'Enter' {
            if ($mods -band [System.Windows.Input.ModifierKeys]::Shift) { return }
            $e.Handled = $true
            if ($e.IsRepeat) { return }
            $cur = $TxtCnInput.Text.Trim()
            if (-not $cur) { return }
            $script:CommitInvert = [bool]($mods -band [System.Windows.Input.ModifierKeys]::Control)
            if ($cur -ceq $script:LastSource -and $script:LastEnglish) {
                Commit-TextToTarget $script:LastEnglish
            } else {
                $script:CommitRequested = $true
                Start-Translate $cur
            }
        }
    }
})

# ---------- 按钮 ----------

$BtnHide.Add_Click({ Hide-AndRestoreFocus })
# StaysOpen=False 的弹层在按下齿轮时已先关闭，用关闭时刻区分"再点一次关闭"和"点击打开"
$script:MenuClosedAt = [DateTime]::MinValue
$MenuPopup.Add_Closed({ $script:MenuClosedAt = [DateTime]::UtcNow; [void]$TxtCnInput.Focus() })
$BtnMenu.Add_Click({
    if (([DateTime]::UtcNow - $script:MenuClosedAt).TotalMilliseconds -gt 250) { $MenuPopup.IsOpen = $true }
})
$BtnClear.Add_Click({
    $script:HistIndex = -1
    $TxtCnInput.Text = ''
    $MenuPopup.IsOpen = $false
})
$ChkKeepOpen.Add_Click({
    try { $null = Save-TranslatorSettings -RootDir $RootDir -KeepOpen ([bool]$ChkKeepOpen.IsChecked) } catch {}
})
$ChkAutoShow.Add_Click({ Save-BarState })
$ChkPinInput.Add_Click({ [ComposerTracker]::Start(); $script:PinOffset = @{ X = 0.0; Y = 0.0 }; Save-BarState; Move-Bar })
$ChkAutoSend.Add_Click({
    try { $null = Save-TranslatorSettings -RootDir $RootDir -AutoSend ([bool]$ChkAutoSend.IsChecked) } catch {}
    Update-Hints
})

# ---------- 全局热键 ----------

$Helper = New-Object System.Windows.Interop.WindowInteropHelper($Window)
$Hwnd = $Helper.EnsureHandle()
$HwndSource = [System.Windows.Interop.HwndSource]::FromHwnd($Hwnd)
$HotKeyId = 9001

function Invoke-HotKey {
    $fg = [ClaudeInputNative]::GetForegroundWindow()
    if ($Window.IsVisible -and $fg -eq $Hwnd) {
        Hide-AndRestoreFocus
        return
    }
    $wasHidden = -not $Window.IsVisible
    if ($wasHidden) { $script:AutoShown = $false }
    Open-Bar $fg
    if ($wasHidden) { $TxtCnInput.SelectAll() }
}
[ClaudeInputNative]::AttachHook($HwndSource, $HotKeyId, [Action]{ Invoke-HotKey })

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
    Move-Bar
    Enter-Bar
}

$App = New-Object System.Windows.Application
$App.ShutdownMode = [System.Windows.ShutdownMode]::OnExplicitShutdown
try {
    [void]$App.Run()
} finally {
    [void][ClaudeInputNative]::UnregisterHotKey($Hwnd, $HotKeyId)
}

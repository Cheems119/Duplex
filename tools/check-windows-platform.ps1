$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$dir = New-Item -Path (Join-Path $root 'dist/platform-check') -ItemType Directory -Force
Push-Location (Join-Path $root 'app')
try {
    flutter build windows --debug --no-pub -t tool/windows_platform_check.dart
    if ($LASTEXITCODE) { throw 'Test build failed' }
    $exe = (Resolve-Path 'build/windows/x64/runner/Debug/Duplex.exe').Path
    $info = (Get-Item -LiteralPath $exe).VersionInfo
    if ($info.ProductName -cne 'Duplex' -or $info.FileDescription -cne 'Duplex') {
        throw 'Unexpected Windows application name'
    }
} finally {
    Pop-Location
}
if (-not ('IperfTestWindow' -as [type])) {
    Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class IperfTestWindow {
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] static extern IntPtr FindWindowEx(IntPtr parent, IntPtr after, string cls, string title);
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr hwnd, out uint pid);
    public static IntPtr Runner(uint id) {
        IntPtr w = IntPtr.Zero;
        while ((w = FindWindowEx(IntPtr.Zero, w, "FLUTTER_RUNNER_WIN32_WINDOW", null)) != IntPtr.Zero) {
            uint owner;
            GetWindowThreadProcessId(w, out owner);
            if (owner == id) return w;
        }
        return IntPtr.Zero;
    }
    [DllImport("user32.dll")] public static extern bool ShowWindowAsync(IntPtr hwnd, int show);
    [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr hwnd);
    [DllImport("user32.dll")] public static extern bool IsIconic(IntPtr hwnd);
    [DllImport("user32.dll")] public static extern bool IsZoomed(IntPtr hwnd);
    [StructLayout(LayoutKind.Sequential)] struct Point { public int X, Y; }
    [StructLayout(LayoutKind.Sequential)] struct Rect { public int L, T, R, B; }
    [DllImport("user32.dll")] static extern bool GetClientRect(IntPtr hwnd, out Rect rect);
    [DllImport("user32.dll")] static extern bool ClientToScreen(IntPtr hwnd, ref Point point);
    [DllImport("user32.dll")] static extern IntPtr WindowFromPoint(Point point);
    [DllImport("user32.dll")] static extern bool SetWindowPos(IntPtr hwnd, IntPtr after, int x, int y, int w, int h, uint flags);
    [DllImport("user32.dll")] static extern IntPtr GetDC(IntPtr hwnd);
    [DllImport("user32.dll")] static extern int ReleaseDC(IntPtr hwnd, IntPtr hdc);
    [DllImport("gdi32.dll")] static extern int GetPixel(IntPtr hdc, int x, int y);
    // Sample our own runner between the title text and the system buttons.
    public static int CaptionRgb(IntPtr hwnd) {
        // The synthetic tray click may leave this test runner behind another
        // window. Briefly raise just the runner without activating it.
        const uint keepPositionSizeFocus = 0x13;
        SetWindowPos(hwnd, new IntPtr(-1), 0, 0, 0, 0, keepPositionSizeFocus);
        try {
            System.Threading.Thread.Sleep(150);
            return ReadCaption(hwnd);
        } finally {
            SetWindowPos(hwnd, new IntPtr(-2), 0, 0, 0, 0, keepPositionSizeFocus);
        }
    }
    static int ReadCaption(IntPtr hwnd) {
        Point p = new Point();
        for (int i = 0; i < 15; i++) {
            Rect client;
            if (!GetClientRect(hwnd, out client)) throw new Exception("Missing client area");
            p = new Point { X = client.R / 2, Y = -14 };
            if (ClientToScreen(hwnd, ref p) && WindowFromPoint(p) == hwnd) break;
            if (i == 14) throw new Exception("Test caption is obscured at " + p.X + "," + p.Y);
            System.Threading.Thread.Sleep(100);
        }
        IntPtr dc = GetDC(IntPtr.Zero);
        try {
            int value = GetPixel(dc, p.X, p.Y);
            if (value == -1) throw new Exception("Cannot sample test caption");
            return ((value & 255) << 16) | (value & 0xff00) | ((value >> 16) & 255);
        } finally { ReleaseDC(IntPtr.Zero, dc); }
    }
    [DllImport("user32.dll")] public static extern bool PostMessageW(IntPtr hwnd, uint message, IntPtr wParam, IntPtr lParam);
}
'@
}
$runner = Start-Process -FilePath $exe -WorkingDirectory $dir.FullName -WindowStyle Hidden -PassThru
$log = Join-Path $dir.FullName "platform-$($runner.Id).txt"
try {
    # A hidden startup suppresses the first ShowWindow call. Explorer only
    # creates a taskbar button once the Flutter runner actually becomes visible.
    for ($i = 0; $i -lt 50 -and !$runner.HasExited; $i++) {
        $hwnd = [IperfTestWindow]::Runner($runner.Id)
        if ($hwnd -ne 0) { break }
        Start-Sleep -Milliseconds 100
    }
    if (!$hwnd) { throw 'No test window' }
    Start-Sleep -Milliseconds 800
    $null = [IperfTestWindow]::ShowWindowAsync($hwnd, 1)
    for ($i = 0; $i -lt 140 -and !$runner.HasExited -and !(Test-Path -LiteralPath $log); $i++) {
        Start-Sleep -Milliseconds 100
    }
    $result = Get-Content -LiteralPath $log
    if ($result[0] -ne 'taskbar OK') { throw 'Taskbar check failed' }
    'Taskbar progress, indeterminate and clear OK'
    if ($runner.HasExited -or ![IperfTestWindow]::IsWindowVisible($hwnd)) { throw 'No test window' }
    $runner.Refresh()
    if ($runner.MainWindowTitle -cne 'Duplex') { throw 'Unexpected title bar text' }
    'Duplex product and window title OK'
    $checkCaption = [Environment]::OSVersion.Version.Build -ge 22000 -and [int]$result[1] -ge 0
    if ($checkCaption) {
        foreach ($show in 3,9) {
            $null = [IperfTestWindow]::ShowWindowAsync($hwnd, $show)
            Start-Sleep -Milliseconds 500
            if ([IperfTestWindow]::IsZoomed($hwnd) -ne ($show -eq 3)) { throw 'Window state mismatch' }
            $background = [IperfTestWindow]::CaptionRgb($hwnd)
            if ($background -ne [int]$result[1]) {
                throw "Unexpected caption RGB $background, expected $($result[1])"
            }
            'Caption OK (show={0}): #{1:X6}' -f $show,$background
        }
    }
    $null = [IperfTestWindow]::ShowWindowAsync($hwnd, 6)
    Start-Sleep -Milliseconds 700
    if ([IperfTestWindow]::IsWindowVisible($hwnd)) { throw 'Minimize to tray failed' }
    'Minimize to tray OK'
    # WM_APP + 31 is the registered callback. Only address our own test runner.
    $null = [IperfTestWindow]::PostMessageW($hwnd, 0x801f, 1, 0x202)
    Start-Sleep -Milliseconds 700
    if (![IperfTestWindow]::IsWindowVisible($hwnd) -or [IperfTestWindow]::IsIconic($hwnd)) {
        throw 'Restore failed'
    }
    'Tray restore OK'
    if ($checkCaption) {
        if ([IperfTestWindow]::CaptionRgb($hwnd) -ne [int]$result[1]) { throw 'Caption lost after restore' }
        'Caption after tray restore OK'
    }
} finally {
    if (!$runner.HasExited) {
        $null = $runner.CloseMainWindow()
        $null = $runner.WaitForExit(3000)
    }
}

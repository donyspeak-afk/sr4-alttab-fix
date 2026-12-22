# SweepLib.ps1 - live UI sweep primitives for Saints Row IV (windowed) on Windows.
#
# Dot-source this file from a scenario script, or run scenarios via run_sweep.ps1.
# All coordinates given to mouse helpers are in GAME CLIENT units (1280x720 logical
# or whatever -ClientW/-ClientH were configured), NOT screen pixels.  The helpers
# translate to screen pixels using the real (DPI-aware) client origin and size.
#
# Requires: Windows PowerShell 5.1+, Add-Type C# compiler (built in), System.Drawing.
# The game must be running in windowed mode.  keybd_event (not PostMessage) is used
# because the game ignores PostMessage taps for menu navigation.
#
# Safety model:
#   * Every input helper (Tap-Key/Tap-Keys/Type-Text/Move-MouseTo/Click-Mouse/
#     Drag-Mouse/Scroll-Mouse) calls Assert-Foreground first and THROWS when the
#     game window is not the foreground window.  Call Focus-Game explicitly.
#   * Start-SweepGame refuses to launch when any sr_hv.exe is running unless -Force
#     is passed (explicit opt-in to replace it).
#   * Close-SweepGame only closes a process launched by this sweep process (ownership
#     tracking); an external/user session is never touched unless -Force is passed.
#   * Set-SweepProfile refuses to write sr4fix.ini while any sr_hv.exe is running.
#   * Captures: PrintWindow(PW_RENDERFULLCONTENT) with a blank/near-black check; the desktop
#     CopyFromScreen fallback is used only when the game window is foreground.
#
# ASCII-only source (scenario code must stay ASCII; UI text is never hard-coded here).

Add-Type -AssemblyName System.Drawing

if (-not ('Sr4Sweep' -as [type])) {
Add-Type @"
using System;
using System.Runtime.InteropServices;
using System.Threading;

public class Sr4Sweep {
    [StructLayout(LayoutKind.Sequential)] public struct RECT { public int L, T, R, B; }
    [StructLayout(LayoutKind.Sequential)] public struct POINT { public int X, Y; }

    [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
    [DllImport("user32.dll")] public static extern bool GetClientRect(IntPtr h, out RECT r);
    [DllImport("user32.dll")] public static extern bool ClientToScreen(IntPtr h, ref POINT p);
    [DllImport("user32.dll")] public static extern bool PrintWindow(IntPtr h, IntPtr hdc, uint flags);
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
    [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int n);
    [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
    [DllImport("user32.dll")] public static extern bool AttachThreadInput(uint a, uint b, bool attach);
    [DllImport("kernel32.dll")] public static extern uint GetCurrentThreadId();
    [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr h, uint msg, IntPtr w, IntPtr l);
    [DllImport("user32.dll")] public static extern void keybd_event(byte vk, byte scan, uint flags, UIntPtr extra);
    [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
    [DllImport("user32.dll")] public static extern bool GetCursorPos(out POINT p);
    [DllImport("user32.dll")] public static extern void mouse_event(uint flags, uint dx, uint dy, uint data, UIntPtr extra);
    [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
    [DllImport("user32.dll")] public static extern short VkKeyScanW(char ch);
    [DllImport("user32.dll")] public static extern uint MapVirtualKeyW(uint code, uint mapType);
    [DllImport("user32.dll")] public static extern bool IsWindow(IntPtr h);
    [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
    [DllImport("user32.dll")] public static extern bool IsIconic(IntPtr h);

    public static void InitDpi() { try { SetProcessDPIAware(); } catch { } }

    public static bool IsForeground(IntPtr h) { return h != IntPtr.Zero && GetForegroundWindow() == h; }
    public static uint WindowPid(IntPtr h) { uint pid; GetWindowThreadProcessId(h, out pid); return pid; }

    public static void Focus(IntPtr h) {
        SetCursorPos(15, 15);
        uint pid;
        uint fgThread = GetWindowThreadProcessId(GetForegroundWindow(), out pid);
        uint my = GetCurrentThreadId();
        if (fgThread != 0 && fgThread != my) AttachThreadInput(my, fgThread, true);
        ShowWindow(h, 9); // SW_RESTORE
        keybd_event(0x12, 0, 0, UIntPtr.Zero); // tap Alt to satisfy foreground restrictions
        SetForegroundWindow(h);
        keybd_event(0x12, 0, 2, UIntPtr.Zero);
        if (fgThread != 0 && fgThread != my) AttachThreadInput(my, fgThread, false);
    }

    public static void Key(byte vk, byte scan, int flags, int holdMs) {
        keybd_event(vk, scan, (uint)flags, UIntPtr.Zero);
        Thread.Sleep(holdMs);
        keybd_event(vk, scan, (uint)(flags | 2), UIntPtr.Zero);
        Thread.Sleep(40);
    }

    public static void KeyDown(byte vk, byte scan, int flags) { keybd_event(vk, scan, (uint)flags, UIntPtr.Zero); }
    public static void KeyUp(byte vk, byte scan, int flags) { keybd_event(vk, scan, (uint)(flags | 2), UIntPtr.Zero); }

    public static void MouseGlide(int x0, int y0, int x1, int y1, int steps, int stepMs) {
        if (steps < 1) steps = 1;
        for (int i = 1; i <= steps; i++) {
            int x = x0 + (x1 - x0) * i / steps;
            int y = y0 + (y1 - y0) * i / steps;
            SetCursorPos(x, y);
            mouse_event(0x0001, 0, 0, 0, UIntPtr.Zero); // MOUSEEVENTF_MOVE
            if (stepMs > 0) Thread.Sleep(stepMs);
        }
    }

    public static void MouseWheel(int delta) {
        mouse_event(0x0800, 0, 0, unchecked((uint)delta), UIntPtr.Zero); // MOUSEEVENTF_WHEEL
        Thread.Sleep(60);
    }

    public static void MouseBtn(bool down, bool right, bool middle) {
        uint f = right ? 0x0008u : (middle ? 0x0020u : 0x0002u);
        if (down) mouse_event(f, 0, 0, 0, UIntPtr.Zero);
        else mouse_event(right ? 0x0010u : (middle ? 0x0040u : 0x0004u), 0, 0, 0, UIntPtr.Zero);
    }

    public static string Describe(IntPtr h) {
        RECT w, c; POINT p;
        GetWindowRect(h, out w);
        GetClientRect(h, out c);
        p.X = 0; p.Y = 0;
        ClientToScreen(h, ref p);
        return string.Format("win={0},{1},{2},{3} ({4}x{5}) client={6}x{7} clientOrigin={8},{9}",
            w.L, w.T, w.R, w.B, w.R - w.L, w.B - w.T, c.R - c.L, c.B - c.T, p.X, p.Y);
    }
}
"@ -ErrorAction Stop | Out-Null
}

if (-not ('Sr4SweepImg' -as [type])) {
Add-Type @"
using System;

// Image helpers working on raw 32bpp BGRA byte arrays (copied from System.Drawing.Bitmap
// by the PowerShell wrapper).  Keeping System.Drawing out of the C# source makes the
// same code compile on Windows PowerShell 5.1 (.NET Framework) and PowerShell 7.
public class Sr4SweepImg {
    private static void Stats(byte[] d, int w, int h, int stride, int step, out double mean, out double std) {
        if (step < 1) step = 1;
        double sum = 0, sum2 = 0; long n = 0;
        for (int y = 0; y < h; y += step) {
            int ro = y * stride;
            for (int x = 0; x < w; x += step) {
                int i = ro + x * 4;
                double b = d[i], g = d[i + 1], r = d[i + 2];
                double l = 0.2126 * r + 0.7152 * g + 0.0722 * b;
                sum += l; sum2 += l * l; n++;
            }
        }
        mean = n > 0 ? sum / n : 0;
        if (n > 0) { double v = sum2 / n - mean * mean; std = Math.Sqrt(v > 0 ? v : 0); } else { std = 0; }
    }
    public static double LumaMean(byte[] d, int w, int h, int stride, int step) {
        double m, s; Stats(d, w, h, stride, step, out m, out s); return m;
    }
    public static double LumaStd(byte[] d, int w, int h, int stride, int step) {
        double m, s; Stats(d, w, h, stride, step, out m, out s); return s;
    }
    public static bool IsMostlyBlank(byte[] d, int w, int h, int stride, int step, double minLuma, double minStd) {
        double m, s; Stats(d, w, h, stride, step, out m, out s);
        return (m < minLuma) || (s < minStd);
    }
    public static double DiffPercent(byte[] a, int strideA, byte[] b, int strideB, int w, int h, int step, int threshold) {
        if (a == null || b == null || w <= 0 || h <= 0) return 100.0;
        if (step < 1) step = 1;
        long total = 0, diff = 0;
        for (int y = 0; y < h; y += step) {
            int roa = y * strideA, rob = y * strideB;
            for (int x = 0; x < w; x += step) {
                int ia = roa + x * 4, ib = rob + x * 4;
                int db = Math.Abs(a[ia] - b[ib]);
                int dg = Math.Abs(a[ia + 1] - b[ib + 1]);
                int dr = Math.Abs(a[ia + 2] - b[ib + 2]);
                int mx = Math.Max(dr, Math.Max(dg, db));
                if (mx > threshold) diff++;
                total++;
            }
        }
        return total > 0 ? 100.0 * diff / total : 0.0;
    }
}
"@ -ErrorAction Stop | Out-Null
}

[Sr4Sweep]::InitDpi() | Out-Null

# ---------------------------------------------------------------- configuration
$script:SweepLibDir = $PSScriptRoot
if (-not $script:SweepGameDir) {
    if ($env:SR4_SWEEP_GAME_DIR) { $script:SweepGameDir = $env:SR4_SWEEP_GAME_DIR }
    else { $script:SweepGameDir = 'D:\Program Files\Steam\steamapps\common\Saints Row IV' }
}
if (-not $script:SweepOutDir)  { $script:SweepOutDir  = Join-Path $env:TEMP 'opencode\sweep_out' }
if (-not $script:SweepLogicalW) { $script:SweepLogicalW = 1280 }
if (-not $script:SweepLogicalH) { $script:SweepLogicalH = 720 }
if (-not $script:SweepHoldMs)  { $script:SweepHoldMs = 90 }
if (-not $script:SweepGapMs)   { $script:SweepGapMs = 260 }
if (-not $script:SweepPid)     { $script:SweepPid = 0 }
if (-not $script:SweepSuiteRoot) { $script:SweepSuiteRoot = '' }
if (-not $script:SweepOwnedPid) { $script:SweepOwnedPid = 0 }
if (-not $script:SweepAssertions) { $script:SweepAssertions = New-Object System.Collections.ArrayList }
if (-not $script:SweepIniBackupDone) { $script:SweepIniBackupDone = $false }
if (-not $script:SweepIniBackupPath) { $script:SweepIniBackupPath = '' }
if (-not $script:SweepProfileName) { $script:SweepProfileName = '' }
if (-not $script:SweepBlankShots) { $script:SweepBlankShots = 0 }
if (-not $script:SweepFallbackShots) { $script:SweepFallbackShots = 0 }

$script:SweepIniPath = Join-Path $script:SweepGameDir 'sr4fix.ini'
$script:SweepLogPath = Join-Path $script:SweepGameDir 'sr4_fix.log'
$script:SweepShotIndex = 0
$script:SweepMarkLogPos = 0
$script:SweepManifest = Join-Path $script:SweepOutDir 'manifest.tsv'
$script:SweepLogDir = Join-Path $script:SweepOutDir 'logs'
$script:SweepShotDir = Join-Path $script:SweepOutDir 'shots'
$script:SweepScenarioName = ''

# Single source of truth for cold-boot INI profiles (edit here when the mod adds or
# renames keys; every boot helper / run_all picks this up).
#   -Name en writes language=us (the mod's canonical English code; "en" is parsed as
#   an alias by sr4_config.c:lang_from_value and normalised to "us" on save).
$script:SweepBootIni = @{
    'uk'   = @{ language = 'uk';   verbose = '1'; skip_boot = '1'; subtitles_en = '0'; loading = '0'; loading_async = '0' }
    'en'   = @{ language = 'us';   verbose = '1'; skip_boot = '1'; subtitles_en = '0'; loading = '0'; loading_async = '0' }
    'fr'   = @{ language = 'fr';   verbose = '1'; skip_boot = '1'; subtitles_en = '0'; loading = '0'; loading_async = '0' }
    'auto' = @{ language = 'auto'; verbose = '1'; skip_boot = '1'; subtitles_en = '0'; loading = '0'; loading_async = '0' }
}

# INI key -> section, used by Set-Sr4Ini when a key is missing and must be added.
$script:SweepIniSections = @{
    verbose = 'log'; language = 'ui'; subtitles_en = 'ui'; skip_boot = 'ui';
    stability = 'patches'; loading = 'patches'; loading_async = 'patches'; diagnostics = 'patches';
    mode = 'online'
}

function Initialize-SweepOutDir {
    param([string]$OutDir = '', [string]$Scenario = '')
    if ($OutDir) { $script:SweepOutDir = $OutDir }
    $script:SweepManifest = Join-Path $script:SweepOutDir 'manifest.tsv'
    $script:SweepLogDir = Join-Path $script:SweepOutDir 'logs'
    $script:SweepShotDir = Join-Path $script:SweepOutDir 'shots'
    New-Item -ItemType Directory -Force -Path $script:SweepOutDir, $script:SweepLogDir, $script:SweepShotDir | Out-Null
    if ($Scenario) { $script:SweepScenarioName = $Scenario }
    if (-not (Test-Path $script:SweepManifest)) {
        Set-Content -Path $script:SweepManifest -Value "idx`ttime`tpid`tshot`taction`tloglines`tlogfile" -Encoding utf8
    }
    $script:SweepShotIndex = 0
    $script:SweepMarkLogPos = 0
    $script:SweepAssertions = New-Object System.Collections.ArrayList
    $script:SweepBlankShots = 0
    $script:SweepFallbackShots = 0
    # reset log cursor to current end of log for the fresh run
    if (Test-Path $script:SweepLogPath) { $script:SweepMarkLogPos = (Get-Item $script:SweepLogPath).Length }
}

# ---------------------------------------------------------------- game process
function Get-SweepGame {
    $procs = @(Get-Process sr_hv -ErrorAction SilentlyContinue)
    if ($script:SweepPid -gt 0) { $procs = @($procs | Where-Object { $_.Id -eq $script:SweepPid }) }
    if ($procs.Count -eq 0) { return $null }
    $p = $procs[0]
    foreach ($cand in $procs) {
        if ($cand.MainWindowHandle -ne [IntPtr]::Zero) { $p = $cand; break }
    }
    $h = $p.MainWindowHandle
    $wr = New-Object Sr4Sweep+RECT; [Sr4Sweep]::GetWindowRect($h, [ref]$wr) | Out-Null
    $cr = New-Object Sr4Sweep+RECT; [Sr4Sweep]::GetClientRect($h, [ref]$cr) | Out-Null
    $pt = New-Object Sr4Sweep+POINT; $pt.X = 0; $pt.Y = 0
    [Sr4Sweep]::ClientToScreen($h, [ref]$pt) | Out-Null
    [pscustomobject]@{
        Pid = $p.Id; Hwnd = $h; Responding = $p.Responding
        WinL = $wr.L; WinT = $wr.T; WinR = $wr.R; WinB = $wr.B
        WinW = ($wr.R - $wr.L); WinH = ($wr.B - $wr.T)
        ClientW = ($cr.R - $cr.L); ClientH = ($cr.B - $cr.T)
        ClientOriginX = $pt.X; ClientOriginY = $pt.Y
        ClientOffX = ($pt.X - $wr.L); ClientOffY = ($pt.Y - $wr.T)
    }
}

function Get-SweepGameExitInfo {
    # When the process launched by Start-SweepGame in this run has exited, returns a
    # short string with its exit code (diagnostic for NO_GAME failures); '' otherwise.
    $p = $script:SweepGameProcess
    if ($null -eq $p) { return '' }
    try {
        if (-not $p.HasExited) { return '' }
        $code = $p.ExitCode
        return ("exited, exit code {0} (0x{1:X8})" -f $code, ([uint32]$code))
    } catch { return ("exit info unavailable: " + $_.Exception.Message) }
}

function Show-SweepGame {
    $g = Get-SweepGame
    if (-not $g) { return 'NO_GAME' }
    $fg = [Sr4Sweep]::GetForegroundWindow()
    $isFg = ($fg -eq $g.Hwnd)
    "pid=$($g.Pid) hwnd=$($g.Hwnd) win=$($g.WinW)x$($g.WinH) client=$($g.ClientW)x$($g.ClientH) origin=$($g.ClientOriginX),$($g.ClientOriginY) clientOff=$($g.ClientOffX),$($g.ClientOffY) fg=$fg gameIsForeground=$isFg responding=$($g.Responding)"
}

function Focus-Game {
    $g = Get-SweepGame
    if (-not $g) { throw 'NO_GAME' }
    [Sr4Sweep]::Focus($g.Hwnd)
    Start-Sleep -Milliseconds 250
    if ([Sr4Sweep]::GetForegroundWindow() -ne $g.Hwnd) {
        [Sr4Sweep]::Focus($g.Hwnd)
        Start-Sleep -Milliseconds 250
    }
    if ([Sr4Sweep]::GetForegroundWindow() -ne $g.Hwnd) { throw "FOCUS_FAILED fg=$([Sr4Sweep]::GetForegroundWindow()) hwnd=$($g.Hwnd)" }
}

function Assert-Foreground {
    # Throws when the game window is not the foreground window.  Called before every
    # synthetic input so a focus loss fails the scenario loudly instead of typing into
    # whatever window happens to be in front.
    param([switch]$Quiet)
    $g = Get-SweepGame
    if (-not $g) { throw 'NO_GAME' }
    $fg = [Sr4Sweep]::GetForegroundWindow()
    if ($fg -ne $g.Hwnd) {
        throw ("FOCUS_LOST: game is not foreground (foreground hwnd=$fg, game hwnd=$($g.Hwnd), pid=$($g.Pid)). Call Focus-Game before sending input.")
    }
    return $g
}

# ---------------------------------------------------------------- keys
# name -> @(vk, scan, flags).  flags 1 = KEYEVENTF_EXTENDEDKEY.
# Scan codes are set-1 hardware scan codes (Esc 01, Enter 1C, arrows E0 48/50/4B/4D,
# F1 3B, F2 3C, F3 3D, Space 39, Tab 0F, Del E0 53, Backspace 0E).
$script:SweepKeyMap = @{
    'Up'      = @(0x26, 0x48, 1); 'Down'    = @(0x28, 0x50, 1)
    'Left'    = @(0x25, 0x4B, 1); 'Right'   = @(0x27, 0x4D, 1)
    'Enter'   = @(0x0D, 0x1C, 0); 'Esc'     = @(0x1B, 0x01, 0)
    'Escape'  = @(0x1B, 0x01, 0); 'Return'  = @(0x0D, 0x1C, 0)
    'Tab'     = @(0x09, 0x0F, 0); 'Space'   = @(0x20, 0x39, 0)
    'Backspace' = @(0x08, 0x0E, 0); 'Del'   = @(0x2E, 0x53, 1)
    'Delete'  = @(0x2E, 0x53, 1)
    'Insert'  = @(0x2D, 0x52, 1); 'Home'    = @(0x24, 0x47, 1)
    'End'     = @(0x23, 0x4F, 1); 'PageUp'  = @(0x21, 0x49, 1)
    'PageDown'= @(0x22, 0x51, 1)
    'F1' = @(0x70, 0x3B, 0); 'F2' = @(0x71, 0x3C, 0); 'F3' = @(0x72, 0x3D, 0)
    'F4' = @(0x73, 0x3E, 0); 'F5' = @(0x74, 0x3F, 0); 'F6' = @(0x75, 0x40, 0)
    'F7' = @(0x76, 0x41, 0); 'F8' = @(0x77, 0x42, 0); 'F9' = @(0x78, 0x43, 0)
    'F10'= @(0x7A, 0x44, 0); 'F11'= @(0x7B, 0x57, 0); 'F12'= @(0x7C, 0x58, 0)
    'LShift' = @(0xA0, 0x2A, 0); 'RShift' = @(0xA1, 0x36, 0)
    'LCtrl'  = @(0xA2, 0x1D, 0); 'RCtrl'  = @(0xA3, 0x1D, 1)
    'LAlt'   = @(0xA4, 0x38, 0); 'RAlt'   = @(0xA5, 0x38, 1)
}

function Resolve-KeySpec {
    param([string]$Name)
    $n = $Name.Trim()
    if ($script:SweepKeyMap.ContainsKey($n)) { return $script:SweepKeyMap[$n] }
    # raw "vk:scan[:flags]" hex triplet
    if ($n -match '^[0-9A-Fa-f]{2}:[0-9A-Fa-f]{2}(:[0-9A-Fa-f]{1,2})?$') {
        $p = $n -split ':'
        $fl = if ($p.Count -gt 2) { [Convert]::ToInt32($p[2], 16) } else { 0 }
        return @([Convert]::ToInt32($p[0], 16), [Convert]::ToInt32($p[1], 16), $fl)
    }
    if ($n.Length -eq 1) {
        $vk = [int]([Sr4Sweep]::VkKeyScanW([char]$n) -band 0xFF)
        if ($vk -gt 0 -and $vk -lt 255) {
            $sc = [int]([Sr4Sweep]::MapVirtualKeyW([uint32]$vk, 0) -band 0xFF)
            return @($vk, $sc, 0)
        }
    }
    throw "Unknown key name: $Name"
}

function Get-SweepKeyInfo {
    # introspection helper for scenarios/tests: returns @{ Name; Vk; Scan; Flags; Extended }
    param([Parameter(Mandatory=$true)][string]$Name)
    $k = Resolve-KeySpec $Name
    return [pscustomobject]@{ Name = $Name; Vk = [int]$k[0]; Scan = [int]$k[1]; Flags = [int]$k[2]; Extended = (([int]$k[2] -band 1) -eq 1) }
}

function Tap-Key {
    param([Parameter(Mandatory=$true)][string]$Name, [int]$Count = 1, [int]$HoldMs = 0, [int]$GapMs = 0)
    $g = Assert-Foreground
    if ($HoldMs -le 0) { $HoldMs = $script:SweepHoldMs }
    if ($GapMs -le 0) { $GapMs = $script:SweepGapMs }
    $k = Resolve-KeySpec $Name
    for ($i = 0; $i -lt $Count; $i++) {
        if ($i -gt 0) { Assert-Foreground | Out-Null }
        [Sr4Sweep]::Key([byte]$k[0], [byte]$k[1], [int]$k[2], $HoldMs)
        Start-Sleep -Milliseconds $GapMs
    }
}

function Tap-Keys {
    # "Down,Down,Enter" or @('Down','Down','Enter'); optional suffix xN e.g. "Down x3"
    param([Parameter(Mandatory=$true)]$Keys, [int]$HoldMs = 0, [int]$GapMs = 0, [int]$AfterMs = 0)
    Assert-Foreground | Out-Null
    $list = @()
    if ($Keys -is [string]) { $list = $Keys -split ',' } else { $list = $Keys }
    foreach ($raw in $list) {
        $item = "$raw".Trim()
        if (-not $item) { continue }
        if ($item -match '^(.+?)\s*[xX*]\s*(\d+)$') {
            Tap-Key -Name $Matches[1] -Count ([int]$Matches[2]) -HoldMs $HoldMs -GapMs $GapMs
        } else {
            Tap-Key -Name $item -HoldMs $HoldMs -GapMs $GapMs
        }
    }
    if ($AfterMs -gt 0) { Start-Sleep -Milliseconds $AfterMs }
}

function Type-Text {
    # Types printable ASCII text for virtual-keyboard / name entry fields.
    # Uses VkKeyScanW and holds LShift when the character needs Shift (uppercase, symbols).
    param([Parameter(Mandatory=$true)][string]$Text, [int]$GapMs = 120, [int]$HoldMs = 70, [switch]$NoAssert)
    if (-not $NoAssert) { Assert-Foreground | Out-Null }
    foreach ($ch in $Text.ToCharArray()) {
        if ($ch -eq ' ') { Tap-Key -Name 'Space' -GapMs $GapMs -HoldMs $HoldMs; continue }
        if ([int]$ch -lt 32 -or [int]$ch -gt 126) {
            throw ("Type-Text supports printable ASCII only (got U+{0:X4}); use raw key taps for other input" -f [int]$ch)
        }
        $vks = [Sr4Sweep]::VkKeyScanW($ch)
        $vk = [int]($vks -band 0xFF)
        if ($vk -lt 0 -or $vk -gt 254) { throw "Cannot type character '$ch' (not on current keyboard layout)" }
        $shift = (($vks -shr 8) -band 1) -eq 1
        $sc = [int]([Sr4Sweep]::MapVirtualKeyW([uint32]$vk, 0) -band 0xFF)
        Assert-Foreground | Out-Null
        if ($shift) { [Sr4Sweep]::KeyDown(0xA0, 0x2A, 0); Start-Sleep -Milliseconds 15 }
        [Sr4Sweep]::Key([byte]$vk, [byte]$sc, 0, $HoldMs)
        if ($shift) { [Sr4Sweep]::KeyUp(0xA0, 0x2A, 0) }
        Start-Sleep -Milliseconds $GapMs
    }
}

function Wait-Ms { param([Parameter(Mandatory=$true)][int]$Ms) Start-Sleep -Milliseconds $Ms }

# ---------------------------------------------------------------- mouse (logical client coords)
function ConvertTo-ScreenPoint {
    # re-queries the game window every call: origin/size may change if the window moves
    # or a display setting is applied
    param([int]$X, [int]$Y)
    $g = Get-SweepGame
    if (-not $g) { throw 'NO_GAME' }
    if ($g.ClientW -le 0 -or $g.ClientH -le 0) { throw "Bad client size $($g.ClientW)x$($g.ClientH)" }
    $sx = $g.ClientOriginX + [int][Math]::Round($X * ($g.ClientW / [double]$script:SweepLogicalW))
    $sy = $g.ClientOriginY + [int][Math]::Round($Y * ($g.ClientH / [double]$script:SweepLogicalH))
    return @($sx, $sy)
}

function Move-MouseTo {
    param([Parameter(Mandatory=$true)][int]$X, [Parameter(Mandatory=$true)][int]$Y, [int]$Steps = 1, [int]$StepMs = 20, [int]$SettleMs = 120)
    Assert-Foreground | Out-Null
    $cur = New-Object Sr4Sweep+POINT
    [Sr4Sweep]::GetCursorPos([ref]$cur) | Out-Null
    $pt = ConvertTo-ScreenPoint $X $Y
    [Sr4Sweep]::MouseGlide($cur.X, $cur.Y, $pt[0], $pt[1], $Steps, $StepMs)
    if ($SettleMs -gt 0) { Start-Sleep -Milliseconds $SettleMs }
}

function Move-Mouse {
    # relative delta from current cursor position (logical units)
    param([Parameter(Mandatory=$true)][int]$DX, [Parameter(Mandatory=$true)][int]$DY, [int]$Steps = 1, [int]$StepMs = 20)
    $g = Assert-Foreground
    $cur = New-Object Sr4Sweep+POINT
    [Sr4Sweep]::GetCursorPos([ref]$cur) | Out-Null
    $nx = $cur.X + [int][Math]::Round($DX * ($g.ClientW / [double]$script:SweepLogicalW))
    $ny = $cur.Y + [int][Math]::Round($DY * ($g.ClientH / [double]$script:SweepLogicalH))
    [Sr4Sweep]::MouseGlide($cur.X, $cur.Y, $nx, $ny, $Steps, $StepMs)
    Start-Sleep -Milliseconds 100
}

function Hover-Mouse {
    # move the pointer onto a logical client point and dwell there (hover highlight/tooltip)
    param([Parameter(Mandatory=$true)][int]$X, [Parameter(Mandatory=$true)][int]$Y, [int]$DwellMs = 450, [int]$Steps = 2)
    Move-MouseTo -X $X -Y $Y -Steps $Steps -StepMs 25 -SettleMs 80
    Start-Sleep -Milliseconds $DwellMs
}

function Get-MousePos {
    # returns logical client coordinates of the cursor
    $g = Get-SweepGame
    if (-not $g) { return $null }
    $cur = New-Object Sr4Sweep+POINT
    [Sr4Sweep]::GetCursorPos([ref]$cur) | Out-Null
    $lx = [int][Math]::Round(($cur.X - $g.ClientOriginX) * ($script:SweepLogicalW / [double]$g.ClientW))
    $ly = [int][Math]::Round(($cur.Y - $g.ClientOriginY) * ($script:SweepLogicalH / [double]$g.ClientH))
    [pscustomobject]@{ X = $lx; Y = $ly; ScreenX = $cur.X; ScreenY = $cur.Y }
}

function Click-Mouse {
    param([Parameter(Mandatory=$true)][int]$X, [Parameter(Mandatory=$true)][int]$Y,
          [ValidateSet('Left','Right','Middle')][string]$Button = 'Left',
          [int]$HoldMs = 80, [int]$SettleMs = 120, [int]$AfterMs = 0)
    Assert-Foreground | Out-Null
    Move-MouseTo -X $X -Y $Y -SettleMs $SettleMs
    Assert-Foreground | Out-Null
    # refresh cursor position in case the window moved during the settle delay
    $pt = ConvertTo-ScreenPoint $X $Y
    [Sr4Sweep]::SetCursorPos($pt[0], $pt[1]) | Out-Null
    Start-Sleep -Milliseconds 40
    $right = ($Button -eq 'Right'); $mid = ($Button -eq 'Middle')
    [Sr4Sweep]::MouseBtn($true, $right, $mid)
    Start-Sleep -Milliseconds $HoldMs
    [Sr4Sweep]::MouseBtn($false, $right, $mid)
    if ($AfterMs -gt 0) { Start-Sleep -Milliseconds $AfterMs }
}

function Right-Click-Mouse {
    param([Parameter(Mandatory=$true)][int]$X, [Parameter(Mandatory=$true)][int]$Y, [int]$HoldMs = 80, [int]$SettleMs = 120, [int]$AfterMs = 0)
    Click-Mouse -X $X -Y $Y -Button Right -HoldMs $HoldMs -SettleMs $SettleMs -AfterMs $AfterMs
}

function Drag-Mouse {
    param([Parameter(Mandatory=$true)][int]$X1, [Parameter(Mandatory=$true)][int]$Y1,
          [Parameter(Mandatory=$true)][int]$X2, [Parameter(Mandatory=$true)][int]$Y2,
          [ValidateSet('Left','Right')][string]$Button = 'Left',
          [int]$Steps = 10, [int]$StepMs = 30, [int]$HoldBeforeMs = 120, [int]$HoldAfterMs = 120, [int]$AfterMs = 0)
    Assert-Foreground | Out-Null
    Move-MouseTo -X $X1 -Y $Y1 -SettleMs 150
    Assert-Foreground | Out-Null
    $p1 = ConvertTo-ScreenPoint $X1 $Y1
    $p2 = ConvertTo-ScreenPoint $X2 $Y2
    $right = ($Button -eq 'Right')
    [Sr4Sweep]::MouseBtn($true, $right, $false)
    try {
        Start-Sleep -Milliseconds $HoldBeforeMs
        [Sr4Sweep]::MouseGlide($p1[0], $p1[1], $p2[0], $p2[1], $Steps, $StepMs)
        Start-Sleep -Milliseconds $HoldAfterMs
    } finally {
        [Sr4Sweep]::MouseBtn($false, $right, $false)
    }
    if ($AfterMs -gt 0) { Start-Sleep -Milliseconds $AfterMs }
}

function Scroll-Mouse {
    param([Parameter(Mandatory=$true)][int]$Delta, [int]$AfterMs = 100, [int]$X = -1, [int]$Y = -1)
    Assert-Foreground | Out-Null
    if ($X -ge 0 -and $Y -ge 0) { Move-MouseTo -X $X -Y $Y -SettleMs 80 }
    Assert-Foreground | Out-Null
    [Sr4Sweep]::MouseWheel($Delta)
    if ($AfterMs -gt 0) { Start-Sleep -Milliseconds $AfterMs }
}

# ---------------------------------------------------------------- capture / manifest
function Get-BitmapBytes {
    # Lock a 32bppArgb bitmap and copy the pixels into a managed byte[] (top-down BGRA)
    param([Parameter(Mandatory=$true)][System.Drawing.Bitmap]$Bitmap)
    $rect = New-Object System.Drawing.Rectangle(0, 0, $Bitmap.Width, $Bitmap.Height)
    $data = $Bitmap.LockBits($rect, [System.Drawing.Imaging.ImageLockMode]::ReadOnly, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    try {
        if ($data.Stride -lt ($Bitmap.Width * 4)) { throw "Unexpected bitmap stride $($data.Stride) for width $($Bitmap.Width)" }
        $len = $data.Stride * $Bitmap.Height
        $buf = New-Object byte[] $len
        [System.Runtime.InteropServices.Marshal]::Copy($data.Scan0, $buf, 0, $len)
        return @{ Bytes = $buf; Stride = $data.Stride; Width = $Bitmap.Width; Height = $Bitmap.Height }
    } finally { $Bitmap.UnlockBits($data) }
}

function Get-BitmapStats {
    param([Parameter(Mandatory=$true)][System.Drawing.Bitmap]$Bitmap, [double]$BlankLuma = 6.0, [double]$BlankStd = 2.0)
    $b = Get-BitmapBytes -Bitmap $Bitmap
    $mean = [Sr4SweepImg]::LumaMean($b.Bytes, $b.Width, $b.Height, $b.Stride, 8)
    $std = [Sr4SweepImg]::LumaStd($b.Bytes, $b.Width, $b.Height, $b.Stride, 8)
    $blank = [Sr4SweepImg]::IsMostlyBlank($b.Bytes, $b.Width, $b.Height, $b.Stride, 8, $BlankLuma, $BlankStd)
    return [pscustomobject]@{ Mean = $mean; Std = $std; Blank = $blank }
}

function Get-DesktopBitmap {
    # Desktop BitBlt crop of a screen rectangle (physical pixels; process is DPI-aware)
    param([Parameter(Mandatory=$true)][int]$X, [Parameter(Mandatory=$true)][int]$Y, [Parameter(Mandatory=$true)][int]$W, [Parameter(Mandatory=$true)][int]$H)
    $bmp = New-Object System.Drawing.Bitmap($W, $H, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $gr = [System.Drawing.Graphics]::FromImage($bmp)
    try {
        $gr.CopyFromScreen($X, $Y, 0, 0, (New-Object System.Drawing.Size($W, $H)), [System.Drawing.CopyPixelOperation]::SourceCopy)
    } finally { $gr.Dispose() }
    return $bmp
}

function Get-WindowBitmap {
    # Capture the game window with PrintWindow(PW_RENDERFULLCONTENT).  If the result is
    # blank/near-black and the game window is the foreground window, fall back to a desktop
    # BitBlt crop (CopyFromScreen) of the window rect.
    param([switch]$ClientOnly, [switch]$NoFallback, [double]$BlankLuma = 6.0, [double]$BlankStd = 2.0)
    $g = Get-SweepGame
    if (-not $g) { throw 'NO_GAME' }
    $w = $g.WinW; $h = $g.WinH
    if ($w -le 0 -or $h -le 0) { throw "Bad window size ${w}x${h}" }
    $bmp = New-Object System.Drawing.Bitmap($w, $h, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $gr = [System.Drawing.Graphics]::FromImage($bmp)
    $ok = $false
    $hdc = $gr.GetHdc()
    try { $ok = [Sr4Sweep]::PrintWindow($g.Hwnd, $hdc, 2) }
    finally { $gr.ReleaseHdc($hdc); $gr.Dispose() }
    $stats = Get-BitmapStats -Bitmap $bmp -BlankLuma $BlankLuma -BlankStd $BlankStd
    $mode = 'printwindow'; $fallback = $false; $blank = $false
    if ($stats.Blank) {
        $fg = [Sr4Sweep]::GetForegroundWindow()
        $canFallback = (-not $NoFallback) -and ($fg -eq $g.Hwnd) -and (-not [Sr4Sweep]::IsIconic($g.Hwnd))
        if ($canFallback) {
            try {
                $fb = Get-DesktopBitmap -X $g.WinL -Y $g.WinT -W $w -H $h
                $fbStats = Get-BitmapStats -Bitmap $fb -BlankLuma $BlankLuma -BlankStd $BlankStd
                if (-not $fbStats.Blank) {
                    $bmp.Dispose(); $bmp = $fb; $stats = $fbStats; $mode = 'bitblt'; $fallback = $true
                } else { $fb.Dispose(); $blank = $true }
            } catch { $blank = $true }
        } else { $blank = $true }
    }
    if ($ClientOnly) {
        $cw = $g.ClientW; $ch = $g.ClientH
        $ox = [Math]::Max(0, [Math]::Min($bmp.Width - 1, $g.ClientOffX))
        $oy = [Math]::Max(0, [Math]::Min($bmp.Height - 1, $g.ClientOffY))
        if ($ox + $cw -gt $bmp.Width) { $cw = $bmp.Width - $ox }
        if ($oy + $ch -gt $bmp.Height) { $ch = $bmp.Height - $oy }
        if ($cw -lt 1) { $cw = 1 }; if ($ch -lt 1) { $ch = 1 }
        $crop = New-Object System.Drawing.Bitmap($cw, $ch, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
        $cg = [System.Drawing.Graphics]::FromImage($crop)
        try {
            $cg.DrawImage($bmp, (New-Object System.Drawing.Rectangle(0, 0, $cw, $ch)), (New-Object System.Drawing.Rectangle($ox, $oy, $cw, $ch)), [System.Drawing.GraphicsUnit]::Pixel)
        } finally { $cg.Dispose() }
        $bmp.Dispose(); $bmp = $crop
    }
    return [pscustomobject]@{
        Bitmap = $bmp; Ok = $ok; Mode = $mode; Fallback = $fallback; Blank = $blank
        Game = $g; MeanLuma = [math]::Round($stats.Mean, 1); StdLuma = [math]::Round($stats.Std, 1)
    }
}

function Save-SweepShotBitmap {
    # Save a capture produced by Get-WindowBitmap as NNN_name.png, slice the log, write manifest.
    param([Parameter(Mandatory=$true)]$Capture, [Parameter(Mandatory=$true)][string]$Name, [switch]$NoLog)
    $g = $Capture.Game
    $script:SweepShotIndex++
    $idx = $script:SweepShotIndex
    $safe = ($Name -replace '[^A-Za-z0-9_\-]+', '_')
    $file = Join-Path $script:SweepShotDir ("{0:D3}_{1}.png" -f $idx, $safe)
    $Capture.Bitmap.Save($file, [System.Drawing.Imaging.ImageFormat]::Png)
    $logInfo = @{ lines = 0; file = '' }
    if (-not $NoLog) { $logInfo = Save-LogSlice -Name ("{0:D3}_{1}" -f $idx, $safe) -Quiet }
    $action = 'shot'
    if ($Capture.Fallback) { $action = 'shot:fallback'; $script:SweepFallbackShots++ }
    if ($Capture.Blank) {
        $action = 'shot:blank'; $script:SweepBlankShots++
        Write-Warning ("BLANK frame captured for {0} (pid {1}, mean luma {2})" -f $Name, $g.Pid, $Capture.MeanLuma)
    } elseif (-not $Capture.Ok -and -not $Capture.Fallback) {
        Write-Warning "PrintWindow returned false for $Name"
    }
    $line = "{0}`t{1}`t{2}`t{3}`t{4}`t{5}`t{6}" -f $idx, (Get-Date -Format 'HH:mm:ss.fff'), $g.Pid, (Split-Path $file -Leaf), $action, $logInfo.lines, $logInfo.file
    Add-Content -Path $script:SweepManifest -Value $line -Encoding utf8
    $Capture.Bitmap.Dispose()
    return $file
}

function Shot {
    param([Parameter(Mandatory=$true)][string]$Name, [int]$SettleMs = 250, [switch]$ClientOnly, [switch]$NoLog, [switch]$NoFallback)
    if ($SettleMs -gt 0) { Start-Sleep -Milliseconds $SettleMs }
    $cap = Get-WindowBitmap -ClientOnly:$ClientOnly -NoFallback:$NoFallback
    return (Save-SweepShotBitmap -Capture $cap -Name $Name -NoLog:$NoLog)
}

function Wait-StableShot {
    # Capture frames ~IntervalMs apart until two consecutive frames differ by less than
    # ThresholdPercent, then save the final frame as the named Shot (animations/fades).
    param([Parameter(Mandatory=$true)][string]$Name, [int]$IntervalMs = 150, [int]$MaxWaitMs = 3000,
          [double]$ThresholdPercent = 0.4, [int]$Step = 4, [int]$PixelThreshold = 24,
          [int]$SettleMs = 0, [switch]$ClientOnly, [switch]$NoLog)
    if ($SettleMs -gt 0) { Start-Sleep -Milliseconds $SettleMs }
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    $prev = Get-WindowBitmap -ClientOnly:$ClientOnly
    $prevBytes = Get-BitmapBytes -Bitmap $prev.Bitmap
    $diff = 100.0; $stable = $false; $frames = 1
    while ($sw.ElapsedMilliseconds -lt $MaxWaitMs) {
        Start-Sleep -Milliseconds $IntervalMs
        $cur = Get-WindowBitmap -ClientOnly:$ClientOnly
        $curBytes = Get-BitmapBytes -Bitmap $cur.Bitmap
        $diff = [Sr4SweepImg]::DiffPercent($prevBytes.Bytes, $prevBytes.Stride, $curBytes.Bytes, $curBytes.Stride, $prevBytes.Width, $prevBytes.Height, $Step, $PixelThreshold)
        $prev.Bitmap.Dispose(); $prev = $cur; $prevBytes = $curBytes; $frames++
        if ($diff -lt $ThresholdPercent) { $stable = $true; break }
    }
    $script:SweepLastStableDiff = [math]::Round($diff, 3)
    $script:SweepLastStableOk = $stable
    $path = Save-SweepShotBitmap -Capture $prev -Name $Name -NoLog:$NoLog
    "stable-shot '$Name': stable=$stable diff=$([math]::Round($diff, 3))% frames=$frames"
    return $path
}

function Get-ImageDiff {
    # Percentage of sampled pixels that differ (max RGB channel delta > PixelThreshold)
    # between two PNG files; returns 100.0 when the image sizes differ.
    param([Parameter(Mandatory=$true)][string]$PathA, [Parameter(Mandatory=$true)][string]$PathB, [int]$Step = 4, [int]$PixelThreshold = 24)
    if (-not (Test-Path $PathA)) { throw "Image not found: $PathA" }
    if (-not (Test-Path $PathB)) { throw "Image not found: $PathB" }
    $a = [System.Drawing.Bitmap]::FromFile((Resolve-Path $PathA).Path)
    $b = [System.Drawing.Bitmap]::FromFile((Resolve-Path $PathB).Path)
    try {
        if ($a.Width -ne $b.Width -or $a.Height -ne $b.Height) { return 100.0 }
        $ba = Get-BitmapBytes -Bitmap $a
        $bb = Get-BitmapBytes -Bitmap $b
        return [Sr4SweepImg]::DiffPercent($ba.Bytes, $ba.Stride, $bb.Bytes, $bb.Stride, $ba.Width, $ba.Height, $Step, $PixelThreshold)
    } finally { $a.Dispose(); $b.Dispose() }
}

function Compare-Shot {
    # Returns @{ DiffPercent; Changed; PathA; PathB }; Changed is true when the diff is >= MinPercent.
    param([Parameter(Mandatory=$true)][string]$PathA, [Parameter(Mandatory=$true)][string]$PathB,
          [double]$MinPercent = 0.5, [int]$Step = 4, [int]$PixelThreshold = 24)
    $d = [math]::Round((Get-ImageDiff -PathA $PathA -PathB $PathB -Step $Step -PixelThreshold $PixelThreshold), 3)
    return [pscustomobject]@{ DiffPercent = $d; Changed = ($d -ge $MinPercent); PathA = $PathA; PathB = $PathB; MinPercent = $MinPercent }
}

function Test-DialogShot {
    # True when the saved PNG shows the native confirmation/message dialog.  The native
    # dialog frame is drawn at a fixed position: purple border columns x=419..423 and
    # 874..878 running the full dialog height (y~303..478 for 1-3 option dialogs) on the
    # 1298x767 window / 1280x720 client.  Unlike a full-frame diff this is robust to the
    # animated main-menu background (which alone can differ by several percent between
    # two frames).  Used to tell a real dialog from background motion.
    param([Parameter(Mandatory=$true)][string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) { return $false }
    $bmp = [System.Drawing.Bitmap]::FromFile((Resolve-Path -LiteralPath $Path).Path)
    try {
        if ($bmp.Width -lt 900 -or $bmp.Height -lt 500) { return $false }
        $xs = @(420, 421, 422, 875, 876, 877)
        $ys = @(350, 380, 410, 450, 465)
        $hit = 0; $tot = 0
        foreach ($x in $xs) {
            foreach ($y in $ys) {
                $c = $bmp.GetPixel($x, $y)
                $tot++
                if ($c.R -ge 130 -and $c.R -le 165 -and $c.G -le 15 -and $c.B -ge 180 -and $c.B -le 215) { $hit++ }
            }
        }
        return ($hit -ge ($tot - 2))
    } finally { $bmp.Dispose() }
}

function Note {
    # add a free-form note line to the manifest (between shots)
    param([Parameter(Mandatory=$true)][string]$Text)
    $g = Get-SweepGame
    $gp = if ($g) { $g.Pid } else { 0 }
    $line = "{0}`t{1}`t{2}`t{3}`t{4}`t{5}`t{6}" -f $script:SweepShotIndex, (Get-Date -Format 'HH:mm:ss.fff'), $gp, '-', ("note: " + ($Text -replace "[\r\n\t]+", ' ')), 0, ''
    Add-Content -Path $script:SweepManifest -Value $line -Encoding utf8
}

function Step {
    # logs a "sweep:" navigation step line into manifest.tsv between shots
    # (make_index.py renders it as a bullet, not as a screenshot)
    param([Parameter(Mandatory=$true)][string]$Text)
    $g = Get-SweepGame
    $gp = if ($g) { $g.Pid } else { 0 }
    $safe = ($Text -replace "[\r\n\t]+", ' ')
    $line = "{0}`t{1}`t{2}`t{3}`t{4}`t{5}`t{6}" -f $script:SweepShotIndex, (Get-Date -Format 'HH:mm:ss.fff'), $gp, '-', ("sweep: " + $safe), 0, ''
    Add-Content -Path $script:SweepManifest -Value $line -Encoding utf8
    "step: $Text"
}

# ---------------------------------------------------------------- assertions
function Add-SweepAssertion {
    param([Parameter(Mandatory=$true)][string]$Result, [Parameter(Mandatory=$true)][string]$Message)
    $g = Get-SweepGame
    $gp = if ($g) { $g.Pid } else { 0 }
    $entry = [pscustomobject]@{ time = (Get-Date -Format 'HH:mm:ss.fff'); result = $Result; message = $Message; shotIndex = $script:SweepShotIndex }
    [void]$script:SweepAssertions.Add($entry)
    $safe = ($Message -replace "[\r\n\t]+", ' ')
    $line = "{0}`t{1}`t{2}`t{3}`t{4}`t{5}`t{6}" -f $script:SweepShotIndex, $entry.time, $gp, '-', ("assert: {0} {1}" -f $Result, $safe), 0, ''
    Add-Content -Path $script:SweepManifest -Value $line -Encoding utf8
}

function Assert-True {
    param([Parameter(Mandatory=$true)][bool]$Condition, [Parameter(Mandatory=$true)][string]$Message)
    if ($Condition) {
        Add-SweepAssertion -Result 'PASS' -Message $Message
        "ASSERT OK: $Message"
        return $true
    }
    Add-SweepAssertion -Result 'FAIL' -Message $Message
    throw "ASSERT FAILED: $Message"
}

function Try-Assert {
    # Non-throwing assertion: logs PASS/FAIL and returns $true/$false (run_sweep still exits nonzero on FAIL)
    param([Parameter(Mandatory=$true)][bool]$Condition, [Parameter(Mandatory=$true)][string]$Message, [switch]$Quiet)
    if ($Condition) {
        Add-SweepAssertion -Result 'PASS' -Message $Message
        if (-not $Quiet) { "ASSERT PASS: $Message" }
        return $true
    }
    Add-SweepAssertion -Result 'FAIL' -Message $Message
    if (-not $Quiet) { "ASSERT FAIL: $Message" }
    return $false
}

function Skip-Step {
    param([Parameter(Mandatory=$true)][string]$Message)
    Add-SweepAssertion -Result 'SKIP' -Message $Message
    "ASSERT SKIP: $Message"
}

# ---------------------------------------------------------------- log slices
function Get-LogCursor {
    if (-not (Test-Path $script:SweepLogPath)) { return 0 }
    return (Get-Item $script:SweepLogPath).Length
}

function Read-LogText {
    param([long]$Start = 0, [long]$End = -1)
    if (-not (Test-Path $script:SweepLogPath)) { return '' }
    $fs = [System.IO.File]::Open($script:SweepLogPath, 'Open', 'Read', 'ReadWrite')
    try {
        if ($End -lt 0) { $End = $fs.Length }
        if ($Start -gt $End) { $Start = 0 }
        $fs.Seek($Start, 'Begin') | Out-Null
        $len = [int]($End - $Start)
        if ($len -le 0) { return '' }
        $buf = New-Object byte[] $len
        $read = 0
        while ($read -lt $len) {
            $n = $fs.Read($buf, $read, $len - $read)
            if ($n -le 0) { break }
            $read += $n
        }
        return [System.Text.Encoding]::UTF8.GetString($buf, 0, $read)
    } finally { $fs.Close() }
}

function Get-CurrentPid {
    if ($script:SweepPid -gt 0) { return $script:SweepPid }
    $g = Get-SweepGame
    if ($g) { return $g.Pid }
    return 0
}

function Select-LogLines {
    # filter raw log text to lines of the current pid, minus eos + unicode/spam lines
    param([string]$Text, [int]$GamePid = 0, [string]$Filter = '', [string]$Exclude = ' eos |unicode: (hook#|quad#|frame events|overlay drawn|width cal)|ui: load ')
    if ($GamePid -le 0) { $GamePid = Get-CurrentPid }
    $out = New-Object System.Collections.Generic.List[string]
    if (-not $Text) { return ,$out }
    foreach ($raw in ($Text -split "`n")) {
        $l = $raw.TrimEnd([char]13)
        if (-not $l) { continue }
        if ($GamePid -gt 0 -and $l -notmatch ("\[" + $GamePid + ":")) { continue }
        if ($Exclude -and $l -match $Exclude) { continue }
        if ($Filter -and $l -notmatch $Filter) { continue }
        $out.Add($l)
    }
    return ,$out
}

function Save-LogSlice {
    # Saves lines produced since the previous Shot/Mark (current pid) to logs\<Name>.txt
    param([Parameter(Mandatory=$true)][string]$Name, [string]$Filter = '', [string]$Exclude = ' eos |unicode: (hook#|quad#|frame events|overlay drawn|width cal)|ui: load ', [switch]$Quiet, [switch]$KeepCursor)
    $end = Get-LogCursor
    $start = $script:SweepMarkLogPos
    if ($start -gt $end) { $start = 0 }
    $txt = Read-LogText -Start $start -End $end
    $lines = Select-LogLines -Text $txt -Filter $Filter -Exclude $Exclude
    $safe = ($Name -replace '[^A-Za-z0-9_\-]+', '_')
    $file = Join-Path $script:SweepLogDir ($safe + '.log.txt')
    if ($lines.Count -gt 0) { Set-Content -Path $file -Value $lines -Encoding utf8 }
    if (-not $KeepCursor) { $script:SweepMarkLogPos = $end }
    if (-not $Quiet) {
        "log slice '$Name': $($lines.Count) lines -> $file"
        $lines | Select-Object -Last 12 | ForEach-Object { $_.Substring(0, [Math]::Min(170, $_.Length)) }
    }
    return @{ lines = $lines.Count; file = $file; list = $lines }
}

function Mark-Log {
    param([string]$Name = 'mark')
    return (Save-LogSlice -Name $Name -Quiet)
}

function Wait-Log {
    # Wait until the current pid's log (since -StartPos) matches -Pattern; returns matching lines.
    param([Parameter(Mandatory=$true)][string]$Pattern, [int]$TimeoutSec = 60, [long]$StartPos = -1, [int]$PollMs = 300)
    if ($StartPos -lt 0) { $StartPos = $script:SweepMarkLogPos }
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    do {
        $txt = Read-LogText -Start $StartPos
        $lines = Select-LogLines -Text $txt -Filter $Pattern
        if ($lines.Count -gt 0) { return ,$lines }
        Start-Sleep -Milliseconds $PollMs
    } while ($sw.Elapsed.TotalSeconds -lt $TimeoutSec)
    return $null
}

function Count-LogSinceMark {
    param([Parameter(Mandatory=$true)][string]$Pattern, [string]$Exclude = ' eos |unicode: (hook#|quad#|frame events|overlay drawn|width cal)|ui: load ')
    $end = Get-LogCursor
    $txt = Read-LogText -Start $script:SweepMarkLogPos -End $end
    $lines = Select-LogLines -Text $txt -Filter $Pattern -Exclude $Exclude
    return $lines.Count
}

function Count-LogInRange {
    # Count log lines of the current pid matching -Pattern between two absolute log byte
    # positions.  Unlike Count-LogSinceMark (which is relative to the last Shot/Mark), this
    # spans several Shots: take $pos = Get-LogCursor before the sequence, pass it as -Start.
    param([Parameter(Mandatory=$true)][string]$Pattern, [Parameter(Mandatory=$true)][long]$Start, [long]$End = -1,
          [string]$Exclude = ' eos |unicode: (hook#|quad#|frame events|overlay drawn|width cal)|ui: load ')
    if ($End -lt 0) { $End = Get-LogCursor }
    if ($End -le $Start) { return 0 }
    $txt = Read-LogText -Start $Start -End $End
    $lines = Select-LogLines -Text $txt -Filter $Pattern -Exclude $Exclude
    return $lines.Count
}

function Get-LogLinesInRange {
    # Return the matching filtered log lines of the current pid between two byte positions.
    param([Parameter(Mandatory=$true)][string]$Pattern, [Parameter(Mandatory=$true)][long]$Start, [long]$End = -1,
          [string]$Exclude = ' eos |unicode: (hook#|quad#|frame events|overlay drawn|width cal)|ui: load ')
    if ($End -lt 0) { $End = Get-LogCursor }
    if ($End -le $Start) { return @() }
    $txt = Read-LogText -Start $Start -End $End
    $lines = Select-LogLines -Text $txt -Filter $Pattern -Exclude $Exclude
    return @($lines)
}

# ---------------------------------------------------------------- INI helpers
function Add-IniKeyToSection {
    # inserts "$Key=$Value" into [Section] of a List[string] (creates the section if missing)
    param([Parameter(Mandatory=$true)][System.Collections.Generic.List[string]]$Lines, [Parameter(Mandatory=$true)][string]$Section, [Parameter(Mandatory=$true)][string]$Key, [Parameter(Mandatory=$true)][string]$Value)
    $start = -1
    for ($i = 0; $i -lt $Lines.Count; $i++) {
        if ($Lines[$i] -match '^\s*\[') {
            $name = ($Lines[$i] -replace '^\s*\[', '' -replace '\].*$', '').Trim()
            if ($name -ieq $Section) { $start = $i; break }
        }
    }
    if ($start -lt 0) {
        if ($Lines.Count -gt 0 -and $Lines[$Lines.Count - 1].Trim() -ne '') { $Lines.Add('') }
        $Lines.Add("[$Section]")
        $Lines.Add("$Key=$Value")
        return
    }
    $insertAt = $Lines.Count
    for ($i = $start + 1; $i -lt $Lines.Count; $i++) {
        if ($Lines[$i] -match '^\s*\[') { $insertAt = $i; break }
    }
    while ($insertAt -gt ($start + 1) -and $Lines[$insertAt - 1].Trim() -eq '') { $insertAt-- }
    $Lines.Insert($insertAt, "$Key=$Value")
}

function Set-Sr4Ini {
    # Set-Sr4Ini -Values @{ verbose='1'; language='uk'; skip_boot='1' }
    # Existing keys are replaced in place (any section).  Missing keys are appended to the
    # section given by -Sections (default $script:SweepIniSections) or at EOF.
    param([Parameter(Mandatory=$true)][hashtable]$Values, [string]$Path = '', [hashtable]$Sections = $null)
    if (-not $Path) { $Path = $script:SweepIniPath }
    if (-not $Sections) { $Sections = $script:SweepIniSections }
    $lines = @()
    if (Test-Path $Path) { $lines = @(Get-Content -Path $Path) }
    $seen = @{}
    for ($i = 0; $i -lt $lines.Count; $i++) {
        foreach ($k in $Values.Keys) {
            if ($lines[$i] -match ("^\s*" + [regex]::Escape($k) + "\s*=")) {
                $lines[$i] = "$k=$($Values[$k])"
                $seen[$k] = $true
            }
        }
    }
    $missing = @($Values.Keys | Where-Object { -not $seen.ContainsKey($_) } | Sort-Object)
    if ($missing.Count -gt 0) {
        $list = New-Object System.Collections.Generic.List[string]
        foreach ($l in $lines) { $list.Add($l) }
        foreach ($k in $missing) {
            $sec = $null
            if ($Sections -and $Sections.ContainsKey($k)) { $sec = [string]$Sections[$k] }
            if ($sec) { Add-IniKeyToSection -Lines $list -Section $sec -Key $k -Value ([string]$Values[$k]) }
            else { $list.Add("$k=$($Values[$k])") }
        }
        Set-Content -Path $Path -Value $list.ToArray() -Encoding ascii
    } else {
        Set-Content -Path $Path -Value $lines -Encoding ascii
    }
}

function Get-Sr4Ini {
    param([string]$Path = '')
    if (-not $Path) { $Path = $script:SweepIniPath }
    $h = [ordered]@{}
    if (Test-Path $Path) {
        foreach ($l in Get-Content -Path $Path) {
            if ($l -match '^\s*([^#;=\s][^=]*?)\s*=\s*(.*)$') { $h[$Matches[1].Trim()] = $Matches[2].Trim() }
        }
    }
    return $h
}

function Get-StringSha256 {
    param([string]$Text)
    if ($null -eq $Text) { $Text = '' }
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        $bytes = [System.Text.Encoding]::UTF8.GetBytes($Text)
        return ([BitConverter]::ToString($sha.ComputeHash($bytes)) -replace '-', '').ToLowerInvariant()
    } finally { $sha.Dispose() }
}

function Get-IniSnapshot {
    param([string]$Path = '')
    if (-not $Path) { $Path = $script:SweepIniPath }
    $text = ''
    if (Test-Path $Path) { $text = [System.IO.File]::ReadAllText($Path) }
    return [pscustomobject]@{ Path = $Path; Values = (Get-Sr4Ini -Path $Path); Text = $text; Sha256 = (Get-StringSha256 $text) }
}

function Compare-Sr4Ini {
    # returns a string[] of "key: 'old' -> 'new'" differences vs a Get-IniSnapshot result
    param([Parameter(Mandatory=$true)]$Snapshot, [string[]]$IgnoreKeys = @(), [string]$Path = '')
    $cur = Get-Sr4Ini -Path $Path
    $diffs = New-Object System.Collections.Generic.List[string]
    $keys = @()
    foreach ($k in @($Snapshot.Values.Keys)) { $keys += $k }
    foreach ($k in @($cur.Keys)) { if ($keys -notcontains $k) { $keys += $k } }
    foreach ($k in $keys) {
        if ($IgnoreKeys -contains $k) { continue }
        $a = if ($Snapshot.Values.Contains($k)) { [string]$Snapshot.Values[$k] } else { '<absent>' }
        $b = if ($cur.Contains($k)) { [string]$cur[$k] } else { '<absent>' }
        if ($a -ne $b) { $diffs.Add("$k`: '$a' -> '$b'") }
    }
    return $diffs.ToArray()
}

function Assert-IniUnchanged {
    param([Parameter(Mandatory=$true)]$Snapshot, [string[]]$IgnoreKeys = @(), [Parameter(Mandatory=$true)][string]$Message, [switch]$Soft)
    $d = @(Compare-Sr4Ini -Snapshot $Snapshot -IgnoreKeys $IgnoreKeys)
    $ok = ($d.Count -eq 0)
    $detail = if ($ok) { $Message } else { "$Message [diffs: $($d -join '; ')]" }
    if ($Soft) { return (Try-Assert -Condition $ok -Message $detail) }
    return (Assert-True -Condition $ok -Message $detail)
}

function Backup-Sr4Ini {
    param([Parameter(Mandatory=$true)][string]$To, [string]$Path = '')
    if (-not $Path) { $Path = $script:SweepIniPath }
    if (Test-Path $Path) { Copy-Item -Path $Path -Destination $To -Force; "ini backup -> $To" }
}

function Restore-Sr4Ini {
    param([Parameter(Mandatory=$true)][string]$From, [string]$Path = '')
    if (-not $Path) { $Path = $script:SweepIniPath }
    if (-not (Test-Path $From)) { throw "INI backup not found: $From" }
    $running = @(Get-Process sr_hv -ErrorAction SilentlyContinue)
    if ($running.Count -gt 0) { throw "REFUSING to restore sr4fix.ini: sr_hv is running (pid $($running[0].Id))" }
    Copy-Item -Path $From -Destination $Path -Force
    "ini restored <- $From"
}

function Set-SweepProfile {
    # Set-SweepProfile -Name uk|en|fr|auto [-VerboseLog 1]
    # Backs up sr4fix.ini once per sweep run / suite root to <root>\sr4fix.ini.original.bak and
    # writes the cold-boot profile keys from $script:SweepBootIni.  Refuses while sr_hv runs.
    param([Parameter(Mandatory=$true)][ValidateSet('uk','en','us','fr','auto')][string]$Name, [int]$VerboseLog = 1, [string]$BackupRoot = '', [switch]$ForceBackup)
    $key = $Name.ToLowerInvariant()
    if ($key -eq 'us') { $key = 'en' }
    $running = @(Get-Process sr_hv -ErrorAction SilentlyContinue)
    if ($running.Count -gt 0) {
        throw "REFUSING to write sweep profile '$key': sr_hv is running (pid $($running[0].Id)). Close the game first."
    }
    $vals = @{}
    foreach ($k in $script:SweepBootIni[$key].Keys) { $vals[$k] = [string]$script:SweepBootIni[$key][$k] }
    $vals['verbose'] = [string]$VerboseLog
    $root = $BackupRoot
    if (-not $root) { if ($script:SweepSuiteRoot) { $root = $script:SweepSuiteRoot } else { $root = $script:SweepOutDir } }
    if (-not (Test-Path $root)) { New-Item -ItemType Directory -Force -Path $root | Out-Null }
    $bak = Join-Path $root 'sr4fix.ini.original.bak'
    if ((-not $script:SweepIniBackupDone) -or $ForceBackup) {
        if ((Test-Path $script:SweepIniPath) -and ((-not (Test-Path $bak)) -or $ForceBackup)) {
            Copy-Item -Path $script:SweepIniPath -Destination $bak -Force
            "ini original backup -> $bak"
        } elseif (Test-Path $bak) {
            "ini original backup already exists (kept) -> $bak"
        }
        $script:SweepIniBackupDone = $true
        $script:SweepIniBackupPath = $bak
    }
    $before = Get-Sr4Ini
    Set-Sr4Ini -Values $vals
    $after = Get-Sr4Ini
    $script:SweepProfileName = $key
    $script:SweepProfileValues = $vals
    $script:SweepProfileResult = [pscustomobject]@{ Name = $key; Values = $vals; Before = $before; After = $after; Backup = $bak }
    "SWEEP PROFILE '$key' -> " + (($vals.GetEnumerator() | Sort-Object Name | ForEach-Object { "$($_.Key)=$($_.Value)" }) -join ' ')
}

# ---------------------------------------------------------------- game launch / close
function Start-SweepGame {
    # Launch sr_hv.exe and wait for its window + log marker.  Refuses to start when another
    # sr_hv.exe is running unless -Force is passed (explicit opt-in to replace it).
    param([int]$BootWaitMs = 0, [string]$WaitPattern = 'patched Lua source active: main_menu_common', [int]$TimeoutSec = 90, [switch]$NoFocus, [switch]$Force)
    $exe = Join-Path $script:SweepGameDir 'sr_hv.exe'
    if (-not (Test-Path $exe)) { throw "Game exe not found: $exe" }
    $existing = @(Get-Process sr_hv -ErrorAction SilentlyContinue)
    if ($existing.Count -gt 0) {
        if (-not $Force) {
            throw "sr_hv already running (pid $($existing[0].Id)); refusing to start another. Close it first (or pass -Force to explicitly replace it)."
        }
        foreach ($ep in $existing) {
            try { Stop-Process -Id $ep.Id -Force -ErrorAction Stop; "Start-SweepGame -Force: stopped existing sr_hv pid $($ep.Id)" }
            catch { throw "Could not stop existing sr_hv pid $($ep.Id): $($_.Exception.Message)" }
        }
        Start-Sleep -Milliseconds 1500
        if (@(Get-Process sr_hv -ErrorAction SilentlyContinue).Count -gt 0) { throw 'Existing sr_hv still running after -Force stop' }
    }
    $script:SweepPid = 0
    $startPos = Get-LogCursor
    $p = Start-Process -FilePath $exe -WorkingDirectory $script:SweepGameDir -PassThru
    $script:SweepPid = $p.Id
    $script:SweepOwnedPid = $p.Id
    $script:SweepGameProcess = $p
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    $hwnd = [IntPtr]::Zero
    while ($sw.Elapsed.TotalSeconds -lt $TimeoutSec) {
        Start-Sleep -Milliseconds 500
        if ($p.HasExited) { throw "Game exited during startup (exit code $($p.ExitCode))" }
        $g = Get-SweepGame
        if ($g -and $g.Hwnd -ne [IntPtr]::Zero) { $hwnd = $g.Hwnd; break }
    }
    if ($hwnd -eq [IntPtr]::Zero) { throw "Game window did not appear within $TimeoutSec s (pid $($p.Id))" }
    $lines = $null
    if ($WaitPattern) {
        $lines = Wait-Log -Pattern $WaitPattern -TimeoutSec $TimeoutSec -StartPos $startPos
        if (-not $lines) { Write-Warning "WaitPattern '$WaitPattern' not seen within $TimeoutSec s" }
    }
    if ($BootWaitMs -gt 0) { Start-Sleep -Milliseconds $BootWaitMs }
    if (-not $NoFocus) { Focus-Game }
    $script:SweepMarkLogPos = Get-LogCursor
    return [pscustomobject]@{ Pid = $p.Id; Hwnd = $hwnd; WaitedLog = ($null -ne $lines) }
}

function Close-SweepGame {
    # Close the sweep-launched game: graceful Alt+F4 first, then kill after WaitSec.
    # Ownership tracking: only a process that THIS sweep process launched via Start-SweepGame
    # is closed automatically.  An externally started session (the user's game) is never
    # touched unless -Force is passed explicitly (then it is killed directly, no Alt+F4).
    param([int]$WaitSec = 12, [switch]$Force)
    $g = Get-SweepGame
    if (-not $g) { $script:SweepOwnedPid = 0; $script:SweepPid = 0; return 'NO_GAME' }
    $owned = ($script:SweepOwnedPid -gt 0 -and $g.Pid -eq $script:SweepOwnedPid)
    if (-not $owned -and -not $Force) {
        throw "Close-SweepGame: sr_hv pid $($g.Pid) was not started by this sweep; refusing to close it (pass -Force explicitly to override)."
    }
    if ($Force -and -not $owned) {
        Stop-Process -Id $g.Pid -Force -ErrorAction Stop
        Start-Sleep -Milliseconds 1500
        $script:SweepPid = 0; $script:SweepOwnedPid = 0
        if (Get-SweepGame) { return 'STILL_RUNNING' }
        return 'KILLED'
    }
    if (-not $Force) {
        try {
            Focus-Game
            # Alt+F4 (window close request; game shows exit flow or closes)
            [Sr4Sweep]::KeyDown(0x12, 0x38, 0)
            Start-Sleep -Milliseconds 60
            [Sr4Sweep]::Key(0x73, 0x3E, 0, 70)
            [Sr4Sweep]::KeyUp(0x12, 0x38, 0)
        } catch { }
    }
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    while ($sw.Elapsed.TotalSeconds -lt $WaitSec) {
        if (-not (Get-SweepGame)) { $script:SweepPid = 0; $script:SweepOwnedPid = 0; return 'CLOSED' }
        Start-Sleep -Milliseconds 400
    }
    $g = Get-SweepGame
    if ($g) {
        Stop-Process -Id $g.Pid -Force -ErrorAction SilentlyContinue
        Start-Sleep -Milliseconds 1200
        $script:SweepPid = 0
        $script:SweepOwnedPid = 0
        if (Get-SweepGame) { return 'STILL_RUNNING' }
        return 'KILLED'
    }
    $script:SweepPid = 0
    $script:SweepOwnedPid = 0
    return 'CLOSED'
}

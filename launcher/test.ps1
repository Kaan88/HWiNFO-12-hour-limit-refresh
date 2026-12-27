# Tests the launcher against real HWiNFO, using LauncherTest.exe: it restarts HWiNFO after 40 seconds,
# or after 75 if something is fullscreen or HWiNFO itself is in front, and looks for updates after 3 seconds.
# Run elevated, with HWiNFO closed. HWiNFO opens and closes several times, and a small test window comes to the
# front. Do not click HWiNFO meanwhile. With -Screen it also tests focus and fullscreen, and takes over the
# screen for about three and a half minutes.
# HWiNFO must minimize to the tray and have Minimize Sensors on Startup off.
# With -UpdatesOnly it tests only updates. The update test makes Windows list HWiNFO as version 1.00,
# so that winget really downloads and installs the current version over itself.
param([switch]$Screen, [switch]$UpdatesOnly)
$ErrorActionPreference = 'Stop'
$out = (Resolve-Path "$PSScriptRoot\build").Path
$dir = 'C:\Program Files\HWiNFO64'; $ini = "$dir\HWiNFO64.INI"; $key = 'HKLM:\SOFTWARE\HWiNFO Launcher'
Set-Content "$out\test.log" $null
function Log($s) { Add-Content "$out\test.log" ('{0:HH:mm:ss} {1}' -f (Get-Date), $s) }
$types = @"
using System; using System.Runtime.InteropServices;
public static class U {
  public delegate bool CB(IntPtr h, IntPtr l);
  [DllImport("user32")] public static extern bool EnumWindows(CB cb, IntPtr l);
  [DllImport("user32")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint id);
  [DllImport("user32")] public static extern bool PostMessage(IntPtr h, uint m, IntPtr w, IntPtr l);
  [DllImport("user32")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32")] public static extern bool AttachThreadInput(uint a, uint b, bool on);
  [DllImport("kernel32")] public static extern uint GetCurrentThreadId();
  [DllImport("user32", CharSet=CharSet.Unicode)] static extern int GetWindowText(IntPtr h, System.Text.StringBuilder s, int n);
  [DllImport("user32")] static extern bool IsWindowVisible(IntPtr h);
  public static string Titles(uint pid) { string r = ""; EnumWindows((h, l) => { uint id; GetWindowThreadProcessId(h, out id); if (id == pid && IsWindowVisible(h)) { var s = new System.Text.StringBuilder(200); GetWindowText(h, s, 200); r += "[" + s + "] "; } return true; }, IntPtr.Zero); return r; }
  [DllImport("user32")] static extern int GetWindowLong(IntPtr h, int i);
  [DllImport("user32")] static extern void mouse_event(uint f, int x, int y, uint d, IntPtr e);
  public static IntPtr Open(uint pid) { IntPtr r = IntPtr.Zero; EnumWindows((h, l) => { uint id; GetWindowThreadProcessId(h, out id); if (id == pid && IsWindowVisible(h) && (GetWindowLong(h, -16) & 0x20000) != 0) r = h; return r == IntPtr.Zero; }, IntPtr.Zero); return r; }
  public static void Minimize(uint pid) { PostMessage(Open(pid), 0x112, new IntPtr(0xF020), IntPtr.Zero); }
  public static uint Front() { uint id; GetWindowThreadProcessId(GetForegroundWindow(), out id); return id; }
  public static void Take(IntPtr h) { uint id; uint t = GetWindowThreadProcessId(GetForegroundWindow(), out id); uint me = GetCurrentThreadId(); AttachThreadInput(me, t, true); SetForegroundWindow(h); AttachThreadInput(me, t, false); if (GetForegroundWindow() != h) { mouse_event(1, 0, 0, 0, IntPtr.Zero); SetForegroundWindow(h); } }
  public static void Close(uint pid) { EnumWindows((h, l) => { uint id; GetWindowThreadProcessId(h, out id); if (id == pid) PostMessage(h, 0x10, IntPtr.Zero, IntPtr.Zero); return true; }, IntPtr.Zero); }
}
"@
Add-Type $types
@"
param([switch]`$Full)
Add-Type @'
$types
'@
Add-Type -AssemblyName System.Windows.Forms
`$f = New-Object Windows.Forms.Form; `$f.Text = 'HWiNFO Launcher test'; `$f.Width = 420; `$f.Height = 160
`$t = New-Object Windows.Forms.Label; `$t.Dock = 'Fill'; `$t.TextAlign = 'MiddleCenter'; `$t.Text = 'HWiNFO Launcher test. This window closes by itself.'; `$f.Controls.Add(`$t)
if (`$Full) { `$f.FormBorderStyle = 'None'; `$f.WindowState = 'Maximized'; `$f.TopMost = `$true }
`$f.Add_Shown({ [U]::Take(`$f.Handle) })
[void]`$f.ShowDialog()
"@ | Set-Content "$out\testwindow.ps1" -Encoding ASCII

function Poll { try { $m = [IO.MemoryMappedFiles.MemoryMappedFile]::OpenExisting('Global\HWiNFO_SENS_SM2', 'Read'); try { $v = $m.CreateViewAccessor(0, 44, 'Read'); try { $v.ReadInt64(12) } finally { $v.Dispose() } } finally { $m.Dispose() } } catch { 0 } }
function Hw { @(Get-Process HWiNFO64 -ErrorAction SilentlyContinue) }
function WaitLive($notPid, $seconds) { # one HWiNFO, other than $notPid, with advancing readings. Its handle is kept, so StartTime still works after it closed
    $end = (Get-Date).AddSeconds($seconds); $first = 0; $script:others = @()
    while ((Get-Date) -lt $end) {
        Start-Sleep -Milliseconds 250; $h = Hw
        if ($h.Count -gt 1) { throw 'two copies of HWiNFO' }
        if ($h.Count -eq 1 -and $h[0].Id -eq $notPid) {
            $script:before = [U]::GetForegroundWindow() # what the launcher should return to
            $id = [U]::Front(); if ($id -and $id -ne $notPid) { $script:others += (Get-Process -Id $id -ErrorAction SilentlyContinue).ProcessName }
        }
        if ($h.Count -eq 0 -or $h[0].Id -eq $notPid) { $first = 0; continue }
        $t = Poll; if ($first -and $t -gt $first) { $null = $h[0].Handle; return $h[0] }; if ($t) { $first = $t }
    }
    Hw | ForEach-Object { Log "  HWiNFO $($_.Id) up $([int]((Get-Date) - $_.StartTime).TotalSeconds) s, windows: $([U]::Titles($_.Id))" }
    Log "  OCCT running: $([bool](Get-Process OCCT* -ErrorAction SilentlyContinue)), poll time $(Poll)"
    throw "no live readings within $seconds s"
}
function CloseAll($launcher) {
    Hw | ForEach-Object { $null = $_.Handle; [U]::Close($_.Id); if (!$_.WaitForExit(20000)) { throw 'HWiNFO did not close' } }
    if (!$launcher.WaitForExit(8000) -or $launcher.ExitCode -ne 0) { throw 'launcher did not end with HWiNFO' }
    Start-Sleep 2; if ((Hw).Count) { throw 'HWiNFO came back after being closed' }
}
function Launch($exe = "$out\LauncherTest.exe") { $p = Start-Process $exe -PassThru; $null = $p.Handle; $p }
function Window($extra) {
    $script:win = Start-Process powershell.exe "-NoProfile -ExecutionPolicy Bypass -File `"$out\testwindow.ps1`" $extra" -NoNewWindow -PassThru; $null = $win.Handle
    for ($i = 0; $i -lt 40 -and [U]::Front() -ne $win.Id; $i++) { Start-Sleep -Milliseconds 250 }
    if ([U]::Front() -ne $win.Id) { throw 'the test window did not come to the front' }
}
function CloseWindow { if ($win -and !$win.HasExited) { $win.Kill() } }
function Entry { Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*' | Where-Object { $_.PSChildName -like 'HWiNFO*64_is1' } }
function Ready { (Get-ItemProperty $key -ErrorAction SilentlyContinue).UpdateReady -eq 1 }
function WaitReady { for ($i = 0; $i -lt 60 -and !(Ready); $i++) { Start-Sleep -Milliseconds 500 }; if (!(Ready)) { throw 'update not noticed' } }

if ((Hw).Count -or (Get-Process HWiNFOLauncher, LauncherTest -ErrorAction SilentlyContinue)) { Log 'FAIL HWiNFO or launcher already running'; exit 1 }
$backup = [IO.File]::ReadAllBytes($ini); $entry = Entry; $version = $entry.DisplayVersion; $hadKey = Test-Path $key
try {
    if (!$UpdatesOnly) {
    $l = Launch; $a = WaitLive 0 90; Log 'PASS opens HWiNFO, readings live'
    $twice = Launch; if (!$twice.WaitForExit(5000) -or $l.HasExited -or (Hw).Count -ne 1) { throw 'second click' }; Log 'PASS second click does nothing'
    Start-Sleep 10; if (Ready) { throw 'update reported although current' }; Log 'PASS no update reported when HWiNFO is current'
    Window # with HWiNFO itself in front the restart would wait for the limit
    $b = WaitLive $a.Id 60; Log 'PASS timed restart, readings live'
    if ($Screen) {
    Start-Sleep 4; $now = (Get-Process -Id ([U]::Front())).ProcessName
    if ([U]::GetForegroundWindow() -ne $before) { throw "after the restart $now is in front" }
    Log "PASS timed restart left $now in front"
    }
    [U]::Minimize($b.Id); Start-Sleep 2; if ([U]::Titles($b.Id)) { throw "not hidden: $([U]::Titles($b.Id))" }
    $h = WaitLive $b.Id 60; if ([U]::Titles($h.Id)) { throw "hidden HWiNFO came back open: $([U]::Titles($h.Id))" }
    if ((Get-Content $ini) -notcontains 'MinimalizeSensors=1') { throw 'not started with its own minimize option' }
    Log 'PASS hidden HWiNFO is restarted hidden'
    CloseAll $l; Log 'PASS closing HWiNFO ends the launcher, HWiNFO stays closed'
    if ((Get-Content $ini) -match '^MinimalizeSensors=1' -or (Get-ItemProperty $key).StartedMinimized) { throw 'minimize option left on' }; Log 'PASS minimize option turned off again'
    CloseWindow

    (Get-Content $ini) -replace '^SensorsSM=.*', 'SensorsSM=0' | Set-Content $ini -Encoding ASCII
    $off = Start-Process "$dir\HWiNFO64.EXE" -WorkingDirectory $dir -PassThru; Start-Sleep 10
    if (Poll) { throw 'readings shared although switched off' }
    $l = Launch; $d = WaitLive $off.Id 30; Log 'PASS joins HWiNFO with sharing off: turned on, restarted, readings live'
    CloseAll $l

    $on = Start-Process "$dir\HWiNFO64.EXE" -WorkingDirectory $dir -PassThru; $null = WaitLive 0 90
    $l = Launch; $c = $on
    if ($Screen) {
    for ($i = 0; $i -lt 10 -and [U]::Front() -ne $on.Id; $i++) { [U]::Take([U]::Open($on.Id)); Start-Sleep -Milliseconds 500 }
    if ([U]::Front() -ne $on.Id) { throw "HWiNFO (window $([U]::Open($on.Id))) did not come to the front, $((Get-Process -Id ([U]::Front())).ProcessName) is there" }
    $m = WaitLive $on.Id 100; $age = [int]($m.StartTime - $on.StartTime).TotalSeconds
    if ($age -lt 74 -and $others) { throw "no result, HWiNFO did not stay in front: $(($others | Select-Object -Unique) -join ', ') (restarted after $age s)" }
    if ($age -lt 74) { throw "restarted after $age s while HWiNFO was in front" }
    Log "PASS HWiNFO in front: waited, then restarted at the limit ($age s, limit 75)"
    Window '-Full'
    $c = WaitLive $m.Id 100; $age = [int]($c.StartTime - $m.StartTime).TotalSeconds
    if ($age -lt 74) { throw "restarted after $age s while something was fullscreen" }
    Log "PASS fullscreen: waited, then restarted at the limit ($age s, limit 75)"; CloseWindow
    }
    Window
    $e = WaitLive $c.Id 70; $age = [int]($e.StartTime - $c.StartTime).TotalSeconds
    if ($age -gt 60) { throw "restarted only after $age s" }; Log "PASS nothing fullscreen: restarted early ($age s, from 40)"
    CloseWindow; CloseAll $l

    $port = "$out\portable"; if (Test-Path $port) { Remove-Item $port -Recurse -Force }
    Copy-Item $dir $port -Recurse; Remove-Item "$port\*.INI"; Copy-Item "$out\LauncherTest.exe" $port
    $l = Launch "$port\LauncherTest.exe"; $f = WaitLive 0 90; if ($f.Path -ne "$port\HWiNFO64.EXE") { throw "started $($f.Path)" }; Log 'PASS portable: starts the copy beside the launcher'
    CloseAll $l
    $f = Start-Process "$port\HWiNFO64.EXE" -WorkingDirectory $port -PassThru; $null = WaitLive 0 90
    $l = Launch; Window; $g = WaitLive $f.Id 70; if ($g.Path -ne "$port\HWiNFO64.EXE") { throw "restarted $($g.Path)" }; Log 'PASS portable: joins a running copy and restarts that same copy'
    CloseWindow; CloseAll $l

    }
    Set-ItemProperty $entry.PSPath DisplayVersion '1.00'
    $l = Launch; $a = WaitLive 0 90; $began = $a.StartTime; WaitReady; Log 'PASS update noticed while HWiNFO runs'
    $b = WaitLive $a.Id 200; if ((Entry).DisplayVersion -ne $version -or (Ready)) { throw "not updated at restart: $((Entry).DisplayVersion)" }
    Log "PASS update installed at the timed restart, readings back $([int]((Get-Date) - $began).TotalSeconds) s after HWiNFO first started (restart due at 40 s, or 75 s with HWiNFO in front)"
    CloseAll $l
    Set-ItemProperty $entry.PSPath DisplayVersion '1.00'; $null = New-Item $key -Force; Set-ItemProperty $key UpdateReady 1 -Type DWord
    $t = Get-Date; $l = Launch; $a = WaitLive 0 200; if ((Entry).DisplayVersion -ne $version -or (Ready)) { throw "not updated when opened: $((Entry).DisplayVersion)" }
    Log "PASS update installed when opening HWiNFO, readings live after $([int]((Get-Date) - $t).TotalSeconds) s"
    CloseAll $l
    Set-ItemProperty $key UpdateReady 1 -Type DWord
    $t = Get-Date; $l = Launch; $a = WaitLive 0 60; Log "PASS nothing to install after all: opens normally, readings live after $([int]((Get-Date) - $t).TotalSeconds) s"
    CloseAll $l; Log 'ALL PASSED'; $ok = $true
} catch {
    Log "FAIL $_ (line $($_.InvocationInfo.ScriptLineNumber))"
    Get-Process LauncherTest -ErrorAction SilentlyContinue | Stop-Process -Force
    Hw | ForEach-Object { [U]::Close($_.Id) }; Start-Sleep 5
    if (!(Hw).Count) { [IO.File]::WriteAllBytes($ini, $backup) }
}
CloseWindow
if ((Entry).DisplayVersion -eq '1.00') { Set-ItemProperty $entry.PSPath DisplayVersion $version }
if ($hadKey) { Set-ItemProperty $key UpdateReady 0 -Type DWord } elseif (Test-Path $key) { Remove-Item $key -Recurse }
Remove-Item "$out\portable", "$out\testwindow.ps1" -Recurse -Force -ErrorAction SilentlyContinue
Log "HWiNFO listed as $((Entry).DisplayVersion). INI: $((Get-Content $ini) -join ' | ')"
exit [int](!$ok)

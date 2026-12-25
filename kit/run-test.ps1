# Frame pacing test. Started by "Run Test.bat"; see README.txt.
# Runs the scrolling test four times with different settings, asks one
# question after each, and zips the logs into frame-pacing-results.zip.

$ErrorActionPreference = 'Stop'
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
Set-Location $here
$exe  = Join-Path $here 'FramePacingTest.exe'
$rom  = Join-Path $here 'pacing_test.sfc'
$out  = Join-Path $here 'results'
$FRAMES = 1800   # 30 seconds per pass

function Say($text, $color = 'Gray') { Write-Host $text -ForegroundColor $color }
# PACING_KIT_AUTO=1: unattended run for the kit's own testing. Questions take
# their default answer and the display refresh is never changed.
$auto = [bool]$env:PACING_KIT_AUTO
function Ask($prompt, $default = '') { if ($auto) { Write-Host "$prompt -> $default"; return $default }; return Read-Host $prompt }

if (-not (Test-Path $exe)) { Say "FramePacingTest.exe is missing. Unzip the whole kit and try again." Red; Read-Host 'Press Enter to close'; exit 1 }
if (Test-Path $out) { Remove-Item -Recurse -Force $out }
New-Item -ItemType Directory $out | Out-Null

# ---- display mode helpers (Windows API) ----
Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class Disp {
  [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
  public struct DEVMODE {
    [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string dmDeviceName;
    public short dmSpecVersion, dmDriverVersion, dmSize, dmDriverExtra;
    public int dmFields, dmPositionX, dmPositionY, dmDisplayOrientation, dmDisplayFixedOutput;
    public short dmColor, dmDuplex, dmYResolution, dmTTOption, dmCollate;
    [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string dmFormName;
    public short dmLogPixels;
    public int dmBitsPerPel, dmPelsWidth, dmPelsHeight, dmDisplayFlags, dmDisplayFrequency;
    public int dmICMMethod, dmICMIntent, dmMediaType, dmDitherType, dmReserved1, dmReserved2, dmPanningWidth, dmPanningHeight;
  }
  [DllImport("user32.dll", CharSet = CharSet.Unicode)]
  public static extern bool EnumDisplaySettings(string dev, int mode, ref DEVMODE dm);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)]
  public static extern int ChangeDisplaySettings(ref DEVMODE dm, int flags);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)]
  public static extern int ChangeDisplaySettings(IntPtr dm, int flags);
  public static DEVMODE Current() {
    DEVMODE d = new DEVMODE(); d.dmSize = (short)Marshal.SizeOf(typeof(DEVMODE));
    EnumDisplaySettings(null, -1, ref d); return d;
  }
  public static int[] Rates() {
    DEVMODE cur = Current(); var list = new System.Collections.Generic.List<int>();
    DEVMODE d = new DEVMODE(); d.dmSize = (short)Marshal.SizeOf(typeof(DEVMODE));
    for (int i = 0; EnumDisplaySettings(null, i, ref d); i++)
      if (d.dmPelsWidth == cur.dmPelsWidth && d.dmPelsHeight == cur.dmPelsHeight && !list.Contains(d.dmDisplayFrequency))
        list.Add(d.dmDisplayFrequency);
    return list.ToArray();
  }
  // Switch the main display's refresh for this session only (not saved).
  public static int SetRate(int hz) {
    DEVMODE d = Current(); d.dmDisplayFrequency = hz; d.dmFields = 0x400000;
    int r = ChangeDisplaySettings(ref d, 2 /*CDS_TEST*/);
    if (r != 0) return r;
    return ChangeDisplaySettings(ref d, 0);
  }
  public static int Restore() { return ChangeDisplaySettings(IntPtr.Zero, 0); }
}
'@

$startHz = [Disp]::Current().dmDisplayFrequency
$rates = [Disp]::Rates() | Sort-Object

# ---- system info ----
$info = [ordered]@{}
$info.windows = (Get-CimInstance Win32_OperatingSystem).Caption + ' ' + (Get-CimInstance Win32_OperatingSystem).Version
$info.gpus = @(Get-CimInstance Win32_VideoController | ForEach-Object { "$($_.Name) (driver $($_.DriverVersion))" })
try {
  $info.monitors = @(Get-CimInstance -Namespace root\wmi -ClassName WmiMonitorID -ErrorAction Stop | ForEach-Object {
    $n = ($_.UserFriendlyName | Where-Object { $_ -ne 0 } | ForEach-Object { [char]$_ }) -join ''
    $m = ($_.ManufacturerName | Where-Object { $_ -ne 0 } | ForEach-Object { [char]$_ }) -join ''
    "$m $n".Trim() })
} catch { $info.monitors = @('unknown') }
try {
  $info.connections = @(Get-CimInstance -Namespace root\wmi -ClassName WmiMonitorConnectionParams -ErrorAction Stop | ForEach-Object {
    switch ($_.VideoOutputTechnology) { 4 {'HDMI'} 5 {'HDMI'} 10 {'DisplayPort'} 11 {'DisplayPort (internal)'} 16 {'DisplayPort (internal)'} -2147483648 {'internal panel'} default { "type $($_.VideoOutputTechnology)" } } })
} catch { $info.connections = @('unknown') }
$info.refresh_at_start = $startHz
$info.refresh_rates_available = $rates

Clear-Host
Say "=== Frame pacing test ===" Cyan
Say ""
Say "This takes about 3 minutes. A window will open and scroll a checkerboard"
Say "sideways four times, 30 seconds each. Just watch it; don't click on it."
Say "After each one, you'll be asked how smooth it looked."
Say ""
Say "Detected: $($info.gpus -join '; ')" DarkGray
Say "          $($info.monitors -join '; ') over $($info.connections -join '; '), running at $startHz Hz" DarkGray
Say ""
$vrr = Ask "Is your monitor FreeSync, G-Sync or 'Adaptive Sync'? (y / n / not sure)"
$info.tester_says_vrr = $vrr
Say ""
Ask "Press Enter to start" | Out-Null

# ---- lock pass needs 60/120/180/240 Hz ----
function Near-Multiple($hz) { foreach ($m in 1..4) { if ([math]::Abs($hz - 60 * $m) -le 1) { return $true } }; return $false }
$lockHz = $null
if (Near-Multiple $startHz) { $lockHz = $startHz }
else {
  $cand = @($rates | Where-Object { $_ -in 120, 240, 180, 60 } | Sort-Object -Descending)
  if ($cand.Count -gt 0) { $lockHz = $cand[0] }
}

$passes = @(
  @{ name = '1-auto-opengl';    pacing = 'auto'; output = 'OpenGL'; renderer = '';           full = 0; hz = $null },
  @{ name = '2-vrr-opengl';     pacing = 'vrr';  output = 'OpenGL'; renderer = '';           full = 0; hz = $null },
  @{ name = '3-vrr-d3d11-full'; pacing = 'vrr';  output = 'SDL';    renderer = 'direct3d11'; full = 1; hz = $null }
)
if ($lockHz) { $passes += @{ name = "4-lock-opengl-${lockHz}hz"; pacing = 'lock'; output = 'OpenGL'; renderer = ''; full = 0; hz = $lockHz } }
else { $info.lock_pass = 'skipped: no 60/120/180/240 Hz mode at this resolution' }

$answers = [ordered]@{}
$i = 0
foreach ($p in $passes) {
  $i++
  $dir = Join-Path $out $p.name
  New-Item -ItemType Directory $dir | Out-Null
  $switched = $false
  if ($p.hz -and $p.hz -ne $startHz) {
    Say ""
    Say "Pass $i needs your screen at $($p.hz) Hz. It will switch for 30 seconds and switch back by itself." Yellow
    Say "(The screen may go black for a second each time.)" Yellow
    $ok = if ($auto) { 'n' } else { Read-Host "OK to switch? (y/n)" }
    if ($ok -notmatch '^[yY]') { $answers[$p.name] = 'skipped by tester'; continue }
    $r = [Disp]::SetRate($p.hz)
    if ($r -ne 0) { $answers[$p.name] = "skipped: switch to $($p.hz) Hz refused ($r)"; continue }
    $switched = $true
    Start-Sleep -Seconds 3
  }
  $ini = Join-Path $dir 'config.ini'
  @"
[General]
Autosave = 0
[Graphics]
OutputMethod = $($p.output)
$(if ($p.renderer) { "Renderer = $($p.renderer)" })
Fullscreen = $($p.full)
WindowScale = 3
FramePacing = $($p.pacing)
[Sound]
EnableAudio = 0
"@ | Set-Content -Encoding ascii $ini
  $env:SNESRECOMP_FRAME_TIMING = Join-Path $dir 'timing.csv'
  $env:SNESRECOMP_RUN_FRAMES = "$FRAMES"
  # A report left by an earlier pass or run must not pass for this one's.
  foreach ($f in 'last_run_report.json', 'build\last_run_report.json') { Remove-Item (Join-Path $here $f) -Force -ErrorAction SilentlyContinue }
  Say ""
  Say "Pass $i of $($passes.Count): watch the scrolling..." Cyan
  try {
    $proc = Start-Process -FilePath $exe -ArgumentList @('--config', "`"$ini`"", '--rom', "`"$rom`"") `
      -RedirectStandardError (Join-Path $dir 'log.txt') -RedirectStandardOutput (Join-Path $dir 'stdout.txt') `
      -PassThru -WindowStyle Normal
    if (-not $proc.WaitForExit(120000)) { $proc.Kill(); Say "  (it didn't close by itself; stopped it)" Yellow }
  } finally {
    if ($switched) { [Disp]::Restore() | Out-Null; Start-Sleep -Seconds 2 }
  }
  foreach ($f in 'last_run_report.json', 'build\last_run_report.json') {
    $src = Join-Path $here $f
    if (Test-Path $src) { Copy-Item $src (Join-Path $dir 'last_run_report.json') -Force; break }
  }
  Say "How did the scrolling look?"
  Say "  1 = perfectly smooth   2 = small hitches now and then   3 = obvious stutter or jerkiness"
  $a = Ask "Answer 1, 2 or 3" 'auto'
  $entry = [ordered]@{ smoothness = $a }
  if ($p.pacing -eq 'vrr' -and $vrr -match '^[yY]') {
    $entry.monitor_osd_hz = Ask "If your monitor can show its current refresh rate, what did it show? (Enter to skip)"
  }
  $answers[$p.name] = $entry
}
Remove-Item Env:\SNESRECOMP_FRAME_TIMING, Env:\SNESRECOMP_RUN_FRAMES -ErrorAction SilentlyContinue
if ([Disp]::Current().dmDisplayFrequency -ne $startHz) { [Disp]::Restore() | Out-Null }

# ---- short summary from each timing log ----
$summary = [ordered]@{}
foreach ($p in $passes) {
  $csv = Join-Path (Join-Path $out $p.name) 'timing.csv'
  if (-not (Test-Path $csv)) { $summary[$p.name] = 'no timing log'; continue }
  $rows = @(Import-Csv $csv)
  if ($rows.Count -lt 400) { $summary[$p.name] = "only $($rows.Count) frames"; continue }
  $rows = $rows[150..($rows.Count - 31)]
  $t = $rows | ForEach-Object { [double]$_.present_seconds }
  $d = for ($k = 1; $k -lt $t.Count; $k++) { ($t[$k] - $t[$k - 1]) * 1000 }
  $mean = ($d | Measure-Object -Average).Average
  $sd = [math]::Sqrt((($d | ForEach-Object { ($_ - $mean) * ($_ - $mean) }) | Measure-Object -Average).Average)
  # Refreshes per frame come from the frame times themselves. Windows' vblank
  # timestamp can be several refreshes stale at high refresh rates (kit v1
  # counted from it and got noise at 240 Hz).
  $per = ($rows | ForEach-Object { [double]$_.refresh_seconds } | Where-Object { $_ -gt 0 } | Measure-Object -Average).Average * 1000
  $held = @{}
  $q = @()
  if ($per -gt 0) {
    foreach ($x in $d) { $n = [int][math]::Round($x / $per); $q += $n; $held["$n"] = 1 + [int]$held["$n"] }
  }
  $mode = if ($held.Count) { [int](($held.GetEnumerator() | Sort-Object Value -Descending | Select-Object -First 1).Name) } else { 0 }
  $pairs = 0
  for ($k = 1; $k -lt $q.Count; $k++) { if (($q[$k] - $mode) * ($q[$k - 1] - $mode) -lt 0) { $pairs++ } }
  $sorted = @($d | Sort-Object)
  $summary[$p.name] = [ordered]@{
    frames = $rows.Count
    interval_ms_mean = [math]::Round($mean, 3)
    interval_ms_sd = [math]::Round($sd, 3)
    interval_ms_p1 = [math]::Round($sorted[[int][math]::Floor(0.01 * ($sorted.Count - 1))], 2)
    interval_ms_p99 = [math]::Round($sorted[[int][math]::Floor(0.99 * ($sorted.Count - 1))], 2)
    interval_ms_max = [math]::Round($sorted[-1], 2)
    intervals_over_20ms = @($d | Where-Object { $_ -gt 20 }).Count
    refresh_ms = [math]::Round($per, 4)
    refreshes_per_frame = ($held.GetEnumerator() | Sort-Object { [int]$_.Name } | ForEach-Object { "$($_.Name) x$($_.Value)" }) -join ', '
    early_late_pairs = $pairs
  }
}

$report = [ordered]@{ kit = '2'; system = $info; answers = $answers; summary = $summary }
$report | ConvertTo-Json -Depth 6 | Set-Content -Encoding utf8 (Join-Path $out 'report.json')

$zip = if ($auto) { Join-Path $here 'frame-pacing-results.zip' } else { Join-Path ([Environment]::GetFolderPath('Desktop')) 'frame-pacing-results.zip' }
if (Test-Path $zip) { Remove-Item $zip -Force }
Compress-Archive -Path (Join-Path $out '*') -DestinationPath $zip

Say ""
Say "=== Done, thank you! ===" Green
Say "Your results are on your Desktop: frame-pacing-results.zip" Green
Say "Please attach that file where you found this test (see README.txt)." Green
if (-not $auto) { Start-Process explorer.exe "/select,`"$zip`""; Read-Host "Press Enter to close" }

param(
    [string]$OutRoot = 'D:\sr4-re\reports\r131_shots',
    [ValidateSet('quick','en','uk','all')][string]$ProfileGroup = 'quick',
    [switch]$NoRestore,
    [switch]$UseRunningGame
)
# run_all.ps1 - run the live screenshot sweep suite with cold-boot INI profiles.
#
#   powershell -NoProfile -ExecutionPolicy Bypass -File tools\live_sweep\run_all.ps1
#   powershell -NoProfile -ExecutionPolicy Bypass -File tools\live_sweep\run_all.ps1 -ProfileGroup all
#   powershell -NoProfile -ExecutionPolicy Bypass -File tools\live_sweep\run_all.ps1 -UseRunningGame -ProfileGroup en
#
# Profile groups:
#   quick (default) : quick_tour_en.ps1 (EN cold) then quick_tour_uk.ps1 (UK cold)
#   en              : every EN cold scenario (SC00, SC01, SC06, SC08, SC09, SC10, SC11,
#                     SC14, SC15, SC16, quick_tour_en)
#   uk              : every UK cold scenario (SC00, SC02, SC03, SC06, SC10, SC12, SC18,
#                     quick_tour_uk)
#   all             : en then uk
#
# Behaviour (normal mode):
#   * refuses to run while any sr_hv.exe is running (cold-boot sessions need the game
#     closed between profile changes)
#   * snapshots sr4fix.ini once at suite start to <OutRoot>\sr4fix.ini.original.bak
#   * for each profile: wait until the game is closed -> Set-SweepProfile (writes the
#     profile keys through the single $script:SweepBootIni table) -> Start-SweepGame ->
#     run each scenario via run_sweep.ps1 in its own powershell.exe process (it sees the
#     already-running game and only focuses it) -> Close-SweepGame (ownership tracked)
#     -> wait for exit
#   * at the end (even after an error), and only while the game is closed, restores
#     <OutRoot>\sr4fix.ini.original.bak unless -NoRestore
#   * builds index.md in every scenario output dir with make_index.py and prints a summary
#     table (scenario / profile / status / shots / pass / fail / skip / duration / INI)
#
# -UseRunningGame:
#   * runs ONLY the read-only scenarios of the selected group against the game that is
#     already running (never starts/closes the game, never writes a profile or restores
#     the INI, never passes -Force to anything)
#   * quick = read-only capture subset (SC00, SC06 EN/UK, SC11, SC12, SC16, SC18); the
#     quick tours and SC10 write the INI language briefly so they are excluded, as are
#     SC08/SC09/SC14/SC15 (they change option values and restore them)
#
# Output: <OutRoot>\<scenario>\ (shots, logs, manifest.tsv, run.log, summary.json, index.md)
#         <OutRoot>\run_all.log (suite transcript)
# Exit code: 0 = every scenario status ok; 1 = at least one scenario failed or a suite error.

$ErrorActionPreference = 'Stop'
$here = $PSScriptRoot
. (Join-Path $here 'SweepLib.ps1')

if (-not (Test-Path $OutRoot)) { New-Item -ItemType Directory -Force -Path $OutRoot | Out-Null }
$OutRoot = (Resolve-Path $OutRoot).Path
$script:SweepSuiteRoot = $OutRoot
$runSweep = Join-Path $here 'run_sweep.ps1'
$makeIndex = Join-Path $here 'make_index.py'
$suiteLog = Join-Path $OutRoot 'run_all.log'
$backup = Join-Path $OutRoot 'sr4fix.ini.original.bak'

# scenario lists per profile
$script:SuiteGroups = @{
    en = @(
        'SC00_smoke_focus.ps1',
        'SC01_main_menu_walk_en.ps1',
        'SC06_options_root_en.ps1',
        'SC08_controls_remap_en.ps1',
        'SC09_gameplay_en.ps1',
        'SC10_sr4fix_lang_en.ps1',
        'SC11_display_pc_en.ps1',
        'SC14_display_calibration_en.ps1',
        'SC15_audio_en.ps1',
        'SC16_coop_options_en.ps1',
        'quick_tour_en.ps1'
    )
    uk = @(
        'SC00_smoke_focus.ps1',
        'SC02_main_menu_walk_uk_cold.ps1',
        'SC03_extras_credits_uk.ps1',
        'SC06_options_root_uk.ps1',
        'SC10_sr4fix_lang_uk.ps1',
        'SC12_display_pc_uk.ps1',
        'SC18_dialog_showcase_uk.ps1',
        'quick_tour_uk.ps1'
    )
    quick = @('quick_tour_en.ps1', 'quick_tour_uk.ps1')
}
# read-only scenarios (safe against a running, user-owned session)
$script:SuiteReadOnly = @(
    'SC00_smoke_focus.ps1',
    'SC01_main_menu_walk_en.ps1',
    'SC02_main_menu_walk_uk_cold.ps1',
    'SC03_extras_credits_uk.ps1',
    'SC06_options_root_en.ps1',
    'SC06_options_root_uk.ps1',
    'SC11_display_pc_en.ps1',
    'SC12_display_pc_uk.ps1',
    'SC16_coop_options_en.ps1',
    'SC18_dialog_showcase_uk.ps1'
)
$script:SuiteQuickReadOnly = @(
    'SC00_smoke_focus.ps1',
    'SC06_options_root_en.ps1',
    'SC11_display_pc_en.ps1',
    'SC16_coop_options_en.ps1',
    'SC06_options_root_uk.ps1',
    'SC12_display_pc_uk.ps1',
    'SC18_dialog_showcase_uk.ps1'
)

# ordered list of @{ Profile = 'en'|'uk'; Scenarios = @(...) }
function Get-SuitePlan {
    param([string]$Group, [bool]$ReadOnlyOnly)
    $plan = New-Object System.Collections.Generic.List[object]
    if ($ReadOnlyOnly -and $Group -eq 'quick') {
        $plan.Add([pscustomobject]@{ Profile = 'ro'; Scenarios = @($script:SuiteQuickReadOnly) })
        return $plan
    }
    $wantEn = ($Group -eq 'en' -or $Group -eq 'all' -or $Group -eq 'quick')
    $wantUk = ($Group -eq 'uk' -or $Group -eq 'all' -or $Group -eq 'quick')
    foreach ($p in @('en', 'uk')) {
        if ($p -eq 'en' -and -not $wantEn) { continue }
        if ($p -eq 'uk' -and -not $wantUk) { continue }
        if ($Group -eq 'quick') {
            if ($p -eq 'en') { $list = @('quick_tour_en.ps1') } else { $list = @('quick_tour_uk.ps1') }
        } else {
            $list = @($script:SuiteGroups[$p])
            if ($ReadOnlyOnly) { $list = @($list | Where-Object { $script:SuiteReadOnly -contains $_ }) }
        }
        if ($list.Count -gt 0) { $plan.Add([pscustomobject]@{ Profile = $p; Scenarios = $list }) }
    }
    return $plan
}

function Write-SuiteLog {
    param([string]$Line = '')
    $stamp = Get-Date -Format 'yyyy-MM-dd HH:mm:ss'
    $text = "[$stamp] $Line"
    Write-Output $text
    Add-Content -Path $suiteLog -Value $text -Encoding utf8
}

function Wait-Sr4Exit {
    param([int]$TimeoutSec = 30)
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    while ($sw.Elapsed.TotalSeconds -lt $TimeoutSec) {
        if (@(Get-Process sr_hv -ErrorAction SilentlyContinue).Count -eq 0) { return $true }
        Start-Sleep -Milliseconds 400
    }
    return (@(Get-Process sr_hv -ErrorAction SilentlyContinue).Count -eq 0)
}

function Invoke-SuiteScenario {
    # runs one scenario via run_sweep.ps1 in a child Windows PowerShell 5.1 process and
    # returns a result row read from summary.json (or synthesised from the exit code)
    param([string]$ScenFile, [string]$OutDirRoot, [int]$GamePid, [string]$Profile)
    $scenPath = Join-Path (Join-Path $here 'scenarios') $ScenFile
    if (-not (Test-Path $scenPath)) { throw "Suite scenario not found: $scenPath" }
    $scenName = [System.IO.Path]::GetFileNameWithoutExtension($ScenFile)
    $outDir = Join-Path $OutDirRoot $scenName
    # fresh scenario output dir (run_sweep appends to an existing manifest.tsv otherwise)
    if (Test-Path $outDir) { Remove-Item -Path $outDir -Recurse -Force }
    $scenLog = Join-Path $OutDirRoot ("child_" + $scenName + ".console.log")
    $argList = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $runSweep,
                 '-Scenario', $scenPath, '-OutRoot', $OutDirRoot, '-GamePid', "$GamePid",
                 '-HoldMs', '90', '-GapMs', '260', '-SuiteRoot', $OutDirRoot, '-Profile', $Profile)
    Write-SuiteLog ("  -> {0} (profile={1}, pid={2})" -f $ScenFile, $Profile, $GamePid)
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    $prev = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        & powershell.exe @argList *> $scenLog
        $code = $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $prev
    }
    $dur = [math]::Round($sw.Elapsed.TotalSeconds, 1)
    $row = [ordered]@{
        Scenario = $scenName; Profile = $Profile; ExitCode = $code; Status = 'failed'; Error = ''
        Shots = 0; Pass = 0; Fail = 0; Skip = 0; DurationSec = $dur; IniChanged = ''; OutDir = $outDir
    }
    $summaryPath = Join-Path $outDir 'summary.json'
    if (Test-Path $summaryPath) {
        try {
            $s = Get-Content -Path $summaryPath -Raw -Encoding UTF8 | ConvertFrom-Json
            $row.Status = [string]$s.status
            $row.Error = [string]$s.error
            $row.Shots = [int]$s.shots
            $row.Pass = [int]$s.assertions.pass
            $row.Fail = [int]$s.assertions.fail
            $row.Skip = [int]$s.assertions.skip
            $row.DurationSec = [double]$s.durationSec
            if ($s.iniChangedKeys) { $row.IniChanged = (@($s.iniChangedKeys) -join '; ') }
            if ($s.blankShots -and ([int]$s.blankShots -gt 0)) { $row.Error = (($row.Error + " ; blank frames=$($s.blankShots)").Trim()) }
        } catch {
            $row.Status = 'failed'; $row.Error = "could not parse summary.json: $($_.Exception.Message)"
        }
    } else {
        $row.Error = "run_sweep exited $code without summary.json (see $scenLog)"
    }
    if ($code -ne 0) {
        $row.Status = 'failed'
        if (-not $row.Error) { $row.Error = "run_sweep exit code $code" }
    }
    Write-SuiteLog ("     {0}: status={1} shots={2} pass={3} fail={4} skip={5} dur={6}s{7}" -f $scenName, $row.Status, $row.Shots, $row.Pass, $row.Fail, $row.Skip, $row.DurationSec, $(if ($row.Error) { " error=$($row.Error)" } else { '' }))
    # contact sheet
    if (Test-Path (Join-Path $outDir 'manifest.tsv')) {
        $py = Get-Command python -ErrorAction SilentlyContinue
        if (-not $py) { $py = Get-Command py -ErrorAction SilentlyContinue }
        if ($py) {
            try {
                $prev2 = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
                & $py.Source $makeIndex $outDir *> (Join-Path $outDir 'make_index.console.log')
                $idxCode = $LASTEXITCODE
                $ErrorActionPreference = $prev2
                if ($idxCode -ne 0) { Write-SuiteLog "     WARN make_index.py exit $idxCode for $outDir" }
            } catch { Write-SuiteLog "     WARN make_index.py failed for ${outDir}: $($_.Exception.Message)" }
        } else {
            Write-SuiteLog "     WARN python not found; skipped make_index.py for $outDir"
        }
    }
    return [pscustomobject]$row
}

$plan = Get-SuitePlan -Group $ProfileGroup -ReadOnlyOnly ([bool]$UseRunningGame)
$results = New-Object System.Collections.Generic.List[object]
$exitCode = 0

Write-SuiteLog "=== run_all start: group=$ProfileGroup mode=$(if ($UseRunningGame) { 'use-running-game' } else { 'cold-boot' }) out=$OutRoot ==="
Write-SuiteLog ("plan: " + (($plan | ForEach-Object { "$($_.Profile):[$(@($_.Scenarios) -join ', ')]" }) -join ' | '))

if ($UseRunningGame) {
    $g = Get-SweepGame
    if (-not $g) {
        Write-SuiteLog 'ERROR: -UseRunningGame given but no sr_hv.exe is running.'
        exit 1
    }
    $runPid = $g.Pid
    Write-SuiteLog ("using running game pid={0} hwnd={1} client={2}x{3} origin={4},{5} (no start/close/profile/INI restore)" -f $g.Pid, $g.Hwnd, $g.ClientW, $g.ClientH, $g.ClientOriginX, $g.ClientOriginY)
    foreach ($step in $plan) {
        foreach ($scen in @($step.Scenarios)) {
            $prof = 'running'
            try {
                $res = Invoke-SuiteScenario -ScenFile $scen -OutDirRoot $OutRoot -GamePid $runPid -Profile $prof
                $results.Add($res)
                if ($res.Status -ne 'ok') { $exitCode = 1 }
            } catch {
                Write-SuiteLog "  ERROR running ${scen}: $($_.Exception.Message)"
                $results.Add([pscustomobject]@{ Scenario = $scen; Profile = $prof; ExitCode = 1; Status = 'failed'; Error = $_.Exception.Message; Shots = 0; Pass = 0; Fail = 0; Skip = 0; DurationSec = 0; IniChanged = ''; OutDir = '' })
                $exitCode = 1
            }
        }
    }
} else {
    $existing = @(Get-Process sr_hv -ErrorAction SilentlyContinue)
    if ($existing.Count -gt 0) {
        Write-SuiteLog ("ERROR: sr_hv.exe is already running (pid {0}). run_all starts its own cold-boot sessions; close the game first, or pass -UseRunningGame to run only the read-only scenarios against the running session." -f $existing[0].Id)
        exit 1
    }
    $firstProfile = $true
    $restoreNeeded = $false
    try {
        if (-not (Test-Path $script:SweepIniPath)) {
            Write-SuiteLog "WARN: sr4fix.ini not found at $($script:SweepIniPath); profiles will create one but there is nothing to restore at the end"
        }
        foreach ($step in $plan) {
            $prof = $step.Profile
            # --- make sure the game is closed before touching the INI
            if (@(Get-Process sr_hv -ErrorAction SilentlyContinue).Count -gt 0) {
                Write-SuiteLog "waiting for sr_hv to exit before profile change..."
                if (-not (Wait-Sr4Exit -TimeoutSec 30)) {
                    try { Close-SweepGame -WaitSec 12 | Out-Null } catch { }
                    if (-not (Wait-Sr4Exit -TimeoutSec 30)) { throw "sr_hv still running; refusing to change profile '$prof'" }
                }
            }
            # --- profile (first call snapshots the INI as found at suite start)
            if ($firstProfile) {
                $r = Set-SweepProfile -Name $prof -VerboseLog 1 -BackupRoot $OutRoot -ForceBackup
                if (Test-Path $backup) { $restoreNeeded = $true }
            } else {
                $r = Set-SweepProfile -Name $prof -VerboseLog 1 -BackupRoot $OutRoot
            }
            foreach ($line in @($r)) { Write-SuiteLog "  $line" }
            $firstProfile = $false

            # --- launch
            $started = $null
            try {
                $started = Start-SweepGame -WaitPattern 'patched Lua source active: main_menu_common' -TimeoutSec 90
                Start-Sleep -Milliseconds 1800
                Focus-Game
                Write-SuiteLog ("  started pid={0} hwnd={1} waitedLog={2}" -f $started.Pid, $started.Hwnd, $started.WaitedLog)
            } catch {
                Write-SuiteLog "  ERROR starting game for profile ${prof}: $($_.Exception.Message)"
                $exitCode = 1
                try { Close-SweepGame -WaitSec 8 -Force | Out-Null } catch { }
                continue
            }
            $gamePid = $started.Pid
            $runPid = $gamePid

            # --- scenarios
            foreach ($scen in @($step.Scenarios)) {
                if (@(Get-Process sr_hv -ErrorAction SilentlyContinue | Where-Object { $_.Id -eq $gamePid }).Count -eq 0) {
                    Write-SuiteLog "  ERROR: game pid $gamePid exited before $scen; stopping this profile"
                    $exitCode = 1
                    break
                }
                try {
                    $res = Invoke-SuiteScenario -ScenFile $scen -OutDirRoot $OutRoot -GamePid $runPid -Profile $prof
                    $results.Add($res)
                    if ($res.Status -ne 'ok') { $exitCode = 1 }
                } catch {
                    Write-SuiteLog "  ERROR running ${scen}: $($_.Exception.Message)"
                    $results.Add([pscustomobject]@{ Scenario = $scen; Profile = $prof; ExitCode = 1; Status = 'failed'; Error = $_.Exception.Message; Shots = 0; Pass = 0; Fail = 0; Skip = 0; DurationSec = 0; IniChanged = ''; OutDir = '' })
                    $exitCode = 1
                    break
                }
            }

            # --- close the owned session and wait for exit
            try {
                $closeState = Close-SweepGame -WaitSec 12
                Write-SuiteLog "  close: $closeState"
            } catch {
                Write-SuiteLog "  WARN Close-SweepGame: $($_.Exception.Message)"
            }
            if (-not (Wait-Sr4Exit -TimeoutSec 30)) {
                Write-SuiteLog "  ERROR: sr_hv did not exit after Close-SweepGame for profile $prof"
                $exitCode = 1
            }
        }
    } catch {
        Write-SuiteLog "SUITE ERROR: $($_.Exception.Message)"
        $exitCode = 1
    } finally {
        # --- make sure no sweep-owned game survives, then restore the INI while closed
        try {
            if ($script:SweepOwnedPid -gt 0 -and (Get-SweepGame)) {
                Close-SweepGame -WaitSec 8 | Out-Null
            }
        } catch { Write-SuiteLog "  WARN cleanup close: $($_.Exception.Message)" }
        if (-not (Wait-Sr4Exit -TimeoutSec 20)) {
            Write-SuiteLog "ERROR: sr_hv is still running at suite end; NOT restoring sr4fix.ini (close the game and restore manually from $backup)"
            $exitCode = 1
        } elseif ($NoRestore) {
            Write-SuiteLog "INI restore skipped (-NoRestore). Original backup: $backup"
        } elseif ($restoreNeeded -and (Test-Path $backup)) {
            try {
                $msg = Restore-Sr4Ini -From $backup
                Write-SuiteLog "  $msg"
                $curVals = Get-Sr4Ini
                Write-SuiteLog ("  restored INI: " + (($curVals.GetEnumerator() | ForEach-Object { "$($_.Key)=$($_.Value)" }) -join ' '))
            } catch {
                Write-SuiteLog "ERROR restoring sr4fix.ini: $($_.Exception.Message)"
                $exitCode = 1
            }
        } else {
            Write-SuiteLog "WARN: no INI backup was made by this run; nothing restored"
        }
    }
}

# ---- summary table
Write-SuiteLog ''
Write-SuiteLog '=== summary ==='
$fmt = "{0,-36} {1,-8} {2,-7} {3,5} {4,4} {5,4} {6,4} {7,8}  {8}"
$lines = New-Object System.Collections.Generic.List[string]
$lines.Add(($fmt -f 'scenario', 'profile', 'status', 'shots', 'pass', 'fail', 'skip', 'dur(s)', 'INI changed / error'))
$lines.Add(('-' * 110))
foreach ($r in $results) {
    $extra = ''
    if ($r.IniChanged) { $extra = "INI: $($r.IniChanged)" }
    if ($r.Error) { $extra = ($extra + ' ' + $r.Error).Trim() }
    if ($extra.Length -gt 70) { $extra = $extra.Substring(0, 70) }
    $lines.Add(($fmt -f $r.Scenario, $r.Profile, $r.Status, $r.Shots, $r.Pass, $r.Fail, $r.Skip, $r.DurationSec, $extra))
}
foreach ($l in $lines) { Write-Output $l; Add-Content -Path $suiteLog -Value $l -Encoding utf8 }
$totalFail = @($results | Where-Object { $_.Status -ne 'ok' }).Count
Write-SuiteLog ("=== run_all end: {0} scenario(s), {1} failed, exit {2} ===" -f $results.Count, $totalFail, $exitCode)
exit $exitCode

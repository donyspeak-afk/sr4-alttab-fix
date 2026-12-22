param(
    [Parameter(Mandatory=$true)][string]$Scenario,
    [string]$OutRoot = 'D:\sr4-re\reports\r131_shots',
    [string]$Tag = '',
    [int]$GamePid = 0,
    [int]$HoldMs = 90,
    [int]$GapMs = 260,
    [string]$SuiteRoot = '',
    [string]$Profile = ''
)
# run_sweep.ps1 - run one live UI sweep scenario against the running (windowed) game.
#
#   powershell -NoProfile -ExecutionPolicy Bypass -File tools\live_sweep\run_sweep.ps1 -Scenario scenarios\smoke.ps1
#
# Output layout:
#   <OutRoot>\<scenario-tag>\shots\NNN_name.png    screenshots (PrintWindow, full window)
#   <OutRoot>\<scenario-tag>\logs\NNN_name.log.txt log lines of the game pid since the previous shot
#   <OutRoot>\<scenario-tag>\manifest.tsv          idx / time / pid / shot / action / loglines / logfile
#   <OutRoot>\<scenario-tag>\run.log               transcript of this run (UTF-8)
#   <OutRoot>\<scenario-tag>\summary.json          machine-readable result (shots, assertions, INI, log tail)
#   <OutRoot>\<scenario-tag>\index.md              contact sheet (python tools\live_sweep\make_index.py <dir>)
#
# A scenario is a PowerShell script dot-sourced with the SweepLib functions available:
#   Tap-Key Down; Tap-Keys 'Down,Enter'; Move-MouseTo -X 640 -Y 360; Click-Mouse -X 640 -Y 360;
#   Drag-Mouse -X1 .. -Y1 .. -X2 .. -Y2 ..; Shot 'main_menu'; Wait-Ms 500; Set-Sr4Ini @{...};
#   Start-SweepGame; Close-SweepGame; Wait-Log -Pattern '...'; Assert-True -Condition ... -Message '...'
# Every Shot also stores the game's log lines emitted since the previous shot.
#
# Exit code: 0 = scenario ran and every assertion passed; 1 = exception OR any FAIL assertion
# (Try-Assert / Assert-True failures, and invalid behaviour flagged by the scenario).

$ErrorActionPreference = 'Stop'
$here = $PSScriptRoot
. (Join-Path $here 'SweepLib.ps1')

$script:SweepHoldMs = $HoldMs
$script:SweepGapMs = $GapMs
if ($SuiteRoot) { $script:SweepSuiteRoot = $SuiteRoot }
if ($GamePid -gt 0) { $script:SweepPid = $GamePid }
if ($Profile) { $script:SweepProfileName = $Profile }

# resolve scenario path (absolute, or relative to this folder / scenarios subfolder)
$scenPath = $Scenario
if (-not (Test-Path $scenPath)) { $scenPath = Join-Path $here $Scenario }
if (-not (Test-Path $scenPath)) { $scenPath = Join-Path (Join-Path $here 'scenarios') $Scenario }
if (-not (Test-Path $scenPath)) { throw "Scenario not found: $Scenario" }
$scenPath = (Resolve-Path $scenPath).Path
$scenName = [System.IO.Path]::GetFileNameWithoutExtension($scenPath)
if ($Tag) { $scenName = "$scenName-$Tag" }
$outDir = Join-Path $OutRoot $scenName
Initialize-SweepOutDir -OutDir $outDir -Scenario $scenName

$transcript = Join-Path $outDir 'run.log'
function Write-RunLog {
    param([Parameter(ValueFromPipeline=$true)]$Line)
    process {
        $s = "$Line"
        Write-Output $s
        Add-Content -Path $transcript -Value $s -Encoding utf8
    }
}

function ConvertTo-PlainMap {
    # ordered hashtable -> plain hashtable of strings for ConvertTo-Json (PS 5.1 safe)
    param($Map)
    $h = @{}
    if ($Map) { foreach ($k in $Map.Keys) { $h["$k"] = "$($Map[$k])" } }
    return $h
}

function Get-LogTailHints {
    # last few filtered log lines of the game pid + short human-readable hints
    param([long]$StartPos, [int]$MaxLines = 12)
    $hints = New-Object System.Collections.Generic.List[string]
    try {
        $txt = Read-LogText -Start $StartPos
        $lines = Select-LogLines -Text $txt
        $n = $lines.Count
        foreach ($l in ($lines | Select-Object -Last $MaxLines)) {
            $s = ($l -replace '[\r\n\t]+', ' ')
            if ($s.Length -gt 220) { $s = $s.Substring(0, 220) }
            $hints.Add($s)
        }
        $hints.Add("[log-tail] $n filtered lines since scenario start (last $([Math]::Min($MaxLines, $n)) shown)")
    } catch {
        $hints.Add("[log-tail] unavailable: $($_.Exception.Message)")
    }
    return ,$hints
}

$sw = [System.Diagnostics.Stopwatch]::StartNew()
$startedAt = Get-Date
$startLogPos = Get-LogCursor
$runIniStart = Get-Sr4Ini
$status = 'ok'
$errText = ''
$exitCode = 0

function Write-RunSummary {
    param([string]$Status, [string]$ErrorText)
    $g = Get-SweepGame
    $endedAt = Get-Date
    # NOTE: scenarios are dot-sourced into this scope and may reassign $iniStart /
    # $iniEnd themselves (e.g. to a Get-IniSnapshot object), so the runner keeps
    # its own copies in $runIniStart / $runIniEnd.
    $runIniEnd = Get-Sr4Ini
    $pass = 0; $fail = 0; $skip = 0
    $rows = @()
    foreach ($a in $script:SweepAssertions) {
        switch ($a.result) { 'PASS' { $pass++ } 'FAIL' { $fail++ } 'SKIP' { $skip++ } }
        $rows += [pscustomobject]@{ time = $a.time; result = $a.result; message = $a.message; shotIndex = $a.shotIndex }
    }
    $changedKeys = @()
    $allKeys = @()
    foreach ($k in $runIniStart.Keys) { $allKeys += $k }
    foreach ($k in $runIniEnd.Keys) { if ($allKeys -notcontains $k) { $allKeys += $k } }
    foreach ($k in $allKeys) {
        $a = if ($runIniStart.Contains($k)) { [string]$runIniStart[$k] } else { '<absent>' }
        $b = if ($runIniEnd.Contains($k)) { [string]$runIniEnd[$k] } else { '<absent>' }
        if ($a -ne $b) { $changedKeys += "$k`: '$a' -> '$b'" }
    }
    $hints = New-Object System.Collections.Generic.List[string]
    if ($ErrorText) { $hints.Add("error: $ErrorText") }
    $exitInfo = Get-SweepGameExitInfo
    if ($exitInfo) { $hints.Add("game process: $exitInfo") }
    if ($fail -gt 0) { $hints.Add("$fail assertion(s) FAILED") }
    if ($script:SweepBlankShots -gt 0) { $hints.Add("$($script:SweepBlankShots) blank frame(s) captured (check foreground/overlay)") }
    if ($script:SweepFallbackShots -gt 0) { $hints.Add("$($script:SweepFallbackShots) frame(s) captured via desktop BitBlt fallback") }
    if ($changedKeys.Count -gt 0) { $hints.Add("INI changed during run: " + ($changedKeys -join '; ')) }
    $tail = Get-LogTailHints -StartPos $startLogPos
    foreach ($t in $tail) { $hints.Add($t) }
    $summary = [ordered]@{
        scenario   = $scenName
        scenarioPath = $scenPath
        status     = $Status
        error      = $ErrorText
        pid        = if ($g) { $g.Pid } else { 0 }
        startedAt  = $startedAt.ToString('yyyy-MM-dd HH:mm:ss')
        endedAt    = $endedAt.ToString('yyyy-MM-dd HH:mm:ss')
        durationSec = [math]::Round($sw.Elapsed.TotalSeconds, 1)
        shots      = $script:SweepShotIndex
        blankShots = $script:SweepBlankShots
        fallbackShots = $script:SweepFallbackShots
        assertions = [ordered]@{ pass = $pass; fail = $fail; skip = $skip; total = $rows.Count; rows = $rows }
        profile    = $script:SweepProfileName
        iniStart   = ConvertTo-PlainMap $runIniStart
        iniEnd     = ConvertTo-PlainMap $runIniEnd
        iniChangedKeys = $changedKeys
        outDir     = $outDir
        runLog     = $transcript
        hints      = $hints.ToArray()
    }
    $jsonPath = Join-Path $outDir 'summary.json'
    ($summary | ConvertTo-Json -Depth 6) | Set-Content -Path $jsonPath -Encoding utf8
    return $jsonPath
}

try {
    "=== sweep scenario '$scenName' start $($startedAt.ToString('yyyy-MM-dd HH:mm:ss')) ===" | Write-RunLog
    Show-SweepGame | Write-RunLog
    ("ini: " + (($runIniStart.GetEnumerator() | ForEach-Object { "$($_.Key)=$($_.Value)" }) -join ' ')) | Write-RunLog
    . $scenPath *>&1 | ForEach-Object { $_ | Write-RunLog }
    $failCount = @($script:SweepAssertions | Where-Object { $_.result -eq 'FAIL' }).Count
    $passCount = @($script:SweepAssertions | Where-Object { $_.result -eq 'PASS' }).Count
    $skipCount = @($script:SweepAssertions | Where-Object { $_.result -eq 'SKIP' }).Count
    if ($failCount -gt 0) {
        $status = 'failed'
        $errText = "$failCount assertion(s) failed"
        $exitCode = 1
        "=== sweep scenario '$scenName' FAILED: $errText (assertions pass=$passCount fail=$failCount skip=$skipCount, $([math]::Round($sw.Elapsed.TotalSeconds,1)) s, $($script:SweepShotIndex) shots) ===" | Write-RunLog
    } else {
        "=== sweep scenario '$scenName' OK ($([math]::Round($sw.Elapsed.TotalSeconds,1)) s, $($script:SweepShotIndex) shots, assertions pass=$passCount fail=$failCount skip=$skipCount) ===" | Write-RunLog
    }
} catch {
    $status = 'failed'
    $errText = $_.Exception.Message
    $exitCode = 1
    "=== sweep scenario '$scenName' FAILED after $([math]::Round($sw.Elapsed.TotalSeconds,1)) s: $errText ===" | Write-RunLog
    "at: $($_.ScriptStackTrace)" | Write-RunLog
}
try {
    $summaryPath = Write-RunSummary -Status $status -ErrorText $errText
    "summary: $summaryPath" | Write-RunLog
} catch {
    Write-Output "WARN: could not write summary.json: $($_.Exception.Message)"
}
exit $exitCode

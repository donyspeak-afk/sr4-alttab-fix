# SC19_r133_chooser_uk.ps1 - r133 live verification: native LANGUAGE button + in-screen
# Vdo_mega_list chooser page, switch latency, deferred relayout and all remaining live
# language switches (uk -> fr/uk/jp/uk/de/uk/es/uk/it/uk/pl/uk).
#
# Start state : cold boot, profile uk (language=uk), main menu top, 1280x720 windowed clone.
# Safety      : keyboard only inside the options/SR4 FIX screens (Enter/Up/Down/Esc on SR4 FIX
#               and the chooser page only); never Esc on the main menu top; Display is not opened.
# Asserts     : boot log shows 28466 tags / 17573 entries / 10 scripts / 34 bridge functions;
#               opening the chooser or cancelling writes nothing; each language pick writes
#               exactly one "config: set language=<code>" and one live-switch-ok line; engine
#               switch elapsed <= 300 ms; INI restored identical to the start snapshot.
. (Join-Path $script:SweepLibDir 'scenarios\boot_at_main_menu.ps1') -Language uk
. (Join-Path $script:SweepLibDir 'scenarios\flows.ps1')
Note 'SC19 r133: native LANGUAGE button + chooser page, timing, full live language matrix (uk/fr/jp/de/es/it/pl)'
$iniStart = Get-IniSnapshot
$g0 = Get-SweepGame
"game: $(Show-SweepGame)"

# ---- 0. boot log markers (whole log of the current pid)
foreach ($pat in @(
    'loc: loc_get hook active .*28466 Ukrainian tags, 17573 English subtitle entries',
    'ui: luaL_loadbuffer detour active .*10 embedded Lua scripts',
    'ui: sr4fix_\* bridge ready \(34 functions'
)) {
    $n = (Get-LogLinesInRange -Pattern $pat -Start 0).Count
    Try-Assert -Condition ($n -ge 1) -Message ("boot log marker present: {0} (lines={1})" -f $pat, $n)
}
$bootLines = Get-LogLinesInRange -Pattern 'loc_get hook active|subtitles flag setter hooked|embedded Lua scripts|bridge ready' -Start 0
foreach ($l in $bootLines) { Note ("boot: " + ($l -replace '^\[[^\]]+\]\[[^\]]+\]\[[A-Z]+\] ', '')) }

function Invoke-EnterWaitLog {
    # press Enter once, poll the log every 25 ms until -Pattern appears; returns stopwatch ms
    param([Parameter(Mandatory=$true)][string]$Pattern, [int]$TimeoutMs = 4000)
    $start = Get-LogCursor
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    Tap-Key -Name 'Enter' -HoldMs 60 -GapMs 100
    $ok = $false
    while ($sw.ElapsedMilliseconds -lt $TimeoutMs) {
        if ((Count-LogInRange -Pattern $Pattern -Start $start) -gt 0) { $ok = $true; break }
        Start-Sleep -Milliseconds 25
    }
    return [pscustomobject]@{ Ok = $ok; Ms = $sw.ElapsedMilliseconds; Start = $start; End = (Get-LogCursor) }
}

function Invoke-R133Pick {
    # from SR4 FIX page (row 1 LANGUAGE highlighted): Enter -> chooser page, move to ToCode,
    # capture chooser, Enter -> wait for the config write; captures immediate + settled frames.
    param(
        [Parameter(Mandatory=$true)][string]$FromCode,
        [Parameter(Mandatory=$true)][string]$ToCode,
        [Parameter(Mandatory=$true)][string]$CodeUpper,
        [Parameter(Mandatory=$true)][int]$Index,
        [Parameter(Mandatory=$true)][string]$ShotPrefix
    )
    $toL = $ToCode.ToLowerInvariant()
    Tap-Key -Name 'Enter' -HoldMs 60 -GapMs 100
    Wait-Ms 520
    Move-ListSelectionInDialog -FromCode $FromCode -ToCode $toL
    Shot ($ShotPrefix + '_chooser_target') -SettleMs 140

    $logBeforePick = Get-LogCursor
    $t = Invoke-EnterWaitLog -Pattern ('config: set language=' + [regex]::Escape($toL) + '(?=\s|$)') -TimeoutMs 4000
    Wait-Ms 110
    $pFast = Shot ($ShotPrefix + '_page_plus_110ms') -SettleMs 0
    Wait-Ms 700
    $pSettled = Shot ($ShotPrefix + '_page_settled') -SettleMs 0
    $d = [math]::Round((Get-ImageDiff -PathA $pFast -PathB $pSettled -Step 4 -PixelThreshold 24), 3)

    Try-Assert -Condition $t.Ok -Message ("{0}->{1}: config write seen in log within 4000 ms (Enter->log {2} ms)" -f $FromCode, $toL, $t.Ms)
    Try-Assert -Condition ($t.Ms -le 1200) -Message ("{0}->{1}: Enter->config-set latency {2} ms <= 1200 ms" -f $FromCode, $toL, $t.Ms)

    $setN = (Get-LogLinesInRange -Pattern ('config: set language=' + [regex]::Escape($toL) + '(?=\s|$)') -Start $logBeforePick -End $t.End).Count
    Try-Assert -Condition ($setN -eq 1) -Message ("{0}->{1}: exactly one 'config: set language={1}' line (got {2})" -f $FromCode, $toL, $setN)
    $applyPat = 'config: apply language=' + [regex]::Escape($toL) + ' saved=1 live_switch=1 code=' + $CodeUpper + ' index=' + $Index
    $applyN = (Get-LogLinesInRange -Pattern $applyPat -Start $logBeforePick -End $t.End).Count
    Try-Assert -Condition ($applyN -eq 1) -Message ("{0}->{1}: one '{2}' line (got {3})" -f $FromCode, $toL, $applyPat, $applyN)
    $okLines = @(Get-LogLinesInRange -Pattern 'loc: live switch ok ' -Start $logBeforePick -End $t.End)
    $okLine = if ($okLines.Count -gt 0) { $okLines[$okLines.Count - 1] } else { '' }
    $okPat = 'loc: live switch ok .*new=' + $CodeUpper + '\(' + $Index + '\) reload=1 elapsed=(\d+)ms'
    $okMatch = [regex]::Match($okLine, $okPat)
    Try-Assert -Condition $okMatch.Success -Message ("{0}->{1}: live switch ok new={2}({3}) reload=1 logged ({4})" -f $FromCode, $toL, $CodeUpper, $Index, $okLine.Trim())
    $elapsed = if ($okMatch.Success) { [int]$okMatch.Groups[1].Value } else { -1 }
    Try-Assert -Condition ($elapsed -ge 0 -and $elapsed -le 300) -Message ("{0}->{1}: engine switch elapsed={2} ms <= 300 ms" -f $FromCode, $toL, $elapsed)
    $failN = (Get-LogLinesInRange -Pattern 'loc: live switch FAILED|failed: live switch APIs unavailable' -Start $logBeforePick -End $t.End).Count
    Try-Assert -Condition ($failN -eq 0) -Message ("{0}->{1}: no live switch failure lines (got {2})" -f $FromCode, $toL, $failN)
    $ini = Get-Sr4Ini
    $cur = ([string]$ini['language']).ToLowerInvariant()
    Try-Assert -Condition ($cur -eq $toL) -Message ("{0}->{1}: sr4fix.ini language={1} (got '{2}')" -f $FromCode, $toL, $cur)
    Note ("r133 pick {0}->{1}: Enter->set {2} ms, engine elapsed {3} ms, fast-vs-settled frame diff {4}%" -f $FromCode, $toL, $t.Ms, $elapsed, $d)
}

# ---- 1. SR4 FIX page (UK): LANGUAGE is row 1; rows 2/3 tooltips
Enter-OptionsFromMain
Open-OptionsPage -FromRow 1 -ToRow $script:FlowOptionsRows.Sr4Fix -WaitMs 1600
Shot 'sr4fix_uk_page_row1_language' -SettleMs 350
Move-Selection -Dir Down -Count 1 -WaitMs 520
Shot 'sr4fix_uk_row2_subtitles_tooltip'
Move-Selection -Dir Down -Count 1 -WaitMs 520
Shot 'sr4fix_uk_row3_skipboot_tooltip'
Move-Selection -Dir Up -Count 2 -WaitMs 560
Shot 'sr4fix_uk_row1_again'

# ---- 2. open the chooser page (current uk = row 10 preselected), fast frame + settled frame
$logOpen = Get-LogCursor
Tap-Key -Name 'Enter' -HoldMs 60 -GapMs 100
Wait-Ms 220
Shot 'chooser_open_plus_220ms' -SettleMs 0
Wait-Ms 650
Shot 'chooser_open_settled' -SettleMs 0
$openWrites = Count-LogInRange -Pattern 'config: (apply|set) language=' -Start $logOpen
Try-Assert -Condition ($openWrites -eq 0) -Message "opening the chooser writes no language (got $openWrites)"

# tour: uk(row10) -> Up -> jp(row9) -> Down -> uk(row10) -> Down wrap -> auto(row1) -> Up wrap -> uk(row10)
Move-Selection -Dir Up -Count 1 -WaitMs 380
Shot 'chooser_row09_jp'
Move-Selection -Dir Down -Count 1 -WaitMs 380
Shot 'chooser_row10_uk_again'
Move-Selection -Dir Down -Count 1 -WaitMs 380
Shot 'chooser_wrap_to_row01_auto'
Move-Selection -Dir Up -Count 1 -WaitMs 380
Shot 'chooser_wrap_back_row10_uk'
$tourWrites = Count-LogInRange -Pattern 'config: (apply|set) language=' -Start $logOpen
Try-Assert -Condition ($tourWrites -eq 0) -Message "touring the chooser with Up/Down writes no language (got $tourWrites)"
Tap-Key -Name 'Esc' -HoldMs 60 -GapMs 100
Wait-Ms 900
Shot 'sr4fix_after_chooser_cancel'
$cancelWrites = Count-LogInRange -Pattern 'config: (apply|set) language=' -Start $logOpen
Try-Assert -Condition ($cancelWrites -eq 0) -Message "Esc cancel on the chooser writes no language (got $cancelWrites)"
Assert-IniUnchanged -Snapshot $iniStart -Message 'sr4fix.ini unchanged after cancelled chooser tour'

# ---- 3. live language matrix through the chooser (returns to uk after each other language)
Invoke-R133Pick -FromCode 'uk' -ToCode 'fr' -CodeUpper 'FR' -Index 5 -ShotPrefix 'pick01_fr'
Invoke-R133Pick -FromCode 'fr' -ToCode 'uk' -CodeUpper 'US' -Index 0 -ShotPrefix 'pick02_uk'
Invoke-R133Pick -FromCode 'uk' -ToCode 'jp' -CodeUpper 'JP' -Index 3 -ShotPrefix 'pick03_jp'
Invoke-R133Pick -FromCode 'jp' -ToCode 'uk' -CodeUpper 'US' -Index 0 -ShotPrefix 'pick04_uk'
Invoke-R133Pick -FromCode 'uk' -ToCode 'de' -CodeUpper 'DE' -Index 4 -ShotPrefix 'pick05_de'
Invoke-R133Pick -FromCode 'de' -ToCode 'uk' -CodeUpper 'US' -Index 0 -ShotPrefix 'pick06_uk'
Invoke-R133Pick -FromCode 'uk' -ToCode 'es' -CodeUpper 'ES' -Index 1 -ShotPrefix 'pick07_es'
Invoke-R133Pick -FromCode 'es' -ToCode 'uk' -CodeUpper 'US' -Index 0 -ShotPrefix 'pick08_uk'
Invoke-R133Pick -FromCode 'uk' -ToCode 'it' -CodeUpper 'IT' -Index 2 -ShotPrefix 'pick09_it'
Invoke-R133Pick -FromCode 'it' -ToCode 'uk' -CodeUpper 'US' -Index 0 -ShotPrefix 'pick10_uk'
Invoke-R133Pick -FromCode 'uk' -ToCode 'pl' -CodeUpper 'PL' -Index 10 -ShotPrefix 'pick11_pl'
Invoke-R133Pick -FromCode 'pl' -ToCode 'uk' -CodeUpper 'US' -Index 0 -ShotPrefix 'pick12_uk'

Assert-IniUnchanged -Snapshot $iniStart -Message 'sr4fix.ini identical to the start snapshot after uk->fr->uk->jp->uk->de->uk->es->uk->it->uk->pl->uk'

# ---- 4. back out to the main menu
Invoke-Back -WaitMs 1200
Shot 'options_root_after_r133'
Invoke-Back -WaitMs 1100
Shot 'main_menu_back_r133'
Assert-CapturesOk -Context 'SC19'
Note 'SC19 done'

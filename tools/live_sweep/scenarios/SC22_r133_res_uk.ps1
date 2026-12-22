# SC22_r133_res_uk.ps1 - r133 overlay scaling / wrap check at the clone display.ini resolution.
# Expects the caller to have set display.ini for the target resolution and passes -ExpectedW/-ExpectedH.
# Captures main menu, options root, SR4 FIX page + tooltips, the LANGUAGE chooser page, and the
# native Display page (UK, DirectWrite overlay) to check scaling, wrap and clip at this size.
#
# Safety      : capture-only (Down/Up/Esc + one Enter to open the chooser, Esc to cancel);
#               never Enter/Left/Right inside pages; never F2; never Esc on the main menu top.
# No scenario params: expected client size is read from the clone's display.ini.
. (Join-Path $script:SweepLibDir 'scenarios\boot_at_main_menu.ps1') -Language uk
. (Join-Path $script:SweepLibDir 'scenarios\flows.ps1')
$dispIni = Join-Path $script:SweepGameDir 'display.ini'
$ExpectedW = 1280; $ExpectedH = 720
if (Test-Path $dispIni) {
    foreach ($l in (Get-Content -Path $dispIni)) {
        if ($l -match '^\s*ResolutionWidth\s*=\s*(\d+)') { $ExpectedW = [int]$Matches[1] }
        if ($l -match '^\s*ResolutionHeight\s*=\s*(\d+)') { $ExpectedH = [int]$Matches[1] }
    }
}
Note ("SC22 r133 resolution check {0}x{1} UK (main menu, SR4 FIX + chooser, Display)" -f $ExpectedW, $ExpectedH)
$iniStart = Get-IniSnapshot
$g = Get-SweepGame
"game: $(Show-SweepGame)"
Try-Assert -Condition ($g -and $g.ClientW -eq $ExpectedW -and $g.ClientH -eq $ExpectedH) -Message ("window client is {0}x{1} (got {2}x{3})" -f $ExpectedW, $ExpectedH, $g.ClientW, $g.ClientH)
$logPos = Get-LogCursor

Shot 'main_menu_uk' -SettleMs 350
Enter-OptionsFromMain
Shot 'options_root_uk' -SettleMs 300
Open-OptionsPage -FromRow 1 -ToRow $script:FlowOptionsRows.Sr4Fix -WaitMs 1600
Shot 'sr4fix_uk_top' -SettleMs 350
Move-Selection -Dir Down -Count 1 -WaitMs 520
Shot 'sr4fix_uk_row2_tooltip'
Move-Selection -Dir Down -Count 1 -WaitMs 520
Shot 'sr4fix_uk_row3_tooltip'
Move-Selection -Dir Up -Count 2 -WaitMs 560

# open chooser page (current uk), capture current + top of list; Esc cancel
Tap-Key -Name 'Enter' -HoldMs 60 -GapMs 100
Wait-Ms 700
Shot 'chooser_uk_row10' -SettleMs 0
Tap-Key -Name 'Up' -HoldMs 90 -GapMs 260
Wait-Ms 450
Shot 'chooser_uk_row09_jp'
Tap-Key -Name 'Up' -HoldMs 90 -GapMs 260
Wait-Ms 450
Shot 'chooser_uk_row08_ru'
Tap-Key -Name 'Esc' -HoldMs 90 -GapMs 260
Wait-Ms 900
Shot 'sr4fix_after_chooser_cancel'

Invoke-Back -WaitMs 1300
Shot 'options_root_back'
Open-OptionsPage -FromRow $script:FlowOptionsRows.Sr4Fix -ToRow $script:FlowOptionsRows.Display -WaitMs 1600
Shot 'display_uk_top'
for ($i = 2; $i -le 13; $i++) { Move-Selection -Dir Down -Count 1 -WaitMs 430; Shot ("display_uk_row{0:D2}" -f $i) }
Invoke-Back -WaitMs 1400
Shot 'options_root_after_display'
Invoke-Back -WaitMs 1100
Shot 'main_menu_back'
$langWrites = (Get-LogLinesInRange -Pattern 'config: (apply|set) language=' -Start $logPos).Count
Try-Assert -Condition ($langWrites -eq 0) -Message ("no language writes during resolution check (got {0})" -f $langWrites)
Assert-IniUnchanged -Snapshot $iniStart -Message 'sr4fix.ini unchanged after resolution check'
Assert-CapturesOk -Context ("SC22 {0}x{1}" -f $ExpectedW, $ExpectedH)
Note 'SC22 done'

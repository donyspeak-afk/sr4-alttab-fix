# SC10f_fr_live_pages.ps1 - live engine reload coverage of native pages (R131-B).
# Runs against a uk game at the main menu (cold boot or -GamePid):
#   1. SR4 FIX -> LANGUAGE -> FR (engine reload US(0) -> FR(5)): then opens every
#      other options root page AFTER the switch - Display (row 3, capture only),
#      Audio (row 4) and Controls (row 1) - capturing the native pages in French
#      without a restart; back to the main menu -> Extras submenu (2nd from bottom,
#      Up x2 from row 1) captured in French; Esc back to the main menu.
#   2. Back on the main menu the selection is row 1 again (the main menu resets
#      its selection on draw, verified in shot 012), so Settings can be entered
#      directly: SR4 FIX -> UK: engine reload FR(5) -> US(0); captures SR4 FIX,
#      options root, main menu.
# Asserts: both live switches logged ok, INI identical to the start snapshot,
#          no blank frames.
# Safety:  never Enter on the main menu unless row 1 is selected (Enter-OptionsFromMain
#          = Up x3, Enter from row 1); Extras is the 2nd row from the bottom on both
#          the 5-row offline clone and the 6-row save layout (Up x2 from row 1).
. (Join-Path $script:SweepLibDir 'scenarios\boot_at_main_menu.ps1') -Language uk
. (Join-Path $script:SweepLibDir 'scenarios\flows.ps1')
Note 'SC10f live FR native pages after uk -> fr reload, then back to uk without restart'
$iniStart = Get-IniSnapshot
$logFr = Get-LogCursor

Enter-OptionsFromMain
Open-OptionsPage -FromRow 1 -ToRow $script:FlowOptionsRows.Sr4Fix -WaitMs 1500
Invoke-LanguageDialogPick -FromCode uk -ToCode fr -ShotPrefix 'pick_fr' -SelectWaitMs 2000
Shot 'sr4fix_after_fr'
Start-Sleep -Milliseconds 400
Invoke-Back -WaitMs 1200
Shot 'options_root_after_fr'

# Display (row 3) - capture only: no Enter/Left/Right on rows, never F2.
Open-OptionsPage -FromRow $script:FlowOptionsRows.Sr4Fix -ToRow $script:FlowOptionsRows.Display -WaitMs 1700
Shot 'display_fr_live'
Invoke-Back -WaitMs 1200
# Audio (row 4) - capture only.
Open-OptionsPage -FromRow $script:FlowOptionsRows.Display -ToRow $script:FlowOptionsRows.Audio -WaitMs 1700
Shot 'audio_fr_live'
Invoke-Back -WaitMs 1200
# Controls (row 1) - capture only (no F1/remap inputs; rows are safe to view).
Open-OptionsPage -FromRow $script:FlowOptionsRows.Audio -ToRow $script:FlowOptionsRows.Controls -WaitMs 1700
Shot 'controls_fr_live'
Invoke-Back -WaitMs 1200
Shot 'options_root_after_pages_fr'
Invoke-Back -WaitMs 1100
Shot 'main_menu_after_fr'

# Extras submenu = 2nd row from the bottom on 5-row and 6-row layouts (Up x2 from row 1 wraps).
Move-Selection -Dir Up -Count 2 -WaitMs 400
Tap-Keys 'Enter' -AfterMs 1500
Shot 'extras_menu_fr_live'
Invoke-Back -WaitMs 1100
Shot 'main_menu_after_extras_fr'
# The main menu resets its selection to row 1 on draw: shot 012 shows row 1 selected,
# so Enter-OptionsFromMain (Up x3, Enter) is valid again without any extra movement.

$okFr = Count-LogInRange -Pattern 'loc: live switch ok .*new=FR\(5\) reload=1' -Start $logFr
$applyFr = Count-LogInRange -Pattern 'config: apply language=fr saved=1 live_switch=1 code=FR index=5' -Start $logFr
Try-Assert -Condition ($okFr -ge 1) -Message "loc live switch ok new=FR(5) reload=1 logged (got $okFr)"
Try-Assert -Condition ($applyFr -eq 1) -Message "config apply language=fr saved=1 live_switch=1 code=FR index=5 logged (got $applyFr)"

$logUk = Get-LogCursor
Enter-OptionsFromMain
Shot 'options_root_fr'
Open-OptionsPage -FromRow 1 -ToRow $script:FlowOptionsRows.Sr4Fix -WaitMs 1500
Shot 'sr4fix_fr'
Invoke-LanguageDialogPick -FromCode fr -ToCode uk -ShotPrefix 'pick_uk_from_fr' -SelectWaitMs 2000
Shot 'sr4fix_after_uk'
Start-Sleep -Milliseconds 400
Invoke-Back -WaitMs 1200
Shot 'options_root_after_uk'
Invoke-Back -WaitMs 1100
Shot 'main_menu_after_uk'
$okUk = Count-LogInRange -Pattern 'loc: live switch ok .*new=US\(0\) reload=1' -Start $logUk
$applyUk = Count-LogInRange -Pattern 'config: apply language=uk saved=1 live_switch=1 code=US index=0' -Start $logUk
Try-Assert -Condition ($okUk -ge 1) -Message "loc live switch ok new=US(0) reload=1 logged (got $okUk)"
Try-Assert -Condition ($applyUk -eq 1) -Message "config apply language=uk saved=1 live_switch=1 code=US index=0 logged (got $applyUk)"
$failN = Count-LogInRange -Pattern 'loc: live switch FAILED|failed: live switch APIs unavailable' -Start $logFr
Try-Assert -Condition ($failN -eq 0) -Message "no live switch FAILED lines (got $failN)"
Assert-IniUnchanged -Snapshot $iniStart -Message 'sr4fix.ini identical to start snapshot after uk->fr(pages)->uk'
Assert-CapturesOk -Context 'SC10f'
Note 'SC10f done'

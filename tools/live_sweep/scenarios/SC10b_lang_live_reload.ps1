# SC10b_lang_live_reload.ps1 - live engine reload test (R131-B bug B).
# Runs against a uk game at the main menu (cold boot or -GamePid):
#   1. SR4 FIX -> LANGUAGE -> select FR (row 3): engine reload path (index 0 -> 5)
#      Logs: unregister 19 loc table keys (map 18 -> 0), open resource context
#      main_sr4_game, load_language_code(FR) AL=1 (map -> 12 base tables), 7/7 DLC
#      tables reloaded, engine index 5, CONTROL_* refresh, text_refresh_all,
#      "loc: live switch ok ... new=FR(5) reload=1"
#      Captures SR4 FIX page, options root, native Display page (French live text)
#      and main menu (ticker re-measured) WITHOUT restart.
#   2. Re-enter SR4 FIX -> LANGUAGE -> select UK (row 10): engine reload back (5 -> 0)
#      Captures SR4 FIX page, options root and main menu.
# Asserts: log lines for both live switches succeeded, INI restored to start snapshot.
. (Join-Path $script:SweepLibDir 'scenarios\boot_at_main_menu.ps1') -Language uk
. (Join-Path $script:SweepLibDir 'scenarios\flows.ps1')
Note 'SC10b live engine language reload: uk -> fr (index 0->5) -> uk (index 5->0) without restart'
$iniStart = Get-IniSnapshot
$logFr = Get-LogCursor

Enter-OptionsFromMain
Open-OptionsPage -FromRow 1 -ToRow $script:FlowOptionsRows.Sr4Fix -WaitMs 1500
Shot 'sr4fix_before_fr_uk'
Invoke-LanguageDialogPick -FromCode uk -ToCode fr -ShotPrefix 'pick_fr' -SelectWaitMs 2000
Shot 'sr4fix_after_fr'
Start-Sleep -Milliseconds 400
Invoke-Back -WaitMs 1200
Shot 'options_root_after_fr'
# Native Display page (3rd options root row) opened AFTER the live switch: headings,
# rows, values and the bottom hint bar must all be French without a restart.
Open-OptionsPage -FromRow $script:FlowOptionsRows.Sr4Fix -ToRow $script:FlowOptionsRows.Display -WaitMs 1500
Shot 'display_after_fr'
Invoke-Back -WaitMs 1200
Shot 'options_root_after_display_fr'
Invoke-Back -WaitMs 1100
Shot 'main_menu_after_fr'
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
Assert-IniUnchanged -Snapshot $iniStart -Message 'sr4fix.ini identical to start snapshot after uk->fr->uk'
Assert-CapturesOk -Context 'SC10b'
Note 'SC10b done'

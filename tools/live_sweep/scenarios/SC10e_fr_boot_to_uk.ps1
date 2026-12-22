# SC10e_fr_boot_to_uk.ps1 - cold boot with sr4fix.ini language=fr, then live
# cross-index reloads in BOTH directions without restart:
#   1. FR cold boot -> SR4 FIX -> LANGUAGE -> UK (row 10): engine reload
#      FR(5) -> US(0): unregister 19 loc table keys (12 base + 7 DLC), open
#      resource context main_sr4_game, load_language_code(US), font setup,
#      reload 7/7 DLC tables, engine index 0, text refresh.  Captures SR4 FIX,
#      options root, native Display page (Ukrainian) and main menu.
#   2. SR4 FIX -> LANGUAGE -> FR (row 3): engine reload US(0) -> FR(5), captures
#      SR4 FIX and main menu; sr4fix.ini must be identical to the start snapshot
#      (language=fr).
# Requires the cold-boot profile 'fr' (Set-SweepProfile -Name fr writes
# language=fr, verbose=1, skip_boot=1 only while no sr_hv process is running).
. (Join-Path $script:SweepLibDir 'scenarios\boot_at_main_menu.ps1') -Language fr
. (Join-Path $script:SweepLibDir 'scenarios\flows.ps1')
Note 'SC10e cold boot FR -> live UK (FR(5)->US(0)) -> live FR (US(0)->FR(5)), no restart'
$iniStart = Get-IniSnapshot

Shot 'boot_main_fr'
$logUk = Get-LogCursor
Enter-OptionsFromMain
Open-OptionsPage -FromRow 1 -ToRow $script:FlowOptionsRows.Sr4Fix -WaitMs 1500
Shot 'sr4fix_boot_fr'
Invoke-LanguageDialogPick -FromCode fr -ToCode uk -ShotPrefix 'pick_uk' -SelectWaitMs 2000
Shot 'sr4fix_after_uk'
Start-Sleep -Milliseconds 400
Invoke-Back -WaitMs 1200
Shot 'options_root_after_uk'
# Native Display page opened after FR->US reload: Ukrainian headings/rows/hints.
Open-OptionsPage -FromRow $script:FlowOptionsRows.Sr4Fix -ToRow $script:FlowOptionsRows.Display -WaitMs 1500
Shot 'display_after_uk'
Invoke-Back -WaitMs 1200
Shot 'options_root_after_display_uk'
Invoke-Back -WaitMs 1100
Shot 'main_menu_after_uk'
$okUk = Count-LogInRange -Pattern 'loc: live switch ok .*old=FR\(5\) new=US\(0\) reload=1' -Start $logUk
$applyUk = Count-LogInRange -Pattern 'config: apply language=uk saved=1 live_switch=1 code=US index=0' -Start $logUk
Try-Assert -Condition ($okUk -ge 1) -Message "cold-FR: loc live switch ok old=FR(5) new=US(0) reload=1 logged (got $okUk)"
Try-Assert -Condition ($applyUk -eq 1) -Message "cold-FR: config apply language=uk saved=1 live_switch=1 code=US index=0 logged (got $applyUk)"

# Switch back to FR so the cold-boot INI snapshot is restored unchanged.
$logFr = Get-LogCursor
Enter-OptionsFromMain
Shot 'options_root_uk'
Open-OptionsPage -FromRow 1 -ToRow $script:FlowOptionsRows.Sr4Fix -WaitMs 1500
Shot 'sr4fix_uk'
Invoke-LanguageDialogPick -FromCode uk -ToCode fr -ShotPrefix 'pick_fr_back' -SelectWaitMs 2000
Shot 'sr4fix_after_fr'
Start-Sleep -Milliseconds 400
Invoke-Back -WaitMs 1200
Shot 'options_root_after_fr'
Invoke-Back -WaitMs 1100
Shot 'main_menu_after_fr'
$okFr = Count-LogInRange -Pattern 'loc: live switch ok .*old=US\(0\) new=FR\(5\) reload=1' -Start $logFr
$applyFr = Count-LogInRange -Pattern 'config: apply language=fr saved=1 live_switch=1 code=FR index=5' -Start $logFr
Try-Assert -Condition ($okFr -ge 1) -Message "live switch ok old=US(0) new=FR(5) reload=1 logged (got $okFr)"
Try-Assert -Condition ($applyFr -eq 1) -Message "config apply language=fr saved=1 live_switch=1 code=FR index=5 logged (got $applyFr)"
$failN = Count-LogInRange -Pattern 'loc: live switch FAILED|failed: live switch APIs unavailable' -Start $logUk
Try-Assert -Condition ($failN -eq 0) -Message "no live switch FAILED lines (got $failN)"
Assert-IniUnchanged -Snapshot $iniStart -Message 'sr4fix.ini identical to FR cold-boot snapshot after fr->uk->fr'
Assert-CapturesOk -Context 'SC10e'
Note 'SC10e done'

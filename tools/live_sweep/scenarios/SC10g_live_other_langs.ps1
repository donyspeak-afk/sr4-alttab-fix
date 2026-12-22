# SC10g_live_other_langs.ps1 - live engine reload across non-Latin / Latin-extended
# engine locales (R131-B): us -> ru (index 0 -> 12) -> de (12 -> 4) -> us (4 -> 0).
# Runs against a US/EN game at the main menu (cold boot profile en or -GamePid):
#   1. SR4 FIX -> LANGUAGE -> RUSSIAN (row 8 from us row 2 = Up x4): engine reload
#      US(0) -> RU(12) loads charlist_RU.dat (0x4B6590 clears the font caches, then
#      our 0x233A00 font setup rebuilds them), 7/7 DLC tables; captures SR4 FIX,
#      options root, native Display page (Russian) and main menu (ticker).
#   2. SR4 FIX -> LANGUAGE -> DEUTSCH (row 4 from ru row 8 = Up x4): reload RU(12) -> DE(4);
#      captures SR4 FIX, options root and main menu.
#   3. SR4 FIX -> LANGUAGE -> US (row 2 from de row 4 = Up x2): reload DE(4) -> US(0);
#      captures SR4 FIX, options root and main menu.
# Asserts: each live switch logged ok with reload=1, each config apply line logged
#          once, no FAILED lines, INI identical to the start snapshot, captures ok.
# Safety : only language dialog navigation (Up) and Enter; Display is capture-only
#          (Esc back, no F1/F2/Left/Right); never Enter on the main menu except via
#          Enter-OptionsFromMain (Up x3, Enter from row 1).
. (Join-Path $script:SweepLibDir 'scenarios\boot_at_main_menu.ps1') -Language en
. (Join-Path $script:SweepLibDir 'scenarios\flows.ps1')
Note 'SC10g live engine reload: us -> ru(12) -> de(4) -> us without restart'
$iniStart = Get-IniSnapshot
$logAll = Get-LogCursor

function Enter-Sr4FixPage {
    Enter-OptionsFromMain
    Open-OptionsPage -FromRow 1 -ToRow $script:FlowOptionsRows.Sr4Fix -WaitMs 1500
}

# --- 1. us -> ru
Enter-Sr4FixPage
Invoke-LanguageDialogPick -FromCode us -ToCode ru -ShotPrefix 'pick_ru' -SelectWaitMs 2200
Shot 'sr4fix_after_ru'
Start-Sleep -Milliseconds 400
Invoke-Back -WaitMs 1200
Shot 'options_root_after_ru'
Open-OptionsPage -FromRow $script:FlowOptionsRows.Sr4Fix -ToRow $script:FlowOptionsRows.Display -WaitMs 1700
Shot 'display_after_ru'
Invoke-Back -WaitMs 1200
Invoke-Back -WaitMs 1100
Shot 'main_menu_after_ru'

# --- 2. ru -> de
Enter-Sr4FixPage
Shot 'sr4fix_ru'
Invoke-LanguageDialogPick -FromCode ru -ToCode de -ShotPrefix 'pick_de' -SelectWaitMs 2200
Shot 'sr4fix_after_de'
Start-Sleep -Milliseconds 400
Invoke-Back -WaitMs 1200
Shot 'options_root_after_de'
Invoke-Back -WaitMs 1100
Shot 'main_menu_after_de'

# --- 3. de -> us
Enter-Sr4FixPage
Shot 'sr4fix_de'
Invoke-LanguageDialogPick -FromCode de -ToCode us -ShotPrefix 'pick_us' -SelectWaitMs 2200
Shot 'sr4fix_after_us'
Start-Sleep -Milliseconds 400
Invoke-Back -WaitMs 1200
Shot 'options_root_after_us'
Invoke-Back -WaitMs 1100
Shot 'main_menu_after_us'

$okRu = Count-LogInRange -Pattern 'loc: live switch ok .*old=US\(0\) new=RU\(12\) reload=1' -Start $logAll
$okDe = Count-LogInRange -Pattern 'loc: live switch ok .*old=RU\(12\) new=DE\(4\) reload=1' -Start $logAll
$okUs = Count-LogInRange -Pattern 'loc: live switch ok .*old=DE\(4\) new=US\(0\) reload=1' -Start $logAll
Try-Assert -Condition ($okRu -eq 1) -Message "loc live switch ok old=US(0) new=RU(12) reload=1 logged once (got $okRu)"
Try-Assert -Condition ($okDe -eq 1) -Message "loc live switch ok old=RU(12) new=DE(4) reload=1 logged once (got $okDe)"
Try-Assert -Condition ($okUs -eq 1) -Message "loc live switch ok old=DE(4) new=US(0) reload=1 logged once (got $okUs)"
$applyRu = Count-LogInRange -Pattern 'config: apply language=ru saved=1 live_switch=1 code=RU index=12' -Start $logAll
$applyDe = Count-LogInRange -Pattern 'config: apply language=de saved=1 live_switch=1 code=DE index=4' -Start $logAll
$applyUs = Count-LogInRange -Pattern 'config: apply language=us saved=1 live_switch=1 code=US index=0' -Start $logAll
Try-Assert -Condition ($applyRu -eq 1) -Message "config apply language=ru saved=1 live_switch=1 code=RU index=12 logged once (got $applyRu)"
Try-Assert -Condition ($applyDe -eq 1) -Message "config apply language=de saved=1 live_switch=1 code=DE index=4 logged once (got $applyDe)"
Try-Assert -Condition ($applyUs -eq 1) -Message "config apply language=us saved=1 live_switch=1 code=US index=0 logged once (got $applyUs)"
$failN = Count-LogInRange -Pattern 'loc: live switch FAILED|failed: live switch APIs unavailable|rollback' -Start $logAll
Try-Assert -Condition ($failN -eq 0) -Message "no live switch FAILED/rollback lines (got $failN)"
Assert-IniUnchanged -Snapshot $iniStart -Message 'sr4fix.ini identical to start snapshot after us->ru->de->us'
Assert-CapturesOk -Context 'SC10g'
Note 'SC10g done'

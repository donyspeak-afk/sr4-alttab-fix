# SC10_sr4fix_lang_uk.ps1 - cold boot UK: SR4 FIX page + native 10-entry language dialog.
#   1. open SR4 FIX (options root row 5), capture the page
#   2. open the language dialog (Enter on row 1 LANGUAGE; current language uk = row 10 is
#      preselected), capture every one of the 10 entries with Up/Down incl. both wrap moves,
#      press Esc: assert ZERO language writes in the log and INI unchanged
#   3. reopen the dialog, select ENGLISH (row 2 = code us): assert EXACTLY ONE
#      "config: set language=us" line and sr4fix.ini language=us; only "language" changed;
#      capture the redrawn page (R131 live language switch: the screen is the observation)
#   4. reopen again (current us preselected), select back the starting language uk (row 10):
#      assert exactly one "config: set language=uk" line, INI identical to the start snapshot
#
# Static model: language dialog rows = g_lang_defs order (src/sr4_config.c):
#   1 auto, 2 us, 3 fr, 4 de, 5 it, 6 es, 7 pl, 8 ru, 9 jp, 10 uk; wraps; Esc cancels; Enter
#   selects -> Sr4_fix_lang_dialog_cb -> sr4fix_cfg_set("language", code) once -> redraw row 1.
# Start state : cold boot, profile uk (language=uk), main menu top.
# Asserts     : 0 writes on cancel; exactly 1 set line per selection; INI values; INI restored.
. (Join-Path $script:SweepLibDir 'scenarios\boot_at_main_menu.ps1') -Language uk
. (Join-Path $script:SweepLibDir 'scenarios\flows.ps1')
Note 'SC10 SR4 FIX + language dialog UK cold (10 entries Up/Down, cancel, select us, return to uk)'
$iniStart = Get-IniSnapshot
Enter-OptionsFromMain
Open-OptionsPage -FromRow 1 -ToRow $script:FlowOptionsRows.Sr4Fix -WaitMs 1500
Shot 'sr4fix_page_uk'

# ---- 1. dialog tour: all 10 entries, cancel, no write
$logCancel = Get-LogCursor
Tap-Keys 'Enter' -AfterMs 1300
Shot 'language_dialog_open_row10_uk'
Move-Selection -Dir Up -Count 1 -WaitMs 330
Shot 'language_dialog_row09_jp'
Move-Selection -Dir Up -Count 1 -WaitMs 330
Shot 'language_dialog_row08_ru'
Move-Selection -Dir Up -Count 1 -WaitMs 330
Shot 'language_dialog_row07_pl'
Move-Selection -Dir Up -Count 1 -WaitMs 330
Shot 'language_dialog_row06_es'
Move-Selection -Dir Up -Count 1 -WaitMs 330
Shot 'language_dialog_row05_it'
Move-Selection -Dir Up -Count 1 -WaitMs 330
Shot 'language_dialog_row04_de'
Move-Selection -Dir Up -Count 1 -WaitMs 330
Shot 'language_dialog_row03_fr'
Move-Selection -Dir Up -Count 1 -WaitMs 330
Shot 'language_dialog_row02_us'
Move-Selection -Dir Up -Count 1 -WaitMs 330
Shot 'language_dialog_row01_auto'
Move-Selection -Dir Up -Count 1 -WaitMs 330
Shot 'language_dialog_wrap_up_to_row10_uk'
Move-Selection -Dir Down -Count 1 -WaitMs 330
Shot 'language_dialog_wrap_down_to_row01_auto'
Invoke-Back -WaitMs 1000
Shot 'sr4fix_after_dialog_cancel'
$wCancel = Count-LogInRange -Pattern 'config: (apply|set) language=' -Start $logCancel
Try-Assert -Condition ($wCancel -eq 0) -Message "no language write while touring and cancelling the dialog (got $wCancel)"
Assert-IniUnchanged -Snapshot $iniStart -Message 'sr4fix.ini unchanged after cancelled dialog tour'

# ---- 2. select ENGLISH (us): exactly one set line, INI language=us
$logUs = Get-LogCursor
Invoke-LanguageDialogPick -FromCode uk -ToCode us -ShotPrefix 'language_pick_us'
Assert-LanguageWrite -Start $logUs -Code us -Expected 1
$iniNow = Get-Sr4Ini
$diffs = @(Compare-Sr4Ini -Snapshot $iniStart)
Try-Assert -Condition (($diffs.Count -eq 1) -and ($diffs[0] -match '^language:')) -Message ("only 'language' changed in sr4fix.ini after selecting us (diffs: " + ($diffs -join '; ') + ")")
Note ("screen observed after selecting us: sr4fix.ini language=$($iniNow['language']); R131-B live language switch observation: sr4_config.c reloads the engine tables live (log: config: apply language=us saved=1 live_switch=... code=... index=...) and SR4 FIX redraws; the next shots show what actually changed on screen")

# ---- 3. return to the starting language uk: exactly one set line, INI identical to start
$logUk = Get-LogCursor
Invoke-LanguageDialogPick -FromCode us -ToCode uk -ShotPrefix 'language_pick_uk'
Assert-LanguageWrite -Start $logUk -Code uk -Expected 1
Assert-IniUnchanged -Snapshot $iniStart -Message 'sr4fix.ini identical to the start snapshot after returning the language to uk'

Invoke-Back -WaitMs 1300
Shot 'options_root_back'
Invoke-Back -WaitMs 1100
Shot 'main_menu_back'
Assert-CapturesOk -Context 'SC10 uk'
Note 'SC10 UK done'

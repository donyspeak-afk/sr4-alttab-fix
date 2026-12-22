# SC18_dialog_showcase_uk.ps1 - cold boot UK: native dialog showcase, all dialogs cancelled.
#   1. F1 on Gameplay (restore-defaults confirmation, default highlight 1 = NO): capture,
#      Down x1, Up x1, Esc cancels (confirmation back returns result 1 = NO)
#   2. F1 on Display (auto-detect confirmation, default 1 = NO): capture, Down x1, Up x1,
#      Esc cancels.  Esc on Display pops cleanly (Setting_changed is still false: nothing
#      was pressed on any Display row)
#   3. native language dialog on SR4 FIX (Enter on row 1 LANGUAGE, current uk preselected):
#      capture, Down x1, Up x1, Esc cancels without a config write
#   4. Esc root -> main menu after each visit.
# NEVER presses Enter on an open dialog (never accepts), never Up+Enter, never quits.
#
# Start state : cold boot, profile uk, main menu top.
# Safety      : all dialogs cancelled with Esc; no toggle/slider/row value touched on Display.
# Asserts     : INI unchanged, zero language writes, captures non-blank.
. (Join-Path $script:SweepLibDir 'scenarios\boot_at_main_menu.ps1') -Language uk
. (Join-Path $script:SweepLibDir 'scenarios\flows.ps1')
Note 'SC18 dialog showcase UK cold (F1 on Gameplay, F1 on Display, native language dialog; all cancelled with Esc)'
$iniBefore = Get-IniSnapshot
$logPos = Get-LogCursor

Enter-OptionsFromMain
Shot 'options_root'
Open-OptionsPage -FromRow 1 -ToRow $script:FlowOptionsRows.Gameplay -WaitMs 1500
Shot 'gameplay_top_row1'
Tap-Keys 'F1' -AfterMs 950
Shot 'gameplay_f1_dialog_default_no'
Move-Selection -Dir Down -Count 1 -WaitMs 450
Shot 'gameplay_f1_dialog_second_option'
Move-Selection -Dir Up -Count 1 -WaitMs 450
Shot 'gameplay_f1_dialog_default_no_again'
Invoke-Back -WaitMs 950
Shot 'gameplay_f1_dialog_cancelled'
Invoke-Back -WaitMs 1300
Shot 'options_root_after_gameplay_row2'

# options root restored row 2 -> row 3 Display
Open-OptionsPage -FromRow 2 -ToRow $script:FlowOptionsRows.Display -WaitMs 1600
Shot 'display_top_row1'
Tap-Keys 'F1' -AfterMs 950
Shot 'display_f1_autodetect_dialog_default_no'
Move-Selection -Dir Down -Count 1 -WaitMs 450
Shot 'display_f1_dialog_second_option'
Move-Selection -Dir Up -Count 1 -WaitMs 450
Shot 'display_f1_dialog_default_no_again'
Invoke-Back -WaitMs 950
Shot 'display_f1_dialog_cancelled'
Note 'Esc on Display with Setting_changed=false must pop directly to the options root (no MENU_CHANGES_MADE dialog)'
Invoke-Back -WaitMs 1400
Shot 'options_root_after_display_row3'
Invoke-Back -WaitMs 1100
Shot 'main_menu_back'

# second visit: SR4 FIX -> native language dialog (cancel only)
Enter-OptionsFromMain
Open-OptionsPage -FromRow 1 -ToRow $script:FlowOptionsRows.Sr4Fix -WaitMs 1500
Shot 'sr4fix_page'
Tap-Keys 'Enter' -AfterMs 1250
Shot 'language_dialog_open_row10_uk'
Move-Selection -Dir Down -Count 1 -WaitMs 400
Shot 'language_dialog_down1_wrap_row01_auto'
Move-Selection -Dir Up -Count 1 -WaitMs 400
Shot 'language_dialog_up1_back_row10_uk'
Invoke-Back -WaitMs 1000
Shot 'sr4fix_after_language_cancel'
$wCancel = Count-LogInRange -Pattern 'config: (apply|set) language=' -Start $logPos
Try-Assert -Condition ($wCancel -eq 0) -Message "no language write during dialog showcase (got $wCancel)"

Invoke-Back -WaitMs 1200
Shot 'options_root_back'
Invoke-Back -WaitMs 1100
Shot 'main_menu_returned'

Assert-IniUnchanged -Snapshot $iniBefore -Message 'INI unchanged after dialog showcase (all dialogs cancelled)'
Assert-CapturesOk -Context 'SC18'
Note 'SC18 done'

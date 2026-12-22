# SC02_main_menu_walk_uk_cold.ps1 - cold boot UK: walk the 6 main menu rows, then open
# Settings -> SR4 FIX page -> native language dialog, cancel with Esc, return to the main menu.
#
# Start state : cold boot, profile uk, main menu top.
# Safety      : no Enter on row 6 (QUIT), no Esc on the main menu top, dialog cancelled (no write).
# Asserts     : INI unchanged, no "config: set language=" log line during dialog visit.
. (Join-Path $script:SweepLibDir 'scenarios\boot_at_main_menu.ps1') -Language uk
. (Join-Path $script:SweepLibDir 'scenarios\flows.ps1')
Note 'SC02 main menu walk UK cold + options root + SR4 FIX page + language dialog (cancel)'
$iniBefore = Get-IniSnapshot

Shot 'main_menu_row1'
Move-Selection -Dir Down -Count 1
Shot 'main_menu_row2'
Move-Selection -Dir Down -Count 1
Shot 'main_menu_row3_coop'
Move-Selection -Dir Down -Count 1
Shot 'main_menu_row4_settings'
Move-Selection -Dir Down -Count 1
Shot 'main_menu_row5_extras'
Move-Selection -Dir Down -Count 1
Shot 'main_menu_row6_quit'
Move-Selection -Dir Down -Count 1
Shot 'main_menu_wrap_to_row1'

# row 1 is highlighted again -> main menu -> options root (row 1 Controls)
Enter-OptionsFromMain
Shot 'options_root'

# options root row 5 = SR4 FIX (Down x4 from row 1)
Open-OptionsPage -FromRow 1 -ToRow $script:FlowOptionsRows.Sr4Fix -WaitMs 1500
Shot 'sr4fix_page_uk'

# row 1 LANGUAGE -> native 10-entry language dialog
$logPos = Get-LogCursor
Tap-Keys 'Enter' -AfterMs 1100
Shot 'language_dialog_open'
Move-Selection -Dir Up -Count 1 -WaitMs 350
Shot 'language_dialog_up1'
Invoke-Back -WaitMs 900
Shot 'sr4fix_page_after_dialog_cancel'

$setCount = Count-LogInRange -Pattern 'config: (apply|set) language=' -Start $logPos
Try-Assert -Condition ($setCount -eq 0) -Message "no language write logged while opening/navigating/cancelling the dialog (got $setCount)"
Assert-IniUnchanged -Snapshot $iniBefore -Message 'INI unchanged after cancelled language dialog'

Invoke-Back -WaitMs 1100
Shot 'options_root_back'
Invoke-Back -WaitMs 1100
Shot 'main_menu_returned'
Assert-CapturesOk -Context 'SC02'
Note 'SC02 done (back at main menu, selection row 1)'

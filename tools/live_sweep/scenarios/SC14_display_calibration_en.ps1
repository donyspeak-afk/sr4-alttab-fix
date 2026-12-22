# SC14_display_calibration_en.ps1 - cold boot EN: Display -> calibration page.
#   1. options root row 3 = Display; row 1 is selected on entry
#   2. Up x1 wraps the 14/15-row list to its LAST row = brightness (MENU_DISPLAY_BRIGHTNESS)
#   3. Enter on brightness pushes pause_options_display_cal (on PC the calibration list has
#      only the brightness slider; the gamma row is non-PC only)
#   4. cycle the brightness slider Left then Right (clamp-safe helper: if the slider is at its
#      minimum Left is a no-op and the helper presses one corrective Left)
#   5. F1 -> restore-defaults confirmation dialog (options_display_cal_button_x, default NO):
#      capture, Esc cancels (confirmation back returns result 1 = NO, no change)
#   6. Esc on calibration (options_display_cal_button_b: accepts the restored values and pops)
#      -> back on Display
#   7. IMPORTANT static finding: options_display_button_a() calls options_display_nav_right()
#      BEFORE handling ID_BRIGHTNESS, and options_display_nav_left_or_right() sets
#      Setting_changed = true unconditionally (pause_options_display_pc.lua:666).  So after
#      returning from calibration, Esc on Display opens the MENU_CHANGES_MADE dialog
#      {0 APPLY, 1 MENU_DISCARD, 2 CANCEL} with default = CANCEL (2), back_option 2.
#      The scenario captures that dialog, moves Up x1 to MENU_DISCARD (1) and presses Enter:
#      options_display_accept_cancel(1) discards and pops to the options root WITHOUT applying
#      or saving any display change.
#   8. Esc on the options root -> main menu.
#
# Start state : cold boot, profile en, main menu top.
# Safety      : no F2, no APPLY option, slider restored before leaving calibration.
# Asserts     : INI unchanged, no language writes, slider restore (visual heuristic), no blanks.
. (Join-Path $script:SweepLibDir 'scenarios\boot_at_main_menu.ps1') -Language en
. (Join-Path $script:SweepLibDir 'scenarios\flows.ps1')
Note 'SC14 Display calibration EN cold (brightness row, Left/Right restore, F1 dialog cancel, discard changes, back)'
$iniBefore = Get-IniSnapshot
$logPos = Get-LogCursor
Enter-OptionsFromMain
Open-OptionsPage -FromRow 1 -ToRow $script:FlowOptionsRows.Display -WaitMs 1600
Shot 'display_top_row01'

# Up from row 1 wraps to the last row = brightness (row 14, or row 15 with display-index row)
Move-Selection -Dir Up -Count 1 -WaitMs 550
Shot 'display_brightness_last_row_selected'

Step 'Enter on brightness -> pause_options_display_cal'
Tap-Keys 'Enter' -AfterMs 1700
Shot 'display_cal_top'

# brightness slider (single row on PC)
Invoke-SliderRestoreCycle -Tag 'display_cal_brightness' -Label 'display calibration brightness slider (0..100)'

# F1 = restore defaults confirmation (dialog_box_confirmation default NO); Esc cancels
Step 'F1 on calibration: restore-defaults confirmation dialog'
Tap-Keys 'F1' -AfterMs 1000
Shot 'display_cal_f1_restore_defaults_dialog'
Tap-Keys 'Esc' -AfterMs 900
Shot 'display_cal_f1_dialog_cancelled'

# Esc on calibration -> back to Display (accepts the restored values)
Invoke-Back -WaitMs 1400
Shot 'display_after_cal_return'
Note 'back on Display after calibration; Esc now opens MENU_CHANGES_MADE because Enter on brightness ran options_display_nav_right() and set Setting_changed=true (static)'

# Esc on Display -> MENU_CHANGES_MADE dialog (default CANCEL = 2, back_option = 2)
Invoke-Back -WaitMs 1100
Shot 'display_changes_made_dialog'
# choose MENU_DISCARD (index 1): Up x1 from default CANCEL (2)
Step 'changes dialog: Up x1 (CANCEL -> MENU_DISCARD), Enter selects MENU_DISCARD'
Tap-Keys 'Up' -AfterMs 500
Shot 'display_changes_dialog_discard_selected'
Tap-Keys 'Enter' -AfterMs 1500
Shot 'options_root_after_discard'

Invoke-Back -WaitMs 1100
Shot 'main_menu_back'
$langWrites = Count-LogInRange -Pattern 'config: (apply|set) language=' -Start $logPos
Try-Assert -Condition ($langWrites -eq 0) -Message "no language write during calibration sweep (got $langWrites)"
Assert-IniUnchanged -Snapshot $iniBefore -Message 'INI unchanged after calibration sweep (nothing applied)'
Assert-CapturesOk -Context 'SC14'
Note 'SC14 done (display changes discarded, no F2/APPLY)'

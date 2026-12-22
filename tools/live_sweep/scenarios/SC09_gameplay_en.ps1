# SC09_gameplay_en.ps1 - cold boot EN: options root row 2 (Gameplay; pause_options_difficulty
# in normal mode): 7 rows top-to-bottom with tooltips, wrap check, cycle the Difficulty
# toggle (Right then Left restore), cycle the Radio toggle (row 4; Right then Left restore),
# F1 restore-defaults dialog + Esc cancel, Esc back to the options root, Esc to main menu.
#
# Static row map (unpatched pause_options_difficulty.lua, PC): 1 MENU_DIFFICULTY (toggle),
#   2 MENU_AIRPLANE_HANDLING, 3 MENU_CONTROLS_SUBTITLES, 4 MENU_AUDIO_RADIO, 5 MINIMAP_VIEW,
#   6 PLT_MENU_PAUSE_FOCUS, 7 SHOW_FILM_GRAIN.  Every row has a tooltip.
#   Enter on Gameplay also acts as nav_right (not used here).  F1 = options_difficulty_button_x
#   -> dialog_box_confirmation(OPTIONS_MENU_DEFAULTS_TITLE, ..., "options_difficulty_revert",
#   default=1 -> NO highlighted); Esc cancels.
#
# Start state : cold boot, profile en, main menu top.
# Safety      : toggles restore the original option (toggles wrap); F1 dialog cancelled; no
#               confirmations accepted.
# Asserts     : INI unchanged, no blank frames.
. (Join-Path $script:SweepLibDir 'scenarios\boot_at_main_menu.ps1') -Language en
. (Join-Path $script:SweepLibDir 'scenarios\flows.ps1')
Note 'SC09 gameplay EN cold (options root row 2, 7 rows + tooltips)'
$iniBefore = Get-IniSnapshot

Enter-OptionsFromMain
Shot 'options_root_gameplay_row2_selected'
Open-OptionsPage -FromRow 1 -ToRow $script:FlowOptionsRows.Gameplay -WaitMs 1500
Shot 'gameplay_top_row1_difficulty'

Move-Selection -Dir Down -Count 1
Shot 'gameplay_row2_airplane_handling'
Move-Selection -Dir Down -Count 1
Shot 'gameplay_row3_subtitles'
Move-Selection -Dir Down -Count 1
Shot 'gameplay_row4_radio'
Move-Selection -Dir Down -Count 1
Shot 'gameplay_row5_minimap_view'
Move-Selection -Dir Down -Count 1
Shot 'gameplay_row6_pause_focus'
Move-Selection -Dir Down -Count 1
Shot 'gameplay_row7_film_grain'

# row 7 -> row 1 (list wraps)
Move-Selection -Dir Down -Count 1
Shot 'gameplay_wrap_row1'

# Difficulty toggle: Right then Left (toggle wraps -> original option restored)
Tap-Keys 'Right' -AfterMs 480
Shot 'gameplay_difficulty_right'
Tap-Keys 'Left' -AfterMs 480
Shot 'gameplay_difficulty_left_restored'

# Radio toggle = row 4 (Down x3 from row 1): Right then Left
Move-Selection -Dir Down -Count 3
Shot 'gameplay_row4_radio_selected'
Tap-Keys 'Right' -AfterMs 480
Shot 'gameplay_radio_right'
Tap-Keys 'Left' -AfterMs 480
Shot 'gameplay_radio_left_restored'

# F1 = restore defaults confirmation (default highlight NO); Esc cancels, never Enter
Tap-Keys 'F1' -AfterMs 900
Shot 'gameplay_f1_restore_defaults_dialog'
Tap-Keys 'Esc' -AfterMs 800
Shot 'gameplay_f1_dialog_cancelled'

Assert-IniUnchanged -Snapshot $iniBefore -Message 'INI unchanged after gameplay toggle cycles and cancelled F1 dialog'

# Esc on Gameplay accepts the (restored) options and pops back to the options root (row 2)
Invoke-Back -WaitMs 1300
Shot 'options_root_back'
Invoke-Back -WaitMs 1100
Shot 'main_menu_back'

Assert-IniUnchanged -Snapshot $iniBefore -Message 'INI unchanged after leaving Gameplay'
Assert-CapturesOk -Context 'SC09'
Note 'SC09 done'

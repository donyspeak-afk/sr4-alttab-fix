# SC08_controls_remap_en.ps1 - cold boot EN: options root row 1 (Controls; on PC this pushes
# pause_options_mouse, header MOUSE_TITLE), capture the top and all 8 rows, cycle one toggle
# (Right then Left) and one slider (Left then Right), F1 restore-defaults dialog + Esc cancel,
# then open row 1 REMAP (pause_options_remap): category list, Enter on category 1 (safe,
# TYPE_BUTTON) -> action list captured with Down only (no Enter on any remap row), F1 dialog
# + Esc cancel, Esc back to categories, Esc to Controls, Esc to options root, Esc to main menu.
#
# Static row map (pause_options_mouse.lua, PC): 1 MENU_OPTIONS_REMAP (button), 2 INVERT_Y
#   (toggle NO/YES), 3 INVERT_X (toggle), 4 INVERT_AIRCRAFT_PITCH (toggle), 5 VERT_SENS
#   (slider 0..100), 6 HORIZ_SENS (slider 0..100), 7 VEHICLE_CAMERA_SNAP (toggle x3),
#   8 MENU_CONTROLLER_OPTIONS (button -> pause_options_controls gamepad page; not pressed).
# Control Schemes (pause_ctrl_scheme) is NOT reachable from the PC options root: the patched
# options root only adds MOUSE, DIFFICULTY(=Gameplay), DISPLAY, AUDIO, SR4FIX on PC
# (ID_CONTROL_CONFIG is never added to Data on PC) -> recorded as SKIP.
#
# Start state : cold boot, profile en, main menu top.
# Safety      : no Enter on remap action rows, no Enter on row 8 (controller options),
#               F1 dialogs cancelled with Esc, nothing confirmed.
# Asserts     : INI unchanged, no language writes, no blank frames.
. (Join-Path $script:SweepLibDir 'scenarios\boot_at_main_menu.ps1') -Language en
. (Join-Path $script:SweepLibDir 'scenarios\flows.ps1')
Note 'SC08 controls/remap EN cold (options root row 1)'
$iniBefore = Get-IniSnapshot

Enter-OptionsFromMain
Shot 'options_root_controls_selected'
Open-OptionsPage -FromRow 1 -ToRow 1 -WaitMs 1500
Shot 'controls_top'

Move-Selection -Dir Down -Count 1
Shot 'controls_row2_invert_y'
Move-Selection -Dir Down -Count 1
Shot 'controls_row3_invert_x'
Move-Selection -Dir Down -Count 1
Shot 'controls_row4_aircraft_pitch'
Move-Selection -Dir Down -Count 1
Shot 'controls_row5_vert_sensitivity'
Move-Selection -Dir Down -Count 1
Shot 'controls_row6_horiz_sensitivity'
Move-Selection -Dir Down -Count 1
Shot 'controls_row7_vehicle_camera_snap'
Move-Selection -Dir Down -Count 1
Shot 'controls_row8_controller_options'

# row 8 -> row 3 (Invert X toggle): Up x5.  Toggles wrap on Left/Right -> Right then Left restores.
Move-Selection -Dir Up -Count 5
Shot 'controls_row3_toggle_selected'
Tap-Keys 'Right' -AfterMs 480
Shot 'controls_toggle_right'
Tap-Keys 'Left' -AfterMs 480
Shot 'controls_toggle_left_restored'

# row 3 -> row 5 (vertical sensitivity slider 0..100; clamp: Left then Right restores unless at 0)
Move-Selection -Dir Down -Count 2
Shot 'controls_row5_slider_selected'
Tap-Keys 'Left' -AfterMs 480
Shot 'controls_slider_left'
Tap-Keys 'Right' -AfterMs 480
Shot 'controls_slider_right_restored'

# F1 = restore defaults confirmation dialog (options_mouse_button_x); Esc cancels (never Enter)
Tap-Keys 'F1' -AfterMs 900
Shot 'controls_f1_restore_defaults_dialog'
Tap-Keys 'Esc' -AfterMs 800
Shot 'controls_f1_dialog_cancelled'

Assert-IniUnchanged -Snapshot $iniBefore -Message 'INI unchanged after controls toggle/slider cycles and cancelled F1 dialog'

# row 5 -> row 1 (REMAP button): Up x4, Enter pushes pause_options_remap (category list)
Move-Selection -Dir Up -Count 4
Shot 'controls_row1_remap_selected'
Tap-Keys 'Enter' -AfterMs 1300
Shot 'remap_categories_top'
Move-Selection -Dir Down -Count 1
Shot 'remap_categories_row2'
Move-Selection -Dir Up -Count 1
Shot 'remap_categories_row1_again'

# Enter on category row 1 (TYPE_BUTTON -> opens the action binding list; safe, no rebind)
Tap-Keys 'Enter' -AfterMs 900
Shot 'remap_actions_top'
Move-Selection -Dir Down -Count 1
Shot 'remap_action_row2'
Move-Selection -Dir Down -Count 1
Shot 'remap_action_row3'
Move-Selection -Dir Down -Count 1
Shot 'remap_action_row4'
Move-Selection -Dir Down -Count 1
Shot 'remap_action_row5'
Move-Selection -Dir Down -Count 1
Shot 'remap_action_row6'

# F1 in remap = restore all defaults confirmation (default highlight is YES -> never Enter)
Tap-Keys 'F1' -AfterMs 900
Shot 'remap_f1_restore_all_dialog'
Tap-Keys 'Esc' -AfterMs 800
Shot 'remap_f1_dialog_cancelled'

# Esc in the action list returns to the category list inside remap (no screen pop)
Invoke-Back -WaitMs 900
Shot 'remap_back_to_categories'
# Esc on the category list pops back to the Controls page (selection restored to row 1 REMAP)
Invoke-Back -WaitMs 1200
Shot 'controls_back_from_remap'
# Esc on Controls pops back to the options root (row 1 restored)
Invoke-Back -WaitMs 1200
Shot 'options_root_after_controls'
# Esc on the options root returns to the main menu
Invoke-Back -WaitMs 1100
Shot 'main_menu_back'

Skip-Step 'SC08 Control Schemes (pause_ctrl_scheme) is not reachable from the PC options root (no root row maps to ID_CONTROL_CONFIG on PC); not captured live'
Assert-IniUnchanged -Snapshot $iniBefore -Message 'INI unchanged after controls/remap sweep'
Assert-CapturesOk -Context 'SC08'
Note 'SC08 done'

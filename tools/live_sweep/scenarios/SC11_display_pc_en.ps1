# SC11_display_pc_en.ps1 - cold boot EN: Display PC page (options root row 3), CAPTURE-ONLY.
# 14 rows (or 15 when PC DX11 + more than one display: first row PLT_MENU_DISPLAY_INDEX);
# 10 rows are visible at once (Max_visible = 10), the list scrolls on rows 11+.
# Captures the top, every row down to the bottom (row 14 = brightness, or row 15 when the
# extra display-index row is present) and one extra Down to show the wrap back to the top.
# NEVER presses Left/Right/Enter on any row and NEVER presses F2 (apply): no display value
# is changed, Setting_changed stays false, so Esc pops straight back to the options root.
#
# Static model (pause_options_display_pc.lua build_list): rows 1..13 are toggles
#   (display index [conditional], aspect, resolution, display mode, preset, AA, texture
#   filter, scene detail, lighting, shadows, reflections, post-processing, ambient occlusion,
#   vsync) and the LAST row is MENU_DISPLAY_BRIGHTNESS (TYPE_BUTTON -> calibration).
# Start state : cold boot, profile en, main menu top.
# Asserts     : INI unchanged, no language writes, no blank frames.
. (Join-Path $script:SweepLibDir 'scenarios\boot_at_main_menu.ps1') -Language en
. (Join-Path $script:SweepLibDir 'scenarios\flows.ps1')
Note 'SC11 Display PC EN cold (capture-only, 10 visible rows, scroll to bottom, no Left/Right/Enter/F2)'
$iniBefore = Get-IniSnapshot
$logPos = Get-LogCursor
Enter-OptionsFromMain
Open-OptionsPage -FromRow 1 -ToRow $script:FlowOptionsRows.Display -WaitMs 1600
Shot 'display_top_row01'
for ($i = 2; $i -le 15; $i++) {
    Move-Selection -Dir Down -Count 1 -WaitMs 430
    Shot ("display_row{0:D2}" -f $i)
}
# 14-row layout: the loop above already wrapped (row15 shot = row 1 again) and this Down
# lands on row 2.  15-row layout: row15 was the bottom (brightness) and this Down wraps to row 1.
Move-Selection -Dir Down -Count 1 -WaitMs 500
Shot 'display_after_extra_down_wrap_check'
Note 'launch layout note: row14 is brightness on a 14-row list; with the optional first PLT_MENU_DISPLAY_INDEX row (DX11 + multi-display) row15 is brightness. No value was changed; Esc below must pop without a changes dialog.'
Invoke-Back -WaitMs 1400
Shot 'options_root_back'
Invoke-Back -WaitMs 1100
Shot 'main_menu_back'
$langWrites = Count-LogInRange -Pattern 'config: (apply|set) language=' -Start $logPos
Try-Assert -Condition ($langWrites -eq 0) -Message "no language write during Display capture (got $langWrites)"
Assert-IniUnchanged -Snapshot $iniBefore -Message 'INI unchanged after Display PC capture-only sweep (EN)'
Assert-CapturesOk -Context 'SC11'
Note 'SC11 done (read-only; never pressed F2/LMB/Enter/Left/Right on Display)'

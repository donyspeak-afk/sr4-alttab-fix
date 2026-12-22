# SC12_display_pc_uk.ps1 - cold boot UK: Display PC page (options root row 3), CAPTURE-ONLY.
# Same navigation as SC11 but with the Ukrainian UI (R131-A overlap check: scrolled rows must
# stay inside the list clip, not draw over the tooltip/hint bar - screenshots show whether the
# fix holds; no OCR here).
# 14 rows (or 15 when PC DX11 + more than one display); 10 visible; captures top + every row
# + wrap.  NEVER presses Left/Right/Enter on any row and NEVER presses F2 (apply).
#
# Static model (pause_options_display_pc.lua build_list): rows 1..13 toggles (optional display
#   index first), LAST row = MENU_DISPLAY_BRIGHTNESS.
# Start state : cold boot, profile uk, main menu top.
# Asserts     : INI unchanged, no language writes, no blank frames.
. (Join-Path $script:SweepLibDir 'scenarios\boot_at_main_menu.ps1') -Language uk
. (Join-Path $script:SweepLibDir 'scenarios\flows.ps1')
Note 'SC12 Display PC UK cold (capture-only, 10 visible rows, scroll to bottom, no Left/Right/Enter/F2)'
$iniBefore = Get-IniSnapshot
$logPos = Get-LogCursor
Enter-OptionsFromMain
Open-OptionsPage -FromRow 1 -ToRow $script:FlowOptionsRows.Display -WaitMs 1600
Shot 'display_top_row01_uk'
for ($i = 2; $i -le 15; $i++) {
    Move-Selection -Dir Down -Count 1 -WaitMs 430
    Shot ("display_row{0:D2}_uk" -f $i)
}
Move-Selection -Dir Down -Count 1 -WaitMs 500
Shot 'display_after_extra_down_wrap_check_uk'
Note 'layout note: row14 is brightness on a 14-row list; with the optional first PLT_MENU_DISPLAY_INDEX row (DX11 + multi-display) row15 is brightness. No value was changed; Esc below must pop without a changes dialog.'
Invoke-Back -WaitMs 1400
Shot 'options_root_back_uk'
Invoke-Back -WaitMs 1100
Shot 'main_menu_back_uk'
$langWrites = Count-LogInRange -Pattern 'config: (apply|set) language=' -Start $logPos
Try-Assert -Condition ($langWrites -eq 0) -Message "no language write during Display capture (got $langWrites)"
Assert-IniUnchanged -Snapshot $iniBefore -Message 'INI unchanged after Display PC capture-only sweep (UK)'
Assert-CapturesOk -Context 'SC12'
Note 'SC12 done (read-only; never pressed F2/LMB/Enter/Left/Right on Display)'

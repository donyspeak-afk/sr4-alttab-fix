# SC21_r133_fullua_pages_uk.ps1 - r133 full Ukrainian runtime table live check (UK cold boot).
# Captures the main menu and every native options page in Ukrainian (labels, descriptions,
# values) to prove the full-corpus table replaces the old 454-tag fallbacks, and re-checks
# the overlay clip fix on the scrolled native Display page.
#
# Start state : cold boot, profile uk (language=uk), main menu top, 1280x720 windowed clone.
# Safety      : capture-only navigation (Down/Up/Esc); never Enter/Left/Right inside pages;
#               never F2; never Esc on the main menu top.
# Asserts     : INI unchanged, no language writes, captures non-blank.
. (Join-Path $script:SweepLibDir 'scenarios\boot_at_main_menu.ps1') -Language uk
. (Join-Path $script:SweepLibDir 'scenarios\flows.ps1')
Note 'SC21 r133 full-UA pages UK (main menu, options root, Controls/Gameplay/Display/Audio/SR4 FIX capture-only)'
$iniStart = Get-IniSnapshot
$logPos = Get-LogCursor

Shot 'main_menu_uk_r133' -SettleMs 350
Enter-OptionsFromMain
Shot 'options_root_uk_r133' -SettleMs 300

# 1 Controls page (root row 1)
Open-OptionsPage -FromRow 1 -ToRow 1 -WaitMs 1500
Shot 'controls_uk_top'
for ($i = 2; $i -le 6; $i++) { Move-Selection -Dir Down -Count 1 -WaitMs 430; Shot ("controls_uk_row{0:D2}" -f $i) }
Invoke-Back -WaitMs 1200
Shot 'options_root_after_controls'

# 2 Gameplay page (root row 2)
Open-OptionsPage -FromRow 1 -ToRow $script:FlowOptionsRows.Gameplay -WaitMs 1500
Shot 'gameplay_uk_top'
for ($i = 2; $i -le 6; $i++) { Move-Selection -Dir Down -Count 1 -WaitMs 450; Shot ("gameplay_uk_row{0:D2}" -f $i) }
Invoke-Back -WaitMs 1200
Shot 'options_root_after_gameplay'

# 3 Display page (root row 3) - capture-only, scroll through all rows (overlay clip check UK)
Open-OptionsPage -FromRow $script:FlowOptionsRows.Gameplay -ToRow $script:FlowOptionsRows.Display -WaitMs 1600
Shot 'display_uk_top'
for ($i = 2; $i -le 14; $i++) { Move-Selection -Dir Down -Count 1 -WaitMs 430; Shot ("display_uk_row{0:D2}" -f $i) }
Move-Selection -Dir Down -Count 1 -WaitMs 450
Shot 'display_uk_after_extra_down'
Invoke-Back -WaitMs 1400
Shot 'options_root_after_display'

# 4 Audio page (root row 4)
Open-OptionsPage -FromRow $script:FlowOptionsRows.Display -ToRow $script:FlowOptionsRows.Audio -WaitMs 1500
Shot 'audio_uk_top'
for ($i = 2; $i -le 6; $i++) { Move-Selection -Dir Down -Count 1 -WaitMs 430; Shot ("audio_uk_row{0:D2}" -f $i) }
Invoke-Back -WaitMs 1200
Shot 'options_root_after_audio'

# 5 SR4 FIX page (root row 5)
Open-OptionsPage -FromRow $script:FlowOptionsRows.Audio -ToRow $script:FlowOptionsRows.Sr4Fix -WaitMs 1500
Shot 'sr4fix_uk_top'
Move-Selection -Dir Down -Count 1 -WaitMs 520
Shot 'sr4fix_uk_row2_tooltip'
Move-Selection -Dir Down -Count 1 -WaitMs 520
Shot 'sr4fix_uk_row3_tooltip'
Invoke-Back -WaitMs 1200
Shot 'options_root_after_sr4fix'

Invoke-Back -WaitMs 1100
Shot 'main_menu_uk_back'
$langWrites = (Get-LogLinesInRange -Pattern 'config: (apply|set) language=' -Start $logPos).Count
Try-Assert -Condition ($langWrites -eq 0) -Message ("no language writes during full-UA capture tour (got {0})" -f $langWrites)
Assert-IniUnchanged -Snapshot $iniStart -Message 'sr4fix.ini unchanged after full-UA capture tour'
Assert-CapturesOk -Context 'SC21'
Note 'SC21 done'

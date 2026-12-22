# SC01_main_menu_walk_en.ps1 - cold boot EN, walk all 6 main menu rows top-to-bottom,
# verify wrap at both ends (Down from row 6 -> row 1, Up from row 1 -> row 6).
#
# Start state : cold boot, profile en (language=us), main menu top.
# Safety      : navigation keys only (Down/Up).  NO Enter, NO Esc on the main menu top.
# Asserts     : INI untouched; no blank frames.
. (Join-Path $script:SweepLibDir 'scenarios\boot_at_main_menu.ps1') -Language en
. (Join-Path $script:SweepLibDir 'scenarios\flows.ps1')
Note 'SC01 main menu walk EN cold (6 rows; wrap; no Enter/Esc)'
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
Move-Selection -Dir Up -Count 1
Shot 'main_menu_wrap_to_row6'

Assert-IniUnchanged -Snapshot $iniBefore -Message 'INI unchanged by main menu walk'
Assert-CapturesOk -Context 'SC01'
Note 'SC01 done (selection left at row 6; read-only)'

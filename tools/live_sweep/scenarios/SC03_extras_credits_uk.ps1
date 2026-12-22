# SC03_extras_credits_uk.ps1 - cold boot UK: main menu EXTRAS (2nd row from the
# bottom: row 5 with a save/Continue row, row 4 on the 5-row offline clone layout),
# extras submenu, Credits start / mid (2 s) / speed-up (Down = faster), Esc back twice.
#
# Start state : cold boot, profile uk, main menu top (selection resets to row 1).
# Safety      : never use an absolute Down/Enter path on the main menu: the clone has
#               a 5-row layout without Continue, where Down x4 lands on QUIT.  Up x2
#               from row 1 wraps Quit -> Extras on BOTH layouts (Up never confirms).
#               Credits exited with Esc (credits_button_b); no Enter on dialog buttons.
# Asserts     : INI unchanged; no blank frames.
# NOTE: main_menu_extras rows (static): 1 OPTIONS, 2 CREDITS, 3 DIGITAL MANUAL.
#       Credits input map (static): select and back both exit; key_down = faster, key_up = slower.
. (Join-Path $script:SweepLibDir 'scenarios\boot_at_main_menu.ps1') -Language uk
. (Join-Path $script:SweepLibDir 'scenarios\flows.ps1')
Note 'SC03 extras/credits UK cold (main menu Extras = 2nd from bottom)'
$iniBefore = Get-IniSnapshot

# 2nd row from the bottom = Extras on 5-row and 6-row main menus (Up wraps: row1 -> Quit -> Extras)
Move-Selection -Dir Up -Count 2
Shot 'main_menu_extras_selected'
Tap-Keys 'Enter' -AfterMs 1200
Shot 'extras_submenu'

# row 1 OPTIONS selected on entry; Down x1 -> row 2 CREDITS
Move-Selection -Dir Down -Count 1
Shot 'extras_credits_selected'
Tap-Keys 'Enter' -AfterMs 1300
Shot 'credits_start'
Wait-Ms 2000
Shot 'credits_mid_2s'
Tap-Key -Name 'Down' -Count 4 -GapMs 120
Wait-Ms 700
Shot 'credits_faster'
Invoke-Back -WaitMs 1100
Shot 'extras_after_credits'
Invoke-Back -WaitMs 1100
Shot 'main_menu_returned'

Assert-IniUnchanged -Snapshot $iniBefore -Message 'INI unchanged after extras/credits'
Assert-CapturesOk -Context 'SC03'
Note 'SC03 done'

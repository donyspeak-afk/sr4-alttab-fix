# r131_display_scroll.ps1 — reproduce the Ukrainian DISPLAY options overflow (rows 11-14
# clipped by list_clip) and capture the whole page while scrolling.
# Assumes the game is at the MAIN MENU (fresh boot: use boot_at_main_menu_uk.ps1 or the
# runner suite which boots with the right INI).  Works for any language (labels differ).
#
# Expected main menu (UK, 6 items): ПРОДОВЖИТИ, КАМПАНІЯ, КООПЕРАТИВНА КАМПАНІЯ,
#   НАЛАШТУВАННЯ, ДОДАТКОВО, ВИЙТИ З ГРИ  -> Down x3, Enter = НАЛАШТУВАННЯ
# Options list (5 items): КЕРУВАННЯ, ГЕЙМПЛЕЙ, ДИСПЛЕЙ (row 3), ЗВУК, SR4 FIX
#   -> Down x2, Enter = ДИСПЛЕЙ (PC display page: 14 rows, 10 visible, scrollbar)
. (Join-Path $script:SweepLibDir 'scenarios\boot_at_main_menu_uk.ps1')
Note 'display scroll: main menu -> settings -> display'
Shot 'main_menu'

Tap-Keys 'Down x3,Enter' -AfterMs 1100
Shot 'options_list'

Tap-Keys 'Down x2' -AfterMs 450
Shot 'options_display_selected'

Tap-Keys 'Enter' -AfterMs 1500
Shot 'display_top'

Tap-Keys 'Down x3' -AfterMs 450
Shot 'display_row4'

Tap-Keys 'Down x4' -AfterMs 450
Shot 'display_row8'

Tap-Keys 'Down x2' -AfterMs 450
Shot 'display_row10'

Tap-Keys 'Down x1' -AfterMs 450
Shot 'display_row11_scrolled'

Tap-Keys 'Down x2' -AfterMs 450
Shot 'display_row13'

Tap-Keys 'Down x1' -AfterMs 450
Shot 'display_row14_bottom'

# one more Down wraps to the top (list scrolls back)
Tap-Keys 'Down x1' -AfterMs 500
Shot 'display_wrap_top'

# scroll to bottom again and go back
Tap-Keys 'Up x1' -AfterMs 450
Shot 'display_bottom_again'
Note 'display scroll done'

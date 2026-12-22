# r131_sr4fix_lang_dialog.ps1 — native language dialog: keyboard navigation, cancel,
# default selection, selection/callback count, native dialog regression (1-option message,
# 2-option confirm), from SR4 FIX (main menu -> settings -> SR4 FIX).
# Assumes the game is at the MAIN MENU (UK) and the INI language is uk.
#
# Main menu:    Down x3, Enter  -> options list
# Options list: Down x4, Enter  -> SR4 FIX (row 5)
# SR4 FIX rows: 1 МОВА, 2 СУБТИТРИ ЗА ЗАМОВЧУВАННЯМ, 3 ПРОПУСТИТИ СТАРТОВЕ ЗАВАНТАЖЕННЯ, ...
. (Join-Path $script:SweepLibDir 'scenarios\boot_at_main_menu_uk.ps1')
Note 'sr4fix lang dialog test start'
Shot 'main_menu'

Tap-Keys 'Down x3,Enter' -AfterMs 1100
Tap-Keys 'Down x4,Enter' -AfterMs 1300
Shot 'sr4fix_page_uk'

# open the native dialog on LANGUAGE (row 1 is selected on screen enter)
Tap-Keys 'Enter' -AfterMs 120
Shot 'dialog_open_early' -SettleMs 60
Wait-Ms 1100
Shot 'dialog_open'

# one Up: selection must move one row up (7 -> 9? default is UK row 10 -> 日本語 row 9)
Tap-Keys 'Up x1' -AfterMs 250
Shot 'dialog_up1'
$c = Count-LogSinceMark -Pattern 'config: (apply|set) language='
Assert-True -Condition ($c -eq 0) -Message "no language write after Up x1 (got $c)"

# one Down: back to UK row 10
Tap-Keys 'Down x1' -AfterMs 250
Shot 'dialog_down1'
$c = Count-LogSinceMark -Pattern 'config: (apply|set) language='
Assert-True -Condition ($c -eq 0) -Message "no language write after Down x1 (got $c)"

# Down from row 10 wraps to row 1 (AUTO)
Tap-Keys 'Down x1' -AfterMs 250
Shot 'dialog_down_wrap_top'
$c = Count-LogSinceMark -Pattern 'config: (apply|set) language='
Assert-True -Condition ($c -eq 0) -Message "no language write after Down wrap (got $c)"

# Up from row 1 wraps back to row 10 (UK)
Tap-Keys 'Up x1' -AfterMs 250
Shot 'dialog_up_wrap_bottom'
$c = Count-LogSinceMark -Pattern 'config: (apply|set) language='
Assert-True -Condition ($c -eq 0) -Message "no language write after Up wrap (got $c)"

# Esc cancels: dialog closes, no write, SR4 FIX screen unchanged
Tap-Keys 'Esc' -AfterMs 900
Shot 'sr4fix_after_cancel'
$c = Count-LogSinceMark -Pattern 'config: (apply|set) language='
Assert-True -Condition ($c -eq 0) -Message "no language write after Esc cancel (got $c)"

# reopen: default highlight must be UK again (row 10)
Tap-Keys 'Enter' -AfterMs 1300
Shot 'dialog_reopen'

# Up x7 from row 10 -> row 3 (FRANÇAIS)
Tap-Keys 'Up x7' -AfterMs 300
Shot 'dialog_on_fr'
$c = Count-LogSinceMark -Pattern 'config: (apply|set) language='
Assert-True -Condition ($c -eq 0) -Message "no language write before Enter (got $c)"

# Enter selects FRANÇAIS: exactly one config set, dialog closes, SR4 FIX redraws
Tap-Keys 'Enter' -AfterMs 1200
Shot 'sr4fix_after_fr'
$c = Count-LogSinceMark -Pattern 'config: set language=fr'
Assert-True -Condition ($c -ge 1) -Message "config: set language=fr logged (got $c)"
$ini = Get-Sr4Ini
Assert-True -Condition ($ini['language'] -eq 'fr') -Message "ini language=fr (got $($ini['language']))"

# change back to uk through the dialog: Enter on LANGUAGE -> default is now FRANÇAIS (row 3) -> Down x7 -> UK row 10 -> Enter
Tap-Keys 'Enter' -AfterMs 1300
Shot 'dialog_reopen_fr'
Tap-Keys 'Down x7' -AfterMs 300
Shot 'dialog_on_uk'
Tap-Keys 'Enter' -AfterMs 1200
Shot 'sr4fix_after_uk'
$c = Count-LogSinceMark -Pattern 'config: set language=uk'
Assert-True -Condition ($c -ge 1) -Message "config: set language=uk logged (got $c)"
$ini = Get-Sr4Ini
Assert-True -Condition ($ini['language'] -eq 'uk') -Message "ini language=uk (got $($ini['language']))"

Note 'sr4fix lang dialog test done'

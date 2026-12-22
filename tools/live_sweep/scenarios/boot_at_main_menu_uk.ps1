# boot_at_main_menu_uk.ps1 - backward-compatible wrapper: cold boot at the main menu in UK.
# Kept so the original scenarios (r131_display_scroll.ps1, r131_sr4fix_lang_dialog.ps1) work
# unchanged.  New scenarios dot-source boot_at_main_menu.ps1 with -Language uk|en|auto.
. (Join-Path $script:SweepLibDir 'scenarios\boot_at_main_menu.ps1') -Language uk

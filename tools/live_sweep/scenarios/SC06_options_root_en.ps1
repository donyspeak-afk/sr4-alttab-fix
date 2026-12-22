# SC06_options_root_en.ps1 - cold boot EN: open each of the 5 options root rows
# (1 Controls, 2 Gameplay, 3 Display, 4 Audio, 5 SR4 FIX), capture the page top, press Esc
# once (single pop back to the options root), capture the root, then Esc to the main menu.
#
# Start state : cold boot, profile en, main menu top.
# Safety      : no Enter/Left/Right inside pages; Esc single-pop only; no F1; no F2.
# Asserts     : INI unchanged, no blank frames.
. (Join-Path $script:SweepLibDir 'scenarios\boot_at_main_menu.ps1') -Language en
. (Join-Path $script:SweepLibDir 'scenarios\flows.ps1')
Note 'SC06 options root tour EN cold (open each root row, page top, Esc single pop)'
$iniBefore = Get-IniSnapshot

Invoke-OptionsRootTour

Assert-IniUnchanged -Snapshot $iniBefore -Message 'INI unchanged after options root tour (EN)'
Assert-CapturesOk -Context 'SC06 EN'
Note 'SC06 EN done'

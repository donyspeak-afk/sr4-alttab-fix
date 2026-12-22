# SC06_options_root_uk.ps1 - cold boot UK: same options root tour as SC06 EN.
# Open each of the 5 options root rows (1 Controls, 2 Gameplay, 3 Display, 4 Audio, 5 SR4 FIX),
# capture the page top, Esc single pop back to the root, capture the root, Esc to main menu.
#
# Start state : cold boot, profile uk, main menu top.
# Safety      : no Enter/Left/Right inside pages; Esc single-pop only; no F1; no F2.
# Asserts     : INI unchanged, no blank frames.
. (Join-Path $script:SweepLibDir 'scenarios\boot_at_main_menu.ps1') -Language uk
. (Join-Path $script:SweepLibDir 'scenarios\flows.ps1')
Note 'SC06 options root tour UK cold (open each root row, page top, Esc single pop)'
$iniBefore = Get-IniSnapshot

Invoke-OptionsRootTour

Assert-IniUnchanged -Snapshot $iniBefore -Message 'INI unchanged after options root tour (UK)'
Assert-CapturesOk -Context 'SC06 UK'
Note 'SC06 UK done'

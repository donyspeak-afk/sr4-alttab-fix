# SC13_pause_menu_top_manual.ps1 - OPTIONAL, MANUAL-ONLY: pause menu top page.
#
# WHY MANUAL: the pause menu only exists while a save is loaded in-game.  This suite never
# starts a campaign or loads a save automatically (it would change game state and needs a
# real save slot).  Run it by hand:
#   1. start the game, load any save, wait until you are standing in the world
#   2. set the environment variable SR4_SWEEP_IN_GAME=1 in the same shell
#   3. run:  powershell -NoProfile -ExecutionPolicy Bypass -File tools\live_sweep\run_sweep.ps1 `
#              -Scenario scenarios\optional\SC13_pause_menu_top_manual.ps1
#   NEVER run it while the main menu is showing: Esc at the main menu top opens the
#   destructive quit-game confirmation (and the first Esc would not open the pause menu).
#
# What it does: captures the frame before pausing, presses Esc to open the pause menu top
# (pause_menu_top_button_b is bound to pause/back in-game), captures the top and walks
# Down through the visible rows (default 8, override with SR4_SWEEP_PAUSE_ROWS), then
# presses Esc once to close the pause menu (back to the game).
# Safety: navigation keys (Down/Up) and Esc only - never Enter (save/load/options/quit
# rows all act on select), never touches sr4fix.ini.
# Static note: pause_menu_top PC rows are state-dependent (SAVE, LOAD, OPTIONS, COOP,
# QUIT, HELP, VOICE TUT, CANCEL MISSION depending on save/campaign/co-op state).
# Asserts: INI unchanged, captures non-blank.
. (Join-Path $script:SweepLibDir 'scenarios\flows.ps1')
if ($env:SR4_SWEEP_IN_GAME -ne '1') {
    throw 'SC13 is manual-only: load an in-game save first, then set SR4_SWEEP_IN_GAME=1 and run again. Refusing to send Esc (on the main menu top Esc opens the quit-game confirmation).'
}
Note 'SC13 pause menu top (optional, manual, in-game save required)'
$iniBefore = Get-IniSnapshot
$rows = 8
if ($env:SR4_SWEEP_PAUSE_ROWS -and ($env:SR4_SWEEP_PAUSE_ROWS -match '^\d+$')) { $rows = [Math]::Max(1, [Math]::Min(16, [int]$env:SR4_SWEEP_PAUSE_ROWS)) }
Focus-Game
Shot 'ingame_before_pause'
Step 'Esc in-game opens the pause menu top (pause/back -> pause_menu_top_button_b)'
Tap-Keys 'Esc' -AfterMs 1700
Shot 'pause_menu_top'
for ($i = 2; $i -le $rows; $i++) {
    Move-Selection -Dir Down -Count 1 -WaitMs 450
    Shot ("pause_menu_row{0:D2}" -f $i)
}
Step 'Esc closes the pause menu (back to the game; no row was selected with Enter)'
Tap-Keys 'Esc' -AfterMs 1300
Shot 'ingame_after_pause'
Assert-IniUnchanged -Snapshot $iniBefore -Message 'INI unchanged by pause menu capture'
Assert-CapturesOk -Context 'SC13'
Note 'SC13 done (manual; pause closed)'

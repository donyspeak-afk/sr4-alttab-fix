# live_sweep - live UI sweep / screenshot automation for Saints Row IV

Drives the running **windowed** game with real keyboard (`keybd_event`) and mouse input,
captures a screenshot after every step (`PrintWindow(PW_RENDERFULLCONTENT)` with a blank-frame
check and a desktop-CopyFromScreen fallback), and records the game's own `sr4_fix.log` lines
emitted between screenshots.  Mouse helper coordinates are **game client units** (1280x720
logical by default) converted to screen pixels with the real DPI-aware client origin, which is
re-queried on every action (the window can move or resize between steps).

Everything in this folder is written for **Windows PowerShell 5.1** (no PS7 syntax); the
scenario and helper code is ASCII-only.

## Files

| File | Purpose |
| --- | --- |
| `SweepLib.ps1` | All primitives (dot-source). Hardened input/capture/INI/process helpers. |
| `run_sweep.ps1` | Runs one scenario in a fresh process, writes `summary.json`, exits nonzero on any exception or FAIL assertion. |
| `run_all.ps1` | Suite runner: cold-boot `en`/`uk` profiles via `Set-SweepProfile` + `Start-SweepGame`, runs the scenarios of a profile group via `run_sweep.ps1`, closes the game, restores `sr4fix.ini`, builds contact sheets, prints a summary table. |
| `make_index.py` | Builds a markdown contact sheet `index.md` for one sweep output dir (requires Python 3, stdlib only). |
| `scenarios\boot_at_main_menu.ps1` | Shared cold-boot preamble (profile + launch + focus when no game runs; focus only when one is already running). |
| `scenarios\boot_at_main_menu_uk.ps1` | Compatibility wrapper: `-Language uk`. |
| `scenarios\flows.ps1` | Shared navigation helpers and static menu model constants (options root, language rows, toggle/slider cycles, language write assertions). |
| `scenarios\quick_tour_common.ps1` | Implementation of the quick tours. |
| `scenarios\SC*.ps1`, `quick_tour_*.ps1` | Scenario scripts, see the table below. |
| `scenarios\optional\SC13_pause_menu_top_manual.ps1` | Optional, manual-only pause menu capture (needs an in-game save). |
| legacy: `scenarios\smoke.ps1`, `r131_display_scroll.ps1`, `r131_sr4fix_lang_dialog.ps1` | Original R131 diagnostics, kept unchanged and runnable. |

## Safety rules

1. **Never press Esc on the main menu top.** On PC `Esc` = back at the main menu opens the
   destructive quit-game confirmation (`PLT_QUIT_GAME`).  `main_menu_button_a` on row 6
   (Quit) does the same; never press Enter on row 6.
2. **Never press F2 on the Display page.** F2 = "apply display settings"; it can change
   resolution / display mode.  Display sweeps (SC11, SC12, quick tour, SC18) are capture-only:
   no Enter, no Left/Right on any Display row, no F2.  (Enter on the BRIGHTNESS row opens the
   calibration page, not a value change - only SC14 does that.)
3. **F1 dialogs are confirmations with default = NO.** Esc cancels a confirmation
   (`DIALOG_ACTION_BACK` on a confirmation returns result 1 = NO).  Never press Enter or
   Up+Enter on an open F1 dialog.  The scenario scripts capture, optionally move the highlight
   for a screenshot, and cancel with Esc.
4. **Toggles wrap, sliders clamp.** A toggle is restored with Right then Left.  A slider is
   restored with Left then Right; if the slider already sits at its minimum the Left is a
   no-op and the helper detects it by frame comparison and presses one corrective Left
   (`Invoke-SliderRestoreCycle`).
5. **Never Enter on remap action rows** (`pause_options_remap` submenu would start a rebind),
   on the controller-options row (Controls row 8) or on Setup Mic (Audio row 6, opens the
   Steam voice overlay).
6. **Foreground is mandatory.** Every input helper calls `Assert-Foreground` first and
   throws `FOCUS_LOST` if the game window is not foreground.  There is no silent auto-refocus;
   call `Focus-Game` explicitly.
7. **The INI is only written while the game is closed.** `Set-SweepProfile` and
   `Restore-Sr4Ini` refuse while any `sr_hv.exe` runs.  `Set-SweepProfile` backs up the INI
   once to `<root>\sr4fix.ini.original.bak` (root = suite root, `-BackupRoot`, or the scenario
   out dir).
8. **Process ownership.** `Start-SweepGame` refuses to launch when `sr_hv.exe` is already
   running unless `-Force` is passed.  `Close-SweepGame` only closes a process launched by the
   same sweep process (ownership tracking); an external/user session is never touched unless
   `-Force` is passed explicitly.
9. **Only `quick_tour_*`, SC10 and SC14 (via the calibration Enter) touch any option value.**
   SC08/SC09/SC14/SC15 cycle a toggle/slider and restore it; SC10 and the quick tours write
   only the `[ui] language` key and restore it before finishing.  Every scenario asserts the
   INI is unchanged (SC10 and quick tours: identical to the start snapshot at the end).
10. **No campaign/load/save are started** by the suite; SC13 is manual-only.

## Running

> **Never run the sweep against the real game folder while the user is playing.** Point the harness at a clone by setting `$env:SR4_SWEEP_GAME_DIR='D:\sr4-test\r131'` in the same PowerShell process *before* invoking `run_sweep.ps1` / `run_all.ps1`; otherwise the default is the real Steam game folder. Verify the clone `display.ini`/`sr4fix.ini`/DLL backups exist before testing and restore them afterwards.

### Whole suite (`run_all.ps1`)

```powershell
# default: quick group (quick_tour_en then quick_tour_uk, cold boot each)
powershell -NoProfile -ExecutionPolicy Bypass -File tools\live_sweep\run_all.ps1

# full EN or UK set, or both (EN then UK)
powershell -NoProfile -ExecutionPolicy Bypass -File tools\live_sweep\run_all.ps1 -ProfileGroup en
powershell -NoProfile -ExecutionPolicy Bypass -File tools\live_sweep\run_all.ps1 -ProfileGroup uk
powershell -NoProfile -ExecutionPolicy Bypass -File tools\live_sweep\run_all.ps1 -ProfileGroup all

# custom output root; keep the final INI profile (do not restore); read-only against a running game
powershell -NoProfile -ExecutionPolicy Bypass -File tools\live_sweep\run_all.ps1 -OutRoot D:\sr4-re\reports\r131_shots -ProfileGroup all
powershell -NoProfile -ExecutionPolicy Bypass -File tools\live_sweep\run_all.ps1 -ProfileGroup quick -NoRestore
powershell -NoProfile -ExecutionPolicy Bypass -File tools\live_sweep\run_all.ps1 -UseRunningGame -ProfileGroup quick
```

| Parameter | Meaning |
| --- | --- |
| `-OutRoot <dir>` | Output root (default `D:\sr4-re\reports\r131_shots`). Each scenario gets `<OutRoot>\<scenario>\`. |
| `-ProfileGroup quick\|en\|uk\|all` | `quick` (default) = `quick_tour_en` then `quick_tour_uk`; `en` / `uk` = full cold-boot scenario list for that language; `all` = `en` then `uk`. |
| `-NoRestore` | Do not restore `sr4fix.ini` at the end (the profile last applied stays). Backup still written to `<OutRoot>\sr4fix.ini.original.bak`. |
| `-UseRunningGame` | Run only the **read-only** scenarios of the group against the game that is already running: no boot, no profile writes, no close, no INI restore. `quick` becomes the read-only capture subset (SC00, SC06 EN/UK, SC11, SC12, SC16, SC18); `quick_tour_*` and SC10 are excluded because they write the language twice, SC08/SC09/SC14/SC15 because they change option values temporarily. |

Normal-mode behaviour: `run_all.ps1` refuses to start if `sr_hv.exe` is running.  For each
profile it waits for the game to be closed, calls `Set-SweepProfile` (first call snapshots the
INI as found at suite start into `<OutRoot>\sr4fix.ini.original.bak`), launches the game with
`Start-SweepGame -WaitPattern 'patched Lua source active: main_menu_common'`, waits 1.8 s and
focuses it, then runs each scenario in its own `powershell.exe` child via `run_sweep.ps1`
(the boot helper sees the running game and only focuses it).  After the profile's scenarios it
closes the owned game with `Close-SweepGame` and waits for process exit before touching the
INI or starting the next profile.  In a `finally` block (also on errors) it closes any owned
game, waits for exit, and restores `<OutRoot>\sr4fix.ini.original.bak` unless `-NoRestore`.
Existing `<OutRoot>\<scenario>` directories are deleted before that scenario runs so the
manifest starts clean.  Each scenario output dir is re-indexed with `make_index.py`
(if `python`/`py` is on PATH).  A summary table is printed and appended to
`<OutRoot>\run_all.log`; exit code 1 if any scenario failed.

`quick` group scenario lists per profile:

| Profile | Scenarios (in order) |
| --- | --- |
| `en` | SC00, SC01, SC06 EN, SC08, SC09, SC10 EN, SC11, SC14, SC15, SC16, quick_tour_en |
| `uk` | SC00, SC02, SC03, SC06 UK, SC10 UK, SC12, SC18, quick_tour_uk |
| `quick` | quick_tour_en, quick_tour_uk |

### Single scenario (`run_sweep.ps1`)

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tools\live_sweep\run_sweep.ps1 `
    -Scenario scenarios\smoke.ps1 -OutRoot D:\sr4-re\reports\r131_shots -Tag smoke

# cold-boot scenario run by hand: make sure the game is closed first; the scenario's boot
# helper applies its profile, backs up the INI to the out dir, starts the game and focuses it
powershell -NoProfile -ExecutionPolicy Bypass -File tools\live_sweep\run_sweep.ps1 `
    -Scenario scenarios\SC01_main_menu_walk_en.ps1 -OutRoot D:\sr4-re\reports\r131_shots
```

`run_sweep.ps1` parameters: `-Scenario` (required; absolute, or relative to the tool folder /
`scenarios\`), `-OutRoot`, `-Tag` (suffix on the output dir name), `-GamePid` (pin the game
process), `-HoldMs` (default 90), `-GapMs` (default 260), `-SuiteRoot` (root for the INI backup
in standalone runs), `-Profile` (label recorded in `summary.json`).

Standalone runs of a cold-boot scenario (`boot_at_main_menu` based) will apply the profile
and launch the game, but `run_sweep.ps1` does not close it again at the end (closing is the
suite's job).  Close it yourself or run such scenarios through `run_all.ps1`.

### Boot helper

```powershell
. (Join-Path $script:SweepLibDir 'scenarios\boot_at_main_menu.ps1') -Language uk   # uk | en | auto
```

* No game running: `Set-SweepProfile -Name <Language> -VerboseLog 1` (backup once to
  `<suite-or-outdir>\sr4fix.ini.original.bak`, writes the profile keys from
  `$script:SweepBootIni`: `language`, `verbose=1`, `skip_boot=1`, `subtitles_en=0`, `loading=0`,
  `loading_async=0`), `Start-SweepGame -WaitPattern 'patched Lua source active: main_menu_common'
  -TimeoutSec 90`, wait 1.8 s, `Focus-Game`.
* Game already running: never touches the INI or restarts the game; logs a `note:` with the
  running pid and INI language (and warns if it does not match the expected profile), then
  `Focus-Game`.  This is how `run_all.ps1` and `-UseRunningGame` drive scenarios.
* `en` writes `language=us` (the mod's canonical English code; `en` is an alias normalised to
  `us` on save by `sr4_config.c`).  `boot_at_main_menu_uk.ps1` is kept as a
  `-Language uk` wrapper for old scenarios.

## Scenario table

Cold-boot scenarios assume the main menu top after boot.  "INI prereq" is the profile written
by the boot helper (`uk` -> `language=uk`; `en` -> `language=us`; same other keys as above).
Durations are estimates for the scenario body, excluding cold-boot launch (~35-50 s per
profile in `run_all.ps1`).

| Scenario file | Start state / INI prereq | What it does / asserts | Est. duration |
| --- | --- | --- | --- |
| `SC00_smoke_focus.ps1` | main menu top, any language; no boot; read-only | Foreground check, key map self-check (VK/scan/extended for arrows, Enter, Esc, Space, Tab, Backspace, Del, F1-F3, aliases, raw `26:48:01`), Down/Up highlight movement with image diff (>= 0.05 %). No Esc/Enter. | ~10 s |
| `SC01_main_menu_walk_en.ps1` | cold EN | Walks all 6 main menu rows, Down wrap 6->1 and Up wrap 1->6, INI unchanged, no blank frames. | ~15 s |
| `SC02_main_menu_walk_uk_cold.ps1` | cold UK | 6-row walk + wrap, options root, SR4 FIX page, language dialog open + Up + Esc cancel; asserts 0 language writes in the log and INI unchanged. | ~35 s |
| `SC03_extras_credits_uk.ps1` | cold UK | Main menu row 5 (Extras) -> Credits: start, mid after 2 s, faster after Down x4, Esc out twice; INI unchanged. | ~25 s |
| `SC06_options_root_en.ps1` / `SC06_options_root_uk.ps1` | cold EN / UK | Opens each of the 5 options root rows (Controls, Gameplay, Display, Audio, SR4 FIX), captures page top, single Esc pop, captures root (selection remembered by the menu stack), Esc to main menu. INI unchanged. | ~60 s each |
| `SC08_controls_remap_en.ps1` | cold EN | Options root row 1 (Controls/Mouse): 8 rows with shots, Invert X toggle Right/Left, vertical sensitivity slider Left/Right, F1 dialog + Esc cancel, Enter on REMAP: 6 categories with shots, Enter on category 1 -> action list 6 rows (Down only, never Enter on action rows), F1 dialog + Esc cancel, Esc x4 back to main menu. SKIP: Control Schemes not reachable on PC. INI unchanged. | ~85 s |
| `SC09_gameplay_en.ps1` | cold EN | Options root row 2 (Gameplay): 7 rows top-to-bottom with tooltips, wrap, Difficulty toggle Right/Left, Radio toggle Right/Left, F1 dialog + Esc cancel, Esc back. INI unchanged. | ~45 s |
| `SC10_sr4fix_lang_en.ps1` | cold EN (`language=us`) | SR4 FIX page; language dialog: all 10 entries with Down incl. wrap, Esc cancel -> 0 language writes, INI unchanged; select UKRAINIAN (uk) -> exactly 1 `config: set language=uk` line, INI `language=uk`, only `language` key changed; capture; reopen, select back us -> exactly 1 `config: set language=us`, INI identical to start snapshot. | ~120 s |
| `SC10_sr4fix_lang_uk.ps1` | cold UK (`language=uk`) | Same as above mirrored: Up tour through all 10 entries + wraps, cancel -> 0 writes; select ENGLISH (us) -> 1 `set language=us`, only `language` changed; return to uk -> 1 `set language=uk`, INI identical to start snapshot. | ~120 s |
| `SC11_display_pc_en.ps1` | cold EN | Display PC page capture-only: top + 15 Down steps with shots (covers 14-row and optional 15-row DX11 multi-display layout, scroll starts at row 11), extra Down for wrap check, F1 auto-detect dialog + Esc cancel, Esc pops cleanly (no changes dialog), Esc to main menu. No Enter/Left/Right/F2, 0 language writes, INI unchanged. | ~50 s |
| `SC12_display_pc_uk.ps1` | cold UK | Same as SC11 in Ukrainian (R131-A overlap/clip check by screenshot, no OCR). | ~50 s |
| `SC14_display_calibration_en.ps1` | cold EN | Display -> Up x1 wraps to brightness (last row) -> Enter opens calibration (single brightness slider on PC): slider Left/Right clamp-safe restore; F1 dialog capture + Esc cancel; Esc back to Display; Esc opens `MENU_CHANGES_MADE` (static: Enter on brightness calls `options_display_nav_right()` which sets `Setting_changed = true` unconditionally) -> capture -> Up x1 (CANCEL -> DISCARD) -> Enter discards and pops to options root; Esc to main menu. Never F2/APPLY. INI unchanged. | ~55 s |
| `SC15_audio_en.ps1` | cold EN | Audio (6 PC rows: Overall, SFX, Music, Voice sliders, Voice enable toggle, Setup Mic button): all rows captured, SFX slider Left/Right clamp-safe, row 5 toggle Right/Left, F1 dialog + Esc cancel, never Enter on row 6, Esc back. INI unchanged. | ~50 s |
| `SC16_coop_options_en.ps1` | cold EN | Main menu row 3 -> co-op top; Up x1 wraps to last row (CO-OP OPTIONS always last on PC) -> Enter -> `pause_co_op_menu` capture-only: witness entry + 8 Down rows, then up to 10 F1 probes with frame diff (F1 only opens the restore-defaults confirmation on cfg rows 10..15; dialog cancelled with Esc); PASS if detected, SKIP if not; Esc x2 to main menu. No Enter/Left/Right inside, no matchmaking. INI unchanged, 0 language writes. | ~85 s |
| `SC18_dialog_showcase_uk.ps1` | cold UK | F1 on Gameplay (dialog, Down, Up, Esc cancel), Esc back; F1 on Display (dialog, Down, Up, Esc cancel), Esc pops cleanly; Esc to main menu; second visit SR4 FIX: native language dialog (open, Down, Up, Esc cancel); asserts 0 language writes and INI unchanged. | ~60 s |
| `quick_tour_en.ps1` / `quick_tour_uk.ps1` | cold EN / UK | Every options page: Controls (Invert Y toggle, vertical sensitivity slider, F1 dialog cancel), Gameplay (difficulty toggle, F1 dialog cancel), Display (capture-only + F1 dialog cancel, clean Esc), Audio (Overall slider, voice enable toggle, F1 dialog cancel), SR4 FIX (language dialog cancel -> 0 writes; intended round trip us->uk->us or uk->us->uk: exactly 1 `set language=` per selection and INI identical to the start snapshot at the end; total 2 set lines in the tour). All captures non-blank. | ~130 s |
| `SC19_r133_chooser_uk.ps1` | cold UK (r133+) | Chooser open/7-row tour/wrap/Esc cancel with zero config writes and INI identical; live matrix uk<->fr/jp/de/es/it/pl with one config set + one live_switch=1 apply per pick, localized pages/chooser labels in every mode, INI restored identical; asserts zero raw UK text routed to overlay. | ~95 s |
| `SC20_r133_subtitles_uk.ps1` | cold UK (r133+) | Subtitles toggle OFF->ON->OFF: one config write per toggle, only subtitles_en changed, INI identical afterwards, no language writes. | ~35 s |
| `SC21_r133_fullua_pages_uk.ps1` | cold UK (r133+) | Full Ukrainian main menu, Options root, Controls, Gameplay, Display, Audio, SR4 FIX pages with shots; zero language writes, INI identical. | ~90 s |
| `SC22_r133_res_uk.ps1` | cold UK, 1280x720 client (r133+) | 1280x720 check: chooser rows 8-10 (УКРАЇНСЬКА / 日本語 / РУССКИЙ) inside the 7-row window, Display pages, zero language writes, INI identical. | ~60 s |
| `SC23_r134_native_fonts.ps1` | cold US (`language=us`), verbose=1, r134 native-font build | Native Ukrainian font verification: boot leaves VF3 fonts unpatched and draws no overlay; same-index `us->uk` live switch patches body 8 / header 6 slots via registry scan, uploads body 1 box/7,056 B and header 9 boxes/44,800 B atlases, clones immutable atlases to DEFAULT with SRVs 74/75 and 77/78 and swaps 1/1 views into the engine record; `uk->fr` reloads both fonts unpatched and clears state (FR page 0 overlay frames); `fr->uk` patches via the loader hook and clones/swaps again; zero raw UK text routed to overlay across options/Display/main menu; INI restored with `language=uk` and other keys identical. | ~90 s |
| `optional\SC13_pause_menu_top_manual.ps1` | **manual only**: in-game save loaded + `SR4_SWEEP_IN_GAME=1`; optional `SR4_SWEEP_PAUSE_ROWS` (default 8) | Refuses to run without the env guard (Esc on the main menu top would open the quit confirmation). Captures the frame before pausing, Esc opens the pause menu top, captures top + Down rows, Esc closes it. Never Enter. INI unchanged. | ~20 s |
| `smoke.ps1` (legacy) | any running game at main menu | One shot + Down/Up sanity. | ~5 s |
| `r131_display_scroll.ps1` (legacy) | cold/any, main menu top | Main menu -> Settings -> Display, scrolls rows (R131-A). | ~40 s |
| `r131_sr4fix_lang_dialog.ps1` (legacy) | cold UK / any | SR4 FIX language dialog open, Up/Down/wrap, Esc cancel, select FR, return to UK. | ~90 s |

Total all-scenario estimate: EN ~15 min, UK ~9 min plus cold-boot overhead and quick tours.

## Static menu model used by the scenarios

Derived from the extracted native Lua and the patched Lua in `tools\lua_ui\patched` (details
and line references in `D:\sr4-re\reports\r130_R3_lua_ui_research.md`,
`r131_ui_components.md`, `r131_live_language_switch.md` and `r131_I131C_report.md`):

* `main_menu_top`: selection resets to row 1 on every draw; list wraps. 6 rows: 1 Continue /
  2 Campaign, 3 Co-op, 4 Settings (options), 5 Extras, 6 Quit.  Never Esc here.
* `pause_options_menu` (patched PC options root, 5 rows): 1 Controls (`pause_options_mouse`,
  header MOUSE_TITLE), 2 Gameplay (`pause_options_difficulty`, `options_fix_mode=false`),
  3 Display (`pause_options_display_pc`), 4 Audio, 5 SR4 FIX (`options_fix_mode=true` pushes
  the same difficulty doc in fix mode).  Entering from the main menu clears the menu stack
  -> the page opens with selection row 1.  The root pushes `List:get_selection()` via
  `menu_common_stack_add`; the child reads `menu_common_stack_get_index()` at the new depth
  (nil -> 1); on pop the root reads the stored row -> the root restores the remembered row.
  The next page is opened with Down x ((target - current) mod 5).
* `menu_common` stack: `stack_add(index)` stores at the current depth and increments;
  `stack_get_index(data)` returns `stack[current]` (or 1 when nil), optionally mapping a stored
  id to a row index when a data table is given.
* Controls/Mouse (8 rows): 1 Remap button, 2 Invert Y toggle, 3 Invert X toggle, 4 Aircraft
  pitch toggle, 5 Vertical sensitivity slider 0..100, 6 Horizontal sensitivity slider 0..100,
  7 Vehicle camera snap toggle (3 options), 8 Controller options button
  (`pause_options_controls`; not opened).  F1 -> `options_mouse_button_x` confirmation
  (`options_mouse_revert`, default 1 = NO).  Control Schemes (`pause_ctrl_scheme`) is not
  reachable from the PC root (no root row maps to it) -> SKIP in SC08.
* Remap (`pause_options_remap`): 6 categories (GENERAL, ONFOOT, CAR, HELI, PLANE, TANK) in
  STATE_CATEGORIES; Enter on a category row switches to STATE_SUBMENU (action rows, max 10
  visible, drawn from row 1).  Esc in the submenu returns to categories; Esc on categories
  pops to Controls.  F1 opens the restore-all-defaults confirmation.  Never Enter on an
  action row.
* Gameplay (`pause_options_difficulty`, normal mode): 7 toggle rows with tooltips
  (1 Difficulty, 2 Airplane handling, 3 Subtitles, 4 Radio, 5 Minimap view, 6 Pause focus,
  7 Film grain).  F1 confirmation default NO.  Esc pops (accepts options).
* Display PC (`pause_options_display_pc`): `build_list` adds `PLT_MENU_DISPLAY_INDEX` as row 1
  only when `game_is_pc_dx11() and Current_num_displays > 1`; then Aspect, Resolutions,
  Display mode, Preset, Anti-aliasing, Texture filter, Scene detail, Lighting detail,
  Shadow detail, Reflections, Post-processing detail, Ambient occlusion, Vsync, and LAST
  Brightness (TYPE_BUTTON).  14 rows normally, 15 with the optional first row.  `Max_visible
  = 10` (list scrolls on row 11+).  F1 -> auto-detect confirmation (`options_display_revert`).
  F2 -> `options_display_apply` (never pressed).  `options_display_button_a` calls
  `options_display_nav_right()` before dispatching; `options_display_nav_left_or_right` sets
  `Setting_changed = true` unconditionally, so pressing Enter on Brightness (which only
  pushes the calibration page) marks Display as changed.  Pure Down navigation leaves
  `Setting_changed=false` -> Esc pops cleanly.  With `Setting_changed=true`, Esc opens the
  3-option `MENU_CHANGES_MADE` dialog {0 APPLY, 1 DISCARD, 2 CANCEL}, default CANCEL (2),
  `back_option` 2.  `options_display_accept_cancel(1)` discards, cleans up and pops.
* Display calibration (`pause_options_display_cal`, patched): on PC only the brightness
  slider (0..100) is listed (gamma row is non-PC).  F1 -> confirmation
  (`options_display_cal_revert`, default NO).  Esc = `options_display_cal_button_b`:
  accepts, removes the stack entry and pops back to Display.
* Audio (`pause_options_audio`): PC list = 6 rows: 1 Overall slider, 2 SFX slider, 3 Music
  slider, 4 Voice slider, 5 Voice enable toggle (3 options; the PC index map sets
  `SUBTITLES_INDEX=-1` and overwrites `INTERACTIVE_MUSIC_INDEX` with `VOICE_CHAT_ENABLED_INDEX=5`),
  6 Setup Mic button (present when not Stadia/Epic store; opens the Steam voice overlay -
  never Enter).  F1 -> confirmation (`options_audio_revert`, default NO).
* Co-op (`main_menu_coop_top` PC): 1 STEAM ONLINE, 2 EPIC ONLINE, 3 System Link, optional
  Epic link/unlink row (non-Steam, Epic-store EOS builds), LAST row = CO-OP OPTIONS ->
  Up x1 from row 1 wraps to it deterministically.  Enter pushes `pause_co_op_menu` after
  `menu_common_stack_add(List:get_selection())`.  `pause_co_op_menu` (main-menu variant):
  Privacy (id 3), Friendly Fire (id 4), optional Disable cross-play (id 7, Epic), then 6
  sr4fix.ini rows id 10..15 (ONLINE MODE, STABILITY PATCHES, LOADING PATCHES, ASYNC LOADING,
  DIAGNOSTICS, VERBOSE LOG).  Init selection uses `menu_common_stack_get_index(Data)` with
  the stored co-op-top row number matched against row ids -> entry highlight uncertain.  F1
  acts only when the highlighted id is a cfg id (10..15) and opens a confirmation default NO;
  Esc cancels.  Esc pops to the co-op top.
* Extras/Credits: `main_menu_extras` rows 1 OPTIONS, 2 CREDITS, 3 DIGITAL MANUAL.  Credits
  exits on select/back/map (`credits_button_b`); Down = faster, Up = slower.
* Dialog semantics: `DIALOG_ACTION_BACK` on a confirmation returns result 1 (NO); otherwise
  the dialog's `back_option` (default -1).  So Esc always cancels F1 confirmations and the
  language dialog, and returns back_option 2 (CANCEL) on `MENU_CHANGES_MADE`.
* Language dialog (`tools\lua_ui\patched\pause_options_difficulty.lua` + `g_lang_defs` in
  `src\sr4_config.c`): 10 entries, rows 1..10 = auto, us, fr, de, it, es, pl, ru, jp, uk;
  current `[ui] language` preselected; wraps at both ends; selecting calls
  `sr4_config.c` once (log: `config: apply language=<code> ...` followed by
  `config: set language=<code> changed=1 saved=1`), closes the dialog and redraws the page
  with selection row 1; Esc cancels with no write.  In R131 `sr4_config_set("language", ...)`
  live-switches the engine tables (`config: apply language=<code> saved=1 live_switch=<n>
  code=<engine code> index=<n>`, see `r131_live_language_switch.md`) and the page redraws;
  the screenshots after a selection capture the live-switched screen (R131-B observation).

## Output layout

```
<OutRoot>\
  sr4fix.ini.original.bak         INI as found at suite start (restored at suite end)
  run_all.log                     suite transcript (run_all.ps1)
  child_<scenario>.console.log    raw stdout/stderr of each child powershell.exe
  <scenario>\                     (run_sweep.ps1; <scenario>[-<Tag>] when -Tag is given)
    shots\NNN_<name>.png          full window (1298x767) or client-only with -ClientOnly
    logs\NNN_<name>.log.txt       game log lines of the current pid since the previous shot
                                  (eos + unicode/overlay spam filtered; written when non-empty)
    manifest.tsv                  idx / time / pid / shot / action / loglines / logfile
                                  action = shot | shot:fallback | shot:blank |
                                           "note: ..." | "sweep: ..." | "assert: PASS|FAIL|SKIP ..."
    run.log                       transcript of the run (UTF-8)
    summary.json                  machine-readable result (below)
    index.md                      contact sheet made by make_index.py
    make_index.console.log        output of make_index.py (run_all.ps1)
```

`summary.json` fields (written by `run_sweep.ps1` at the end of every run, even on exception):

| Field | Content |
| --- | --- |
| `scenario`, `scenarioPath`, `outDir`, `runLog` | names and paths |
| `status`, `error` | `ok` or `failed` (+ message) |
| `pid` | game pid at end |
| `startedAt`, `endedAt`, `durationSec` | wall clock |
| `shots`, `blankShots`, `fallbackShots` | capture counters (blank = PrintWindow blank and fallback not possible; fallback = desktop CopyFromScreen used while foreground) |
| `assertions` | `{ pass, fail, skip, total, rows: [ { time, result, message, shotIndex } ] }` |
| `profile` | profile label passed with `-Profile` (or set by `Set-SweepProfile`) |
| `iniStart`, `iniEnd` | key/value maps before and after |
| `iniChangedKeys` | list of `key: 'old' -> 'new'` strings |
| `hints` | error/FAIL/blank/fallback/INI-change hints and the last filtered log lines of the pid since scenario start |

`run_sweep.ps1` exit code: 0 = scenario ran and every assertion passed; 1 = exception or any
FAIL assertion (`Assert-True` throws immediately, `Try-Assert` logs FAIL and continues,
`Skip-Step` logs SKIP and does not fail the run).

## Contact sheet

```powershell
python tools\live_sweep\make_index.py D:\sr4-re\reports\r131_shots\SC11_display_pc_en
# several dirs at once:
python tools\live_sweep\make_index.py <dir1> <dir2> ...
```

Writes `index.md` inside each dir: relative thumbnails (`shots\NNN_name.png`), the action
text, and bullet lines for `note:` / `sweep:` / `assert:` manifest rows (FAIL bold, SKIP
bold).  If `summary.json` is present a short summary is printed and included.

## SweepLib.ps1 primitives

| Function | Purpose |
| --- | --- |
| `Get-SweepGame` / `Show-SweepGame` | process/window/client/foreground summary (or `NO_GAME` / `$null`). |
| `Focus-Game` | bring the game window to foreground (throws `FOCUS_FAILED` if that fails). |
| `Assert-Foreground` | throws `FOCUS_LOST` unless the game window is foreground; returns the game object. |
| `Get-SweepKeyInfo -Name X` | returns `{ Name, Vk, Scan, Flags, Extended }`; throws on unknown names. |
| `Tap-Key -Name X [-Count N] [-HoldMs] [-GapMs]` | one key or repeat; asserts foreground before every tap. |
| `Tap-Keys 'Down x3,Enter' [-AfterMs N]` | comma list (string or array), optional `xN` repeat, optional settle wait. |
| `Type-Text 'Text' [-GapMs] [-HoldMs]` | printable ASCII with shift-aware `VkKeyScanW` (holds LShift for shifted chars). |
| `Move-MouseTo -X -Y [-Steps -StepMs -SettleMs]` | glide to logical client point (hover highlight/tooltip). |
| `Hover-Mouse -X -Y [-DwellMs]` | move + dwell. |
| `Move-Mouse -DX -DY` | relative glide. |
| `Get-MousePos` | logical and screen cursor position. |
| `Click-Mouse -X -Y [-Button Left/Right/Middle] [-HoldMs] [-SettleMs] [-AfterMs]` | click; re-queries client origin before the click. |
| `Right-Click-Mouse -X -Y ...` | shortcut for right click. |
| `Drag-Mouse -X1 -Y1 -X2 -Y2 [-Button] [-Steps -StepMs -HoldBeforeMs -HoldAfterMs]` | press, stepped glide, release in a `finally`. |
| `Scroll-Mouse -Delta [-X -Y] [-AfterMs]` | wheel (120 per notch), optional pointer move to logical X/Y first. |
| `Shot -Name foo [-SettleMs 250] [-ClientOnly] [-NoLog] [-NoFallback]` | save `NNN_foo.png`, save log slice since previous shot, append manifest; returns the PNG path. Blank/near-black PrintWindow result triggers a desktop CopyFromScreen fallback only when the game is foreground, and is counted as blank if that fails too. |
| `Wait-StableShot -Name foo [-IntervalMs] [-MaxWaitMs] [-ThresholdPercent]` | capture frames until two consecutive captures differ by less than the threshold, then save; sets `$script:SweepLastStableDiff` / `$script:SweepLastStableOk`. |
| `Get-ImageDiff -PathA -PathB [-Step 4] [-PixelThreshold 24]` | percentage of sampled pixels differing (100.0 if sizes differ). |
| `Compare-Shot -PathA -PathB [-MinPercent 0.5] [-Step] [-PixelThreshold]` | returns `{ DiffPercent, Changed, PathA, PathB, MinPercent }`. |
| `Note 'text'` / `Step 'text'` | `note:` / `sweep:` rows in the manifest. |
| `Add-SweepAssertion` / `Assert-True -Condition -Message` / `Try-Assert -Condition -Message` / `Skip-Step -Message` | assertion rows (`assert: PASS/FAIL/SKIP ...`); `Assert-True` throws on false, `Try-Assert` returns bool. |
| `Get-LogCursor` / `Read-LogText [-Start -End]` | byte-position cursor in `sr4_fix.log` and raw read. |
| `Count-LogInRange -Pattern -Start [-End] [-Exclude]` / `Get-LogLinesInRange ...` | count/return filtered lines of the current pid between two byte positions (spans multiple shots). |
| `Count-LogSinceMark -Pattern` / `Mark-Log` / `Save-LogSlice -Name x [-Filter]` / `Wait-Log -Pattern -TimeoutSec` / `Select-LogLines` | original log helpers (kept). |
| `Get-Sr4Ini [-Path]` / `Set-Sr4Ini -Values @{...} [-Path]` / `Add-IniKeyToSection` | INI read/write in place (existing keys replaced anywhere, missing keys inserted into their section via `$script:SweepIniSections`). |
| `Get-IniSnapshot [-Path]` / `Compare-Sr4Ini -Snapshot [-IgnoreKeys] [-Path]` / `Assert-IniUnchanged -Snapshot -Message [-Soft]` | text hash + key/value snapshot and diff helpers. |
| `Backup-Sr4Ini -To path` / `Restore-Sr4Ini -From path` | copy INI; restore refuses while `sr_hv` runs. |
| `Set-SweepProfile -Name uk\|en\|us\|auto [-VerboseLog 1] [-BackupRoot] [-ForceBackup]` | refuses while `sr_hv` runs; backs up once to `<root>\sr4fix.ini.original.bak`; writes the `$script:SweepBootIni` profile; sets `$script:SweepProfileName` and `$script:SweepProfileResult`. |
| `Start-SweepGame [-BootWaitMs] [-WaitPattern] [-TimeoutSec 90] [-NoFocus] [-Force]` | refuses when `sr_hv` runs unless `-Force`; launches, waits for window + log marker, focuses, records ownership (`$script:SweepOwnedPid`). |
| `Close-SweepGame [-WaitSec 12] [-Force]` | Alt+F4 then kill after timeout for an owned process; refuses an unowned/user process unless `-Force` (then direct kill). |

Key names: `Up Down Left Right Enter Return Esc Escape Tab Space Backspace Del Delete Insert
Home End PageUp PageDown F1..F12 LShift RShift LCtrl RCtrl LAlt RAlt`, single characters
(`a`-`z`, digits), or raw `VV:SS[:FF]` hex (VK, set-1 scan code, optional flags; Up = `26:48:01`).
Arrow/Insert/Delete/Home/End/PageUp/PageDown/RAlt/RCtrl use the extended-key flag.

## Adding a scenario

1. Create `scenarios\SC<nn>_<name>_<en|uk>.ps1`. Start with the boot helper and flows:
   ```powershell
   . (Join-Path $script:SweepLibDir 'scenarios\boot_at_main_menu.ps1') -Language en
   . (Join-Path $script:SweepLibDir 'scenarios\flows.ps1')
   Note 'SC42 my page EN cold'
   $iniBefore = Get-IniSnapshot
   Enter-OptionsFromMain
   Open-OptionsPage -FromRow 1 -ToRow $script:FlowOptionsRows.Audio -WaitMs 1500
   Shot 'audio_top'
   # ... navigate / capture / assert ...
   Assert-IniUnchanged -Snapshot $iniBefore -Message 'INI unchanged'
   Assert-CapturesOk -Context 'SC42'
   ```
2. Follow the safety rules: no Esc at the main menu top, no Enter on destructive rows or remap
   action rows, cancel dialogs with Esc, restore any value you cycle, never write the INI
   while the game runs (use the language dialog or `Set-SweepProfile` with the game closed).
3. Use `flows.ps1` helpers (`Enter-OptionsFromMain`, `Open-OptionsPage -FromRow -ToRow`,
   `Invoke-Back`, `Move-Selection`, `Invoke-ToggleCycleRestore`, `Invoke-SliderRestoreCycle`,
   `Invoke-LanguageDialogPick`, `Assert-LanguageWrite`, `Assert-CapturesOk`).
4. For log assertions spanning several shots take `$pos = Get-LogCursor` first and use
   `Count-LogInRange -Pattern ... -Start $pos` (the per-shot `Count-LogSinceMark` cursor moves
   on every `Shot`).
5. Test the parse under Windows PowerShell 5.1 before running:
   `[System.Management.Automation.Language.Parser]::ParseFile($path, [ref]$t, [ref]$e)`.
6. Add the file name to the profile list in `run_all.ps1` (`$script:SuiteGroups`) and, if it
   is strictly read-only, to `$script:SuiteReadOnly`.
7. Run it standalone with `run_sweep.ps1` (game at the start state, or closed for a
   cold-boot scenario) and inspect `summary.json`, `run.log` and `index.md`.

## Known limitations

* **Never verified live in the I131C session** - the suite was written and parse/offline
  tested only; see the report's UNVERIFIED list: foreground/focus behaviour, key injection
  timing, real row orders/counts (Controls 8 rows, remap categories/actions, Audio 6 PC rows,
  Display 14 vs 15 rows, co-op top/submenu entry row and F1 probe detection), F1 dialog
  Esc-cancel, slider-min adaptive correction, the SC14 `MENU_CHANGES_MADE` DISCARD path,
  credits speed keys, live language switch rendering.
* **Loc-tag labels are never OCR'd.**  The scenarios trust the static Lua row model and
  capture screenshots for human/visual review; a wrong row order will show up as mislabeled
  shots (and in SC14/SC16 as assertion failures/SKIP) rather than being auto-corrected.
* **Display layout can be 14 or 15 rows** (`PLT_MENU_DISPLAY_INDEX` when DX11 and more than
  one display).  SC11/SC12 capture 15 Down steps and a wrap check to cover both; SC14 reaches
  Brightness with Up x1 from row 1, which works for both because Brightness is always last.
* **Co-op options entry highlight is uncertain** (menu stack stores the co-op-top row number
  and `pause_co_op_menu_init` matches it against row ids).  SC16 therefore only sends Down and
  F1/Esc and detects the F1 dialog by frame diff; if the diff threshold (1.0 %) is not met the
  step is SKIP, not FAIL.
* **Slider restore is a visual heuristic.**  `Invoke-SliderRestoreCycle` compares frames with
  a noise baseline (`Step=1`, `PixelThreshold=16`, limit = max(0.004 %, 3x noise + 0.001 %)).
  A slider whose step changes fewer pixels than the limit could be misjudged.  No sound is
  captured, so volume slider changes are judged by the rendered bar only.
* **Keyboard layout:** `Type-Text` relies on the current Windows layout via `VkKeyScanW`
  (printable ASCII only) and is not used by the current scenarios.
* **Game language vs profile:** `boot_at_main_menu` cannot restart an already-running game;
  `-UseRunningGame` runs read-only scenarios in whatever language/state the live session is
  in (notes record the INI language).  SC18 assumes UK labels for its file name but is still
  read-only in other languages.
* **Single foreground session:** input goes to the foreground window only; anything that
  steals focus fails the scenario loudly with `FOCUS_LOST`.
* **`verbose=1`** floods `sr4_fix.log` with EOS/unicode lines (filtered by `Select-LogLines`);
  log-range assertions still read the raw byte range and filter by pid + patterns.
* **Legacy scenarios** (`r131_display_scroll.ps1`, `r131_sr4fix_lang_dialog.ps1`) were left
  untouched (they contain non-ASCII characters in comments/strings and predate this suite);
  `smoke.ps1`, `r131_*.ps1` remain runnable via `run_sweep.ps1`.

## SC19+ in-game screens (design notes, not implemented)

These screens require a loaded save and change game state, so they are out of scope for the
cold-boot suite.  A future in-game group (run against a manual save, with the same
foreground/ownership safety model and read-only/cancel-only patterns) could cover:

| ID | Screen | Entry path | Safety constraints |
| --- | --- | --- | --- |
| SC19 | Pause menu top | in-game Esc | superseded by optional SC13 (manual guard) |
| SC20 | Save/Load slots | pause menu row 1/2 | never Enter (would save/overwrite); capture list and rows only; Esc back |
| SC21 | Pause -> Options root | pause menu row 3 | same root model as main-menu options; Esc pops to pause top; START pops 3 |
| SC22 | In-game Co-op menu | pause menu -> Co-op | `In_pause_menu=true` variant of `pause_co_op_menu` (host/client rows); no invites/matchmaking; F1 probe only on cfg rows |
| SC23 | Help / Voice tutorial | pause menu -> Help | capture pages with Left/Right, Esc back |
| SC24 | Cell phone: Map | in-game map key | capture map, filter (F1 in pause_map), Esc back; no fast travel |
| SC25 | Cell phone: Missions / Phone / Contacts / Music | in-game cell keys | capture list rows with Up/Down; never select call/mission actions |
| SC26 | Rewards / Stats / Cheats / Upgrades | pause or cell menus | capture rows; cheats page never Enter (would toggle cheats); Esc back |
| SC27 | Store / DLC / Clip select / Silverlink | main menu or pause where available | capture only; clip select dialog has 4 options with default 0 (never Enter) |
| SC28 | Campaign / New game / Continue | main menu rows 1-2 | never Enter on New Game/overwrite; capture row tooltips only; no save-slot mutation |
| SC29 | Native vkeyboard / text entry | e.g. save name/clip name | `Type-Text` cover for the native engine dialog; cancel with Esc, never confirm |

Common in-game rules: pause a real save only; never accept save/overwrite/delete/quit
confirmations; never start matchmaking; switch to read-only capture unless a value has a
guaranteed restore cycle; close the pause menu before ending the scenario.

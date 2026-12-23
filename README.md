# SR4 Alt+Tab + Monitor Hot-Plug + Online Fix

A small proxy `dinput8.dll` for **Saints Row IV: Re-Elected** (Steam PC, x64 `sr_hv.exe`) that

- turns the game's `Fullscreen=true` mode into a borderless fullscreen window, makes **Alt+Tab** instant and flicker-free, places the window on the selected monitor, and handles **monitor hot-plug** at runtime (the 1.0.x Alt+Tab / hot-plug fix, unchanged); and
- adds a **Steam-native online backend** for co-op (Steam friends, lobbies, invites and Steam P2P — the pre-Re-Elected Steam behaviour) while keeping the original **Epic/EOS online stack** intact for Epic players and Steam ↔ Epic crossplay, with a mode-aware Network menu, separate Steam/Epic friend entries, a full-Unicode text overlay for any nickname, a friend search box with F1/F2/F3 filters, an `Options → SR4 FIX` settings screen (language — switching the game's native menus and text live — native subtitle policy / optional English subtitle override, skip startup loading), a built-in full Ukrainian localization (every PC-loadable game string and caption) and full localization of the SR4 FIX / co-op screens in all official languages.

No game files are modified. The fix only patches the running process memory (and substitutes a few interface Lua scripts in memory) and writes log files. There is no installer, service, autostart or registry change. The real `EOSSDK-Win64-Shipping.dll` stays installed and untouched.

> **Supported game build:** Steam app `206420`, Steam buildid `10919019`, `sr_hv.exe` FileVersion `1.0.7.1`, 28,780,032 bytes, SHA-256 `3528A583C78FC6586EF121C15D7A0136B80C1A8C18F7003B68ABAA0F1E3DF20B`. The loader is locked to this exact executable. On any other build it logs `build check: UNSUPPORTED game build` and disables itself, leaving the game unmodified. See [`SUPPORTED_BUILD.txt`](SUPPORTED_BUILD.txt).

## Features

### Display fix (1.0.x, unchanged)

- **Alt+Tab without flicker** — fullscreen becomes a borderless, non-topmost popup window; focus loss no longer switches the game to windowed mode or minimizes it. The display mode is not changed and no `D3DProxyWindow` is created.
- **Alt+Enter toggle** — still switches between borderless fullscreen and a normal bordered window.
- **Correct monitor selection** — `Options → Display → MONITOR` (PRIMARY / SECONDARY) works even without DXGI exclusive fullscreen; the window is placed at the selected monitor's origin.
- **Monitor hot-plug detection** — the loader polls DXGI outputs every ~350 ms (two-sample debounce, ~0.7 s):
  - if the monitor currently used by the game disappears, the game switches to the primary monitor (same resolution/refresh if supported, else desktop mode, else 1920×1080@60), moves the window, and updates `DisplayIndex`, `ResolutionWidth`, `ResolutionHeight`, `RefreshRate` in `display.ini`;
  - the in-game display/mode tables are rebuilt so the Display menu reflects the live monitor set (with one monitor the `MONITOR` row disappears; after reconnecting a monitor it comes back — reopen the Display menu if it was open during the change);
  - if a monitor is added while the active one stays connected, the list is refreshed and the game stays where it is.
- **Graceful update protection** — a SHA-256 build lock checked before any memory patching. An updated `sr_hv.exe` is never patched with stale offsets.
- **Reproducible build** — `build.ps1` uses MSVC `/Brepro`; the released DLL has a stable SHA-256 for a given toolchain.

### Online fix (new in 1.1.0, invite/overlay/Unicode/config refinements in 1.1.1, full release in 1.2.0)

- **Steam-native co-op backend** (`mode=auto` on Steam launches, or `mode=steam`): the loader intercepts all 92 `EOSSDK-Win64-Shipping.dll` imports of `sr_hv.exe` in memory and answers them with an EOS-compatible layer built on Steamworks — Steam lobbies (create/update/search/join/leave, invites, session attributes), Steam friends and rich presence, and Steam Datagram Relay P2P (`ISteamNetworkingSockets` v012). The game's login, lobbies, invites, friend lists and P2P then run over Steam as in pre-Re-Elected versions. `EOSSDK-Win64-Shipping.dll` remains installed and loaded; nothing is deleted, renamed or replaced on disk.
- **Epic/EOS passthrough** (Epic launches, or `mode=eos`): the EOS import table is left untouched, so the original Re-Elected EOS online works as before — Epic friends, Epic invites, EOS lobbies and P2P, and the Epic overlay (Shift+F3).
- **Crossplay Steam ↔ Epic**: EOS is the common transport. An Epic player keeps the default setup. A Steam player who wants to play with Epic players sets `mode=eos` in `sr4fix.ini` and restarts; the game then runs on the real EOS stack while still launched from Steam (and the Steam friend list rows remain available). `mode=steam` is Steam ↔ Steam only — the loader logs `online: Steam-native shim active ...; Epic cross-play requires mode=eos` at startup.
- **Mode-aware Network menu**: in the co-op/Network menu a Steam entry and an Epic entry sit next to the untouched System Link entry, with mode-aware notices and tooltips. The common **Join** friend screen lists friends from both channels when both are usable (Steam friends via the native bridge + Epic/EOS friends directly from the real EOS SDK), labelling every row with ` (Steam)` / ` (Epic)` (suffixes are always shown, also in single-channel lists). Invites and joins route per channel: Steam invites go through `ISteamFriends::InviteUserToGame` with `-connect-lobby=0<PUID>` and Steam joins read the friend's `connect` rich presence and trigger the game's own pending-join path; Epic invites/joins use the Epic/EOS bridge (or the original native EOS paths).
- **Separate Steam and Epic invite entries (1.1.1)**: the pause-menu co-op options screen (in-game, co-op not started) now has explicit **Invite Steam Friends** and **Invite Epic Friends** rows instead of one mixed invite button. The Epic row opens an Epic-only friend list (native EOS friends, never Steam friends) and the Steam row opens a Steam-only friend list (never Epic friends); the Steam row is shown only when Steam is usable (Steam mode, or Steam available in `mode=eos`), and the Epic row is hidden in `mode=steam`. Both rows are disabled while the game is not joinable. The lobby "Invite Friends" sub-view still merges both channels (for inviting either) with `(Epic)` / `(Steam)` suffixes.
- **Overlays open with the invite screen (1.1.1)**: opening the Epic invite list automatically calls `EOS_UI_ShowFriends` (Epic overlay, Shift+F3) and opening the Steam invite list automatically calls `ISteamFriends::ActivateGameOverlay("friends")` (Steam overlay, Shift+Tab); the lobby invite sub-view opens the overlay of the active channel. The Shift+Tab / Shift+F3 hotkeys keep working as before.
- **Unicode/Cyrillic friend names (1.1.1)**: friend names in the invite/join/lobby lists and `(Steam)` / `(Epic)` suffixes are re-encoded as VINT compact-wide UTF-16 strings (`sr4fix_label`), repairing UTF-8 and double-encoded EOS names under the game's `"C"` locale, so Cyrillic and other non-Latin nicknames display correctly. Channel suffixes use plain parentheses instead of `[...]` markup (brackets are parsed as VINT tokens and rendered as `[unrecognized: ...]`).
- **Stability patches, on by default** (`[patches] stability=1`): partner watchdog timeouts 20 s → 120 s (two sites), presence/joinability refresh 3000 → 1000 ms, Connect_Login retry 20000 → 10000 ms.
- **Optional loading patches, off by default**: `loading=1` enables three scheduler/join/thread `Sleep(1/2)` → `Sleep(0)` patches; `loading_async=1` enables the experimental overlapped-cfile read-pool set (medium risk, all three or none). Enable only for A/B testing.
- **DLC untouched**: no DLC file, table, save or entitlement is modified; no DLC ownership check is added or bypassed. The mod works for every owner of this game build, and playing DLC content still requires the DLC to be present in the hosting player's install.

### Text, settings, language and startup (1.2.0; live switching, full Ukrainian table, UI fixes in 1.3.0; native Ukrainian engine fonts in r134; Ukrainian HUD audio captions in r135)

- **Native Ukrainian engine fonts (r134)**: Ukrainian text is encoded into the game's own VF3 bitmap glyph codes and drawn by the native fonts. The eight missing glyph slots (`Є є Ґ ґ — → « »`; the header font is uppercase-only plus `« »`) are patched into the loaded VF3 tables in memory, and the immutable D3D11 atlases are replaced by cloned `DEFAULT` textures carrying the patched BC2/BC3 blocks with matching SRVs (memory-only, fail-closed). Ukrainian menus, pages, labels and live switches now use native measurement, wrapping, scaling and clipping — no DirectWrite overlay cost or layout drift. The overlay remains for genuinely non-native text (CJK/emoji/unmapped) and mod-created overlay UI (co-op info line, search box).
- **Ukrainian audio captions (r135)**: English ship/romance/persona captions that bypass `loc_get` (raw audio-blob text passed straight to the HUD subtitle funnel) are translated in `uk` mode by a fail-closed hook at RVA `0x3D18F0` using an exact reverse map of the 10,980 unique English caption lines from the `voice`/`subtitle`/`voice_script` corpus (542,751 UTF-16 units in 271 chunks, max 543 wchars; majority variant wins; UK values reuse the glyph-coded blob, so captions draw in the native VF3 fonts). Active only when `ui_language == uk && subtitles_en == 0`; unknown, already-Ukrainian or overlong text passes through; non-UK and `subtitles_en=1` are pass-through. The Ukrainian name Shaundi is consistently `Шаунді` across the table (400 rows).
- **Full-Unicode text everywhere**: any laid-out game text containing non-ASCII characters outside the built-in Ukrainian native path (CJK, hieroglyphs, symbols, accented Latin, emoji…) is drawn by a Direct2D/DirectWrite overlay with system font fallback instead of the engine's small Latin-only bitmap fonts. Text that fits the native fonts stays native (official-language menus are untouched). The sanitiser keeps valid UTF-8 and supplementary pairs; emoji may render monochrome or be skipped.
- **Native-width text measurement**: the engine's text-width functions are hooked so DirectWrite advances are used for non-ASCII text outside the native Ukrainian path (calibrated per font/size against the engine's own glyph metrics). Other non-Latin text lays out at native size; Ukrainian uses the engine's own VF3 metrics directly (r134).
- **Real Epic friend list**: in EOS mode the Epic list is read directly from the real EOS SDK (friends, names, presence), so Epic rows are real Epic friends, never Steam people under an Epic label. Steam rows always come from Steamworks. Channel suffixes ` (Steam)` / ` (Epic)` are always shown.
- **Search, filters, hints, colours**: the invite/join/lobby friend lists have a search box above the list (type to filter, Unicode-aware, case-insensitive); `F1` = all, `F2` = Steam only, `F3` = Epic only (when both backends are available); friends in a joinable game are highlighted in the purple accent, idle online friends are grey; native keycap hints (Back, Restore defaults, filter keys) are shown.
- **`Options → SR4 FIX` settings screen** (regular pause/title Options, 5th row): `LANGUAGE` (native `TYPE_BUTTON` row — no `< >` arrows; Enter/A opens the language chooser page), `DEFAULT SUBTITLES` (ON = force English captions; OFF = native subtitles), `SKIP STARTUP LOADING` (logos + boot overlay ~24 s → ~9 s to the menu, next launch). `F1` restores defaults. Every change is saved to `sr4fix.ini` immediately.
- **Official languages + full Ukrainian localization**: official entries load the game's native language tables at startup; `uk` serves the built-in **full Ukrainian localization table** — every PC-loadable game string (28,466 runtime entries: 28,459 translated + 7 multi-table conflicts resolved; 20,439 unique strings) plus 52 raw mod UI strings, including all 17,573 English subtitle/caption hashes. A language change applies immediately to the game's native menus, headings and dialogs too: the loader reloads the engine's own localization tables in the running game (~16–63 ms: the 19 base-name keys are unregistered, the `main_sr4_game` install context is opened, `load_language_code` runs, the boot font setup is repeated, the 7 DLC tables are reloaded, `CONTROL_OKAY/YES/NO` is refreshed, subtitles are re-applied through the existing hook, active text is marked dirty, the news ticker is rebuilt and the overlay width-measure caches are reset). The old `LANGUAGE` row was removed from the co-op options; the six `SR4 …` config rows stay there.
- **Subtitles**: `subtitles_en=0` (default) uses the game's own subtitle policy — with `language=uk` Ukrainian captions follow the native Gameplay Subtitles toggle (remembered in the profile; a live switch to `uk` defaults them ON): cutscene/tag captions come from the full table and raw English audio captions (ship/romance/persona) are translated at the HUD subtitle funnel (r135); `subtitles_en=1` returns the baked English subtitle/caption strings (17,573 entries) from the localization lookup and forces the engine subtitle flag on, whatever language is selected (audio captions stay English); toggling it off restores the game's own flag value live.
- **Invite popup during loading is suppressed** (the friends/invite window no longer appears over the loading screen).

### Live UI fixes and localization (1.3.0)

- **Overlay clipping (r131)**: the full-Unicode overlay replays the engine's VINT clip rectangle (captured from the document's clip stack) for text and quads, so scrolled lists (for example Ukrainian `DISPLAY` rows below the visible list window) no longer draw over the tooltip or the hint bar. Text and quad events are replayed in engine draw order, so dialogs cover list rows and the inline search box does not show through dialogs.
- **LANGUAGE row is a native button with an in-screen chooser (r133)**: `LANGUAGE` is a native `TYPE_BUTTON` row (native A-button highlight, no toggle/slider arrows). Pressing Enter/A opens the native `Vdo_mega_list` `TYPE_BUTTON` chooser page in the same screen document with all 10 language entries (current language preselected, 7-row scrolling window sized to the native PC Gameplay list clip with the native scrollbar; the 10 rows stay inside the list region above the tooltip/hint bar); A/click applies the language and returns to SR4 FIX, B/Esc returns without writing. Language entries are cached per current selection and the switch/save runs once on apply; active patched screens (SR4 FIX, chooser page, main-menu co-op top, pause co-op, invite/lobby/join lists) schedule one deferred next-tick relayout through the C epoch counter (`sr4fix_loc_epoch`, bumped after the engine-table post-load pass) instead of redrawing inside the input callback. The old appended-dialog hack (`dialog.lua` / `dialog_box_open_many`) is retired: 10 embedded patched Lua scripts.
- **Unified native description placement (r133)**: descriptions use the game's bottom slots everywhere — SR4 FIX: native tooltip (`tool_tip_text`); main-menu CO-OP OPTIONS: native bottom-left `logged_in_text` VINT object (`word_wrap`, `wrap_width` 830); pause-menu CO-OP OPTIONS: the overlay's bottom info line at the native description position (scaled, word-wrapped, clamped on-screen); friend-list filter state is shown by the native F1/F2/F3 hint bar and the list, never the header crumb. Nothing writes the header `text_crumb` any more.
- **Overlay scaling, wrap and width metrics (r133)**: the overlay scales synthetic info/search geometry (x/y, font px, wrapping, caret, dirty rectangles) with the native UI height scale (back-buffer height / 720, 1.5× at 1080p); the bottom info line wraps at the native width and clamps to the screen; non-ASCII width caches are keyed by primary font + pixel size + class and reset whenever the engine rebuilds fonts or switches language (`sr4_unicode_reset_metrics`); DirectWrite formats never fall back to a wrong size (a failed size is skipped and logged once).
- **JP-mode crash fix and chooser labels (r133 follow-up)**: encoded style font ids (`0x80000000 | n`) are resolved by the engine per language; the overlay had masked them to 12 bits and could pick an unloaded font slot in JP, hitting the engine glyph lookup's unchecked NULL dereference (`0xBE7C4F`) when the JP SR4 FIX page was drawn. `src/sr4_unicode.cpp` now validates `font_lookup` before every glyph lookup/calibration/measure, passes raw encoded ids through, returns width 0 for unloaded slots and folds all 32 bits into the width cache key (encoded styles stay on the overlay). In the language chooser, the Russian/Ukrainian rows are localized via `Sr4_L` (`RUSSIAN` added to `UA_TEXT`/`UI_I18N`, 52 × 7): UK keeps the self-names, US shows `RUSSIAN`/`UKRAINIAN`, official languages show localized names (JP `ロシア語`/`ウクライナ語`). Pressing Enter on the JP SR4 FIX page and the JP chooser were live-verified in the clone on the final build (`EXP05c`, 12/12 checks; `SC19` 105/105, including localized JP chooser labels `ロシア語`/`ウクライナ語`).
- **SR4 FIX / co-op UI in every official language**: the settings screen, tooltips, co-op config rows and dialog texts are translated into French, German, Italian, Spanish, Polish, Russian and Japanese (52 entries × 7 languages) in addition to English and Ukrainian. Tooltips no longer single out Ukrainian; the language hint reads "Language: switches the game's native menus and text immediately." and the subtitle hint "Subtitles: ON = force English; OFF = native subtitles. Live."
- **News ticker**: rebuilt after a language change so its fragments re-anchor in the new language.
- **Live test sweep** (`tools/live_sweep/`): documented, safe PowerShell harness that drives the menus and captures screenshots with per-run `summary.json`, blank-frame detection and a dialog-frame detector, cold-boot profiles (`uk`/`en`/`fr`/`auto`) and 20+ scenarios (every options page, controls/remap, display, audio, co-op options, extras/credits, dialog showcase, quick tours, live language reload). See `tools/live_sweep/README.md`.

## Download and installation

1. Download `SR4_AltTab_Fix.zip` from the [Releases](../../releases/latest) page (or build it yourself, see below).
2. Close the game completely.
3. Copy `dinput8.dll` from the archive into the game folder — the folder that contains `sr_hv.exe` (Steam: Library → right-click *Saints Row IV* → Manage → Browse local files).
4. Start the game through Steam (or through Epic if you play on Epic; the Epic install uses the same `sr_hv.exe` build and `EOSSDK-Win64-Shipping.dll`).
5. Optional: on first launch the loader creates `<game folder>\sr4fix.ini` with the default settings; edit it by hand or change the settings in-game (`Options → SR4 FIX`, or the `SR4 …` rows in the pause-menu co-op options; see below).

The archive contains:

| File | Purpose |
|---|---|
| `dinput8.dll` | The loader/fix (x64), 5,671,936 bytes, SHA-256 `C2EB1669DB6DAF05603E7164EF64BC171F283B209020D1B002158DABB8A5F885` |
| `README.txt` | Short install/verify/uninstall readme |
| `SUPPORTED_BUILD.txt` | Exact supported game build identity, hashes and test notes |
| `remove-fix.bat` | Drag-and-drop uninstaller (does not need to be copied into the game folder) |

### Configuration (`sr4fix.ini`, auto-created)

`sr4fix.ini` lives next to `sr_hv.exe`. If it is missing on launch, the loader creates it automatically with the commented default template below (no manual file creation needed; if the file already exists it is never overwritten at startup). Missing keys use the defaults; unknown keys and comments are preserved when settings are saved; inline `;`/`#` comments are supported.

```ini
[online]
; auto  = Steam-native shim when launched through Steam, real EOS otherwise (default)
; steam = force Steam-native shim (Steam <-> Steam only; no Epic crossplay)
; eos   = force real EOS passthrough (required for Steam <-> Epic crossplay)
mode=auto

[patches]
stability=1       ; co-op watchdog/presence/connect-retry stability patches (default on)
loading=0         ; scheduler/join Sleep(0) patches (opt-in)
loading_async=0   ; experimental overlapped-cfile read pool set 1A (opt-in, medium risk)
diagnostics=0     ; reserved diagnostics flag (no hook consumer yet)

[log]
verbose=0         ; 1 = also write DEBUG lines to sr4_fix.log

[ui]
language=auto     ; auto | us | fr | de | it | es | pl | ru | jp | uk
subtitles_en=0    ; 1 = English subtitles whatever language is selected; 0 = native subtitles (Ukrainian with uk; Gameplay toggle applies)
skip_boot=0       ; 1 = skip startup logos/loading, open the main menu sooner (next launch)
```

**Changing settings in-game:** `Options → SR4 FIX` (regular Options menu) edits `language`, `subtitles_en` and `skip_boot`; changing a value saves `sr4fix.ini` immediately (comments and unknown lines are kept; a warning dialog appears only if the file cannot be saved). `subtitles_en` and `language` apply immediately: selecting a language reloads the game's native localization tables live (measured 16–63 ms) and rebuilds the ticker; if the live reload fails, the value is still saved and a warning dialog asks to restart. `skip_boot` takes effect on the next launch. `F1` opens the native restore-defaults confirmation. The pause-menu co-op options screen still has six extra toggle rows: `SR4 MODE (RESTART)` (`auto` / `steam` / `eos`), `SR4 STABILITY PATCHES (RESTART)`, `SR4 LOADING PATCHES (RESTART)`, `SR4 ASYNC LOADING (RESTART)`, `SR4 DIAGNOSTICS (RESTART)` (`OFF` / `ON`) and `SR4 VERBOSE LOG (LIVE)` (`OFF` / `ON`); `verbose` takes effect live, the rest after a restart. The backend is selected once at DLL load, so the mode cannot be switched without restarting.

**Choosing a channel in-game:** the co-op/Network menu shows separate Steam and Epic entries (plus the original System Link row). `mode=auto` on a Steam launch uses the Steam-native backend; to join or host with Epic players from Steam, set `mode=eos` (in-game via `SR4 MODE` or in the file) and restart. In the in-game co-op options (co-op not started) there are two invite rows: **Invite Steam Friends** (Steam-only friend list + Steam overlay) and **Invite Epic Friends** (Epic-only friend list + Epic overlay).

### Verify that it works

After launching the game, open `<game folder>\sr4_display_fix.log` and `<game folder>\sr4_fix.log`.

`sr4_display_fix.log` (display fix + hotplug; unchanged format):

```text
dpi: pmv2_call=0 fallback_call=1
SR4 Alt+Tab display fix loader 1.2.0
build check: OK (Saints Row IV Steam app 206420 build 10919019, sr_hv.exe 1.0.7.1 (28,780,032 B, PE 2023-04-03))
sr_hv.exe sha256=3528a583c78fc6586ef121c15d7a0136b80c1a8c18f7003b68abaa0f1e3df20b size=28780032
...
patches applied: 9/9
hotplug monitor thread: started
```

`sr4_fix.log` (config, online backend, patch groups, UI layer); lines are prefixed with `[HH:MM:SS.mmm][pid:tid][INF]`:

```text
===== SR4 Alt+Tab + Online Fix loader 1.3.0 (pid ...) =====
config: file_loaded=1 created=0 mode=auto stability=1 loading=0 loading_async=0 diagnostics=0 verbose=0 language=auto
display patches: all applied (hotplug thread started)
patches[stability]: enabled live 4/4
patches[loading]: disabled by config
patches[loading_async]: disabled by config
patches[boot_skip]: disabled by config
loc: language=auto -> engine language left to the game (initial index -1)
loc: loc_get hook active at rva 0x4b5570 (stub ..., tramp ...; 28466 Ukrainian tags, 17573 English subtitle entries)
loc: subtitles flag setter hooked at rva 0x3d1e60 (flag 0x17d3744; [ui] subtitles_en forces it on)
online: backend=steam-shim (...)            # or: online: backend=eos-passthrough (...)
online: detection: SteamClientLaunch=... SteamGameId=206420 ...
online: Steam-native shim active (Steam lobbies + Steam P2P); Epic cross-play requires mode=eos
ui: luaL_loadbuffer detour active at rva 0xd04110 (14-byte abs jmp), 10 embedded Lua scripts
ui: game_is_pc_epicstore patched to false (STEAM mode; byte at rva 0x4f083f)
ui: sr4fix_* bridge ready (34 functions, registered raw into globals per patched-script load)
unicode: width hook active (measure_pair slot 0x63c0ea0 -> 0x4ed4a0, measure_string)
unicode: layer hooks active (doc=0xce2070 quad=0x5044f0)
unicode: text callback hook active at rva 0x63c0f40; full-Unicode overlay enabled
loader init complete
```

After a live language change the log shows the engine-table reload: `loc: unregistered 19 loc table keys for code US (loc map count 18 -> 0; resource context none)`, `loc: resource install context opened (main_sr4_game) before load_language_code(FR)`, `loc: after load_language_code(FR): loc map count 12 (expected 12 base tables)`, `loc: reloaded 7/7 DLC loc table(s) for FR`, `loc: live switch ok tid=... old=US(0) new=FR(5) reload=1 elapsed=31ms` and `config: apply language=fr saved=1 live_switch=1 code=FR index=5`. With `[ui] language=ru|de|pl|jp|…` at startup the `loc:` line shows the pre-seeded engine index (`loc: language=ru -> engine language index pre-set -1 -> 12 (ok)`), and with `skip_boot=1` the boot lines show `patches[boot_skip]: enabled 4/4` and `patch 'logo_skip_videos': applied at rva 0x4b6e1b (boot skip)` in `sr4_fix.log`. A fresh launch with no `sr4fix.ini` logs `config: created default sr4fix.ini (1108 bytes)` and `file_loaded=1 created=1 …`.

In `mode=eos` / Epic launches the online lines instead read `online: backend=eos-passthrough (...)`, `online: real EOS passthrough (EOS IAT untouched)`, and `ui: game_is_pc_epicstore left unchanged (EOS passthrough mode)`.

If the game was updated, the log instead shows:

```text
build check: UNSUPPORTED game build, sr_hv.exe sha256=<actual> size=<actual>
supported build: Saints Row IV Steam app 206420 build 10919019, sr_hv.exe 1.0.7.1 (...)
expected sr_hv.exe sha256=3528a583c78fc6586ef121c15d7a0136b80c1a8c18f7003b68abaa0f1e3df20b
loader disabled: no patches applied, no hotplug thread; game runs unmodified
hotplug monitor thread: disabled (unsupported build or incomplete patches)
```

Even on the supported build, if a patch signature is missing or not unique, that patch is logged as failed and the log shows `patches applied: X/9` (< 9); the hot-plug thread is then disabled. Extra patch groups are all-or-nothing per group (`patches[<group>]: N/N applied` or `group disabled (verification failed at '<name>')`); a failed group never disables the display patches, the other groups or the online backend.

### Uninstall

Close the game and delete `dinput8.dll` (and optionally `sr4fix.ini`, `sr4_display_fix.log`, `sr4_fix.log`, `sr4_display_fix.log.bak`) from the game folder. Alternatively drag-and-drop the game folder onto `remove-fix.bat`, or run `remove-fix.bat "<game folder>"`.

## Notes and limitations

- **Online modes are per-launch.** A single process cannot run the Steam-native shim and the real EOS stack simultaneously, so the fix ships per-launch modes: `mode=steam`/`auto` on Steam = Steam-native; Epic launch or `mode=eos` = real EOS. Crossplay Steam ↔ Epic requires the Steam player to select `mode=eos`.
- **Verification status.** Version 1.3.0 (r135) is verified offline (clean `/W4` build of 26 sources = 25 C + 1 C++, 23/23 patch sites + hook/data targets verified including native-font and `hud_subtitle_funnel` hooks, `test_core` ALL OK, `test_shim` 190/190, `test_ui` 552/552, Lua 5.1 mock UI suite 56/56 scenarios / 2374 checks, `test_uk_table.py` ALL OK with reverse-map invariants, `build_loc.py --check` OK and `check_r130.py` PASS). Live checks on a hardlink clone of the game (real game folder untouched) covered r131, r133, r134 and r135. **r135 final-build clone pass (2026-12-23, windowed 1280×720, DLL `C2EB1669…F885`):** `SC20` 10/10, 7 shots, 30.7 s (caption hook install line `caption: HUD subtitle funnel hooked at rva 0x3d18f0` with 10,980 reverse EN→UK entries / 542,751 EN units / max 543 wchars; INI unchanged); `SC23` 32/32, 35 shots, 85.9 s; `SC19` 105/105, 49 shots, 89.5 s; `SC21` 3/3, 44 shots, 85.1 s; `SC22` 4/4, 25 shots, 57.2 s — zero failures, only the known dummy-swapchain info line. **Test-only gameplay proof (clone offline has no profile, so the test build forces the subtitle flag byte to 1):** `SC25_r135_caption_hud-proof3` 4/4 PASS, 17 shots, 82 s on test-only build `6D12C596…`; log `caption: translated UK subtitle #15 en_fnv=0xb4ca0f3a (reverse entries=10980)`; shot `014_14_wait_30s.png` shows the single native-VF3 HUD caption `Гаразд, Шаунді, спершу ми вдаримо по одній із тих угод, про які ти казала.` above the Ukrainian cutscene subtitle with zero overlay. **r134 clone pass (DLL `549E0AF3…B5146`):** `SC23` 32/32, 35 shots, 91.2 s; `SC19` 105/105, 49 shots; `SC20` 9/9, 7 shots; `SC21` 3/3, 44 shots; `SC22` 4/4, 25 shots (153 assertions, 160 shots total, all non-blank, zero native-font failure/exception lines, zero raw UK text routed to overlay). **Historical r133 clone pass (DLL `34833803…F31B`):** `EXP05c` 12/12, 11 shots; `SC19` 105/105, 49 shots; `SC20` 9/9, 7 shots; `SC21` 3/3, 44 shots; `SC22` 4/4, 25 shots (136 shots total, 0 blank). **Still unverified live (`UNVERIFIED — needs live experiment/test`):** FPS/performance measurement at 1080p/1440p/ultrawide and full gameplay/cutscene/HUD/mission coverage, signed-in/co-op screens (6-row main menu, CO-OP OPTIONS bottom-left description, pause CO-OP info line, invite/lobby lists, deferred relayout), visible native Gameplay Subtitles toggle edge cases in gameplay, real ship/persona audio playback caption capture without the test-only flag force, switching during active gameplay/loading, rollback after a real load failure, `auto` after an explicit boot, real-folder gameplay verification of r135 after installation (installed into the real Steam folder on 2026-12-23 as `dinput8.dll` `C2EB1669…F885`, previous r134 kept as `dinput8.dll.r134.bak`, INIs untouched) and signed-in/real two-account testing. The older `SC00`–`SC18` scenarios encode r131 expectations and were not rerun against r135. Details: `D:\sr4-re\reports\r135\IMPLEMENTATION.md`, `docs/REPORT.md` §15; historical reports `D:\sr4-re\reports\r134\IMPLEMENTATION.md`, `D:\sr4-re\reports\r133\IMPLEMENTATION.md`.
- **Live language switch limits:** the language matrix uk↔fr/jp/de/es/it/pl, chooser open/tour/cancel and INI persistence are live-verified in the clone; switching during active gameplay/loading, `auto` after an explicit boot, the rollback path after a real load failure, visible subtitle-flag edge cases in gameplay and signed-in/co-op screens are not yet covered live; the switch is memory-only and never edits game files.
- **DLC** is untouched; playing DLC missions requires the DLC to be present in the hosting player's install.
- In Fullscreen mode the resolution in `display.ini` must match the monitor resolution (for example 1920×1080), otherwise the borderless window does not cover the whole screen. Use Windowed for other resolutions.
- Only one `dinput8.dll` can exist in the game folder; it conflicts with other mods/loaders that use the same proxy name.
- The 32-bit `SaintsRowIV.exe` launcher does not load this x64 DLL; the real game is `sr_hv.exe`.
- A monitor hot-plug picks a mode supported by the new monitor; if the Display menu is open at that moment, close and reopen it to refresh its list.
- Windows x64 only. No DXVK or other wrapper is needed; the game uses native D3D11.
- Tested display fix environment: Windows 11 Pro 10.0.26300 x64, Acer Nitro AN515-57 with an internal 1920×1080 display (125% scaling) and an external ASUS VZ24EHF 1920×1080 monitor.

## How it works (short version)

`sr_hv.exe` imports `DirectInput8Create` from `dinput8.dll` and 92 functions from `EOSSDK-Win64-Shipping.dll`. The loader exports `DirectInput8Create`, forwards it to `%SystemRoot%\System32\dinput8.dll`, and in `DllMain` (after the SHA-256 build lock) does the rest in memory:

1. **Display patches** — nine byte-signature-located `.text` patches (skip `SetFullscreenState(TRUE)` at init and on mode switch, remove `WS_EX_TOPMOST`/`HWND_TOPMOST`, skip focus-loss windowed/minimize, skip the startup windowed fallback); the hot-plug thread rebuilds display/mode tables from live DXGI outputs and queues changes through the game's pending-change mechanism.
2. **Extra patch groups** — `stability` (default on: 2 watchdog timeout immediates 20 s → 120 s, presence timer 3000 → 1000 ms, connect retry 20000 → 10000 ms), `loading` (opt-in: 3 scheduler/join/thread sleeps → 0), `loading_async` (opt-in set 1A: overlapped `cf_open` flag/mirror + force read-pool path) and `boot_skip` (opt-in `skip_boot=1`: skip the two startup logo videos and cut the boot-overlay waits to 1 ms). Each group is verify-all-then-write and all-or-nothing.
3. **Localization and subtitles** — `[ui] language` pre-seeds the engine's language-index global before the engine loads its language tables (official languages), hooks `loc_get` for the built-in full Ukrainian table (28,466 active hash-keyed entries in a sorted index + 449-chunk glyph-coded blob, 899,315 units, including all 17,573 caption/subtitle hashes; entries are UK VF3 glyph codes in UK mode) and for the baked English subtitle/caption override (`subtitles_en`), hooks the engine subtitles flag setter so `subtitles_en=1` can be forced live and restored, and (r135) hooks the engine HUD subtitle funnel `0x3D18F0` to translate raw English ship/romance/persona audio captions in uk mode via an exact reverse map (10,980 EN keys, pass-through for unknown/non-UK/`subtitles_en=1`). A language change in-game runs the engine's own table reload in memory: unregister the 19 base-name loc-map keys (`0x4B6B20`), open the `main_sr4_game` resource context (`0xCBBB10`/`0xCBBd90`), `load_language_code` (`0x4B6590`), boot font setup (`0x233A00`), reload `dlc1`…`dlc7` through `localization:<dlcname>` contexts (`0x4B5E20`), refresh `CONTROL_OKAY/YES/NO` (`0x4B5770`), mark active text dirty (`0xCDFCC0`), reset the overlay width-measure caches (`sr4_unicode_reset_metrics`) and bump the UI refresh epoch (`sr4fix_loc_epoch`); the new language strings for the mod screens come from the generated UI_I18N table via the `sr4fix_trl` bridge.
3. **Online backend selection** — once at DLL load from `sr4fix.ini [online] mode` plus launch markers (Steam environment variables `SteamClientLaunch`/`SteamGameId`/`SteamAppId`, `-epic*`/`-com.epicgames*` command-line markers, presence of `steam_api64.dll`). `mode=auto`: Steam launch → Steam-native shim; otherwise real EOS passthrough.
4. **Steam-native shim** (STEAM mode) — patches the main module's EOS IAT slots (RVAs `0x1400110`–`0x14003E8`) to dispatchers implementing the EOS surface on top of a lazily resolved Steamworks API (`steam_api64.dll` is already loaded by the game because `EOS_Initialize` returns success and the game proceeds to `SteamAPI_Init`): identity handles mapped to/from SteamID64, auth/connect/login, sessions/lobbies/search/invites, presence/friends/userinfo/external-account mapping, and P2P over `ISteamNetworkingSockets` v012 listen sockets with `SymmetricConnect` (P2P port 1) and a small reliability/channel framing. All 37 game EOS delegates are queued thread-safely and dispatched only from `EOS_Platform_Tick` on the game thread. On any IAT install failure the shim rolls back and logs a switch to passthrough.
5. **Lua UI layer** (both modes) — detours the in-memory `luaL_loadbuffer` wrapper, substitutes ten embedded patched interface scripts by chunkname basename (preserving the original chunkname so the engine's dynamic-globals tables stay intact; the LANGUAGE row opens an in-screen native `Vdo_mega_list` `TYPE_BUTTON` chooser page inside the patched `pause_options_difficulty.lua`, no extra dialog script) and registers 34 native `sr4fix_*` bridge functions raw into the Lua globals (bypassing the engine's `__newindex` metatable): Steam friends/join/invite helpers, EOS-direct Epic friends bridge (`EOS_Friends_*`, `EOS_UserInfo_*`, `EOS_Presence_*`, `EOS_Connect_*`, `EOS_Sessions_*`), Steam and Epic overlay triggers (`ISteamFriends::ActivateGameOverlay("friends")`, `EOS_UI_ShowFriends`), `sr4fix_cfg_get`/`sr4fix_cfg_set` for the in-game `sr4fix.ini` rows, `sr4fix_lang_count/code/name` for the language list, `sr4fix_label` (VINT compact-wide UTF-16 name/suffix encoder), `sr4fix_trl` (localized UI strings), `sr4fix_lang_live_ok` (live-switch result), `sr4fix_loc_epoch` (deferred relayout tick), `sr4fix_coop_info` and the `sr4fix_search_*` functions. In STEAM mode it also patches the immediate of `game_is_pc_epicstore` (`mov edx,1` → `mov edx,0` at `0x4F083F`) so the UI takes the Steam branches; in passthrough mode that function is left untouched. The bridge reads Steam friends (persona, state, `GetFriendGamePlayed`, `GetFriendRichPresence("connect")`), parses joinable EOS ProductUserIds through the main exe's EOS imports (shim wrappers in STEAM mode, real EOS exports in passthrough), sends Steam invites (`InviteUserToGame(friend, "-connect-lobby=0<localPUID>")`) and performs Steam-row joins by calling the game's pending-join helper `0x999AE0(0, hostPuid, flag)`.
6. **Full-Unicode text** — the text draw callback slot (`0x63C0F40`) is hooked; non-ASCII text runs are rendered by a Direct2D/DirectWrite overlay in the `Present` hook (CPU-blended onto the back buffer) with system font fallback, and the engine's text-width functions (`0x63C0EA0`/`0x63C0EB0`) are detoured to return calibrated DirectWrite advances for non-ASCII characters. A Raw Input worker captures typing for the overlay search box (Unicode substring matching). In 1.3.0 the overlay also hooks document render (`0xCE2070`) and quad draw (`0x5044F0`) to replay text and quads in engine draw order, captures each document's active VINT clip rectangle (`[doc+0x5D0]`, entry N at `doc+16*N`) so clipped list rows are clipped or culled exactly like the engine, scales synthetic overlay geometry (bottom info line, search box, caret) with the native UI height scale, word-wraps the CO-OP info line, keys the width cache by primary font + pixel size + class and resets it on font rebuild / language switch. In UK mode Ukrainian strings are instead encoded into the engine's VF3 glyph codes and rendered/measured natively: the native-font hook (`0xBF8870`/registry scan) patches the body/header VF3 tables in memory and replaces the immutable D3D11 atlases with cloned `DEFAULT` textures (CopyResource + UpdateSubresource boxes + new matching SRVs swapped into the engine's view record); the overlay remains only for non-native text and mod-created overlay UI (co-op info line, search box).
7. **Logging** — `sr4_display_fix.log` keeps the original 1.0.x ring/append log; all new code writes `sr4_fix.log`.

All game-specific addresses (RVAs), signatures and globals are documented in [`docs/REPORT.md`](docs/REPORT.md) and the reverse-engineering report series.

## Build from source

Requirements:

- Windows x64;
- Visual Studio 2019/2022 or Build Tools with the **Desktop development with C++** workload (`vcvars64.bat`, `cl.exe`, x64 libs);
- PowerShell 5.1+.

From the repository root:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File build.ps1
```

Output:

- `dist\dinput8.dll` — loader (5,671,936 bytes, SHA-256 `C2EB1669DB6DAF05603E7164EF64BC171F283B209020D1B002158DABB8A5F885` with the current MSVC toolchain);
- `dist\SR4_AltTab_Fix.zip` — ready-to-install package (`dinput8.dll`, `README.txt`, `SUPPORTED_BUILD.txt`, `remove-fix.bat`), `1,824,901` bytes, SHA-256 `B70C38EF377A428EEB8F5DB7B6B2C73818668749B93BC0D4319E00A12507EF91`.

The script compiles every `src\*.c`/`src\*.cpp` (26 files = 25 C + 1 C++, including the generated `src\sr4_ui_lua_data.c`, `src\sr4_loc_data.c`, `src\sr4_native_font_data.c`, `src\sr4_ui_i18n_data.c` and `src\sr4_sub_data.c`) with `cl /nologo /utf-8 /O2 /MT /LD /D_CRT_SECURE_NO_WARNINGS /W4 ... /link /Brepro user32.lib gdi32.lib dxgi.lib ole32.lib` in a temporary folder, removes intermediate `.obj/.lib/.exp` files, and packs the release zip. `/Brepro` makes the DLL reproducible for the same compiler toolchain (the exact hash may differ across MSVC versions; the byte-patch behaviour does not).

To regenerate the embedded patched Lua scripts after editing `tools\lua_ui\patch_lua.py`:

```powershell
python tools\lua_ui\patch_lua.py          # rewrites src\sr4_ui_lua_data.c/.h + tools\lua_ui\patched\*.lua
$env:PYTHONPATH='<path to lupa 2.9 with Lua 5.1>'; python tools\lua_ui\test_ui_mock.py
```

Offline tests (sources under `tests\`): `test_core` (config auto-create/save/validation, language table, glyph-coded Ukrainian table decode, subtitle table, live-switch state helpers, backend/IAT helpers), `test_shim` (EOS shim + Steam layer, 190 checks), `test_ui` (UI helper/matching/parse/label-encoder/overlay/search + ordered-layer/clip + subtitle-policy/epoch + UK glyph codec/native-path/label-blob/native-font-data tests, 552 checks), Lua mock UI suite (56 scenarios, 2374 checks). To regenerate the localization tables after editing `tools\loc\build_loc.py` / `build_subtitles.py`, run `python tools\loc\build_loc.py` and `python tools\loc\build_subtitles.py` (they rewrite `src\sr4_loc_data.c`, `src\sr4_ui_i18n_data.c` and `src\sr4_sub_data.c`); the native-font VF3/atlas patch data is generated by `python tools\loc\gen_native_font_data.py` (`src\sr4_native_font_data.c/.h`); the Ukrainian table is generated from the canonical `tools\loc\uk_strings.tsv` (28,476 PC-loadable hashes: 28,459 translated + 7 multi-table conflicts resolved + 10 intentionally empty) and `build_loc.py` fails closed if any PC-loadable hash is missing or violates the translation contract. `python tools\loc\build_loc.py --check` verifies the TSV against the live US corpus (28,459 + 7 + 10), 52 raw UI texts, UI_I18N 52 × 7 and 46 Lua pairs; `python tools\loc\test_uk_table.py` checks corpus/TSV/generated-C/glyph-coded-blob parity and 17,573/17,573 caption coverage; `python tools\loc\check_r130.py` audits the r130 localization coverage (157/157 PC-loadable required tags, 2 console-only excluded; 0 Unicode problems). Build commands are plain `cl.exe` invocations like the one in the developer report.

### Verify a game executable

`tools/verify_build.py` (Python 3, standard library only) checks the supported build fingerprint, all 23 patch sites (9 display + 4 stability + 3 loading + 3 loading_async + 4 boot_skip, plus no overlap with each other or the EOS IAT), the hook targets (loc_get prologue, subtitles flag setter, glyph→Unicode helper, engine language-index global, native-font loader `0xBF8870`/VF3 setup/texture resolver/record helper and font-registry/D3D device data RVAs) and the live language-reload targets/data (load/unregister/DLC/context/font-setup RVAs, whitelist, code table, 11 table names, i18n tables):

```powershell
python tools\verify_build.py
# or explicitly:
python tools\verify_build.py "D:\Program Files\Steam\steamapps\common\Saints Row IV\sr_hv.exe"
```

It prints `PASS`/`FAIL` for the SHA-256 + size, PE timestamp/ImageBase/SizeOfImage, and each patch pattern (unique match and original bytes), and exits with code 0 only if everything matches.

### Runtime probe

`tools/probe_sr4.py` prints the running game's window class/rect/client area/style/exstyle/DPI, display modes, process module base and optionally renderer globals. Useful for checking borderless state and hot-plug tests. Run `python tools\probe_sr4.py --help` for options.

## Game updates and continuing development

The loader checks `sr_hv.exe` SHA-256 before patching. If Steam updates the game, the existing DLL logs `UNSUPPORTED` and does nothing — the updated game runs normally (without the fix), which is safe. To support a new game build, someone must re-locate the patch sites, the hot-plug globals and the EOS/Lua RVAs in the new `sr_hv.exe`, update the constants, rebuild and test.

Everything needed is preserved in the repository:

- [`docs/REPORT.md`](docs/REPORT.md) — reverse-engineering report: display config, DXGI/D3D11 renderer, window creation/apply paths, focus-loss minimize, startup fallback, display tables, patch table with RVAs and signatures, hot-plug/global-pending-change mechanism, live test results and limitations.
- [`docs/UPDATING_FOR_NEW_GAME_BUILD.md`](docs/UPDATING_FOR_NEW_GAME_BUILD.md) — step-by-step guide for updating the fix after a game update.
- [`SUPPORTED_BUILD.txt`](SUPPORTED_BUILD.txt) — exact identity of the supported build and test environment.
- [`CHANGELOG.md`](CHANGELOG.md) — version history.
- [`docs/NEXUS.md`](docs/NEXUS.md) — ready-to-paste Nexus Mods description.
- [`docs/STEAM_GUIDE.md`](docs/STEAM_GUIDE.md) — ready-to-paste Steam Community guide (not a Workshop item; Steam Guides → Modding or Configuration).

## Repository layout

```text
src/sr4_display_fix.c         DLL proxy, build lock, 9 display patches, hot-plug thread, DllMain
src/sr4_config.c/.h           sr4fix.ini parser + defaults + auto-create/in-game save
src/sr4_online.c/.h           online backend selection (Steam-native shim vs EOS passthrough)
src/sr4_extra_patches.c/.h    stability / loading / loading_async patch groups
src/sr4_iat.c/.h              main-module IAT lookup/interposition
src/sr4_log.c/.h              thread-safe sr4_fix.log
src/sr4_eos_shim.c/.h         92 EOS IAT wrappers (sh_*) + install/rollback
src/sr4_eos_imports.h         EOS import list (names + RVAs)
src/sr4_eos_handlers.h        sh_* handler declarations
src/sr4_eos_internal.h        internal EOS-layer types/state
src/sr4_eos_ident.c           opaque/SteamID64/16-byte identity handles
src/sr4_eos_core.c            auth/connect/login/presence/userinfo + callback queue/tick
src/sr4_eos_sessions.c        sessions/lobbies/search/invites
src/sr4_eos_social.c          friends/UI/desktop-crossplay-status
src/sr4_eos_p2p.c             P2P sockets, channels, reliability, packet queues
src/sr4_steam.c/.h            Steamworks layer (lobbies, friends, ISteamNetworkingSockets P2P)
src/sr4_steam_imports.h       Steam exports used by the layer
src/steam_abi.h               flat-C Steamworks ABI declarations (generated)
src/sr4_ui.c/.h               luaL_loadbuffer detour, sr4fix_* bridge (overlays/config/label/friends/search/trl/live-switch), epicstore patch
src/sr4_ui_lua_data.c/.h      generated embedded patched Lua scripts (10 scripts)
src/sr4_ui_i18n.c/.h          UI string translation lookup (UI_I18N by live language)
src/sr4_ui_i18n_data.c/.h     generated UI translations (52 entries x 7 languages)
src/sr4_unicode.cpp/.h        full-Unicode Direct2D/DirectWrite overlay, width-measure + ordered-layer + VINT clip hooks, Raw Input search capture
src/sr4_uk_text.c/.h          UK VF3 glyph-code codec (strict raw + idempotent, decode, native predicate)
src/sr4_native_font.c/.h      VF3 font loader hook/registry scan, in-memory font patch, D3D11 atlas clone + SRV swap
src/sr4_native_font_data.c/.h generated VF3 glyph/atlas patch data (body 8 slots + 7,056 B; header 6 slots + 44,800 B)
src/sr4_loc.c/.h              loc_get detour, engine language pre-seed + live table reload, subtitles flag hook
src/sr4_loc_data.c/.h         generated full Ukrainian localization table (28,466 index entries -> 449-chunk UK glyph-coded blob, 899,315 units + 271-chunk reverse EN caption blob; 52 raw UI texts)
src/sr4_sub_data.c/.h         generated English subtitle/caption override table (17,573 entries)
src/sr4_boot_skip.c/.h        opt-in startup skip patch group (logos + boot overlay timers)
src/sr4_hooks.c/.h            inline-detour helper
tests/test_core.c             offline unit tests: config/online/IAT/loc helpers
tests/test_shim.c             offline unit tests: shim + Steam layer (190 checks)
tests/test_ui.c               offline unit tests: UI helpers + VINT label encoder + overlay/search + layer/clip + subtitle policy/epoch + UK codec/native path/label blob/native-font data (552 checks)
tools/lua_ui/patch_lua.py     exact-once Lua UI patcher + data generator
tools/lua_ui/mock_env.lua     Lua 5.1 mock game environment
tools/lua_ui/test_ui_mock.lua mock UI scenarios (56 scenarios, 2374 checks)
tools/lua_ui/test_ui_mock.py  lupa 5.1 runner
tools/lua_ui/patched/*.lua    generated patched scripts (10 files, for review)
tools/loc/build_loc.py        full UA table + UI_I18N generator, validator + EN/UK pair checker
tools/loc/uk_strings.tsv      canonical Ukrainian translation table (28,476 PC-loadable hashes)
tools/loc/test_uk_table.py    corpus/TSV/generated-C/glyph-coded-blob parity + caption coverage test
tools/loc/gen_native_font_data.py  native-font VF3 glyph/atlas patch data generator
tools/loc/check_r130.py       localization coverage audit (required tags, UI_I18N, Lua pairs)
tools/loc/build_subtitles.py  English subtitle/caption table generator (17,573 hashes)
tools/loc/probe_locales.py    locale table inspection helper
tools/live_sweep/             live screenshot/state sweep harness (SweepLib, run_sweep/run_all, scenarios, README)
build.ps1                     MSVC x64 build + release zip packer
SUPPORTED_BUILD.txt           supported game build identity and hashes
release/README.txt            readme placed inside SR4_AltTab_Fix.zip as README.txt
remove-fix.bat                drag-and-drop uninstaller
tools/verify_build.py         checks sr_hv.exe fingerprint, all 23 patch signatures, hook targets and r134 native-font data
tools/probe_sr4.py            runtime window/display/global probe for testing
docs/REPORT.md                reverse-engineering and fix report
docs/UPDATING_FOR_NEW_GAME_BUILD.md  guide for future game updates
docs/NEXUS.md                 Nexus Mods description
docs/STEAM_GUIDE.md           Steam Community guide text
CHANGELOG.md                  version history
LICENSE                       MIT
```

## Credits and license

MIT License — see [`LICENSE`](LICENSE). This project is not affiliated with or endorsed by Deep Silver, Volition, Saints Row, Steam or Valve. Saints Row and all related names and files belong to their respective owners. No game files are included.

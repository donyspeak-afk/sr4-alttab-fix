# Nexus Mods — готовый текст описания

Скопируйте блок ниже в поле **Description** на Nexus Mods (BBCode). Раздел «Supported game version» обязателен — мод работает только с указанной сборкой. Инструкции по сборке на Nexus не нужны; при желании оставьте только ссылку на GitHub в конце.

**Suggested metadata**

- Name: `SR4 Alt+Tab + Monitor Hot-Plug + Online Fix`
- Version: `1.3.0`
- Category: `Utilities` (или ближайшая подходящая для игры)
- Main file: `SR4_AltTab_Fix.zip` (dinput8.dll, README.txt, SUPPORTED_BUILD.txt, remove-fix.bat)
- Supported game: `Saints Row IV` / `Saints Row IV: Re-Elected` — Steam PC, x64 `sr_hv.exe` (the Epic Games Store install uses the same `sr_hv.exe` and `EOSSDK-Win64-Shipping.dll`; online supports Steam-native and Epic/EOS modes)

---

```bbcode
[b]SR4 Alt+Tab + Monitor Hot-Plug + Online Fix[/b] — version 1.3.0

Makes fullscreen in Saints Row IV: Re-Elected a borderless window, so Alt+Tab works instantly and without flicker, adds proper monitor selection and monitor hot-plug handling, and adds a Steam-native co-op backend while keeping the original Epic/EOS online working. Version 1.3.0 adds live switching of the game's native language tables (all official languages plus Ukrainian, no restart), a full Ukrainian localization of every PC-loadable game string and caption, native Ukrainian VF3 engine fonts (r134, no overlay for native UK text), full localization of the SR4 FIX / co-op screens in the seven other official languages, a native LANGUAGE button with an in-screen language chooser, unified bottom description placement, the overlay list-clip/scaling/wrap fixes and a live UI sweep suite; 1.2.0 added the Options → SR4 FIX settings screen, the 8 official languages plus Ukrainian, a full-Unicode text overlay with native width measurement, and friend search / F1-F3 filters.

[line]

[b]SUPPORTED GAME VERSION — READ THIS FIRST[/b]

This release works [b]only[/b] with this exact game build:
[list]
[*][b]Platform:[/b] Steam (PC, Windows x64); the Epic Games Store install uses the same sr_hv.exe and EOSSDK-Win64-Shipping.dll
[*][b]Steam app:[/b] 206420 — Saints Row IV (Saints Row IV: Re-Elected, 2022)
[*][b]Steam buildid:[/b] 10919019 (installed manifest, 2026-11-30)
[*][b]Game executable:[/b] sr_hv.exe, FileVersion 1.0.7.1, 28,780,032 bytes, PE timestamp 0x642AD908 (2023-04-03)
[*][b]sr_hv.exe SHA-256:[/b] 3528A583C78FC6586EF121C15D7A0136B80C1A8C18F7003B68ABAA0F1E3DF20B
[/list]
The loader checks the SHA-256 of sr_hv.exe at startup. On any other build (Steam update, another store or version) it logs "build check: UNSUPPORTED game build" and stays completely inactive (no display, stability/loading or online patches and no UI hook), so the updated game runs normally without the mod. It will not patch a different executable. A new mod version is required for a new game build.

[line]

[b]FEATURES[/b]

[b]Display fix (1.0.x, unchanged)[/b]
[list]
[*][b]Flicker-free Alt+Tab[/b] — Fullscreen=true becomes a borderless, non-topmost window. The game no longer switches to windowed mode or minimizes on focus loss, and the display mode is not changed.
[*][b]Alt+Enter still works[/b] — toggles borderless fullscreen ↔ normal bordered window.
[*][b]Monitor selection[/b] — Options -> Display -> MONITOR (PRIMARY / SECONDARY) places the fullscreen window on the selected monitor.
[*][b]Monitor hot-plug detection[/b] — the mod watches connected monitors while the game is running (about once per second after changes settle):
  [list]
  [*]If the monitor used by the game is disconnected, the game switches to the primary monitor, picks a supported mode (same resolution/refresh if available, otherwise the desktop mode, otherwise 1920x1080@60), moves the window there and updates DisplayIndex / ResolutionWidth / ResolutionHeight / RefreshRate in display.ini.
  [*]The in-game monitor/resolution lists are refreshed: with one monitor the MONITOR row disappears from Options -> Display, and it comes back when a second monitor is reconnected. If the Display menu was open during the change, close and reopen it.
  [*]If a second monitor is connected while the active monitor stays connected, the list is refreshed and the game stays where it is.
  [/list]
[*][b]Clean[/b] — no game files are modified, nothing is installed into Windows, no service, no autostart, no registry changes. Only the running game process memory is patched and log files are created in the game folder.
[/list]

[b]Online fix (new in 1.1.0, invite/overlay refinements in 1.1.1, full release in 1.2.0)[/b]
[list]
[*][b]Steam-native co-op backend[/b] ([i]mode=auto[/i] on Steam launches, or [i]mode=steam[/i]) — all 92 EOSSDK-Win64-Shipping.dll imports of sr_hv.exe are answered in memory by an EOS-compatible layer built on Steamworks: Steam lobbies (create/update/search/join/leave, invites), Steam friends and rich presence, and Steam Datagram Relay P2P (ISteamNetworkingSockets v012). EOSSDK-Win64-Shipping.dll stays installed and untouched on disk; nothing is deleted, renamed or replaced.
[*][b]Epic/EOS passthrough preserved[/b] (Epic launches, or [i]mode=eos[/i]) — the EOS import table is left untouched and the original Re-Elected EOS online works as before: Epic friends, Epic invites, EOS lobbies and P2P, and the Epic overlay (Shift+F3).
[*][b]Crossplay Steam ↔ Epic[/b] — EOS is the common transport. An Epic player keeps the defaults. A Steam player who wants to play with Epic players sets [i]mode=eos[/i] in sr4fix.ini and restarts: the game then runs on the real EOS stack while still launched from Steam. [i]mode=steam[/i] is Steam ↔ Steam only (the startup log notes that Epic cross-play requires mode=eos).
[*][b]Mode-aware Network menu[/b] — separate Steam and Epic entries sit next to the original System Link entry, with mode-aware notices and tooltips. The common Join friend screen shows friends from both channels when both are usable; every row carries a " (Steam)" or " (Epic)" suffix (also in single-channel lists). Steam invites/joins use Steam rich presence ("connect") and the Steam friends list; Epic invites/joins use the real EOS SDK or the original native EOS paths. The UI changes are made at runtime (embedded patched Lua interface scripts substituted in memory) — no game files are changed.
[*][b]Real Epic friend list (1.2.0)[/b] — in passthrough mode the Epic rows are read directly from the real EOS SDK (EOS_Friends_*, EOS_UserInfo_*, EOS_Presence_*, EOS_Sessions_*), so the Epic invite list shows only real Epic friends with their real names and presence; the native responder is kept as a fallback.
[*][b]Separate Steam and Epic invite entries (1.1.1)[/b] — in the in-game co-op options (co-op not started) there are two invite rows: [b]INVITE STEAM FRIENDS[/b] (Steam-only friend list, never Epic friends) and [b]INVITE EPIC FRIENDS[/b] (Epic-only friend list, never Steam friends). Both are disabled while the game is not joinable; the Epic row is hidden in mode=steam. The lobby "Invite Friends" sub-view still merges both channels (for inviting either).
[*][b]Overlays[/b] — Steam overlay Shift+Tab works on Steam launches; the Epic overlay Shift+F3 is provided by the real EOS SDK in passthrough mode (mode=eos or Epic launch). On a Steam launch with mode=eos both overlays coexist. Opening an invite list automatically opens the matching friends overlay: EOS_UI_ShowFriends (Epic overlay) for the Epic invite list, ISteamFriends::ActivateGameOverlay("friends") (Steam overlay) for the Steam invite list; the lobby invite view opens the overlay of the active channel.
[*][b]Ukrainian HUD audio captions (r135)[/b] — English ship/romance/persona captions that bypass loc_get (raw audio-blob text passed straight to the HUD subtitle funnel 0x3D18F0) are translated in uk mode by a fail-closed 5-byte detour with an exact reverse map of the 10,980 unique English caption lines from the voice/subtitle/voice_script corpus (542,751 UTF-16 units, 271 chunks, max 543 wchars; majority variant wins; UK values reuse the glyph-coded blob so captions draw in the native VF3 fonts). Active only when ui_language=uk and subtitles_en=0; unknown, already-Ukrainian or overlong text passes through; non-UK and subtitles_en=1 are pass-through. The Ukrainian name Shaundi is consistently Шаунді (400 rows).
[*][b]Native Ukrainian engine fonts (r134)[/b] — Ukrainian text is drawn by the game's own VF3 bitmap fonts instead of the DirectWrite overlay: the 8 missing glyph slots (Є є Ґ ґ — → « »; header uppercase-only plus « ») are patched into the loaded VF3 tables in memory and the immutable D3D11 atlases are replaced by cloned DEFAULT textures with patched BC2/BC3 blocks and matching SRVs (body 1 box 7,056 B, header 9 boxes 44,800 B); the overlay remains only for non-native text (CJK/emoji/unmapped) and mod-created overlay UI (co-op info line, search box). Restores native measurement, wrapping, scaling and clipping for Ukrainian and removes the per-frame overlay cost on Ukrainian screens. Live-verified in the clone (SC23 32/32 + SC19-SC22 regressions: 160 shots, 0 blank, zero raw UK text routed to overlay).
[*][b]Overlay clipping (1.3.0)[/b] — the Unicode overlay replays the engine's active VINT clip rectangle for text and quads, so scrolled lists (for example Ukrainian DISPLAY rows below the visible list) no longer draw over the tooltip or hint bar. Text and quads are replayed in engine draw order, so dialogs cover list rows and the inline search box does not show through dialogs.
[*][b]Full-Unicode text everywhere (1.2.0)[/b] — any game text containing non-ASCII characters outside the native Ukrainian path (CJK, Greek, hieroglyphs, symbols, accented Latin, emoji…) is drawn by a Direct2D/DirectWrite overlay with system font fallback instead of the engine's small Latin-only bitmap fonts. Text that fits the native fonts stays engine-drawn, so official-language menus and Ukrainian screens (r134) are untouched. Emoji may render monochrome or be skipped.
[*][b]Native text width (1.2.0)[/b] — the engine's text-width functions are hooked so non-ASCII text outside the native Ukrainian path is measured with DirectWrite metrics calibrated per font/size; other non-Latin text lays out at native size, and Ukrainian uses the engine's own VF3 metrics directly (r134).
[*][b]Friend search and filters (1.2.0)[/b] — the invite, Join and lobby friend lists have a search box above the list (type to filter; Unicode-aware, case-insensitive; the game is still driven by its own DirectInput, the box captures Raw Input). On lists with both backends F1 = all friends, F2 = Steam only, F3 = Epic only (native hint bar shows the keys). Friends in a joinable game are highlighted in the purple accent; idle online friends are grey.
[*][b]Options → SR4 FIX (1.2.0, r133)[/b] — a 5th row in the regular pause/title Options screen opens a native-styled submenu with LANGUAGE (a native TYPE_BUTTON row — no arrow widgets; Enter/A opens an in-screen native Vdo_mega_list chooser page listing all 10 languages: auto, the 8 official languages us/fr/de/it/es/pl/ru/jp, and uk, current one preselected, in a native 7-row scrolling window with scrollbar; A/click applies and returns, B/Esc returns without writing), DEFAULT SUBTITLES (ON = force English; OFF = native subtitles, live) and SKIP STARTUP LOADING (skip logos/boot waits, about 9 s to the menu instead of about 24 s, next launch). F1 opens the native restore-defaults confirmation. Every change is saved to sr4fix.ini immediately.
[*][b]Live native language switching, full Ukrainian table and SR4 FIX localization (1.3.0)[/b] — selecting a language in Options → SR4 FIX (or setting [ui] language) changes the game's native menus, headings, dialogs and text immediately, without a restart (measured 16–63 ms): the engine's own localization tables are reloaded in memory (19 base-name keys unregistered, main_sr4_game resource context, load_language_code, boot font setup, 7 DLC tables, CONTROL_OKAY/YES/NO refresh, text refresh, width-cache reset) and the news ticker is rebuilt in the new language; the active patched screens run one deferred next-tick relayout via the sr4fix_loc_epoch counter instead of redrawing inside the input callback. The built-in Ukrainian runtime table covers every PC-loadable game string (28,466 active entries: 28,459 translated + 7 resolved multi-table conflicts, 20,439 unique strings, including all 17,573 caption/subtitle hashes; 449-chunk UK glyph-coded blob, 899,315 units since r135) plus 52 raw mod UI strings. Native subtitle policy: [ui] subtitles_en=0 (default) follows the game's own policy (captions follow the native Gameplay Subtitles toggle, remembered in the profile; a live switch to language=uk defaults them ON; cutscene/tag captions come from the full table and raw English ship/romance/persona audio captions are translated at the HUD subtitle funnel 0x3D18F0 via the r135 reverse map); subtitles_en=1 returns baked English subtitle/caption strings (17,573 entries) and forces the engine subtitle flag on whatever language is selected, restoring the game's value when switched off (audio captions stay English). The SR4 FIX screen, tooltips, co-op config rows and dialog texts are localized in French, German, Italian, Spanish, Polish, Russian and Japanese as well as English and Ukrainian (52 entries × 7 languages). The language tooltip reads "Language: switches the game's native menus and text immediately." and the subtitle tooltip "Subtitles: ON = force English; OFF = native subtitles. Live."
[*][b]Unified bottom descriptions (r133)[/b] — descriptions use the game's own bottom slots everywhere: SR4 FIX → native tooltip (tool_tip_text); main-menu CO-OP OPTIONS → native bottom-left logged_in_text VINT object (word-wrap, width 830); pause-menu CO-OP OPTIONS → overlay bottom info line at the native description position (scaled, wrapped, clamped on-screen); friend-list filter state → native F1/F2/F3 hint bar and the list. No script writes the header text_crumb any more.
[*][b]Overlay scaling, wrap and width metrics (r133)[/b] — synthetic overlay info/search geometry (position, font px, wrapping, caret, dirty rectangles) scales with the native UI height (back-buffer height / 720, 1.5× at 1080p); the CO-OP info line wraps at the native width and clamps on-screen; non-ASCII width caches are keyed by primary font + pixel size + class and reset on font rebuild / language switch; DirectWrite formats never fall back to a wrong size (a failed size is skipped and logged once).
[*][b]In-game sr4fix.ini settings (1.1.1)[/b] — six toggle rows on the PC co-op options screen edit the config in-game: SR4 MODE (RESTART) [auto/steam/eos], SR4 STABILITY PATCHES (RESTART), SR4 LOADING PATCHES (RESTART), SR4 ASYNC LOADING (RESTART), SR4 DIAGNOSTICS (RESTART) [OFF/ON] and SR4 VERBOSE LOG (LIVE) [OFF/ON]. Changes are saved to sr4fix.ini immediately (comments and unknown lines preserved); verbose, subtitles, language and patch switches apply live, mode and skip_boot after a restart.
[*][b]Stability patches, on by default[/b] ([patches] stability=1) — partner watchdog timeouts 20 s -> 120 s (two sites), presence/joinability refresh 3000 -> 1000 ms, Connect_Login retry 20000 -> 10000 ms. Optional loading patches are off by default: loading=1 (three scheduler/join/thread Sleep(1/2) -> Sleep(0) sites) and loading_async=1 (experimental overlapped-cfile read pool, medium risk, all three or none) exist only for A/B testing.
[*][b]DLC untouched[/b] — no DLC file, table, save or entitlement is modified, and no DLC ownership check is added or bypassed. Playing DLC missions still requires the DLC content to be present in the hosting player's install.
[/list]

[line]

[b]INSTALLATION[/b]

[list=1]
[*]Close the game completely.
[*]Download [b]SR4_AltTab_Fix.zip[/b] from the Files tab and extract it.
[*]Copy [b]dinput8.dll[/b] into the game folder — the folder containing sr_hv.exe. In Steam: Library -> right-click Saints Row IV -> Manage -> Browse local files.
[*]Start the game through Steam (or through Epic if you play on an Epic install).
[*]On first launch [b]sr4fix.ini[/b] is created automatically next to sr_hv.exe with the default settings (1,108-byte template, no manual file creation needed); edit it by hand or change the settings in-game (see Configuration below).
[/list]

The archive contains:
[list]
[*][b]dinput8.dll[/b] — the fix (version 1.3.0, 5,671,936 bytes, SHA-256 C2EB1669DB6DAF05603E7164EF64BC171F283B209020D1B002158DABB8A5F885)
[*][b]README.txt[/b] — installation, verification and uninstall notes
[*][b]SUPPORTED_BUILD.txt[/b] — exact supported build identity and hashes
[*][b]remove-fix.bat[/b] — optional uninstaller (drag the game folder onto it; no need to copy it into the game folder)
[/list]

[b]CONFIGURATION — sr4fix.ini (auto-created, editable in-game)[/b]

sr4fix.ini lives next to sr_hv.exe. If it is missing at launch, the loader creates it automatically with the commented defaults below (an existing file is never overwritten at startup). Missing keys use the defaults; unknown keys and comments are preserved when settings are saved (missing keys are spliced into the existing section when upgrading an old INI).
[code]
[online]
; auto  = Steam-native shim on Steam launches, real EOS otherwise (default)
; steam = force Steam-native shim (Steam <-> Steam only; no Epic crossplay)
; eos   = force real EOS passthrough (required for Steam <-> Epic crossplay)
mode=auto

[patches]
stability=1       ; co-op watchdog/presence/connect-retry patches (default on)
loading=0         ; scheduler/join Sleep(0) patches (opt-in)
loading_async=0   ; experimental overlapped-cfile read pool set 1A (opt-in, medium risk)
diagnostics=0     ; reserved diagnostics flag (no hook consumer yet)

[log]
verbose=0         ; 1 = also write DEBUG lines to sr4_fix.log

[ui]
language=auto     ; auto | us | fr | de | it | es | pl | ru | jp | uk
subtitles_en=0    ; 1 = English subtitles whatever language is selected; 0 = native subtitles (Ukrainian with uk; Gameplay toggle applies)
skip_boot=0       ; 1 = skip startup logos/loading, open the main menu sooner (next launch)
[/code]
In-game: [b]Options → SR4 FIX[/b] (regular Options menu) edits language, default subtitles and skip startup loading; F1 restores defaults; changes are saved to sr4fix.ini immediately. Language and subtitles apply live: selecting a language reloads the game's native localization tables in memory and rebuilds the ticker (if a live reload ever fails, the value is still saved and a warning asks to restart); skip_boot takes effect on the next launch. On PC the pause-menu co-op options (and the main-menu co-op options) show the six SR4 ... rows for mode, patch groups and verbose log; toggling saves sr4fix.ini immediately. The online mode is chosen once when the game starts and takes effect after a restart. In the Network menu, an inactive channel shows a notice with instructions (for crossplay from Steam, set mode=eos and restart).

[line]

[b]HOW TO CHECK THAT IT WORKS[/b]

After launching the game, open [b]sr4_display_fix.log[/b] in the game folder. On the supported build it should start with:
[code]
dpi: pmv2_call=0 fallback_call=1
SR4 Alt+Tab display fix loader 1.3.0
build check: OK (Saints Row IV Steam app 206420 build 10919019, sr_hv.exe 1.0.7.1 (28,780,032 B, PE 2023-04-03))
sr_hv.exe sha256=3528a583c78fc6586ef121c15d7a0136b80c1a8c18f7003b68abaa0f1e3df20b size=28780032
...
patches applied: 9/9
hotplug monitor thread: started
[/code]
The display log format is unchanged from 1.0.x: new features (config, extra patch groups, localization, online backend, UI/Unicode layer) are logged to a separate [b]sr4_fix.log[/b] in the same folder. On a default Steam launch it contains:
[code]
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
online: backend=steam-shim (...)
online: detection: SteamClientLaunch=1 SteamGameId=206420 ...
online: Steam-native shim active (Steam lobbies + Steam P2P); Epic cross-play requires mode=eos
ui: luaL_loadbuffer detour active at rva 0xd04110 (14-byte abs jmp), 10 embedded Lua scripts
ui: game_is_pc_epicstore patched to false (STEAM mode; byte at rva 0x4f083f)
ui: sr4fix_* bridge ready (34 functions, registered raw into globals per patched-script load)
unicode: width hook active (measure_pair slot 0x63c0ea0 -> 0x4ed4a0, measure_string)
unicode: layer hooks active (doc=0xce2070 quad=0x5044f0)
unicode: text callback hook active at rva 0x63c0f40; full-Unicode overlay enabled
native font: loader 0xbf8870 hooked (stub ..., tramp ...); UK glyph patch data valid (8 + 6 slots)
loader init complete
[/code]
On an Epic launch or with mode=eos the online lines instead read [i]online: backend=eos-passthrough (...)[/i], [i]online: real EOS passthrough (EOS IAT untouched)[/i] and [i]ui: game_is_pc_epicstore left unchanged (EOS passthrough mode)[/i]. In Steam-native mode, if the EOS import table cannot be hooked completely, the loader rolls back and switches to real EOS passthrough (logged). With [ui] skip_boot=1 the boot lines show [i]patches[boot_skip]: enabled 4/4[/i]; with an official language, [i]loc: language=ru -> engine language index pre-set -1 -> 12 (ok)[/i]; a fresh launch with no INI logs [i]config: created default sr4fix.ini (1108 bytes)[/i]. A live language change adds lines such as [i]loc: unregistered 19 loc table keys for code US (loc map count 18 -> 0; resource context none)[/i], [i]loc: resource install context opened (main_sr4_game) before load_language_code(FR)[/i], [i]loc: after load_language_code(FR): loc map count 12 (expected 12 base tables)[/i], [i]loc: reloaded 7/7 DLC loc table(s) for FR[/i], [i]loc: live switch ok tid=... old=US(0) new=FR(5) reload=1 elapsed=31ms[/i] and [i]config: apply language=fr saved=1 live_switch=1 code=FR index=5[/i].

If you see "build check: UNSUPPORTED game build", the game was updated or is a different version — the mod is inactive (sr4_fix.log logs "build lock failed: extra patches and online hooks disabled; game runs unmodified") and the game runs normally. On the supported build, if any of the 9 display patches fails to apply, sr4_display_fix.log shows "patches applied: X/9" and the hot-plug thread is disabled; extra patch groups are all-or-nothing per group and never disable the display patches, the other groups or the online backend. After disconnecting/reconnecting a monitor, lines starting with "hotplug:" are added to sr4_display_fix.log.

[line]

[b]UNINSTALL[/b]

Close the game and delete dinput8.dll (and optionally sr4fix.ini, sr4_display_fix.log and sr4_fix.log) from the game folder. Or drag the game folder onto remove-fix.bat. Nothing else is changed. A Steam "Verify integrity of game files" also removes the mod (dinput8.dll is not part of the game).

[line]

[b]NOTES AND LIMITATIONS[/b]

[list]
[*][b]Online modes are per launch.[/b] A single process cannot run the Steam-native backend and the real EOS stack at the same time, so the mode is selected when the DLL loads: mode=auto on a Steam launch (or mode=steam) uses the Steam-native backend; an Epic launch or mode=eos uses real EOS. Crossplay Steam ↔ Epic requires the Steam player to set mode=eos. Mixing a Steam-native player with an Epic/EOS-mode player does not connect (expected, not a bug).
[*][b]Language changes apply live.[/b] Selecting a language in Options → SR4 FIX reloads the game's native tables and updates menus, headings, dialogs, the mod screens and the ticker immediately ([ui] subtitles_en=0 keeps the native subtitle policy: Ukrainian captions follow the Gameplay Subtitles toggle with language=uk (a live switch to uk defaults them on), cutscene tags and raw audio captions are translated; subtitles_en=1 forces English captions and the subtitle flag on). Verified live in the clone on the final build: uk↔fr, uk↔jp, uk↔de, uk↔es, uk↔it and uk↔pl (engine 16–63 ms, one config set + one live_switch=1 apply per pick), chooser open/tour/Esc cancel with zero writes, subtitles row Right/Left single writes and INI restore, full-UA options pages and 1280×720 layout. Not yet covered live: switching during active gameplay/loading, visible captions/native Gameplay toggle in gameplay, the rollback path after a real load failure, `auto` after an explicit boot, overlay scaling at 1080p/1440p/ultrawide, and signed-in/co-op screens and their deferred relayout (see Live verification status).
[*][b]Live verification status.[/b] Version 1.3.0 (r135) is verified offline (clean /W4 build of 26 sources = 25 C + 1 C++, 23/23 patch sites + hook/data targets verified including native-font and hud_subtitle_funnel hooks, test_core ALL OK, test_shim 190/190, test_ui 552/552, Lua 5.1 mock UI suite 56/56 scenarios / 2374 checks, build_loc.py --check OK, check_r130.py PASS, test_uk_table.py ALL OK with glyph-coded blob parity and reverse-map invariants). Live clone checks on a hardlink copy of the installed Steam copy (real game folder untouched): the r131 and r133 builds passed overlay clipping, live language switching, cold-FR→uk→fr, us→ru→de→us, live French pages and the EN/UK walk-through suites; [b]r134 final-build clone pass (2026-12-23, windowed 1280×720, DLL 549E0AF3…B5146, evidence D:\sr4-re\reports\r134_shots):[/b] SC23 32/32 checks, 35 shots, 91.2 s (US cold boot leaves VF3 unpatched / zero overlay; same-index us→uk patches body 8 / header 6 slots via registry scan, uploads body 1 box/7,056 B and header 9 boxes/44,800 B, clones immutable BC2/BC3 atlases to DEFAULT with SRVs 74/75 and 77/78, swaps views 1/1; uk→fr reloads unpatched and clears state with FR page 0 overlay frames; fr→uk patches via loader hook and clones/swaps again; zero raw UK text routed to overlay; INI restored with language=uk and other keys identical); SC19 105/105, 49 shots, 94.5 s; SC20 9/9, 7 shots, 33.5 s; SC21 3/3, 44 shots, 88.4 s; SC22 4/4, 25 shots, 59.6 s (153 assertions, 160 shots, all non-blank, zero native-font failure lines, zero raw UK text routed to overlay; only the 3 chooser non-native labels use overlay before switching). [b]r135 final-build clone pass (2026-12-23, windowed 1280×720, DLL C2EB1669…F885, evidence D:\sr4-re\reports\r135_shots):[/b] SC20 10/10, 7 shots, 30.7 s (caption hook install line querying 10,980 reverse EN→UK entries / 542,751 EN units / max 543 wchars; INI unchanged); SC23 32/32, 35 shots, 85.9 s; SC19 105/105, 49 shots, 89.5 s; SC21 3/3, 44 shots, 85.1 s; `SC22` 4/4, 25 shots, 57.2 s; zero failures, only the known dummy-swapchain info line. Test-only gameplay proof (clone offline has no profile, so a test-only build forces the subtitle flag byte to 1): SC25_r135_caption_hud-proof3 4/4 PASS, 17 shots, 82 s on test-only DLL 6D12C596…; log caption: translated UK subtitle #15 en_fnv=0xb4ca0f3a (reverse entries=10980); shot 014_14_wait_30s.png shows the single native-VF3 HUD caption «Гаразд, Шаунді, спершу ми вдаримо по одній із тих угод, про які ти казала.» above the Ukrainian cutscene subtitle with zero overlay (test-only build/scenario live outside this repo in D:\sr4-re\work\r135_caption_test). [b]Historical r133 pass (DLL 34833803…F31B):[/b] EXP05c 12/12, 11 shots (JP SR4 FIX page, Enter opens 7-row chooser, game alive, Esc cancel, jp→uk return, readable JP labels ロシア語/ウクライナ語, zero unloaded-font lines); SC19 105/105, 49 shots; SC20 9/9, 7 shots; SC21 3/3, 44 shots; SC22 4/4, 25 shots (136 shots total, all non-blank; no crash/FAILED lines, no dumps). [b]Still UNVERIFIED — needs live experiment/test:[/b] FPS/performance measurement at 1080p/1440p/ultrawide and full gameplay/cutscene/HUD/mission coverage, signed-in/co-op screens (6-row main menu, CO-OP OPTIONS bottom-left description, pause CO-OP info line, invite/lobby lists, their deferred relayout), visible gameplay/cutscene captions and the native Gameplay Subtitles toggle, switching during active gameplay/loading, rollback after a real load failure, auto after an explicit boot, real-folder gameplay verification of r135 after installation (installed into the real Steam folder on 2026-12-23 as dinput8.dll C2EB1669…F885, previous r134 kept as dinput8.dll.r134.bak, INIs untouched) and signed-in/two-account testing. Installation: r135 installed 2026-12-23 (r134 backed up as dinput8.dll.r134.bak). Details: D:\sr4-re\reports\r135\IMPLEMENTATION.md; historical r134/r133 reports D:\sr4-re\reports\r134\IMPLEMENTATION.md, D:\sr4-re\reports\r133\IMPLEMENTATION.md. Earlier 1.2.0 single-account launch checks remain valid: auto-created sr4fix.ini, skip_boot=1 reaching the menu in ~9 s, native official menus at startup, and (1.1.3 iteration) mixed Unicode friend lists, search/filters/hints/colours and invite spacing. If something misbehaves, set verbose=1 (in sr4fix.ini or in-game via SR4 VERBOSE LOG) and attach sr4_fix.log to the issue.
[*][b]DLC is untouched.[/b] No DLC file, table, save or entitlement is modified and no DLC ownership check is added or bypassed; DLC missions require the DLC content on the hosting player's install.
[*]In Fullscreen mode the resolution in display.ini must match the monitor resolution (for example 1920x1080), otherwise the borderless window does not cover the whole screen. Use the game's Windowed mode for other resolutions.
[*]Only one dinput8.dll can be in the game folder. It conflicts with other mods/loaders that use the same dinput8.dll proxy name.
[*]The 32-bit SaintsRowIV.exe launcher does not load this x64 DLL; the actual game process is sr_hv.exe.
[*]Windows x64 only. No DXVK or other wrapper is required; the game uses native Direct3D 11.
[*]The display fix was tested live on Windows 11 Pro 10.0.26300 x64 (Acer Nitro AN515-57, internal 1920x1080 display at 125% scaling + external ASUS VZ24EHF 1920x1080): borderless fullscreen, Alt+Tab/focus switch, Alt+Enter, mouse input, starting on secondary monitor, monitor unplug fallback and monitor replug were verified. The 1.1.x–1.3.0 online/UI layer has launch checks on the installed copy and a hardlink clone (see Live verification status above); signed-in real-folder checks and two-account co-op testing are still required.
[*]The mod is locked to the game version listed at the top. If Steam updates the game, the current DLL will safely disable itself; an updated mod version will be needed.
[/list]

[line]

[b]HOW IT WORKS (SHORT)[/b]

The game loads dinput8.dll for DirectInput; this mod is a small proxy DLL that forwards DirectInput8Create to the system dinput8.dll and works in memory only. For the display fix it applies nine in-memory patches to the game process and runs a background thread that polls DXGI outputs and rebuilds the game's display tables when monitors change. For the online fix it either leaves the game's 92 EOSSDK-Win64-Shipping.dll imports untouched (real EOS passthrough) or rewrites those import slots to an EOS-compatible layer built on Steamworks; it substitutes ten co-op/interface/options/dialog Lua scripts at load time plus a 34-function native bridge so the Network menu offers separate Steam and Epic paths. Localization hooks the game's loc_get lookup, pre-seeds the engine language index, and detours the subtitle flag setter; the Unicode layer hooks the text draw callback, the two text-width functions, document render (draw order) and quad draw, renders non-native non-ASCII runs through a Direct2D/DirectWrite overlay in the Present hook, while in UK mode a native-font hook (`0xBF8870` / registry scan) patches the loaded body/header VF3 glyph tables in memory and clones the immutable D3D11 atlases to DEFAULT textures with matching SRVs swapped into the engine view record, so the engine renders and measures Ukrainian natively, replays the engine's active VINT clip rectangle for text and quads so scrolled lists stay clipped, and captures search typing through Raw Input; a language change reloads the engine's own localization tables (base + DLC tables, font setup, CONTROL strings, dirty text) in memory and rebuilds the news ticker. The executable, EOSSDK-Win64-Shipping.dll and display.ini are not modified by the loader (the game itself updates display.ini when it changes display mode).

[line]

[b]CHANGELOG[/b]

[b]1.3.0[/b]
[list]
[*]Ukrainian HUD audio captions (r135): English ship/romance/persona captions bypassing loc_get are translated at the HUD subtitle funnel 0x3D18F0 via a fail-closed detour and an exact reverse map (10,980 EN keys, 542,751 UTF-16 units, 271 chunks, max 543 wchars); uk + subtitles_en=0 only; UK values reuse the glyph-coded blob so captions render in the native VF3 fonts; Shaundi is consistently Шаунді (400 rows).
[*]Native Ukrainian engine fonts (r134): Ukrainian strings are encoded into the engine's VF3 glyph codes (official Slavic charlist + 8 patched slots Є є Ґ ґ — → « »; header uppercase-only), the full table blob is glyph-coded (449 chunks, 899,315 units, 28,466 entries), loaded body/header VF3 tables are patched in memory (8 / 6 slots) and the immutable BC2/BC3 D3D11 atlases are cloned to DEFAULT textures with matching SRVs swapped into the view record (body 7,056 B, header 44,800 B); same-index us→uk and cross-index fr→uk live switches patch/refresh the fonts; the overlay is used only for non-native text and mod-created overlay UI. Live-verified in the clone: SC23 32/32 (35 shots) + SC19 105/105, SC20 9/9, SC21 3/3, SC22 4/4 (160 shots total, 0 blank, zero raw UK text routed to overlay).
[*]Live native language switching: selecting a language in Options → SR4 FIX reloads the engine's localization tables in the running game (19 base keys unregistered, main_sr4_game context, load_language_code, boot font setup, 7 DLC tables, CONTROL_OKAY/YES/NO refresh, text refresh; 16–63 ms measured), rebuilds the news ticker and updates native menus/headings/dialogs immediately; failed reloads roll back and ask to restart.
[*]Overlay VINT clip support: clipped list rows (e.g. Ukrainian DISPLAY rows below the visible list) no longer draw over the tooltip or hint bar; text and quads replay in engine draw order so dialogs cover list rows.
[*]Full Ukrainian localization table (r133): all PC-loadable game strings (28,466 active entries: 28,459 translated + 7 resolved multi-table conflicts, 20,439 unique strings, 17,573/17,573 captions included) in a sorted hash index + 449-chunk UTF-16 blob, plus 52 raw mod UI strings; canonical table tools\loc\uk_strings.tsv, validator fails closed.
[*]Native LANGUAGE button and in-screen chooser (r133): the row is a native TYPE_BUTTON (no arrows) opening a native Vdo_mega_list TYPE_BUTTON page with all 10 languages (current preselected, max_buttons=7 native 7-row list clip/window with scrollbar and scroll tween); A/click applies, B/Esc returns without writing; language entries cached per selection, deferred next-tick relayout via sr4fix_loc_epoch (34th bridge function), dialog.lua/dialog_box_open_many retired (10 embedded Lua scripts).
[*]Native subtitle policy (r133, r135): subtitles_en=0 follows the game (Gameplay toggle respected and remembered; a live switch to language=uk defaults captions ON; raw English audio captions translated at the HUD subtitle funnel 0x3D18F0 in r135); subtitles_en=1 forces English captions + the engine flag (audio captions stay English); new subtitle tooltip wording; sr4fix.ini template 1,108 bytes (save buffers 2048).
[*]Unified bottom description placement and overlay scaling/wrap (r133): main-menu CO-OP descriptions in native logged_in_text, pause CO-OP bottom overlay info line (scaled by back-buffer height/720, word-wrapped, clamped), SR4 FIX native tooltip, no text_crumb writes; width caches keyed by primary font + px + class and reset on font rebuild/language switch; no wrong-size DirectWrite fallback.
[*]SR4 FIX / co-op screens, tooltips and dialogs localized in French, German, Italian, Spanish, Polish, Russian and Japanese in addition to English and Ukrainian (52 entries × 7 languages); new language/subtitles tooltip wording. Chooser Russian/Ukrainian row names are localized too (JP `ロシア語` / `ウクライナ語`, UK self-names, US `RUSSIAN`/`UKRAINIAN`); JP-mode encoded style font ids are validated before every glyph lookup (`src/sr4_unicode.cpp`), fixing a crash on the JP SR4 FIX page (live-verified in EXP05b/EXP05c and SC19); the localized chooser labels were live-verified in every mode (SC19, EXP05c).
[*]Live UI test sweep tools\live_sweep (safe PowerShell harness, 20+ scenarios, summary.json, blank-frame and dialog-frame detectors), localization audit tools\loc\check_r130.py, full-corpus parity test tools\loc\test_uk_table.py.
[*]Loader 1.3.0: dinput8.dll 5,671,936 bytes, SHA-256 C2EB1669DB6DAF05603E7164EF64BC171F283B209020D1B002158DABB8A5F885; 26 sources (25 C + 1 C++), 10 embedded Lua scripts, 34 bridge functions.
[/list]

[b]1.2.0[/b]
[list]
[*]Added Options → SR4 FIX (regular Options, 5th row): LANGUAGE (auto + us/fr/de/it/es/pl/ru/jp + uk), DEFAULT SUBTITLES (English subtitle override), SKIP STARTUP LOADING; F1 restore defaults; immediate save to sr4fix.ini ([ui] language, subtitles_en, skip_boot).
[*]Added full-Unicode text rendering (Direct2D/DirectWrite overlay in the Present hook with system font fallback) and engine text-width hooks for non-ASCII text; Ukrainian and other non-Latin text lays out at native size.
[*]Added official language pre-seeding of the engine language index (native language tables load at startup) and the built-in Ukrainian localization (live); added 17,573 baked English subtitle/caption strings plus a subtitles-flag hook.
[*]Added skip startup loading (optional, default off): skips the logo videos and cuts boot overlay waits (menu in ~9 s).
[*]Added friend search box (Raw Input captured, Unicode-aware) and F1/F2/F3 filters (all / Steam / Epic) with native key hints; joinable friends in purple, idle online friends grey; channel suffixes " (Steam)" / " (Epic)" always shown.
[*]Epic friend list now read directly from the real EOS SDK (real Epic friends, names, presence) with the native responder as fallback.
[*]The old LANGUAGE row was removed from the co-op options (six config rows remain); sr4fix.ini default template is 1,019 bytes; missing keys are spliced into existing sections on save; the auto-invite popup during host loading is suppressed.
[*]Loader 1.2.0: dinput8.dll 2,250,752 bytes, SHA-256 C1CEAEC4D7091F55D1F1C5B7747B9C9BF119DD301863D6373EBD79ECFD02CCD7.
[/list]

[b]1.1.1[/b]
[list]
[*]Split the PC invite entry into separate INVITE STEAM FRIENDS (Steam-only list) and INVITE EPIC FRIENDS (Epic-only list) rows; the Epic invite list never shows Steam friends.
[*]Invite list headers now read INVITE STEAM FRIENDS / INVITE EPIC FRIENDS; opening an invite list automatically opens the matching friends overlay (EOS_UI_ShowFriends for Epic, ActivateGameOverlay("friends") for Steam); the lobby invite view opens the overlay of the active channel.
[*]Friend names and channel suffixes are encoded as VINT compact-wide UTF-16 (sr4fix_label) so Cyrillic and other non-Latin names display correctly; merge suffixes are now " (Steam)" / " (Epic)" instead of "[Steam]" / "[Epic]".
[*]sr4fix.ini is auto-created on first launch with a commented default template; six new toggle rows in the PC co-op options screen edit the config in-game and save immediately (verbose live, the rest after restart).
[/list]

[b]1.1.0[/b]
[list]
[*]Added a Steam-native co-op backend (Steam lobbies/search/join/invites, Steam friends and rich presence, Steam Datagram Relay P2P) by interposing the 92 EOS imports in memory; Epic/EOS passthrough preserved (Epic launches or mode=eos).
[*]Crossplay Steam ↔ Epic: the Steam player sets mode=eos in sr4fix.ini; mode=steam is Steam ↔ Steam only.
[*]Added a mode-aware Network menu via runtime Lua script substitution and the sr4fix_* bridge: separate Steam and Epic entries next to System Link, merged friend list ((Steam) / (Epic) labels), Steam invites/joins via rich presence, overlays Shift+Tab (Steam) and Shift+F3 (Epic/EOS).
[*]Added sr4fix.ini ([online] mode=auto|steam|eos; [patches] stability=1 default on, loading=0, loading_async=0, diagnostics=0; [log] verbose=0): stability patches on by default (watchdogs 20 s -> 120 s, presence timer 3000 -> 1000 ms, connect retry 20000 -> 10000 ms), optional loading patches off by default.
[*]Added separate sr4_fix.log (sr4_display_fix.log unchanged); DLC untouched.
[/list]

[b]1.0.2[/b]
[list]
[*]Added SHA-256 build lock: only the exact supported sr_hv.exe is patched; any other build is left untouched and logged as UNSUPPORTED.
[*]Hot-plug thread is disabled if any of the 9 patches fails to apply.
[*]Reproducible build; documented supported build metadata.
[/list]

[b]1.0.1[/b]
[list]
[*]Added monitor selection placement (PRIMARY / SECONDARY).
[*]Added monitor hot-plug detection, automatic fallback to the primary monitor, display-table rebuild and display.ini update.
[/list]

[b]1.0.0[/b]
[list]
[*]Initial release: borderless fullscreen, flicker-free Alt+Tab, Alt+Enter toggle, no minimize on focus loss.
[/list]

[line]

Source code, development notes and update guide: https://github.com/donyspeak-afk/sr4-alttab-fix

MIT License. Not affiliated with or endorsed by Deep Silver, Volition, Saints Row, Steam, Epic Games or Valve. No game files are included.
```

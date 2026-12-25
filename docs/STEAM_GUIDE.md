# Steam Guide — готовый текст

Steam Community → Saints Row IV → **Guides** → **Create your own** (або `Create Guide` у блоці «Your Guides»).

**Поля при створенні:**
- **Title:** `SR4 Alt+Tab + Monitor Hot-Plug + Online Fix (Borderless Fullscreen)`
- **Description (short):** `Flicker-free Alt+Tab, borderless fullscreen, monitor selection and hot-plug fallback, plus a Steam-native online backend with Epic/EOS passthrough, full-Unicode text, Options → SR4 FIX (live language switching, native/English subtitles, skip startup loading), full Ukrainian localization and friend search for Saints Row IV: Re-Elected (Steam PC, build 10919019).`
- **Category:** `Modding or Configuration`
- **Language:** English (рекомендовано для Steam-спільноти; можна створити й окремий український гайд)
- **Visibility:** Public (після публікації можна редагувати)

Скопіюйте текст нижче в тіло гайда. Якщо редактор Steam показує BBCode-теги як звичайний текст, скористайтеся кнопками форматування або видаліть теги, залишивши заголовки/списки. Зображення додайте через кнопку **Add Image** з папки `SR4_Nexus_Media` (`gallery_1_alttab.png`, `gallery_2_hotplug.png`, `gallery_3_buildlock.png`, `gallery_4_screenshot.png`); одне з них Steam використає як обкладинку. У тексті нижче замініть `<NEXUS_LINK>` на посилання на опубліковану сторінку Nexus Mods.

---

```bbcode
[b]SR4 Alt+Tab + Monitor Hot-Plug + Online Fix[/b]
Version 1.3.0 (r137) — borderless fullscreen, flicker-free Alt+Tab, monitor selection and hot-plug fallback, plus a Steam-native online backend with Epic/EOS passthrough, full-Unicode text with native layout/clipping, Options → SR4 FIX with live switching of the game's native language tables and a native button + native `Vdo_dialog` language picker (r137, no in-screen chooser), staged native co-op settings with F2 Apply and next-launch `[online] mode`, full Ukrainian localization of every PC-loadable game string and caption, native Ukrainian VF3 engine fonts (r134, no overlay for native UK text), SR4 FIX / co-op screens localized in all official languages and friend search for Saints Row IV: Re-Elected.

[url=https://github.com/donyspeak-afk/sr4-alttab-fix]GitHub repository[/url] · [url=https://github.com/donyspeak-afk/sr4-alttab-fix/releases/latest]Download (GitHub Releases)[/url] · [url=<NEXUS_LINK>]Nexus Mods[/url]

[line]

[h2]SUPPORTED GAME VERSION — READ THIS FIRST[/h2]

This mod works [b]only[/b] with this exact game build:
[list]
[*][b]Platform:[/b] Steam (PC, Windows x64); the Epic Games Store install uses the same sr_hv.exe and EOSSDK-Win64-Shipping.dll
[*][b]Steam app:[/b] 206420 — Saints Row IV (Saints Row IV: Re-Elected, 2022)
[*][b]Steam buildid:[/b] 10919019 (installed manifest, updated 2026-11-30)
[*][b]Executable:[/b] sr_hv.exe, FileVersion 1.0.7.1, 28,780,032 bytes, PE timestamp 0x642AD908 (2023-04-03)
[*][b]sr_hv.exe SHA-256:[/b] 3528A583C78FC6586EF121C15D7A0136B80C1A8C18F7003B68ABAA0F1E3DF20B
[/list]

At startup the loader checks the SHA-256 of sr_hv.exe. On any other build (a Steam update, another store or version) it logs [b]build check: UNSUPPORTED game build[/b] and stays completely inactive (no display, stability/loading or online patches and no UI hook) — the game runs normally without the mod. It will not patch a different executable.

[line]

[h2]WHAT IT DOES[/h2]

[b]Display fix (1.0.x, unchanged)[/b]
[list]
[*][b]Flicker-free Alt+Tab[/b] — Fullscreen=true becomes a borderless, non-topmost window. The game no longer switches to windowed mode or minimizes on focus loss, and the display mode is not changed.
[*][b]Alt+Enter still works[/b] — toggles borderless fullscreen ↔ normal bordered window.
[*][b]Monitor selection[/b] — Options -> Display -> MONITOR (PRIMARY / SECONDARY) places the fullscreen window on the selected monitor.
[*][b]Monitor hot-plug detection[/b] — the mod watches connected monitors while the game is running:
  [list]
  [*]If the active monitor is disconnected, the game switches to the primary monitor, picks a supported mode (same resolution/refresh if available, otherwise desktop mode, otherwise 1920x1080@60), moves the window there and updates DisplayIndex / ResolutionWidth / ResolutionHeight / RefreshRate in display.ini.
  [*]The in-game monitor/resolution lists are refreshed: with one monitor the MONITOR row disappears from Options -> Display and returns when a second monitor is reconnected. If the Display menu was open during the change, close and reopen it.
  [*]If a second monitor is connected while the active one stays connected, the list is refreshed and the game stays where it is.
  [/list]
[*][b]Clean[/b] — no game files are modified, nothing is installed into Windows, no service, no autostart, no registry changes. Only the running game process memory is patched and log files are created in the game folder.
[/list]

[b]Online fix (new in 1.1.0, invite/overlay refinements in 1.1.1, full release in 1.2.0)[/b]
[list]
[*][b]Steam-native co-op backend[/b] (mode=auto on Steam launches, or mode=steam) — all 92 EOSSDK-Win64-Shipping.dll imports of sr_hv.exe are answered in memory by an EOS-compatible layer built on Steamworks: Steam lobbies (create/update/search/join/leave, invites), Steam friends and rich presence, and Steam Datagram Relay P2P (ISteamNetworkingSockets v012). EOSSDK-Win64-Shipping.dll stays installed and untouched on disk; nothing is deleted, renamed or replaced.
[*][b]Epic/EOS passthrough preserved[/b] (Epic launches, or mode=eos) — the EOS import table is left untouched and the original Re-Elected EOS online works as before: Epic friends, Epic invites, EOS lobbies and P2P, and the Epic overlay (Shift+F3).
[*][b]Crossplay Steam ↔ Epic[/b] — EOS is the common transport. An Epic player keeps the defaults. A Steam player who wants to play with Epic players sets [online] mode=eos in sr4fix.ini and restarts; mode=steam is Steam ↔ Steam only. The mode is chosen once at game start.
[*][b]Mode-aware Network menu[/b] — a Steam entry and an Epic entry sit next to the untouched System Link entry, with mode-aware notices and tooltips. The common Join friend screen shows friends from both channels when both are usable; every row carries a " (Steam)" or " (Epic)" suffix (also in single-channel lists). Steam invites/joins use Steam rich presence ("connect") and the Steam friends list; Epic invites/joins use the real EOS SDK or the original native EOS paths. The UI changes are made in memory (embedded patched Lua interface scripts) — no game files are changed.
[*][b]Real Epic friend list (1.2.0)[/b] — in passthrough mode the Epic rows are read directly from the real EOS SDK (friends, names, presence), so the Epic invite list shows only real Epic friends; the native responder remains as fallback.
[*][b]Separate Steam and Epic invite entries (1.1.1)[/b] — in the in-game co-op options (co-op not started) there are two invite rows: [b]INVITE STEAM FRIENDS[/b] (Steam-only friend list, never Epic friends) and [b]INVITE EPIC FRIENDS[/b] (Epic-only friend list, never Steam friends). Both are disabled while the game is not joinable; the Epic row is hidden in mode=steam. The lobby "Invite Friends" sub-view still merges both channels (for inviting either).
[*][b]Overlays[/b] — Steam overlay Shift+Tab works on Steam launches; the Epic overlay Shift+F3 is provided by the real EOS SDK in passthrough mode (mode=eos or Epic launch). On a Steam launch with mode=eos both overlays coexist. Opening an invite list automatically opens the matching friends overlay: EOS_UI_ShowFriends (Epic overlay) for the Epic invite list, ISteamFriends::ActivateGameOverlay("friends") (Steam overlay) for the Steam invite list; the lobby invite view opens the overlay of the active channel.
[*][b]Ukrainian HUD audio captions (r135)[/b] — English ship/romance/persona captions that bypass loc_get are translated at the HUD subtitle funnel (RVA 0x3D18F0, fail-closed 5-byte detour) using an exact reverse map of 10,980 unique English caption lines (542,751 UTF-16 units, 271 chunks; majority variant wins; UK values reuse the glyph-coded blob so captions draw in the native VF3 fonts). Active only with language=uk and subtitles_en=0; unknown/already-Ukrainian/overlong text and all non-UK or subtitles_en=1 cases pass through unchanged. The Ukrainian name Shaundi is consistently Шаунді (400 rows).
[*][b]Native Ukrainian engine fonts (r134)[/b] — Ukrainian text is drawn by the game's own VF3 bitmap fonts instead of the DirectWrite overlay: the 8 missing glyph slots (Є є Ґ ґ — → « »; header uppercase-only plus « ») are patched into the loaded VF3 tables in memory and the immutable D3D11 atlases are cloned to DEFAULT textures with patched BC2/BC3 blocks and matching SRVs swapped into the engine view record (body 1 box 7,056 B, header 9 boxes 44,800 B); the overlay handles only non-native text (CJK/emoji/unmapped) and mod-created overlay UI (co-op info line, search box). Restores native measurement, wrapping, scaling and clipping for Ukrainian and removes the per-frame overlay cost on Ukrainian screens. Live-verified in the clone (SC23 32/32 + SC19-SC22 regressions: 160 shots, 0 blank, zero raw UK text routed to overlay).
[*][b]Overlay clipping (1.3.0)[/b] — the Unicode overlay replays the engine's active VINT clip rectangle for text and quads, so scrolled lists (for example Ukrainian DISPLAY rows below the visible list) no longer draw over the tooltip or hint bar. Text and quads are replayed in engine draw order, so dialogs cover list rows and the inline search box does not show through dialogs.
[*][b]Full-Unicode text everywhere (1.2.0)[/b] — any game text containing non-ASCII characters outside the native Ukrainian path (CJK, Greek, hieroglyphs, symbols, accented Latin, emoji…) is drawn by a Direct2D/DirectWrite overlay with system font fallback instead of the engine's small Latin-only bitmap fonts. Text that fits the native fonts stays engine-drawn, so official-language menus and Ukrainian screens (r134) are untouched. Emoji may render monochrome or be skipped.
[*][b]Native text width (1.2.0)[/b] — the engine's text-width functions are hooked so non-ASCII text outside the native Ukrainian path is measured with calibrated DirectWrite metrics; other non-Latin text lays out at native size, and Ukrainian uses the engine's own VF3 metrics directly (r134).
[*][b]Friend search and filters (1.2.0)[/b] — the invite, Join and lobby friend lists have a search box above the list (type to filter; Unicode-aware, case-insensitive; captured through Raw Input while the game keeps its DirectInput). On lists with both backends F1 = all friends, F2 = Steam only, F3 = Epic only, shown in the native hint bar. Friends in a joinable game are purple; idle online friends are grey.
[*][b]Options → SR4 FIX (1.2.0, r133)[/b] — a 5th row in the regular pause/title Options screen opens a native-styled submenu: LANGUAGE (native TYPE_BUTTON row — no arrows; Enter/A opens an in-screen native Vdo_mega_list chooser page with all 10 languages: auto, the 8 official languages us/fr/de/it/es/pl/ru/jp, and uk, current one preselected in a native 7-row scrolling window with scrollbar; A/click applies, B/Esc returns without writing), DEFAULT SUBTITLES (ON = force English; OFF = native subtitles, live) and SKIP STARTUP LOADING (skip logos/boot waits; menu in ~9 s instead of ~24 s; next launch). F1 opens the native restore-defaults confirmation. Every change is saved to sr4fix.ini immediately.
[*][b]Live native language switching, full Ukrainian table and SR4 FIX localization (1.3.0)[/b] — selecting a language in Options → SR4 FIX (or setting [ui] language) changes the game's native menus, headings, dialogs and text immediately, without a restart (measured 16–63 ms): the engine's own localization tables are reloaded in memory (19 base-name keys unregistered, main_sr4_game resource context, load_language_code, boot font setup, 7 DLC tables, CONTROL_OKAY/YES/NO refresh, text refresh, width-cache reset) and the news ticker is rebuilt in the new language; active patched screens run one deferred next-tick relayout via the sr4fix_loc_epoch counter. The built-in Ukrainian runtime table covers every PC-loadable game string (28,466 active entries: 28,459 translated + 7 resolved multi-table conflicts, 20,439 unique strings, including all 17,573 caption/subtitle hashes; 449-chunk UK glyph-coded blob, 899,315 units since r135) plus 50 raw mod UI strings. Subtitles follow the game's native policy by default (captions follow the Gameplay Subtitles toggle, remembered in the profile; a live switch to language=uk defaults them ON; raw English ship/romance/persona audio captions are translated at the HUD subtitle funnel 0x3D18F0 via the r135 reverse map); subtitles_en=1 returns baked English subtitle/caption strings (17,573 entries) and forces the engine subtitle flag on whatever language is selected, restoring the game's value when switched off (audio captions stay English). The SR4 FIX screen, tooltips, co-op config rows and dialog texts are localized in French, German, Italian, Spanish, Polish, Russian and Japanese as well as English and Ukrainian (50 entries × 7 languages in r137); the native language `Vdo_dialog` Russian/Ukrainian row names are localized too (JP ロシア語 / ウクライナ語, UK self-names incl. `RUSSIAN` → `РОСІЙСЬКА`, US RUSSIAN/UKRAINIAN), and encoded JP-mode style font ids are validated before every glyph lookup (`src/sr4_unicode.cpp`), fixing a crash on the JP SR4 FIX page. The language tooltip reads "Language: switches the game's native menus and text immediately." and the subtitle tooltip "Subtitles: ON = force English; OFF = native subtitles. Live."
[*][b]Unified bottom descriptions and overlay scaling (r133)[/b] — descriptions use the game's bottom slots everywhere: SR4 FIX → native tooltip (tool_tip_text); main-menu CO-OP OPTIONS → native bottom-left logged_in_text VINT object (word-wrap, width 830); pause-menu CO-OP OPTIONS → overlay bottom info line at the native description position (scaled by back-buffer height/720, wrapped, clamped on-screen); friend-list filter state → native F1/F2/F3 hint bar and the list; no script writes the header text_crumb any more. Width caches are keyed by primary font + pixel size + class and reset on font rebuild/language switch; DirectWrite formats never fall back to a wrong size.
[*][b]In-game sr4fix.ini settings (1.1.1)[/b] — six toggle rows on the PC co-op options screen edit the config in-game: SR4 MODE (RESTART) [auto/steam/eos], SR4 STABILITY PATCHES (RESTART), SR4 LOADING PATCHES (RESTART), SR4 ASYNC LOADING (RESTART), SR4 DIAGNOSTICS (RESTART) [OFF/ON] and SR4 VERBOSE LOG (LIVE) [OFF/ON]. Changes are saved to sr4fix.ini immediately (comments and unknown lines preserved); verbose, subtitles, language and patch switches apply live, mode and skip_boot after a restart.
[*][b]Stability patches, on by default[/b] (stability=1) — partner watchdog timeouts 20 s -> 120 s (two sites), presence/joinability refresh 3000 -> 1000 ms, Connect_Login retry 20000 -> 10000 ms. Optional loading patches are off by default (loading=1, loading_async=1; for A/B testing only, loading_async is medium risk).
[*][b]DLC untouched[/b] — no DLC file, table, save or entitlement is modified, and no DLC ownership check is added or bypassed. DLC missions still require the DLC content to be present in the hosting player's install.
[/list]

[line]

[h2]INSTALLATION[/h2]

[list=1]
[*]Close the game completely.
[*]Download [b]SR4_AltTab_Fix.zip[/b] from [url=https://github.com/donyspeak-afk/sr4-alttab-fix/releases/latest]GitHub Releases[/url] (or Nexus Mods) and extract it.
[*]Copy [b]dinput8.dll[/b] into the game folder — the folder containing sr_hv.exe. In Steam: Library -> right-click Saints Row IV -> Manage -> Browse local files.
[*]Start the game through Steam (or through Epic if you play on an Epic install).
[*]On first launch [b]sr4fix.ini[/b] is created automatically next to sr_hv.exe with the default settings (1,108-byte template, no manual file creation needed); edit it by hand or change the settings in-game (see Configuration below).
[/list]

The archive contains:
[list]
[*][b]dinput8.dll[/b] — the fix (version 1.3.0 r137, 5,731,328 bytes, SHA-256 6C310464480B5E4C01F4D2C6E5C3EA930A406A6FF7922F1B965A005ECA10738E)
[*][b]README.txt[/b] — installation, verification and uninstall notes
[*][b]SUPPORTED_BUILD.txt[/b] — exact supported build identity and hashes
[*][b]remove-fix.bat[/b] — optional uninstaller (drag the game folder onto it; no need to copy it into the game folder)
[/list]

[line]

[h2]CONFIGURATION — sr4fix.ini (auto-created, editable in-game)[/h2]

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
In-game: [b]Options → SR4 FIX[/b] (regular Options menu) edits language, default subtitles and skip startup loading; F1 restores defaults; changes are saved to sr4fix.ini immediately. Language and subtitles apply live: selecting a language reloads the game's native localization tables in memory and rebuilds the ticker (if a live reload ever fails, the value is still saved and a warning asks to restart); skip_boot takes effect on the next launch. On PC the pause-menu co-op options (and the main-menu co-op options) show the six SR4 ... rows for mode, patch groups and verbose log; toggling saves sr4fix.ini immediately. The online mode is selected once at game start and takes effect after a restart; an inactive channel in the Network menu shows a notice with instructions.

[line]

[h2]HOW TO CHECK THAT IT WORKS[/h2]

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

The new features are logged to a separate [b]sr4_fix.log[/b] in the same folder. On a default Steam launch it contains:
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
On an Epic launch or with mode=eos the online lines read [i]online: backend=eos-passthrough (...)[/i], [i]online: real EOS passthrough (EOS IAT untouched)[/i] and [i]ui: game_is_pc_epicstore left unchanged (EOS passthrough mode)[/i]. With [ui] skip_boot=1 the boot lines show [i]patches[boot_skip]: enabled 4/4[/i]; with an official language, [i]loc: language=ru -> engine language index pre-set -1 -> 12 (ok)[/i]; a fresh launch with no INI logs [i]config: created default sr4fix.ini (1108 bytes)[/i]. A live language change adds lines such as [i]loc: unregistered 19 loc table keys for code US (loc map count 18 -> 0; resource context none)[/i], [i]loc: resource install context opened (main_sr4_game) before load_language_code(FR)[/i], [i]loc: after load_language_code(FR): loc map count 12 (expected 12 base tables)[/i], [i]loc: reloaded 7/7 DLC loc table(s) for FR[/i], [i]loc: live switch ok tid=... old=US(0) new=FR(5) reload=1 elapsed=31ms[/i] and [i]config: apply language=fr saved=1 live_switch=1 code=FR index=5[/i].

If you see [b]build check: UNSUPPORTED game build[/b], the game was updated or is a different version — the mod is inactive (sr4_fix.log logs "build lock failed: extra patches and online hooks disabled; game runs unmodified") and the game runs normally. If a display patch fails on the supported build, sr4_display_fix.log shows "patches applied: X/9" and the hot-plug thread stays off; extra patch groups are all-or-nothing per group. After disconnecting/reconnecting a monitor, lines starting with [b]hotplug:[/b] are added to sr4_display_fix.log.

[line]

[h2]NOTES AND LIMITATIONS[/h2]

[list]
[*][b]Online modes are per launch.[/b] The Steam-native backend and real EOS cannot run at the same time in one process: mode=auto on a Steam launch (or mode=steam) uses the Steam-native backend, an Epic launch or mode=eos uses real EOS. Crossplay Steam ↔ Epic requires the Steam player to set mode=eos. A Steam-native player cannot see or join an Epic/EOS-mode player (expected, not a bug).
[*][b]Language changes apply live.[/b] Selecting a language in Options → SR4 FIX reloads the game's native tables and updates menus, headings, dialogs, the mod screens and the ticker immediately ([ui] subtitles_en=0 keeps the native subtitle policy: captions follow the Gameplay Subtitles toggle, a live switch to uk defaults them on, cutscene tags and raw audio captions are translated; subtitles_en=1 forces English captions and the subtitle flag on, audio captions stay English). Verified live in the clone on the final build: uk↔fr, uk↔jp, uk↔de, uk↔es, uk↔it and uk↔pl (engine 16–63 ms, one config set + one live_switch=1 apply per pick), chooser open/tour/Esc cancel with zero writes, subtitles row Right/Left single writes and INI restore, full-UA options pages and 1280×720 layout. Not yet covered live: switching during active gameplay/loading, visible captions/native Gameplay toggle in gameplay, the rollback path after a real load failure, `auto` after an explicit boot, overlay scaling at 1080p/1440p/ultrawide, and signed-in/co-op screens and their deferred relayout (see Live verification status).
[*][b]Live verification status.[/b] Current release 1.3.0 r137 (BUG-2 fix, DLL `6C310464…38E`) is verified offline: 26 sources /W4, 23/23 patch sites (`verify_build.py`), `test_core` ALL OK, `test_shim` 190/0, `test_ui` 552/0, Lua mock UI 62/62 scenarios / 3,783 checks, `build_loc.py --check` OK (UI_I18N 50 × 7), `test_uk_table.py` ALL OK; installed into the real Steam folder with `sr_hv.exe`/`EOSSDK`/`display.ini`/`sr4fix.ini`/saves untouched and user-tested. r137 items 1–5 were checked live by the user; diagnostic window→fullscreen confirm-YES runs on the clone and in the real folder (temporary instrumented DLL, full restore) did not reproduce BUG-2, BUG-2 was later reproduced with Steam overlay active and fixed by skipping our vtable Present hook while `GameOverlayRenderer64.dll` owns Present (plus per-thread re-entrancy/cycle/stack guards); the fixed-DLL Steam repro completed F2 → confirm YES → Enter with no crash and live rendering. Historical r135 verification below: (clean /W4 build of 26 sources = 25 C + 1 C++, 23/23 patch sites + hook/data targets verified including native-font and hud_subtitle_funnel hooks, test_core ALL OK, test_shim 190/190, test_ui 552/552, Lua 5.1 mock UI suite 56/56 scenarios / 2374 checks, build_loc.py --check OK, check_r130.py PASS, test_uk_table.py ALL OK with glyph-coded blob parity and reverse-map invariants). Live clone checks on a hardlink copy of the installed Steam copy (real game folder untouched): [b]r135 final-build clone pass (2026-12-23, windowed 1280×720, DLL C2EB1669…F885, evidence D:\sr4-re\reports\r135_shots):[/b] SC20 10/10, 7 shots, 30.7 s (caption hook install line querying 10,980 reverse EN→UK entries / 542,751 EN units / max 543 wchars; INI unchanged); SC23 32/32, 35 shots, 85.9 s; SC19 105/105, 49 shots, 89.5 s; SC21 3/3, 44 shots, 85.1 s; SC22 4/4, 25 shots, 57.2 s; zero failures, only the known dummy-swapchain info line. Test-only gameplay proof (clone offline has no profile, so a test-only build outside this repo forces the subtitle flag byte to 1): SC25_r135_caption_hud-proof3 4/4 PASS, 17 shots, 82 s on test-only DLL 6D12C596…; log `caption: translated UK subtitle #15 en_fnv=0xb4ca0f3a (reverse entries=10980)`; shot 014_14_wait_30s.png shows the single native-VF3 HUD caption «Гаразд, Шаунді, спершу ми вдаримо по одній із тих угод, про які ти казала.» above the Ukrainian cutscene subtitle with zero overlay. [b]r134 historical pass (2026-12-23, DLL 549E0AF3…B5146, evidence D:\sr4-re\reports\r134_shots):[/b] SC23 32/32, 35 shots, 91.2 s; SC19 105/105, 49 shots, 94.5 s; SC20 9/9, 7 shots, 33.5 s; SC21 3/3, 44 shots, 88.4 s; SC22 4/4, 25 shots, 59.6 s (153 assertions, 160 shots, all non-blank, zero native-font failure lines, zero raw UK text routed to overlay). [b]Historical r133 pass (DLL 34833803…F31B):[/b] EXP05c 12/12, 11 shots; SC19 105/105, 49 shots; SC20 9/9, 7 shots; SC21 3/3, 44 shots; SC22 4/4, 25 shots (136 shots total, all non-blank; no crash/FAILED lines, no dumps). [b]Still UNVERIFIED — needs live experiment/test:[/b] FPS/performance measurement at 1080p/1440p/ultrawide and full gameplay/cutscene/HUD/mission coverage, signed-in/co-op screens (6-row main menu, CO-OP OPTIONS bottom-left description, pause CO-OP info line, invite/lobby lists, their deferred relayout), visible gameplay native Gameplay Subtitles toggle edge cases and real ship/persona audio playback caption capture without the test-only flag force, switching during active gameplay/loading, rollback after a real load failure, auto after an explicit boot, real-folder gameplay verification of r135 after installation (installed into the real Steam folder on 2026-12-23 as dinput8.dll C2EB1669…F885, previous r134 kept as dinput8.dll.r134.bak, INIs untouched) and signed-in/two-account testing. Installation: r135 installed 2026-12-23 (r134 backed up as dinput8.dll.r134.bak). Details: D:\sr4-re\reports\r135\IMPLEMENTATION.md; historical r134/r133 reports D:\sr4-re\reports\r134\IMPLEMENTATION.md, D:\sr4-re\reports\r133\IMPLEMENTATION.md. Earlier 1.2.0 single-account launch checks remain valid.
[*][b]DLC is untouched.[/b] No DLC file, table, save or entitlement is modified and no DLC ownership check is added or bypassed; DLC missions require the DLC content on the hosting player's install.
[*]In Fullscreen mode the resolution in display.ini must match the monitor resolution (for example 1920x1080), otherwise the borderless window does not cover the whole screen. Use the game's Windowed mode for other resolutions.
[*]Only one dinput8.dll can be in the game folder. It conflicts with other mods/loaders that use the same dinput8.dll proxy name.
[*]The 32-bit SaintsRowIV.exe launcher does not load this x64 DLL; the actual game process is sr_hv.exe.
[*]Windows x64 only. No DXVK or other wrapper is required; the game uses native Direct3D 11.
[*]The mod is locked to the game version listed at the top. If Steam updates the game, the current DLL safely disables itself; an updated mod version will be needed.
[*]This is not a Steam Workshop item. Workshop only accepts supported game data files (xtbl, str2_pc, lua, textures); this fix is a native dinput8.dll loaded from the game folder.
[/list]

[line]

[h2]UNINSTALL[/h2]

Close the game and delete dinput8.dll (and optionally sr4fix.ini, sr4_display_fix.log and sr4_fix.log) from the game folder. Or drag the game folder onto remove-fix.bat. Steam's "Verify integrity of game files" also removes the mod (dinput8.dll is not part of the game).

[line]

[h2]LINKS[/h2]

[list]
[*][url=https://github.com/donyspeak-afk/sr4-alttab-fix]Source code, development notes and update guide (GitHub)[/url]
[*][url=https://github.com/donyspeak-afk/sr4-alttab-fix/releases/latest]Latest release / download[/url]
[*][url=<NEXUS_LINK>]Nexus Mods page[/url]
[/list]

MIT License. Not affiliated with or endorsed by Deep Silver, Volition, Saints Row, Steam, Epic Games or Valve. No game files are included.
```

SR4 Alt+Tab + Monitor Hot-Plug + Online Fix 1.3.0 (r137)
========================================================
Saints Row IV (Re-Elected, 2022) — Steam/Epic PC, x64 sr_hv.exe
Project page / updates: https://github.com/donyspeak-afk/sr4-alttab-fix

CURRENT RELEASE (r137): native co-op settings layout with staged F2 Apply and a native
unsaved-changes confirmation; LANGUAGE opens the game's native Vdo_dialog with localized
names (no in-screen chooser page); Ukrainian Display monitor/aspect labels; [online] mode
is next-launch only (no in-session online shutdown/reinit — the r136 live switch exited
real signed-in Steam/EOS sessions); hotplug display mutations are serialized against the
engine's 0x67F0A6D apply flag and display.ini is written atomically. DLL 5,730,304 bytes,
SHA-256 B064B9E200AC14CB1C91299EB7275897B1B682CF1243E89CF1C972A7E5277097.
Where section 28 below describes a live online mode switch, r137 supersedes it.

WHAT THIS IS
------------
A small dinput8.dll proxy that combines in one build-locked loader:
  A) the Alt+Tab / monitor hot-plug fix (unchanged from 1.0.x);
  B) a Steam-native online backend for co-op that restores pre-Re-Elected-style
     Steam lobbies, Steam friends/invites and Steam P2P, while keeping the original
     Epic/EOS online stack intact for Epic players and Steam<->Epic crossplay;
  C) full-Unicode text rendering with native layout and clipping, a combined
     Steam + Epic Online Game entry and mixed friend/invite lists with search and
     F1/F2/F3 filters, staged native co-op settings (F2 Apply) and next-launch
     online mode, an Options -> SR4 FIX settings screen (language - switching the
     game's native menus and text live - native subtitle policy/optional English
     subtitle override, skip startup loading), a built-in full Ukrainian
     localization (every PC-loadable game string and caption), SR4 FIX / co-op
     screens localized in all official languages, and in-memory startup
     fullscreen resolution validation (display.ini is never rewritten).
sr_hv.exe loads it automatically (the game imports DirectInput8Create from
dinput8.dll; the proxy forwards the call to the system DLL). It only changes the
running process memory and creates log files. No game files are modified; the real
EOSSDK-Win64-Shipping.dll stays installed and untouched. Nothing is installed into
the system: no service, no autostart, no registry changes.

WHAT IT DOES
------------
Display fix (1.0.x, unchanged):
1. Alt+Tab works instantly and without the display/window flicker: fullscreen is
   borderless, not topmost, and is not switched to windowed/minimized on focus loss.
2. Options -> Display -> MONITOR (PRIMARY / SECONDARY) places the fullscreen window
   on the selected monitor.
3. Monitor hot-plug is detected while the game is running (~350 ms polling, ~1 s
   debounce):
   - if the monitor used by the game is disconnected, the game switches to the
     primary monitor with a supported mode, moves the window there and updates
     DisplayIndex / ResolutionWidth / ResolutionHeight / RefreshRate in display.ini;
   - the monitor and resolution lists are refreshed (reopen the Display menu if it
     was open during the change).
4. Alt+Enter still toggles between borderless fullscreen and a normal bordered window.
   A startup Fullscreen configuration that the selected display does not offer
   is repaired in memory (see 30); display.ini is never rewritten by that check.

Online fix (1.1.0; invite/overlay refinements 1.1.1; full release 1.2.0):
5. Steam-native co-op backend (mode=auto on Steam launches, or mode=steam): all 92
   EOSSDK-Win64-Shipping.dll imports of sr_hv.exe are answered in memory by an
   EOS-compatible layer built on Steamworks — Steam lobbies, search, join, invites,
   Steam friends and rich presence, and Steam Datagram Relay P2P. The game's login,
   lobbies, invites, friend lists and P2P run over Steam as before Re-Elected.
6. Epic/EOS passthrough preserved (Epic launches, or mode=eos): the EOS import table
   is untouched and the original EOS online (Epic friends, Epic invites, EOS lobbies
   and P2P, Epic overlay Shift+F3) works as before.
7. Crossplay Steam <-> Epic: EOS is the common transport. An Epic player keeps the
   defaults. A Steam player who wants to play with Epic players selects ONLINE MODE
   = EOS in pause menu -> CO-OP (applies live, no restart) or sets in sr4fix.ini:
       [online]
       mode=eos
   (Steam launch + real EOS). mode=steam is Steam <-> Steam only. The backend is
   switched at runtime through the game's own online shutdown/reinit (see 28);
   leaving an active co-op session first is required.
8. Network menu UI (r136): ONE native ONLINE GAME row next to the original System
   Link row (no separate Steam/Epic rows or labels), with a combined localized
   tooltip/notice. The common Join list, the pause-menu Invite row and the lobby
   invite view all show ONE mixed list of Steam and Epic friends, every row
   labelled with " (Steam)" / " (Epic)" (Steam friends via the native bridge;
   Epic friends read directly from the real EOS SDK in passthrough mode: real
   Epic names and presence). In the in-game co-op options there is ONE native
   INVITE row (id 1; disabled while the game is not joinable) opening the mixed
   invite list.
9. Overlays: Steam overlay Shift+Tab works on Steam launches; Epic overlay Shift+F3
   is provided by the real EOS SDK in passthrough mode (mode=eos / Epic launch).
   Opening the mixed invite list automatically opens the friends overlay of the
   primary channel (ActivateGameOverlay("friends") in Steam-native mode,
   EOS_UI_ShowFriends in EOS passthrough); the lobby invite view opens the overlay
   of the active channel.
10. Stability patches enabled by default: partner watchdog timeouts 20 s -> 120 s
    (two sites), presence/joinability refresh 3000 -> 1000 ms, Connect_Login retry
    20000 -> 10000 ms. Optional loading patches are off by default (see sr4fix.ini).
11. DLC is untouched: no DLC file, table, save or entitlement is modified and no DLC
    ownership check is added or bypassed. The mod works for every owner of this game
    build; playing DLC content still requires the DLC to be present in the hosting
    player's install.

Text, settings, language and startup (1.2.0; live switching, overlay clip fix and full official-language UI in 1.3.0):
12. Full-Unicode text: any game text containing non-ASCII characters (Cyrillic, CJK,
    hieroglyphs, symbols, accented Latin...) is drawn by a Direct2D/DirectWrite
    overlay with system font fallback instead of the engine's Latin-only bitmap
    fonts. Native-range text stays native (official-language menus untouched).
    Emoji may render monochrome or be skipped.
13. Width measurement hook: the engine's text-width functions are detoured to return
    calibrated DirectWrite advances for non-ASCII text, so Ukrainian and other
    non-Latin text lays out at native size in menus, buttons and tooltips.
14. Friend search and filters: the combined invite, Join and lobby invite lists have
    a search box above the list (type to filter, Unicode-aware, case-insensitive;
    inline in the overlay) and F1 = all / F2 = Steam only / F3 = Epic only. The
    filters work on both the Join and Invite lists, also when only one backend is
    active (an empty selection shows the native placeholder "No friends in this
    filter (F1: all)"). Native hints (Esc Back; F1/F2/F3 keycaps) are shown.
    Friends in a joinable game are highlighted in purple, idle online friends grey.
15. Options -> SR4 FIX (regular pause/title Options, 5th row): LANGUAGE (native
    TYPE_BUTTON row - no < > arrows; Enter/A opens the in-screen native
    Vdo_mega_list chooser page listing all 10 languages: auto, the 8 official
    languages us/fr/de/it/es/pl/ru/jp, and uk, current one preselected in a
    native 7-row scrolling window with scrollbar; A/click
    applies, B/Esc returns without writing), DEFAULT SUBTITLES (ON = force
    English; OFF = native subtitles, live), SKIP STARTUP LOADING (skip the logo
    videos and boot waits, ~9 s to the menu, next launch). F1 restores defaults.
    Every change is saved to sr4fix.ini immediately.
16. Live language switching (1.3.0): selecting a language in Options -> SR4 FIX
    changes the game's native menus, headings, dialogs and text immediately
    (typically 16-63 ms) - no restart. The engine's own localization tables are
    reloaded in memory: the 19 base-name table keys are unregistered, the
    main_sr4_game resource context is opened, load_language_code runs, the boot
    font setup is repeated, the 7 DLC tables are reloaded, CONTROL_OKAY/YES/NO is
    refreshed, subtitles are re-applied, active text is marked dirty, the
    overlay width-measure caches are reset and active patched screens run one
    deferred next-tick relayout (through the sr4fix_loc_epoch C counter). If a
    reload ever fails, the old tables are restored, the value is still saved and
    a warning asks to restart. The news ticker is rebuilt in the new language.
17. Subtitles: subtitles_en=0 (default) uses the game's native subtitle policy -
    captions follow the native Gameplay Subtitles toggle and are remembered in the
    profile; a live switch to language=uk defaults them ON, and the mod never
    overrides a native Subtitles OFF. subtitles_en=1 returns baked
    English subtitle/caption strings (17,573 entries) and forces the engine
    subtitle flag on, whatever language is selected; toggling off restores the
    game's own value live. Ukrainian captions come from the same built-in table;
    raw English audio captions (ship/romance/persona lines that bypass loc_get)
    are translated in uk mode at the HUD subtitle funnel (r135, below).
18. Overlay clipping (1.3.0): the Unicode overlay replays the engine's active VINT
    clip rectangle for text and quads, so scrolled lists (e.g. the Ukrainian
    DISPLAY rows below the visible list) no longer draw over the tooltip or hint
    bar. Text and quads are replayed in engine draw order, so dialogs cover list
    rows.
19. SR4 FIX and co-op screens in every official language (1.3.0): the settings
    screen, tooltips, co-op config rows and dialog texts are translated into
    French, German, Italian, Spanish, Polish, Russian and Japanese (52 entries x 7
    languages) in addition to English and Ukrainian. The language tooltip reads
    "Language: switches the game's native menus and text immediately." and the
    subtitle tooltip "Subtitles: ON = force English; OFF = native subtitles. Live."
20. Full Ukrainian localization (r133): a single runtime table holds all PC-loadable
    game strings (28,466 active entries: 28,459 translated + 7 resolved multi-table
    conflicts; 20,439 unique strings; sorted hash index + 449-chunk glyph-coded blob,
    899,315 units; reverse EN->UK caption map 10,980 keys, 542,751 units) plus
    52 raw mod UI strings; it includes all 17,573 caption/subtitle hashes, so
    Ukrainian cutscene captions and radio/HUD text come from the same table.
21. The old LANGUAGE row was removed from the co-op options; the six co-op
    config rows stay there and (r136) apply live without a restart (see 28).
22. Descriptions in the game's bottom slots (r133): SR4 FIX uses the native
    tooltip (tool_tip_text); main-menu CO-OP OPTIONS uses the native bottom-left
    logged_in_text VINT object (word-wrap, width 830); pause-menu CO-OP OPTIONS
    uses the overlay bottom info line at the native description position (scaled,
    wrapped, clamped on-screen); friend-list filter state is shown by the native
    F1/F2/F3 hint bar and the list. Nothing writes the header text_crumb any more.
23. Overlay scaling, wrap and text metrics (r133): synthetic info/search geometry
    (position, font px, wrapping, caret, dirty rectangles) scales with the native
    UI height scale (back-buffer height / 720, 1.5x at 1080p); the CO-OP info line
    wraps at the native width and clamps on-screen; non-ASCII width caches are
    keyed by primary font + pixel size + class and reset on font rebuild/language
    switch; DirectWrite formats never fall back to a wrong size.
24. Responsive language chooser (r133): language entries are cached per current
    selection, the switch/save runs once on apply, active patched screens relayout
    on the next tick via sr4fix_loc_epoch instead of inside the input callback, and
    the old appended-dialog hack (dialog.lua / dialog_box_open_many) is retired
    (10 embedded patched Lua scripts, 35 sr4fix_* bridge functions).
25. JP-mode crash fix and localized chooser labels (r133 follow-up, 2026-12-23):
    the engine resolves encoded style font ids (0x80000000 | n) per language; the
    overlay used to mask them to 12 bits and could hit an unloaded font slot in JP,
    tripping the engine glyph lookup's unchecked NULL dereference when the JP
    SR4 FIX page was drawn. Encoded ids are now passed raw through the engine
    lookup, every glyph/calibration/measure path validates font_lookup first, and
    unloaded slots measure as width 0 with bounded logs. The chooser's Russian and
    Ukrainian rows are localized (UK keeps РУССКИЙ / УКРАЇНСЬКА; US shows RUSSIAN /
    UKRAINIAN; FR RUSSE / UKRAINIEN; DE RUSSISCH / UKRAINISCH; IT RUSSO / UCRAINO;
    ES RUSO / UCRANIANO; PL ROSYJSKI / UKRAIŃSKI; RU РУССКИЙ / УКРАИНСКИЙ;
    JP ロシア語 / ウクライナ語), avoiding Cyrillic code points that collide with JP
    VF3 glyph slots. UI_I18N is 52 entries x 7 languages. Verified live in the
    windowed clone on the final build (EXP05c 12/12; SC19 105/105): JP page and
    chooser stay alive, JP ロシア語 / ウクライナ語 labels render readably, and every
    language mode's chooser labels are localized.
26. Native Ukrainian engine fonts (r134): Ukrainian text is encoded into the
    game's own VF3 bitmap glyph codes and drawn natively instead of through the
    Direct2D/DirectWrite overlay. The body and header VF3 tables get the 8 missing
    glyph slots (Є є Ґ ґ — → « »; the header is uppercase-only, like official
    lowercase slots), and the immutable D3D11 atlases are cloned to DEFAULT
    textures carrying the patched BC2/BC3 blocks, with matching SRVs swapped
    into the engine's view record (memory-only, fail-closed). The full Ukrainian
    table, labels, live switches and native screens now render with native
    measurement, wrapping, scaling and clipping; the overlay is used only for
    non-native runs (CJK/emoji/unmapped text) and mod-created overlay UI (co-op
    info line, search box). Verified live in the clone (SC23 32/32, 35 shots;
    regressions SC19 105/105, SC20 9/9, SC21 3/3, SC22 4/4; 160 shots, 0 blank,
    0 raw UK text routed to overlay).
27. HUD audio captions in Ukrainian (r135): English ship/romance/persona audio
    captions that bypass loc_get are translated at the engine's single HUD subtitle
    funnel (RVA 0x3D18F0, 5-byte rel32 detour, fail-closed) using an exact reverse
    lookup of the 10,980 unique English caption lines from the voice/subtitle/
    voice_script corpus (10,980 EN keys, 542,751 UTF-16 units, max 543 wchars;
    majority variant wins; UK values reuse the glyph-coded blob so they render in
    the native VF3 fonts). Active only when language=uk and subtitles_en=0; unknown,
    already-Ukrainian or overlong text passes through unchanged; non-UK modes and
    subtitles_en=1 are pure pass-through. The log records install info and hit/miss
    counts (hash/length only, never caption text). The Ukrainian name Shaundi is
    consistently "Шаунді" across the table.
28. Staged native co-op settings and next-launch online mode (r137): the
    pause-menu CO-OP screen (in-game, co-op not started, PC) has six native
    settings-style rows after the game's own rows: ONLINE MODE [auto/steam/eos],
    STABILITY PATCHES, LOADING PATCHES, ASYNC LOADING, DIAGNOSTICS [OFF/ON] and
    VERBOSE LOG [OFF/ON], using the native settings layout, VINT tooltip, hints
    and mouse scroll/drag. Changes are staged and committed with native F2 Apply;
    leaving with unsaved staged settings opens the game's own unsaved-changes
    confirmation; F1 restores the six defaults (also during active co-op).
    stability/loading/loading_async toggle their patch groups in memory,
    diagnostics toggles [DIA] diagnostic log lines (independent of verbose),
    verbose toggles DEBUG lines; these switches, subtitles_en and language apply
    live. ONLINE MODE and skip_boot take effect on the NEXT LAUNCH ONLY: applying
    a staged mode saves sr4fix.ini and shows a native restart warning; no
    in-session online shutdown/reinit is attempted.
29. Combined Steam + Epic online UI (r136): the main-menu CO-OP top shows ONE
    native "ONLINE GAME" row (native MAINMENU_ONLINE_GAME label, id 1) instead of
    separate Steam/Epic rows, with a combined localized tooltip/notice: "Online
    co-op: Steam and Epic friends in one list (F1 all, F2 Steam, F3 Epic)." or the
    no-service notice when no online service is available. The pause CO-OP screen
    has ONE native "INVITE" row (COOP_MENU_INVITE, id 1) opening COOP_INVITE_LIST;
    the invite, Join and lobby invite lists merge Steam and Epic rows with
    " (Steam)" / " (Epic)" suffixes, F1 ALL / F2 STEAM / F3 EPIC filters and the
    search box. The filters work even with one backend (empty-filter placeholder
    shown); in EOS mode on an Epic-store build the original native EOS list is kept
    when no direct Epic bridge is active. UI strings are 50 entries x 7 official
    languages (+ Ukrainian).
30. Startup fullscreen resolution validation (r136): the game's display.ini reader
    (RVA 0x9A5EC0, 17-byte RIP-free prologue; 14-byte inline detour + trampoline,
    fail-closed) is hooked. After the original reader returns, a Fullscreen config
    is validated in memory against the live DXGI outputs/modes (VerifyResolution is
    ignored): an out-of-range DisplayIndex maps to the primary display; a zero
    RefreshRate is canonicalised to the nearest-60 listed refresh for the requested
    size; a size/refresh the selected output does not offer (or a zero size) is
    replaced by the old mode if offered (tolerance 1.0), else the current desktop/
    native mode (tolerance 1.5), else 1920x1080@60, else the first listed mode.
    Windowed configs are left untouched and display.ini on disk is never modified.
    SEH-guarded; logs "display: startup fullscreen config valid: ..." or "display:
    startup fullscreen config fixed in memory: ... (displays=N; display.ini
    untouched)" to both logs.

CONFIGURATION (sr4fix.ini, auto-created)
----------------------------------------
sr4fix.ini lives next to sr_hv.exe. On first launch the loader creates it
automatically with the commented defaults below (no manual file creation needed;
an existing file is never overwritten at startup). Missing keys use the defaults;
unknown keys and comments are preserved when settings are saved.

The same settings can be changed in-game:
  - Options -> SR4 FIX: LANGUAGE, DEFAULT SUBTITLES, SKIP STARTUP LOADING (F1 resets
    to defaults);
  - pause menu -> CO-OP (in-game, co-op not started, PC): six native settings-style
    rows after the game's own rows: ONLINE MODE [auto/steam/eos], STABILITY PATCHES
    [OFF/ON], LOADING PATCHES [OFF/ON], ASYNC LOADING [OFF/ON], DIAGNOSTICS
    [OFF/ON] and VERBOSE LOG [OFF/ON]. F1 restores the six defaults.
Changing a value saves sr4fix.ini immediately (comments and unknown lines kept; a
warning dialog appears only if saving fails). Every switch applies live (no
restart): stability/loading/loading_async toggle their patch groups in memory,
diagnostics toggles the [DIA] diagnostic log lines (independent of verbose),
verbose toggles DEBUG lines, subtitles_en and language apply live (a language
change reloads the engine's native localization tables in memory and rebuilds the
ticker), and ONLINE MODE runs the engine's own online shutdown/reinit with the
new backend (refused during an active co-op session; a failed switch keeps the
previous mode). Only skip_boot still takes effect on the next launch.

  [online]
  mode=auto          ; auto = Steam-native shim on Steam launches, real EOS otherwise
                     ; steam = force Steam-native shim (Steam <-> Steam only)
                     ; eos   = force real EOS passthrough (Steam <-> Epic crossplay)

  [patches]
  stability=1        ; co-op watchdog/presence/connect-retry patches (default on)
  loading=0          ; scheduler/join Sleep(0) patches (opt-in)
  loading_async=0    ; experimental overlapped-cfile read pool set 1A (opt-in, medium risk)
  diagnostics=0      ; 1 = emit [DIA] diagnostic lines (network/lobby/P2P/loading); applies live

  [log]
  verbose=0          ; 1 = also write DEBUG lines to sr4_fix.log

  [ui]
  language=auto      ; auto | us | fr | de | it | es | pl | ru | jp | uk
  subtitles_en=0     ; 1 = English subtitles whatever language is selected; 0 = native subtitles (Ukrainian with uk; Gameplay toggle applies)
  skip_boot=0        ; 1 = skip startup logos/loading (next launch)

Logs (created next to sr_hv.exe):
  sr4_display_fix.log  - display fix / hotplug log (unchanged from 1.0.x)
  sr4_fix.log          - config, patches, localization, online backend, UI/Unicode events

SUPPORTED GAME VERSION
----------------------
This release is locked to exactly this Steam/Epic build:
  Steam app 206420 "Saints Row IV" (Saints Row IV: Re-Elected)
  Steam buildid 10919019 (appmanifest_206420.acf LastUpdated 2026-11-30T07:49:56Z)
  sr_hv.exe: FileVersion 1.0.7.1, 28,780,032 bytes, PE timestamp 0x642AD908
             (2023-04-03), SHA-256
             3528A583C78FC6586EF121C15D7A0136B80C1A8C18F7003B68ABAA0F1E3DF20B
Full build details (depot manifests, launcher, display.ini, tested hardware) are in
SUPPORTED_BUILD.txt next to this file.

At startup dinput8.dll computes SHA-256 of sr_hv.exe:
  - if it matches, the log gets "build check: OK ...", the 9 display patches are
    applied ("patches applied: 9/9") and the monitor hot-plug thread starts; the
    extra patch groups (stability, optional boot skip), localization hooks, the
    online layer and the UI/Unicode layer initialize and log to sr4_fix.log;
  - if it does NOT match (game updated, another version), the log gets
    "build check: UNSUPPORTED game build, sr_hv.exe sha256=..." and
    "loader disabled: no patches applied, no hotplug thread; game runs unmodified".
    The game then runs normally without the fix — nothing is patched in memory.
If the build matches but a display patch signature is not found or not unique, that
patch fails and "patches applied: X/9" (< 9) is logged; the hot-plug thread is
disabled. Extra patch groups are all-or-nothing per group and never disable the
display patches, other groups or the online layer.

INSTALLATION
------------
1. Close the game completely.
2. Copy dinput8.dll from this archive into the game folder (the folder that
   contains sr_hv.exe). In Steam: Library -> right-click Saints Row IV ->
   Manage -> Browse local files.
   The folder should contain:
     dinput8.dll        (fix 1.3.0, 5,682,688 bytes, SHA-256
                         9D8E9F3A562C99916B677DA603025021CA91498FA4570DF61A5C701E7076C3BB)
     sr4fix.ini         (auto-created on first launch; see above)
     sr4_display_fix.log / sr4_fix.log  (created/appended when the game starts)
3. Start the game through Steam (or through Epic on an Epic install). Open
   sr4_display_fix.log and check for:
     SR4 Alt+Tab display fix loader 1.3.0
     build check: OK (Saints Row IV Steam app 206420 build 10919019, sr_hv.exe 1.0.7.1 ...)
     ...
     patches applied: 9/9
     hotplug monitor thread: started
   Open sr4_fix.log and check for:
     ===== SR4 Alt+Tab + Online Fix loader 1.3.0 (pid ...) =====
     patches[stability]: enabled live 4/4
     display: startup reader hook installed at rva 0x9a5ec0 (fullscreen resolution validation, memory-only)
     loc: loc_get hook active at rva 0x4b5570 ... 28466 Ukrainian tags, 17573 English subtitle entries
     caption: HUD subtitle funnel hooked at rva 0x3d18f0 ... 10980 reverse EN->UK entries, 542751 EN units, max 543 wchars
     online: backend=steam-shim (...)     (Steam launch, mode=auto/steam)
       or  online: backend=eos-passthrough (...)   (Epic launch or mode=eos)
     ui: luaL_loadbuffer detour active at rva 0xd04110 ..., 10 embedded Lua scripts
     ui: sr4fix_* bridge ready (35 functions, ...)
     unicode: layer hooks active (doc=0xce2070 quad=0x5044f0)
     unicode: text callback hook active at rva 0x63c0f40; full-Unicode overlay enabled
     native font: loader 0xbf8870 hooked (stub ..., tramp ...); UK glyph patch data valid (8 + 6 slots)
     loader init complete
   With language=uk the first font load adds native font lines for body and header
   (VF3 patched in memory, atlas patch uploaded, atlas cloned+views swapped).

The archive also contains SUPPORTED_BUILD.txt and remove-fix.bat. remove-fix.bat
does not need to be copied into the game folder: drag-and-drop the game folder onto
it (or run it with the game folder path as an argument) to remove the fix.

UNINSTALL
---------
Close the game and delete dinput8.dll (and optionally sr4fix.ini, sr4_display_fix.log,
sr4_fix.log) from the game folder. Or drag the game folder onto remove-fix.bat.
Nothing else is changed.

VERIFICATION STATUS / NOTES / LIMITATIONS
-----------------------------------------
- 1.3.0 (r137, DLL B064B9E2...7097) is verified offline: 26 sources /W4,
  23/23 patch sites, test_core ALL OK, test_shim 190/0, test_ui 552/0,
  Lua mock UI 62/62 scenarios / 3,783 checks, UI_I18N 50 x 7, test_uk_table
  ALL OK, build_loc.py --check OK; installed into the real Steam folder with
  sr_hv.exe / EOSSDK / display.ini / sr4fix.ini / saves untouched; BUG-2 root
  cause remains UNVERIFIED — needs live experiment/test.
- Historical 1.3.0 (r136) is verified offline: clean /W4 build of 26 sources (25 C + 1 C++),
  23/23 patch sites + hook/data targets verified by tools/verify_build.py (loader
  1.3.0, including native-font, hud_subtitle_funnel and r136 display_ini_reader
  0x9A5EC0 checks), unit tests (test_core ALL OK, test_shim 190/190, test_ui
  552/552), Lua 5.1 mock UI suite (57/57 scenarios, 2436 checks), build_loc.py
  --check (28,466 hashes; 899,315 units / 449 chunks; reverse map 10,980 EN keys /
  542,751 units / max 543 wchars; 44 raw texts; UI_I18N 44 x 7; 41 Lua pairs, 0
  problems, 3 extra raw; 0 errors), test_uk_table.py ALL OK (glyph-coded blob
  parity, reverse-map invariants, Shaundi naming = Шаунді, 17,573/17,573 captions
  covered), check_r130.py PASS (157/157 PC-loadable required tags, 2 console-only
  excluded).
- Live on a hardlink clone of the installed Steam copy (real game folder
  untouched, evidence under D:\sr4-re\reports\r130_logs\r136proof*.txt and
  r136_ui_shots): r136 clone proofs passed:
    * display validation: valid config logged "display: startup fullscreen config
      valid: 1280x720@144Hz display=0 (displays=2)"; crafted invalid config
      (2560x1440@144, DisplayIndex=3) logged "display: startup fullscreen config
      fixed in memory: 2560x1440@144Hz display=3 -> 1920x1080@60Hz display=0
      (displays=2; display.ini untouched)", the borderless window rect was
      0,0,1920,1080 (full screen), display.ini hash unchanged (release build
      47C3AE5E...; display code unchanged since);
    * live settings (test-only build 09010F96...): loading/loading_async ON/OFF
      3/3 each, stability ON/OFF 4/4, diagnostics 1/0, verbose 0/1 applied live
      from Lua with "config: live apply ... ok", INI restored;
    * EOS cold-boot control (mode=eos): real EOS passthrough boots to the main
      menu;
    * live mode switch root cause/fix (test builds): pool reset via native
      0xC2CDF0(pool,0) proved live (used 0x18a8c -> 0x0); 4-switch cycle
      auto->eos->steam->eos->auto OK; diagnostics gating verified ([DIA] lines
      only with diagnostics=1);
    * production-C release-test build 917912CF... (test Lua thread only added):
      auto->eos->steam->eos->auto all "online: live mode switch OK"
      (eos-passthrough: Steam shim hooked=0, epicstore byte=true; steam-shim:
      hooked=92, byte=false), network pool reset used 0x18a8c -> 0x0 every
      switch, [DIA] gating on/off correct, game alive/responding, display.ini
      unchanged, real folder + userdata untouched, sr4fix.ini ended at mode=auto
      loading=0 diagnostics=0 verbose=1 (values restored);
    * offline New Game scout: native "continue without saving" prompt confirmed,
      opening cutscene reached, Esc skips both opening cutscenes; real saves and
      userdata untouched. The pause-menu CO-OP UI itself was NOT driven live
      (focus returned to the desktop app / user-active safety aborted before any
      synthetic input), so item 2 UI is mock-verified (57/57) plus live C-level
      switch/apply proofs only.
- Historical r135 clone pass (2026-12-23, windowed 1280x720, DLL
  C2EB1669...F885, evidence under D:\sr4-re\reports\r135_shots) passed:
    SC20 10/10, 7 shots, 30.7 s (caption hook install line with 10,980 reverse
    EN->UK entries / 542,751 EN units / max 543 wchars; INI unchanged);
    SC23 32/32, 35 shots, 85.9 s; SC19 105/105, 49 shots, 89.5 s; SC21 3/3,
    44 shots, 85.1 s; SC22 4/4, 25 shots, 57.2 s; zero failures, only the known
    dummy-swapchain info line.
  Test-only gameplay render proof (clone/offline has no profile, so a test-only
  build outside this repo forces the subtitle flag byte to 1): SC25 4/4 PASS,
  17 shots, 82 s on test-only DLL 6D12C596...; log shows 'caption: translated UK
  subtitle #15 en_fnv=0xb4ca0f3a (reverse entries=10980)' and shot 014 shows the
  single native-VF3 HUD caption 'Гаразд, Шаунді, спершу ми вдаримо по одній із
  тих угод, про які ти казала.' above the Ukrainian cutscene subtitle with zero
  overlay. The release build never forces the subtitle flag. Historical r134
  pass (DLL 549E0AF3...B5146, evidence D:\sr4-re\reports\r134_shots) passed:
    SC23 32/32 checks, 35 shots (US cold boot leaves VF3 fonts unpatched and
    draws no overlay; same-index us->uk patches body 8 / header 6 slots via
    registry scan; cross-index uk->fr clears patch state and reloads unpatched,
    fr->uk patches via font loader hook; body 512x512 BC2 1-box 7,056 B and
    header 1024x1024 BC3 9-box 44,800 B atlases uploaded, cloned to DEFAULT with
    matching SRVs and swapped into the engine view record; zero raw UK text
    routed to overlay; INI restored with language=uk);
    SC19 105/105, 49 shots; SC20 9/9, 7 shots; SC21 3/3, 44 shots; SC22 4/4,
    25 shots (all rerun on r134; 160 shots total, all non-blank; zero native-font
    failure lines and zero raw UK text routed to overlay; overlay draws only the
    3 chooser non-native labels before switching).
  Earlier clone passes remain historical: r133 (DLL 34833803...F31B, 136 shots)
  passed EXP05c 12/12, SC19 105/105, SC20 9/9, SC21 3/3, SC22 4/4; r131 passed
  SC12, SC10b/SC10e/SC10f/SC10g and the EN/UK walk-through suites. Still
  UNVERIFIED - needs live experiment/test: signed-in/co-op UI screens (single
  Online Game row and tooltip, single Invite row, mixed Steam+Epic invite/join
  lists, F1/F2/F3 filters in the real screens, two-account online routing),
  keyboard-driven pause CO-OP row interaction end-to-end (C-level live apply and
  live mode switch proven via test Lua thread), performance at 1080p/1440p/
  ultrawide, visible subtitle captions and the native Gameplay toggle in
  gameplay beyond the test proof, full-Ukrainian HUD/missions beyond the menus,
  switching during active gameplay/loading, rollback after a real load failure,
  auto after an explicit boot, real-folder gameplay of r136 (not installed there
  yet).
- Local single-account checks from 1.2.0 remain valid: fresh launch auto-creates
  the commented default template (now 1206 bytes: mode=auto, language=auto,
  subtitles_en=0, skip_boot=0); skip_boot=1 opens the main menu in ~9 s;
  language=ru/de/pl/jp booted native official menus; language=uk rendered the
  Ukrainian UI; F1 restored the byte-identical default file; mixed Unicode friend
  lists, search/filters/hints/colours and invite-list spacing were verified in the
  1.1.3 iteration.
- Signed-in real-folder checks (6-row main menu, Co-op Options) and live
  two-account co-op testing (Steam<->Steam, Epic<->Epic, Steam mode=eos <->
  Epic crossplay, overlays Shift+Tab / Shift+F3, invites/joins, Cyrillic names,
  mission loading and disconnect behaviour, real cutscene subtitles) is still
  required with two accounts; r135 is installed in the real game folder
  (dinput8.dll C2EB1669...F885, previous r134 kept as dinput8.dll.r134.bak);
  r136 has not been installed into the real folder yet, and real-folder
  gameplay verification is still on the user side. If something misbehaves, set verbose=1 (in
  sr4fix.ini or in-game via VERBOSE LOG) and attach sr4_fix.log to the issue.
- The online backend is no longer fixed at DLL load (r136): pause menu -> CO-OP ->
  ONLINE MODE (auto / steam / eos) switches it live through the engine's native
  online shutdown + reinit (network pool reset, EOS IAT shim swap, epicstore byte
  update), or set mode in sr4fix.ini before launch. The switch is refused while a
  co-op session is active; a failed switch keeps the previous mode. The Network
  menu shows one Online Game entry; crossplay requires EOS mode.
- A language change applies live to the game's native menus and text (all
  official languages and Ukrainian). Verified live in the clone: uk->fr/fr->uk,
  uk->jp/jp->uk, uk->de/de->uk, uk->es/es->uk, uk->it/it->uk and uk->pl/pl->uk
  (final build, engine switch 16-63 ms, Enter->set 240-267 ms; SC19 105/105).
  Not yet covered live: switching during active gameplay/loading, the rollback
  path after a real load failure, visible subtitle-flag edge cases in gameplay,
  and signed-in/co-op screens. The custom SR4 FIX / co-op screens are localized
  in all official languages and Ukrainian.
- DLC is untouched; DLC missions require the DLC content on the hosting player's
  install.
- In Fullscreen mode the startup reader validates display.ini against the live
  monitor in memory (r136, see 30): a resolution/refresh the selected display does
  not offer, or an out-of-range DisplayIndex, is replaced automatically with a
  valid mode (old mode if offered, else desktop/native mode, else 1920x1080@60)
  and the borderless window covers the whole screen. display.ini itself is never
  rewritten by this check; pick another resolution in Options -> Display to save
  it. Windowed mode keeps arbitrary resolutions.
- Only one dinput8.dll can exist in the game folder. If another mod/ASI loader already
  provides dinput8.dll, they conflict with each other.
- The 32-bit SaintsRowIV.exe launcher does not load this x64 DLL; the real game
  sr_hv.exe does.
- After a monitor hot-plug the game picks a mode supported by the new monitor. If the
  Display menu is open at that moment, close and reopen it to refresh its list.
- Game updates that change sr_hv.exe disable the fix safely (see above). A new loader
  release is required for a new game build.
- Windows PC (x64) only. No DXVK or other wrapper is needed; the game uses native D3D11.

SOURCE / LICENSE
----------------
Source code, build instructions, reverse-engineering notes and update guide:
https://github.com/donyspeak-afk/sr4-alttab-fix
MIT License. Not affiliated with Deep Silver, Volition, Saints Row, Steam, Epic Games
or Valve. No game files are included.

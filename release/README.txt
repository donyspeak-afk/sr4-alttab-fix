SR4 Alt+Tab + Monitor Hot-Plug + Online Fix 1.2.0
================================================
Saints Row IV (Re-Elected, 2022) — Steam/Epic PC, x64 sr_hv.exe
Project page / updates: https://github.com/donyspeak-afk/sr4-alttab-fix

WHAT THIS IS
------------
A small dinput8.dll proxy that combines in one build-locked loader:
  A) the Alt+Tab / monitor hot-plug fix (unchanged from 1.0.x);
  B) a Steam-native online backend for co-op that restores pre-Re-Elected-style
     Steam lobbies, Steam friends/invites and Steam P2P, while keeping the original
     Epic/EOS online stack intact for Epic players and Steam<->Epic crossplay;
  C) full-Unicode text rendering, friend search/filters, an Options -> SR4 FIX
     settings screen (language, English subtitles, skip startup loading) and a
     built-in Ukrainian localization.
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
   defaults. A Steam player who wants to play with Epic players sets in sr4fix.ini:
       [online]
       mode=eos
   and restarts the game (Steam launch + real EOS). mode=steam is Steam <-> Steam
   only. The mode is chosen once at game start.
8. Network menu UI: separate Steam and Epic entries next to the original System Link
   entry (mode-aware notices/tooltips). The common Join friend list shows friends
   from both channels when both are available, every row labelled with " (Steam)" /
   " (Epic)". In the in-game co-op options the invite entries are separate INVITE
   STEAM FRIENDS (Steam-only list) and INVITE EPIC FRIENDS (Epic-only list, read
   directly from the real EOS SDK: real Epic friends, names and presence).
9. Overlays: Steam overlay Shift+Tab works on Steam launches; Epic overlay Shift+F3
   is provided by the real EOS SDK in passthrough mode (mode=eos / Epic launch).
   Opening the Steam invite list automatically opens the Steam friends overlay
   (ActivateGameOverlay("friends")); opening the Epic invite list automatically
   opens the Epic overlay (EOS_UI_ShowFriends). The lobby invite view opens the
   overlay of the active channel.
10. Stability patches enabled by default: partner watchdog timeouts 20 s -> 120 s
    (two sites), presence/joinability refresh 3000 -> 1000 ms, Connect_Login retry
    20000 -> 10000 ms. Optional loading patches are off by default (see sr4fix.ini).
11. DLC is untouched: no DLC file, table, save or entitlement is modified and no DLC
    ownership check is added or bypassed. The mod works for every owner of this game
    build; playing DLC content still requires the DLC to be present in the hosting
    player's install.

Text, settings, language and startup (1.2.0):
12. Full-Unicode text: any game text containing non-ASCII characters (Cyrillic, CJK,
    hieroglyphs, symbols, accented Latin...) is drawn by a Direct2D/DirectWrite
    overlay with system font fallback instead of the engine's Latin-only bitmap
    fonts. Native-range text stays native (official-language menus untouched).
    Emoji may render monochrome or be skipped.
13. Width measurement hook: the engine's text-width functions are detoured to return
    calibrated DirectWrite advances for non-ASCII text, so Ukrainian and other
    non-Latin text lays out at native size in menus, buttons and tooltips.
14. Friend search and filters: invite, Join and lobby invite lists have a search box
    above the list (type to filter, Unicode-aware, case-insensitive; inline in the
    overlay) and F1 = all / F2 = Steam only / F3 = Epic only when both backends are
    available. Native hints (Esc Back; F1/F2/F3 on the common lists) are shown.
    Friends in a joinable game are highlighted in purple, idle online friends grey.
15. Options -> SR4 FIX (regular pause/title Options, 5th row): LANGUAGE (auto, the 8
    official languages us/fr/de/it/es/pl/ru/jp, and uk), DEFAULT SUBTITLES (English
    cutscene subtitles in any language, live), SKIP STARTUP LOADING (skip the logo
    videos and boot waits, ~9 s to the menu, next launch). F1 restores defaults.
    Every change is saved to sr4fix.ini immediately.
16. Official languages load the game's native tables at startup; the built-in
    Ukrainian localization (language=uk) switches live. The old LANGUAGE row was
    removed from the co-op options; the six SR4 ... config rows stay there.
17. English subtitles: subtitles_en=1 returns baked English subtitle/caption strings
    and forces the engine subtitle flag on; toggling off restores the game's value.

CONFIGURATION (sr4fix.ini, auto-created)
----------------------------------------
sr4fix.ini lives next to sr_hv.exe. On first launch the loader creates it
automatically with the commented defaults below (no manual file creation needed;
an existing file is never overwritten at startup). Missing keys use the defaults;
unknown keys and comments are preserved when settings are saved.

The same settings can be changed in-game:
  - Options -> SR4 FIX: LANGUAGE, DEFAULT SUBTITLES, SKIP STARTUP LOADING (F1 resets
    to defaults);
  - pause menu -> co-op options (main-menu co-op options, in-game single-player
    co-op options, host/client co-op menus): six extra rows SR4 MODE (RESTART)
    [auto/steam/eos], SR4 STABILITY PATCHES (RESTART), SR4 LOADING PATCHES
    (RESTART), SR4 ASYNC LOADING (RESTART), SR4 DIAGNOSTICS (RESTART) [OFF/ON] and
    SR4 VERBOSE LOG (LIVE) [OFF/ON].
Changing a value saves sr4fix.ini immediately (comments and unknown lines kept; a
warning dialog appears only if saving fails). verbose, subtitles_en, uk and the
patch switches apply live; mode, skip_boot and official languages take effect on
the next launch (the screens say so).

  [online]
  mode=auto          ; auto = Steam-native shim on Steam launches, real EOS otherwise
                     ; steam = force Steam-native shim (Steam <-> Steam only)
                     ; eos   = force real EOS passthrough (Steam <-> Epic crossplay)

  [patches]
  stability=1        ; co-op watchdog/presence/connect-retry patches (default on)
  loading=0          ; scheduler/join Sleep(0) patches (opt-in)
  loading_async=0    ; experimental overlapped-cfile read pool set 1A (opt-in, medium risk)
  diagnostics=0      ; reserved diagnostics flag (no hook consumer yet)

  [log]
  verbose=0          ; 1 = also write DEBUG lines to sr4_fix.log

  [ui]
  language=auto      ; auto | us | fr | de | it | es | pl | ru | jp | uk
  subtitles_en=0     ; 1 = English subtitles whatever language is selected (live)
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
     dinput8.dll        (fix 1.2.0, 2,250,752 bytes, SHA-256
                         C1CEAEC4D7091F55D1F1C5B7747B9C9BF119DD301863D6373EBD79ECFD02CCD7)
     sr4fix.ini         (auto-created on first launch; see above)
     sr4_display_fix.log / sr4_fix.log  (created/appended when the game starts)
3. Start the game through Steam (or through Epic on an Epic install). Open
   sr4_display_fix.log and check for:
     SR4 Alt+Tab display fix loader 1.2.0
     build check: OK (Saints Row IV Steam app 206420 build 10919019, sr_hv.exe 1.0.7.1 ...)
     ...
     patches applied: 9/9
     hotplug monitor thread: started
   Open sr4_fix.log and check for:
     ===== SR4 Alt+Tab + Online Fix loader 1.2.0 (pid ...) =====
     patches[stability]: enabled live 4/4
     loc: loc_get hook active at rva 0x4b5570 ... 295 Ukrainian tags, 17573 English subtitle entries
     online: backend=steam-shim (...)     (Steam launch, mode=auto/steam)
       or  online: backend=eos-passthrough (...)   (Epic launch or mode=eos)
     ui: luaL_loadbuffer detour active at rva 0xd04110 ..., 10 embedded Lua scripts
     ui: sr4fix_* bridge ready (31 functions, ...)
     unicode: text callback hook active at rva 0x63c0f40; full-Unicode overlay enabled
     loader init complete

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
- 1.2.0 is verified offline: clean /W4 build of 21 sources, 23/23 patch sites + hook
  targets verified by tools/verify_build.py, unit tests (test_core ALL OK, test_shim
  190/190, test_ui 185/185), Lua 5.1 mock UI suite (44/44 scenarios, 1136 checks),
  build_loc.py --check (295 UA tags, 46 raw texts, 45 Lua pairs, 0 problems).
- Local single-account launch checks (Windows 11, installed Steam copy): fresh launch
  with no sr4fix.ini auto-created the 1019-byte template (mode=auto, language=auto,
  subtitles_en=0, skip_boot=0); Options -> SR4 FIX showed AUTO (GAME) / OFF / OFF;
  skip_boot=1 opened the main menu in ~9 s; language=ru/de/pl/jp loaded the native
  official menus; language=uk rendered the Ukrainian UI through the overlay and width
  hook; toggling the language live in the screen saved to sr4fix.ini; F1 opened the
  localized reset confirmation and restored the byte-identical default file;
  subtitles_en=1 set the subtitles flag live and toggling off restored it; mixed
  Unicode friend lists (Cyrillic, CJK, accented Latin) render, friend search/filters/
  hints/colours and invite-list spacing were verified in the 1.1.3 iteration.
- Live two-account co-op testing (Steam<->Steam, Epic<->Epic, Steam mode=eos <->
  Epic crossplay, overlays Shift+Tab / Shift+F3, invites/joins, Cyrillic names,
  mission loading and disconnect behaviour, real cutscene English subtitles) is still
  required with two accounts. If something misbehaves, set verbose=1 (in sr4fix.ini
  or in-game via SR4 VERBOSE LOG) and attach sr4_fix.log to the issue.
- The online mode is chosen once at DLL load and takes effect after a restart; it
  can be changed in-game via the SR4 MODE row or in sr4fix.ini. The Network menu
  shows separate Steam and Epic entries; crossplay requires the Steam player to
  select mode=eos.
- Official language entries load at the next launch; Ukrainian switches live. The
  custom SR4 Fix screens are in English or Ukrainian.
- DLC is untouched; DLC missions require the DLC content on the hosting player's
  install.
- In Fullscreen mode the resolution in display.ini must match the monitor resolution
  (for example 1920x1080); otherwise the borderless window does not cover the whole
  screen. Use Windowed for other resolutions.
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

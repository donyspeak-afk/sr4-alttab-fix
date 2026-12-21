# Steam Guide — готовый текст

Steam Community → Saints Row IV → **Guides** → **Create your own** (або `Create Guide` у блоці «Your Guides»).

**Поля при створенні:**
- **Title:** `SR4 Alt+Tab + Monitor Hot-Plug + Online Fix (Borderless Fullscreen)`
- **Description (short):** `Flicker-free Alt+Tab, borderless fullscreen, monitor selection and hot-plug fallback, plus a Steam-native online backend with Epic/EOS passthrough for Saints Row IV: Re-Elected (Steam PC, build 10919019).`
- **Category:** `Modding or Configuration`
- **Language:** English (рекомендовано для Steam-спільноти; можна створити й окремий український гайд)
- **Visibility:** Public (після публікації можна редагувати)

Скопіюйте текст нижче в тіло гайда. Якщо редактор Steam показує BBCode-теги як звичайний текст, скористайтеся кнопками форматування або видаліть теги, залишивши заголовки/списки. Зображення додайте через кнопку **Add Image** з папки `SR4_Nexus_Media` (`gallery_1_alttab.png`, `gallery_2_hotplug.png`, `gallery_3_buildlock.png`, `gallery_4_screenshot.png`); одне з них Steam використає як обкладинку. У тексті нижче замініть `<NEXUS_LINK>` на посилання на опубліковану сторінку Nexus Mods.

---

```bbcode
[b]SR4 Alt+Tab + Monitor Hot-Plug + Online Fix[/b]
Version 1.1.1 — borderless fullscreen, flicker-free Alt+Tab, monitor selection and hot-plug fallback, plus a Steam-native online backend with Epic/EOS passthrough for Saints Row IV: Re-Elected.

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

[b]Online fix (new in 1.1.0, invite/overlay/Unicode/config refinements in 1.1.1)[/b]
[list]
[*][b]Steam-native co-op backend[/b] (mode=auto on Steam launches, or mode=steam) — all 92 EOSSDK-Win64-Shipping.dll imports of sr_hv.exe are answered in memory by an EOS-compatible layer built on Steamworks: Steam lobbies (create/update/search/join/leave, invites), Steam friends and rich presence, and Steam Datagram Relay P2P (ISteamNetworkingSockets v012). EOSSDK-Win64-Shipping.dll stays installed and untouched on disk; nothing is deleted, renamed or replaced.
[*][b]Epic/EOS passthrough preserved[/b] (Epic launches, or mode=eos) — the EOS import table is left untouched and the original Re-Elected EOS online works as before: Epic friends, Epic invites, EOS lobbies and P2P, and the Epic overlay (Shift+F3).
[*][b]Crossplay Steam ↔ Epic[/b] — EOS is the common transport. An Epic player keeps the defaults. A Steam player who wants to play with Epic players sets [online] mode=eos in sr4fix.ini and restarts; mode=steam is Steam ↔ Steam only. The mode is chosen once at game start.
[*][b]Mode-aware Network menu[/b] — a Steam entry and an Epic entry sit next to the untouched System Link entry, with mode-aware notices and tooltips. The common Join friend screen shows friends from both channels when both are usable (rows are labelled " (Steam)" / " (Epic)" only when both are present). Steam invites/joins use Steam rich presence ("connect") and the Steam friends list; Epic invites/joins use the original EOS paths. The UI changes are made in memory (embedded patched Lua interface scripts) — no game files are changed.
[*][b]Separate Steam and Epic invite entries (1.1.1)[/b] — in the in-game co-op options (co-op not started) there are two invite rows: [b]INVITE STEAM FRIENDS[/b] (Steam-only friend list, never Epic friends) and [b]INVITE EPIC FRIENDS[/b] (Epic-only native friend list, never Steam friends). Both are disabled while the game is not joinable; the Epic row is hidden in mode=steam. The lobby "Invite Friends" sub-view still merges both channels (for inviting either) with " (Epic)" / " (Steam)" suffixes.
[*][b]Overlays[/b] — Steam overlay Shift+Tab works on Steam launches; the Epic overlay Shift+F3 is provided by the real EOS SDK in passthrough mode (mode=eos or Epic launch). On a Steam launch with mode=eos both overlays coexist. Opening an invite list automatically opens the matching friends overlay: EOS_UI_ShowFriends (Epic overlay) for the Epic invite list, ISteamFriends::ActivateGameOverlay("friends") (Steam overlay) for the Steam invite list; the lobby invite view opens the overlay of the active channel.
[*][b]Unicode / Cyrillic friend names (1.1.1)[/b] — friend names and channel suffixes are re-encoded as VINT compact-wide UTF-16 strings (sr4fix_label), repairing UTF-8 and double-encoded EOS names under the game's "C" locale. Suffixes use parentheses, not square brackets (brackets are VINT token markup and showed as "[unrecognized: 'Steam']").
[*][b]In-game sr4fix.ini settings (1.1.1)[/b] — six toggle rows on the PC co-op options screen edit the config in-game: SR4 MODE (RESTART) [auto/steam/eos], SR4 STABILITY PATCHES (RESTART), SR4 LOADING PATCHES (RESTART), SR4 ASYNC LOADING (RESTART), SR4 DIAGNOSTICS (RESTART) [OFF/ON] and SR4 VERBOSE LOG (LIVE) [OFF/ON]. Changes are saved to sr4fix.ini immediately (comments and unknown lines preserved); verbose applies live, the rest after a restart.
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
[*]On first launch [b]sr4fix.ini[/b] is created automatically next to sr_hv.exe with the default settings (no manual file creation needed); edit it by hand or change the settings in-game (see Configuration below).
[/list]

The archive contains:
[list]
[*][b]dinput8.dll[/b] — the fix (version 1.1.1, 502,784 bytes, SHA-256 0BDA445ACC555FE9223BC21BDF9C7606AA2DAF8576444D090479867733D4F8D4)
[*][b]README.txt[/b] — installation, verification and uninstall notes
[*][b]SUPPORTED_BUILD.txt[/b] — exact supported build identity and hashes
[*][b]remove-fix.bat[/b] — optional uninstaller (drag the game folder onto it; no need to copy it into the game folder)
[/list]

[line]

[h2]CONFIGURATION — sr4fix.ini (auto-created, editable in-game)[/h2]

sr4fix.ini lives next to sr_hv.exe. If it is missing at launch, the loader creates it automatically with the commented defaults below (an existing file is never overwritten at startup). Missing keys use the defaults; unknown keys and comments are preserved when settings are saved.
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
[/code]
On PC the same settings can be changed in-game: pause menu -> Co-op options (and the main-menu co-op options) shows the SR4 MODE (RESTART), SR4 STABILITY PATCHES (RESTART), SR4 LOADING PATCHES (RESTART), SR4 ASYNC LOADING (RESTART), SR4 DIAGNOSTICS (RESTART) and SR4 VERBOSE LOG (LIVE) toggle rows; toggling saves sr4fix.ini immediately. The online mode is selected once at game start and takes effect after a restart; an inactive channel in the Network menu shows a notice with instructions.

[line]

[h2]HOW TO CHECK THAT IT WORKS[/h2]

After launching the game, open [b]sr4_display_fix.log[/b] in the game folder. On the supported build it should start with:
[code]
dpi: pmv2_call=0 fallback_call=1
SR4 Alt+Tab display fix loader 1.1.1
build check: OK (Saints Row IV Steam app 206420 build 10919019, sr_hv.exe 1.0.7.1 (28,780,032 B, PE 2023-04-03))
sr_hv.exe sha256=3528a583c78fc6586ef121c15d7a0136b80c1a8c18f7003b68abaa0f1e3df20b size=28780032
...
patches applied: 9/9
hotplug monitor thread: started
[/code]

The new features are logged to a separate [b]sr4_fix.log[/b] in the same folder. On a default Steam launch it contains:
[code]
===== SR4 Alt+Tab + Online Fix loader 1.1.1 (pid ...) =====
config: file_loaded=1 created=0 mode=auto stability=1 loading=0 loading_async=0 diagnostics=0 verbose=0
display patches: all applied (hotplug thread started)
patches[stability]: 4/4 applied
patches[loading]: disabled by config
patches[loading_async]: disabled by config
online: backend=steam-shim (...)
online: Steam-native shim active (Steam lobbies + Steam P2P); Epic cross-play requires mode=eos
ui: luaL_loadbuffer detour active at rva 0xd04110 (5-byte rel32 jmp), 8 embedded Lua scripts
ui: game_is_pc_epicstore patched to false (STEAM mode; byte at rva 0x4f083f)
ui: sr4fix_* bridge ready (12 functions, registered raw into globals per patched-script load)
loader init complete
[/code]
On an Epic launch or with mode=eos the online lines read [i]online: backend=eos-passthrough (...)[/i], [i]online: real EOS passthrough (EOS IAT untouched)[/i] and [i]ui: game_is_pc_epicstore left unchanged (EOS passthrough mode)[/i].

If you see [b]build check: UNSUPPORTED game build[/b], the game was updated or is a different version — the mod is inactive (sr4_fix.log logs "build lock failed: extra patches and online hooks disabled; game runs unmodified") and the game runs normally. If a display patch fails on the supported build, sr4_display_fix.log shows "patches applied: X/9" and the hot-plug thread stays off; extra patch groups are all-or-nothing per group. After disconnecting/reconnecting a monitor, lines starting with [b]hotplug:[/b] are added to sr4_display_fix.log.

[line]

[h2]NOTES AND LIMITATIONS[/h2]

[list]
[*][b]Online modes are per launch.[/b] The Steam-native backend and real EOS cannot run at the same time in one process: mode=auto on a Steam launch (or mode=steam) uses the Steam-native backend, an Epic launch or mode=eos uses real EOS. Crossplay Steam ↔ Epic requires the Steam player to set mode=eos. A Steam-native player cannot see or join an Epic/EOS-mode player (expected, not a bug).
[*][b]Live verification status.[/b] Version 1.1.1 is verified offline (clean /W4 build, 19/19 patch sites verified, unit tests, Lua 5.1 mock UI scenarios 25/25, patch simulations) plus local single-account launch checks: auto-created sr4fix.ini, in-game setting rows saving to the file, mode=eos Epic invite screen opening the EOS Social overlay (EOS_UI_ShowFriends result=0) with an Epic-only list, and Steam invite screen opening the Steam friends overlay with a Steam-only list. Real two-account co-op testing (Steam ↔ Steam, Epic ↔ Epic, Steam mode=eos ↔ Epic, overlays Shift+Tab / Shift+F3, invites/joins, Cyrillic names, mission loading and disconnect behaviour) is still required with two accounts. If something misbehaves, set verbose=1 (in sr4fix.ini or in-game via SR4 VERBOSE LOG) and attach sr4_fix.log.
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

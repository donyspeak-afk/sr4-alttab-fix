# SR4 Alt+Tab + Monitor Hot-Plug + Online Fix

A small proxy `dinput8.dll` for **Saints Row IV: Re-Elected** (Steam PC, x64 `sr_hv.exe`) that

- turns the game's `Fullscreen=true` mode into a borderless fullscreen window, makes **Alt+Tab** instant and flicker-free, places the window on the selected monitor, and handles **monitor hot-plug** at runtime (the 1.0.x Alt+Tab / hot-plug fix, unchanged); and
- adds a **Steam-native online backend** for co-op (Steam friends, lobbies, invites and Steam P2P — the pre-Re-Elected Steam behaviour) while keeping the original **Epic/EOS online stack** intact for Epic players and Steam ↔ Epic crossplay, with a mode-aware Network menu and separate Steam/Epic friend entries.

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

### Online fix (new in 1.1.0, invite/overlay/Unicode/config refinements in 1.1.1)

- **Steam-native co-op backend** (`mode=auto` on Steam launches, or `mode=steam`): the loader intercepts all 92 `EOSSDK-Win64-Shipping.dll` imports of `sr_hv.exe` in memory and answers them with an EOS-compatible layer built on Steamworks — Steam lobbies (create/update/search/join/leave, invites, session attributes), Steam friends and rich presence, and Steam Datagram Relay P2P (`ISteamNetworkingSockets` v012). The game's login, lobbies, invites, friend lists and P2P then run over Steam as in pre-Re-Elected versions. `EOSSDK-Win64-Shipping.dll` remains installed and loaded; nothing is deleted, renamed or replaced on disk.
- **Epic/EOS passthrough** (Epic launches, or `mode=eos`): the EOS import table is left untouched, so the original Re-Elected EOS online works as before — Epic friends, Epic invites, EOS lobbies and P2P, and the Epic overlay (Shift+F3).
- **Crossplay Steam ↔ Epic**: EOS is the common transport. An Epic player keeps the default setup. A Steam player who wants to play with Epic players sets `mode=eos` in `sr4fix.ini` and restarts; the game then runs on the real EOS stack while still launched from Steam (and the Steam friend list rows remain available). `mode=steam` is Steam ↔ Steam only — the loader logs `online: Steam-native shim active ...; Epic cross-play requires mode=eos` at startup.
- **Mode-aware Network menu**: in the co-op/Network menu a Steam entry and an Epic entry sit next to the untouched System Link entry, with mode-aware notices and tooltips. The common **Join** friend screen lists friends from both channels when both are usable (Steam friends via the native bridge + Epic/EOS friends via the game's native responder), labelling rows `(Steam)` / `(Epic)` only when both are present. Invites and joins route per channel: Steam invites go through `ISteamFriends::InviteUserToGame` with `-connect-lobby=0<PUID>` and Steam joins read the friend's `connect` rich presence and trigger the game's own pending-join path; Epic invites/joins use the original native EOS paths.
- **Separate Steam and Epic invite entries (1.1.1)**: the pause-menu co-op options screen (in-game, co-op not started) now has explicit **Invite Steam Friends** and **Invite Epic Friends** rows instead of one mixed invite button. The Epic row opens an Epic-only friend list (native EOS friends, never Steam friends) and the Steam row opens a Steam-only friend list (never Epic friends); the Steam row is shown only when Steam is usable (Steam mode, or Steam available in `mode=eos`), and the Epic row is hidden in `mode=steam`. Both rows are disabled while the game is not joinable. The lobby "Invite Friends" sub-view still merges both channels (for inviting either) with `(Epic)` / `(Steam)` suffixes.
- **Overlays open with the invite screen (1.1.1)**: opening the Epic invite list automatically calls `EOS_UI_ShowFriends` (Epic overlay, Shift+F3) and opening the Steam invite list automatically calls `ISteamFriends::ActivateGameOverlay("friends")` (Steam overlay, Shift+Tab); the lobby invite sub-view opens the overlay of the active channel. The Shift+Tab / Shift+F3 hotkeys keep working as before.
- **Unicode/Cyrillic friend names (1.1.1)**: friend names in the invite/join/lobby lists and `(Steam)` / `(Epic)` suffixes are re-encoded as VINT compact-wide UTF-16 strings (`sr4fix_label`), repairing UTF-8 and double-encoded EOS names under the game's `"C"` locale, so Cyrillic and other non-Latin nicknames display correctly. Channel suffixes use plain parentheses instead of `[...]` markup (brackets are parsed as VINT tokens and rendered as `[unrecognized: ...]`).
- **Stability patches, on by default** (`[patches] stability=1`): partner watchdog timeouts 20 s → 120 s (two sites), presence/joinability refresh 3000 → 1000 ms, Connect_Login retry 20000 → 10000 ms.
- **Optional loading patches, off by default**: `loading=1` enables three scheduler/join/thread `Sleep(1/2)` → `Sleep(0)` patches; `loading_async=1` enables the experimental overlapped-cfile read-pool set (medium risk, all three or none). Enable only for A/B testing.
- **DLC untouched**: no DLC file, table, save or entitlement is modified; no DLC ownership check is added or bypassed. The mod works for every owner of this game build, and playing DLC content still requires the DLC to be present in the hosting player's install.

## Download and installation

1. Download `SR4_AltTab_Fix.zip` from the [Releases](../../releases/latest) page (or build it yourself, see below).
2. Close the game completely.
3. Copy `dinput8.dll` from the archive into the game folder — the folder that contains `sr_hv.exe` (Steam: Library → right-click *Saints Row IV* → Manage → Browse local files).
4. Start the game through Steam (or through Epic if you play on Epic; the Epic install uses the same `sr_hv.exe` build and `EOSSDK-Win64-Shipping.dll`).
5. Optional: on first launch the loader creates `<game folder>\sr4fix.ini` with the default settings; edit it by hand or change the settings in-game (pause menu → Co-op options → `SR4 ...` rows; see below).

The archive contains:

| File | Purpose |
|---|---|
| `dinput8.dll` | The loader/fix (x64), 502,784 bytes, SHA-256 `0BDA445ACC555FE9223BC21BDF9C7606AA2DAF8576444D090479867733D4F8D4` |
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
```

**Changing settings in-game:** on PC the pause-menu co-op options screen (main-menu co-op options, in-game single-player co-op options, and host/client co-op menus) includes six extra toggle rows at the bottom: `SR4 MODE (RESTART)` (`auto` / `steam` / `eos`), `SR4 STABILITY PATCHES (RESTART)`, `SR4 LOADING PATCHES (RESTART)`, `SR4 ASYNC LOADING (RESTART)`, `SR4 DIAGNOSTICS (RESTART)` (`OFF` / `ON`) and `SR4 VERBOSE LOG (LIVE)` (`OFF` / `ON`). Changing a row saves `sr4fix.ini` immediately (comments and unknown lines are kept; a warning dialog appears only if the file cannot be saved). `verbose` takes effect immediately; `mode` and the `[patches]` switches take effect after a game restart. The backend is selected once at DLL load, so the mode cannot be switched without restarting.

**Choosing a channel in-game:** the co-op/Network menu shows separate Steam and Epic entries (plus the original System Link row). `mode=auto` on a Steam launch uses the Steam-native backend; to join or host with Epic players from Steam, set `mode=eos` (in-game via `SR4 MODE` or in the file) and restart. In the in-game co-op options (co-op not started) there are two invite rows: **Invite Steam Friends** (Steam-only friend list + Steam overlay) and **Invite Epic Friends** (Epic-only friend list + Epic overlay).

### Verify that it works

After launching the game, open `<game folder>\sr4_display_fix.log` and `<game folder>\sr4_fix.log`.

`sr4_display_fix.log` (display fix + hotplug; unchanged format):

```text
dpi: pmv2_call=0 fallback_call=1
SR4 Alt+Tab display fix loader 1.1.1
build check: OK (Saints Row IV Steam app 206420 build 10919019, sr_hv.exe 1.0.7.1 (28,780,032 B, PE 2023-04-03))
sr_hv.exe sha256=3528a583c78fc6586ef121c15d7a0136b80c1a8c18f7003b68abaa0f1e3df20b size=28780032
...
patches applied: 9/9
hotplug monitor thread: started
```

`sr4_fix.log` (config, online backend, patch groups, UI layer); lines are prefixed with `[HH:MM:SS.mmm][pid:tid][INF]`:

```text
===== SR4 Alt+Tab + Online Fix loader 1.1.1 (pid ...) =====
config: file_loaded=1 created=0 mode=auto stability=1 loading=0 loading_async=0 diagnostics=0 verbose=0
display patches: all applied (hotplug thread started)
patches[stability]: 4/4 applied
patches[loading]: disabled by config
patches[loading_async]: disabled by config
online: backend=steam-shim (...)            # or: online: backend=eos-passthrough (...)
online: detection: SteamClientLaunch=... SteamGameId=206420 ...
online: Steam-native shim active (Steam lobbies + Steam P2P); Epic cross-play requires mode=eos
ui: luaL_loadbuffer detour active at rva 0xd04110 (5-byte rel32 jmp), 8 embedded Lua scripts
ui: game_is_pc_epicstore patched to false (STEAM mode; byte at rva 0x4f083f)
ui: sr4fix_* bridge ready (12 functions, registered raw into globals per patched-script load)
loader init complete
```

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
- **Live verification status.** Version 1.1.1 has been verified offline only (compiles `/W4` clean, 19/19 patch sites verified, unit tests, Lua 5.1 mock UI scenarios 25/25, patch simulations) plus local single-account launch checks: auto-created `sr4fix.ini`, in-game setting rows saving to the file, `mode=eos` Epic invite screen opening the EOS Social overlay (`EOS_UI_ShowFriends` `result=0`) with an Epic-only list, and Steam invite screen opening the Steam friends overlay with a Steam-only list. Real two-account co-op testing (Steam↔Steam, Epic↔Epic, Steam `mode=eos` ↔ Epic, overlays Shift+Tab / Shift+F3, invites/joins, mission loading and disconnect behaviour) is performed by the author/user live after each build; if something misbehaves, set `verbose=1` and attach `sr4_fix.log` to the issue.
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
2. **Extra patch groups** — `stability` (default on: 2 watchdog timeout immediates 20 s → 120 s, presence timer 3000 → 1000 ms, connect retry 20000 → 10000 ms), `loading` (opt-in: 3 scheduler/join/thread sleeps → 0) and `loading_async` (opt-in set 1A: overlapped `cf_open` flag/mirror + force read-pool path). Each group is verify-all-then-write and all-or-nothing.
3. **Online backend selection** — once at DLL load from `sr4fix.ini [online] mode` plus launch markers (Steam environment variables `SteamClientLaunch`/`SteamGameId`/`SteamAppId`, `-epic*`/`-com.epicgames*` command-line markers, presence of `steam_api64.dll`). `mode=auto`: Steam launch → Steam-native shim; otherwise real EOS passthrough.
4. **Steam-native shim** (STEAM mode) — patches the main module's EOS IAT slots (RVAs `0x1400110`–`0x14003E8`) to dispatchers implementing the EOS surface on top of a lazily resolved Steamworks API (`steam_api64.dll` is already loaded by the game because `EOS_Initialize` returns success and the game proceeds to `SteamAPI_Init`): identity handles mapped to/from SteamID64, auth/connect/login, sessions/lobbies/search/invites, presence/friends/userinfo/external-account mapping, and P2P over `ISteamNetworkingSockets` v012 listen sockets with `SymmetricConnect` (P2P port 1) and a small reliability/channel framing. All 37 game EOS delegates are queued thread-safely and dispatched only from `EOS_Platform_Tick` on the game thread. On any IAT install failure the shim rolls back and logs a switch to passthrough.
5. **Lua UI layer** (both modes) — detours the in-memory `luaL_loadbuffer` wrapper, substitutes eight embedded patched interface scripts by chunkname basename (preserving the original chunkname so the engine's dynamic-globals tables stay intact) and registers twelve native `sr4fix_*` bridge functions raw into the Lua globals (bypassing the engine's `__newindex` metatable): Steam friends/join/invite helpers, Steam and Epic overlay triggers (`ISteamFriends::ActivateGameOverlay("friends")`, `EOS_UI_ShowFriends`), `sr4fix_cfg_get`/`sr4fix_cfg_set` for the in-game `sr4fix.ini` rows, and `sr4fix_label` (VINT compact-wide UTF-16 name/suffix encoder). In STEAM mode it also patches the immediate of `game_is_pc_epicstore` (`mov edx,1` → `mov edx,0` at `0x4F083F`) so the UI takes the Steam branches; in passthrough mode that function is left untouched. The bridge reads Steam friends (persona, state, `GetFriendGamePlayed`, `GetFriendRichPresence("connect")`), parses joinable EOS ProductUserIds through the main exe's EOS imports (shim wrappers in STEAM mode, real EOS exports in passthrough), sends Steam invites (`InviteUserToGame(friend, "-connect-lobby=0<localPUID>")`) and performs Steam-row joins by calling the game's pending-join helper `0x999AE0(0, hostPuid, flag)`.
6. **Logging** — `sr4_display_fix.log` keeps the original 1.0.x ring/append log; all new code writes `sr4_fix.log`.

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

- `dist\dinput8.dll` — loader (502,784 bytes, SHA-256 `0BDA445ACC555FE9223BC21BDF9C7606AA2DAF8576444D090479867733D4F8D4` with the current MSVC toolchain);
- `dist\SR4_AltTab_Fix.zip` — ready-to-install package (`dinput8.dll`, `README.txt`, `SUPPORTED_BUILD.txt`, `remove-fix.bat`), about 180 KB.

The script compiles every `src\*.c` (16 files, including the generated `src\sr4_ui_lua_data.c`) with `cl /nologo /utf-8 /O2 /MT /LD /D_CRT_SECURE_NO_WARNINGS /W4 ... /link /Brepro user32.lib dxgi.lib ole32.lib` in a temporary folder, removes intermediate `.obj/.lib/.exp` files, and packs the release zip. `/Brepro` makes the DLL reproducible for the same compiler toolchain (the exact hash may differ across MSVC versions; the byte-patch behaviour does not).

To regenerate the embedded patched Lua scripts after editing `tools\lua_ui\patch_lua.py`:

```powershell
python tools\lua_ui\patch_lua.py          # rewrites src\sr4_ui_lua_data.c/.h + tools\lua_ui\patched\*.lua
$env:PYTHONPATH='<path to lupa 2.9 with Lua 5.1>'; python tools\lua_ui\test_ui_mock.py
```

Offline tests (sources under `tests\`): `test_core` (config auto-create/save/validation, backend/IAT helpers), `test_shim` (EOS shim + Steam layer, 190 checks), `test_ui` (UI helper/matching/parse/label-encoder tests, 117 checks), Lua mock UI suite (25 scenarios, 400 checks). Build commands are plain `cl.exe` invocations like the one in the developer report.

### Verify a game executable

`tools/verify_build.py` (Python 3, standard library only) checks the supported build fingerprint and all 19 patch sites (9 display + 4 stability + 3 loading + 3 loading_async, plus no overlap with each other or the EOS IAT):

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
src/sr4_ui.c/.h               luaL_loadbuffer detour, sr4fix_* bridge (overlays/config/label), epicstore patch
src/sr4_ui_lua_data.c/.h      generated embedded patched Lua scripts
src/sr4_hooks.c/.h            inline-detour helper (available, unused in shipped features)
tests/test_core.c             offline unit tests: config/online/IAT helpers
tests/test_shim.c             offline unit tests: shim + Steam layer (190 checks)
tests/test_ui.c               offline unit tests: UI helpers + VINT label encoder (117 checks)
tools/lua_ui/patch_lua.py     exact-once Lua UI patcher + data generator
tools/lua_ui/mock_env.lua     Lua 5.1 mock game environment
tools/lua_ui/test_ui_mock.lua mock UI scenarios (25 scenarios, 400 checks)
tools/lua_ui/test_ui_mock.py  lupa 5.1 runner
tools/lua_ui/patched/*.lua    generated patched scripts (for review)
build.ps1                     MSVC x64 build + release zip packer
SUPPORTED_BUILD.txt           supported game build identity and hashes
release/README.txt            readme placed inside SR4_AltTab_Fix.zip as README.txt
remove-fix.bat                drag-and-drop uninstaller
tools/verify_build.py         checks sr_hv.exe fingerprint and all 19 patch signatures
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

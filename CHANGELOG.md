# Changelog

All notable changes to SR4 Alt+Tab + Monitor Hot-Plug Fix.

## [1.1.0] — 2026-12-21

### Added
- **Combined Steam-native + Epic/EOS online fix** in the same build-locked `dinput8.dll` (all 1.0.2 Alt+Tab / hot-plug behavior unchanged: 9 display patches + hotplug thread still active).
- **Steam-native online backend** (`[online] mode=auto` on Steam launches, or `mode=steam`): an EOS IAT interposer (`EOSSDK-Win64-Shipping.dll`, 92 imports) emulates the EOS API surface on top of Steamworks — Steam lobbies/search/join/invites, Steam friends and rich presence, Steam Datagram Relay P2P (`ISteamNetworkingSockets` v012) — restoring pre-Re-Elected-style Steam co-op. The real `EOSSDK-Win64-Shipping.dll` stays installed and loaded; nothing is deleted or replaced on disk.
- **Epic/EOS passthrough preserved** (Epic launches and `[online] mode=eos`): the EOS IAT is untouched and the original real EOS stack (Epic friends, invites, EOS lobbies, EOS P2P, Epic overlay Shift+F3) works as before.
- **Crossplay Steam ↔ Epic**: EOS is the common transport. A Steam player who wants to play with Epic players sets `[online] mode=eos` in `sr4fix.ini` (Steam launch + real EOS); `mode=steam` is Steam ↔ Steam only (logged at startup).
- **Mode-aware Network menu UI** (runtime Lua source substitution at `luaL_loadbuffer`; no game files changed; 8 interface scripts): separate Steam and Epic entries next to System Link, native `sr4fix_*` bridge, merged friend list (Epic rows from the native EOS responder + Steam rows from Steam friends, labelled `[Epic]` / `[Steam]` when both channels are present), Steam invite/join through Steam rich presence `connect = -connect-lobby=0<PUID>`, invite dialogs, deferred join completion, mode-aware notices/tooltips.
- **Overlays**: Steam overlay Shift+Tab (real Steam overlay; in `mode=steam` the UI takes the Steam branches), Epic overlay Shift+F3 (real EOS SDK CEF renderer in passthrough); on Steam launches with `mode=eos` both overlays coexist.
- **Config file `<game>\sr4fix.ini`**: `[online] mode=auto|steam|eos`; `[patches] stability=1` (default on), `loading=0`, `loading_async=0`, `diagnostics=0`; `[log] verbose=0`. Missing file or keys use safe defaults.
- **Stability patch group (default on)**: `watchdog_a_timeout_120s`, `watchdog_b_timeout_120s` (partner watchdog 20 s → 120 s), `presence_timer_1000ms` (presence/joinability refresh 3000 → 1000 ms), `connect_retry_10000ms` (Connect_Login retry 20000 → 10000 ms).
- **Opt-in loading patch groups (default off)**: `loading` (3 scheduler/join/thread `Sleep` → `Sleep(0)` patches) and `loading_async` (experimental set 1A: overlapped `cf_open` flag + mirror + force read-pool path; medium risk, all three or none).
- **Separate log `<game>\sr4_fix.log`** for config, online backend selection, patch groups, shim and UI events (append-only, per-line flushed); `sr4_display_fix.log` is unchanged.
- New offline test harnesses: `tests/test_shim.c` (190 checks), `tests/test_ui.c` (95 checks), `tools/lua_ui/test_ui_mock.py` (Lua 5.1 mock UI harness, 21 scenarios / 282 checks), `tools/lua_ui/patch_lua.py` (exact-once Lua patcher + embedded-data generator), `tools/verify_build.py` now verifies all 19 patch sites.

### Changed
- Loader version 1.1.0; `dist\dinput8.dll` is now 467,456 bytes (SHA-256 `972F33AE4E5A8210E912C953EC512695DFEB4FBA43A4A17B1C6B91AA317F8AB6` with the current MSVC toolchain), package `dist\SR4_AltTab_Fix.zip` is about 180 KB (the archive's exact size and SHA-256 depend on the line endings of the packaged text files; the DLL hash above is stable for a given MSVC toolchain).
- DLC untouched: no DLC file, table, save or entitlement is modified and no DLC ownership check is added or bypassed; DLC missions still require the hosting player's install to contain the DLC content.

### Fixed (follow-up static review)
- **Lobby "Invite Friends" on Steam rows**: pressing A on a Steam friend row in `game_lobby` did nothing because Steam rows carry no `on_select` and `game_lobby_button_a` only called `on_select`; `game_lobby_button_a` is now patched to route Steam rows (`channel == "steam"`) to `game_lobby_invite_friend()` (lobby invite flow works in both Steam-only and merged Epic+Steam lists; the pause-menu invite/join list was already dispatching by channel).
- **EOS callback ABI**: `EOS_Auth_Logout` and `EOS_Connect_UnlinkAccount` callbacks now push the full 0x18-byte SDK layouts (`ResultCode@0`, `ClientData@8`, `LocalUserId@0x10` = local EpicAccountId / ProductUserId); `EOS_Auth_DeletePersistentAuth` (0x10) and `EOS_Connect_LinkAccount` (0x18, PUID@0x10) were already correct. The callback ring now zeroes the unused tail of every queued callback so a handler can never read stale bytes from an earlier callback in the same ring slot.
- **EOS shutdown / platform lifecycle**: `EOS_Shutdown` now tears down sessions, social and P2P state (not only `Platform_Release`); teardown clears the `AuthExp` notification registration, cached session-details handles, session-modification/submit state, session notification registrations and UI-event sequence. The Steam layer teardown now resets all per-instance state (pending ops, list owner, cached ids/interfaces, state → `SR4_STEAM_UNINIT`), unregisters Steam callbacks when the pipe is still valid, and a new `sr4_steam_on_platform_create()` called from `EOS_Platform_Create` clears the one-way teardown latch. This fixes a "zombie READY" state where a platform created after `EOS_Shutdown`/`Platform_Release` could complete queued auth/connect operations with `rc = 0` against dead Steam state.
- **UI bridge played-game check**: the friend "playing" filter now asks `ISteamUtils::GetAppID()` (optional export, 206420 retail AppID as fallback) instead of using a hardcoded AppID constant, matching the Steam layer.

### Verification status
- Offline (2026-12-21): all unit tests (`test_core`, `test_shim` 190/190, `test_ui` 95/95), the Lua mock UI suite (21/21 scenarios, 282 checks), patch simulations (`sim_extra_patches.py`, `07_manifest_sim.py`), `build.ps1` and `tools/verify_build.py` (19/19 patch sites) pass; the loader remains build-locked to `sr_hv.exe` 10919019 (`3528A583...F20B`).
- Live two-account co-op testing (Steam↔Steam, Epic↔Epic, Steam `mode=eos` ↔ Epic crossplay, overlays, mission loading/disconnects) has **not** been performed in this environment and remains required before relying on the online modes.

## [1.0.2] — 2026-12-20

### Added
- SHA-256 build lock: the loader hashes `sr_hv.exe` before patching and only runs on the exact supported build (Steam app 206420, buildid 10919019, `sr_hv.exe` 1.0.7.1, SHA-256 `3528A583C78FC6586EF121C15D7A0136B80C1A8C18F7003B68ABAA0F1E3DF20B`).
- On any other build it logs `build check: UNSUPPORTED game build ...` and disables all patches and the hot-plug thread; the game runs unmodified. Verified with a deliberately mismatched test DLL.
- The hot-plug thread is also disabled if fewer than 9/9 patches apply.
- `SUPPORTED_BUILD.txt` with exact build identity, depot manifests, loader hashes and test notes.
- Reproducible build (`/Brepro`), `tools/verify_build.py` build/patch verifier, development report and update guide.
- Release package now includes `SUPPORTED_BUILD.txt`.

## [1.0.1] — 2026-12-20

### Added
- Monitor selection placement: the borderless window is moved to the monitor selected by `DisplayIndex` / `Options → Display → MONITOR`.
- Runtime monitor hot-plug detection thread (DXGI output polling every 350 ms, 2-sample debounce).
- Automatic fallback to the primary monitor with a supported mode when the active monitor disappears; updates `DisplayIndex`, `ResolutionWidth`, `ResolutionHeight`, `RefreshRate` in `display.ini`.
- Live rebuild of the game's display/mode tables so the Display menu reflects connected monitors; `MONITOR` row disappears with one monitor and returns when a second monitor is reconnected.
- Window placement enforcement each poll while fullscreen (fixes initial placement on the secondary monitor and Windows moving the window during topology changes).

## [1.0.0] — 2026-12-20

### Added
- Initial `dinput8.dll` proxy with nine in-memory patches: borderless fullscreen, no topmost window, no minimize/windowed switch on focus loss, no startup windowed fallback.
- Alt+Tab without flicker; Alt+Enter still toggles borderless fullscreen ↔ bordered windowed.
- `sr4_display_fix.log` diagnostics; no game files modified.

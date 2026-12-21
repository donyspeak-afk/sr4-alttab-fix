# Changelog

All notable changes to SR4 Alt+Tab + Monitor Hot-Plug Fix.

## [1.1.1] — 2026-12-21

### Added
- **In-game `sr4fix.ini` settings**: the PC pause-menu co-op options screen now has six extra rows on every co-op options page (main-menu co-op options, in-game single-player co-op options, and host/client co-op menus): `SR4 MODE (RESTART)` (`auto` / `steam` / `eos`), `SR4 STABILITY PATCHES (RESTART)`, `SR4 LOADING PATCHES (RESTART)`, `SR4 ASYNC LOADING (RESTART)`, `SR4 DIAGNOSTICS (RESTART)` (`OFF` / `ON`) and `SR4 VERBOSE LOG (LIVE)` (`OFF` / `ON`). Toggling a row calls the new `sr4fix_cfg_set` bridge function, which rewrites `sr4fix.ini` immediately in place (comments and unknown keys/lines preserved, missing keys appended, duplicates dropped, atomic temp-file replace); `verbose` takes effect live, the other keys after a restart. A warning dialog is shown only when saving fails. The new rows are exempt from the host-only toggle guard so clients can change their own config.
- **Automatic `sr4fix.ini` creation**: when the file is missing at launch, the loader writes a commented default template (`mode=auto`, `stability=1`, `loading=0`, `loading_async=0`, `diagnostics=0`, `verbose=0`) via `CreateFileW(CREATE_NEW)`; an existing file is never overwritten at startup. The startup log line now includes `created=0|1`.
- **Separate Steam and Epic invite entries**: in the in-game co-op options (co-op not started) the single invite row on PC is replaced by `INVITE STEAM FRIENDS` (Steam-only friend list, no channel suffix) and `INVITE EPIC FRIENDS` (Epic-only native friend list, never Steam rows). The Steam row is shown when Steam is usable (Steam mode, or `mode=eos` with Steam available); the Epic row is hidden in Steam mode; both are disabled while `game_is_joinable()` is false. The Epic invite path keeps the original network/service/sign-in checks (the EOS service check applies only to the Epic channel), the Steam channel does not require the EOS service.
- **Invite-screen headers and overlays**: the invite list header reads `INVITE STEAM FRIENDS` / `INVITE EPIC FRIENDS`. Opening an invite list now automatically opens the matching friends overlay once — `EOS_UI_ShowFriends` (Epic overlay, Shift+F3, handle `*(base+0x67E5F88)`, local Epic account `*(base+0x63CB6B8)`, API version 1, passthrough mode only) for Epic invites, and `ISteamFriends::ActivateGameOverlay("friends")` (Steam overlay, Shift+Tab, optional export, works in both modes when Steam is initialized) for Steam invites. The lobby invite sub-view (`game_lobby_show_invite`) opens the overlay of the active online channel (Steam mode or Steam coop channel + Steam available → Steam; otherwise Epic). The common Join list and the System Link list never open an overlay.
- **Unicode / Cyrillic friend names**: new `sr4fix_label(name[, suffix])` bridge function encodes a name plus optional ASCII suffix as a VINT compact-wide UTF-16 blob (`0x81` + 3 bytes per UTF-16 code unit + `0x80 0x00` terminator) instead of relying on raw bytes under the game's `"C"` locale. It decodes existing wide blobs, repairs UTF-8-in-wide mojibake up to two passes (including 4-byte sequences → surrogate pairs), falls back to Latin-1 widening, truncates safely to 300 wide chars and never emits interior NUL bytes. All invite/join/lobby list labels and channel suffixes go through it; merged-list suffixes are now ` (Steam)` / ` (Epic)` instead of `[Steam]` / `[Epic]` (square brackets are VINT token markup and rendered as `[unrecognized: 'Steam']`).

### Changed
- The `sr4fix_*` bridge now registers 12 functions (added `sr4fix_open_steam_overlay`, `sr4fix_open_epic_overlay`, `sr4fix_cfg_get`, `sr4fix_cfg_set`, `sr4fix_label`).
- Loader version 1.1.1; `dist\dinput8.dll` is 502,784 bytes (SHA-256 `0BDA445ACC555FE9223BC21BDF9C7606AA2DAF8576444D090479867733D4F8D4` with the current MSVC toolchain). All game-specific behaviour (build lock, 9 display patches, 19 patch sites, EOS shim and Steam layer) is unchanged from 1.1.0.
- Raw `invite_tag` values stay untouched for dialog bodies; only displayed labels are re-encoded.

### Verification status
- Offline (2026-12-21): `/W4` clean build of all 16 `src\*.c`; `test_core` ALL OK (auto-create, template, create-only-once, get/set/validation, in-place save preserving comments and unknown keys, aliases), `test_shim` 190 ok / 0 failed, `test_ui` 117 ok / 0 failed (adds 11 label-encoder cases), Lua 5.1 mock UI suite 25/25 scenarios / 400 checks (new: channel-separated invite lists, invite rows split on all mode/availability/joinability combinations, Epic service check, in-game config rows/toggles/save failure/guards, lobby invite overlay channel/fallback, suffix changes), `tools/verify_build.py` 19/19 patch sites verified (`loader 1.1.1`).
- Local single-account launch checks (2026-12-21, Windows 11, installed Steam copy, `mode=auto` and `mode=eos`): a launch with no `sr4fix.ini` auto-created the 636-byte default template (`config: created default sr4fix.ini (636 bytes)`, `file_loaded=1 created=1`); the six `SR4 ...` setting rows and `INVITE STEAM FRIENDS` / `INVITE EPIC FRIENDS` rows rendered in the in-game Co-op options; toggling `SR4 VERBOSE LOG (LIVE)` wrote `verbose=1` and selecting `SR4 MODE` = `eos` wrote `mode=eos` in place (`config: set ... changed=1 saved=1`, comments preserved); the next launch loaded `mode=eos` (`created=0`, `online: backend=eos-passthrough`, 12-function bridge, 8 patched Lua scripts); `INVITE EPIC FRIENDS` listed only Epic friends under the `INVITE EPIC FRIENDS` header and logged `ui: EOS_UI_ShowFriends requested (Epic overlay)` / `completed (result=0)` while the EOS Social overlay opened on screen; `INVITE STEAM FRIENDS` listed only Steam friends under the `INVITE STEAM FRIENDS` header and logged `ui: Steam overlay friends dialog requested` while the Steam friends overlay opened on screen; a non-ASCII Epic name (`é__`) rendered correctly through the VINT label encoder.
- Real two-account co-op testing (Steam↔Steam, Epic↔Epic, Steam `mode=eos` ↔ Epic, actual invite delivery/accept and join, Cyrillic names on a live friend account, mission loading) remains live-only.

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

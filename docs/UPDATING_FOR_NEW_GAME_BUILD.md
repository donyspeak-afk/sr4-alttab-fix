# Updating the Fix for a New Game Build

The loader is locked to one exact `sr_hv.exe`. After a Steam update that replaces the executable, the existing DLL is **safe but inactive**: it logs `build check: UNSUPPORTED game build ...`, applies no patches, starts no hot-plug thread, and the game runs normally. This guide explains how to port the fix to the new executable and publish an updated release.

Read [`REPORT.md`](REPORT.md) first for the full explanation of the game's display, windowing and hot-plug code. Sections 1–8 below cover the display fix (1.0.x). Since 1.1.0 the loader also applies 10 extra `.text` patches in three config-gated groups, interposes the 92 EOS imports in Steam mode and detours one Lua C function — see §9 for the additional offsets that must be re-verified on a new build.

## 0. Quick checklist

1. Confirm which file changed and record its identity (hash, size, PE timestamp).
2. Run `tools/verify_build.py` to see which of the 9 patch signatures still match.
3. Re-locate changed patch sites and hot-plug globals in the new `sr_hv.exe` with a disassembler.
4. Update `src/sr4_display_fix.c` (signatures, patch table, RVAs/globals, `SR4_SUPPORTED_SHA256`, `SR4_BUILD_LABEL`, version).
5. Update `tools/verify_build.py` (expected fingerprint and `PATCHES`), `SUPPORTED_BUILD.txt`, docs and changelog.
6. Rebuild with `build.ps1`, verify the mismatch (disabled) path with a deliberately wrong hash, then verify all game scenarios on the real build.
7. Commit, tag, create a GitHub release with the new `SR4_AltTab_Fix.zip`, update Nexus if applicable.

## 1. Identify the new build

1. Check `steamapps\appmanifest_206420.acf` (`buildid`, `TargetBuildID`, `LastUpdated`, depot manifest IDs) and `sr_hv.exe` properties.
2. Record the new `sr_hv.exe`:

```powershell
$exe = "D:\Program Files\Steam\steamapps\common\Saints Row IV\sr_hv.exe"
Get-Item $exe | Select-Object Length, LastWriteTime, @{n='Version';e={$_.VersionInfo.FileVersion}}
Get-FileHash $exe -Algorithm SHA256
```

3. Run the verifier:

```powershell
python tools\verify_build.py "$exe"
```

It reports the actual SHA-256/size/PE fields and, for each of the 9 patches, whether the byte pattern still occurs exactly once and whether the original bytes are still at the patch offset. Typical outcomes:

- All 9 patches still match, only the file hash/PE metadata changed (for example a minor repack): only the fingerprint constants need updating — but still run the full runtime test matrix.
- Some patterns no longer match or match multiple times: follow sections 2–4 for each one.
- `.text` layout changed: the hot-plug globals and renderer offsets in `src/sr4_display_fix.c` must also be re-derived (section 5), even if the 9 patches still match.

Keep a copy/backup (or use Steam's depot options) of the old `sr_hv.exe` while working so you can compare old vs new binaries.

## 2. Tools

- Disassembler/decompiler: Ghidra (free), IDA Free, Binary Ninja, or x64dbg for live debugging. Load `sr_hv.exe` as x64, ImageBase `0x140000000`.
- RVA = address shown by the disassembler minus ImageBase (e.g. `0x140E4F871` → RVA `0xE4F871`). All addresses in the source and docs are RVAs.
- Python 3 (standard library) for `tools/verify_build.py` and `tools/probe_sr4.py`; `ctypes` in the probe reads process memory given the module base and RVA.
- Pattern helper (quick iteration): you can copy the `PE`/search logic from `tools/verify_build.py` or write a small script that searches `.text` raw bytes for a hex pattern and prints every hit's RVA (RVA = `.text` VirtualAddress + offset). Remember the loader's `apply_one` also verifies the original bytes at `patch_offset`.

## 3. Re-locating the 9 patches

Each patch in the source has an entry in `g_patches` (array name, byte pattern `P_*`, `patch_offset`, original bytes, replacement bytes, replacement length). The table below gives the semantic target and how to find it in a new binary. The RVAs are from build 10919019 and will shift.

| # | What it is | Current RVA / pattern | How to find it in a new build |
|---|---|---|---|
| 1 | `IDXGISwapChain::SetFullscreenState(TRUE, output)` in initial D3D11/swapchain init | `0xE4F871`; `8b d3 48 8b 01 ff 50 50 48 8b 8d 10 01 00 00 48 8b 01 ff 50 10` | Find the function that calls `CreateDXGIFactory` and `D3D11CreateDevice` (xrefs to those IAT entries; current `0xE4F1A0`). Locate `IDXGISwapChain` creation with `Windowed=1`, then the `call qword ptr [reg+0x50]` (`SetFullscreenState`, vtable slot 0x50) guarded by the Fullscreen byte from config (`params+0x11`). Pattern includes the preceding `mov edx,r8d/... mov rcx,[rcx]; call [rax+0x50]` and following `mov rcx,[rbp+0x110]; mov rax,[rcx]; call [rax+0x10]` (GetBuffer). Patch the 3-byte call (`ff 50 50`) to NOPs. |
| 2 | Same call when swapchain resources are recreated on display-mode switch | `0xE4E890`; `48 8b 8f 18 01 00 00 ba 01 00 00 00 4c 8b 44 24 30 48 8b 01 ff 50 50` | Find the swapchain-resize/recreate function (current `0xE4E700`, called from display-manager apply `0xE4E2F0` via `0xE4FA80`). It calls `SetFullscreenState(TRUE, output)` near the end (`mov rcx,[rdi+0x118]; mov edx,1; mov r8,[rsp+0x30]; mov rax,[rcx]; call [rax+0x50]`). Patch the call. |
| 3 | Fullscreen window initial exstyle (`mov r13d, 8`) | `0xC2B8B2`; `8b 7d b4 41 bd 08 00 00 00 e9` | Find the window-creation function (class string `"SRE4"`, calls `CreateWindowExW`; current `0xC2B760`). In the fullscreen branch the exstyle immediate 8 is loaded into a register for `WS_EX_TOPMOST`. Change `08` → `00`. |
| 4 | Post-create `or eax, 8` adding `WS_EX_TOPMOST` | `0xC2B9D7`; `ba ec ff ff ff 83 c8 08 44 8b c0` | Same function after `CreateWindowExW`/`GetWindowLong`; the `or eax,8` feeding `SetWindowLongPtr(GWL_EXSTYLE)`. Change `08` → `00`. |
| 5 | `SetWindowPos` z-order argument `HWND_TOPMOST (-1)` → `HWND_TOP (0)` | `0xC2BA03`; `89 44 24 20 48 8d 50 ff ff 15` | Same function: `lea rdx,[rax-1]` immediately before the `SetWindowPos` IAT call. The `ff` displacement byte turns `lea rdx,[rax-1]` into `lea rdx,[rax]` (rax=0 = `HWND_TOP`). |
| 6 | Runtime display apply `or eax, 8` adding `WS_EX_TOPMOST` | `0xA0EBF3`; `41 8d 54 24 ec 49 8b cd 83 c8 08 44 8b c0` | Find the runtime display-mode apply function (current `0xA0EB40`; called from the queued display-change handler `0xA0EA70`, and calls the renderer vtable `+0x170`/`+0x178`). In the fullscreen branch (`modeStruct+4 == 1`) it ORs 8 into the exstyle. Change `08` → `00`. |
| 7 | Runtime display apply `SetWindowPos` z-order `HWND_TOPMOST` → `HWND_TOP` | `0xA0EC09`; `c7 44 24 30 21 00 00 00 49 8d 54 24 ff 44 89 64 24 28` | Same function: `lea rdx,[r12-1]` before `SetWindowPos` (r12=0). Change `ff` → `00`. |
| 8 | Focus-loss `WM_ACTIVATE`/`WM_ACTIVATEAPP` handler queues windowed+minimize while fullscreen | `0xA11FA2`; `75 14 e8 07 e4 ff ff 3c 01 75 0b 88 05` | Find the window message callback (current `0xA11E90`; handles `WM_SIZE`/`WM_ACTIVATE`/`WM_ACTIVATEAPP`/`WM_SYSKEYUP`/`WM_SYSCOMMAND`). On deactivation, it checks the pending-change byte, calls the renderer fullscreen getter (`0xA103B0`), sets byte `0x67F0A6F` to 1 and calls the toggle (`0xA13BB0`) to queue windowed mode. The `jne` over that block (`75 xx`) must become an unconditional short jump (`eb xx`) with the same displacement. Update both `P_NO_WINDOWED_ON_DEACT` and `O_7514`/`R_EB14` if the displacement changes. |
| 9 | Startup `GetFullscreenState` consistency fallback calling the fullscreen toggle | `0xA128ED`; `84 c0 75 05 e8 ae 11 00 00 48 8b 5c 24 30` | Find renderer init (current `0xA12680`, called after copying display params to `0x1913020`). At the end it checks `Fullscreen == 1`, calls `IDXGISwapChain::GetFullscreenState` via the renderer object, and if false calls the toggle (`0xA13AA0`). Replace the 5-byte `call rel32` with five NOPs. Update `O_CALL_A13AA0` if the relative call bytes change (they depend on the call's position and target, so they almost certainly will). |

Important details when adapting patterns:

- Patterns must be **unique** in the mapped `.text` section of the new EXE. Extend the pattern with surrounding bytes (10–30 bytes is typical) until it matches exactly once.
- `patch_offset` is the offset of the byte(s) to change inside the pattern; the bytes at that offset must equal the `O_*` original bytes or the patch is refused.
- For patches 1, 2, 6, 7 the original bytes are `ff 50 50` / `08` / `ff`; `g_patches` entries 5 and 7 use `O_FF5050` as the expected-original array with patch length 1, so only the first byte (`ff`) is compared — keep that in mind if you edit the table.
- If a call is longer/shorter or the compiler uses another register, adapt the replacement bytes accordingly; the goal is: skip `SetFullscreenState(TRUE)` calls, clear topmost bits, use `HWND_TOP`, skip the focus-loss queue, skip the startup fallback.
- Update the RVA numbers in comments, log descriptions, `tools/verify_build.py`, `SUPPORTED_BUILD.txt` and this report.

## 4. Updating the fingerprint and build lock

In `src/sr4_display_fix.c`:

```c
#define SR4FIX_VERSION "1.0.3"   /* bump for a new game build */
#define SR4_SUPPORTED_SHA256 "<lowercase sha256 of the new sr_hv.exe>"
#define SR4_BUILD_LABEL "Saints Row IV Steam app 206420 build <new buildid>, sr_hv.exe <new version> (<size> B, PE <date>)"
```

`SR4_SUPPORTED_SHA256` must be lowercase hex (the loader compares with `lstrcmpiA`, but keep it consistent with `tools/verify_build.py`).

In `tools/verify_build.py`:

- update `EXPECTED_SHA256`, `EXPECTED_SIZE`, `EXPECTED_TIMESTAMP`, `EXPECTED_IMAGE_BASE`, `EXPECTED_SIZE_OF_IMAGE`, `SUPPORTED_LABEL`;
- update the `PATCHES` table (name, full pattern hex, patch offset, original bytes, replacement bytes) to mirror `g_patches`.

In `SUPPORTED_BUILD.txt`, `README.md`, `release/README.txt`, `CHANGELOG.md` and `docs/REPORT.md`: update the build identity, supported hash, loader version/DLL size/hash, test results, and any changed RVAs. Add a changelog entry.

## 5. Re-deriving hot-plug globals and offsets (only if the binary layout changed)

The hot-plug/placement thread is not signature based. It reads/writes game globals by RVA and reads renderer fields by fixed offsets. All of them are literal numbers in `src/sr4_display_fix.c`; search for them and verify each on the new binary:

| Constant / field | Value in build 10919019 | Where to find it |
|---|---|---|
| Renderer/display-manager object pointer | `0x1B6FB50` | Global pointer used by renderer vtable calls (`mov rcx,[0x1B6FB50]; mov rax,[rcx]; call [rax+...]`) in display apply `0xA0EB40`, startup init `0xA12680`, display getters `0xA103B0`, etc. |
| Renderer display index | `renderer+0xF0` | Set from `DisplayIndex` in D3D init; checked in display getters and display-manager apply. |
| Renderer mode index | `renderer+0xF4` | Index into the selected output's mode list. |
| Renderer current mode struct | `renderer+0xF8` (16 bytes: width, height, refresh num, refresh den) | Copied into the pending mode struct before display changes. |
| Renderer fullscreen byte | `renderer+0xFC` | Read by `0xA103B0`; set from `Fullscreen`. |
| Display count / table pointer / entry array | `0x7A69764` / `0x7A69768` / `0x7A69770` | Written in D3D init `0xE4F1A0` after enumerating DXGI outputs; read by the display-menu callbacks (`0xA10620` returns count from `[0x7A69764]`). |
| MSAA array | `0x7A697F0` (4 dwords `{1,2,4,8}`) | Pointed to by each entry's `+0x08`. |
| Mode descriptors | `0x7A698F0` | Pointed to by each entry's `+0x18`; 16-byte `DXGI_MODE_DESC`-like records copied from the DXGI mode list (count at entry `+0x10`). Total capacity 1000 modes / 4 displays (`HP_MAX_*`). |
| Pending display index / mode index | `0x19131F0` / `0x19131EC` | Written by the toggle/queue function (`0xA13AA0`/`0xA13BB0`) and read by the frame-loop apply path (`0xA0EA70` → `0xA0EB40`). |
| Pending mode struct | `0x67F0A88` (16 bytes, byte `+4` = fullscreen) | Filled by the toggle function; copied into the renderer on apply. |
| Pending display-change flag | `0x67F0A6D` | Checked by focus-loss handler (`0xA11FA2`) and startup check (`0xA128CB`) to avoid overriding a pending change; set to 1 to request apply. |
| Pending-change companion byte | `0x67F0A6E` | Cleared alongside setting `0x67F0A6D = 1` (matches what the toggle/queue function does). |

Suggested approach: locate the functions listed in [`REPORT.md`](../docs/REPORT.md) section 6 via their signatures/strings, then trace their global operands. Cross-check the table/entry/mode layout by watching memory in x64dbg after the main menu loads (2 monitors → count=2, entries pointing into `0x7A698F0`). Verify renderer offsets by changing `DisplayIndex`/resolution in game and observing `renderer+0xF0/+0xF4/+0xF8/+0xFC`. If MSAA levels, entry size, mode descriptor layout or capacities changed, adapt `hp_rebuild_tables`/`apply_pending` in the source.

## 6. Build and test

1. Build: `powershell -NoProfile -ExecutionPolicy Bypass -File build.ps1` (uses `dist\`, packs `dist\SR4_AltTab_Fix.zip`). Check the printed DLL and ZIP SHA-256.
2. Verify patterns: `python tools\verify_build.py "<new sr_hv.exe>"` → all `PASS` and `RESULT: OK`.
3. **Mismatch test (important):** make a temporary copy of the DLL with one character of `SR4_SUPPORTED_SHA256` changed in the binary (or temporarily compile with a wrong hash), install it in the game folder, start the game. Expected: `build check: UNSUPPORTED game build ...`, `loader disabled ...`, no patches, game opens its normal (unpatched) fullscreen. Stop the game. This proves a future game update will be left alone.
4. Install the real new DLL in the game folder and start the game through Steam. Check `sr4_display_fix.log`:
   - `build check: OK (...)`; `patches applied: 9/9`; `hotplug monitor thread: started`.
5. Run the runtime test matrix (use `tools\probe_sr4.py` and the game's Display menu):
   - startup on primary with `Fullscreen=true`: window `0,0..W×H`, style `0x94000000`, exstyle 0, no `D3DProxyWindow`, display mode unchanged;
   - Alt+Tab/focus switch: foreground leaves and returns, game window rect/style/exstyle unchanged, not minimized, no flicker;
   - Alt+Enter: borderless fullscreen ↔ bordered windowed, and back;
   - mouse/DPI input in menu works;
   - multi-monitor: `DisplayIndex=1` starts on secondary at its origin; `DisplaySwitch /internal` (or physically unplug) → fallback to primary, `display.ini` updated, log lines, `MONITOR` row gone; `DisplaySwitch /extend` → display table refreshed, game stays on primary, `MONITOR` row returns; optionally restart with `DisplayIndex=1` again;
   - restore the original `display.ini` (byte-compare its SHA-256) and leave both monitors in the normal extended state; stop the game.
6. Update `SUPPORTED_BUILD.txt` (new build identity, test environment/date, loader hash, new RVA table), `README.md`, `release/README.txt`, `docs/REPORT.md`, `CHANGELOG.md`, `docs/NEXUS.md` (mod version, supported version, changelog).

## 7. Publish

1. `git add -A && git commit -m "Support game build <buildid> (loader <version>)"`.
2. `git tag v<version> && git push origin main --tags`.
3. Rebuild the zip (`build.ps1`) and create a GitHub release for the tag; attach `dist\SR4_AltTab_Fix.zip`; release notes: supported Steam build, hashes (DLL and ZIP), changes, test summary.
4. On Nexus Mods: upload the new `SR4_AltTab_Fix.zip`, update the mod version and the "Supported game version" section (Steam app 206420, buildid, `sr_hv.exe` FileVersion + SHA-256), add a changelog entry. The description text lives in `docs/NEXUS.md`.
5. Never commit `dist/`, binaries, personal paths or game file dumps (`.gitignore` covers build artifacts). The release asset is the distribution channel.

## 8. Optional improvements

- If you re-derive offsets, consider moving the hot-plug RVAs into named `#define`/`enum` constants at the top of the source instead of inline literals to make the next update less error-prone.
- A CI workflow could compile the DLL and run `verify_build.py` (against a user-provided executable; the repository does not ship any game files).
- Any diagnostic tooling used during reverse engineering can be kept outside the repository or in a local `analysis/` folder; only stable, reusable tools belong in `tools/`.

## 9. 1.1.0 additions: extra patch groups, EOS interposer, Lua UI layer

A new `sr_hv.exe` invalidates more than the 9 display patches. In addition to sections 1–7:

1. **Extra patch groups (`src/sr4_extra_patches.c`, `tools/verify_build.py`).**
   - `stability` (default on): `watchdog_a_timeout_120s` RVA `0x5B3651`, `watchdog_b_timeout_120s` `0x5BA2A2`, `presence_timer_1000ms` `0x99C76C`, `connect_retry_10000ms` `0x99A197`.
   - `loading` (opt-in): `scheduler_poll_sleep0` `0xC2A972`, `scheduler_join_sleep0` `0xC2FB24`, `thread_join_sleep0` `0xC2FE63`.
   - `loading_async` (opt-in, experimental set 1A): `cf_open_overlapped_flag` `0xC09676`, `cf_open_overlapped_mirror` `0xC09682`, `cf_read_pool_force_pool` `0xC09917`.
   - Each site is signature + RVA + expected/replacement bytes in `sr4_extra_patches.c` and is mirrored in `tools/verify_build.py` (`PATCH_GROUPS`); update both. Groups are verify-all-then-write and all-or-nothing. Re-check `D:\sr4-re\scripts\online_fix\sim_extra_patches.py` (or the equivalent simulation) against the new bytes, and confirm none of the sites (19 in 1.1.x; 23 with the 1.2.0 `boot_skip` group) overlaps another or the EOS IAT.

2. **EOS IAT interposer (`src/sr4_eos_imports.h`, `src/sr4_eos_shim.c`).**
   - The 92 `EOSSDK-Win64-Shipping.dll` import slots are listed as `X(name, kind, iat_rva)` for IAT RVAs `0x1400110`–`0x14003E8`. A new executable usually keeps the same import names but may reorder the thunks: regenerate `sr4_eos_imports.h` from the new PE import directory (name → RVA, same order as the linker) and keep the 92 `sh_<name>` handlers in sync (`src/sr4_eos_handlers.h`, the wrapper X-macro in `sr4_eos_shim.c`). Install verifies every slot's RVA and rolls back to real EOS passthrough on any mismatch, so a stale table fails safely — but log `online: Steam shim unavailable (incomplete EOS IAT hook)` will be the symptom to look for.
   - The shim and the UI bridge call a few main-exe addresses directly and resolve EOS imports through the main-module IAT: `0x999AE0` pending-join helper, `0x63CB6C0` `g_local_puid`, callback handlers referenced in the reports, `EOS_ProductUserId_FromString/ToString/IsValid` IAT slots. Re-locate these RVAs in the new build (see `D:\sr4-re\reports\online_fix_design.md` and `relected_online_eos.md`).

3. **Lua UI layer (`src/sr4_ui.c`, `src/sr4_ui_lua_data.c`, `tools/lua_ui/patch_lua.py`).**
   - `luaL_loadbuffer` wrapper RVA `0xD04110` (36-byte signature; detour reimplements it using `lua_load` `0xD02200` and reader `0xD03240`), plus the Lua C API entry points used by the detour/bridge (`lua_gettop` `0xD01FF0`, `lua_settop` `0xD02D10`, `lua_pushboolean` `0xD02450`, `lua_pushcclosure` `0xD02470`, `lua_pushinteger` `0xD02590`, `lua_pushstring` `0xD02680`, `lua_tolstring` `0xD02EF0`, `lua_type` `0xD030A0`, `lua_rawget` `0xD02820`, `lua_rawset` `0xD028A0`, globals index `-10002`, `LUA_TFUNCTION=6`). Re-verify every address with a disassembler and update the constants at the top of `src/sr4_ui.c`; also check `SR4_LUA_GLOBALSINDEX` / `lua_Integer` conventions still hold.
   - `game_is_pc_epicstore` RVA `0x4F0830` (38-byte signature; STEAM-mode patch is the immediate byte at `0x4F083F` `01 → 00`).
   - The embedded scripts (8 in 1.1.0/1.1.1, plus `pause_options_menu.lua` and `pause_options_difficulty.lua` for `Options → SR4 FIX` in 1.2.0 — 10 total; the temporary `dialog.lua` from r131 was retired in r133) are generated from the extracted original interface Lua files of the build (`tools/lua_ui/patch_lua.py --originals <dir>`): the exact-once replacement anchors and the appended `Sr4_*` helper block depend on the original script text. Extract the new build's `interface_unpacked` scripts, run `patch_lua.py` (it asserts every replacement matches exactly once and syntax-checks with Lua 5.1), then re-run the mock UI suite (`tools/lua_ui/test_ui_mock.py`, `SR4_LUPA_PATH` for lupa 2.9/Lua 5.1) and check the engine's dynamic-globals semantics (`system_lib.lua`) did not change.

4. **Docs/build.** Bump `SR4FIX_VERSION` in `src/sr4_display_fix.c`, `LOADER_VERSION` in `tools/verify_build.py`, and the version/hashes in `README.md`, `release/README.txt`, `SUPPORTED_BUILD.txt`, `CHANGELOG.md`, `docs/*.md`. `build.ps1` picks up all `src\*.c/.cpp` automatically; the offline unit tests (`tests\build_tests.ps1`) must still pass (update expected counts if you add tests).

## 10. 1.2.0 additions: boot skip, localization hooks, Unicode overlay/width hooks, Options → SR4 FIX

Version 1.2.0 adds more build-specific addresses. All of them live behind `tools\verify_build.py` checks or startup probes and log a clear failure when a signature does not match; they must be re-derived on a new `sr_hv.exe`:

1. **Boot skip (`src/sr4_boot_skip.c`, `tools/verify_build.py` group `boot_skip`, 4 sites).** `logo_skip_videos` `0x4B6E1B` (`75 0F` → `90 90`) and three boot-overlay wait immediates `0x3648BB`, `0x3649CE`, `0x364A74` (1000/2500/1000 ms → 1 ms). Only applied when `[ui] skip_boot=1`.
2. **Localization hooks (`src/sr4_loc.c`).** `loc_get` prologue RVA `0x4B5570` (`40 57 48 83 EC 20`, detoured with a near abs-jump stub + trampoline; the engine calls it with a 32-bit tag hash and an English fallback string — the detour answers from the generated Ukrainian tag/raw-text tables or the 17,573-entry English subtitle table); subtitles flag setter `0x3D1E60` (`88 0D disp32 C3`, flag byte `0x17D3744`, records the game's own flag in `g_sub_orig` and forces it on while `subtitles_en=1`); native glyph→Unicode helper `0x4B69E0` (`66 83 F9 7F 72 2A`); engine language-index global `0x1826368` (initial −1; pre-seeded at load for official languages: us/uk 0, es 1, it 2, jp 3, de 4, fr 5, pl 10, ru 12). Table inputs: `tools\loc\build_loc.py`, `tools\loc\build_subtitles.py`.
3. **Unicode overlay (`src/sr4_unicode.cpp/.h`).** VINT text draw callback pointer slot `0x63C0F40`; text-service width slots `0x63C0EA0` (`measure_pair` at `0x4ED4A0`) and `0x63C0EB0` (`measure_string`); glyph lookup helpers near `0x4BF560`/`0x4ED460`/`0x4B69E0`; style table `0x1CDAF20` and count `0x1D299E8` (font index at entry +4). Width calibration is measured at runtime against the engine's own glyph metrics per (font, class, size), so the K values adapt to a new build if the glyph helper addresses are updated. The overlay itself (Direct2D/DirectWrite on the Present back buffer) and the Raw Input search capture are build-independent.
4. **UI additions (1.2.0).** 31 `sr4fix_*` bridge functions (adds `sr4fix_epic_*` EOS-direct helpers, `sr4fix_lang_count/code/name`, `sr4fix_search_*`, `sr4fix_coop_info`); two new embedded Lua scripts (`pause_options_menu.lua`, `pause_options_difficulty.lua`) and the `[ui]` config keys (`language`, `subtitles_en`, `skip_boot`); the config default template is 1,108 bytes since r133 (1,019 bytes in 1.2.0–r131). `tests\test_ui.c` and `tools\lua_ui\test_ui_mock.py` cover the new helpers and screens; `tools\loc\build_loc.py --check` must stay at 0 problems.


## 11. 1.3.0 (r131) additions: live language reload, layer/clip hooks, dialog.lua (retired in r133)

All 1.3.0 addresses are checked by `tools\verify_build.py` (r131 hook/data checks) or are startup-validated; re-derive them on a new `sr_hv.exe` and update both `src/` and `verify_build.py`:

1. **Live language reload (`src/sr4_loc.c`).** `unregister_name` `0x4B6B20`, `load_language_code` `0x4B6590`, `load_table_by_name` `0x4B5E20`, `loc_get_or_default` `0x4B5570` (already hooked), `engine_lang_index` `0x4B5960`, `engine_lang_code` `0x4B5A60`, `text_refresh_all` `0xCDFCC0`, `platform_detect` `0x4B5450`-area helpers, `steam_lang_index` global `0x19115A0`, resource context open/close `0xCBBB10` / `0xCBBd90`, context name string `"main_sr4_game"`, DLC context `"localization:%s"` + DLC names `dlc1`…`dlc7`, post-load font setup `0x233A00`, `CONTROL_OKAY/YES/NO` refresh `0x4B5770`, loc map `0x1826370` (count `0x182E3E8`), 19 base-name keys, language code table `0x14614C0` and `platform_PC`/`charlist_%s.dat` format strings (`0x1462CD0`/`0x1462CF0`). `0x4B6590` clears font caches, so `0x233A00` must follow; table loads fail unless a resource context is open (`0xCBA550`).
2. **Unicode layer/clip hooks (`src/sr4_unicode.cpp`).** Document render hook `0xCE2070` (depth `[doc+0x5D8]`), quad draw hook `0x5044F0` (AABB + colour), VINT clip stack `[doc+0x5D0]` (entry N at `doc+16*N`, max 8). `verify_build.py` checks the two hook targets and the clip-stack layout.
3. **Localization data and UI (`src/sr4_ui_i18n*.c/.h`, `src/sr4_loc_data.c`, `tools/loc/build_loc.py`, `tools/loc/check_r130.py`).** `UI_I18N` 51 entries × 7 languages, 51 raw texts; new bridge functions `sr4fix_trl` and `sr4fix_lang_live_ok` (33 `sr4fix_*` functions in r131, 34 in r133). In r131 the embedded scripts were 11 including a temporary `dialog.lua` (`dialog_box_open_many`); r133 retired `dialog.lua` and replaced it with the native LANGUAGE button + in-screen chooser page, back to 10 scripts and no 454-tag table (see §12). Regenerate the embedded Lua data with `tools/lua_ui/patch_lua.py`; keep `test_ui_mock.py` (56 scenarios / 2374 checks) and `build_loc.py --check` green.
4. **Live sweep suite (`tools/live_sweep/`).** Scenarios encode native menu labels/layouts (5-row offline clone vs 6-row save layout); a new build with different menu text or row counts needs the static model in `SweepLib.ps1`/scenarios updated. The real game folder must never be used for automation while the user is playing — use a hardlink clone with a separate `dinput8.dll` copy.

## 12. 1.3.0 (r133) follow-up: full Ukrainian table, native LANGUAGE chooser, deferred relayout, overlay scaling, subtitle policy

r133 keeps every r131 address and adds no new game-code RVA. What a new `sr_hv.exe` needs on top of §11:

1. **Full-corpus localization table (`tools/loc/uk_strings.tsv`, `tools/loc/build_loc.py`, `src/sr4_loc_data.c/.h`).** The canonical TSV covers every PC-loadable hash of the 23 `*_us.le_strings` tables (28,476 rows: 28,459 translated + 7 multi-table conflicts resolved by first-registered base table + 10 intentionally empty; 20,439 unique strings; all 17,573 caption hashes). `build_loc.py` reads the extracted `*_us.le_strings` corpus (the same tables the engine loads — table order matters for conflicts), validates the TSV against the translation contract and regenerates the sorted 8-byte `{hash, offset}` index (28,466 active entries) + 449-chunk UTF-16 blob (`sr4_loc_blob_ptr`), then verifies `UK`/`UI_I18N` against the patched Lua scripts. Fails closed on gaps, token/newline/apostrophe/caps/NFC mismatches. `tools/loc/test_uk_table.py` re-checks corpus ↔ TSV ↔ C ↔ blob parity and caption coverage; `tools/loc/check_r130.py` compares the generated table with baseline `PRE_R130_REV=1e3831a` (157/157 PC-loadable required tags, 2 `platform_nx64`-only console tags excluded, 52×7 UI_I18N, 46 Lua pairs).
2. **Native LANGUAGE button and chooser page (`tools/lua_ui/patch_lua.py`, patched `pause_options_difficulty.lua`).** The LANGUAGE row is a native `TYPE_BUTTON` opening an in-screen `Vdo_mega_list` `TYPE_BUTTON` chooser page in the same document (10 entries, current preselected, `max_buttons=7` — the screen doc's native 7-row list clip/window with the native scrollbar and scroll tween; a 10-row window overflows the clip region onto the tooltip and hint bar at 720p). A native dialog (`dialog_box_create_internal` `0x45FE80`) accepts at most 4 options, so the chooser must stay a button list, not a dialog; the r131 `dialog.lua` / `dialog_box_open_many` hack is retired (10 scripts). If a new build renames the row objects or `Vdo_mega_list` layout, update the anchors in `patch_lua.py`; `patch_lua.py` asserts each replacement matches exactly once and syntax-checks the result.
3. **Deferred relayout epoch (`src/sr4_loc.c/.h`, 34th bridge function `sr4fix_loc_epoch`).** C bumps a monotonic counter after every successful post-load text refresh or rollback; Lua polls it from the patched screens' tick and runs one deferred `draw_items`/`set_text` relayout per epoch (SR4 FIX rows/chooser, main-menu co-op top, pause co-op, invite/lobby/join lists) instead of rebuilding geometry inside the input callback. Keep the bridge function list/order in `src/sr4_ui.c` and `patch_lua.py` in sync.
4. **Subtitle policy (`src/sr4_loc.c`, `src/sr4_config.c`).** `subtitles_en=0` follows the native policy (`engine_index != 0 || language==uk`; the `0x3D1E60` setter hook keeps the user's Gameplay toggle in `g_sub_orig`); `subtitles_en=1` serves the baked English table first and forces the flag on, restoring the remembered native value when turned off. The template is now 1,108 bytes and save buffers are 2048 bytes; keep `test_core` subtitle-policy tests green.
5. **Overlay scaling/wrap/metrics (`src/sr4_unicode.cpp/.h`).** Synthetic overlay geometry is stored in 720p design units and scaled by back-buffer height/720 at draw time; the CO-OP info line wraps at a design width and clamps on-screen; DirectWrite format lookup is per (px, class) with no wrong-size fallback (failure skips the run and logs once); width cache keys include primary font + px + class and are reset via `sr4_unicode_reset_metrics()` on font setup, post-load, live switch and rollback. No new RVAs; all addresses are §10/§11 targets.
6. **JP-mode encoded style font ids and chooser labels (2026-12-23).** The engine style table (`sr_hv+0x1CDAF20`, RVA `0x1CDAF20`) stores encoded font ids (`0x80000000 | n`) that `font_lookup` (`0xBF8550`) resolves through the current language's style-font table; the glyph lookup (`0xBF8540 -> 0xBE7BE0`) dereferences the resolved VF3 font with no NULL check, and JP loads only 2 font slots. Keep raw style font ids through the engine lookup, validate `font_lookup(font_idx) != nullptr` (`font_index_valid`) before every glyph lookup/calibration/measure, fold all 32 bits into the width cache key, and return width 0 (bounded log) for unloaded slots; keep `char_is_native` rejecting encoded (negative) style ids so encoded styles always use the overlay. Do not draw Cyrillic endonyms natively under the JP font: JP VF3 glyph codes span ~0x20..0x99A and collide with U+0400..U+052F (the chooser Russian/Ukrainian rows show kanji garbage). The chooser uses `Sr4_L("RUSSIAN","РУССКИЙ")` / `Sr4_L("UKRAINIAN","УКРАЇНСЬКА")`; `RUSSIAN` is in `UA_TEXT`/`UI_I18N` (52 entries × 7 languages), and JP uses real-Unicode katakana (`ロシア語`/`ウクライナ語`) outside the VF3 glyph range so the overlay path draws it. Check `check_r130.py` expects 52×7 UI_I18N and 46 Lua pairs.

## 13. 1.3.0 (r134) follow-up: native Ukrainian VF3 fonts + D3D11 atlas clone/SRV swap

r134 keeps every r131/r133 address and adds the native-font path. All of these are checked by `tools\verify_build.py` (hook/data checks) or validated at startup; re-derive them on a new `sr_hv.exe` and update `src/sr4_native_font.c`, `src/sr4_native_font_data.c/.h`, `tools/verify_build.py` and the generator:

1. **Font loader hook and VF3 functions (`src/sr4_native_font.c`).** Hook target RVA `0xBF8870` (prologue `48 89 5c 24 08 48 89 6c 24 10 48 89 74 24 18 57 48 83 ec 20`; duplicate `0xBF87A0` unused). The detour replays the first 5 bytes then jumps +5; it calls the original font loader and patches the loaded VF3 font only when `[ui] language=uk`. Checked helper RVAs: VF3 setup `0xBF8AF0` (fills runtime pointers `+0x228=font+0x250`, `+0x230=font+off_ent`, `+0x240=font+off_sx`, `+0x248=font+off_sy`, `+0x238` texture handle; names at `+0x28`/`+0x128`), texture resolver `0xB7AC30(handle,1) -> entry+8 -> texinfo+0x38` view record, texture record helper `0xE2C9E0`, font registry pointer `[base+0x6AE7060]` (points to an array of `void*` font objects) and count `[base+0x6AE504C]`, D3D11 device `[base+0x7667C70]`, engine context wrapper `[base+0x7667C78]` (first qword is the immediate-context vtable). `0xE2C9E0` returns `rec+0x10` (SRV1) when its flag is non-zero, else `rec+8`.
2. **VF3 format (`src/sr4_native_font_data.c/.h`, `tools/loc/gen_native_font_data.py`).** Loaded font magic `TNFV`, version 4, count `+8` = 337, first `+0xC` = 32, line_h `+0x14`, cell_h `+0x16`, spacing `+0x1C`, kern `+0x20`, `off_ent = 0x250 + kern*6`, `off_sx = off_ent + count*16`, `off_sy = off_sx + count*4`; body `off_ent=0x21E2` (cell_h 33, kern 1347, 512x512 BC2 1 mip), header `off_ent=0x2C08` (cell_h 93, kern 1780, 1024x1024 BC3 9 mips). Each glyph entry is 16 bytes `{int cursor, int advance, int unk, int16 kern_idx, int16 pad}`, atlas x/y are parallel `uint32` arrays. Patch descriptors carry the original entry words/x/y and the new `(W,W,0,-1,0)` placement; atlas boxes are `{mip,left,top,right,bottom,data_off,data_len}` in 4x4 block coordinates with pre-encoded BC2/BC3 blocks (body: 1 box mip 0 `{0,4,400,200,436,0,7056}`; header: 9 boxes mips 0..8 `{0,4,768,352,864,0,33408}`, `{1,0,384,176,432,33408,8448}`, `{2,0,192,88,216,41856,2112}`, `{3,0,96,44,108,43968,528}`, `{4,0,48,24,56,44496,192}`, `{5,0,24,12,28,44688,48}`, `{6,0,12,8,16,44736,32}`, `{7,0,4,4,8,44768,16}`, `{8,0,0,4,4,44784,16}`; row pitch `((right-left)/4)*16`). Regenerate with `python tools\loc\gen_native_font_data.py` from the extracted/patched VF3/atlas research inputs.
3. **D3D11 atlas replacement.** Engine atlases are `D3D11_USAGE_IMMUTABLE` and must never be modified in place. Clone via `ID3D11Device::CreateTexture2D` (device pointer `[base+0x7667C70]`, vtable index 5) with the same TYPELESS desc but `Usage=DEFAULT`, copy with `CopyResource` (`[base+0x7667C78]` wrapper, first qword is the immediate-context vtable, index 47), overwrite changed blocks with `UpdateSubresource` (index 48), create matching SRVs with `CreateShaderResourceView` (device index 7) using the original SRV's exact `GetDesc` (view vtable index 8 / `+0x40`, `GetResource` index 7), validate source format/usage/mips (body TYPELESS/UNORM/SRGB fmt 73/74/75, header fmt 76/77/78), and swap the SRV pointers in the engine's 24-byte view record `{ID3D11Texture2D*, SRV0, SRV1}` in place only after all calls succeed (failure releases temp refs and leaves the record untouched; old SRVs not released). Observed live view records: body `base+0x78861C0`, header `base+0x78861D8`; resolve them dynamically from the texture handle (`texinfo+0x38`), never hardcode.
4. **Glyph codes and charlist (`src/sr4_uk_text.c/.h`).** Reuse the official Slavic charlist (`0x124..0x170` Cyrillic/punctuation, `0x49/0x69` for І/і, `0xCF/0xEF` for Ї/ї) and add 8 glyph slots: `0x80=Є, 0x81=є, 0x82=Ґ, 0x83=ґ, 0x84=—, 0x85=→, 0xAB=«, 0xBB=»`. Body patches all 8; header patches only uppercase (`Є Ґ — → « »`) and leaves `0x81/0x83` blank 1x1 adv=1 like official lowercase slots. Strict raw codec (`sr4_uk_encode_raw_*`) rejects passthrough of glyph codes; idempotent codec accepts them; both are all-or-nothing, reject overlap/surrogates/cap overflow. `№` expands 1->2 units (`N`+0xBA), combining acute U+0301 is dropped. `© ® º` map to `0xA9 0xAE 0xBA`.
5. **Generated table and UI paths (`tools/loc/build_loc.py`, `src/sr4_loc_data.c`, `src/sr4_ui.c`, `src/sr4_unicode.cpp`).** `g_sr4_loc_blob_*` chunks now store UK glyph codes (449 chunks, 899,324 units); generated C uses 3-digit octal escapes for C1 `0x80..0x85` (MSVC C3850) and splits adjacent wide literals after an octal escape or `\000` followed by a digit (MSVC C4125); `tools\loc\test_uk_table.py` parses both. `sr4_loc_get_hook` returns glyph-coded strings directly; `sr4fix_trl`/`ui_i18n`/`g_sr4_loc_text` stay raw UTF-8. `ui_label_build` in UK mode encodes post-sanitize/suffix text all-or-nothing into a compact-wide `0x81` VINT blob (limit `(UI_LABEL_OUT_CAP-3)/3 = 340` units; falls back to raw Unicode on failure; re-emits already glyph-coded decoded blobs unchanged so C1 codes are not stripped). `sr4_unicode.cpp` native predicate accepts only the closed UK glyph set + printable ASCII/`\t\n\r` in UK mode; raw Unicode with non-native units goes to the overlay and logs `unicode: raw UK text routed to overlay` (max 8; must stay 0 in valid UK runs).
6. **Live switch and registry scan.** Same-index `us->uk` switches do not reload fonts (reload=0); `sr4_native_font_present` / `sr4_native_font_on_font_setup` / `sr4_loc_get_hook` scan the font registry, identify `font_body.peg` / `font_header_pc.peg` in the loaded VF3 objects and patch/upload once per font load generation. Cross-index switches (`uk->fr`, `fr->uk`) go through `0x4B6590` + `0x233A00`; the loader hook patches the newly loaded UK fonts, while non-UK reloads clear recorded state. `sr4_config_set` sets the config language before the live switch. Keep the `SC23_r134_native_fonts.ps1` scenario green (SC23 checks boot/hook/registry/reload/atlas clone/SRV swap/zero raw-UK overlay).

## 14. 1.3.0 (r135) follow-up: HUD audio-caption translation (reverse map + 0x3D18F0 detour)

r135 keeps every r131/r133/r134 address and adds the caption funnel detour. All addresses below are checked by `tools\verify_build.py` or validated at startup; re-derive them on a new `sr_hv.exe`.

1. **Caption funnel hook (`src/sr4_loc.c`).** Hook target RVA `0x3D18F0` with prologue `4C 8B DC 55 56` (5 bytes; the function reads only `rcx = const wchar_t *text`, `xmm1`, `xmm2 = duration`, `r9d` and no stack arguments). Detour is a 5-byte `E9 rel32` to a near stub (`mov rax, hook; jmp rax`); trampoline replays the 5 prologue bytes then absolute-jumps to `0x3D18F0+5`. Fail-closed on mismatch/allocation/rel32/VirtualProtect errors. Installed from `sr4_loc_install` after the subtitle setter hook. `tools\verify_build.py` hook target check: `hud_subtitle_funnel`, RVA `0x3D18F0`, bytes `4c 8b dc 55 56`.
2. **Why the funnel.** Raw ship/romance/persona audio captions come from the audio callback `0xAE30AA`, which loads the text from the audio blob (`[rbp+rdi*8+8] + rsi+0x18+0x74`) and calls `0x3D18F0` directly, bypassing `loc_get`. All 7 callers share `0x3D18F0`; the Wwise dispatch site (`0xAE2E50`) and the 14-language blob builder do not need to be hooked. `0x3D18F0` early-returns when the engine subtitle flag `0x17D3744 == 0`; it parses the duration/markup suffix and chunks text to at most `0xFE` wchars before calling `0x46DB10` (HUD add `0x450D10`).
3. **Policy.** Translate only when `text != NULL && ui_language == SR4_LANG_UK && !subtitles_en`. Exact EN→UK reverse lookup (`sr4_loc_lookup_caption_uk`: FNV-1a 32-bit over UTF-16, binary search over sorted `g_sr4_loc_rev[]`, `wcscmp` on the stored EN key); UK values are glyph-coded offsets into `g_sr4_loc_blob` so they render through the r134 native VF3 fonts, and a hit calls `sr4_native_font_present()`. Unknown/already-UK/identity/overlong text passes through unchanged; non-UK and `subtitles_en=1` are pure pass-through. Logs contain hash/length only, never caption text.
4. **Reverse map generation (`tools/loc/build_loc.py`).** `UK_CAPTION_BASES = ("voice", "subtitle", "voice_script")`; 10,980 unique non-identity EN keys, 542,751 EN UTF-16 units, max 543 wchars, 81 multi-variant keys, 30 ties (majority variant wins; ties prefer `voice`, then lexicographic). EN keys are stored in their own UTF-16 chunked blob (`UK_REV_EN_CHUNK_UNITS = 2048`, `SR4_LOC_REV_EN_CHUNK_COUNT 271`, `sr4_loc_rev_en_ptr()`), `g_sr4_loc_rev[]` stores `{hash, en_off, en_len, uk_off}`. After editing `tools\loc\uk_strings.tsv` or the bases, regenerate with `python tools\loc\build_loc.py` and check `python tools\loc\build_loc.py --check` + `python tools\loc\test_uk_table.py`.
5. **Shaundi naming.** `uk_strings.tsv` uses `Шаунді` everywhere (400 rows / 422 occurrences; no other character names changed).
6. **Cold-boot subtitle flag (do not force).** `init_language` tail-jumps `0x4B69B0 -> 0x3D1E60` with `cl = engine_index != 0`; UK on index 0 starts OFF, and the engine's generic options-apply handler `0x4C1DB0` (settings callback `0x4C1D80`, setter call at RVA `0x4C1E88`) then applies the saved/default options bit ~1.85 s after boot. Forcing it there or at `0x4B69B0` would either be overwritten or override a user's native Subtitles OFF; r135 keeps the native toggle semantics (profile ON keeps captions ON; live switch to `uk` sets UK origin ON).

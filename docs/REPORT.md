# Reverse-Engineering and Fix Report

**Saints Row IV: Re-Elected (Steam) — Alt+Tab fix + monitor hot-plug + online fix (`dinput8.dll` loader 1.1.1)**

Date: 2026-12-21 (Alt+Tab fix 1.0.0, hot-plug + multi-monitor placement 1.0.1, build lock 1.0.2, combined Steam-native online fix + Lua UI + extra patch groups 1.1.0, invite/overlay/Unicode/config follow-up 1.1.1)

Sections 0–8 document the display fix and build lock (1.0.x, unchanged in 1.1.x); section 9 lists the source/build/verification artifacts; section 10 documents the 1.1.0 online fix, Lua UI layer and extra patch groups, and §10.11 the 1.1.1 follow-up.

## 0. Target build

| Item | Value |
|---|---|
| Store / platform | Steam, PC, Windows x64 |
| Steam app | `206420` — "Saints Row IV" (Saints Row IV: Re-Elected, 2022 remaster) |
| Steam buildid | `10919019` (`appmanifest_206420.acf`, `TargetBuildID=10919019`) |
| `LastUpdated` | `1796024996` = 2026-11-30T07:49:56Z |
| Installed depots | `206421` manifest `3596893444674081517` (13,562,449,355 B), `206422` manifest `1370788188758712010` (164,781,844 B), `206430` manifest `3049715921085350261`, `206431` manifest `1945628933853156396`, `206432` manifest `5980090902956448740` (all three 0 B) |
| Main executable | `sr_hv.exe`, x64; FileVersion/ProductVersion `1.0.7.1` (description "Saints Row IV") |
| `sr_hv.exe` size / hash | 28,780,032 B; SHA-256 `3528A583C78FC6586EF121C15D7A0136B80C1A8C18F7003B68ABAA0F1E3DF20B` |
| `sr_hv.exe` PE | TimeDateStamp `0x642AD908` (2023-04-03T13:47:52Z), ImageBase `0x140000000`, SizeOfImage `0x7CF8000` |
| Launcher | `SaintsRowIV.exe` (x86, only starts `sr_hv.exe`): 1,093,584 B, PE `0x62BE26B7` (2022-06-30T22:41:59Z), SHA-256 `802DB12D5309FE7BDDC458BEEB141B45996F3637904012660C33E207D6BC40D5`; `SaintsRowIV.ini` 76 B, SHA-256 `8877F1B49AA0F7C72FC800144F9F125785E02877E2ECC47EF9ECA900D6B7BC4A`, `ApplicationPath=sr_hv.exe` |
| Original `display.ini` | 3,541 B, SHA-256 `66DA8203DD3D801BA09CB5A894E906865271429C9D0E92D54624EEE0DB08E4AA`; `ResolutionWidth=1920, ResolutionHeight=1080, RefreshRate=60, Fullscreen=true, DisplayIndex=0` |

An earlier draft of this report listed the launcher SHA-256 as the `sr_hv.exe` hash. The actual `sr_hv.exe` hash is `3528A583...DF20B`; it is the value enforced by the loader's build lock and checked by `tools/verify_build.py`.

## 1. Problem

In fullscreen SR4, Alt+Tab causes display/window flicker. Unlike SR3 Remastered, SR4 has no `ScreenMode`/Borderless option: `display.ini` only has a boolean `Fullscreen`.

## 2. Reverse-engineering findings (static + live)

### 2.1 Display settings (`display.ini`)

- Reader at RVA `0x9A5EC0` (20 keys read line-by-line, `_strnicmp`), writer at `0x9A7770` (`# Display options.` template, `fopen("display.ini", "rt"/"wt")`).
- Keys: `DisplayIndex`, `ResolutionWidth`, `ResolutionHeight`, `RefreshRate`, `Fullscreen`, `VerifyResolution`, `MSAA_Level`, `Preset`, `TextureDetailLevel`, `AnisoLevel`, `VSync`, `LightingDetail`, `SSAO_Level`, `ShadowDetail`, `SceneDetail`, `Reflections`, `MotionBlur`, `PostProcess`, `LetterboxEyefinity`, `SkipIntroVideo`.
- Boolean parser accepts `"1"` or `"true"` (strings at `0x141ED5C`, `0x1427438`). There is no screen-mode enum and no borderless setting. The loaded config struct at runtime (`0x1913020`; +0x00 width, +0x04 height, +0x11 Fullscreen, +0x16 DisplayIndex) had `+0x11 = 1`.
- In-game debug command `r_display_mode` (`0xA15E65`) only knows `fullscreen`/`windowed`.

### 2.2 D3D11 renderer: exclusive fullscreen via DXGI

- `ID3D11Device` + swapchain creation: `RL: create d3d device` wrapper at `0xE4EE70` → `0xE4F1A0` (calls `CreateDXGIFactory` and `D3D11CreateDevice` via IAT thunks `0x1413620DC` / `0x1413620D6`).
- `0xE4F1A0` creates the game window via `0xC2B760(width, height, fullscreen, flag, hmonitor)` and always creates the swapchain with `DXGI_SWAP_CHAIN_DESC.Windowed = 1` (`0xE4F7DF..0xE4F819`), then if `params+0x11` (Fullscreen) != 0:
  - enumerates `IDXGIFactory::EnumAdapters` / `IDXGIAdapter::EnumOutputs(DisplayIndex)` and calls `IDXGISwapChain::SetFullscreenState(TRUE, output)` at `0xE4F871` (`ff 50 50`);
  - calls `IDXGIFactory::MakeWindowAssociation(hwnd, DXGI_MWA_NO_ALT_ENTER)` at `0xE4F96D` (Alt+Enter is handled by the game, not DXGI);
  - stores `Fullscreen` into renderer object `+0xFC`, and later retrieves resolution/ratios.
- Runtime display-mode apply: `0xA0EB40(ecx=width, edx=height, r8=&modeStruct)`:
  - if `modeStruct+4` (fullscreen) == 1: sets popup/visible window style via `GetWindowLongW(GWL_STYLE)` / `SetWindowLongW`, sets `WS_EX_TOPMOST` (`or eax,8` at `0xA0EBEE`), `SetWindowPos(HWND_TOPMOST=-1, ..., SWP_NOSIZE|SWP_FRAMECHANGED)` at `0xA0EC1D`;
  - if 0: restores `WS_OVERLAPPEDWINDOW` style (`0xCA0000`), clears `WS_EX_TOPMOST`, centers/frames the window with `AdjustWindowRect` (observed outer rect 1938×1127, client 1920×1080 at (9,38), style `0x94CA0000`, exstyle `0x100`);
  - then calls renderer vtable methods `+0x170` (`0xE4E2F0` display-manager apply, which calls `0xE4FA80` → `0xE4E700` recreate-swapchain resources and `SetFullscreenState(TRUE)` again at `0xE4E890`) and `+0x178` (`0xE4ED20` query current mode).
- Live measurement (unpatched, Steam launch, `tools/probe_sr4.py`):
  - at startup the game opened a windowed bordered window 1938×1127 (client 1920×1080 at 9,38, style `0x94CA0000`, exstyle `0x100`) even though `Fullscreen=true` — see 2.5;
  - after `Alt+Enter` (game hotkey): window 0,0..1920×1080, client 1920×1080, style `0x14000000`, exstyle `0x8` (`WS_EX_TOPMOST`), a hidden `D3DProxyWindow` (DXGI fullscreen proxy) appeared; display mode stayed 1920×1080@60. That is the DXGI exclusive-fullscreen path that flickers on Alt+Tab.

### 2.3 Window creation (`0xC2B760`, class "SRE4", WndProc `0xC31B80`)

- Fullscreen branch (`r8b` = Fullscreen true): style `0x90000000` (`WS_POPUP|WS_VISIBLE`), exstyle `8` (`WS_EX_TOPMOST`) at `0xC2B8B0` (`mov r13d,8`), monitor rect from `GetMonitorInfoA`/`GetSystemMetrics`, then after `CreateWindowExW` re-ORs `WS_EX_TOPMOST` (`0xC2B9D5` `or eax,8`) and calls `SetWindowPos(HWND_TOPMOST=-1, SWP_NOMOVE|SWP_NOSIZE|SWP_SHOWWINDOW)` (`lea rdx,[rax-1]` at `0xC2BA00`, call at `0xC2BA04`); `ShowWindow(SW_SHOW)`, `SetActiveWindow`, `SetForegroundWindow`, `ClipCursor`.
- Windowed branch: style `0xCA0000` (or `0x80020000` if the param flag `r9b` is set), exstyle 0, `AdjustWindowRect` + centered on the monitor.
- WndProc `0xC31B80` dispatches messages via a jump table; `WM_ACTIVATE`/`WM_ACTIVATEAPP` (`0xC31C01`) only updates an active flag and calls cursor/display-sleep helpers. `WM_DISPLAYCHANGE` (0x7E) is a no-op.

### 2.4 Focus-loss auto-minimize (`0xA11E90`, message callback)

`0xA11E90` handles `WM_SIZE(5)`, `WM_ACTIVATE(6)`, `WM_ACTIVATEAPP(0x1C)`, `WM_SYSKEYUP(0x105)`, `WM_SYSCOMMAND(0x112)` for the engine. On deactivation (`WM_ACTIVATE` not WA_ACTIVE/WA_CLICKACTIVE, or `WM_ACTIVATEAPP` wParam 0):

```asm
0xA11F9C  cmp byte [0x67F0A6D], 0      ; pending display change?
0xA11FA2  jne 0xA11FB8
0xA11FA4  call 0xA103B0                ; returns renderer current fullscreen byte
0xA11FA9  cmp al, 1
0xA11FAB  jne 0xA11FB8
0xA11FAD  mov byte [0x67F0A6F], 1      ; "minimize on apply" flag
0xA11FB3  call 0xA13BB0                ; queue display change to windowed (modeStruct+4=0)
0xA11FB8  call 0x1401D8710             ; release cursor clip / UI focus
0xA11FBF  mov byte [0x67F0A9E], 0      ; active = 0
```

The queued change is applied by `0xA0EA70` → `0xA0EB40`, which at `0xA0EF58` checks `byte [0x67F0A6F] == 1` and calls `ShowWindow(hwnd, SW_MINIMIZE=6)` at `0xA0EF69`, sets `0x67F0A6F=0` and `0x67F0A80=1`. So in unpatched fullscreen, any focus loss (Alt+Tab) switches the engine to windowed mode and minimizes the window — the observed flicker/minimize cycle. Live check: activating a test window while SR4 was fullscreen moved the game window to `(-40000,-40000..)` / `-32000` minimized, style `0xB4CA0000` (`WS_MINIMIZE|...`), exstyle `0x100`.

### 2.5 Startup windowed fallback (`0xA12680`, renderer init final check)

`0xA12680` copies the 0x88-byte display params to `0x1913020`, calls `0x140DFBBC0` (which calls renderer vtable `+0x110` → `0xE4EE70` → `0xE4F1A0`), and then at the end:

```asm
0xA128CB  cmp byte [0x67F0A6D], 0      ; pending display change?
0xA128D2  jne 0xA128F2
0xA128D4  call 0xA103B0                ; renderer fullscreen byte == 1?
0xA128D9  cmp al, 1
0xA128DB  jne 0xA128F2
0xA128DD  mov rcx, [0x1B6FB50]         ; renderer object
0xA128E4  call 0x140E4EDC0             ; IDXGISwapChain::GetFullscreenState() != 0? (vtable +0x58)
0xA128E9  test al, al
0xA128EB  jne 0xA128F2
0xA128ED  call 0xA13AA0                ; toggle fullscreen flag -> queues windowed mode
```

This check is why simply preventing `SetFullscreenState(TRUE)` made the game fall back to the bordered 1938×1127 window at startup: the engine asks DXGI whether the swapchain is fullscreen, gets false, and toggles the requested `Fullscreen=true` back to windowed.

## 3. Fix implemented

Source: `src/sr4_display_fix.c` (loader core: DLL proxy, SHA-256 build lock, nine display patches, hot-plug thread; display path unchanged from 1.0.2) compiled into `dinput8.dll` (x64, 502,784 B in 1.1.1, SHA-256 `0BDA445ACC555FE9223BC21BDF9C7606AA2DAF8576444D090479867733D4F8D4` with the repository build script; 1.1.0 was 467,456 B, SHA-256 `972F33AE4E5A8210E912C953EC512695DFEB4FBA43A4A17B1C6B91AA317F8AB6`; the display-only 1.0.2 DLL was 122,368 B, SHA-256 `898BE143724FB9F612350257DEB0CCCEAC2C4BAA239A821DA4D002787CD9120A`). The full 1.1.x loader also contains the online shim, extra patch groups and Lua UI layer (section 10). The DLL is placed in the game folder. `sr_hv.exe` imports `DINPUT8.dll!DirectInput8Create`; the loader exports `DirectInput8Create` and forwards it to `%SystemRoot%\System32\dinput8.dll`.

In `DllMain` (`DLL_PROCESS_ATTACH`), before any patching, the loader:

1. Gets the main module path and hashes the on-disk file with a self-contained SHA-256 implementation (`sr4_sha256_file`), comparing it to `SR4_SUPPORTED_SHA256`. On mismatch it logs the actual hash and disables itself completely (no patches, no hot-plug thread, see section 8).
2. On a match, initializes per-monitor-v2 DPI awareness if possible (fallback `SetProcessDPIAware`; on the test PC the existing `HIGHDPIAWARE` compatibility layer already sets awareness 2, log shows `pmv2_call=0 fallback_call=1`).
3. Applies the nine in-memory patches to the mapped `.text` section.
4. Starts the monitor hot-plug thread only when the build matched and all 9 patches applied.
5. In 1.1.0, `DllMain` then runs the extended tail, still only when the build lock matched: logs the display patch summary, loads `sr4fix.ini`, applies the extra patch groups, selects the online backend and installs the EOS IAT shim in STEAM mode (or leaves the IAT untouched in passthrough), and installs the Lua UI layer — see section 10.

The EXE file and `display.ini` are not modified by the loader; nothing is installed into the system.

| # | Meaning | Patch site (RVA) | Original → patched |
|---|---|---|---|
| 1 | `IDXGISwapChain::SetFullscreenState(TRUE, output)` in initial device/swapchain creation (`0xE4F1A0`) | `0xE4F871` | `ff 50 50` → `90 90 90` (call skipped; swapchain was created `Windowed=1`) |
| 2 | same call in swapchain recreate / runtime display-mode switch (`0xE4E700`, called from `0xE4E2F0` → `0xE4FA80`) | `0xE4E890` | `ff 50 50` → `90 90 90` |
| 3 | `0xC2B760` fullscreen window initial exstyle (`mov r13d,8`) | `0xC2B8B2` | `08` → `00` (`r13d=0`) |
| 4 | `0xC2B760` post-create `WS_EX_TOPMOST` (`or eax,8`) | `0xC2B9D7` | `08` → `00` |
| 5 | `0xC2B760` `SetWindowPos` z-order `HWND_TOPMOST(-1)` (`lea rdx,[rax-1]`) | `0xC2BA03` | `ff` → `00` (`lea rdx,[rax]` = `HWND_TOP=0`) |
| 6 | `0xA0EB40` fullscreen apply `WS_EX_TOPMOST` (`or eax,8`) | `0xA0EBF3` | `08` → `00` |
| 7 | `0xA0EB40` `SetWindowPos` z-order `HWND_TOPMOST(-1)` (`lea rdx,[r12-1]`) | `0xA0EC09` | `ff` → `00` (`lea rdx,[r12]` = `HWND_TOP=0`, r12=0) |
| 8 | `0xA11E90` focus-loss fullscreen→windowed/minimize queue: conditional jump over the block | `0xA11FA2` | `75 14` (jne) → `eb 14` (jmp); skips `call 0xA103B0` / `mov [0x67F0A6F],1` / `call 0xA13BB0` |
| 9 | `0xA12680` startup swapchain-fullscreen consistency fallback `call 0xA13AA0` | `0xA128ED` | `e8 ae 11 00 00` → `90 90 90 90 90` |

All patches are found by unique byte signatures in the mapped `.text` section (pattern sizes 10–23 bytes, each verified unique in this EXE; arrays `P_*` and table `g_patches` in the source). The original bytes are checked before writing, `VirtualProtect(PAGE_EXECUTE_READWRITE)` + `FlushInstructionCache` are used, and results are appended to `<game>\sr4_display_fix.log`. On a supported-build EXE where a signature is not found exactly once or the original bytes differ, that patch fails, the total is logged (`patches applied: X/9`), and the hot-plug thread stays disabled.

## 4. Live verification (1.0.0 Alt+Tab fix)

Probe: `tools/probe_sr4.py` (DPI-aware; process DPI awareness, window class, rect/client/style/exstyle, display mode via `EnumDisplaySettingsW`, process module base, optional memory reads).

- **Unpatched baseline (before loader):** `sr_hv.exe` awareness 2; Steam launch opened bordered window 1938×1127, client 1920×1080 at (9,38), style `0x94CA0000`, exstyle `0x100`; `Alt+Enter` → 0,0..1920×1080, style `0x14000000`, exstyle `0x8`, `D3DProxyWindow` created; display 1920×1080@60. Focus loss while fullscreen switched the engine to windowed and moved the window to minimized (`-32000`).
- **Patched, loader 1.0.0 (9/9 patches):** fresh Steam launch with the original `display.ini` (`Fullscreen=true`) and immediate focus: after menu load the window was **0,0..1920×1080, client 1920×1080 origin (0,0), style `0x94000000`, exstyle `0x0` (no `WS_EX_TOPMOST`), no `D3DProxyWindow`**, engine fullscreen state byte `[renderer+0xFC]=1`, display mode unchanged 1920×1080@60, `Responding=True`, main menu rendered.
- **Alt+Tab / focus switch:** a test window (`SR4_ALT_TAB_TEST_WINDOW`) created and activated: foreground changed to the test window, game rect remained `(0,0,1920,1080)` (not minimized, not topmost; test window visible over the game), returning to the game restored foreground with unchanged rect/style/exstyle. Real synthetic `Alt+Tab` switched foreground to other apps; game window stayed `(0,0,1920,1080)` style `0x94000000` exstyle 0 and came back normally.
- **Alt+Enter toggle (patched):** borderless fullscreen → windowed bordered (rect 1938×1127, client 1920×1080 at (9,38), style `0x94CA0000`, exstyle `0x100`, engine fullscreen byte 0) → Alt+Enter again → borderless fullscreen (0,0..1920×1080, style `0x94000000`, exstyle 0, engine fullscreen byte 1); no minimize, no `D3DProxyWindow`.
- **Input:** moving the physical cursor to (500,583) highlighted `OPTIONS` in the main menu, so the DPI/input/mouse path works in borderless fullscreen.

## 5. Monitor selection, hot-plug detection and fallback (loader 1.0.1)

### 5.1 Problems found while testing multi-monitor

- The Display settings menu (`Options -> Display`) has `MONITOR: PRIMARY / SECONDARY` ("WHICH MONITOR TO USE FOR FULLSCREEN"), backed by an option value used as 0-based `DisplayIndex`. The list of monitors/modes is built through the scripting callbacks registered at `0x985950` (`options_display_populate_display_modes` → `0x9A5B20`, `options_display_populate_current_settings` → `0x9A5630`, ...), which call renderer/display-manager vtable methods (wrapper `0xA10620` → `+0x138` display count, `0xA10600` → `+0x150` mode count for display, `0xA10160` → `+0x158` mode descriptor {width,height,refresh}).
- The game fills its display tables once in the D3D11 init `0xE4F1A0`:
  - `0x7A69764` = display count, `0x7A69768` = pointer to entry array (`0x7A69770`);
  - each entry is 0x20 bytes: `+0x00` MSAA level count (4), `+0x08` MSAA array pointer (`0x7A697F0` = {1,2,4,8}), `+0x10` mode count, `+0x18` pointer into the mode array `0x7A698F0` (16-byte descriptors: `Width, Height, RefreshRate.Numerator, RefreshRate.Denominator` copied from `DXGI_MODE_DESC`);
  - DXGI outputs are enumerated from adapter 0 with `IDXGIFactory::EnumOutputs(0..3)`, `GetDisplayModeList(DXGI_FORMAT_R8G8B8A8_UNORM=0x1C, flags=0)`.
  - On the test laptop: display 0 = internal 1920×1080 (66 modes, max 144 Hz), display 1 = external ASUS VZ24EHF 1920×1080 (86 modes, max 100 Hz). There is no hot-plug code: WndProc `0xC31B80` treats `WM_DISPLAYCHANGE` (0x7E) as a no-op and the display tables are never rebuilt.
- **Second bug in 1.0.0:** with `SetFullscreenState(TRUE, output)` disabled, the engine creates the fullscreen window on the primary monitor's coordinates (`0xC2B760` uses `GetSystemMetrics` when the monitor handle argument is 0) and never moves it to the selected output. With `DisplayIndex=1` the game stayed at 0,0..1920×1080 instead of the external monitor at `1920,0`. (In unpatched SR4, DXGI `SetFullscreenState(TRUE, output)` did that move.)

### 5.2 Implementation (same `dinput8.dll`, introduced in 1.0.1; unchanged in 1.0.2 and 1.1.0)

- Loader starts a background thread `hotplug_thread` (from `DllMain`, after the build/patches check) that waits for renderer global `0x1B6FB50` and then polls live DXGI outputs every 350 ms (`CreateDXGIFactory` → adapter 0 → `EnumOutputs(0..3)` → `GetDesc` + `GetDisplayModeList`). Topology changes are debounced over 2 identical samples (~700 ms). Active outputs must have `AttachedToDesktop`.
- On change:
  - rebuilds the game's display tables in the same format (4 entries max, up to 1000 modes): entries at `0x7A69770`, modes at `0x7A698F0`, resets `0x7A69768` to the entry array and writes display count `0x7A69764` last. So `MONITOR` and `RESOLUTIONS` in the Display menu reflect the live monitor set on next menu open (disconnected monitor disappears; with one monitor the whole `MONITOR` row is gone; reconnected monitor makes it return);
  - identifies the currently used monitor by DXGI device name (`\\.\DISPLAY1`, ...) from the renderer's display index (`renderer+0xF0`) and old topology; if it vanished (or changed index), chooses the primary output (matching `MonitorFromPoint(0,0,PRIMARY)`, else rect at 0,0, else index 0) and a target mode: same width/height/refresh as before, else the new monitor's current desktop mode (`EnumDisplaySettingsW(ENUM_CURRENT_SETTINGS)`), else 1920×1080@60, else index 0;
  - queues the switch through the game's own pending-display-change mechanism: `0x19131F0 = new display index`, `0x19131EC = new mode index`, 16-byte mode struct at `0x67F0A88` (copy of `renderer+0xF8`, byte `+4` = current fullscreen flag), clears `0x67F0A6E`, then sets `0x67F0A6D = 1`. The frame loop (`0xA0EA70 → 0xA0EB40 → renderer+0x170 (0xE4E2F0) → 0xE4FA80 → 0xE4E700`) recreates the swapchain with the new mode and moves the borderless window to the new monitor; `display.ini` is rewritten (atomic line replacement) with the new `DisplayIndex`, `ResolutionWidth`, `ResolutionHeight`, `RefreshRate`;
  - if only the display list changed while the current monitor remains (e.g., reconnecting the external monitor), the table is refreshed without switching the game (stays on primary, `DisplayIndex=0`).
- The loader also enforces window placement: every poll, when the fullscreen flag is 1, it compares the game window (`FindWindowW(L"SRE4", NULL)`) origin with the current topology rect of the renderer's display index and calls `SetWindowPos(HWND_TOP, SWP_NOSIZE|SWP_NOZORDER|SWP_NOACTIVATE)` if different. This fixes initial placement on `DisplayIndex=1` and moves the window back to primary if Windows temporarily restores it to the reconnected secondary monitor.
- Globals used (all fixed RVAs of this build): `0x1B6FB50` renderer pointer; renderer `+0xF0` display index, `+0xF4` mode index, `+0xF8` 16-byte mode struct, `+0xFC` fullscreen byte; `0x7A69764/68/70` display count/table pointer/entries; `0x7A697F0` MSAA array; `0x7A698F0` mode descriptors; `0x19131F0`/`0x19131EC` pending display/mode index; `0x67F0A88` pending mode struct; `0x67F0A6D` pending display-change flag; `0x67F0A6E` cleared with it.

### 5.3 Live tests (Acer Nitro AN515-57: DISPLAY1 internal 1920×1080, DISPLAY5 external ASUS VZ24EHF)

Real monitor detach/attach was simulated with `DisplaySwitch.exe /internal` (external monitor off, internal becomes sole display) and `DisplaySwitch.exe /extend` (restore), with the game running.

- **Game started on secondary** (`display.ini` `DisplayIndex=1`, RefreshRate=60): loader log `hotplug: fullscreen window moved to display 1 monitor at (1920,0)`; window `[1920,0,3840,1080]`, client 1920×1080, style `0x94000000`, exstyle 0; renderer `+0xF0=1`, `+0xF4=81` (1920×1080@60), `+0xFC=1`; display table count=2.
- **External monitor disconnected** (`DisplaySwitch /internal`, waited 5 s): log `hotplug: displays=1, active display 1 -> 0, mode=65 (1920x1080@60Hz) fullscreen=1 (previous monitor gone, switched to primary)`; game window `[0,0,1920,1080]`, client 1920×1080, style `0x94000000`, exstyle 0, `Responding=True`; renderer `+0xF0=0, +0xF4=65, +0xFC=1`; display table count=1 (entry mode count 66); `display.ini` rewritten to `DisplayIndex=0, ResolutionWidth=1920, ResolutionHeight=1080, RefreshRate=60`.
- **Display menu while only primary is active:** opened `Options -> Display`; the `MONITOR` row is absent (first item is `ASPECT RATIO`), resolution 1920×1080 / `FULLSCREEN` still shown.
- **External monitor reconnected** (`DisplaySwitch /extend`, waited 6 s): Windows briefly moved the window to the returning monitor; loader moved it back and logged `hotplug: fullscreen window moved to display 0 monitor at (0,0)` then `hotplug: displays=2, display list refreshed (active display 0 kept)`. Final window `[0,0,1920,1080]`, style `0x94000000`, exstyle 0, DPI 120; renderer `+0xF0=0, +0xF4=65, +0xFC=1`; display table count=2 (modes 66 + 86); `display.ini` stays `DisplayIndex=0`, RefreshRate=60.
- **Display menu after reconnect:** reopened `Options -> Display`; `MONITOR: PRIMARY` with arrows is shown again, so SECONDARY can be selected again.
- **Cleanup:** game stopped; `display.ini` restored/verified byte-identical to the original backup (SHA-256 `66DA8203DD3D801BA09CB5A894E906865271429C9D0E92D54624EEE0DB08E4AA`, `DisplayIndex=0`, `RefreshRate=60`, `Fullscreen=true`); both monitors are active again (`DisplaySwitch /extend`).

### 5.4 Notes / limitations of hot-plug handling

- The Display menu is populated when it is opened; if a monitor is plugged/unplugged while the menu is already open, close and reopen it (game core/table is updated immediately).
- If the new monitor has a different native resolution, the fallback picks the previous resolution if supported, otherwise the new monitor's current desktop mode. The borderless window uses the chosen mode's resolution at the monitor origin.
- Poll interval 350 ms + 2-sample debounce = fallback within about 1 s of the topology becoming stable; Windows itself may briefly relocate the window before the loader's placement check.
- Hot-plug thread uses additional imports `dxgi.lib` / `ole32.lib` (`CreateDXGIFactory`; `CoInitializeEx` is not required on this build). Loader log header at 1.0.1 was `loader 1.0.1`; the 1.0.1 DLL was 116,736 B, SHA-256 `84567D6D59771003D140EFC1EA874FAA4CF47381E76BA78321A702F2A02FF0CA` (superseded by 1.0.2 at 122,368 B and by 1.1.0 at 467,456 B, whose display log header reads `SR4 Alt+Tab display fix loader 1.1.0`).

## 6. Subsystem summary (for a future update)

| Area | Functions (this build) | Globals / offsets (this build) |
|---|---|---|
| `display.ini` parser/writer | `0x9A5EC0` reader, `0x9A7770` writer | config struct `0x1913020` (+0x00 w, +0x04 h, +0x11 Fullscreen, +0x16 DisplayIndex) |
| D3D11 init / swapchain | `0xE4EE70`, `0xE4F1A0`, `0xE4F7DF..0xE4F819` | — |
| SetFullscreenState calls | `0xE4F871` (init), `0xE4E890` (recreate `0xE4E700`) | — |
| Window creation | `0xC2B760` (class `SRE4`), WndProc `0xC31B80` | — |
| Runtime display apply | `0xA0EA70` → `0xA0EB40` → `0xE4E2F0` / `0xE4FA80` / `0xE4E700` | renderer `[0x1B6FB50]+0xF0/+0xF4/+0xF8/+0xFC` |
| Focus-loss handler | `0xA11E90` (deactivation block `0xA11F9C..0xA11FB3`) | `0x67F0A6D`, `0x67F0A6F`, `0x67F0A80`, `0x67F0A9E` |
| Startup fallback | `0xA12680` (check ends `0xA128ED`) | `0x1913020` |
| Display tables | built in `0xE4F1A0`; menu callbacks `0x985950`, `0x9A5B20`, `0x9A5630`; vtable wrappers `0xA10620`, `0xA10600`, `0xA10160` | `0x7A69764/68/70`, `0x7A697F0`, `0x7A698F0` |
| Pending display change | applied by frame loop (`0xA0EA70` → `0xA0EB40`) | `0x19131F0`, `0x19131EC`, `0x67F0A88`, `0x67F0A6D`, `0x67F0A6E` |

## 7. Limitations / notes

- Requires game resolution in `display.ini` equal to the monitor resolution (1920×1080 on the test PC); a smaller borderless window at another resolution would not cover the whole screen.
- The fix targets this Steam build of `sr_hv.exe`; a game update invalidates the build lock and the loader stays inactive (see section 8).
- DXVK is not needed and not installed for SR4; the game uses native D3D11.
- The 32-bit launcher `SaintsRowIV.exe` does not load this x64 DLL; only `sr_hv.exe` does.
- Test machine monitors: internal 1920×1080 (66 modes, max 144 Hz, 125% scaling, DPI 120), external ASUS VZ24EHF at (1920,0) 1920×1080 (86 modes, max 100 Hz, DPI 96).

## 8. Game update behavior / build lock (introduced in 1.0.2; unchanged in 1.1.0)

The loader uses 9 code patches (unique byte signatures) plus fixed RVAs for the display tables/renderer/pending-change state valid only for the exact `sr_hv.exe` layout analysed above. To make game updates safe, 1.0.2 adds a SHA-256 build lock. In 1.1.0 the same lock also gates the extra patch groups, the online backend (EOS IAT shim) and the Lua UI layer: on a build-lock mismatch `sr4_fix.log` logs `build lock failed: extra patches and online hooks disabled; game runs unmodified` and nothing beyond the display path is installed.

- `SR4_SUPPORTED_SHA256 = 3528a583c78fc6586ef121c15d7a0136b80c1a8c18f7003b68abaa0f1e3df20b` (self-contained SHA-256 implementation in `src/sr4_display_fix.c`; file is hashed in `DllMain` before any patching).
- Hash matches → log `build check: OK (Saints Row IV Steam app 206420 build 10919019, sr_hv.exe 1.0.7.1 ...)`, `sr_hv.exe sha256=3528... size=28780032`, patches applied 9/9, hotplug thread started.
- Any other build (Steam update, other store/version) → log:
  - `build check: UNSUPPORTED game build, sr_hv.exe sha256=<actual> size=<n>`
  - `supported build: Saints Row IV Steam app 206420 build 10919019, sr_hv.exe 1.0.7.1 (28,780,032 B, PE 2023-04-03)`
  - `expected sr_hv.exe sha256=3528a583c78fc6586ef121c15d7a0136b80c1a8c18f7003b68abaa0f1e3df20b`
  - `loader disabled: no patches applied, no hotplug thread; game runs unmodified`
  - `hotplug monitor thread: disabled (unsupported build or incomplete patches)`
  - No memory is patched and the hotplug thread is not started, so an updated game simply runs normally without the fix (no risk of shifted RVAs).
- Verified mismatch path with a test copy of the DLL whose expected hash was deliberately altered: game launched normally (unmodified fullscreen: style `0x14000000`, exstyle 8, `D3DProxyWindow` present), log showed actual hash `3528A583...`, no patches, hotplug disabled.
- Verified final 1.0.2 on the supported build (1.0.2 history; the display path is unchanged in 1.1.0, which was verified offline only — see section 10.10): log `build check: OK`, `patches applied: 9/9`, `hotplug monitor thread: started`; quick `DisplaySwitch /internal` + `/extend` with the game on primary logged `displays=1 ... display list refreshed` and `displays=2 ... display list refreshed`; `display.ini` stayed byte-identical to the original backup.

To support a future updated `sr_hv.exe`: re-verify the 9 display patch signatures and the game-global RVAs for the new binary, update `SR4_SUPPORTED_SHA256` and `SR4_BUILD_LABEL` in `src/sr4_display_fix.c` (and the constants in `tools/verify_build.py`), bump `SR4FIX_VERSION` (`src/sr4_display_fix.c`) and `LOADER_VERSION` (`tools/verify_build.py`), re-verify the 10 extra patch patterns/RVAs in `src/sr4_extra_patches.c` and the EOS IAT RVAs in `src/sr4_eos_imports.h` and the Lua UI RVAs/signatures in `src/sr4_ui.c` (regenerating `src/sr4_ui_lua_data.c` if needed), rebuild and re-test. The full procedure is in [`UPDATING_FOR_NEW_GAME_BUILD.md`](UPDATING_FOR_NEW_GAME_BUILD.md) (note: that guide currently documents the 1.0.x display fix RVAs; the 1.1.0 online/UI offsets must be re-located in the same way).

## 9. Source, build and verification artifacts

- `src/sr4_display_fix.c` — loader core and 1.0.x display fix (version 1.1.1; display path unchanged from 1.0.2): DLL proxy/`DirectInput8Create` forwarder, SHA-256 build lock, nine display patches, hot-plug thread, `DllMain` orchestration.
- `src/sr4_config.c/.h`, `src/sr4_log.c/.h`, `src/sr4_online.c/.h`, `src/sr4_extra_patches.c/.h`, `src/sr4_iat.c/.h` — 1.1.x support modules: `sr4fix.ini` parser/defaults, auto-create of the default template, `sr4_config_get/set/save` string API with line-preserving atomic save, `sr4_fix.log` writer, online backend selection, the 3 extra patch groups (10 patches), main-module IAT lookup/interposition. `src/sr4_hooks.c/.h` — generic 14-byte inline-detour helper, compiled but unused by shipped features.
- `src/sr4_eos_imports.h` (generated table), `src/sr4_eos_handlers.h`, `src/sr4_eos_internal.h`, `src/sr4_eos_shim.c/.h`, `src/sr4_eos_ident.c`, `src/sr4_eos_core.c`, `src/sr4_eos_sessions.c`, `src/sr4_eos_social.c`, `src/sr4_eos_p2p.c` — EOS-layer shim: 92 EOS IAT wrappers and install/rollback, identity handles/codec, callback queue and pending table, sessions/search/invites, presence/friends/userinfo, P2P queues.
- `src/sr4_steam.c/.h`, `src/sr4_steam_imports.h`, `src/steam_abi.h` — Steamworks layer: lazy resolution of 77 exports from `steam_api64.dll`, lobbies/friends/P2P (`ISteamMatchmaking` v009, `ISteamNetworkingSockets` v012, `ISteamNetworkingUtils` v004, `ISteamFriends` v017, `ISteamUser` v021, `ISteamUtils` v010, `ISteamApps` v008) and flat-C Steamworks ABI structs/constants.
- `src/sr4_ui.c/.h`, `src/sr4_ui_lua_data.c/.h` (generated) — Lua UI layer: `luaL_loadbuffer` detour, 8 embedded patched interface scripts, 12-function `sr4fix_*` bridge (Steam friends/join/invite, Steam/Epic overlay triggers, `sr4fix_cfg_get/set`, `sr4fix_label` VINT wide-blob encoder), STEAM-only `game_is_pc_epicstore` patch.
- `tests/test_core.c` — offline unit tests for config (default template auto-create, create-only-once, get/set/validation, in-place save preserving comments/unknown keys, duplicate removal, missing-key append, aliases), online backend and IAT helpers (`RESULT: ALL OK`).
- `tests/test_shim.c` — offline unit tests for the EOS shim + Steam layer (`RESULT: ALL OK (190 ok, 0 failed)`), including callback layouts/ring-tail zeroing and the Shutdown/Release/Platform_Create lifecycle.
- `tests/test_ui.c` — offline unit tests for the UI layer helpers: all 8 chunknames, strict decimal/connect-string parsing, safe install-failure path on a non-game module in all backend values, CGameID AppID mask, VINT label encoder (`117 ok, 0 failed`).
- `tools/lua_ui/patch_lua.py` — exact-once Lua UI patcher and `src/sr4_ui_lua_data.c/.h` generator; `tools/lua_ui/mock_env.lua`, `tools/lua_ui/test_ui_mock.lua`, `tools/lua_ui/test_ui_mock.py` — Lua 5.1 mock UI harness (lupa; `25/25 scenarios, 400 checks`); `tools/lua_ui/patched/*.lua` — generated patched scripts for review.
- `build.ps1` — reproducible MSVC x64 build and release ZIP packer. Compiles all 16 `src\*.c` (including the generated `src\sr4_ui_lua_data.c`) with `/W4 /O2 /MT /LD /D_CRT_SECURE_NO_WARNINGS /Brepro` and links `user32.lib dxgi.lib ole32.lib`. Output `dist\dinput8.dll` 502,784 B, SHA-256 `0BDA445ACC555FE9223BC21BDF9C7606AA2DAF8576444D090479867733D4F8D4` (with the current MSVC toolchain); `dist\SR4_AltTab_Fix.zip` about 190 KB (the archive's exact size and SHA-256 depend on the line endings of the packaged text files).
- `tools/verify_build.py` — verifies `sr_hv.exe` SHA-256/size/PE fields and all 19 patch sites (9 display + 4 stability + 3 loading + 3 loading_async: unique match, original bytes, expected RVA, no overlap with each other or with the EOS IAT range `0x1400110`–`0x14003E8`); on the supported build prints `PASS` for every site and `RESULT: OK - this sr_hv.exe matches SR4 Alt + Tab + Online Fix loader 1.1.1; all 19 patch sites verified.`
- `tools/probe_sr4.py` — runtime window/display/global probe used during verification.
- `SUPPORTED_BUILD.txt` — machine-readable summary of the supported build, loader hashes, patch RVAs/globals and test environment.
- `CHANGELOG.md`, `docs/NEXUS.md`, `docs/STEAM_GUIDE.md`, `README.md`, `release/README.txt` — user/developer/mod-portal documentation.
- Companion design/implementation report (working environment, outside this repository): `D:\sr4-re\reports\online_fix_design.md` — online backend design, patch manifest analysis, test plan and mode/UI/overlay/DLC analysis.
- Original `display.ini` backup SHA-256 `66DA8203DD3D801BA09CB5A894E906865271429C9D0E92D54624EEE0DB08E4AA` (kept unchanged after tests).

## 10. Online fix + UI + patch groups (1.1.0)

Version 1.1.0 keeps the 1.0.x display fix unchanged and wraps it in a larger loader: a Steam-native online backend (or real EOS passthrough), a mode-aware Lua UI layer, three extra patch groups and a second log. Everything is still runtime-only and gated by the same SHA-256 build lock; `sr_hv.exe`, `EOSSDK-Win64-Shipping.dll` and all other game files stay untouched on disk. Nothing in this section has been live-tested on a running game yet (see 10.10).

### 10.1 Loader initialization order (`src/sr4_display_fix.c` `DllMain`)

1. Open `sr4_fix.log` (`sr4_log_open`), load `sr4fix.ini` (`sr4_config_load`; defaults on any error), write the banner `===== SR4 Alt+Tab + Online Fix loader 1.1.0 (pid N) =====` and the `config:` line.
2. Existing display path: DPI awareness, `sr4_display_fix.log` header/version line, SHA-256 build lock, nine display patches, hot-plug start/disable.
3. Only if the build lock matched (`g_build_ok`): log `display patches: ...`, apply the extra patch groups, select the online backend and install the EOS IAT shim (STEAM mode only; rollback switches to passthrough), then call `sr4_ui_install()` in both modes.
4. Log `loader init complete`. On a build-lock mismatch `sr4_fix.log` logs `build lock failed: extra patches and online hooks disabled; game runs unmodified` — no extra patches, no IAT hooks, no UI layer.

`sr4fix.ini` sits next to `sr_hv.exe` and is optional (missing file or keys → defaults; unknown keys/sections ignored; file ≤ 64 KiB; `;`/`#` comments, including inline; sections/keys case-insensitive; never written by the mod):

| Section | Key | Default | Accepted / effect |
|---|---|---|---|
| `[online]` | `mode` | `auto` | `auto` = Steam-native shim on Steam launches, real EOS otherwise; `steam` (aliases `steam-native`, `steam_native`) = force shim (Steam ↔ Steam only); `eos` (aliases `epic`, `crossplay`) = force real EOS passthrough (required for Steam ↔ Epic crossplay); anything else → `auto`. |
| `[patches]` | `stability` | `1` | 4 stability patches (default on). |
| `[patches]` | `loading` | `0` | 3 scheduler/join/thread `Sleep(1/2)` → `Sleep(0)` patches (opt-in). |
| `[patches]` | `loading_async` | `0` | Experimental overlapped-cfile set 1A, 3 patches all-or-nothing (opt-in, medium risk). |
| `[patches]` | `diagnostics` | `0` | Parsed and logged; no hook consumer in 1.1.0. |
| `[log]` | `verbose` | `0` | `1` adds `[DBG]` DEBUG lines to `sr4_fix.log`. |

Booleans accept `1/true/yes/on` and `0/false/no/off` (first character `1/t/T/y/Y` → 1, `0/f/F/n/N` → 0, otherwise exact `on`/`off`; anything else keeps the default).

### 10.2 Backend selection (`src/sr4_online.c`)

The backend is decided once at DLL load (before any game code or EOS/Steam init) and stored in `g_sr4_backend`; the only later change is the IAT-install rollback to passthrough. Implemented rule order:

1. `mode=steam` → STEAM (`sr4fix.ini mode=steam`).
2. `mode=eos` → PASSTHROUGH (`sr4fix.ini mode=eos`).
3. Epic launcher markers in the command line (`-epicapp=`, `-epicenv=`, `-epicportal`, `-epicuserid=`, `-epicsandboxid=`, `-epicusername=`, `-epiclocale=`, `-AUTH_TYPE=`, `-AUTH_LOGIN=`, `-AUTH_PASSWORD=`, `-AUTH_SESSION=`, case-insensitive, at string start or after whitespace/quote/tab) → PASSTHROUGH (`auto: Epic launcher command-line markers`).
4. Steam launch environment (`SteamClientLaunch=1`, `SteamGameId=206420`, `SteamAppId=206420`, or non-empty `SteamClientDll`/`SteamClientDll64`) → STEAM (`auto: Steam launch environment`).
5. Otherwise → STEAM (`auto: no Epic markers (default Steam-native)`).

Startup logs `online: backend=<steam-shim|eos-passthrough> (<why>)` and `online: detection: SteamClientLaunch=… SteamGameId=… SteamAppId=… SteamClientDll=… epic_cmdline=… steam_api64_present=… config=…(loaded=…)`. `steam_api64.dll` is only probed with `GetFileAttributesW` and noted (`online: WARNING steam_api64.dll missing next to sr_hv.exe; Steam-native mode will fail login cleanly`); it does not change the backend.

### 10.3 Steam-native EOS shim (STEAM mode)

Three layers, no game files changed, no worker threads created by the shim:

- **Layer 1 — EOS IAT interposer (`src/sr4_eos_shim.c`, `src/sr4_eos_imports.h`, `src/sr4_iat.c`).** At DLL load each of the 92 `EOSSDK-Win64-Shipping.dll` import slots of `sr_hv.exe` (IAT RVAs `0x1400110`–`0x14003E8`, generated X-macro table `X(name, kind, iat_rva)`) is validated (import present, found RVA equals expected RVA, non-null target) and rewritten under `VirtualProtect` + `InterlockedExchangePointer` to a `wrap_<name>` C wrapper that forwards the eight register arguments to `sh_<name>`. Install is all-or-nothing: any missing/mismatched/empty slot rolls back every slot and switches the process to real EOS passthrough (`online: Steam shim unavailable (incomplete EOS IAT hook); switching to real EOS passthrough`). The real `EOSSDK-Win64-Shipping.dll` stays loaded and untouched; only the 92 static imports of `sr_hv.exe` are interposed.
- **Layer 2 — EOS semantics (`src/sr4_eos_ident.c`, `sr4_eos_core.c`, `sr4_eos_sessions.c`, `sr4_eos_social.c`, `sr4_eos_p2p.c`).** One in-process fake EOS universe: static fake platform/interface tokens (`PLAT`, `HAUT`, `HCON`, `HUI0`, `HFRI`, `HPRE`, `HUSR`, `HP2P`, `HACH`, `HSES`), an interned identity pool (`SR4_IDENT_MAX 2048`, magic `SID1`), a 512-entry callback ring (payload ≤ 112 B), a 48-entry pending-operation table with 10 s timeout, session/search/details state (16 attributes, search ≤ 50 results), presence/friends/userinfo state and P2P receive queues (global 4096 packets / 1 MiB, per-peer 256 packets / 256 KiB, payload ≤ 0x400). `EOS_Initialize` returns success and `EOS_Platform_Create` returns the fake platform, so the game proceeds to its own `SteamAPI_Init`.
- **Layer 3 — Steamworks backend (`src/sr4_steam.c`, `src/sr4_steam_imports.h`, `src/steam_abi.h`).** Lazily resolves 77 Steam exports from the already-loaded `steam_api64.dll` (`GetModuleHandleA` + `GetProcAddress`) and binds `ISteamMatchmaking` v009 (lobbies, search, invites), `ISteamNetworkingSockets` v012 (Steam Datagram Relay P2P: `CreateListenSocketP2P(ns, 1, 1, &opt)` on virtual P2P port 1 with `SymmetricConnect`, poll group, `ConnectP2P(..., 1, 1, &opt)` per peer, per-peer channels, framing/reliability/send queues), `ISteamNetworkingUtils` v004 (relay network access, NAT type), `ISteamFriends` v017 (friends, persona, rich presence), `ISteamUser` v021, `ISteamUtils` v010 and `ISteamApps` v008. State machine `UNINIT → WAIT → READY | FAILED`: wait for `GetHSteamPipe`/`GetHSteamUser` (20 s) and `BLoggedOn` + `GetSteamID` (10 s); on READY create the listen socket/poll group, call `InitRelayNetworkAccess`, register callbacks and log `steam shim: ready (appid 206420, local <steamid>, running=…)`. The shim never calls `SteamAPI_Init`/`Shutdown`/`RunCallbacks` — the game owns Steam init and callback pumping. If Steam is missing, has missing exports, or never becomes ready, pending EOS operations complete with `rc = 14` (not signed in) through the normal callback queue and the game stays cleanly offline.
- **Identity codec.** EOS `ProductUserId`/`EpicAccountId` handles are 8-byte pointers into the intern pool. A 32-hex-character ID encodes `high64 || low64`, where `low64` = SteamID64 and `high64 = mix64(low64 ^ tag)` (SplitMix64-style mix; tags `0x50554944` "PUID" and `0x45504943` "EPIC"). Decoding accepts it only when `low64` is a valid SteamID64 and the mix matches; other non-empty ≤ 32-char strings are interned as opaque handles (steamid 0) rather than rejected. Local PUID and EpicAccountId are derived from the local SteamID64.
- **Callback queue and tick order.** All async EOS completions are pushed to the ring and invoked only from the game's `EOS_Platform_Tick` (never inline): `sr4_steam_tick()` → `sr4_steam_poll()` → `sr4_eos_core_service()` (pending ops: `rc 0` on READY, `rc 14` on FAILED/timeout) → `sr4_eos_social_service()` → `sr4_cb_drain()` (snapshot of the queue at drain start; callbacks queued during a drain run on the next tick; callbacks run outside all locks). `EOS_Platform_Shutdown`/`Release` close the queue, clear pending state and tear down sessions/social/P2P/Steam state so no callback fires after release. Because the game calls `SteamAPI_RunCallbacks` after `EOS_Platform_Tick` in its tick, Steam events produced by `RunCallbacks` are processed on the following `EOS_Platform_Tick`.
- **Handled EOS surface.** Auth/Connect login/link/create-user (Steam identity is the local account; synthetic auth token `steam-ticket-<steamid>` handed to the game, never logged), sessions/lobbies (create/update/destroy, search, join/leave, invites, session attributes, rich presence `connect = -connect-lobby=0<PUID>`), presence/friends/userinfo/external-account mapping, achievements and P2P (8 handlers + notifications; static `CHAT` socket plus 16-entry socket ring). `GetDesktopCrossplayStatus` returns `rc = 0` / `*OutStatus = 0`, which makes the game's cross-play invite dialog timer (`0x99A390`) skip its EOS prompt. `UI_AddNotifyDisplaySettingsUpdated` never fires in shim mode (the real Steam overlay is independent of it; EOS display-settings overlay updates are not signalled).

### 10.4 Passthrough mode

In PASSTHROUGH mode (Epic launch or `mode=eos`) the shim is never entered: the 92 EOS IAT slots are not touched, no wrapper is installed, and the original Re-Elected EOS stack (real `EOS_Initialize`/`Platform_Create`, Epic friends, invites, EOS lobbies/P2P, `UI_AddNotifyDisplaySettingsUpdated`, Epic overlay Shift+F3) runs exactly as in the unmodified game. The loader still applies the display patches and the configured extra patch groups. On a Steam launch with `mode=eos` the game still calls `SteamAPI_Init` itself (Steam overlay/Shift+Tab and the Steam friend bridge remain available) while online traffic goes through real EOS.

### 10.5 Crossplay (Steam ↔ Epic) and why modes are per launch

EOS is the only transport shared by Steam and Epic players. Working combinations in 1.1.0: Steam-native ↔ Steam-native; Epic ↔ Epic (passthrough); Steam `mode=eos` ↔ Epic; Steam `mode=eos` ↔ Steam `mode=eos`. A Steam-native player cannot see or join an Epic/EOS-mode player and vice versa — expected by design, not a bug. Full dual-stack/hybrid operation is blocked by single-process state: one 92-slot EOS IAT and one EOS init/interface set, one set of platform/identity globals, one callback queue drained only from `EOS_Platform_Tick`, one session/P2P state, one backend decision at DLL load (the IAT is patched only in STEAM mode, so shim and real EOS calls cannot coexist), and the Epic overlay needs real EOS Auth. The mode is therefore chosen per launch (`mode=auto` on Steam = Steam-native; Epic launch or `mode=eos` = real EOS) and cannot be switched from the Network menu without restarting the game; the inactive channel shows a notice with instructions.

### 10.6 Mode-aware Lua UI layer (`src/sr4_ui.c`, `src/sr4_ui_lua_data.c`, `tools/lua_ui/patch_lua.py`)

The shipped Steam executable carries the cross-build Epic-flavoured Lua UI (`game_is_pc_epicstore()` returns true), so 1.1.0 substitutes eight interface scripts in memory and adds a small native bridge:

- **`luaL_loadbuffer` detour.** `sr4_ui_install()` verifies the PE `SizeOfImage` guard and the 36-byte wrapper at RVA `0xD04110`, then patches it with a 5-byte `E9 rel32` jump to `ui_lua_loadbuffer_hook` (14-byte `FF 25` absolute fallback if the DLL is mapped out of rel32 range), with write read-back and restore on failure. The hook re-implements the wrapper via `lua_load` (`0xD02200`) and the `LoadS` reader (`0xD03240`). If the wrapper bytes, an embedded script, or the write verification fails, the game is left unmodified (`ui: FAILED (...); UI left unmodified`).
- **Script substitution.** If the chunkname basename matches one of 8 embedded patched scripts (case-insensitive, optional `.lua`, path prefixes ignored), Lua is fed the patched source from `src/sr4_ui_lua_data.c` (generated by `tools/lua_ui/patch_lua.py` from exact-once patches to the extracted originals) while the original chunkname pointer is preserved — the engine's `_PrepareForDynamicGlobals`/`_DynamicGlobalsLoadComplete` key on it and globals still land in the real per-script dynamic table. Scripts: `main_menu_common`, `pause_menu_common`, `main_menu_coop_top`, `main_menu_coop`, `pause_invite_friends`, `pause_co_op_menu`, `pause_options_display_cal`, `game_lobby`.
- **What the patched scripts do.** `main_menu_coop_top.lua` adds separate Steam and Epic online rows (next to the untouched System Link row) with mode-aware notices/tooltips (an inactive channel explains how to change `mode` and restart); `main_menu_coop.lua` matches the header to the chosen channel; `pause_invite_friends.lua` and `game_lobby.lua` present merged, sorted, deduplicated Steam + Epic friend/invite rows (labels `[Steam]` / `[Epic]` only when both channels are present), with per-channel invite/join routing; `pause_co_op_menu.lua` forces the invite-list operation before opening the invite screen; `pause_options_display_cal.lua` completes a deferred Steam join; `main_menu_common.lua`/`pause_menu_common.lua` carry the shared `Sr4_*` helpers (shared state in `Sr4_state`). Scripts stay Lua 5.1 without string/table/math libraries (the game opens only the base library plus custom bindings) and never edit game files.
- **Bridge (`sr4fix_*`).** Seven C closures are registered raw into the chunk's globals via `lua_rawset` (RVA `0xD028A0`) at `LUA_GLOBALSINDEX` (`-10002`) on every matched-script load — bypassing the engine's `__newindex` metatable so they are not put into a dynamic table that unloads with the screen, and re-registered on every load so they survive screen reloads and Lua-state recreation: `sr4fix_is_steam_mode`, `sr4fix_steam_available`, `sr4fix_steam_friend_count`, `sr4fix_steam_friend(i) -> name, tag_decimal, online, playing, joinable, has_connect`, `sr4fix_steam_invite(tag)`, `sr4fix_steam_can_join(tag)`, `sr4fix_steam_join(tag)`. SteamID64 values are passed as decimal strings (they exceed the 2^53 Lua double range). The bridge lazily resolves `ISteamFriends`/`ISteamUser` exports from `steam_api64.dll` (`SteamFriends_v017`, `SteamUser_v021`), reads persona name/state, `GetFriendGamePlayed` (appid 206420), and rich presence `"connect"`; EOS `ProductUserId` parsing/validation goes through the main executable's EOS IAT slots (cached at install: the shim wrappers in STEAM mode, the real EOS exports in passthrough), and the local PUID is read from `g_local_puid` (RVA `0x63CB6C0`).
- **Steam invite and join.** `sr4fix_steam_invite(tag)` calls `ISteamFriends::InviteUserToGame(friend, "-connect-lobby=0<localPUID>")`. `sr4fix_steam_join(tag)` re-reads the friend's `"connect"` rich presence, parses `-connect-lobby=<flag><32-hex PUID>` (flag = `1` only when the character before the PUID is `'1'`, otherwise `0`), validates the PUID handle, and calls the game's pending-join helper `0x999AE0(NULL, hostPuid, flag)` — the same path as the game's own Steam `GameRichPresenceJoinRequested` handler — mirroring the `connect` string published by the game's presence publisher. Epic rows keep the native EOS invite/join calls.
- **`game_is_pc_epicstore` patch (STEAM only).** In STEAM mode the single immediate of `game_is_pc_epicstore` (RVA `0x4F0830`, byte at `0x4F083F`: `mov edx,1` → `mov edx,0`) is changed so the function pushes boolean false and the UI takes the Steam branches; in passthrough mode it is left untouched (`ui: game_is_pc_epicstore left unchanged (EOS passthrough mode)`) and the bridge reports EOS mode. A patch failure (unexpected bytes/VirtualProtect/write verification) is logged and non-fatal — the scripts still load.
- **Overlays.** No custom overlay rendering or overlay-binding hooks are added: the game itself calls `SteamAPI_Init`, so the real Steam client overlay (Shift+Tab) is available on Steam launches in both STEAM and `mode=eos`; the Epic overlay (Shift+F3) comes from the real EOS SDK in passthrough mode. On a Steam launch with `mode=eos` both overlays coexist. In STEAM mode no real EOS is initialised, so the Epic overlay is not available.

### 10.7 Extra patch groups (`src/sr4_extra_patches.c`)

Ten more `.text` patches in three independently gated groups, on top of the nine unchanged display patches. Each group is verify-all-then-write (unique byte pattern, exact expected bytes, all site addresses recorded before any write, then `VirtualProtect(PAGE_EXECUTE_READWRITE)` + `CopyMemory` + restore + `FlushInstructionCache`); a failed group writes nothing and logs `patches[<group>]: group disabled (verification failed at '<name>')`. Disabled groups log `patches[<group>]: disabled by config`. Extra groups never disable the display patches, the hot-plug thread, other groups or the online backend, and all are gated by the build lock.

| Group | Default | Patch name | Site RVA | Original → replacement | Meaning | Risk |
|---|---|---|---:|---|---|---|---|
| `stability` (4) | on (`stability=1`) | `watchdog_a_timeout_120s` | `0x5B3651` | `20 4e 00 00` → `c0 d4 01 00` | `add eax,0x4E20` → `0x1D4C0`: partner watchdog A 20 s → 120 s | Low |
| | | `watchdog_b_timeout_120s` | `0x5BA2A2` | `20 4e 00 00` → `c0 d4 01 00` | same immediate for watchdog B event `0x800`: 20 s → 120 s | Low |
| | | `presence_timer_1000ms` | `0x99C76C` | `b8 0b` → `e8 03` | `mov edx,0xBB8` → `mov edx,0x3E8`: presence/joinability refresh 3000 → 1000 ms | Low |
| | | `connect_retry_10000ms` | `0x99A197` | `20 4e 00 00` → `10 27 00 00` | `mov edx,0x4E20` → `mov edx,0x2710`: Connect_Login retry 20000 → 10000 ms | Low |
| `loading` (3) | off (`loading=0`) | `scheduler_poll_sleep0` | `0xC2A972` | `01` → `00` | `Sleep(1)` → `Sleep(0)` (scheduler poll) | Low |
| | | `scheduler_join_sleep0` | `0xC2FB24` | `02` → `00` | `Sleep(2)` → `Sleep(0)` (scheduler join) | Low |
| | | `thread_join_sleep0` | `0xC2FE63` | `02` → `00` | `Sleep(2)` → `Sleep(0)` (thread join) | Low |
| `loading_async` (3) | off (`loading_async=0`) | `cf_open_overlapped_flag` | `0xC09676` | `00` → `40` | `CreateFileA` flags `0x80` → `0x40000080` (adds `FILE_FLAG_OVERLAPPED`) | Medium |
| | | `cf_open_overlapped_mirror` | `0xC09682` | `00` → `40` | `[cfile+8]` mirror `0x80` → `0x40000080` | Medium |
| | | `cf_read_pool_force_pool` | `0xC09917` | `0f 84 0f 03 00 00` → `90`×6 | NOP the conditional jump bypassing the read-pool path | Medium |

`stability` is the only default-on group (watchdog notifications are non-fatal and give lagging partners/loading stalls time; the 1 s presence refresh keeps joinability fresher; the 10 s connect retry shortens transient-failure waits). `loading` and `loading_async` are opt-in and have not been benchmarked or live-tested: `loading` busy-polls briefly during scheduler/join; `loading_async` (experimental set 1A, all three or none — the mirror pattern window contains the flag byte, which is why sites are recorded before writing) changes every `cf_open` handle to overlapped and forces the read-pool path, so file formats (append/writes, loose files, compressed VFS, EOF) and DLC mission loads must be A/B tested before enabling. Other research-manifest items (always-return watchdogs, P9/P5, code-cave trampolines, null guards, timer seed, world-texture repair, P0 diagnostic hooks) are not implemented in 1.1.0; `src/sr4_hooks.c` provides a generic inline-detour helper that no shipped feature calls, and `diagnostics` has no consumer.

### 10.8 Logging

- `sr4_display_fix.log` — unchanged 1.0.x format/logic; only the version line now reads `SR4 Alt+Tab display fix loader 1.1.1`. Still records DPI, build check, the 9 display patches and hot-plug/placement events (`patches applied: 9/9`, `hotplug monitor thread: started`).
- `sr4_fix.log` — new append-only log next to `sr_hv.exe`, written by `src/sr4_log.c`; banner `===== SR4 Alt+Tab + Online Fix loader 1.1.1 (pid N) =====`; every line `[HH:MM:SS.mmm][pid:tid][INF|DBG] message` (INFO always, DBG only with `verbose=1`). The config line includes `created=0|1` (1 = default `sr4fix.ini` written at this launch). Covers config, extra patch groups (`patch '<name>': applied at rva 0x…`, `patches[<group>]: N/N applied`), backend selection/detection, EOS shim install, online state (`steam shim: ready ...`), UI layer events (`ui: luaL_loadbuffer detour active at rva 0xd04110 ...`, `ui: game_is_pc_epicstore patched to false ...`, `ui: sr4fix_* bridge ready ...`). Auth ticket bytes/tokens are never logged (the synthetic `steam-ticket-<steamid>` wrapper is not logged either); no network telemetry — logs are local files only.

### 10.9 DLC

Untouched. No DLC VPP/precache/`misc_tables\dlc_frameworks.xtbl`/save/entitlement file is modified, no DLC ownership check is added or bypassed, and the mod does not patch or hook `game_check_coop_dlc` (`0x4EF320`) or any DLC EOS API; the shim interposes only the 92 generic imports, none of which are Ecom/Entitlements APIs, and session attributes carry no `dlc_mask`. The single build-locked `sr_hv.exe` serves every DLC ownership state. Playing DLC content (including DLC missions) still requires the DLC to be present in the hosting/playing player's install.

### 10.10 Verification status and open risks

Verified offline on 2026-12-21 (no game launch with the 1.1.0 DLL was possible in this environment):

A follow-up static review of the shim/Steam/UI-bridge code (`D:\sr4-re\reports\shim_followup_review.md`, 2026-12-21) was applied before this build: (a) `game_lobby_button_a` now routes Steam rows (which carry no `on_select`) to `game_lobby_invite_friend()`, fixing the lobby Invite Friends flow in Steam-only and merged lists; (b) `EOS_Auth_Logout` and `EOS_Connect_UnlinkAccount` callbacks use the full 0x18-byte SDK layout (`LocalUserId@0x10`, local EpicAccountId / ProductUserId) and `sr4_cb_push` zeroes the ring-slot tail; `Auth_DeletePersistentAuth` (0x10) and `Connect_LinkAccount` (0x18, PUID@0x10) were confirmed correct; (c) `EOS_Shutdown` now runs the sessions/social/P2P teardowns plus `AuthExp` reset, the teardowns clear all remaining per-instance state (details cache, notification registrations, UI-event sequence, submit modification, pending ops, callbacks, ids, interfaces, list owner), and `EOS_Platform_Create` calls `sr4_steam_on_platform_create()` to clear the one-way teardown latch (no "zombie READY" completion after `Shutdown`/`Release` → `Create`); (d) the UI bridge's friend "playing" filter takes the AppID from `ISteamUtils::GetAppID()` with 206420 as fallback. The review also re-checked and left unchanged: native `invite_flags == nil` (nil-guarded by the list renderer), `game_check_coop_dlc` (native predicate, no shim involvement), the 7-function Lua bridge contract, the invite connect-string flag `'0'`, `SOCIAL_BACKEND` forwarding, `STEAM_CAN_JOIN` `ValueType` 3, `CopyPresence` omitting the joinable record when non-joinable, and the 1-frame Steam callback latency (inherent to the `EOS_Platform_Tick` → `SteamAPI_RunCallbacks` order). Items the review marked as needing live instrumentation (`coop_list_responder` op→branch mapping, the `game_check_coop_dlc` predicate value, the `[joinMsg+0x38]` flag consumer, crossplay lobby visibility, `STEAM_CAN_JOIN` join-from-list, presence round-trip, `GetAppID` resolution and tick-order counters) are listed in the report and remain part of the live test matrix below.

- `build.ps1` compiles all 16 `src\*.c` (including generated `src\sr4_ui_lua_data.c`) clean with MSVC x64 `/W4`, links `user32.lib dxgi.lib ole32.lib`, and produces `dist\dinput8.dll` 467,456 B (SHA-256 `972F33AE4E5A8210E912C953EC512695DFEB4FBA43A4A17B1C6B91AA317F8AB6`) and `dist\SR4_AltTab_Fix.zip` (about 180 KB; exact size/SHA-256 depend on packaged text line endings).
- `tools/verify_build.py` on the installed `sr_hv.exe`: fingerprint pass and **19/19 patch sites verified** (9 display + 4 stability + 3 loading + 3 loading_async), no overlap with each other or with the EOS IAT (`0x1400110`–`0x14003E8`); prints `RESULT: OK - this sr_hv.exe matches SR4 Alt+Tab + Online Fix loader 1.1.0; all 19 patch sites verified.`
- `test_core`: ALL OK (config, backend selection, IAT helpers). `test_shim`: ALL OK, 190 checks (identity codec, callback queue, async auth/connect READY/timeout → rc 0/14 paths, `ByteArray_ToString`, P2P queues/notifications/known-peer set, presence, `GetDesktopCrossplayStatus` 0/0, sessions/social/search, external-account mapping). `test_ui`: 95 ok, 0 failed (all 8 chunknames, strict decimal/connect parsing, CGameID AppID mask, safe behaviour on a non-game exe in all three backend values, idempotent install failure).
- Lua 5.1 mock UI harness (`tools/lua_ui/test_ui_mock.py`, lupa): 21/21 scenarios, 282 checks (top-menu rows, tooltips/notices, merged/sorted friend lists, invite/join flows, lobby invite view, deferred Steam join, pause co-op operation); embedded Lua data matches `patch_lua.py` output. Patch simulations (`sim_extra_patches.py`, `07_manifest_sim.py`) pass.

**Not live-tested — still required:** two-account co-op testing of Steam-native ↔ Steam-native, Epic ↔ Epic, Steam `mode=eos` ↔ Epic and Steam `mode=eos` ↔ Steam `mode=eos` (login, lobby create/search/join, invites, join-in-progress, mission completion, disconnect/rejoin); overlay checks (Steam Shift+Tab, Epic Shift+F3 on Epic and on Steam `mode=eos`, both overlays coexisting on Steam `mode=eos`); real chunkname pointers/Lua states for the `luaL_loadbuffer` detour and the `game_is_pc_epicstore` flip; merged-list row routing through the native checks. Open live risks: the `connect` flag byte parsed from Steam rich presence (`-connect-lobby=0<PUID>`, flag `'1'` vs other) and whether `0x999AE0` accepts the flag identically to the game's own 337 handler; callback timing — Steam callbacks produced by `SteamAPI_RunCallbacks` are processed on the next `EOS_Platform_Tick`, and EOS callbacks only from `EOS_Platform_Tick`, so one-frame-late completions must not stall the Lua validator spins; Steam shim behaviour when Steam is absent/slow (must settle offline with `rc = 14`); missing `UI_AddNotifyDisplaySettingsUpdated` in shim mode; the opt-in `loading`/`loading_async` groups (unbenchmarked, medium risk). Report mismatches with `verbose=1` and `sr4_fix.log`.

### 10.11 Follow-up 1.1.1 — invite split, overlays, Unicode labels, auto-created/in-game config

Version 1.1.1 (2026-12-21) addresses the first live `mode=eos` test feedback on 1.1.0. Display fix, build lock, EOS shim, Steam layer, 19 patch sites and all DLC behaviour are unchanged; only `sr4_config.c/.h`, `sr4_ui.c/.h` (bridge), `sr4_display_fix.c` (version string + config log `created=%d`) and the Lua UI patches (`tools/lua_ui/patch_lua.py` -> regenerated `sr4_ui_lua_data.c/.h`) changed.

**Separate Steam / Epic invite entries (`pause_co_op_menu.lua`).** In the in-game co-op options (co-op not started, PC only) the single `Invite_button` row is replaced by two explicit `TYPE_BUTTON` rows: `ID_INVITE_STEAM = 8` ("INVITE STEAM FRIENDS") and `ID_INVITE_EPIC = 9` ("INVITE EPIC FRIENDS"). The Steam row is shown when `Sr4_is_steam_mode()` or `Sr4_steam_available()`; the Epic row is hidden in Steam mode; both rows carry `disabled/toggle_disabled = not game_is_joinable()`. Non-PC platforms keep the original `Invite_button` (`ID_INVITE`). `pause_co_op_menu_button_a` routes the Steam row (network + signed-in checks, no EOS service requirement) and the Epic row (original `game_is_connected_to_network` / `game_is_connected_to_service` / `game_is_signed_in` checks) to `COOP_INVITE_LIST` with `Sr4_state.invite_channel = "steam" | "epic"` before pushing `pause_invite_friends`; the legacy `ID_INVITE` path sets the channel via `Sr4_invite_channel()`. `Sr4_invite_channel()` gives the explicit channel when valid for the current mode and otherwise falls back to mode / `Sr4_state.coop_channel` (the `pause_menu_common_open_invite` path). `pause_invite_friends_init` / `do_responder` then use the channel: Epic invites call the native `coop_list_responder` (EOS mode + `game_is_pc_epicstore()==true`) and never append Steam rows; Steam invites skip the native responder and append only Steam friends (`merge_labels=false`, no suffix); `COOP_ONLINE_JOIN_LIST` still requests the native list and appends Steam rows with `merge_labels=true` (parenthesised suffixes only when both channels are present); `COOP_SYSLINK_JOIN_LIST` is unchanged. The lobby invite sub-view (`game_lobby`) still merges both channels (`merge_labels = game_is_pc_epicstore()==true`).

**Headers and automatic overlays.** For `COOP_INVITE_LIST` the `pause_invite_friends` header (`vdo_cell_title:set_text` -> `vint_set_property(text_h, "text_tag", ...)`) is set to the plain-text strings `INVITE STEAM FRIENDS` / `INVITE EPIC FRIENDS` (unknown `text_tag` strings render verbatim; no brackets). `pause_invite_friends_init` calls `Sr4_open_overlay_for_channel(Sr4_invite_channel())` once per invite-list open (never for join/syslink lists). `game_lobby_show_invite` opens the overlay of `Sr4_lobby_invite_channel()` (Steam mode, or `coop_channel == "steam"` with Steam available -> Steam; otherwise Epic). Bridge functions: `sr4fix_open_steam_overlay()` resolves the optional `SteamAPI_ISteamFriends_ActivateGameOverlay` export from `steam_api64.dll` and calls `ActivateGameOverlay("friends")` via the cached friends interface/context (works in both modes when Steam is initialized; failure non-fatal); `sr4fix_open_epic_overlay()` is passthrough-only (`g_ui.steam_mode` returns false) and calls `EOS_UI_ShowFriends` (`GetProcAddress` on `EOSSDK-Win64-Shipping.dll`, RVA `0x3510D0` in SDK 1.15) with `Handle = *(base+0x67E5F88)` (EOS UI interface handle), `Options = { int32 ApiVersion = 1; pad; void* LocalUserId = *(base+0x63CB6B8) }` (the global at `0x63CB6B8` is written raw by `0x545880` `mov [rcx],rdx`, i.e. an `EOS_EpicAccountId` pointer), `ClientData = NULL`, and a static completion delegate that logs the first int32 `ResultCode`. The export disassembly confirms the C ABI: `rcx=Handle, rdx=Options, r8=ClientData, r9=CompletionDelegate` (non-null delegate required; `[rcx]` dereferenced to the vtable object; error path calls the delegate with `{ResultCode, ClientData, ...}`).

**Unicode/Cyrillic friend names and suffixes (`sr4fix_label`).** The game's text renderer expects VINT compact-wide strings for `text_tag`; raw UTF-8/wide-mojibake bytes under `setlocale(0, "C")` display as mojibake, and square brackets are parsed as VINT inline tokens (`Name [unrecognized: 'Steam']`). `sr4fix_label(name[, suffix])` (Lua wrapper `Sr4_make_label(name, suffix)`) now produces the VINT compact-wide blob for every list label and suffix: decode a valid `0x81` blob input to UTF-16; otherwise widen bytes 1:1 (Latin-1 style) and run up to two UTF-8-unmojibake passes (all units <= 0xFF + valid multi-byte UTF-8, 4-byte sequences -> surrogate pairs); append the ASCII suffix; encode `0x81` + 3 bytes per UTF-16 code unit (`flag = 1 | (lo==0 ? 2 : 0) | (hi==0 ? 4 : 0)`, omitted byte stored as `0xFF`) + terminator `0x80 0x00`, no interior NUL, max 300 wide chars / 1024-byte buffer. `pause_invite_friends_populate` and `game_lobby_invite_populate` store `label = Sr4_make_label(name)` and `raw_label = name`; `Sr4_append_steam_friend_rows` labels Steam rows with `Sr4_make_label(name)` and, when `merge_labels` is true, re-encodes both Epic rows (`raw_label + " (Epic)"`) and Steam rows (`raw_label + " (Steam)"`). Raw `invite_tag` values are kept untouched because they are substituted into localization templates by `vint_insert_values_in_string`.

**Auto-created `sr4fix.ini` and in-game settings (`sr4_config.c`, `pause_co_op_menu.lua`).** `sr4_config_load` writes a commented default template (`mode=auto`, `stability=1`, `loading=0`, `loading_async=0`, `diagnostics=0`, `verbose=0`) with `CreateFileW(CREATE_NEW)` when `<game folder>\sr4fix.ini` is missing, sets `created=1`/`loaded=1`, and never overwrites an existing file at startup. New C string API `sr4_config_get/set/save`: known keys `mode`, `stability`, `loading`, `loading_async`, `diagnostics`, `verbose`; validation + alias normalisation; save rewrites only known keys in place (preserving comments and unknown lines), appends missing sections/keys, drops duplicate known keys, writes `<ini>.tmp` then `MoveFileExW(REPLACE_EXISTING|WRITE_THROUGH)`; `verbose` is applied live via `sr4_log_set_verbose`. The PC co-op options screen (`pause_co_op_build_data`, every page: main-menu options, in-game single-player options, host/client co-op menus) adds six toggle rows `ID_CFG_MODE = 10` .. `ID_CFG_VERBOSE = 15`: `SR4 MODE (RESTART)` (`auto`/`steam`/`eos`), `SR4 STABILITY PATCHES (RESTART)`, `SR4 LOADING PATCHES (RESTART)`, `SR4 ASYNC LOADING (RESTART)`, `SR4 DIAGNOSTICS (RESTART)` (`OFF`/`ON`), `SR4 VERBOSE LOG (LIVE)` (`OFF`/`ON`). `update_option` maps the toggle's `current_value` to the config value and calls `sr4fix_cfg_set(key, value)` (warning dialog only when saving fails); the host-only toggle guards in `pause_co_op_menu_nav_left/right/button_a` exempt the config IDs via `Sr4_is_cfg_id`.

**Verification (offline, 2026-12-21).** `/W4` clean build (16 `src\*.c`, no warnings), `dist\dinput8.dll` 502,784 B, SHA-256 `0BDA445ACC555FE9223BC21BDF9C7606AA2DAF8576444D090479867733D4F8D4`; `tools\verify_build.py` PASS, 19/19 patch sites, loader 1.1.1. `test_core` ALL OK; `test_shim` 190 ok / 0 failed; `test_ui` 117 ok / 0 failed (11 new `test_label` cases: ASCII +/- suffix, raw UTF-8 Cyrillic, existing mojibake blob, correct blob + suffix, idempotency, Latin-1 `René`, double mojibake, 4-byte emoji surrogate pair, empty input, long-input truncation with no interior NUL); Lua 5.1 mock suite 25/25 scenarios / 400 checks (new: `invite_channels_eos`, `pause_coop_invite_rows_split`, `pause_coop_config_rows`, `lobby_invite_overlay_channel`, `lobby_invite_overlay_fallback`; updated suffix expectations `(Epic)`/`(Steam)` and invite headers). **Local live launch checks (single account, 2026-12-21, Windows 11, installed Steam copy).** `mode=auto`, no `sr4fix.ini`: the loader logged `config: created default sr4fix.ini (636 bytes)` and `file_loaded=1 created=1 mode=auto ...`; `sr4fix.ini` contained the commented template; `ui: sr4fix_* bridge ready (12 functions ...)` and the 1.1.1 banner appeared. In the main-menu co-op options the six `SR4 ...` rows rendered with normal widget styling; clicking the verbose row logged `config: set verbose=1 changed=1 saved=1` and rewrote `sr4fix.ini` in place (`verbose=1`, comments intact); clicking the left arrow of `SR4 MODE` wrapped `auto` to `eos` and logged `config: set mode=eos changed=1 saved=1`. After closing the game and relaunching it (via Steam): `config: file_loaded=1 created=0 mode=eos ... verbose=1`, `online: backend=eos-passthrough (sr4fix.ini mode=eos)`, `online: real EOS passthrough (EOS IAT untouched)`, `ui: game_is_pc_epicstore left unchanged (EOS passthrough mode)`. Loading the existing save and opening Pause -> Co-op showed `INVITE STEAM FRIENDS`, `INVITE EPIC FRIENDS`, `PRIVACY`, `FRIENDLY FIRE`, `CROSS-STORE MATCHMAKING` and the six `SR4 ...` rows (`SR4 MODE (RESTART) eos`, `SR4 VERBOSE LOG (LIVE) ON`). Selecting `INVITE EPIC FRIENDS`: `pause_invite_friends` was substituted, the header rendered `INVITE EPIC FRIENDS` verbatim, the list contained only the 5 native Epic friends (including the non-ASCII name `é__`, which rendered correctly through the VINT label encoder), no Steam rows were appended, and the log showed `ui: EOS_UI_ShowFriends requested (Epic overlay)` followed by `ui: EOS_UI_ShowFriends completed (result=0)` while the EOS Social (friends) overlay panel opened on the right side of the screen; ESC closed the overlay first and the invite list second. Selecting `INVITE STEAM FRIENDS`: the header rendered `INVITE STEAM FRIENDS`, the list contained only the 4 online Steam friends (no native Epic row), and the log showed `ui: Steam overlay friends dialog requested` while the Steam friends overlay (Shift+Tab overlay) opened over the game. A minor cosmetic note: on the in-game co-op page with 11 rows the bottom `SR4 VERBOSE LOG (LIVE)` row slightly overlaps the `Esc BACK` hint (all rows remain readable and scrollable/selectable). Live 2-account verification (actual invite delivery/accept and join, Steam<->Steam, Epic<->Epic, Steam `mode=eos` <-> Epic crossplay, Cyrillic names on a live friend account, mission loading and disconnect/rejoin) remains required with the user's second account.

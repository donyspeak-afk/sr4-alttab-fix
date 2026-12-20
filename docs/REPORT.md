# Reverse-Engineering and Fix Report

**Saints Row IV: Re-Elected (Steam) — Alt+Tab fix + monitor hot-plug (`dinput8.dll` loader 1.0.2)**

Date: 2026-12-20 (Alt+Tab fix 1.0.0, hot-plug + multi-monitor placement 1.0.1, build lock 1.0.2)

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

Source: `src/sr4_display_fix.c` (version 1.0.2) compiled to `dinput8.dll` (x64, 122,368 B, SHA-256 `898BE143724FB9F612350257DEB0CCCEAC2C4BAA239A821DA4D002787CD9120A` with the repository build script). The DLL is placed in the game folder. `sr_hv.exe` imports `DINPUT8.dll!DirectInput8Create`; the loader exports `DirectInput8Create` and forwards it to `%SystemRoot%\System32\dinput8.dll`.

In `DllMain` (`DLL_PROCESS_ATTACH`), before any patching, the loader:

1. Gets the main module path and hashes the on-disk file with a self-contained SHA-256 implementation (`sr4_sha256_file`), comparing it to `SR4_SUPPORTED_SHA256`. On mismatch it logs the actual hash and disables itself completely (no patches, no hot-plug thread, see section 8).
2. On a match, initializes per-monitor-v2 DPI awareness if possible (fallback `SetProcessDPIAware`; on the test PC the existing `HIGHDPIAWARE` compatibility layer already sets awareness 2, log shows `pmv2_call=0 fallback_call=1`).
3. Applies the nine in-memory patches to the mapped `.text` section.
4. Starts the monitor hot-plug thread only when the build matched and all 9 patches applied.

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

### 5.2 Implementation (same `dinput8.dll`, version 1.0.1; unchanged in 1.0.2)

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
- Hot-plug thread uses additional imports `dxgi.lib` / `ole32.lib` (`CreateDXGIFactory`; `CoInitializeEx` is not required on this build). Loader log header at 1.0.1 was `loader 1.0.1`; the 1.0.1 DLL was 116,736 B, SHA-256 `84567D6D59771003D140EFC1EA874FAA4CF47381E76BA78321A702F2A02FF0CA` (superseded by 1.0.2).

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

## 8. Game update behavior / build lock (loader 1.0.2)

The loader uses 9 code patches (unique byte signatures) plus fixed RVAs for the display tables/renderer/pending-change state valid only for the exact `sr_hv.exe` layout analysed above. To make game updates safe, 1.0.2 adds a SHA-256 build lock:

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
- Verified final 1.0.2 on the supported build: log `build check: OK`, `patches applied: 9/9`, `hotplug monitor thread: started`; quick `DisplaySwitch /internal` + `/extend` with the game on primary logged `displays=1 ... display list refreshed` and `displays=2 ... display list refreshed`; `display.ini` stayed byte-identical to the original backup.

To support a future updated `sr_hv.exe`: re-verify the 9 patch signatures and the game-global RVAs for the new binary, update `SR4_SUPPORTED_SHA256` and `SR4_BUILD_LABEL` in `src/sr4_display_fix.c` (and the constants in `tools/verify_build.py`), bump `SR4FIX_VERSION`, rebuild and re-test. The full procedure is in [`UPDATING_FOR_NEW_GAME_BUILD.md`](UPDATING_FOR_NEW_GAME_BUILD.md).

## 9. Source, build and verification artifacts

- `src/sr4_display_fix.c` — loader/fix source (1.0.2).
- `build.ps1` — reproducible MSVC x64 build and release ZIP packer. Output `dist\dinput8.dll` 122,368 B, SHA-256 `898BE143724FB9F612350257DEB0CCCEAC2C4BAA239A821DA4D002787CD9120A` (with the current MSVC toolchain).
- `tools/verify_build.py` — verifies `sr_hv.exe` SHA-256/size/PE fields and all 9 patch patterns/original bytes; on the supported build prints 9 × `PASS` and `RESULT: OK`.
- `tools/probe_sr4.py` — runtime window/display/global probe used during verification.
- `SUPPORTED_BUILD.txt` — machine-readable summary of the supported build, loader hashes, patch RVAs/globals and test environment.
- `CHANGELOG.md`, `docs/NEXUS.md`, `README.md`, `release/README.txt` — user/developer/mod-portal documentation.
- Original `display.ini` backup SHA-256 `66DA8203DD3D801BA09CB5A894E906865271429C9D0E92D54624EEE0DB08E4AA` (kept unchanged after tests).

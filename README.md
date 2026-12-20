# SR4 Alt+Tab + Monitor Hot-Plug Fix

A small proxy `dinput8.dll` for **Saints Row IV: Re-Elected** (Steam PC, x64 `sr_hv.exe`) that turns the game's `Fullscreen=true` mode into a borderless fullscreen window, makes **Alt+Tab** instant and flicker-free, places the window on the selected monitor, and handles **monitor hot-plug** at runtime.

No game files are modified. The fix only patches the running process memory in-place and writes a log file. There is no installer, service, autostart or registry change.

> **Supported game build:** Steam app `206420`, Steam buildid `10919019`, `sr_hv.exe` FileVersion `1.0.7.1`, 28,780,032 bytes, SHA-256 `3528A583C78FC6586EF121C15D7A0136B80C1A8C18F7003B68ABAA0F1E3DF20B`. The loader is locked to this exact executable. On any other build it logs `build check: UNSUPPORTED game build` and disables itself, leaving the game unmodified. See [`SUPPORTED_BUILD.txt`](SUPPORTED_BUILD.txt).

## Features

- **Alt+Tab without flicker** — fullscreen becomes a borderless, non-topmost popup window; focus loss no longer switches the game to windowed mode or minimizes it. The display mode is not changed and no `D3DProxyWindow` is created.
- **Alt+Enter toggle** — still switches between borderless fullscreen and a normal bordered window.
- **Correct monitor selection** — `Options → Display → MONITOR` (PRIMARY / SECONDARY) works even without DXGI exclusive fullscreen; the window is placed at the selected monitor's origin.
- **Monitor hot-plug detection** — the loader polls DXGI outputs every ~350 ms (two-sample debounce, ~0.7 s):
  - if the monitor currently used by the game disappears, the game switches to the primary monitor (same resolution/refresh if supported, else desktop mode, else 1920×1080@60), moves the window, and updates `DisplayIndex`, `ResolutionWidth`, `ResolutionHeight`, `RefreshRate` in `display.ini`;
  - the in-game display/mode tables are rebuilt so the Display menu reflects the live monitor set (with one monitor the `MONITOR` row disappears; after reconnecting a monitor it comes back — reopen the Display menu if it was open during the change);
  - if a monitor is added while the active one stays connected, the list is refreshed and the game stays where it is.
- **Graceful update protection** — a SHA-256 build lock checked before any memory patching. An updated `sr_hv.exe` is never patched with stale offsets.
- **Reproducible build** — `build.ps1` uses MSVC `/Brepro`; the released DLL has a stable SHA-256.

## Download and installation

1. Download `SR4_AltTab_Fix.zip` from the [Releases](../../releases/latest) page (or build it yourself, see below).
2. Close the game completely.
3. Copy `dinput8.dll` from the archive into the game folder — the folder that contains `sr_hv.exe` (Steam: Library → right-click *Saints Row IV* → Manage → Browse local files).
4. Start the game through Steam.

The archive contains:

| File | Purpose |
|---|---|
| `dinput8.dll` | The loader/fix (x64), 122,368 bytes, SHA-256 `898BE143724FB9F612350257DEB0CCCEAC2C4BAA239A821DA4D002787CD9120A` |
| `README.txt` | Short install/verify/uninstall readme |
| `SUPPORTED_BUILD.txt` | Exact supported game build identity, hashes and test notes |
| `remove-fix.bat` | Drag-and-drop uninstaller (does not need to be copied into the game folder) |

### Verify that it works

After launching the game, open `<game folder>\sr4_display_fix.log`. On the supported build it starts like this:

```text
dpi: pmv2_call=0 fallback_call=1
SR4 Alt+Tab display fix loader 1.0.2
build check: OK (Saints Row IV Steam app 206420 build 10919019, sr_hv.exe 1.0.7.1 (28,780,032 B, PE 2023-04-03))
sr_hv.exe sha256=3528a583c78fc6586ef121c15d7a0136b80c1a8c18f7003b68abaa0f1e3df20b size=28780032
...
patches applied: 9/9
hotplug monitor thread: started
```

After a monitor is disconnected/reconnected, lines starting with `hotplug:` are appended.

If the game was updated, the log instead shows:

```text
build check: UNSUPPORTED game build, sr_hv.exe sha256=<actual> size=<actual>
supported build: Saints Row IV Steam app 206420 build 10919019, sr_hv.exe 1.0.7.1 (...)
expected sr_hv.exe sha256=3528a583c78fc6586ef121c15d7a0136b80c1a8c18f7003b68abaa0f1e3df20b
loader disabled: no patches applied, no hotplug thread; game runs unmodified
hotplug monitor thread: disabled (unsupported build or incomplete patches)
```

Even on the supported build, if a patch signature is missing or not unique, that patch is logged as failed and the log shows `patches applied: X/9` (< 9); the hot-plug thread is then disabled.

### Uninstall

Close the game and delete `dinput8.dll` (and optionally `sr4_display_fix.log`) from the game folder. Alternatively drag-and-drop the game folder onto `remove-fix.bat`, or run `remove-fix.bat "<game folder>"`.

## Notes and limitations

- In Fullscreen mode the resolution in `display.ini` must match the monitor resolution (for example 1920×1080), otherwise the borderless window does not cover the whole screen. Use Windowed for other resolutions.
- Only one `dinput8.dll` can exist in the game folder; it conflicts with other mods/loaders that use the same proxy name.
- The 32-bit `SaintsRowIV.exe` launcher does not load this x64 DLL; the real game is `sr_hv.exe`.
- A monitor hot-plug picks a mode supported by the new monitor; if the Display menu is open at that moment, close and reopen it to refresh its list.
- Windows x64 only. No DXVK or other wrapper is needed; the game uses native D3D11.
- Tested on Windows 11 Pro 10.0.26300 x64, Acer Nitro AN515-57 with an internal 1920×1080 display (125% scaling) and an external ASUS VZ24EHF 1920×1080 monitor.

## How it works (short version)

`sr_hv.exe` imports `DirectInput8Create` from `dinput8.dll`. The loader exports that function and forwards it to `%SystemRoot%\System32\dinput8.dll`, and in `DllMain` (after the build-lock check) applies nine in-memory patches to the mapped `.text` section. Each patch is located by a unique byte signature and its original bytes are verified before writing:

1. skip `IDXGISwapChain::SetFullscreenState(TRUE, ...)` at initial device creation;
2. skip the same call when the swapchain is recreated on a display-mode switch;
3. remove `WS_EX_TOPMOST` when creating the fullscreen window;
4. remove `WS_EX_TOPMOST` after window creation;
5. change `SetWindowPos` z-order from `HWND_TOPMOST` to `HWND_TOP`;
6. remove `WS_EX_TOPMOST` in the runtime display-mode apply path;
7. change its `SetWindowPos` z-order from `HWND_TOPMOST` to `HWND_TOP`;
8. skip the focus-loss fullscreen → windowed/minimize queue (`jne` → `jmp`);
9. skip the startup check that reverts `Fullscreen=true` to windowed when DXGI reports the swapchain is not fullscreen.

The hot-plug thread rebuilds the game's display/mode tables from live DXGI outputs and queues display changes through the game's own pending-change mechanism. All game-specific addresses (RVAs) and globals are documented in [`docs/REPORT.md`](docs/REPORT.md).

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

- `dist\dinput8.dll` — loader (122,368 bytes, SHA-256 `898BE143724FB9F612350257DEB0CCCEAC2C4BAA239A821DA4D002787CD9120A` with the current MSVC toolchain);
- `dist\SR4_AltTab_Fix.zip` — ready-to-install package (`dinput8.dll`, `README.txt`, `SUPPORTED_BUILD.txt`, `remove-fix.bat`).

The script compiles with `cl /nologo /utf-8 /O2 /MT /LD /D_CRT_SECURE_NO_WARNINGS /W3 ... /link /Brepro user32.lib dxgi.lib ole32.lib` in a temporary folder, removes intermediate `.obj/.lib/.exp` files, and packs the release zip. `/Brepro` makes the DLL reproducible for the same compiler toolchain (the exact hash may differ across MSVC versions; the byte-patch behaviour does not). `dist/` is ignored by git.

### Verify a game executable

`tools/verify_build.py` (Python 3, standard library only) checks the supported build fingerprint and all nine patch sites:

```powershell
python tools\verify_build.py
# or explicitly:
python tools\verify_build.py "D:\Program Files\Steam\steamapps\common\Saints Row IV\sr_hv.exe"
```

It prints `PASS`/`FAIL` for the SHA-256 + size, PE timestamp/ImageBase/SizeOfImage, and each patch pattern (unique match and original bytes), and exits with code 0 only if everything matches.

### Runtime probe

`tools/probe_sr4.py` prints the running game's window class/rect/client area/style/exstyle/DPI, display modes, process module base and optionally renderer globals. Useful for checking borderless state and hot-plug tests. Run `python tools\probe_sr4.py --help` for options.

## Game updates and continuing development

The loader checks `sr_hv.exe` SHA-256 before patching. If Steam updates the game, the existing DLL logs `UNSUPPORTED` and does nothing — the updated game runs normally (without the fix), which is safe. To support a new game build, someone must re-locate the nine patch sites and the hot-plug globals in the new `sr_hv.exe`, update the constants, rebuild and test.

Everything needed is preserved in the repository:

- [`docs/REPORT.md`](docs/REPORT.md) — full reverse-engineering report: display config, DXGI/D3D11 renderer, window creation/apply paths, focus-loss minimize, startup fallback, display tables, patch table with RVAs and signatures, hot-plug/global-pending-change mechanism, live test results and limitations.
- [`docs/UPDATING_FOR_NEW_GAME_BUILD.md`](docs/UPDATING_FOR_NEW_GAME_BUILD.md) — step-by-step guide for updating the fix after a game update: checking the new executable, finding the patch signatures and RVAs with a disassembler, updating `src/sr4_display_fix.c` and `tools/verify_build.py`, rebuilding, testing and releasing.
- [`SUPPORTED_BUILD.txt`](SUPPORTED_BUILD.txt) — exact identity of the supported build and test environment.
- [`CHANGELOG.md`](CHANGELOG.md) — version history.
- [`docs/NEXUS.md`](docs/NEXUS.md) — ready-to-paste Nexus Mods description.
- [`docs/STEAM_GUIDE.md`](docs/STEAM_GUIDE.md) — ready-to-paste Steam Community guide (not a Workshop item; Steam Guides → Modding or Configuration).

## Repository layout

```text
src/sr4_display_fix.c        loader source (proxy, build lock, patches, hot-plug thread)
build.ps1                    MSVC x64 build + release zip packer
SUPPORTED_BUILD.txt          supported game build identity and hashes
release/README.txt           readme placed inside SR4_AltTab_Fix.zip as README.txt
remove-fix.bat               drag-and-drop uninstaller
tools/verify_build.py        checks sr_hv.exe fingerprint and all 9 patch signatures
tools/probe_sr4.py           runtime window/display/global probe for testing
docs/REPORT.md               reverse-engineering and fix report
docs/UPDATING_FOR_NEW_GAME_BUILD.md  guide for future game updates
docs/NEXUS.md                Nexus Mods description
docs/STEAM_GUIDE.md          Steam Community guide text
CHANGELOG.md                 version history
LICENSE                      MIT
```

## Credits and license

MIT License — see [`LICENSE`](LICENSE). This project is not affiliated with or endorsed by Deep Silver, Volition, Saints Row, Steam or Valve. Saints Row and all related names and files belong to their respective owners. No game files are included.

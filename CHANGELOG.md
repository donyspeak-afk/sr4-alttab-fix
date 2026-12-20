# Changelog

All notable changes to SR4 Alt+Tab + Monitor Hot-Plug Fix.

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

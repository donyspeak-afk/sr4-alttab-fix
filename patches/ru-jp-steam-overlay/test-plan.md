# Test plan — RU/JP Steam Overlay & log rotation

## Offline unit

- `tests\build_tests.ps1` (`test_core`, `test_shim`, `test_ui`).
- `$env:PYTHONPATH='D:\sr4-re\work\pylua'; python tools\lua_ui\test_ui_mock.py`.
- `python tests\test_reverse_index.py`.

## Build / DLL verification

- Rebuild `dist\dinput8.dll` via `build.ps1` (only after user approval or when
  ready for clone live testing).

## Clone live (`D:\sr4-test\r131`)

1. **Steam Overlay hook-order check (BUG-B)**: Launch under Steam Overlay and
   verify `sr4_fix.log` prints `unicode: Steam overlay owns Present; Unicode overlay hooks skipped`
   and does **NOT** print `width hook active`, `layer hooks active`,
   `doc event buffer full`, or `quad event buffer full`.
2. **Log rotation check (BUG-C)**: Place a >10 MB dummy `sr4_fix.log` in clone,
   launch, verify old file moved to `sr4_fix.log.1` and fresh `sr4_fix.log` created.
3. **RU/JP live switch check (BUG-A + Hypothesis 3)**: Run `SC10g` extended
   with `JP` (`US -> JP -> RU -> PL -> ES -> UK`), capture both `SR4 FIX` and
   native `OPTIONS`/`DISPLAY` pages **with** and **without** Steam Overlay.

## Regression sweep

- Confirm `uk` letters (`і`, `ї`, `є`, `г`) remain native and smooth under Steam Overlay.
- Confirm `F2` Windowed → Fullscreen under Steam Overlay does NOT crash (`0xC00000FD`).

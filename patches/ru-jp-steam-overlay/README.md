# RU/JP invisible text & lag under Steam Overlay + unbounded log

## Symptom

After r137 (`265d917`, skipping Unicode `Present` hook under Steam Overlay)
and native Ukrainian VF3 rollout (`3810a30`):

- Ukrainian (`uk`) and Latin engine languages render cleanly and smoothly.
- Russian (`ru`) and Japanese (`jp`) show invisible/missing custom UI characters
  and lag (real game `sr4_fix.log` grew to **1.16 GB**, and `doc`/`quad` layer
  hooks kept firing every frame with `Present` disabled).

## Scope

1. **BUG-B (`confirmed-static` + `confirmed-runtime`)**: Prevent
   `sr4_unicode_install()` from installing `text_cb_hook`, DirectWrite,
   width hooks, or layer hooks (`doc_render_hook`, `quad_draw_hook`) when
   `GameOverlayRenderer64.dll` already owns `Present`; clear `g_layer_hooks_ok`
   and `g_width_ready` on rollback.
2. **BUG-C (`confirmed-runtime`)**: Rotate `sr4_fix.log` to `sr4_fix.log.1` on
   startup (`sr4_log_open()`) when larger than 10 MB (stops multi-GB append
   growth).
3. **BUG-A (research/design — next step)**: Encode `sr4_ui_i18n_data.c` strings
   for `ru`/`jp`/`pl` (and extended Latin) using each language's native VF3
   glyph codes (like Ukrainian `sr4_loc_data.c`), OR add an explicit ASCII/`en`
   fallback for `sr4_ui_i18n_lookup()` whenever the DirectWrite overlay is
   disabled.
4. **BUG-D (JP adaptive sizing — user observation, 2026-12-25)**: Previously
   Japanese (`jp`) glyphs appeared visually smaller than other languages
   (Russian `ru` looked normal). Verify native `JP` VF3 cell height vs
   DirectWrite `Segoe UI` CJK fallback sizing (`kOtherPx / kOtherCell` branch in
   `font_px_for_font()` at `src/sr4_unicode.cpp:1060-1085` and `L"en-us"` locale
   in `format_for_px()` at `:1143`). If Option 1 (native `JP` VF3 glyph codes)
   is used, check whether native `JP` cell height already matches other engine
   menus; if DirectWrite fallback remains used anywhere, calibrate CJK scale /
   locale (`L"ja-jp"`) against side-by-side `1280×720` and `1920×1080` captures.

## Non-goals

- Do not re-enable `present_hook()` while `GameOverlayRenderer64.dll` is loaded
  (causes `0xC00000FD` recursion crash verified in `265d917`).
- Do not change game patch sites or `src/sr4_display_fix.c`.
- Do not touch `D:\Program Files\Steam\steamapps\common\Saints Row IV\sr4_fix.log`
  until user confirms or the fixed DLL rotates it automatically.

## Status

`implementation` (BUG-B & BUG-C) / `design` (BUG-A native glyph encoding for RU/JP)

## Evidence

- `reverse/notes/online-steam-overlay-present.md`
- `reverse/notes/loc-live-language-switch.md`
- `reverse/notes/font-vf3-uk-path.md`
- Real install `sr4_fix.log` (1,221,626,411 bytes) tail `20:43:04–20:43:42`:
  - `unicode: layer hooks active (doc=0xce2070 quad=0x5044f0)`
  - `unicode: Steam overlay owns Present; Unicode Present hook skipped`
  - `unicode: doc event buffer full (64); extra docs ignored this frame`
  - `unicode: quad event buffer full (512); extra quads ignored this frame`
  - `loc: live switch ok old=US(0) new=JP(3)` (no `native font: reloaded outside UK mode` log!)
  - `loc: live switch ok old=JP(3) new=RU(12)` (`native font: font_body.peg/font_header_pc.peg reloaded outside UK mode`)
- `tools/loc/build_loc.py:97`: `UI_I18N` values are raw Unicode, *"never VF3/le_strings glyph codes"*.

## Definition of Done

- BUG-B: Under Steam Overlay, zero overlay/layer/width hooks remain active
  (no `doc event buffer full` / `quad event buffer full` log lines, zero
  per-frame `g_q_lock` overhead).
- BUG-C: Startup rotates `sr4_fix.log` > 10 MB to `sr4_fix.log.1`.
- Offline C tests (`test_core`, `test_shim`, `test_ui`), Lua mock suite
  (`62/62`), and `test_reverse_index.py` pass.
- BUG-A: Next session picks and implements Option 1 (native VF3 glyph codes for
  RU/JP/PL `UI_I18N`, zero lag even under Steam Overlay) or Option 2 (ASCII
  fallback when overlay disabled), plus live clone check of `SC10g` (`US→RU→JP→DE→US`)
  both with and without Steam Overlay.
- BUG-D: Japanese glyph height matches the visual scale of Latin/Cyrillic UI
  rows at `1280×720` and `1920×1080` (verified with side-by-side screenshots,
  no clipping or overflow).

# Hypotheses — RU/JP invisible text & lag

## Primary hypothesis (BUG-A — `confirmed-static` for custom UI)

`sr4_ui_i18n_data.c` stores **raw UTF-8 Unicode** (`tools/loc/build_loc.py:97`),
not engine VF3 glyph codes. Under Steam Overlay (`265d917`), `present_hook()` is
skipped and `text_cb_hook` is rolled back, so DirectWrite never draws raw
Unicode. Ukrainian (`uk`) still works because `sr4_loc_data.c` uses VF3 glyph
codes + `sr4_native_font.c`. Russian (`ru`) and Japanese (`jp`) custom UI text
falls straight into the native RU/JP VF3 font, which does not map raw Unicode
code points → invisible/missing glyphs.

- Confirm/disprove: compare screenshots of `SR4 FIX` and native `OPTIONS` /
  `DISPLAY` pages in `RU` and `JP` **with** vs **without** Steam Overlay.

## Alternative hypothesis 1 (BUG-B — `confirmed-runtime`)

In `sr4_unicode_install()`, `install_layer_hooks()` and width hooks are
installed **before** `ensure_present_hook()` checks `GameOverlayRenderer64.dll`.
Rollback only restores `kRvaTextCbSlot`, leaving `doc_render_hook`,
`quad_draw_hook`, `measure_pair_hook`, and `measure_string_hook` firing on
every frame with undrained buffers (`doc event buffer full`, `quad event buffer full`).

## Alternative hypothesis 2 (BUG-C — `confirmed-runtime`)

`sr4_log.c` opens `sr4_fix.log` append-only with no size cap. Real game log
reached **1,221,626,411 bytes (1.16 GB)** from prior diagnostic runs.

## Alternative hypothesis 3 (open — needs live verification)

During `US(0) -> JP(3)` live switch (`20:43:37.417`), `native font` did **not**
log `reloaded outside UK mode` (unlike `JP(3) -> RU(12)` at `20:43:38.471`).
Check whether `JP` leaves the patched UK VF3 font/atlas active or simply uses
a different font file name (`font_jp*`).

- Confirm/disprove: inspect `SC10g` + `US -> JP` font load log lines in
  `D:\sr4-test\r131` with `font_name` logged inside `nf_font_load_hook`.

## JP adaptive sizing hypothesis (BUG-D — `hypothesis`)

Japanese glyphs looked smaller than Cyrillic/Latin likely because of either:
1. DirectWrite overlay creating formats with `L"Segoe UI"` + `L"en-us"`
   (`src/sr4_unicode.cpp:1143`) where CJK fallback glyphs appear smaller at
   the same `px` value; and/or
2. `font_px_for_font()` (`src/sr4_unicode.cpp:1060-1085`) falling through to
   the `kOtherPx / kOtherCell` branch when the JP font name does not contain
   `"header"` or `"body"`.

- Confirm/disprove: log `name`, `cell`, `cls`, `px` for `JP` fonts during
  `SC10g` and compare native `JP` menu text vs `SR4 FIX` overlay/native text
  at `1280×720` and `1920×1080`.

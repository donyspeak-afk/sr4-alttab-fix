/*
 * sr4_native_font.h - in-memory VF3 font patch + D3D11 glyph-atlas upload
 * for the built-in Ukrainian localization ([ui] language=uk).
 *
 * The Ukrainian text path encodes labels/blobs into VF3 glyph codes (see
 * sr4_uk_text.h). Cyrillic and punctuation reuse the standard charlist slots,
 * while 8 new glyph shapes (Є є Ґ ґ — → « ») are added by patching the loaded
 * font_body / font_header_pc VF3 tables (glyph entries + atlas x/y) and
 * replacing the immutable engine atlas with a cloned DEFAULT texture carrying
 * the pre-encoded changed-block boxes and matching SRVs (swapped into the
 * engine's view record).
 *
 * Everything is memory-only and fail-closed: any VF3/header/descriptor
 * mismatch or unexpected texture desc is logged once and left untouched.
 */
#ifndef SR4_NATIVE_FONT_H
#define SR4_NATIVE_FONT_H

#ifdef __cplusplus
extern "C" {
#endif

/* Installs the font-loader detour (0xBF8870, build-locked sr_hv.exe 10919019).
 * Call once from DllMain before engine boot. Returns 1 on success. */
int sr4_native_font_install(void);

/* Present-path entry point (call every frame before drawing the overlay):
 * in UK mode ensures the loaded body/header fonts are patched (registry scan
 * fallback for same-index us->uk live switches, where the engine does not
 * reload fonts) and uploads each patched atlas once per font load. No-op
 * outside UK mode. Never throws. */
void sr4_native_font_present(void);

/* Called after engine font setup / live language switch post-load steps:
 * in UK mode patches already-loaded fonts if needed (same-index switches). */
void sr4_native_font_on_font_setup(void);

#ifdef SR4_SELFTEST
/* Offline data invariants check (no game attached): validates the embedded
 * VF3 patch descriptors and atlas box payload geometry. Returns 1 if valid. */
int sr4_native_font_test_data_valid(void);
/* Returns 1 when VF3 patches + atlas upload have been completed since the
 * last font load (offline tests: always 0, no game attached). */
int sr4_native_font_test_ready(void);
#endif

#ifdef __cplusplus
}
#endif

#endif /* SR4_NATIVE_FONT_H */

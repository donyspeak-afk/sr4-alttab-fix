/*
 * sr4_unicode.h - full-Unicode in-game text rendering for the combined mod.
 *
 * The re-elected engine renders all VINT UI text with a fixed set of VF3
 * bitmap fonts (font_body: 337 glyph cells covering U+0020..U+0170,
 * font_header_pc: U+0020..U+0081, ...). Code points outside those small
 * Latin ranges have no glyph and are silently skipped by the engine.
 *
 * sr4_unicode_install() hooks the engine's VINT text draw callback (pointer
 * stored at sr_hv.exe RVA 0x63C0F40) and installs a Direct2D/DirectWrite
 * overlay drawn in IDXGISwapChain::Present. Any laid-out text run that
 * contains non-ASCII code points is captured with its exact screen position,
 * render-state colour and style font height, the engine draw is skipped, and
 * the complete string is drawn with Segoe UI + DirectWrite system font
 * fallback (Latin/Cyrillic/Greek/CJK/hieroglyphs/symbols/... all scripts
 * installed in Windows; emoji render monochrome or are skipped by the font).
 *
 * Runtime-only, memory-only, build-locked (only called after the loader and
 * the Lua UI layer verified the supported sr_hv.exe build).
 */
#ifndef SR4_UNICODE_H
#define SR4_UNICODE_H

#ifdef __cplusplus
extern "C" {
#endif

/* Patches the text draw callback slot and installs the Present hook (called
 * from the Lua script-load hook, i.e. outside DllMain, once the engine is
 * initialised). Idempotent. Returns 1 when the text hook is active. */
int sr4_unicode_install(void);
int sr4_unicode_installed(void);

/* Invalidates the overlay's cached Unicode advances / font calibration after
 * the engine rebuilds its fonts (font setup, post-load, live language switch). */
void sr4_unicode_reset_metrics(void);

/* Bottom info line (pause CO-OP descriptions + key hints): persistent UTF-8
 * text drawn by the overlay on every Present at the bottom-left of the frame
 * (DirectWrite, system font fallback). Pass "" or NULL to hide. Thread-safe. */
void sr4_unicode_set_info_utf8(const char *utf8);

/* Inline friend-list search box (drawn above the friends list on the overlay,
 * typed through Raw Input keyboard capture). Geometry is in the 1280x720 UI
 * design space and scaled to the swap-chain back buffer when drawn.
 *   begin: show the box, clear the query, update geometry/placeholder
 *   show : update geometry/placeholder, keep the current query
 *   end  : hide the box and clear the query
 * query/match work on UTF-8; matching is case-insensitive Unicode substring. */
void sr4_unicode_search_begin(float x, float y, float w, const char *placeholder_utf8);
void sr4_unicode_search_show(float x, float y, float w, const char *placeholder_utf8);
void sr4_unicode_search_end(void);
int sr4_unicode_search_revision(void);
int sr4_unicode_search_has_query(void);
int sr4_unicode_search_query_utf8(char *out, int cap);
int sr4_unicode_search_match_utf8(const char *name_utf8);

#ifdef SR4_SELFTEST
/* Offline test hooks (tests/test_ui.c): overlay trigger predicate and the
 * control-character / length preprocessing applied before a run is queued. */
int sr4_unicode_test_needs_overlay(const unsigned short *text, int len);
int sr4_unicode_test_prepare_text(const unsigned short *in, int in_len,
                                  unsigned short *out, int cap);
/* UK glyph-code decode / native predicate / overlay preparation hooks. */
int sr4_unicode_test_decode_glyph(unsigned int c);
int sr4_unicode_test_char_is_native(unsigned int c, int font_idx);
int sr4_unicode_test_prepare_overlay_text(const unsigned short *in, int in_len,
                                          unsigned short *out, int cap);
int sr4_unicode_test_uk_run_native(const unsigned short *text, int len);
/* Query state helpers and case-insensitive Unicode substring match. */
int sr4_unicode_test_search_match(const unsigned short *name, int name_len,
                                  const unsigned short *query, int query_len);
void sr4_unicode_test_search_set(const unsigned short *query, int query_len);
int sr4_unicode_test_search_query(unsigned short *out, int cap);
/* Ordered-layer helpers (0xce2070/0x5044f0 capture + Present replay):
 * quad AABB from the 0x5044f0 matrix/pos/cell args, DIB quad application
 * (opaque erase / translucent premultiplied colour lerp), synthetic
 * owner-layer sequence placement, and merged stream order. */
void sr4_unicode_test_quad_aabb(const float q6[6], const float pos[2],
                                const int cell[2], float out[4]);
void sr4_unicode_test_apply_quad(unsigned int *pixels, int w, int h,
                                 int l, int t, int r, int b,
                                 const float rgba[4]);
int sr4_unicode_test_layer_seq(const int *depths, const unsigned *starts,
                               const unsigned *ends, int ndocs, int owner_depth,
                               double *out_seq);
int sr4_unicode_test_stream_order(const unsigned *rec_seqs, int nrec,
                                  const unsigned *quad_seqs, int nquad,
                                  double synth_seq, int has_synth,
                                  double *out_keys, int *out_kinds, int cap);
/* Active VINT clip helpers (r131): reader for the engine's per-document
 * scissor stack (int32 count at +0x5d0, 1-based 16-byte rect entries at
 * doc+16*N) used by get_active_clip(), and the DIB clamp used at replay.
 * Returns clip kind: 0 = none, 1 = rect (out_l/t/r/b), 2 = empty. */
int sr4_unicode_test_clip_from_doc(const void *doc, int *out_l, int *out_t,
                                   int *out_r, int *out_b);
/* clamp_clip_to(): 0 = cull, 1 = clipped to out[4], 2 = unclipped. */
int sr4_unicode_test_clamp_clip(int kind, int l, int t, int r, int b,
                                int w, int h, int *out);
#endif

#ifdef __cplusplus
}
#endif

#endif /* SR4_UNICODE_H */

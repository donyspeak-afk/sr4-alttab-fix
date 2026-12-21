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
/* Query state helpers and case-insensitive Unicode substring match. */
int sr4_unicode_test_search_match(const unsigned short *name, int name_len,
                                  const unsigned short *query, int query_len);
void sr4_unicode_test_search_set(const unsigned short *query, int query_len);
int sr4_unicode_test_search_query(unsigned short *out, int cap);
#endif

#ifdef __cplusplus
}
#endif

#endif /* SR4_UNICODE_H */

/*
 * sr4_loc.h - runtime localization overrides:
 *   - built-in Ukrainian (loc_get detour, live with [ui] language=uk),
 *   - official language selection (engine language index pre-seed before the
 *     game's language init; live engine-table switch at runtime through the
 *     game's own loader/unregister/refresh APIs, see sr4_loc.c; the saved
 *     sr4fix.ini value still applies at the next launch if a live switch
 *     fails or the signatures are unavailable),
 *   - English subtitles/captions override ([ui] subtitles_en=1, live; 0 =
 *     native captions, with Ukrainian served from the full table for uk).
 */
#ifndef SR4_LOC_H
#define SR4_LOC_H

#ifdef __cplusplus
extern "C" {
#endif

/* Installs the loc_get detour, pre-seeds the engine language index from
 * [ui] language and hooks the engine subtitles flag setter so subtitles_en can
 * force captions on. Requires the build lock. Returns 1 on success. */
int sr4_loc_install(void);
/* 1 once the loc_get detour is installed. */
int sr4_loc_hook_active(void);
/* 1 once the engine subtitles flag setter detour is installed. */
int sr4_loc_sub_hook_active(void);
/* 1 once the HUD subtitle funnel (0x3D18F0) caption detour is installed. */
int sr4_loc_caption_hook_active(void);
/* Built-in Ukrainian glyph-coded caption for an exact raw English caption
 * text (reverse map of the audio caption corpus), or NULL. Exact match only;
 * already-UK glyph-coded text and unknown English strings return NULL. */
const wchar_t *sr4_loc_lookup_caption_uk(const wchar_t *en);
/* Re-applies the engine subtitles flag for the current [ui] subtitles_en
 * (called live from sr4_config_set). Returns 1 when applied, 0 if the setter
 * hook is not installed (test builds). */
int sr4_loc_apply_subtitles(void);
/* Built-in Ukrainian string for a localized-tag hash, or NULL. */
const wchar_t *sr4_loc_lookup_uk(unsigned int hash);
/* Baked English subtitle/caption string for a localized-tag hash, or NULL. */
const wchar_t *sr4_loc_lookup_sub(unsigned int hash);
/* Built-in Ukrainian raw text for an English UI string, or NULL. */
const char *sr4_loc_lookup_uk_text(const char *en);
/* Current engine language index (g_lang_index at RVA 0x1826368: 0=us, 1=es,
 * 2=it, 3=jp, 4=de, 5=fr, 10=pl, 12=ru), or -1 when the game module is not
 * attached (offline test builds). */
int sr4_loc_engine_lang_index(void);

/* ---- live engine language switch (r131) ----------------------------------
 * Uses the engine's own runtime APIs (in memory only, no disk writes):
 *   unregister old loc tables by base map key (0x4B6B20: 11 base names +
 *   "platform_PC" + "dlc1".."dlc7") -> load target code (0x4B6590)
 *   -> reload DLC tables (0x4B5E20) -> rebuild fonts (0x233A00, same step the
 *   engine runs after 0x4B68A0 at boot; 0x4B6590 clears the font cache and
 *   font-name registry) -> refresh CONTROL_OKAY/YES/NO (0x4B5770) -> hook-aware
 *   subtitle flag (index != 0, forced on while subtitles_en=1) -> mark active
 *   text dirty (0xCDFCC0). Signatures/data are validated in memory once; on
 *   any mismatch the switch fails closed (never unregisters tables). */
/* Switches the loaded engine tables to target_code ("US","ES","IT","JP","DE",
 * "FR","PL","RU"; case-insensitive; target_index must be the matching engine
 * index). Returns 1 on success or same-engine-language no-op, 0 on failure
 * (the config value is still saved and applies at the next launch). */
int sr4_loc_switch_engine_language(const char *target_code, int target_index);
/* 1 once the live-switch signatures/data validated against the loaded
 * sr_hv.exe; 0 when the game module is not attached or a check mismatched. */
int sr4_loc_switch_available(void);
/* Result of the last sr4_loc_switch_engine_language attempt: 1 = live switch
 * succeeded (or no reload was needed), 0 = failed/refused/not attempted. */
int sr4_loc_last_switch_ok(void);
/* Uppercase code / engine index of the last switch attempt ("" / -1 before
 * the first attempt). */
const char *sr4_loc_last_switch_code(void);
int sr4_loc_last_switch_index(void);
/* Whitelisted engine index <-> uppercase 2-letter code mapping used by the
 * engine loader (0 US, 1 ES, 2 IT, 3 JP, 4 DE, 5 FR, 10 PL, 12 RU). Returns
 * -1 / NULL for anything else. */
int sr4_loc_lang_index_for_code(const char *code);
const char *sr4_loc_lang_code_for_index(int index);
/* Monotonic counter bumped after every successful post-load text refresh
 * (sameness/index switches included). Lua polls it through sr4fix_loc_epoch()
 * to run one deferred relayout tick after a live language switch. */
int sr4_loc_ui_epoch(void);
/* Best-effort target index for [ui] language=auto: cached boot auto-detected
 * index when the game booted with auto; otherwise engine platform/Steam
 * language detection guarded and whitelisted; fallback 0 (US). */
int sr4_loc_resolve_auto_index(void);

#ifdef SR4_SELFTEST
/* Offline test hooks (tests/test_ui.c): forces the value returned by
 * sr4_loc_engine_lang_index (idx = -2 clears the override). */
void sr4_loc_test_set_engine_lang_index(int idx);
/* Auto-detection cache test hooks: is_auto = boot config was auto, cached_index
 * = simulated cached boot engine index (-1 = none). */
void sr4_loc_test_set_boot_auto(int is_auto, int cached_index);
void sr4_loc_test_reset_boot_auto(void);
/* Pure whitelist clamp used by the auto resolver. */
int sr4_loc_test_whitelist_index(int idx);
/* Forces the last-switch query state for offline tests. */
void sr4_loc_test_set_last_switch(int ok, const char *code, int index);
/* Forces the UI refresh epoch for offline tests. */
void sr4_loc_test_set_ui_epoch(int epoch);
/* Subtitles policy hooks: installs a fake subtitle setter trampoline (test_
 * begin/end), queries the written flag/call count, simulates the engine setter
 * (sr4_sub_set_hook), the post-load origin helper and lang-index default. */
void sr4_loc_test_sub_begin(void);
void sr4_loc_test_sub_end(void);
int sr4_loc_test_sub_flag(void);
int sr4_loc_test_sub_calls(void);
void sr4_loc_test_sub_engine_set(unsigned char cl);
int sr4_loc_test_sub_origin_on(int engine_index);
void sr4_loc_test_sub_set_origin(int engine_index);
#endif

#ifdef __cplusplus
}
#endif

#endif /* SR4_LOC_H */

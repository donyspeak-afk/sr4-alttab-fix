/*
 * sr4_loc.h - runtime localization overrides:
 *   - built-in Ukrainian (loc_get detour, live with [ui] language=uk),
 *   - official language selection (engine language index pre-seed before the
 *     game's language init; startup-only, see sr4_loc.c),
 *   - English subtitles/captions override ([ui] subtitles_en=1, live).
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

#ifdef __cplusplus
}
#endif

#endif /* SR4_LOC_H */

/*
 * sr4_ui_i18n.h - all-language lookup for the mod's own UI strings (r130).
 *
 * Table: g_sr4_ui_i18n[] in src/sr4_ui_i18n_data.c, generated from UI_I18N in
 * tools/loc/build_loc.py (sorted by English key, byte order).
 */
#ifndef SR4_UI_I18N_H
#define SR4_UI_I18N_H

#ifdef __cplusplus
extern "C" {
#endif

/* Returns a pointer to a static string; never NULL.
 *   lang "uk":            uk if non-NULL/non-empty, else the table's uk, else en;
 *   lang fr/de/it/es/pl/ru/jp: the table's translation for en if found and
 *                         non-empty, else en;
 *   any other lang (us, auto, NULL, ...): en.
 * NULL en/uk are treated as "". The table key is the exact English string en. */
const char *sr4_ui_i18n_lookup(const char *en, const char *uk, const char *lang);
/* Number of entries in the generated table (== g_sr4_ui_i18n_count). */
int sr4_ui_i18n_count(void);

#ifdef __cplusplus
}
#endif

#endif /* SR4_UI_I18N_H */

/*
 * sr4_ui.h - runtime Lua UI layer for the combined Steam/Epic online fix.
 *
 * sr4_ui_install() detours the in-memory luaL_loadbuffer of sr_hv.exe so the
 * ten patched interface scripts (tools/lua_ui/patch_lua.py,
 * embedded in sr4_ui_lua_data.c) replace the shipped copies at load time, and
 * registers the native sr4fix_* bridge functions the patched scripts call.
 * In STEAM mode it also patches game_is_pc_epicstore() (RVA 0x4F0830) to push
 * boolean false so the UI takes the Steam-native branches; in EOS passthrough
 * mode that function is left untouched and the bridge reports EOS mode.
 *
 * Everything is runtime-only, memory-only and build-locked (same SHA-256 lock
 * as the rest of the loader); on any signature mismatch the game is left
 * unmodified.
 */
#ifndef SR4_UI_H
#define SR4_UI_H

/* Live backend update after a runtime online mode switch (r136): re-resolves
 * the cached EOS ProductUserId function pointers from the EOS IAT slots and
 * rewrites the game_is_pc_epicstore immediate (false for STEAM, true for EOS).
 * Returns 1 when the Epic-store immediate is in the requested state. */
int sr4_ui_apply_backend(int steam_mode);

/* Installs the Lua UI layer. Call once from DllMain after the online backend
 * has been selected (g_sr4_backend is final). Idempotent.
 * Returns 1 if the luaL_loadbuffer hook is active, 0 if the game was left
 * unmodified. */
int sr4_ui_install(void);
int sr4_ui_installed(void);

#ifdef SR4_SELFTEST
/* Offline test hooks (tests/test_ui.c). */
void sr4_ui_test_set_puid_funcs(void *(*from_string)(const char *), int (*is_valid)(void *));
int sr4_ui_test_match(const char *chunkname);
int sr4_ui_test_parse_tag(const char *s, unsigned long long *out);
int sr4_ui_test_parse_connect(const char *rp, unsigned long long *puid_out, int *flag_out);
int sr4_ui_test_gameid_matches(unsigned long long gameid, unsigned int appid);
/* Builds the normalized VINT wide-blob label for in[0..in_len) + optional ASCII
 * suffix (in_len < 0 uses strlen). Returns the C string length written to out
 * (excluding the trailing NUL), or 0. */
int sr4_ui_test_label(const char *in, int in_len, const char *suffix,
                      unsigned char *out, int cap);
/* sr4fix_trl lookup for the current cfg/engine language without a Lua state. */
const char *sr4_ui_test_trl(const char *en, const char *uk);
#endif

#endif /* SR4_UI_H */

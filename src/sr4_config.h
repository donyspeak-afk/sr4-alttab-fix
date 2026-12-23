/*
 * sr4_config.h - optional user configuration for the extended loader.
 *
 * File: <game>\sr4fix.ini (next to sr_hv.exe / dinput8.dll). If the file does
 * not exist at load time it is created automatically with the defaults below.
 * Missing keys use safe defaults.
 *
 * [online]
 *   mode = auto | steam | eos
 *     auto  - Steam-native shim when launched through Steam, real EOS otherwise
 *     steam - force Steam-native shim (Steam lobbies + Steam P2P; no Epic cross-play)
 *     eos   - force real EOS (original Re-Elected online; required for Steam<->Epic cross-play)
 * [patches]
 *   stability = 1 | 0     (default 1; low-risk co-op/mission stability patches)
 *   loading   = 1 | 0     (default see SR4_DEFAULT_LOADING_PATCHES; low-risk scheduler/join polling)
 *   loading_async = 1 | 0 (default 0; experimental async-cfile set 1A: overlapped cf_open + read pool)
 *   diagnostics = 1 | 0   (default 0; extra network/loading [DIA] lines in sr4_fix.log, applied live)
 * [log]
 *   verbose = 1 | 0       (default 0; DEBUG lines in sr4_fix.log)
 * [ui]
 *   language = auto | us | fr | de | it | es | pl | ru | jp | uk
 *     (default auto: the game's own language; official entries select that
 *      language at engine startup AND live at runtime through the engine's own
 *      language loader/tables; uk = built-in Ukrainian localization over the
 *      English base, live; auto follows the game-detected boot language or a
 *      guarded best-effort detection). The saved INI value always applies at
 *      the next launch, so if a live engine switch is unavailable or fails the
 *      in-game dialog warns that a restart is required for native menus.)
 *   subtitles_en = 0 | 1 (default 0; 0 = native subtitles/captions with the
 *     engine's own flag policy, plus Ukrainian captions served from the
 *     full table when [ui] language=uk; 1 = force English subtitles/captions
 *     on whatever the language)
 *   skip_boot    = 0 | 1 (default 0; 1 = skip the startup loading screen)
 *
 * stability, loading, loading_async, diagnostics, verbose and subtitles_en are
 * applied immediately from the in-game settings screen; mode is also switched
 * live through the native online shutdown/reinit (the saved value still
 * applies at the next launch if a live switch is refused during an active
 * co-op session); only skip_boot takes effect solely on the next launch.
 * diagnostics enables the extra [DIA] network/loading log lines live.
 * Language changes switch the loaded engine tables live via
 * sr4_loc_switch_engine_language(); if the build-locked signatures/data do not
 * match, the value is still saved and takes effect at the next launch.
 */
#ifndef SR4_CONFIG_H
#define SR4_CONFIG_H

#define SR4_ONLINE_AUTO  0
#define SR4_ONLINE_STEAM 1
#define SR4_ONLINE_EOS   2

#define SR4_LANG_AUTO    0   /* game's own language */
#define SR4_LANG_UK      9   /* built-in Ukrainian localization override */

typedef struct Sr4Config {
    int online_mode;     /* SR4_ONLINE_* */
    int stability;       /* 0/1 */
    int loading;         /* 0/1 */
    int loading_async;   /* 0/1 experimental 1A set */
    int diagnostics;     /* 0/1 */
    int verbose;         /* 0/1 */
    int ui_language;     /* SR4_LANG_*: [ui] language (live/detour) */
    int subtitles_en;    /* 0/1: [ui] subtitles_en (force English subtitles override) */
    int skip_boot;       /* 0/1: [ui] skip_boot (skip startup loading screen) */
    int loaded;          /* config file existed (or was auto-created) */
    int created;         /* config file was auto-created with defaults at load */
} Sr4Config;

extern Sr4Config g_sr4_cfg;

/* Loads <game>\sr4fix.ini, auto-creating it with defaults when missing.
 * Never fails; fills defaults first. */
void sr4_config_load(void);
const char *sr4_config_online_mode_name(int mode);
const char *sr4_config_language_name(int lang);

/* Value access for the in-game settings UI / bridge. Keys are the ini names:
 * "mode", "stability", "loading", "loading_async", "diagnostics", "verbose".
 * Returns 1 on success (known key), 0 otherwise. */
int sr4_config_get(const char *key, char *out, int cap);
/* Selectable UI language entries for the in-game settings UI (1-based i).
 * Entry 1 is always "auto"; then the official game languages; then "uk". */
int sr4_lang_option_count(void);
const char *sr4_lang_option_code(int i);
const char *sr4_lang_option_name(int i);
/* Engine language index (code table 0x14614C0) to pre-seed before the game's
 * language init: -1 for auto (leave the engine's own detection untouched),
 * 0 for us/uk (English tables; uk draws Ukrainian through the loc hook),
 * otherwise the official engine index (es=1 it=2 jp=3 de=4 fr=5 pl=10 ru=12). */
int sr4_lang_engine_index(int lang);
/* Updates g_sr4_cfg and rewrites sr4fix.ini. Returns 1 when the value was
 * accepted and the file was saved, 0 on unknown key/invalid value/save error. */
int sr4_config_set(const char *key, const char *value);
/* Result of the last live [online] mode switch attempted by sr4_config_set:
 * SR4_ONLINE_APPLY_NA (0: no live layer / mode unchanged), OK (1), BLOCKED
 * (-1) or FAILED (-2). Used by the settings UI to show the right warning. */
int sr4_config_last_mode_apply(void);
/* Persists the current g_sr4_cfg values to sr4fix.ini (preserving unrelated
 * lines/comments). Returns 1 on success. */
int sr4_config_save(void);

#endif /* SR4_CONFIG_H */

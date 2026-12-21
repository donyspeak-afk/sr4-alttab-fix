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
 *   diagnostics = 1 | 0   (default 0; P0 logging hooks / verbose tracing)
 * [log]
 *   verbose = 1 | 0       (default 0; DEBUG lines in sr4_fix.log)
 *
 * All keys except verbose are read once at DLL load; in-game edits are saved
 * back to sr4fix.ini and take effect on the next launch. verbose is applied
 * immediately as well.
 */
#ifndef SR4_CONFIG_H
#define SR4_CONFIG_H

#define SR4_ONLINE_AUTO  0
#define SR4_ONLINE_STEAM 1
#define SR4_ONLINE_EOS   2

typedef struct Sr4Config {
    int online_mode;     /* SR4_ONLINE_* */
    int stability;       /* 0/1 */
    int loading;         /* 0/1 */
    int loading_async;   /* 0/1 experimental 1A set */
    int diagnostics;     /* 0/1 */
    int verbose;         /* 0/1 */
    int loaded;          /* config file existed (or was auto-created) */
    int created;         /* config file was auto-created with defaults at load */
} Sr4Config;

extern Sr4Config g_sr4_cfg;

/* Loads <game>\sr4fix.ini, auto-creating it with defaults when missing.
 * Never fails; fills defaults first. */
void sr4_config_load(void);
const char *sr4_config_online_mode_name(int mode);

/* Value access for the in-game settings UI / bridge. Keys are the ini names:
 * "mode", "stability", "loading", "loading_async", "diagnostics", "verbose".
 * Returns 1 on success (known key), 0 otherwise. */
int sr4_config_get(const char *key, char *out, int cap);
/* Updates g_sr4_cfg and rewrites sr4fix.ini. Returns 1 when the value was
 * accepted and the file was saved, 0 on unknown key/invalid value/save error. */
int sr4_config_set(const char *key, const char *value);
/* Persists the current g_sr4_cfg values to sr4fix.ini (preserving unrelated
 * lines/comments). Returns 1 on success. */
int sr4_config_save(void);

#endif /* SR4_CONFIG_H */

/*
 * sr4_config.h - optional user configuration for the extended loader.
 *
 * File: <game>\sr4fix.ini (next to sr_hv.exe / dinput8.dll). Missing file or
 * missing keys use safe defaults. Unknown keys are ignored and logged (debug).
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
    int loaded;          /* config file existed and was parsed */
} Sr4Config;

extern Sr4Config g_sr4_cfg;

/* Loads <game>\sr4fix.ini. Never fails; fills defaults first. */
void sr4_config_load(void);
const char *sr4_config_online_mode_name(int mode);

#endif /* SR4_CONFIG_H */

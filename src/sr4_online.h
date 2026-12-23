/*
 * sr4_online.h - online backend selection (Steam-native shim vs real EOS).
 *
 * Selected once at DLL load from <game>\sr4fix.ini [online] mode + launch
 * markers (environment / command line). See online_fix_design.md §4.
 */
#ifndef SR4_ONLINE_H
#define SR4_ONLINE_H

#define SR4_BACKEND_NONE        0   /* not decided yet */
#define SR4_BACKEND_PASSTHROUGH 1   /* real EOS (Epic launch / mode=eos) */
#define SR4_BACKEND_STEAM       2   /* Steam-native EOS shim */

extern volatile LONG g_sr4_backend;

/* Decides the backend (idempotent). Logs the evidence. Returns SR4_BACKEND_*. */
int sr4_online_select_backend(void);
const char *sr4_online_backend_name(int backend);

/* 1 if the main exe's directory contains steam_api64.dll. */
int sr4_online_has_steam_api(void);

/* Live availability probes (safe to call at any time from the UI bridge):
 *   sr4_online_steam_live()  - steam_api64.dll is loaded and next to the exe
 *   sr4_online_eos_available() - real EOS SDK is loaded in this process (EOS
 *     passthrough); false in Steam-shim mode where EOSSDK is not loaded. */
int sr4_online_steam_live(void);
int sr4_online_eos_available(void);
int sr4_online_has_eos_sdk(void);

/* Backend the current [online] mode + launch markers select (no logging, no
 * side effects, ignores the previously latched g_sr4_backend). Used by the
 * live mid-session mode switch. Returns SR4_BACKEND_STEAM/PASSTHROUGH. */
int sr4_online_resolve_backend(void);

/* Live mid-session mode switching (r136). The loader registers a callback
 * that performs the native online shutdown/reinit; sr4_config_set("mode")
 * calls sr4_online_apply_mode() after updating g_sr4_cfg.online_mode. */
#define SR4_ONLINE_APPLY_NA      0   /* no live layer registered (offline/startup): saved only */
#define SR4_ONLINE_APPLY_OK      1
#define SR4_ONLINE_APPLY_BLOCKED (-1) /* refused (active co-op session / safe guard) */
#define SR4_ONLINE_APPLY_FAILED  (-2) /* attempted, native switch failed */
typedef int (*Sr4OnlineModeSwitchFn)(int mode);
void sr4_online_set_mode_switch(Sr4OnlineModeSwitchFn fn);
int sr4_online_apply_mode(int mode);

#endif /* SR4_ONLINE_H */

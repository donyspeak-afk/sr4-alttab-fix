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

#endif /* SR4_ONLINE_H */

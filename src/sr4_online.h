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

#endif /* SR4_ONLINE_H */

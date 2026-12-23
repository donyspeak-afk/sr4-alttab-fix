/*
 * sr4_online.c - online backend selection (see sr4_online.h).
 */
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <string.h>
#include "sr4_online.h"
#include "sr4_config.h"
#include "sr4_log.h"

volatile LONG g_sr4_backend = SR4_BACKEND_NONE;
static Sr4OnlineModeSwitchFn g_mode_switch = NULL;

void sr4_online_set_mode_switch(Sr4OnlineModeSwitchFn fn) {
    InterlockedExchangePointer((PVOID volatile *)&g_mode_switch, (PVOID)fn);
}

int sr4_online_apply_mode(int mode) {
    Sr4OnlineModeSwitchFn fn = (Sr4OnlineModeSwitchFn)InterlockedCompareExchangePointer((PVOID volatile *)&g_mode_switch, NULL, NULL);
    if (!fn) return SR4_ONLINE_APPLY_NA;
    return fn(mode);
}

const char *sr4_online_backend_name(int backend) {
    switch (backend) {
        case SR4_BACKEND_STEAM:       return "steam-shim";
        case SR4_BACKEND_PASSTHROUGH: return "eos-passthrough";
        default:                      return "undecided";
    }
}

static int env_is(const char *name, const char *value) {
    char buf[128];
    DWORD n = GetEnvironmentVariableA(name, buf, (DWORD)sizeof(buf));
    if (n == 0 || n >= sizeof(buf)) return 0;
    return lstrcmpiA(buf, value) == 0;
}

static int env_nonempty(const char *name) {
    char buf[16];
    DWORD n = GetEnvironmentVariableA(name, buf, (DWORD)sizeof(buf));
    return n > 0 && n < sizeof(buf);
}

int sr4_online_has_steam_api(void) {
    wchar_t exe[MAX_PATH];
    wchar_t path[MAX_PATH + 32];
    DWORD n = GetModuleFileNameW(NULL, exe, MAX_PATH);
    if (n == 0 || n >= MAX_PATH) return 0;
    while (n > 0 && exe[n - 1] != L'\\' && exe[n - 1] != L'/') n--;
    if (n == 0) return 0;
    exe[n] = 0;
    wsprintfW(path, L"%ssteam_api64.dll", exe);
    return GetFileAttributesW(path) != INVALID_FILE_ATTRIBUTES;
}

int sr4_online_has_eos_sdk(void) {
    wchar_t exe[MAX_PATH];
    wchar_t path[MAX_PATH + 48];
    DWORD n = GetModuleFileNameW(NULL, exe, MAX_PATH);
    if (n == 0 || n >= MAX_PATH) return 0;
    while (n > 0 && exe[n - 1] != L'\\' && exe[n - 1] != L'/') n--;
    if (n == 0) return 0;
    exe[n] = 0;
    wsprintfW(path, L"%sEOSSDK-Win64-Shipping.dll", exe);
    return GetFileAttributesW(path) != INVALID_FILE_ATTRIBUTES;
}

/* Scans the process command line for Epic Games Launcher / EOS auth markers. */
static int cmdline_has_epic_markers(void) {
    static const char *markers[] = {
        "-epicapp=", "--epicapp=", "-epicenv=", "-epicportal", "--epicportal",
        "-epicuserid=", "-epicsandboxid=", "-epicusername=", "-epiclocale=",
        "-AUTH_TYPE=", "-AUTH_LOGIN=", "-AUTH_PASSWORD=", "-AUTH_SESSION=",
        "-EpicPortal", NULL
    };
    const char *cmd = GetCommandLineA();
    int i;
    if (!cmd) return 0;
    for (i = 0; markers[i]; i++) {
        const char *m = markers[i];
        const char *p = cmd;
        while ((p = strstr(p, m)) != NULL) {
            /* require start-of-string or whitespace/quote before the marker */
            if (p == cmd || p[-1] == ' ' || p[-1] == '\t' || p[-1] == '"') return 1;
            p += 1;
        }
    }
    return 0;
}

static int compute_backend(const char **why_out) {
    int epic_marker, steam_marker;
    int backend;
    const char *why;

    epic_marker = cmdline_has_epic_markers();
    steam_marker = env_is("SteamClientLaunch", "1") ||
                   env_is("SteamGameId", "206420") ||
                   env_is("SteamAppId", "206420") ||
                   env_nonempty("SteamClientDll") ||
                   env_nonempty("SteamClientDll64");

    if (g_sr4_cfg.online_mode == SR4_ONLINE_STEAM) {
        backend = SR4_BACKEND_STEAM;
        why = "sr4fix.ini mode=steam";
    } else if (g_sr4_cfg.online_mode == SR4_ONLINE_EOS) {
        backend = SR4_BACKEND_PASSTHROUGH;
        why = "sr4fix.ini mode=eos";
    } else if (epic_marker) {
        backend = SR4_BACKEND_PASSTHROUGH;
        why = "auto: Epic launcher command-line markers";
    } else if (steam_marker && sr4_online_has_steam_api()) {
        backend = SR4_BACKEND_STEAM;
        why = "auto: Steam launch environment";
    } else if (!sr4_online_has_steam_api()) {
        /* auto never forces the Steam shim when steam_api64.dll is absent:
         * fall back to the real EOS online paths (Epic/offline launch). */
        backend = SR4_BACKEND_PASSTHROUGH;
        why = "auto: steam_api64.dll missing -> real EOS";
    } else {
        backend = SR4_BACKEND_STEAM;
        why = "auto: no Epic markers (default Steam-native)";
    }
    if (why_out) *why_out = why;
    return backend;
}

int sr4_online_resolve_backend(void) {
    return compute_backend(NULL);
}

int sr4_online_select_backend(void) {
    LONG cur = g_sr4_backend;
    int backend = SR4_BACKEND_NONE;
    const char *why = "";
    int epic_marker, steam_marker;

    if (cur != SR4_BACKEND_NONE) return (int)cur;

    epic_marker = cmdline_has_epic_markers();
    steam_marker = env_is("SteamClientLaunch", "1") ||
                   env_is("SteamGameId", "206420") ||
                   env_is("SteamAppId", "206420") ||
                   env_nonempty("SteamClientDll") ||
                   env_nonempty("SteamClientDll64");
    backend = compute_backend(&why);

    if (InterlockedCompareExchange(&g_sr4_backend, backend, SR4_BACKEND_NONE) != SR4_BACKEND_NONE)
        return (int)g_sr4_backend;

    sr4_log(SR4_LOG_INFO, "online: backend=%s (%s)", sr4_online_backend_name(backend), why);
    sr4_log(SR4_LOG_INFO, "online: detection: SteamClientLaunch=%d SteamGameId=%d SteamAppId=%d SteamClientDll=%d epic_cmdline=%d steam_api64_present=%d config=%s(loaded=%d)",
            env_is("SteamClientLaunch", "1"), env_is("SteamGameId", "206420"), env_is("SteamAppId", "206420"),
            env_nonempty("SteamClientDll"), epic_marker, sr4_online_has_steam_api(),
            sr4_config_online_mode_name(g_sr4_cfg.online_mode), g_sr4_cfg.loaded);
    if (backend == SR4_BACKEND_STEAM && !sr4_online_has_steam_api()) {
        sr4_log(SR4_LOG_INFO, "online: WARNING steam_api64.dll missing next to sr_hv.exe; Steam-native mode will fail login cleanly");
    }
    return backend;
}

int sr4_online_steam_live(void) {
    if (!sr4_online_has_steam_api()) return 0;
    return GetModuleHandleA("steam_api64.dll") != NULL;
}

int sr4_online_eos_available(void) {
    if (g_sr4_backend == SR4_BACKEND_PASSTHROUGH) return 1;
    /* Steam-shim mode does not load EOSSDK, but the DLL ships with the game:
     * offering mode=eos in the in-game settings (next launch) is still valid. */
    if (GetModuleHandleA("EOSSDK-Win64-Shipping.dll") != NULL) return 1;
    return sr4_online_has_eos_sdk();
}

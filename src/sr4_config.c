/*
 * sr4_config.c - tiny INI reader for <game>\sr4fix.ini (Win32 only).
 */
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include "sr4_config.h"
#include "sr4_log.h"

#ifndef SR4_DEFAULT_LOADING_PATCHES
#define SR4_DEFAULT_LOADING_PATCHES 0
#endif
#ifndef SR4_DEFAULT_STABILITY_PATCHES
#define SR4_DEFAULT_STABILITY_PATCHES 1
#endif
#ifndef SR4_DEFAULT_DIAGNOSTICS
#define SR4_DEFAULT_DIAGNOSTICS 0
#endif
#ifndef SR4_DEFAULT_LOADING_ASYNC
#define SR4_DEFAULT_LOADING_ASYNC 0
#endif

Sr4Config g_sr4_cfg = { SR4_ONLINE_AUTO, SR4_DEFAULT_STABILITY_PATCHES, SR4_DEFAULT_LOADING_PATCHES, SR4_DEFAULT_LOADING_ASYNC, SR4_DEFAULT_DIAGNOSTICS, 0, 0 };

const char *sr4_config_online_mode_name(int mode) {
    switch (mode) {
        case SR4_ONLINE_STEAM: return "steam";
        case SR4_ONLINE_EOS:   return "eos";
        default:               return "auto";
    }
}

static char lower_ch(char c) { return (c >= 'A' && c <= 'Z') ? (char)(c - 'A' + 'a') : c; }

static int str_ieq(const char *a, const char *b) {
    while (*a && *b) {
        if (lower_ch(*a) != lower_ch(*b)) return 0;
        a++; b++;
    }
    return *a == 0 && *b == 0;
}

static int str_ieq_n(const char *a, const char *b, int n) {
    int i;
    for (i = 0; i < n; i++) {
        if (lower_ch(a[i]) != lower_ch(b[i])) return 0;
    }
    return 1;
}

static int parse_bool(const char *v, int def) {
    if (!v || !v[0]) return def;
    if (v[0] == '1' || v[0] == 't' || v[0] == 'T' || v[0] == 'y' || v[0] == 'Y') return 1;
    if (v[0] == '0' || v[0] == 'f' || v[0] == 'F' || v[0] == 'n' || v[0] == 'N') return 0;
    if (str_ieq(v, "on")) return 1;
    if (str_ieq(v, "off")) return 0;
    return def;
}

static char *trim(char *s) {
    char *e;
    while (*s == ' ' || *s == '\t' || *s == '\r' || *s == '\n') s++;
    e = s;
    while (*e) e++;
    while (e > s && (e[-1] == ' ' || e[-1] == '\t' || e[-1] == '\r' || e[-1] == '\n')) e--;
    *e = 0;
    return s;
}

void sr4_config_load(void) {
    wchar_t exe[MAX_PATH];
    wchar_t path[MAX_PATH + 32];
    DWORD n, size = 0, got = 0;
    HANDLE h;
    char *buf;
    char *p;
    int section_online = 0, section_patches = 0, section_log = 0;

    g_sr4_cfg.online_mode = SR4_ONLINE_AUTO;
    g_sr4_cfg.stability = SR4_DEFAULT_STABILITY_PATCHES;
    g_sr4_cfg.loading = SR4_DEFAULT_LOADING_PATCHES;
    g_sr4_cfg.loading_async = SR4_DEFAULT_LOADING_ASYNC;
    g_sr4_cfg.diagnostics = SR4_DEFAULT_DIAGNOSTICS;
    g_sr4_cfg.verbose = 0;
    g_sr4_cfg.loaded = 0;

    n = GetModuleFileNameW(NULL, exe, MAX_PATH);
    if (n == 0 || n >= MAX_PATH) return;
    while (n > 0 && exe[n - 1] != L'\\' && exe[n - 1] != L'/') n--;
    if (n == 0) return;
    exe[n] = 0;
    wsprintfW(path, L"%ssr4fix.ini", exe);
    h = CreateFileW(path, GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE,
                    NULL, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, NULL);
    if (h == INVALID_HANDLE_VALUE) return;
    size = GetFileSize(h, NULL);
    if (size == 0 || size > 65536) { CloseHandle(h); return; }
    buf = (char *)HeapAlloc(GetProcessHeap(), 0, (SIZE_T)size + 1);
    if (!buf) { CloseHandle(h); return; }
    if (!ReadFile(h, buf, size, &got, NULL)) got = 0;
    CloseHandle(h);
    buf[got] = 0;
    g_sr4_cfg.loaded = 1;

    p = buf;
    while (*p) {
        char *line = p;
        char *eq;
        while (*p && *p != '\n' && *p != '\r') p++;
        if (*p) { *p++ = 0; while (*p == '\n' || *p == '\r') *p++ = 0; }
        line = trim(line);
        if (!line[0] || line[0] == ';' || line[0] == '#') continue;
        if (line[0] == '[') {
            char *end = line;
            while (*end && *end != ']') end++;
            *end = 0;
            section_online = str_ieq(line + 1, "online");
            section_patches = str_ieq(line + 1, "patches");
            section_log = str_ieq(line + 1, "log");
            continue;
        }
        eq = line;
        while (*eq && *eq != '=') eq++;
        if (*eq != '=') continue;
        *eq++ = 0;
        {
            char *key = trim(line);
            char *val = trim(eq);
            /* strip trailing inline comments introduced by ';' or '#' after whitespace */
            char *c = val;
            while (*c && *c != ';' && *c != '#') c++;
            if (*c) { *c = 0; val = trim(val); }
            if (section_online && str_ieq(key, "mode")) {
                if (str_ieq(val, "steam") || str_ieq(val, "steam-native") || str_ieq(val, "steam_native"))
                    g_sr4_cfg.online_mode = SR4_ONLINE_STEAM;
                else if (str_ieq(val, "eos") || str_ieq(val, "epic") || str_ieq(val, "crossplay"))
                    g_sr4_cfg.online_mode = SR4_ONLINE_EOS;
                else
                    g_sr4_cfg.online_mode = SR4_ONLINE_AUTO;
            } else if (section_patches && str_ieq(key, "stability")) {
                g_sr4_cfg.stability = parse_bool(val, g_sr4_cfg.stability);
            } else if (section_patches && str_ieq(key, "loading")) {
                g_sr4_cfg.loading = parse_bool(val, g_sr4_cfg.loading);
            } else if (section_patches && str_ieq(key, "loading_async")) {
                g_sr4_cfg.loading_async = parse_bool(val, g_sr4_cfg.loading_async);
            } else if (section_patches && str_ieq(key, "diagnostics")) {
                g_sr4_cfg.diagnostics = parse_bool(val, g_sr4_cfg.diagnostics);
            } else if (section_log && str_ieq(key, "verbose")) {
                g_sr4_cfg.verbose = parse_bool(val, g_sr4_cfg.verbose);
            }
        }
    }
    HeapFree(GetProcessHeap(), 0, buf);
    (void)str_ieq_n;
    (void)section_log;
}

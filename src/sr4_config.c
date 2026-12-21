/*
 * sr4_config.c - tiny INI reader/writer for <game>\sr4fix.ini (Win32 only).
 *
 * sr4_config_load() creates the file with commented defaults when it is
 * missing. sr4_config_save() rewrites the known keys in place (keeping
 * unrelated lines and comments) using a temp file + replace.
 */
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <string.h>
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

Sr4Config g_sr4_cfg = { SR4_ONLINE_AUTO, SR4_DEFAULT_STABILITY_PATCHES, SR4_DEFAULT_LOADING_PATCHES, SR4_DEFAULT_LOADING_ASYNC, SR4_DEFAULT_DIAGNOSTICS, 0, 0, 0 };

static wchar_t g_cfg_path[MAX_PATH + 32];
static int g_cfg_path_ok = 0;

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

static int cfg_ensure_path(void) {
    wchar_t exe[MAX_PATH];
    DWORD n;
    if (g_cfg_path_ok) return 1;
    n = GetModuleFileNameW(NULL, exe, MAX_PATH);
    if (n == 0 || n >= MAX_PATH) return 0;
    while (n > 0 && exe[n - 1] != L'\\' && exe[n - 1] != L'/') n--;
    if (n == 0) return 0;
    exe[n] = 0;
    wsprintfW(g_cfg_path, L"%ssr4fix.ini", exe);
    g_cfg_path_ok = 1;
    return 1;
}

static int cfg_format_default(char *buf, int cap) {
    char tmp[1024];
    int n = wsprintfA(tmp,
        "; SR4 Fix configuration (auto-created with defaults; safe to edit).\r\n"
        "; Online mode and the switches below can also be changed in-game:\r\n"
        "; pause menu -> Co-op options -> SR4 Fix settings.\r\n"
        "; [online] mode = auto | steam | eos\r\n"
        ";   auto  = Steam-native shim when launched through Steam, EOS otherwise\r\n"
        ";   steam = force Steam-native (Steam friends/lobbies; no Epic cross-play)\r\n"
        ";   eos   = force Epic Online Services (original online; Steam<->Epic cross-play)\r\n"
        "; Changes to mode or [patches] take effect after restarting the game.\r\n"
        "[online]\r\n"
        "mode=auto\r\n"
        "[patches]\r\n"
        "stability=%d\r\n"
        "loading=%d\r\n"
        "loading_async=%d\r\n"
        "diagnostics=%d\r\n"
        "[log]\r\n"
        "verbose=%d\r\n",
        SR4_DEFAULT_STABILITY_PATCHES, SR4_DEFAULT_LOADING_PATCHES,
        SR4_DEFAULT_LOADING_ASYNC, SR4_DEFAULT_DIAGNOSTICS, 0);
    if (n <= 0 || n >= (int)sizeof(tmp)) return 0;
    if (n >= cap) n = cap - 1;
    memcpy(buf, tmp, (size_t)n);
    buf[n] = 0;
    return n;
}

static void cfg_create_default_file(void) {
    char text[1024];
    int len;
    DWORD wr = 0;
    HANDLE h;
    if (!cfg_ensure_path()) return;
    len = cfg_format_default(text, (int)sizeof(text));
    if (len <= 0) return;
    h = CreateFileW(g_cfg_path, GENERIC_WRITE, FILE_SHARE_READ, NULL, CREATE_NEW, FILE_ATTRIBUTE_NORMAL, NULL);
    if (h == INVALID_HANDLE_VALUE) {
        sr4_log(SR4_LOG_INFO, "config: sr4fix.ini missing and could not be created (err %lu); using built-in defaults",
                (unsigned long)GetLastError());
        return;
    }
    if (WriteFile(h, text, (DWORD)len, &wr, NULL) && wr == (DWORD)len) {
        g_sr4_cfg.created = 1;
        g_sr4_cfg.loaded = 1;
        sr4_log(SR4_LOG_INFO, "config: created default sr4fix.ini (%lu bytes)", (unsigned long)wr);
    } else {
        sr4_log(SR4_LOG_INFO, "config: failed to write default sr4fix.ini (err %lu); using built-in defaults",
                (unsigned long)GetLastError());
    }
    CloseHandle(h);
}

void sr4_config_load(void) {
    wchar_t path[MAX_PATH + 32];
    DWORD size = 0, got = 0;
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
    g_sr4_cfg.created = 0;

    if (!cfg_ensure_path()) return;
    memcpy(path, g_cfg_path, sizeof(path));
    h = CreateFileW(path, GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE,
                    NULL, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, NULL);
    if (h == INVALID_HANDLE_VALUE) {
        cfg_create_default_file();
        return;
    }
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
    (void)section_log;
}

/* ============================================================ values */

static int cfg_copy_out(char *out, int cap, const char *v) {
    int i = 0;
    if (!out || cap <= 0) return 0;
    while (v && v[i] && i < cap - 1) { out[i] = v[i]; i++; }
    out[i] = 0;
    return 1;
}

int sr4_config_get(const char *key, char *out, int cap) {
    const char *v = NULL;
    if (!key || !out || cap <= 0) return 0;
    out[0] = 0;
    if (str_ieq(key, "mode") || str_ieq(key, "online_mode"))
        v = sr4_config_online_mode_name(g_sr4_cfg.online_mode);
    else if (str_ieq(key, "stability"))
        v = g_sr4_cfg.stability ? "1" : "0";
    else if (str_ieq(key, "loading"))
        v = g_sr4_cfg.loading ? "1" : "0";
    else if (str_ieq(key, "loading_async"))
        v = g_sr4_cfg.loading_async ? "1" : "0";
    else if (str_ieq(key, "diagnostics"))
        v = g_sr4_cfg.diagnostics ? "1" : "0";
    else if (str_ieq(key, "verbose"))
        v = g_sr4_cfg.verbose ? "1" : "0";
    else
        return 0;
    return cfg_copy_out(out, cap, v);
}

/* ============================================================ save */

enum { CFG_SEC_NONE = 0, CFG_SEC_ONLINE, CFG_SEC_PATCHES, CFG_SEC_LOG, CFG_SEC_OTHER };

static int cfg_append(char *dst, DWORD *pos, DWORD cap, const char *s, DWORD len) {
    if (*pos + len > cap) return 0;
    memcpy(dst + *pos, s, len);
    *pos += len;
    return 1;
}

static int cfg_append_str(char *dst, DWORD *pos, DWORD cap, const char *s) {
    return cfg_append(dst, pos, cap, s, (DWORD)strlen(s));
}

static int cfg_append_kv(char *dst, DWORD *pos, DWORD cap, const char *key, const char *val) {
    return cfg_append_str(dst, pos, cap, key) &&
           cfg_append_str(dst, pos, cap, "=") &&
           cfg_append_str(dst, pos, cap, val) &&
           cfg_append_str(dst, pos, cap, "\r\n");
}

int sr4_config_save(void) {
    const DWORD in_cap = 65536;
    const DWORD out_cap = 131072;
    HANDLE h;
    DWORD size = 0, got = 0, pos = 0, i;
    char *in = NULL, *out = NULL, *work = NULL;
    int section = CFG_SEC_NONE, ok = 1;
    int wrote_mode = 0, wrote_stability = 0, wrote_loading = 0, wrote_loading_async = 0;
    int wrote_diagnostics = 0, wrote_verbose = 0;
    wchar_t tmp[MAX_PATH + 48];

    if (!cfg_ensure_path()) return 0;
    in = (char *)HeapAlloc(GetProcessHeap(), 0, in_cap);
    out = (char *)HeapAlloc(GetProcessHeap(), 0, out_cap);
    work = (char *)HeapAlloc(GetProcessHeap(), 0, in_cap);
    if (!in || !out || !work) {
        if (in) HeapFree(GetProcessHeap(), 0, in);
        if (out) HeapFree(GetProcessHeap(), 0, out);
        if (work) HeapFree(GetProcessHeap(), 0, work);
        return 0;
    }
    h = CreateFileW(g_cfg_path, GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE,
                    NULL, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, NULL);
    if (h != INVALID_HANDLE_VALUE) {
        size = GetFileSize(h, NULL);
        if (size > 0 && size < in_cap) {
            if (!ReadFile(h, in, size, &got, NULL)) got = 0;
        }
        CloseHandle(h);
    }
    in[got] = 0;

    i = 0;
    while (i < got && ok) {
        DWORD line_start = i, line_len;
        char *t;
        while (i < got && in[i] != '\n' && in[i] != '\r') i++;
        line_len = i - line_start;
        while (i < got && (in[i] == '\n' || in[i] == '\r')) i++;
        if (line_len >= in_cap) line_len = in_cap - 1;
        memcpy(work, in + line_start, line_len);
        work[line_len] = 0;
        t = trim(work);
        if (t[0] == '[') {
            char *e = t;
            while (*e && *e != ']') e++;
            if (*e == ']') {
                *e = 0;
                if (str_ieq(t + 1, "online")) section = CFG_SEC_ONLINE;
                else if (str_ieq(t + 1, "patches")) section = CFG_SEC_PATCHES;
                else if (str_ieq(t + 1, "log")) section = CFG_SEC_LOG;
                else section = CFG_SEC_OTHER;
            } else {
                section = CFG_SEC_OTHER;
            }
            if (!cfg_append(out, &pos, out_cap, in + line_start, line_len) ||
                !cfg_append_str(out, &pos, out_cap, "\r\n")) ok = 0;
            continue;
        }
        if (t[0] && t[0] != ';' && t[0] != '#') {
            char *eq = t;
            while (*eq && *eq != '=') eq++;
            if (*eq == '=') {
                char *key;
                int *flag = NULL;
                const char *val = NULL;
                const char *ckey = NULL;
                *eq = 0;
                key = trim(t);
                if (section == CFG_SEC_ONLINE && str_ieq(key, "mode")) {
                    flag = &wrote_mode; val = sr4_config_online_mode_name(g_sr4_cfg.online_mode); ckey = "mode";
                } else if (section == CFG_SEC_PATCHES && str_ieq(key, "stability")) {
                    flag = &wrote_stability; val = g_sr4_cfg.stability ? "1" : "0"; ckey = "stability";
                } else if (section == CFG_SEC_PATCHES && str_ieq(key, "loading")) {
                    flag = &wrote_loading; val = g_sr4_cfg.loading ? "1" : "0"; ckey = "loading";
                } else if (section == CFG_SEC_PATCHES && str_ieq(key, "loading_async")) {
                    flag = &wrote_loading_async; val = g_sr4_cfg.loading_async ? "1" : "0"; ckey = "loading_async";
                } else if (section == CFG_SEC_PATCHES && str_ieq(key, "diagnostics")) {
                    flag = &wrote_diagnostics; val = g_sr4_cfg.diagnostics ? "1" : "0"; ckey = "diagnostics";
                } else if (section == CFG_SEC_LOG && str_ieq(key, "verbose")) {
                    flag = &wrote_verbose; val = g_sr4_cfg.verbose ? "1" : "0"; ckey = "verbose";
                }
                if (flag) {
                    if (!*flag) {
                        *flag = 1;
                        if (!cfg_append_kv(out, &pos, out_cap, ckey, val)) ok = 0;
                    }
                    /* duplicate keys for the same setting are dropped */
                    continue;
                }
            }
        }
        if (!cfg_append(out, &pos, out_cap, in + line_start, line_len) ||
            !cfg_append_str(out, &pos, out_cap, "\r\n")) ok = 0;
    }

    if (ok) {
        if (!wrote_mode) {
            ok = cfg_append_str(out, &pos, out_cap, "[online]\r\n") &&
                 cfg_append_kv(out, &pos, out_cap, "mode", sr4_config_online_mode_name(g_sr4_cfg.online_mode));
        }
        if (ok && (!wrote_stability || !wrote_loading || !wrote_loading_async || !wrote_diagnostics)) {
            ok = cfg_append_str(out, &pos, out_cap, "[patches]\r\n");
            if (ok && !wrote_stability) ok = cfg_append_kv(out, &pos, out_cap, "stability", g_sr4_cfg.stability ? "1" : "0");
            if (ok && !wrote_loading) ok = cfg_append_kv(out, &pos, out_cap, "loading", g_sr4_cfg.loading ? "1" : "0");
            if (ok && !wrote_loading_async) ok = cfg_append_kv(out, &pos, out_cap, "loading_async", g_sr4_cfg.loading_async ? "1" : "0");
            if (ok && !wrote_diagnostics) ok = cfg_append_kv(out, &pos, out_cap, "diagnostics", g_sr4_cfg.diagnostics ? "1" : "0");
        }
        if (ok && !wrote_verbose) {
            ok = cfg_append_str(out, &pos, out_cap, "[log]\r\n") &&
                 cfg_append_kv(out, &pos, out_cap, "verbose", g_sr4_cfg.verbose ? "1" : "0");
        }
    }

    if (ok) {
        wsprintfW(tmp, L"%s.tmp", g_cfg_path);
        h = CreateFileW(tmp, GENERIC_WRITE, FILE_SHARE_READ, NULL, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, NULL);
        if (h == INVALID_HANDLE_VALUE) {
            ok = 0;
        } else {
            DWORD wr = 0;
            if (!WriteFile(h, out, pos, &wr, NULL) || wr != pos) ok = 0;
            CloseHandle(h);
            if (ok && !MoveFileExW(tmp, g_cfg_path, MOVEFILE_REPLACE_EXISTING | MOVEFILE_WRITE_THROUGH))
                ok = 0;
            if (!ok) DeleteFileW(tmp);
        }
    }
    HeapFree(GetProcessHeap(), 0, in);
    HeapFree(GetProcessHeap(), 0, out);
    HeapFree(GetProcessHeap(), 0, work);
    return ok;
}

int sr4_config_set(const char *key, const char *value) {
    int changed = 0, save_ok;
    if (!key || !value) return 0;
    if (str_ieq(key, "mode") || str_ieq(key, "online_mode")) {
        int m;
        if (str_ieq(value, "auto")) m = SR4_ONLINE_AUTO;
        else if (str_ieq(value, "steam") || str_ieq(value, "steam-native") || str_ieq(value, "steam_native")) m = SR4_ONLINE_STEAM;
        else if (str_ieq(value, "eos") || str_ieq(value, "epic") || str_ieq(value, "crossplay")) m = SR4_ONLINE_EOS;
        else return 0;
        changed = (g_sr4_cfg.online_mode != m);
        g_sr4_cfg.online_mode = m;
    } else if (str_ieq(key, "stability") || str_ieq(key, "loading") || str_ieq(key, "loading_async") ||
               str_ieq(key, "diagnostics") || str_ieq(key, "verbose")) {
        int b = parse_bool(value, -1);
        int *field;
        if (b < 0) return 0;
        if (str_ieq(key, "stability")) field = &g_sr4_cfg.stability;
        else if (str_ieq(key, "loading")) field = &g_sr4_cfg.loading;
        else if (str_ieq(key, "loading_async")) field = &g_sr4_cfg.loading_async;
        else if (str_ieq(key, "diagnostics")) field = &g_sr4_cfg.diagnostics;
        else field = &g_sr4_cfg.verbose;
        changed = (*field != b);
        *field = b;
        if (field == &g_sr4_cfg.verbose) sr4_log_set_verbose(g_sr4_cfg.verbose);
    } else {
        return 0;
    }
    save_ok = sr4_config_save();
    sr4_log(SR4_LOG_INFO, "config: set %s=%s changed=%d saved=%d", key, value, changed, save_ok);
    return save_ok;
}

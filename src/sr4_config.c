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
#include "sr4_extra_patches.h"
#include "sr4_loc.h"
#include "sr4_online.h"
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
#ifndef SR4_DEFAULT_UI_LANGUAGE
#define SR4_DEFAULT_UI_LANGUAGE 0
#endif

#ifndef SR4_DEFAULT_SUBTITLES_EN
#define SR4_DEFAULT_SUBTITLES_EN 0
#endif
#ifndef SR4_DEFAULT_SKIP_BOOT
#define SR4_DEFAULT_SKIP_BOOT 0
#endif

/* Selectable [ui] language values, in settings-row order.  Index 0 is auto
 * (the game's own language), 1..8 are the official Saints Row IV languages
 * supported by the engine (matching the *_xx.le_strings suffixes and the
 * engine's language whitelist; nl/cz are rejected by the engine) and 9 is
 * built-in Ukrainian. */
typedef struct Sr4LangDef { const char *code; const char *name; int engine; } Sr4LangDef;
static const Sr4LangDef g_lang_defs[] = {
    { "auto", "AUTO (GAME)", -1 },
    { "us",   "ENGLISH",      0 },
    { "fr",   "FRAN\u00c7AIS", 5 },
    { "de",   "DEUTSCH",      4 },
    { "it",   "ITALIANO",     2 },
    { "es",   "ESPA\u00d1OL", 1 },
    { "pl",   "POLSKI",      10 },
    { "ru",   "\u0420\u0423\u0421\u0421\u041a\u0418\u0419", 12 },
    { "jp",   "\u65e5\u672c\u8a9e", 3 },
    { "uk",   "\u0423\u041a\u0420\u0410\u0407\u041d\u0421\u042c\u041a\u0410", 0 },
};
#define SR4_LANG_DEF_COUNT ((int)(sizeof(g_lang_defs) / sizeof(g_lang_defs[0])))

Sr4Config g_sr4_cfg = { SR4_ONLINE_AUTO, SR4_DEFAULT_STABILITY_PATCHES, SR4_DEFAULT_LOADING_PATCHES, SR4_DEFAULT_LOADING_ASYNC, SR4_DEFAULT_DIAGNOSTICS, 0, SR4_DEFAULT_UI_LANGUAGE, SR4_DEFAULT_SUBTITLES_EN, SR4_DEFAULT_SKIP_BOOT, 0, 0 };

static wchar_t g_cfg_path[MAX_PATH + 32];
static int g_cfg_path_ok = 0;

const char *sr4_config_online_mode_name(int mode) {
    switch (mode) {
        case SR4_ONLINE_STEAM: return "steam";
        case SR4_ONLINE_EOS:   return "eos";
        default:               return "auto";
    }
}

const char *sr4_config_language_name(int lang) {
    if (lang < 0 || lang >= SR4_LANG_DEF_COUNT) lang = SR4_LANG_AUTO;
    return g_lang_defs[lang].code;
}

int sr4_lang_option_count(void) {
    return SR4_LANG_DEF_COUNT;
}

const char *sr4_lang_option_code(int i) {
    if (i < 1 || i > SR4_LANG_DEF_COUNT) return NULL;
    return g_lang_defs[i - 1].code;
}

const char *sr4_lang_option_name(int i) {
    if (i < 1 || i > SR4_LANG_DEF_COUNT) return NULL;
    return g_lang_defs[i - 1].name;
}

int sr4_lang_engine_index(int lang) {
    if (lang < 0 || lang >= SR4_LANG_DEF_COUNT) return -1;
    return g_lang_defs[lang].engine;
}

static char lower_ch(char c) { return (c >= 'A' && c <= 'Z') ? (char)(c - 'A' + 'a') : c; }

static int str_ieq(const char *a, const char *b) {
    while (*a && *b) {
        if (lower_ch(*a) != lower_ch(*b)) return 0;
        a++; b++;
    }
    return *a == 0 && *b == 0;
}

static int lang_from_value(const char *v) {
    int i;
    if (!v || !v[0]) return -1;
    for (i = 0; i < SR4_LANG_DEF_COUNT; i++) {
        if (str_ieq(v, g_lang_defs[i].code)) return i;
    }
    if (str_ieq(v, "en") || str_ieq(v, "english")) return 1;
    if (str_ieq(v, "ja") || str_ieq(v, "japanese")) return 8;
    if (str_ieq(v, "ua") || str_ieq(v, "ukrainian") || str_ieq(v, "uk_ua")) return SR4_LANG_UK;
    if (str_ieq(v, "game")) return SR4_LANG_AUTO;
    return -1; /* includes legacy nl/cz: engine rejects them -> auto */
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
    char tmp[2048];
    int n = wsprintfA(tmp,
        "; SR4 Fix configuration (auto-created with defaults; safe to edit).\r\n"
        "; Everything below can also be changed in-game:\r\n"
        "; pause menu -> Options -> SR4 FIX (language, subtitles, skip_boot).\r\n"
        "; pause menu -> CO-OP (online mode, patches, diagnostics, verbose log).\r\n"
        "; [online] mode = auto | steam | eos\r\n"
        ";   auto  = Steam-native shim when launched through Steam, EOS otherwise\r\n"
        ";   steam = force Steam-native (Steam friends/lobbies; no Epic cross-play)\r\n"
        ";   eos   = force Epic Online Services (original online; Steam<->Epic cross-play)\r\n"
        "; skip_boot takes effect on the next launch; the other switches apply live.\r\n"
        "[online]\r\n"
        "mode=auto\r\n"
        "[patches]\r\n"
        "stability=%d\r\n"
        "loading=%d\r\n"
        "loading_async=%d\r\n"
        "diagnostics=%d\r\n"
        "[log]\r\n"
        "verbose=%d\r\n"
        "[ui]\r\n"
        "; language = auto | us | fr | de | it | es | pl | ru | jp | uk\r\n"
        ";   auto = game's own language; official codes load that language's\r\n"
        ";   tables at startup; uk = built-in Ukrainian localization (live)\r\n"
        "language=%s\r\n"
        "; subtitles_en = 1 forces English subtitles whatever language is selected\r\n"
        ";   0 = native subtitles (Ukrainian captions with language=uk; Gameplay toggle applies)\r\n"
        "subtitles_en=%d\r\n"
        "; skip_boot = 1 skips startup logos/loading and opens the main menu sooner\r\n"
        "skip_boot=%d\r\n",
        SR4_DEFAULT_STABILITY_PATCHES, SR4_DEFAULT_LOADING_PATCHES,
        SR4_DEFAULT_LOADING_ASYNC, SR4_DEFAULT_DIAGNOSTICS, 0,
        sr4_config_language_name(SR4_DEFAULT_UI_LANGUAGE),
        SR4_DEFAULT_SUBTITLES_EN, SR4_DEFAULT_SKIP_BOOT);
    if (n <= 0 || n >= (int)sizeof(tmp)) return 0;
    if (n >= cap) n = cap - 1;
    memcpy(buf, tmp, (size_t)n);
    buf[n] = 0;
    return n;
}

static void cfg_create_default_file(void) {
    char text[2048];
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
    int section_online = 0, section_patches = 0, section_log = 0, section_ui = 0;

    g_sr4_cfg.online_mode = SR4_ONLINE_AUTO;
    g_sr4_cfg.stability = SR4_DEFAULT_STABILITY_PATCHES;
    g_sr4_cfg.loading = SR4_DEFAULT_LOADING_PATCHES;
    g_sr4_cfg.loading_async = SR4_DEFAULT_LOADING_ASYNC;
    g_sr4_cfg.diagnostics = SR4_DEFAULT_DIAGNOSTICS;
    g_sr4_cfg.verbose = 0;
    g_sr4_cfg.ui_language = SR4_DEFAULT_UI_LANGUAGE;
    g_sr4_cfg.subtitles_en = SR4_DEFAULT_SUBTITLES_EN;
    g_sr4_cfg.skip_boot = SR4_DEFAULT_SKIP_BOOT;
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
            section_ui = str_ieq(line + 1, "ui");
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
            } else if (section_ui && str_ieq(key, "language")) {
                int l = lang_from_value(val);
                g_sr4_cfg.ui_language = (l >= 0) ? l : SR4_LANG_AUTO;
            } else if (section_ui && str_ieq(key, "subtitles_en")) {
                g_sr4_cfg.subtitles_en = parse_bool(val, g_sr4_cfg.subtitles_en);
            } else if (section_ui && str_ieq(key, "skip_boot")) {
                g_sr4_cfg.skip_boot = parse_bool(val, g_sr4_cfg.skip_boot);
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
    else if (str_ieq(key, "language"))
        v = sr4_config_language_name(g_sr4_cfg.ui_language);
    else if (str_ieq(key, "subtitles_en"))
        v = g_sr4_cfg.subtitles_en ? "1" : "0";
    else if (str_ieq(key, "skip_boot"))
        v = g_sr4_cfg.skip_boot ? "1" : "0";
    else
        return 0;
    return cfg_copy_out(out, cap, v);
}

/* ============================================================ save */

enum { CFG_SEC_NONE = 0, CFG_SEC_ONLINE, CFG_SEC_PATCHES, CFG_SEC_LOG, CFG_SEC_UI, CFG_SEC_OTHER };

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

/* Builds "key=val\r\n" into a small local block (bounds are sized by caller). */
static DWORD cfg_buf_kv(char *dst, DWORD len, DWORD cap, const char *key, const char *val) {
    int n = wsprintfA(dst + len, "%s=%s\r\n", key, val);
    if (n <= 0 || (DWORD)n >= cap - len) return len;
    return len + (DWORD)n;
}

/* Inserts a small block at an earlier output offset (shifts the tail right). */
static int cfg_splice(char *out, DWORD *pos, DWORD cap, DWORD at, const char *ins, DWORD n) {
    if (n == 0) return 1;
    if (at > *pos || *pos + n >= cap) return 0;
    memmove(out + at + n, out + at, (size_t)(*pos - at));
    memcpy(out + at, ins, n);
    *pos += n;
    return 1;
}

int sr4_config_save(void) {
    const DWORD in_cap = 65536;
    const DWORD out_cap = 131072;
    HANDLE h;
    DWORD size = 0, got = 0, pos = 0, i;
    char *in = NULL, *out = NULL, *work = NULL;
    int section = CFG_SEC_NONE, ok = 1;
    int wrote_mode = 0, wrote_stability = 0, wrote_loading = 0, wrote_loading_async = 0;
    int wrote_diagnostics = 0, wrote_verbose = 0, wrote_language = 0;
    int wrote_subtitles_en = 0, wrote_skip_boot = 0;
    /* End offset of each known section in `out` (0xFFFFFFFF = section absent),
     * so keys added by a newer version are inserted inside the existing
     * section instead of appending a duplicate [section] header. */
    DWORD sec_end[5] = { 0xFFFFFFFFu, 0xFFFFFFFFu, 0xFFFFFFFFu, 0xFFFFFFFFu, 0xFFFFFFFFu };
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
            if (section >= CFG_SEC_ONLINE && section <= CFG_SEC_UI &&
                sec_end[section] == 0xFFFFFFFFu) {
                sec_end[section] = pos;
            }
            while (*e && *e != ']') e++;
            if (*e == ']') {
                *e = 0;
                if (str_ieq(t + 1, "online")) section = CFG_SEC_ONLINE;
                else if (str_ieq(t + 1, "patches")) section = CFG_SEC_PATCHES;
                else if (str_ieq(t + 1, "log")) section = CFG_SEC_LOG;
                else if (str_ieq(t + 1, "ui")) section = CFG_SEC_UI;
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
                } else if (section == CFG_SEC_UI && str_ieq(key, "language")) {
                    flag = &wrote_language; val = sr4_config_language_name(g_sr4_cfg.ui_language); ckey = "language";
                } else if (section == CFG_SEC_UI && str_ieq(key, "subtitles_en")) {
                    flag = &wrote_subtitles_en; val = g_sr4_cfg.subtitles_en ? "1" : "0"; ckey = "subtitles_en";
                } else if (section == CFG_SEC_UI && str_ieq(key, "skip_boot")) {
                    flag = &wrote_skip_boot; val = g_sr4_cfg.skip_boot ? "1" : "0"; ckey = "skip_boot";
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

    if (ok && section >= CFG_SEC_ONLINE && section <= CFG_SEC_UI &&
        sec_end[section] == 0xFFFFFFFFu) {
        sec_end[section] = pos;
    }

    if (ok) {
        /* Missing keys for existing sections: collect blocks, insert each at
         * the recorded end of its section (latest offset first). Sections not
         * present in the file are appended with their header at the end. */
        char blk_online[128], blk_patches[320], blk_log[128], blk_ui[320];
        DWORD len_online = 0, len_patches = 0, len_log = 0, len_ui = 0;
        struct { DWORD at; const char *buf; DWORD len; } ins[4];
        int ins_count = 0, a, b;
        DWORD append_online = (sec_end[CFG_SEC_ONLINE] == 0xFFFFFFFFu);
        DWORD append_patches = (sec_end[CFG_SEC_PATCHES] == 0xFFFFFFFFu);
        DWORD append_log = (sec_end[CFG_SEC_LOG] == 0xFFFFFFFFu);
        DWORD append_ui = (sec_end[CFG_SEC_UI] == 0xFFFFFFFFu);

        if (!wrote_mode) {
            len_online = cfg_buf_kv(blk_online, len_online, sizeof(blk_online), "mode",
                                    sr4_config_online_mode_name(g_sr4_cfg.online_mode));
        }
        if (!wrote_stability) len_patches = cfg_buf_kv(blk_patches, len_patches, sizeof(blk_patches), "stability", g_sr4_cfg.stability ? "1" : "0");
        if (!wrote_loading) len_patches = cfg_buf_kv(blk_patches, len_patches, sizeof(blk_patches), "loading", g_sr4_cfg.loading ? "1" : "0");
        if (!wrote_loading_async) len_patches = cfg_buf_kv(blk_patches, len_patches, sizeof(blk_patches), "loading_async", g_sr4_cfg.loading_async ? "1" : "0");
        if (!wrote_diagnostics) len_patches = cfg_buf_kv(blk_patches, len_patches, sizeof(blk_patches), "diagnostics", g_sr4_cfg.diagnostics ? "1" : "0");
        if (!wrote_verbose) len_log = cfg_buf_kv(blk_log, len_log, sizeof(blk_log), "verbose", g_sr4_cfg.verbose ? "1" : "0");
        if (!wrote_language) len_ui = cfg_buf_kv(blk_ui, len_ui, sizeof(blk_ui), "language", sr4_config_language_name(g_sr4_cfg.ui_language));
        if (!wrote_subtitles_en) len_ui = cfg_buf_kv(blk_ui, len_ui, sizeof(blk_ui), "subtitles_en", g_sr4_cfg.subtitles_en ? "1" : "0");
        if (!wrote_skip_boot) len_ui = cfg_buf_kv(blk_ui, len_ui, sizeof(blk_ui), "skip_boot", g_sr4_cfg.skip_boot ? "1" : "0");

        if (len_online && !append_online) { ins[ins_count].at = sec_end[CFG_SEC_ONLINE]; ins[ins_count].buf = blk_online; ins[ins_count].len = len_online; ins_count++; }
        if (len_patches && !append_patches) { ins[ins_count].at = sec_end[CFG_SEC_PATCHES]; ins[ins_count].buf = blk_patches; ins[ins_count].len = len_patches; ins_count++; }
        if (len_log && !append_log) { ins[ins_count].at = sec_end[CFG_SEC_LOG]; ins[ins_count].buf = blk_log; ins[ins_count].len = len_log; ins_count++; }
        if (len_ui && !append_ui) { ins[ins_count].at = sec_end[CFG_SEC_UI]; ins[ins_count].buf = blk_ui; ins[ins_count].len = len_ui; ins_count++; }
        for (a = 0; a < ins_count; a++) {
            for (b = a + 1; b < ins_count; b++) {
                if (ins[b].at > ins[a].at) {
                    DWORD ta = ins[a].at; const char *tb = ins[a].buf; DWORD tl = ins[a].len;
                    ins[a].at = ins[b].at; ins[a].buf = ins[b].buf; ins[a].len = ins[b].len;
                    ins[b].at = ta; ins[b].buf = tb; ins[b].len = tl;
                }
            }
        }
        for (a = 0; a < ins_count && ok; a++) {
            ok = cfg_splice(out, &pos, out_cap, ins[a].at, ins[a].buf, ins[a].len);
        }
        if (ok && len_online && append_online) {
            ok = cfg_append_str(out, &pos, out_cap, "[online]\r\n") &&
                 cfg_append_str(out, &pos, out_cap, blk_online);
        }
        if (ok && len_patches && append_patches) {
            ok = cfg_append_str(out, &pos, out_cap, "[patches]\r\n") &&
                 cfg_append_str(out, &pos, out_cap, blk_patches);
        }
        if (ok && len_log && append_log) {
            ok = cfg_append_str(out, &pos, out_cap, "[log]\r\n") &&
                 cfg_append_str(out, &pos, out_cap, blk_log);
        }
        if (ok && len_ui && append_ui) {
            ok = cfg_append_str(out, &pos, out_cap, "[ui]\r\n") &&
                 cfg_append_str(out, &pos, out_cap, blk_ui);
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

static volatile LONG g_last_mode_apply = SR4_ONLINE_APPLY_NA;

int sr4_config_last_mode_apply(void) {
    return (int)InterlockedCompareExchange(&g_last_mode_apply, 0, 0);
}

int sr4_config_set(const char *key, const char *value) {
    int changed = 0, save_ok;
    int lang_live = -1, lang_index = -1;
    int mode_key = 0, mode_apply = SR4_ONLINE_APPLY_NA;
    const char *lang_code = "";
    if (!key || !value) return 0;
    if (str_ieq(key, "mode") || str_ieq(key, "online_mode")) {
        int m, prev_mode;
        if (str_ieq(value, "auto")) m = SR4_ONLINE_AUTO;
        else if (str_ieq(value, "steam") || str_ieq(value, "steam-native") || str_ieq(value, "steam_native")) m = SR4_ONLINE_STEAM;
        else if (str_ieq(value, "eos") || str_ieq(value, "epic") || str_ieq(value, "crossplay")) m = SR4_ONLINE_EOS;
        else return 0;
        prev_mode = g_sr4_cfg.online_mode;
        changed = (prev_mode != m);
        g_sr4_cfg.online_mode = m;
        mode_key = 1;
        /* Live mid-session backend switch (native online shutdown/reinit).
         * Returns NA when the live layer is not registered (startup/offline),
         * OK when the target backend is active, or BLOCKED/FAILED when the
         * switch could not be performed. A refused switch leaves the previous
         * mode in memory and on disk untouched. */
        if (changed) {
            mode_apply = sr4_online_apply_mode(m);
            if (mode_apply == SR4_ONLINE_APPLY_BLOCKED || mode_apply == SR4_ONLINE_APPLY_FAILED) {
                g_sr4_cfg.online_mode = prev_mode;
                InterlockedExchange(&g_last_mode_apply, mode_apply);
                sr4_log(SR4_LOG_INFO, "config: mode=%s refused live (%s); previous mode=%s kept (not saved)",
                        sr4_config_online_mode_name(m),
                        mode_apply == SR4_ONLINE_APPLY_BLOCKED ? "blocked (active session)" : "FAILED",
                        sr4_config_online_mode_name(prev_mode));
                return 0;
            }
            InterlockedExchange(&g_last_mode_apply, mode_apply);
        } else {
            InterlockedExchange(&g_last_mode_apply, SR4_ONLINE_APPLY_NA);
        }
    } else if (str_ieq(key, "stability") || str_ieq(key, "loading") || str_ieq(key, "loading_async") ||
               str_ieq(key, "diagnostics") || str_ieq(key, "verbose") ||
               str_ieq(key, "subtitles_en") || str_ieq(key, "skip_boot")) {
        int b = parse_bool(value, -1);
        int *field;
        int live = 1;
        if (b < 0) return 0;
        if (str_ieq(key, "stability")) field = &g_sr4_cfg.stability;
        else if (str_ieq(key, "loading")) field = &g_sr4_cfg.loading;
        else if (str_ieq(key, "loading_async")) field = &g_sr4_cfg.loading_async;
        else if (str_ieq(key, "diagnostics")) field = &g_sr4_cfg.diagnostics;
        else if (str_ieq(key, "subtitles_en")) field = &g_sr4_cfg.subtitles_en;
        else if (str_ieq(key, "skip_boot")) field = &g_sr4_cfg.skip_boot;
        else field = &g_sr4_cfg.verbose;
        changed = (*field != b);
        *field = b;
        if (field == &g_sr4_cfg.verbose) sr4_log_set_verbose(g_sr4_cfg.verbose);
        if (field == &g_sr4_cfg.diagnostics) sr4_log_set_diag(g_sr4_cfg.diagnostics);
        /* Live-apply every switch in memory (no restart): patch groups,
         * diagnostics log gate, verbose log gate and subtitles_en (loc hook +
         * engine subtitles flag). Only skip_boot is saved for the next launch. */
        if (field == &g_sr4_cfg.stability) live = sr4_extra_patches_set_group(0, b);
        else if (field == &g_sr4_cfg.loading) live = sr4_extra_patches_set_group(1, b);
        else if (field == &g_sr4_cfg.loading_async) live = sr4_extra_patches_set_group(2, b);
        else if (field == &g_sr4_cfg.diagnostics) live = (sr4_log_diag_enabled() == b) ? 1 : 0;
        else if (field == &g_sr4_cfg.verbose) live = (sr4_log_verbose() == b) ? 1 : 0;
        else if (field == &g_sr4_cfg.subtitles_en) live = sr4_loc_apply_subtitles();
        else if (field == &g_sr4_cfg.skip_boot) live = 0; /* saved for next launch */
        if (live) sr4_log(SR4_LOG_INFO, "config: live apply %s=%d ok", key, b);
        else if (field == &g_sr4_cfg.skip_boot)
            sr4_log(SR4_LOG_INFO, "config: %s=%d saved for next launch", key, b);
        else sr4_log(SR4_LOG_INFO, "config: live apply %s=%d NOT applied (not initialized or signature mismatch); saved for next launch", key, b);
    } else if (str_ieq(key, "language")) {
        int l = lang_from_value(value);
        int target_index = 0;
        const char *target_code = NULL;
        if (l < 0) return 0;
        changed = (g_sr4_cfg.ui_language != l);
        g_sr4_cfg.ui_language = l; /* loc_get hook checks this live */
        /* Live engine-table switch (r131): update the hook policy first, then
         * reload the engine tables through the game's own loader APIs. uk maps
         * to the US base tables plus the loc_get hook; auto uses the cached
         * boot detection or the guarded best-effort detection. */
        if (l == SR4_LANG_AUTO) {
            target_index = sr4_loc_resolve_auto_index();
            target_code = sr4_loc_lang_code_for_index(target_index);
        } else if (l == SR4_LANG_UK) {
            target_index = 0;
            target_code = "US";
        } else {
            target_index = sr4_lang_engine_index(l);
            target_code = sr4_loc_lang_code_for_index(target_index);
        }
        if (!target_code) {
            target_index = 0;
            target_code = "US";
        }
        lang_index = target_index;
        lang_code = target_code;
        lang_live = sr4_loc_switch_engine_language(target_code, target_index);
    } else {
        return 0;
    }
    save_ok = sr4_config_save();
    if (lang_live >= 0) {
        sr4_log(SR4_LOG_INFO, "config: apply language=%s saved=%d live_switch=%d code=%s index=%d",
                sr4_config_language_name(g_sr4_cfg.ui_language), save_ok, lang_live,
                lang_code, lang_index);
        if (!lang_live)
            sr4_log(SR4_LOG_INFO,
                    "config: language=%s saved but live engine switch failed or is unavailable; restart required for native menus",
                    sr4_config_language_name(g_sr4_cfg.ui_language));
    }
    if (mode_key) {
        if (mode_apply == SR4_ONLINE_APPLY_NA)
            sr4_log(SR4_LOG_INFO, "config: mode=%s saved=%d live_apply=n/a (no live online layer; applies at next launch)",
                    sr4_config_online_mode_name(g_sr4_cfg.online_mode), save_ok);
        else if (mode_apply == SR4_ONLINE_APPLY_OK)
            sr4_log(SR4_LOG_INFO, "config: mode=%s saved=%d live_apply=ok (backend=%s)",
                    sr4_config_online_mode_name(g_sr4_cfg.online_mode), save_ok,
                    sr4_online_backend_name((int)g_sr4_backend));
        else
            sr4_log(SR4_LOG_INFO, "config: mode=%s saved=%d live_apply=%s",
                    sr4_config_online_mode_name(g_sr4_cfg.online_mode), save_ok,
                    mode_apply == SR4_ONLINE_APPLY_BLOCKED ? "blocked (active session)" : "FAILED");
        sr4_log(SR4_LOG_INFO, "config: set %s=%s changed=%d saved=%d", key, value, changed, save_ok);
        return save_ok;
    }
    sr4_log(SR4_LOG_INFO, "config: set %s=%s changed=%d saved=%d", key, value, changed, save_ok);
    return save_ok;
}

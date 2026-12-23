/*
 * test_ui.c - offline unit test for the Lua UI layer (sr4_ui.c).
 *
 * No game, no Lua runtime, no Steam: exercises the pure helpers exposed
 * under SR4_SELFTEST (chunkname matching, decimal SteamID parsing, connect
 * string parsing, CGameID AppID mask) and verifies that sr4_ui_install() fails safely (returns 0,
 * leaves nothing installed) when the main module is not the build-locked
 * sr_hv.exe.
 */
#include <windows.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include "sr4_ui.h"
#include "sr4_ui_i18n.h"
#include "sr4_config.h"
#include "sr4_loc.h"
#include "sr4_unicode.h"
#include "sr4_uk_text.h"
#include "sr4_native_font.h"
#include "sr4_native_font_data.h"
#include "sr4_online.h"
#include "sr4_log.h"

/* g_sr4_backend is defined by sr4_online.c (linked here so sr4_ui.c's
 * sr4fix_eos_available / steam_available bridges resolve). */

static int g_ok = 0, g_fail = 0;

static void check_impl(int cond, const char *expr, int line) {
    if (cond) {
        g_ok++;
    } else {
        g_fail++;
        printf("FAIL line %d: %s\n", line, expr);
    }
}
#define CHECK(cond) check_impl((cond) ? 1 : 0, #cond, __LINE__)

/* ---- mock EOS_ProductUserId_FromString / IsValid -------------------------- */
/* Accepts exactly 32 hex characters; handle value is derived from first char. */
static void *mock_from_string(const char *s) {
    size_t i, n;
    if (!s) return NULL;
    n = strlen(s);
    if (n != 32) return NULL;
    for (i = 0; i < n; i++) {
        char c = s[i];
        if (!((c >= '0' && c <= '9') || (c >= 'a' && c <= 'f') || (c >= 'A' && c <= 'F')))
            return NULL;
    }
    return (void *)(uintptr_t)(0x12340000u + (unsigned)((unsigned char)s[0] & 0xFFu));
}
static int mock_is_valid(void *h) {
    return h != NULL;
}

static void test_match(void) {
    static const char *names[8] = {
        "main_menu_common", "pause_menu_common", "main_menu_coop_top", "main_menu_coop",
        "pause_invite_friends", "pause_co_op_menu", "pause_options_display_cal", "game_lobby"
    };
    char buf[256];
    int i;
    for (i = 0; i < 8; i++) {
        size_t k;
        CHECK(sr4_ui_test_match(names[i]) == i);

        _snprintf(buf, sizeof(buf), "%s.lua", names[i]);
        buf[sizeof(buf) - 1] = 0;
        CHECK(sr4_ui_test_match(buf) == i);

        _snprintf(buf, sizeof(buf), "interface/%s.lua", names[i]);
        buf[sizeof(buf) - 1] = 0;
        CHECK(sr4_ui_test_match(buf) == i);

        _snprintf(buf, sizeof(buf), "X:\\sr4\\interface\\unpacked\\%s", names[i]);
        buf[sizeof(buf) - 1] = 0;
        CHECK(sr4_ui_test_match(buf) == i);

        /* uppercase basename + uppercase suffix (case-insensitive) */
        _snprintf(buf, sizeof(buf), "dir/%s.LUA", names[i]);
        buf[sizeof(buf) - 1] = 0;
        for (k = 4; buf[k] && buf[k] != '/'; k++) {
            if (buf[k] >= 'a' && buf[k] <= 'z') buf[k] = (char)(buf[k] - 'a' + 'A');
        }
        CHECK(sr4_ui_test_match(buf) == i);
    }
    CHECK(sr4_ui_test_match(NULL) == -1);
    CHECK(sr4_ui_test_match("") == -1);
    CHECK(sr4_ui_test_match("dir/") == -1);
    CHECK(sr4_ui_test_match("main_menu_common.lua.bak") == -1);
    CHECK(sr4_ui_test_match("main_menu_commonx") == -1);
    CHECK(sr4_ui_test_match("main_menu_com.lua") == -1);
    CHECK(sr4_ui_test_match("x/game_lobby_extra") == -1);
    CHECK(sr4_ui_test_match("game_lobby.lu") == -1);
    CHECK(sr4_ui_test_match("main_menu_") == -1);
}

static void test_parse_tag(void) {
    unsigned long long v = 0;
    const unsigned long long max64 = 18446744073709551615ULL;

    CHECK(sr4_ui_test_parse_tag("76561198000000000", &v) == 1 && v == 76561198000000000ULL);
    CHECK(sr4_ui_test_parse_tag("0", &v) == 1 && v == 0ULL);
    CHECK(sr4_ui_test_parse_tag("18446744073709551615", &v) == 1 && v == max64);
    CHECK(sr4_ui_test_parse_tag("18446744073709551616", &v) == 0);
    CHECK(sr4_ui_test_parse_tag("99999999999999999999", &v) == 0);
    CHECK(sr4_ui_test_parse_tag("123456789012345678901", &v) == 0);
    CHECK(sr4_ui_test_parse_tag("", &v) == 0);
    CHECK(sr4_ui_test_parse_tag("12a", &v) == 0);
    CHECK(sr4_ui_test_parse_tag(" 12", &v) == 0);
    CHECK(sr4_ui_test_parse_tag("+12", &v) == 0);
    CHECK(sr4_ui_test_parse_tag("12 ", &v) == 0);
    CHECK(sr4_ui_test_parse_tag("0x10", &v) == 0);
    CHECK(sr4_ui_test_parse_tag(NULL, &v) == 0);
    CHECK(sr4_ui_test_parse_tag("42", NULL) == 0);
}

static void test_parse_connect(void) {
    const char *puid = "0123456789abcdef0123456789ABCDEF";
    char s[160];
    unsigned long long got = 0;
    int flag = -1;
    void *expect = mock_from_string(puid);

    /* Without the PUID hooks, even a well-formed string is rejected. */
    _snprintf(s, sizeof(s), "-connect-lobby=0%s", puid);
    s[sizeof(s) - 1] = 0;
    CHECK(sr4_ui_test_parse_connect(s, &got, &flag) == 0);

    sr4_ui_test_set_puid_funcs(mock_from_string, mock_is_valid);

    got = 0; flag = -1;
    CHECK(sr4_ui_test_parse_connect(s, &got, &flag) == 1);
    CHECK(got == (unsigned long long)(uintptr_t)expect);
    CHECK(flag == 0);
    CHECK(strlen(s) == 48);

    _snprintf(s, sizeof(s), "-connect-lobby=1%s", puid);
    s[sizeof(s) - 1] = 0;
    CHECK(sr4_ui_test_parse_connect(s, &got, &flag) == 1 && flag == 1);

    /* Any flag char other than '1' maps to 0 (same as game 0x9A4C50). */
    _snprintf(s, sizeof(s), "-connect-lobby=2%s", puid);
    s[sizeof(s) - 1] = 0;
    CHECK(sr4_ui_test_parse_connect(s, &got, &flag) == 1 && flag == 0);
    _snprintf(s, sizeof(s), "-connect-lobby=x%s", puid);
    s[sizeof(s) - 1] = 0;
    CHECK(sr4_ui_test_parse_connect(s, &got, &flag) == 1 && flag == 0);

    /* Null out-pointers are accepted. */
    _snprintf(s, sizeof(s), "-connect-lobby=0%s", puid);
    s[sizeof(s) - 1] = 0;
    CHECK(sr4_ui_test_parse_connect(s, NULL, NULL) == 1);

    /* Rejections. */
    CHECK(sr4_ui_test_parse_connect("-connect-lobby=0", &got, &flag) == 0);
    CHECK(sr4_ui_test_parse_connect(puid, &got, &flag) == 0);
    CHECK(sr4_ui_test_parse_connect("-connect-lobbyX0", &got, &flag) == 0);
    CHECK(sr4_ui_test_parse_connect("-connect-lobby=", &got, &flag) == 0);
    _snprintf(s, sizeof(s), "-connect-lobby=0%s", "0123456789abcdef0123456789abcde"); /* 31 chars */
    s[sizeof(s) - 1] = 0;
    CHECK(sr4_ui_test_parse_connect(s, &got, &flag) == 0);
    _snprintf(s, sizeof(s), "-connect-lobby=0%s", "0123456789abcdef0123456789abcdef0"); /* 33 chars */
    s[sizeof(s) - 1] = 0;
    CHECK(sr4_ui_test_parse_connect(s, &got, &flag) == 0);
    _snprintf(s, sizeof(s), "-connect-lobby=0%s", "g123456789abcdef0123456789ABCDEF"); /* non-hex */
    s[sizeof(s) - 1] = 0;
    CHECK(sr4_ui_test_parse_connect(s, &got, &flag) == 0);
    CHECK(sr4_ui_test_parse_connect(NULL, &got, &flag) == 0);

    sr4_ui_test_set_puid_funcs(NULL, NULL);
    _snprintf(s, sizeof(s), "-connect-lobby=0%s", puid);
    s[sizeof(s) - 1] = 0;
    CHECK(sr4_ui_test_parse_connect(s, &got, &flag) == 0);
}

static void test_gameid_mask(void) {
    /* CGameID low 24 bits are the AppID; compare like the bridge's playing check. */
    const uint32_t appid = 206420u; /* 0x00032654 */
    CHECK(sr4_ui_test_gameid_matches(0x0000000000032654ULL, appid) == 1);
    CHECK(sr4_ui_test_gameid_matches(0xFFFFFFFF00032654ULL, appid) == 1);
    CHECK(sr4_ui_test_gameid_matches(0x0000000000032654ULL, 12345u) == 0);
    CHECK(sr4_ui_test_gameid_matches(0x0000000000032655ULL, appid) == 0);
    CHECK(sr4_ui_test_gameid_matches(0, appid) == 0);
}

/* ---- VINT label encoder tests -------------------------------------------- */

static int test_blob_decode(const unsigned char *b, int len, unsigned short *out, int cap) {
    int i = 1, n = 0;
    if (len < 3 || b[0] != 0x81) return -1;
    while (i < len) {
        unsigned int flag, lo, hi;
        if (b[i] == 0x80) {
            if (i + 1 < len && b[i + 1] != 0) return -1;
            return n;
        }
        if (i + 2 >= len) return -1;
        flag = b[i];
        lo = (flag & 2u) ? 0u : b[i + 1];
        hi = (flag & 4u) ? 0u : b[i + 2];
        if (n >= cap) return -1;
        out[n++] = (unsigned short)(lo | (hi << 8));
        i += 3;
    }
    return -1;
}

/* Test-side blob builder for raw UTF-16 units (e.g. pre-mojibake fixtures). */
static int test_blob_raw(const unsigned short *units, int n, unsigned char *out) {
    int i, o = 0;
    out[o++] = 0x81;
    for (i = 0; i < n; i++) {
        unsigned int lo = units[i] & 0xFFu, hi = (units[i] >> 8) & 0xFFu, flag = 1u;
        if (lo == 0) { flag |= 2u; lo = 0xFFu; }
        if (hi == 0) { flag |= 4u; hi = 0xFFu; }
        out[o++] = (unsigned char)flag;
        out[o++] = (unsigned char)lo;
        out[o++] = (unsigned char)hi;
    }
    out[o++] = 0x80;
    out[o++] = 0x00;
    return o - 1; /* C string length (excludes trailing NUL) */
}

static int test_blob_equals(const unsigned char *blob, int blen, const unsigned short *expect, int en) {
    unsigned short got[512];
    int gn, i;
    gn = test_blob_decode(blob, blen + 1, got, 512);
    if (gn != en) return 0;
    for (i = 0; i < en; i++) if (got[i] != expect[i]) return 0;
    return 1;
}

static int test_blob_no_interior_nul(const unsigned char *blob, int slen) {
    int i;
    for (i = 0; i < slen; i++) if (blob[i] == 0) return 0;
    return 1;
}

static void test_label(void) {
    unsigned char out[1024], fixture[1024];
    int n;
    /* UTF-8 "Привет" */
    static const unsigned char utf8_privet[12] = {
        0xD0, 0x9F, 0xD1, 0x80, 0xD0, 0xB8, 0xD0, 0xB2, 0xD0, 0xB5, 0xD1, 0x82
    };
    static const unsigned short w_privet[6] = { 0x041F, 0x0440, 0x0438, 0x0432, 0x0435, 0x0442 };
    static const unsigned short w_alice_steam[] = {
        'A','l','i','c','e',' ','(','S','t','e','a','m',')'
    };
    unsigned short units[512];
    int i;

    /* ASCII + suffix */
    n = sr4_ui_test_label("Alice", 5, " (Steam)", out, (int)sizeof(out));
    CHECK(n == 1 + 13 * 3 + 1); /* 0x81 + groups + 0x80 (NUL terminator excluded from n) */
    CHECK(n > 0 && out[0] == 0x81 && out[n - 1] == 0x80);
    CHECK(test_blob_no_interior_nul(out, n));
    CHECK(test_blob_equals(out, n, w_alice_steam, 13));

    /* ASCII without suffix */
    n = sr4_ui_test_label("Bob", 3, NULL, out, (int)sizeof(out));
    CHECK(n > 0 && out[0] == 0x81 && out[n - 1] == 0x80);
    units[0] = 'B'; units[1] = 'o'; units[2] = 'b';
    CHECK(test_blob_equals(out, n, units, 3));

    /* Raw UTF-8 (Steam persona name) -> real UTF-16 */
    n = sr4_ui_test_label((const char *)utf8_privet, 12, NULL, out, (int)sizeof(out));
    CHECK(n > 0);
    CHECK(test_blob_equals(out, n, w_privet, 6));

    /* Existing mojibake VINT blob (UTF-8 bytes widened 1:1) -> repaired */
    for (i = 0; i < 12; i++) units[i] = (unsigned short)utf8_privet[i];
    {
        int flen = test_blob_raw(units, 12, fixture);
        n = sr4_ui_test_label((const char *)fixture, flen, NULL, out, (int)sizeof(out));
        CHECK(n > 0);
        CHECK(test_blob_equals(out, n, w_privet, 6));
    }
    {
        unsigned char good[256];
        int glen;
        static const unsigned short w_suffix[7] = { ' ', '(', 'E', 'p', 'i', 'c', ')' };
        glen = sr4_ui_test_label((const char *)utf8_privet, 12, NULL, good, (int)sizeof(good));
        CHECK(glen > 0);
        n = sr4_ui_test_label((const char *)good, glen, " (Epic)", out, (int)sizeof(out));
        CHECK(n > 0);
        for (i = 0; i < 6; i++) units[i] = w_privet[i];
        for (i = 0; i < 7; i++) units[6 + i] = w_suffix[i];
        CHECK(test_blob_equals(out, n, units, 13));
        /* Idempotent: same correct blob without suffix decodes identically */
        n = sr4_ui_test_label((const char *)good, glen, NULL, out, (int)sizeof(out));
        CHECK(n == glen && memcmp(out, good, (size_t)glen) == 0);
    }

    /* Latin-1 byte that is not valid UTF-8 stays as-is ("René") */
    n = sr4_ui_test_label("Ren\xE9", 4, NULL, out, (int)sizeof(out));
    CHECK(n > 0);
    units[0] = 'R'; units[1] = 'e'; units[2] = 'n'; units[3] = 0x00E9;
    CHECK(test_blob_equals(out, n, units, 4));

    /* Double mojibake: UTF-8("Ã©") bytes widened 1:1 -> "é" after 2 passes */
    {
        static const unsigned char dbl[4] = { 0xC3, 0x83, 0xC2, 0xA9 };
        units[0] = 0x00E9;
        n = sr4_ui_test_label((const char *)dbl, 4, NULL, out, (int)sizeof(out));
        CHECK(n > 0 && test_blob_equals(out, n, units, 1));
    }

    /* 4-byte UTF-8 (emoji U+1F600): not in the VF3 bitmap font -> visible '?' */
    {
        static const unsigned char emoji[4] = { 0xF0, 0x9F, 0x98, 0x80 };
        units[0] = '?';
        n = sr4_ui_test_label((const char *)emoji, 4, NULL, out, (int)sizeof(out));
        CHECK(n > 0 && test_blob_equals(out, n, units, 1));
    }

    /* Empty input (+ suffix) */
    n = sr4_ui_test_label("", 0, NULL, out, (int)sizeof(out));
    CHECK(n == 2 && out[0] == 0x81 && out[1] == 0x80 && out[2] == 0);
    n = sr4_ui_test_label("", 0, " (Epic)", out, (int)sizeof(out));
    {
        static const unsigned short w_epic[] = { ' ', '(', 'E', 'p', 'i', 'c', ')' };
        CHECK(n > 0 && test_blob_equals(out, n, w_epic, 7));
    }

    /* Long input is truncated safely, never overflows or emits interior NUL */
    {
        char longname[400];
        memset(longname, 'A', sizeof(longname));
        n = sr4_ui_test_label(longname, (int)sizeof(longname), " (Steam)", out, (int)sizeof(out));
        CHECK(n > 0 && n < (int)sizeof(out) && out[0] == 0x81 && out[n - 1] == 0x80);
        CHECK(test_blob_no_interior_nul(out, n));
    }
}

/* Encodes one code point as UTF-8 into out; returns the byte count. */
static int test_utf8_put(unsigned char *out, unsigned int cp) {
    if (cp < 0x80u) { out[0] = (unsigned char)cp; return 1; }
    if (cp < 0x800u) {
        out[0] = (unsigned char)(0xC0u | (cp >> 6));
        out[1] = (unsigned char)(0x80u | (cp & 0x3Fu));
        return 2;
    }
    if (cp < 0x10000u) {
        out[0] = (unsigned char)(0xE0u | (cp >> 12));
        out[1] = (unsigned char)(0x80u | ((cp >> 6) & 0x3Fu));
        out[2] = (unsigned char)(0x80u | (cp & 0x3Fu));
        return 3;
    }
    out[0] = (unsigned char)(0xF0u | (cp >> 18));
    out[1] = (unsigned char)(0x80u | ((cp >> 12) & 0x3Fu));
    out[2] = (unsigned char)(0x80u | ((cp >> 6) & 0x3Fu));
    out[3] = (unsigned char)(0x80u | (cp & 0x3Fu));
    return 4;
}

static void test_label_coverage(void) {
    unsigned char out[1024], in[2048], good[1024];
    int n, len, i, glen;

    /* 1.1.2: every non-emoji code point passes through untouched so the
     * DirectWrite overlay can render it with system font fallback. */

    /* Turkish / Latin Extended-A kept as-is */
    {
        static const unsigned int cps[] = { 0x15E, 0x11F, 0x130, 0x131 };
        static const unsigned short e[] = { 0x15E, 0x11F, 0x130, 0x131 };
        len = 0;
        for (i = 0; i < 4; i++) len += test_utf8_put(in + len, cps[i]);
        n = sr4_ui_test_label((const char *)in, len, NULL, out, (int)sizeof(out));
        CHECK(n > 0 && test_blob_equals(out, n, e, 4));
    }

    /* Fullwidth ASCII kept as-is */
    {
        static const unsigned int cps[] = { 0xFF21, 0xFF22, 0xFF23, 0xFF11, 0xFF12, 0xFF13 };
        static const unsigned short e[] = { 0xFF21, 0xFF22, 0xFF23, 0xFF11, 0xFF12, 0xFF13 };
        len = 0;
        for (i = 0; i < 6; i++) len += test_utf8_put(in + len, cps[i]);
        n = sr4_ui_test_label((const char *)in, len, NULL, out, (int)sizeof(out));
        CHECK(n > 0 && test_blob_equals(out, n, e, 6));
    }

    /* Combining accent is preserved for DirectWrite shaping: e + U+0301 + x */
    {
        static const unsigned int cps[] = { 'e', 0x301, 'x' };
        static const unsigned short e[] = { 'e', 0x301, 'x' };
        len = 0;
        for (i = 0; i < 3; i++) len += test_utf8_put(in + len, cps[i]);
        n = sr4_ui_test_label((const char *)in, len, NULL, out, (int)sizeof(out));
        CHECK(n > 0 && test_blob_equals(out, n, e, 3));
    }

    /* Ukrainian / Belarusian Cyrillic kept as-is (Є І Ї Ґ ґ Е) */
    {
        static const unsigned int cps[] = { 0x404, 0x406, 0x407, 0x490, 0x491, 0x415 };
        static const unsigned short e[] = { 0x404, 0x406, 0x407, 0x490, 0x491, 0x415 };
        len = 0;
        for (i = 0; i < 6; i++) len += test_utf8_put(in + len, cps[i]);
        n = sr4_ui_test_label((const char *)in, len, NULL, out, (int)sizeof(out));
        CHECK(n > 0 && test_blob_equals(out, n, e, 6));
    }

    /* "Олексій" (Cyrillic і preserved) + BMP emoji star U+2B50 -> '?' */
    {
        static const unsigned int cps[] = { 0x41E, 0x43B, 0x435, 0x43A, 0x441, 0x456, 0x439, 0x2B50 };
        static const unsigned short e[] = { 0x41E, 0x43B, 0x435, 0x43A, 0x441, 0x456, 0x439, '?' };
        len = 0;
        for (i = 0; i < 8; i++) len += test_utf8_put(in + len, cps[i]);
        n = sr4_ui_test_label((const char *)in, len, NULL, out, (int)sizeof(out));
        CHECK(n > 0 && test_blob_equals(out, n, e, 8));
    }

    /* CJK is preserved verbatim (rendered by the DirectWrite overlay) */
    {
        static const unsigned int cps[] = { 0x4E2D, 0x6587, 0x6F22, 0x5B57, 0x9648 };
        static const unsigned short e[] = { 0x4E2D, 0x6587, 0x6F22, 0x5B57, 0x9648 };
        len = 0;
        for (i = 0; i < 5; i++) len += test_utf8_put(in + len, cps[i]);
        n = sr4_ui_test_label((const char *)in, len, NULL, out, (int)sizeof(out));
        CHECK(n > 0 && test_blob_equals(out, n, e, 5));
        /* Feeding the produced blob back through sr4fix_label is idempotent. */
        memcpy(good, out, (size_t)n + 1);
        glen = n;
        n = sr4_ui_test_label((const char *)good, glen, NULL, out, (int)sizeof(out));
        CHECK(n == glen && memcmp(out, good, (size_t)glen) == 0);
    }

    /* Japanese kana/kanji, Korean hangul, Greek, Arabic, Hebrew preserved */
    {
        static const unsigned int cps[] = { 0x3042, 0x30A2, 0x6F22, 0xD55C, 0xAE00, 0x03A9, 0x0627, 0x05D0 };
        static const unsigned short e[] = { 0x3042, 0x30A2, 0x6F22, 0xD55C, 0xAE00, 0x03A9, 0x0627, 0x05D0 };
        len = 0;
        for (i = 0; i < 8; i++) len += test_utf8_put(in + len, cps[i]);
        n = sr4_ui_test_label((const char *)in, len, NULL, out, (int)sizeof(out));
        CHECK(n > 0 && test_blob_equals(out, n, e, 8));
    }

    /* Typographic punctuation and currency/symbols preserved verbatim */
    {
        static const unsigned int cps[] = { 0x2018, 0x201B, 0x2014, 0x2026, 0x20AC, 0x20B4, 0x2116, 0x2605 };
        static const unsigned short e[] = { 0x2018, 0x201B, 0x2014, 0x2026, 0x20AC, 0x20B4, 0x2116, 0x2605 };
        len = 0;
        for (i = 0; i < 8; i++) len += test_utf8_put(in + len, cps[i]);
        n = sr4_ui_test_label((const char *)in, len, NULL, out, (int)sizeof(out));
        CHECK(n > 0 && test_blob_equals(out, n, e, 8));
    }

    /* Egyptian hieroglyph U+13000: valid supplementary pair preserved */
    {
        static const unsigned char utf8[4] = { 0xF0, 0x93, 0x80, 0x80 };
        static const unsigned short e[] = { 0xD80C, 0xDC00 };
        n = sr4_ui_test_label((const char *)utf8, 4, NULL, out, (int)sizeof(out));
        CHECK(n > 0 && test_blob_equals(out, n, e, 2));
    }

    /* Other supplementary scripts (Gothic U+10348, math bold A U+1D400) kept */
    {
        static const unsigned int cps[] = { 0x10348, 0x1D400 };
        static const unsigned short e[] = { 0xD800, 0xDF48, 0xD835, 0xDC00 };
        len = 0;
        for (i = 0; i < 2; i++) len += test_utf8_put(in + len, cps[i]);
        n = sr4_ui_test_label((const char *)in, len, NULL, out, (int)sizeof(out));
        CHECK(n > 0 && test_blob_equals(out, n, e, 4));
    }

    /* Latin Extended-B / Additional preserved (Ơ ơ ư ỹ) */
    {
        static const unsigned int cps[] = { 0x1A0, 0x1A1, 0x1B0, 0x1EF };
        static const unsigned short e[] = { 0x1A0, 0x1A1, 0x1B0, 0x1EF };
        len = 0;
        for (i = 0; i < 4; i++) len += test_utf8_put(in + len, cps[i]);
        n = sr4_ui_test_label((const char *)in, len, NULL, out, (int)sizeof(out));
        CHECK(n > 0 && test_blob_equals(out, n, e, 4));
    }

    /* Suffix appended after Unicode name; idempotent when blob fed back */
    {
        static const unsigned int cps[] = { 0x404, 0x2019, 0x4E2D };
        static const unsigned short e[] = { 0x404, 0x2019, 0x4E2D, ' ', '(', 'E', 'p', 'i', 'c', ')' };
        len = 0;
        for (i = 0; i < 3; i++) len += test_utf8_put(in + len, cps[i]);
        glen = sr4_ui_test_label((const char *)in, len, NULL, good, (int)sizeof(good));
        CHECK(glen > 0);
        n = sr4_ui_test_label((const char *)good, glen, " (Epic)", out, (int)sizeof(out));
        CHECK(n > 0 && test_blob_equals(out, n, e, 10));
        n = sr4_ui_test_label((const char *)good, glen, NULL, out, (int)sizeof(out));
        CHECK(n == glen && memcmp(out, good, (size_t)glen) == 0);
    }

    /* Zero-width/bidi controls and variation selectors are dropped */
    {
        static const unsigned int cps[] = { 'A', 0x200B, 'B', 0x200D, 'C', 0x202E, 'D', 0xFE0F, 'E', 0xFEFF, 'F' };
        static const unsigned short e[] = { 'A', 'B', 'C', 'D', 'E', 'F' };
        len = 0;
        for (i = 0; i < 11; i++) len += test_utf8_put(in + len, cps[i]);
        n = sr4_ui_test_label((const char *)in, len, NULL, out, (int)sizeof(out));
        CHECK(n > 0 && test_blob_equals(out, n, e, 6));
    }

    /* Emoji sequence: ZWJ + skin-tone modifier dropped, each base -> '?' */
    {
        static const unsigned int cps[] = { 0x1F468, 0x200D, 0x1F469, 0x200D, 0x1F467, 0x1F44D, 0x1F3FD };
        static const unsigned short e[] = { '?', '?', '?', '?' };
        len = 0;
        for (i = 0; i < 7; i++) len += test_utf8_put(in + len, cps[i]);
        n = sr4_ui_test_label((const char *)in, len, NULL, out, (int)sizeof(out));
        CHECK(n > 0 && test_blob_equals(out, n, e, 4));
    }

    /* Unpaired surrogates in a VINT blob become '?' */
    {
        static const unsigned short raw[] = { 0x0041, 0xD800, 0x0042, 0xDC00 };
        static const unsigned short e[] = { 'A', '?', 'B', '?' };
        int flen = test_blob_raw(raw, 4, good);
        n = sr4_ui_test_label((const char *)good, flen, NULL, out, (int)sizeof(out));
        CHECK(n > 0 && test_blob_equals(out, n, e, 4));
    }

    /* 400 emoji: every emoji folds to '?' and the 300-unit cap applies */
    {
        for (i = 0; i < 400; i++) (void)test_utf8_put(in + i * 4, 0x1F600);
        n = sr4_ui_test_label((const char *)in, 1600, NULL, out, (int)sizeof(out));
        CHECK(n > 0 && n == 1 + 300 * 3 + 1 && out[0] == 0x81 && out[n - 1] == 0x80);
        CHECK(test_blob_no_interior_nul(out, n));
    }

    /* 400 CJK code points are also capped at 300 UTF-16 units */
    {
        for (i = 0; i < 400; i++) (void)test_utf8_put(in + i * 3, 0x4E2D);
        n = sr4_ui_test_label((const char *)in, 1200, NULL, out, (int)sizeof(out));
        CHECK(n > 0 && n == 1 + 300 * 3 + 1 && out[0] == 0x81 && out[n - 1] == 0x80);
        CHECK(test_blob_no_interior_nul(out, n));
    }
}

static void test_unicode_overlay_helpers(void) {
    static const unsigned short ascii[] = { 'H', 'e', 'l', 'l', 'o' };
    static const unsigned short cyr[] = { 'O', 'k', 0x041F, 0x0440, 0x0438, 0x0432, 0x0435, 0x0442 };
    static const unsigned short cjk[] = { 0x4E2D, 0x6587 };
    static const unsigned short hiero[] = { 0xD80C, 0xDC00 };
    static const unsigned short src[] = { 'A', 0x0009, 'B', 0x0001, 'C', 0xD83D, 0xDE00, 'D', 0xD800, 'E', 0xFEFF, 'F' };
    unsigned short out[64];
    int n;

    /* ASCII-only runs stay on the engine VF3 bitmap path. */
    CHECK(sr4_unicode_test_needs_overlay(ascii, 5) == 0);
    CHECK(sr4_unicode_test_needs_overlay(cyr, 8) == 1);
    CHECK(sr4_unicode_test_needs_overlay(cjk, 2) == 1);
    CHECK(sr4_unicode_test_needs_overlay(hiero, 2) == 1);

    /* prepare_text: tab -> space, C0 control dropped, valid pair kept,
     * lone high surrogate -> U+FFFD, BOM dropped. */
    n = sr4_unicode_test_prepare_text(src, 12, out, 64);
    CHECK(n > 0);
    {
        static const unsigned short e[] = { 'A', ' ', 'B', 'C', 0xD83D, 0xDE00, 'D', 0xFFFD, 'E', 'F' };
        int i, ok = (n == 10);
        for (i = 0; ok && i < 10; i++) if (out[i] != e[i]) ok = 0;
        CHECK(ok);
    }

    /* Capacity limit: result is truncated and NUL-terminated, returns len. */
    n = sr4_unicode_test_prepare_text(cjk, 2, out, 2);
    CHECK(n == 1 && out[0] == 0x4E2D && out[1] == 0);
    CHECK(sr4_unicode_test_prepare_text(ascii, 5, out, 0) == 0);
}

static void test_uk_native_path(void) {
    unsigned short wbuf[64], enc[80], dec[512];
    unsigned char ubuf[1024], good[1024], in[2048];
    int n, n2, i, len, glen;
    int saved_lang = g_sr4_cfg.ui_language;

    /* ---------------- UK glyph-code codec ---------------- */
    CHECK(sr4_uk_encode_raw_cp(0x0404u, wbuf) == 1 && wbuf[0] == 0x80u); /* Є */
    CHECK(sr4_uk_encode_raw_cp(0x0454u, wbuf) == 1 && wbuf[0] == 0x81u); /* є */
    CHECK(sr4_uk_encode_raw_cp(0x0490u, wbuf) == 1 && wbuf[0] == 0x82u); /* Ґ */
    CHECK(sr4_uk_encode_raw_cp(0x0491u, wbuf) == 1 && wbuf[0] == 0x83u); /* ґ */
    CHECK(sr4_uk_encode_raw_cp(0x2014u, wbuf) == 1 && wbuf[0] == 0x84u); /* — */
    CHECK(sr4_uk_encode_raw_cp(0x2192u, wbuf) == 1 && wbuf[0] == 0x85u); /* → */
    CHECK(sr4_uk_encode_raw_cp(0x00ABu, wbuf) == 1 && wbuf[0] == 0xABu); /* « */
    CHECK(sr4_uk_encode_raw_cp(0x00BBu, wbuf) == 1 && wbuf[0] == 0xBBu); /* » */
    CHECK(sr4_uk_encode_raw_cp(0x0406u, wbuf) == 1 && wbuf[0] == 0x49u); /* І -> I */
    CHECK(sr4_uk_encode_raw_cp(0x0456u, wbuf) == 1 && wbuf[0] == 0x69u); /* і -> i */
    CHECK(sr4_uk_encode_raw_cp(0x0407u, wbuf) == 1 && wbuf[0] == 0xCFu); /* Ї */
    CHECK(sr4_uk_encode_raw_cp(0x0457u, wbuf) == 1 && wbuf[0] == 0xEFu); /* ї */
    CHECK(sr4_uk_encode_raw_cp(0x2116u, wbuf) == 2 && wbuf[0] == 'N' && wbuf[1] == 0xBAu); /* № */
    CHECK(sr4_uk_encode_raw_cp(0x0410u, wbuf) == 1 && wbuf[0] == 0x125u); /* А */
    CHECK(sr4_uk_encode_raw_cp(0x042Fu, wbuf) == 1 && wbuf[0] == 0x144u); /* Я */
    CHECK(sr4_uk_encode_raw_cp(0x0430u, wbuf) == 1 && wbuf[0] == 0x145u); /* а */
    CHECK(sr4_uk_encode_raw_cp(0x044Fu, wbuf) == 1 && wbuf[0] == 0x164u); /* я */
    CHECK(sr4_uk_encode_raw_cp(0x0401u, wbuf) == 1 && wbuf[0] == 0x124u); /* Ё */
    CHECK(sr4_uk_encode_raw_cp(0x0451u, wbuf) == 1 && wbuf[0] == 0x165u); /* ё */
    CHECK(sr4_uk_encode_raw_cp(0x2013u, wbuf) == 1 && wbuf[0] == 0x166u);
    CHECK(sr4_uk_encode_raw_cp(0x2019u, wbuf) == 1 && wbuf[0] == 0x168u);
    CHECK(sr4_uk_encode_raw_cp(0x201Cu, wbuf) == 1 && wbuf[0] == 0x16Au);
    CHECK(sr4_uk_encode_raw_cp(0x2026u, wbuf) == 1 && wbuf[0] == 0x16Du);
    CHECK(sr4_uk_encode_raw_cp(0x20ACu, wbuf) == 1 && wbuf[0] == 0x16Eu);
    CHECK(sr4_uk_encode_raw_cp(0x2122u, wbuf) == 1 && wbuf[0] == 0x16Fu);
    CHECK(sr4_uk_encode_raw_cp(0x25AFu, wbuf) == 1 && wbuf[0] == 0x170u);
    CHECK(sr4_uk_encode_raw_cp(0x0301u, wbuf) == 0); /* acute dropped */
    CHECK(sr4_uk_encode_raw_cp('A', wbuf) == 1 && wbuf[0] == 'A');
    CHECK(sr4_uk_encode_raw_cp('\n', wbuf) == 1 && wbuf[0] == '\n');
    CHECK(sr4_uk_encode_raw_cp(0x7Fu, wbuf) == -1);
    CHECK(sr4_uk_encode_raw_cp(0x0080u, wbuf) == -1); /* emitted codes are not raw */
    CHECK(sr4_uk_encode_raw_cp(0x00CFu, wbuf) == -1);
    CHECK(sr4_uk_encode_raw_cp(0x4E2Du, wbuf) == -1);
    CHECK(sr4_uk_encode_raw_cp(0x1F600u, wbuf) == -1);
    CHECK(sr4_uk_encode_raw_cp('A', NULL) == -1);

    /* Idempotent variant passes already-emitted glyph codes through. */
    CHECK(sr4_uk_encode_cp(0x80u, wbuf) == 1 && wbuf[0] == 0x80u);
    CHECK(sr4_uk_encode_cp(0x85u, wbuf) == 1 && wbuf[0] == 0x85u);
    CHECK(sr4_uk_encode_cp(0xCFu, wbuf) == 1 && wbuf[0] == 0xCFu);
    CHECK(sr4_uk_encode_cp(0xEFu, wbuf) == 1 && wbuf[0] == 0xEFu);
    CHECK(sr4_uk_encode_cp(0x126u, wbuf) == 1 && wbuf[0] == 0x126u);
    CHECK(sr4_uk_encode_cp(0x0404u, wbuf) == 1 && wbuf[0] == 0x80u);
    CHECK(sr4_uk_encode_cp(0x4E2Du, wbuf) == -1);

    /* Closed native-glyph predicate. */
    CHECK(sr4_uk_is_glyph_code(' ') && sr4_uk_is_glyph_code('~') &&
          sr4_uk_is_glyph_code('\t') && sr4_uk_is_glyph_code('\r'));
    CHECK(sr4_uk_is_glyph_code(0x80u) && sr4_uk_is_glyph_code(0x85u));
    CHECK(sr4_uk_is_glyph_code(0xA9u) && sr4_uk_is_glyph_code(0xABu) &&
          sr4_uk_is_glyph_code(0xAEu) && sr4_uk_is_glyph_code(0xBAu) &&
          sr4_uk_is_glyph_code(0xBBu) && sr4_uk_is_glyph_code(0xCFu) &&
          sr4_uk_is_glyph_code(0xEFu));
    CHECK(sr4_uk_is_glyph_code(0x124u) && sr4_uk_is_glyph_code(0x125u) &&
          sr4_uk_is_glyph_code(0x164u) && sr4_uk_is_glyph_code(0x170u));
    CHECK(!sr4_uk_is_glyph_code(0x7Fu) && !sr4_uk_is_glyph_code(0x86u) &&
          !sr4_uk_is_glyph_code(0xA8u) && !sr4_uk_is_glyph_code(0xCEu) &&
          !sr4_uk_is_glyph_code(0x123u) && !sr4_uk_is_glyph_code(0x171u));
    CHECK(!sr4_uk_is_glyph_code(0x0410u) && !sr4_uk_is_glyph_code(0x4E2Du) &&
          !sr4_uk_is_glyph_code(0x1F600u));

    /* Decode map. */
    CHECK(sr4_uk_decode_code(0x80u) == 0x0404u && sr4_uk_decode_code(0x81u) == 0x0454u);
    CHECK(sr4_uk_decode_code(0x82u) == 0x0490u && sr4_uk_decode_code(0x83u) == 0x0491u);
    CHECK(sr4_uk_decode_code(0x84u) == 0x2014u && sr4_uk_decode_code(0x85u) == 0x2192u);
    CHECK(sr4_uk_decode_code(0xABu) == 0x00ABu && sr4_uk_decode_code(0xBBu) == 0x00BBu);
    CHECK(sr4_uk_decode_code(0xCFu) == 0x0407u && sr4_uk_decode_code(0xEFu) == 0x0457u);
    CHECK(sr4_uk_decode_code(0x49u) == 0x49u && sr4_uk_decode_code(0x69u) == 0x69u);
    CHECK(sr4_uk_decode_code(0x125u) == 0x0410u && sr4_uk_decode_code(0x13Cu) == 0x0427u);
    CHECK(sr4_uk_decode_code(0x164u) == 0x044Fu && sr4_uk_decode_code(0x124u) == 0x0401u);
    CHECK(sr4_uk_decode_code(0x165u) == 0x0451u && sr4_uk_decode_code(0x166u) == 0x2013u);
    CHECK(sr4_uk_decode_code(0x168u) == 0x2019u && sr4_uk_decode_code(0x16Du) == 0x2026u);
    CHECK(sr4_uk_decode_code(0x16Eu) == 0x20ACu && sr4_uk_decode_code(0x16Fu) == 0x2122u);
    CHECK(sr4_uk_decode_code(0x170u) == 0x25AFu);
    CHECK(sr4_uk_decode_code('A') == 'A' && sr4_uk_decode_code(0x0410u) == 0x0410u);

    /* Decode -> raw encode round-trips the whole closed glyph set. */
    {
        static const uint16_t extra[] = { 0x09, 0x0A, 0x0D, 0x80, 0x81, 0x82, 0x83, 0x84, 0x85,
            0xA9, 0xAB, 0xAE, 0xBA, 0xBB, 0xCF, 0xEF, 0x124, 0x125, 0x144, 0x145, 0x164, 0x165,
            0x166, 0x167, 0x168, 0x169, 0x16A, 0x16B, 0x16C, 0x16D, 0x16E, 0x16F, 0x170 };
        int rt = 1;
        for (i = 0x20; i <= 0x7E; i++) {
            uint16_t t[2];
            if (sr4_uk_encode_raw_cp(sr4_uk_decode_code((uint32_t)i), t) != 1 || t[0] != (uint16_t)i) rt = 0;
        }
        for (i = 0; i < (int)(sizeof(extra) / sizeof(extra[0])); i++) {
            uint16_t t[2];
            if (!sr4_uk_is_glyph_code(extra[i])) rt = 0;
            if (sr4_uk_encode_raw_cp(sr4_uk_decode_code(extra[i]), t) != 1 || t[0] != extra[i]) rt = 0;
        }
        CHECK(rt);
    }

    /* String encoding: "Привіт" -> glyph codes + idempotence + strict raw. */
    {
        static const uint16_t raw[] = { 0x041F, 0x0440, 0x0438, 0x0432, 0x0456, 0x0442 };
        static const uint16_t exp[] = { 0x134, 0x155, 0x14D, 0x147, 0x69, 0x157 };
        CHECK(sr4_uk_encode_raw_units(raw, 6, enc, 64, &n) == 1 && n == 6 &&
              memcmp(enc, exp, sizeof(exp)) == 0);
        CHECK(sr4_uk_encode_units(enc, n, wbuf, 64, &n2) == 1 && n2 == 6 &&
              memcmp(wbuf, exp, sizeof(exp)) == 0);
        CHECK(sr4_uk_encode_raw_units(exp, 6, wbuf, 64, &n2) == 0 && n2 == 0);
    }

    /* Acute drop + № expansion, exact capacity, all-or-nothing. */
    {
        static const uint16_t raw[] = { 'A', 0x0301, 0x2116, 'B' };
        static const uint16_t exp[] = { 'A', 'N', 0xBA, 'B' };
        CHECK(sr4_uk_encode_raw_units(raw, 4, enc, 4, &n) == 1 && n == 4 &&
              memcmp(enc, exp, sizeof(exp)) == 0);
        CHECK(sr4_uk_encode_raw_units(raw, 4, enc, 3, &n) == 0 && n == 0);
        CHECK(sr4_uk_encode_raw_units(raw, 4, NULL, 0, &n) == 0 && n == 0);
        CHECK(sr4_uk_encode_raw_units(raw, 2, enc, 64, NULL) == 1);
        CHECK(sr4_uk_encode_raw_units(raw, 0, NULL, 0, &n) == 1 && n == 0);
        CHECK(sr4_uk_encode_raw_units(NULL, 0, NULL, 0, NULL) == 1);
        CHECK(sr4_uk_encode_raw_units(NULL, 2, enc, 64, &n) == 0);
        CHECK(sr4_uk_encode_raw_units(raw, -1, enc, 64, &n) == 0);
        CHECK(sr4_uk_encode_raw_units(raw, 2, enc, -1, &n) == 0);
    }

    /* Failure leaves destination untouched. */
    {
        static const uint16_t bad[] = { 'A', 0x4E2D, 'B' };
        for (i = 0; i < 8; i++) wbuf[i] = 0xAAAA;
        CHECK(sr4_uk_encode_raw_units(bad, 3, wbuf, 8, &n) == 0 && n == 0);
        for (i = 0; i < 8 && wbuf[i] == 0xAAAA; i++) { }
        CHECK(i == 8);
    }

    /* Surrogates (lone and valid supplementary pair) are rejected. */
    {
        static const uint16_t lone_hi[] = { 'A', 0xD800, 'B' };
        static const uint16_t lone_lo[] = { 0xDC00 };
        static const uint16_t pair[] = { 0xD83D, 0xDE00 };
        CHECK(sr4_uk_encode_raw_units(lone_hi, 3, enc, 64, &n) == 0);
        CHECK(sr4_uk_encode_raw_units(lone_lo, 1, enc, 64, &n) == 0);
        CHECK(sr4_uk_encode_raw_units(pair, 2, enc, 64, &n) == 0);
    }

    /* Overlapping in/out buffers are rejected (adjacent is fine). */
    {
        static const uint16_t raw[] = { 'A', 0x2116, 'B' };
        unsigned short buf[16];
        for (i = 0; i < 3; i++) buf[i] = raw[i];
        CHECK(sr4_uk_encode_raw_units(buf, 3, buf, 8, &n) == 0);
        CHECK(sr4_uk_encode_raw_units(buf, 3, buf + 1, 8, &n) == 0);
        CHECK(sr4_uk_encode_raw_units(buf, 3, buf + 3, 8, &n) == 1 && n == 4);
    }

    /* ---------------- ui_label_build in [ui] language=uk ---------------- */
    g_sr4_cfg.ui_language = SR4_LANG_UK;

    /* Raw UTF-8 "Привіт" -> glyph-coded blob */
    {
        static const unsigned char utf8[] = {
            0xD0, 0x9F, 0xD1, 0x80, 0xD0, 0xB8, 0xD0, 0xB2, 0xD1, 0x96, 0xD1, 0x82
        };
        static const unsigned short exp[] = { 0x134, 0x155, 0x14D, 0x147, 0x69, 0x157 };
        n = sr4_ui_test_label((const char *)utf8, 12, NULL, ubuf, (int)sizeof(ubuf));
        CHECK(n == 1 + 6 * 3 + 1 && ubuf[0] == 0x81 && ubuf[n - 1] == 0x80);
        CHECK(test_blob_no_interior_nul(ubuf, n));
        CHECK(test_blob_equals(ubuf, n, exp, 6));
        /* Feed the encoded blob back through the builder: byte-identical. */
        memcpy(good, ubuf, (size_t)n + 1);
        glen = n;
        n2 = sr4_ui_test_label((const char *)good, glen, NULL, ubuf, (int)sizeof(ubuf));
        CHECK(n2 == glen && memcmp(ubuf, good, (size_t)glen) == 0);
        /* Suffix round-trips with the encoded label. */
        {
            static const unsigned short exp_s[] = {
                0x134, 0x155, 0x14D, 0x147, 0x69, 0x157,
                ' ', '(', 'S', 't', 'e', 'a', 'm', ')'
            };
            n = sr4_ui_test_label((const char *)good, glen, " (Steam)", ubuf, (int)sizeof(ubuf));
            CHECK(n > 0 && test_blob_equals(ubuf, n, exp_s, 14));
        }
        n = sr4_ui_test_label((const char *)utf8, 12, " (Steam)", ubuf, (int)sizeof(ubuf));
        {
            static const unsigned short exp_s[] = {
                0x134, 0x155, 0x14D, 0x147, 0x69, 0x157,
                ' ', '(', 'S', 't', 'e', 'a', 'm', ')'
            };
            CHECK(n > 0 && test_blob_equals(ubuf, n, exp_s, 14));
        }
    }

    /* Special Ukrainian glyph slots + № expansion from raw UTF-8. */
    {
        static const unsigned int cps[] = {
            0x0404, 0x0490, ' ', 0x2014, ' ', 0x2192, ' ', 0x00AB, 0x00BB, ' ', 0x2116
        };
        static const unsigned short exp[] = {
            0x80, 0x82, ' ', 0x84, ' ', 0x85, ' ', 0xAB, 0xBB, ' ', 'N', 0xBA
        };
        len = 0;
        for (i = 0; i < 11; i++) len += test_utf8_put(in + len, cps[i]);
        n = sr4_ui_test_label((const char *)in, len, NULL, ubuf, (int)sizeof(ubuf));
        CHECK(n > 0 && test_blob_equals(ubuf, n, exp, 12));
    }

    /* Raw-Unicode wide blob input (legacy/no-suffix path) is encoded too. */
    {
        static const unsigned short raw[] = { 0x0414, 0x0456, 0x0407, 0x0457 };
        static const unsigned short exp[] = { 0x129, 0x69, 0xCF, 0xEF };
        glen = test_blob_raw(raw, 4, good);
        n = sr4_ui_test_label((const char *)good, glen, NULL, ubuf, (int)sizeof(ubuf));
        CHECK(n > 0 && test_blob_equals(ubuf, n, exp, 4));
        /* Re-encoding that encoded blob (contains Ї/ї slots + 0x129) is idempotent. */
        n2 = sr4_ui_test_label((const char *)ubuf, n, NULL, good, (int)sizeof(good));
        CHECK(n2 == n && memcmp(good, ubuf, (size_t)n) == 0);
    }

    /* Acute dropped; emoji sanitized to '?' then natively encoded. */
    {
        static const unsigned int acute[] = { 'e', 0x0301, 'x' };
        static const unsigned short exp_acute[] = { 'e', 'x' };
        static const unsigned int emoji_mix[] = { 0x041F, 0x1F600 };
        static const unsigned short exp_emoji[] = { 0x134, '?' };
        len = 0;
        for (i = 0; i < 3; i++) len += test_utf8_put(in + len, acute[i]);
        n = sr4_ui_test_label((const char *)in, len, NULL, ubuf, (int)sizeof(ubuf));
        CHECK(n > 0 && test_blob_equals(ubuf, n, exp_acute, 2));
        len = 0;
        for (i = 0; i < 2; i++) len += test_utf8_put(in + len, emoji_mix[i]);
        n = sr4_ui_test_label((const char *)in, len, NULL, ubuf, (int)sizeof(ubuf));
        CHECK(n > 0 && test_blob_equals(ubuf, n, exp_emoji, 2));
    }

    /* Unrepresentable labels fall back to raw UTF-16 blobs for the overlay. */
    {
        static const unsigned int cjk[] = { 0x4E2D, 0x6587 };
        static const unsigned short exp_cjk[] = { 0x4E2D, 0x6587 };
        static const unsigned int mixed[] = { 0x041F, 0x4E2D };
        static const unsigned short exp_mixed[] = { 0x041F, 0x4E2D };
        static const unsigned int lat[] = { 0x015E };
        static const unsigned short exp_lat[] = { 0x015E };
        static const unsigned int hiero[] = { 0x13000 };
        static const unsigned short exp_hiero[] = { 0xD80C, 0xDC00 };
        len = 0;
        for (i = 0; i < 2; i++) len += test_utf8_put(in + len, cjk[i]);
        n = sr4_ui_test_label((const char *)in, len, NULL, ubuf, (int)sizeof(ubuf));
        CHECK(n > 0 && test_blob_equals(ubuf, n, exp_cjk, 2));
        len = 0;
        for (i = 0; i < 2; i++) len += test_utf8_put(in + len, mixed[i]);
        n = sr4_ui_test_label((const char *)in, len, NULL, ubuf, (int)sizeof(ubuf));
        CHECK(n > 0 && test_blob_equals(ubuf, n, exp_mixed, 2));
        len = test_utf8_put(in, lat[0]);
        n = sr4_ui_test_label((const char *)in, len, NULL, ubuf, (int)sizeof(ubuf));
        CHECK(n > 0 && test_blob_equals(ubuf, n, exp_lat, 1));
        len = test_utf8_put(in, hiero[0]);
        n = sr4_ui_test_label((const char *)in, len, NULL, ubuf, (int)sizeof(ubuf));
        CHECK(n > 0 && test_blob_equals(ubuf, n, exp_hiero, 2));
    }

    /* № expansion bounds: 170 (340 units) fits, 171 falls back to raw. */
    {
        len = 0;
        for (i = 0; i < 170; i++) len += test_utf8_put(in + len, 0x2116);
        n = sr4_ui_test_label((const char *)in, len, NULL, ubuf, (int)sizeof(ubuf));
        CHECK(n == 1 + 340 * 3 + 1 && ubuf[0] == 0x81);
        n2 = test_blob_decode(ubuf, n + 1, dec, 512);
        CHECK(n2 == 340 && dec[0] == 'N' && dec[1] == 0xBA &&
              dec[338] == 'N' && dec[339] == 0xBA);
        len = 0;
        for (i = 0; i < 171; i++) len += test_utf8_put(in + len, 0x2116);
        n = sr4_ui_test_label((const char *)in, len, NULL, ubuf, (int)sizeof(ubuf));
        CHECK(n == 1 + 171 * 3 + 1);
        n2 = test_blob_decode(ubuf, n + 1, dec, 512);
        CHECK(n2 == 171 && dec[0] == 0x2116 && dec[170] == 0x2116);
        /* Small output cap also falls back to raw UTF-16 instead of failing. */
        len = 0;
        for (i = 0; i < 20; i++) len += test_utf8_put(in + len, 0x2116);
        n = sr4_ui_test_label((const char *)in, len, NULL, ubuf, 100);
        n2 = test_blob_decode(ubuf, n + 1, dec, 512);
        CHECK(n == 1 + 20 * 3 + 1 && n2 == 20 && dec[0] == 0x2116 && dec[19] == 0x2116);
    }

    /* ---------------- UK mode overlay/native unicode helpers ---------------- */
    CHECK(sr4_unicode_test_decode_glyph(0x80u) == 0x0404u);
    CHECK(sr4_unicode_test_decode_glyph(0x81u) == 0x0454u);
    CHECK(sr4_unicode_test_decode_glyph(0x82u) == 0x0490u);
    CHECK(sr4_unicode_test_decode_glyph(0x83u) == 0x0491u);
    CHECK(sr4_unicode_test_decode_glyph(0x84u) == 0x2014u);
    CHECK(sr4_unicode_test_decode_glyph(0x85u) == 0x2192u);
    CHECK(sr4_unicode_test_decode_glyph(0xABu) == 0x00ABu);
    CHECK(sr4_unicode_test_decode_glyph(0xBBu) == 0x00BBu);
    CHECK(sr4_unicode_test_decode_glyph(0x126u) == 0x0411u);
    CHECK(sr4_unicode_test_decode_glyph(0x13Cu) == 0x0427u);
    CHECK(sr4_unicode_test_decode_glyph(0xCFu) == 0x0407u);
    CHECK(sr4_unicode_test_decode_glyph(0xEFu) == 0x0457u);
    CHECK(sr4_unicode_test_decode_glyph(0x166u) == 0x2013u);
    CHECK(sr4_unicode_test_decode_glyph(0x16Du) == 0x2026u);
    CHECK(sr4_unicode_test_decode_glyph(0x170u) == 0x25AFu);
    CHECK(sr4_unicode_test_decode_glyph(0x49u) == 0x49u);
    CHECK(sr4_unicode_test_decode_glyph(0x4E2Du) == 0x4E2Du);

    CHECK(sr4_unicode_test_char_is_native('A', -1) == 1);
    CHECK(sr4_unicode_test_char_is_native(' ', 7) == 1);
    CHECK(sr4_unicode_test_char_is_native(0x80u, -1) == 1);
    CHECK(sr4_unicode_test_char_is_native(0x85u, 3) == 1);
    CHECK(sr4_unicode_test_char_is_native(0x13Cu, 5) == 1);
    CHECK(sr4_unicode_test_char_is_native(0xABu, 5) == 1);
    CHECK(sr4_unicode_test_char_is_native(0x0410u, 5) == 0);
    CHECK(sr4_unicode_test_char_is_native(0x4E2Du, 5) == 0);
    CHECK(sr4_unicode_test_char_is_native(0x86u, 5) == 0);

    /* Run-level native decision: UK-glyph runs stay on the engine path. */
    {
        static const unsigned short ascii[] = { 'H', 'e', 'l', 'l', 'o' };
        static const unsigned short uk_run[] = { 0x134, 0x155, 0x80, 0x84, 0xAB, ' ', 0xBB, 0x170 };
        static const unsigned short raw_cyr[] = { 0x041F, 0x0440, 0x0438, 0x0432, 0x0435, 0x0442 };
        static const unsigned short cjk[] = { 0x4E2D, 0x6587 };
        static const unsigned short mixed[] = { 0x134, 0x4E2D };
        CHECK(sr4_unicode_test_uk_run_native(ascii, 5) == 1);
        CHECK(sr4_unicode_test_uk_run_native(uk_run, 8) == 1);
        CHECK(sr4_unicode_test_uk_run_native(NULL, 0) == 1);
        CHECK(sr4_unicode_test_uk_run_native(raw_cyr, 6) == 0);
        CHECK(sr4_unicode_test_uk_run_native(cjk, 2) == 0);
        CHECK(sr4_unicode_test_uk_run_native(mixed, 2) == 0);
        /* No overlay required for a UK-glyph-only run; overlay predicate sees
         * non-ASCII units (hook uses needs_overlay_for_style in-game). */
        CHECK(sr4_unicode_test_needs_overlay(ascii, 5) == 0);
        CHECK(sr4_unicode_test_needs_overlay(uk_run, 8) == 1);
    }

    /* Overlay preparation decodes UK glyph codes before prepare_text drops
     * C1 controls; mixed raw Unicode passes through untouched. */
    {
        static const unsigned short src[] = { 0x126, 0x80, 0x4E2D, 0x041F };
        static const unsigned short exp[] = { 0x0411, 0x0404, 0x4E2D, 0x041F };
        static const unsigned short src2[] = { 0x80, 0x09, 'A', 0x01, 0x85 };
        static const unsigned short exp2[] = { 0x0404, ' ', 'A', 0x2192 };
        n = sr4_unicode_test_prepare_overlay_text(src, 4, dec, 64);
        CHECK(n == 4 && memcmp(dec, exp, sizeof(exp)) == 0);
        n = sr4_unicode_test_prepare_overlay_text(src2, 5, dec, 64);
        CHECK(n == 4 && memcmp(dec, exp2, sizeof(exp2)) == 0);
    }

    /* ---------------- embedded native font patch data ---------------- */
    CHECK(sr4_native_font_test_data_valid() == 1);
    CHECK(sr4_native_font_test_ready() == 0); /* no game attached */
    CHECK(g_sr4_nf_body.patch_count == 8 && g_sr4_nf_header.patch_count == 6);
    CHECK(g_sr4_nf_body.tex_w == 512 && g_sr4_nf_body.tex_h == 512 &&
          g_sr4_nf_body.tex_mips == 1 && g_sr4_nf_body.tex_bc == 2);
    CHECK(g_sr4_nf_header.tex_w == 1024 && g_sr4_nf_header.tex_h == 1024 &&
          g_sr4_nf_header.tex_mips == 9 && g_sr4_nf_header.tex_bc == 3);
    CHECK(g_sr4_nf_body.blocks_len == 7056 && g_sr4_nf_header.blocks_len == 44800);
    {
        static const unsigned short body_codes[8] = { 0x80, 0x81, 0x82, 0x83, 0x84, 0x85, 0xAB, 0xBB };
        static const unsigned short head_codes[6] = { 0x80, 0x82, 0x84, 0x85, 0xAB, 0xBB };
        int ok = 1;
        for (i = 0; i < 8; i++) if (g_sr4_nf_body.patches[i].code != body_codes[i]) ok = 0;
        for (i = 0; i < 6; i++) if (g_sr4_nf_header.patches[i].code != head_codes[i]) ok = 0;
        CHECK(ok);
    }

    /* Outside UK mode decoding is identity and raw Cyrillic stays overlay. */
    g_sr4_cfg.ui_language = saved_lang != SR4_LANG_UK ? saved_lang : SR4_LANG_AUTO;
    CHECK(sr4_unicode_test_decode_glyph(0x80u) == 0x80u);
    CHECK(sr4_unicode_test_decode_glyph(0x126u) == 0x126u);
    g_sr4_cfg.ui_language = saved_lang;
}

static void test_unicode_search(void) {
    /* Case-insensitive Unicode substring matching used by the inline friend
     * list search (ASCII, Cyrillic, Greek, CJK, UTF-16 surrogate pairs). */
    static const unsigned short n_ascii[] = { 'A', 'l', 'i', 'c', 'e' };
    static const unsigned short q_lic[] = { 'L', 'I', 'C' };
    static const unsigned short q_bob[] = { 'b', 'o', 'b' };
    static const unsigned short n_olex[] = { 0x041E, 0x043B, 0x0435, 0x043A, 0x0441, 0x0456, 0x0439 };
    static const unsigned short q_olek_up[] = { 0x041E, 0x041B, 0x0415, 0x041A };
    static const unsigned short q_olek_lo[] = { 0x043E, 0x043B, 0x0435, 0x043A };
    static const unsigned short q_petro[] = { 0x043F, 0x0435, 0x0442, 0x0440, 0x043E };
    static const unsigned short n_ivan[] = { 0x0406, 0x0432, 0x0430, 0x043D };
    static const unsigned short q_ivan_lo[] = { 0x0456, 0x0432, 0x0430, 0x043D };
    static const unsigned short n_cjk[] = { 0x9648, 0x6587, 0x660E };
    static const unsigned short q_cjk[] = { 0x6587, 0x660E };
    static const unsigned short q_chen[] = { 0x9648 };
    static const unsigned short q_li[] = { 0x674E };
    static const unsigned short n_hiero[] = { 0xD80C, 0xDC00, 'A' };
    static const unsigned short q_hiero[] = { 0xD80C, 0xDC00 };
    static const unsigned short q_hiero_bad[] = { 0xD80C, 0xDC01 };
    static const unsigned short n_greek[] = { 0x03A9, 0x03BC, 0x03AD, 0x03B3, 0x03B1 };
    static const unsigned short q_greek_lo[] = { 0x03C9, 0x03BC, 0x03AD, 0x03B3, 0x03B1 };
    static const unsigned short n_xabcx[] = { 'x', 'a', 'b', 'c', 'x' };
    static const unsigned short q_abc[] = { 'a', 'b', 'c' };
    static const unsigned short q_abcd[] = { 'a', 'b', 'c', 'd' };
    unsigned short out[64], qbig[64], qback[8];
    char u8[128];
    int i, r0, n;

    CHECK(sr4_unicode_test_search_match(n_ascii, 5, q_lic, 3) == 1);
    CHECK(sr4_unicode_test_search_match(n_ascii, 5, q_bob, 3) == 0);
    CHECK(sr4_unicode_test_search_match(n_ascii, 5, NULL, 0) == 1);
    CHECK(sr4_unicode_test_search_match(n_ascii, 5, q_lic, 0) == 1);
    CHECK(sr4_unicode_test_search_match(n_ascii, 0, q_lic, 3) == 0);
    CHECK(sr4_unicode_test_search_match(NULL, 5, q_lic, 3) == 0);
    CHECK(sr4_unicode_test_search_match(n_xabcx, 5, q_abc, 3) == 1);
    CHECK(sr4_unicode_test_search_match(n_ascii, 5, q_abcd, 4) == 0);

    CHECK(sr4_unicode_test_search_match(n_olex, 7, q_olek_lo, 4) == 1);
    CHECK(sr4_unicode_test_search_match(n_olex, 7, q_olek_up, 4) == 1);
    CHECK(sr4_unicode_test_search_match(n_olex, 7, q_petro, 5) == 0);
    CHECK(sr4_unicode_test_search_match(n_ivan, 4, q_ivan_lo, 4) == 1);

    CHECK(sr4_unicode_test_search_match(n_cjk, 3, q_cjk, 2) == 1);
    CHECK(sr4_unicode_test_search_match(n_cjk, 3, q_chen, 1) == 1);
    CHECK(sr4_unicode_test_search_match(n_cjk, 3, q_li, 1) == 0);

    CHECK(sr4_unicode_test_search_match(n_hiero, 3, q_hiero, 2) == 1);
    CHECK(sr4_unicode_test_search_match(n_hiero, 3, q_hiero_bad, 2) == 0);

    CHECK(sr4_unicode_test_search_match(n_greek, 5, q_greek_lo, 5) == 1);

    /* Live query state + UTF-8 bridge helpers. */
    sr4_unicode_search_end();
    r0 = sr4_unicode_search_revision();
    sr4_unicode_search_begin(223.0f, 107.0f, 826.0f, "Search friends...");
    CHECK(sr4_unicode_search_has_query() == 0);
    CHECK(sr4_unicode_search_query_utf8(u8, (int)sizeof(u8)) == 0 && u8[0] == 0);
    CHECK(sr4_unicode_search_match_utf8("Alice") == 1);

    sr4_unicode_test_search_set(q_olek_lo, 4);
    CHECK(sr4_unicode_search_has_query() == 1);
    CHECK(sr4_unicode_search_revision() > r0);
    memset(out, 0, sizeof(out));
    n = sr4_unicode_test_search_query(out, 64);
    CHECK(n == 4 && memcmp(out, q_olek_lo, 8) == 0 && out[4] == 0);
    CHECK(sr4_unicode_search_query_utf8(u8, (int)sizeof(u8)) == 8);
    CHECK(memcmp(u8, "\xD0\xBE\xD0\xBB\xD0\xB5\xD0\xBA", 8) == 0 && u8[8] == 0);
    CHECK(sr4_unicode_search_match_utf8("Олексій") == 1);
    CHECK(sr4_unicode_search_match_utf8("Петро") == 0);

    /* Max length clamp (48 UTF-16 units) and small output buffer NUL. */
    for (i = 0; i < 60; i++) qbig[i] = (unsigned short)('A' + (i % 26));
    r0 = sr4_unicode_search_revision();
    sr4_unicode_test_search_set(qbig, 60);
    CHECK(sr4_unicode_search_revision() > r0);
    memset(out, 0, sizeof(out));
    n = sr4_unicode_test_search_query(out, 64);
    CHECK(n == 48 && memcmp(out, qbig, 96) == 0);
    CHECK(sr4_unicode_search_query_utf8(u8, 8) == 0 && u8[0] == 0);

    /* Begin clears a pending query and bumps the revision. */
    r0 = sr4_unicode_search_revision();
    sr4_unicode_search_begin(223.0f, 107.0f, 826.0f, "Search friends...");
    CHECK(sr4_unicode_search_has_query() == 0);
    CHECK(sr4_unicode_search_revision() > r0);

    /* End clears the query and hides the box; empty end is a no-op. */
    r0 = sr4_unicode_search_revision();
    sr4_unicode_search_end();
    CHECK(sr4_unicode_search_has_query() == 0);
    CHECK(sr4_unicode_search_revision() == r0);
    sr4_unicode_test_search_set(q_abc, 3);
    CHECK(sr4_unicode_search_has_query() == 1);
    r0 = sr4_unicode_search_revision();
    sr4_unicode_search_end();
    CHECK(sr4_unicode_search_has_query() == 0);
    CHECK(sr4_unicode_search_revision() > r0);
    (void)qback;
}

static void test_unicode_layer(void) {
    /* Ordered overlay layer helpers: quad AABB (0x5044f0 geometry), DIB quad
     * application, synthetic owner-layer placement, merged stream order. */
    float q6[6], pos[2], out[4];
    int cell[2];
    unsigned int dib[4 * 2];
    double seq;
    int i;

    /* --- quad_aabb --- */
    q6[0] = 0.5f; q6[1] = 0.0f; q6[2] = 0.0f;
    q6[3] = 0.0f; q6[4] = 1.0f; q6[5] = 0.0f;
    pos[0] = 100.0f; pos[1] = 50.0f;
    cell[0] = 200; cell[1] = 100;
    sr4_unicode_test_quad_aabb(q6, pos, cell, out);
    CHECK(out[0] == 100.0f && out[1] == 50.0f && out[2] == 200.0f && out[3] == 150.0f);

    /* Flipped X, scaled Y: w0=100, h0=50 -> v1=(250,200), v2=(300,250). */
    q6[0] = -0.5f; q6[1] = 0.0f; q6[2] = 0.0f;
    q6[3] = 0.0f; q6[4] = 1.0f; q6[5] = 0.0f;
    pos[0] = 300.0f; pos[1] = 200.0f;
    cell[0] = 100; cell[1] = 50;
    sr4_unicode_test_quad_aabb(q6, pos, cell, out);
    CHECK(out[0] == 250.0f && out[1] == 200.0f && out[2] == 300.0f && out[3] == 250.0f);

    /* Sheared quad: v1=(250,200), v2=(325,250), v3=(275,250). */
    q6[1] = 0.5f;
    sr4_unicode_test_quad_aabb(q6, pos, cell, out);
    CHECK(out[0] == 250.0f && out[1] == 200.0f && out[2] == 325.0f && out[3] == 250.0f);

    /* Translation terms q6[2]/q6[5] shift the +w/+h corners:
     * ax=110, bx=10, ay=20, by=70 -> v3=(220,140). */
    q6[0] = 0.5f; q6[1] = 0.0f; q6[2] = 10.0f;
    q6[3] = 0.0f; q6[4] = 0.5f; q6[5] = 20.0f;
    pos[0] = 100.0f; pos[1] = 50.0f;
    cell[0] = 200; cell[1] = 100;
    sr4_unicode_test_quad_aabb(q6, pos, cell, out);
    CHECK(out[0] == 100.0f && out[1] == 50.0f && out[2] == 220.0f && out[3] == 140.0f);

    /* --- apply_quad_dib --- */
    /* Opaque quad erases premultiplied overlay pixels inside [l,r)x[t,b). */
    for (i = 0; i < 8; i++) dib[i] = 0x80FFFFFFu;
    {
        float opaque[4] = { 0.0f, 0.0f, 0.0f, 1.0f };
        sr4_unicode_test_apply_quad(dib, 4, 2, 1, 0, 3, 2, opaque);
    }
    CHECK(dib[0] == 0x80FFFFFFu && dib[1] == 0u && dib[2] == 0u && dib[3] == 0x80FFFFFFu);
    CHECK(dib[4] == 0x80FFFFFFu && dib[5] == 0u && dib[6] == 0u && dib[7] == 0x80FFFFFFu);

    /* Translucent quad colour-lerps premultiplied text (alpha preserved):
     * a8=128 white, qa=0.5 red -> b=128, g=128, r=192, a=128. */
    for (i = 0; i < 8; i++) dib[i] = 0x80FFFFFFu;
    {
        float half[4] = { 1.0f, 0.0f, 0.0f, 0.5f };
        sr4_unicode_test_apply_quad(dib, 4, 2, 0, 0, 1, 1, half);
    }
    CHECK(dib[0] == (128u | (128u << 8) | (192u << 16) | (128u << 24)));
    CHECK(dib[1] == 0x80FFFFFFu);

    /* Transparent pixels (alpha 0) stay untouched; opaque erase only clears
     * pixels that carry overlay alpha. */
    dib[0] = 0x00000000u;
    dib[1] = 0x00FFFFFFu;
    {
        float opaque[4] = { 0.0f, 0.0f, 0.0f, 1.0f };
        sr4_unicode_test_apply_quad(dib, 4, 2, 0, 0, 2, 1, opaque);
    }
    CHECK(dib[0] == 0u && dib[1] == 0x00FFFFFFu && dib[2] == 0x80FFFFFFu);

    /* Zero/NaN alpha is a no-op; out-of-bounds rect clamps safely. */
    dib[0] = 0x40FFFFFFu;
    {
        float zero[4] = { 1.0f, 1.0f, 1.0f, 0.0f };
        float nan_a[4] = { 1.0f, 1.0f, 1.0f, 0.0f };
        unsigned int nb = 0x7FC00000u;
        memcpy(&nan_a[3], &nb, 4);
        sr4_unicode_test_apply_quad(dib, 4, 2, 0, 0, 1, 1, zero);
        CHECK(dib[0] == 0x40FFFFFFu);
        sr4_unicode_test_apply_quad(dib, 4, 2, 0, 0, 1, 1, nan_a);
        CHECK(dib[0] == 0x40FFFFFFu);
        sr4_unicode_test_apply_quad(dib, 4, 2, -5, -5, 100, 100, zero);
        CHECK(dib[0] == 0x40FFFFFFu);
        sr4_unicode_test_apply_quad(NULL, 4, 2, 0, 0, 1, 1, zero);
    }
    /* Full-coverage translucent lerp saturates at 255, never wraps. */
    dib[0] = 0xFFFFFFFFu;
    {
        float near1[4] = { 1.0f, 1.0f, 1.0f, 0.75f };
        sr4_unicode_test_apply_quad(dib, 4, 2, 0, 0, 1, 1, near1);
    }
    CHECK(dib[0] == 0xFFFFFFFFu);

    /* --- layer_synth_seq --- */
    {
        int d0[4] = { -95, -100, -200, -500 };
        unsigned s0[4] = { 1, 6, 30, 50 };
        unsigned e0[4] = { 10, 25, 40, 60 };
        int d1[1] = { -25 };
        unsigned s1[1] = { 5 };
        unsigned e1[1] = { 12 };
        int d2[2] = { -200, -500 };
        unsigned s2[2] = { 5, 30 };
        unsigned e2[2] = { 10, 40 };
        int d3[2] = { -95, -500 };
        unsigned s3[2] = { 1, 50 };
        unsigned e3[2] = { 10, 60 };

        /* Owner layer -100: after the last doc with depth >= -100. */
        seq = -1.0;
        CHECK(sr4_unicode_test_layer_seq(d0, s0, e0, 4, -100, &seq) == 1);
        CHECK(seq == 25.5);
        seq = -1.0;
        CHECK(sr4_unicode_test_layer_seq(d1, s1, e1, 1, -100, &seq) == 1);
        CHECK(seq == 12.5);
        /* Every doc deeper than owner: before the first doc. */
        seq = -1.0;
        CHECK(sr4_unicode_test_layer_seq(d2, s2, e2, 2, -100, &seq) == 1);
        CHECK(seq == 4.5);
        /* Dialog (-500) alone is deeper; -95 still owns the synthetic layer. */
        seq = -1.0;
        CHECK(sr4_unicode_test_layer_seq(d3, s3, e3, 2, -100, &seq) == 1);
        CHECK(seq == 10.5);
        /* No docs: synthetic skipped this frame. */
        seq = -1.0;
        CHECK(sr4_unicode_test_layer_seq(d0, s0, e0, 0, -100, &seq) == 0);
        CHECK(seq == 0.0);
        CHECK(sr4_unicode_test_layer_seq(NULL, NULL, NULL, 0, -100, &seq) == 0);
    }

    /* --- stream_merge order --- */
    {
        unsigned rs[2] = { 2, 5 };
        unsigned qs[3] = { 1, 3, 4 };
        double keys[16];
        int kinds[16];
        int n;

        n = sr4_unicode_test_stream_order(rs, 2, qs, 3, 3.5, 1, keys, kinds, 16);
        CHECK(n == 6);
        CHECK(keys[0] == 1.0 && kinds[0] == 1);
        CHECK(keys[1] == 2.0 && kinds[1] == 0);
        CHECK(keys[2] == 3.0 && kinds[2] == 1);
        CHECK(keys[3] == 3.5 && kinds[3] == 2);
        CHECK(keys[4] == 4.0 && kinds[4] == 1);
        CHECK(keys[5] == 5.0 && kinds[5] == 0);

        /* Synthetic before every engine event. */
        n = sr4_unicode_test_stream_order(rs, 2, qs, 3, 0.5, 1, keys, kinds, 16);
        CHECK(n == 6 && keys[0] == 0.5 && kinds[0] == 2 && keys[1] == 1.0 && kinds[1] == 1);

        /* No synthetic item. */
        n = sr4_unicode_test_stream_order(rs, 2, qs, 3, 3.5, 0, keys, kinds, 16);
        CHECK(n == 5);
        CHECK(keys[0] == 1.0 && keys[1] == 2.0 && keys[2] == 3.0 &&
              keys[3] == 4.0 && keys[4] == 5.0);
        CHECK(sr4_unicode_test_stream_order(rs, 0, qs, 0, 0.0, 0, keys, kinds, 16) == 0);

        /* Deterministic tie order: record, then quad, then synthetic. */
        {
            unsigned r3[1] = { 3 };
            unsigned q3[1] = { 3 };
            n = sr4_unicode_test_stream_order(r3, 1, q3, 1, 2.5, 1, keys, kinds, 16);
            CHECK(n == 3);
            CHECK(keys[0] == 2.5 && kinds[0] == 2);
            CHECK(keys[1] == 3.0 && kinds[1] == 0);
            CHECK(keys[2] == 3.0 && kinds[2] == 1);
        }

        /* Capacity clamp. */
        n = sr4_unicode_test_stream_order(rs, 2, qs, 3, 3.5, 1, keys, kinds, 3);
        CHECK(n == 3 && keys[2] == 3.0 && kinds[2] == 1);
    }
}

static void clip_put_i32(void *base, int byte_off, int v) {
    memcpy((unsigned char *)base + byte_off, &v, 4);
}

static void test_unicode_clip(void) {
    /* Engine active VINT scissor reader (doc+0x5d0 count, 1-based 16-byte
     * entries at doc+16*N) and DIB clamp used by the overlay replay. */
    int doc[0x600 / 4];
    int l, t, r, b, out[4];

    memset(doc, 0, sizeof(doc));

    /* Null doc / count 0 / negative count -> no clip. */
    l = t = r = b = -1;
    CHECK(sr4_unicode_test_clip_from_doc(NULL, &l, &t, &r, &b) == 0);
    CHECK(l == 0 && t == 0 && r == 0 && b == 0);
    CHECK(sr4_unicode_test_clip_from_doc(doc, &l, &t, &r, &b) == 0);
    clip_put_i32(doc, 0x5d0, -1);
    CHECK(sr4_unicode_test_clip_from_doc(doc, &l, &t, &r, &b) == 0);

    /* count 1 -> entry 1 at doc+0x10 (ignore a distinct entry 2 decoy). */
    clip_put_i32(doc, 0x5d0, 1);
    clip_put_i32(doc, 0x10 + 0, 100);
    clip_put_i32(doc, 0x10 + 4, 150);
    clip_put_i32(doc, 0x10 + 8, 500);
    clip_put_i32(doc, 0x10 + 12, 373);
    clip_put_i32(doc, 0x20 + 0, 1);
    clip_put_i32(doc, 0x20 + 4, 2);
    clip_put_i32(doc, 0x20 + 8, 3);
    clip_put_i32(doc, 0x20 + 12, 4);
    l = t = r = b = 0;
    CHECK(sr4_unicode_test_clip_from_doc(doc, &l, &t, &r, &b) == 1);
    CHECK(l == 100 && t == 150 && r == 500 && b == 373);

    /* count 2 -> entry 2 at doc+0x20. */
    clip_put_i32(doc, 0x5d0, 2);
    CHECK(sr4_unicode_test_clip_from_doc(doc, &l, &t, &r, &b) == 1);
    CHECK(l == 1 && t == 2 && r == 3 && b == 4);

    /* count 8 -> entry 8 at doc+0x80. */
    clip_put_i32(doc, 0x80 + 0, 20);
    clip_put_i32(doc, 0x80 + 4, 40);
    clip_put_i32(doc, 0x80 + 8, 300);
    clip_put_i32(doc, 0x80 + 12, 200);
    clip_put_i32(doc, 0x5d0, 8);
    CHECK(sr4_unicode_test_clip_from_doc(doc, &l, &t, &r, &b) == 1);
    CHECK(l == 20 && t == 40 && r == 300 && b == 200);

    /* count 9 (engine stopped pushing at 8) -> entry 8, ignore entry 9. */
    clip_put_i32(doc, 0x90 + 0, 7);
    clip_put_i32(doc, 0x90 + 4, 7);
    clip_put_i32(doc, 0x90 + 8, 70);
    clip_put_i32(doc, 0x90 + 12, 70);
    clip_put_i32(doc, 0x5d0, 9);
    CHECK(sr4_unicode_test_clip_from_doc(doc, &l, &t, &r, &b) == 1);
    CHECK(l == 20 && t == 40 && r == 300 && b == 200);

    /* Zero-size / inverted / disjoint intersection -> CLIP_EMPTY. */
    clip_put_i32(doc, 0x5d0, 1);
    clip_put_i32(doc, 0x10 + 0, 100);
    clip_put_i32(doc, 0x10 + 4, 150);
    clip_put_i32(doc, 0x10 + 8, 100);
    clip_put_i32(doc, 0x10 + 12, 373);
    CHECK(sr4_unicode_test_clip_from_doc(doc, &l, &t, &r, &b) == 2);
    clip_put_i32(doc, 0x10 + 8, 50);
    CHECK(sr4_unicode_test_clip_from_doc(doc, &l, &t, &r, &b) == 2);
    clip_put_i32(doc, 0x10 + 0, 0);
    clip_put_i32(doc, 0x10 + 4, 0);
    clip_put_i32(doc, 0x10 + 8, 0);
    clip_put_i32(doc, 0x10 + 12, 0);
    CHECK(sr4_unicode_test_clip_from_doc(doc, &l, &t, &r, &b) == 2);
    /* NULL out pointers are tolerated. */
    CHECK(sr4_unicode_test_clip_from_doc(doc, NULL, NULL, NULL, NULL) == 2);

    /* --- clamp_clip_to (DIB 1920x1080) --- */
    out[0] = out[1] = out[2] = out[3] = 0;
    CHECK(sr4_unicode_test_clamp_clip(0, 10, 20, 30, 40, 1920, 1080, out) == 2);
    CHECK(out[0] == 0 && out[1] == 0 && out[2] == 0 && out[3] == 0);
    CHECK(sr4_unicode_test_clamp_clip(1, 100, 150, 500, 373, 1920, 1080, out) == 1);
    CHECK(out[0] == 100 && out[1] == 150 && out[2] == 500 && out[3] == 373);
    CHECK(sr4_unicode_test_clamp_clip(1, -50, -20, 500, 2000, 1920, 1080, out) == 1);
    CHECK(out[0] == 0 && out[1] == 0 && out[2] == 500 && out[3] == 1080);
    CHECK(sr4_unicode_test_clamp_clip(1, 0, 0, 1920, 1080, 1920, 1080, out) == 1);
    CHECK(out[0] == 0 && out[1] == 0 && out[2] == 1920 && out[3] == 1080);
    /* Entirely outside the DIB -> cull. */
    CHECK(sr4_unicode_test_clamp_clip(1, 1920, 0, 2500, 100, 1920, 1080, out) == 0);
    CHECK(sr4_unicode_test_clamp_clip(1, -300, 100, -10, 200, 1920, 1080, out) == 0);
    CHECK(sr4_unicode_test_clamp_clip(1, 100, 1080, 300, 1200, 1920, 1080, out) == 0);
    /* CLIP_EMPTY always culls; zero-size DIB culls everything. */
    CHECK(sr4_unicode_test_clamp_clip(2, 10, 20, 300, 400, 1920, 1080, out) == 0);
    CHECK(sr4_unicode_test_clamp_clip(1, 10, 20, 300, 400, 0, 0, out) == 0);
    /* NULL out is tolerated. */
    CHECK(sr4_unicode_test_clamp_clip(1, 10, 20, 300, 400, 1920, 1080, NULL) == 1);
}

/* ---- i18n lookup + sr4fix_trl bridge (cfg + engine language) ------------- */

static int cfg_index_for_code(const char *code) {
    int i;
    for (i = 1; i <= sr4_lang_option_count(); i++) {
        const char *c = sr4_lang_option_code(i);
        if (c && strcmp(c, code) == 0) return i - 1;
    }
    return -1;
}

static void test_i18n_trl(void) {
    static const char *en = "LANGUAGE";
    /* Ukrainian "MOVA" (UTF-8). */
    static const char *uk = "\xD0\x9C\xD0\x9E\xD0\x92\xD0\x90";
    static const char *official[7] = { "fr", "de", "it", "es", "pl", "ru", "jp" };
    static const struct { int idx; const char *code; } autoMap[7] = {
        { 1, "es" }, { 2, "it" }, { 3, "jp" }, { 4, "de" },
        { 5, "fr" }, { 10, "pl" }, { 12, "ru" }
    };
    const char *s;
    int i, auto_idx, us_idx, uk_idx;

    /* Engine language index accessor: -1 offline by default + test override. */
    CHECK(sr4_loc_engine_lang_index() == -1);
    sr4_loc_test_set_engine_lang_index(4);
    CHECK(sr4_loc_engine_lang_index() == 4);
    sr4_loc_test_set_engine_lang_index(99);
    CHECK(sr4_loc_engine_lang_index() == 99);
    sr4_loc_test_set_engine_lang_index(-2);
    CHECK(sr4_loc_engine_lang_index() == -1);

    /* Direct lookup basics (never NULL; uk arg wins for uk). */
    CHECK(sr4_ui_i18n_count() > 0);
    s = sr4_ui_i18n_lookup(en, uk, "uk");
    CHECK(s != NULL && strcmp(s, uk) == 0);
    s = sr4_ui_i18n_lookup(en, uk, "us");
    CHECK(s != NULL && strcmp(s, en) == 0);
    s = sr4_ui_i18n_lookup("SR4FIX NO SUCH KEY", uk, "de");
    CHECK(s != NULL && strcmp(s, "SR4FIX NO SUCH KEY") == 0);
    for (i = 0; i < 7; i++) {
        s = sr4_ui_i18n_lookup(en, uk, official[i]);
        CHECK(s != NULL && s[0] != 0);
        if (s) CHECK(strcmp(s, uk) != 0);
    }
    /* Language-dialog body string (r130): present in all languages. */
    {
        const char *key = "Choose the interface language.";
        const char *uk_body =
            "\xD0\x92\xD0\xB8\xD0\xB1\xD0\xB5\xD1\x80\xD1\x96\xD1\x82\xD1\x8C\x20\xD0\xBC\xD0\xBE\xD0"
            "\xB2\xD1\x83\x20\xD1\x96\xD0\xBD\xD1\x82\xD0\xB5\xD1\x80\xD1\x84\xD0\xB5\xD0\xB9\xD1\x81"
            "\xD1\x83\x2E";
        s = sr4_ui_i18n_lookup(key, uk_body, "uk");
        CHECK(s != NULL && strcmp(s, uk_body) == 0);
        s = sr4_ui_i18n_lookup(key, uk_body, "us");
        CHECK(s != NULL && strcmp(s, key) == 0);
        for (i = 0; i < 7; i++) {
            s = sr4_ui_i18n_lookup(key, uk_body, official[i]);
            CHECK(s != NULL && s[0] != 0 && strcmp(s, key) != 0 && strcmp(s, uk_body) != 0);
        }
    }
    s = sr4_ui_i18n_lookup(NULL, NULL, "uk");
    CHECK(s != NULL);
    s = sr4_ui_i18n_lookup(NULL, NULL, "us");
    CHECK(s != NULL);
    s = sr4_ui_i18n_lookup(NULL, NULL, NULL);
    CHECK(s != NULL);

    auto_idx = cfg_index_for_code("auto");
    us_idx = cfg_index_for_code("us");
    uk_idx = cfg_index_for_code("uk");
    CHECK(auto_idx >= 0 && us_idx > 0 && uk_idx > 0);
    CHECK(strcmp(sr4_config_language_name(auto_idx), "auto") == 0);
    CHECK(strcmp(sr4_config_language_name(us_idx), "us") == 0);
    CHECK(strcmp(sr4_config_language_name(uk_idx), "uk") == 0);

    /* Live cfg language wins over the engine index for every official code. */
    sr4_loc_test_set_engine_lang_index(-2);
    for (i = 0; i < 7; i++) {
        int cfg = cfg_index_for_code(official[i]);
        const char *want;
        CHECK(cfg > 0);
        g_sr4_cfg.ui_language = cfg;
        /* Auto mapping would pick "us" for -1; force a conflicting engine
         * index (4 = de) so this also proves the cfg code is used. */
        sr4_loc_test_set_engine_lang_index(4);
        want = sr4_ui_i18n_lookup(en, uk, official[i]);
        s = sr4_ui_test_trl(en, uk);
        CHECK(want != NULL && s != NULL && strcmp(s, want) == 0);
        sr4_loc_test_set_engine_lang_index(-2);
    }

    /* us -> English. */
    g_sr4_cfg.ui_language = us_idx;
    sr4_loc_test_set_engine_lang_index(4);
    CHECK(strcmp(sr4_ui_test_trl(en, uk), en) == 0);
    sr4_loc_test_set_engine_lang_index(-2);

    /* uk -> uk argument (non-empty); NULL/empty falls back to table/en. */
    g_sr4_cfg.ui_language = uk_idx;
    CHECK(strcmp(sr4_ui_test_trl(en, uk), uk) == 0);
    {
        const char *want = sr4_ui_i18n_lookup(en, NULL, "uk");
        s = sr4_ui_test_trl(en, NULL);
        CHECK(want != NULL && s != NULL && strcmp(s, want) == 0);
        s = sr4_ui_test_trl(en, "");
        CHECK(want != NULL && s != NULL && strcmp(s, want) == 0);
    }
    s = sr4_ui_test_trl(NULL, NULL);
    CHECK(s != NULL);

    /* auto -> engine language index mapping (0/-1/unknown -> us). */
    g_sr4_cfg.ui_language = auto_idx;
    for (i = 0; i < 7; i++) {
        const char *want;
        sr4_loc_test_set_engine_lang_index(autoMap[i].idx);
        want = sr4_ui_i18n_lookup(en, uk, autoMap[i].code);
        s = sr4_ui_test_trl(en, uk);
        CHECK(want != NULL && s != NULL && strcmp(s, want) == 0);
    }
    sr4_loc_test_set_engine_lang_index(0);
    CHECK(strcmp(sr4_ui_test_trl(en, uk), en) == 0);
    sr4_loc_test_set_engine_lang_index(-1);
    CHECK(strcmp(sr4_ui_test_trl(en, uk), en) == 0);
    sr4_loc_test_set_engine_lang_index(99);
    CHECK(strcmp(sr4_ui_test_trl(en, uk), en) == 0);
    sr4_loc_test_set_engine_lang_index(-2);
    CHECK(sr4_loc_engine_lang_index() == -1);
    CHECK(strcmp(sr4_ui_test_trl(en, uk), en) == 0);

    /* NULL en must stay safe (empty fallback, never NULL). */
    s = sr4_ui_test_trl(NULL, uk);
    CHECK(s != NULL);

    g_sr4_cfg.ui_language = SR4_LANG_AUTO;
}

/* ---- r131 live language switch selftests (mapping, auto cache, offline) --- */

static void test_loc_live_switch_selftest(void) {
    /* index <-> code mapping (same table as the engine loader whitelist). */
    CHECK(sr4_loc_lang_index_for_code("US") == 0);
    CHECK(sr4_loc_lang_index_for_code("ES") == 1);
    CHECK(sr4_loc_lang_index_for_code("IT") == 2);
    CHECK(sr4_loc_lang_index_for_code("JP") == 3);
    CHECK(sr4_loc_lang_index_for_code("DE") == 4);
    CHECK(sr4_loc_lang_index_for_code("FR") == 5);
    CHECK(sr4_loc_lang_index_for_code("PL") == 10);
    CHECK(sr4_loc_lang_index_for_code("RU") == 12);
    CHECK(sr4_loc_lang_index_for_code("ru") == 12);
    CHECK(sr4_loc_lang_index_for_code("NL") == -1);
    CHECK(sr4_loc_lang_index_for_code(NULL) == -1);
    CHECK(strcmp(sr4_loc_lang_code_for_index(0), "US") == 0);
    CHECK(strcmp(sr4_loc_lang_code_for_index(12), "RU") == 0);
    CHECK(sr4_loc_lang_code_for_index(11) == NULL);

    /* Whitelist clamp: only 0,1,2,3,4,5,10,12 survive; everything else -> 0. */
    CHECK(sr4_loc_test_whitelist_index(0) == 0);
    CHECK(sr4_loc_test_whitelist_index(1) == 1);
    CHECK(sr4_loc_test_whitelist_index(2) == 2);
    CHECK(sr4_loc_test_whitelist_index(3) == 3);
    CHECK(sr4_loc_test_whitelist_index(4) == 4);
    CHECK(sr4_loc_test_whitelist_index(5) == 5);
    CHECK(sr4_loc_test_whitelist_index(10) == 10);
    CHECK(sr4_loc_test_whitelist_index(12) == 12);
    CHECK(sr4_loc_test_whitelist_index(6) == 0);   /* NL */
    CHECK(sr4_loc_test_whitelist_index(9) == 0);   /* CZ */
    CHECK(sr4_loc_test_whitelist_index(11) == 0);  /* KO */
    CHECK(sr4_loc_test_whitelist_index(13) == 0);  /* CH */
    CHECK(sr4_loc_test_whitelist_index(-1) == 0);
    CHECK(sr4_loc_test_whitelist_index(99) == 0);

    /* Auto resolver: cached boot index wins only when boot config was auto. */
    sr4_loc_test_reset_boot_auto();
    CHECK(sr4_loc_resolve_auto_index() == 0); /* offline -> US fallback */
    sr4_loc_test_set_boot_auto(1, 4);
    CHECK(sr4_loc_resolve_auto_index() == 4);
    sr4_loc_test_set_boot_auto(1, 12);
    CHECK(sr4_loc_resolve_auto_index() == 12);
    sr4_loc_test_set_boot_auto(1, 0);
    CHECK(sr4_loc_resolve_auto_index() == 0);
    sr4_loc_test_set_boot_auto(1, 6); /* NL not whitelisted -> ignore cache, fallback */
    CHECK(sr4_loc_resolve_auto_index() == 0);
    sr4_loc_test_set_boot_auto(1, -1); /* no cache -> fallback offline */
    CHECK(sr4_loc_resolve_auto_index() == 0);
    sr4_loc_test_set_boot_auto(0, 4); /* explicit boot: cached value ignored */
    CHECK(sr4_loc_resolve_auto_index() == 0);
    sr4_loc_test_reset_boot_auto();

    /* Offline switch API + last-switch query state. */
    CHECK(sr4_loc_switch_available() == 0);
    CHECK(sr4_loc_switch_engine_language("DE", 4) == 0);
    CHECK(sr4_loc_last_switch_ok() == 0);
    CHECK(strcmp(sr4_loc_last_switch_code(), "DE") == 0);
    CHECK(sr4_loc_last_switch_index() == 4);
    sr4_loc_test_set_last_switch(1, "jp", 3);
    CHECK(sr4_loc_last_switch_ok() == 1);
    CHECK(strcmp(sr4_loc_last_switch_code(), "JP") == 0);
    CHECK(sr4_loc_last_switch_index() == 3);
    sr4_loc_test_set_last_switch(0, "", -1);
    CHECK(sr4_loc_last_switch_ok() == 0);
    CHECK(strcmp(sr4_loc_last_switch_code(), "") == 0);
    CHECK(sr4_loc_last_switch_index() == -1);

    /* cfg language offline: save succeeds, live switch fails (restart). */
    CHECK(sr4_config_set("language", "de") == 1 && g_sr4_cfg.ui_language == 3);
    CHECK(sr4_loc_last_switch_ok() == 0 && strcmp(sr4_loc_last_switch_code(), "DE") == 0 &&
          sr4_loc_last_switch_index() == 4);
    CHECK(sr4_config_set("language", "auto") == 1 && g_sr4_cfg.ui_language == SR4_LANG_AUTO);
    CHECK(sr4_loc_last_switch_ok() == 0 && strcmp(sr4_loc_last_switch_code(), "US") == 0 &&
          sr4_loc_last_switch_index() == 0);
    sr4_loc_test_set_last_switch(1, "US", 0);
    CHECK(sr4_loc_last_switch_ok() == 1);
    sr4_loc_test_set_last_switch(0, "", -1);
}

static void test_install_safe(void) {
    /* The test executable is not sr_hv.exe: install must fail cleanly. */
    g_sr4_backend = SR4_BACKEND_STEAM;
    CHECK(sr4_ui_installed() == 0);
    CHECK(sr4_ui_install() == 0);
    CHECK(sr4_ui_installed() == 0);
    CHECK(sr4_ui_install() == 0);
    CHECK(sr4_ui_installed() == 0);

    g_sr4_backend = SR4_BACKEND_PASSTHROUGH;
    CHECK(sr4_ui_install() == 0);
    CHECK(sr4_ui_installed() == 0);

    g_sr4_backend = SR4_BACKEND_NONE;
    CHECK(sr4_ui_install() == 0);
    CHECK(sr4_ui_installed() == 0);
}

static void test_loc_subtitles_policy_selftest(void) {
    int saved_lang = g_sr4_cfg.ui_language;
    int saved_sub = g_sr4_cfg.subtitles_en;

    /* UI refresh epoch hook + setter (used by Lua deferred relayout). */
    sr4_loc_test_set_ui_epoch(0);
    CHECK(sr4_loc_ui_epoch() == 0);
    sr4_loc_test_set_ui_epoch(7);
    CHECK(sr4_loc_ui_epoch() == 7);
    sr4_loc_test_set_ui_epoch(0);
    CHECK(sr4_loc_ui_epoch() == 0);

    /* Without an active subtitle setter hook, apply reports 0. */
    g_sr4_cfg.ui_language = SR4_LANG_UK;
    g_sr4_cfg.subtitles_en = 0;
    CHECK(sr4_loc_apply_subtitles() == 0);
    CHECK(sr4_loc_test_sub_origin_on(0) == 1);   /* uk at engine index 0 -> ON */
    CHECK(sr4_loc_test_sub_origin_on(4) == 1);   /* official localized -> ON */
    CHECK(sr4_loc_test_sub_origin_on(-1) == 1);  /* uk even with unknown index */
    g_sr4_cfg.ui_language = 1;                   /* official English */
    CHECK(sr4_loc_test_sub_origin_on(0) == 0);
    CHECK(sr4_loc_test_sub_origin_on(5) == 1);

    /* uk + subtitles_en=0: default ON even before any engine setter call. */
    g_sr4_cfg.ui_language = SR4_LANG_UK;
    g_sr4_cfg.subtitles_en = 0;
    sr4_loc_test_sub_begin();
    CHECK(sr4_loc_apply_subtitles() == 1 && sr4_loc_test_sub_flag() == 1);
    CHECK(sr4_loc_test_sub_calls() == 1);

    /* Native Gameplay Subtitles toggle OFF is respected and remembered. */
    sr4_loc_test_sub_engine_set(0);
    CHECK(sr4_loc_test_sub_flag() == 0);
    CHECK(sr4_loc_test_sub_calls() == 2);
    CHECK(sr4_loc_apply_subtitles() == 1 && sr4_loc_test_sub_flag() == 0);

    /* subtitles_en=1 forces captions ON even after native OFF. */
    g_sr4_cfg.subtitles_en = 1;
    CHECK(sr4_loc_apply_subtitles() == 1 && sr4_loc_test_sub_flag() == 1);
    sr4_loc_test_sub_engine_set(0);
    CHECK(sr4_loc_test_sub_flag() == 1);
    sr4_loc_test_sub_engine_set(1);
    CHECK(sr4_loc_test_sub_flag() == 1);
    sr4_loc_test_sub_engine_set(0);
    CHECK(sr4_loc_test_sub_flag() == 1);
    /* Toggling subtitles_en off restores the remembered native OFF. */
    g_sr4_cfg.subtitles_en = 0;
    CHECK(sr4_loc_apply_subtitles() == 1 && sr4_loc_test_sub_flag() == 0);

    /* Native toggle ON is remembered and restored across subtitles_en. */
    sr4_loc_test_sub_engine_set(1);
    CHECK(sr4_loc_test_sub_flag() == 1);
    g_sr4_cfg.subtitles_en = 1;
    CHECK(sr4_loc_apply_subtitles() == 1 && sr4_loc_test_sub_flag() == 1);
    g_sr4_cfg.subtitles_en = 0;
    CHECK(sr4_loc_apply_subtitles() == 1 && sr4_loc_test_sub_flag() == 1);

    /* Post-load origin: uk ON at same-index switch, US OFF, localized ON. */
    g_sr4_cfg.subtitles_en = 1;
    sr4_loc_test_sub_set_origin(0);
    CHECK(sr4_loc_test_sub_flag() == 1);
    g_sr4_cfg.subtitles_en = 0;
    g_sr4_cfg.ui_language = 1; /* official English on engine index 0 (US) */
    sr4_loc_test_sub_set_origin(0);
    CHECK(sr4_loc_test_sub_flag() == 0);
    sr4_loc_test_sub_set_origin(5);
    CHECK(sr4_loc_test_sub_flag() == 1);
    sr4_loc_test_sub_set_origin(0);
    CHECK(sr4_loc_test_sub_flag() == 0);
    /* Rolling back / switching to uk re-enables captions by default. */
    g_sr4_cfg.ui_language = SR4_LANG_UK;
    sr4_loc_test_sub_set_origin(0);
    CHECK(sr4_loc_test_sub_flag() == 1);
    sr4_loc_test_sub_end();
    CHECK(sr4_loc_apply_subtitles() == 0);
    CHECK(sr4_loc_test_sub_origin_on(0) == 1);

    g_sr4_cfg.ui_language = saved_lang;
    g_sr4_cfg.subtitles_en = saved_sub;
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    printf("== test_ui start ==\n");
    sr4_log_open();

    test_match();
    test_parse_tag();
    test_parse_connect();
    test_gameid_mask();
    test_label();
    test_label_coverage();
    test_unicode_overlay_helpers();
    test_uk_native_path();
    test_unicode_search();
    test_unicode_layer();
    test_unicode_clip();
    test_i18n_trl();
    test_loc_live_switch_selftest();
    test_loc_subtitles_policy_selftest();
    test_install_safe();

    printf("== test_ui: %d ok, %d failed ==\n", g_ok, g_fail);
    if (g_fail == 0) printf("ALL OK\n");
    sr4_log_close();
    return g_fail ? 1 : 0;
}

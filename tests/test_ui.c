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
#include "sr4_unicode.h"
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
    test_unicode_search();
    test_install_safe();

    printf("== test_ui: %d ok, %d failed ==\n", g_ok, g_fail);
    if (g_fail == 0) printf("ALL OK\n");
    sr4_log_close();
    return g_fail ? 1 : 0;
}
